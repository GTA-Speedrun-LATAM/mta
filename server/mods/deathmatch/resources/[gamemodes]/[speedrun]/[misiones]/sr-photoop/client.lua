-- Photo Opportunity (SYN1): cliente. Maneja textos GXT, audio de mision,
-- camaras de guion (lease de neon), objetivos, escenas y la validacion de
-- fotos con la camara (43): el SCM usa has_char_been_photographed +
-- get_camera_fov + get_char_heading; aca se reimplementa en Lua.
local state = {active = false, timers = {}, text = false, camera = nil, marker = nil, blip = nil,
               photoBlip = nil, audio = nil, audioGeneration = 0, token = nil, dim = 0,
               leader = nil, stage = nil, rooftopActive = false, photoTargetKey = nil,
               photoTargetPed = nil, wideScreen = false}

local function rememberTimer(timer)
    state.timers[#state.timers + 1] = timer
    return timer
end

local function isCurrent(token)
    return state.active and token == state.token
end

-- Log de cliente al server. Va arriba porque applyCamera (mas abajo) lo usa;
-- un `local function` declarado despues resolvia a un global nil y abortaba
-- el handler de camara antes del fade-in (pantalla negra del outro).
local function clientLog(kind, detail)
    triggerServerEvent("srphotoop:clientLog", resourceRoot, state.token, kind, tostring(detail))
end

local function textApi(name, ...)
    local api = _G[name]
    if type(api) ~= "function" then return false end
    local ok, result = pcall(api, ...)
    return ok and result == true
end

local function ensureText()
    if not state.text then state.text = textApi("acquireMissionText", SPO.gxt) end
    return state.text
end

local function showText(key, duration)
    return key and ensureText() and textApi("showMissionText", key, duration or 7000, 1)
end

-- HUD del jugador: oculto durante las escenas; se guarda el estado previo de
-- cada componente para restaurarlo.
local HUD_COMPONENTS = {"radar", "health", "armour", "money", "weapon", "ammo",
                        "clock", "area_name", "vehicle_name", "breath", "wanted", "crosshair"}
local savedHud = nil
local function setHudHidden(hidden)
    local changed = false
    if hidden then
        if not savedHud then
            savedHud = {}
            for _, component in ipairs(HUD_COMPONENTS) do
                local ok, visible = pcall(isPlayerHudComponentVisible, component)
                -- Si no se puede consultar, asumimos visible para no dejarlo oculto al restaurar.
                savedHud[component] = (not ok) or (visible ~= false)
                pcall(setPlayerHudComponentVisible, component, false)
            end
            changed = true
        end
    elseif savedHud then
        for component, visible in pairs(savedHud) do
            pcall(setPlayerHudComponentVisible, component, visible)
        end
        savedHud = nil
        changed = true
    end
    if not changed then return end
    local speedrun = getResourceFromName("speedrun")
    if speedrun and getResourceState(speedrun) == "running" then
        pcall(function() exports["speedrun"]:setMissionHudHidden(hidden == true) end)
    end
end

-- Contrato del gamemode: el cartel grande de fail/pass lo pone la base; la
-- mision solo presta el lease GXT y el tune nativo.
function srShowMissionBigText(key, duration, number)
    if not ensureText() then return false end
    local ms = tonumber(duration) or 5000
    local ok
    if number ~= nil then
        ok = textApi("showMissionBigText", key, ms, 1, tonumber(number))
    else
        ok = textApi("showMissionBigText", key, ms, 1)
    end
    if ok and key == "M_PASSR" and type(playMissionPassedTune) == "function" then
        pcall(playMissionPassedTune, 1)
    end
    return ok
end

local function releaseAudioSlot()
    local audio = state.audio
    state.audio = nil
    if not audio then return end
    if isTimer(audio.loadTimer) then killTimer(audio.loadTimer) end
    if isTimer(audio.finishTimer) then killTimer(audio.finishTimer) end
    if audio.handle and type(releaseMissionAudio) == "function" then pcall(releaseMissionAudio, audio.handle) end
end

local function clearAudio()
    state.audioGeneration = state.audioGeneration + 1
    releaseAudioSlot()
end

-- Cola de audio de mision con subtitulos. Cada linea es {id, gxtKey?}; si una
-- linea no trae GXT (linea 1 del intro en el SCM) solo suena el audio.
local function playQueue(lines, finished, failed)
    clearAudio()
    local generation = state.audioGeneration
    local play
    local function failOrFallback(reason, line, nextIndex)
        releaseAudioSlot()
        if failed then return failed(reason) end
        if line[2] then showText(line[2], 4500) end
        rememberTimer(setTimer(function() play(nextIndex) end, 4700, 1))
    end
    play = function(index)
        if not state.active or generation ~= state.audioGeneration then return end
        releaseAudioSlot()
        local line = lines[index]
        if not line then if finished then finished() end return end
        if type(requestMissionAudio) ~= "function" then
            return failOrFallback("API mission audio absente", line, index + 1)
        end
        local handle = requestMissionAudio(line[1])
        if not handle then
            return failOrFallback("requestMissionAudio rechazo " .. tostring(line[1]), line, index + 1)
        end
        local audio = {handle = handle, requestedAt = getTickCount()}
        state.audio = audio
        audio.loadTimer = setTimer(function()
            if state.audio ~= audio or generation ~= state.audioGeneration then return end
            if isMissionAudioLoaded(handle) then
                killTimer(audio.loadTimer)
                if not playMissionAudio(handle) then
                    return failOrFallback("playMissionAudio rechazo " .. tostring(line[1]), line, index + 1)
                end
                if line[2] then showText(line[2], 4500) end
                audio.startedAt = getTickCount()
                audio.finishTimer = setTimer(function()
                    if state.audio ~= audio or generation ~= state.audioGeneration then return end
                    if isMissionAudioFinished(handle) then
                        releaseAudioSlot()
                        play(index + 1)
                    elseif getTickCount() - audio.startedAt > 30000 then
                        failOrFallback("mission audio timeout " .. tostring(line[1]), line, index + 1)
                    end
                end, 50, 0)
            elseif getTickCount() - audio.requestedAt > 10000 then
                failOrFallback("carga de mission audio timeout " .. tostring(line[1]), line, index + 1)
            end
        end, 50, 0)
    end
    play(1)
end

local function releaseCamera()
    if state.camera then
        pcall(setScriptCameraWidescreen, state.camera, false)
        -- Cortar interpolaciones antes de soltar el lease: si se libera a
        -- mitad de un move/track (skip del intro), GTA queda con la camara
        -- clavada en ese punto y el lease siguiente hereda esa posicion (los
        -- fixed devuelven true pero no mueven la camara).
        pcall(resetScriptCamera, state.camera)
        pcall(releaseScriptCamera, state.camera, false)
        state.camera = nil
    end
    state.wideScreen = false
    state.cameraTarget = nil
    setCameraTarget(localPlayer)
end

local function ensureCamera()
    if state.camera then return state.camera end
    if type(acquireScriptCamera) ~= "function" then return nil end
    local token = acquireScriptCamera(true)
    if not token then return nil end
    state.camera = token
    return token
end

local function applyCamera(cmd)
    local kind = tostring(cmd.kind)
    if kind == "restore" then return releaseCamera() end
    if kind == "fixed" then
        -- Patron de sr-ogloc (fixedCamera): lease NUEVO por cada corte.
        -- Reutilizar un lease y llamar fixed de nuevo deja la camara clavada
        -- en la posicion del lease anterior (los fixed devuelven true pero no
        -- reposicionan; el track si entra). Con persist activo retiene la
        -- posicion vieja; ogloc no usa persist y funciona.
        releaseCamera()
        local token = ensureCamera()
        if not token then
            setCameraMatrix(cmd.pos[1], cmd.pos[2], cmd.pos[3],
                            cmd.target[1], cmd.target[2], cmd.target[3])
            if cmd.fade == "in" then fadeCamera(true, cmd.fadeSeconds or 0.3) end
            clientLog("camera", "fixed lease_missing fallback=matrix")
            return true
        end
        if cmd.wide ~= nil then
            state.wideScreen = cmd.wide == true
            pcall(setScriptCameraWidescreen, token, cmd.wide == true)
        end
        local ok = setScriptCameraFixed(token, Vector3(cmd.pos[1], cmd.pos[2], cmd.pos[3]),
                                        Vector3(cmd.target[1], cmd.target[2], cmd.target[3]),
                                        Vector3(0, 0, 0), true)
        state.cameraTarget = cmd.target
        if not ok then
            releaseCamera()
            setCameraMatrix(cmd.pos[1], cmd.pos[2], cmd.pos[3],
                            cmd.target[1], cmd.target[2], cmd.target[3])
            if cmd.fade == "in" then fadeCamera(true, cmd.fadeSeconds or 0.3) end
            clientLog("camera", ("fixed token=%s ok=false fallback=matrix"):format(tostring(token)))
            return true
        end
        clientLog("camera", ("fixed token=%s ok=true"):format(tostring(token)))
        if cmd.fade == "in" then
            local seconds = cmd.fadeSeconds or 0.3
            local faded = fadeScriptCamera(token, true, seconds, 0, 0, 0)
            if not faded then fadeCamera(true, seconds) end
        end
        return true
    end
    local token = ensureCamera()
    if not token then return false end
    if kind == "trackPoint" then
        -- point_camera_at_point SwitchType.Interpolation del SCM: interpola el
        -- punto apuntado sin mover la posicion.
        local to = cmd.target
        local from = state.cameraTarget or to
        local ok = trackScriptCamera(token, Vector3(from[1], from[2], from[3]),
                                     Vector3(to[1], to[2], to[3]), tonumber(cmd.ms) or 1000, false)
        state.cameraTarget = to
        if not ok then
            -- Sin track: cortar la mirada directo al punto nuevo.
            local camX, camY, camZ = getCameraMatrix()
            if camX then setCameraMatrix(camX, camY, camZ, to[1], to[2], to[3]) end
        end
        clientLog("camera", ("track ok=%s%s"):format(tostring(ok), ok and "" or " fallback=matrix"))
    elseif kind == "fade" then
        local seconds = tonumber(cmd.seconds) or 0.3
        local faded = fadeScriptCamera(token, cmd.direction == "in", seconds, 0, 0, 0)
        if not faded then fadeCamera(cmd.direction == "in", seconds) end
    end
    return true
end

local function clearObjective()
    if isElement(state.marker) then destroyElement(state.marker) end
    if isElement(state.blip) then destroyElement(state.blip) end
    state.marker, state.blip = nil, nil
end

-- El SCM usa blips (add_blip_for_coord/char/car) y radios de locate, sin
-- markers 3D. El cilindro es visualizacion nuestra, pintado como los markers
-- de mision.
local function setObjective(objective)
    clearObjective()
    if type(objective) ~= "table" then return end
    local size = tonumber(objective.markerSize) or 3
    state.marker = createMarker(objective[1], objective[2], objective[3], "cylinder", size, 255, 0, 0, 110)
    state.blip = createBlip(objective[1], objective[2], objective[3], 0, 2, 255, 220, 80, 255)
    if isElement(state.marker) then setElementDimension(state.marker, state.dim) end
    if isElement(state.blip) then setElementDimension(state.blip, state.dim) end
end

local function clearPhotoTarget()
    if isElement(state.photoBlip) then destroyElement(state.photoBlip) end
    state.photoBlip = nil
    state.photoTargetKey = nil
    state.photoTargetPed = nil
end

-- Anima a Cesar cuando aparece en el stream; el SCM le pone la anim de
-- arreglo del auto (BOMBER/bom_plant_loop) desde su creacion. El contador de
-- generacion evita que un retry atrasado pise una limpieza posterior (el
-- stage siguiente manda cesarAnim=false).
local cesarAnimGen = 0
local function setCesarAnim(ped, animation)
    if not isElement(ped) then return end
    if not animation then
        cesarAnimGen = cesarAnimGen + 1
        setPedAnimation(ped, false)
        return
    end
    local gen = cesarAnimGen + 1
    cesarAnimGen = gen
    local attempts = 0
    local timer
    timer = rememberTimer(setTimer(function()
        attempts = attempts + 1
        if not state.active or gen ~= cesarAnimGen or not isElement(ped) then
            if isTimer(timer) then killTimer(timer) end
            return
        end
        if isElementStreamedIn(ped) then
            if isTimer(timer) then killTimer(timer) end
            if gen == cesarAnimGen then setPedAnimation(ped, "BOMBER", animation, -1, true) end
        elseif attempts >= 10 then
            if isTimer(timer) then killTimer(timer) end
        end
    end, 500, 0))
end

local function clearTimers()
    for _, timer in ipairs(state.timers) do if isTimer(timer) then killTimer(timer) end end
    state.timers = {}
end

local function cleanup()
    clearTimers()
    clearAudio()
    clearObjective()
    clearPhotoTarget()
    releaseCamera()
    fadeCamera(true, 0)
    setHudHidden(false)
    setPedAnimation(localPlayer, false)
    if state.text then textApi("releaseMissionText") end
    state = {active = false, timers = {}, text = false, camera = nil, marker = nil, blip = nil,
             photoBlip = nil, audio = nil, audioGeneration = 0, token = nil, dim = 0,
             leader = nil, stage = nil, rooftopActive = false, photoTargetKey = nil,
             photoTargetPed = nil, wideScreen = false}
end

local function reportBarrier(id, ok, reason)
    return triggerServerEvent("spo:barrierDone", resourceRoot, id, ok == true, reason)
end

-- Reintento de RPC a un frame limpio: los teleports del callback del barrier
-- corren en el mismo tick del server y pueden pisar el evento.
local function reportBarrierNextFrame(id, ok, reason)
    rememberTimer(setTimer(function()
        if state.active then reportBarrier(id, ok, reason) end
    end, 50, 1))
end

---------------------------------------------------------------------------
-- Validacion de foto (reemplazo de has_char_been_photographed)
---------------------------------------------------------------------------

-- FOV horizontal efectivo de la matriz de render actual: el getter nativo
-- (getCameraFieldOfView) solo devuelve el override de setCameraFieldOfView,
-- no el zoom vivo del aim de la camara de fotos. Dos rayos de pantalla
-- (centro y borde derecho) sobre getWorldFromScreenPosition reproducen el
-- valor que el SCM compara contra 20.0.
local function getEffectiveFovH()
    local camX, camY, camZ = getCameraMatrix()
    if not camX then return nil end
    local sw, sh = guiGetScreenSize()
    local cx, cy = sw * 0.5, sh * 0.5
    local ccx, ccy, ccz = getWorldFromScreenPosition(cx, cy, 100)
    local rex, rey, rez = getWorldFromScreenPosition(cx * 2, cy, 100)
    if not ccx or not rex then return nil end
    local dx1, dy1, dz1 = ccx - camX, ccy - camY, ccz - camZ
    local dx2, dy2, dz2 = rex - camX, rey - camY, rez - camZ
    local len1 = math.sqrt(dx1 * dx1 + dy1 * dy1 + dz1 * dz1)
    local len2 = math.sqrt(dx2 * dx2 + dy2 * dy2 + dz2 * dz2)
    if len1 <= 0 or len2 <= 0 then return nil end
    local dot = (dx1 * dx2 + dy1 * dy2 + dz1 * dz2) / (len1 * len2)
    local half = math.deg(math.acos(math.min(1, math.max(-1, dot))))
    return half * 2
end

-- Encuadre/oclusion: reemplazo de has_char_been_photographed. Tres vias, la
-- primera que acierta define la foto:
--   direct: el rayo del disparo le pego al ped (apuntado exacto).
--   frame:  el torso (+0.8 sobre el origen, que esta a los pies) cae dentro de
--           la pantalla y hay linea de vision libre desde la camara. Es la
--           lectura fiel de "entro en la foto": no exige pegarle con el rayo.
--   muzzle: rayo del muzzle de la camara al torso con el ped como primer
--           impacto (enfoque isElementInPhotograph de la wiki, apuntando al
--           torso y no a los pies para no comerse el piso).
local function photoFramed(ped, hitElement)
    if hitElement == ped then return "direct" end
    local px, py, pz = getElementPosition(ped)
    local cx, cy, cz = px, py, pz + 0.8
    local camX, camY, camZ = getCameraMatrix()
    if camX then
        local sw, sh = guiGetScreenSize()
        local sx, sy = getScreenFromWorldPosition(cx, cy, cz, 0.1, true)
        if sx and sy and sx > 8 and sx < sw - 8 and sy > 8 and sy < sh - 8 and
            isLineOfSightClear(camX, camY, camZ, cx, cy, cz, true, true, true, true,
                               true, false, false, ped) then
            return "frame"
        end
    end
    local mx, my, mz = getPedWeaponMuzzlePosition(localPlayer)
    if mx then
        local _, _, _, _, hit = processLineOfSight(mx, my, mz, cx, cy, cz)
        if hit == ped then return "muzzle" end
    end
    return nil
end

-- Evaluacion en el frame del disparo de la camara (43). Orden del SCM:
--  1. encuadre/oclusion (equivale a has_char_been_photographed).
--  2. zoom: FOV >= 20 -> SYN1_05.
--  3. angulo: heading fuera de [120, 240] -> SYN1_10.
local function evaluatePhoto(weapon, hitElement)
    if weapon ~= 43 or not state.rooftopActive then return end
    local ped = state.photoTargetPed
    local key = state.photoTargetKey
    if not key or not isElement(ped) or isPedDead(ped) then return end
    local framed = photoFramed(ped, hitElement)
    local fovH = getEffectiveFovH()
    local rot = (getPedRotation(ped) % 360 + 360) % 360
    local fovText = fovH and string.format("%.1f", fovH) or "n/d"
    if not framed then
        clientLog("photo", string.format("no_frame fov=%s rot=%.0f", fovText, rot))
        return
    end
    if fovH and fovH >= SPO.roof.fovThreshold then
        showText("SYN1_05", 3000)
        clientLog("photo", string.format("no_zoom frame=%s fov=%.1f rot=%.0f", framed, fovH, rot))
        return triggerServerEvent("spo:photo", resourceRoot, state.token, key,
                                  {ok = false, reason = "no_zoom"})
    end
    local reject = SPO.roof.headingReject
    if rot >= reject[1] and rot <= reject[2] then
        showText("SYN1_10", 3000)
        clientLog("photo", string.format("bad_angle frame=%s rot=%.0f fov=%s", framed, rot, fovText))
        return triggerServerEvent("spo:photo", resourceRoot, state.token, key,
                                  {ok = false, reason = "bad_angle"})
    end
    clientLog("photo", string.format("ok frame=%s fov=%s rot=%.0f", framed, fovText, rot))
    triggerServerEvent("spo:photo", resourceRoot, state.token, key, {ok = true})
end

-- Solo test: espejo en pantalla de las dos condiciones vivas (zoom y heading
-- del objetivo). El SCM rechaza el rango [120, 240] (objetivo de espaldas);
-- fuera de ese rango la foto cuenta.
local function drawPhotoDebug()
    if not SPO.debug or not state.active or not state.rooftopActive then return end
    local ped = state.photoTargetPed
    if not isElement(ped) then return end
    local fovH = getEffectiveFovH()
    local rot = (getPedRotation(ped) % 360 + 360) % 360
    local reject = SPO.roof.headingReject
    local zoomOk = fovH ~= nil and fovH < SPO.roof.fovThreshold
    local angleOk = not (rot >= reject[1] and rot <= reject[2])
    local text = string.format("[foto] %s  rot=%.0f %s   fov=%s %s",
        tostring(state.photoTargetKey), rot, angleOk and "OK" or "NO",
        fovH and string.format("%.1f", fovH) or "n/d", zoomOk and "OK" or "NO")
    dxDrawText(text, 24, 24, 0, 0,
               (angleOk and zoomOk) and tocolor(130, 255, 130) or tocolor(255, 220, 90),
               1.1, "default-bold")
end

addEventHandler("onClientPlayerWeaponFire", localPlayer, function(weapon, ammo, ammoInClip,
                                                                  hitX, hitY, hitZ, hitElement)
    evaluatePhoto(weapon, hitElement)
end, false)
addEventHandler("onClientRender", root, drawPhotoDebug)

---------------------------------------------------------------------------
-- Eventos del server
---------------------------------------------------------------------------

addEvent("spo:start", true)
addEventHandler("spo:start", resourceRoot, function(token, id, leader, dim)
    cleanup()
    -- Arrancar en negro: el staging del server (posicion/dimension) no se ve;
    -- la escena del intro hace el fade-in.
    fadeCamera(false, 0)
    state.active, state.id, state.leader = true, id, leader
    state.token, state.dim = token, tonumber(dim) or 0
    ensureText()
end)

-- Escena de guion: la llamada telefonica del intro (camara fija + dolly +
-- audio de archivo). El resto de escenas del outro es server-driven.
addEvent("spo:scene", true)
addEventHandler("spo:scene", resourceRoot, function(token, id, name, leader, payload)
    if not isCurrent(token) then return reportBarrier(id, true) end
    if name ~= "intro_call" then
        return reportBarrier(id, false, "escena desconocida: " .. tostring(name))
    end
    state.leader = leader
    payload = type(payload) == "table" and payload or {}
    clearObjective()
    setHudHidden(true)

    local sceneDone = false
    local scene = {}
    local sceneTimers = {}
    local function sceneTimer(ms, fn)
        local timer = setTimer(function()
            if sceneDone then return end
            fn()
        end, ms, 1)
        sceneTimers[#sceneTimers + 1] = timer
        return rememberTimer(timer)
    end
    local function stopInput()
        if scene.onKey then removeEventHandler("onClientKey", root, scene.onKey) scene.onKey = nil end
        if scene.onClick then removeEventHandler("onClientClick", root, scene.onClick) scene.onClick = nil end
        for _, timer in ipairs(sceneTimers) do if isTimer(timer) then killTimer(timer) end end
    end
    local function finishScene()
        if not state.active or sceneDone then return end
        sceneDone = true
        stopInput()
        clearAudio()
        -- Fundir a negro antes de soltar camara y avisar al server.
        fadeCamera(false, 0.5)
        rememberTimer(setTimer(function()
            if not state.active then return end
            setPedAnimation(localPlayer, false)
            releaseCamera()
            setHudHidden(false)
            reportBarrierNextFrame(id, true)
        end, 500, 1))
    end

    -- Skip como en el original (Triangle/Cross): space/enter/f o click.
    scene.onKey = function(button, press)
        if not press or sceneDone then return end
        if button == "space" or button == "enter" or button == "f" then finishScene() end
    end
    scene.onClick = function(button, press)
        if button == "left" and press == "down" and not sceneDone then finishScene() end
    end
    addEventHandler("onClientKey", root, scene.onKey)
    addEventHandler("onClientClick", root, scene.onClick)

    sceneTimer(150, function()
        if not state.active then return end
        local camera = SPO.intro.camera
        local camToken = ensureCamera()
        if not camToken then
            finishScene()
            return reportBarrierNextFrame(id, false, "camara rechazada")
        end
        setScriptCameraWidescreen(camToken, true)
        state.wideScreen = true
        -- Orden del SCM SYN1_3696-3698: reset de interpolaciones, persist de
        -- tracks completos y recien despues posiciones + dolly. Un reset
        -- posterior o un persist faltante hace que el track reverta al
        -- terminar y la camara "vuelva arriba".
        pcall(resetScriptCamera, camToken)
        pcall(setScriptCameraPersist, camToken, true, true)
        pcall(setScriptCameraNearClip, camToken, 0.15)
        setScriptCameraFixed(camToken, Vector3(camera.from[1], camera.from[2], camera.from[3]),
                             Vector3(camera.fromTarget[1], camera.fromTarget[2], camera.fromTarget[3]),
                             Vector3(0, 0, 0), true)
        state.cameraTarget = camera.fromTarget
        local faded = fadeScriptCamera(camToken, true, 0.3, 0, 0, 0)
        if not faded then fadeCamera(true, 0.3) end
        -- CJ contesta el celular (task_use_mobile_phone del SCM).
        setPedAnimation(localPlayer, "PED", "phone_in", 800, false)
        sceneTimer(900, function()
            if not sceneDone then setPedAnimation(localPlayer, "PED", "phone_talk", -1, true) end
        end)
        -- Dolly de 3.5 s con easing (camera_set_vector_move/track del SCM).
        moveScriptCamera(camToken, Vector3(camera.from[1], camera.from[2], camera.from[3]),
                         Vector3(camera.to[1], camera.to[2], camera.to[3]), camera.duration, true)
        trackScriptCamera(camToken, Vector3(camera.fromTarget[1], camera.fromTarget[2], camera.fromTarget[3]),
                          Vector3(camera.toTarget[1], camera.toTarget[2], camera.toTarget[3]),
                          camera.duration, true)
        state.cameraTarget = camera.toTarget
        playQueue(SPO.audio.intro, finishScene)
    end)
end)

-- El skip del intro resuelve la barrera por el camino normal (el cliente
-- corta audio/camara y manda spo:barrierDone con su cleanup ya hecho).

addEvent("spo:stage", true)
addEventHandler("spo:stage", resourceRoot, function(token, stage, payload)
    if not isCurrent(token) then return end
    state.stage = stage
    payload = type(payload) == "table" and payload or {}
    if stage == "rooftop_prepare" then
        -- Negro instantaneo: el server teleporta al jugador y reubica el auto.
        fadeCamera(false, 0.1)
    elseif stage == "rooftop" then
        state.rooftopActive = payload.photoActive == true
        setPedAnimation(localPlayer, false)
        fadeCamera(true, 0.2)
        -- Diagnostico de la camara (43): el server la entrega con giveWeapon;
        -- confirmar que el cliente la ve en su slot (el attach puede afectar
        -- el switch visual del arma).
        rememberTimer(setTimer(function()
            if state.active and state.stage == "rooftop" then
                clientLog("photo", "weapon=" .. tostring(getPedWeapon(localPlayer)) ..
                          " slot=" .. tostring(getPedWeaponSlot(localPlayer)) ..
                          " pose=" .. tostring(SPO.roof.poseMode))
            end
        end, 1000, 1))
    elseif stage == "outro" then
        state.rooftopActive = false
        clearPhotoTarget()
        clearAudio()
        setPedAnimation(localPlayer, false)
        setHudHidden(true)
        -- Solo test: posicion real de la camara durante el outro, para
        -- comparar contra los valores del SCM en el log.
        if SPO.debug then
            local cameraTrace
            cameraTrace = setTimer(function()
                if not state.active or state.stage ~= "outro" then
                    if isTimer(cameraTrace) then killTimer(cameraTrace) end
                    return
                end
                local cx, cy, cz, lx, ly, lz = getCameraMatrix()
                if cx then
                    clientLog("cam_live", ("pos=%.1f,%.1f,%.1f look=%.2f,%.2f,%.2f"):format(
                        cx, cy, cz, lx or 0, ly or 0, lz or 0))
                end
            end, 1500, 0)
            rememberTimer(cameraTrace)
        end
    elseif stage == "passed" then
        state.rooftopActive = false
        clearObjective()
        clearPhotoTarget()
        -- switch_widescreen False + camara detras del jugador al cerrar.
        releaseCamera()
        fadeCamera(true, 0.5)
    elseif stage == "failed" then
        state.rooftopActive = false
        clearPhotoTarget()
        clearAudio()
        clearObjective()
        if payload.textKey then showText(payload.textKey, 5000) end
        fadeCamera(true, 0.5)
    end
    if payload.textKey and stage ~= "failed" then showText(payload.textKey, 7000) end
    if payload.helpText then
        -- El SCM imprime SYN1_44 como ayuda permanente despues del texto del
        -- techo; muestro el texto primero y la ayuda a los 7 s.
        rememberTimer(setTimer(function()
            if state.active and state.stage == stage then showText(payload.helpText, 30000) end
        end, 7000, 1))
    end
    if payload.objective then
        setObjective(payload.objective)
    elseif stage ~= "passed" and stage ~= "failed" then
        clearObjective()
    end
    if isElement(payload.cesar) then
        setCesarAnim(payload.cesar, payload.cesarAnim)
    end
    if payload.audio == "drive" then
        -- Dialogo de camino (SYN1_FC/FD): el SCM lo arranca 3.5 s despues de
        -- que Cesar sube al auto.
        rememberTimer(setTimer(function()
            if state.active and state.stage == stage then playQueue(SPO.audio.drive.lines) end
        end, SPO.audio.drive.delayMs, 1))
    end
end)

addEvent("spo:audio", true)
addEventHandler("spo:audio", resourceRoot, function(token, lines)
    if not isCurrent(token) or type(lines) ~= "table" then return end
    playQueue(lines)
end)

-- Spawn diferido de Cesar (SYN1_6549): el stage go_cesar arranca sin el ped;
-- el server lo crea cuando el jugador se acerca y aca se le arma la anim.
addEvent("spo:cesar", true)
addEventHandler("spo:cesar", resourceRoot, function(token, ped, anim)
    if not isCurrent(token) or not isElement(ped) then return end
    setCesarAnim(ped, anim)
end)

addEvent("spo:camera", true)
addEventHandler("spo:camera", resourceRoot, function(token, cmd)
    if not isCurrent(token) or type(cmd) ~= "table" then return end
    applyCamera(cmd)
end)

-- Look-ats del outro (task_look_at_char del SCM). target es un elemento.
addEvent("spo:lookAt", true)
addEventHandler("spo:lookAt", resourceRoot, function(token, ped, target, ms)
    if not isCurrent(token) or not isElement(ped) then return end
    if type(setPedLookAt) ~= "function" or not isElement(target) then return end
    local x, y, z = getElementPosition(target)
    local duration = tonumber(ms) or 3000
    if duration < 0 then duration = 60000 end
    pcall(setPedLookAt, ped, x, y, z, duration, true)
end)

-- Salida del auto con animacion nativa. El runtime de cohortes no puede
-- sacar a un ped de un vehiculo (leave_car exige member.vehicle y a la vez el
-- sample de 500 ms mata la cohorte cuando el ped deja ese asiento), y
-- removePedFromVehicle del server lo teletransporta al techo sin animacion.
-- El cliente ejecuta la tarea nativa leave_car y el server sondea
-- isPedInVehicle hasta que el ped pisa el piso.
addEvent("spo:pedExit", true)
addEventHandler("spo:pedExit", resourceRoot, function(token, key, ped, vehicle)
    if not isCurrent(token) or not isElement(ped) or not isElement(vehicle) then return end
    if not isPedInVehicle(ped) then
        return clientLog("exit", tostring(key) .. " already_out")
    end
    if type(setPedTaskSequence) ~= "function" then
        return clientLog("exit", tostring(key) .. " native_missing")
    end
    local called, ok = pcall(setPedTaskSequence, ped, {{task = "leave_car", vehicle = vehicle}})
    clientLog("exit", tostring(key) .. " ok=" .. tostring(called and ok == true))
end)

-- Pausa en el lugar (task_stand_still del SCM) antes de girar al muelle: es
-- la unica ventana con heading valido para Jizzy. Si la nativa falta, el ped
-- igual queda quieto porque el server retrasa la cohorte de caminata.
addEvent("spo:pedStandStill", true)
addEventHandler("spo:pedStandStill", resourceRoot, function(token, key, ped, ms)
    if not isCurrent(token) or not isElement(ped) then return end
    if type(setPedStandStill) ~= "function" then
        return clientLog("standstill", tostring(key) .. " native_missing")
    end
    local duration = math.max(0, math.floor(tonumber(ms) or 0))
    local called, ok = pcall(setPedStandStill, ped, duration)
    clientLog("standstill", tostring(key) .. " ok=" .. tostring(called and ok == true))
end)

-- El server marca el objetivo a fotografiar; el cliente le pone blip y
-- cartel (SYN1_04), y valida las fotos contra ese ped.
addEvent("spo:photoTarget", true)
addEventHandler("spo:photoTarget", resourceRoot, function(token, key, ped)
    if not isCurrent(token) then return end
    clearPhotoTarget()
    if not key or not isElement(ped) then return end
    state.photoTargetKey = key
    state.photoTargetPed = ped
    state.photoBlip = createBlipAttachedTo(ped, 0, 2, 255, 220, 80, 255)
    if isElement(state.photoBlip) then setElementDimension(state.photoBlip, state.dim) end
    showText("SYN1_04", 5000)
end)

addEvent("spo:passed", true)
addEventHandler("spo:passed", resourceRoot, function(token)
    if not isCurrent(token) then return end
    clearObjective()
    clearPhotoTarget()
end)

addEvent("spo:cleanup", true)
addEventHandler("spo:cleanup", resourceRoot, function(token, id)
    if not isCurrent(token) then return end
    cleanup()
end)

-- Tecla 9 (solo si SPO.debug): el cliente solo pide avanzar; el server elige
-- el checkpoint segun su stage real.
addEventHandler("onClientKey", root, function(button, press)
    if not press or button ~= "9" or not state.active or not SPO.debug then return end
    triggerServerEvent("spo:debugJump", resourceRoot, state.token)
end)

-- La copia se destruyo del lado server (fin/quit): limpiar el cliente.
addEvent("srphotoop:end", true)
addEventHandler("srphotoop:end", resourceRoot, function(token)
    if isCurrent(token) then cleanup() end
end)

addEventHandler("onClientResourceStart", resourceRoot, function()
    triggerServerEvent("srphotoop:clientReady", resourceRoot)
end)

addEventHandler("onClientResourceStop", resourceRoot, cleanup)
