-- Registro de IDs logicos para modelos custom de mapas.
--
-- Vive en un resource de arranque (ver mtaserver.conf.template) a proposito:
--
--   * Los IDs de engineRequestModel son monotonos y NO se reutilizan durante la
--     vida del proceso; el servidor ademas limita a 4096 reservas por nombre de
--     resource. Un resource de mapa se reinicia en cada ronda, asi que si pidiera
--     sus modelos en cada carga agotaria el cupo en pocas horas de juego.
--   * El mapa no puede arrancar este resource por su cuenta: startResource esta
--     protegido por ACL y no queremos darle ese permiso a cada mapa.
--
-- Los nombres que llegan tienen que ser unicos: el mapa los califica con su
-- propio prefijo (ej. "shrine_shrr01"). Un nombre ya reservado devuelve siempre
-- el mismo ID, aunque lo pida otro mapa.

local ids = {}
local unavailable = {}

local function log(message)
    outputServerLog("[custom_models] " .. tostring(message))
end

--- Reserva (si hace falta) los modelos pedidos.
-- @param names table lista de nombres unicos
-- @param modelType string "object", "vehicle" o "ped" (default "object")
-- @param parentId int modelo GTA nativo que define comportamiento/tipo (default 1337)
-- @return table { nombre = id } (las entradas fallidas quedan en nil)
function ensureModels(names, modelType, parentId)
    local result = {}
    if type(names) ~= "table" then
        return result
    end

    modelType = modelType or "object"
    parentId = parentId or 1337

    for _, name in ipairs(names) do
        if not ids[name] and not unavailable[name] then
            local id = engineRequestModel(modelType, parentId, name)
            if id then
                ids[name] = id
            else
                unavailable[name] = true
                log(("no se pudo reservar el modelo '%s' (tipo %s, parent %s)")
                    :format(tostring(name), tostring(modelType), tostring(parentId)))
            end
        end
        result[name] = ids[name]
    end

    return result
end

--- IDs reservados hasta ahora, por nombre.
function getModelIds()
    return ids
end