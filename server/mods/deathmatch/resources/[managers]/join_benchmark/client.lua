-- Cronometra la descarga de archivos de resources durante el join y de cada
-- mapa cuando arranca.
--
-- El resource se descarga primero (download_priority_group alto), asi que su
-- script arranca antes que el resto y puede medir cuanto tarda el cliente en
-- bajar todo: archivos, bytes, tiempo total y los resources mas pesados.

local startTick = getTickCount()
local totalFiles, totalBytes = 0, 0
local perResource = {}
local mapTrack = {}
local firstDownload, lastDownload
local reported = false

local function report()
    if reported or totalFiles == 0 then
        return
    end
    reported = true

    local rows = {}
    for name, entry in pairs(perResource) do
        rows[#rows + 1] = { name, entry.files, entry.bytes }
    end
    table.sort(rows, function(a, b) return a[2] > b[2] end)

    local top = {}
    for index = 1, math.min(#rows, 8) do
        top[#top + 1] = ("%s=%d/%dKB"):format(rows[index][1], rows[index][2], math.floor(rows[index][3] / 1024))
    end

    -- wait: desde que arranca el script hasta la primera descarga (espera en
    -- cola de carrera, gate, etc). net: de la primera a la ultima descarga.
    local from = firstDownload or startTick
    local until_ = lastDownload or from
    triggerServerEvent("joinBench:report", resourceRoot, totalFiles, totalBytes,
        getTickCount() - startTick, from - startTick, until_ - from,
        table.concat(top, " "))
end

addEventHandler("onClientResourceFileDownload", root, function(resource, fileName, fileSize, state)
    if state ~= "finished" then
        return
    end

    totalFiles = totalFiles + 1
    totalBytes = totalBytes + (fileSize or 0)

    local now = getTickCount()
    if not firstDownload then
        firstDownload = now
    end
    lastDownload = now

    local name = resource and getResourceName(resource) or "?"
    local entry = perResource[name]
    if not entry then
        entry = { files = 0, bytes = 0 }
        perResource[name] = entry
    end
    entry.files = entry.files + 1
    entry.bytes = entry.bytes + (fileSize or 0)

    -- Benchmark por mapa: cuanto tarda este cliente en tener el mapa listo.
    -- El server filtra los que no son mapas, asi que aca se cuenta todo.
    if resource then
        local tracked = mapTrack[name]
        if not tracked then
            tracked = { first = now, bytes = 0, files = 0 }
            mapTrack[name] = tracked
        end
        tracked.last = now
        tracked.bytes = tracked.bytes + (fileSize or 0)
        tracked.files = tracked.files + 1
    end
end)

-- Un resource arranco en este cliente. Se reporta siempre: el server filtra los
-- mapas y, si files == 0, sabe que ese jugador ya lo tenia en cache.
addEventHandler("onClientResourceStart", root, function(resource)
    local name = getResourceName(resource)
    local tracked = mapTrack[name]
    mapTrack[name] = nil
    local now = getTickCount()
    if tracked then
        triggerServerEvent("joinBench:map", resourceRoot, name,
            now - tracked.first,            -- ms desde la primera descarga hasta listo
            tracked.last - tracked.first,   -- ms que duro la descarga en si
            tracked.bytes, tracked.files)
    else
        triggerServerEvent("joinBench:map", resourceRoot, name, 0, 0, 0, 0)
    end
end)

-- Fin real de la descarga del join: MTA esconde el transfer box.
addEventHandler("onClientTransferBoxVisibilityChange", root, function(visible)
    if not visible and not isTransferBoxActive() then
        report()
    end
end)

-- Red de seguridad por si el transfer box nunca se muestra u oculta.
setTimer(report, 30000, 1)