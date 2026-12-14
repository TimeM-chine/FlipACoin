--[[
--Author: TimeM_chine
--Created Date: Wed Feb 21 2024
--Description: init.lua
--Version: 1.1
--Last Modified: 2024-04-24 4:19:09
--]]

---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

---- requires ----
local SettingPresets = require(script.Presets)
local Types = require(Replicated.configs.Types)
local Keys = require(Replicated.configs.Keys)
local Util = require(Replicated.modules.Util)

---- common variables ----
local IsServer = RunService:IsServer()
local SENDER, SystemMgr

---- server variables ----
local PlayerServerClass

---- client variables ----
local LocalPlayer, ClientData
local SettingUi: any = { pendingCalls = {} }
setmetatable(SettingUi, Types.mt)

local SettingSystem = {
	localOnlyMethods = {
		"GetSettingValue",
		"GetParticleRateFactor",
	},
	RemoteMethods = {
		ClientToServer = {
			"ChangeSetting",
		},
		ServerToClient = {
			"ChangeSetting",
			"SyncSettings",
		},
	},
	players = {},
	tasks = {},
	IsLoaded = false,
}
SettingSystem.__index = SettingSystem

if IsServer then
	SettingSystem.Client = setmetatable({}, SettingSystem)
	-- Template.AllClients = setmetatable({}, Template)
	local ServerStorage = game:GetService("ServerStorage")
	PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)
else
	SettingSystem.Server = setmetatable({}, SettingSystem)
	LocalPlayer = Players.LocalPlayer
	ClientData = require(Replicated.Systems.ClientData)
end

function GetSystemMgr()
	if not SystemMgr then
		SystemMgr = require(Replicated.Systems.SystemMgr)
		SENDER = SystemMgr.SENDER
	end
	return SystemMgr
end

function SettingSystem:Init()
	GetSystemMgr()
end

function SettingSystem:PlayerAdded(sender, player, args)
	if IsServer then
		if sender ~= SENDER or not Util.IsPlayerActive(player) then
			return
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end
		local settingsData = playerIns:GetOneData(Keys.DataKey.settingsData)
		for key, value in SettingPresets.Default do
			if settingsData[key] == nil then
				settingsData[key] = value
			end
		end

		if settingsData.trade ~= nil then
			player:SetAttribute("trade", settingsData.trade)
		end

		self.Client:SyncSettings(player, { settingsData = settingsData })
	else
		local uiLoaded = false
		local uiLoading = false
		local characterAdded
		local function initUi()
			if uiLoaded or uiLoading then
				return
			end
			uiLoading = true
			local pendingCalls = SettingUi.pendingCalls
			local ok, err = pcall(function()
				local loadedUi = require(script.ui)
				loadedUi.Init()
				local callIndex = 1
				while callIndex <= #pendingCalls do
					local call = pendingCalls[callIndex]
					loadedUi[call.functionName](table.unpack(call.args))
					callIndex += 1
				end
				SettingUi = loadedUi
			end)
			uiLoading = false
			if not ok then
				warn(`[SettingSystem] Client UI failed to load: {tostring(err)}`)
				return
			end
			uiLoaded = true
			if characterAdded then
				characterAdded:Disconnect()
				characterAdded = nil
			end
		end

		characterAdded = player.CharacterAdded:Connect(initUi)
		if player.Character then
			initUi()
		end
	end
end

function SettingSystem:SyncSettings(sender, player, args)
	if IsServer then
		return
	end
	if type(args) == "table" and type(args.settingsData) == "table" then
		ClientData:ApplyPatch({
			[Keys.DataKey.settingsData] = args.settingsData,
		})
	end
end

function SettingSystem:ChangeSetting(sender, player, args)
	if IsServer then
		local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
		if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) or type(args) ~= "table" then
			return
		end
		player = requestingPlayer

		local settingName = args.settingName
		if type(settingName) ~= "string" then
			return
		end
		local value = args.value

		if settingName == "trade" then
			player:SetAttribute("trade", value)
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end
		local settingsData = playerIns:GetOneData(Keys.DataKey.settingsData)

		settingsData[settingName] = value

		args = {
			settingsData = settingsData,
			settingName = settingName,
			value = value,
		}
		self.Client:ChangeSetting(player, args)
	else
		ClientData:ApplyPatch({
			[Keys.DataKey.settingsData] = args.settingsData,
		})
		SettingUi.ChangeSetting(args)
	end
end

function SettingSystem:GetSettingValue(sender, player, args)
	if IsServer then
		if sender ~= SENDER then
			return nil
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return nil
		end

		local settingsData = playerIns:GetOneData(Keys.DataKey.settingsData)
		local settingName = args and args.settingName
		local defaultValue = args and args.defaultValue
		if settingsData[settingName] == nil then
			return defaultValue
		end

		return settingsData[settingName]
	else
		local settingsData = ClientData:GetOneData(Keys.DataKey.settingsData) or {}
		local settingName = args and args.settingName
		local defaultValue = args and args.defaultValue
		if settingsData[settingName] == nil then
			return defaultValue
		end

		return settingsData[settingName]
	end
end

function SettingSystem:GetParticleRateFactor(sender, player, args)
	if IsServer then
		return 1
	else
		local effectsValue = self:GetSettingValue(nil, nil, {
			settingName = "effects",
			defaultValue = 1,
		})
		if effectsValue == false then
			return 0
		end
		if typeof(effectsValue) == "number" then
			return effectsValue
		end

		return 1
	end
end

return SettingSystem
