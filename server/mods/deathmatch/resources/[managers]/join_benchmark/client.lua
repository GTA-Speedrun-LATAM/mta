-- Cronometra la descarga de archivos de resources durante el join.
--
-- El resource se descarga primero (download_priority_group alto), asi que su
-- script arranca antes que el resto y puede medir cuanto tarda el cliente en
-- bajar todo: archivos, bytes, tiempo total y los resources mas pesados.

local startTick = getTickCount()
local totalFiles, totalBytes = 0, 0
local perResource = {}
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

    triggerServerEvent("joinBench:report", resourceRoot, totalFiles, totalBytes,
        getTickCount() - startTick, table.concat(top, " "))
end

addEventHandler("onClientResourceFileDownload", root, function(resource, fileName, fileSize, state)
    if state ~= "finished" then
        return
    end

    totalFiles = totalFiles + 1
    totalBytes = totalBytes + (fileSize or 0)

    local name = resource and getResourceName(resource) or "?"
    local entry = perResource[name]
    if not entry then
        entry = { files = 0, bytes = 0 }
        perResource[name] = entry
    end
    entry.files = entry.files + 1
    entry.bytes = entry.bytes + (fileSize or 0)
end)

-- Fin real de la descarga del join: MTA esconde el transfer box.
addEventHandler("onClientTransferBoxVisibilityChange", root, function(visible)
    if not visible and not isTransferBoxActive() then
        report()
    end
end)

-- Red de seguridad por si el transfer box nunca se muestra u oculta.
setTimer(report, 30000, 1)