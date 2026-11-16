# Engine: build desde el release de SA:O

El binario del server no se commitea. La imagen compila el **core** desde el
mismo **tag de release de San Andreas Online** que usa el cliente, y toma el
**net module** del asset público de ese tag (nunca del CDN de MTA).

## ¿Por qué compilamos si SA:O ya publica builds?

Porque el asset oficial resuelve el 99% del problema, pero **no trae el comando
de consola `reload`**, y sin ese comando el deploy de resources no puede
publicar el cache HTTP sin cortar el server.

El flujo de producción (ver [cd.md](cd.md)) es:

```text
stop <resource>  →  apply files  →  reload <resource>  →  sync a R2  →  start <resource>
```

`reload` regenera `mods/deathmatch/resource-cache/http-client-files` con el
resource **parado**, sin arrancarlo y sin avisar a los clientes. Eso permite
subir a R2 exactamente los bytes nuevos **antes** de que el resource vuelva a
estar running, y el cliente nunca pide un archivo que todavía no está en el
bucket (ni recibe uno viejo con CRC distinto).

Sin `reload`, para regenerar el cache de un resource parado solo quedan dos
caminos, y ninguno sirve:

| Alternativa | Problema |
| --- | --- |
| Arrancar el resource para que genere el cache | Vuelve a estar running antes de que R2 tenga los archivos; los clientes pueden descargar la versión vieja o un 404 |
| Reiniciar el proceso del server | Corta a todos los jugadores; el hot deploy deja de ser hot |

El comando vive en `deathmatch.so` (`CConsoleCommands`), o sea código compilado:
no se le puede inyectar a un binario ya publicado. Por eso compilamos.

### Qué compilamos exactamente

- **La misma fuente**: el tag del release que usa el cliente, no `main`.
- **El mismo build number**: `MTASA_VERSION_BUILD` del release.
- **Un solo parche server-only**: `docker/engine/patches/` agrega `reload`.
  No toca gameplay, protocolo ni nada que vea el cliente.
- **El `net.so` del asset**: `install_data` baja el net module del CDN de MTA,
  que no es el de SA:O; el Dockerfile lo reemplaza por el del asset del tag.

El resultado se comporta como el build oficial más un comando de consola.

### Por qué no buildear desde `main`

`main` avanza y deja de coincidir con el build que tienen los clientes. El
handshake compara la versión del módulo de red: si el server sale de un commit
posterior, el cliente ve `Bad version` (nos pasó con cliente `41E6` contra un
server `41E7`). Compilar el tag publicado evita esa deriva y hace que el binario
sea reproducible.

### Cuándo se podría dejar de compilar

Si un release de SA:O incluyera `reload` (o un comando equivalente para
regenerar `http-client-files` de un resource parado), el Dockerfile podría
copiar el asset tal cual y saltarse el build. Hasta entonces, compilar el tag es
la única forma de tener esa pieza sin renunciar al resto del build oficial.

### Qué no hacemos

- No mantenemos un fork con cambios propios: los parches son server-only y
  mínimos.
- No usamos `net.so` del CDN de MTA ni de otro release.
- No buildeamos desde un commit suelto de `main`.

## Fuente

- `docker/engine/repo`: `https://github.com/Dryxio/san-andreas-online.git`
- `docker/engine/ref`: tag del release (default `neon-2026.10.29.189`).
- `docker/engine/build`: build number de ese release (default `189`).
- `docker/engine/patches/*.patch`: parches server-only (hoy `reload`).

Variables de repositorio (Settings > Variables) que sobreescriben los
archivos:

| Variable | Default | Uso |
| --- | --- | --- |
| `SAO_BUILD_REF` | `neon-2026.10.29.189` | tag del release a compilar |
| `SAO_BUILD_NUMBER` | `189` | build number de ese release |

El asset `MTA-Neon-Linux-Server-x64.tar.gz` del tag es público: no hay token
ni artifact privado.

## Build

1. Clona el tag, aplica los parches.
2. Escribe `Shared/build_overrides.h` con `MTASA_VERSION_BUILD` = el build.
3. Compila (`linux-build.sh`) + `install_data`.
4. Reemplaza `Bin/server/x64/net.so`/`net_d.so` con los del asset del tag.
5. `strip` y copia `mta-server64` + `x64/` a `/opt/mta-runtime`.

Para confirmar que el parche quedó en la imagen:

```bash
docker run --rm --entrypoint sh ghcr.io/gta-speedrun-latam/speedrunlatam:latest \
  -c "grep -a -o 'reload: Resource .* reloaded' /opt/mta-runtime/x64/deathmatch.so"
```

El cache es **local en el runner** (`DOCKER_CACHE_DIR`, default
`/opt/actions-runner/_work/docker-cache`). Cambiar `SAO_BUILD_REF`,
`SAO_BUILD_NUMBER`, los parches o el Dockerfile invalida solo la etapa del
engine. Las imágenes base están pinneadas por digest (`BUILD_BASE_IMAGE`,
`RUNTIME_BASE_IMAGE`), también configurables por variable.

## Assets del release 189

| Artefacto | SHA256 | Bytes |
| --- | --- | --- |
| `mta-server64` | `86c0fee3...` | 18.880 |
| `x64/net.so` | `0ec49b72...` | 5.759.776 |
| `x64/core.so` | `67691696...` | 373.656 |
| `x64/deathmatch.so` | `410a9afd...` | 14.881.024 |

El cliente `1.7.0-5.00189` (hex 41E6) corresponde a este release. La imagen
compila ese tag con el patch `reload`, así que agrega el comando sin cambiar
la identidad del engine.

## Instalación en el volumen

- `install-server.sh` (Reinstall) copia `/opt/mta-runtime` al volumen.
- `entrypoint.sh` refresca el engine si el marker `.engine-version` no coincide
  con la imagen.
- El agente de hot update nunca toca el engine.

El desarrollo local de resources usa la imagen publicada (pull), así que no
compila el engine ni necesita el patch `reload`, que es del agente de deploy.
Detalle en [development.md](development.md).

## Cambiar el engine

1. Setear `SAO_BUILD_REF` / `SAO_BUILD_NUMBER` al nuevo tag/build (o editar los
   archivos).
2. Rebuild de la imagen y Reinstall.
3. Verificar que el cliente conecta y que el comando/patch esperado existe.

Rollback: volver al tag/build anterior y Reinstall con la imagen previa.