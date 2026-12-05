-- Comun a todos los modos: configuracion y envio a los clientes que pidieron datos.
local ready = {}

addEvent("discordRpc:request", true)

function runningResource(name)
    local resource = getResourceFromName(name)
    if resource and getResourceState(resource) == "running" then return resource end
    return false
end

function isReady(player)
    return ready[player] or false
end

local function snapshot()
    local mode = Modes.editor.active() and "editor" or "race"
    local data = {
        mode = mode,
        appId = getServerConfigSetting("discord_app_id") or false,
        joinUrl = Rpc.joinUrl(getServerConfigSetting("public_host"), getServerPort()) or false,
        discordUrl = Rpc.webUrl(getRuleValue("social_url_1")) or false,
    }
    Modes[mode].fill(data)
    return data
end

local function send(player, data)
    triggerClientEvent(player, "discordRpc:data", resourceRoot, data)
end

function broadcast()
    if not next(ready) then return end
    local data = snapshot()
    for player in pairs(ready) do send(player, data) end
end

addEventHandler("discordRpc:request", resourceRoot, function()
    ready[client] = true
    send(client, snapshot())
end)

addEventHandler("onPlayerJoin", root, function()
    setTimer(broadcast, 100, 1)
end)

addEventHandler("onPlayerQuit", root, function()
    ready[source] = nil
    -- El que sale todavia cuenta durante este evento.
    setTimer(broadcast, 100, 1)
end)
