---- services ----
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

---- requires ----
local ScheduleModule = require(Replicated.modules.ScheduleModule)
local Util = require(Replicated.modules.Util)

---- variables ----
local LocalPlayer = Players.LocalPlayer
local UIRuntime = script.Parent
local PlayerGui = UIRuntime.Parent
local UIRoot = PlayerGui:WaitForChild("UIRoot")
local UIFullscreen = PlayerGui:WaitForChild("UIFullscreen")
local PersistentFolder = UIRoot:WaitForChild("Persistent")
local SceneFolder = UIRoot:WaitForChild("Scene")
local WindowsFolder = UIRoot:WaitForChild("Windows")
local OverlayFolder = UIRoot:WaitForChild("Overlay")
local MaskFrame = OverlayFolder:WaitForChild("Mask")
local BackdropDim = UIFullscreen:WaitForChild("BackdropDim")
local RippleTemplate = OverlayFolder:WaitForChild("RippleTemplate")
local Notifications = PlayerGui:WaitForChild("Notifications")
local NotificationBox = Notifications:WaitForChild("Box")
local ToolTips = PlayerGui:WaitForChild("ToolTips")

local BUTTON_DEBOUNCE_SECONDS = 0.14

local LEGACY_WINDOW_ALIASES = {
	Shop = "Windows.Collection",
	Inventory = "Windows.Collection",
	["Windows.Shop"] = "Windows.Collection",
	["Windows.Inventory"] = "Windows.Collection",
}

local connections = {}
local btnRecalls = {}
local buttonCooldowns = {}
local guideFrame = nil
local guideRipple = nil
local guideRippleTween = nil
local guideRippleToken = 0
local closeInputContext = nil
local previousSelectedObject = nil
local growthFrameSelectionConnection = nil
local notificationChannels = {}
local NotificationStorage = {}
local notificationStateCallbacks = {}
local lastReportedHasNotifications = false
local viewRegistry = {}
local viewLeafIndex = {}
local windowStack = {}
local windowDefaultSelections = {}
local windowBackHandlers = {}
local windowStateCallbacks = {}
local lastReportedHasOpenWindow = nil
local lastReportedOpenWindowId = nil
local audioAdapter = nil
local backpackAdapter = nil
local currentScene = nil
local frameCache = nil
local frameCacheId = nil
local tipConnections = {}
local sharedOneLineTip = nil
local activeTipOwner = nil

local controller = {}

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

function controller.IsUsingGamepad(): boolean
	return isUsingGamepad()
end

local function playUiSound(groupName, soundName)
	if typeof(soundName) ~= "string" or soundName == "" then
		return
	end
	if audioAdapter and type(audioAdapter.Play) == "function" then
		audioAdapter:Play(soundName, groupName)
	end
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
	for _, callback in ipairs(table.clone(windowStateCallbacks)) do
		local ok, err = pcall(callback, hasOpen, openId)
		if not ok then
			warn(`[uiController] Window state callback failed: {tostring(err)}`)
		end
	end
end

local function countActiveNotifications()
	local count = 0
	for _, entry in pairs(NotificationStorage) do
		if entry.unit and entry.unit.Parent then
			count += 1
		end
	end
	return count
end

local function notifyNotificationStateChanged()
	local hasActive = countActiveNotifications() > 0
	if hasActive == lastReportedHasNotifications then
		return
	end
	lastReportedHasNotifications = hasActive
	for _, callback in ipairs(table.clone(notificationStateCallbacks)) do
		local ok, err = pcall(callback, hasActive)
		if not ok then
			warn(`[uiController] Notification state callback failed: {tostring(err)}`)
		end
	end
end

local backdropBlurTween = nil
local function setBackdropVisible(visible: boolean)
	MaskFrame.Visible = visible
	BackdropDim.Visible = visible
	local blur = Lighting:FindFirstChild("Blur")
	if blur and blur:IsA("BlurEffect") then
		if backdropBlurTween then
			backdropBlurTween:Cancel()
			backdropBlurTween = nil
		end
		if visible then
			blur.Enabled = true
			backdropBlurTween = TweenService:Create(
				blur,
				TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Size = 8 }
			)
			backdropBlurTween:Play()
		else
			backdropBlurTween = TweenService:Create(
				blur,
				TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Size = 0 }
			)
			backdropBlurTween.Completed:Once(function()
				if not BackdropDim.Visible then
					blur.Size = 0
					blur.Enabled = false
				end
			end)
			backdropBlurTween:Play()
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

	local mappedId = LEGACY_WINDOW_ALIASES[id] or id
	local registeredId = mappedId
	local registered = viewRegistry[registeredId]
	if not registered and not string.find(mappedId, "%.", 1, true) then
		local aliases = viewLeafIndex[mappedId]
		local matchingId
		if aliases then
			for _, aliasId in ipairs(aliases) do
				local candidate = viewRegistry[aliasId]
				if candidate and (not expectedKind or candidate.kind == expectedKind) then
					if matchingId then
						warn(`Ambiguous UI view id {mappedId}; use a path id instead`)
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

function controller.GetUIRoot()
	return UIRoot
end

function controller.GetUIFullscreen()
	return UIFullscreen
end

function controller.GetUIRuntime()
	return UIRuntime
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

function controller.HasActiveNotification(): boolean
	return countActiveNotifications() > 0
end

function controller.OnNotificationActiveChanged(callback: (boolean) -> ()): () -> ()
	if typeof(callback) ~= "function" then
		return function() end
	end
	table.insert(notificationStateCallbacks, callback)
	return function()
		local idx = table.find(notificationStateCallbacks, callback)
		if idx then
			table.remove(notificationStateCallbacks, idx)
		end
	end
end

function controller.SetWindowDefaultSelection(id: string, target: GuiObject?)
	local frame = resolveView(id, "Window")
	if not frame then
		return false
	end
	windowDefaultSelections[frame] = target
	return true
end

function controller.SetWindowBackHandler(id: string, handler: (() -> boolean)?)
	local frame = resolveView(id, "Window")
	if not frame then
		return false
	end
	windowBackHandlers[frame] = handler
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
		controller.CloseWindow(frameCacheId or frameCache.Name, false)
	else
		setBackdropVisible(false)
		syncBackpackForWindows()
		notifyWindowStateChanged()
	end
end

function controller.GetCurrentScene()
	return currentScene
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

-- Auto-register authored views under UIRoot folders
for _, child in ipairs(PersistentFolder:GetChildren()) do
	if child:IsA("GuiObject") then
		controller.RegisterView(`Persistent.{child.Name}`, child, { kind = "Persistent" })
	end
end
for _, child in ipairs(SceneFolder:GetChildren()) do
	if child:IsA("GuiObject") then
		controller.RegisterView(`Scene.{child.Name}`, child, { kind = "Scene" })
	end
end
for _, child in ipairs(WindowsFolder:GetChildren()) do
	if child:IsA("GuiObject") then
		controller.RegisterView(`Windows.{child.Name}`, child, { kind = "Window" })
	end
end
for _, child in ipairs(OverlayFolder:GetChildren()) do
	if child:IsA("GuiObject") and child ~= MaskFrame and child ~= RippleTemplate then
		controller.RegisterView(`Overlay.{child.Name}`, child, { kind = "Overlay" })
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

function controller.SetNotification(args: {
	text: string,
	soundName: string?,
	lastTime: number?,
	textColor: Color3?,
	channel: string?,
	priority: number?,
})
	local text = args.text
	local soundName = args.soundName
	local duration = args.lastTime or 3
	-- Keep high contrast espresso ink on the bright cream parchment notification scroll
	local textColor = Color3.fromRGB(54, 27, 11)
	local channel = args.channel
	local priority = args.priority or 0
	local template = Notifications.Templates.Template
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
		entry.count += 1
		entry.unit.Text = `{text} (x {entry.count})`
		if channel then
			entry.channel = channel
			entry.priority = priority
			notificationChannels[channel] = entry
		end
		refreshNotificationLifetime(entry, duration)
		return true
	end
	Util.Clone(template, NotificationBox, function(unit)
		unit.Text = text
		unit.Visible = true
		unit.TextColor3 = textColor
		controller.ScaleUnit(unit, 1.06)
		task.delay(0.14, function()
			if unit.Parent then
				controller.ScaleUnit(unit, 1)
			end
		end)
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
			notifyNotificationStateChanged()
		end)
		refreshNotificationLifetime(newEntry, duration)
		playUiSound("SFX", soundName)
	end)
	-- Notify after Util.Clone sets unit.Parent so countActiveNotifications sees the new toast immediately.
	notifyNotificationStateChanged()
	return true
end

local function handleBackOrClose()
	if not frameCache then
		return
	end
	local backHandler = windowBackHandlers[frameCache]
	if backHandler and backHandler() == true then
		return
	end
	controller.CloseWindow(frameCacheId or frameCache.Name, false)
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
		context.Parent = UIRuntime

		local closeAction = Instance.new("InputAction")
		closeAction.Name = "ClosePanel"
		closeAction.Type = Enum.InputActionType.Bool
		closeAction.Parent = context
		createCloseInputBinding(closeAction, "KeyboardEscape", Enum.KeyCode.Escape)
		createCloseInputBinding(closeAction, "GamepadB", Enum.KeyCode.ButtonB)
		closeAction.Pressed:Connect(handleBackOrClose)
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

function controller.HideActiveTooltip()
	activeTipOwner = nil
	if sharedOneLineTip and sharedOneLineTip.Parent then
		sharedOneLineTip.Visible = false
	end
end

function controller.OpenFrame(name, noJump)
	local frame, resolvedId = resolveView(name, "Window")
	if not frame then
		warn(`There is no window {tostring(name)}`)
		return nil
	end

	controller.HideActiveTooltip()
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
	setBackdropVisible(true)
	frame.Visible = true
	if not noJump then
		controller.SetUnitJump(frame, 0.04)
	end

	if not bindCloseInputAction() then
		ContextActionService:BindActionAtPriority("GAMEPAD_CLOSE_FRAME", function(_, state)
			if state == Enum.UserInputState.Begin then
				handleBackOrClose()
				return Enum.ContextActionResult.Sink
			end
			return Enum.ContextActionResult.Pass
		end, false, 3000, Enum.KeyCode.ButtonB, Enum.KeyCode.Escape)
	end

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

local function isEffectivelyVisible(obj: Instance, stopAt: Instance): boolean
	local current: Instance? = obj
	while current and current ~= stopAt do
		if current:IsA("GuiObject") and not current.Visible then
			return false
		end
		current = current.Parent
	end
	return true
end

function controller.CloseFrame(name, restorePrevious)
	local frame, resolvedId
	if name then
		frame, resolvedId = resolveView(name, "Window")
	end

	-- Closing a non-active window must not tear down the active window's backdrop or input bindings.
	if frame and frameCache and frame ~= frameCache then
		frame.Visible = false
		if resolvedId then
			for index = #windowStack, 1, -1 do
				if windowStack[index] == resolvedId then
					table.remove(windowStack, index)
				end
			end
		end
		return true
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

	if frameCache ~= nil then
		return true
	end

	setBackdropVisible(false)

	if growthFrameSelectionConnection then
		growthFrameSelectionConnection:Disconnect()
		growthFrameSelectionConnection = nil
	end

	ContextActionService:UnbindAction("GAMEPAD_CLOSE_FRAME")
	if closeInputContext then
		closeInputContext.Enabled = false
	end
	ContextActionService:UnbindAction("GROWTH_PANEL_SWITCH_TAB")
	controller.HideActiveTooltip()
	syncBackpackForWindows()
	-- Notify listeners first so HUD views become visible before gamepad focus restoration.
	notifyWindowStateChanged()

	local savedFocus = previousSelectedObject
	previousSelectedObject = nil
	if isUsingGamepad() then
		local targetFocus = if savedFocus
				and savedFocus:IsDescendantOf(UIRoot)
				and savedFocus:IsA("GuiObject")
				and savedFocus.Visible
				and isEffectivelyVisible(savedFocus, UIRoot)
			then savedFocus
			else nil
		if not targetFocus then
			local topNav = PersistentFolder:FindFirstChild("TopNav")
			local moreBtn = topNav and topNav:FindFirstChild("MoreButton")
			local collectionBtn = topNav and topNav:FindFirstChild("CollectionButton")
			if moreBtn and moreBtn:IsA("GuiObject") and moreBtn.Visible and isEffectivelyVisible(moreBtn, UIRoot) then
				targetFocus = moreBtn
			elseif
				collectionBtn
				and collectionBtn:IsA("GuiObject")
				and collectionBtn.Visible
				and isEffectivelyVisible(collectionBtn, UIRoot)
			then
				targetFocus = collectionBtn
			end
		end
		GuiService.SelectedObject = targetFocus
	end
	return true
end

function controller.OpenWindow(id, noJump)
	return controller.OpenFrame(id, noJump)
end

function controller.CloseWindow(id, restorePrevious)
	return controller.CloseFrame(id, restorePrevious)
end

function controller.ConfigureGrowthFrameGamepad(frame)
	local detailOverlay = frame:FindFirstChild("DetailOverlay")
	local searchRoot = if detailOverlay
			and detailOverlay:IsA("GuiObject")
			and detailOverlay.Visible
		then detailOverlay
		else frame

	local buttons = {}
	local tabs = {}
	for _, descendant in ipairs(searchRoot:GetDescendants()) do
		if
			not descendant:IsA("GuiButton")
			or descendant.Name == "CloseButton"
			or descendant.Name == "X"
			or descendant.Name == "TouchHitTarget"
		then
			continue
		end
		if not descendant.Visible or not isEffectivelyVisible(descendant, searchRoot) then
			continue
		end
		if not descendant.Selectable then
			continue
		end

		table.insert(buttons, descendant)
		if string.find(descendant.Name, "Tab", 1, true) and descendant:GetAttribute("GrowthCategory") ~= nil then
			table.insert(tabs, descendant)
		end
	end

	table.sort(buttons, function(a, b)
		local aPos = a.AbsolutePosition
		local bPos = b.AbsolutePosition
		if math.abs(aPos.Y - bPos.Y) > 8 then
			return aPos.Y < bPos.Y
		end
		return aPos.X < bPos.X
	end)
	table.sort(tabs, function(a, b)
		return a.AbsolutePosition.X < b.AbsolutePosition.X
	end)

	for _, button in ipairs(buttons) do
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

	ContextActionService:UnbindAction("GROWTH_PANEL_SWITCH_TAB")
	if #tabs > 1 and searchRoot == frame then
		ContextActionService:BindActionAtPriority("GROWTH_PANEL_SWITCH_TAB", function(_, inputState, inputObject)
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
			local direction = if inputObject.KeyCode == Enum.KeyCode.ButtonL1 then -1 else 1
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

	local defaultTarget = windowDefaultSelections[frame]
	if
		defaultTarget
		and defaultTarget:IsDescendantOf(searchRoot)
		and defaultTarget.Visible
		and isEffectivelyVisible(defaultTarget, searchRoot)
	then
		GuiService.SelectedObject = defaultTarget
	else
		GuiService.SelectedObject = buttons[1]
	end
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

local function removeButtonConn(btn)
	local buttonConnections = connections[btn]
	if not buttonConnections then
		return
	end
	for _, conn in pairs(buttonConnections) do
		conn:Disconnect()
	end
	connections[btn] = nil
	btnRecalls[btn] = nil
	buttonCooldowns[btn] = nil
end

-- Non-darkening light spotlight ring on the guided target button (never obscures the coin table).
function controller.SetGuideButton(btn, frame)
	frame = frame or btn
	if btn then
		if guideFrame and guideFrame ~= frame then
			controller.SetGuideButton(nil)
		end

		if guideRipple and guideRipple.Parent then
			guideRipple:Destroy()
		end
		if guideRippleTween then
			guideRippleTween:Cancel()
			guideRippleTween = nil
		end
		guideRippleToken += 1
		guideRipple = RippleTemplate:Clone()
		guideRipple.Name = "ActiveGuideRipple"
		guideRipple.AnchorPoint = Vector2.new(0.5, 0.5)
		guideRipple.Position = UDim2.fromScale(0.5, 0.5)
		guideRipple.Size = UDim2.fromScale(1.25, 1.25)
		guideRipple.ScaleType = Enum.ScaleType.Fit
		guideRipple.ImageTransparency = 0.15
		guideRipple.ZIndex = math.max(btn.ZIndex + 6, 15)
		local aspect = guideRipple:FindFirstChildOfClass("UIAspectRatioConstraint")
		if not aspect then
			aspect = Instance.new("UIAspectRatioConstraint")
			aspect.Parent = guideRipple
		end
		aspect.AspectRatio = 1
		aspect.AspectType = Enum.AspectType.FitWithinMaxSize
		aspect.DominantAxis = Enum.DominantAxis.Height
		guideRipple.Visible = true
		guideRipple.Parent = btn

		local currentRipple = guideRipple
		local currentToken = guideRippleToken
		local function playGuideRippleTween()
			if guideRipple ~= currentRipple or guideRippleToken ~= currentToken or not currentRipple.Parent then
				return
			end
			currentRipple.Size = UDim2.fromScale(1.25, 1.25)
			currentRipple.ImageTransparency = 0.12
			guideRippleTween = TweenService:Create(
				currentRipple,
				TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{
					Size = UDim2.fromScale(0.42, 0.42),
					ImageTransparency = 0.85,
				}
			)
			guideRippleTween:Play()
			guideRippleTween.Completed:Once(function()
				if guideRipple ~= currentRipple or guideRippleToken ~= currentToken or not currentRipple.Parent then
					return
				end
				task.delay(0.22, playGuideRippleTween)
			end)
		end
		playGuideRippleTween()
	else
		guideRippleToken += 1
		if guideRippleTween then
			guideRippleTween:Cancel()
			guideRippleTween = nil
		end
		if guideRipple and guideRipple.Parent then
			guideRipple:Destroy()
		end
		guideRipple = nil
	end
	guideFrame = frame
end

function controller.SetButtonHoverAndClick(btn, fun, playSound)
	if connections[btn] then
		removeButtonConn(btn)
	end
	local conns = {}
	btnRecalls[btn] = fun
	local scale = 1
	local rotateIcon = btn:FindFirstChild("RotateIcon", true)
	local baseRotation = if rotateIcon and rotateIcon:IsA("GuiObject") then rotateIcon.Rotation else 0

	conns.MouseEnter = btn.MouseEnter:Connect(function()
		if not btn.Active or not btn.Interactable then
			return
		end
		controller.ScaleUnit(btn, scale + 0.05)
		playUiSound("SFX", "hoverBtn")
		if rotateIcon and rotateIcon:IsA("GuiObject") then
			controller.RotateUnit(rotateIcon, baseRotation + math.random(-14, 14))
		end
	end)

	conns.MouseLeave = btn.MouseLeave:Connect(function()
		controller.ScaleUnit(btn, scale)
		if rotateIcon and rotateIcon:IsA("GuiObject") then
			controller.RotateUnit(rotateIcon, baseRotation)
		end
	end)

	local targetBtn = if btn:IsA("GuiButton") then btn else btn:FindFirstChildWhichIsA("GuiButton")
	if not targetBtn then
		targetBtn = Instance.new("TextButton")
		targetBtn.Name = "clickBtn"
		targetBtn.AutoButtonColor = false
		targetBtn.Size = UDim2.fromScale(1, 1)
		targetBtn.BackgroundTransparency = 1
		targetBtn.ZIndex = btn.ZIndex + 1
		targetBtn.Text = ""
		targetBtn.Parent = btn
	end

	conns.InputBegan = targetBtn.InputBegan:Connect(function(inputObject)
		if not btn.Active or not btn.Interactable then
			return
		end
		if
			inputObject.UserInputType == Enum.UserInputType.MouseButton1
			or inputObject.UserInputType == Enum.UserInputType.Touch
		then
			controller.ScaleUnit(btn, scale - 0.045)
		end
	end)

	conns.InputEnded = targetBtn.InputEnded:Connect(function(inputObject)
		if
			inputObject.UserInputType == Enum.UserInputType.MouseButton1
			or inputObject.UserInputType == Enum.UserInputType.Touch
		then
			controller.ScaleUnit(btn, scale)
		end
	end)

	conns.SelectionGained = targetBtn.SelectionGained:Connect(function()
		controller.ScaleUnit(btn, scale + 0.04)
	end)
	conns.SelectionLost = targetBtn.SelectionLost:Connect(function()
		controller.ScaleUnit(btn, scale)
	end)

	-- Button Contract: Activated is the single semantic action for mouse, touch, and gamepad.
	conns.Activated = targetBtn.Activated:Connect(function()
		if not btn.Active or not btn.Interactable then
			return
		end
		local now = os.clock()
		local lastFired = buttonCooldowns[btn] or 0
		if now - lastFired < BUTTON_DEBOUNCE_SECONDS then
			return
		end
		buttonCooldowns[btn] = now
		if fun then
			fun()
			if playSound ~= false then
				playUiSound("SFX", "clickBtn")
			end
			local redDot = btn:FindFirstChild("redDot")
			if redDot and redDot:IsA("GuiObject") then
				redDot.Visible = false
			end
		end
	end)

	conns.AncestryChanged = btn.AncestryChanged:Connect(function(_, parent)
		if not parent then
			removeButtonConn(btn)
		end
	end)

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
	delta = delta or 0.1
	controller.ScaleUnit(unit, 1 + delta)
	task.delay(0.16, function()
		if unit and unit.Parent then
			controller.ScaleUnit(unit, 1)
		end
	end)
end

function controller.ScaleUnit(unit, scale)
	local uiScale = unit:FindFirstChild("UIScale")
	if not uiScale then
		uiScale = Instance.new("UIScale")
		uiScale.Parent = unit
	end
	local tween = TweenService:Create(uiScale, TweenInfo.new(0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Scale = scale,
	})
	tween:Play()
	return tween
end

function controller.RotateUnit(unit, rotate)
	local tween = TweenService:Create(unit, TweenInfo.new(0.16), { Rotation = rotate })
	tween:Play()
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

local function ensureSharedOneLineTip(tipFrameName)
	if sharedOneLineTip and sharedOneLineTip.Parent then
		return sharedOneLineTip
	end
	local template = ToolTips:FindFirstChild(tipFrameName or "OneLineTip")
	if not template then
		return nil
	end
	template.Visible = false
	sharedOneLineTip = template:Clone()
	sharedOneLineTip.Name = "ActiveOneLineTip"
	sharedOneLineTip.Visible = false
	sharedOneLineTip.Parent = ToolTips
	return sharedOneLineTip
end

local function positionOneLineTip(tipFrame, anchorScreenPos)
	local containerPos = ToolTips.AbsolutePosition
	local containerSize = ToolTips.AbsoluteSize
	if containerSize.X <= 0 or containerSize.Y <= 0 then
		local camera = Workspace.CurrentCamera
		containerSize = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	end
	local localAnchor = anchorScreenPos - containerPos
	local tipSize = tipFrame.AbsoluteSize
	local tipWidth = math.max(tipSize.X, containerSize.X * 0.16)
	local tipHeight = math.max(tipSize.Y, containerSize.Y * 0.045)
	local margin = math.max(containerSize.Y * 0.014, 6)
	local verticalGap = math.max(containerSize.Y * 0.02, 8)

	local desiredX = localAnchor.X - tipWidth * 0.5
	local desiredY = localAnchor.Y - tipHeight - verticalGap
	if desiredY < margin then
		desiredY = localAnchor.Y + verticalGap * 1.4
	end

	desiredX = math.clamp(desiredX, margin, math.max(margin, containerSize.X - tipWidth - margin))
	desiredY = math.clamp(desiredY, margin, math.max(margin, containerSize.Y - tipHeight - margin))

	tipFrame.AnchorPoint = Vector2.new(0, 0)
	tipFrame.Position =
		UDim2.fromScale(desiredX / math.max(containerSize.X, 1), desiredY / math.max(containerSize.Y, 1))
end

-- Single pointer/focus-following tooltip clamped inside safe ToolTips bounds.
function controller.SetOneLineTip(frame, args)
	local tipFrame = ensureSharedOneLineTip(args.frameName or "OneLineTip")
	if not tipFrame then
		return nil
	end

	local existing = tipConnections[frame]
	if existing then
		existing.text = args.text
		if activeTipOwner == frame and tipFrame.Visible then
			tipFrame.TextLabel.Text = args.text
		end
		return tipFrame
	end

	local state = {
		text = args.text,
		conns = {},
	}

	local function showForAnchor(anchorPos)
		if not frame.Parent or not frame.Visible then
			return
		end
		activeTipOwner = frame
		tipFrame.TextLabel.Text = state.text
		tipFrame.Visible = true
		local uiScale = tipFrame:FindFirstChild("UIScale")
		if uiScale then
			-- Position at full 1.0x scale so clamping accounts for the final animated bounds.
			uiScale.Scale = 1
		end
		positionOneLineTip(tipFrame, anchorPos)
		if uiScale then
			uiScale.Scale = 0.85
			TweenService:Create(uiScale, TweenInfo.new(0.1, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
				Scale = 1,
			}):Play()
		end
	end

	local function hideIfOwner()
		if activeTipOwner ~= frame then
			return
		end
		activeTipOwner = nil
		tipFrame.Visible = false
	end

	state.conns.MouseEnter = frame.MouseEnter:Connect(function()
		local anchor = frame.AbsolutePosition + Vector2.new(frame.AbsoluteSize.X * 0.5, 0)
		showForAnchor(anchor)
	end)
	state.conns.MouseLeave = frame.MouseLeave:Connect(hideIfOwner)
	state.conns.InputBegan = frame.InputBegan:Connect(function(inputObj)
		if inputObj.UserInputType == Enum.UserInputType.Touch then
			local anchor = frame.AbsolutePosition + Vector2.new(frame.AbsoluteSize.X * 0.5, 0)
			showForAnchor(anchor)
		end
	end)
	state.conns.InputEnded = frame.InputEnded:Connect(function(inputObj)
		if inputObj.UserInputType == Enum.UserInputType.Touch then
			hideIfOwner()
		end
	end)
	state.conns.SelectionGained = frame.SelectionGained:Connect(function()
		local anchor = frame.AbsolutePosition + Vector2.new(frame.AbsoluteSize.X * 0.5, 0)
		showForAnchor(anchor)
	end)
	state.conns.SelectionLost = frame.SelectionLost:Connect(hideIfOwner)
	state.conns.AncestryChanged = frame.AncestryChanged:Connect(function(_, parent)
		if parent then
			return
		end
		hideIfOwner()
		for _, conn in pairs(state.conns) do
			conn:Disconnect()
		end
		tipConnections[frame] = nil
	end)

	tipConnections[frame] = state
	return tipFrame
end

----[[ timer module ]]----
local TimedLabel = {}
local timerScheduleStarted = false

local function updateTimerLabel(textLabel, counterInfo)
	local remaining = counterInfo.startTime + counterInfo.duration - os.time()
	if typeof(counterInfo.format) == "function" then
		textLabel.Text = counterInfo.format(remaining)
	elseif counterInfo.format == "clock" then
		textLabel.Text = Util.FormatCountDown(remaining, true)
	else
		textLabel.Text = tostring(remaining)
	end
end

local function ensureTimerSchedule()
	if timerScheduleStarted then
		return
	end
	timerScheduleStarted = true
	ScheduleModule.AddSchedule(1, function()
		for textLabel, counterInfo in pairs(TimedLabel) do
			if counterInfo.startTime + counterInfo.duration < os.time() then
				TimedLabel[textLabel] = nil
				if counterInfo.callback then
					counterInfo.callback()
				end
			else
				updateTimerLabel(textLabel, counterInfo)
				if counterInfo.duringCallback then
					counterInfo.duringCallback(counterInfo.startTime + counterInfo.duration - os.time())
				end
			end
		end
	end)
end

function controller.AddTimerLabel(args)
	ensureTimerSchedule()
	local startTime = args.startTime or os.time()
	local format = args.format or "clock"
	TimedLabel[args.textLabel] = {
		startTime = startTime,
		duration = args.duration,
		callback = args.callback,
		duringCallback = args.duringCallback,
		format = format,
	}
	updateTimerLabel(args.textLabel, TimedLabel[args.textLabel])
end

function controller.CancelTimer(args)
	TimedLabel[args.textLabel] = nil
end

function controller.GetTimer(args)
	return TimedLabel[args.textLabel]
end

function controller.GetNearestGrowthButton(sourceButton, buttons, direction)
	local sourceCenter = sourceButton.AbsolutePosition + sourceButton.AbsoluteSize * 0.5
	local nearestButton
	local nearestScore
	for _, candidate in ipairs(buttons) do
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

return controller
