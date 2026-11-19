local SCRATCH_RESOURCES = { editor_test = true, editor_dump = true }
if SCRATCH_RESOURCES[getResourceName(getThisResource())] then
    return
end

local PED_MODEL = 7
local SKIN_DFF = "assets/homer.dff"
local SKIN_TXD = "assets/homer.txd"

local function warn(message)
    outputConsole("SHAR1: " .. message)
    if isElement(localPlayer) then
        outputChatBox("SHAR1: " .. message, localPlayer, 255, 150, 90)
    end
end

addEventHandler("onClientResourceStart", resourceRoot, function()
    if not fileExists(SKIN_DFF) or not fileExists(SKIN_TXD) then
        warn("no encuentro " .. SKIN_DFF .. " o " .. SKIN_TXD .. "; todos salen con la piel normal.")
        return
    end

    local txd = engineLoadTXD(SKIN_TXD, true)
    if txd then
        engineImportTXD(txd, PED_MODEL)
    else
        warn("no se pudo cargar " .. SKIN_TXD .. ".")
    end

    local dff = engineLoadDFF(SKIN_DFF)
    if dff then
        engineReplaceModel(dff, PED_MODEL)
    else
        warn("no se pudo cargar " .. SKIN_DFF .. " (¿es un DFF de ped?).")
    end
end)
