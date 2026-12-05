-- Junta los datos de la tarjeta y los manda a los clientes que los pidieron.
local ready = {}
local mapKey = 1
local newRecord

addEvent("discordRpc:request", true)
addEvent("onMapStarting")
addEvent("onPlayerFinish")
addEvent("onPlayerToptimeImprovement")

local function running(name)
    local resource = getResourceFromName(name)
    if resource and getResourceState(resource) == "running" then return resource end
    return false
end

local function currentMap()
    local race = running("race")
    local info = race and getElementData(getResourceRootElement(race), "info")
    return info and info.mapInfo
end

local function snapshot()
    local data = {
        appId = getServerConfigSetting("discord_app_id") or false,
        joinUrl = Rpc.joinUrl(getServerConfigSetting("public_host"), getServerPort()) or false,
        discordUrl = Rpc.webUrl(getRuleValue("social_url_1")) or false,
        mapKey = mapKey,
        players = #getElementsByType("player"),
        maxPlayers = getMaxPlayers(),
        recordName = false,
    }
    local map = currentMap()
    if map then
        data.mapName = map.name
        data.checkpoints = map.checkpointTotal
        local resource = getResourceFromName(map.resname)
        data.racetype = resource and getResourceInfo(resource, "racetype") or false
    end
    if newRecord then
        data.recordName, data.recordTime = newRecord.name, newRecord.time
    elseif running("race_toptimes") then
        local name, time = exports.race_toptimes:getMapRecord()
        data.recordName, data.recordTime = name or nil, time
    end
    return data
end

local function send(player, data)
    triggerClientEvent(player, "discordRpc:data", resourceRoot, data)
end

local function broadcast()
    if not next(ready) then return end
    local data = snapshot()
    for player in pairs(ready) do send(player, data) end
end

addEventHandler("discordRpc:request", resourceRoot, function()
    ready[client] = true
    send(client, snapshot())
end)

addEventHandler("onMapStarting", root, function()
    mapKey = mapKey + 1
    newRecord = nil
    -- race_toptimes cambia de mapa con este mismo evento; se lee despues.
    setTimer(broadcast, 1000, 1)
end)

addEventHandler("onPlayerToptimeImprovement", root, function(position, time)
    if position ~= 1 then return end
    newRecord = { name = getPlayerName(source), time = time }
    broadcast()
end)

addEventHandler("onPlayerFinish", root, function(rank, time)
    if ready[source] then
        triggerClientEvent(source, "discordRpc:finished", resourceRoot, rank, time)
    end
end)

addEventHandler("onPlayerJoin", root, function()
    setTimer(broadcast, 100, 1)
end)

addEventHandler("onPlayerQuit", root, function()
    ready[source] = nil
    -- El que sale todavia cuenta durante este evento.
    setTimer(broadcast, 100, 1)
end)
