# Deploy

## Regla

- Un tag `v*` **solo publica assets**:
  `server-template.tar.gz`, `server-update.tar.gz` y `update.json`.
- El deploy es **manual**: GitHub → Actions → **cd-manual**.
- La imagen `ghcr.io/gta-speedrun-latam/mta` (tags `1.6` y `1.7`) solo se reconstruye si el
  diff contra el tag anterior toca `docker/**`.

## Deploy normal (sin downtime)

1. Mergeá a `blue-1.6`.
2. Creá y pusheá el tag:
   ```bash
   git checkout blue-1.6 && git pull
   git tag -a v1.6.4 -m "v1.6.4"
   git push origin v1.6.4
   ```
3. GitHub → Actions → **server-template** → esperá `success`.
4. GitHub → Actions → **cd-manual**:
   ```text
   action: deploy
   tag: v1.6.4
   ```
   El workflow exige que el tag esté sobre `blue-1.6`.
5. Verificá:
   - `.deploy/status.json`: `phase: done`.
   - `mods/deathmatch/logs/server.log`: el resource se reinició.
   - `.deploy/current.json`: `tag` nuevo.

## Qué produce downtime

| Cambio | Qué hace el deploy |
| --- | --- |
| Resources o gamemode | Hot deploy: stop, apply, `refresh`/`reload`, sync a R2, `start` |
| `speedrun.conf.template` | `power restart` corto |
| Engine (`docker/engine/**`) o `docker/**` | **Reinstall** de imagen |
| `current.json.tag != previous_tag` | Full template + `power restart` (evitalo) |

## Orden de un hot deploy

Sin reinicio de proceso, el CD hace:

1. `stop` de los resources removidos y de los que estaban running y cambiaron.
2. El agente escribe los files (`apply`).
3. Consola MTA: `refresh` solo si hay added/removidos, y `reload` de **todos**
   los resources con archivos cambiados, estén running o no. `reload` regenera
   `http-client-files` con el resource parado, sin avisar clientes.
4. El agente espera a que `refresh`/`reload` terminen antes de tocar R2:
   ack de `reload` en `server.log` y, para added/removidos, sus estados en
   `deploy_api`. Si un reload falla o no termina en `DEPLOY_RELOAD_TIMEOUT`
   (300 s), el deploy falla.
5. El agente poda `http-client-files` (ver abajo) y sincroniza el cache a R2
   (`sync`).
6. Consola MTA: `start` de los resources que estaban running.
7. El agente verifica que quedaron `running` (`verify`).

Así el cliente nunca pide un file que todavía no está en R2. Si el release pide
reinicio de proceso, el cache se regenera al boot y el sync corre tras el boot.

### Reset y poda de `http-client-files`

Además de podar, el agente **borra el directorio del cache de cada resource que
va a recargar** (`reload`/`added`/`removed`) durante `apply`, cuando el CD ya
mandó los `stop`. El `reload` posterior lo regenera con exactamente lo que hoy
está declarado en el `meta.xml`.

Motivo: MTA no poda ese directorio, así que un archivo que deja de estar
declarado (por ejemplo al empaquetar los scripts en un bundle) seguiría
publicado en R2 para siempre. La poda por archivo huérfano (abajo) queda como
red de seguridad para resources eliminados.

### Poda de `http-client-files`

MTA **no** borra del cache los archivos que dejaron de estar declarados: el
directorio es acumulativo. Como el sync a R2 calcula los borrados comparando
contra ese directorio, sin poda un archivo eliminado por un release seguiría
publicado en R2 para siempre (y cacheado en el edge hasta que expire).

Antes de sincronizar, el agente borra las entradas del cache cuyo archivo ya no
existe en el árbol de resources (la fuente de verdad es el filesystem, no el
meta). Si el resource desapareció, se borra el directorio completo del cache. El
conteo queda en `.deploy/status.json` como `sync.pruned` y los objetos se
eliminan de R2 con su purge correspondiente.

## Antes de deployar

Mirá `.deploy/current.json` y compará `tag` con el `previous_tag` del release:

```text
current.json.tag == previous_tag  → delta normal (hot/restart)
current.json.tag != previous_tag  → full template + power restart
```

Si no coinciden:

- Reinstallá **latest stable** para alinear el tag instalado, o
- Recompilá los assets con:
  ```text
  Actions → server-template → workflow_dispatch
  tag: v1.6.4
  previous_tag: <current.json.tag>
  ```

`allow_image_current` **no** evita un full por `previous_tag` distinto. Solo
saltea el chequeo de `docker/**`.

Un full apply **no es un Reinstall**: aplica el template del server y reinicia
el proceso; la imagen no cambia.

## Si el release toca `docker/**`

1. Esperá a que termine el workflow **docker**.
2. Deployá desde **cd-manual** con:
   ```text
   action: deploy
   tag: vX.Y.Z
   allow_image_current: true
   ```

El deploy aplica los archivos y **reinicia** el server; Wings baja la imagen
vigente en cada arranque, así que no hace falta Reinstall por la imagen. Si el
release cambia variables del egg, primero reimportá el egg y completalas.

Cambiar `editor.conf` o `editor_acl.xml` no reinicia producción.

## Settings y ACL

`mods/deathmatch/settings.xml` y `acl.xml` no se aplican por CD. Se editan a
mano en el server.

## Errores comunes

- **`E_RECREATE_REQUIRED`**: el release incluye `docker/**`. Repetí con
  `allow_image_current=true`.
- **`E_BASE_MISMATCH`**: el release no coincide con el tag instalado. Recompilá
  con `previous_tag=<current.json.tag>`.
- **`E_STATE` / “no state available to verify”**: hubo un full apply con
  reinicio. Evitá el mismatch de `previous_tag`.
- **La consola no responde**: revisá `LANG`/UTF-8 y reiniciá el proceso.

## Rollback

GitHub → Actions → **cd-manual** → `action=rollback`.
El rollback restaura código, no la base de datos.

## Variables opcionales

En GitHub → Settings → Actions → Variables:

- `CD_ANNOUNCE=1`: avisa por chat antes de recargar.
- `CD_DELAY_GAMEMODE`, `CD_DELAY_RESOURCE`, `CD_DELAY_RESTART`: esperas.

No hay deploy automático; no hace falta `CD_ENABLED`.

## Cheat sheet

```text
Resources:
  tag → server-template termina → cd-manual deploy

Docker:
  tag → esperar imagen → cd-manual allow_image_current=true (reinicia)

Tag instalado distinto del previous_tag:
  server-template con previous_tag=<instalado> → cd-manual deploy

Settings / ACL:
  editar a mano en el server
```
