---- services ----
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)

---- requires ----
local uiController = require(script.Parent:WaitForChild("uiController"))

---- variables ----
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local UIRoot = PlayerGui:WaitForChild("UIRoot")
local UIFullscreen = PlayerGui:WaitForChild("UIFullscreen")
local TopNav = UIRoot:WaitForChild("Persistent"):WaitForChild("TopNav")
local MoreButton = TopNav:WaitForChild("MoreButton")
local DrawerHost = TopNav:WaitForChild("DrawerHost")
local MoreDrawer = DrawerHost:WaitForChild("MoreDrawer")

local NARROW_NAV_WIDTH = 1120
local COLLAPSIBLE_NAV_BUTTONS = { "ProfileButton", "BoostsButton", "SettingsButton", "StudioQAButton" }
local IsStudio = RunService:IsStudio()
local isNarrowNavMode = false

-- Keep authoritative roots active and legacy Main disabled
UIRoot.Enabled = true
UIFullscreen.Enabled = true
local legacyMain = PlayerGui:FindFirstChild("Main")
if legacyMain and legacyMain:IsA("ScreenGui") then
	legacyMain.Enabled = false
end

local notifications = PlayerGui:FindFirstChild("Notifications")
if notifications then
	local tipFrame = notifications:FindFirstChild("TipFrame")
	if tipFrame and tipFrame:IsA("GuiObject") then
		tipFrame.Visible = false
	end
end

-- Inject optional audio adapter so uiController never requires gameplay systems
local systemMgr
uiController.SetAudioAdapter({
	Play = function(_, soundName, groupName)
		if not systemMgr then
			systemMgr = require(Replicated.Systems.SystemMgr)
		end
		systemMgr.systems.MusicSystem:PlayLocalSfx({
			musicGroup = groupName or "SFX",
			musicName = soundName,
		})
	end,
})

local function applyResponsiveScales(viewport: Vector2)
	local hudScale = math.clamp(math.min(viewport.X / 1280, viewport.Y / 720), 0.56, 1.38)
	local hud = UIRoot:FindFirstChild("Scene") and UIRoot.Scene:FindFirstChild("CoinFlipHUD")
	local overlay = UIRoot:FindFirstChild("Overlay")
	local notifBox = notifications and notifications:FindFirstChild("Box")

	local hudTargets = { TopNav }
	if hud then
		for _, childName in ipairs({ "TopLeft", "GoalBar", "BottomCenter", "UpgradePanel" }) do
			local c = hud:FindFirstChild(childName)
			if c then
				table.insert(hudTargets, c)
			end
		end
	end
	if overlay then
		for _, childName in ipairs({ "GuidePrompt", "UnlockBanner", "FirstMultiCoinBanner" }) do
			local c = overlay:FindFirstChild(childName)
			if c then
				table.insert(hudTargets, c)
			end
		end
		local guide = overlay:FindFirstChild("GuidePrompt")
		if guide and guide:IsA("GuiObject") then
			guide.Position = UDim2.new(0.44, 0, 1, -math.round(132 * hudScale))
		end
	end
	if notifBox then
		table.insert(hudTargets, notifBox)
	end

	for _, target in ipairs(hudTargets) do
		local sc = target:FindFirstChild("ResponsiveScale")
		if sc and sc:IsA("UIScale") then
			sc.Scale = hudScale
		end
	end

	local windowsFolder = UIRoot:FindFirstChild("Windows")
	if windowsFolder then
		for _, win in ipairs(windowsFolder:GetChildren()) do
			if win:IsA("GuiObject") then
				local sc = win:FindFirstChild("ResponsiveScale")
				if sc and sc:IsA("UIScale") then
					local baseW = math.max(win.Size.X.Offset, 400)
					local baseH = math.max(win.Size.Y.Offset, 240)
					local fitW = (viewport.X - 28) / baseW
					local fitH = (viewport.Y - 64) / baseH
					sc.Scale = math.clamp(math.min(fitW, fitH, hudScale), 0.52, 1.38)
				end
			end
		end
	end
end

-- Responsive TopNav layout + dynamic viewport UIScale (crisp 1.38x on 1080p, snug on narrow phones)
local function applyTopNavResponsiveLayout()
	local camera = Workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	local narrow = viewport.X <= NARROW_NAV_WIDTH
	isNarrowNavMode = narrow

	applyResponsiveScales(viewport)

	local collectionBtn = TopNav:FindFirstChild("CollectionButton")
	local rebirthBtn = TopNav:FindFirstChild("RebirthButton")
	if narrow then
		MoreButton.Visible = true
		TopNav.Size = UDim2.new(0, 336, 0, 44)
		if collectionBtn and collectionBtn:IsA("GuiObject") then
			collectionBtn.Size = UDim2.new(0, 124, 0, 42)
		end
		if rebirthBtn and rebirthBtn:IsA("GuiObject") then
			rebirthBtn.Size = UDim2.new(0, 106, 0, 42)
		end
		MoreButton.Size = UDim2.new(0, 90, 0, 42)
		local visibleDrawerCount = 0
		for _, btnName in ipairs(COLLAPSIBLE_NAV_BUTTONS) do
			local btn = TopNav:FindFirstChild(btnName) or MoreDrawer:FindFirstChild(btnName)
			if btn and btn:IsA("GuiObject") then
				btn.Parent = MoreDrawer
				btn.Size = UDim2.new(1, 0, 0, 38)
				local show = if btnName == "StudioQAButton" then IsStudio else true
				btn.Visible = show
				if show then
					visibleDrawerCount += 1
				end
			end
		end
		MoreDrawer.Size = UDim2.new(0, 156, 0, 16 + visibleDrawerCount * 44)
	else
		MoreButton.Visible = false
		MoreDrawer.Visible = false
		local widths = {
			CollectionButton = 118,
			RebirthButton = 102,
			ProfileButton = 90,
			BoostsButton = 92,
			SettingsButton = 98,
			StudioQAButton = 68,
		}
		TopNav.Size = UDim2.new(0, if IsStudio then 598 else 522, 0, 44)
		if collectionBtn and collectionBtn:IsA("GuiObject") then
			collectionBtn.Size = UDim2.new(0, widths.CollectionButton, 0, 42)
		end
		if rebirthBtn and rebirthBtn:IsA("GuiObject") then
			rebirthBtn.Size = UDim2.new(0, widths.RebirthButton, 0, 42)
		end
		for _, btnName in ipairs(COLLAPSIBLE_NAV_BUTTONS) do
			local btn = MoreDrawer:FindFirstChild(btnName) or TopNav:FindFirstChild(btnName)
			if btn and btn:IsA("GuiObject") then
				btn.Parent = TopNav
				btn.Size = UDim2.new(0, widths[btnName] or 96, 0, 42)
				btn.Visible = if btnName == "StudioQAButton" then IsStudio else true
			end
		end
	end
end

uiController.BindButton(MoreButton, function()
	if not isNarrowNavMode then
		MoreDrawer.Visible = false
		return
	end
	MoreDrawer.Visible = not MoreDrawer.Visible
end)

uiController.OnWindowStateChanged(function(hasOpenWindow)
	if hasOpenWindow then
		MoreDrawer.Visible = false
	end
end)

applyTopNavResponsiveLayout()

local viewportConn
local function bindViewportResize()
	if viewportConn then
		viewportConn:Disconnect()
		viewportConn = nil
	end
	local camera = Workspace.CurrentCamera
	if camera then
		viewportConn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(applyTopNavResponsiveLayout)
	end
end
bindViewportResize()
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	bindViewportResize()
	applyTopNavResponsiveLayout()
end)

-- Disable default reset button asynchronously so we never block UI init
task.spawn(function()
	local registered = false
	repeat
		task.wait(1)
		registered = pcall(StarterGui.SetCore, StarterGui, "ResetButtonCallback", false)
	until registered
end)

-- Disable default touch movement controls since Flip A Coin is seated
if UserInputService.TouchEnabled then
	GuiService.TouchControlsEnabled = false

	local touchGui = PlayerGui:FindFirstChild("TouchGui")
	if touchGui and touchGui:IsA("ScreenGui") then
		touchGui.Enabled = false
	end

	PlayerGui.ChildAdded:Connect(function(child)
		if child.Name == "TouchGui" and child:IsA("ScreenGui") then
			child.Enabled = false
		end
	end)

	local playerScripts = LocalPlayer:WaitForChild("PlayerScripts")
	local playerModule = playerScripts:FindFirstChild("PlayerModule")
	if playerModule then
		local controls = require(playerModule):GetControls()
		controls:Disable()
	end
end
