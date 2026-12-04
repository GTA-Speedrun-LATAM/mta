# Shrine Route Drift

Mapa de `race` con modelos custom, convertido del mod **ShrineRoute** de ZZPuma
(IDE/IPL + DFF/TXD/COL de GTA:SA).

- Autor original del mapa: ZZPuma.
- Ubicacion: isla en el mar al oeste de Tierra Robada (x ~ -2300..-1830).
- Vehiculo: Mazda RX-7 (sobre el Zr-350, 477) con handling de drift. Usa el
  audio del juego.

## Estructura

| Archivo | Que es |
| --- | --- |
| `meta.xml` | Info del mapa, settings, scripts y assets. |
| `ShrineRouteDrift.map` | Mapa editable (spawnpoint + checkpoints). |
| `assets/` | DFF/TXD/COL del mapa. |
| `shared/models.lua` | `MAP_MODELS`: modelo, dff, txd, col, distancia. |
| `shared/objects.lua` | `MAP_OBJECTS`: instancias del IPL. |
| `client/main.lua` | Modelos, objetos, vehiculo y handling. |
| `vehicle/` | DFF/TXD del Mazda RX-7. |

Los objetos no estan en el `.map`: cada cliente reserva los IDs con
`engineRequestModel` y los crea al cargar el resource, tambien en el editor.

## Reconvertir el mapa

Con el [Conversor de Mapas para GTASR](https://mapas.gtasr.lat).

## Pendiente

- LODs: el paquete original referencia `lodshrr01..04` / `lodshrrgr01..02`, pero
  no incluye esos DFF. Se omiten; si hacen falta, hay que exportarlos.
- Audio propio del vehiculo.
