Stages = {}
local serial = 0

addEvent("spo:barrierDone", true)
addEvent("spo:photo", true)

-- Contratos nativos que puede dejar de publicar un runtime incluido si se
-- reinicia despues de este resource; declararlos aca mantiene adjuntables los
-- handlers sin importar el orden de carga.
addEvent("onStoryScmVehicleStateChange", false)
addEvent("onStoryVehicleOccupancyStateChange", false)
addEvent("onNativeTaskCohortStateChange", false)
addEvent("onNativeRecordedVehiclePlaybackStateChange", false)
addEvent("onStoryWorldRuntimeStopping", false)
addEvent("onNativeTaskRuntimeStopping", false)

local function createMission(inst)
local mission = inst
-- Las coordenadas de set_char_coordinates del SCM son Z de script; para un
-- ped/jugador en MTA hay que sumar 1.0. No aplica a camaras ni vehiculos.
local SCM_PED_Z = 1.0
local function pedZ(z) return z + SCM_PED_Z end
-- Items de secuencia go_to para cohortes. El runtime exige task y timeout por
-- item ("etape de sequence N invalide" si falta). Acepta puntos array-style
-- {x,y,z} (escalera) y table-style {x=,y=,z=,movement=} (stairRoute).
local function goToItems(points, defaultMovement)
    local items = {}
    for _, point in ipairs(points) do
        items[#items + 1] = {task = "go_to",
                             x = point.x or point[1], y = point.y or point[2],
                             z = pedZ(point.z or point[3]),
                             movement = point.movement or defaultMovement or "walk",
                             timeout = -2}
    end
    return items
end
-- Declaraciones adelantadas: el monitor de 250 ms referencia a estos pasos.
local failMission, passMission, validateMission
local beginGoCesar, setupRoof, beginOutro, spawnCesar
local spawnTarget, advancePhoto

local function trace(event, data)
    if not mission then return end
    local record = {event = event, run = mission.id, stage = mission.stage, tick = getTickCount()}
    for key, value in pairs(type(data) == "table" and data or {}) do
        if type(value) ~= "userdata" then record[key] = value end
    end
    outputServerLog("[sr-photoop-jsonl] " .. tostring(toJSON(record, true)):gsub("[\r\n]", ""))
end

local function participants()
    local result = {}
    for player in pairs(mission.players) do
        if isElement(player) then result[#result + 1] = player end
    end
    return result
end

local function rememberTimer(timer)
    mission.timers[#mission.timers + 1] = timer
    return timer
end

-- Timer acotado al ciclo de vida de la mision: los pasos del SCM encadenados
-- con wait/marcos de tiempo se traducen a later(ms).
local function later(ms, fn)
    return rememberTimer(setTimer(function()
        if mission and not mission.finishing and not mission.cleaning then fn() end
    end, ms, 1))
end

local function snapshotPlayer(player)
    local x, y, z = getElementPosition(player)
    local rx, ry, rz = getElementRotation(player)
    return {x = x, y = y, z = z, rx = rx, ry = ry, rz = rz, interior = getElementInterior(player),
            dimension = getElementDimension(player), frozen = isElementFrozen(player), alpha = getElementAlpha(player),
            collisions = getElementCollisionsEnabled(player), health = getElementHealth(player), armor = getPedArmor(player),
            model = getElementModel(player)}
end

local function restorePlayer(player, state)
    if not isElement(player) then return end
    if isPedInVehicle(player) then removePedFromVehicle(player) end
    setElementInterior(player, state.interior)
    setElementDimension(player, state.dimension)
    if state.model and getElementModel(player) ~= state.model then setElementModel(player, state.model) end
    setElementPosition(player, state.x, state.y, state.z)
    setElementRotation(player, state.rx, state.ry, state.rz)
    setElementFrozen(player, state.frozen)
    setElementAlpha(player, state.alpha)
    setElementCollisionsEnabled(player, state.collisions)
    setElementHealth(player, math.max(1, state.health))
    setPedArmor(player, state.armor)
    toggleAllControls(player, true, true, true)
end

local function track(element)
    if not isElement(element) then return false end
    mission.entities[#mission.entities + 1] = element
    setElementDimension(element, mission.dim)
    return element
end

local function createScmPed(model, position)
    local ped, reason = exports["story-world-runtime"]:createStoryScmPed(
        model, position[1], position[2], position[3], position[4] or 0, mission.dim)
    if not ped then return false, reason end
    return track(ped)
end

-- El runtime deja el auto frozen y sin colisiones (server.lua:131-132); la
-- restauracion de fisica es del llamador, como en sr-ogloc.
local function activateVehicle(vehicle)
    if not isElement(vehicle) then return end
    setElementVelocity(vehicle, 0, 0, 0)
    setElementAngularVelocity(vehicle, 0, 0, 0)
    setElementCollisionsEnabled(vehicle, true)
    setElementFrozen(vehicle, false)
end

-- opts.activate: activar fisica al confirmar el placement (ready del syncer).
-- opts.critical: un placement fallido mata la mision (un auto de utileria no).
-- opts.onReady: callback tras liberar la reserva; mientras el placement vive
-- el auto queda reservado y la occupancy lo rechaza ("overlaps another story
-- world operation", server.lua:1392).
local function createScmVehicle(model, position, syncer, opts)
    opts = opts or {}
    local handle, vehicle, reason = exports["story-world-runtime"]:createStoryScmVehicle(
        model, position[1], position[2], position[3], position[4] or 0, mission.dim,
        syncer or mission.leader, {timeout = 15000})
    if not handle then return false, false, reason end
    track(vehicle)
    mission.vehiclePlacements[handle] = {vehicle = vehicle}
    mission.placementWaiters[handle] = {vehicle = vehicle,
                                        activate = opts.activate == true,
                                        critical = opts.critical == true,
                                        onReady = type(opts.onReady) == "function" and opts.onReady or nil}
    return vehicle, handle
end

local function cancelCohort(name)
    local handle = mission and mission.cohorts[name]
    if isElement(handle) and not mission.nativeTaskStopping then
        exports["native-task-runtime"]:cancelNativeTaskCohort(handle)
    end
    if mission then
        mission.cohorts[name] = nil
        mission.cohortStates[name] = nil
        mission.cohortCallbacks[name] = nil
    end
end

local function cancelPlayback(handle)
    if isElement(handle) and not (mission and mission.nativeTaskStopping) then
        exports["native-task-runtime"]:cancelNativeRecordedVehiclePlayback(handle)
    end
end

local function releasePlacement(handle)
    if isElement(handle) and not mission.storyWorldStopping then
        exports["story-world-runtime"]:releaseStoryScmVehicle(handle)
    end
end

local function releaseOccupancy(handle)
    if isElement(handle) and not mission.storyWorldStopping then
        exports["story-world-runtime"]:releaseStoryVehicleOccupancy(handle)
    end
end

local function setStage(stage, payload)
    mission.stage = stage
    mission.stageStartedAt = getTickCount()
    trace("stage", {value = stage})
    Instance.send(mission, "spo:stage", stage, payload or {})
end

-- cameraOnly deja habilitados solo apuntar/disparar la camara de fotos (el
-- resto de controles queda apagado mientras dura la pose del techo).
local function setControls(player, enabled, cameraOnly)
    if not isElement(player) then return end
    if enabled then
        toggleAllControls(player, true, true, true)
        return
    end
    toggleAllControls(player, false, true, true)
    if cameraOnly then
        toggleControl(player, "fire", true)
        toggleControl(player, "aim_weapon", true)
        toggleControl(player, "change_camera", true)
        toggleControl(player, "zoom_in", true)
        toggleControl(player, "zoom_out", true)
    end
end

local function stopPose()
    if isElement(mission.posePlayer) then
        detachElements(mission.posePlayer)
        setControls(mission.posePlayer, true)
    end
    mission.posePlayer, mission.poseBike = nil, nil
end

-- Truco del SCM (attach_char_to_bike sobre una PCJ-600 invisible y congelada)
-- para fijar a CJ en el borde del techo. SPO.roof.poseMode == "freeze" usa el
-- plan B: jugador congelado con controles de camara.
local function armPose()
    if not isElement(mission.leader) then return false end
    local pose = SPO.roof.poseBike
    if SPO.roof.poseMode == "attach" then
        local bike = createVehicle(SPO.models.pcj600, pose[1], pose[2], pose[3], 0, 0, pose[4])
        if not bike then return false end
        track(bike)
        setElementFrozen(bike, true)
        setVehicleEngineState(bike, false)
        setElementAlpha(bike, 0)
        attachElements(mission.leader, bike, pose.offset[1], pose.offset[2], pose.offset[3],
                       0, 0, pose.rotZ)
        mission.poseBike = bike
        mission.posePlayer = mission.leader
    else
        setElementFrozen(mission.leader, true)
    end
    setControls(mission.leader, false, true)
    return true
end

local function elementNear(element, x, y, z, radius)
    if not isElement(element) then return false end
    local ex, ey, ez = getElementPosition(element)
    return getDistanceBetweenPoints3D(ex, ey, ez, x, y, z) <= radius
end

-- Distancia minima (2D) del punto (mx,my) al segmento (ax,ay)-(bx,by): a alta
-- velocidad el auto puede saltarse el radio del marker entre ticks de 250 ms.
local function segmentDistance2D(ax, ay, bx, by, mx, my)
    local dx, dy = bx - ax, by - ay
    local lenSq = dx * dx + dy * dy
    if lenSq <= 0.0001 then
        return math.sqrt((mx - ax) * (mx - ax) + (my - ay) * (my - ay))
    end
    local t = ((mx - ax) * dx + (my - ay) * dy) / lenSq
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    local px, py = ax + t * dx, ay + t * dy
    return math.sqrt((mx - px) * (mx - px) + (my - py) * (my - py))
end

local missionLastPos = {}
local function nearSwept(player, x, y, z, radius)
    local px, py, pz = getElementPosition(player)
    local prev = missionLastPos[player]
    local d
    if prev and prev.stage == mission.stage then
        d = segmentDistance2D(prev.x, prev.y, px, py, x, y)
    else
        d = math.sqrt((px - x) * (px - x) + (py - y) * (py - y))
    end
    missionLastPos[player] = {x = px, y = py, z = pz, stage = mission.stage}
    if d > radius then return false end
    return math.abs(pz - z) <= radius + 8
end

local function activeTarget()
    local index = mission.photoIndex
    if not index then return nil end
    return mission.targets[index], index
end

local function clearMission(restore)
    if not mission or mission.cleaning then return end
    mission.cleaning = true
    for _, timer in ipairs(mission.timers) do if isTimer(timer) then killTimer(timer) end end
    for _, handle in pairs(mission.playbacks) do cancelPlayback(handle) end
    for name in pairs(mission.cohorts) do cancelCohort(name) end
    for handle in pairs(mission.vehiclePlacements) do releasePlacement(handle) end
    for handle in pairs(mission.vehicleOccupancies) do releaseOccupancy(handle) end
    if mission.playerModelLease and isElement(mission.playerModelLease) and not mission.storyWorldStopping then
        exports["story-world-runtime"]:releaseStoryPlayerModelLease(mission.playerModelLease)
    end
    mission.playerModelLease = nil
    stopPose()
    Instance.send(mission, "spo:cleanup", mission.id)
    for _, element in ipairs(mission.entities) do if isElement(element) then destroyElement(element) end end
    if restore then
        for player, snapshot in pairs(mission.players) do
            if isElement(player) then restorePlayer(player, snapshot) end
        end
    end
    mission = nil
end

failMission = function(reason, textKey)
    if not mission or mission.finishing then return end
    mission.finishing = true
    setStage("failed", {reason = reason, textKey = textKey})
    trace("failure_requested", {reason = reason, textKey = textKey})
    Instance.reportFailed(mission, reason)
    trace("FAIL", {reason = reason, textKey = textKey})
    outputServerLog("[sr-photoop] FAIL: " .. tostring(reason))
    rememberTimer(setTimer(function() clearMission(true) end, 5000, 1))
end

-- Barrera de escena: el server espera el ACK del cliente (con su camara, audio
-- y skip) antes de reconstruir el mundo.
local function barrier(kind, name, callback, payload)
    mission.sceneSerial = mission.sceneSerial + 1
    local current = {id = mission.sceneSerial, kind = kind, name = name, waiting = {}, callback = callback}
    mission.barrier = current
    for _, player in ipairs(participants()) do current.waiting[player] = true end
    setStage(kind .. ":" .. name)
    Instance.send(mission, "spo:scene", current.id, name, mission.leader, payload or {})
    rememberTimer(setTimer(function()
        if mission and mission.barrier == current then
            failMission(kind .. " " .. name .. " no termino")
        end
    end, 150000, 1))
end

local function occupancy(warps, callback)
    local handle, reason = exports["story-world-runtime"]:createStoryVehicleOccupancy(
        mission.leader, warps, {stepDelay = 100, timeout = 15000, stageActors = true})
    if not handle then return failMission("occupancy rechazada: " .. tostring(reason)) end
    mission.vehicleOccupancies[handle] = {callback = callback, count = #warps}
    trace("occupancy", {phase = "requested", count = #warps})
end

local function cohort(name, descriptor, callback)
    local handle, reason = exports["native-task-runtime"]:createNativeTaskCohort(
        mission.leader, descriptor, {fallbackOwners = {}})
    if not handle then return failMission("cohorte " .. name .. " rechazada: " .. tostring(reason)) end
    mission.cohorts[name] = handle
    mission.cohortCallbacks[name] = callback
    trace("cohort_create", {name = name, phase = "requested"})
    return true
end

local function playback(vehicle, recordingId, speed, key)
    local options = {}
    for name, value in pairs(SPO.playback) do options[name] = value end
    -- Sin target de rattrapage la velocidad es constante: reproduce el
    -- set_playback_speed del SCM (191 va a 0.6).
    options.pivotSpeed = speed
    options.minimumSpeed = speed
    options.maximumSpeed = speed
    local handle, reason = exports["native-task-runtime"]:createNativeRecordedVehiclePlayback(
        vehicle, recordingId, mission.leader, options)
    if not handle then return failMission("playback " .. key .. ": " .. tostring(reason)) end
    mission.playbacks[key] = handle
    trace("playback_start", {key = key, recordingId = recordingId, speed = speed})
    return handle
end

local function startMission(leader)
    if not mission or mission.started then return false, "mision ya activa" end
    if not isElement(leader) or getElementType(leader) ~= "player" then return false, "sin jugador" end
    serial = serial + 1
    mission.started = true
    mission.id = serial
    mission.leader = leader
    mission.stage = "starting"
    -- Snapshot antes que cualquier otra cosa: participants() (lease, barrier)
    -- lee mission.players y el snapshot debe capturar el estado de spawn.
    mission.players = {[leader] = snapshotPlayer(leader)}
    local modelLease, modelLeaseReason = exports["story-world-runtime"]:createStoryPlayerModelLease(participants(), 0)
    if not modelLease then
        mission.started = false
        return false, "preparacion de CJ rechazada: " .. tostring(modelLeaseReason)
    end
    mission.playerModelLease = modelLease

    if isPedInVehicle(leader) then removePedFromVehicle(leader) end
    setElementInterior(leader, 0)
    setElementDimension(leader, mission.dim)
    -- Arrancar congelado en el punto del SCM: la escena del intro hace el resto.
    setElementPosition(leader, SPO.intro.player[1], SPO.intro.player[2], pedZ(SPO.intro.player[3]))
    setElementRotation(leader, 0, 0, SPO.intro.player[4])
    setElementFrozen(leader, true)
    setElementCollisionsEnabled(leader, false)
    setControls(leader, false)
    trace("start", {leader = getPlayerName(leader)})
    Instance.send(mission, "spo:start", mission.id, leader, mission.dim)
    barrier("scene", "intro_call", function()
        if not mission or mission.finishing then return end
        beginGoCesar()
    end)
    rememberTimer(setTimer(function()
        if not mission or mission.finishing or mission.cleaning then return end
        validateMission()
    end, 250, 0))
    return true
end

beginGoCesar = function()
    local player = mission.leader
    if not isElement(player) then return end
    setElementFrozen(player, false)
    setElementCollisionsEnabled(player, true)
    setControls(player, true)
    -- Solo stage y objetivo: Cesar y su Savanna se crean cuando el jugador se
    -- acerca (spawnCesar desde validateMission).
    setStage("go_cesar", {
        objective = {SPO.cesarCar[1], SPO.cesarCar[2], SPO.cesarCar[3], markerSize = 4.0},
        textKey = "SYN1_02",
    })
end

-- SYN1_6549: spawn diferido a <= 150 m del jugador. El placement del runtime
-- exige que el syncer streamee el auto; creado a 2 km nunca calibra y queda
-- flotando, sin colisiones y congelado.
spawnCesar = function()
    if not mission or mission.cesarSpawned then return end
    mission.cesarSpawned = true
    local player = mission.leader
    local savanna = createScmVehicle(SPO.models.savanna, SPO.cesarCar, player,
                                     {activate = true, critical = true})
    if not savanna then
        mission.cesarSpawned = false
        return failMission("creacion de Savanna rechazada")
    end
    mission.savanna = savanna
    setVehicleColor(savanna, SPO.cesarCar.color1, SPO.cesarCar.color2,
                    SPO.cesarCar.color1, SPO.cesarCar.color2)
    setVehiclePlateText(savanna, SPO.cesarCar.plate)
    local cesar = createScmPed(SPO.models.cesar, SPO.cesar)
    if not cesar then return failMission("creacion de Cesar rechazada") end
    mission.cesar = cesar
    Instance.send(mission, "spo:cesar", cesar, "bom_plant_loop")
end

local function beginDriveVantage()
    if not mission or mission.finishing then return end
    if isElement(mission.savanna) then
        setElementVelocity(mission.savanna, 0, 0, 0)
    end
    setControls(mission.leader, true)
    setStage("drive_vantage", {
        objective = SPO.vantage.marker,
        textKey = "SYN1_13",
        cesar = mission.cesar,
        cesarAnim = false,
        audio = "drive",
    })
end

local function cesarJoin()
    if not mission or mission.finishing or mission.cesarJoined then return end
    mission.cesarJoined = true
    if not isElement(mission.cesar) or not isElement(mission.savanna) then
        return failMission("cesar o savanna ausentes para abordar")
    end
    -- Cesar sube como acompanante cuando el jugador toma el volante (el grupo
    -- del SCM lo hace subir solo).
    occupancy({{ped = mission.cesar, vehicle = mission.savanna, seat = 1}}, beginDriveVantage)
end

-- El debug jump a climb_roof no pasa por arriveVantage, que es quien saca a
-- Cesar del Savanna y lo deja al pie de la escalera. Si quedo lejos (o se cayo
-- del mundo cuando el auto se teleporto), reubicarlo antes de la subida.
local function ensureCesarAtVantage()
    if not mission or not isElement(mission.cesar) then return end
    local base = SPO.vantage.stairs[1]
    local cx, cy, cz = getElementPosition(mission.cesar)
    if getDistanceBetweenPoints3D(cx, cy, cz, base[1], base[2], base[3]) <= 30 then return end
    if isPedInVehicle(mission.cesar) then removePedFromVehicle(mission.cesar) end
    setElementVelocity(mission.cesar, 0, 0, 0)
    setElementPosition(mission.cesar, base[1], base[2], pedZ(base[3]))
    trace("cesar_relocated", {fromX = math.floor(cx), fromY = math.floor(cy),
                              fromZ = math.floor(cz)})
end

-- Salida del auto con animacion nativa (leave_car) ejecutada por el cliente y
-- sondeo server-side de isPedInVehicle. El runtime de cohortes no puede: un
-- leave_car de secuencia exige member.vehicle y el sample de 500 ms mata la
-- cohorte cuando el ped deja el asiento, y removePedFromVehicle teletransporta
-- al ped al techo del auto. Fallback si el cliente no puede (ped sin streamear
-- o nativa rechazada): removePedFromVehicle a los 3 s.
local function pedExitThen(ped, vehicle, key, callback)
    local done, poll = false, nil
    local function finish()
        if done then return end
        done = true
        if isTimer(poll) then killTimer(poll) end
        if not mission or mission.finishing then return end
        if isElement(ped) and isPedInVehicle(ped) then
            trace("exit_fallback", {key = key})
            removePedFromVehicle(ped)
        end
        callback()
    end
    if not isElement(ped) or not isElement(vehicle) or not isPedInVehicle(ped) then
        return finish()
    end
    Instance.send(mission, "spo:pedExit", key, ped, vehicle)
    local deadline = getTickCount() + 3000
    poll = setTimer(function()
        if done then return end
        if not isElement(ped) or not isPedInVehicle(ped) or getTickCount() >= deadline then
            return finish()
        end
    end, 100, 0)
    rememberTimer(poll)
end

local function arriveVantage()
    if not mission or mission.finishing or mission.stage ~= "drive_vantage" then return end
    if isElement(mission.savanna) then
        setElementVelocity(mission.savanna, 0, 0, 0)
        setElementAngularVelocity(mission.savanna, 0, 0, 0)
    end
    ensureCesarAtVantage()
    local roof = SPO.vantage.roof
    setStage("climb_roof", {
        objective = {roof[1], roof[2], roof[3], markerSize = roof.markerSize or 1.2},
        textKey = "SYN1_14",
        cesar = mission.cesar,
        cesarAnim = false,
    })
    -- Cesar baja del Savanna con la animacion nativa y recien ahi sube por la
    -- escalera mientras el jugador camina al borde (secuencia 385@ del SCM).
    -- La anim que traia (arreglo del auto) la pisa la secuencia.
    local cesar = mission.cesar
    pedExitThen(cesar, mission.savanna, "cesar", function()
        if not mission or mission.finishing or mission.stage ~= "climb_roof" then return end
        if not isElement(cesar) or isPedDead(cesar) then return end
        cohort("cesar_stairs", {
            members = {{ped = cesar, missionActor = true,
                        suffersCriticalHits = false, canBeDraggedOut = false,
                        onlyDamagedByPlayer = true, neverTargeted = true,
                        task = {type = "sequence", loop = false,
                                sequence = goToItems(SPO.vantage.stairs, "walk")}}},
            dependencies = {mission.leader},
        })
    end)
end

setupRoof = function()
    if not mission or mission.finishing or mission.stage ~= "climb_roof" then return end
    setStage("rooftop_prepare")
    setControls(mission.leader, false)
    -- SYN1_8499: fundido de 100 ms y reacomodo del mundo en negro.
    later(250, function()
        if not mission or mission.finishing then return end
        local player = mission.leader
        if not isElement(player) or not isElement(mission.savanna) or not isElement(mission.cesar) then
            return failMission("mundo del techo incompleto")
        end
        local roof = SPO.vantage.roof
        local park = SPO.vantage.cesarCarPark
        setElementPosition(mission.savanna, park[1], park[2], park[3])
        setElementRotation(mission.savanna, 0, 0, park[4])
        setVehicleEngineState(mission.savanna, false)
        setElementHealth(mission.savanna, 1000)
        setVehicleDamageProof(mission.savanna, true)
        setPlayerWantedLevel(player, 0)
        setElementPosition(player, roof[1], roof[2], pedZ(roof[3]))
        -- SCM: el PCJ tiene heading 141.2754 y CJ va attachado Facing.Left
        -- (231.2754). Sin esto CJ queda mirando hacia donde venia manejando.
        setElementRotation(player, 0, 0, SPO.roof.poseHeading)
        giveWeapon(player, 43, 30000, true)
        if not armPose() then return failMission("pose del techo rechazada") end
        trace("rooftop_armed", {poseMode = SPO.roof.poseMode, weapon = getPedWeapon(player),
                                attached = mission.posePlayer ~= nil})
        setStage("rooftop", {
            textKey = "SYN1_12",
            helpText = "SYN1_44",
            photoActive = true,
        })
        later(SPO.roof.ryderDelayMs, function() spawnTarget(1) end)
        later(SPO.roof.roofIntroDialogueMs, function()
            if mission and not mission.finishing then
                Instance.send(mission, "spo:audio", SPO.audio.roofIntro)
            end
        end)
    end)
end

-- SYN1_498 / 733 / 1218 / 934: un objetivo por vez, encadenados por foto.
spawnTarget = function(index)
    if not mission or mission.finishing then return end
    local config = SPO.targets[index]
    if not config then return end
    local player = mission.leader

    -- CREATE_CHAR_INSIDE_CAR del SCM: crear los actores al lado del auto; los
    -- warpea la occupancy, que espera el ready del placement (mientras este
    -- vive, el auto esta reservado y la occupancy lo rechaza).
    local driver = createScmPed(config.ped, {config.pos[1] + 1.5, config.pos[2], config.pos[3], 0})
    if not driver then return failMission("ped de " .. config.key .. " rechazado") end
    local passenger = nil
    if config.passenger then
        passenger = createScmPed(config.passenger.model,
                                 {config.pos[1] - 1.5, config.pos[2], config.pos[3], 0})
        if not passenger then return failMission("acompanante de " .. config.key .. " rechazado") end
    end
    if config.extraVehicle then
        -- Utileria del muelle: activar al ready, sin fail critico si el syncer
        -- tarda en streamearlo (queda lejos del techo).
        local extra = createScmVehicle(config.extraVehicle.model,
                                       config.extraVehicle.pos, player, {activate = true})
        if not extra then return failMission("auto de apoyo de " .. config.key .. " rechazado") end
    end

    local warps = {}
    local target
    local vehicle = createScmVehicle(config.vehicle, config.pos, player,
                                     {critical = true, activate = true,
        onReady = function(targetVehicle)
            if not target or #warps == 0 then return end
            occupancy(warps, function()
                if not mission or mission.finishing or mission.targets[index] ~= target then return end
                -- Orden de ogloc: fisica activa y playback recien con los
                -- ocupantes a bordo.
                playback(targetVehicle, config.recording, config.speed, "target:" .. config.key)
                mission.photoIndex = index
                mission.photoTaken = false
            end)
        end})
    if not vehicle then return failMission("auto de " .. config.key .. " rechazado") end
    setVehicleDamageProof(vehicle, true)
    if config.color then
        setVehicleColor(vehicle, config.color, config.color, config.color, config.color)
    elseif config.color1 then
        setVehicleColor(vehicle, config.color1, config.color2, config.color1, config.color2)
    end
    if config.plate then setVehiclePlateText(vehicle, config.plate) end

    warps[#warps + 1] = {ped = driver, vehicle = vehicle, seat = 0}
    if passenger then warps[#warps + 1] = {ped = passenger, vehicle = vehicle, seat = config.passenger.seat} end
    target = {key = config.key, vehicle = vehicle, driver = driver, passenger = passenger,
              index = index, state = "arriving"}
    mission.targets[index] = target
end

-- Playback terminado: el objetivo baja del auto con la animacion nativa y
-- camina a la reunion (open_sequence_task del SCM). Apenas pisa el piso ya es
-- fotografiable (blip + SYN1_04, como el `not is_char_in_car` del SCM).
local function dispatchWalk(target)
    if not mission or mission.finishing then return end
    local config = SPO.targets[target.index]
    if not isElement(target.driver) or isPedDead(target.driver) then
        return failMission("target_dead", "SYN1_09")
    end
    pedExitThen(target.driver, target.vehicle, "target:" .. config.key, function()
        if not mission or mission.finishing or mission.stage ~= "rooftop" then return end
        if mission.targets[target.index] ~= target or mission.photoIndex ~= target.index then return end
        if not isElement(target.driver) or isPedDead(target.driver) then
            return failMission("target_dead", "SYN1_09")
        end
        target.state = "walking"
        Instance.send(mission, "spo:photoTarget", target.key, target.driver)
        local function startWalk()
            if not mission or mission.finishing or mission.targets[target.index] ~= target then return end
            if not isElement(target.driver) or isPedDead(target.driver) then return end
            cohort("target_walk:" .. config.key, {
                members = {{ped = target.driver, missionActor = true,
                            proofs = {bullet = true, fire = true, explosion = true, collision = true, melee = true},
                            neverTargeted = true,
                            task = {type = "sequence", loop = false, sequence = goToItems(config.route, "walk")}}},
                dependencies = {mission.leader},
            })
        end
        local pause = tonumber(config.pauseMs) or 0
        if pause > 0 then
            -- SYN1_11750: el ped ya quedo en wp1 (el playback termina ahi).
            -- Se queda quieto pauseMs antes de girar al muelle; esa pausa es la
            -- unica ventana con heading valido para Jizzy. El auto de salida
            -- arranca en este punto (get_sequence_progress == 1 en el SCM).
            Instance.send(mission, "spo:pedStandStill", "target:" .. config.key,
                          target.driver, pause)
            if config.departureRecording then
                playback(target.vehicle, config.departureRecording, config.speed,
                         "target_departure:" .. config.key)
            end
            later(pause + 100, startWalk)
        else
            startWalk()
        end
    end)
end

advancePhoto = function()
    if not mission or mission.finishing or mission.photoTaken then return end
    local target, index = activeTarget()
    if not target then return end
    mission.photoTaken = true
    trace("photo_ok", {key = target.key})
    Instance.send(mission, "spo:photoTarget", nil)
    Instance.send(mission, "spo:audio", {SPO.audio.comments[index]})
    if index >= #SPO.targets then
        beginOutro()
    else
        later(150, function() spawnTarget(index + 1) end)
    end
end

beginOutro = function()
    if not mission or mission.finishing then return end
    local player = mission.leader
    mission.photoIndex = nil
    stopPose()
    setControls(player, false)
    setStage("outro", {hudHidden = true, wideScreen = true})

    local o = SPO.outro
    cancelCohort("cesar_stairs")
    -- SYN1_12768: teletransporte en negro y camara fija en el hueco de escalera.
    if isElement(mission.cesar) then
        setElementPosition(mission.cesar, o.stairsTopCesar[1], o.stairsTopCesar[2], pedZ(o.stairsTopCesar[3]))
        setElementRotation(mission.cesar, 0, 0, o.stairsTopCesar[4])
        cohort("outro_stairs", {
            members = {{ped = mission.cesar, missionActor = true,
                        suffersCriticalHits = false, canBeDraggedOut = false,
                        onlyDamagedByPlayer = true, neverTargeted = true,
                        task = {type = "sequence", loop = false,
                                sequence = goToItems(o.stairRoute)}}},
            dependencies = {player},
        })
    end
    setElementPosition(player, o.stairsBottom[1], o.stairsBottom[2], pedZ(o.stairsBottom[3]))
    setElementRotation(player, 0, 0, o.stairsTopPlayer[4])
    setElementCollisionsEnabled(player, true)
    -- armPose lo dejo congelado en el techo; el outro es una escena.
    setElementFrozen(player, false)
    -- OJO: no se manda `wide = true`. El widescreen de Neon se restaura en
    -- cada release con el valor capturado en el acquire, y con el patron de
    -- lease nuevo por corte las barras quedan pegadas al final (se libera el
    -- lease antes de que termine la animacion de salida). Sin barras el outro
    -- se ve igual y no queda letterbox colgado.
    Instance.send(mission, "spo:camera", {kind = "fixed", pos = o.stairCamera.pos,
                                          target = o.stairCamera.target,
                                          fade = "in", fadeSeconds = 0.15})

    -- SYN1_13113: 4500 ms de escena, fundido y ambos en la Savanna.
    later(o.stairWaitMs, function()
        if not mission or mission.finishing then return end
        Instance.send(mission, "spo:camera", {kind = "fade", direction = "out", seconds = 0.25})
        later(300, function()
            if not mission or mission.finishing then return end
            if not isElement(mission.savanna) or not isElement(mission.cesar) then
                return failMission("savanna o cesar ausentes para el outro")
            end
            local park = SPO.vantage.cesarCarPark
            setElementPosition(mission.savanna, park[1], park[2], park[3])
            setElementRotation(mission.savanna, 0, 0, park[4])
            if isPedInVehicle(player) then removePedFromVehicle(player) end
            if isPedInVehicle(mission.cesar) then removePedFromVehicle(mission.cesar) end
            -- Neon startVehiclePlayback rechaza "player drivers" (catalogo:
            -- false para player drivers): el SCM manda a CJ al volante y arranca
            -- el playback, pero en MTA el auto pasa a player-sync y la nativa
            -- devuelve false. Doble de CJ al volante y el jugador oculto.
            local driver = createScmPed(getElementModel(player), {park[1], park[2], park[3], 0})
            if not driver then return failMission("doble de CJ para el outro rechazado") end
            mission.outroDriver = driver
            -- Mismo tank blanco del outfit del gamemode (modelo 0 de MTA trae
            -- el negro).
            pcall(addPedClothes, driver, "vest", "vest", 0)
            trace("outro_driver", {model = getElementModel(player)})
            setElementAlpha(player, 0)
            setElementCollisionsEnabled(player, false)
            setElementFrozen(player, true)
            occupancy({
                {ped = driver, vehicle = mission.savanna, seat = 0},
                {ped = mission.cesar, vehicle = mission.savanna, seat = 1},
            }, function()
                if not mission or mission.finishing then return end
                local g = SPO.outro.gasCamera
                Instance.send(mission, "spo:camera", {kind = "fixed", pos = g.pos, target = g.target,
                                                      fade = "in", fadeSeconds = 0.1})
                -- La nativa exige vehiculo no congelado.
                setElementFrozen(mission.savanna, false)
                playback(mission.savanna, SPO.outro.recording197, 1.0, "outro:197")
                mission.outro197StartedAt = getTickCount()
                later(1000, function()
                    if mission and mission.playbacks["outro:197"] then
                        Instance.send(mission, "spo:camera",
                                      {kind = "trackPoint", target = SPO.outro.gasTrack, ms = 1000})
                    end
                end)
                later(6000, function()
                    if mission and mission.playbacks["outro:197"] then
                        local p = SPO.outro.pierCamera
                        Instance.send(mission, "spo:camera", {kind = "fixed", pos = p.pos, target = p.target})
                    end
                end)
            end)
        end)
    end)
end

-- SYN1_13690: playback 197 terminado en el muelle; Cesar pasa al volante y
-- arranca el dialogo con cortes de camara.
local function playback197Completed()
    if not mission or mission.finishing then return end
    mission.playbacks["outro:197"] = nil
    local player = mission.leader
    -- El doble de CJ sale de escena; el jugador vuelve a ser visible al lado
    -- del auto (donde el SCM deja a CJ al terminar el playback).
    if isElement(mission.outroDriver) then
        if isPedInVehicle(mission.outroDriver) then removePedFromVehicle(mission.outroDriver) end
        destroyElement(mission.outroDriver)
    end
    mission.outroDriver = nil
    if isElement(player) then
        setElementAlpha(player, 255)
        setElementCollisionsEnabled(player, true)
        setElementFrozen(player, false)
        if isElement(mission.savanna) then
            local x, y, z = getElementPosition(mission.savanna)
            setElementPosition(player, x + 1.5, y + 1.5, z)
        end
    end
    if isElement(mission.cesar) then
        Instance.send(mission, "spo:lookAt", mission.cesar, player, -1)
    end
    local elapsed = getTickCount() - (mission.outro197StartedAt or getTickCount())
    -- SYN1_13795: el SCM entra al estado 35@=2 cuando TERMINA el playback y
    -- recien ahi espera 2000 ms. Antes se restaba el tiempo desde el inicio del
    -- playback, asi que con 197 durando ~4 s la escena arrancaba al instante.
    local shuffleDelay = math.max(200, SPO.outro.shuffleDelayMs)
    trace("outro_197_done", {elapsed = elapsed, shuffleDelay = shuffleDelay})
    later(shuffleDelay, function()
        if not mission or mission.finishing or not isElement(mission.savanna) or not isElement(mission.cesar) then
            return
        end
        -- task_shuffle_to_next_car_seat del SCM: Cesar al volante; CJ queda a pie.
        if isPedInVehicle(mission.cesar) then removePedFromVehicle(mission.cesar) end
        warpPedIntoVehicle(mission.cesar, mission.savanna, 0)
        -- Las 3 lineas van en UNA cola: el SCM las reproduce de a una esperando
        -- a que termine la anterior (slots 332@/333@). Mandarlas como eventos
        -- sueltos hacia que cada playQueue cortara la linea en curso.
        Instance.send(mission, "spo:audio", SPO.audio.outro)
        local a = SPO.outro.pierCameraA
        Instance.send(mission, "spo:camera", {kind = "fixed", pos = a.pos, target = a.target})
        Instance.send(mission, "spo:lookAt", player, mission.cesar, -1)
        later(SPO.outro.lineDelayMs, function()
            if not mission or mission.finishing then return end
            Instance.send(mission, "spo:lookAt", mission.cesar, player, -1)
            later(SPO.outro.lineDelayMs, function()
                if not mission or mission.finishing then return end
                local b = SPO.outro.pierCameraB
                Instance.send(mission, "spo:camera", {kind = "fixed", pos = b.pos, target = b.target})
                playback(mission.savanna, SPO.outro.recording198, 1.0, "outro:198")
            end)
        end)
    end)
end

local function playback198Completed()
    if not mission or mission.finishing then return end
    mission.playbacks["outro:198"] = nil
    -- SYN1_14397: 3 s despues de que la Savanna se va, borrar auto/actor y
    -- restaurar camara y controles.
    later(SPO.outro.finalWaitMs, function()
        if not mission or mission.finishing then return end
        if isElement(mission.leader) then
            Instance.send(mission, "spo:lookAt", mission.leader, nil, 0)
        end
        -- restore_camera_jumpcut + set_camera_behind_player + switch_widescreen
        -- False del SCM: releaseCamera() en el cliente apaga las barras y
        -- devuelve la camara al jugador.
        Instance.send(mission, "spo:camera", {kind = "restore"})
        passMission()
    end)
end

validateMission = function()
    if not mission or mission.finishing or mission.cleaning then return end
    local player = mission.leader
    if not isElement(player) then return end

    -- El auto de Cesar puede explotar en las etapas donde el jugador ya lo
    -- maneja; en el techo queda a prueba de danio (SYN1_8613). Solo tras el
    -- spawn diferido: antes no existen cesar/savanna todavia.
    if mission.cesarSpawned and
       (mission.stage == "go_cesar" or mission.stage == "drive_vantage" or mission.stage == "climb_roof") then
        if not isElement(mission.cesar) or isPedDead(mission.cesar) then
            return failMission("cesar_dead", "SYN1_06")
        end
        if not isElement(mission.savanna) or isVehicleBlown(mission.savanna) then
            return failMission("cesar_car_destroyed", "SYN1_08")
        end
    end
    -- Solo test: rastrear a Cesar para distinguir "camino lento por la
    -- escalera" de "cohorte clavada / ped perdido" al teleportar al techo.
    if SPO.debug and mission.cesarSpawned and isElement(mission.cesar) then
        mission.debugTraceCount = (mission.debugTraceCount or 0) + 1
        if mission.debugTraceCount % 20 == 0 then
            local cx, cy, cz = getElementPosition(mission.cesar)
            local ppx, ppy, ppz = getElementPosition(player)
            trace("debug_cesar", {stage = mission.stage,
                                  x = math.floor(cx * 10) / 10, y = math.floor(cy * 10) / 10,
                                  z = math.floor(cz * 10) / 10,
                                  dist = math.floor(getDistanceBetweenPoints3D(cx, cy, cz, ppx, ppy, ppz))})
        end
    end
    -- Solo test: heading del objetivo en caminata. La foto cuenta fuera del
    -- rango [120, 240]; con esto el log muestra cuando abre la ventana (p.ej.
    -- la pausa de Jizzy en wp1) sin depender del ojo.
    if SPO.debug then
        mission.debugTargetCount = (mission.debugTargetCount or 0) + 1
        if mission.debugTargetCount % 10 == 0 then
            for _, t in pairs(mission.targets) do
                if t.state == "walking" and isElement(t.driver) then
                    local rot = (getPedRotation(t.driver) % 360 + 360) % 360
                    trace("debug_target", {key = t.key, rot = math.floor(rot),
                                           inVehicle = isPedInVehicle(t.driver) and 1 or 0})
                end
            end
        end
    end
    if mission.stage == "go_cesar" then
        if not mission.cesarSpawned then
            -- SYN1_6549: crear a Cesar y su Savanna a <= 150 m (2D).
            local px, py = getElementPosition(player)
            local dx, dy = px - SPO.cesarCar[1], py - SPO.cesarCar[2]
            if dx * dx + dy * dy <= 150 * 150 then spawnCesar() end
            return
        end
        if getPedOccupiedVehicle(player) == mission.savanna and getPedOccupiedVehicleSeat(player) == 0 then
            cesarJoin()
        end
    elseif mission.stage == "drive_vantage" then
        if getPedOccupiedVehicle(player) ~= mission.savanna or
            getPedOccupiedVehicleSeat(player) ~= 0 or
            getPedOccupiedVehicle(mission.cesar) ~= mission.savanna then
            return
        end
        local marker = SPO.vantage.marker
        if nearSwept(player, marker[1], marker[2], marker[3], 4) then
            arriveVantage()
        end
    elseif mission.stage == "climb_roof" then
        local roof = SPO.vantage.roof
        if not isPedInVehicle(player) and elementNear(player, roof[1], roof[2], pedZ(roof[3]), 2.0) then
            setupRoof()
        end
    elseif mission.stage == "rooftop" then
        local target, index = activeTarget()
        if not target or mission.photoTaken then return end
        local config = SPO.targets[index]
        if not isElement(target.driver) or isPedDead(target.driver) then
            return failMission("target_dead", "SYN1_09")
        end
        if target.state ~= "walking" then return end
        local last = config.route[#config.route]
        -- SYN1_9263: si el objetivo llega a la reunion sin foto, se perdio.
        if elementNear(target.driver, last[1], last[2], pedZ(last[3]), 2.5) then
            return failMission("target_reached", "SYN1_09")
        end
        -- El playback de salida (Jizzy) arranca en la pausa de dispatchWalk.
    end
end

passMission = function()
    if not mission or mission.finishing then return end
    mission.finishing = true
    setStage("passed", {respect = SPO.respect})
    if isElement(mission.leader) then giveWeapon(mission.leader, 43, 24, true) end
    trace("mission_passed", {respect = SPO.respect})
    Instance.send(mission, "spo:passed", SPO.respect)
    local completed = Instance.reportCompleted(mission)
    trace("PASS", {respect = SPO.respect, accepted = completed == true})
    outputServerLog("[sr-photoop] PASS: SYN1, 4 fotos de la reunion del sindicato completadas")
    rememberTimer(setTimer(function() clearMission(true) end, 5000, 1))
end

-- Tecla 9 (solo SPO.debug): salta a la seccion siguiente para no repetir los
-- viajes largos en cada prueba. El cliente solo pide avanzar; el checkpoint
-- se elige por el stage real y cada salto traza al jsonl.
local function debugJump()
    if not mission or mission.finishing or mission.cleaning or not SPO.debug then return end
    local player = mission.leader
    if not isElement(player) then return end
    if mission.barrier then return end -- escenas: el skip nativo las corta
    local now = getTickCount()
    if mission.debugAt and now - mission.debugAt < 1000 then return end
    mission.debugAt = now
    local stage = mission.stage
    trace("debug_jump", {from = stage})

    if stage == "go_cesar" then
        if not mission.cesarSpawned then spawnCesar() end
        if isElement(mission.savanna) then
            setElementPosition(player, SPO.cesarCar[1] + 2.5, SPO.cesarCar[2] + 2.5,
                               pedZ(SPO.cesarCar[3]))
        end
        setElementFrozen(player, false)
        setControls(player, true)
    elseif stage == "drive_vantage" then
        cesarJoin()
        if isElement(mission.savanna) then
            local marker = SPO.vantage.marker
            -- 3 m al norte del marker, mirando al sur: el siguiente tick
            -- dispara arriveVantage por el camino natural.
            setElementPosition(mission.savanna, marker[1], marker[2] + 3, marker[3])
            setElementRotation(mission.savanna, 0, 0, 180)
            if not isPedInVehicle(player) then
                warpPedIntoVehicle(player, mission.savanna, 0)
            end
        end
    elseif stage == "climb_roof" then
        ensureCesarAtVantage()
        setupRoof()
        later(500, function()
            if mission and mission.stage == "rooftop" and not mission.photoIndex then
                spawnTarget(1)
            end
        end)
    elseif stage == "rooftop_prepare" then
        return -- el rearranque del mundo ya esta en marcha
    elseif stage == "rooftop" then
        if not mission.photoIndex then
            spawnTarget(1)
        else
            beginOutro()
        end
    elseif stage == "outro" then
        passMission()
    end
end

addEvent("spo:debugJump", true)
addEventHandler("spo:debugJump", resourceRoot, function(token)
    if source ~= resourceRoot or not mission or client ~= mission.leader then return end
    if mission.token ~= token then return end
    debugJump()
end)

-- Protocolo cliente.
addEventHandler("spo:barrierDone", resourceRoot, function(id, ok, reason)
    local current = mission and mission.barrier
    if source ~= resourceRoot or not current or current.id ~= id or not current.waiting[client] then return end
    trace("barrier_done", {kind = current.kind, name = current.name, ok = ok == true})
    if ok ~= true then return failMission(current.kind .. " " .. current.name .. ": " .. tostring(reason)) end
    current.waiting[client] = nil
    for player in pairs(current.waiting) do if isElement(player) then return end end
    mission.barrier = nil
    local missionId = mission.id
    -- Reconstruir mundo desde un timer y no desde el RPC que cierra la escena
    -- (mismo motivo que en sr-ogloc: la replicacion puede reentrar).
    rememberTimer(setTimer(function()
        if not mission or mission.id ~= missionId or mission.finishing then return end
        current.callback()
    end, 50, 1))
end)

-- El cliente manda (token, key, verdict): el token va primero, igual que en
-- spo:debugJump. Sin el token en la firma, key recibia el token y el reporte
-- se descartaba en silencio (confirmado 14-11 18:48: siete "ok" del cliente,
-- cero photo_report en el server).
addEventHandler("spo:photo", resourceRoot, function(token, key, verdict)
    if source ~= resourceRoot or not mission or mission.stage ~= "rooftop" then return end
    if client ~= mission.leader or token ~= mission.token then return end
    local target = activeTarget()
    if not target or target.key ~= key or mission.photoTaken then
        if SPO.debug then
            trace("photo_ignored", {key = tostring(key), reason = "stale_target"})
        end
        return
    end
    if type(verdict) ~= "table" then return end
    trace("photo_report", {key = key, ok = verdict.ok == true, reason = verdict.reason})
    if verdict.ok == true then advancePhoto() end
end)

-- Ciclo de vida de los runtimes incluidos.
addEventHandler("onStoryScmVehicleStateChange", root, function(state, data)
    local entry = mission and mission.placementWaiters[source]
    if not entry then return end
    if state == "failed" then
        mission.placementWaiters[source] = nil
        releasePlacement(source)
        if entry.critical then
            return failMission("placement SCM rechazado: " .. tostring(data and data.reason))
        end
        return trace("placement_failed", {reason = data and data.reason})
    end
    if state ~= "ready" then return end
    mission.placementWaiters[source] = nil
    releasePlacement(source)
    if entry.activate then activateVehicle(entry.vehicle) end
    if entry.onReady then
        -- Diferido: el emit del runtime puede reentrar y la occupancy pide
        -- reservas propias (patron de 50 ms ya usado en los barriers).
        local callback, vehicle = entry.onReady, entry.vehicle
        later(50, function()
            if mission and not mission.finishing then callback(vehicle) end
        end)
    end
end)

addEventHandler("onStoryVehicleOccupancyStateChange", root, function(state, data)
    local occ = mission and mission.vehicleOccupancies[source]
    if not occ then return end
    trace("occupancy", {phase = state, count = occ.count, reason = data and data.reason})
    if state == "failed" then
        mission.vehicleOccupancies[source] = nil
        releaseOccupancy(source)
        return failMission("occupancy rechazada: " .. tostring(data and data.reason))
    end
    if state ~= "ready" or not occ.callback then return end
    mission.vehicleOccupancies[source] = nil
    releaseOccupancy(source)
    occ.callback()
end)

addEventHandler("onNativeTaskCohortStateChange", root, function(state, data)
    if not mission then return end
    local name
    for key, handle in pairs(mission.cohorts) do if source == handle then name = key break end end
    if not name then return end
    -- El primer sample puede racinguear el export que registra el handle:
    -- tratarlo como conciliacion y silenciar los siguientes.
    if state == "active" and data.sample and mission.cohortStates[name] == "active" then return end
    mission.cohortStates[name] = state
    trace("cohort", {name = name, state = state, reason = data.reason})
    if state == "failed" then
        return failMission("cohorte " .. name .. ": " .. tostring(data.reason))
    end
    if state == "active" then
        local callback = mission.cohortCallbacks[name]
        if callback then
            mission.cohortCallbacks[name] = nil
            callback()
        end
    end
end)

addEventHandler("onNativeRecordedVehiclePlaybackStateChange", root, function(state, data)
    if not mission then return end
    local key
    for name, handle in pairs(mission.playbacks) do if source == handle then key = name break end end
    if not key then return end
    trace("playback", {key = key, recordingId = data.recordingId, state = state, reason = data.reason})
    if state == "failed" then
        return failMission("playback " .. key .. ": " .. tostring(data.reason))
    end
    if state ~= "completed" and state ~= "cancelled" then return end
    mission.playbacks[key] = nil
    if key == "outro:197" and state == "completed" then
        playback197Completed()
    elseif key == "outro:198" and state == "completed" then
        playback198Completed()
    elseif key:sub(1, 7) == "target:" and state == "completed" then
        local targetKey = key:sub(8)
        for _, target in pairs(mission.targets) do
            if target.key == targetKey then return dispatchWalk(target) end
        end
    end
end)

addEventHandler("onStoryWorldRuntimeStopping", root, function()
    if mission then mission.storyWorldStopping = true end
    if not mission or mission.cleaning then return end
    mission.finishing = true
    setStage("failed", {reason = "story-world-runtime lifecycle stop"})
    clearMission(true)
end)

addEventHandler("onNativeTaskRuntimeStopping", root, function()
    if mission then mission.nativeTaskStopping = true end
    if not mission or mission.cleaning then return end
    mission.finishing = true
    setStage("failed", {reason = "native-task-runtime lifecycle stop"})
    clearMission(true)
end)

addEventHandler("onPlayerQuit", root, function()
    if mission and mission.players[source] then failMission("participante desconectado") end
end)
addEventHandler("onResourceStop", resourceRoot, function() clearMission(true) end)

    local function setup() end
    local function onGo()
        if not mission or mission.started then return false end
        return startMission(mission.player)
    end
    local function destroy()
        if mission then clearMission(false) end
    end
    return { setup = setup, onGo = onGo, destroy = destroy }
end

function Stages.create(player, dim, token)
    local inst = {
        player = player, dim = dim, token = token, queue = {},
        players = {},
        entities = {}, timers = {}, cohorts = {}, cohortStates = {}, cohortCallbacks = {},
        playbacks = {}, vehiclePlacements = {}, placementWaiters = {}, vehicleOccupancies = {},
        targets = {}, photoIndex = nil, photoTaken = false, cesarJoined = false, cesarSpawned = false,
        sceneSerial = 0, nick = getPlayerName(player),
    }
    local api = createMission(inst)
    inst.api = api
    return inst
end

function Stages.onGo(inst)
    if not inst or not inst.api then return false end
    return inst.api.onGo() == true
end

function Stages.destroy(inst)
    if not inst then return end
    if inst.api then inst.api.destroy() end
end
