addEvent("joinBench:report", true)
addEventHandler("joinBench:report", root, function(files, bytes, elapsed, top)
    outputServerLog(("[join-bench] %s files=%d bytes=%d ms=%d top: %s")
        :format(getPlayerName(client), files, bytes, elapsed, tostring(top)))
end)

-- Benchmark por mapa: cada cliente reporta cuanto tardo en tener el mapa
-- listo. Se loguea una linea por cliente, sin ventanas ni agregacion: el
-- reparto se ve leyendo el log.
addEvent("joinBench:map", true)
addEventHandler("joinBench:map", root, function(name, elapsed, downloadMs, bytes, files)
    local resource = getResourceFromName(name)
    if not resource or getResourceInfo(resource, "type") ~= "map" then
        return
    end
    local kBps = downloadMs > 0 and math.floor((bytes / 1024) / (downloadMs / 1000)) or 0
    outputServerLog(
        ("[join-bench] map=%s client=%s ms=%d net=%dms kBps=%d MB=%.1f files=%d")
            :format(name, getPlayerName(client), elapsed, downloadMs, kBps,
                bytes / (1024 * 1024), files))
end)