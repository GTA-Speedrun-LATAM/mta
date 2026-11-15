-- Reglas puras de los vehiculos estacionados (sin APIs de MTA). Lua 5.1.
-- Las usa server/parked.lua para validar la tabla antes de crear elementos y los tests
-- de speedrun/tests para cubrir los datos.
ParkedLogic = {}

-- Botes de SA: 430 Predator, 446 Squalo, 452 Speeder, 453 Reefer, 454 Tropic,
-- 472 Coastguard, 473 Dinghy, 484 Marquis, 493 Jetmax, 595 Launch.
ParkedLogic.BOAT_MODELS = {
    [430] = true, [446] = true, [452] = true, [453] = true, [454] = true,
    [472] = true, [473] = true, [484] = true, [493] = true, [595] = true,
}

-- Tope defensivo: una copia no deberia crear mas que esto de una sola vez.
ParkedLogic.MAX_BOATS = 64

local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
ParkedLogic.isFinite = isFinite

local function isInt(v, lo, hi)
    return isFinite(v) and v == math.floor(v) and v >= lo and v <= hi
end

function ParkedLogic.isBoat(model)
    return isFinite(model) and model == math.floor(model) and ParkedLogic.BOAT_MODELS[model] == true
end

-- Los botes del IPL estan al nivel del agua (z 0.0-0.25). Un margen chico cubre
-- pequeñas diferencias entre el IPL y el agua de MTA.
local function inWater(x, y, z)
    return math.abs(x) <= 3500 and math.abs(y) <= 3500 and z >= -5 and z <= 5
end

-- Devuelve { model, x, y, z, rot, name, source } o nil, motivo.
function ParkedLogic.normalize(entry)
    if type(entry) ~= "table" then return nil, "shape" end
    local model = entry.model
    if not isInt(model, 400, 611) then return nil, "model" end
    if not ParkedLogic.isBoat(model) then return nil, "boat" end
    local x, y, z, rot = entry.x, entry.y, entry.z, entry.rot
    if not (isFinite(x) and isFinite(y) and isFinite(z)) then return nil, "shape" end
    if not inWater(x, y, z) then return nil, "world" end
    if not isFinite(rot) then return nil, "rotation" end
    -- Lua 5.1: el modulo de un negativo devuelve un valor no negativo.
    rot = rot % 360
    if rot == 360 then rot = 0 end
    return {
        model = model,
        x = x,
        y = y,
        z = z,
        rot = rot,
        name = type(entry.name) == "string" and entry.name or nil,
        source = type(entry.source) == "string" and entry.source or nil,
    }
end

-- Lista normalizada del set (ej. "sf"), o nil, motivo.
function ParkedLogic.buildSet(name)
    if type(name) ~= "string" or name == "" then return nil, "set" end
    local sets = rawget(_G, "ParkedVehicles")
    local data = sets and sets.sets and sets.sets[name]
    if type(data) ~= "table" then return nil, "set" end
    local list = data.boats
    if type(list) ~= "table" then return nil, "boats" end
    if #list > ParkedLogic.MAX_BOATS then return nil, "too_many" end
    local out, seen = {}, {}
    for i, entry in ipairs(list) do
        local normalized, why = ParkedLogic.normalize(entry)
        if not normalized then return nil, ("%s:%d"):format(why, i) end
        -- Mismo modelo en la misma posicion = entrada duplicada por error.
        local key = ("%d:%.2f:%.2f"):format(normalized.model, normalized.x, normalized.y)
        if seen[key] then return nil, ("duplicate:%d"):format(i) end
        seen[key] = true
        out[i] = normalized
    end
    return out
end