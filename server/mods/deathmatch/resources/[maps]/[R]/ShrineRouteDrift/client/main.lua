-- Modelos del mapa + vehiculo custom con audio HD.
--
-- El gestor de audio de neon solo acepta modelos GTA nativos en vehicles.conf
-- (el parser valida CClientVehicleManager::IsValidModel), asi que el Mazda se
-- aplica sobre el Zr-350 (477) mientras corre este mapa. Los reemplazos viven
-- en este resource: al detenerlo, el Zr-350 vuelve a la normalidad.
--
-- El editor copia este resource a editor_test/editor_dump al testear. Esa copia
-- no debe reemplazar los modelos: al detenerse se llevaria los reemplazos del
-- resource original.

local SCRATCH_RESOURCES = { editor_test = true, editor_dump = true }
if SCRATCH_RESOURCES[getResourceName(getThisResource())] then
    return
end

local VEHICLE_MODEL = 477
local VEHICLE_DFF = "vehicle/zr350.dff"
local VEHICLE_TXD = "vehicle/zr350.txd"
local AUDIO_CONFIG = "audio/vehicles.conf"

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

local loadedTxds = {}
local appliedSignature = nil
local vehicleApplied = false

local function applyModel(model, id)
    if model.col then
        local col = engineLoadCOL(model.col)
        if col then
            engineReplaceCOL(col, id)
        end
    end

    local txd = loadedTxds[model.txd]
    if txd == nil then
        txd = engineLoadTXD(model.txd, true) or false
        loadedTxds[model.txd] = txd
    end
    if txd then
        engineImportTXD(txd, id)
    end

    local dff = engineLoadDFF(model.dff)
    if dff then
        engineReplaceModel(dff, id)
    end

    if engineSetModelLODDistance then
        -- El modelo hereda la distancia de dibujo del padre (1337, un tacho).
        -- extendedLod permite pasar el tope de 325 que aplica MTA.
        engineSetModelLODDistance(id, model.distance or 600, true)
    end

    -- Los objetos pueden haberse creado antes del reemplazo. Restremear el
    -- modelo hace que tomen la distancia nueva sin recrear nada.
    if engineRestreamModel then
        engineRestreamModel(id)
    end
end

local function applyVehicle()
    if vehicleApplied then
        return
    end
    vehicleApplied = true

    local txd = engineLoadTXD(VEHICLE_TXD, true)
    if txd then
        engineImportTXD(txd, VEHICLE_MODEL)
    end

    local dff = engineLoadDFF(VEHICLE_DFF)
    if dff then
        engineReplaceModel(dff, VEHICLE_MODEL)
    end

    engineLoadVehicleAudioConfig(AUDIO_CONFIG)
end

-- Firma de los IDs para detectar cuando el registry se reinicio y cambio los
-- IDs: en ese caso hay que volver a cargar los modelos sobre los IDs nuevos.
local function signatureOf(ids)
    local parts = {}
    for _, model in ipairs(SHRINE_MODELS) do
        parts[#parts + 1] = tostring(ids[model.name] or 0)
    end
    return table.concat(parts, ":")
end

local function applyModels(ids)
    if type(ids) ~= "table" then
        return
    end

    local signature = signatureOf(ids)
    if signature == appliedSignature then
        return
    end
    appliedSignature = signature

    for _, model in ipairs(SHRINE_MODELS) do
        local id = ids[model.name]
        if id then
            applyModel(model, id)
        end
    end
end

addEvent("shrine:modelIds", true)
addEventHandler("shrine:modelIds", resourceRoot, applyModels)

addEventHandler("onClientResourceStart", resourceRoot, function()
    applyVehicle()
    triggerServerEvent("shrine:requestModels", resourceRoot)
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
