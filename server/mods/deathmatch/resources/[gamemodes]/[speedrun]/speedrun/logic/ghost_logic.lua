-- Reglas puras de los fantasmas cross-dimension (sin APIs de MTA). Lua 5.1.
-- Las usa client/ghosts.lua para decidir controles, crouch, mira y correccion de
-- posicion; los tests de speedrun/tests las cubren sin arrancar el server.

GhostLogic = {}

-- Controles de a pie que el server puede leer con getControlState y que el
-- cliente reaplica sobre el ped fantasma con setPedControlState.
GhostLogic.CONTROLS = {
    "forwards", "backwards", "left", "right",
    "sprint", "walk", "jump",
}

-- Normaliza el payload del server: solo booleanos, todos los controles presentes.
function GhostLogic.sanitizeControls(raw)
    local out = {}
    for _, name in ipairs(GhostLogic.CONTROLS) do
        out[name] = type(raw) == "table" and raw[name] == true
    end
    return out
end

-- Lista de { name, state } que difieren del estado ya aplicado al ped.
function GhostLogic.changedControls(current, desired)
    local changed = {}
    for _, name in ipairs(GhostLogic.CONTROLS) do
        local want = desired[name] == true
        if current[name] ~= want then
            changed[#changed + 1] = { name = name, state = want }
        end
    end
    return changed
end

-- El control crouch de GTA es un toggle: hay que pulsarlo y soltarlo en el
-- siguiente frame. Devuelve si hay que togglear y el estado resultante.
function GhostLogic.crouchToggle(wantDucked, isDucked)
    wantDucked = wantDucked == true
    isDucked = isDucked == true
    if wantDucked == isDucked then return false, isDucked end
    return true, wantDucked
end

-- Punto de mira que mando el cliente de origen. El server ya lo descarta
-- cuando queda viejo, asi que aca solo se validan las coordenadas.
function GhostLogic.aimPoint(aim)
    if type(aim) ~= "table" then return nil end
    local x, y, z = aim.x, aim.y, aim.z
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return nil end
    if x ~= x or y ~= y or z ~= z then return nil end -- NaN
    if x == math.huge or x == -math.huge or y == math.huge or y == -math.huge or
        z == math.huge or z == -math.huge then return nil end
    return x, y, z
end

-- Corrige la posicion del fantasma contra la posicion interpolada del server.
-- Lejos: snap. Cerca: acerca una fraccion por frame. Dentro del dead zone: no toca.
function GhostLogic.correction(ax, ay, az, tx, ty, tz, dt, softDist, snapDist, rate)
    local dx, dy, dz = tx - ax, ty - ay, tz - az
    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    if dist > snapDist then
        return tx, ty, tz, true
    end
    if dist > softDist then
        local k = math.min(1, math.max(0, dt) * rate)
        if k <= 0 then return ax, ay, az, false end
        return ax + dx * k, ay + dy * k, az + dz * k, false
    end
    return ax, ay, az, false
end

-- Velocidad hacia adelante en el eje local del vehiculo (positiva = avanza,
-- negativa = reversa). rz es el yaw en grados.
function GhostLogic.forwardSpeed(vx, vy, rz)
    if type(vx) ~= "number" or type(vy) ~= "number" or type(rz) ~= "number" then return 0 end
    if vx ~= vx or vy ~= vy or rz ~= rz then return 0 end -- NaN
    local rad = math.rad(rz)
    return vx * -math.sin(rad) + vy * math.cos(rad)
end

-- Angulo visual de la rueda. radio en metros, dt en segundos, sign permite
-- invertir el sentido si el modelo gira al reves.
function GhostLogic.wheelSpin(angle, speed, dt, radius, sign)
    angle = tonumber(angle) or 0
    speed = tonumber(speed) or 0
    dt = tonumber(dt) or 0
    radius = tonumber(radius) or 0.35
    sign = tonumber(sign) or 1
    angle = angle % 360
    if radius <= 0 or dt <= 0 then return angle end
    if speed ~= speed or speed == math.huge or speed == -math.huge then return angle end
    local delta = speed * dt / radius * (180 / math.pi) * sign
    local out = (angle + delta) % 360
    if out ~= out or out == math.huge or out == -math.huge then return angle end
    return out
end