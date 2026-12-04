-- Geometria custom del mapa, creada entera en el cliente: reserva los IDs,
-- carga DFF/TXD/COL y crea los objetos de shared/objects.lua. MTA libera los
-- modelos y los objetos solo al detener el resource.

-- El editor copia este resource a editor_test/editor_dump al testear. El
-- resource original ya esta corriendo durante el Test, asi que la copia no
-- tiene que crear la geometria otra vez.
local SCRATCH_RESOURCES = { editor_test = true, editor_dump = true }
if SCRATCH_RESOURCES[getResourceName(getThisResource())] then
    return
end

local PARENT_MODEL = 1337

local createdObjects = {}

local function warn(message)
    outputDebugString("[mapa] " .. message, 2)
end

-- Vehiculo: el DFF/TXD del Mazda RX-7 se aplica sobre el Zr-350 mientras corre
-- este mapa. MTA revierte el reemplazo al detener el resource.
local VEHICLE_MODEL = 477
local VEHICLE_DFF = "vehicle/zr350.dff"
local VEHICLE_TXD = "vehicle/zr350.txd"

-- Handling de drift aplicado localmente al vehiculo que maneja este cliente.
-- Base ZR-350 (HT_ZR350): engineAcceleration 11.2, tractionMultiplier 0.8,
-- tractionLoss 0.8, steeringLock 30, maxVelocity 200, mass 1400.
local DRIFT_HANDLING = {
    maxVelocity = 175,
    engineAcceleration = 30,
    engineInertia = 7,
    driveType = "rwd",
    numberOfGears = 5,
    tractionMultiplier = 0.7,
    tractionLoss = 0.82,
    tractionBias = 0.43,
    steeringLock = 50,
    suspensionForceLevel = 1.5,
    suspensionDamping = 0.15,
    suspensionHighSpeedDamping = 0,
    suspensionFrontRearBias = 0.5,
    brakeDeceleration = 11.1,
    brakeBias = 0.38,
    mass = 1500,
    turnMass = 2200,
    dragCoeff = 2.0,
    centerOfMass = { 0.0, 0.15, -0.2 },
}

local function applyVehicle()
    local txd = engineLoadTXD(VEHICLE_TXD, true)
    if not (txd and engineImportTXD(txd, VEHICLE_MODEL)) then
        warn("no se pudo cargar " .. VEHICLE_TXD)
    end
    local dff = engineLoadDFF(VEHICLE_DFF)
    if not (dff and engineReplaceModel(dff, VEHICLE_MODEL)) then
        warn("no se pudo cargar " .. VEHICLE_DFF)
    end
end

local function applyModel(model, id, loadedTxds)
    if model.col then
        local col = fileExists(model.col) and engineLoadCOL(model.col)
        if not (col and engineReplaceCOL(col, id)) then
            warn("no se pudo cargar la colision " .. model.col)
        end
    end

    local txd = loadedTxds[model.txd]
    if txd == nil then
        txd = fileExists(model.txd) and engineLoadTXD(model.txd, true) or false
        loadedTxds[model.txd] = txd
    end
    if not (txd and engineImportTXD(txd, id)) then
        warn("no se pudo cargar la textura " .. model.txd)
    end

    local dff = fileExists(model.dff) and engineLoadDFF(model.dff)
    if not (dff and engineReplaceModel(dff, id)) then
        warn("no se pudo cargar el modelo " .. model.dff)
    end

    -- El modelo hereda la distancia de dibujo del padre. extendedLod permite
    -- pasar el tope de 325 que aplica MTA.
    engineSetModelLODDistance(id, model.distance or 600, true)
end

local function loadModels()
    local ids = {}
    local loadedTxds = {}
    for _, model in ipairs(MAP_MODELS) do
        local id = engineRequestModel("object", PARENT_MODEL)
        if id then
            applyModel(model, id, loadedTxds)
            ids[model.name] = id
        else
            warn("no se pudo reservar un ID para " .. model.name)
        end
    end
    return ids
end

local function createInstance(model, instance, dimension, isLowLOD)
    local object = createObject(model, instance.x, instance.y, instance.z, 0, 0, 0, isLowLOD)
    if not object then
        warn("no se pudo crear un objeto del modelo " .. tostring(instance.model))
        return
    end
    setElementRotation(object, instance.rx, instance.ry, instance.rz, "ZYX")
    setElementDimension(object, dimension)
    createdObjects[#createdObjects + 1] = object
end

local function createObjects(ids, dimension)
    local lodCopies = {}
    for _, model in ipairs(MAP_MODELS) do
        lodCopies[model.name] = model.lodCopy
    end

    for _, instance in ipairs(MAP_OBJECTS) do
        -- model es el nombre de un modelo custom o el ID de uno nativo.
        local isCustom = type(instance.model) == "string"
        local model = instance.model
        if isCustom then
            model = ids[instance.model]
        end
        if model then
            createInstance(model, instance, dimension, false)
            -- Las mallas grandes se crean dos veces: la copia normal (con
            -- colision) y una low-LOD sin colision para verlas desde lejos.
            if isCustom and lodCopies[instance.model] then
                createInstance(model, instance, dimension, true)
            end
        end
    end
end

local function moveObjects(dimension)
    for _, object in ipairs(createdObjects) do
        if isElement(object) then
            setElementDimension(object, dimension)
        end
    end
end

addEventHandler("onClientResourceStart", resourceRoot, function()
    applyVehicle()
    createObjects(loadModels(), getElementDimension(localPlayer))
end)

-- La geometria sigue al jugador (el editor trabaja y testea en otras
-- dimensiones).
addEventHandler("onClientElementDimensionChange", localPlayer, function(_, newDimension)
    moveObjects(newDimension)
end)

-- Se reaplica si el vehiculo cambia o si el handling volvio al default (pasa
-- al respawnear/re-streamear el coche). Comparar con tolerancia porque el
-- engine guarda los valores como float.
setTimer(function()
    local vehicle = getPedOccupiedVehicle(localPlayer)
    if not vehicle or getElementModel(vehicle) ~= VEHICLE_MODEL then
        return
    end

    local traction = getVehicleHandling(vehicle, "tractionMultiplier")
    if traction and math.abs(traction - DRIFT_HANDLING.tractionMultiplier) < 0.02 then
        return
    end

    for property, value in pairs(DRIFT_HANDLING) do
        setVehicleHandling(vehicle, property, value)
    end
end, 1000, 0)
