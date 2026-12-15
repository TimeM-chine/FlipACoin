---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

---- requires ----
local Presets = require(script.Presets)
local Types = require(Replicated.configs.Types)

---- common variables ----
local IsServer = RunService:IsServer()
local SENDER, SystemMgr

---- client variables ----
local uiController
local AnnouncementUi = { pendingCalls = {} }
setmetatable(AnnouncementUi, Types.mt)

local AnnouncementSystem = {
	localOnlyMethods = {
		"HandleFlipResolved",
		"BuildStreakMilestonePayload",
		"BuildBestStreakPayload",
		"BuildComboMilestonePayload",
	},
	RemoteMethods = {
		ClientToServer = {},
		ServerToClient = {
			"PlayAnnouncement",
		},
	},
	players = {},
	tasks = {},
	IsLoaded = false,
}
AnnouncementSystem.__index = AnnouncementSystem

if IsServer then
	AnnouncementSystem.Client = setmetatable({}, AnnouncementSystem)
else
	AnnouncementSystem.Server = setmetatable({}, AnnouncementSystem)
end

local function GetSystemMgr()
	if not SystemMgr then
		SystemMgr = require(Replicated.Systems.SystemMgr)
		SENDER = SystemMgr.SENDER
	end
	return SystemMgr
end

function AnnouncementSystem:Init()
	GetSystemMgr()
	self.recentAnnouncements = self.recentAnnouncements or {}
end

function AnnouncementSystem:PlayerAdded(sender, player, args)
	if IsServer then
		if sender ~= SENDER then
			return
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
			local pendingCalls = AnnouncementUi.pendingCalls
			local ok, err = pcall(function()
				local loadedUi = require(script.ui)
				loadedUi.Init()
				local callIndex = 1
				while callIndex <= #pendingCalls do
					local call = pendingCalls[callIndex]
					loadedUi[call.functionName](table.unpack(call.args))
					callIndex += 1
				end
				AnnouncementUi = loadedUi
			end)
			uiLoading = false
			if not ok then
				warn(`[AnnouncementSystem] Client UI failed to load: {tostring(err)}`)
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

function AnnouncementSystem:HandleFlipResolved(sender, player, args, extraMeta)
	if not IsServer then
		return
	end
	if sender ~= SENDER then
		return
	end

	local comboMilestone = args.comboMilestone or self:BuildComboMilestonePayload(SENDER, player, args)
	local milestone = args.streakMilestone
		or self:BuildBestStreakPayload(SENDER, player, args)
		or self:BuildStreakMilestonePayload(SENDER, player, args)
	if comboMilestone and comboMilestone.announce == true then
		if comboMilestone.comboKey == "jackpot" or not milestone or milestone.kind ~= "bestStreak" then
			milestone = comboMilestone
		end
	end
	if not milestone then
		return
	end

	local now = os.clock()
	for key, timestamp in pairs(self.recentAnnouncements) do
		if (now - timestamp) > Presets.DebounceCleanupSeconds then
			self.recentAnnouncements[key] = nil
		end
	end

	local isJackpot = milestone.kind == "comboMilestone" and milestone.comboKey == "jackpot"
	local isFakeActor = args.isFake == true
	local actorKey = if isFakeActor and typeof(args.fakeId) == "string" then args.fakeId else tostring(player.UserId)
	local dedupeKey =
		`{actorKey}:{milestone.kind or "milestone"}:{milestone.streak or milestone.comboKey or "none"}:{milestone.coinCount or 0}:{milestone.headsCount or 0}`
	if
		self.recentAnnouncements[dedupeKey]
		and (now - self.recentAnnouncements[dedupeKey]) < Presets.DebounceSeconds
	then
		return
	end
	self.recentAnnouncements[dedupeKey] = now

	local recipientUserIds = extraMeta and extraMeta.tableJackpotRecipientUserIds or nil
	local audienceReward = args.tableJackpotAudienceReward or 0
	local seatSystem = GetSystemMgr().systems.TableSeatSystem
	local audiencePlayers = seatSystem:GetAudiencePlayers(args.seatId)

	for _, audiencePlayer in ipairs(audiencePlayers) do
		if isJackpot then
			if not isFakeActor and audiencePlayer == player then
				-- Triggerer already receives merged ResultLabel + 3D celebration; skip redundant top banner.
				continue
			end

			local isPaidRecipient = not isFakeActor
				and audienceReward > 0
				and recipientUserIds ~= nil
				and recipientUserIds[audiencePlayer.UserId] == true
			local perPlayerPayload = table.clone(milestone)
			if isPaidRecipient then
				perPlayerPayload.text = Presets.BuildTableBonusRecipientText(player, audienceReward)
				perPlayerPayload.textColor = Presets.TableBonusColor
				perPlayerPayload.duration = Presets.TableBonusNotificationDuration
				perPlayerPayload.soundName = "tableBonus"
				perPlayerPayload.playTableBonusWave = true
				perPlayerPayload.recipientSeatId = seatSystem:GetPlayerSeatId(audiencePlayer)
				perPlayerPayload.priorityOverride = 4
			else
				-- Unseated observers or fake-actor 5/5 never imply a Table Bonus payout.
				perPlayerPayload.text = Presets.BuildComboText(player, args)
				perPlayerPayload.soundName = "notification"
				perPlayerPayload.playTableBonusWave = false
				perPlayerPayload.priorityOverride = 3
			end
			self.Client:PlayAnnouncement(audiencePlayer, perPlayerPayload)
		else
			local perPlayerPayload = table.clone(milestone)
			perPlayerPayload.soundName = "notification"
			self.Client:PlayAnnouncement(audiencePlayer, perPlayerPayload)
		end
	end
end

function AnnouncementSystem:BuildStreakMilestonePayload(sender, player, args)
	if not IsServer then
		return nil
	end
	if sender ~= SENDER then
		return nil
	end
	if args.result ~= "Heads" then
		return nil
	end

	local effectConfig = Presets.StreakEffects[args.streak]
	if not effectConfig then
		return nil
	end

	return {
		kind = "streakMilestone",
		userId = player.UserId,
		seatId = args.seatId,
		streak = args.streak,
		text = Presets.BuildText(player, args.streak),
		textColor = Presets.NotificationColor,
		duration = Presets.NotificationDuration,
		sfx = effectConfig.sfx,
		vfx = effectConfig.vfx,
		cameraShake = effectConfig.cameraShake,
	}
end

function AnnouncementSystem:BuildBestStreakPayload(sender, player, args)
	if not IsServer then
		return nil
	end
	if sender ~= SENDER then
		return nil
	end
	if args.result ~= "Heads" then
		return nil
	end
	if args.isBestStreak ~= true then
		return nil
	end
	if args.streak < Presets.MinBestStreakAnnouncement then
		return nil
	end

	local effectConfig = Presets.BestStreakEffect

	return {
		kind = "bestStreak",
		userId = player.UserId,
		seatId = args.seatId,
		streak = args.streak,
		bestStreak = args.bestStreak,
		text = Presets.BuildBestStreakText(player, args.streak),
		textColor = Presets.NotificationColor,
		duration = Presets.NotificationDuration,
		sfx = effectConfig.sfx,
		vfx = effectConfig.vfx,
		cameraShake = effectConfig.cameraShake,
	}
end

function AnnouncementSystem:BuildComboMilestonePayload(sender, player, args)
	if not IsServer then
		return nil
	end
	if sender ~= SENDER then
		return nil
	end
	if args.roundSuccess ~= true then
		return nil
	end

	local effectConfig = Presets.ComboEffects[args.comboKey]
	if not effectConfig then
		return nil
	end

	return {
		kind = "comboMilestone",
		userId = player.UserId,
		seatId = args.seatId,
		streak = args.streak,
		comboKey = args.comboKey,
		comboTier = args.comboTier,
		comboName = args.comboName,
		coinCount = args.coinCount,
		headsCount = args.headsCount,
		reward = args.reward,
		text = Presets.BuildComboText(player, args),
		textColor = Presets.NotificationColor,
		duration = Presets.NotificationDuration,
		sfx = effectConfig.sfx,
		vfx = effectConfig.vfx,
		cameraShake = effectConfig.cameraShake,
		announce = effectConfig.announce == true,
	}
end

function AnnouncementSystem:PlayAnnouncement(sender, player, args)
	if IsServer then
		return
	end

	AnnouncementUi.PlayAnnouncement(args)
end

return AnnouncementSystem
