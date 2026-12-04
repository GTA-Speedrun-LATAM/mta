# Contribuir

Guía para proponer features y correcciones.

- Desarrollo local con Docker: [development.md](development.md).
- Publicación y deploy: [deployment.md](deployment.md).

## Antes de empezar

Requisitos:

- Docker y Docker Compose.
- Git.
- Opcional: cliente de MTA:SA 1.6 para probar.

```bash
cp .env.example .env
docker compose pull
docker compose up
```

Todo el contenido del server vive en:

```text
server/mods/deathmatch/resources/
```

Reglas:

- Los cambios permanentes van en el repo, no en el volumen de producción.
- No commitear runtime, DB, logs, cache, keys ni backups. `.gitignore` ya los excluye.
- Probar en local antes de abrir el PR.

## Mapas

Los mapas no se envían por GitHub: sus autores pasan el `.zip` del resource y un
mantenedor lo copia a `server/mods/deathmatch/resources/[maps]/`. Los mods con
modelos custom se convierten antes con el
[Conversor de Mapas para GTASR](https://mapas.gtasr.lat).

Las opciones de carrera del `meta.xml` (duración, ghost mode, colisiones,
`bikefall`, a pie, skins, respawn, etc.) se ven y configuran desde el editor, en
los ajustes del mapa; no hace falta editar el archivo a mano.

## Features y resources

### Dónde va cada cosa

| Carpeta | Uso |
| --- | --- |
| `[gameplay]` | Mecánicas: HUD, daño, armas, pickups. |
| `[managers]` | Servicios globales: votaciones, chat, mapas, autologin. |
| `[web]` | Panel web y estadísticas. |
| `[gamemodes]/[race]/[addons]` | Extensiones del modo race. |

### meta.xml mínimo

```xml
<meta>
    <oop>true</oop>
    <info author="TuNombre" name="mi_feature" description="Qué hace" version="1.0.0" type="script" />
    <script src="server.lua" type="server" />
    <script src="client.lua" type="client" />
</meta>
```

Reglas:

- Un archivo por responsabilidad. `shared/` solo para lógica sin APIs de MTA.
- Configuración en `<settings>` del `meta.xml`, no hardcodeada en el código.
- Sin credenciales, IPs ni rutas absolutas.
- Mensajes al jugador en español.
- `outputDebugString` para logs de debug, sin ruido en producción.

### Registrar el resource

Un resource nuevo no arranca solo. Agregar la línea en
`server/mods/deathmatch/speedrun.conf.template`:

```xml
<resource src="mi_feature" startup="1" protected="0" />
```

Sin esa línea el resource nunca se inicia en un server limpio.

### ACL

Si el resource necesita permisos, documentar cuáles y por qué en el PR.
No pedir derechos de admin completos.

### Estilo y rendimiento

- Nada de trabajo pesado en `onClientRender`. Usar timers y eventos.
- Un timer por sistema, no uno por jugador.
- Limpiar timers, binds y elementos en `onClientResourceStop`.

### Tests

Si el resource tiene lógica pura, agregar tests en `tests/`. Los tests no
deben llamar APIs de MTA.

## Flujo de trabajo

### Ramas

| Prefijo | Uso |
| --- | --- |
| `feat/` | Feature nueva. |
| `fix/` | Corrección. |
| `docs/` | Documentación. |
| `maps/` | Alta o cambios de mapas (mantenedores). |

Ejemplo: `feat/map-voting-timeout`.

### Commits

Formato convencional: `tipo(alcance): descripción`.

```text
feat(scoreboard): restyle Tab scoreboard with Neon theme
fix(race): respect ghostmode when collisionmode is absent
docs(contributing): add map and feature guide
```

### Pull request

1. Abrir PR contra `blue-1.6`.
2. Completar la plantilla.
3. Adjuntar captura o video para cambios visuales.
4. Esperar revisión.

### Releases

Mergear a `blue-1.6` no actualiza el server de producción. Solo reconstruye la
imagen `latest`. El deploy real es:

1. Crear y pushear un tag `v*`.
2. Esperar el release en GitHub Actions.
3. Reinstall en Pterodactyl.

Más detalles en [deployment.md](deployment.md).

## Modo speedrun (retirado)

El gamemode de misiones speedrun y su carpeta `[misiones]` se retiraron por
complejidad técnica y falta de escalabilidad. El sucesor es
[salame-online](https://github.com/pcamposu/salame-online).
