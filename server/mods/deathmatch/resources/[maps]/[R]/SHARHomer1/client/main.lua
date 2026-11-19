-- Generado por el Conversor de Mapas para GTASR. No editar a mano.
-- Carga los DFF/TXD/COL del mapa sobre los IDs logicos de custom_models.

local EVENT_MODEL_IDS = "shar1_modelIds"
local EVENT_REQUEST_MODELS = "shar1_requestModels"

local loadedTxds = {}
local appliedSignature = nil

local function applyModel(model, id)
    if model.col and fileExists(model.col) then
        local col = engineLoadCOL(model.col)
        if col then
            engineReplaceCOL(col, id)
        end
    end

    local txd = loadedTxds[model.txd]
    if txd == nil then
        txd = false
        if fileExists(model.txd) then
            txd = engineLoadTXD(model.txd, true) or false
        end
        loadedTxds[model.txd] = txd
    end
    if txd then
        engineImportTXD(txd, id)
    end

    if fileExists(model.dff) then
        local dff = engineLoadDFF(model.dff)
        if dff then
            engineReplaceModel(dff, id)
        end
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

-- Firma de los IDs para detectar cuando el registry se reinicio y cambio los
-- IDs: en ese caso hay que volver a cargar los modelos sobre los IDs nuevos.
local function signatureOf(ids)
    local parts = {}
    for _, model in ipairs(MAP_MODELS) do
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

    for _, model in ipairs(MAP_MODELS) do
        local id = ids[model.name]
        if id then
            applyModel(model, id)
        end
    end
end

addEvent(EVENT_MODEL_IDS, true)
addEventHandler(EVENT_MODEL_IDS, resourceRoot, applyModels)

addEventHandler("onClientResourceStart", resourceRoot, function()
    triggerServerEvent(EVENT_REQUEST_MODELS, resourceRoot)
end)
