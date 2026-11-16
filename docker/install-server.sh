#!/bin/bash
set -euo pipefail

TARGET="${1:-/mnt/server}"
REPO="${DEPLOY_ALLOWED_REPO:-${GITHUB_REPOSITORY:-GTA-Speedrun-LATAM/speedrunlatam}}"
URL="${SERVER_TEMPLATE_URL:-https://github.com/${REPO}/releases/latest/download/server-template.tar.gz}"
# Wings mounts a 100MB tmpfs on /tmp. That is enough for the compressed
# template but not for the extracted server, so stage on the container's
# writable layer instead.
TMP="$(mktemp -d "${TMPDIR:-/var/tmp}/speedrunlatam-install.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TARGET"

echo "[install] repository: $REPO"
echo "[install] template: $URL"
echo "[install] target: $TARGET"

CURL_ARGS=(-fL --retry 3 --retry-delay 2)
# En el homelab el token vive en .deploy/github.token del volumen (lo escribe
# sl-cred-sync.sh). El volumen persiste entre reinstalls, asi que el archivo
# esta disponible incluso cuando no hay variable de entorno.
if [ -z "${GITHUB_TOKEN:-}" ] && [ -n "${TARGET:-}" ] && [ -f "$TARGET/.deploy/github.token" ]; then
    GITHUB_TOKEN="$(tr -d '[:space:]' < "$TARGET/.deploy/github.token")"
    export GITHUB_TOKEN
fi
if [ -n "${GITHUB_TOKEN:-}" ]; then
    CURL_ARGS+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
fi

if [ -n "${GITHUB_TOKEN:-}" ]; then
    # Repos privados: browser_download_url responde 404 aunque el PAT sea
    # valido; resolver el asset por la API (octet-stream). SERVER_TEMPLATE_URL
    # sigue siendo respetado: si la URL trae tag, se pide ese release.
    TAG_PART=$(printf '%s' "$URL" | sed -n 's#.*/releases/download/\([^/]*\)/.*#\1#p' || true)
    if [ -n "$TAG_PART" ]; then
        REL_JSON=$(curl "${CURL_ARGS[@]}" -sS "https://api.github.com/repos/${REPO}/releases/tags/${TAG_PART}")
    else
        REL_JSON=$(curl "${CURL_ARGS[@]}" -sS "https://api.github.com/repos/${REPO}/releases/latest")
    fi
    ASSET_ID=$(printf '%s' "$REL_JSON" | python3 -c '
import json, sys

try:
    data = json.load(sys.stdin)
    ids = [a["id"] for a in data.get("assets", []) if a.get("name") == "server-template.tar.gz"]
    print(ids[0] if ids else "")
except (ValueError, OSError, KeyError):
    print("")
')
    if [ -z "$ASSET_ID" ]; then
        echo "[install] asset server-template.tar.gz not found via API" >&2
        exit 1
    fi
    curl "${CURL_ARGS[@]}" -H "Accept: application/octet-stream" \
        "https://api.github.com/repos/${REPO}/releases/assets/${ASSET_ID}" \
        -o "$TMP/server-template.tar.gz"
    TEMPLATE_TAG=$(printf '%s' "$REL_JSON" | python3 -c '
import json, sys

try:
    print(json.load(sys.stdin).get("tag_name") or "")
except (ValueError, OSError):
    print("")
' 2>/dev/null || true)
else
    curl "${CURL_ARGS[@]}" "$URL" -o "$TMP/server-template.tar.gz"
fi
mkdir -p "$TMP/new"
tar -xzf "$TMP/server-template.tar.gz" -C "$TMP/new"

if [ -d "$TMP/new/server" ]; then
    SRC="$TMP/new/server"
else
    SRC="$TMP/new"
fi

# The engine no longer ships in the release template: the image provides it.
if [ ! -x /opt/mta-runtime/mta-server64 ]; then
    echo "[install] image is missing /opt/mta-runtime/mta-server64" >&2
    exit 1
fi

BACKUP=""
if [ -f "$TARGET/mta-server64" ]; then
    BACKUP="$TARGET/backups/pre-update-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP"
    echo "[install] backup: $BACKUP"

    copy_item() {
        local rel="$1"
        if [ -e "$TARGET/$rel" ]; then
            mkdir -p "$BACKUP/$(dirname "$rel")"
            cp -a "$TARGET/$rel" "$BACKUP/$rel"
        fi
    }

    for item in \
        mods/deathmatch/registry.db \
        mods/deathmatch/internal.db \
        mods/deathmatch/settings.xml \
        mods/deathmatch/acl.xml \
        mods/deathmatch/banlist.xml \
        mods/deathmatch/server-id.keys \
        mods/deathmatch/neon-identity.keys \
        mods/deathmatch/databases \
        mods/deathmatch/resources/[managers]/autologin/encryption_key.txt \
        mods/deathmatch/resources/[gamemodes]/[race]/[addons]/race_ghost/ghosts \
        ghosts_server/ghosts; do
        copy_item "$item"
    done
fi

# Managed files are replaced. Runtime data and per-deployment secrets stay.
# The shared exclude file is baked into the image and also used by the
# hot-update agent. On a fresh install acl.xml/settings.xml do not exist yet,
# so they must come from the template. On updates they are preserved.
EXCLUDES_FILE="/opt/sync-excludes.txt"
if [ ! -f "$EXCLUDES_FILE" ]; then
    echo "[install] missing $EXCLUDES_FILE" >&2
    exit 1
fi
# The engine is owned by the image, not by the template, so rsync must not
# delete it. It is copied right after the sync.
RSYNC_EXCLUDES=(--exclude-from="$EXCLUDES_FILE" --exclude='/mta-server64' --exclude='/x64/')

if [ -f "$TARGET/mods/deathmatch/acl.xml" ]; then
    RSYNC_EXCLUDES+=(
        --exclude='/mods/deathmatch/acl.xml'
        --exclude='/mods/deathmatch/settings.xml'
    )
fi

rsync -a --delete "${RSYNC_EXCLUDES[@]}" "$SRC/" "$TARGET/"

# Install the engine built into this image. Reinstall is what changes the
# engine; hot updates never touch it.
cp -a /opt/mta-runtime/mta-server64 "$TARGET/mta-server64"
rm -rf "$TARGET/x64"
cp -a /opt/mta-runtime/x64 "$TARGET/x64"
cp -a /opt/mta-runtime/version "$TARGET/.engine-version"
chmod +x "$TARGET/mta-server64"
echo "[install] engine: $(cat /opt/mta-runtime/version 2>/dev/null || echo unknown)"

mkdir -p "$TARGET/ghosts_server/ghosts" "$TARGET/logs"
mkdir -p "$TARGET/mods/deathmatch/resources/[gamemodes]/[race]/[addons]/race_ghost/ghosts"
mkdir -p "$TARGET/.deploy"

# Record which release was installed. The agent uses this marker to reconcile
# its current tag after a Reinstall. Old templates do not carry version.json,
# so fall back to resolving the tag from the release URL redirect.
TEMPLATE_TAG=""
if [ -f "$SRC/version.json" ]; then
    TEMPLATE_TAG=$(python3 - "$SRC/version.json" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        print(json.load(handle).get("tag") or "")
except (OSError, ValueError):
    print("")
PY
)
fi
if [ -z "$TEMPLATE_TAG" ]; then
    # A tag-specific URL already contains the tag.
    TEMPLATE_TAG=$(printf '%s' "$URL" | sed -n 's#.*/releases/download/\([^/]*\)/.*#\1#p' || true)
fi
if [ -z "$TEMPLATE_TAG" ]; then
    # "latest" redirects to a signed asset URL that does not contain the tag.
    # Ask the GitHub API for the latest non-prerelease tag instead.
    API_JSON=$(curl "${CURL_ARGS[@]}" -sS "https://api.github.com/repos/${REPO}/releases/latest" 2>/dev/null || true)
    TEMPLATE_TAG=$(printf '%s' "$API_JSON" | python3 -c '
import json
import sys

try:
    data = json.load(sys.stdin)
    print(data.get("tag_name") or "")
except (ValueError, OSError):
    print("")
' 2>/dev/null || true)
fi
if [ -z "$TEMPLATE_TAG" ]; then
    EFFECTIVE_URL=$(curl "${CURL_ARGS[@]}" -sIL -o /dev/null -w '%{url_effective}' "$URL" 2>/dev/null || true)
    TEMPLATE_TAG=$(printf '%s' "$EFFECTIVE_URL" | sed -n 's#.*/releases/download/\([^/]*\)/.*#\1#p' || true)
fi
if [ -z "$TEMPLATE_TAG" ]; then
    TEMPLATE_TAG="unknown"
fi

python3 - "$TARGET/.deploy/installed.json" "$TEMPLATE_TAG" "$URL" <<'PY'
import json
import sys
from datetime import datetime, timezone

target, tag, url = sys.argv[1], sys.argv[2], sys.argv[3]
payload = {
    "schema": 1,
    "tag": tag,
    "source": "install",
    "template_url": url,
    "installed_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
}
with open(target, "w", encoding="utf-8") as handle:
    json.dump(payload, handle, indent=2, sort_keys=True)
    handle.write("\n")
PY

echo "[install] installed tag: $TEMPLATE_TAG"

if [ "$(id -u)" = "0" ]; then
    chown -R "${PUID:-999}:${PGID:-988}" "$TARGET"
fi

echo "[install] done"
