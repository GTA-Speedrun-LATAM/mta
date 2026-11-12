#!/bin/bash
# sl-cred-sync.sh: credenciales unicas de Speedrun LATAM a nivel homelab.
#
# Fuente de verdad: /etc/speedrunlatam/gh.env con al menos:
#   GITHUB_TOKEN=ghp_xxx   # PAT clasico con scopes `repo` y `read:packages`
#                          # (o fine-grained: Contents:read + Packages:read)
#   GHCR_USER=ferecece     # opcional, usuario para docker login
#
# Hace dos cosas con el mismo token:
#   1. docker login ghcr.io en el daemon del host, para que Wings pueda
#      hacer pull de la imagen PRIVADA del paquete del org.
#   2. Copia el token a .deploy/github.token de cada volumen de Pterodactyl
#      que ya tenga .deploy/ (o sea, servers con el agente). El install del
#      egg y el deploy agent leen ese archivo para bajar assets del release
#      privado. Sobrevive a reinstalls porque /.deploy/ esta excluido del
#      rsync del template.
#
# Rotacion: editar gh.env y volver a correr este script. El agente relee el
# archivo en cada descarga; no hace falta reiniciar el server.
#
# Uso: sudo ./sl-cred-sync.sh
set -euo pipefail

ENV_FILE="${SL_CRED_ENV:-/etc/speedrunlatam/gh.env}"
VOLUMES_DIR="${SL_VOLUMES_DIR:-/var/lib/pterodactyl/volumes}"
CONTAINER_UID="${SL_CONTAINER_UID:-999}"
CONTAINER_GID="${SL_CONTAINER_GID:-988}"

if [ "$(id -u)" != "0" ]; then
    echo "[cred-sync] correr como root (docker login + volúmenes)" >&2
    exit 1
fi

if [ ! -r "$ENV_FILE" ]; then
    echo "[cred-sync] falta $ENV_FILE; crearlo con GITHUB_TOKEN=..." >&2
    exit 1
fi

# shellcheck disable=SC1090
. "$ENV_FILE"

if [ -z "${GITHUB_TOKEN:-}" ]; then
    echo "[cred-sync] GITHUB_TOKEN vacio en $ENV_FILE" >&2
    exit 1
fi

GHCR_USER="${GHCR_USER:-ferecece}"

printf '%s' "$GITHUB_TOKEN" | docker login ghcr.io -u "$GHCR_USER" --password-stdin
echo "[cred-sync] docker login ghcr.io: ok"

synced=0
for vol in "$VOLUMES_DIR"/*/; do
    [ -d "${vol}.deploy" ] || continue
    target="${vol}.deploy/github.token"
    umask 177
    printf '%s' "$GITHUB_TOKEN" > "$target"
    chown "$CONTAINER_UID:$CONTAINER_GID" "$target"
    chmod 600 "$target"
    echo "[cred-sync] token sincronizado: $target"
    synced=$((synced + 1))
done

if [ "$synced" = "0" ]; then
    echo "[cred-sync] ningun volumen con .deploy/; nada que sincronizar"
fi

echo "[cred-sync] listo ($synced volumenes)"
