-- rostreet Kill Farm | Made By Therageisbest
-- Rayfield UI Kill Script with Kill All Toggle, Continuous Multi-Target Loop, Auto-Equip,
-- Back-Step Movement, Target ESP (Name + Stud Distance), Built-In Inventory ESP,
-- Distance Readouts in Target Selector, Unselect All Targets Button, Proximity Auto-Click,
-- Low-Health E Spam, Under-Map Teleport Recovery, 8s Air-to-Ground Snap, 2s Post-Kill Reset,
-- Reliable Post-Death Auto-Restart (4s), Anti-Sit, and Noclip

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

-- Load Rayfield UI Library
local Rayfield = loadstring(game:HttpGet("https://sirius.menu/rayfield"))()

local Window = Rayfield:CreateWindow({
	Name = "rostreet Kill Farm",
	Icon = 0,
	LoadingTitle = "rostreet Kill Farm",
	LoadingSubtitle = "Made By Therageisbest",
	Theme = "Default",
	DisableRayfieldPrompts = false,
	DisableBuildWarnings = false,
	ConfigurationSaving = {
		Enabled = false,
		FolderName = nil,
		FileName = "rostreetKillFarmConfig"
	},
	Discord = {
		Enabled = false,
		Invite = "noinvitelink",
		RememberJoins = true
	},
	KeySystem = false
})

local MainTab = Window:CreateTab("Main", 4483362458)
MainTab:CreateSection("Made By Therageisbest")
MainTab:CreateSection("Target Loop & Kill")

-- Configuration
local STEP_DISTANCE = 3             -- Fixed studs per step
local STEP_INTERVAL = 0.1           -- Seconds per step
local BACK_OFFSET = 2.5             -- Studs behind target's back
local PUNCH_RANGE = 6.5             -- Distance threshold to start punching
local LOW_HP_PERCENT = 10           -- Health percentage threshold (<= 10%) to spam E
local IN_AIR_LIMIT = 8              -- Seconds allowed in the air before moving down near ground
local HIGH_AIR_THRESHOLD = 8        -- Studs above ground considered "in the air"
local GROUND_HOVER_OFFSET = 2.5     -- Studs above ground when brought down near ground
local MIN_GROUND_CLEARANCE = 2.5    -- Minimum studs kept above ground
local SAFE_TELEPORT_OFFSET = 4.5    -- Studs above surface when teleported back up from under the map
local POST_KILL_RESET_DELAY = 2     -- Seconds after killing target before resetting character
local RESPAWN_RESTART_DELAY = 4     -- Seconds after death before restarting active farm

-- State variables
local SelectedTargets = {}          -- Manually selected target names (used when Kill All is OFF)
local ActiveQueue = {}              -- Current rotation queue
local CurrentTargetName = nil
local KillAutoFarmEnabled = false   -- Whether Kill AutoFarm toggle is ON
local KillAllEnabled = false        -- Whether Kill All toggle is ON
local KillLoopActive = false        -- Whether movement/attack loops are currently running
local AntiSitEnabled = true
local NoclipEnabled = true

local MoveThread = nil
local AutoClickThread = nil
local SpamEThread = nil
local PostKillResetThread = nil
local RespawnRestartThread = nil
local NoclipConnection = nil
local SitConnection = nil
local DiedConnection = nil
local CharacterAddedConnection = nil
local UnderMapGuardConnection = nil
local EspRenderConnection = nil

local AirTimer = 0
local LastAirCheckTime = os.clock()
local LastSafeSurfacePos = nil

-- Target ESP + Inventory ESP UI objects
local EspBillboard = nil
local EspNameDistanceLabel = nil
local EspInventoryLabel = nil

local function isAnyFarmEnabled()
	return KillAutoFarmEnabled or KillAllEnabled
end

-- Helper: Get LocalPlayer Character, HumanoidRootPart, and Humanoid
local function getLocalRoot()
	local char = LocalPlayer.Character
	if not char then return nil, nil, nil end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	return hrp, hum, char
end

-- Helper: Get Target Character, Root, Humanoid, and Player instance
local function getTargetRoot(targetName)
	if not targetName then return nil, nil, nil, nil end
	local targetPlr = Players:FindFirstChild(targetName)
	local targetChar = targetPlr and targetPlr.Character or Workspace:FindFirstChild(targetName)
	if not targetChar then return nil, nil, nil, targetPlr end
	local root = targetChar:FindFirstChild("HumanoidRootPart") or targetChar:FindFirstChild("Torso") or targetChar:FindFirstChild("UpperTorso")
	local hum = targetChar:FindFirstChildOfClass("Humanoid")
	return root, hum, targetChar, targetPlr
end

-- Helper: Get formatted stud distance from LocalPlayer to another player
local function getStudDistanceToPlayer(plr)
	local hrp = getLocalRoot()
	local char = plr and plr.Character
	local root = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso") or char:FindFirstChild("UpperTorso"))
	if hrp and root then
		return (hrp.Position - root.Position).Magnitude
	end
	return nil
end

-- Helper: Build dropdown options with stud distance for each player
local function getPlayerOptionsWithDistance()
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			local dist = getStudDistanceToPlayer(plr)
			if dist then
				table.insert(list, {
					Name = plr.Name,
					Label = string.format("%s [%.1f studs]", plr.Name, dist)
				})
			else
				table.insert(list, {
					Name = plr.Name,
					Label = string.format("%s [? studs]", plr.Name)
				})
			end
		end
	end
	table.sort(list, function(a, b)
		return a.Name < b.Name
	end)

	local labels = {}
	for _, item in ipairs(list) do
		table.insert(labels, item.Label)
	end
	return labels
end

-- Helper: Extract clean player name from a dropdown option label
local function extractPlayerNameFromOption(optionText)
	if type(optionText) ~= "string" then return nil end
	local clean = optionText:match("^(.-)%s*%[.-%]$")
	if clean and clean ~= "" then
		return clean
	end
	return optionText
end

-- Helper: Collect items from target's Backpack and Character for Inventory ESP
local function getTargetInventoryText(targetName)
	if not targetName then return "Inv: None" end
	local targetPlr = Players:FindFirstChild(targetName)
	local targetChar = targetPlr and targetPlr.Character or Workspace:FindFirstChild(targetName)
	local backpack = targetPlr and targetPlr:FindFirstChild("Backpack")

	local counts = {}
	local order = {}

	local function addItem(item)
		if item and item:IsA("Tool") then
			local itemName = item.Name
			if not counts[itemName] then
				counts[itemName] = 1
				table.insert(order, itemName)
			else
				counts[itemName] += 1
			end
		end
	end

	if backpack then
		for _, child in ipairs(backpack:GetChildren()) do
			addItem(child)
		end
	end

	if targetChar then
		for _, child in ipairs(targetChar:GetChildren()) do
			addItem(child)
		end
	end

	if #order == 0 then
		return "Inv: Empty"
	end

	local formatted = {}
	for _, name in ipairs(order) do
		if counts[name] > 1 then
			table.insert(formatted, string.format("%s x%d", name, counts[name]))
		else
			table.insert(formatted, name)
		end
	end

	return "Inv: " .. table.concat(formatted, ", ")
end

-- Helper: Destroy Target & Inventory ESP
local function clearTargetEsp()
	if EspRenderConnection then
		EspRenderConnection:Disconnect()
		EspRenderConnection = nil
	end
	if EspBillboard then
		EspBillboard:Destroy()
		EspBillboard = nil
	end
	EspNameDistanceLabel = nil
	EspInventoryLabel = nil
end

-- Helper: Ensure Target ESP + Inventory ESP BillboardGui exists and is attached to targetChar
local function ensureTargetEsp(targetChar)
	local adorneePart = targetChar and (targetChar:FindFirstChild("Head") or targetChar:FindFirstChild("HumanoidRootPart"))
	if not adorneePart then return end

	if not EspBillboard or not EspBillboard.Parent then
		if EspBillboard then
			pcall(function() EspBillboard:Destroy() end)
		end

		local billboard = Instance.new("BillboardGui")
		billboard.Name = "rostreetTargetInventoryEsp"
		billboard.AlwaysOnTop = true
		billboard.Size = UDim2.new(0, 280, 0, 72)
		billboard.StudsOffset = Vector3.new(0, 3.2, 0)
		billboard.MaxDistance = 100000

		local nameDistLabel = Instance.new("TextLabel")
		nameDistLabel.Name = "NameDistanceLabel"
		nameDistLabel.Size = UDim2.new(1, 0, 0.45, 0)
		nameDistLabel.Position = UDim2.new(0, 0, 0, 0)
		nameDistLabel.BackgroundTransparency = 1
		nameDistLabel.TextColor3 = Color3.fromRGB(255, 75, 75)
		nameDistLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
		nameDistLabel.TextStrokeTransparency = 0
		nameDistLabel.Font = Enum.Font.GothamBold
		nameDistLabel.TextSize = 15
		nameDistLabel.Text = ""
		nameDistLabel.Parent = billboard

		local invLabel = Instance.new("TextLabel")
		invLabel.Name = "InventoryLabel"
		invLabel.Size = UDim2.new(1, 0, 0.55, 0)
		invLabel.Position = UDim2.new(0, 0, 0.45, 0)
		invLabel.BackgroundTransparency = 1
		invLabel.TextColor3 = Color3.fromRGB(255, 235, 130)
		invLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
		invLabel.TextStrokeTransparency = 0
		invLabel.Font = Enum.Font.GothamSemibold
		invLabel.TextSize = 13
		invLabel.TextWrapped = true
		invLabel.Text = ""
		invLabel.Parent = billboard

		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		billboard.Parent = playerGui or game:GetService("CoreGui")

		EspBillboard = billboard
		EspNameDistanceLabel = nameDistLabel
		EspInventoryLabel = invLabel
	end

	if EspBillboard.Adornee ~= adorneePart then
		EspBillboard.Adornee = adorneePart
	end
	EspBillboard.Enabled = isAnyFarmEnabled()
end

-- Helper: Start / Update Target ESP + Inventory ESP loop (auto-activates when any farm is active)
local function setTargetEspActive(active)
	if not active then
		clearTargetEsp()
		return
	end

	if EspRenderConnection then
		EspRenderConnection:Disconnect()
		EspRenderConnection = nil
	end

	EspRenderConnection = RunService.RenderStepped:Connect(function()
		if not isAnyFarmEnabled() or not CurrentTargetName then
			if EspBillboard then
				EspBillboard.Enabled = false
			end
			return
		end

		local targetRoot, targetHum, targetChar = getTargetRoot(CurrentTargetName)
		if not targetRoot or not targetHum or targetHum.Health <= 0 or not targetChar then
			if EspBillboard then
				EspBillboard.Enabled = false
			end
			return
		end

		ensureTargetEsp(targetChar)

		if EspBillboard and EspNameDistanceLabel and EspInventoryLabel then
			EspBillboard.Enabled = true
			local hrp = getLocalRoot()
			local distText = "?"
			if hrp then
				local studs = (hrp.Position - targetRoot.Position).Magnitude
				distText = string.format("%.1f studs", studs)
			end
			EspNameDistanceLabel.Text = string.format("%s [%s]", CurrentTargetName, distText)
			EspInventoryLabel.Text = getTargetInventoryText(CurrentTargetName)
		end
	end)
end

-- Helper: Get source list of targets (all other players if Kill All is ON, otherwise SelectedTargets)
local function getDesiredTargetList()
	if KillAllEnabled then
		local allOthers = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= LocalPlayer then
				table.insert(allOthers, plr.Name)
			end
		end
		table.sort(allOthers)
		return allOthers
	end

	local validSelected = {}
	for _, name in ipairs(SelectedTargets) do
		if Players:FindFirstChild(name) then
			table.insert(validSelected, name)
		end
	end
	return validSelected
end

-- Helper: Build RaycastParams ignoring all player characters
local function getMapRaycastParams()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignoreList = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(ignoreList, plr.Character)
		end
	end
	params.FilterDescendantsInstances = ignoreList
	return params
end

-- Helper: Find the ground Y directly below `pos` (from slightly above `pos.Y`)
local function findGroundBelowY(pos)
	local rayOrigin = Vector3.new(pos.X, pos.Y + 2, pos.Z)
	local rayDirection = Vector3.new(0, -1000, 0)
	local result = Workspace:Raycast(rayOrigin, rayDirection, getMapRaycastParams())
	if result then
		return result.Position.Y
	end
	return nil
end

-- Helper: Find the map surface Y at (x, z) by raycasting from high above (used when under the map)
local function findSurfaceAboveOrAtXZ(x, z, referenceY)
	local startY = math.max((referenceY or 0) + 400, 500)
	local rayOrigin = Vector3.new(x, startY, z)
	local rayDirection = Vector3.new(0, -1500, 0)
	local result = Workspace:Raycast(rayOrigin, rayDirection, getMapRaycastParams())
	if result then
		return result.Position.Y
	end
	return nil
end

-- Helper: Prevent going under the map surface
local function clampAboveGround(pos, currentHrpPos)
	local voidFloor = (Workspace.FallenPartsDestroyHeight or -500) + 15
	local groundY = findGroundBelowY(pos)

	if not groundY then
		groundY = findSurfaceAboveOrAtXZ(pos.X, pos.Z, currentHrpPos and currentHrpPos.Y or pos.Y)
	end

	local safeY = pos.Y
	if groundY then
		local minAllowedY = groundY + MIN_GROUND_CLEARANCE
		if safeY < minAllowedY then
			safeY = minAllowedY
		end
	end

	if safeY < voidFloor then
		safeY = voidFloor
	end

	return Vector3.new(pos.X, safeY, pos.Z)
end

-- Helper: Check if a target is currently under the map / in the void
local function isTargetUnderMap(targetRoot)
	if not targetRoot then return true end
	local pos = targetRoot.Position
	local voidFloor = (Workspace.FallenPartsDestroyHeight or -500) + 15
	if pos.Y <= voidFloor then
		return true
	end

	local groundBelow = findGroundBelowY(pos)
	if not groundBelow then
		local surfaceY = findSurfaceAboveOrAtXZ(pos.X, pos.Z, pos.Y)
		if surfaceY and pos.Y < (surfaceY - 3) then
			return true
		end
	end
	return false
end

-- Helper: Continuous Under-Map Guard (teleports you back up above the map if you go under)
local function startUnderMapGuard()
	if UnderMapGuardConnection then
		UnderMapGuardConnection:Disconnect()
		UnderMapGuardConnection = nil
	end

	UnderMapGuardConnection = RunService.Heartbeat:Connect(function()
		local hrp, hum = getLocalRoot()
		if not hrp or not hum or hum.Health <= 0 then return end

		local pos = hrp.Position
		local voidFloor = (Workspace.FallenPartsDestroyHeight or -500) + 20
		local groundBelow = findGroundBelowY(pos)

		if groundBelow and pos.Y >= (groundBelow + 1.5) and pos.Y > voidFloor then
			LastSafeSurfacePos = Vector3.new(pos.X, groundBelow + SAFE_TELEPORT_OFFSET, pos.Z)
			return
		end

		local surfaceY = findSurfaceAboveOrAtXZ(pos.X, pos.Z, pos.Y)
		if surfaceY and pos.Y < (surfaceY - 1.5) then
			local teleportPos = Vector3.new(pos.X, surfaceY + SAFE_TELEPORT_OFFSET, pos.Z)
			hrp.CFrame = CFrame.new(teleportPos) * hrp.CFrame.Rotation
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			AirTimer = 0
		elseif pos.Y <= voidFloor then
			local fallbackPos = LastSafeSurfacePos or Vector3.new(pos.X, math.max(50, voidFloor + 60), pos.Z)
			hrp.CFrame = CFrame.new(fallbackPos) * hrp.CFrame.Rotation
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			AirTimer = 0
		end
	end)
end

-- Helper: Rebuild active queue from desired targets (preserving order)
local function rebuildActiveQueue()
	local desired = getDesiredTargetList()
	ActiveQueue = {}
	for _, name in ipairs(desired) do
		if Players:FindFirstChild(name) then
			table.insert(ActiveQueue, name)
		end
	end
end

-- Helper: Rotate finished target to the back and pick next alive target above the map
local function getNextLoopTarget(previousName)
	local desired = getDesiredTargetList()

	if #ActiveQueue == 0 then
		rebuildActiveQueue()
	else
		-- Sync any newly joined players in Kill All mode or removed players
		local validQueue = {}
		for _, name in ipairs(ActiveQueue) do
			if table.find(desired, name) and Players:FindFirstChild(name) then
				table.insert(validQueue, name)
			end
		end
		for _, name in ipairs(desired) do
			if not table.find(validQueue, name) then
				table.insert(validQueue, name)
			end
		end
		ActiveQueue = validQueue
	end

	if previousName and table.find(desired, previousName) then
		for i = #ActiveQueue, 1, -1 do
			if ActiveQueue[i] == previousName then
				table.remove(ActiveQueue, i)
			end
		end
		if Players:FindFirstChild(previousName) then
			table.insert(ActiveQueue, previousName)
		end
	end

	local attempts = 0
	local maxAttempts = math.max(#ActiveQueue * 2, 1)

	while #ActiveQueue > 0 and attempts < maxAttempts do
		attempts += 1
		local candidate = ActiveQueue[1]
		table.remove(ActiveQueue, 1)

		local plr = Players:FindFirstChild(candidate)
		if plr then
			table.insert(ActiveQueue, candidate)
			local root, hum = getTargetRoot(candidate)
			if root and hum and hum.Health > 0 and not isTargetUnderMap(root) then
				return candidate
			end
		end
	end

	return nil
end

-- Helper: If in the air for more than 8 seconds, move down near the ground below
local function enforceAirTimeLimit(hrp, desiredPos)
	local now = os.clock()
	local dt = math.clamp(now - LastAirCheckTime, 0, 1)
	LastAirCheckTime = now

	local groundY = findGroundBelowY(desiredPos)
	if not groundY then
		groundY = findGroundBelowY(hrp.Position)
	end

	if groundY then
		local heightAboveGround = desiredPos.Y - groundY
		if heightAboveGround > HIGH_AIR_THRESHOLD then
			AirTimer += dt
			if AirTimer >= IN_AIR_LIMIT then
				local targetGroundY = groundY + GROUND_HOVER_OFFSET
				local newY = desiredPos.Y > targetGroundY
					and math.max(targetGroundY, desiredPos.Y - (STEP_DISTANCE * 2))
					or targetGroundY
				if newY <= targetGroundY + 0.2 then
					AirTimer = 0
				end
				return Vector3.new(desiredPos.X, newY, desiredPos.Z)
			end
		else
			AirTimer = 0
		end
	else
		AirTimer = 0
	end

	return desiredPos
end

-- Helper: Calculate position directly behind target's back
local function getBehindTargetPosition(targetRoot)
	local backDirection = -targetRoot.CFrame.LookVector
	local flatBack = Vector3.new(backDirection.X, 0, backDirection.Z)
	if flatBack.Magnitude < 0.001 then
		flatBack = Vector3.new(0, 0, 1)
	else
		flatBack = flatBack.Unit
	end
	return targetRoot.Position + (flatBack * BACK_OFFSET)
end

-- Helper: Apply requested attributes & equip the Melee item
local function equipMeleeItem()
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not hum or hum.Health <= 0 then return false end

	local meleeItem = Workspace:FindFirstChild("KRKFWBNGBW") and Workspace.KRKFWBNGBW:FindFirstChild("Melee")
	if not meleeItem then
		meleeItem = LocalPlayer:FindFirstChild("Backpack") and LocalPlayer.Backpack:FindFirstChild("Melee")
			or char:FindFirstChild("Melee")
			or Workspace:FindFirstChild("Melee", true)
	end

	if not meleeItem then
		return false
	end

	pcall(function()
		meleeItem:SetAttribute("Type", "Melee")
		meleeItem:SetAttribute("Combo1", "RightHand")
		meleeItem:SetAttribute("Combo2", "LeftHand")
		meleeItem:SetAttribute("Combo3", "RightFoot")
		meleeItem:SetAttribute("NoObject", true)
	end)

	if meleeItem:IsA("Tool") then
		if meleeItem.Parent ~= char and meleeItem.Parent ~= LocalPlayer:FindFirstChild("Backpack") then
			pcall(function()
				meleeItem.Parent = LocalPlayer:FindFirstChild("Backpack")
			end)
		end
		if meleeItem.Parent ~= char then
			pcall(function()
				hum:EquipTool(meleeItem)
			end)
		end
	elseif meleeItem:IsA("BasePart") or meleeItem:IsA("Model") then
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp then
			pcall(function()
				meleeItem.Parent = char
				if meleeItem:IsA("BasePart") then
					meleeItem.CFrame = hrp.CFrame * CFrame.new(1.5, 0, -1.5)
				elseif meleeItem:IsA("Model") and meleeItem.PrimaryPart then
					meleeItem:PivotTo(hrp.CFrame * CFrame.new(1.5, 0, -1.5))
				end
			end)
		end
	end

	return true
end

-- Helper: Click in the exact center of the screen
local function clickScreenCenter()
	local camera = Workspace.CurrentCamera
	if not camera then return end

	local viewportSize = camera.ViewportSize
	local centerX = math.floor(viewportSize.X / 2)
	local centerY = math.floor(viewportSize.Y / 2)

	pcall(function()
		VirtualInputManager:SendMouseButtonEvent(centerX, centerY, 0, true, game, 1)
		task.wait(0.02)
		VirtualInputManager:SendMouseButtonEvent(centerX, centerY, 0, false, game, 1)
	end)
end

-- Helper: Press the E key once
local function pressKeyE()
	pcall(function()
		VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.E, false, game)
		task.wait(0.02)
		VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.E, false, game)
	end)
end

-- Helper: Check if player is within punching range of current target
local function isNearTarget()
	if not CurrentTargetName then return false end
	local hrp, hum = getLocalRoot()
	if not hrp or not hum or hum.Health <= 0 then return false end
	local targetRoot, targetHum = getTargetRoot(CurrentTargetName)
	if not targetRoot or not targetHum or targetHum.Health <= 0 then
		return false
	end
	local distance = (hrp.Position - targetRoot.Position).Magnitude
	return distance <= PUNCH_RANGE
end

-- Helper: Check if current target's health is <= 10% (and alive)
local function isTargetLowHealth()
	if not CurrentTargetName then return false end
	local _, targetHum = getTargetRoot(CurrentTargetName)
	if not targetHum or targetHum.Health <= 0 or targetHum.MaxHealth <= 0 then
		return false
	end
	local hpPercent = (targetHum.Health / targetHum.MaxHealth) * 100
	return hpPercent <= LOW_HP_PERCENT
end

-- Noclip System
local function setNoclip(state)
	NoclipEnabled = state
	if NoclipConnection then
		NoclipConnection:Disconnect()
		NoclipConnection = nil
	end

	if state then
		NoclipConnection = RunService.Stepped:Connect(function()
			local char = LocalPlayer.Character
			if not char then return end
			for _, part in ipairs(char:GetDescendants()) do
				if part:IsA("BasePart") then
					part.CanCollide = false
				end
			end
		end)
	else
		local char = LocalPlayer.Character
		if char then
			for _, part in ipairs(char:GetDescendants()) do
				if part:IsA("BasePart") then
					part.CanCollide = true
				end
			end
		end
	end
end

-- Anti-Sit System
local function bindHumanoidAntiSit(hum)
	if SitConnection then
		SitConnection:Disconnect()
		SitConnection = nil
	end
	if not hum or not AntiSitEnabled then return end

	hum:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
	if hum.Sit then
		hum.Sit = false
	end

	SitConnection = hum:GetPropertyChangedSignal("Sit"):Connect(function()
		if AntiSitEnabled and hum.Sit then
			hum.Sit = false
			hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end)
end

local function setAntiSit(state)
	AntiSitEnabled = state
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum:SetStateEnabled(Enum.HumanoidStateType.Seated, not state)
		if state then
			bindHumanoidAntiSit(hum)
		elseif SitConnection then
			SitConnection:Disconnect()
			SitConnection = nil
		end
	end
end

-- Reset LocalPlayer character cleanly
local function resetLocalCharacter()
	local char = LocalPlayer.Character
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		hum.Health = 0
	else
		char:BreakJoints()
	end
end

-- Stop active kill loops (keepFarmStates preserves KillAutoFarmEnabled/KillAllEnabled for death auto-restart)
local function stopKillLoops(keepFarmStates)
	KillLoopActive = false
	CurrentTargetName = nil
	AirTimer = 0
	if PostKillResetThread then
		task.cancel(PostKillResetThread)
		PostKillResetThread = nil
	end
	if not keepFarmStates then
		KillAutoFarmEnabled = false
		KillAllEnabled = false
		setTargetEspActive(false)
		if RespawnRestartThread then
			task.cancel(RespawnRestartThread)
			RespawnRestartThread = nil
		end
	end
	if MoveThread then
		task.cancel(MoveThread)
		MoveThread = nil
	end
	if AutoClickThread then
		task.cancel(AutoClickThread)
		AutoClickThread = nil
	end
	if SpamEThread then
		task.cancel(SpamEThread)
		SpamEThread = nil
	end
end

-- Trigger reset 2 seconds after killing target (which then fires Died -> 4s restart)
local function triggerPostKillReset(killedTargetName)
	local desired = getDesiredTargetList()
	if killedTargetName and table.find(desired, killedTargetName) then
		for i = #ActiveQueue, 1, -1 do
			if ActiveQueue[i] == killedTargetName then
				table.remove(ActiveQueue, i)
			end
		end
		if Players:FindFirstChild(killedTargetName) then
			table.insert(ActiveQueue, killedTargetName)
		end
	end

	stopKillLoops(true)
	if not isAnyFarmEnabled() then
		setTargetEspActive(false)
		return
	end

	PostKillResetThread = task.spawn(function()
		task.wait(POST_KILL_RESET_DELAY)
		PostKillResetThread = nil
		if isAnyFarmEnabled() then
			resetLocalCharacter()
		end
	end)
end

-- Start Kill / Kill All sequence continuously
local function startKillSequence()
	stopKillLoops(true)

	if not isAnyFarmEnabled() then
		setTargetEspActive(false)
		return
	end

	local desired = getDesiredTargetList()
	if #desired == 0 then
		Rayfield:Notify({
			Title = "rostreet Kill Farm",
			Content = KillAllEnabled and "No other players in server right now." or "Select one or more targets first.",
			Duration = 3
		})
		return
	end

	rebuildActiveQueue()
	local firstTarget = getNextLoopTarget(nil)
	CurrentTargetName = firstTarget
	KillLoopActive = true
	AirTimer = 0
	LastAirCheckTime = os.clock()

	setTargetEspActive(true)
	equipMeleeItem()

	-- 1. Move STEP_DISTANCE studs per STEP_INTERVAL sec towards back of current target
	MoveThread = task.spawn(function()
		while isAnyFarmEnabled() and KillLoopActive do
			local hrp, hum, char = getLocalRoot()
			if hrp and hum and hum.Health > 0 then
				if not CurrentTargetName then
					CurrentTargetName = getNextLoopTarget(nil)
					if CurrentTargetName then
						equipMeleeItem()
					end
				end

				if CurrentTargetName then
					local targetPlr = Players:FindFirstChild(CurrentTargetName)
					local targetRoot, targetHum = getTargetRoot(CurrentTargetName)

					-- Target was killed (health <= 0)
					if targetPlr and targetHum and targetHum.Health <= 0 then
						local killedName = CurrentTargetName
						triggerPostKillReset(killedName)
						break
					end

					-- Target disconnected/left or fell under the map -> switch to next safe target in queue
					if not targetPlr or (targetRoot and isTargetUnderMap(targetRoot)) then
						CurrentTargetName = getNextLoopTarget(CurrentTargetName)
						if CurrentTargetName then
							equipMeleeItem()
						end
						targetRoot, targetHum = getTargetRoot(CurrentTargetName)
					end

					if targetRoot and targetHum and targetHum.Health > 0 and not isTargetUnderMap(targetRoot) then
						local toolInHand = char and char:FindFirstChild("Melee")
						if not toolInHand then
							equipMeleeItem()
						end

						local backPos = getBehindTargetPosition(targetRoot)
						backPos = clampAboveGround(backPos, hrp.Position)

						local currentPos = hrp.Position
						local delta = backPos - currentPos
						local distance = delta.Magnitude

						local nextPos
						if distance > 0.1 then
							local stepSize = math.min(STEP_DISTANCE, distance)
							local direction = delta.Unit
							nextPos = currentPos + direction * stepSize
						else
							nextPos = backPos
						end

						nextPos = enforceAirTimeLimit(hrp, nextPos)
						nextPos = clampAboveGround(nextPos, hrp.Position)

						hrp.CFrame = CFrame.lookAt(nextPos, Vector3.new(targetRoot.Position.X, nextPos.Y, targetRoot.Position.Z))
						hrp.AssemblyLinearVelocity = Vector3.zero
						hrp.AssemblyAngularVelocity = Vector3.zero
					end
				end
			end

			task.wait(STEP_INTERVAL)
		end

		KillLoopActive = false
	end)

	-- 2. Auto-click center of screen when near current target
	AutoClickThread = task.spawn(function()
		while isAnyFarmEnabled() and KillLoopActive do
			if isNearTarget() then
				clickScreenCenter()
			end
			task.wait(0.08)
		end
	end)

	-- 3. Spam press E when current target's health is <= 10% while still auto-clicking
	SpamEThread = task.spawn(function()
		while isAnyFarmEnabled() and KillLoopActive do
			if isTargetLowHealth() then
				pressKeyE()
			end
			task.wait(0.07)
		end
	end)
end

-- Schedule auto-restart 4 seconds after death whenever Kill AutoFarm or Kill All is enabled
local function scheduleRespawnRestart()
	stopKillLoops(true)
	if not isAnyFarmEnabled() then
		setTargetEspActive(false)
		return
	end

	if RespawnRestartThread then
		task.cancel(RespawnRestartThread)
		RespawnRestartThread = nil
	end

	RespawnRestartThread = task.spawn(function()
		task.wait(RESPAWN_RESTART_DELAY)
		RespawnRestartThread = nil
		if not isAnyFarmEnabled() then return end

		local hrp, hum = getLocalRoot()
		if not hrp or not hum or hum.Health <= 0 then
			local newChar = LocalPlayer.CharacterAdded:Wait()
			if newChar then
				newChar:WaitForChild("HumanoidRootPart", 10)
				newChar:WaitForChild("Humanoid", 10)
			end
		end

		-- Ensure Anti-Sit and Noclip are active on the new character
		if AntiSitEnabled then
			setAntiSit(true)
		end
		if NoclipEnabled then
			setNoclip(true)
		end

		if isAnyFarmEnabled() then
			startKillSequence()
		end
	end)
end

local function bindLocalCharacterDeath(char)
	if DiedConnection then
		DiedConnection:Disconnect()
		DiedConnection = nil
	end
	if not char then return end
	local hum = char:WaitForChild("Humanoid", 10)
	if hum then
		DiedConnection = hum.Died:Connect(function()
			if isAnyFarmEnabled() then
				scheduleRespawnRestart()
			end
		end)
	end
end

-- Multi-Select Target Dropdown showing distance in studs for each player
local TargetDropdown = MainTab:CreateDropdown({
	Name = "Select Targets (Studs Shown)",
	Options = getPlayerOptionsWithDistance(),
	CurrentOption = {},
	MultipleOptions = true,
	Flag = "TargetDropdown",
	Callback = function(Options)
		SelectedTargets = {}
		if Options then
			for _, label in ipairs(Options) do
				local cleanName = extractPlayerNameFromOption(label)
				if cleanName and Players:FindFirstChild(cleanName) then
					table.insert(SelectedTargets, cleanName)
				end
			end
		end
		rebuildActiveQueue()
		if isAnyFarmEnabled() and not KillAllEnabled and KillLoopActive then
			if #SelectedTargets == 0 then
				stopKillLoops(true)
			elseif CurrentTargetName and not table.find(SelectedTargets, CurrentTargetName) then
				CurrentTargetName = getNextLoopTarget(nil)
			end
		end
	end,
})

local function refreshTargetDropdownWithDistances()
	local options = getPlayerOptionsWithDistance()
	TargetDropdown:Refresh(options, true)
	local filtered = {}
	for _, name in ipairs(SelectedTargets) do
		if Players:FindFirstChild(name) then
			table.insert(filtered, name)
		end
	end
	SelectedTargets = filtered
	rebuildActiveQueue()
end

MainTab:CreateButton({
	Name = "Refresh Target List & Distances",
	Callback = function()
		refreshTargetDropdownWithDistances()
	end,
})

MainTab:CreateButton({
	Name = "Unselect All Targets",
	Callback = function()
		SelectedTargets = {}
		ActiveQueue = {}
		CurrentTargetName = nil
		if not KillAllEnabled then
			stopKillLoops(true)
			setTargetEspActive(false)
		end
		pcall(function()
			TargetDropdown:Set({})
		end)
		refreshTargetDropdownWithDistances()
	end,
})

-- Periodically update player distances in the dropdown
task.spawn(function()
	while true do
		task.wait(2.5)
		pcall(function()
			local options = getPlayerOptionsWithDistance()
			TargetDropdown:Refresh(options, true)
		end)
	end
end)

-- Kill AutoFarm Toggle (targets selected players continuously & auto-enables ESP)
MainTab:CreateToggle({
	Name = "Kill AutoFarm",
	CurrentValue = false,
	Flag = "KillToggle",
	Callback = function(Value)
		KillAutoFarmEnabled = Value
		if isAnyFarmEnabled() then
			setTargetEspActive(true)
			if not KillLoopActive and not RespawnRestartThread and not PostKillResetThread then
				startKillSequence()
			end
		else
			stopKillLoops(false)
			setTargetEspActive(false)
		end
	end,
})

-- Kill All Toggle (targets every other player in the server continuously & auto-enables ESP)
MainTab:CreateToggle({
	Name = "Kill All",
	CurrentValue = false,
	Flag = "KillAllToggle",
	Callback = function(Value)
		KillAllEnabled = Value
		rebuildActiveQueue()
		if isAnyFarmEnabled() then
			setTargetEspActive(true)
			startKillSequence()
		else
			stopKillLoops(false)
			setTargetEspActive(false)
		end
	end,
})

-- Auto-update target dropdown & queue when players join/leave
Players.PlayerAdded:Connect(function()
	task.wait(0.2)
	refreshTargetDropdownWithDistances()
	if KillAllEnabled and isAnyFarmEnabled() and not KillLoopActive and not RespawnRestartThread then
		startKillSequence()
	end
end)

Players.PlayerRemoving:Connect(function(plr)
	for i = #ActiveQueue, 1, -1 do
		if ActiveQueue[i] == plr.Name then
			table.remove(ActiveQueue, i)
		end
	end
	if CurrentTargetName == plr.Name then
		CurrentTargetName = getNextLoopTarget(nil)
	end
	task.wait(0.1)
	refreshTargetDropdownWithDistances()
end)

-- Re-apply Anti-Sit, Noclip, death watcher, and resume farm after respawn
CharacterAddedConnection = LocalPlayer.CharacterAdded:Connect(function(char)
	AirTimer = 0
	LastAirCheckTime = os.clock()
	LastSafeSurfacePos = nil
	bindLocalCharacterDeath(char)

	local hum = char:WaitForChild("Humanoid", 10)
	char:WaitForChild("HumanoidRootPart", 10)

	if AntiSitEnabled and hum then
		bindHumanoidAntiSit(hum)
	end
	if NoclipEnabled then
		setNoclip(true)
	end

	-- Fallback safety: if farm is enabled and no restart timer is pending, schedule restart after 4s
	if isAnyFarmEnabled() and not RespawnRestartThread and not KillLoopActive then
		scheduleRespawnRestart()
	end
end)

if LocalPlayer.Character then
	bindLocalCharacterDeath(LocalPlayer.Character)
end

-- Auto-enable Anti-Sit, Noclip, and Under-Map Protection on script start
setAntiSit(true)
setNoclip(true)
startUnderMapGuard()

Rayfield:Notify({
	Title = "rostreet Kill Farm",
	Content = "Made By Therageisbest | Anti-Sit & Noclip enabled.",
	Duration = 4
})
