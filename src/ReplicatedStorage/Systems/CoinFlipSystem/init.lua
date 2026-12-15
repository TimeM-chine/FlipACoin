---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

---- requires ----
local Keys = require(Replicated.configs.Keys)
local EcoPresets = require(Replicated.Systems.EcoSystem.Presets)
local Onboarding = require(script.Modules.Onboarding)
local Presets = require(script.Presets)
local RebirthPresets = require(Replicated.Systems.RebirthSystem.Presets)
local Types = require(Replicated.configs.Types)
local Util = require(Replicated.modules.Util)

---- common variables ----
local IsServer = RunService:IsServer()
local SENDER, SystemMgr
local dataKey = Keys.DataKey

---- server variables ----
local PlayerServerClass

---- client variables ----
local ClientData
local latestClientStateVersion = 0
local CoinFlipUi = { pendingCalls = {} }
setmetatable(CoinFlipUi, Types.mt)

local CoinFlipSystem = {
	localOnlyMethods = {
		"HandleGuideSit",
		"HandleGuideRebirth",
		"HandleGuideCoinPurchased",
		"HandleGuideCoinEquipped",
		"RequestFakeFlip",
		"SyncPlayerState",
		"GetLatestClientStateVersion",
	},
	RemoteMethods = {
		ClientToServer = {
			"RequestFlip",
			"ReportInputAction",
			"BuyUpgrade",
			"ReportGuideAction",
		},
		ServerToClient = {
			"SyncRunState",
			"FlipResolved",
			"SeatStateChanged",
			"ObservedFlip",
			"UpdateOnboarding",
		},
	},
	players = {},
	tasks = {},
	IsLoaded = false,
}
CoinFlipSystem.__index = CoinFlipSystem

if IsServer then
	CoinFlipSystem.Client = setmetatable({}, CoinFlipSystem)
	local ServerStorage = game:GetService("ServerStorage")
	PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)
else
	CoinFlipSystem.Server = setmetatable({}, CoinFlipSystem)
	ClientData = require(Replicated.Systems.ClientData)
end

local function GetSystemMgr()
	if not SystemMgr then
		SystemMgr = require(Replicated.Systems.SystemMgr)
		SENDER = SystemMgr.SENDER
	end
	return SystemMgr
end

local function GetPlayerIns(player, createIfNil)
	if not IsServer then
		return nil
	end
	return PlayerServerClass.GetIns(player, createIfNil)
end

local function getPlayerState(self, player)
	local playerState = self.players[player.UserId]
	if not playerState then
		playerState = {
			nextFlipAt = 0,
			firstRebirthTailsStreak = 0,
			badLuckPityFailures = 0,
			stateVersion = 0,
		}
		self.players[player.UserId] = playerState
	end

	return playerState
end

local function normalizeRunData(playerIns)
	local runData = playerIns:GetOneData(dataKey.runData)
	local rebirthTree = playerIns:GetOneData(dataKey.rebirthTree)
	local rebirthCount = playerIns:GetOneData(dataKey.rebirth)
	local rebirthSystem = GetSystemMgr().systems.RebirthSystem
	local needsUpdate = false

	if typeof(runData) ~= "table" then
		runData = rebirthSystem:BuildRunBaseline(SENDER, nil, {
			rebirthTree = rebirthTree,
			rebirthCount = rebirthCount,
		})
		needsUpdate = true
	else
		for key, defaultValue in pairs(Presets.RunDataDefaults) do
			if typeof(runData[key]) ~= typeof(defaultValue) then
				runData[key] = defaultValue
				needsUpdate = true
			end
		end
		needsUpdate = rebirthSystem:ApplyRunBaseline(SENDER, nil, {
			runData = runData,
			rebirthTree = rebirthTree,
			rebirthCount = rebirthCount,
		}) or needsUpdate
	end

	if needsUpdate then
		playerIns:SetOneData(dataKey.runData, runData)
	end

	return runData
end

local function normalizeFakeRunData(fakeActor)
	local runData = fakeActor.runData
	if typeof(runData) ~= "table" then
		runData = table.clone(Presets.RunDataDefaults)
		fakeActor.runData = runData
	else
		for key, defaultValue in pairs(Presets.RunDataDefaults) do
			if typeof(runData[key]) ~= typeof(defaultValue) then
				runData[key] = defaultValue
			end
		end
	end

	return runData
end

local function applyCashBuffBonuses(player, bonusStats)
	local buffSystem = GetSystemMgr().systems.BuffSystem
	local winsBoost = buffSystem:GetWinsBoost(player)
	if winsBoost <= 1 then
		return bonusStats
	end

	local boostedStats = table.clone(bonusStats)
	boostedStats.coinMultiplier = (boostedStats.coinMultiplier or 1) * winsBoost
	boostedStats.premiumCoinMultiplier = (boostedStats.premiumCoinMultiplier or 1) * winsBoost
	return boostedStats
end

local function normalizeDailyGoals(playerIns)
	local dailyClaim = playerIns:GetOneData(dataKey.dailyClaim)
	local currentDay = Presets.GetDailyGoalDay()
	local dailyGoals, changed = Presets.NormalizeDailyGoals(dailyClaim, currentDay)
	if changed then
		playerIns:SetOneData(dataKey.dailyClaim, dailyClaim)
	end

	return dailyClaim, dailyGoals
end

local function applyDailyGoalProgress(player, playerIns, outcome, runData)
	local dailyClaim, dailyGoals = normalizeDailyGoals(playerIns)
	local completedGoals, changed = Presets.ApplyDailyGoalProgress(dailyGoals, outcome, runData)
	local rewardTotal = 0

	for _, goal in ipairs(completedGoals) do
		rewardTotal += goal.reward
		SystemMgr.systems.EcoSystem:AddResource(SENDER, player, {
			resourceType = dataKey.wins,
			count = goal.reward,
			reason = "dailyGoal",
		})
		SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
			text = `Daily goal complete: {goal.displayName} +$ {goal.reward}`,
			lastTime = 3,
			soundName = "notification",
			textColor = Color3.fromRGB(255, 224, 158),
		})
		SystemMgr.systems.AnalyticsSystem:LogDailyGoalCompleted(SENDER, player, {
			goalId = goal.id,
			reward = goal.reward,
			day = dailyGoals.day,
		})
	end

	if changed then
		playerIns:SetOneData(dataKey.dailyClaim, dailyClaim)
	end

	return {
		dailyClaim = dailyClaim,
		completedGoals = completedGoals,
		rewardTotal = rewardTotal,
	}
end

local function getSeatState(player)
	local seatState = SystemMgr.systems.TableSeatSystem:GetClientSeatState(player) or {}
	seatState.seatId = seatState.mySeatId
	seatState.isSeated = seatState.mySeatId ~= nil

	return seatState
end

local function buildClientState(player)
	local playerIns = GetPlayerIns(player, false)
	if not playerIns then
		return nil
	end

	local runData = normalizeRunData(playerIns)
	local wins = playerIns:GetOneData(dataKey.wins)
	local ecoSystem = SystemMgr.systems.EcoSystem
	local rebirthSystem = SystemMgr.systems.RebirthSystem
	local loadoutState = ecoSystem:GetLoadoutState(SENDER, player)
	local rebirthState = rebirthSystem:GetRebirthState(SENDER, player)
	local bonusStats = applyCashBuffBonuses(player, ecoSystem:GetLoadoutBonuses(SENDER, player))
	local derivedStats = Presets.BuildDerivedStats(runData, bonusStats)
	local dailyClaim = normalizeDailyGoals(playerIns)
	local progression = SystemMgr.systems.PlayerSystem:GetNormalizedProgressionData(SENDER, player) or {}

	return {
		cash = wins,
		wins = wins,
		runData = table.clone(runData),
		derivedStats = derivedStats,
		nextCosts = Presets.GetNextCosts(runData),
		dailyClaim = dailyClaim,
		bestStreak = playerIns:GetOneData(dataKey.bestStreak) or 0,
		lifetimeFlips = playerIns:GetOneData(dataKey.lifetimeFlips) or 0,
		lifetimeHeads = playerIns:GetOneData(dataKey.lifetimeHeads) or 0,
		lifetimeCashEarned = playerIns:GetOneData(dataKey.lifetimeCashEarned) or 0,
		level = playerIns:GetOneData(dataKey.level) or 1,
		exp = playerIns:GetOneData(dataKey.exp) or 0,
		records = progression.records,
		achievements = progression.achievements,
		equippedTitle = progression.equippedTitle or "",
		trackedGoal = if loadoutState and typeof(loadoutState.trackedGoal) == "string"
			then loadoutState.trackedGoal
			else "",
		seatState = getSeatState(player),
		onboarding = Onboarding.BuildState(playerIns),
		gamePasses = playerIns:GetOneData(dataKey.gamePasses),
		loadoutState = loadoutState,
		rebirthState = rebirthState,
	}
end

local function stampClientState(self, player, payload)
	local playerState = getPlayerState(self, player)
	playerState.stateVersion = (playerState.stateVersion or 0) + 1
	payload.stateVersion = playerState.stateVersion
end

local function syncPlayerState(self, player, extraArgs, useFlipResolved)
	local payload = buildClientState(player)
	if not payload then
		return
	end

	if extraArgs then
		for key, value in pairs(extraArgs) do
			payload[key] = value
		end
	end
	stampClientState(self, player, payload)

	if useFlipResolved then
		self.Client:FlipResolved(player, payload)
	else
		self.Client:SyncRunState(player, payload)
	end

	SystemMgr.systems.EcoSystem.Client:SyncLoadoutState(player, {
		stateVersion = payload.stateVersion,
		cash = payload.cash,
		gamePasses = payload.gamePasses,
		loadoutState = payload.loadoutState,
		derivedStats = payload.derivedStats,
		runData = payload.runData,
		purchasedItem = payload.purchasedItem,
		purchasedCategory = payload.purchasedCategory,
		equippedItem = payload.equippedItem,
		equippedCategory = payload.equippedCategory,
	})
	SystemMgr.systems.RebirthSystem.Client:SyncRebirthState(player, {
		cash = payload.cash,
		rebirthState = payload.rebirthState,
		derivedStats = payload.derivedStats,
		runData = payload.runData,
		rebirthed = payload.rebirthed,
		rebirthPointGain = payload.rebirthPointGain,
		rebirthUpgradePurchased = payload.rebirthUpgradePurchased,
	})
end

local function refreshCashDisplays(player)
	SystemMgr.systems.PlayerSystem:UpdateLeaderStats(player)
	SystemMgr.systems.PlayerSystem:UpdatePlayerHeadGui(player)
end

local function pushOnboardingState(self, player)
	local playerIns = GetPlayerIns(player, false)
	if not playerIns then
		return
	end

	self.Client:UpdateOnboarding(player, {
		onboarding = Onboarding.BuildState(playerIns),
	})
end

local function applyOnboardingAction(self, player, action, context, shouldPushImmediately)
	local playerIns = GetPlayerIns(player, false)
	if not playerIns then
		return false
	end

	local changed, milestones = Onboarding.ApplyAction(playerIns, action, context)
	if not changed then
		return false
	end

	for _, milestone in ipairs(milestones) do
		playerIns:LogOnboarding(milestone.analyticsStep, milestone.analyticsName)
	end

	SystemMgr.systems.PlayerSystem:UpdatePlayerHeadGui(player)

	if shouldPushImmediately then
		pushOnboardingState(self, player)
	end

	return true
end

local function emitObservedFlip(self, player, args)
	local audiencePlayers = SystemMgr.systems.TableSeatSystem:GetAudiencePlayers(args.seatId)

	for _, audiencePlayer in ipairs(audiencePlayers) do
		if audiencePlayer ~= player then
			self.Client:ObservedFlip(audiencePlayer, args)
		end
	end
end

local function grantTableJackpotRewards(actor, outcome)
	local audienceReward = Presets.GetTableJackpotAudienceReward(outcome)
	if actor.isFake or audienceReward <= 0 then
		return {
			audienceReward = 0,
			recipientCount = 0,
			recipientUserIds = {},
		}
	end

	local recipientCount = 0
	local recipientUserIds = {}
	for _, audiencePlayer in ipairs(SystemMgr.systems.TableSeatSystem:GetTablePlayers(actor.seatId)) do
		if audiencePlayer ~= actor.player and audiencePlayer:IsDescendantOf(Players) and GetPlayerIns(audiencePlayer, false) then
			recipientCount += 1
			recipientUserIds[audiencePlayer.UserId] = true
			SystemMgr.systems.EcoSystem:AddResource(SENDER, audiencePlayer, {
				resourceType = dataKey.wins,
				count = audienceReward,
				reason = "tableJackpot",
			})
			SystemMgr.systems.AnalyticsSystem:LogTableJackpot(SENDER, audiencePlayer, {
				source = "received",
				comboKey = outcome.comboKey,
				recipientCount = 1,
				reward = audienceReward,
			})
		end
	end

	SystemMgr.systems.AnalyticsSystem:LogTableJackpot(SENDER, actor.player, {
		source = "triggered",
		comboKey = outcome.comboKey,
		recipientCount = recipientCount,
		reward = audienceReward * recipientCount,
	})

	return {
		audienceReward = audienceReward,
		recipientCount = recipientCount,
		recipientUserIds = recipientUserIds,
	}
end

local function getFirstRebirthAssistBonus(playerIns, playerState)
	if playerIns:GetOneData(dataKey.rebirth) ~= 0 then
		playerState.firstRebirthTailsStreak = 0
		return 0
	end

	return Presets.GetFirstRebirthAssistBonus(
		playerIns:GetOneData(dataKey.wins),
		RebirthPresets.GetFlipACoinRebirthMinCash(playerIns:GetOneData(dataKey.rebirth)),
		playerState.firstRebirthTailsStreak
	)
end

local function getHiddenChanceAssist(playerIns, playerState)
	local firstRebirthAssistBonus = getFirstRebirthAssistBonus(playerIns, playerState)
	local pityFailureStreak = playerState.badLuckPityFailures or 0
	local pityBonus = Presets.GetBadLuckPityBonus(pityFailureStreak)
	local hiddenChanceMax

	if firstRebirthAssistBonus > 0 then
		hiddenChanceMax = Presets.GetFirstRebirthAssistMaxHeadsChance()
	end
	if pityBonus > 0 then
		hiddenChanceMax = math.max(hiddenChanceMax or 0, Presets.GetBadLuckPityMaxHeadsChance())
	end

	return {
		bonus = firstRebirthAssistBonus + pityBonus,
		maxHeadsChance = hiddenChanceMax,
		firstRebirthAssistActive = firstRebirthAssistBonus > 0,
		pityActive = pityBonus > 0,
		pityFailureStreak = pityFailureStreak,
	}
end

local function resolveActorFlip(self, actor)
	local runData = actor.isFake and normalizeFakeRunData(actor) or normalizeRunData(actor.playerIns)
	local bonusStats = actor.bonusStats
	local playerState = if actor.isFake then nil else getPlayerState(self, actor.player)
	local hiddenChanceAssist = playerState and getHiddenChanceAssist(actor.playerIns, playerState) or nil
	local hiddenChanceBonus = hiddenChanceAssist and hiddenChanceAssist.bonus or 0
	local hiddenChanceMax = hiddenChanceAssist and hiddenChanceAssist.maxHeadsChance or nil
	local testSystem = not actor.isFake and rawget(GetSystemMgr().systems, "TestSystem") or nil
	local outcome = testSystem
		and testSystem:ConsumeForcedOutcome(SENDER, actor.player, {
			runData = runData,
			bonusStats = bonusStats,
		})
		or Presets.BuildRoundOutcome(runData, bonusStats, hiddenChanceBonus, hiddenChanceMax)
	local edgeStandChance = 0
	if playerState then
		edgeStandChance = Presets.GetEdgeStandChance(
			outcome,
			hiddenChanceAssist and hiddenChanceAssist.pityActive == true,
			hiddenChanceAssist and hiddenChanceAssist.pityFailureStreak or 0,
			bonusStats
		)
	end
	local reward = 0
	local isBestStreak = false
	local bestStreak
	local profileXpGain = 0
	local profileProgress
	local dailyGoalReward = 0
	local dailyGoalCompletions = {}
	local dailyClaim
	local tableJackpot = {
		audienceReward = 0,
		recipientCount = 0,
	}

	if edgeStandChance > 0 and math.random() < edgeStandChance then
		outcome.edgeStand = true
		outcome.edgeStandChance = edgeStandChance
		outcome.edgeStandBonusReward = Presets.GetEdgeStandBonusReward()
		outcome.edgeStandCoinIndex = Presets.GetEdgeStandCoinIndex(outcome)
	end

	runData.flipsThisRun += 1
	if outcome.roundSuccess then
		if playerState then
			playerState.firstRebirthTailsStreak = 0
			playerState.badLuckPityFailures = 0
		end
		runData.currentStreak += 1
		runData.bestStreakThisRun = math.max(runData.bestStreakThisRun, runData.currentStreak)
		if actor.isFake then
			local previousBestStreak = if actor.fakeActor
				then actor.fakeActor.bestStreak or 0
				else actor.bestStreak or 0
			isBestStreak = runData.currentStreak > previousBestStreak
			bestStreak = math.max(previousBestStreak, runData.currentStreak)
			if actor.fakeActor then
				actor.fakeActor.bestStreak = bestStreak
			end
		else
			local previousBestStreak = actor.playerIns:GetOneData(dataKey.bestStreak)
			isBestStreak = runData.currentStreak > previousBestStreak
			bestStreak = math.max(previousBestStreak, runData.currentStreak)
		end
	elseif outcome.edgeStand then
		if playerState then
			if hiddenChanceAssist and hiddenChanceAssist.firstRebirthAssistActive then
				playerState.firstRebirthTailsStreak += 1
			else
				playerState.firstRebirthTailsStreak = 0
			end
			playerState.badLuckPityFailures = (playerState.badLuckPityFailures or 0) + 1
		end
	else
		if playerState then
			if hiddenChanceAssist and hiddenChanceAssist.firstRebirthAssistActive then
				playerState.firstRebirthTailsStreak += 1
			else
				playerState.firstRebirthTailsStreak = 0
			end
			playerState.badLuckPityFailures = (playerState.badLuckPityFailures or 0) + 1
		end
		runData.currentStreak = 0
	end
	runData.headsThisRun += outcome.headsCount
	outcome.roundStreak = runData.currentStreak
	reward = Presets.GetRoundReward(runData, bonusStats, outcome)
	if outcome.edgeStand then
		reward += outcome.edgeStandBonusReward or 0
	end
	outcome.reward = reward
	if reward > 0 then
		runData.cashEarnedThisRun += reward
	end

	if not actor.isFake then
		local playerIns = actor.playerIns
		playerIns:SetOneData(dataKey.lifetimeFlips, playerIns:GetOneData(dataKey.lifetimeFlips) + 1)
		if reward > 0 then
			SystemMgr.systems.EcoSystem:AddResource(SENDER, actor.player, {
				resourceType = dataKey.wins,
				count = reward,
				reason = "flip",
			})
			playerIns:SetOneData(dataKey.lifetimeCashEarned, playerIns:GetOneData(dataKey.lifetimeCashEarned) + reward)
		end
		if outcome.headsCount > 0 then
			playerIns:SetOneData(dataKey.lifetimeHeads, playerIns:GetOneData(dataKey.lifetimeHeads) + outcome.headsCount)
		end
		if outcome.roundSuccess then
			playerIns:SetOneData(dataKey.bestStreak, bestStreak)
		end
		playerIns:SetOneData(dataKey.runData, runData)
		profileXpGain = Presets.GetProfileXpReward(outcome)
		if profileXpGain > 0 then
			profileProgress = SystemMgr.systems.PlayerSystem:AddExp(SENDER, actor.player, {
				exp = profileXpGain,
				reason = "flip",
			})
		end
		local dailyGoalProgress = applyDailyGoalProgress(actor.player, playerIns, outcome, runData)
		dailyClaim = dailyGoalProgress.dailyClaim
		dailyGoalCompletions = dailyGoalProgress.completedGoals
		dailyGoalReward = dailyGoalProgress.rewardTotal
		SystemMgr.systems.PlayerSystem:RecordFlipOutcome(SENDER, actor.player, outcome, reward)
		SystemMgr.systems.PlayerSystem:EvaluateAchievements(SENDER, actor.player, {
			source = "flip",
			edgeStand = outcome.edgeStand == true,
			perfectFive = outcome.comboKey == "jackpot",
		})
		tableJackpot = grantTableJackpotRewards(actor, outcome)
	end

	local observedPayload = {
		userId = actor.userId,
		seatId = actor.seatId,
		result = outcome.roundSuccess and "Heads" or "Tails",
		reward = reward,
		streak = runData.currentStreak,
		coinCount = outcome.coinCount,
		coinResults = outcome.coinResults,
		headsCount = outcome.headsCount,
		tailsCount = outcome.tailsCount,
		roundSuccess = outcome.roundSuccess,
		successThreshold = outcome.successThreshold,
		roundStreak = outcome.roundStreak,
		perfect = outcome.perfect,
		comboKey = outcome.comboKey,
		comboTier = outcome.comboTier,
		comboName = outcome.comboName,
		comboMultiplier = outcome.comboMultiplier,
		luckyCoinReroll = outcome.luckyCoinReroll == true,
		luckyCoinRerollChance = outcome.luckyCoinRerollChance or 0,
		luckyCoinRerollCoinIndex = outcome.luckyCoinRerollCoinIndex,
		luckyCoinRerollResult = outcome.luckyCoinRerollResult,
		profileXpGain = profileXpGain,
		profileLevel = profileProgress and profileProgress.level,
		profileExp = profileProgress and profileProgress.exp,
		profileLevelsGained = profileProgress and profileProgress.levelsGained or 0,
		dailyClaim = dailyClaim,
		dailyGoalCompletions = dailyGoalCompletions,
		dailyGoalReward = dailyGoalReward,
		tableJackpotAudienceReward = tableJackpot.audienceReward,
		tableJackpotRecipientCount = tableJackpot.recipientCount,
		edgeStand = outcome.edgeStand == true,
		edgeStandChance = outcome.edgeStandChance or 0,
		edgeStandBonusReward = outcome.edgeStandBonusReward or 0,
		edgeStandCoinIndex = outcome.edgeStandCoinIndex,
		pityActive = hiddenChanceAssist and hiddenChanceAssist.pityActive == true,
		pityFailureStreak = hiddenChanceAssist and hiddenChanceAssist.pityFailureStreak or 0,
		isBestStreak = isBestStreak,
		bestStreak = bestStreak,
		bestStreakThisRun = runData.bestStreakThisRun,
		equippedCoin = actor.equippedCoin,
		isFake = actor.isFake == true,
		fakeId = actor.fakeId,
	}
	local announcementSystem = SystemMgr.systems.AnnouncementSystem
	local streakMilestone = announcementSystem:BuildBestStreakPayload(
		SENDER,
		actor.announcementActor,
		observedPayload
	) or announcementSystem:BuildStreakMilestonePayload(
		SENDER,
		actor.announcementActor,
		observedPayload
	)
	local comboMilestone = announcementSystem:BuildComboMilestonePayload(SENDER, actor.announcementActor, observedPayload)
	if streakMilestone then
		observedPayload.streakMilestone = streakMilestone
	end
	if comboMilestone then
		observedPayload.comboMilestone = comboMilestone
	end

	emitObservedFlip(self, actor.player, observedPayload)
	announcementSystem:HandleFlipResolved(SENDER, actor.announcementActor, observedPayload, {
		tableJackpotRecipientUserIds = tableJackpot.recipientUserIds,
	})

	return {
		runData = runData,
		reward = reward,
		streakMilestone = streakMilestone,
		comboMilestone = comboMilestone,
		observedPayload = observedPayload,
	}
end

function CoinFlipSystem:Init()
	GetSystemMgr()
end

function CoinFlipSystem:PlayerAdded(sender, player, args)
	if IsServer then
		if sender ~= SENDER or not Util.IsPlayerActive(player) then
			return
		end

		getPlayerState(self, player)
		local state = buildClientState(player)
		if state then
			stampClientState(self, player, state)
			self.Client:SyncRunState(player, state)
		end
		for _, delaySeconds in ipairs({ 0.5, 1.5, 3 }) do
			task.delay(delaySeconds, function()
				if Util.IsPlayerActive(player) then
					syncPlayerState(self, player)
				end
			end)
		end
	else
		local uiLoaded = false
		local uiLoading = false
		local characterAdded
		local function initUi()
			if uiLoaded or uiLoading then
				return
			end
			uiLoading = true
			local pendingCalls = CoinFlipUi.pendingCalls
			local ok, err = pcall(function()
				local loadedUi = require(script.ui)
				loadedUi.Init()
				local callIndex = 1
				while callIndex <= #pendingCalls do
					local call = pendingCalls[callIndex]
					loadedUi[call.functionName](table.unpack(call.args))
					callIndex += 1
				end
				CoinFlipUi = loadedUi
			end)
			uiLoading = false
			if not ok then
				warn(`[CoinFlipSystem] Client UI failed to load: {tostring(err)}`)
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

function CoinFlipSystem:PlayerRemoving(sender, player)
	if not IsServer then
		return
	end
	GetSystemMgr()
	if sender ~= SENDER then
		return
	end

	self.players[player.UserId] = nil
end

function CoinFlipSystem:SyncPlayerState(sender, player, extraArgs, useFlipResolved)
	if IsServer then
		GetSystemMgr()
		if sender ~= SENDER then
			return
		end

		syncPlayerState(self, player, extraArgs, useFlipResolved)
	else
		--
	end
end

function CoinFlipSystem:RequestFlip(sender, player, args)
	if not IsServer then
		return
	end

	GetSystemMgr()
	local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
	if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) then
		return
	end
	player = requestingPlayer
	local seatSystem = SystemMgr.systems.TableSeatSystem
	if not seatSystem:IsPlayerSeated(player) then
		return
	end

	local playerState = getPlayerState(self, player)
	local now = os.clock()
	if playerState.nextFlipAt > now then
		return
	end

	local playerIns = GetPlayerIns(player, false)
	if not playerIns then
		return
	end

	local seatId = seatSystem:GetPlayerSeatId(player)
	local bonusStats = applyCashBuffBonuses(player, SystemMgr.systems.EcoSystem:GetLoadoutBonuses(SENDER, player))
	local equippedCoin = playerIns:GetOneData(dataKey.equippedCoin)
	local resolvedFlip = resolveActorFlip(self, {
		player = player,
		playerIns = playerIns,
		announcementActor = player,
		userId = player.UserId,
		seatId = seatId,
		equippedCoin = equippedCoin,
		bonusStats = bonusStats,
		isFake = false,
	})
	local runData = resolvedFlip.runData
	local observedPayload = resolvedFlip.observedPayload
	playerState.nextFlipAt = observedPayload and (now + Presets.GetFlipInterval(runData, bonusStats)) or playerState.nextFlipAt
	applyOnboardingAction(self, player, "flip", {
		flipCount = runData.flipsThisRun,
	})

	seatSystem:RegisterActivity(SENDER, player)
	refreshCashDisplays(player)
	seatSystem:RefreshAudienceState(SENDER)

	SystemMgr.systems.AnalyticsSystem:LogCoinFlipResolved(SENDER, player, observedPayload)
	if observedPayload.edgeStand then
		SystemMgr.systems.AnalyticsSystem:LogEdgeStand(SENDER, player, {
			bonusReward = observedPayload.edgeStandBonusReward,
			coinCount = observedPayload.coinCount,
			failureStreak = observedPayload.pityFailureStreak,
			pityActive = observedPayload.pityActive,
		})
	end
	if observedPayload.profileXpGain > 0 then
		SystemMgr.systems.AnalyticsSystem:LogProfileXp(SENDER, player, {
			expGained = observedPayload.profileXpGain,
			level = observedPayload.profileLevel,
			levelsGained = observedPayload.profileLevelsGained,
			outcome = observedPayload.comboKey,
		})
	end
	if typeof(args) == "table" and args.inputSource then
		SystemMgr.systems.AnalyticsSystem:LogInputAction(SENDER, player, {
			action = "FlipCoin",
			source = args.inputSource,
			inputType = args.inputType,
		})
	end

	local isAutoFlip = typeof(args) == "table" and args.isAutoFlip == true
	local autoSessionId = if isAutoFlip
		and typeof(args.autoSessionId) == "number"
		and args.autoSessionId >= 0
		and args.autoSessionId == math.floor(args.autoSessionId)
		and args.autoSessionId < 1e9
		then args.autoSessionId
		else nil

	syncPlayerState(self, player, {
		result = observedPayload.result,
		reward = resolvedFlip.reward,
		isAutoFlip = isAutoFlip,
		autoSessionId = autoSessionId,
		streak = runData.currentStreak,
		coinCount = observedPayload.coinCount,
		coinResults = observedPayload.coinResults,
		headsCount = observedPayload.headsCount,
		tailsCount = observedPayload.tailsCount,
		roundSuccess = observedPayload.roundSuccess,
		successThreshold = observedPayload.successThreshold,
		roundStreak = observedPayload.roundStreak,
		perfect = observedPayload.perfect,
		comboKey = observedPayload.comboKey,
		comboTier = observedPayload.comboTier,
		comboName = observedPayload.comboName,
		comboMultiplier = observedPayload.comboMultiplier,
		luckyCoinReroll = observedPayload.luckyCoinReroll,
		luckyCoinRerollChance = observedPayload.luckyCoinRerollChance,
		luckyCoinRerollCoinIndex = observedPayload.luckyCoinRerollCoinIndex,
		luckyCoinRerollResult = observedPayload.luckyCoinRerollResult,
		profileXpGain = observedPayload.profileXpGain,
		profileLevel = observedPayload.profileLevel,
		profileExp = observedPayload.profileExp,
		profileLevelsGained = observedPayload.profileLevelsGained,
		dailyClaim = observedPayload.dailyClaim,
		dailyGoalCompletions = observedPayload.dailyGoalCompletions,
		dailyGoalReward = observedPayload.dailyGoalReward,
		tableJackpotAudienceReward = observedPayload.tableJackpotAudienceReward,
		tableJackpotRecipientCount = observedPayload.tableJackpotRecipientCount,
		edgeStand = observedPayload.edgeStand,
		edgeStandChance = observedPayload.edgeStandChance,
		edgeStandBonusReward = observedPayload.edgeStandBonusReward,
		edgeStandCoinIndex = observedPayload.edgeStandCoinIndex,
		isBestStreak = observedPayload.isBestStreak,
		bestStreak = observedPayload.bestStreak,
		equippedCoin = equippedCoin,
		streakMilestone = resolvedFlip.streakMilestone,
		comboMilestone = resolvedFlip.comboMilestone,
	}, true)
end

function CoinFlipSystem:ReportInputAction(sender, player, args)
	if not IsServer then
		return
	end

	GetSystemMgr()
	local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
	if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) or typeof(args) ~= "table" then
		return
	end
	player = requestingPlayer
	if args.action ~= "ToggleAutoFlip" then
		return
	end

	SystemMgr.systems.AnalyticsSystem:LogInputAction(SENDER, player, {
		action = args.action,
		source = typeof(args.source) == "string" and args.source or "unknown",
		inputType = typeof(args.inputType) == "string" and args.inputType or "unknown",
	})
	SystemMgr.systems.AnalyticsSystem:LogFirstAutoToggle(SENDER, player, {
		source = typeof(args.source) == "string" and args.source or "unknown",
		inputType = typeof(args.inputType) == "string" and args.inputType or "unknown",
		enabled = args.enabled == true,
	})
end

function CoinFlipSystem:RequestFakeFlip(sender, fakeActor)
	if not IsServer then
		return nil
	end
	GetSystemMgr()
	if sender ~= SENDER then
		return nil
	end
	if typeof(fakeActor) ~= "table" or fakeActor.isFake ~= true or not fakeActor.isActive then
		return nil
	end
	if typeof(fakeActor.seatId) ~= "string" then
		return nil
	end

	local now = os.clock()
	if typeof(fakeActor.nextFlipAt) == "number" and fakeActor.nextFlipAt > now then
		return nil
	end

	local bonusStats = EcoPresets.BuildLoadoutBonuses(
		fakeActor.equippedCoin,
		fakeActor.equippedDeskSetup,
		fakeActor.equippedChair,
		nil
	)
	local resolvedFlip = resolveActorFlip(self, {
		announcementActor = fakeActor,
		userId = fakeActor.userId,
		seatId = fakeActor.seatId,
		equippedCoin = fakeActor.equippedCoin,
		equippedDeskSetup = fakeActor.equippedDeskSetup,
		equippedChair = fakeActor.equippedChair,
		bestStreak = fakeActor.bestStreak,
		fakeActor = fakeActor,
		bonusStats = bonusStats,
		isFake = true,
		fakeId = fakeActor.fakeId,
		runData = fakeActor.runData,
		cash = fakeActor.cash,
	})

	fakeActor.runData = resolvedFlip.runData
	fakeActor.cash = (fakeActor.cash or 0) + resolvedFlip.reward
	fakeActor.nextFlipAt = now + Presets.GetFlipInterval(resolvedFlip.runData, bonusStats)
	SystemMgr.systems.TableSeatSystem:RefreshAudienceState(SENDER)

	return resolvedFlip
end

function CoinFlipSystem:BuyUpgrade(sender, player, args)
	if not IsServer then
		return
	end

	GetSystemMgr()
	local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
	if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) then
		return
	end
	player = requestingPlayer

	local seatSystem = SystemMgr.systems.TableSeatSystem
	if not seatSystem:IsPlayerSeated(player) then
		return
	end

	local upgradeKey = Presets.ResolveUpgradeKey(args and args.upgradeType)
	if not upgradeKey then
		return
	end

	local playerIns = GetPlayerIns(player, false)
	if not playerIns then
		return
	end

	local runData = normalizeRunData(playerIns)
	local currentLevel = runData[upgradeKey]
	if args.expectedLevel ~= nil then
		if typeof(args.expectedLevel) ~= "number" or args.expectedLevel ~= currentLevel then
			syncPlayerState(self, player)
			return
		end
	end
	if Presets.IsUpgradeMaxed(upgradeKey, currentLevel) then
		return
	end

	local cost = Presets.GetUpgradeCost(upgradeKey, currentLevel)
	local wins = playerIns:GetOneData(dataKey.wins)
	if wins < cost then
		return
	end

	SystemMgr.systems.EcoSystem:AddResource(SENDER, player, {
		resourceType = dataKey.wins,
		count = -cost,
		reason = "runUpgrade",
	})
	runData[upgradeKey] += 1
	playerIns:SetOneData(dataKey.runData, runData)
	SystemMgr.systems.AnalyticsSystem:LogRunUpgradePurchased(SENDER, player, {
		upgradeKey = upgradeKey,
		newLevel = runData[upgradeKey],
		cost = cost,
		cashAfterPurchase = playerIns:GetOneData(dataKey.wins),
	})
	SystemMgr.systems.AnalyticsSystem:LogFirstRunUpgrade(SENDER, player, {
		upgradeKey = upgradeKey,
		newLevel = runData[upgradeKey],
		cashAfterPurchase = playerIns:GetOneData(dataKey.wins),
	})
	applyOnboardingAction(self, player, "buyUpgrade", {
		upgradeKey = upgradeKey,
	})

	seatSystem:RegisterActivity(SENDER, player)
	refreshCashDisplays(player)
	seatSystem:RefreshAudienceState(SENDER)
	syncPlayerState(self, player, {
		upgradePurchased = upgradeKey,
	})
end

function CoinFlipSystem:GetLatestClientStateVersion()
	if IsServer then
		return 0
	end
	return latestClientStateVersion
end

local function applyClientProgressionPatch(args, includeCash: boolean): boolean
	if typeof(args) ~= "table" then
		return false
	end
	local stateVersion = args.stateVersion
	if typeof(stateVersion) == "number" then
		if stateVersion <= latestClientStateVersion then
			return false
		end
		latestClientStateVersion = stateVersion
	end

	local patch = {}
	if includeCash then
		local cash = args.cash or args.wins
		if typeof(cash) == "number" then
			patch[dataKey.wins] = cash
		end
	end
	if typeof(args.runData) == "table" then
		patch[dataKey.runData] = args.runData
	end
	if typeof(args.loadoutState) == "table" then
		patch.loadoutState = args.loadoutState
		patch[dataKey.equippedCoin] = args.loadoutState.equippedCoin
		patch[dataKey.ownedCoins] = args.loadoutState.ownedCoins
		patch[dataKey.equippedDeskSetup] = args.loadoutState.equippedDeskSetup
		patch[dataKey.ownedDeskSetups] = args.loadoutState.ownedDeskSetups
		patch[dataKey.equippedChair] = args.loadoutState.equippedChair
		patch[dataKey.ownedChairs] = args.loadoutState.ownedChairs
	end
	if typeof(args.rebirthState) == "table" then
		patch.rebirthState = args.rebirthState
		patch[dataKey.rebirth] = args.rebirthState.rebirth
		patch[dataKey.fateShards] = args.rebirthState.fateShards
		patch[dataKey.rebirthTree] = args.rebirthState.rebirthTree
	end
	if typeof(args.gamePasses) == "table" then
		patch[dataKey.gamePasses] = args.gamePasses
	end
	if typeof(args.bestStreak) == "number" then
		patch[dataKey.bestStreak] = args.bestStreak
	end
	if typeof(args.lifetimeFlips) == "number" then
		patch[dataKey.lifetimeFlips] = args.lifetimeFlips
	end
	if typeof(args.lifetimeHeads) == "number" then
		patch[dataKey.lifetimeHeads] = args.lifetimeHeads
	end
	if typeof(args.lifetimeCashEarned) == "number" then
		patch[dataKey.lifetimeCashEarned] = args.lifetimeCashEarned
	end
	if typeof(args.level) == "number" then
		patch[dataKey.level] = args.level
	end
	if typeof(args.exp) == "number" then
		patch[dataKey.exp] = args.exp
	end
	if typeof(args.records) == "table" then
		patch[dataKey.records] = args.records
	end
	if typeof(args.achievements) == "table" then
		patch[dataKey.achievements] = args.achievements
	end
	if typeof(args.equippedTitle) == "string" then
		patch[dataKey.equippedTitle] = args.equippedTitle
	end
	if typeof(args.trackedGoal) == "string" then
		patch[dataKey.trackedGoal] = args.trackedGoal
	end
	if typeof(args.dailyClaim) == "table" then
		patch[dataKey.dailyClaim] = args.dailyClaim
	end
	if next(patch) ~= nil then
		ClientData:ApplyPatch(patch)
	end
	return true
end

function CoinFlipSystem:SyncRunState(sender, player, args)
	if IsServer then
		return
	end
	if not applyClientProgressionPatch(args, true) then
		return
	end

	CoinFlipUi.SyncRunState(args)
end

function CoinFlipSystem:FlipResolved(sender, player, args)
	if IsServer then
		return
	end
	-- Keep wins patching inside CoinFlipUi.FlipResolved so delayed cash reveal masks reward until landing.
	if not applyClientProgressionPatch(args, false) then
		return
	end

	CoinFlipUi.FlipResolved(args)
end

function CoinFlipSystem:SeatStateChanged(sender, player, args)
	if IsServer then
		return
	end

	CoinFlipUi.SeatStateChanged(args)
end

function CoinFlipSystem:ObservedFlip(sender, player, args)
	if IsServer then
		return
	end

	CoinFlipUi.ObservedFlip(args)
end

function CoinFlipSystem:ReportGuideAction(sender, player, args)
	if not IsServer then
		return
	end

	GetSystemMgr()
	local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
	if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) then
		return
	end
	player = requestingPlayer
	if typeof(args) ~= "table" or typeof(args.action) ~= "string" then
		return
	end

	if args.action ~= "autoSeat" and args.action ~= "approachSeat" then
		return
	end

	applyOnboardingAction(self, player, args.action, args, true)
end

function CoinFlipSystem:HandleGuideSit(sender, player)
	if not IsServer then
		return
	end
	GetSystemMgr()
	if sender ~= SENDER then
		return
	end

	applyOnboardingAction(self, player, "autoSeat", nil, true)
end

function CoinFlipSystem:HandleGuideRebirth(sender, player)
	if not IsServer then
		return
	end
	GetSystemMgr()
	if sender ~= SENDER then
		return
	end

	applyOnboardingAction(self, player, "rebirth", nil, true)
end

function CoinFlipSystem:HandleGuideCoinPurchased(sender, player, args)
	if not IsServer then
		return
	end
	GetSystemMgr()
	if sender ~= SENDER then
		return
	end
	if typeof(args) ~= "table" then
		return
	end

	applyOnboardingAction(self, player, "coinPurchase", {
		itemId = args.itemId,
	}, true)
end

function CoinFlipSystem:HandleGuideCoinEquipped(sender, player, args)
	if not IsServer then
		return
	end
	GetSystemMgr()
	if sender ~= SENDER then
		return
	end
	if typeof(args) ~= "table" then
		return
	end

	applyOnboardingAction(self, player, "coinEquip", {
		itemId = args.itemId,
	}, true)
end

function CoinFlipSystem:UpdateOnboarding(sender, player, args)
	if IsServer then
		return
	end

	CoinFlipUi.UpdateOnboarding(args and args.onboarding)
end

return CoinFlipSystem
