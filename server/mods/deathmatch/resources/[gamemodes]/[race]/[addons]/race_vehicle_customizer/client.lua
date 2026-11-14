local win, grid, combo, categoryCombo, paint, buttons, preview, tabPanel, modelTab, globalTab, globalWheelCombo, globalFields, globalChecks
local selected, data, compatible = nil, nil, {}
local modelByIndex = {}
local partByRow = {}
local categoryByIndex = {}
local currentCategory = nil
local currentVehicleModel = nil
local pickModel
local mapBlocked = false
local globalData = {
	colors = {255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255},
	wheel = 0,
	useColors = false,
	useWheels = false
}

local wheelByIndex = {}
local wheelNames = {
	[1073] = 'Shadow',
	[1074] = 'Mega',
	[1075] = 'Rimshine',
	[1076] = 'Wires',
	[1077] = 'Classic',
	[1078] = 'Twist',
	[1079] = 'Cutter',
	[1080] = 'Switch',
	[1081] = 'Grove',
	[1082] = 'Import',
	[1083] = 'Dollar',
	[1084] = 'Trance',
	[1085] = 'Atomic',
	[1096] = 'Ahab',
	[1097] = 'Virtual',
	[1098] = 'Access'
}

local upgradeNames = {
	[1000] = 'Pro Spoiler',
	[1001] = 'Win Spoiler',
	[1002] = 'Drag Spoiler',
	[1003] = 'Alpha Spoiler',
	[1004] = 'Champ Scoop Vent',
	[1005] = 'Fury Scoop Vent',
	[1006] = 'Roof Scoop',
	[1007] = 'Right Sideskirt',
	[1011] = 'Race Scoop Hood',
	[1012] = 'Worx Scoop Hood',
	[1013] = 'Round Fog Lights',
	[1014] = 'Champ Spoiler',
	[1015] = 'Race Spoiler',
	[1016] = 'Worx Spoiler',
	[1017] = 'Left Sideskirt',
	[1018] = 'Upswept Exhaust',
	[1019] = 'Twin Exhaust',
	[1020] = 'Large Exhaust',
	[1021] = 'Medium Exhaust',
	[1022] = 'Small Exhaust',
	[1023] = 'Fury Spoiler',
	[1024] = 'Square Fog Lights',
	[1025] = 'Offroad Wheels',
	[1026] = 'Right Alien Sideskirt',
	[1027] = 'Left Alien Sideskirt',
	[1028] = 'Alien Exhaust',
	[1029] = 'X-Flow Exhaust',
	[1030] = 'Left X-Flow Sideskirt',
	[1031] = 'Right X-Flow Sideskirt',
	[1032] = 'Alien Roof Vent',
	[1033] = 'X-Flow Roof Vent',
	[1034] = 'Alien Exhaust',
	[1035] = 'X-Flow Roof Vent',
	[1036] = 'Right Alien Sideskirt',
	[1037] = 'X-Flow Exhaust',
	[1038] = 'Alien Roof Vent',
	[1039] = 'Left X-Flow Sideskirt',
	[1040] = 'Left Alien Sideskirt',
	[1041] = 'Right X-Flow Sideskirt',
	[1042] = 'Right Chrome Sideskirt',
	[1043] = 'Slamin Exhaust',
	[1044] = 'Chrome Exhaust',
	[1045] = 'X-Flow Exhaust',
	[1046] = 'Alien Exhaust',
	[1047] = 'Right Alien Sideskirt',
	[1048] = 'Right X-Flow Sideskirt',
	[1049] = 'Alien Spoiler',
	[1050] = 'X-Flow Spoiler',
	[1051] = 'Left Alien Sideskirt',
	[1052] = 'Left X-Flow Sideskirt',
	[1053] = 'X-Flow Roof',
	[1054] = 'Alien Roof',
	[1055] = 'Alien Roof',
	[1056] = 'Right Alien Sideskirt',
	[1057] = 'Right X-Flow Sideskirt',
	[1058] = 'Alien Spoiler',
	[1059] = 'X-Flow Exhaust',
	[1060] = 'X-Flow Spoiler',
	[1061] = 'X-Flow Roof',
	[1062] = 'Left Alien Sideskirt',
	[1063] = 'Left X-Flow Sideskirt',
	[1064] = 'Alien Exhaust',
	[1065] = 'Alien Exhaust',
	[1066] = 'X-Flow Exhaust',
	[1067] = 'Alien Roof',
	[1068] = 'X-Flow Roof',
	[1069] = 'Right Alien Sideskirt',
	[1070] = 'Right X-Flow Sideskirt',
	[1071] = 'Left Alien Sideskirt',
	[1072] = 'Left X-Flow Sideskirt',
	[1086] = 'Stereo',
	[1087] = 'Hydraulics',
	[1088] = 'Alien Roof',
	[1089] = 'X-Flow Exhaust',
	[1090] = 'Right Alien Sideskirt',
	[1091] = 'X-Flow Roof',
	[1092] = 'Alien Exhaust',
	[1093] = 'Right X-Flow Sideskirt',
	[1094] = 'Left Alien Sideskirt',
	[1095] = 'Left X-Flow Sideskirt',
	[1099] = 'Left Chrome Sideskirt',
	[1100] = 'Chrome Grille',
	[1101] = 'Left Chrome Flames Sideskirt',
	[1102] = 'Left Chrome Strip Sideskirt',
	[1103] = 'Convertible Roof',
	[1104] = 'Chrome Exhaust',
	[1105] = 'Slamin Exhaust',
	[1106] = 'Right Chrome Arches Sideskirt',
	[1107] = 'Left Chrome Strip Sideskirt',
	[1108] = 'Right Chrome Strip Sideskirt',
	[1109] = 'Chrome Rear Bullbars',
	[1110] = 'Slamin Rear Bullbars',
	[1111] = 'Small Front Sign',
	[1112] = 'Large Front Sign',
	[1113] = 'Chrome Exhaust',
	[1114] = 'Slamin Exhaust',
	[1115] = 'Chrome Front Bullbars',
	[1116] = 'Slamin Front Bullbars',
	[1117] = 'Chrome Front Bumper',
	[1118] = 'Right Chrome Trim Sideskirt',
	[1119] = 'Right Wheelcovers Sideskirt',
	[1120] = 'Left Chrome Trim Sideskirt',
	[1121] = 'Left Wheelcovers Sideskirt',
	[1122] = 'Right Chrome Flames Sideskirt',
	[1123] = 'Chrome Bars',
	[1124] = 'Left Chrome Arches Sideskirt',
	[1125] = 'Chrome Lights',
	[1126] = 'Chrome Exhaust',
	[1127] = 'Slamin Exhaust',
	[1128] = 'Vinyl Hardtop',
	[1129] = 'Chrome Exhaust',
	[1130] = 'Hardtop Roof',
	[1131] = 'Softtop Roof',
	[1132] = 'Slamin Exhaust',
	[1133] = 'Right Chrome Strip Sideskirt',
	[1134] = 'Right Chrome Strip Sideskirt',
	[1135] = 'Slamin Exhaust',
	[1136] = 'Chrome Exhaust',
	[1137] = 'Left Chrome Strip Sideskirt',
	[1138] = 'Alien Spoiler',
	[1139] = 'X-Flow Spoiler',
	[1140] = 'X-Flow Rear Bumper',
	[1141] = 'Alien Rear Bumper',
	[1142] = 'Left Oval Hood Vent',
	[1143] = 'Right Oval Hood Vent',
	[1144] = 'Left Square Hood Vent',
	[1145] = 'Right Square Hood Vent',
	[1146] = 'X-Flow Spoiler',
	[1147] = 'Alien Spoiler',
	[1148] = 'X-Flow Rear Bumper',
	[1149] = 'Alien Rear Bumper',
	[1150] = 'Alien Rear Bumper',
	[1151] = 'X-Flow Rear Bumper',
	[1152] = 'X-Flow Front Bumper',
	[1153] = 'Alien Front Bumper',
	[1154] = 'Alien Rear Bumper',
	[1155] = 'Alien Front Bumper',
	[1156] = 'X-Flow Rear Bumper',
	[1157] = 'X-Flow Front Bumper',
	[1158] = 'X-Flow Spoiler',
	[1159] = 'Alien Rear Bumper',
	[1160] = 'Alien Front Bumper',
	[1161] = 'X-Flow Rear Bumper',
	[1162] = 'Alien Spoiler',
	[1163] = 'X-Flow Spoiler',
	[1164] = 'Alien Spoiler',
	[1165] = 'X-Flow Front Bumper',
	[1166] = 'Alien Front Bumper',
	[1167] = 'X-Flow Rear Bumper',
	[1168] = 'Alien Rear Bumper',
	[1169] = 'Alien Front Bumper',
	[1170] = 'X-Flow Front Bumper',
	[1171] = 'Alien Front Bumper',
	[1172] = 'X-Flow Front Bumper',
	[1173] = 'X-Flow Front Bumper',
	[1174] = 'Chrome Front Bumper',
	[1175] = 'Slamin Front Bumper',
	[1176] = 'Chrome Rear Bumper',
	[1177] = 'Slamin Rear Bumper',
	[1178] = 'Slamin Rear Bumper',
	[1179] = 'Chrome Front Bumper',
	[1180] = 'Chrome Rear Bumper',
	[1181] = 'Slamin Front Bumper',
	[1182] = 'Chrome Front Bumper',
	[1183] = 'Slamin Rear Bumper',
	[1184] = 'Chrome Rear Bumper',
	[1185] = 'Slamin Front Bumper',
	[1186] = 'Slamin Rear Bumper',
	[1187] = 'Chrome Rear Bumper',
	[1188] = 'Slamin Front Bumper',
	[1189] = 'Chrome Front Bumper',
	[1190] = 'Slamin Front Bumper',
	[1191] = 'Chrome Front Bumper',
	[1192] = 'Chrome Rear Bumper',
	[1193] = 'Slamin Rear Bumper',
}

local slots
local function upgradeLabel(id, slot)
	local known = wheelNames[id] or upgradeNames[id]
	if known then return known end
	return (slots[slot] or 'Tuning') .. ' variant' -- Last-resort label: never expose a raw numeric part ID in the menu.
end

local function syncCursor()
	if isElement(win) and guiGetVisible(win) and not mapBlocked then
		if not isCursorShowing() then showCursor(true) end
		guiBringToFront(win)
	end
end

addEventHandler('onClientRender', root, function()
	if isElement(win) and guiGetVisible(win) and not mapBlocked and not isCursorShowing() then -- Other resources may hide the cursor on the same F2 keypress. -- Restore it on the following frame while our menu is open.
		showCursor(true)
	end
end)

addEvent('vc:mapBlocked', true)
addEventHandler('vc:mapBlocked', resourceRoot, function(blocked)
	mapBlocked = blocked == true
	if mapBlocked and isElement(win) then
		guiSetVisible(win, false)
		showCursor(false)
	end
end)

slots = {
	[0] = 'Hood',
	[1] = 'Vent',
	[2] = 'Spoiler',
	[3] = 'Sideskirt',
	[4] = 'Front bullbar',
	[5] = 'Rear bullbar',
	[6] = 'Headlights',
	[7] = 'Roof',
	[8] = 'Nitro',
	[9] = 'Hydraulics',
	[10] = 'Stereo',
	[11] = 'Other',
	[12] = 'Wheels',
	[13] = 'Exhaust',
	[14] = 'Front bumper',
	[15] = 'Rear bumper',
	[16] = 'Misc'
}

local excluded = {
	[8] = true, -- Actual MTA slot indices: nitro 8, hydraulics 9; excluded server-side.
	[9] = true
}

local function notify(s)
	outputChatBox('[Customizer] ' .. s, 120, 220, 160)
end

local tunerSpoilers = {
	[558] = {
		[1163] = true, -- MTA accepts some generic spoilers on tuner cars although the parts are invisible. -- These seven cars use model-specific Wheel Arch Angels parts instead.
		[1164] = true
	},
	[559] = {
		[1158] = true,
		[1162] = true
	},
	[560] = {
		[1138] = true,
		[1139] = true
	},
	[561] = {
		[1058] = true,
		[1060] = true
	},
	[562] = {
		[1146] = true,
		[1147] = true
	},
	[565] = {
		[1049] = true,
		[1050] = true
	}
}

local function allowedUpgrade(model, id, slot)
	if id == 1025 or slot == 8 or slot == 9 then return false end
	if slot == 2 and tunerSpoilers[model] then return tunerSpoilers[model][id] == true end
	return true
end

local function updatePreview() -- Enumerate the upgrades for EACH native MTA slot, never infer the slot by -- installing parts on a hidden vehicle.  The optional slot argument is the -- authoritative compatibility filter for this vehicle model.
	compatible = {}
	if not selected then return end
	local x, y, z = getElementPosition(localPlayer)
	local probe = createVehicle(selected, x, y, z - 100)
	if not probe then return end
	setElementAlpha(probe, 0)
	local seen = {}
	for slot = 0, 16 do
		compatible[slot] = {}
		if not excluded[slot] then
			for _, rawID in ipairs(getVehicleCompatibleUpgrades(probe, slot) or {}) do
				local id = tonumber(rawID)
				if id and not seen[id] and allowedUpgrade(selected, id, slot) then
					seen[id] = true
					table.insert(compatible[slot], id)
				end
			end

			table.sort(compatible[slot])
		end
	end

	local roofs = selected == 536 and {
		1103, -- The vanilla compatibility list can omit these convertible roof variants. -- Only add them to the native roof slot for their exact models.
		1128
	} or selected == 567 and {1130, 1131} or nil

	if roofs then
		for _, id in ipairs(roofs) do
			if not seen[id] then
				table.insert(compatible[7], id)
				seen[id] = true
			end
		end

		table.sort(compatible[7])
	end

	destroyElement(probe)
end

local function selectedUpgrade(slot)
	if not data then return 0 end
	for _, id in ipairs(data.upgrades or {}) do
		for _, candidate in ipairs(compatible[slot] or {}) do
			if candidate == id then return id end
		end
	end
	return 0
end

local function rebuildCategories()
	if not isElement(categoryCombo) then return end
	guiComboBoxClear(categoryCombo)
	categoryByIndex = {}
	local first = nil
	for slot = 0, 16 do
		if not excluded[slot] and compatible[slot] and #compatible[slot] > 0 then
			local idx = guiComboBoxAddItem(categoryCombo, slots[slot] or ('Category ' .. slot))
			categoryByIndex[idx] = slot
			if not first then first = slot end
		end
	end

	if not (currentCategory and compatible[currentCategory] and #compatible[currentCategory] > 0) then currentCategory = first end
	for idx, slot in pairs(categoryByIndex) do
		if slot == currentCategory then
			guiComboBoxSetSelected(categoryCombo, idx)
			break
		end
	end
end

local function rebuild()
	guiGridListClear(grid)
	partByRow = {}
	if not data or currentCategory == nil then return end
	local slot = currentCategory
	local active = selectedUpgrade(slot)
	local r = guiGridListAddRow(grid)
	guiGridListSetItemText(grid, r, 1, (active == 0 and '[X] ' or '[ ] ') .. 'None', false, false)
	partByRow[r] = {
		slot = slot,
		id = 0
	}

	local variant = 0
	for _, id in ipairs(compatible[slot] or {}) do
		variant = variant + 1
		r = guiGridListAddRow(grid)
		local label = upgradeLabel(id, slot)
		if label == (slots[slot] or 'Tuning') .. ' variant' then label = label .. ' ' .. variant end
		guiGridListSetItemText(grid, r, 1, (active == id and '[X] ' or '[ ] ') .. label, false, false)
		partByRow[r] = {
			slot = slot,
			id = id
		}
	end
end

pickModel = function()
	local item = guiComboBoxGetSelected(combo)
	if not item or item < 0 then return end
	selected = modelByIndex[item]
	updatePreview()
	rebuildCategories()
	if selected then
		data = nil
		guiGridListClear(grid)
		triggerServerEvent('vc:request', resourceRoot, selected)
	end
end

local function selectCurrentVehicle(force)
	if not isElement(combo) then return end
	local vehicle = getPedOccupiedVehicle(localPlayer)
	if not isElement(vehicle) then return end
	local model = getElementModel(vehicle)
	if not force and currentVehicleModel == model then return end
	currentVehicleModel = model
	for idx, id in pairs(modelByIndex) do
		if id == model then
			if selected ~= model or force then
				guiComboBoxSetSelected(combo, idx)
				pickModel()
			end

			break
		end
	end
end

local function open()
	if mapBlocked then
		outputChatBox('[Customizer] Tuning is disabled on this map.', 255, 120, 120)
		return
	end

	guiSetInputMode('no_binds_when_editing')

	if isElement(win) then
		local visible = not guiGetVisible(win)
		guiSetVisible(win, visible)
		showCursor(visible)
		if visible then
			selectCurrentVehicle(true)
			setTimer(syncCursor, 100, 1)
		end
		return
	end

	local sw, sh = guiGetScreenSize()
	win = guiCreateWindow((sw - 690) / 2, (sh - 590) / 2, 690, 590, 'Vehicle Customizer', false)
	guiWindowSetSizable(win, false)
	tabPanel = guiCreateTabPanel(10, 25, 670, 510, false, win)
	modelTab = guiCreateTab('Vehicle tuning', tabPanel)
	globalTab = guiCreateTab('Global colors & wheels', tabPanel)
	guiCreateLabel(20, 20, 200, 20, 'Vehicle model', false, modelTab)
	combo = guiCreateComboBox(20, 50, 320, 350, 'Choose vehicle', false, modelTab)
	local models = {}
	for model = 400, 611 do
		local name = getVehicleNameFromModel(model)
		if name and name ~= '' then
			models[#models + 1] = {
				id = model,
				name = name
			}
		end
	end

	table.sort(models, function(a, b)
		local an, bn = a.name:lower(), b.name:lower()
		if an == bn then return a.id < b.id end
		return an < bn
	end)

	for _, vehicle in ipairs(models) do
		local i = guiComboBoxAddItem(combo, vehicle.name)
		modelByIndex[i] = vehicle.id
	end

	guiCreateLabel(365, 20, 280, 20, 'Tuning category', false, modelTab)
	categoryCombo = guiCreateComboBox(365, 50, 300, 250, 'Select category', false, modelTab)
	grid = guiCreateGridList(365, 88, 300, 327, false, modelTab)
	guiGridListAddColumn(grid, 'Tuning part', 0.88)
	buttons = {}
	for i = 1, 12 do
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		local x = 20 + col * 110
		local y = 105 + row * 60
		guiCreateLabel(x, y, 100, 18, ('Color %d - %s'):format(math.floor((i - 1) / 3) + 1, ({'R', 'G', 'B'})[col + 1]), false, modelTab)
		buttons[i] = guiCreateEdit(x, y + 20, 90, 27, '255', false, modelTab)
	end

	guiCreateLabel(20, 345, 200, 20, 'Paintjob', false, modelTab)
	paint = guiCreateComboBox(20, 365, 200, 90, 'Paintjob', false, modelTab)
	for i = 0, 3 do
		guiComboBoxAddItem(paint, i == 3 and 'None' or ('Paintjob ' .. i))
	end

	guiComboBoxSetSelected(paint, 3)
	local save = guiCreateButton(365, 438, 300, 43, 'Save colors and paintjob', false, modelTab)
	local close = guiCreateButton(20, 547, 645, 30, 'Close', false, win)
	guiCreateLabel(20, 20, 610, 24, 'These settings apply to every vehicle on every non-blacklisted map.', false, globalTab)
	globalChecks = {}
	globalChecks.colors = guiCreateCheckBox(20, 55, 300, 25, 'Use global colors on all cars', false, false, globalTab)
	globalChecks.wheels = guiCreateCheckBox(355, 55, 280, 25, 'Use global wheels on all cars', false, false, globalTab)
	globalFields = {}
	for i = 1, 12 do
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		local x = 20 + col * 110
		local y = 105 + row * 60
		guiCreateLabel(x, y, 100, 18, ('Color %d - %s'):format(math.floor((i - 1) / 3) + 1, ({'R', 'G', 'B'})[col + 1]), false, globalTab)
		globalFields[i] = guiCreateEdit(x, y + 20, 90, 27, '255', false, globalTab)
	end

	guiCreateLabel(360, 100, 260, 20, 'Global wheel design', false, globalTab)
	globalWheelCombo = guiCreateComboBox(360, 125, 270, 300, 'Default / unchanged', false, globalTab)
	wheelByIndex[guiComboBoxAddItem(globalWheelCombo, 'Default / unchanged')] = 0
	local wheelIds = {}
	for id in pairs(wheelNames) do
		wheelIds[#wheelIds + 1] = id
	end

	table.sort(wheelIds)
	for _, id in ipairs(wheelIds) do
		wheelByIndex[guiComboBoxAddItem(globalWheelCombo, wheelNames[id])] = id
	end

	guiComboBoxSetSelected(globalWheelCombo, 0)
	local globalSave = guiCreateButton(360, 420, 270, 42, 'Save global settings', false, globalTab)
	addEventHandler('onClientGUIClick', globalSave, function()
		local colors = {}
		for i = 1, 12 do
			colors[i] = math.max(0, math.min(255, math.floor(tonumber(guiGetText(globalFields[i])) or 255)))
		end

		local wheel = wheelByIndex[guiComboBoxGetSelected(globalWheelCombo)] or 0
		triggerServerEvent('vc:saveGlobal', resourceRoot, {
			colors = colors,
			wheel = wheel,
			useColors = guiCheckBoxGetSelected(globalChecks.colors),
			useWheels = guiCheckBoxGetSelected(globalChecks.wheels)
		})
	end, false)

	triggerServerEvent('vc:requestGlobal', resourceRoot)
	addEventHandler('onClientGUIComboBoxAccepted', combo, pickModel, false)
	local initial = getPedOccupiedVehicle(localPlayer) -- Choose a useful initial model without relying on unsupported combo item-data APIs.
	local targetModel = initial and getElementModel(initial) or 400
	for idx, model in pairs(modelByIndex) do
		if model == targetModel then
			guiComboBoxSetSelected(combo, idx)
			break
		end
	end

	pickModel()
	currentVehicleModel = initial and getElementModel(initial) or nil
	addEventHandler('onClientGUIComboBoxAccepted', categoryCombo, function()
		currentCategory = categoryByIndex[guiComboBoxGetSelected(categoryCombo)]
		rebuild()
	end, false)

	addEventHandler('onClientGUIClick', grid, function()
		if not data then return end
		local r = guiGridListGetSelectedItem(grid)
		if r < 0 then return end
		local part = partByRow[r]
		if type(part) ~= 'table' then return end
		local upgrades = {}
		for _, id in ipairs(data.upgrades or {}) do
			local oldslot
			for slot, ids in pairs(compatible) do
				for _, candidate in ipairs(ids) do
					if tonumber(id) == candidate then
						oldslot = slot
						break
					end
				end

				if oldslot then break end
			end

			if oldslot ~= part.slot then table.insert(upgrades, id) end
		end

		if part.id ~= 0 and selectedUpgrade(part.slot) ~= part.id then -- Selecting an already active item toggles it off.
			table.insert(upgrades, part.id)
		end

		data.upgrades = upgrades
		triggerServerEvent('vc:save', resourceRoot, selected, data) -- Persist the selected part immediately, without a separate Save click.
		rebuild()
	end, false)

	addEventHandler('onClientGUIClick', save, function()
		if not selected or not data then return end
		data.colors = {}
		for i = 1, 12 do
			data.colors[i] = math.max(0, math.min(255, math.floor(tonumber(guiGetText(buttons[i])) or 255)))
		end

		data.paintjob = guiComboBoxGetSelected(paint)
		if data.paintjob < 0 then data.paintjob = 3 end
		triggerServerEvent('vc:save', resourceRoot, selected, data)
	end, false)

	addEventHandler('onClientGUIClick', close, function()
		guiSetVisible(win, false)
		showCursor(false)
	end, false)

	showCursor(true)
	setTimer(syncCursor, 100, 1)
end

bindKey('F2', 'down', open)
addEvent('vc:loaded', true)
addEventHandler('vc:loaded', resourceRoot, function(model, saved)
	if model ~= selected or not isElement(win) then return end
	data = saved or {
		colors = {255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255},
		upgrades = {},
		paintjob = 3
	}

	for i = 1, 12 do
		guiSetText(buttons[i], tostring((data.colors or {})[i] or 255))
	end

	guiComboBoxSetSelected(paint, data.paintjob or 3)
	rebuild()
end)

addEvent('vc:saved', true)
addEventHandler('vc:saved', resourceRoot, function(model) notify('Saved tuning for ' .. getVehicleNameFromModel(model) .. '.') end)
addEvent('vc:globalLoaded', true)
addEventHandler('vc:globalLoaded', resourceRoot, function(saved)
	if type(saved) ~= 'table' then return end
	globalData = saved
	if not isElement(globalTab) then return end
	guiCheckBoxSetSelected(globalChecks.colors, saved.useColors == true)
	guiCheckBoxSetSelected(globalChecks.wheels, saved.useWheels == true)
	for i = 1, 12 do
		guiSetText(globalFields[i], tostring((saved.colors or {})[i] or 255))
	end

	for idx, id in pairs(wheelByIndex) do
		if id == (saved.wheel or 0) then
			guiComboBoxSetSelected(globalWheelCombo, idx)
			break
		end
	end
end)

addEvent('vc:globalSaved', true)
addEventHandler('vc:globalSaved', resourceRoot, function() notify('Global colors and wheels saved.') end)
setTimer(function()
	if isElement(win) and guiGetVisible(win) and not mapBlocked then -- Race may replace or warp the vehicle without triggering a regular enter event. -- Keep the selected model aligned with the current race vehicle while F2 is visible.
		selectCurrentVehicle(false)
	end
end, 500, 0)
