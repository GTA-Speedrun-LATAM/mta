# Speedrun LATAM

> ## Archivado: el servidor está apagado
> Dejé de mantener esto y bajé el servidor de Speedrun LATAM. El repo queda como estaba: runtime, resources, mapas y egg.
> Si eres owner de la org y quieres levantarlo de nuevo, desarchívalo y es tuyo. No hace falta pedirme permiso.
>
> Para volver a levantarlo vas a necesitar tus propias credenciales: un panel de Pterodactyl con Wings, los secrets `PTERODACTYL_URL`, `PTERODACTYL_API_KEY` y `PTERODACTYL_SERVER_ID` del workflow, y un token para el `docker login ghcr.io` de `pterodactyl/sl-cred-sync.sh`. Los que había eran míos y dejan de funcionar.

## Por qué lo dejo

Por los mismos motivos que [salame](https://github.com/GTA-Speedrun-LATAM/salame/releases/tag/archivado): fueron semanas de trasnochar con esto, y entre eso y cosas que no vienen al caso me quedé sin fuerzas. No pasó nada con el proyecto ni con nadie de la comunidad.

Gracias a FFFFF, SpeedyFolf, Feroci, dinojoaco, EzeKah y a cada uno que subió un mapa, probó un resource o corrió en el server. Seguro me olvido de alguien: perdón, también va para ti.

— evadirlo

Repo del servidor **Speedrun LATAM**. Motor: San Andreas Online. Incluye el runtime Docker, los resources, los mapas y el egg de Pterodactyl.

La imagen del runtime se publica automáticamente en:

```text
ghcr.io/gta-speedrun-latam/speedrunlatam:latest
```

## Estructura

```text
docker/              Imagen runtime, entrypoint, instalador y agente de deploy
server/              Template del volumen del servidor
pterodactyl/         Egg de Speedrun LATAM
docs/                Desarrollo y despliegue
compose.yaml         Entorno local
```

La imagen no contiene resources ni mapas. Los datos del servidor viven en `server/` o en el volumen de Pterodactyl.

## Desarrollo local

```bash
cp .env.example .env
./scripts/console.sh
```

El servidor queda en:

- juego: `22003/udp` y `22003/tcp`
- descargas de resources: `22005/tcp` (nginx)

El HTTP interno de MTA usa `22007` y no se publica.

Los archivos que edites están en `server/`. Los mapas y resources nuevos van en:

```text
server/mods/deathmatch/resources/
```

Los archivos de runtime, DB, logs, cache y secretos están en `.gitignore`.

## Deploy en Pterodactyl

1. Importar `pterodactyl/egg-speedrun-latam.json`.
2. Crear el servidor con la imagen `ghcr.io/gta-speedrun-latam/speedrunlatam:latest`.
3. Asignar tres allocations: juego, descargas (nginx) y ASE (`puerto de juego + 123`).
4. Configurar `SERVER_DOWNLOAD_PORT`, `SERVER_NAME`, `SERVER_MAXPLAYERS`, `SERVER_FPSLIMIT`, `OWNER_EMAIL` y `HTTP_DOWNLOAD_URL`.
5. Instalar o reinstalar el server.

El instalador descarga el template desde GitHub Releases y conserva:

- `registry.db`
- `internal.db`
- `settings.xml`
- `acl.xml`
- `banlist.xml`
- `server-id.keys`
- `neon-identity.keys`
- `databases/`
- `autologin/encryption_key.txt`
- `race_ghost/ghosts/`
- `ghosts_server/ghosts/`
- `.deploy/` (estado y backups del agente)

## Actualizaciones

Un tag `v*` solo publica los assets. El deploy es manual desde GitHub →
Actions → **cd-manual** (`action=deploy`, `tag=<tag>`).

- Resources/gamemodes: hot/restart sin reiniciar la instancia.
- Binario o `mtaserver.conf.template`: `power restart` corto.
- `docker/**`: Reinstall de imagen.
- Si el tag instalado no coincide con el `previous_tag` del release, el agente
  hace full template + `power restart`; evitá ese caso.

Guía completa: [docs/cd.md](docs/cd.md).

No se debe editar el volumen de producción para cambios permanentes. Los cambios van en `server/` y se publican con un tag. La guía de CD está en
[docs/cd.md](docs/cd.md).

## Primer uso

El ACL se publica sin cuentas de administrador. Después del primer arranque hay que agregar el admin desde la consola o el panel de MTA.
