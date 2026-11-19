-- Generado por el Conversor de Mapas para GTASR. No editar a mano.
-- Crea la geometria custom del mapa con los IDs logicos de custom_models.

-- El editor copia este resource a editor_test/editor_dump al testear. La copia
-- comparte los IDs logicos y, al detenerse, se lleva los reemplazos de modelos
-- del resource original. El resource original ya esta corriendo durante el Test,
-- asi que la copia no tiene que inicializarse.
local SCRATCH_RESOURCES = { editor_test = true, editor_dump = true }
if SCRATCH_RESOURCES[getResourceName(getThisResource())] then
    return
end

local REGISTRY = "custom_models"
local MODEL_PREFIX = "shar1_"
local EVENT_MODEL_IDS = "shar1_modelIds"
local EVENT_REQUEST_MODELS = "shar1_requestModels"
local EDITOR_DIMENSION_FALLBACK = 200

local modelIds = {}
local createdObjects = {}
local lodCopyModels = {}
local setupDone = false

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

    for _, instance in ipairs(MAP_OBJECTS) do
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

                -- Las mallas grandes se crean dos veces: la copia normal (con
                -- colision) y una low-LOD sin colision para que el mapa se vea
                -- desde lejos (el streamer de low-LOD corta a 1700 unidades).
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

local function collectModelNames()
    lodCopyModels = {}
    for _, model in ipairs(MAP_MODELS) do
        if model.lodCopy then
            lodCopyModels[model.name] = true
        end
    end
end

local function broadcastModelIds()
    for _, player in ipairs(getElementsByType("player")) do
        triggerClientEvent(player, EVENT_MODEL_IDS, resourceRoot, modelIds)
    end
end

local function requestModelIds()
    local names = {}
    for _, model in ipairs(MAP_MODELS) do
        names[#names + 1] = qualifiedName(model.name)
    end

    local ok, ids = pcall(function()
        return exports[REGISTRY]:ensureModels(names)
    end)
    if not ok or type(ids) ~= "table" then
        outputServerLog("[mapa] custom_models no respondio: la geometria custom no se puede crear")
        return nil
    end

    local result = {}
    for _, model in ipairs(MAP_MODELS) do
        local id = ids[qualifiedName(model.name)]
        if id then
            result[model.name] = id
        else
            outputServerLog("[mapa] custom_models no pudo reservar el modelo " .. model.name)
        end
    end
    return result
end

local function setup()
    collectModelNames()
    local ids = requestModelIds()
    if not ids then
        return
    end

    modelIds = ids
    setupDone = true
    createObjects()
    broadcastModelIds()
end

local function registryRunning()
    local registry = getResourceFromName(REGISTRY)
    return registry ~= nil and getResourceState(registry) == "running"
end

addEventHandler("onResourceStart", resourceRoot, function()
    if registryRunning() then
        setup()
    else
        outputServerLog("[mapa] falta el resource custom_models: los modelos custom no se van a crear")
    end
end)

-- El cliente pide los IDs al arrancar su copia del resource (los jugadores que
-- entran con el mapa ya cargado tambien pasan por aca).
addEvent(EVENT_REQUEST_MODELS, true)
addEventHandler(EVENT_REQUEST_MODELS, root, function()
    if setupDone then
        triggerClientEvent(client, EVENT_MODEL_IDS, resourceRoot, modelIds)
    end
end)

addEventHandler("onResourceStart", root, function(startedResource)
    local name = getResourceName(startedResource)
    if name == REGISTRY then
        setup()
    elseif name == "editor" and setupDone then
        createObjects()
    end
end)

addEventHandler("onResourceStop", root, function(stoppedResource)
    local name = getResourceName(stoppedResource)
    if name == REGISTRY then
        -- Los IDs mueren con el registry: los objetos quedarian con el modelo
        -- padre. Se destruyen y se espera a que vuelva.
        destroyObjects()
        modelIds = {}
        lodCopyModels = {}
        setupDone = false
    elseif name == "editor" and setupDone then
        createObjects()
    end
end)
