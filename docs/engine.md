# Engine: build desde el fork

El binario del server ya no se commitea. La imagen lo construye desde el fork
`mtasa-neon` y lo instala en el volumen al hacer Reinstall.

## Fuente fijada

- `docker/engine/repo`: URL del fork.
- `docker/engine/commit`: commit exacto (no `main`).
- `docker/engine/patches/*.patch`: parches server-only aplicados en orden.

Hoy hay un patch: `0001-server-reload-command.patch`. Agrega el comando de
consola `reload <resource>`, que regenera `http-client-files` de un resource
parado sin arrancarlo. Es lo que permite sincronizar a R2 antes de que los
clientes descarguen.

## Build

`docker/Dockerfile` tiene dos stages:

1. `engine`: usa `ghcr.io/multitheftauto/mtasa-blue-build:latest`, clona el
   commit fijado, aplica los patches, escribe `Shared/build_overrides.h`
   (identidad Neon + `MTASA_SKIP_VERSION_CHECKS`) y corre
   `./linux-build.sh --arch=x64` + `utils/premake5 install_data`.
2. Runtime `debian:trixie-slim`: copia `mta-server64` y `x64/` a
   `/opt/mta-runtime/`.

`ENGINE_BUILD_NUMBER` lo pasa `docker.yml`: en un tag `v*` se deriva de la
versión (`v1.7.3` → `10703`); en `main`, del commit del engine
(`docker/engine/commit`), así es estable y no invalida la capa del engine en
commits que no lo tocan.

## Instalación en el volumen

- `install-server.sh` (Reinstall) copia `/opt/mta-runtime` al volumen.
- `entrypoint.sh` refresca el engine si el marker `.engine-version` no coincide
  con la imagen (arranque normal, local, o cambio de imagen).
- El agente de hot update nunca toca el engine.

## Cambiar el engine

1. Editar `docker/engine/commit` (o ajustar/agregar un patch).
2. Rebuild de la imagen y Reinstall.
3. Verificar `ldd` del binario, arranque, y que el comando/patch esperado
   exista.

Rollback: volver al commit/patch anterior y Reinstall con la imagen previa.

## Dependencias de runtime

El binario enlaza `libncursesw6`, `libz`, `libstdc++6` y, para `dbconmy.so`,
`libmysqlclient.so.21`. La imagen trae las tres primeras. `dbconmy` no se carga
si no se usa MySQL; si algún día se usa, hay que agregar el client lib.