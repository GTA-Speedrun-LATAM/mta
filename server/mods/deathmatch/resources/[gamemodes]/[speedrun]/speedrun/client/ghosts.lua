-- Fantasmas de otros jugadores (cross-dimension).
--
-- Cada jugador corre en su propia dimension, asi que MTA no puede mostrar los
-- jugadores reales entre si. El server manda la lista de jugadores visibles y
-- aca se dibujan proxies locales (vehiculo o ped) con alpha, dentro de la
-- dimension del jugador local.
--
-- El ped a pie NO va congelado: se maneja con setPedControlState para que la
-- animacion nativa de caminar/correr/agacharse/apuntar salga con el arma real.
-- La posicion del server sigue siendo autoritativa: cada frame se interpola y
-- se corrige suavemente si el ped se desvia. Los vehiculos siguen congelados.
SR = SR or {}

local GHOST_ALPHA_DEFAULT = 120
local GHOST_SOFT_DIST = 0.35   -- desvio a partir del cual se corrige
local GHOST_SNAP_DIST = 2.5    -- desvio a partir del cual se teletransporta
local GHOST_CORRECT_RATE = 7   -- que tan rapido se aplica la correccion
local GHOST_AIM_SEND_MS = 100  -- frecuencia del punto de mira del cliente
-- Tipos que el ped fantasma no debe poder empujar.
local GHOST_COLLIDABLE_TYPES = { player = true, ped = true, vehicle = true }
local GHOST_WHEEL_RADIUS_DEFAULT = 0.35
-- Si en la prueba visual las ruedas giran al reves, pasar esto a -1.
local GHOST_WHEEL_SPIN_SIGN = 1

local ghosts = {} -- [id] = { element, ped, kind, ... }
local ghostAlpha = GHOST_ALPHA_DEFAULT
local lastAimSentAt = 0

local function lerpAngle(a, b, k)
    local d = (b - a + 180) % 360 - 180
    return a + d * k
end

-- Radio aproximado para convertir velocidad lineal en giro visual de rueda.
-- No hace falta exactitud: es solo estetica.
local function wheelRadiusFor(vehicle)
    local t = getVehicleType(vehicle)
    t = type(t) == "string" and t:lower() or ""
    if t == "bike" or t == "bicycle" or t == "bmx" then return 0.30 end
    if t == "trailer" then return 0.32 end
    return GHOST_WHEEL_RADIUS_DEFAULT
end

-- Outfit inicial del SP para CJ fantasma: el modelo 0 crudo trae el tank negro
-- de MTA. Solo torso (el resto del modelo base ya viene bien), igual que
-- PlayerState.applyDefaultClothes del server.
local CJ_GHOST_CLOTHES = {
    {"vest", "vest", 0},        -- White Tank
}

local function applyDefaultClothes(ped)
    if not isElement(ped) or getElementModel(ped) ~= 0 then return end
    for _, clothes in ipairs(CJ_GHOST_CLOTHES) do
        pcall(addPedClothes, ped, clothes[1], clothes[2], clothes[3])
    end
end

local function destroyGhost(id)
    local g = ghosts[id]
    if not g then return end
    if isElement(g.driver) then destroyElement(g.driver) end
    if isElement(g.element) then destroyElement(g.element) end
    ghosts[id] = nil
end

local function clearGhosts()
    for id in pairs(ghosts) do destroyGhost(id) end
end

-- Pone el arma real en la mano del fantasma (solo a pie). No se dispara: el
-- control fire nunca se activa. giveWeapon/takeWeapon son server-side; para un
-- ped client-side va givePedWeapon (no hace falta sacar el arma vieja: al
-- cambiar de slot GTA deja de mostrarla).
local function applyWeapon(g)
    local ped = g.ped
    if not isElement(ped) then return end
    if g.weapon == g.wantWeapon and g.weaponSlot == g.wantSlot then return end

    g.weapon = g.wantWeapon
    g.weaponSlot = g.wantSlot

    local weapon = g.weapon or 0
    local slot = g.weaponSlot or 0
    if weapon > 0 then
        if getPedWeapon(ped, slot) ~= weapon then
            givePedWeapon(ped, weapon, 1, true)
        end
        setPedWeaponSlot(ped, slot)
    else
        setPedWeaponSlot(ped, 0)
    end
end

-- Aplica al ped solo los controles que cambiaron.
local function applyControls(g)
    local ped = g.ped
    if not isElement(ped) then return end
    local aiming = g.aiming == true
    -- Mientras apunta, left/right son strafe; sin apuntar la rotacion ya viene
    -- del server y solo alcanza con forwards/backwards.
    local desired = {}
    for _, name in ipairs(GhostLogic.CONTROLS) do
        local state = g.controls[name] == true
        if (name == "left" or name == "right") and not aiming then state = false end
        desired[name] = state
    end
    local changed = GhostLogic.changedControls(g.applied, desired)
    for _, c in ipairs(changed) do
        setPedControlState(ped, c.name, c.state)
        g.applied[c.name] = c.state
    end

    if g.appliedAim ~= aiming then
        setPedControlState(ped, "aim_weapon", aiming)
        g.appliedAim = aiming
    end

    if g.appliedDucked ~= g.ducked then
        local toggle, nextDucked = GhostLogic.crouchToggle(g.ducked, g.appliedDucked)
        if toggle then
            -- El control crouch es un toggle: true y false al frame siguiente.
            setPedControlState(ped, "crouch", true)
            setTimer(function()
                if isElement(ped) then setPedControlState(ped, "crouch", false) end
            end, 0, 1)
            g.appliedDucked = nextDucked
        end
    end
end

local function applyAim(g)
    if not g.aiming or not isElement(g.ped) then return end
    local x, y, z = GhostLogic.aimPoint(g.aim)
    if not x then
        -- Sin punto fresco: apuntar al frente segun la rotacion interpolada.
        local rad = math.rad(g.rz)
        x = g.x - math.sin(rad) * 10
        y = g.y + math.cos(rad) * 10
        z = g.z + 0.6
    end
    setPedAimTarget(g.ped, x, y, z)
end

local function createGhostElement(entry, kind)
    local model = tonumber(entry.model) or 0
    local skin = tonumber(entry.skin) or model
    local interior = tonumber(entry.interior) or 0
    local element, driver
    if kind == "ped" then
        -- Descongelado: necesita estar libre para que setPedControlState
        -- ejecute las tareas de caminar/correr/agacharse/apuntar.
        element = createPed(skin, entry.x, entry.y, entry.z, tonumber(entry.rz) or 0)
        if element then
            applyDefaultClothes(element)
            setElementFrozen(element, false)
            -- Colisiones ON: con colisiones off el ped queda estatico y
            -- setPedControlState no lo mueve (bug conocido de MTA). Despues se
            -- lo hace no-colisionable contra jugadores/vehiculos/peds cercanos.
            setElementCollisionsEnabled(element, true)
            if type(setPedUseNativeWalkingStyle) == "function" then
                pcall(setPedUseNativeWalkingStyle, element, true)
            end
            local style = tonumber(entry.walkingStyle)
            if style then pcall(setPedWalkingStyle, element, style) end
        end
    else
        element = createVehicle(model, entry.x, entry.y, entry.z)
        if element then
            if type(entry.colors) == "table" and #entry.colors >= 12 then
                setVehicleColor(element, unpack(entry.colors))
            end
            -- Conductor fantasma sentado en el vehiculo, para que no quede un
            -- vehiculo vacio flotando.
            driver = createPed(skin, entry.x, entry.y, entry.z, tonumber(entry.rz) or 0)
            if driver then
                applyDefaultClothes(driver)
                warpPedIntoVehicle(driver, element, tonumber(entry.seat) or 0)
                setElementAlpha(driver, ghostAlpha)
                setElementCollisionsEnabled(driver, false)
                setElementDimension(driver, getElementDimension(localPlayer))
                setElementInterior(driver, interior)
            end
            -- Un vehiculo client-side tiene fisica: congelado queda fijo y lo
            -- movemos/rotamos nosotros en cada frame. Solo yaw: el fantasma
            -- siempre va nivelado (rx/ry en 0) para evitar giros raros.
            setElementFrozen(element, true)
            setElementRotation(element, 0, 0, tonumber(entry.rz) or 0)
        end
    end
    if not element then
        if isElement(driver) then destroyElement(driver) end
        return nil, nil
    end
    setElementAlpha(element, ghostAlpha)
    if kind == "vehicle" then setElementCollisionsEnabled(element, false) end
    setElementDimension(element, getElementDimension(localPlayer))
    setElementInterior(element, interior)
    return element, driver
end

-- El ped fantasma necesita colisiones con el mundo para caminar, pero no debe
-- empujar al jugador local, vehiculos ni otros peds. setElementCollidableWith
-- desactiva solo esos pares y deja intacta la colision con el terreno.
-- El streaming ya implica misma dimension y proximidad, asi que no hace falta
-- chequear ninguna de las dos.
local function isolateFrom(g, el)
    if not isElement(g.element) or not isElement(el) then return end
    if el == g.element or el == g.driver then return end
    if not GHOST_COLLIDABLE_TYPES[getElementType(el)] then return end
    setElementCollidableWith(g.element, el, false)
    setElementCollidableWith(el, g.element, false)
end

-- Pase inicial al crear el fantasma: solo lo que ya esta streameado. Lo que
-- entre despues lo cubre onClientElementStreamIn.
local function isolateStreamed(g)
    for _, elementType in ipairs({ "player", "ped", "vehicle" }) do
        for _, el in ipairs(getElementsByType(elementType, root, true)) do
            isolateFrom(g, el)
        end
    end
end

local function updateGhost(entry)
    local kind = entry.onFoot == true and "ped" or "vehicle"
    local model = tonumber(entry.model)
    local skin = tonumber(entry.skin) or model
    local seat = tonumber(entry.seat) or -1
    local g = ghosts[entry.id]
    if g and (g.kind ~= kind or g.model ~= model or g.skin ~= skin or g.seat ~= seat) then
        destroyGhost(entry.id)
        g = nil
    end
    if not g then
        local element, driver = createGhostElement(entry, kind)
        if not element then return end
        g = {
            id = entry.id,
            kind = kind,
            model = model,
            skin = skin,
            seat = seat,
            element = element,
            driver = driver,
            ped = kind == "ped" and element or driver,
            x = entry.x, y = entry.y, z = entry.z,
            rz = tonumber(entry.rz) or 0,
            tx = entry.x, ty = entry.y, tz = entry.z,
            trz = tonumber(entry.rz) or 0,
            name = tostring(entry.name or ""),
            interior = tonumber(entry.interior) or 0,
            updatedAt = getTickCount(),
            controls = GhostLogic.sanitizeControls(entry.controls),
            applied = GhostLogic.sanitizeControls(nil),
            aiming = type(entry.controls) == "table" and entry.controls.aim_weapon == true,
            aim = entry.aim,
            ducked = entry.ducked == true,
            appliedDucked = false,
            appliedAim = false,
            weapon = nil,
            weaponSlot = nil,
            wantWeapon = tonumber(entry.weapon) or 0,
            wantSlot = tonumber(entry.weaponSlot) or 0,
            walkingStyle = tonumber(entry.walkingStyle),
            onGround = entry.onGround == true,
            wheelAngle = 0,
            forwardSpeed = 0,
            wheelRadius = kind == "vehicle" and wheelRadiusFor(element) or 0,
        }
        ghosts[entry.id] = g
        if kind == "ped" then
            applyWeapon(g)
            applyControls(g)
            isolateStreamed(g)
        end
    else
        g.tx, g.ty, g.tz = entry.x, entry.y, entry.z
        g.trz = tonumber(entry.rz) or 0
        g.name = tostring(entry.name or g.name)
        g.interior = tonumber(entry.interior) or g.interior
        g.controls = GhostLogic.sanitizeControls(entry.controls)
        g.aiming = type(entry.controls) == "table" and entry.controls.aim_weapon == true
        g.aim = entry.aim
        g.ducked = entry.ducked == true
        g.wantWeapon = tonumber(entry.weapon) or g.wantWeapon or 0
        g.wantSlot = tonumber(entry.weaponSlot) or g.wantSlot or 0
        g.onGround = entry.onGround == true
        g.forwardSpeed = tonumber(entry.forwardSpeed) or 0
        local style = tonumber(entry.walkingStyle)
        if kind == "ped" then
            if style and style ~= g.walkingStyle then
                g.walkingStyle = style
                pcall(setPedWalkingStyle, g.element, style)
            end
            applyWeapon(g)
        end
        for _, el in ipairs({ g.element, g.driver }) do
            if isElement(el) then
                setElementAlpha(el, ghostAlpha)
                setElementDimension(el, getElementDimension(localPlayer))
                setElementInterior(el, g.interior)
            end
        end
    end
end

addEvent("sr:ghosts", true)
addEventHandler("sr:ghosts", resourceRoot, function(entries, alpha)
    ghostAlpha = math.max(0, math.min(255, tonumber(alpha) or ghostAlpha))
    local seen = {}
    if type(entries) == "table" then
        for _, entry in ipairs(entries) do
            if type(entry) == "table" and type(entry.id) == "number" then
                seen[entry.id] = true
                updateGhost(entry)
            end
        end
    end
    -- La lista es completa: lo que no vino ya no se ve.
    for id in pairs(ghosts) do
        if not seen[id] then destroyGhost(id) end
    end
end)

-- Suavizado: los updates llegan cada ~100 ms; interpolamos posicion/rotacion.
addEventHandler("onClientPreRender", root, function()
    if SR.hudHidden or SR.resultsVisible then return end
    local now = getTickCount()
    for _, g in pairs(ghosts) do
        if isElement(g.element) then
            local dt = math.min(0.1, (now - (g.updatedAt or now)) / 1000)
            g.updatedAt = now
            local k = math.min(1, dt * 12)
            g.x = g.x + (g.tx - g.x) * k
            g.y = g.y + (g.ty - g.y) * k
            g.z = g.z + (g.tz - g.z) * k
            g.rz = lerpAngle(g.rz, g.trz, k)

            if g.kind == "ped" then
                if isElement(g.ped) then
                    setElementRotation(g.ped, 0, 0, g.rz)
                    applyControls(g)
                    applyAim(g)
                end
                -- El server manda la posicion real; el ped camina por su cuenta
                -- y aca solo se corrige la deriva.
                local ax, ay, az = getElementPosition(g.element)
                local nx, ny, nz, snapped = GhostLogic.correction(
                    ax, ay, az, g.x, g.y, g.z, dt,
                    GHOST_SOFT_DIST, GHOST_SNAP_DIST, GHOST_CORRECT_RATE)
                if snapped then
                    setElementPosition(g.element, nx, ny, nz, false)
                    setElementVelocity(g.element, 0, 0, 0)
                elseif nx ~= ax or ny ~= ay or nz ~= az then
                    setElementPosition(g.element, nx, ny, nz, false)
                end
                -- Con colisiones con el mundo, el ped se sostiene solo en el piso. Igual se
-- anula la velocidad vertical negativa cuando la fuente esta en el piso para
-- que no se hunda entre correcciones.
                if g.onGround and not g.controls.jump then
                    local vx, vy, vz = getElementVelocity(g.element)
                    if vz < 0 then setElementVelocity(g.element, vx, vy, 0) end
                end
            else
                setElementPosition(g.element, g.x, g.y, g.z, false)
                setElementRotation(g.element, 0, 0, g.rz)
                if type(setVehicleWheelsRotation) == "function" then
                    g.wheelAngle = GhostLogic.wheelSpin(g.wheelAngle or 0, g.forwardSpeed or 0,
                        dt, g.wheelRadius, GHOST_WHEEL_SPIN_SIGN)
                    setVehicleWheelsRotation(g.element, g.wheelAngle)
                end
            end
        end
    end
end)

-- Punto de mira del jugador local: se manda al server para que el fantasma
-- apunte exactamente donde apunta el original. getPedTargetCollision/End son
-- client-side, por eso no lo puede resolver el server solo.
addEventHandler("onClientPreRender", root, function()
    if not isElement(localPlayer) or isPedDead(localPlayer) then return end
    local now = getTickCount()
    if now - lastAimSentAt < GHOST_AIM_SEND_MS then return end
    lastAimSentAt = now
    if getPedControlState(localPlayer, "aim_weapon") ~= true then return end
    local x, y, z
    if type(getPedTargetCollision) == "function" then
        x, y, z = getPedTargetCollision(localPlayer)
    end
    if not x then
        x, y, z = getPedTargetEnd(localPlayer)
    end
    if x and y and z then
        triggerServerEvent("sr:ghostAim", resourceRoot, x, y, z)
    end
end)

-- El fantasma es visual: no debe morir ni perder salud por el fuego local.
local function isGhostElement(el)
    if not isElement(el) then return false end
    for _, g in pairs(ghosts) do
        if g.element == el or g.driver == el then return true end
    end
    return false
end

addEventHandler("onClientPedDamage", root, function()
    if isGhostElement(source) then
        cancelEvent()
        setElementHealth(source, 1000)
    end
end)

-- Nametag de cada fantasma.
addEventHandler("onClientRender", root, function()
    if SR.hudHidden or SR.resultsVisible then return end
    local ui, drawText = SR.ui, SR.drawText
    if not ui or not drawText then return end
    local sw, sh = guiGetScreenSize()
    local px, py, pz = getElementPosition(localPlayer)
    for _, g in pairs(ghosts) do
        if isElement(g.element) and g.name ~= "" and getDistanceBetweenPoints3D(px, py, pz, g.x, g.y, g.z) < 250 then
            local zOffset = g.kind == "vehicle" and 2.0 or 1.2
            local sx, sy = getScreenFromWorldPosition(g.x, g.y, g.z + zOffset)
            if sx and sy and sx > 0 and sy > 0 and sx < sw and sy < sh then
                local name = g.name:gsub("#%x%x%x%x%x%x", "")
                drawText(name, sx - ui(200), sy - ui(18), sx + ui(200), sy,
                    tocolor(255, 255, 255, 220), ui(0.9), "default-bold")
            end
        end
    end
end)

-- Los elementos streameados cambian todo el tiempo (jugador entra/sale del auto,
-- aparece trafico). En vez de refrescar los pares periodicamente, se aplican
-- cuando el elemento entra en streaming: es el unico momento en que aparece uno
-- nuevo. Los pares viejos se descartan solos al destruirse el elemento.
addEventHandler("onClientElementStreamIn", root, function()
    for _, g in pairs(ghosts) do
        if g.kind == "ped" then isolateFrom(g, source) end
    end
end)

-- Limpieza en transiciones de ronda y al parar el resource.
addEventHandler("sr:countdown", resourceRoot, function() clearGhosts() end)
addEventHandler("sr:results", resourceRoot, function() clearGhosts() end)
addEventHandler("sr:failed", resourceRoot, function() clearGhosts() end)
addEventHandler("sr:finished", resourceRoot, function() clearGhosts() end)
addEventHandler("onClientResourceStop", resourceRoot, function() clearGhosts() end)