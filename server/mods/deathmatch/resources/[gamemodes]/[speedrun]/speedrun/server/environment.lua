-- Aplica al empezar la ronda el horario/clima que declara el def de la mision
-- (`time`/`weather`, ver logic/mission_env.lua) y restaura el estado previo al
-- terminar. setTime/setWeather son compartidos: como la ronda es una sola mision
-- para todos, el cambio es global (incluye espectadores y lobby).
local function srLog(...) Instances.log(...) end

-- Estado actual del mundo, para devolverlo al terminar la ronda.
function MissionEnv.capture()
    local hour, minute = getTime()
    local weather = getWeather()
    if type(hour) ~= "number" or type(minute) ~= "number" or type(weather) ~= "number" then
        return nil
    end
    return { hour = hour, minute = minute, weather = weather }
end

-- Devuelve el estado previo si aplico algo, o nil si el def no define entorno.
function MissionEnv.apply(def)
    local spec, why = MissionEnv.resolve(def)
    if not spec then
        srLog("env", "invalid", "mission=" .. tostring(def and def.id), "reason=" .. tostring(why))
        return nil
    end
    if spec.hour == nil and spec.weather == nil then return nil end
    local before = MissionEnv.capture()
    if spec.hour ~= nil then setTime(spec.hour, spec.minute) end
    if spec.weather ~= nil then setWeather(spec.weather) end
    local timeText = spec.hour and ("%02d:%02d"):format(spec.hour, spec.minute) or "-"
    srLog("env", "apply", "mission=" .. tostring(def and def.id), "time=" .. timeText,
          "weather=" .. tostring(spec.weather or "-"))
    return before
end

function MissionEnv.restore(before)
    if type(before) ~= "table" then return end
    if type(before.hour) ~= "number" or type(before.minute) ~= "number" or
       type(before.weather) ~= "number" then
        return
    end
    setTime(before.hour, before.minute)
    setWeather(before.weather)
    srLog("env", "restore", ("time=%02d:%02d"):format(before.hour, before.minute),
          "weather=" .. tostring(before.weather))
end