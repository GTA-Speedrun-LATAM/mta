# Estimar el peso de descarga de un mapa

`scripts/map-cost.py` responde una pregunta concreta antes de convertir un pack
de modelos en un resource de MTA: **¿cuántos datos tendría que descargar un
jugador para entrar, y cuánto ahorra la compresión de nginx?**

El punto de partida es la carpeta tal como se descarga de un sitio de mods:
archivos `.dff`, `.txd`, `.col`, sonidos y documentación. La herramienta no
necesita que el mapa haya pasado por el editor y no lee `meta.xml`.

Solo informa números. No decide si un mapa es viable ni compara contra un
límite: eso queda a criterio de quien evalúa.

## Uso

```bash
./scripts/map-cost.py CadenceIsland
./scripts/map-cost.py CadenceIsland --json
./scripts/map-cost.py CadenceIsland --exclude "*.mp3" --exclude "*.txt"
./scripts/map-cost.py CadenceIsland --overhead 400 --speed 5 --speed 20 --top 20
```

| Opción | Valor por defecto | Qué hace |
| --- | --- | --- |
| `RUTA` | — | carpeta con los archivos del mapa |
| `--json` | desactivado | devuelve JSON en lugar de la tabla |
| `--nginx-conf` | `docker/nginx/nginx.conf.template` | archivo del que se leen los parámetros de compresión |
| `--exclude PATRÓN` | ninguno | omite archivos que coincidan (se puede repetir; compara la ruta y el nombre) |
| `--overhead BYTES` | `300` | bytes de encabezados HTTP que se suman por cada archivo |
| `--speed MBPS` | `10 25 50` | velocidades de conexión para estimar el tiempo (se puede repetir) |
| `--top N` | `10` | cuántos archivos grandes se listan |

Códigos de salida: `0` si todo salió bien, `1` si la ruta no existe o no es una
carpeta, `2` si los argumentos son inválidos. Nunca dependen del tamaño del
mapa.

## Qué cuenta

Se recorre la carpeta completa y **se cuenta todo**. La herramienta no descarta
archivos por su cuenta: los agrupa por extensión (`models`, `textures`,
`collision`, `audio`, `scripts`, `other`) para que la documentación o los
`.ide`/`.ipl` queden visibles en `other` en lugar de desaparecer.

La única forma de dejar archivos afuera es `--exclude`, y el reporte indica
cuántos archivos y cuántos bytes quedaron excluidos.

Si un archivo o una carpeta no se pueden leer por permisos, aparecen en la
línea `skipped` y el análisis continúa. No se interrumpe ni se omite nada en
silencio.

## Cómo se calcula

Para cada archivo se obtienen tres números:

1. **Tamaño real** en disco.
2. **Tamaño comprimido** con los mismos parámetros que usa nginx:
   - `gzip`, `gzip_comp_level`, `gzip_min_length` y `gzip_types` se leen de
     `docker/nginx/nginx.conf.template`, así que el resultado cambia si cambia
     la configuración del servidor. Si el archivo no se puede leer, se avisa
     por stderr y se usan los valores que trae el repositorio.
   - El tipo de archivo se deduce por la extensión. Las extensiones
     desconocidas se tratan como `application/octet-stream`, que es lo mismo
     que hace nginx. Eso explica el resultado: `.dff`, `.txd` y `.col` no
     aparecen en la tabla de tipos de nginx, caen en `octet-stream`, y
     `octet-stream` sí está en `gzip_types`, por lo que se comprimen. En cambio
     `.mp3` (`audio/mpeg`) y `.png` (`image/png`) no se comprimen.
   - La tabla de extensiones replica la de la imagen que corre en producción
     (nginx 1.26.3 sobre Debian trixie). Por eso `.wav`, `.flac`, `.wma` y
     `.ttf` se comprimen (la imagen no los conoce) y `.m4a` no (la imagen lo
     reconoce como audio). Si se actualiza la imagen, conviene revisar esta
     tabla.
   - Los archivos más chicos que `gzip_min_length` viajan sin comprimir.
   - La compresión se hace en bloques de 256 KiB, así que un `.txd` de 33 MB no
     se carga entero en memoria.
3. **Costo de la petición HTTP**: MTA descarga cada archivo del cliente con un
   pedido propio, así que se suman 300 bytes por archivo (configurable). Un pack
   de 247 `.dff` son 247 pedidos.

El total que viaja por la red (`wire` en la salida) es la suma de los tamaños
comprimidos más el costo de las peticiones.

## Qué no incluye

- **Cachés delante del origen.** Se cuentan los bytes que salen de nginx; en
  producción el edge de Cloudflare R2 puede servir el archivo sin tocar el
  origen, así que el jugador descarga menos.
- **La caché del cliente de MTA.** El número es la primera descarga de un
  jugador. MTA guarda los archivos, así que quien vuelve a entrar no vuelve a
  descargar el mapa.
- **Cambios de nombre del resource.** Cambiar el nombre cambia la identidad de
  la caché y todos los jugadores descargan el mapa de nuevo.
- **Actualizaciones parciales.** Se mide el pack como está, no la diferencia
  contra una versión anterior.
- **El peso del gamemode.** `[gamemodes]/[race]` se descarga en cada entrada,
  con o sin mapa nuevo. Se puede medir con la misma herramienta apuntándola a
  esa carpeta.
- **Si el mapa funciona en el juego.** Los límites de modelos y colisiones, los
  IDs y la configuración del readme del mod quedan fuera de alcance.

## Ejemplo

```text
$ ./scripts/map-cost.py CadenceIsland
Path: CadenceIsland · 258 files

group        ext                      files        raw      gzip5   ratio
models       dff                        247   44.2 MiB   16.8 MiB     38%
textures     txd                          1   33.0 MiB   22.1 MiB     67%
collision    col                          5    5.8 MiB    4.2 MiB     74%
other        cs ide ipl txt               5   57.1 KiB   14.5 KiB     25%
------------------------------------------------------------------------
total                                   258   83.0 MiB   43.2 MiB     52%

requests: 258 × 300 B = 75.6 KiB
wire: 43.3 MiB   raw: 83.0 MiB
10 Mbps ≈ 36 s · 25 Mbps ≈ 15 s · 50 Mbps ≈ 7 s

largest files
  33.0 MiB → 22.1 MiB   gta3.img/zzpcad.txd
  5.1 MiB → 3.8 MiB   gta3.img/zzpcad1.col
  1.2 MiB → 507.4 KiB   gta3.img/zzpcad93.dff
  ...
```

Lectura del ejemplo: 83 MiB en disco se convierten en 43,3 MiB de descarga.
Un solo `.txd` de 33 MiB es un tercio del total y comprime a 22 MiB, y los 247
modelos comprimen a menos de la mitad.

`--json` devuelve las mismas cifras con claves estables: los tamaños en bytes,
`ratio` como fracción y `download_seconds` indexado por velocidad (`{"10": ...,
"25": ..., "50": ...}`).

## Tests

```bash
python3 -m unittest discover -s scripts/tests -v
```