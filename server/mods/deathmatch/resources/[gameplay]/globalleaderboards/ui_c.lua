-- globalleaderboards / ui_c.lua
-- Panel de tops globales con la estetica Neon (DirectX), consistente con
-- race_playerstatsgui y race_toptimes. Tres vistas: RANKING (suma de tiempos),
-- MAPAS (resumen por mapa) y los detalles de JUGADOR y MAPA al hacer click.
-- El server sigue siendo la fuente de datos (mismos eventos y requests).

local UI = {
	bg         = { 8, 12, 20, 205 },
	border     = { 120, 220, 255, 26 },
	accent     = { 53, 225, 255, 255 },
	accentSoft = { 53, 225, 255, 80 },
	text       = { 232, 240, 248, 255 },
	dim        = { 138, 156, 176, 255 },
	track      = { 255, 255, 255, 16 },
	gold       = { 255, 215, 0, 255 },
	silver     = { 192, 192, 192, 255 },
	bronze     = { 205, 127, 50, 255 },
}

local VISIBLE_ROWS = 14

local state = {
	targetFade = 0,
	currentFade = 0,
	lastSeconds = 0,
	pendingClear = false,

	-- Vista actual: { view = "ranking"|"maps"|"player"|"map", name = ..., loading = ... }
	stack = {},

	mainData = nil,   -- cache del ranking principal
	mapsData = nil,   -- cache del resumen de mapas
	playerCache = {}, -- [nombre] = filas del detalle de jugador
	mapCache = {},    -- [mapa] = filas del detalle de mapa
	mapFailed = {},   -- [mapa] = true si el server no pudo procesar el mapa

	scroll = {},
	search = "",
	searchEdit = nil,
	editShown = false,
}

local function color(c, mul)
	local a = math.floor((c[4] or 255) * (mul or 1) + 0.5)
	if a < 0 then
		a = 0
	elseif a > 255 then
		a = 255
	end
	return tocolor(c[1], c[2], c[3], a)
end

local function screenScale()
	local sw, sh = guiGetScreenSize()
	local s = sh / 1080
	s = math.max(0.9, math.min(2.2, s))
	return sw, sh, s
end

local function px(v, s)
	return v * s
end

local function ip(v, s)
	return math.floor(v * s + 0.5)
end

local function formatTime(t)
	if not t then
		return "-"
	end
	local sign = ""
	if t < 0 then
		t = math.abs(t)
		sign = "-"
	end
	local ms = t % 1000
	local s = t / 1000
	local m = s / 60
	local h = m / 60
	s = s % 60
	m = m % 60
	h = math.floor(h)
	m = math.floor(m)
	s = math.floor(s)
	if h == 0 then
		return sign .. string.format("%01d:%02d.%03d", m, s, ms)
	end
	return sign .. string.format("%01d:%02d:%02d.%03d", h, m, s, ms)
end

local function formatDate(d, short)
	if not d then
		return "-"
	end
	local time = getRealTime(d)
	if short then
		return string.format("%04d-%02d-%02d", time.year + 1900, time.month + 1, time.monthday)
	end
	return string.format("%04d-%02d-%02d %02d:%02d", time.year + 1900, time.month + 1, time.monthday, time.hour, time.minute)
end

-- ---------------------------------------------------------------------------
-- Datos: requests y caches (mismo contrato con el server que siempre)
-- ---------------------------------------------------------------------------

local function requestMain()
	if not state.mainData then
		triggerServerEvent("requestMainData", localPlayer)
	end
end

local function requestMaps()
	if not state.mapsData then
		triggerServerEvent("requestMapsData", localPlayer)
	end
end

local function requestPlayer(name)
	if not state.playerCache[name] and not state.playerCache["_pending_" .. name] then
		state.playerCache["_pending_" .. name] = true
		triggerServerEvent("requestPlayerDataFromServer", localPlayer, name)
	end
end

local function requestMap(map)
	if not state.mapCache[map] and not state.mapFailed[map] and not state.mapCache["_pending_" .. map] then
		state.mapCache["_pending_" .. map] = true
		triggerServerEvent("requestMapDataFromServer", localPlayer, map)
	end
end

-- ---------------------------------------------------------------------------
-- Navegacion
-- ---------------------------------------------------------------------------

local function currentView()
	return state.stack[#state.stack]
end

local function pushView(view)
	if view.view == "player" then
		view.loading = not state.playerCache[view.name]
		requestPlayer(view.name)
	elseif view.view == "map" then
		view.loading = not (state.mapCache[view.name] or state.mapFailed[view.name])
		requestMap(view.name)
	end
	table.insert(state.stack, view)
end

local function popView()
	if #state.stack > 1 then
		table.remove(state.stack)
	end
end

local function setTopView(view)
	state.stack = { view }
end

-- ---------------------------------------------------------------------------
-- Filas por vista (con filtro de busqueda en ranking y mapas)
-- ---------------------------------------------------------------------------

local function viewRows(view)
	local v = view.view
	if v == "ranking" then
		local rows = state.mainData or {}
		if state.search ~= "" then
			local out = {}
			for _, d in ipairs(rows) do
				if string.find(tostring(d.playerName):lower(), state.search, 1, true) then
					table.insert(out, d)
				end
			end
			return out
		end
		return rows
	elseif v == "maps" then
		local rows = state.mapsData or {}
		if state.search ~= "" then
			local out = {}
			for _, d in ipairs(rows) do
				if string.find(tostring(d.mapName):lower(), state.search, 1, true) then
					table.insert(out, d)
				end
			end
			return out
		end
		return rows
	elseif v == "player" then
		if view.name then
			return state.playerCache[view.name] or {}
		end
		return {}
	elseif v == "map" then
		if view.name then
			return state.mapCache[view.name] or {}
		end
		return {}
	end
	return {}
end

-- ---------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------

local function panelLayout(sw, sh, s)
	local pad = ip(18, s)
	local headerH = ip(52, s)
	local rowH = ip(26, s)
	local w = math.min(ip(1020, s), sw - ip(40, s))
	local h = headerH + ip(10, s) + rowH * VISIBLE_ROWS + ip(14, s)
	local y = math.floor((sh - h) / 2)
	local x = math.floor((sw - w) / 2)
	return {
		x = x, y = y,
		w = w, h = h, pad = pad, headerH = headerH, rowH = rowH,
		listTop = y + headerH + ip(8, s),
		visibleRows = VISIBLE_ROWS,
	}
end

-- Columnas de cada vista: { label, w = ancho fijo (nil = flex), align }
local function viewColumns(view)
	local v = view.view
	if v == "ranking" then
		return {
			{ label = "#",       w = 44,  align = "left",  key = "rank" },
			{ label = "JUGADOR", w = nil, align = "left",  key = "playerName", colorCoded = true },
			{ label = "TIEMPO TOTAL", w = 108, align = "right", key = "totalTime", accent = true },
			{ label = "1º", w = 34, align = "right", key = "top1", color = UI.gold },
			{ label = "2º", w = 34, align = "right", key = "top2", color = UI.silver },
			{ label = "3º", w = 34, align = "right", key = "top3", color = UI.bronze },
			{ label = "TOP 11", w = 44, align = "right", key = "top11" },
			{ label = "CLASIF.", w = 64, align = "right", key = "ranked" },
			{ label = "SIN TIE.", w = 64, align = "right", key = "unranked" },
			{ label = "SUMA P.", w = 76, align = "right", key = "totalRankScore" },
		}
	elseif v == "maps" then
		return {
			{ label = "MAPA", w = nil, align = "left",  key = "mapName" },
			{ label = "RÉCORD", w = 96, align = "right", key = "topTime", accent = true },
			{ label = "PROMEDIO", w = 96, align = "right", key = "avgTime" },
			{ label = "JUG.", w = 56, align = "right", key = "playerCount" },
			{ label = "TU TIEMPO", w = 96, align = "right", key = "yourTime" },
			{ label = "PUESTO", w = 64, align = "right", key = "yourRank" },
		}
	elseif v == "player" then
		return {
			{ label = "MAPA", w = nil, align = "left", key = "mapName" },
			{ label = "PUESTO", w = 92, align = "right", key = "rank" },
			{ label = "TIEMPO", w = 96, align = "right", key = "bestTime", accent = true },
			{ label = "DIFERENCIA", w = 96, align = "right", key = "delta" },
			{ label = "FECHA", w = 96, align = "right", key = "dateRecorded" },
		}
	elseif v == "map" then
		return {
			{ label = "#", w = 44, align = "left", key = "rank" },
			{ label = "JUGADOR", w = nil, align = "left", key = "playerName", colorCoded = true },
			{ label = "TIEMPO", w = 96, align = "right", key = "bestTime", accent = true },
			{ label = "FECHA", w = 110, align = "right", key = "dateRecorded" },
		}
	end
	return {}
end

local function rowValue(view, col, d, index)
	local v = view.view
	if v == "ranking" then
		if col.key == "rank" then
			return tostring((d.originalRank or (index - 1)) + 1)
		elseif col.key == "totalTime" then
			return formatTime(d.totalTime)
		end
		return tostring(d[col.key] or 0)
	elseif v == "maps" then
		if col.key == "topTime" or col.key == "avgTime" then
			return formatTime(d[col.key])
		elseif col.key == "yourTime" then
			return d.yourTime and formatTime(d.yourTime) or "-"
		elseif col.key == "yourRank" then
			return d.yourRank and (d.yourRank .. "º") or "-"
		end
		return tostring(d[col.key] or "")
	elseif v == "player" then
		if col.key == "rank" then
			return d.rank and (d.rank .. "º/" .. tostring(d.totalFinishers or "?")) or "-"
		elseif col.key == "bestTime" then
			return formatTime(d.bestTime)
		elseif col.key == "delta" then
			if d.topTime and d.bestTime then
				return "+" .. formatTime(math.abs(d.topTime - d.bestTime))
			end
			return "-"
		elseif col.key == "dateRecorded" then
			return formatDate(d.dateRecorded, true)
		end
		return tostring(d[col.key] or "")
	elseif v == "map" then
		if col.key == "rank" then
			return tostring(index)
		elseif col.key == "bestTime" then
			return formatTime(d.bestTime)
		elseif col.key == "dateRecorded" then
			return formatDate(d.dateRecorded, true)
		end
		return tostring(d[col.key] or "")
	end
	return ""
end

-- ---------------------------------------------------------------------------
-- Dibujo
-- ---------------------------------------------------------------------------

local function drawCard(x, y, w, h, s, a)
	dxDrawRectangle(x, y, w, h, color(UI.bg, a), false)
	local border = color(UI.border, a)
	dxDrawRectangle(x, y, w, 1, border, false)
	dxDrawRectangle(x, y + h - 1, w, 1, border, false)
	dxDrawRectangle(x, y, 1, h, border, false)
	dxDrawRectangle(x + w - 1, y, 1, h, border, false)
	dxDrawRectangle(x, y, math.max(2, ip(2, s)), h, color(UI.accent, a), false)
end

local function drawHeaderButton(x, y, w, h, label, active, s, a)
	dxDrawRectangle(x, y, w, h, color(UI.accentSoft, a * (active and 0.28 or 0.14)), false)
	local b = color(UI.border, a)
	dxDrawRectangle(x, y, w, 1, b, false)
	dxDrawRectangle(x, y + h - 1, w, 1, b, false)
	dxDrawRectangle(x, y, 1, h, b, false)
	dxDrawRectangle(x + w - 1, y, 1, h, b, false)
	if active then
		dxDrawRectangle(x, y + h - math.max(2, ip(2, s)), w, math.max(2, ip(2, s)), color(UI.accent, a), false)
	end
	dxDrawText(label, x, y, x + w, y + h,
		color(active and UI.accent or UI.dim, a), px(0.92, s), "default-bold",
		"center", "center", true, false, false)
end

-- Rects del header (compartidos entre draw y click)
local function headerRects(L, s)
	local bw = ip(72, s)
	local bh = ip(28, s)
	local xClose = L.x + L.w - L.pad - bw
	local xBack = xClose - ip(8, s) - bw
	local xTabs1 = L.x + L.pad + ip(170, s)
	local xTabs2 = xTabs1 + bw + ip(8, s)
	local editW = ip(220, s)
	local editH = ip(24, s)
	local xEdit = xBack - ip(8, s) - editW
	local yBtn = L.y + (L.headerH - bh) / 2
	return {
		close = { x = xClose, y = yBtn, w = bw, h = bh },
		back = { x = xBack, y = yBtn, w = bw, h = bh },
		tabRanking = { x = xTabs1, y = yBtn, w = bw, h = bh },
		tabMaps = { x = xTabs2, y = yBtn, w = bw, h = bh },
		edit = { x = xEdit, y = L.y + (L.headerH - editH) / 2, w = editW, h = editH },
	}
end

local function drawHeader(L, view, s, a)
	local title = "TOPS GLOBALES"
	if view.view == "player" and view.name then
		title = "TOPS GLOBALES — " .. view.name
	elseif view.view == "map" and view.name then
		title = "TOPS GLOBALES — " .. view.name
	end

	dxDrawText(title, L.x + L.pad, L.y, L.x + L.w - L.pad, L.y + L.headerH,
		color(UI.accent, a), px(1.2, s), "default-bold",
		"left", "center", true, false, false)

	local R = headerRects(L, s)
	drawHeaderButton(R.tabRanking.x, R.tabRanking.y, R.tabRanking.w, R.tabRanking.h,
		"RANKING", view.view == "ranking", s, a)
	drawHeaderButton(R.tabMaps.x, R.tabMaps.y, R.tabMaps.w, R.tabMaps.h,
		"MAPAS", view.view == "maps", s, a)

	if #state.stack > 1 then
		drawHeaderButton(R.back.x, R.back.y, R.back.w, R.back.h, "VOLVER", false, s, a)
	end
	drawHeaderButton(R.close.x, R.close.y, R.close.w, R.close.h, "X", false, s, a)

	-- Marco de la casilla de busqueda (el guiCreateEdit va encima)
	if state.editShown then
		dxDrawRectangle(R.edit.x - 1, R.edit.y - 1, R.edit.w + 2, R.edit.h + 2, color(UI.border, a), false)
		dxDrawText("BUSCAR", R.edit.x - ip(64, s), R.edit.y, R.edit.x - ip(8, s), R.edit.y + R.edit.h,
			color(UI.dim, a), px(0.85, s), "default-bold", "right", "center", true, false, false)
	end
end

local function drawRows(L, view, s, a, cursor)
	local v = view.view
	local cols = viewColumns(view)
	local rows = viewRows(view)
	local listTop = L.listTop
	local rowH = L.rowH

	local scroll = state.scroll[v] or 0
	local maxScroll = math.max(0, #rows - L.visibleRows)
	if scroll > maxScroll then
		scroll = maxScroll
		state.scroll[v] = scroll
	end
	if scroll < 0 then
		scroll = 0
		state.scroll[v] = 0
	end

	local myName = getPlayerName(localPlayer)

	-- Ancho de cada columna + posiciones
	local pad = L.pad
	local innerW = L.w - pad * 2
	local fixedW = 0
	for _, c in ipairs(cols) do
		if c.w then
			fixedW = fixedW + ip(c.w, s)
		end
	end
	local flexW = innerW - fixedW

	-- Cabecera de columnas
	local headerY = listTop
	local cx = L.x + pad
	for ci, c in ipairs(cols) do
		local cw = c.w and ip(c.w, s) or flexW
		dxDrawText(c.label or "", cx, headerY, cx + cw, headerY + ip(22, s),
			color(UI.dim, a), px(0.85, s), "default-bold",
			c.align or "left", "center", true, false, false)
		cx = cx + cw
	end
	dxDrawRectangle(L.x + pad, headerY + ip(22, s), innerW, 1, color(UI.track, a), false)
	local rowsTop = headerY + ip(26, s)

	-- Estados de carga / vacio
	if v == "player" and view.loading then
		dxDrawText("Cargando...", L.x + pad, rowsTop, L.x + L.w - pad, L.y + L.h - ip(12, s),
			color(UI.dim, a), px(1.0, s), "default-bold", "center", "center", true, false, false)
		return
	end
	if v == "map" and view.loading then
		dxDrawText("Procesando el mapa... puede tardar un poco, proba de nuevo en unos minutos.",
			L.x + pad, rowsTop, L.x + L.w - pad, L.y + L.h - ip(12, s),
			color(UI.dim, a), px(1.0, s), "default-bold", "center", "center", true, false, false)
		return
	end
	if #rows == 0 then
		dxDrawText("Sin datos.", L.x + pad, rowsTop, L.x + L.w - pad, L.y + L.h - ip(12, s),
			color(UI.dim, a), px(1.0, s), "default-bold", "center", "center", true, false, false)
		return
	end

	-- Posicion del cursor para el hover
	local mx, my
	if cursor then
		mx, my = cursor[1], cursor[2]
	end

	for i = 1, L.visibleRows do
		local idx = i + scroll
		local d = rows[idx]
		if not d then
			break
		end
		local ry = rowsTop + (i - 1) * rowH
		local isMine = false
		if v == "ranking" or v == "map" then
			isMine = d.playerName == myName
		elseif v == "player" then
			isMine = view.name == myName
		end
		local hovered = mx and my
			and mx >= L.x + pad and mx <= L.x + L.w - pad
			and my >= ry and my <= ry + rowH

		if isMine then
			dxDrawRectangle(L.x + pad, ry, innerW, rowH, color(UI.accentSoft, a * 0.22), false)
		elseif hovered then
			dxDrawRectangle(L.x + pad, ry, innerW, rowH, color(UI.track, a * 1.6), false)
		elseif idx % 2 == 0 then
			dxDrawRectangle(L.x + pad, ry, innerW, rowH, color(UI.track, a), false)
		end

		local cx = L.x + pad
		for ci, c in ipairs(cols) do
			local cw = c.w and ip(c.w, s) or flexW
			local txt = rowValue(view, c, d, idx)
			local col = c.accent and UI.accent or UI.text
			if v == "ranking" then
				if c.key == "top1" then
					col = UI.gold
				elseif c.key == "top2" then
					col = UI.silver
				elseif c.key == "top3" then
					col = UI.bronze
				end
			end
			if isMine and not c.accent then
				col = UI.accent
			end
			-- Jugadores especiales de la comunidad, en gris
			if v == "ranking" and (d.playerName == BEST_PLAYER_NAME or d.playerName == WORST_PLAYER_NAME) then
				col = UI.dim
			end
			dxDrawText(txt, cx + ip(6, s), ry, cx + cw - ip(6, s), ry + rowH,
				color(col, a), px(0.98, s), "default-bold",
				c.align or "left", "center", true, false, false, c.colorCoded == true)
			cx = cx + cw
		end
	end

	-- Indicador de scroll
	if maxScroll > 0 then
		local trackX = L.x + L.w - ip(5, s)
		local trackW = ip(3, s)
		local trackH = L.visibleRows * rowH
		dxDrawRectangle(trackX, rowsTop, trackW, trackH, color(UI.track, a), false)
		local thumbH = math.max(ip(20, s), trackH * L.visibleRows / #rows)
		local thumbY = rowsTop + (trackH - thumbH) * (scroll / maxScroll)
		dxDrawRectangle(trackX, thumbY, trackW, thumbH, color(UI.accentSoft, a * 0.8), false)
	end
end

local function draw(sw, sh, s, a)
	local view = currentView()
	local L = panelLayout(sw, sh, s)
	local fadeOffset = (1 - a) * ip(14, s)
	L.y = L.y + fadeOffset
	L.listTop = L.listTop + fadeOffset

	drawCard(L.x, L.y, L.w, L.h, s, a)
	drawHeader(L, view, s, a)
	dxDrawRectangle(L.x + L.pad, L.y + L.headerH - 1, L.w - L.pad * 2, 1, color(UI.track, a), false)

	-- getCursorPosition devuelve dos valores sueltos (o false sin cursor)
	local cxr, cyr = getCursorPosition()
	local cursorAbs
	if cxr then
		cursorAbs = { cxr * sw, cyr * sh }
	end

	drawRows(L, view, s, a, cursorAbs)
end

local function updateSearchEditVisibility()
	-- Solo visible en las vistas de primer nivel, con el panel ya visible.
	local want = false
	if state.currentFade >= 0.5 then
		local v = currentView().view
		want = (v == "ranking" or v == "maps")
	end
	if want ~= state.editShown then
		state.editShown = want
		if isElement(state.searchEdit) then
			guiSetVisible(state.searchEdit, want)
		end
	end
end

local function render()
	updateSearchEditVisibility()

	if state.pendingClear and state.currentFade <= 0 then
		state.mainData = nil
		state.mapsData = nil
		state.playerCache = {}
		state.mapCache = {}
		state.mapFailed = {}
		state.stack = { { view = "ranking" } }
		state.pendingClear = false
	end

	if state.targetFade == state.currentFade and state.currentFade <= 0 then
		return
	end

	local now = getTickCount() / 1000
	local dt = now - state.lastSeconds
	state.lastSeconds = now
	if dt < 0 then
		dt = 0
	elseif dt > 1 / 25 then
		dt = 1 / 25
	end

	local fadeSpeed = state.targetFade < state.currentFade and 2 or 6
	local maxChange = dt * fadeSpeed
	local dif = state.targetFade - state.currentFade
	if dif > maxChange then
		dif = maxChange
	elseif dif < -maxChange then
		dif = -maxChange
	end

	state.currentFade = math.max(0, math.min(1, state.currentFade + dif))

	if state.currentFade > 0 then
		local sw, sh, s = screenScale()
		draw(sw, sh, s, state.currentFade)
	end
end

-- ---------------------------------------------------------------------------
-- Apertura / cierre / busqueda
-- ---------------------------------------------------------------------------

local function ensureSearchEdit()
	if isElement(state.searchEdit) then
		return
	end
	state.searchEdit = guiCreateEdit(1, 1, 1, 1, "", false)
	guiSetAlpha(state.searchEdit, 0.9)
	addEventHandler("onClientGUIChanged", state.searchEdit, function()
		if not isElement(state.searchEdit) then
			return
		end
		state.search = guiGetText(state.searchEdit):lower()
	end, false)
	addEventHandler("onClientGUIFocus", state.searchEdit, function()
		guiSetInputMode("no_binds_when_editing")
	end, false)
	addEventHandler("onClientGUIBlur", state.searchEdit, function()
		guiSetInputMode("allow_binds")
	end, false)
end

local function positionSearchEdit()
	if not isElement(state.searchEdit) then
		return
	end
	local sw, sh, s = screenScale()
	local L = panelLayout(sw, sh, s)
	local R = headerRects(L, s)
	guiSetPosition(state.searchEdit, R.edit.x, R.edit.y, false)
	guiSetSize(state.searchEdit, R.edit.w, R.edit.h, false)
	guiBringToFront(state.searchEdit)
end

local function setVisible(visible)
	state.targetFade = visible and 1 or 0
	showCursor(visible)
	if visible then
		requestMain()
		requestMaps()
		-- Prefetch del detalle propio: si abris "MIS MAPAS" via un click ya
		-- esta cacheado.
		requestPlayer(getPlayerName(localPlayer))
		ensureSearchEdit()
		positionSearchEdit()
	else
		if isElement(state.searchEdit) then
			guiSetVisible(state.searchEdit, false)
		end
		guiSetInputMode("allow_binds")
		state.pendingClear = true
	end
end

local function toggleWindow()
	if state.targetFade < 0.5 then
		if state.pendingClear then
			state.mainData = nil
			state.mapsData = nil
			state.pendingClear = false
		end
		state.stack = { { view = "ranking" } }
		state.scroll = {}
		state.search = ""
		if isElement(state.searchEdit) then
			guiSetText(state.searchEdit, "")
		end
		setVisible(true)
	else
		setVisible(false)
	end
end

function closeWindow()
	setVisible(false)
end

-- ---------------------------------------------------------------------------
-- Clicks (botones del header + drill-in de filas)
-- ---------------------------------------------------------------------------

local function pointInRect(px_, py_, r)
	return px_ >= r.x and px_ <= r.x + r.w and py_ >= r.y and py_ <= r.y + r.h
end

local function onClick(button, clickState, absX, absY)
	if button ~= "left" or clickState ~= "down" then
		return
	end
	if state.currentFade <= 0.5 then
		return
	end

	local sw, sh, s = screenScale()
	local L = panelLayout(sw, sh, s)
	local view = currentView()
	local R = headerRects(L, s)

	-- X
	if pointInRect(absX, absY, R.close) then
		setVisible(false)
		return
	end
	-- VOLVER
	if #state.stack > 1 and pointInRect(absX, absY, R.back) then
		popView()
		positionSearchEdit()
		return
	end
	-- Tabs de primer nivel
	if pointInRect(absX, absY, R.tabRanking) then
		setTopView({ view = "ranking" })
		positionSearchEdit()
		return
	end
	if pointInRect(absX, absY, R.tabMaps) then
		setTopView({ view = "maps" })
		positionSearchEdit()
		return
	end

	-- No interpretar clicks del header como filas
	if absY < L.y + L.headerH then
		return
	end
	-- (el guiCreateEdit maneja sus propios clicks; las filas empiezan mas abajo)

	local rowsTop = L.listTop + ip(26, s)
	if absY < rowsTop then
		return
	end
	local scroll = state.scroll[view.view] or 0
	local idx = scroll + math.floor((absY - rowsTop) / L.rowH) + 1
	local rows = viewRows(view)
	local d = rows[idx]
	if not d then
		return
	end

	local v = view.view
	if v == "ranking" then
		pushView({ view = "player", name = tostring(d.playerName) })
		positionSearchEdit()
	elseif v == "maps" then
		pushView({ view = "map", name = tostring(d.mapName) })
		positionSearchEdit()
	elseif v == "player" then
		pushView({ view = "map", name = tostring(d.mapName) })
		positionSearchEdit()
	elseif v == "map" then
		pushView({ view = "player", name = tostring(d.playerName) })
		positionSearchEdit()
	end
end

local function onWheel(delta)
	if state.targetFade < 0.5 then
		return
	end
	local v = currentView().view
	local rows = viewRows(currentView())
	local maxScroll = math.max(0, #rows - VISIBLE_ROWS)
	local cur = state.scroll[v] or 0
	state.scroll[v] = math.max(0, math.min(maxScroll, cur + delta))
end

-- ---------------------------------------------------------------------------
-- Eventos del server (mismo contrato) + comandos
-- ---------------------------------------------------------------------------

addEvent("sendMainDataToClient", true)
addEventHandler("sendMainDataToClient", resourceRoot, function(data)
	if data then
		for i, d in ipairs(data) do
			d.originalRank = i - 1
		end
		state.mainData = data
	end
end)

addEvent("sendMapsDataToClient", true)
addEventHandler("sendMapsDataToClient", resourceRoot, function(data)
	if data then
		state.mapsData = data
	end
end)

addEvent("sendPlayerDataToClient", true)
addEventHandler("sendPlayerDataToClient", resourceRoot, function(playerName, data)
	if type(playerName) ~= "string" then
		return
	end
	state.playerCache["_pending_" .. playerName] = nil
	state.playerCache[playerName] = data or {}
	for _, view in ipairs(state.stack) do
		if view.view == "player" and view.name == playerName then
			view.loading = false
		end
	end
end)

addEvent("sendMapDataToClient", true)
addEventHandler("sendMapDataToClient", resourceRoot, function(mapName, data)
	if type(mapName) ~= "string" then
		return
	end
	state.mapCache["_pending_" .. mapName] = nil
	if not data then
		state.mapFailed[mapName] = true
	else
		state.mapCache[mapName] = data
	end
	for _, view in ipairs(state.stack) do
		if view.view == "map" and view.name == mapName then
			view.loading = false
		end
	end
end)

addCommandHandler("globalleaderboards", toggleWindow, false, false)
addCommandHandler("gldbs", toggleWindow, false, false)
addCommandHandler("gldb", toggleWindow, false, false)
addCommandHandler("glbs", toggleWindow, false, false)
addCommandHandler("glb", toggleWindow, false, false)

addEventHandler("onClientClick", root, onClick, false)

bindKey("mouse_wheel_up", "down", function() onWheel(-1) end)
bindKey("mouse_wheel_down", "down", function() onWheel(1) end)

addEventHandler("onClientRender", root, render)
