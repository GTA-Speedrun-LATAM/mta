-- Tarjeta en modo carrera.
Cards = Cards or {}

function Cards.race(data, finished)
    local status = { waiting = true }
    if data.mapName then
        local checkpoint = tonumber(getElementData(localPlayer, "race.checkpoint")) or 1
        status = {
            finishedRank = finished and finished.rank,
            finishedTime = finished and finished.time,
            spectating = getElementData(localPlayer, "race.spectating"),
            cp = math.max(0, checkpoint - 1),
            total = data.checkpoints or 0,
        }
    end
    return {
        details = data.mapName and Rpc.detailsText(data.racetype, data.mapName) or "Speedrun LATAM",
        state = Rpc.stateText(status),
        hover = Rpc.recordText(data.recordName, data.recordTime),
        party = { data.players, data.maxPlayers },
    }
end
