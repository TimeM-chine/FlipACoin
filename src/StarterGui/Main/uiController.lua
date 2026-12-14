--[[
--Author: TimeM_chine
--Created Date: Wed Feb 21 2024
--Description: 1.1.2 -- add got modal
--Version: 1.4.2 updated SetOneLineTip
--Last Modified: 2025-09-25 5:23:15
--]]

local Debris = game:GetService("Debris")
local ProximityPromptService = game:GetService("ProximityPromptService")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local CAS = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

---- requires ----
local Textures = require(Replicated.configs.Textures)
local Util = require(Replicated.modules.Util)
local ScheduleModule = require(Replicated.modules.ScheduleModule)

---- variables ----
local LocalPlayer = game.Players.LocalPlayer
local PlayerGui = script.Parent.Parent
local Notifications = PlayerGui:WaitForChild("Notifications")
local Box = Notifications:WaitForChild("Box")
local hideUnitWhenPush = {}
local notifyOder = 0
local connections = {}
local btnRecalls = {}
local coolDown = false
local coolDownTime = 0.2
local guideButton = nil
local guideFrame = nil
local SystemMgr
local responsiveGrowthFrameLayouts = {}
local responsiveGrowthFrameBound = false
local responsiveViewportConnection
local closeInputContext
local previousSelectedObject
local growthFrameSelectionConnection
local notificationChannels = {}
local viewRegistry = {}
local viewLeafIndex = {}
local windowStack = {}
local windowDefaultSelections = {}
local windowStateCallbacks = {}
local lastReportedHasOpenWindow = nil
local lastReportedOpenWindowId = nil
local audioAdapter = nil
local backpackAdapter = nil
local currentScene = nil
local frameCacheId = nil
local GrowthFrameNames = {
	Shop = true,
	Boosts = true,
	Inventory = true,
	Rebirth = true,
	StudioQA = RunService:IsStudio(),
}

local function isGamepadInput(inputType)
	return inputType == Enum.UserInputType.Gamepad1
		or inputType == Enum.UserInputType.Gamepad2
		or inputType == Enum.UserInputType.Gamepad3
		or inputType == Enum.UserInputType.Gamepad4
		or inputType == Enum.UserInputType.Gamepad5
		or inputType == Enum.UserInputType.Gamepad6
		or inputType == Enum.UserInputType.Gamepad7
		or inputType == Enum.UserInputType.Gamepad8
end

local function isUsingGamepad()
	return isGamepadInput(UserInputService:GetLastInputType())
end

local Main = PlayerGui:WaitForChild("Main")
local Frames = Main:WaitForChild("Frames")
local MaskFrame = Frames:WaitForChild("Mask")
local Elements = Main:WaitForChild("Elements")
local rippleTemplate = Elements:WaitForChild("ripple")
local frameCache, modalFrame
local guideRipple
local guideRippleTween
local guideRippleToken = 0

local rippleTween = TweenService:Create(rippleTemplate, TweenInfo.new(0.7), { Size = UDim2.new(0, 0, 0, 0) })
rippleTween:Play()
rippleTween.Completed:Connect(function()
	task.wait(0.3)
	rippleTemplate.Size = UDim2.fromScale(1, 1)
	rippleTween:Play()
end)

---- main ----
local controller = {}

local NotificationStorage = {}

local function getSystemMgr()
	if not SystemMgr then
		SystemMgr = require(Replicated.Systems.SystemMgr)
	end
	return SystemMgr
end

local function playUiSound(groupName, soundName)
	if typeof(soundName) ~= "string" or soundName == "" then
		return
	end

	if audioAdapter and type(audioAdapter.Play) == "function" then
		audioAdapter:Play(soundName, groupName)
		return
	end

	getSystemMgr().systems.MusicSystem:PlayLocalSfx({
		musicGroup = groupName,
		musicName = soundName,
	})
end

local function syncBackpackForWindows()
	if backpackAdapter and type(backpackAdapter.SetEnabled) == "function" then
		backpackAdapter:SetEnabled(frameCache == nil)
	end
end

local function notifyWindowStateChanged()
	local hasOpen = frameCache ~= nil and frameCache.Visible
	local openId = if hasOpen then (frameCacheId or frameCache.Name) else nil
	if hasOpen == lastReportedHasOpenWindow and openId == lastReportedOpenWindowId then
		return
	end
	lastReportedHasOpenWindow = hasOpen
	lastReportedOpenWindowId = openId
	for _, callback in table.clone(windowStateCallbacks) do
		local ok, err = pcall(callback, hasOpen, openId)
		if not ok then
			warn(`[uiController] Window state callback failed: {tostring(err)}`)
		end
	end
end

local function removeViewIndex(id, root)
	local leafName = root and root.Name
	local aliases = leafName and viewLeafIndex[leafName]
	if not aliases then
		return
	end
	for index = #aliases, 1, -1 do
		if aliases[index] == id then
			table.remove(aliases, index)
		end
	end
	if #aliases == 0 then
		viewLeafIndex[leafName] = nil
	end
end

local function normalizeScenes(scenes)
	if type(scenes) == "string" then
		return { [scenes] = true }
	end
	if type(scenes) ~= "table" then
		return nil
	end
	local normalized = {}
	for key, value in pairs(scenes) do
		if type(key) == "number" then
			normalized[value] = true
		elseif value then
			normalized[key] = true
		end
	end
	return normalized
end

local function resolveView(id, expectedKind)
	if type(id) ~= "string" or id == "" then
		return nil, nil
	end

	local registeredId = id
	local registered = viewRegistry[registeredId]
	if not registered and not string.find(id, "%.", 1, true) then
		local aliases = viewLeafIndex[id]
		local matchingId
		if aliases then
			for _, aliasId in aliases do
				local candidate = viewRegistry[aliasId]
				if candidate and (not expectedKind or candidate.kind == expectedKind) then
					if matchingId then
						warn(`Ambiguous UI view id {id}; use a path id instead`)
						return nil, nil
					end
					matchingId = aliasId
				end
			end
		end
		registeredId = matchingId
		registered = matchingId and viewRegistry[matchingId]
	end

	if not registered then
		return nil, nil
	end
	if expectedKind and registered.kind ~= expectedKind then
		return nil, nil
	end
	if registered.root and registered.root.Parent then
		return registered.root, registeredId
	end

	viewRegistry[registeredId] = nil
	removeViewIndex(registeredId, registered.root)
	return nil, nil
end

function controller.SetAudioAdapter(adapter)
	audioAdapter = adapter
end

function controller.SetBackpackAdapter(adapter)
	backpackAdapter = adapter
	syncBackpackForWindows()
end

function controller.RegisterView(id, root, policy)
	if type(id) ~= "string" or id == "" or not (root and root:IsA("GuiObject")) then
		return nil
	end
	policy = policy or {}
	local kind = policy.kind or root:GetAttribute("UIKind") or "Window"
	local previous = viewRegistry[id]
	if previous and previous.root ~= root then
		warn(`UI view id {id} is already registered; use a unique path id`)
		return nil
	end
	if previous then
		removeViewIndex(id, previous.root)
	end
	local entry = {
		root = root,
		kind = kind,
		scenes = normalizeScenes(policy.scenes or root:GetAttribute("UIScenes")),
		exclusive = policy.exclusive ~= false,
		visibleWhen = policy.visibleWhen,
	}
	viewRegistry[id] = entry
	root:SetAttribute("UIKind", kind)
	root:SetAttribute("UIId", id)
	local aliases = viewLeafIndex[root.Name]
	if not aliases then
		aliases = {}
		viewLeafIndex[root.Name] = aliases
	end
	table.insert(aliases, id)
	return entry
end

function controller.UnregisterView(id)
	local entry = viewRegistry[id]
	local resolvedId = id
	if not entry then
		local _, aliasId = resolveView(id)
		resolvedId = aliasId
		entry = aliasId and viewRegistry[aliasId]
	end
	if not entry then
		return false
	end
	if frameCacheId == resolvedId then
		controller.CloseWindow(resolvedId, false)
	end
	viewRegistry[resolvedId] = nil
	removeViewIndex(resolvedId, entry.root)
	return true
end

function controller.HasOpenWindow(): boolean
	return frameCache ~= nil and frameCache.Visible
end

function controller.GetOpenWindowId(): string?
	if frameCache and frameCache.Visible then
		return frameCacheId or frameCache.Name
	end
	return nil
end

function controller.OnWindowStateChanged(callback: (boolean, string?) -> ()): () -> ()
	if typeof(callback) ~= "function" then
		return function() end
	end
	table.insert(windowStateCallbacks, callback)
	return function()
		local idx = table.find(windowStateCallbacks, callback)
		if idx then
			table.remove(windowStateCallbacks, idx)
		end
	end
end

function controller.SetWindowDefaultSelection(id: string, target: GuiObject?)
	local frame = resolveView(id, "Window") or Frames:FindFirstChild(id)
	if not frame then
		return false
	end
	windowDefaultSelections[frame] = target
	return true
end

function controller.SetScene(sceneKey)
	currentScene = sceneKey
	for id, entry in pairs(viewRegistry) do
		if not entry.root or not entry.root.Parent then
			viewRegistry[id] = nil
			removeViewIndex(id, entry.root)
			continue
		end
		if entry.kind == "Scene" then
			entry.root.Visible = (entry.scenes == nil or entry.scenes[sceneKey] == true)
				and (entry.visibleWhen == nil or entry.visibleWhen())
		elseif entry.kind == "Window" then
			entry.root.Visible = false
		elseif entry.kind == "Overlay" and entry.scenes then
			entry.root.Visible = entry.scenes[sceneKey] == true
		end
	end
	table.clear(windowStack)
	if frameCache then
		controller.CloseFrame(frameCache.Name)
	else
		syncBackpackForWindows()
		notifyWindowStateChanged()
	end
end

function controller.SetPersistentVisible(id, visible)
	local root = resolveView(id, "Persistent")
	if root then
		root.Visible = visible == true
	end
end

function controller.PushOverlay(id)
	local overlay = resolveView(id, "Overlay")
	if not overlay then
		warn(`There is no overlay {id}`)
		return nil
	end
	overlay.Visible = true
	return overlay
end

function controller.PopOverlay(id)
	local overlay = id and resolveView(id, "Overlay")
	if not overlay then
		return false
	end
	overlay.Visible = false
	return true
end

for _, child in Frames:GetChildren() do
	if child:IsA("GuiObject") and child.Name ~= "Mask" and child.Name ~= "noUse" then
		controller.RegisterView(`Windows.{child.Name}`, child, { kind = "Window" })
	end
end

local function refreshNotificationLifetime(entry, duration)
	entry.token = (entry.token or 0) + 1
	local token = entry.token
	task.delay(duration, function()
		if entry.token ~= token then
			return
		end
		if entry.unit and entry.unit.Parent then
			entry.unit:Destroy()
		end
	end)
end

local function getViewportSize()
	local camera = workspace.CurrentCamera
	if camera then
		return camera.ViewportSize
	end

	return Vector2.new(1280, 720)
end

local function captureGrowthFrameLayout(frame)
	if responsiveGrowthFrameLayouts[frame] then
		return
	end

	responsiveGrowthFrameLayouts[frame] = {
		AnchorPoint = frame.AnchorPoint,
		Position = frame.Position,
		Size = frame.Size,
	}
end

local function restoreGrowthFrameLayout(frame)
	local layout = responsiveGrowthFrameLayouts[frame]
	if not layout then
		return
	end

	frame.AnchorPoint = layout.AnchorPoint
	frame.Position = layout.Position
	frame.Size = layout.Size
end

local function resolveMobileGrowthFrameLayout()
	local viewportSize = getViewportSize()
	local aspectRatio = viewportSize.X / viewportSize.Y
	local isMobile = UserInputService.TouchEnabled and (viewportSize.X <= 980 or aspectRatio <= 1.55)
	if not isMobile then
		return nil
	end

	local isPortrait = viewportSize.Y >= viewportSize.X
	local topInset, bottomInset = GuiService:GetGuiInset()
	local horizontalPadding = isPortrait and 18 or 28
	local topPadding = topInset.Y + 14
	local bottomPadding = bottomInset.Y + 18
	local availableWidthScale = math.clamp((viewportSize.X - horizontalPadding * 2) / viewportSize.X, 0.68, 0.94)
	local availableHeightScale = math.clamp((viewportSize.Y - topPadding - bottomPadding) / viewportSize.Y, 0.58, 0.88)
	local maxWidthScale = isPortrait and 0.94 or 0.82
	local maxHeightScale = isPortrait and 0.86 or 0.8
	local centerY = math.clamp((topPadding + (viewportSize.Y - topPadding - bottomPadding) * 0.5) / viewportSize.Y, 0.46, 0.56)

	return {
		Position = UDim2.fromScale(0.5, centerY),
		Size = UDim2.fromScale(math.min(availableWidthScale, maxWidthScale), math.min(availableHeightScale, maxHeightScale)),
	}
end

local function applyResponsiveGrowthFrameLayout(frame)
	if not frame or not frame:IsA("GuiObject") or not GrowthFrameNames[frame.Name] then
		return
	end

	captureGrowthFrameLayout(frame)
	local layout = resolveMobileGrowthFrameLayout()
	if not layout then
		restoreGrowthFrameLayout(frame)
		return
	end

	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = layout.Position
	frame.Size = layout.Size
end

local function refreshResponsiveGrowthFrameLayout()
	if frameCache then
		applyResponsiveGrowthFrameLayout(frameCache)
	end
end

local function bindResponsiveGrowthFrameLayout()
	if responsiveGrowthFrameBound then
		return
	end

	responsiveGrowthFrameBound = true
	local camera = workspace.CurrentCamera
	if camera then
		responsiveViewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(refreshResponsiveGrowthFrameLayout)
	end

	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if responsiveViewportConnection then
			responsiveViewportConnection:Disconnect()
			responsiveViewportConnection = nil
		end

		local currentCamera = workspace.CurrentCamera
		if currentCamera then
			responsiveViewportConnection =
				currentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(refreshResponsiveGrowthFrameLayout)
		end
		refreshResponsiveGrowthFrameLayout()
	end)
end

function controller.SetNotification(args: {
	text: string,
	soundName: string,
	lastTime: number,
	textColor: Color3,
	channel: string?,
	priority: number?,
})
	local text = args.text
	local soundName = args.soundName
	local duration = args.lastTime or 3
	local textColor = args.textColor or Color3.new(1, 1, 1)
	local channel = args.channel
	local priority = args.priority or 0
	local template = Notifications:FindFirstChild("Templates"):FindFirstChild("Template")
	local channelEntry = channel and notificationChannels[channel]
	if channelEntry then
		if priority < channelEntry.priority then
			return false
		end
		if channelEntry == NotificationStorage[text] then
			channelEntry.priority = priority
			channelEntry.count += 1
			channelEntry.unit.Text = `{text} (x {channelEntry.count})`
			refreshNotificationLifetime(channelEntry, duration)
			return true
		elseif channelEntry.unit and channelEntry.unit.Parent then
			channelEntry.unit:Destroy()
		end
	end
	local entry = NotificationStorage[text]
	if entry then
		local unit = entry.unit
		local count = entry.count
		local newCount = count + 1
		entry.count = newCount
		unit.Text = `{text} (x {newCount})`
		if channel then
			entry.channel = channel
			entry.priority = priority
			notificationChannels[channel] = entry
		end
		refreshNotificationLifetime(entry, duration)
		return true
	end
	Util.Clone(template, Box, function(unit)
		unit.Text = text
		unit.Visible = true
		unit.TextColor3 = textColor
		controller.ScaleUnit(unit, 1.2)
		local newEntry = {
			unit = unit,
			token = 0,
			count = 1,
		}
		NotificationStorage[text] = newEntry
		if channel then
			newEntry.channel = channel
			newEntry.priority = priority
			notificationChannels[channel] = newEntry
		end
		unit.Destroying:Once(function()
			NotificationStorage[text] = nil
			if channel and notificationChannels[channel] == newEntry then
				notificationChannels[channel] = nil
			end
		end)
		refreshNotificationLifetime(newEntry, duration)

		playUiSound("SFX", soundName)
	end)
	return true
end

local function createCloseInputBinding(action, name, keyCode)
	local binding = Instance.new("InputBinding")
	binding.Name = name
	binding.KeyCode = keyCode
	binding.Parent = action
end

local function bindCloseInputAction()
	if closeInputContext then
		closeInputContext.Enabled = true
		return true
	end

	local context
	local success = pcall(function()
		context = Instance.new("InputContext")
		context.Name = "GrowthPanelInputContext"
		context.Priority = 3000
		context.Sink = true
		context.Parent = Main

		local closeAction = Instance.new("InputAction")
		closeAction.Name = "ClosePanel"
		closeAction.Type = Enum.InputActionType.Bool
		closeAction.Parent = context
		createCloseInputBinding(closeAction, "KeyboardEscape", Enum.KeyCode.Escape)
		createCloseInputBinding(closeAction, "GamepadB", Enum.KeyCode.ButtonB)
		closeAction.Pressed:Connect(function()
			if frameCache then
				controller.CloseFrame(frameCache.Name)
			end
		end)
	end)
	if not success then
		if context then
			context:Destroy()
		end
		return false
	end

	closeInputContext = context
	return true
end

function controller.OpenFrame(name, noJump)
	local frame, resolvedId = resolveView(name, "Window")
	if not frame then
		local leafName = if type(name) == "string" then string.gsub(name, "^Windows%.", "") else name
		frame = Frames:FindFirstChild(leafName)
		resolvedId = if frame then `Windows.{frame.Name}` else nil
	end
	if not frame then
		warn(`There is no frame {name}`)
		return
	end

	local previousFrame = frameCache
	if frameCache then
		if frameCache == frame then
			return frame
		end
		frameCache.Visible = false
	end
	if not previousFrame then
		previousSelectedObject = GuiService.SelectedObject
	end
	for index = #windowStack, 1, -1 do
		if windowStack[index] == resolvedId then
			table.remove(windowStack, index)
		end
	end
	if resolvedId then
		table.insert(windowStack, resolvedId)
	end
	frameCache = frame
	frameCacheId = resolvedId
	-- Mobile growth panel redistribution is temporarily disabled while mobile layout is being reworked.
	-- applyResponsiveGrowthFrameLayout(frame)
	-- bindResponsiveGrowthFrameLayout()
	MaskFrame.ZIndex = 0
	MaskFrame.BackgroundTransparency = 0.48
	MaskFrame.Visible = true
	frame.Visible = true
	if not noJump then
		controller.SetUnitJump(frame)
	end

	if not bindCloseInputAction() then
		CAS:BindActionAtPriority("GAMEPAD_CLOSE_FRAME", function(_, state, input)
			if state == Enum.UserInputState.Begin then
				if frameCache then
					controller.CloseFrame(frameCache.Name)
				end
			end
		end, false, 2, Enum.KeyCode.ButtonB, Enum.KeyCode.Escape)
	end

	for _, unit in hideUnitWhenPush do
		unit.Visible = false
	end
	MaskFrame.Visible = true

	if isUsingGamepad() then
		task.defer(function()
			if frameCache == frame and frame.Visible then
				controller.ConfigureGrowthFrameGamepad(frame)
			end
		end)
	end
	syncBackpackForWindows()
	notifyWindowStateChanged()
	return frame
end

function controller.CloseFrame(name, restorePrevious)
	local frame, resolvedId
	if name then
		frame, resolvedId = resolveView(name, "Window")
		if not frame then
			local leafName = if type(name) == "string" then string.gsub(name, "^Windows%.", "") else name
			frame = Frames:FindFirstChild(leafName)
			resolvedId = if frame then `Windows.{frame.Name}` else nil
		end
	end
	if frame then
		frame.Visible = false
		if frameCache == frame then
			frameCache = nil
			frameCacheId = nil
		end
	elseif frameCache then
		resolvedId = frameCacheId
		frameCache.Visible = false
		frameCache = nil
		frameCacheId = nil
	end
	if resolvedId then
		for index = #windowStack, 1, -1 do
			if windowStack[index] == resolvedId then
				table.remove(windowStack, index)
			end
		end
	end

	if restorePrevious and frameCache == nil and #windowStack > 0 then
		local previousId = windowStack[#windowStack]
		if previousId then
			controller.OpenFrame(previousId, true)
			return true
		end
	end

	for _, unit in hideUnitWhenPush do
		unit.Visible = true
	end

	if not guideButton then
		MaskFrame.Visible = false
	end

	if growthFrameSelectionConnection then
		growthFrameSelectionConnection:Disconnect()
		growthFrameSelectionConnection = nil
	end
	if isUsingGamepad() then
		GuiService.SelectedObject = if previousSelectedObject and previousSelectedObject:IsDescendantOf(PlayerGui)
			then previousSelectedObject
			else nil
		previousSelectedObject = nil
	end

	CAS:UnbindAction("GAMEPAD_CLOSE_FRAME")
	if closeInputContext then
		closeInputContext.Enabled = false
	end
	CAS:UnbindAction("GROWTH_PANEL_SWITCH_TAB")
	syncBackpackForWindows()
	notifyWindowStateChanged()
	return true
end

function controller.OpenWindow(id, noJump)
	return controller.OpenFrame(id, noJump)
end

function controller.CloseWindow(id, restorePrevious)
	return controller.CloseFrame(id, restorePrevious)
end

function controller.IsGrowthFrameOpen()
	return frameCache ~= nil and frameCache.Visible
end

function controller.ConfigureGrowthFrameGamepad(frame)
	local buttons = {}
	local tabs = {}
	for _, descendant in frame:GetDescendants() do
		if
			not descendant:IsA("GuiButton")
			or descendant.Name == "X"
			or descendant.Name == "TouchHitTarget"
			or descendant.Name == "SelectButton"
		then
			continue
		end
		if not descendant.Visible then
			continue
		end

		descendant.Selectable = true
		table.insert(buttons, descendant)
		if string.find(descendant.Name, "Tab", 1, true) then
			table.insert(tabs, descendant)
		end
	end

	table.sort(buttons, function(a, b)
		local aPosition = a.AbsolutePosition
		local bPosition = b.AbsolutePosition
		if math.abs(aPosition.Y - bPosition.Y) > 8 then
			return aPosition.Y < bPosition.Y
		end
		return aPosition.X < bPosition.X
	end)
	table.sort(tabs, function(a, b)
		return a.AbsolutePosition.X < b.AbsolutePosition.X
	end)

	for _, button in buttons do
		button.NextSelectionUp = controller.GetNearestGrowthButton(button, buttons, Vector2.new(0, -1))
		button.NextSelectionDown = controller.GetNearestGrowthButton(button, buttons, Vector2.new(0, 1))
		button.NextSelectionLeft = controller.GetNearestGrowthButton(button, buttons, Vector2.new(-1, 0))
		button.NextSelectionRight = controller.GetNearestGrowthButton(button, buttons, Vector2.new(1, 0))
	end

	if growthFrameSelectionConnection then
		growthFrameSelectionConnection:Disconnect()
	end
	growthFrameSelectionConnection = GuiService:GetPropertyChangedSignal("SelectedObject"):Connect(function()
		local selectedObject = GuiService.SelectedObject
		if selectedObject and selectedObject:IsDescendantOf(frame) then
			controller.ScrollGrowthButtonIntoView(selectedObject)
		end
	end)

	if #tabs > 1 then
		CAS:BindActionAtPriority("GROWTH_PANEL_SWITCH_TAB", function(_, inputState, inputObject)
			if inputState ~= Enum.UserInputState.Begin or frameCache ~= frame then
				return Enum.ContextActionResult.Pass
			end

			local currentCategory = frame:GetAttribute("GrowthCategory")
			local currentIndex = 1
			for index, tab in ipairs(tabs) do
				if tab:GetAttribute("GrowthCategory") == currentCategory then
					currentIndex = index
					break
				end
			end
			local direction = inputObject.KeyCode == Enum.KeyCode.ButtonL1 and -1 or 1
			local nextIndex = ((currentIndex - 1 + direction) % #tabs) + 1
			local nextTab = tabs[nextIndex]
			local recall = controller.GetButtonRecall(nextTab)
			if recall then
				recall()
			end
			task.defer(function()
				if frameCache == frame then
					controller.ConfigureGrowthFrameGamepad(frame)
					GuiService.SelectedObject = nextTab
				end
			end)
			return Enum.ContextActionResult.Sink
		end, false, 2999, Enum.KeyCode.ButtonL1, Enum.KeyCode.ButtonR1)
	end

	GuiService.SelectedObject = buttons[1]
end

UserInputService.LastInputTypeChanged:Connect(function(inputType)
	if not frameCache or not frameCache.Visible or not isGamepadInput(inputType) then
		return
	end

	task.defer(function()
		if frameCache and frameCache.Visible then
			controller.ConfigureGrowthFrameGamepad(frameCache)
		end
	end)
end)

function controller.OpenModal(args)
	local title = args.title
	local content = args.content
	local confirmRecall = args.confirmRecall
	local cancelRecall = args.cancelRecall

	if not modalFrame then
		modalFrame = Elements:WaitForChild("Modal")
	end
	local cons = {}
	modalFrame.Visible = true
	controller.SetUnitJump(modalFrame)
	modalFrame.content.Text = content
	modalFrame.title.Text = title

	local confirm: TextButton = modalFrame.confirm
	local cancel: TextButton = modalFrame.cancel
	local confirmCon = confirm.MouseButton1Click:Connect(function()
		if confirmRecall then
			confirmRecall()
		end
		modalFrame.Visible = false
		for _, c in cons do
			c:Disconnect()
		end
	end)
	table.insert(cons, confirmCon)
	local cancelCon = cancel.MouseButton1Click:Connect(function()
		if cancelRecall then
			cancelRecall()
		end
		modalFrame.Visible = false
		for _, c in cons do
			c:Disconnect()
		end
	end)

	table.insert(cons, cancelCon)
end

function controller.SetUIBlink(element, endSignal: RBXScriptSignal)
	local blinkFrame = StarterGui.units.blink.blink:Clone()
	blinkFrame.Parent = element
	local stroke = blinkFrame.UIStroke

	if element:FindFirstChildOfClass("UICorner") then
		element.UICorner:Clone().Parent = blinkFrame
	end

	local ti = TweenInfo.new(1)
	local tween1 = TweenService:Create(stroke, ti, { Transparency = 1 })
	local tween0 = TweenService:Create(stroke, ti, { Transparency = 0 })
	tween0:Play()
	tween1.Completed:Connect(function()
		tween0:Play()
	end)
	tween0.Completed:Connect(function()
		tween1:Play()
	end)
	endSignal = endSignal or element.InputEnded
	endSignal:Once(function()
		tween1:Destroy()
		tween0:Destroy()
		blinkFrame:Destroy()
	end)
	-- Debris:AddItem(blinkFrame, 5)
	return blinkFrame
end

local function RemoveButtonConn(btn)
	local buttonConnections = connections[btn]
	if not buttonConnections then
		return
	end
	for _, conn in pairs(buttonConnections) do
		conn:Disconnect()
	end
	connections[btn] = nil
	btnRecalls[btn] = nil
end

function controller.SetGuideButton(btn, frame)
	frame = frame or btn
	if btn then
		if guideFrame and guideFrame ~= frame then
			controller.SetGuideButton(nil)
		end

		-- Main.ScreenInsets = Enum.ScreenInsets.None
		MaskFrame.ZIndex = 100
		MaskFrame.BackgroundTransparency = 0.5
		MaskFrame.Visible = true
		if guideRipple and guideRipple.Parent then
			guideRipple:Destroy()
		end
		if guideRippleTween then
			guideRippleTween:Cancel()
			guideRippleTween = nil
		end
		guideRippleToken += 1
		guideRipple = rippleTemplate:Clone()
		guideRipple.Size = UDim2.fromScale(1, 1)
		guideRipple.Visible = true
		guideRipple.Parent = btn:FindFirstChild("OverlayElements") or btn
		local currentRipple = guideRipple
		local currentToken = guideRippleToken
		local function playGuideRippleTween()
			if guideRipple ~= currentRipple or guideRippleToken ~= currentToken or not currentRipple.Parent then
				return
			end
			currentRipple.Size = UDim2.fromScale(1, 1)
			guideRippleTween = TweenService:Create(currentRipple, TweenInfo.new(0.7), {
				Size = UDim2.new(0, 0, 0, 0),
			})
			guideRippleTween:Play()
			guideRippleTween.Completed:Once(function()
				if guideRipple ~= currentRipple or guideRippleToken ~= currentToken or not currentRipple.Parent then
					return
				end
				task.delay(0.3, playGuideRippleTween)
			end)
		end
		playGuideRippleTween()

		frame:SetAttribute("OriginalZIndex", frame.ZIndex)
		frame.ZIndex += MaskFrame.ZIndex
		for _, des in frame:GetDescendants() do
			if des:IsA("GuiObject") then
				des:SetAttribute("OriginalZIndex", des.ZIndex)
				des.ZIndex += MaskFrame.ZIndex
			end
		end
	else
		if guideButton then
			-- Main.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
			guideRippleToken += 1
			if guideRippleTween then
				guideRippleTween:Cancel()
				guideRippleTween = nil
			end
			if guideRipple and guideRipple.Parent then
				guideRipple:Destroy()
			end
			guideRipple = nil
			if guideFrame and guideFrame.Parent then
				for _, des in guideFrame:GetDescendants() do
					if des:IsA("GuiObject") then
						local orig = des:GetAttribute("OriginalZIndex")
						if orig then
							des.ZIndex = orig
						end
					end
				end
				local orig = guideFrame:GetAttribute("OriginalZIndex")
				if orig then
					guideFrame.ZIndex = orig
				end
			end
		end
		if frameCache and frameCache.Visible then
			MaskFrame.ZIndex = 0
			MaskFrame.BackgroundTransparency = 0.48
			MaskFrame.Visible = true
		else
			MaskFrame.Visible = false
		end
	end
	guideButton = btn
	guideFrame = frame
end

function controller.SetButtonHoverAndClick(btn, fun, playSound)
	if connections[btn] then
		RemoveButtonConn(btn)
	end
	local conns = {}
	btnRecalls[btn] = fun
	local scale = 1
	-- if btn:FindFirstChild("UIScale") then
	--     scale = btn.UIScale.Scale
	-- end
	local rotate = 0
	local RotateIcon = btn:FindFirstChild("RotateIcon", true)
	if RotateIcon then
		rotate = RotateIcon.Rotation
	end
	conns.MouseEnter = btn.MouseEnter:Connect(function()
		controller.ScaleUnit(btn, scale + 0.15)
		playUiSound("SFX", "hoverBtn")
		if RotateIcon then
			controller.RotateUnit(RotateIcon, rotate + math.random(-20, 20))
		end
	end)

	conns.MouseLeave = btn.MouseLeave:Connect(function()
		controller.ScaleUnit(btn, scale)
		if RotateIcon then
			controller.RotateUnit(RotateIcon, rotate)
		end
	end)
	local desBtn = btn:FindFirstChild("TouchHitTarget", true)
	if desBtn and not desBtn:IsA("GuiButton") then
		desBtn = nil
	end
	if not btn:IsA("GuiButton") then
		desBtn = desBtn or btn:FindFirstChildWhichIsA("GuiButton")
		if not desBtn then
			desBtn = Instance.new("TextButton")
			desBtn.Name = "clickBtn"
			desBtn.AutoButtonColor = false
			desBtn.Size = UDim2.fromScale(1, 1)
			desBtn.BackgroundTransparency = 1
			desBtn.ZIndex = btn.ZIndex + 1
			desBtn.Text = ""
			if btn:FindFirstChild("UIListLayout") or btn:FindFirstChild("UIGridLayout") then
				local ignoreFolder = Instance.new("Folder")
				ignoreFolder.Name = "ignoreFolder"
				ignoreFolder.Parent = btn
				desBtn.Parent = ignoreFolder
			else
				desBtn.Parent = btn
			end
		end
	elseif not desBtn then
		desBtn = btn
	end

	if desBtn then
		conns.MouseButton1Down = desBtn.MouseButton1Down:Connect(function()
			-- HapticService:SetMotor("Gamepad1", Enum.VibrationMotor.Large, 0.5)
			-- task.delay(0.025, function()
			-- 	return HapticService:SetMotor("Gamepad1", Enum.VibrationMotor.Large, 0)
			-- end)
			controller.ScaleUnit(desBtn, scale - 0.075)
		end)

		conns.MouseButton1Up = desBtn.MouseButton1Up:Connect(function()
			controller.ScaleUnit(desBtn, scale)
		end)

		conns.MouseButton1Click = desBtn.MouseButton1Click:Connect(function()
			if not btn.Active or not btn.Interactable then
				return
			end
			if coolDown == false then
				if guideButton and btn:IsDescendantOf(Main) then
					local allowedByGuideButton = guideButton == btn or guideButton:IsDescendantOf(btn)
					local allowedByGuideFrame = guideFrame and (btn == guideFrame or btn:IsDescendantOf(guideFrame))
					if not (allowedByGuideButton or allowedByGuideFrame) then
						return
					end
				end
				coolDown = true
				if fun then
					fun()
					if playSound ~= false then
						playUiSound("SFX", "clickBtn")
					end
					if btn:FindFirstChild("redDot") then
						btn.redDot.Visible = false
					end
				else
					print("No function", btn.Name)
				end
				task.wait(coolDownTime)
				coolDown = false
			end
		end)

		conns.ListenRemoved = btn.AncestryChanged:Connect(function()
			if not btn.Parent then
				RemoveButtonConn(btn)
			end
		end)
	end

	connections[btn] = conns
	return conns
end

function controller.BindButton(btn, fun, options)
	local playSound = if type(options) == "table" then options.playSound else options
	return controller.SetButtonHoverAndClick(btn, fun, playSound)
end

function controller.GetButtonRecall(btn)
	return btnRecalls[btn]
end

function controller.SetUnitJump(unit, delta)
	delta = delta or 0.15
	local scale = 1
	controller.ScaleUnit(unit, scale + delta)
	local RotateIcon = unit:FindFirstChild("RotateIcon")
	if RotateIcon then
		controller.RotateUnit(RotateIcon, math.random(-20, 20))
	end
	task.delay(0.2, function()
		controller.ScaleUnit(unit, scale)
		if RotateIcon then
			controller.RotateUnit(RotateIcon, 0)
		end
	end)
end

function controller.SetFallingNumber(value, frame)
	local fallingNumber: TextLabel = PlayerGui.Templates.fallingNumber:Clone()
	if value >= 0 then
		fallingNumber.Text = "+" .. Util.FormatNumber(value)
	else
		fallingNumber.Text = "-" .. value
		fallingNumber.UIGradient.Color = PlayerGui.Gradients.Red.Color
	end
	fallingNumber.Visible = true
	fallingNumber.Parent = frame

	local targetPos = UDim2.new(0.5, math.random(-20, 20), 0.5, math.random(50, 80))
	controller.RotateUnit(fallingNumber, math.random(-30, 30))
	fallingNumber:TweenPosition(targetPos, Enum.EasingDirection.Out, Enum.EasingStyle.Quad, 0.4)
	Debris:AddItem(fallingNumber, 0.5)
end

function controller.ScaleUnit(unit, scale)
	local UIScale = unit:FindFirstChild("UIScale")
	if not UIScale then
		UIScale = Instance.new("UIScale")
		UIScale.Parent = unit
	end
	local tween = TweenService:Create(UIScale, TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Scale = scale,
	})
	tween:Play()
	return tween
end

function controller.RotateUnit(unit, rotate)
	local ti = TweenInfo.new(0.2)
	local tween = TweenService:Create(unit, ti, { Rotation = rotate })
	tween:Play()
end

local Connections = {}
function controller.PetViewport(pet, viewportFrame, CFrameOffset)
	CFrameOffset = CFrameOffset or CFrame.new(0, 0, 0)
	-- local orientation, petSize = petModel:GetBoundingBox()
	if Connections[viewportFrame] then
		for _, conn in pairs(Connections[viewportFrame]) do
			Connections[viewportFrame][_]:Disconnect()
			conn = nil
		end
	end

	local conns = {}

	if viewportFrame:FindFirstChild("Camera") then
		viewportFrame:FindFirstChild("Camera"):Destroy()
	end
	if viewportFrame:FindFirstChild("WorldModel") then
		viewportFrame:FindFirstChild("WorldModel"):Destroy()
	end
	local orientation, petSize, posPart
	if pet:IsA("Model") then
		orientation, petSize = pet:GetBoundingBox()
		pet.Parent = viewportFrame
		posPart = pet.PrimaryPart
		for _, part in pairs(pet:GetChildren()) do
			if part:IsA("BasePart") then
				if part == posPart then
					continue
				end
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = part
				weld.Part1 = posPart
				weld.Parent = part
			end
		end
	else
		local tempModel = Instance.new("Model")
		pet.Parent = tempModel
		tempModel.PrimaryPart = pet
		petSize = tempModel:GetExtentsSize()
		pet.Parent = viewportFrame
		tempModel:Destroy()
		posPart = pet

		for _, part in pairs(pet:GetChildren()) do
			if part:IsA("BasePart") then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = part
				weld.Part1 = posPart
				weld.Parent = part
			end
		end
	end

	local camera = Instance.new("Camera")
	camera.Parent = viewportFrame
	local maxDim = math.max(petSize.X, petSize.Y, petSize.Z)
	camera.CFrame = CFrame.new(
		posPart.Position + posPart.CFrame.LookVector * (maxDim / (2 * math.tan(math.rad(35))) + 2),
		posPart.Position
	)
	-- camera.Focus = CFrame.new(posPart.Position)
	viewportFrame.CurrentCamera = camera
	local WorldModel = Instance.new("WorldModel")
	WorldModel.Parent = viewportFrame
	pet.Parent = WorldModel
	-- if pet:IsA("Model") then
	-- 	pet:PivotTo(CFrame.new(posPart.CFrame.Position) * CFrameOffset)
	-- else
	-- 	pet.CFrame = CFrame.new(posPart.CFrame.Position) * CFrameOffset
	-- end
	local u17 = false

	if pet:IsA("Model") then
		pet:PivotTo(pet:GetPivot() * CFrameOffset)
	else
		pet.CFrame = pet.CFrame * CFrameOffset
	end

	posPart:SetAttribute("OriginalCFrame", posPart.CFrame)

	conns.MouseEnter = viewportFrame.MouseEnter:Connect(function()
		if conns.rotate then
			return
		end

		conns.rotate = RunService.RenderStepped:Connect(function()
			if pet:IsA("Model") then
				pet:PivotTo(pet:GetPivot() * CFrame.Angles(0, 0.05, 0))
			else
				pet.CFrame = pet.CFrame * CFrame.Angles(0, 0.05, 0)
			end
		end)
		-- if u17 then
		-- 	return nil
		-- end
		-- u17 = true
		-- task.delay(0.5, function()
		-- 	u17 = false
		-- 	return u17
		-- end)
		-- TweenService:Create(camera, TweenInfo.new(0.5), {
		-- 	FieldOfView = 60,
		-- }):Play()
		-- TweenService:Create(posPart, TweenInfo.new(0.5), {
		-- 	CFrame = posPart:GetAttribute("OriginalCFrame") * CFrame.Angles(0, math.rad(-45), 0),
		-- }):Play()
	end)

	local u18 = false

	conns.MouseLeave = viewportFrame.MouseLeave:Connect(function()
		if conns.rotate then
			conns.rotate:Disconnect()
			conns.rotate = nil
		end
		-- if u18 then
		-- 	return nil
		-- end
		-- u18 = true
		-- task.delay(0.5, function()
		-- 	u18 = false
		-- 	return u18
		-- end)
		-- TweenService:Create(camera, TweenInfo.new(0.5), {
		-- 	FieldOfView = 70,
		-- }):Play()
		-- TweenService:Create(posPart, TweenInfo.new(0.5), {
		-- 	CFrame = posPart:GetAttribute("OriginalCFrame"),
		-- }):Play()
	end)

	-- u13[viewportFrame] = pet

	Connections[viewportFrame] = conns
end

function controller.HideUnitWhenPush(unit)
	table.insert(hideUnitWhenPush, unit)
end

function controller.RippleMouse()
	local assets = rippleTemplate:Clone()
	assets.Size = UDim2.fromScale(1, 1)
	assets.Visible = true

	local mouse = LocalPlayer:GetMouse()
	local viewport = workspace.CurrentCamera.ViewportSize

	assets.Position = UDim2.fromScale(mouse.X / viewport.X, (mouse.Y + 36) / viewport.Y)
	local tween = TweenService:Create(assets, TweenInfo.new(0.2), {
		Size = UDim2.fromScale(0, 0),
		ImageTransparency = 1,
	})

	tween:Play()
	tween.Completed:Connect(function()
		assets:Destroy()
	end)

	assets.Parent = Main
end

function controller.ClearScrollChildren(scroll)
	for _, child in ipairs(scroll:GetChildren()) do
		if not child:IsA("GuiObject") then
			continue
		end

		if child.Name == "Template" then
			if child:GetAttribute("isClone") then
				child:Destroy()
			end
			continue
		end

		child:Destroy()
	end
end

local TipConnections = {}
local TipFrames = {}
function controller.SetHoverFrame(
	frame,
	args: { frameName: string, title: string, rarity: string, infoList: { string } }
)
	local frameName = args.frameName or "ItemInfoHoverTip"
	local ToolTips = PlayerGui.ToolTips

	local title = args.title
	local rarity = args.rarity
	local infoList = args.infoList

	local tipFrame = ToolTips:FindFirstChild(frameName)
	if TipConnections[frame] then
		for _, conn in pairs(TipConnections[frame]) do
			TipConnections[frame][_]:Disconnect()
			conn = nil
		end

		if tipFrame.Visible then
			tipFrame.Visible = false
		end
		if TipFrames[frame] and TipFrames[frame].Parent then
			TipFrames[frame]:Destroy()
			TipFrames[frame] = nil
		end
	end

	local conns = {}
	conns.MouseEnter = frame.MouseEnter:Connect(function()
		-- name
		tipFrame:WaitForChild("NameList"):WaitForChild("Title").Text = title

		-- rarity
		local Rarity = tipFrame:WaitForChild("NameList"):WaitForChild("Rarity")
		if rarity then
			Rarity.Text = rarity
			-- Rarity.UIGradient.Color =
			Rarity.Visible = true
		else
			Rarity.Visible = false
		end

		local InfoList = tipFrame:WaitForChild("InfoList")

		for i, textLabel in ipairs(InfoList:GetChildren()) do
			textLabel.Text = infoList[tonumber(i)] or ""
		end

		tipFrame.Visible = true
		local anchorPoint = Vector2.new(0, 0)

		conns.InputBegan = UserInputService.InputBegan:Connect(function(inputObj)
			if inputObj.UserInputType == Enum.UserInputType.Touch then
				tipFrame.Position = UDim2.fromOffset(inputObj.Position.X, inputObj.Position.Y)
				tipFrame.AnchorPoint = anchorPoint
			end
		end)

		conns.InputChange = UserInputService.InputChanged:Connect(function(inputObj)
			if
				inputObj.UserInputType == Enum.UserInputType.MouseMovement
				or inputObj.UserInputType == Enum.UserInputType.Touch
			then
				tipFrame.Position = UDim2.fromOffset(inputObj.Position.X, inputObj.Position.Y)
				tipFrame.AnchorPoint = anchorPoint
			end
		end)

		conns.MouseLeave = frame.MouseLeave:Connect(function()
			conns.InputBegan:Disconnect()
			conns.InputChange:Disconnect()
			conns.MouseLeave:Disconnect()
			tipFrame.Visible = false
		end)
	end)

	TipConnections[frame] = conns
end

function controller.SetOneLineTip(frame, args)
	local tipFrameName = args.frameName or "OneLineTip"
	local ToolTips = PlayerGui.ToolTips
	local text = args.text
	local tipFrame = ToolTips:FindFirstChild(tipFrameName):Clone()
	tipFrame:WaitForChild("TextLabel").Text = text
	tipFrame.Parent = ToolTips

	if TipConnections[frame] then
		for _, conn in pairs(TipConnections[frame]) do
			conn:Disconnect()
		end
		TipConnections[frame] = nil
		if TipFrames[frame] and TipFrames[frame].Parent then
			TipFrames[frame]:Destroy()
			TipFrames[frame] = nil
		end
	end

	local conns = {}
	local isVisible = false

	local function positionTip(screenPosition)
		local viewport = workspace.CurrentCamera.ViewportSize
		local textLabel = tipFrame:WaitForChild("TextLabel")
		local tipWidth = textLabel.TextBounds.X + 20
		local tipHeight = textLabel.TextBounds.Y + 10
		local offsetX = viewport.X * 0.01
		local offsetY = -(viewport.Y * 0.03)
		local desiredX = screenPosition.X + offsetX
		local desiredY = screenPosition.Y + offsetY

		if desiredX + tipWidth > viewport.X then
			desiredX = screenPosition.X - tipWidth - offsetX
		end
		if desiredX < 0 then
			desiredX = 5
		end
		if desiredY + tipHeight > viewport.Y then
			desiredY = screenPosition.Y - tipHeight + offsetY
		end
		if desiredY < 0 then
			desiredY = 5
		end

		tipFrame.AnchorPoint = Vector2.new(0, 0)
		tipFrame.Position = UDim2.fromOffset(desiredX, desiredY)
	end

	local function showTip(screenPosition)
		isVisible = true
		tipFrame.Visible = true
		tipFrame:WaitForChild("UIScale").Scale = 0
		positionTip(screenPosition)
		TweenService:Create(tipFrame.UIScale, TweenInfo.new(0.1, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Scale = 1,
		}):Play()
	end

	local function hideTip()
		if not isVisible then
			return
		end
		isVisible = false
		controller.ScaleUnit(tipFrame, 0).Completed:Wait()
		tipFrame.Visible = false
	end

	conns.MouseEnter = frame.MouseEnter:Connect(function()
		showTip(UserInputService:GetMouseLocation())
	end)
	conns.MouseLeave = frame.MouseLeave:Connect(hideTip)
	conns.InputBegan = frame.InputBegan:Connect(function(inputObj)
		if inputObj.UserInputType == Enum.UserInputType.Touch then
			showTip(Vector2.new(inputObj.Position.X, inputObj.Position.Y))
		end
	end)
	conns.InputEnded = frame.InputEnded:Connect(function(inputObj)
		if inputObj.UserInputType == Enum.UserInputType.Touch then
			hideTip()
		end
	end)
	conns.InputChange = UserInputService.InputChanged:Connect(function(inputObj)
		if not isVisible then
			return
		end
		if
			inputObj.UserInputType == Enum.UserInputType.MouseMovement
			or inputObj.UserInputType == Enum.UserInputType.Touch
		then
			positionTip(Vector2.new(inputObj.Position.X, inputObj.Position.Y))
		end
	end)
	conns.SelectionGained = frame.SelectionGained:Connect(function()
		local center = frame.AbsolutePosition + frame.AbsoluteSize * 0.5
		showTip(center)
	end)
	conns.SelectionLost = frame.SelectionLost:Connect(hideTip)
	conns.AncestryChanged = frame.AncestryChanged:Connect(function(_, parent)
		if parent then
			return
		end

		hideTip()
		for _, conn in pairs(conns) do
			conn:Disconnect()
		end
		if tipFrame.Parent then
			tipFrame:Destroy()
		end
		TipConnections[frame] = nil
		TipFrames[frame] = nil
	end)

	TipConnections[frame] = conns
	TipFrames[frame] = tipFrame
	return tipFrame
end

----[[ timer module ]]----
local TimedLabel = {}

local function UpdateFunc(textLabel, counterInfo)
	if typeof(counterInfo.format) == "function" then
		textLabel.Text = counterInfo.format(counterInfo.startTime + counterInfo.duration - os.time())
	elseif counterInfo.format == "clock" then
		textLabel.Text = Util.FormatCountDown(counterInfo.startTime + counterInfo.duration - os.time(), true)
	else
		textLabel.Text = counterInfo.startTime + counterInfo.duration - os.time()
	end
end

ScheduleModule.AddSchedule(1, function()
	for textLabel, counterInfo in pairs(TimedLabel) do
		-- counterInfo = {startTime, duration, finishedText}
		if counterInfo.startTime + counterInfo.duration < os.time() then
			TimedLabel[textLabel] = nil
			if counterInfo.callback then
				counterInfo.callback()
			end
		else
			UpdateFunc(textLabel, counterInfo)
			if counterInfo.duringCallback then
				counterInfo.duringCallback(counterInfo.startTime + counterInfo.duration - os.time())
			end
		end
	end
end)

function controller.AddTimerLabel(args: {
	textLabel: TextLabel,
	startTime: number,
	duration: number,
	callback: any,
	duringCallback: any,
	format: string,
})
	local startTime = args.startTime or os.time()
	local format = args.format or "clock"
	TimedLabel[args.textLabel] = {
		startTime = startTime,
		duration = args.duration,
		callback = args.callback,
		duringCallback = args.duringCallback,
		format = format,
	}
	UpdateFunc(args.textLabel, TimedLabel[args.textLabel])
end

function controller.CancelTimer(args)
	TimedLabel[args.textLabel] = nil
end

function controller.GetTimer(args)
	return TimedLabel[args.textLabel]
end

----[[ rotate gradient ]]----
local rotateGradient = {}
RunService.RenderStepped:Connect(function()
	for _, gradient in ipairs(rotateGradient) do
		gradient.Rotation += 1
		if gradient.Rotation >= 360 then
			gradient.Rotation = 0
		end
	end
end)

function controller.AddRotateGradient(gradient)
	table.insert(rotateGradient, gradient)
	gradient:GetPropertyChangedSignal("Parent"):Connect(function()
		if not gradient.Parent then
			for _, g in ipairs(rotateGradient) do
				if g == gradient then
					table.remove(rotateGradient, _)
					break
				end
			end
		end
	end)
end

----[[ Rewards ]]----
local slideTi = TweenInfo.new(0.5)
local closeTask = nil

local function CloseReward(rewardsFrame)
	TweenService:Create(rewardsFrame, slideTi, { Position = UDim2.fromScale(0.5, -0.5) }):Play()
end

local function OpenReward(rewardsFrame)
	if closeTask then
		task.cancel(closeTask)
	end
	TweenService:Create(rewardsFrame, slideTi, { Position = UDim2.fromScale(0.5, 0.2) }):Play()
	closeTask = task.delay(3, function()
		CloseReward(rewardsFrame)
	end)
end

function controller.AddReward(args: { icon: string, count: number })
	local rewardsFrame = Elements:FindFirstChild("Rewards")
	if not rewardsFrame then
		return
	end

	local rewardScroll = rewardsFrame:WaitForChild("ScrollingFrame")
	local rewardTemplate = rewardScroll:WaitForChild("Template")
	rewardTemplate.Visible = false
	OpenReward(rewardsFrame)
	local icon = args.icon
	local count = args.count
	local card = Util.Clone(rewardTemplate, rewardScroll, function(unit)
		if type(icon) == "string" then
			unit.icon.Image = icon
		else
			unit.icon.Visible = false
			unit.view.Visible = true
			controller.PetViewport(icon:Clone(), unit.view)
		end
		unit.Visible = true
		unit.count.Text = "x" .. Util.FormatNumber(count)
	end)

	task.delay(3, function()
		local tween = TweenService:Create(card, slideTi, { Size = UDim2.new(0, 0, 0, 0) })
		tween:Play()
		tween.Completed:Wait()
		card:Destroy()
	end)
end

----[[ Countdown Modal ]]----
-- local CountdownModal = Frames:WaitForChild("CountdownModal", 5)
-- if CountdownModal then
-- 	function controller.OpenCountdownModal(args)
-- 		local countdown = args.countdown or 5
-- 		local confirmCallback = function()
-- 			if args.confirmCallback then
-- 				args.confirmCallback()
-- 			end
-- 			controller.CloseFrame("CountdownModal")
-- 			controller.CancelTimer({
-- 				textLabel = CountdownModal.countdown,
-- 			})
-- 		end
-- 		local cancelCallback = function()
-- 			if args.cancelCallback then
-- 				args.cancelCallback()
-- 			end
-- 			controller.CloseFrame("CountdownModal")
-- 			controller.CancelTimer({
-- 				textLabel = CountdownModal.countdown,
-- 			})
-- 		end
-- 		local description = args.description

-- 		if CountdownModal.Visible then
-- 			controller.CancelTimer({
-- 				textLabel = CountdownModal.countdown,
-- 			})
-- 		end

-- 		CountdownModal.description.Text = description
-- 		controller.OpenFrame("CountdownModal")
-- 		controller.AddTimerLabel({
-- 			textLabel = CountdownModal.countdown,
-- 			duration = countdown,
-- 			callback = function()
-- 				if cancelCallback then
-- 					cancelCallback()
-- 				end
-- 			end,
-- 			format = "number",
-- 		})

-- 		controller.SetButtonHoverAndClick(CountdownModal.confirm, function()
-- 			confirmCallback()
-- 		end)
-- 		controller.SetButtonHoverAndClick(CountdownModal.cancel, function()
-- 			cancelCallback()
-- 		end)
-- 	end
-- end

function controller.GetNearestGrowthButton(sourceButton, buttons, direction)
	local sourceCenter = sourceButton.AbsolutePosition + sourceButton.AbsoluteSize * 0.5
	local nearestButton
	local nearestScore
	for _, candidate in buttons do
		if candidate == sourceButton then
			continue
		end

		local candidateCenter = candidate.AbsolutePosition + candidate.AbsoluteSize * 0.5
		local offset = candidateCenter - sourceCenter
		local forwardDistance = offset:Dot(direction)
		if forwardDistance <= 1 then
			continue
		end

		local crossDistance = math.abs(offset.X * direction.Y - offset.Y * direction.X)
		local score = forwardDistance + crossDistance * 2.5
		if not nearestScore or score < nearestScore then
			nearestScore = score
			nearestButton = candidate
		end
	end

	return nearestButton
end

function controller.ScrollGrowthButtonIntoView(button)
	local scrollingFrame = button:FindFirstAncestorWhichIsA("ScrollingFrame")
	if not scrollingFrame then
		return
	end

	local buttonTop = button.AbsolutePosition.Y - scrollingFrame.AbsolutePosition.Y + scrollingFrame.CanvasPosition.Y
	local buttonBottom = buttonTop + button.AbsoluteSize.Y
	local visibleTop = scrollingFrame.CanvasPosition.Y
	local visibleBottom = visibleTop + scrollingFrame.AbsoluteWindowSize.Y
	if buttonTop < visibleTop then
		scrollingFrame.CanvasPosition = Vector2.new(scrollingFrame.CanvasPosition.X, math.max(buttonTop, 0))
	elseif buttonBottom > visibleBottom then
		local maxCanvasY = math.max(scrollingFrame.AbsoluteCanvasSize.Y - scrollingFrame.AbsoluteWindowSize.Y, 0)
		scrollingFrame.CanvasPosition = Vector2.new(
			scrollingFrame.CanvasPosition.X,
			math.min(buttonBottom - scrollingFrame.AbsoluteWindowSize.Y, maxCanvasY)
		)
	end
end

function controller.GetQaNotificationCount()
	if not RunService:IsStudio() then
		return 0
	end

	local count = 0
	for _, entry in pairs(NotificationStorage) do
		if entry.unit and entry.unit.Parent then
			count += 1
		end
	end
	return count
end

return controller
