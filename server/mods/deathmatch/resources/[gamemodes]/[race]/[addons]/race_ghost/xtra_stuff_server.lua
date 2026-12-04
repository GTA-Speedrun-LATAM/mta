---------------------------------------------------------------------------
--
-- Commands and binds
--
--
--
---------------------------------------------------------------------------
addCommandHandler("deleteghost", function(player)
	if isPlayerInACLGroup(player, g_GameOptions.admingroup) then
		if playback then
			local mapName = getResourceName(playback.map)
			if playback:deleteGhost() then
				outputChatBox("Ghost racer for map '" .. tostring(mapName) .. "' deleted by " .. getPlayerName(player))
				outputServerLog("GhostRacer: " .. tostring(getPlayerName(player)) .. " deleted ghost" .. " from map '" .. tostring(mapName) .. "'")
			end
		end
	end
end)

function isPlayerInACLGroup(player, groupName)
	local account = getPlayerAccount(player)
	if not account then return false end
	local accountName = getAccountName(account)
	for _, name in ipairs(split(groupName, string.byte(','))) do
		local group = aclGetGroup(name)
		if group then
			for i, obj in ipairs(aclGroupListObjects(group)) do
				if obj == 'user.' .. accountName or obj == 'user.*' then return true end
			end
		end
	end
	return false
end
---------------------------------------------------------------------------
--
-- Settings
--
--
--
---------------------------------------------------------------------------
addEventHandler('onResourceStart', resourceRoot, function()
	cacheGameOptions()
	triggerClientEvent(root, "race_ghost.updateOptions", resourceRoot, g_GameOptions)
end)
-- Called from the admin panel when a setting is changed there
addEvent("onSettingChange")
addEventHandler('onSettingChange', resourceRoot, function(name, oldvalue, value, player)
	outputDebugString('Setting changed: ' .. tostring(name) .. '  value:' .. tostring(value) .. '  value:' .. tostring(oldvalue) .. '  by:' .. tostring(player and getPlayerName(player) or 'n/a'))
	cacheGameOptions()
	triggerClientEvent(root, "race_ghost.updateOptions", resourceRoot, g_GameOptions)
end)

function cacheGameOptions()
	g_GameOptions = {}
	g_GameOptions.verboselog = getBool('race_ghost.verboselog', false)
	g_GameOptions.alphavalue = getNumber('race_ghost.alphavalue', 120)
	g_GameOptions.admingroup = getString('race_ghost.admingroup', 'Admin')
	g_GameOptions.recordpersonalbests = getBool('race_ghost.recordpersonalbests', false)
	g_GameOptions.validatespawn = getBool('race_ghost.validatespawn', false)
	g_GameOptions.validatetime = getBool('race_ghost.validatetime', false)
	g_GameOptions.hideatstart = getBool('race_ghost.hideatstart', false)
	g_GameOptions.fillplayerslots = getNumber('race_ghost.fillplayerslots', 0)
	g_GameOptions.maxghosttime = getNumber('race_ghost.maxghosttime', 10) * 60 * 1000
	g_GameOptions.ghostserverurl = getString('race_ghost.ghostserver', "")
end

local MAX_EXTRA_GHOSTS = 10
local function saveGhostSettings(account, showTop, showPB, extraGhosts)
	setAccountData(account, "race_ghost.showTop", tostring(showTop))
	setAccountData(account, "race_ghost.showPB", tostring(showPB))
	setAccountData(account, "race_ghost.extraGhosts", tostring(extraGhosts))
end

local function sendGhostSettings(player, showTop, showPB, extraGhosts)
	triggerClientEvent(player, "updateRaceGhostsAmount", player, showTop, showPB, extraGhosts)
end

-- Un solo numero conserva la numeracion de Speedrun LATAM:
-- 0 nada, 1 top, 2 PB, 3 top + PB, 4..13 top + PB + (n - 3) extras.
local function ghostSettingsFromAmount(amount)
	amount = math.max(0, math.min(MAX_EXTRA_GHOSTS + 3, amount))
	return amount == 1 or amount >= 3, amount == 2 or amount >= 3, amount >= 4 and amount - 3 or 0
end

local function parseGhostSettings(arguments)
	if #arguments == 0 then return nil end
	if #arguments == 1 and arguments[1]:match("^%d+$") then return ghostSettingsFromAmount(tonumber(arguments[1])) end
	local showTop = false
	local showPB = false
	local extraGhosts = 0
	local hasExtraCount = false
	for _, argument in ipairs(arguments) do
		argument = string.lower(argument)
		if argument == "none" then
			if #arguments ~= 1 then return nil end
			return false, false, 0
		elseif argument == "top" then
			showTop = true
		elseif argument == "pb" then
			showPB = true
		elseif argument:match("^%d+$") then
			if hasExtraCount then return nil end
			extraGhosts = tonumber(argument)
			if extraGhosts > MAX_EXTRA_GHOSTS then return nil end
			hasExtraCount = true
		else
			return nil
		end
	end
	return showTop, showPB, extraGhosts
end

local function setGhostsAmount(source, command, ...)
	if command ~= "ghosts" then return end
	local account = getPlayerAccount(source)
	if isGuestAccount(account) then return end
	local showTop, showPB, extraGhosts = parseGhostSettings({...})
	if showTop == nil then return outputChatBox("Usage: /ghosts <0-13> | /ghosts [top] [pb] [extra count] | /ghosts none", source) end
	saveGhostSettings(account, showTop, showPB, extraGhosts)
	sendGhostSettings(source, showTop, showPB, extraGhosts)
end

addCommandHandler("ghosts", setGhostsAmount)
addEventHandler("onPlayerLogin", root, function()
	local account = getPlayerAccount(source)
	local showTop = getAccountData(account, "race_ghost.showTop")
	local showPB = getAccountData(account, "race_ghost.showPB")
	local extraGhosts = getAccountData(account, "race_ghost.extraGhosts")
	if showTop == false or showTop == nil or showPB == false or showPB == nil or extraGhosts == false or extraGhosts == nil then
		local oldAmount = tonumber(getAccountData(account, "race_ghost.amount")) or 13
		oldAmount = math.max(0, math.min(13, oldAmount))
		showTop = oldAmount == 1 or oldAmount >= 3
		showPB = oldAmount == 2 or oldAmount >= 3
		extraGhosts = oldAmount >= 4 and oldAmount - 3 or 0
		saveGhostSettings(account, showTop, showPB, extraGhosts)
	else
		showTop = showTop == "true"
		showPB = showPB == "true"
		extraGhosts = tonumber(extraGhosts) or 0
	end

	sendGhostSettings(source, showTop, showPB, extraGhosts)
end)
---------------------------------------------------------------------------
--
-- gets
--
---------------------------------------------------------------------------

-- get string or default
function getString(var, default)
	local result = get(var)
	if not result then return default end
	return tostring(result)
end
-- get number or default
function getNumber(var, default)
	local result = get(var)
	if not result then return default end
	return tonumber(result)
end
-- get true or false or default
function getBool(var, default)
	local result = get(var)
	if not result then return default end
	return result == 'true'
end
---------------------------------------------------------------------------
--
-- Spam
--
--
--
---------------------------------------------------------------------------
function outputDebugServer(msg, mapname, player, extra)
	if g_GameOptions.verboselog == false and _DEGUG == false then return end
	local status = "race_ghost: "
	if msg then status = status .. tostring(msg) end
	if mapname then status = status .. " for " .. tostring(mapname) end
	if player then
		if type(player) ~= "string" then player = tostring(getPlayerName(player)) end
		status = status .. " by " .. tostring(player)
	end

	if extra then status = status .. " " .. extra end
	outputDebugString(status)
end

addEvent("onDebug", true)
addEventHandler("onDebug", resourceRoot, function(msg, mapname, extra) outputDebugServer("[CLIENT " .. tostring(getPlayerName(client)) .. "] " .. tostring(msg), mapname, nil, extra) end, false)
