GhostPlayback = {}
GhostPlayback.__index = GhostPlayback
addEvent("onClientGhostDataReceive", true)
addEvent("clearMapGhost", true)
addEvent("disableGhostsForThisMap", true)
NO_GHOST = false
ghostsCreated = 0
ghostsShowTop = true
ghostsShowPB = true
extraGhostsAmount = 10

local function isValidVehicle(v)
	return type(v) == "table" and type(v.m) == "number" and v.m >= 400 and v.m <= 611
end

function GhostPlayback:create(recording, ped, vehicle, racer, time, playbackID)
	-- If it's a pure on-foot map (no valid vehicle start), reject it completely to avoid warnings
	if type(recording) ~= "table" or #recording == 0 or type(ped) ~= "table" or not isValidVehicle(vehicle) then
		return false
	end

	-- For mixed maps, truncate the recording table right where it switches to on-foot
	local truncatedRecording = {}
	for _, entry in ipairs(recording) do
		if entry.mode == "foot" or entry.ty == "md" or (entry.ty == "v" and (not entry.m or entry.m < 400)) then
			break
		end
		table.insert(truncatedRecording, entry)
	end

	if #truncatedRecording == 0 then return false end
	recording = truncatedRecording

	local result = {
		ped = nil,
		vehicle = nil,
		blip = nil,
		recording = recording,
		racer = racer,
		time = time,
		isPlaying = false,
		startTick = nil,
		disableCollision = true,
		lastData = {},
		playbackID = playbackID
	}

	result.ped = createPed(ped.p, ped.x, ped.y, ped.z)
	result.vehicle = createVehicle(vehicle.m, vehicle.x, vehicle.y, vehicle.z, vehicle.rx, vehicle.ry, vehicle.rz)
	if not isElement(result.ped) or not isElement(result.vehicle) then
		if isElement(result.ped) then destroyElement(result.ped) end
		if isElement(result.vehicle) then destroyElement(result.vehicle) end
		return false
	end

	local playerInterior = getElementInterior(localPlayer)
	local playerDimension = getElementDimension(localPlayer)
	setElementInterior(result.ped, playerInterior)
	setElementInterior(result.vehicle, playerInterior)
	setElementDimension(result.ped, playerDimension)
	setElementDimension(result.vehicle, playerDimension)
	result.blip = createBlipAttachedTo(result.ped, 0, 1, 150, 150, 150, 50)
	if isElement(result.blip) then setElementParent(result.blip, result.ped) end
	warpPedIntoVehicle(result.ped, result.vehicle)
	setElementCollisionsEnabled(result.ped, false)
	setElementCollisionsEnabled(result.vehicle, false)
	setElementFrozen(result.vehicle, true)
	setElementAlpha(result.ped, (g_GameOptions and g_GameOptions.alphavalue) or 100)
	setElementAlpha(result.vehicle, (g_GameOptions and g_GameOptions.alphavalue) or 100)
	setHeliBladeCollisionsEnabled(result.vehicle, false)
	ghostsCreated = ghostsCreated + 1
	return setmetatable(result, self)
end

local function syncGhostWorld()
	if not playbacks then return end
	local interior = getElementInterior(localPlayer)
	local dimension = getElementDimension(localPlayer)
	for _, ghost in pairs(playbacks) do
		if isElement(ghost.ped) and isElement(ghost.vehicle) then
			if getElementInterior(ghost.ped) ~= interior then setElementInterior(ghost.ped, interior) end
			if getElementInterior(ghost.vehicle) ~= interior then setElementInterior(ghost.vehicle, interior) end
			if getElementDimension(ghost.ped) ~= dimension then setElementDimension(ghost.ped, dimension) end
			if getElementDimension(ghost.vehicle) ~= dimension then setElementDimension(ghost.vehicle, dimension) end
		end
	end
end

addEventHandler("onClientElementInteriorChange", localPlayer, syncGhostWorld)
addEventHandler("onClientElementDimensionChange", localPlayer, syncGhostWorld)

function GhostPlayback:destroy(finished)
	if self.destroyed then return end
	self.destroyed = true
	self:stopPlayback(finished)
	if self.checkForCountdownEnd_HANDLER then
		removeEventHandler("onClientRender", root, self.checkForCountdownEnd_HANDLER)
		self.checkForCountdownEnd_HANDLER = nil
	end

	if self.updateGhostState_HANDLER then
		removeEventHandler("onClientRender", root, self.updateGhostState_HANDLER)
		self.updateGhostState_HANDLER = nil
	end

	if isTimer(self.ghostFinishTimer) then
		killTimer(self.ghostFinishTimer)
		self.ghostFinishTimer = nil
	end

	if isElement(self.blip) then destroyElement(self.blip) end
	if isElement(self.ped) then destroyElement(self.ped) end
	if isElement(self.vehicle) then destroyElement(self.vehicle) end
	ghostsCreated = ghostsCreated - 1
end

function GhostPlayback:preparePlayback()
	self.checkForCountdownEnd_HANDLER = function() self:checkForCountdownEnd() end
	addEventHandler("onClientRender", root, self.checkForCountdownEnd_HANDLER)
	self:createNametag()
end

function GhostPlayback:createNametag()
	self.nametagInfo = {
		name = "Ghost " .. self.playbackID .. " (" .. removeColorCoding(self.racer) .. ")",
		time = msToTimeStr(self.time)
	}

	self.drawGhostNametag_HANDLER = function() self:drawGhostNametag(self.nametagInfo) end
	addEventHandler("onClientRender", root, self.drawGhostNametag_HANDLER)
end

function GhostPlayback:destroyNametag()
	if self.drawGhostNametag_HANDLER then
		removeEventHandler("onClientRender", root, self.drawGhostNametag_HANDLER)
		self.drawGhostNametag_HANDLER = nil
	end
end

function GhostPlayback:checkForCountdownEnd()
	if NO_GHOST == true then
		NO_GHOST = false
		self:destroy()
		return
	end

	if not isElement(self.ped) or not isElement(self.vehicle) then
		self:destroy()
		return
	end

	local vehicle = getPedOccupiedVehicle(localPlayer)
	if vehicle then
		local frozen = isElementFrozen(vehicle)
		if not frozen then
			outputDebug("Playback started.")
			setElementFrozen(self.vehicle, false)
			if self.checkForCountdownEnd_HANDLER then
				removeEventHandler("onClientRender", root, self.checkForCountdownEnd_HANDLER)
				self.checkForCountdownEnd_HANDLER = nil
			end

			self:startPlayback()
			if isElement(self.vehicle) then setElementAlpha(self.vehicle, g_GameOptions.alphavalue) end
			if isElement(self.ped) then setElementAlpha(self.ped, g_GameOptions.alphavalue) end
		end

		if g_GameOptions.hideatstart and frozen and not self.isPlaying then
			local x, y, z = getElementPosition(self.vehicle)
			for _, player in ipairs(getElementsByType('player')) do
				local plrveh = getPedOccupiedVehicle(player)
				if plrveh then
					local dist = getDistanceBetweenPoints3D(x, y, z, getElementPosition(plrveh))
					if dist < 0.1 then
						setElementAlpha(self.vehicle, 0)
						setElementAlpha(self.ped, 0)
						break
					end
				end
			end
		end
	end
end

function GhostPlayback:startPlayback()
	if not ghostsShowTop and playbacks["Top"] then
		playbacks["Top"]:destroy()
		playbacks["Top"] = nil
	end

	if not ghostsShowPB and playbacks["PB"] then
		playbacks["PB"]:destroy()
		playbacks["PB"] = nil
	end

	local extraGhostsExist = 0
	for i = 1, 30 do
		if playbacks[i] then extraGhostsExist = extraGhostsExist + 1 end
	end

	for i = 1, 30 do
		if playbacks[i] and extraGhostsExist > extraGhostsAmount then
			playbacks[i]:destroy()
			playbacks[i] = nil
			extraGhostsExist = extraGhostsExist - 1
		end
	end

	if (not ghostsShowTop and not ghostsShowPB and extraGhostsAmount == 0) or self.destroyed then return end

	self.startTick = getTickCount()
	self.isPlaying = true
	self.updateGhostState_HANDLER = function() self:updateGhostState() end
	addEventHandler("onClientRender", root, self.updateGhostState_HANDLER)
end

function GhostPlayback:stopPlayback(finished)
	self:destroyNametag()
	self:resetKeyStates()
	self.isPlaying = false
	if self.updateGhostState_HANDLER then
		removeEventHandler("onClientRender", root, self.updateGhostState_HANDLER)
		self.updateGhostState_HANDLER = nil
	end

	if finished then
		self.ghostFinishTimer = setTimer(function()
			if not isElement(self.vehicle) or not isElement(self.ped) then return end
			local blip = getBlipAttachedTo(self.ped)
			if blip then setBlipColor(blip, 0, 0, 0, 0) end
			setElementPosition(self.vehicle, 0, 0, 0)
			setElementFrozen(self.vehicle, true)
			setElementAlpha(self.vehicle, 0)
			setElementAlpha(self.ped, 0)
		end, 5000, 1)
	end
end

function GhostPlayback:getNextIndexOfType(reqType, start, dir)
	local idx = start
	while self.recording[idx] and self.recording[idx].ty ~= reqType do
		idx = idx + dir
	end
	return self.recording[idx] and idx
end

function GhostPlayback:updateGhostState()
	if not isElement(self.ped) or not isElement(self.vehicle) then
		self:destroy()
		if playbacks and playbacks[self.playbackID] == self then playbacks[self.playbackID] = nil end
		return
	end

	if not self.currentIndex then Interpolator.Reset(self.playbackID) end
	self.currentIndex = self.currentIndex or 1
	local ticks = getTickCount() - self.startTick
	setElementHealth(self.ped, 100)

	while self.recording[self.currentIndex] and type(self.recording[self.currentIndex].t) == "number" and self.recording[self.currentIndex].t < ticks do
		local theType = self.recording[self.currentIndex].ty
		if theType == "po" then
			local x, y, z = self.recording[self.currentIndex].x, self.recording[self.currentIndex].y, self.recording[self.currentIndex].z
			local rX, rY, rZ = self.recording[self.currentIndex].rX, self.recording[self.currentIndex].rY, self.recording[self.currentIndex].rZ
			local vX, vY, vZ = self.recording[self.currentIndex].vX, self.recording[self.currentIndex].vY, self.recording[self.currentIndex].vZ

			local idx = self:getNextIndexOfType("po", self.currentIndex + 1, 1)
			local period = nil
			if idx and type(self.recording[idx].t) == "number" then
				local other = self.recording[idx]
				local alpha = math.unlerp(self.recording[self.currentIndex].t, other.t, ticks)
				period = other.t - ticks
				x = math.lerp(x, other.x, alpha)
				y = math.lerp(y, other.y, alpha)
				z = math.lerp(z, other.z, alpha)
				vX = math.lerp(vX, other.vX, alpha)
				vY = math.lerp(vY, other.vY, alpha)
				vZ = math.lerp(vZ, other.vZ, alpha)
				Interpolator.SetPoints(self.playbackID, self.recording[self.currentIndex], other)
			else
				Interpolator.Reset(self.playbackID)
			end

			local lg = self.recording[self.currentIndex].lg
			local health = self.recording[self.currentIndex].h or 1000
			if self.disableCollision then
				health = 1000
				self.lastData.vZ = vZ
				self.lastData.time = getTickCount()
			end

			ErrorCompensator.handleNewPosition(self.playbackID, self.vehicle, x, y, z, period)
			setElementRotation(self.vehicle, rX, rY, rZ)
			setElementVelocity(self.vehicle, vX, vY, vZ)
			setElementHealth(self.vehicle, health)
			if lg then setVehicleLandingGearDown(self.vehicle, lg) end
		elseif theType == "k" then
			local control = self.recording[self.currentIndex].k
			local state = self.recording[self.currentIndex].s
			setPedControlState(self.ped, control, state)
		elseif theType == "pi" then
			local item = self.recording[self.currentIndex].i
			if item == "n" then
				addVehicleUpgrade(self.vehicle, 1010)
			elseif item == "r" then
				fixVehicle(self.vehicle)
			end
		elseif theType == "sp" then
			fixVehicle(self.vehicle)
			for _, v in ipairs(keyNames) do
				setPedControlState(self.ped, v, false)
			end
		elseif theType == "v" then
			local vehicleType = self.recording[self.currentIndex].m
			setElementModel(self.vehicle, vehicleType)
		end

		self.currentIndex = self.currentIndex + 1
		if not self.recording[self.currentIndex] then
			self:stopPlayback(true)
			self.fadeoutStart = getTickCount()
		end
	end

	ErrorCompensator.updatePosition(self.playbackID, self.vehicle)
	Interpolator.Update(self.playbackID, ticks, self.vehicle)
end

function GhostPlayback:resetKeyStates()
	if isElement(self.ped) then
		for _, v in ipairs(keyNames) do
			setPedControlState(self.ped, v, false)
		end
	end
end

addEventHandler("onClientGhostDataReceive", root, function(recording, time, racer, ped, vehicle, playbackID)
	recording = type(recording) == "string" and fromJSON(recording) or recording
	if type(recording) ~= "table" or #recording == 0 or type(ped) ~= "table" or not isValidVehicle(vehicle) or type(time) ~= "number" or type(racer) ~= "string" then return end
	if not playbackID then playbackID = "Top" end
	if not playbacks then playbacks = {} end
	if playbacks[playbackID] then
		playbacks[playbackID]:destroy()
		playbacks[playbackID] = nil
	end

	if playbackID == "Top" then
		globalInfo.bestTime = time
		iprint("[Race Ghost C] Best time is: ", time, racer)
		globalInfo.racer = racer
		if racer == removeColorCoding(getPlayerName(localPlayer)) then globalInfo.personalBest = time end
	elseif playbackID == "PB" then
		globalInfo.personalBest = time
	else
		if racer == removeColorCoding(getPlayerName(localPlayer)) then return end
	end

	local ghost = GhostPlayback:create(recording, ped, vehicle, racer, time, playbackID)
	if ghost then
		playbacks[playbackID] = ghost
		ghost:preparePlayback()
	end
end)

addEventHandler("disableGhostsForThisMap", root, function() NO_GHOST = true end)
addEventHandler("clearMapGhost", root, function()
	if playbacks then
		for i, v in pairs(playbacks) do
			v:destroy()
			v = nil
		end

		playbacks = {}
		globalInfo.bestTime = math.huge
		iprint("[Race Ghost C] Best time cleared")
		globalInfo.racer = ""
		globalInfo.personalBest = math.huge
		ghostsCreated = 0
	end
end)

addEvent("updateRaceGhostsAmount", true)
addEventHandler("updateRaceGhostsAmount", root, function(showTop, showPB, extraGhosts)
	ghostsShowTop = showTop
	ghostsShowPB = showPB
	extraGhostsAmount = extraGhosts
	local visibleGhosts = {}
	if ghostsShowTop then visibleGhosts[#visibleGhosts + 1] = "top" end
	if ghostsShowPB then visibleGhosts[#visibleGhosts + 1] = "PB" end
	if extraGhostsAmount > 0 then visibleGhosts[#visibleGhosts + 1] = extraGhostsAmount .. " extra ghost" .. (extraGhostsAmount == 1 and "" or "s") end
	outputChatBox("Race ghosts set to " .. (#visibleGhosts > 0 and table.concat(visibleGhosts, ", ") or "none") .. ".")
end)

function getBlipAttachedTo(elem)
	local elements = getAttachedElements(elem)
	for _, element in ipairs(elements) do
		if getElementType(element) == "blip" then return element end
	end
	return false
end

--------------------------------------------------------------------------
--Interpolator
--------------------------------------------------------------------------
Interpolator = {}
last = {}
function Interpolator.Reset(playbackID)
	if not last[playbackID] then last[playbackID] = {} end
	last[playbackID].from = nil
	last[playbackID].to = nil
end

function Interpolator.SetPoints(playbackID, from, to)
	if not last[playbackID] then last[playbackID] = {} end
	last[playbackID].from = from
	last[playbackID].to = to
end

function Interpolator.Update(playbackID, ticks, vehicle)
	if not isElement(vehicle) then return end
	if not last[playbackID] then last[playbackID] = {} end
	if not last[playbackID].from or not last[playbackID].to then return end
	local z, rX, rY, rZ
	local alpha = math.unlerp(last[playbackID].from.t, last[playbackID].to.t, ticks)
	z = math.lerp(last[playbackID].from.z, last[playbackID].to.z, alpha)
	rX = math.lerprot(last[playbackID].from.rX, last[playbackID].to.rX, alpha)
	rY = math.lerprot(last[playbackID].from.rY, last[playbackID].to.rY, alpha)
	rZ = math.lerprot(last[playbackID].from.rZ, last[playbackID].to.rZ, alpha)
	local ox, oy, oz = getElementPosition(vehicle)
	setElementPosition(vehicle, ox, oy, math.max(oz, z))
	setElementRotation(vehicle, rX, rY, rZ)
end

--------------------------------------------------------------------------
-- Error Compensator
--------------------------------------------------------------------------
ErrorCompensator = {}
error2 = {}
function ErrorCompensator.handleNewPosition(playbackID, vehicle, x, y, z, period)
	if not isElement(vehicle) then return end
	if not error2[playbackID] then
		error2[playbackID] = {
			timeEnd = 0
		}
	end

	local vx, vy, vz = getElementPosition(vehicle)
	local dist = getDistanceBetweenPoints3D(x, y, z, vx, vy, vz)
	if dist > 5 or not period then
		setElementPosition(vehicle, x, y, z)
		error2[playbackID].x = 0
		error2[playbackID].y = 0
		error2[playbackID].z = 0
		error2[playbackID].timeStart = 0
		error2[playbackID].timeEnd = 0
		error2[playbackID].fLastAlpha = 0
	else
		error2[playbackID].x = x - vx
		error2[playbackID].y = y - vy
		error2[playbackID].z = z - vz
		error2[playbackID].timeStart = getTickCount()
		error2[playbackID].timeEnd = error2[playbackID].timeStart + period * 1.0
		error2[playbackID].fLastAlpha = 0
	end
end

function ErrorCompensator.updatePosition(playbackID, vehicle)
	if not isElement(vehicle) then return end
	if not error2[playbackID] then
		error2[playbackID] = {
			timeEnd = 0
		}
	end

	if error2[playbackID].timeEnd == 0 then return end
	local vx, vy, vz = getElementPosition(vehicle)
	local fAlpha = math.unlerp(error2[playbackID].timeStart, error2[playbackID].timeEnd, getTickCount())
	fAlpha = math.clamp(0.0, fAlpha, 1.5)
	if fAlpha == 1.5 then
		error2[playbackID].timeEnd = 0
		return
	end
	local fCurrentAlpha = fAlpha - error2[playbackID].fLastAlpha
	error2[playbackID].fLastAlpha = fAlpha
	local nx = vx + error2[playbackID].x * fCurrentAlpha
	local ny = vy + error2[playbackID].y * fCurrentAlpha
	local nz = vz + error2[playbackID].z * fCurrentAlpha
	setElementPosition(vehicle, nx, ny, nz)
end

--------------------------------------------------------------------------
-- Update admin changing options
--------------------------------------------------------------------------
function GhostPlayback:onUpdateOptions()
	if isElement(self.vehicle) and isElement(self.ped) then
		setElementAlpha(self.vehicle, g_GameOptions.alphavalue)
		setElementAlpha(self.ped, g_GameOptions.alphavalue)
	end
end

--------------------------------------------------------------------------
-- Fade out ghost at end of race
--------------------------------------------------------------------------
addEventHandler('onClientPreRender', root, function()
	if playback and playback.fadeoutStart and isElement(playback.vehicle) and isElement(playback.ped) then
		playback:updateFadeout()
	end
end)

function GhostPlayback:updateFadeout()
	local alpha = math.unlerp(self.fadeoutStart + 2000, self.fadeoutStart + 500, getTickCount())
	if alpha > -1 and alpha < 1 then
		alpha = math.clamp(0, alpha, 1)
		setElementAlpha(self.vehicle, alpha * g_GameOptions.alphavalue)
		setElementAlpha(self.ped, alpha * g_GameOptions.alphavalue)
	end
end

--------------------------------------------------------------------------
-- Counter side effects of having collisions disabled
--------------------------------------------------------------------------
addEventHandler('onClientPreRender', root, function()
	if playback and playback.disableCollision and isElement(playback.vehicle) and isElement(playback.ped) then
		playback:disabledCollisionTick()
	end
end)

local dampCurve = {{0, 1}, {200, 1}, {15000, 0}}
function GhostPlayback:disabledCollisionTick()
	setVehicleDamageProof(self.vehicle, true)
	setElementCollisionsEnabled(self.ped, false)
	setElementCollisionsEnabled(self.vehicle, false)
	local timeSincePos = getTickCount() - (self.lastData.time or 0)
	local damp = math.evalCurve(dampCurve, timeSincePos)
	local vx, vy, vz = getElementVelocity(self.vehicle)
	if vz < -0.01 then
		damp = 1
		self.lastData.time = getTickCount()
	end

	vz = self.lastData.vZ or vz
	vx = vx * 0.999 * damp
	vy = vy * 0.999 * damp
	vz = vz * damp
	if vz > 0 then vz = vz * 0.999 end
	if vz > 0 and getDistanceBetweenPoints2D(0, 0, vx, vy) < 0.001 then vz = 0 end
	if self.lastData.vZ then self.lastData.vZ = vz end
	setElementVelocity(self.vehicle, vx, vy, vz)

	local ax, ay, az = getElementAngularVelocity(self.vehicle)
	local angvel = getDistanceBetweenPoints3D(0, 0, 0, ax, ay, az)
	if angvel > 0.1 then
		ax = ax / 2
		ay = ay / 2
		az = az / 2
		setElementAngularVelocity(self.vehicle, ax, ay, az)
	end
end
