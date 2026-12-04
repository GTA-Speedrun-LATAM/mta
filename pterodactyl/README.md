# Speedrun LATAM

Egg para importar en cualquier instancia de Pterodactyl.

Archivo:

```text
egg-speedrun-latam.json
```

El egg usa la imagen privada:

```text
ghcr.io/gta-speedrun-latam/mta:1.6   (default)
ghcr.io/gta-speedrun-latam/mta:1.7
```

Cada imagen acepta clientes de su versión de MTA. El instalador descarga el template desde:

```text
https://github.com/GTA-Speedrun-LATAM/mta/releases/latest/download/server-template.tar.gz
```

## Migrar un server anterior a MTA oficial

1. Publicar en GitHub las imágenes `mta:1.6` / `mta:1.7` y un release `v*`.
2. Dar acceso al nodo al package nuevo `mta` de GHCR (`sl-cred-sync.sh`).
3. Reimportar `egg-speedrun-latam.json` sobre el egg existente.
4. En el server ya creado: elegir la imagen `mta:1.6` y cambiar
   `DEPLOY_ALLOWED_REPO` a `GTA-Speedrun-LATAM/mta` (los servers existentes
   conservan el valor viejo).
5. Hacer backup del volumen y **Reinstall**.
6. Recién entonces publicar el conversor de mapas nuevo.

Los jugadores pasan a conectarse con el cliente oficial de MTA:SA. En GitHub,
las variables antiguas de build del engine se pueden borrar.

## Credenciales en el homelab (repositorio privado)

El repo es privado: el pull de la imagen y las descargas de assets del release
necesitan el mismo PAT. Se configura una sola vez en el homelab, sin inputs en
el panel:

1. Crear `/etc/speedrunlatam/gh.env` con permisos `600`:

   ```text
   GITHUB_TOKEN=ghp_xxx   # PAT clasico: scopes `repo` + `read:packages`
   GHCR_USER=ferecece
   ```

2. Correr `sudo pterodactyl/sl-cred-sync.sh`. Hace `docker login ghcr.io` en el
   daemon (Wings puede pullear la imagen privada) y sincroniza el token a
   `<volumen>/.deploy/github.token` de cada server con agente.

El install del egg y el deploy agent leen `.deploy/github.token` del volumen;
`.deploy/` sobrevive a los reinstalls porque esta excluido del rsync del
template. Para rotar el token: editar `gh.env` y volver a correr el script; el
agente relee el archivo en cada descarga, no hace falta reiniciar.

El servidor necesita tres allocations:

- juego: UDP/TCP
- descargas: TCP, servido por nginx
- ASE: UDP en `puerto de juego + 123` (ej. `22003` → `22126`)

Las descargas se configuran con `SERVER_DOWNLOAD_PORT`. El HTTP interno de MTA
queda en `22007` y no se asigna. El puerto ASE lo deriva MTA automáticamente y
solo hay que asignar la allocation.

## Variables

- `SERVER_NAME`: nombre visible en el navegador de servidores.
- `SERVER_MAXPLAYERS`: cantidad máxima de jugadores. Default `70`.
- `SERVER_FPSLIMIT`: FPS máximo de los clientes. Default `300`, `0` usa el ajuste del cliente.
- `SERVER_PASSWORD`: Contraseña para entrar. Vacío: servidor abierto.
- `SERVER_DESCRIPTION`: Descripción pública del servidor. Default `MTA Speedrun LATAM 2: Ahora es personal.`.
- `SERVER_LANGUAGES`: Idiomas separados por comas. Default `es`.
- `SERVER_TAGS`: Etiquetas separadas por comas. Default `racing,fun,speedrun,latam`.
- `SERVER_WEBSITE`: Sitio web del servidor.
- `SERVER_DISCORD`: Enlace de Discord (social_url_1).
- `SERVER_MIN_CLIENT`: Versión mínima de cliente, ej. 1.6.0-9.22000. Vacío: sin restricción.
- `SERVER_RECOMMENDED_CLIENT`: Versión de cliente recomendada. Vacío: desactivado.
- `SERVER_ASE`: 1 para aparecer en el navegador de servidores, 0 para ocultarlo. Default `1`.
- `SERVER_VOICE`: 1 activa el chat de voz. Default `0`.
- `HTTP_DOS_EXCLUDE`: IPs exentas de la protección DoS del HTTP, separadas por comas. Default `127.0.0.1`.
- `DISCORD_APP_ID`: App ID para rich presence (feature futura).
- `SERVER_DOWNLOAD_PORT`: puerto del nginx del contenedor. Solo local (`DOWNLOAD_BACKEND=nginx`).
- `OWNER_EMAIL`: contacto del servidor. Opcional.
- `HTTP_DOWNLOAD_URL`: URL pública de descargas. En local, el puerto de descargas; en prod, el host de R2.
- `DOWNLOAD_BACKEND`: `nginx` (local) o `r2` (producción, apaga nginx y sincroniza a R2). Default `nginx`.
- `R2_ACCOUNT_ID`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`: credenciales S3 de R2.
- `CF_ZONE_ID`, `CF_API_TOKEN`: purge por prefijo del edge de Cloudflare. Detalle en `docs/r2.md`.
- `DEPLOY_AGENT`: `1` arranca el agente de actualización en caliente; `0` lo apaga. Default `1`.
- `DEPLOY_ALLOWED_REPO`: repo del que se aceptan releases. Default `GTA-Speedrun-LATAM/mta`. El install del egg usa esta variable como repo del template.
- `DEPLOY_BACKUP_KEEP`: snapshots de DB/ghosts/autologin y backups de código a conservar. Default `3`.
- `DEPLOY_MAX_ASSET_MB`: tamaño máximo del bundle de actualización. Default `160`.

## Actualizaciones en caliente

La imagen incluye `deploy_agent`, que corre en background y no hace nada hasta
que el panel escribe un pedido en `.deploy/request.json`. El agente no abre
puertos nuevos y no manda comandos a la consola: solo descarga, valida, hace
backup y aplica archivos. Los comandos MTA los manda GitHub Actions por la API
Client del panel.

Para usar el CD en una instancia propia:

1. Crear un usuario dedicado, agregarlo como subuser del server y crear una API
   key Client con `control.console`, `control.restart`, `file.read-content`,
   `file.create` y `file.update`.
2. Cargar `PTERODACTYL_URL`, `PTERODACTYL_API_KEY` y `PTERODACTYL_SERVER_ID`
   como secretos del repo de GitHub.
3. Poner `CD_ENABLED=true` como variable del repo.
4. Hacer un Reinstall inicial para que la imagen incluya el agente.

Los detalles están en `docs/cd.md` del repositorio.

El agente guarda los datos sensibles antes de cada deploy en
`.deploy/backups/<fecha>-<tag>/sensitive/`: `registry.db`, `internal.db`,
`databases/`, `race_ghost/ghosts/`, `ghosts_server/ghosts/` y la clave de
autologin.
