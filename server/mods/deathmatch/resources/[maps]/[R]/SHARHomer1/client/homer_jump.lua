-- Doble salto (sin tocar el salto normal).
--
-- El primer salto es 100% nativo: no le aplicamos velocidad para no hacerlo
-- más alto. El segundo press, en el aire, es el boost del doble salto. Después
-- del segundo no se puede volver a saltar hasta tocar el piso.
--
-- Es client-side: cada jugador se aplica el suyo y el server no participa.

-- El editor copia este resource a editor_test/editor_dump al testear: la copia
-- no tiene que duplicar el salto.
local SCRATCH_RESOURCES = { editor_test = true, editor_dump = true }
if SCRATCH_RESOURCES[getResourceName(getThisResource())] then
    return
end

-- Velocidad vertical del doble salto. El salto nativo ronda 0.5; 0.6 levanta
-- lo justo para notarse sin volar. Subir a 0.7 si querés más impulso.
local AIR_JUMP_SPEED = 0.6
local MAX_JUMPS = 2            -- salto nativo + doble salto
local JUMP_COOLDOWN = 150      -- ms entre presses (anti-rebote de tecla)

local jumpsUsed = 0
local jumpWasDown = false
local lastJump = 0

local function applyAirJump()
    if not isElement(localPlayer) or getElementHealth(localPlayer) <= 0 then
        return
    end

    local vx, vy, vz = getElementVelocity(localPlayer)
    -- math.max: si venís subiendo más rápido, no te frenamos.
    setElementVelocity(localPlayer, vx, vy, math.max(vz, AIR_JUMP_SPEED))
end

addEventHandler("onClientPreRender", root, function()
    if not isElement(localPlayer) then
        return
    end

    -- Al tocar el piso se recargan los saltos.
    local onGround = isPedOnGround(localPlayer)
    if onGround then
        jumpsUsed = 0
    end

    local jumpDown = getControlState("jump")
    local pressed = jumpDown and not jumpWasDown
    jumpWasDown = jumpDown
    if not pressed then
        return
    end

    if getElementHealth(localPlayer) <= 0 or isPedInVehicle(localPlayer) then
        return
    end

    -- Desde el piso salta el juego: no tocamos nada.
    if onGround then
        jumpsUsed = 1
        return
    end

    -- En el aire: solo queda el doble salto. Después de eso, hasta tocar el
    -- piso no hay más.
    if jumpsUsed >= MAX_JUMPS then
        return
    end

    local now = getTickCount()
    if now - lastJump < JUMP_COOLDOWN then
        return
    end
    lastJump = now
    jumpsUsed = MAX_JUMPS

    -- Se aplica un instante después para pisar la caída del salto.
    setTimer(applyAirJump, 30, 1)
end)