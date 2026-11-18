-- Dos metricas distintas, con prefijo propio para no confundirlas:
--   [join-bench:join] una por conexion: cuanto tardo el cliente en entrar.
--   [join-bench:map]  una por jugador y mapa: si lo tuvo que descargar o ya
--                     lo tenia en cache, y a que velocidad le llego.

addEvent("joinBench:report", true)
addEventHandler("joinBench:report", root, function(files, bytes, elapsed, wait, downloadMs, top)
    outputServerLog(
        ("[join-bench:join] player=%s files=%d mb=%.1f wait=%.1fs net=%.1fs total=%.1fs top: %s")
            :format(getPlayerName(client), files, bytes / (1024 * 1024),
                wait / 1000, downloadMs / 1000, elapsed / 1000, tostring(top)))
end)

addEvent("joinBench:map", true)
addEventHandler("joinBench:map", root, function(name, elapsed, downloadMs, bytes, files)
    local resource = getResourceFromName(name)
    if not resource or getResourceInfo(resource, "type") ~= "map" then
        return
    end

    if not files or files == 0 then
        outputServerLog(("[join-bench:map] map=%s player=%s cached")
            :format(name, getPlayerName(client)))
        return
    end

    local seconds = downloadMs / 1000
    local megabytes = bytes / (1024 * 1024)
    local speed = seconds > 0 and megabytes / seconds or 0
    outputServerLog(
        ("[join-bench:map] map=%s player=%s downloaded files=%d mb=%.1f net=%.1fs speed=%.1fmb/s total=%.1fs")
            :format(name, getPlayerName(client), files, megabytes, seconds, speed, elapsed / 1000))
end)