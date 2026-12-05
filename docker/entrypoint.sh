#!/bin/bash
set -u

cd /home/container || exit 1

# Keep MTA's console in UTF-8 even if the panel injects an empty LANG. A
# non-ASCII byte under the C locale makes getwchar() fail forever and the
# console stops accepting commands until the process is restarted.
export LANG="${LANG:-C.UTF-8}"

mkdir -p /home/container/logs /home/container/ghosts_server/ghosts /home/container/.deploy

# The engine is built into the image. Refresh it in the volume when the image
# ships a different build; hot updates never replace it.
ENGINE_SRC=/opt/mta-runtime
if [ -x "$ENGINE_SRC/mta-server64" ]; then
    ENGINE_WANT="$(cat "$ENGINE_SRC/version" 2>/dev/null || true)"
    ENGINE_HAVE="$(cat /home/container/.engine-version 2>/dev/null || true)"
    if [ ! -x /home/container/mta-server64 ] || [ "$ENGINE_WANT" != "$ENGINE_HAVE" ]; then
        cp -a "$ENGINE_SRC/mta-server64" /home/container/mta-server64
        rm -rf /home/container/x64
        cp -a "$ENGINE_SRC/x64" /home/container/x64
        printf '%s\n' "$ENGINE_WANT" > /home/container/.engine-version
        echo "[entrypoint] engine updated to ${ENGINE_WANT:-unknown}"
    fi
fi

# Per-deployment secrets that must never be committed.
AUTOLOGIN_KEY="/home/container/mods/deathmatch/resources/[managers]/autologin/encryption_key.txt"
if [ -d "$(dirname "$AUTOLOGIN_KEY")" ] && [ ! -s "$AUTOLOGIN_KEY" ]; then
    openssl rand -hex 32 > "$AUTOLOGIN_KEY"
    chmod 600 "$AUTOLOGIN_KEY"
fi

# Generate mtaserver.conf from the template using the deployment environment.
SERVER_NAME="${SERVER_NAME:-Speedrun LATAM}"
OWNER_EMAIL="${OWNER_EMAIL:-}"
HTTP_DOWNLOAD_URL="${HTTP_DOWNLOAD_URL:-}"
SERVER_MAXPLAYERS="${SERVER_MAXPLAYERS:-70}"
SERVER_FPSLIMIT="${SERVER_FPSLIMIT:-300}"
SERVER_PASSWORD="${SERVER_PASSWORD:-}"
SERVER_DESCRIPTION="${SERVER_DESCRIPTION:-MTA Speedrun LATAM 2: Ahora es personal.}"
SERVER_LANGUAGES="${SERVER_LANGUAGES:-es}"
SERVER_TAGS="${SERVER_TAGS:-racing,fun,speedrun,latam}"
SERVER_WEBSITE="${SERVER_WEBSITE:-}"
SERVER_DISCORD="${SERVER_DISCORD:-}"
SERVER_MIN_CLIENT="${SERVER_MIN_CLIENT:-}"
SERVER_RECOMMENDED_CLIENT="${SERVER_RECOMMENDED_CLIENT:-}"
SERVER_ASE="${SERVER_ASE:-1}"
SERVER_VOICE="${SERVER_VOICE:-0}"
HTTP_DOS_EXCLUDE="${HTTP_DOS_EXCLUDE:-127.0.0.1}"
DISCORD_APP_ID="${DISCORD_APP_ID:-}"
PUBLIC_HOST="${PUBLIC_HOST:-}"
SERVER_DOWNLOAD_PORT="${SERVER_DOWNLOAD_PORT:-22005}"
DOWNLOAD_BACKEND="${DOWNLOAD_BACKEND:-nginx}"

# Nginx serves thousands of small files; the default soft limit is too low.
ulimit -n 65536 2>/dev/null || true

mkdir -p /home/container/logs \
    /home/container/mods/deathmatch/resource-cache/http-client-files

CONF="/home/container/mods/deathmatch/mtaserver.conf"
TEMPLATE="/home/container/mods/deathmatch/speedrun.conf.template"
if [ -f "$TEMPLATE" ]; then
    export SERVER_NAME OWNER_EMAIL HTTP_DOWNLOAD_URL SERVER_MAXPLAYERS SERVER_FPSLIMIT
    export SERVER_PASSWORD SERVER_DESCRIPTION SERVER_LANGUAGES SERVER_TAGS SERVER_WEBSITE SERVER_DISCORD SERVER_MIN_CLIENT SERVER_RECOMMENDED_CLIENT SERVER_ASE SERVER_VOICE HTTP_DOS_EXCLUDE DISCORD_APP_ID PUBLIC_HOST
    export MTA_CHECK_DUPLICATE_SERIALS
    python3 - "$TEMPLATE" "$CONF" <<'PY'
import os
import re
import sys
from xml.sax.saxutils import escape

source, target = sys.argv[1], sys.argv[2]
text = open(source, encoding="utf-8").read()

keys = [
    "SERVER_NAME",
    "OWNER_EMAIL",
    "HTTP_DOWNLOAD_URL",
    "SERVER_MAXPLAYERS",
    "SERVER_FPSLIMIT",
    "SERVER_PASSWORD",
    "SERVER_DESCRIPTION",
    "SERVER_LANGUAGES",
    "SERVER_TAGS",
    "SERVER_WEBSITE",
    "SERVER_DISCORD",
    "SERVER_MIN_CLIENT",
    "SERVER_RECOMMENDED_CLIENT",
    "SERVER_ASE",
    "SERVER_VOICE",
    "HTTP_DOS_EXCLUDE",
    "DISCORD_APP_ID",
    "PUBLIC_HOST",
]
# One pass: a value containing {{...}} is never expanded again. Quotes are
# escaped too because some values land in attributes.
text = re.sub(
    r"\{\{(\w+)\}\}",
    lambda m: escape(os.environ.get(m[1], ""), {'"': "&quot;"}) if m[1] in keys else m[0],
    text,
)

# Dev-only: allow duplicate serials when MTA_CHECK_DUPLICATE_SERIALS is set
# (compose/console.sh). Production leaves it unset, so MTA keeps its default.
check_serials = os.environ.get("MTA_CHECK_DUPLICATE_SERIALS", "").strip()
if check_serials:
    text = text.replace(
        "<config>",
        "<config>\n    <check_duplicate_serials>"
        + escape(check_serials)
        + "</check_duplicate_serials>",
        1,
    )

open(target, "w", encoding="utf-8").write(text)
PY
fi

# Nginx serves only resource downloads in local/nginx mode. In r2 mode the
# agent syncs http-client-files to the bucket and nginx stays off. MTA keeps
# its HTTP server internal (STARTUP uses --httpport 22007) for webadmin and
# web resources either way.
NGINX_TEMPLATE="/opt/nginx/nginx.conf.template"
NGINX_CONF="/home/container/logs/nginx.conf"
if [ "$DOWNLOAD_BACKEND" = "r2" ]; then
    echo "[entrypoint] downloads from r2; nginx disabled"
elif [ -f "$NGINX_TEMPLATE" ] && command -v nginx >/dev/null 2>&1; then
    SERVER_DOWNLOAD_PORT="$SERVER_DOWNLOAD_PORT" python3 - "$NGINX_TEMPLATE" "$NGINX_CONF" <<'PY'
import os
import sys

source, target = sys.argv[1], sys.argv[2]
text = open(source, encoding="utf-8").read()
text = text.replace("{{SERVER_DOWNLOAD_PORT}}", os.environ.get("SERVER_DOWNLOAD_PORT", "22005"))
open(target, "w", encoding="utf-8").write(text)
PY
    if ! nginx -c "$NGINX_CONF" 2>>/home/container/logs/nginx-error.log; then
        echo "[entrypoint] nginx failed to start; resource downloads will fail" >&2
    fi
fi

# Start the ghost API inside the same container.
if [ -f /opt/ghosts_server/main.py ]; then
    (
        cd /opt/ghosts_server || exit 0
        # Los ghosts viven en subcarpetas por MD5; mueve los que sigan sueltos.
        if ! /opt/ghosts-venv/bin/python migrate_ghosts.py /home/container/ghosts_server/ghosts \
            >>/home/container/logs/ghosts.log 2>&1; then
            echo "[entrypoint] ghost migration failed; ghost API not started (see logs/ghosts.log)" \
                | tee -a /home/container/logs/ghosts.log >&2
            exit 1
        fi
        GHOSTS_DIR=/home/container/ghosts_server/ghosts \
            /opt/ghosts-venv/bin/gunicorn --bind 127.0.0.1:5000 --workers 2 main:app \
            >>/home/container/logs/ghosts.log 2>&1
    ) &
fi

# Record the boot id so the update agent can distinguish a fresh boot from
# a supervisor restart inside the same container.
printf '%s-%s\n' "$(date +%s%N)" "$$" > /home/container/.deploy/boot_id

# Start the update agent.  It is idle until the panel writes a request.
if [ "${DEPLOY_AGENT:-1}" = "1" ]; then
    export PYTHONPATH="/opt${PYTHONPATH:+:$PYTHONPATH}"
    (
        while true; do
            PYTHONUNBUFFERED=1 python3 -m deploy_agent
            rc=$?
            if [ "$rc" -eq 0 ]; then
                sleep 30
            else
                sleep 5
            fi
        done
    ) &
    echo "[entrypoint] update agent started"
fi

STARTUP="${STARTUP:-./mta-server64 --port 22003 --httpport 22007 -n}"
MODIFIED_STARTUP=$(printf '%s' "$STARTUP" | sed -e 's/{{/${/g' -e 's/}}/}/g')

echo ":/home/container$ $MODIFIED_STARTUP"
exec bash -c "$MODIFIED_STARTUP"
