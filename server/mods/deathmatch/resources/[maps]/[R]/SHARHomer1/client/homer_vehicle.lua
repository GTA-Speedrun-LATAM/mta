local SCRATCH_RESOURCES = { editor_test = true, editor_dump = true }
if SCRATCH_RESOURCES[getResourceName(getThisResource())] then
    return
end

local VEHICLE_MODEL = 567         -- savanna
local VEHICLE_DFF = "vehicle/savanna.dff"
local VEHICLE_TXD = "vehicle/savanna.txd"

local function warn(message)
    outputConsole("SHAR1: " .. message)
    if isElement(localPlayer) then
        outputChatBox("SHAR1: " .. message, localPlayer, 255, 150, 90)
    end
end

addEventHandler("onClientResourceStart", resourceRoot, function()
    if not fileExists(VEHICLE_DFF) or not fileExists(VEHICLE_TXD) then
        warn("no encuentro " .. VEHICLE_DFF .. " o " .. VEHICLE_TXD .. "; sale el auto original.")
        return
    end

    local txd = engineLoadTXD(VEHICLE_TXD, true)
    if txd then
        engineImportTXD(txd, VEHICLE_MODEL)
    else
        warn("no se pudo cargar " .. VEHICLE_TXD .. ".")
    end

    local dff = engineLoadDFF(VEHICLE_DFF)
    if dff then
        engineReplaceModel(dff, VEHICLE_MODEL)
    else
        warn("no se pudo cargar " .. VEHICLE_DFF .. ".")
    end
end)
