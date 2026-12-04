# Engine: MTA:SA compilado desde el código oficial

El binario del server no se commitea. La imagen compila el **core** desde un
commit fijo de [mtasa-blue](https://github.com/multitheftauto/mtasa-blue) y
descarga el **net module** oficial, verificado por checksum. Se publican dos
imágenes: 1.6 (default) y 1.7.

## ¿Por qué compilamos?

El build oficial no trae el comando de consola `reload`, y sin él el deploy no
puede publicar el cache HTTP sin cortar el server:

```text
stop <resource>  →  apply files  →  reload <resource>  →  sync a R2  →  start <resource>
```

`reload` regenera `mods/deathmatch/resource-cache/http-client-files` con el
resource **parado**, así los archivos están en R2 antes de que vuelva a correr.
Ver [cd.md](cd.md).

## Fuente

| Archivo en `docker/engine/` | Contenido |
| --- | --- |
| `repo` | repositorio de origen |
| `patches/*.patch` | parches comunes (`reload`) |
| `<versión>/ref` | commit a compilar |
| `<versión>/build` | build number |
| `<versión>/version-type` | `MTASA_VERSION_TYPE`; debe coincidir con `net.so` |
| `<versión>/net-url`, `<versión>/net-sha256` | net module y su checksum |
| `<versión>/patches/` | parches propios de esa versión |

| Versión | Build | Tipo |
| --- | --- | --- |
| 1.6 | 24159 | release |
| 1.7 (nightly) | 27003 | untested |

Variables de repositorio (Settings > Variables) que sobreescriben los archivos:
`MTA16_BUILD_REF`, `MTA16_BUILD_NUMBER`, `MTA16_NET_SHA256` y sus equivalentes
`MTA17_*`.

## Build

```bash
docker compose -f compose.yaml -f compose.build.yaml build                    # 1.6
MTA_VERSION=1.7 SPEEDRUN_IMAGE=ghcr.io/gta-speedrun-latam/mta:1.7 \
  docker compose -f compose.yaml -f compose.build.yaml build                  # 1.7
```

Para confirmar que el parche quedó en la imagen:

```bash
docker run --rm --entrypoint sh ghcr.io/gta-speedrun-latam/mta:1.6 \
  -c "grep -a -o 'reload: Resource .* reloaded' /opt/mta-runtime/x64/deathmatch.so"
```

## Instalación en el volumen

- `install-server.sh` (Reinstall) copia `/opt/mta-runtime` al volumen.
- `entrypoint.sh` refresca el engine si el marker `.engine-version` no coincide
  con la imagen.
- El agente de hot update nunca toca el engine.
- La plantilla de configuración es `speedrun.conf.template`. No usar el nombre
  de plantilla propio de MTA (`mtaserver.conf` + `.template`): el server borra
  ese archivo después de leerlo.

## Actualizar de build

El `net.so` del CDN no está versionado: cuando MTA publica uno nuevo, el
checksum deja de coincidir y el build falla a propósito.

1. Actualizar `ref`, `build` y `net-sha256` de la versión (y `version-type` si
   el server rechaza el módulo).
2. Rebuild de la imagen y Reinstall.
3. Verificar que un cliente conecta.

Rollback: volver a los valores anteriores o usar la imagen previa y Reinstall.
