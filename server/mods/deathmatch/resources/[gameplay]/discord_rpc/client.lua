-- Dibuja la tarjeta de Discord. Si falta algo, no hace nada.
local data, finished, timer, lastSent, shownMap
local active = false

addEvent("discordRpc:data", true)
addEvent("discordRpc:finished", true)

local function setButtons()
    local index = 0
    local buttons = {
        { "Unirse al server", data.joinUrl },
        { "Discord de la comunidad", data.discordUrl },
    }
    for _, button in ipairs(buttons) do
        if button[2] then
            index = index + 1
            setDiscordRichPresenceButton(index, button[1], button[2])
        end
    end
end

local function status()
    if not data.mapName then return { waiting = true } end
    local checkpoint = tonumber(getElementData(localPlayer, "race.checkpoint")) or 1
    return {
        finishedRank = finished and finished.rank,
        finishedTime = finished and finished.time,
        spectating = getElementData(localPlayer, "race.spectating"),
        cp = math.max(0, checkpoint - 1),
        total = #getElementsByType("checkpoint"),
    }
end

local function draw()
    lastSent = getTickCount()
    setDiscordRichPresenceDetails(Rpc.truncate(
        data.mapName and Rpc.detailsText(data.racetype, data.mapName) or "Speedrun LATAM", 128))
    setDiscordRichPresenceState(Rpc.truncate(Rpc.stateText(status()), 128))
    setDiscordRichPresencePartySize(data.players, data.maxPlayers)
    setDiscordRichPresenceAsset("logo", Rpc.truncate(Rpc.recordText(data.recordName, data.recordTime), 128))
    if shownMap ~= data.mapKey then
        shownMap = data.mapKey
        -- MTA suma el valor a la hora actual: 1 es "empieza ahora".
        setDiscordRichPresenceStartTime(1)
    end
end

local function refresh()
    if not active or (timer and isTimer(timer)) then return end
    timer = setTimer(draw, math.max(50, Rpc.delayUntilSend(lastSent, getTickCount())), 1)
end

addEventHandler("discordRpc:data", resourceRoot, function(received)
    if not setDiscordApplicationID or not received.appId or received.appId == "" then return end
    if data and data.mapKey ~= received.mapKey then finished = nil end
    local first = not data
    data = received
    if first then
        active = setDiscordApplicationID(data.appId) and true or false
        if active then setButtons() end
    end
    refresh()
end)

addEventHandler("discordRpc:finished", resourceRoot, function(rank, time)
    finished = { rank = rank, time = time }
    refresh()
end)

addEventHandler("onClientElementDataChange", localPlayer, function(key)
    if key == "race.checkpoint" or key == "race.finished" or key == "race.spectating" then refresh() end
end)

addEventHandler("onClientResourceStart", resourceRoot, function()
    triggerServerEvent("discordRpc:request", resourceRoot)
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    if active then resetDiscordRichPresenceData() end
end)
