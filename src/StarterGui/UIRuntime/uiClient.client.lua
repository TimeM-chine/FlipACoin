---- services ----
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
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
local COLLAPSIBLE_NAV_BUTTONS = { "ProfileButton", "BoostsButton", "SettingsButton" }
local isNarrowNavMode = false

-- Keep authoritative roots active
UIRoot.Enabled = true
UIFullscreen.Enabled = true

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

local originalNavButtonLayouts = {}
for _, btnName in ipairs(COLLAPSIBLE_NAV_BUTTONS) do
	local btn = TopNav:FindFirstChild(btnName) or MoreDrawer:FindFirstChild(btnName)
	if btn and btn:IsA("GuiObject") then
		originalNavButtonLayouts[btn] = {
			size = btn.Size,
			sizeConstraint = btn.SizeConstraint,
		}
	end
end

-- Responsive TopNav collapse: toggle secondary entries into MoreDrawer on narrow viewports using pure Scale.
local function applyTopNavResponsiveLayout()
	local camera = Workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	local narrow = viewport.X <= NARROW_NAV_WIDTH
	isNarrowNavMode = narrow

	if narrow then
		MoreButton.Visible = true
		for _, btnName in ipairs(COLLAPSIBLE_NAV_BUTTONS) do
			local btn = TopNav:FindFirstChild(btnName) or MoreDrawer:FindFirstChild(btnName)
			if btn and btn:IsA("GuiObject") then
				btn.Parent = MoreDrawer
				btn.SizeConstraint = Enum.SizeConstraint.RelativeXY
				btn.Size = UDim2.fromScale(1, 0.295)
				btn.Visible = true
			end
		end
	else
		MoreButton.Visible = false
		MoreDrawer.Visible = false
		for _, btnName in ipairs(COLLAPSIBLE_NAV_BUTTONS) do
			local btn = MoreDrawer:FindFirstChild(btnName) or TopNav:FindFirstChild(btnName)
			if btn and btn:IsA("GuiObject") then
				local original = originalNavButtonLayouts[btn]
				btn.Parent = TopNav
				if original then
					btn.SizeConstraint = original.sizeConstraint
					btn.Size = original.size
				end
				btn.Visible = true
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
