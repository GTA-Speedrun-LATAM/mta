# Engine: build desde el release de SA:O

El binario del server no se commitea. La imagen compila el **core** desde el
mismo **tag de release de San Andreas Online** que usa el cliente, y toma el
**net module** del asset público de ese tag (nunca del CDN de MTA).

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