--[[
--Author: TimeM_chine
--Created Date: Wed Feb 21 2024
--Description: init.lua
--Version: 1.0
--Last Modified: 2024-04-24 4:19:09
--]]

---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

---- requires ----
local RebirthPresets = require(script.Presets)
local Types = require(Replicated.configs.Types)
local Keys = require(Replicated.configs.Keys)
local Util = require(Replicated.modules.Util)

---- common variables ----
local IsServer = RunService:IsServer()
local SENDER, SystemMgr
local dataKey = Keys.DataKey

---- server variables ----
local PlayerServerClass

---- client variables ----
local LocalPlayer, ClientData, RebirthUi, EcoUi, DailyUi, SpinUi, GiftUi

local RebirthSystem = {
	localOnlyMethods = {
		"GetRebirthState",
		"ApplyRunBaseline",
		"BuildRunBaseline",
		"OpenGuideRebirth",
		"GetRebirthBoost",
		"Rebirth",
	},
	RemoteMethods = {
		ClientToServer = {
			"ReportGrowthPanelOpened",
			"RequestRebirth",
			"RequestRebirthUpgrade",
			"TryRebirth",
		},
		ServerToClient = {
			"SyncRebirthState",
		},
	},
	players = {},
	tasks = {},
	IsLoaded = false,
}
RebirthSystem.__index = RebirthSystem

if IsServer then
	RebirthSystem.Client = setmetatable({}, RebirthSystem)
	-- Template.AllClients = setmetatable({}, Template)
	local ServerStorage = game:GetService("ServerStorage")
	PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)
else
	RebirthSystem.Server = setmetatable({}, RebirthSystem)
	LocalPlayer = Players.LocalPlayer
	ClientData = require(Replicated.Systems.ClientData)
	RebirthUi = { pendingCalls = {} }
	setmetatable(RebirthUi, Types.mt)
end

function GetSystemMgr()
	if not SystemMgr then
		SystemMgr = require(Replicated.Systems.SystemMgr)
		SENDER = SystemMgr.SENDER
	end
	return SystemMgr
end

function RebirthSystem:Init()
	GetSystemMgr()
end

function RebirthSystem:PlayerAdded(sender, player, args)
	if IsServer then
		if sender ~= SENDER or not Util.IsPlayerActive(player) then
			return
		end

		self.Client:SyncRebirthState(player, {
			rebirthState = self:GetRebirthState(SENDER, player),
		})
	else
		local uiLoaded = false
		local uiLoading = false
		local characterAdded
		local function initUi()
			if uiLoaded or uiLoading then
				return
			end
			uiLoading = true
			local pendingCalls = RebirthUi.pendingCalls
			local ok, err = pcall(function()
				local loadedUi = require(script.ui)
				loadedUi.Init()
				local callIndex = 1
				while callIndex <= #pendingCalls do
					local call = pendingCalls[callIndex]
					loadedUi[call.functionName](table.unpack(call.args))
					callIndex += 1
				end
				RebirthUi = loadedUi
			end)
			uiLoading = false
			if not ok then
				warn(`[RebirthSystem] Client UI failed to load: {tostring(err)}`)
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

local function normalizeRebirthTree(playerIns)
	local rebirthTree = playerIns:GetOneData(dataKey.rebirthTree)
	local changed = false

	if typeof(rebirthTree) ~= "table" then
		rebirthTree = {
			polishedStart = 0,
			chainStart = 0,
			quickStart = 0,
			luckyStart = 0,
		}
		changed = true
	end

	for _, upgradeKey in ipairs(RebirthPresets.FlipACoin.UpgradeOrder) do
		if typeof(rebirthTree[upgradeKey]) ~= "number" then
			rebirthTree[upgradeKey] = 0
			changed = true
		end
	end

	if changed then
		playerIns:SetOneData(dataKey.rebirthTree, rebirthTree)
	end

	return rebirthTree
end

local function buildRebirthUpgrades(rebirthTree)
	local upgrades = {}

	for _, upgradeKey in ipairs(RebirthPresets.FlipACoin.UpgradeOrder) do
		local config = RebirthPresets.GetFlipACoinUpgradeConfig(upgradeKey)
		local level = rebirthTree[upgradeKey] or 0
		local cost = RebirthPresets.GetFlipACoinUpgradeCost(upgradeKey, level)
		if RebirthPresets.IsFlipACoinUpgradeMaxed(upgradeKey, level) then
			cost = nil
		end
		table.insert(upgrades, {
			key = upgradeKey,
			displayName = config.displayName,
			description = config.description,
			level = level,
			maxLevel = config.maxLevel,
			cost = cost,
		})
	end

	return upgrades
end

function RebirthSystem:TryRebirth(sender, player, args)
	if IsServer then
		self:RequestRebirth(sender, player, args)
	else
		--
	end
end

function RebirthSystem:Rebirth(sender, player, args)
	if IsServer then
		if sender ~= SENDER then
			return
		end

		self:RequestRebirth(SENDER, player, args)
	else
		RebirthUi.SyncRebirthState(args)
	end
end

function RebirthSystem:GetRebirthState(sender, player, args)
	if IsServer then
		if sender ~= SENDER then
			return nil
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return nil
		end

		local rebirthTree = normalizeRebirthTree(playerIns)
		local cash = playerIns:GetOneData(dataKey.wins)
		local rebirthCount = playerIns:GetOneData(dataKey.rebirth)
		local rebirthPoints = playerIns:GetOneData(dataKey.fateShards)
		local pointGain = RebirthPresets.GetFlipACoinPointGain(cash, rebirthCount)

		return {
			cash = cash,
			rebirth = rebirthCount,
			rebirthPoints = rebirthPoints,
			fateShards = rebirthPoints,
			pointGain = pointGain,
			canRebirth = pointGain > 0,
			rebirthMinCash = RebirthPresets.GetFlipACoinRebirthMinCash(rebirthCount),
			rebirthCashPerPoint = RebirthPresets.GetFlipACoinRebirthCashPerPoint(rebirthCount),
			rebirthCashAfterReset = RebirthPresets.FlipACoin.Rebirth.CashAfterReset,
			rebirthTree = table.clone(rebirthTree),
			rebirthUpgrades = buildRebirthUpgrades(rebirthTree),
			runDataAfterReset = RebirthPresets.BuildFlipACoinRunBaseline(rebirthTree, rebirthCount + 1),
		}
	else
		return ClientData:GetOneData("rebirthState")
	end
end

function RebirthSystem:BuildRunBaseline(sender, player, args)
	if IsServer then
		if sender ~= SENDER then
			return table.clone(RebirthPresets.RunDataDefaults)
		end

		local rebirthTree = args and args.rebirthTree
		local rebirthCount = args and args.rebirthCount or 0
		if not rebirthTree and player then
			local playerIns = PlayerServerClass.GetIns(player)
			if playerIns then
				rebirthTree = normalizeRebirthTree(playerIns)
				rebirthCount = playerIns:GetOneData(dataKey.rebirth)
			end
		end

		return RebirthPresets.BuildFlipACoinRunBaseline(rebirthTree, rebirthCount)
	else
		return RebirthPresets.BuildFlipACoinRunBaseline(args and args.rebirthTree, args and args.rebirthCount)
	end
end

function RebirthSystem:ApplyRunBaseline(sender, player, args)
	if IsServer then
		if sender ~= SENDER then
			return false
		end

		local runData = args and args.runData
		local rebirthTree = args and args.rebirthTree
		local rebirthCount = args and args.rebirthCount or 0
		if not rebirthTree and player then
			local playerIns = PlayerServerClass.GetIns(player)
			if playerIns then
				rebirthTree = normalizeRebirthTree(playerIns)
				rebirthCount = playerIns:GetOneData(dataKey.rebirth)
			end
		end

		return RebirthPresets.ApplyFlipACoinRunBaseline(runData, rebirthTree, rebirthCount)
	else
		return false
	end
end

function RebirthSystem:ReportGrowthPanelOpened(sender, player, args)
	if not IsServer then
		return
	end

	local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
	if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) or typeof(args) ~= "table" then
		return
	end
	player = requestingPlayer
	if args.panel ~= "Rebirth" then
		return
	end

	SystemMgr.systems.AnalyticsSystem:LogFirstGrowthPanelOpen(SENDER, player, {
		panel = "Rebirth",
		source = typeof(args.source) == "string" and args.source or "unknown",
		inputType = typeof(args.inputType) == "string" and args.inputType or "unknown",
	})
end

function RebirthSystem:RequestRebirth(sender, player)
	if IsServer then
		local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
		if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) then
			return
		end
		player = requestingPlayer

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end

		local wins = playerIns:GetOneData(dataKey.wins)
		local rebirthCount = playerIns:GetOneData(dataKey.rebirth)
		local pointGain = RebirthPresets.GetFlipACoinPointGain(wins, rebirthCount)
		if pointGain <= 0 then
			SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
				text = "Build more Cash before rebirth",
				lastTime = 2,
				soundName = "notification",
			})
			SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
			return
		end

		local rebirthTree = normalizeRebirthTree(playerIns)
		local newRebirthLevel = rebirthCount + 1
		local resetRunData = RebirthPresets.BuildFlipACoinRunBaseline(rebirthTree, newRebirthLevel)
		playerIns:SetOneData(dataKey.wins, RebirthPresets.FlipACoin.Rebirth.CashAfterReset)
		playerIns:SetOneData(dataKey.fateShards, playerIns:GetOneData(dataKey.fateShards) + pointGain)
		playerIns:SetOneData(dataKey.rebirth, newRebirthLevel)
		playerIns:SetOneData(dataKey.runData, resetRunData)
		SystemMgr.systems.CoinFlipSystem:HandleGuideRebirth(SENDER, player)

		SystemMgr.systems.AnalyticsSystem:LogRebirth(SENDER, player, {
			rebirthLevel = playerIns:GetOneData(dataKey.rebirth),
			pointGain = pointGain,
			cashBeforeReset = wins,
		})
		SystemMgr.systems.TableSeatSystem:RegisterActivity(SENDER, player)
		SystemMgr.systems.PlayerSystem:UpdateLeaderStats(player)
		SystemMgr.systems.PlayerSystem:UpdatePlayerHeadGui(player)
		SystemMgr.systems.TableSeatSystem:RefreshAudienceState(SENDER)
		SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player, {
			rebirthed = true,
			rebirthPointGain = pointGain,
		})
	else
		--
	end
end

function RebirthSystem:RequestRebirthUpgrade(sender, player, args)
	if IsServer then
		local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
		if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) then
			return
		end
		player = requestingPlayer
		if typeof(args) ~= "table" or typeof(args.upgradeKey) ~= "string" then
			return
		end

		local config = RebirthPresets.GetFlipACoinUpgradeConfig(args.upgradeKey)
		if not config then
			return
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end

		local rebirthTree = normalizeRebirthTree(playerIns)
		local currentLevel = rebirthTree[args.upgradeKey] or 0
		if args.expectedLevel ~= nil then
			if typeof(args.expectedLevel) ~= "number" or args.expectedLevel ~= currentLevel then
				SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
				return
			end
		end
		if RebirthPresets.IsFlipACoinUpgradeMaxed(args.upgradeKey, currentLevel) then
			return
		end

		local cost = RebirthPresets.GetFlipACoinUpgradeCost(args.upgradeKey, currentLevel)
		local rebirthPoints = playerIns:GetOneData(dataKey.fateShards)
		if rebirthPoints < cost then
			SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
				text = "Not enough Rebirth Points",
				lastTime = 2,
				soundName = "notification",
			})
			SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
			return
		end

		rebirthTree[args.upgradeKey] = currentLevel + 1
		playerIns:SetOneData(dataKey.fateShards, rebirthPoints - cost)
		playerIns:SetOneData(dataKey.rebirthTree, rebirthTree)

		local runData = playerIns:GetOneData(dataKey.runData)
		if RebirthPresets.ApplyFlipACoinRunBaseline(runData, rebirthTree, playerIns:GetOneData(dataKey.rebirth)) then
			playerIns:SetOneData(dataKey.runData, runData)
		end

		SystemMgr.systems.PlayerSystem:EvaluateAchievements(SENDER, player, {
			source = "rebirthUpgrade",
		})
		SystemMgr.systems.PlayerSystem:UpdateLeaderStats(player)
		SystemMgr.systems.PlayerSystem:UpdatePlayerHeadGui(player)
		SystemMgr.systems.TableSeatSystem:RefreshAudienceState(SENDER)
		SystemMgr.systems.AnalyticsSystem:LogRebirthUpgradePurchased(SENDER, player, {
			upgradeKey = args.upgradeKey,
			newLevel = rebirthTree[args.upgradeKey],
			cost = cost,
			remainingPoints = playerIns:GetOneData(dataKey.fateShards),
		})
		SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player, {
			rebirthUpgradePurchased = args.upgradeKey,
		})
	else
		--
	end
end

function RebirthSystem:SyncRebirthState(sender, player, args)
	if IsServer then
		return
	end

	local rebirthState = args and args.rebirthState
	if rebirthState then
		ClientData:ApplyPatch({
			rebirthState = rebirthState,
			[dataKey.rebirth] = rebirthState.rebirth,
			[dataKey.fateShards] = rebirthState.fateShards,
			[dataKey.rebirthTree] = rebirthState.rebirthTree,
		})
	end

	RebirthUi.SyncRebirthState(args)
end

function RebirthSystem:OpenGuideRebirth()
	if IsServer then
		return nil
	end

	return RebirthUi.OpenGuideRebirth()
end

---- [[ Server ]] ----
function RebirthSystem:GetRebirthBoost(player)
	local playerIns = PlayerServerClass.GetIns(player)
	local rebirth = playerIns:GetOneData(dataKey.rebirth)
	return RebirthPresets.RebirthConfig[rebirth].boost + 1
end

return RebirthSystem
