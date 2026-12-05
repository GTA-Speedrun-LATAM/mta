-- Textos de la tarjeta de Discord. Lua puro, sin funciones de MTA.
Rpc = {}

local SEND_INTERVAL = 5000

local function text(value)
    if type(value) == "string" then
        return (value:gsub("^%s+", ""):gsub("%s+$", ""))
    end
    return ""
end

-- Limite en bytes (asi mide MTA), sin partir caracteres UTF-8.
function Rpc.truncate(value, limit)
    local chars, size = {}, 0
    for char in tostring(value):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        size = size + #char
        if size > limit then break end
        chars[#chars + 1] = char
    end
    return table.concat(chars)
end

function Rpc.stripColors(value)
    return (tostring(value):gsub("#%x%x%x%x%x%x", ""))
end

function Rpc.formatTime(ms)
    ms = math.floor(tonumber(ms) or 0)
    return ("%02d:%02d.%03d"):format(math.floor(ms / 60000), math.floor(ms / 1000) % 60, ms % 1000)
end

function Rpc.detailsText(racetype, name)
    if text(racetype) == "" then return tostring(name) end
    return "[" .. text(racetype) .. "] " .. tostring(name)
end

function Rpc.stateText(t)
    if t.waiting then return "Esperando" end
    if t.finishedRank then
        return "Terminó #" .. t.finishedRank .. " · " .. Rpc.formatTime(t.finishedTime)
    end
    if t.spectating then return "Espectando" end
    if (t.total or 0) > 0 then return "Corriendo · CP " .. (t.cp or 0) .. "/" .. t.total end
    return "Corriendo"
end

-- name nil: el mapa no tiene tiempos; name false: no se pudo consultar.
function Rpc.recordText(name, time)
    if name == false then return "Speedrun LATAM" end
    if name == nil then return "Sin récord todavía, estrénalo" end
    return "Récord: " .. Rpc.formatTime(time) .. " de " .. Rpc.stripColors(name)
end

function Rpc.joinUrl(host, port)
    host = text(host):gsub("^%a+://", ""):gsub("/+$", "")
    if not host:match("^[%w%.%-]+$") and not host:match("^[%w%.%-]+:%d+$") then return nil end
    if not host:find(":", 1, true) then host = host .. ":" .. tostring(port) end
    return "mtasa://" .. host
end

function Rpc.webUrl(url)
    url = text(url):gsub("^%a+://", "")
    if url == "" or url:find("%s") then return nil end
    return "https://" .. url
end

function Rpc.delayUntilSend(lastSent, now)
    if not lastSent then return 0 end
    return math.max(0, lastSent + SEND_INTERVAL - now)
end
