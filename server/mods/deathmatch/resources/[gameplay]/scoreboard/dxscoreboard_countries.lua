function toboolean( bool )
	bool = tostring( bool )
	if bool == "true" then
		return true
	elseif bool == "false" then
		return false
	else
		return nil
	end
end

showCountries = toboolean( get( "showCountries" ) ) or false

if showCountries then
	local countryData = "Country"
	local defaultCountryIndicator = "N/A"

	-- Banderas: ip2c publica una sprite sheet. La columna Country del scoreboard
	-- recibe { sheetPath, code, u, v, usize, vsize } y el renderer recorta.
	local flagSheet

	local function ensureFlagSheet()
		if flagSheet then return end
		local res = getResourceFromName( "ip2c" )
		if not res or getResourceState( res ) ~= "running" then return end
		local ok, sheet = pcall( function()
			return exports.ip2c:getFlagSheet()
		end )
		if not ok or type( sheet ) ~= "table" or type( sheet.index ) ~= "table" then return end
		flagSheet = sheet
	end

	local function flagData( code )
		ensureFlagSheet()
		code = tostring( code or "" )
		local index = flagSheet and flagSheet.index[ code:lower() ]
		if not index then return nil end
		local cell = index - 1
		local col = cell % flagSheet.cols
		local row = math.floor( cell / flagSheet.cols )
		return { flagSheet.path, code, col * flagSheet.cellW, row * flagSheet.cellH, flagSheet.cellW, flagSheet.cellH }
	end

	local function ip2cRunning()
		local res = getResourceFromName( "ip2c" )
		return res and getResourceState( res ) == "running"
	end

	local function applyCountry( player )
		if not isElement( player ) then return end
		local code = ip2cRunning() and exports.ip2c:getPlayerCountry( player ) or defaultCountryIndicator
		setElementData( player, countryData, flagData( code ) or { "", code } )
	end

	for i, player in ipairs( getElementsByType( "player" ) ) do
		applyCountry( player )
	end

	function setScoreboardData()
		applyCountry( source )
	end

	function setPlayersScoreboardData()
		for i, player in ipairs( getElementsByType( "player" ) ) do
			applyCountry( player )
		end
	end

	addEventHandler( "onPlayerJoin", root, setScoreboardData )
	addEventHandler("onResourceStart", root, function(resource) if getResourceName(resource)=="ip2c" then setPlayersScoreboardData() end end)
	addEventHandler("onResourceStop", root, function(resource) if getResourceName(resource)=="ip2c" then setPlayersScoreboardData() end end)
end

-- Privacy-aware players, or those that feel targetted/harrassed, can pretend to be from any country they choose
addCommandHandler("setcountry",
	function(thePlayer, command, country_code)
		if not country_code then
			outputChatBox("* Usage: /setcountry countrycode", thePlayer, 255, 100, 100)
			outputChatBox("* Example: /setcountry PL (to show as Poland in TAB player list)", thePlayer, 255, 100, 100)
			return false
		end
		country_code = string.lower(country_code)

		local res = getResourceFromName( "ip2c" )
		local ip2c = res and getResourceState( res ) == "running"
		local sheet
		if ip2c then
			local ok, data = pcall( function() return exports.ip2c:getFlagSheet() end )
			if ok and type( data ) == "table" then sheet = data end
		end
		if not sheet or not sheet.index[ country_code ] then
			outputChatBox("* Sorry, '"..country_code.."' is not an existing country code.", thePlayer, 255, 100, 100)
			return false
		end
		if not ip2c then
			-- Warn the user that the country flags are not being fetched
			outputChatBox("* IP2C resource is not running, player country flags are not being fetched!", thePlayer, 255, 255, 100)
		end

		local index = sheet.index[ country_code ]
		local cell = index - 1
		local col = cell % sheet.cols
		local row = math.floor( cell / sheet.cols )
		country_code = string.upper(country_code)
		setElementData(thePlayer, "Country", { sheet.path, country_code, col * sheet.cellW, row * sheet.cellH, sheet.cellW, sheet.cellH })
		outputChatBox("* Your country has been set to "..country_code.."!", thePlayer, 100, 255, 100)
		outputChatBox("* Don't forget to also use /setping with a value realistic to the chosen country, or else you may be too obvious", thePlayer, 100, 255, 100)
		return true
	end
)