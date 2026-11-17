-- Crea la geometria custom de Shrine Route Drift y prepara el vehiculo.
--
-- Los objetos no viven en el .map: los modelos son IDs logicos que reserva el
-- registry [managers]/custom_models en runtime, asi que se crean por script
-- desde shared/objects.lua. Los checkpoints y spawnpoints si van en el .map y
-- se editan con el editor.
--
-- Distancias: el streamer de objetos de MTA corta a 500 unidades y el de
-- low-LOD a 1700 (CClientManager). Por eso las mallas grandes se crean dos
-- veces: una copia normal (con colision, hasta 500) y una low-LOD (sin
-- colision, hasta 1700) para que la isla se vea desde lejos.

-- El editor copia este resource a editor_test/editor_dump al testear. La copia
-- comparte los IDs logicos y, al detenerse, se lleva los reemplazos de modelos
-- del resource original. El resource original ya esta corriendo durante el
-- Test, asi que la copia no tiene que inicializarse.
local SCRATCH_RESOURCES = { editor_test = true, editor_dump = true }
if SCRATCH_RESOURCES[getResourceName(getThisResource())] then
    return
end

local REGISTRY = "custom_models"
local MODEL_PREFIX = "shrine_"
local EDITOR_DIMENSION_FALLBACK = 200

-- Vehiculo: el cliente aplica el DFF/TXD y el audio del Mazda sobre el Zr-350
-- (477), porque el gestor de audio solo acepta modelos nativos. El reemplazo
-- vive en el resource y se revierte al detenerlo.
local VEHICLE_MODEL = 477
local VEHICLE_AUDIO_MODE = "full"

local modelIds = {}
local createdObjects = {}
local lodCopyModels = {}
local setupDone = false
local upgradedVehicles = {}

local function qualifiedName(name)
    return MODEL_PREFIX .. name
end

local function editorRunning()
    local editorResource = getResourceFromName("editor")
    return editorResource ~= nil and getResourceState(editorResource) == "running"
end

-- Dimension en la que trabaja el editor (editor_main/workingdimension.lua).
local function workingDimension()
    local ok, dimension = pcall(function()
        return exports.editor_main:getWorkingDimension()
    end)
    if ok and type(dimension) == "number" then
        return dimension
    end
    return EDITOR_DIMENSION_FALLBACK
end

local function destroyObjects()
    for index = #createdObjects, 1, -1 do
        if isElement(createdObjects[index]) then
            destroyElement(createdObjects[index])
        end
        createdObjects[index] = nil
    end
end

local function usesLodCopy(modelName)
    return lodCopyModels[modelName] == true
end

local function createObjects()
    destroyObjects()

    -- Dimension 0 para jugar; la del editor para poder ubicar checkpoints
    -- sobre la geometria. Se crean en las dos para que Test siga funcionando.
    local dimensions = { 0 }
    if editorRunning() then
        dimensions[#dimensions + 1] = workingDimension()
    end

    for _, instance in ipairs(SHRINE_OBJECTS) do
        local model = instance.model
        local isCustom = type(model) == "string"
        if isCustom then
            model = modelIds[model]
        end

        if model then
            for _, dimension in ipairs(dimensions) do
                local object = createObject(model, instance.x, instance.y, instance.z)
                if object then
                    setElementRotation(object, instance.rx, instance.ry, instance.rz, "ZYX")
                    setElementDimension(object, dimension)
                    createdObjects[#createdObjects + 1] = object
                end

                if isCustom and usesLodCopy(instance.model) then
                    local lod = createObject(model, instance.x, instance.y, instance.z, 0, 0, 0, true)
                    if lod then
                        setElementRotation(lod, instance.rx, instance.ry, instance.rz, "ZYX")
                        setElementDimension(lod, dimension)
                        createdObjects[#createdObjects + 1] = lod
                    end
                end
            end
        end
    end
end

local function modelNames()
    local names = {}
    for _, model in ipairs(SHRINE_MODELS) do
        names[#names + 1] = qualifiedName(model.name)
        if model.lodCopy then
            lodCopyModels[model.name] = true
        end
    end
    return names
end

local function broadcastModelIds()
    for _, player in ipairs(getElementsByType("player")) do
        triggerClientEvent(player, "shrine:modelIds", resourceRoot, modelIds)
    end
end

local function requestModelIds()
    local names = {}
    for _, model in ipairs(SHRINE_MODELS) do
        names[#names + 1] = qualifiedName(model.name)
    end

    local ok, ids = pcall(function()
        return exports[REGISTRY]:ensureModels(names)
    end)
    if not ok or type(ids) ~= "table" then
        return nil
    end

    local result = {}
    for _, model in ipairs(SHRINE_MODELS) do
        local id = ids[qualifiedName(model.name)]
        if not id then
            return nil
        end
        result[model.name] = id
    end
    return result
end

-- Prepara el vehiculo que spawnea race (Zr-350) con el audio y el handling.
local function upgradeVehicle(vehicle)
    if not isElement(vehicle) then
        return
    end
    if upgradedVehicles[vehicle] then
        return
    end
    if getElementModel(vehicle) ~= VEHICLE_MODEL then
        return
    end

    upgradedVehicles[vehicle] = true
    setElementData(vehicle, "neon:vehicleAudio", VEHICLE_AUDIO_MODE)
end

local function upgradePlayerVehicles()
    for _, player in ipairs(getElementsByType("player")) do
        local vehicle = getPedOccupiedVehicle(player)
        if vehicle then
            upgradeVehicle(vehicle)
        end
    end
end

local function setup()
    local ids = requestModelIds()
    if not ids then
        return
    end

    modelIds = ids
    setupDone = true
    createObjects()
    broadcastModelIds()
    upgradePlayerVehicles()
end

local function registryRunning()
    local registry = getResourceFromName(REGISTRY)
    return registry ~= nil and getResourceState(registry) == "running"
end

addEventHandler("onResourceStart", resourceRoot, function()
    modelNames()
    if registryRunning() then
        setup()
    end
end)

-- El cliente pide los IDs al arrancar su copia del resource (los jugadores que
-- entran con el mapa ya cargado tambien pasan por aca).
addEvent("shrine:requestModels", true)
addEventHandler("shrine:requestModels", root, function()
    if setupDone then
        triggerClientEvent(client, "shrine:modelIds", resourceRoot, modelIds)
    end
end)

addEventHandler("onResourceStart", root, function(startedResource)
    local name = getResourceName(startedResource)
    if name == REGISTRY then
        setup()
    elseif name == "editor" and setupDone then
        -- Si el editor arranca con el mapa ya cargado, la geometria tiene que
        -- aparecer tambien en su dimension de trabajo.
        createObjects()
    end
end)

addEventHandler("onResourceStop", root, function(stoppedResource)
    local name = getResourceName(stoppedResource)
    if name == REGISTRY then
        -- Los IDs mueren con el registry: los objetos quedarian con el modelo
        -- padre (una caja). Se destruyen y se espera a que vuelva.
        destroyObjects()
        modelIds = {}
        upgradedVehicles = {}
        setupDone = false
    elseif name == "editor" and setupDone then
        createObjects()
    end
end)

-- El spawnpoint del mapa usa el Zr-350 (477); race mete al jugador con
-- warpPedIntoVehicle, asi que el timer cubre el spawn automatico.
addEventHandler("onPlayerVehicleEnter", root, function(vehicle)
    upgradeVehicle(vehicle)
end)

setTimer(upgradePlayerVehicles, 1000, 0)

addEventHandler("onElementDestroy", root, function()
    if getElementType(source) == "vehicle" then
        upgradedVehicles[source] = nil
    end
end)