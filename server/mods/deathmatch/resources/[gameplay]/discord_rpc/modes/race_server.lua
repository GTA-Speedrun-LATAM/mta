-- Datos del modo carrera.
Modes = Modes or {}
local Race = {}
Modes.race = Race

local mapKey = 1
local newRecord

addEvent("onMapStarting")
addEvent("onPlayerFinish")
addEvent("onPlayerToptimeImprovement")

local function currentMap()
    local race = runningResource("race")
    local info = race and getElementData(getResourceRootElement(race), "info")
    return info and info.mapInfo
end

function Race.fill(data)
    data.mapKey = mapKey
    data.players = #getElementsByType("player")
    data.maxPlayers = getMaxPlayers()
    data.recordName = false
    local map = currentMap()
    if map then
        data.mapName = map.name
        data.checkpoints = map.checkpointTotal
        local resource = getResourceFromName(map.resname)
        data.racetype = resource and getResourceInfo(resource, "racetype") or false
    end
    if newRecord then
        data.recordName, data.recordTime = newRecord.name, newRecord.time
    elseif runningResource("race_toptimes") then
        local name, time = exports.race_toptimes:getMapRecord()
        data.recordName, data.recordTime = name or nil, time
    end
end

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
    if isReady(source) then
        triggerClientEvent(source, "discordRpc:finished", resourceRoot, rank, time)
    end
end)
