-- Horario y clima con el que arranca una mision (reglas puras, sin APIs de MTA).
-- El def de la mision puede declarar:
--   time = "06:36"                    -- o { hour = 6, minute = 36 } / { 6, 36 }
--   weather = "FoggySf"               -- o el ID numerico de GTA (9)
-- server/environment.lua los aplica al empezar la ronda y los restaura al terminar.
MissionEnv = {}

-- IDs oficiales de clima de San Andreas (mismos que usa setWeather).
MissionEnv.WEATHER_NAMES = {
    extrasunnyla = 0,
    sunnyla = 1,
    extrasunnysmogla = 2,
    sunnysmogla = 3,
    cloudyla = 4,
    sunnysf = 5,
    extrasunnysf = 6,
    cloudysf = 7,
    rainysf = 8,
    foggysf = 9,
    -- Alias comodo: en SA el unico clima de niebla es FoggySf.
    foggy = 9,
    sunnyvegas = 10,
    extrasunnyvegas = 11,
    cloudyvegas = 12,
    extrasunnycountryside = 13,
    sunnycountryside = 14,
    cloudycountryside = 15,
    rainycountryside = 16,
    extrasunnydesert = 17,
    sunnydesert = 18,
    sandstormdesert = 19,
    underwater = 20,
    extracolours1 = 21,
    extracolours2 = 22,
}
MissionEnv.MIN_WEATHER = 0
MissionEnv.MAX_WEATHER = 22

local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function isInt(v, lo, hi)
    return isFinite(v) and v == math.floor(v) and v >= lo and v <= hi
end

-- Normaliza "FoggySf", "foggy_sf", "FOGGY SF" -> "foggysf".
function MissionEnv.weatherKey(value)
    if type(value) ~= "string" then return nil end
    local key = value:lower():gsub("[%s_%-]", "")
    return key ~= "" and key or nil
end

-- ID de clima (0-22) o nil, motivo.
function MissionEnv.weatherId(value)
    if isFinite(value) then
        if not isInt(value, MissionEnv.MIN_WEATHER, MissionEnv.MAX_WEATHER) then return nil, "range" end
        return value
    end
    if type(value) == "string" then
        local key = MissionEnv.weatherKey(value)
        if not key then return nil, "shape" end
        local id = MissionEnv.WEATHER_NAMES[key]
        if id ~= nil then return id end
        -- Comodidad: tambien acepta el ID como texto ("9").
        if key:match("^%d+$") then
            local numeric = tonumber(key)
            if isInt(numeric, MissionEnv.MIN_WEATHER, MissionEnv.MAX_WEATHER) then return numeric end
        end
        return nil, "name"
    end
    return nil, "shape"
end

-- Hora y minuto (0-23 / 0-59) o nil, motivo.
-- Acepta "H:MM", "HH:MM", { hour = 6, minute = 36 } y { 6, 36 }.
function MissionEnv.timeSpec(value)
    local hour, minute
    if type(value) == "string" then
        local text = value:match("^%s*(.-)%s*$")
        local h, m = text:match("^(%d%d?):(%d%d)$")
        if not h then return nil, "format" end
        hour, minute = tonumber(h), tonumber(m)
    elseif type(value) == "table" then
        hour = value.hour
        minute = value.minute
        if minute == nil then minute = value.min end
        if hour == nil then hour = value[1] end
        if minute == nil then minute = value[2] end
    else
        return nil, "shape"
    end
    if not isInt(hour, 0, 23) or not isInt(minute, 0, 59) then return nil, "range" end
    return hour, minute
end

-- Spec de entorno del def: { hour, minute, weather } con los campos presentes.
-- Sin time/weather devuelve una tabla vacia. Si algo esta mal, nil + motivo.
function MissionEnv.resolve(def)
    if type(def) ~= "table" then return nil, "def" end
    local spec = {}
    if def.time ~= nil then
        local hour, minute = MissionEnv.timeSpec(def.time)
        if hour == nil then return nil, "time" end
        spec.hour, spec.minute = hour, minute
    end
    if def.weather ~= nil then
        local id = MissionEnv.weatherId(def.weather)
        if id == nil then return nil, "weather" end
        spec.weather = id
    end
    return spec
end