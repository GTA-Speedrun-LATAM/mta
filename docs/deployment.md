# Deploy en Pterodactyl

## Cómo llega el tráfico

El homelab de producción está detrás de **CGNAT**: no tiene IP pública entrante.
Se expone con un VPS público y un túnel WireGuard. La razón no es solo abrir el
puerto de entrada: **la respuesta tiene que salir por el mismo camino**. MTA y
el masterlist/ASE esperan paquetes desde la IP:puerto pública a la que
enviaron; si la respuesta saliera directo por CGNAT, llegaría con otro origen y
el cliente la descartaría. Por eso el default de ruteo del host es WireGuard.

```text
UDP de juego + masterlist ──► VPS público ──WireGuard──► homelab
HTTP de resources ─────────► Cloudflare R2 (edge cache)
Panel / Wings (HTTPS/WSS) ─► Cloudflare ──cloudflared──► homelab
```

Para no gastar el ancho de banda medido del VPS, solo el juego pasa por
WireGuard: el panel y Wings salen por cloudflared y las descargas por R2. El
detalle de reglas, tablas y gotchas del VPS está en el runbook de
infraestructura del host.

Si se cae WireGuard o se toca el ruteo por defecto, el juego y el masterlist
dejan de funcionar aunque el panel siga respondiendo.

## Importar egg

Panel de Pterodactyl:

1. Nests.
2. Import Egg.
3. Seleccionar `pterodactyl/egg-speedrun-latam.json`.

## Crear servidor

- Imagen: `ghcr.io/gta-speedrun-latam/mta:1.6` (default) o `ghcr.io/gta-speedrun-latam/mta:1.7`
- Puerto de juego: allocation UDP/TCP.
- Descargas: en producción las sirve Cloudflare R2 (`DOWNLOAD_BACKEND=r2`), sin
  allocation. En local, allocation TCP con nginx.
- ASE: allocation UDP en `puerto de juego + 123` (ej. `22003` → `22126`).
- Variable `SERVER_DOWNLOAD_PORT`: solo para nginx local; en r2 no se usa.
- Variables opcionales: `SERVER_MAXPLAYERS` (default `70`) y `SERVER_FPSLIMIT`
  (default `300`, `0` usa el ajuste del cliente).

El HTTP interno de MTA queda en `22007` y no debe asignarse como allocation.
Se usa solo para webadmin y web resources.

Pterodactyl no crea allocations automáticamente. Sin la allocation ASE, el server
funciona pero no aparece en el server browser.

El startup es:

```text
./mta-server64 --port {{SERVER_PORT}} --httpport 22007 -n
```

`HTTP_DOWNLOAD_URL` apunta al puerto de descargas en local y al host de R2 en
producción. Con `DOWNLOAD_BACKEND=r2` el agente sincroniza `http-client-files`
al bucket tras verify. Ver [r2.md](r2.md).

## Instalación

El install script:

1. Descarga `server-template.tar.gz` desde el último release.
2. Hace backup si ya existe un server.
3. Sincroniza archivos administrados.
4. Conserva DB, cuentas, toptimes, ghosts, admins, keys, autologin y el
   estado del agente en `.deploy/`.

## Actualizar

Un tag `v*` solo publica los assets. El deploy es manual desde GitHub →
Actions → **cd-manual** (`action=deploy`, `tag=<tag>`).

- Resources y gamemodes: hot deploy (stop, apply, refresh/reload, sync R2, start).
- Engine o `docker/**`: Reinstall de imagen. El binario ya no se commitea: se
  buildea en la imagen desde `docker/engine/commit` + `docker/engine/patches`.
- `speedrun.conf.template`: `power restart` corto.
- `docker/**`: Reinstall de imagen.
- Si `current.json.tag` no coincide con el `previous_tag` del release, el agente
  hace un full template + `power restart`; evitá ese caso.

Guía completa, chequeos previos y rollback: [cd.md](cd.md).

### Primera actualización con agente

1. Mergear el agente a `main` y esperar la imagen `latest`.
2. Reinstall una vez para que el contenedor tenga `/opt/deploy_agent`.
3. Crear los secretos `PTERODACTYL_URL`, `PTERODACTYL_API_KEY` y
   `PTERODACTYL_SERVER_ID`.
4. Publicar un tag pre-release y deployarlo desde **cd-manual**.

### Backups

El install script sigue dejando el backup completo de un Reinstall en:

```text
/home/container/backups/pre-update-<fecha>/
```

El agente de hot update deja snapshots en:

```text
/home/container/.deploy/backups/<fecha>-<tag>/
```

Los snapshots incluyen `registry.db` (toptimes), `internal.db` (cuentas),
`databases/`, los dos directorios de ghosts y la clave de autologin.

## Repositorio y GHCR públicos

Hoy el repo y el paquete de GHCR son **privados**: el nodo necesita
`docker login ghcr.io` con un PAT que tenga `read:packages`, y el release asset
se descarga con credenciales (`GITHUB_TOKEN` en el egg).

Si en algún momento querés que cualquier Pterodactyl instale sin credenciales:

1. GitHub repo Settings, cambiar la visibilidad del repositorio a Public.
2. Packages, `mta`, Package settings, cambiar la visibilidad a Public.

El install script descarga `server-template.tar.gz` desde el release. Si el repo es privado, ese asset también es privado. En ese caso se puede configurar `GITHUB_TOKEN` en el egg, pero la imagen de GHCR sigue necesitando autenticación en el nodo.

Para instalar en cualquier instancia sin configuración extra, el repo y el paquete deben ser públicos.

## ACL

El template no incluye cuentas de administrador. Después del primer arranque hay que agregar el admin desde la consola de MTA o el panel.

## Persistencia

No editar el volumen de producción para cambios permanentes. Los cambios permanentes van en `server/` y se publican con un tag.
