# sr-photoop — cobertura y decisiones (Photo Opportunity, `SYN1`)

Fuente: `main.scm GTA SA 1.01.txt`, mision 58 (`:SYN1`, lineas 220731-223431).
Referencia de arquitectura: `sr-ogloc` (mismo contrato con el gamemode `speedrun`).

## Flujo implementado

| Stage (server) | SCM | Detalle |
| --- | --- | --- |
| `scene:intro_call` | `SYN1_3538`-`5223` | Llamada telefonica en el garaje de Doherty: camara fija + dolly de 3500 ms con easing (`moveScriptCamera`/`trackScriptCamera`), CJ con telefono (`PED/phone_in`+`phone_talk`), audio 25304-25312 y 10401 con subtitulos `MCES10A`-`MCES10J` (la linea 1 no lleva subtitulo en el SCM). Skipeable (space/enter/f/click). |
| `go_cesar` | `34@=1` | Cesar (292) junto a su Savanna (567, `_LVA4L__`, color 3/3) en `-54.0, -432.0` con `BOMBER/bom_plant_loop`. Objetivo `SYN1_02`. Al tomar el volante de la Savanna, Cesar sube de acompanante (occupancy). Fails: `SYN1_06` (Cesar), `SYN1_08` (auto). |
| `drive_vantage` | `34@=2-3` | Viaje con Cesar hasta `-2163.49, -2404.16` (radio 4, swept). Dialogo `SYN1_FC`/`SYN1_FD` a +3500 ms. Al llegar: Cesar baja y sube la escalera (secuencia 385@ con 7 `go_to`). Objetivo `SYN1_13`, luego `SYN1_14` al borde. |
| `climb_roof` -> `rooftop_prepare` -> `rooftop` | `SYN1_8362`-`8726` | Fade 100 ms: Savanna re posicionada (`-2160.06, -2409.63, h191.19`), health 1000, damage-proof, wanted 0, camara (43) x30000, ayuda `SYN1_44`, texto `SYN1_12`. Pose: `freeze` por default (CJ congelado en el borde con aim/fire/zoom); el PCJ-600 invisible + `attachElements` del SCM queda solo documentado (rompe el ped en MTA). Playback 190 (Ryder) a +8 s, dialogo `SYN1_IA` a +10 s. |
| fotos (rooftop) | `35@=0..13` | 4 objetivos encadenados por foto: Ryder (Picador 600 `_SHERM__`, pasajero Balla 102, playback 190), T-Bone (ZR-350 477, playback **191 a 0.6**), Toreno (Washington 421 `_OMEGA__`, playback 192), Jizzy (Broadway 575 `HO_2_HO_` color 123/5, mujer 237, playback 193; Walton 478 de apoyo; playback 194 de salida cuando Jizzy pausa en `route[2]`). Cada uno: playback -> salida nativa (`leave_car` en el cliente) -> blip + `SYN1_04` + cohorte `sequence` (`go_to` walk) -> foto validada. Comentario de audio por foto (`SYN1_ZK/ZN/ZW/ZM`). Fail `SYN1_09` si el objetivo muere o llega a la plaza (ultimo waypoint < 2.5 m) sin foto. |
| `outro` | `SYN1_12744`-`14536` | Escalera (camara en el hueco, Cesar camina con cohorte, CJ teleportado al pie en negro), 4500 ms, warps a la Savanna, playback 197 con corte de camara a +1 s (track) y +6 s (muelle), al terminar: CJ baja, +2000 ms Cesar al volante + `SYN1_YH` + camara A, +1000 `SYN1_YJ` (look-ats), +1000 `SYN1_YK` + camara B + playback 198, +3000 ms pass. |
| pass | `SYN1_14568` | `reportCompleted` (la base muestra `M_PASSR` con respeto 15 + tune), camara 24 de munichon. |

## Validacion de foto (reemplazo de `has_char_been_photographed`)

En el frame del disparo de la camara (43), `onClientPlayerWeaponFire` (solo player local):

1. **Encuadre/oclusion**: tres vias (la primera que acierta define la foto):
   `direct` (`hitElement == ped`, rayo del disparo), `frame` (torso a +0.8 del
   origen, dentro de pantalla por `getScreenFromWorldPosition` y con
   `isLineOfSightClear` camara->torso ignorando al ped) o `muzzle` (rayo de
   `getPedWeaponMuzzlePosition` al torso con el ped como primer impacto). Los
   snippets de la wiki no alcanzan solos: `getPlayersInPhotograph` solo itera
   players y agrega a cualquiera a pie; `isElementInPhotograph` apunta al origen
   (a los pies) y no mide zoom. El zoom es condicion separada (punto 2).
2. **Zoom** (`get_camera_fov < 20.0`): FOV horizontal efectivo derivado de la
   matriz de render con dos rayos (`getWorldFromScreenPosition` centro y borde
   derecho) porque `getCameraFieldOfView` solo devuelve el override de
   `setCameraFieldOfView`, no el zoom vivo del aim.
3. **Angulo**: el SCM (`SYN1_9430`) **rechaza** el heading dentro de
   [120, 240] (`338@=120`, `339@=240`): con `if or heading>240 / 120>heading`
   seguido de `goto_if_false @SYN1_9607` (el print de `SYN1_10`), la foto solo
   cuenta cuando el OR es verdadero, o sea **fuera** del rango. No es una
   ventana de tiempo: el mirador queda al norte de la ruta, asi que [120,240]
   es el objetivo de espaldas. En el primer tramo Ryder camina al oeste
   (rot ~68-86) y ya se lo puede fotografiar apenas baja del auto; los tramos
   con rot 120-233 son los que muestran `SYN1_10`.

Veredicto -> `spo:photo` al server: `ok` avanza el objetivo; `no_zoom` muestra
`SYN1_05`; `bad_angle` muestra `SYN1_10`. Foto sin encuadre: nula y trazada como
`no_frame` al server log. Con `SPO.debug` (apagado en produccion) un HUD
(`onClientRender`) muestra en vivo `target rot=... OK/NO fov=... OK/NO` para no
adivinar el momento del disparo.

## Decisiones y simplificaciones (vs SCM)

- **Occupancy tras placement ready**: `createStoryScmVehicle` reserva el auto
  mientras vive el placement; pedir una occupancy en ese estado rechaza con
  "overlaps another story world operation" (falla real del run del
  14-11 17:59). Los warps del objetivo van dentro del `onReady` del placement
  (deferido 50 ms); los peds se crean igual antes.

- **IDs de skin**: el SCM no usa IDs de `ped.ide` para los actores: llama
  `load_special_character N 'NOMBRE'` con N como slot destino arbitrario, asi
  que la identidad es el nombre. En MTA esos personajes tienen ID fijo
  (Character Skins, pagina 290-312): CESAR 292, RYDER (ryder2) 300, TBONE 307,
  TORINO 295, JIZZY 296, mas Balla 102 y mujer 237. 273 es "mediatr" (el
  reportero): skin equivocada de T-Bone hasta el fix del 14-11.
- **Items de cohorte**: toda secuencia de cohortes exige `task` y `timeout`
  por item ("etape de sequence N invalide"); `goToItems` arma los `go_to` para
  escalera, ruta de objetivos y stairRoute del outro.
- **Pose del techo**: `attachElements` sobre un PLAYER en MTA rompe el ped
  client-side (arma 0, controles muertos; confirmado 14-11): el truco del SCM
  era sobre chars. Default `poseMode = "freeze"`; el camino attach queda en el
  codigo por si se necesita para un char. La rotacion del SCM
  (`attach_char_to_bike ... Facing.Left` sobre el PCJ con heading 141.2754)
  se replica con `poseHeading = 231.2754`: sin eso CJ conserva el heading con
  el que venia manejando y queda mirando para cualquier lado.
- **Salida del auto**: `leave_car` no puede ir en la cohorte — el runtime exige
  `member.vehicle` en el descriptor y a la vez mata la cohorte por sample de
  500 ms cuando el miembro deja ese asiento ("siege de cohorte perdu";
  confirmado 14-11 18:28) — y `removePedFromVehicle` server-side lo
  teletransporta al techo del auto sin animacion (confirmado por el usuario).
  Solucion: el cliente ejecuta la nativa `leave_car` con `setPedTaskSequence`
  (`spo:pedExit`, `neon:function:setPedTaskSequence`, client-side global) y el
  server sondea `isPedInVehicle` cada 100 ms hasta que el ped pisa el piso;
  recien ahi arranca la cohorte de `go_to` (sin `vehicle` declarado) y se manda
  el blip/`SYN1_04`. Fallback a los 3 s: `removePedFromVehicle`. Se usa tanto
  para los objetivos como para Cesar al llegar al mirador.
- **Playback 197 (outro) y player driver**: `startVehiclePlayback` devuelve
  false con un jugador de conductor (catalogo: "false for ... player drivers");
  el SCM manda a CJ al volante y arranca el playback, cosa imposible en Neon.
  Se crea un doble ped con el modelo del jugador en el asiento 0, el jugador
  queda oculto (`setElementAlpha 0`, sin colisiones) y vuelve junto al auto al
  terminar 197. El 198 ya lo maneja Cesar (ped), asi que no aplica.
- **RPC cliente->server**: `spo:photo` y `spo:debugJump` reciben `token` como
  primer argumento y lo comparan con `mission.token`; `Instance.send` ya lo
  antepone en sentido server->cliente. Omitirlo en la firma hace que `key`
  reciba el token y el reporte se descarte en silencio (bug del 14-11 18:48:
  siete `photo ok` en cliente, cero `photo_report` en el server).
- **Skip a `climb_roof` y Cesar**: el debug jump no pasa por `arriveVantage` y
  `setElementPosition` sobre el Savanna no mueve a los ocupantes; Cesar quedaba
  en el punto de encuentro (o bajo el mapa, z=-62) mientras la cohorte lo hacia
  caminar 2.5 km. `ensureCesarAtVantage()` lo reubica al pie de la escalera si
  esta a mas de 30 m (confirmado 14-11 19:51 run 2).
- **Comentarios de audio**: el SCM tiene una maquina de estados (`337@`) que
  reparte 3 lineas de charla por fase; acá se toca una por foto (la final de
  cada gap: elementos 27/30/39/29 -> `SYN1_ZK/ZN/ZW/ZM`).
- **Pausa de Jizzy**: el SCM encadena `leave_car`, `go_to wp1`,
  `task_stand_still 1500` y recien despues el resto de la caminata
  (`SYN1_11750`). Esa pausa es la unica ventana con heading valido: el resto
  del recorrido mira al sur (rango rechazado) y el auto queda parado en wp1.
  Se implementa con `setPedStandStill` (nativa client-side) tras la salida y
  retrasando la cohorte de caminata `pauseMs + 100`; el playback 194 del
  Broadway arranca en ese mismo punto, como el `get_sequence_progress == 1`
  del SCM (antes se disparaba por proximidad a `route[2]`).
- **Camara de script (Neon)**: cada corte del outro libera el lease y re-adquiere
  uno nuevo (patron `fixedCamera` de sr-ogloc), sin `persist`/`reset`/`nearClip`.
  Reutilizar el lease con varios `setScriptCameraFixed` deja la camara clavada
  en la posicion del lease anterior: los `fixed` devuelven true pero no
  reposicionan (el `track` si entra). `setScriptCameraPersist(pos=true)` retiene
  la posicion vieja y empeora el caso. Fallback a `setCameraMatrix` si
  `fixed`/`track` devuelven false, con log `SRPHOTOOP|camera|...`.
  Ojo con el orden de los locales: `clientLog` tiene que estar declarado antes
  de `applyCamera`; cuando estaba despues, la llamada resolvia a un global nil y
  el handler abortaba justo despues de `fixed`, dejando el outro en negro (el
  `fade-in` nunca corria).
  `releaseCamera` hace `resetScriptCamera` antes de `releaseScriptCamera`: si el
  lease se suelta a mitad de un `moveScriptCamera` (skip del intro), GTA deja la
  interpolacion de posicion congelada en ese punto y el lease siguiente la
  hereda — los `fixed` devuelven true pero la camara no se mueve (visto 14-11
  21:11: camara clavada en el 50% del dolly del intro, -2027.3/140.4/34.5).
- **Outro escalera**: CJ se teleporta al pie durante el negro (la camara mira
  el hueco de escalera); Cesar baja caminando con su cohorte. El SCM hace
  caminar a ambos con una secuencia sobre `$scplayer`, que MTA no permite
  aplicar a un player.
- **Timing del dialogo del muelle**: el SCM entra al estado de la escena cuando
  TERMINA el playback 197 y recien ahi espera 2000 ms (`SYN1_13795`); antes se
  restaba el tiempo desde el inicio del playback y la escena arrancaba pegada
  al final de 197. Las tres lineas van en una sola cola (`spo:audio` con el
  array): el SCM las reproduce de a una esperando `has_mission_audio_finished`
  (slots 332@/333@), y mandarlas sueltas hacia que `playQueue` cortara la linea
  en curso. Los cortes de camara y los `lookAt` siguen en su propia linea de
  tiempo (2000 / +1000 / +1000).
- **Cierre de la cinematica**: `SYN1_14397` hace `restore_camera_jumpcut`,
  `set_camera_behind_player` y `switch_widescreen False` antes del pass. Se
  replica con `spo:camera {kind="restore"}` (libera el lease de camara de
  script y devuelve la camara al jugador) mas `releaseCamera()` en el stage
  `passed`.
- **Widescreen del outro**: no se replica (`switch_widescreen True` del SCM).
  En Neon el widescreen se restaura en cada `releaseScriptCamera` con el valor
  capturado en el `acquire`, y con el patron de lease nuevo por corte se
  libera antes de que termine la animacion de salida: las barras quedan
  pegadas al final. El intro si lo usa porque tiene un unico lease y su release
  restaura OFF.
- **Sin teclas debug del SCM**: el original permite pass instantaneo (tecla S)
  y salto al techo (space) por PS2 keyboard; romperian el speedrun.
- **Objetivo a Cesar**: el SCM usa blip sobre el ped y el auto; acá un marker
  + blip en la posicion del auto (convencion del gamemode).
- **Estado inicial de CJ**: 15% de vida, $19.250 y 1 satchel (arma 39). El
  satchel queda en el inventario sin equipar (`currentWeapon = 0`) para no
  tapar la animacion del celular en la intro; se equipa con la rueda/teclas de
  arma como en el juego original.
- **Botes estacionados de San Fierro**: `DEF.parkedSet = "sf"` hace que el
  gamemode cree los 35 botes de la seccion `cars` de los IPL de SF en la
  dimension de la copia (speedrun/shared/parked_vehicles.lua). Es el tramo
  Doherty -> Cesar: el SCM no da vehiculo, y el trafico ambiente no genera
  botes. Quedan congelados hasta que el jugador los aborda; sin respawn dentro
  de la misma copia. Se excluye el Tropic de `sfe_stream1` (junto al Squalo).
  No estan en el `main.scm` ni en los IPL de texto: son IPL binarios
  (`*_stream*.ipl`), ver el encabezado de la tabla.
- **Horario/clima del inicio**: `DEF.time = "06:36"` y `DEF.weather =
  "FoggySf"` (ID 9). El gamemode los aplica con `setTime`/`setWeather` antes
  de crear las copias (server/environment.lua) y restaura el estado previo al
  terminar la ronda. `Missions.validate` rechaza horarios/climas invalidos.
- **`SYN1_15`** (hint a 8-30 m de Cesar) no se reimplementa; `SYN1_02` cubre.
- **Radio**: el SCM pone Playback FM al subir a la Savanna; no se replica.
- **Modelos 330/367 del intro**: se piden en el SCM y jamas se crean (muertos
  en el binario); no se precargan.
- **Walton 478**: el original lo deja filtrado en el mundo tras la mision; acá
  se crea (esta a la vista en la escena del muelle) y el cleanup lo borra.
- **Proofs**: objetivos con cohorte `proofs` completas al caminar + autos con
  `setVehicleDamageProof` (el SCM usa `SET_CAR_PROOFS` en todos). Savanna de
  Cesar queda damage-proof desde el setup del techo (`SYN1_8613`).
- **Cleanup**: espejo de `SYN1_14662`: entidades destruidas, controles/camara/
  HUD/GXT liberados, snapshot del jugador restaurado.

## Diagnostico neon (init/check sobre el workspace)

`neon init` con todos los resources del proyecto termina `status: fail` y hace
rollback de los archivos por los errores CONOCIDOS del catalogo (mismo
comportamiento que sr-ogloc; AGENTS.md lo documenta):

- `EVENT_CONFLICT onClientPlayerWeaponFire` (client.lua): el contrato del
  evento tiene 7 vs 10 parametros segun definicion (el catalogo lo marca
  `conflict`). El handler esta escrito tolerante; verificar en juego el orden
  real de parametros.
- `EVENT_CONFLICT onPlayerQuit` (instance.lua, stages.lua): conflicto conocido
  del catalogo, ya documentado para sr-ogloc.
- `RESOURCE_EVENT_OPAQUE` / `RESOURCE_EXPORT_OPAQUE` / `RESOURCE_EXPORT_UNKNOWN`:
  warnings porque nuestros resources no tienen component manifest aprobado;
  los exports cruzados que usamos SI estan declarados en los meta.xml de
  `native-task-runtime` y `story-world-runtime` (verificado a mano).

No hay errores de API inexistente, lado equivocado ni tipos para sr-photoop.

## Spike a validar en juego (orden sugerido)

Con la tecla **9** (activa solo con `SPO.debug`, apagado en produccion) se salta a la seccion
siguiente segun el stage: `go_cesar` crea a Cesar/Savanna y teleporta al lado;
`drive_vantage` warpea a ambos al marker de Angel Pine; `climb_roof` arma el
techo y lanza el objetivo 1 sin el delay de 8 s; `rooftop` con foto pendiente
lanza el objetivo, con foto tomada va al outro; `outro` pasa la mision.

1. **Camara 43**: dar la camara y confirmar que `onClientPlayerWeaponFire`
   dispara con la camara y que `hitElement` trae el ped apuntado; contrastar
   el FOV derivado (`clientLog photo ...`) contra el zoom real. El trace
   `rooftop_armed` deja poseMode/weapon/attached en el jsonl.
2. **Intro (camara)**: orden SCM aplicado (reset -> persist -> fixed -> dolly);
   el dolly debe quedar abajo en CJ al terminar sin volver arriba.
2. **Spawn diferido de Cesar/Savanna (SYN1_6549)**: acercarse a <= 150 m del
   punto de Flint County; verificar en `logs/server.log` el `placement` ready,
   la Savanna apoyada en el piso, manejable, con Cesar animado al lado. Si el
   placement no calibra (syncer no streamea), subir el umbral en `validateMission`.
3. **`activateVehicle`**: Savanna al ready del placement; autos de objetivos
   tras la occupancy y antes del playback; Walton (utileria) sin fail critico.
4. **Pose del techo**: `poseMode = "freeze"` es el default; CJ congelado en el
   borde, rotado a `poseHeading` (231.2754), con aim/fire/zoom de la camara 43.
   El camino `attach` (PCJ invisible) queda descartado para players.
5. **Recordings 190-194/197/198**: `requestVehicleRecording` disponible y
   trazas con memoria finita; confirmar velocidad 0.6 en 191.
6. **Cohortes `go_to`**: comprobar el esquema de descriptores aceptado por
   `setPedTaskSequence` via cohorte (`movement`, `timeout`); si el nativo exige
   otro campo, ajustar en `SPO`/`dispatchWalk`.
7. **Recorrido completo**: intro -> Cesar -> viaje -> techo -> 4 fotos -> outro
   -> pass; revisar `logs/server.log` con `[sr-photoop-jsonl]` y
   `[sr-photoop]` PASS.

## Comandos del flujo (AGENTS)

```bash
cd "server/mods/deathmatch/resources/[gamemodes]/[speedrun]/speedrun/tests"
npm test   # 82 tests de regresion

cd "server/mods/deathmatch/resources"
neon self-test --json
luac -p "[gamemodes]/[speedrun]/[misiones]/sr-photoop"/{shared.lua,client.lua,server/stages.lua,server/instance.lua}
```

`neon init`/`check` fallan con los diagnósticos conocidos listados arriba
(rollback incluido); no son errores del resource.
