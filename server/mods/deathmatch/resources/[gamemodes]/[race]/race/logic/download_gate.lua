-- Puerta de descarga del mapa.
--
-- Logica pura: sin APIs de MTA. Todo entra por parametro para poder testearlo
-- con fengari (ver tests/). El server la usa para decidir cuando largar el
-- countdown y que hacer con un jugador que todavia no tiene el mapa.

DownloadGate = {}

local BASE_MS = 10000              -- arranque de resource + carga de modelos
local BYTES_PER_MS = 1500          -- 1.5 MB/s, CDN conservadora
local MIN_SECONDS = 15
local MAX_SECONDS = 180
local CEILING_MS = 30000           -- techo extra sobre el estimate del mapa

-- Estados de race en los que un jugador cargado entra al grid. Incluye
-- LoadingMap/NoMap: el spawn todavia no existe, lo levanta el spawn timer
-- apenas carga el mapa (nunca queda un jugador cargado sin spawnear).
local GRID_STATES = {
    NoMap = true,
    LoadingMap = true,
    PreGridCountdown = true,
    GridCountdown = true,
}

-- Estados en los que un jugador cargado entra a la ronda en curso.
local LATE_STATES = {
    Running = true,
    MidMapVote = true,
    SomeoneWon = true,
}

--- Segundos estimados de descarga para un mapa de `bytes` client-side.
function DownloadGate.estimate(bytes)
    bytes = tonumber(bytes) or 0
    local seconds = (BASE_MS + bytes / BYTES_PER_MS) / 1000
    if seconds < MIN_SECONDS then
        return MIN_SECONDS
    end
    if seconds > MAX_SECONDS then
        return MAX_SECONDS
    end
    return math.floor(seconds)
end

--- Timestamp (ms) para el que el jugador deberia estar listo.
function DownloadGate.deadline(joinedAt, mapStart, estimateSeconds)
    local start = math.max(tonumber(joinedAt) or 0, tonumber(mapStart) or 0)
    return start + (tonumber(estimateSeconds) or MIN_SECONDS) * 1000
end

--- Techo global: nadie estira el lobby mas alla de esto.
function DownloadGate.ceiling(mapStart, estimateSeconds)
    return (tonumber(mapStart) or 0) + (tonumber(estimateSeconds) or MIN_SECONDS) * 1000 + CEILING_MS
end

--- Estado de la puerta.
-- players: { { name = string, joinedAt = ms, loadedAt = ms|nil } }
-- Devuelve allReady, allPastDeadline, pendingNames.
function DownloadGate.pending(now, players, mapStart, estimateSeconds, ceiling)
    local allReady = true
    local allPastDeadline = true
    local pendingNames = {}

    ceiling = ceiling or DownloadGate.ceiling(mapStart, estimateSeconds)

    for _, player in ipairs(players or {}) do
        if not player.loadedAt then
            allReady = false

            local readyBy = DownloadGate.deadline(player.joinedAt, mapStart, estimateSeconds)

            -- Entro despues del techo: no estira el lobby, se lo trata como
            -- jugador tardio (negro y join cuando termine).
            if (player.joinedAt or 0) > ceiling then
                -- nada que esperar
            else
                if readyBy > ceiling then
                    readyBy = ceiling
                end
                if now < readyBy then
                    allPastDeadline = false
                    pendingNames[#pendingNames + 1] = player.name
                end
            end
        end
    end

    return allReady, allPastDeadline, pendingNames
end

--- Que hacer con un jugador segun el estado de race y si ya descargo.
-- Devuelve "wait" | "grid" | "late-join" | "ignore".
function DownloadGate.actionFor(raceState, playerState)
    if playerState == "downloading" then
        return "wait"
    end
    if GRID_STATES[raceState] then
        return "grid"
    end
    if LATE_STATES[raceState] then
        return "late-join"
    end
    return "ignore"
end