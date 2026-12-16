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
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")
local TeleportService = game:GetService("TeleportService")

---- requires ----
local EcoPresets = require(Replicated.Systems.EcoSystem.Presets)
local Onboarding = require(Replicated.Systems.CoinFlipSystem.Modules.Onboarding)
local PlayerPresets = require(script.Presets)
local Types = require(Replicated.configs.Types)
local Keys = require(Replicated.configs.Keys)
local RateLimit = require(Replicated.modules.RateLimit)
local Util = require(Replicated.modules.Util)
local GameConfig = require(Replicated.configs.GameConfig)
local ScheduleModule = require(Replicated.modules.ScheduleModule)

---- common variables ----
local IsServer = RunService:IsServer()
local SENDER, SystemMgr
local dataKey = Keys.DataKey

---- server variables ----
local PlayerServerClass, PlayerLeaderstats, AnalyticsQueue
local equipTitleRateLimits: { [number]: number } = {}
local EQUIP_TITLE_COOLDOWN_SECONDS = 0.2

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
		"EvaluateAchievements",
		"RecordFlipOutcome",
		"GetNormalizedProgressionData",
	},
	RemoteMethods = {
		ClientToServer = {
			"RequestEquipTitle",
		},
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

local DEV_CHAT_COMMAND_ALIASES = {
	"/soft",
	"/cash",
	"/wins",
	"/rp",
	"/spread",
	"/exp",
	"/resetdata",
}

function PlayerSystem:Init()
	GetSystemMgr()
	if IsServer then
		local commandContainer = TextChatService:FindFirstChild("TextChatCommands") or TextChatService
		for _, alias in ipairs(DEV_CHAT_COMMAND_ALIASES) do
			local commandName = `DevCommand_{string.sub(alias, 2)}`
			local existing = commandContainer:FindFirstChild(commandName)
			if existing then
				existing:Destroy()
			end
			local command = Instance.new("TextChatCommand")
			command.Name = commandName
			command.PrimaryAlias = alias
			command.Triggered:Connect(function(textSource, message)
				local player = Players:GetPlayerByUserId(textSource.UserId)
				if player then
					PlayerServerClass.ExecuteCommand(player, message)
				end
			end)
			command.Parent = commandContainer
		end
	end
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

		-- Reconcile progression fields and perform silent idempotent retroactive achievement checks before initial snapshot.
		self:EvaluateAchievements(SENDER, player, {
			silent = true,
			source = "join",
		})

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
		equipTitleRateLimits[player.UserId] = nil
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

local validCoinIdLookup = {}
for _, item in ipairs(EcoPresets.GrowthShopItems.coin or {}) do
	validCoinIdLookup[item.id] = true
end
table.freeze(validCoinIdLookup)

local function normalizePlayerProgression(playerIns)
	local records, recordsChanged = PlayerPresets.NormalizeRecords(playerIns:GetOneData(dataKey.records))
	if recordsChanged then
		playerIns:SetOneData(dataKey.records, records)
	end

	local achievements, achievementsChanged =
		PlayerPresets.NormalizeAchievements(playerIns:GetOneData(dataKey.achievements))
	if achievementsChanged then
		playerIns:SetOneData(dataKey.achievements, achievements)
	end

	local equippedTitle = playerIns:GetOneData(dataKey.equippedTitle)
	if
		typeof(equippedTitle) ~= "string"
		or (equippedTitle ~= "" and not PlayerPresets.IsTitleUnlocked(equippedTitle, achievements))
	then
		equippedTitle = ""
		playerIns:SetOneData(dataKey.equippedTitle, equippedTitle)
	end

	return records, achievements, equippedTitle
end

function PlayerSystem:RequestEquipTitle(sender, player, args)
	if IsServer then
		GetSystemMgr()
		local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
		if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) or typeof(args) ~= "table" then
			return
		end
		player = requestingPlayer
		if not RateLimit.TryConsume(equipTitleRateLimits, player.UserId, EQUIP_TITLE_COOLDOWN_SECONDS) then
			return
		end

		local titleId = args.titleId
		if typeof(titleId) ~= "string" then
			return
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns or not playerIns:GetAllData() then
			return
		end

		local _, achievements, currentTitle = normalizePlayerProgression(playerIns)
		if titleId ~= "" and not PlayerPresets.IsTitleUnlocked(titleId, achievements) then
			SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
			return
		end
		if currentTitle == titleId then
			return
		end

		local saved = playerIns:SetOneData(dataKey.equippedTitle, titleId)
		if not saved then
			return
		end
		self:UpdatePlayerHeadGui(player)
		SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
	else
		--
	end
end

---- [[ server ]] ----

function PlayerSystem:GetNormalizedProgressionData(sender, player)
	if not IsServer then
		return nil
	end
	GetSystemMgr()
	if sender ~= SENDER or not Util.IsPlayerActive(player) then
		return nil
	end
	local playerIns = PlayerServerClass.GetIns(player)
	if not playerIns or not playerIns:GetAllData() then
		return nil
	end

	local records, achievements, equippedTitle = normalizePlayerProgression(playerIns)
	return {
		records = table.clone(records),
		achievements = table.clone(achievements),
		equippedTitle = equippedTitle,
	}
end

function PlayerSystem:RecordFlipOutcome(sender, player, outcome, reward)
	if not IsServer then
		return nil
	end
	GetSystemMgr()
	if sender ~= SENDER or not Util.IsPlayerActive(player) or typeof(outcome) ~= "table" then
		return nil
	end
	local playerIns = PlayerServerClass.GetIns(player)
	if not playerIns or not playerIns:GetAllData() then
		return nil
	end

	local records, changed = PlayerPresets.NormalizeRecords(playerIns:GetOneData(dataKey.records))
	local safeReward = if typeof(reward) == "number"
			and reward > 0
			and reward < math.huge
			and reward == reward
		then math.floor(reward)
		else 0
	if safeReward > records.bestSingleFlip then
		records.bestSingleFlip = safeReward
		changed = true
	end
	if outcome.comboKey == "jackpot" then
		records.perfectFives += 1
		changed = true
	end
	if outcome.edgeStand == true then
		records.edgeStands += 1
		changed = true
	end
	if outcome.luckyCoinReroll == true then
		records.luckyRerolls += 1
		changed = true
	end

	if changed then
		playerIns:SetOneData(dataKey.records, records)
	end
	return records
end

function PlayerSystem:EvaluateAchievements(sender, player, options)
	if not IsServer then
		return nil
	end
	GetSystemMgr()
	if sender ~= SENDER or not Util.IsPlayerActive(player) then
		return nil
	end
	local playerIns = PlayerServerClass.GetIns(player)
	if not playerIns or not playerIns:GetAllData() then
		return nil
	end

	local records, achievements = normalizePlayerProgression(playerIns)
	local ownedCoins = playerIns:GetOneData(dataKey.ownedCoins)
	if typeof(ownedCoins) ~= "table" then
		ownedCoins = {
			[EcoPresets.LoadoutDefaults.equippedCoin] = true,
		}
		if not playerIns:SetOneData(dataKey.ownedCoins, ownedCoins) then
			return nil
		end
	elseif ownedCoins[EcoPresets.LoadoutDefaults.equippedCoin] ~= true then
		ownedCoins = table.clone(ownedCoins)
		ownedCoins[EcoPresets.LoadoutDefaults.equippedCoin] = true
		if not playerIns:SetOneData(dataKey.ownedCoins, ownedCoins) then
			return nil
		end
	end

	local runData = playerIns:GetOneData(dataKey.runData)
	local rebirthTree = playerIns:GetOneData(dataKey.rebirthTree)
	local snapshot = {
		bestStreak = playerIns:GetOneData(dataKey.bestStreak) or 0,
		currentStreak = if typeof(runData) == "table" then runData.currentStreak or 0 else 0,
		coinSpreadLevel = if typeof(rebirthTree) == "table" then rebirthTree.polishedStart or 0 else 0,
		edgeStands = records.edgeStands or 0,
		perfectFives = records.perfectFives or 0,
		eventEdgeStand = typeof(options) == "table" and options.edgeStand == true,
		eventPerfectFive = typeof(options) == "table" and options.perfectFive == true,
	}

	local evalResult = PlayerPresets.EvaluateAchievements(achievements, ownedCoins, snapshot, validCoinIdLookup)
	if evalResult.achievementsChanged then
		if not playerIns:SetOneData(dataKey.achievements, evalResult.achievements) then
			return nil
		end
	end
	if evalResult.ownedChanged then
		-- Ownership only: never overwrite equippedCoin when granting achievement coins.
		if not playerIns:SetOneData(dataKey.ownedCoins, evalResult.ownedCoins) then
			return nil
		end
	end

	local silent = typeof(options) == "table" and options.silent == true
	local newlyUnlockedIds = {}
	for _, achievement in ipairs(evalResult.newlyUnlocked) do
		table.insert(newlyUnlockedIds, {
			id = achievement.id,
			displayName = achievement.displayName,
			rewardCoinId = achievement.rewardCoinId,
			titleId = achievement.titleId,
			titleName = achievement.titleName,
		})
		if not silent then
			local rewardSuffix = ""
			if achievement.rewardCoinId then
				local coinName = EcoPresets.GetShopItemDisplayName("coin", achievement.rewardCoinId)
				rewardSuffix = ` · Unlocked {coinName}`
			elseif typeof(achievement.titleName) == "string" and achievement.titleName ~= "" then
				rewardSuffix = ` · Title "{achievement.titleName}"`
			end
			SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
				text = `Achievement: {achievement.displayName}{rewardSuffix}`,
				lastTime = 3.2,
				soundName = "notification",
				textColor = Color3.fromRGB(255, 224, 158),
			})
		end
	end

	if evalResult.achievementsChanged or evalResult.ownedChanged then
		self:UpdatePlayerHeadGui(player)
	end

	return {
		achievements = evalResult.achievements,
		ownedCoins = evalResult.ownedCoins,
		newlyUnlocked = newlyUnlockedIds,
		newlyGrantedCoins = evalResult.newlyGrantedCoins,
		changed = evalResult.achievementsChanged or evalResult.ownedChanged,
	}
end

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
		local _, achievements, equippedTitle = normalizePlayerProgression(playerIns)
		local titleName = if equippedTitle ~= "" and PlayerPresets.IsTitleUnlocked(equippedTitle, achievements)
			then PlayerPresets.GetTitleDisplayName(equippedTitle)
			else ""
		onPlayerHead.cardPackOpened.Text = equippedCoinName
		if titleName ~= "" then
			onPlayerHead.cash.Visible = true
			onPlayerHead.cash.Text = if isSeated then titleName else `{titleName} · $ {Util.FormatNumber(cash, true)}`
		else
			onPlayerHead.cash.Visible = not isSeated
			onPlayerHead.cash.Text = `$ {Util.FormatNumber(cash, true)}`
		end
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
