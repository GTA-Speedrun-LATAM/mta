# Descargas de resources en Cloudflare R2 — design

## Intento

Servir `mods/deathmatch/resource-cache/http-client-files/` desde Cloudflare R2
con dominio propio y edge cache, y retirar nginx/playit del camino de descargas
en producción. Motivo: los mapas custom pesan hasta 7× el mapa más pesado actual;
servidos desde el homelab compiten con el uplink del server y con la entrada de
los jugadores. R2 da egress cero y edge de Cloudflare.

## Goals

- `HTTP_DOWNLOAD_URL` estable (`https://<host>`), sin tag en la URL.
- El deploy agent sincroniza `http-client-files/` a R2 después de verify.
- Edge cache delante de R2 con TTL por extensión y purge por prefijo.
- nginx del contenedor gateado por `DOWNLOAD_BACKEND`; en prod no corre.
- playit (o el túnel de descargas vigente) retirado tras validar el flujo.

## Non-goals

- No se parchea el engine. `setServerConfigSetting("httpdownloadurl")` no existe
  en el fork actual y mover clientes conectados exige cambio de cliente.
- No se expone el HTTP interno de MTA (22007) como fallback.
- No se versiona la URL por release.
- El gate de presupuesto por mapa (`map-cost.py`) va en issue aparte.

## Constraints

- El cliente valida por CRC: los bytes en R2 deben ser idénticos a
  `http-client-files`. R2 no transforma contenido.
- MTA abre hasta 8 conexiones por cliente; el dominio no debe limitarlas.
- URL sin trailing slash ni caracteres especiales.
- `.lua` necesita `application/octet-stream`.
- Ningún secreto, token, ID ni dominio real en el repo.

## Approaches considerados

- **A. Exponer HTTP interno como fallback.** Cierra la ventana de mismatch con el
  retry built-in del cliente, pero expone webadmin/web resources. Rechazado.
- **B. Pre-subir antes del restart desde meta.xml.** Ventana cero, pero replica
  la selección de files client del engine. Diferido.
- **C. Parche de engine + URL versionada.** Requiere cambios de cliente para mover
  sesiones activas. Rechazado por el requisito de server-only.

Elegido: **URL estable + sync post-verify**, aceptando que un cliente que baja un
file cambiado durante la ventana falle y reconecte (<10 s).

## Arquitectura

```
Jugador ── HTTPS ──► Cloudflare edge (files.<dominio>) ──► R2 bucket
                              ▲ purge por prefijo
Deploy agent (contenedor) ────┘  sync post-verify de http-client-files/
```

- Bucket `speedrun-latam-files`, custom domain, lectura pública sin listado,
  r2.dev deshabilitado.
- Keys espejo: `/<resource>/<path>`.
- Upload con pre-gzip para tipos comprimibles y `Cache-Control` por extensión.
- Cache Rule del hostname: Cache everything + Edge TTL respect origin.
- Sync: manifest sha256 (`.deploy/r2-manifest.json`), sube cambiados/nuevos,
  borra removidos, purga prefijos de resources cambiados.

### TTL por extensión

| Grupo | Extensiones | TTL |
| --- | --- | --- |
| Binarios pesados (modelos, texturas, audio, fuentes, video) | dff, txd, col, ifp, anm, ipf, mp3, ogg, wav, ttf, otf, mp4, webm | 1 año |
| Imágenes | png, jpg, jpeg, gif, webp, ico, bmp, tga | 30 días |
| Scripts y datos | lua, xml, json, js, css, html, txt, cfg, ini | 1 hora |
| Resto | — | 1 día |

Pre-gzip en tipos comprimibles (lua, xml, json, js, css, html, txt, cfg, ini).
`Content-Encoding: gzip`, `Vary: Accept-Encoding`.

### Gate

`DOWNLOAD_BACKEND=nginx|r2`. En `r2`, el entrypoint no arranca nginx y el agente
activa el sync. Local usa `nginx`.

### Variables de egg

`DOWNLOAD_BACKEND`, `R2_ACCOUNT_ID`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`,
`R2_SECRET_ACCESS_KEY` (secreto), `CF_ZONE_ID`, `CF_API_TOKEN` (purge, secreto).
`HTTP_DOWNLOAD_URL` en prod = `https://files.<dominio>`. `SERVER_DOWNLOAD_PORT`
queda para local/nginx.

## Rollback

Redeploy del tag anterior: el agente re-sincroniza R2 al contenido previo. Sin
fallback a playit. nginx queda en la imagen gateado para local.

## Acceptance

- Cliente sin cache entra sin `CRC mismatch` ni `External HTTP file mismatch`.
- Descarga del payload fijo y del mapa más pesado más rápida que la baseline.
- Resource actualizado se propaga sin purgar el bucket entero.
- Segunda request muestra `CF-Cache-Status: HIT`.