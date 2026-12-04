# Desarrollo local

## Requisitos

- Docker y Docker Compose.
- Git.
- Acceso al repo (es privado) y a la imagen que publica el CI.

## La imagen se pullea, no se buildea

La imagen ya trae el engine, nginx, el server de ghosts y el agente de deploy.
Para desarrollar resources o mapas **no hay que compilar nada**: `compose.yaml`
usa la imagen publicada y la baja la primera vez.

| Quiero | Comando |
| --- | --- |
| Desarrollar resources / arrancar el server | `./scripts/console.sh` |
| Actualizar la imagen publicada | `docker compose pull` |
| Tocar `docker/**` o el engine | `docker compose -f compose.yaml -f compose.build.yaml build` |

El build completo (compila el engine desde un commit fijo de MTA) vive en
`compose.build.yaml` y es solo para quien cambia la imagen. Un `up` normal
nunca compila.

## Primer arranque

La imagen está en GHCR como package privado, así que hay que autenticarse una
sola vez. Con `gh`:

```bash
gh auth refresh -h github.com -s read:packages
gh auth token | docker login ghcr.io -u "$(gh api user -q .login)" --password-stdin
```

Alternativa: un PAT con scope `read:packages`.

Después:

```bash
cp .env.example .env
./scripts/console.sh
```

`console.sh` levanta el server (pulleando la imagen si falta) y te deja escribir
en la consola. No hace falta correr `docker compose up` antes.

En el primer arranque el entrypoint copia el engine de la imagen a `./server`
(`mta-server64`, `x64/` y `.engine-version`). Esos archivos son gitignored.

## Comandos

| Quiero | Comando |
| --- | --- |
| Arrancar y escribir en la consola | `./scripts/console.sh` |
| Arrancar en segundo plano, sin consola | `docker compose up -d` |
| Entrar a la consola de un server ya corriendo | `./scripts/console.sh` |
| Ver logs en vivo | `docker compose logs -f server` |
| Apagar | `docker compose down` |

`docker compose up` sirve para ver logs, pero **no** deja escribir comandos.

## Consola del server

```bash
./scripts/console.sh
```

Si el server ya está corriendo, el script no lo reinicia: solo se adjunta.

Ejemplos:

```text
say hola
start editor
shutdown
```

Para salir de la consola sin apagar el server: `Ctrl-P` y después `Ctrl-Q`.
No uses `Ctrl-C`.

Fallback si `docker compose attach` no existe:

```bash
docker attach $(docker compose ps -q server)
```

Si el attach no toma input, recreá el contenedor:

```bash
docker compose up -d --force-recreate
```

## Editar mapas y resources

Todo lo que va al server vive en:

```text
server/mods/deathmatch/resources/
```

Ese directorio es un bind mount (`./server:/home/container`), así que un
resource nuevo o editado **no requiere rebuild de la imagen ni restart del
contenedor**. Alcanza con recargarlo desde la consola:

```text
refresh
start mi-resource
restart mi-resource
```

`restart` vuelve a leer los archivos del resource. `refresh` reescanea la
carpeta de resources cuando agregaste uno nuevo.

Los mapas nuevos van dentro de la carpeta de categoría correspondiente, por
ejemplo:

```text
server/mods/deathmatch/resources/[maps]/[R]/MiMapa/
```

El comando `reload` del engine lo usa el agente de deploy en producción; en
local no hace falta (y no es la vía para recargar resources).

Después de agregar un resource o mapa:

```bash
git add server/mods/deathmatch/resources
git commit -m "Add map ..."
git push
```

### Imágenes empaquetadas en una hoja

El join de MTA cuesta por **archivo**, no por peso: por eso algunos resources
declaran una sola imagen (`icons/sheet.png`) en lugar de decenas de PNG sueltos.
Las imágenes originales quedan en el repo como fuente, pero **no** se declaran
en el `meta.xml`, así que no se descargan.

Para reemplazar un icono (por ejemplo uno de `killmessages`):

```bash
# 1. reemplazá la fuente (mismo alto; idealmente mismo ancho)
cp mi_headshot.png "server/mods/deathmatch/resources/[gameplay]/killmessages/icons/headshot.png"

# 2. regenerá la hoja y el índice
python3 scripts/sprite_sheet.py build killmessages

# 3. commiteá todo
git add "server/mods/deathmatch/resources/[gameplay]/killmessages"
```

`build` necesita ImageMagick (`magick` o `convert`). Si te olvidás de regenerar,
`python3 scripts/sprite_sheet.py check killmessages` (y el CI) lo detecta
comparando los `sha256` de las fuentes contra `icons/sheet.manifest.json`.

Si el PNG nuevo cambia de ancho, revisá además `iconWidths` en
`killmessages/definitions.lua`: el HUD no consulta el tamaño en runtime.

### Probar el bundle de scripts de cliente

El release empaqueta los scripts de cliente de cada resource en un solo archivo
compilado (`compiled/client_bundle.lua`). Para probarlo sin tocar `./server`:

```bash
# 1. generar un árbol con los bundles (no modifica el working tree)
python3 scripts/bundle_scripts.py --out build/bundled

# 2. sólo un resource (recomendado para el primer spike)
python3 scripts/bundle_scripts.py --out build/bundled --only parachute

# 3. levantar el server contra ese árbol
SERVER_DIR=./build/bundled docker compose up
```

`build/` está en `.gitignore`. Los fuentes no se borran: el `meta.xml` deja de
declararlos y el cliente sólo descarga el bundle. Los errores en runtime
apuntan al bundle; para ubicarlos, buscá el marcador `-- #src: <archivo>` más
cercano (el bundle sin compilar se puede generar con `--no-compile`).

Si el compilador falla, el script sale con error: nunca deja un bundle en
fuente. El binario oficial (`scripts/bin/luac_mta`) está fijado por sha256 en
`scripts/bundle_scripts.py`.

Dos límites conocidos:

- **Compilación**: este engine no ejecuta el formato ofuscado de MTA
  (`luac_mta -e/-e2/-e3`, header `1c4d7662`): el script se descarga y no corre,
  sin log. Por eso el default es `--level s` (bytecode plano, sin nombres de
  locales ni líneas). Se puede probar otro nivel con `--level 1|2|3`.
- **Tamaño**: arriba de `MAX_BUNDLE_BYTES` (1 MiB) el compilador deja de
  funcionar (consulta a su servidor de verificación y devuelve 413). Los
  resources que se pasan se saltean y conservan sus scripts originales; hoy es
  sólo `[gameplay]/traffic` (17 MB).

## Trabajar sobre la imagen

Solo si cambiaste `docker/**` (Dockerfile, entrypoint, agente, engine) o
`docker/engine/**`:

```bash
docker compose -f compose.yaml -f compose.build.yaml build
docker compose -f compose.yaml -f compose.build.yaml up -d
./scripts/console.sh
```

El build compila MTA 1.6 (o 1.7 con `MTA_VERSION=1.7`) desde el commit fijado
en `docker/engine/`; tarda bastante. Detalle en [engine.md](engine.md).
Cuando la imagen cambia su versión de engine, el entrypoint reemplaza
`./server/mta-server64` y `./server/x64/` en el siguiente arranque.

## Archivos que no se commitean

- DB de runtime.
- logs.
- resource-cache.
- keys.
- encryption_key.txt de autologin.
- ghosts.
- backups.
- mtaserver.conf generado.
- el engine copiado a `server/` (`mta-server64`, `x64/`, `.engine-version`).

`mtaserver.conf` se genera al arrancar desde `speedrun.conf.template` usando las variables de entorno.

## Descargas con nginx

Las descargas de resources las sirve nginx desde:

```text
home/container/mods/deathmatch/resource-cache/http-client-files
```

MTA mantiene su HTTP interno en `22007` solo para webadmin y web resources. No
se publica.

Probar una descarga:

```bash
curl -I http://127.0.0.1:22005/1Posibilidad/drawdistance.lua
```

Ver gzip:

```bash
curl -s -H 'Accept-Encoding: gzip' -D- \
  http://127.0.0.1:22005/1Posibilidad/drawdistance.lua -o /dev/null
```

Si el cliente corre en otra máquina de la LAN, `HTTP_DOWNLOAD_URL` tiene que
apuntar a la IP de tu máquina (`http://<ip-lan>:22005`), no a `127.0.0.1`.

Para estimar cuánto descargaría un jugador con un mapa custom (modelos `.dff`,
`.txd`, `.col`), incluida la compresión gzip de los tipos comprimibles:

```bash
./scripts/map-cost.py <ruta-del-mapa>
```

Detalle de qué mide y qué no: `docs/map-cost.md`.

## Variables

`SERVER_NAME`, `SERVER_MAXPLAYERS`, `SERVER_FPSLIMIT`, `SERVER_DOWNLOAD_PORT`,
`OWNER_EMAIL` y `HTTP_DOWNLOAD_URL` se aplican al generar `mtaserver.conf`.

`DOWNLOAD_BACKEND=nginx` (default local) sirve las descargas con el nginx del
contenedor; `HTTP_DOWNLOAD_URL` apunta a `http://127.0.0.1:22005`. En producción
`DOWNLOAD_BACKEND=r2`, nginx no arranca y el agente sincroniza
`http-client-files` a R2; `HTTP_DOWNLOAD_URL` apunta al host del bucket. Detalle:
`docs/r2.md`.

`SPEEDRUN_IMAGE` sobreescribe la imagen de `compose.yaml` (por ejemplo para
probar una build puntual). Sin valor, usa `:latest`.

## Problemas comunes

- **`unauthorized` al pullear**: falta el `docker login ghcr.io` o el usuario no
  tiene acceso al repo/package.
- **`Bad version` al conectar**: el engine de la imagen no coincide con el
  cliente. Actualizá con `docker compose pull` y volvé a arrancar; verificá
  `cat server/.engine-version`.
- **La imagen no se actualiza**: `pull_policy: missing` no vuelve a bajar una
  imagen que ya existe. Corré `docker compose pull` y después `up -d`.
- **La consola no toma input**: recreá el contenedor con
  `docker compose up -d --force-recreate` y volvé a adjuntar.