local SCRATCH_RESOURCES = { editor_test = true, editor_dump = true }
if SCRATCH_RESOURCES[getResourceName(getThisResource())] then
    return
end

local VEHICLE_MODEL = 567


local HOMER_HANDLING = {
    mass = 1400,
    turnMass = 6000,
    centerOfMass = { 0, -0.1, -0.5 },
    tractionMultiplier = 1.35,
    tractionLoss = 1.3,
    tractionBias = 0.45,

    driveType = "rwd",
    engineType = "petrol",
    numberOfGears = 4,
    maxVelocity = 125,
    engineAcceleration = 12,
    engineInertia = 13,
    dragCoeff = 1.8,

    steeringLock = 14,
    brakeDeceleration = 9,
    brakeBias = 0.52,

    suspensionForceLevel = 1.7,
    suspensionDamping = 0.3,
    suspensionHighSpeedDamping = 0.05,
    suspensionUpperLimit = 0.12,
    suspensionLowerLimit = -0.14,
    suspensionFrontRearBias = 0.5,
    suspensionAntiDiveMultiplier = 0.3,

    collisionDamageMultiplier = 0.05,
}

local DAMAGE_PROOF = false

local function applyToVehicle(vehicle)
    if not isElement(vehicle) or getElementType(vehicle) ~= "vehicle" then
        return
    end
    if getElementModel(vehicle) ~= VEHICLE_MODEL then
        return
    end

    -- Resistencia a choques: las puertas/paneles no se desprenden y, si está
    -- activado, el auto no recibe daño.
    setVehicleDoorsUndamageable(vehicle, true)
    if DAMAGE_PROOF then
        setVehicleDamageProof(vehicle, true)
    end
    for property, value in pairs(HOMER_HANDLING) do
        if not setVehicleHandling(vehicle, property, value) then
            outputServerLog("[SHAR1] no se pudo aplicar el handling: " .. property)
        end
    end
end

local function apply()
    for property, value in pairs(HOMER_HANDLING) do
        if not setModelHandling(VEHICLE_MODEL, property, value) then
            outputServerLog("[SHAR1] no se pudo setear el handling del modelo: " .. property)
        end
    end

    -- Los autos que ya existen (preview del editor, ronda en curso) no se
    -- actualizan solos con el cambio de modelo.
    for _, vehicle in ipairs(getElementsByType("vehicle")) do
        applyToVehicle(vehicle)
    end
end

local function revert()
    for property in pairs(HOMER_HANDLING) do
        setModelHandling(VEHICLE_MODEL, property, nil)
    end
    for _, vehicle in ipairs(getElementsByType("vehicle")) do
        if getElementModel(vehicle) == VEHICLE_MODEL then
            setVehicleHandling(vehicle, false)
        end
    end
end

addEventHandler("onResourceStart", resourceRoot, apply)
addEventHandler("onResourceStop", resourceRoot, revert)

-- Por si algún resource re-crea el auto con el handling viejo. En
-- onVehicleEnter el source es el vehículo.
addEventHandler("onVehicleEnter", root, function()
    applyToVehicle(source)
end)
