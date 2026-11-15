# sr-photoop — cobertura y decisiones (Photo Opportunity, `SYN1`)

Fuente: `main.scm GTA SA 1.01.txt`, misión 58 (`:SYN1`, líneas 220731-223431).

Estado actual: misión implementada y en rotación normal (`DEF.test = false`). El
debug interno (`SPO.debug`, tecla 9 y HUD de foto) está apagado en producción.
En pruebas locales del 2026-11-14 el recorrido completo cerró con
`SRPHOTOOP|PASS|...|accepted=true` y `SR|finish|<jugador>|<tiempo>`.

Última revisión de este documento: 2026-11-15, contrastada contra el código
vigente de `shared.lua`, `client.lua`, `server/stages.lua` y
`server/instance.lua`.

## Archivos y contrato con el gamemode

| Archivo | Responsabilidad |
| --- | --- |
| `shared.lua` | `SPO`: coordenadas, modelos, audio/GXT, tiempos, rutas, playback y flags de debug. |
| `server/instance.lua` | Ciclo de vida de la copia, token, cola cliente, registro de `DEF` en `speedrun` y log de cliente. |
| `server/stages.lua` | Máquina de estados de la misión, entidades SCM, cohortes, playbacks, occupancy y validaciones. |
| `client.lua` | Textos GXT, audio, HUD, cámaras de guion, objetivos, escenas y validación de fotos. |
| `meta.xml` | 4 scripts, `oop`, 3 exports de servidor y el export de cliente `srShowMissionBigText`. |

Contrato con `speedrun`:

| Export | Firma | Uso |
| --- | --- | --- |
| `srCreateInstance` | `(player, dim, token)` | Crea la copia; solo acepta llamadas de `speedrun`. |
| `srInstanceGo` | `(player, token, goTick)` | Arranca la misión cuando la base da la señal. `goTick` se acepta por contrato y no se usa. |
| `srDestroyInstance` | `(player, token)` | Destruye la copia si el token coincide. |
| `srShowMissionBigText` | `(key, duration, number)` | Presta el lease GXT y el tune de pass al cartel de la base. |

`sr-photoop` no incluye los runtimes nativos: `speedrun/meta.xml` incluye
`native-task-runtime` y `story-world-runtime`, y de ahí salen los exports que
usa `server/stages.lua`.

Cada jugador juega su propia copia en su propia dimensión. `mission.players`
contiene solo al líder: no hay co-op dentro de una misma copia.

## Flujo implementado

| Stage (server) | SCM | Detalle |
| --- | --- | --- |
| `starting` / `scene:intro_call` | `SYN1_3538`-`5223` | Llamada en el garaje de Doherty. El server posiciona a CJ en `-2030.3121, 148.0136, 28.8359` (Z de script +1.0), lo congela y manda `spo:start`. El cliente funde a negro, pide el lease GXT y arranca la escena: cámara fija + dolly de 3500 ms, CJ con `PED/phone_in` y `phone_talk`, audio 25304-25312 y 10401 con subtítulos `MCES10A`-`MCES10J` (la primera línea no lleva subtítulo en el SCM). Se puede saltar con space/enter/f o click izquierdo. |
| `go_cesar` | `34@=1` | Cesar (292) y su Savanna (567, `_LVA4L__`, color 3/3) en `-54.0, -432.0`. Se crean de forma diferida cuando el jugador está a ≤ 150 m (`spawnCesar`); antes de eso el stage solo muestra el marker del auto y `SYN1_02`. El cliente anima a Cesar con `BOMBER/bom_plant_loop` cuando entra en stream. Al tomar el volante (asiento 0) se pide una occupancy y Cesar sube al asiento 1. Fails: `SYN1_06` (Cesar muerto), `SYN1_08` (Savanna destruida), solo desde que Cesar fue spawneado. |
| `drive_vantage` | `34@=2-3` | Viaje con Cesar hasta `-2163.4893, -2404.1592` (radio 4, distancia al segmento recorrido para no saltear el marker a alta velocidad). Objetivo `SYN1_13`; diálogo `SYN1_FC`/`SYN1_FD` 3500 ms después de entrar al stage (`audio = "drive"`). La llegada exige jugador al volante y Cesar en la Savanna. |
| `climb_roof` | `SYN1_8362`-`8726` | Objetivo `SYN1_14` en el techo (`-2171.1733, -2422.8206, 33.2969`, radio 1.2). Cesar baja del auto con la nativa `leave_car` y recién ahí sube la escalera con una cohorte de 7 `go_to` walk (secuencia 385@ del SCM). El jugador debe llegar a pie a ≤ 2 m del techo. |
| `rooftop_prepare` | `SYN1_8499` | El cliente funde a negro 100 ms. 250 ms después el server reubica la Savanna en `-2160.0603, -2409.6306` (rot 191.1948), la deja sin motor, health 1000 y damage-proof, pone wanted 0, teleporta a CJ al borde del techo, lo rota a `231.2754`, le da la cámara 43 (30000) y arma la pose. |
| `rooftop` | `35@=0..13` | Texto `SYN1_12` y ayuda `SYN1_44`; `photoActive = true`. Ryder (Picador 600 `_SHERM__`, pasajero Balla 102) arranca con playback 190 a los 8 s; el diálogo `SYN1_IA` suena a los 10 s. Cada objetivo: playback → salida nativa del auto (`leave_car`) → blip + `SYN1_04` → cohorte `go_to` hacia la reunión → foto. Comentario de audio por foto (`SYN1_ZK/ZN/ZW/ZM`). Jizzy (Broadway 575, pasajera 237, Walton 478 de utilería) tiene pausa de 1500 ms en el primer waypoint (`task_stand_still`) y ahí arranca el playback 194. |
| `outro` | `SYN1_12744`-`14536` | Escalera: cámara fija en el hueco, Cesar camina con cohorte, CJ aparece al pie durante el negro. A los 4500 ms: fade out, reubicación de la Savanna, doble de CJ al volante (el playback 197 no acepta player drivers), Cesar de acompañante, playback 197, corte de cámara a +1000 ms (track) y +6000 ms (muelle). Al terminar 197: +2000 ms, Cesar pasa al asiento 0, audio `SYN1_YH/YJ/YK`, cámara A y look-ats; +1000 ms segundo look-at; +1000 ms cámara B + playback 198. |
| `passed` | `SYN1_14568` | `reportCompleted`; la base muestra `M_PASSR` con respeto 15 y tune. El server además entrega la cámara 43 con 24 balas. El cliente libera cámara y objetivos y funde a normal. |

### Detalle de los cuatro objetivos

| Objetivo | Ped | Auto | Playback | Ruta / notas |
| --- | --- | --- | --- | --- |
| Ryder | 300 | Picador 600 `_SHERM__`, color 84 | 190 a 1.0 | 6 puntos de `go_to` walk; pasajero Balla 102 en asiento 1. |
| T-Bone | **273** | ZR-350 477, color 84 | 191 a **0.6** | 6 puntos. Ver limitación conocida: el `targets` sigue usando 273 (`mediatr`) aunque `SPO.models.tbone = 307`. |
| Toreno | 295 | Washington 421 `_OMEGA__`, color 84 | 192 a 1.0 | 4 puntos. |
| Jizzy | 296 | Broadway 575 `HO_2_HO_`, color 123/5 | 193 a 1.0 + salida 194 | 4 puntos, pasajera 237, pausa `1500 ms` y Walton 478 estacionado en el muelle. |

## Validación de foto (reemplazo de `has_char_been_photographed`)

En el frame del disparo de la cámara (43), `onClientPlayerWeaponFire` del
jugador local llama a `evaluatePhoto(weapon, hitElement)`:

1. **Precondiciones**: `weapon == 43`, `state.rooftopActive`, objetivo actual
   válido y vivo.
2. **Encuadre/oclusión** (`photoFramed`), tres vías; la primera que acierta
   define la foto:
   - `direct`: `hitElement == ped` (el rayo del disparo le pegó).
   - `frame`: el torso (`z + 0.8`) cae dentro de pantalla con 8 px de margen y
     hay línea de visión libre desde la cámara, ignorando al ped.
   - `muzzle`: rayo desde `getPedWeaponMuzzlePosition` al torso y el primer
     impacto es el ped.
   Si ninguna acierta: foto nula, log `SRPHOTOOP|photo|no_frame ...` y **no** se
   reporta al server.
3. **Zoom**: FOV horizontal efectivo calculado con dos rayos de
   `getWorldFromScreenPosition` (centro y borde derecho) sobre la matriz de
   render. `getCameraFieldOfView` no sirve: solo devuelve el override de
   `setCameraFieldOfView`, no el zoom vivo del aim. Si `fovH >= 20.0` se muestra
   `SYN1_05` y se reporta `no_zoom`. Si el FOV no se puede calcular, el chequeo
   se omite.
4. **Ángulo**: el SCM (`SYN1_9430`) rechaza el heading dentro de `[120, 240]`:
   `if heading > 240 or 120 > heading` seguido de `goto_if_false @SYN1_9607`.
   Con el OR verdadero (fuera del rango) la foto cuenta; con el OR falso se
   imprime `SYN1_10`. No es una ventana de tiempo: el mirador queda al norte de
   la ruta, así que ese rango es el objetivo de espaldas. Se lo puede fotografiar
   apenas baja del auto (primer tramo, ~68-86) o de frente, no cuando camina al
   sur. Se reporta `bad_angle`.

Veredicto al server por `spo:photo`:

| Resultado | Texto | Efecto |
| --- | --- | --- |
| `ok` | — | `advancePhoto`: marca foto, limpia objetivo, audio de comentario, siguiente objetivo a los 150 ms o inicio del outro. |
| `no_zoom` | `SYN1_05` | No avanza. |
| `bad_angle` | `SYN1_10` | No avanza. |
| sin encuadre | — | No se reporta; solo log de cliente. |

Con `SPO.debug` (apagado en producción) un `onClientRender` dibuja en pantalla
`[foto] <key> rot=... OK/NO fov=... OK/NO` para no adivinar el momento del
disparo, y el server traza `debug_target` cada 10 ticks.

## Fails y pass

| Origen | `reason` | Texto | Condición |
| --- | --- | --- | --- |
| `validateMission` | `cesar_dead` | `SYN1_06` | Cesar muerto en `go_cesar`, `drive_vantage` o `climb_roof`, después del spawn diferido. |
| `validateMission` | `cesar_car_destroyed` | `SYN1_08` | Savanna explosionada en las mismas tres etapas. |
| `validateMission` | `target_dead` | `SYN1_09` | Objetivo muerto, al caminar o antes de la salida del auto. |
| `validateMission` | `target_reached` | `SYN1_09` | Objetivo a ≤ 2.5 m del último waypoint sin foto. |
| `barrier` | `<kind> <name> no termino` | — | Escena sin ACK en 150 s. |
| placement / occupancy / cohorte / playback | texto con el motivo | — | El runtime rechaza o falla la operación. |
| `onPlayerQuit` | `participante desconectado` | — | El líder se desconecta. |
| runtime stopping | `story-world-runtime` / `native-task-runtime` | — | Alguno de los runtimes incluidos se detiene. |

`failMission` corta timers y entidades, avisa a la base con `reportFailed`,
loguea `[sr-photoop] FAIL: <reason>` y limpia a los 5 s restaurando el snapshot
del jugador.

`passMission` entrega la cámara 43 con 24 balas, avisa a la base con
`reportCompleted`, loguea `[sr-photoop] PASS: SYN1, ...` y limpia a los 5 s.

## Protocolo cliente ↔ servidor

Todos los eventos server→cliente llevan el `token` de la instancia como primer
argumento; los handlers lo comparan con `mission.token` (o con el estado del
cliente). Los eventos cliente→servidor cuyo primer argumento es el token lo
declaran explícitamente (`spo:photo`, `spo:debugJump`): omitirlo hace que el
primer parámetro real se lea como token y el reporte se descarte en silencio.

| Evento | Dirección | Firma | Notas |
| --- | --- | --- | --- |
| `srphotoop:clientReady` | cliente → server | — | El cliente avisa que el resource arrancó; el server vacía la cola de eventos pendientes. |
| `srphotoop:clientLog` | cliente → server | `(token, kind, detail)` | Solo `kind` de la whitelist; rate limit 20 líneas / 10 s / jugador, detalle máx. 200. |
| `spo:barrierDone` | cliente → server | `(id, ok, reason)` | Cierra la escena; el callback corre 50 ms después para evitar reentrada. |
| `spo:photo` | cliente → server | `(token, key, verdict)` | `verdict = {ok, reason}`. |
| `spo:debugJump` | cliente → server | `(token)` | Solo con `SPO.debug` y fuera de una escena. |
| `spo:start` | server → cliente | `(token, id, leader, dim)` | Limpia estado, funde a negro y activa la misión. |
| `spo:scene` | server → cliente | `(token, id, name, leader, payload)` | Hoy solo `intro_call`; cualquier otro nombre cierra la barrera con error. |
| `spo:stage` | server → cliente | `(token, stage, payload)` | Textos, objetivos, HUD, cámara, audio de `drive`, anim de Cesar. |
| `spo:audio` | server → cliente | `(token, lines)` | Cola de audio con subtítulos. |
| `spo:cesar` | server → cliente | `(token, ped, anim)` | Anim de Cesar cuando el ped streamea. |
| `spo:camera` | server → cliente | `(token, cmd)` | `fixed`, `trackPoint`, `fade` o `restore`. |
| `spo:lookAt` | server → cliente | `(token, ped, target, ms)` | `task_look_at_char` del outro; `ms < 0` se traduce a 60000. |
| `spo:pedExit` | server → cliente | `(token, key, ped, vehicle)` | Ejecuta `leave_car` nativo en el cliente. |
| `spo:pedStandStill` | server → cliente | `(token, key, ped, ms)` | Pausa de Jizzy antes de caminar al muelle. |
| `spo:photoTarget` | server → cliente | `(token, key, ped)` | `key/ped` nulos limpian el objetivo. |
| `spo:passed` | server → cliente | `(token)` | Limpia objetivo y blip de foto. |
| `spo:cleanup` | server → cliente | `(token, id)` | Limpieza total del cliente. |
| `srphotoop:end` | server → cliente | `(token)` | La copia se destruyó del lado server (fin, quit o reemplazo). |

### Ciclo de vida de la copia

- `Stages.create` arma el estado vacío (entidades, timers, cohortes, playbacks,
  placements, occupancies, objetivos y contador de escenas).
- `Instance.send` encola los eventos si el cliente todavía no mandó
  `srphotoop:clientReady`; al llegar el ACK se vacían en orden.
- `destroyFor` se dispara al reemplazar la copia, al quit del jugador o cuando
  la base llama `srDestroyInstance`. En ese camino `clearMission(false)` no
  restaura el snapshot (lo maneja la base). `failMission`, `passMission`,
  `onResourceStop` y los handlers de runtime stopping sí limpian con
  `clearMission(true)`, que restaura posición, rotación, interior, dimensión,
  frozen, alpha, colisiones, vida, armadura y modelo del jugador, y reactiva
  todos los controles.
- Los eventos nativos (`onStoryScmVehicleStateChange`,
  `onStoryVehicleOccupancyStateChange`, `onNativeTaskCohortStateChange`,
  `onNativeRecordedVehiclePlaybackStateChange`, `onStoryWorldRuntimeStopping`,
  `onNativeTaskRuntimeStopping`) se declaran con `addEvent(..., false)` al
  arrancar el resource, para que los handlers sigan enganchados aunque un
  runtime incluido se reinicie después.

### Logs

- `[sr-photoop-jsonl] {...}`: trazas de stages, barreras, ocupación, cohortes,
  playbacks, salidas, fotos y failures.
- `SRPHOTOOP|...`: `create`, `cleanup`, y logs de cliente con whitelist
  (`text_missing`, `audio_missing`, `audio_dropped`, `prep`, `task_refused`,
  `task`, `photo`, `camera`, `cam_live`).
- `[sr-photoop] PASS` / `[sr-photoop] FAIL`.

## Decisiones y simplificaciones (vs SCM)

- **IDs de skin**: el SCM no usa IDs de `ped.ide` para los actores: llama
  `load_special_character N 'NOMBRE'` y la identidad es el nombre. En MTA esos
  personajes tienen ID fijo: CESAR 292, RYDER 300 (`ryder2`), TBONE 307,
  TORINO 295, JIZZY 296, más Balla 102 y mujer 237. `SPO.models.tbone = 307`
  quedó declarado, pero el objetivo de T-Bone todavía usa `ped = 273`
  (`mediatr`, el reportero). Ver limitaciones conocidas.
- **Spawn diferido de Cesar/Savanna** (`SYN1_6549`): el placement exige que el
  syncer streamee el auto. Crear la Savanna a 2 km nunca calibra y queda
  flotando, sin colisiones y congelada. Por eso `spawnCesar` corre recién a
  ≤ 150 m (2D) y `ensureCesarAtVantage` reubica a Cesar si quedó a más de 30 m
  del pie de la escalera (pasa al usar el debug jump).
- **Occupancy tras placement ready**: mientras vive un placement, el auto está
  reservado y una occupancy se rechaza con "overlaps another story world
  operation". Los warps de los objetivos van dentro del `onReady` del placement
  (diferido 50 ms); los peds se crean antes.
- **Salida del auto**: `leave_car` no puede ir en una cohorte: el runtime exige
  `member.vehicle` y a la vez mata la cohorte por el sample de 500 ms cuando el
  miembro deja ese asiento. `removePedFromVehicle` server-side teletransporta al
  ped al techo del auto sin animación. Solución: el cliente ejecuta la nativa
  `leave_car` con `setPedTaskSequence` (`spo:pedExit`) y el server sondea
  `isPedInVehicle` cada 100 ms hasta que el ped pisa el piso; recién ahí arranca
  la cohorte de `go_to` y se manda el blip/`SYN1_04`. Fallback a los 3 s:
  `removePedFromVehicle`. Se usa para los cuatro objetivos y para Cesar al
  llegar al mirador.
- **Pose del techo**: `attachElements` sobre un PLAYER en MTA rompe el ped
  client-side (arma 0, controles muertos; confirmado el 14-11). El truco del SCM
  era sobre chars. Default `poseMode = "freeze"`: CJ congelado, rotado a
  `poseHeading = 231.2754` (la moto del SCM tiene heading 141.2754 y CJ va
  `Facing.Left`), con aim/fire/zoom de la cámara 43 habilitados. El camino
  `attach` (PCJ-600 invisible) sigue disponible cambiando `poseMode`, pero con
  players está descartado.
- **Playback 197 y player driver**: `startVehiclePlayback` devuelve false con un
  jugador de conductor. Se crea un doble ped con el modelo del jugador en el
  asiento 0, el jugador queda oculto (`setElementAlpha 0`, sin colisiones) y
  vuelve junto al auto al terminar 197. El 198 ya lo maneja Cesar (ped).
- **Instancia por jugador**: no hay co-op. El estado del cliente se identifica
  con el token; eventos con token viejo se ignoran (o cierran la barrera con
  error, según el caso).
- **Cámara de script (Neon)**: cada corte del outro libera el lease y adquiere
  uno nuevo (patrón `fixedCamera` de sr-ogloc), sin `persist`/`reset`/`nearClip`
  en los `fixed` del outro. Reutilizar un lease con varios `setScriptCameraFixed`
  deja la cámara clavada en la posición anterior: los `fixed` devuelven true
  pero no reposicionan (el `track` sí entra). `setScriptCameraPersist(pos=true)`
  retiene la posición vieja y empeora el caso. Fallback a `setCameraMatrix` si
  `fixed`/`track` fallan, con log `SRPHOTOOP|camera|...`.
- **Intro**: un único lease sí usa `reset` → `persist` → `nearClip` → `fixed` →
  dolly, en el orden del SCM (`SYN1_3696-3698`) y con widescreen ON. El
  `releaseCamera` hace `resetScriptCamera` antes de `releaseScriptCamera`: si el
  lease se suelta a mitad de un `moveScriptCamera` (skip del intro), GTA deja la
  interpolación congelada y el lease siguiente la hereda (visto el 14-11 21:11,
  cámara clavada en el 50% del dolly).
- **`clientLog` declarado antes de `applyCamera`**: cuando estaba después, la
  llamada resolvía a un global nil y el handler abortaba justo después de
  `fixed`, dejando el outro en negro (el fade-in nunca corría).
- **Audio en cola**: el SCM reproduce las líneas de a una esperando
  `has_mission_audio_finished`. El cliente hace lo mismo con
  `requestMissionAudio` → `isMissionAudioLoaded` → `playMissionAudio` →
  `isMissionAudioFinished` (poll de 50 ms, timeout de carga 10 s y de
  reproducción 30 s). Si falta el audio, muestra el GXT 4500 ms y sigue a los
  4700 ms. Las tres líneas del muelle van en una sola cola: mandarlas como
  eventos sueltos hacía que cada `playQueue` cortara la línea en curso.
- **Timing del diálogo del muelle**: el SCM entra al estado de la escena cuando
  **termina** el playback 197 y recién ahí espera 2000 ms (`SYN1_13795`). Antes
  se restaba el tiempo desde el inicio del playback y la escena arrancaba pegada
  al final de 197. El server usa `shuffleDelay = max(200, 2000)` desde el evento
  `completed`.
- **Pausa de Jizzy**: el SCM encadena `leave_car`, `go_to wp1`,
  `task_stand_still 1500` y recién después el resto de la caminata
  (`SYN1_11750`). Esa pausa es la única ventana con heading válido: el resto del
  recorrido mira al sur (rango rechazado) y el auto queda parado en wp1. Se
  implementa con `setPedStandStill` (nativa client-side) tras la salida,
  retrasando la cohorte de caminata `pauseMs + 100`; el playback 194 arranca en
  ese mismo punto, como el `get_sequence_progress == 1` del SCM.
- **Outro escalera**: CJ se teleporta al pie durante el negro (la cámara mira el
  hueco); Cesar baja caminando con su cohorte. El SCM hace caminar a ambos con
  una secuencia sobre `$scplayer`, que MTA no permite aplicar a un player.
- **Widescreen del outro**: no se replica. El stage `outro` manda
  `wideScreen = true` en el payload, pero el cliente no lo lee. En Neon el
  widescreen se restaura en cada `releaseScriptCamera` con el valor capturado en
  el `acquire`; con el patrón de lease nuevo por corte, las barras quedarían
  pegadas al final. El outro se ve igual sin barras. El intro sí lo usa porque
  tiene un único lease.
- **HUD del outro**: el payload manda `hudHidden`, pero el cliente oculta el HUD
  incondicionalmente al entrar al stage `outro` (y lo restaura en `passed`,
  `failed` o `cleanup`).
- **Look-at de cierre**: `playback198Completed` manda `spo:lookAt` con target
  nil para soltar la mirada; el handler exige un elemento, así que ese mensaje
  no hace nada. La mirada se libera igual al limpiar la instancia.
- **Objetivo a Cesar**: el SCM usa blip sobre el ped y el auto; acá un marker +
  blip en la posición del auto (convención del gamemode).
- **Estado inicial de CJ**: 15% de vida, $19.250 y 1 satchel (arma 39). El
  satchel queda en el inventario sin equipar (`currentWeapon = 0`) para no tapar
  la animación del celular en la intro; se equipa con la rueda/teclas de arma
  como en el juego original.
- **Botes estacionados de San Fierro**: `DEF.parkedSet = "sf"` hace que el
  gamemode cree los 35 botes de la sección `cars` de los IPL de SF en la
  dimensión de la copia (`speedrun/shared/parked_vehicles.lua`). Es el tramo
  Doherty → Cesar: el SCM no da vehículo y el tráfico ambiente no genera botes.
  Quedan congelados hasta que el jugador los aborda; sin respawn dentro de la
  misma copia. El set de 35 no incluye el Tropic de `sfe_stream1` (junto al
  Squalo). No están
  en el `main.scm` ni en los IPL de texto: son IPL binarios (`*_stream*.ipl`).
- **Horario/clima del inicio**: `DEF.time = "06:36"` y `DEF.weather = "FoggySf"`
  (ID 9). El gamemode los aplica con `setTime`/`setWeather` antes de crear las
  copias (`server/environment.lua`) y restaura el estado previo al terminar la
  ronda. `Missions.validate` rechaza horarios/climas inválidos.
- **Proofs**: los objetivos que caminan llevan cohorte con
  `proofs = {bullet, fire, explosion, collision, melee}` y `neverTargeted`.
  Cesar en la escalera usa `suffersCriticalHits = false`,
  `canBeDraggedOut = false`, `onlyDamagedByPlayer = true` y `neverTargeted`.
  Los autos de objetivo se marcan `setVehicleDamageProof`; la Savanna queda
  damage-proof desde el setup del techo (`SYN1_8613`).
- **`SYN1_15`** (hint a 8-30 m de Cesar) no se reimplementa; `SYN1_02` cubre.
- **Radio**: el SCM pone Playback FM al subir a la Savanna; no se replica.
- **Modelos 330/367 del intro**: se piden en el SCM y jamás se crean (muertos en
  el binario); no se precargan.
- **Walton 478**: el original lo deja filtrado en el mundo tras la misión; acá
  se crea (está a la vista en la escena del muelle) y el cleanup lo borra.
- **Sin teclas debug del SCM**: el original permite pass instantáneo (tecla S) y
  salto al techo (space) por teclado de PS2; romperían el speedrun. Acá solo
  existe la tecla 9 del debug interno, apagada con `SPO.debug = false`.
- **Cleanup**: espejo de `SYN1_14662`: entidades destruidas, controles/cámara/
  HUD/GXT liberados y snapshot del jugador restaurado (cuando corresponde).

## Limitaciones conocidas / pendientes

1. **Skin de T-Bone**: el objetivo usa `ped = 273` (`mediatr`, el reportero) en
   `SPO.targets[2]`, mientras `SPO.models.tbone = 307` existe pero no se usa.
   Pendiente alinear el target con 307.
2. **`spo:lookAt` con target nil** no libera la mirada (el handler exige un
   elemento). Es inocuo porque el pass limpia la instancia.
3. **Payload del outro**: `hudHidden` y `wideScreen` se envían pero el cliente
   no los consume; el HUD se oculta por stage y el widescreen no se replica.
4. **`srInstanceGo`** acepta `goTick` por contrato y lo ignora.
5. **Cesar en la escalera** no tiene `proofs` completas, solo las flags de
   cohorte; si se lo quiere inmune a balas/fuego hay que sumarlas.

## Diagnóstico neon (revisión 2026-11-15)

Se corrió `neon init` sobre una **copia temporal** del resource en
`/tmp/opencode/neon-photoop-ws` (nunca sobre el repo) con
`--profile neon-pair --resource sr-photoop`. Resultado: `status: fail`,
3 errores y 40 warnings; sin errores de API inexistente, lado equivocado ni
tipos.

Errores (los conocidos del catálogo):

- `EVENT_CONFLICT onClientPlayerWeaponFire` (`client.lua:450`): el contrato
  declara 7 vs 10 parámetros. El handler usa la firma de 7
  (`weapon, ammo, ammoInClip, hitX, hitY, hitZ, hitElement`), que es la que
  entrega el evento en juego.
- `EVENT_CONFLICT onPlayerQuit` (`server/instance.lua:138` y
  `server/stages.lua:1168`): conflicto conocido del catálogo, ya documentado
  para sr-ogloc.

Warnings:

- 24 `RESOURCE_EVENT_OPAQUE` (eventos propios y de runtime sin component
  manifest aprobado).
- 4 `RESOURCE_EXPORT_OPAQUE` (`srShowMissionBigText`, `srCreateInstance`,
  `srDestroyInstance`, `srInstanceGo`).
- 12 `RESOURCE_EXPORT_PROVIDER_UNKNOWN` (`speedrun`, `story-world-runtime` y
  `native-task-runtime` no están declarados en este proyecto de un solo
  resource; sí están declarados en `speedrun/meta.xml`).

No hay que correr `neon init` en el repo: crearía `.neon/`, `.neon-tooling/` y
`NEON_AGENT.md`, y todo `server/**` commiteado entra en los tarballs del
release.

## Validación en juego

Ya validado en local (2026-11-14):

- Intro completo y skip por teclado/click.
- Spawn diferido de Cesar, subida al auto y viaje al mirador.
- Salida nativa de Cesar y de los cuatro objetivos.
- Pose del techo en `freeze` con cámara 43.
- Las cuatro fotos con encuadre/zoom/ángulo.
- Outro completo, playback 197/198 y pass aceptado por la base
  (`SRPHOTOOP|PASS|...|accepted=true`, `SR|finish|...`).

Queda por mirar en cada run:

1. Skin de T-Bone (273 vs 307).
2. Ventanas de heading por objetivo, sobre todo la pausa de Jizzy.
3. Velocidad 0.6 del playback 191.
4. Comportamiento si se reinicia `native-task-runtime` o
   `story-world-runtime` en medio de la misión: debe fallar limpio y restaurar
   al jugador.
5. En producción, revisar `logs/server.log` con `[sr-photoop-jsonl]`,
   `[sr-photoop]` y `SRPHOTOOP|`.
6. El registro del tiempo depende del gamemode (`speedrun`), no de
   `sr-photoop`: la misión solo llama `reportCompleted`.

## Comandos del flujo (AGENTS)

```bash
cd "server/mods/deathmatch/resources/[gamemodes]/[speedrun]/speedrun/tests"
npm test   # 91 tests de regresión (2026-11-15)

cd "server/mods/deathmatch/resources"
luac -p "[gamemodes]/[speedrun]/[misiones]/sr-photoop"/{shared.lua,client.lua,server/stages.lua,server/instance.lua}
```

`neon check` no está disponible sin un workspace inicializado. Si se quiere
repetir el diagnóstico, hacerlo sobre una copia temporal como la de esta
revisión, no en la raíz del repo.