# Shrine Route Drift

Mapa de `race` con modelos custom, convertido del mod **ShrineRoute** de ZZPuma
(IDE/IPL + DFF/TXD/COL de GTA:SA) con `scripts/gta-map-import.py`.

- Autor original del mapa: ZZPuma.
- Ubicacion: isla en el mar al oeste de Tierra Robada (x ~ -2300..-1830).
- Vehiculo: Mazda RX-7 con audio HD y handling de drift.

## Como se ve en el editor

Los objetos no estan en el `.map` (los modelos son IDs logicos que asigna
`engineRequestModel` en runtime), asi que el editor no los puede cargar solo.

El editor modificado arranca el resource del mapa al abrirlo (ver
`editor_main/server/saveloadtest_server.lua`, `startPreviewResource`), y lo
detiene al abrir otro mapa o cerrar el editor. Con eso:

1. Arrancar el server (`./scripts/console.sh`).
2. `start editor`.
3. Abrir el mapa. La geometria aparece sola.

Si el editor se inicia despues del mapa, el resource recrea los objetos en la
dimension de trabajo del editor.

## Estructura

| Archivo | Que es |
| --- | --- |
| `meta.xml` | Info del mapa, settings, scripts y assets. |
| `ShrineRouteDrift.map` | Mapa editable (spawnpoint + checkpoints). |
| `assets/` | DFF/TXD/COL del mapa. Generado. |
| `shared/models.lua` | `SHRINE_MODELS`: modelo, dff, txd, col, distancia. |
| `shared/objects.lua` | `SHRINE_OBJECTS`: instancias del IPL. Generado. |
| `server/main.lua` | IDs, objetos, vehiculo y handling. |
| `client/main.lua` | Modelos, vehiculo y audio. |
| `vehicle/` | DFF/TXD del Mazda RX-7. |
| `audio/` | Banco HD + bancos base + `.ini` de eventos. |

`assets/`, `shared/*.lua` y el bloque `<file>` marcado como `ASSETS` los escribe
el conversor. **No editar a mano.** `vehicle/` y `audio/` no los toca.

## Vehiculo custom

El gestor de audio de neon solo acepta modelos GTA nativos en `vehicles.conf`
(el parser valida `CClientVehicleManager::IsValidModel`), asi que el Mazda se
aplica sobre el **Zr-350 (477)** mientras corre este mapa:

- Cliente: `engineReplaceModel(zr350.dff, 477)` + `engineImportTXD(zr350.txd, 477)`
  y `engineLoadVehicleAudioConfig("audio/vehicles.conf")`.
- Server: al subirse a un 477 le pone `neon:vehicleAudio = "full"` y aplica el
  handling de drift (`DRIFT_HANDLING`).
- Los reemplazos viven en el resource: al detenerlo o cambiar de mapa, el
  Zr-350 vuelve a la normalidad. No queda nada permanente.
- `audio/vehicles.conf` mapea `477` al banco `tw_mazda_rx7_aspec`; los bancos
  base estan en `audio/base/` y los eventos en el `.ini`.

## Reconvertir el mapa

```bash
./scripts/gta-map-import.py \
  --ide ShrineRoute/shrr.IDE \
  --ipl ShrineRoute/shrr.IPL \
  --assets ShrineRoute/gta3img \
  --out "server/mods/deathmatch/resources/[maps]/[R]/ShrineRouteDrift" \
  --name "Shrine Route Drift" --conjugate --force
```

Si el editor reescribe `meta.xml`, los marcadores `ASSETS:BEGIN/END` se pierden
y hay que volver a agregarlos antes de reconvertir.

## Pendiente

- LODs: el paquete original referencia `lodshrr01..04` / `lodshrrgr01..02`, pero
  no incluye esos DFF. Se omiten; si hacen falta, hay que exportarlos.