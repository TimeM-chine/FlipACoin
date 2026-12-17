---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

---- requires ----
local SystemMgr = require(Replicated.Systems.SystemMgr)
local ClientData = require(Replicated.Systems.ClientData)
local Keys = require(Replicated.configs.Keys)

---- ui variables ----
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local UIRuntime = PlayerGui:WaitForChild("UIRuntime")
local UIRoot = PlayerGui:WaitForChild("UIRoot")
local uiController = require(UIRuntime:WaitForChild("uiController"))
local TopNav = UIRoot:WaitForChild("Persistent"):WaitForChild("TopNav")
local SettingWindow = UIRoot:WaitForChild("Windows"):WaitForChild("Settings")
local SettingRows = SettingWindow:WaitForChild("Body"):WaitForChild("Rows")
local SettingCloseButton = SettingWindow:WaitForChild("Header"):WaitForChild("CloseButton")

---- logic variables ----
local MENU_KEYS = { "sfx", "bgm" }
local ON_COLOR = Color3.fromRGB(46, 174, 86)
local OFF_COLOR = Color3.fromRGB(168, 62, 54)
local SWITCH_TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local SettingUi = {}
local initialized = false
local pendingSettings = {}
local pendingSettingTokens = {}
local SETTING_PENDING_TIMEOUT_SECONDS = 1.2

local function isSettingEnabled(value)
	return value == 1 or value == true
end

local function updateToggleVisual(toggleButton: TextButton, enabled: boolean, animate: boolean?)
	local targetColor = if enabled then ON_COLOR else OFF_COLOR
	local knob = toggleButton:FindFirstChild("Knob")
	local stateLbl = toggleButton:FindFirstChild("StateLabel")

	if knob and knob:IsA("GuiObject") and stateLbl and stateLbl:IsA("TextLabel") then
		toggleButton.Text = ""
		stateLbl.Text = if enabled then "ON" else "OFF"
		local knobPos = if enabled then UDim2.fromScale(0.79, 0.5) else UDim2.fromScale(0.21, 0.5)
		local lblPos = if enabled then UDim2.fromScale(0.34, 0.5) else UDim2.fromScale(0.66, 0.5)
		stateLbl.Position = lblPos
		if animate then
			TweenService:Create(toggleButton, SWITCH_TWEEN, { BackgroundColor3 = targetColor }):Play()
			TweenService:Create(knob, SWITCH_TWEEN, { Position = knobPos }):Play()
		else
			toggleButton.BackgroundColor3 = targetColor
			knob.Position = knobPos
		end
	else
		toggleButton.Text = if enabled then "ON" else "OFF"
		toggleButton.BackgroundColor3 = targetColor
	end
end

function SettingUi.Init()
	if initialized then
		return
	end
	initialized = true

	SettingWindow.Visible = false

	local settingsNavButton = TopNav:FindFirstChild("SettingsButton", true)
	if settingsNavButton and settingsNavButton:IsA("GuiButton") then
		uiController.BindButton(settingsNavButton, function()
			if uiController.GetOpenWindowId() == "Windows.Settings" then
				uiController.CloseWindow("Windows.Settings")
			else
				uiController.OpenWindow("Windows.Settings")
			end
		end)
	end

	uiController.BindButton(SettingCloseButton, function()
		uiController.CloseWindow("Windows.Settings")
	end)

	local settingsData = ClientData:GetOneData(Keys.DataKey.settingsData) or {}
	for _, name in ipairs(MENU_KEYS) do
		local row = SettingRows:FindFirstChild(name)
		if not row then
			continue
		end
		local toggle = row:FindFirstChild("ToggleButton")
		if not toggle or not toggle:IsA("TextButton") then
			continue
		end

		local initialValue = settingsData[name]
		updateToggleVisual(toggle, isSettingEnabled(initialValue))
		SettingUi.ChangeSetting({
			settingName = name,
			value = initialValue,
		})

		uiController.BindButton(toggle, function()
			if pendingSettings[name] then
				return
			end
			local currentSettings = ClientData:GetOneData(Keys.DataKey.settingsData) or {}
			local oldValue = currentSettings[name]
			local newValue
			if oldValue == 0 then
				newValue = 1
			elseif oldValue == 1 then
				newValue = 0
			elseif oldValue == false then
				newValue = true
			else
				newValue = false
			end

			pendingSettings[name] = true
			pendingSettingTokens[name] = (pendingSettingTokens[name] or 0) + 1
			local token = pendingSettingTokens[name]
			SystemMgr.systems.SettingSystem.Server:ChangeSetting({
				settingName = name,
				value = newValue,
			})
			updateToggleVisual(toggle, isSettingEnabled(newValue), true)
			task.delay(SETTING_PENDING_TIMEOUT_SECONDS, function()
				if pendingSettingTokens[name] == token and pendingSettings[name] then
					pendingSettings[name] = nil
					local latest = ClientData:GetOneData(Keys.DataKey.settingsData) or {}
					updateToggleVisual(toggle, isSettingEnabled(latest[name]), true)
				end
			end)
		end)
	end

	local bgm = SoundService:FindFirstChild("bgm")
	if bgm and bgm:IsA("Sound") then
		bgm:Play()
	end
end

function SettingUi.ChangeSetting(args)
	local settingName = args.settingName
	local value = args.value
	pendingSettings[settingName] = nil

	local row = SettingRows:FindFirstChild(settingName)
	local toggle = row and row:FindFirstChild("ToggleButton")
	if toggle and toggle:IsA("TextButton") then
		updateToggleVisual(toggle, isSettingEnabled(value), true)
	end

	if settingName == "sfx" then
		SystemMgr.systems.MusicSystem:SetSfxVolume(value)
	elseif settingName == "bgm" then
		SystemMgr.systems.MusicSystem:SetBgmVolume(value)
	elseif settingName == "weatherSfx" then
		SystemMgr.systems.MusicSystem:SetWeatherSfxVolume(value)
	end
end

return SettingUi
