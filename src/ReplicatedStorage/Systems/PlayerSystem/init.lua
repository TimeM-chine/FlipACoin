--[[
--Author: TimeM_chine
--Created Date: Mon Oct 16 2023
--Description: init.lua
--Version: 1.1
--Last Modified: 2024-05-25 5:35:19
--]]

---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local TeleportService = game:GetService("TeleportService")

---- requires ----
local EcoPresets = require(Replicated.Systems.EcoSystem.Presets)
local Onboarding = require(Replicated.Systems.CoinFlipSystem.Modules.Onboarding)
local PlayerPresets = require(script.Presets)
local Types = require(Replicated.configs.Types)
local Keys = require(Replicated.configs.Keys)
local Util = require(Replicated.modules.Util)
local GameConfig = require(Replicated.configs.GameConfig)
local ScheduleModule = require(Replicated.modules.ScheduleModule)

---- common variables ----
local IsServer = RunService:IsServer()
local SENDER, SystemMgr
local dataKey = Keys.DataKey

---- server variables ----
local PlayerServerClass, PlayerLeaderstats, AnalyticsQueue

---- client variables ----
local LocalPlayer, ClientData

---- [[ UI ]] ----
local PlayerUi: any = { pendingCalls = {} }
setmetatable(PlayerUi, Types.mt)

local PlayerSystem = {
	localOnlyMethods = {
		"UpdateLeaderStats",
		"UpdatePlayerHeadGui",
		"InitData",
	},
	RemoteMethods = {
		ClientToServer = {},
		ServerToClient = {
			"InitializePlayer",
			"AddExp",
		},
	},
	players = {},
	tasks = {},
	IsLoaded = false,
}
PlayerSystem.__index = PlayerSystem

if IsServer then
	PlayerSystem.Client = setmetatable({}, PlayerSystem)
	PlayerSystem.AllClients = setmetatable({}, PlayerSystem)
	local ServerStorage = game:GetService("ServerStorage")
	PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)
	PlayerLeaderstats = require(ServerStorage.modules.PlayerLeaderstats)
	AnalyticsQueue = require(ServerStorage.modules.AnalyticsQueue)
else
	PlayerSystem.Server = setmetatable({}, PlayerSystem)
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

function PlayerSystem:Init()
	GetSystemMgr()
end

function PlayerSystem:PlayerAdded(sender, player, args)
	if IsServer then
		if sender ~= SENDER or not Util.IsPlayerActive(player) then
			return
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end

		if playerIns:GetOneData(dataKey.createTime) == 0 then
			local badges = playerIns:GetOneData(dataKey.badges) or {}
			if not badges["Welcome"] then
				Util.awardBadge(player, GameConfig.Badges.Welcome)
				badges["Welcome"] = true
			end
			playerIns:SetOneData(dataKey.createTime, os.time())
			self:InitData(player)
		end
		AnalyticsQueue.LogOnboardingStepDirect(player, 1, 1, "login")

		PlayerLeaderstats.Create(player, playerIns:GetAllData())
		self:InitializePlayer(SENDER, player, {
			data = playerIns:GetAllData(),
		})
	else
		if player ~= LocalPlayer then
			return
		end
		local uiLoaded = false
		local uiLoading = false
		local characterAdded
		local function initUi()
			if uiLoaded or uiLoading then
				return
			end
			uiLoading = true
			local pendingCalls = PlayerUi.pendingCalls
			local ok, err = pcall(function()
				local loadedUi = require(script.ui)
				loadedUi.Init()
				local callIndex = 1
				while callIndex <= #pendingCalls do
					local call = pendingCalls[callIndex]
					loadedUi[call.functionName](table.unpack(call.args))
					callIndex += 1
				end
				PlayerUi = loadedUi
			end)
			uiLoading = false
			if not ok then
				warn(`[PlayerSystem] Client UI failed to load: {tostring(err)}`)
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

function PlayerSystem:InitializePlayer(sender, player, args)
	if IsServer then
		if sender ~= SENDER or not Util.IsPlayerActive(player) or type(args) ~= "table" then
			return
		end
		self.Client:InitializePlayer(player, args)
	else
		if type(args) ~= "table" or type(args.data) ~= "table" then
			return
		end
		if ClientData.IsInitialized() then
			ClientData:ApplyPatch(args.data)
			return
		end
		ClientData.InitData(args.data)
		GetSystemMgr().RunClientPlayerAdded(LocalPlayer, args)
	end
end

function PlayerSystem:PlayerRemoving(sender, player, args)
	if IsServer then
		if sender ~= SENDER then
			return
		end
		self.players[player.UserId] = nil
	end
end

function PlayerSystem:AddExp(sender, player, args)
	if IsServer then
		if sender ~= SENDER then
			return
		end
		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns or typeof(args) ~= "table" then
			return
		end

		local expGain = math.max(math.floor(tonumber(args.exp) or 0), 0)
		local exp = playerIns:GetOneData(dataKey.exp)
		local level = playerIns:GetOneData(dataKey.level)
		local previousLevel = level
		exp += expGain

		while PlayerPresets.Levels[level] and PlayerPresets.Levels[level + 1] do
			local levelUpExp = PlayerPresets.Levels[level].levelUpExp
			if exp < levelUpExp then
				break
			end
			exp -= levelUpExp
			level += 1
		end

		if PlayerPresets.Levels[level] and not PlayerPresets.Levels[level + 1] then
			exp = math.min(exp, PlayerPresets.Levels[level].levelUpExp)
		end

		playerIns:SetOneData(dataKey.level, level)
		playerIns:SetOneData(dataKey.exp, exp)
		local payload = {
			exp = exp,
			level = level,
			expGained = expGain,
			levelsGained = level - previousLevel,
			reason = args.reason,
		}
		self.Client:AddExp(player, payload)

		return payload
	else
		ClientData:ApplyPatch({
			[dataKey.exp] = args.exp,
			[dataKey.level] = args.level,
		})
		if PlayerUi.AddExp then
			PlayerUi.AddExp(args)
		end
	end
end

---- [[ common ]] ----

---- [[ server ]] ----

function PlayerSystem:UpdateLeaderStats(player)
	local playerIns = PlayerServerClass.GetIns(player)
	if not playerIns then
		return
	end
	PlayerLeaderstats.Update(player, {
		[dataKey.wins] = playerIns:GetOneData(dataKey.wins),
	})
end

function PlayerSystem:UpdatePlayerHeadGui(player: Player)
	GetSystemMgr()
	local playerIns = PlayerServerClass.GetIns(player, false)
	if not playerIns then
		return
	end
	local character = player.Character
	if not character then
		return
	end
	local head = character:FindFirstChild("Head")
	if not head then
		return
	end
	local onPlayerHead = head:FindFirstChild("onPlayerHead") or head:FindFirstChild("OnPlayerHead")
	if not onPlayerHead then
		return
	end
	onPlayerHead.name.Text = player.DisplayName

	local runData = playerIns:GetOneData(dataKey.runData) or {}
	local onboarding = Onboarding.BuildState(playerIns)
	local seatId = SystemMgr.systems.TableSeatSystem:GetPlayerSeatId(player)
	local streak = runData.currentStreak or 0
	local equippedCoin = playerIns:GetOneData(dataKey.equippedCoin) or EcoPresets.LoadoutDefaults.equippedCoin
	local equippedCoinName = EcoPresets.GetShopItemDisplayName("coin", equippedCoin)
	local isSeated = seatId ~= nil
	local cash = playerIns:GetOneData(dataKey.wins) or 0

	onPlayerHead.vip.Visible = true
	onPlayerHead.vip.Text = `Streak {streak}`
	onPlayerHead.cardPackOpened.Visible = true
	if onboarding.isComplete then
		onPlayerHead.cardPackOpened.Text = equippedCoinName
		onPlayerHead.cash.Visible = not isSeated
		onPlayerHead.cash.Text = `$ {Util.FormatNumber(cash, true)}`
	else
		onPlayerHead.cardPackOpened.Text = Onboarding.BuildActionText(onboarding, {
			streak = streak,
		})
		onPlayerHead.cash.Visible = true
		onPlayerHead.cash.Text = Onboarding.BuildHeadSecondaryText(onboarding, {
			cash = Util.FormatNumber(cash, true),
			streak = streak,
		})
	end
end

function PlayerSystem:InitData(player)
	local playerIns = PlayerServerClass.GetIns(player)
end

---- [[ client ]] ----

return PlayerSystem
