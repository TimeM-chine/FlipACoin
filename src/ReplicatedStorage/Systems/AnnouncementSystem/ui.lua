local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")

local SystemMgr = require(Replicated.Systems.SystemMgr)

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local UIRuntime = PlayerGui:WaitForChild("UIRuntime")
local uiController = require(UIRuntime:WaitForChild("uiController"))

local AnnouncementUi = {}

local MAX_QUEUE_SIZE = 3

local initialized = false
local announcementQueue = {}
local activeAnnouncement
local announcementToken = 0

function AnnouncementUi.Init()
	if initialized then
		return
	end

	initialized = true
end

function AnnouncementUi.PlayAnnouncement(args)
	AnnouncementUi.Init()
	if typeof(args) ~= "table" or typeof(args.text) ~= "string" or args.text == "" then
		return
	end

	local priority = AnnouncementUi.GetAnnouncementPriority(args)
	if uiController.HasOpenWindow() and priority < 3 then
		return
	end

	-- If identical text is already active (e.g. consecutive Perfect Five Table Bonus payouts),
	-- forward immediately to uiController.SetNotification so it stacks "(x N)", refreshes lifetime,
	-- and replays the Table Bonus wave instead of dropping the second payout.
	if activeAnnouncement and activeAnnouncement.args and activeAnnouncement.args.text == args.text then
		announcementToken += 1
		local token = announcementToken
		local duration = math.min(args.duration or 2.4, 2.8)
		activeAnnouncement = {
			args = args,
			priority = math.max(activeAnnouncement.priority, priority),
		}
		uiController.SetNotification({
			text = args.text,
			lastTime = duration,
			textColor = args.textColor,
			soundName = nil,
			channel = "tableAnnouncement",
			priority = activeAnnouncement.priority,
		})
		if typeof(args.soundName) == "string" and args.soundName ~= "" then
			local musicSystem = SystemMgr.systems.MusicSystem
			if musicSystem then
				musicSystem:PlayLocalSfx({
					musicName = args.soundName,
				})
			end
		end
		if args.playTableBonusWave == true then
			local effectSystem = SystemMgr.systems.EffectSystem
			if effectSystem then
				effectSystem:PlayTableBonusCelebration(nil, nil, {
					seatId = args.recipientSeatId,
				})
			end
		end
		task.delay(duration + 0.08, function()
			if token ~= announcementToken then
				AnnouncementUi.PlayNextAnnouncement()
				return
			end
			activeAnnouncement = nil
			AnnouncementUi.PlayNextAnnouncement()
		end)
		return
	end

	-- Compress lower-priority queued chatter when a high-priority celebration arrives.
	if priority >= 3 then
		for index = #announcementQueue, 1, -1 do
			if announcementQueue[index].priority < priority then
				table.remove(announcementQueue, index)
			end
		end
	elseif #announcementQueue >= MAX_QUEUE_SIZE then
		-- Drop low-priority backlog when table is busy.
		local lowestIndex = #announcementQueue
		if announcementQueue[lowestIndex].priority >= priority then
			return
		end
		table.remove(announcementQueue, lowestIndex)
	end

	local entry = {
		args = args,
		priority = priority,
	}
	if activeAnnouncement and priority > activeAnnouncement.priority then
		announcementToken += 1
		activeAnnouncement = nil
		table.insert(announcementQueue, 1, entry)
	else
		table.insert(announcementQueue, entry)
		table.sort(announcementQueue, function(a, b)
			return a.priority > b.priority
		end)
	end
	AnnouncementUi.PlayNextAnnouncement()
end

function AnnouncementUi.PlayNextAnnouncement()
	if activeAnnouncement or #announcementQueue <= 0 then
		return
	end

	local entry = table.remove(announcementQueue, 1)
	activeAnnouncement = entry
	announcementToken += 1
	local token = announcementToken
	local args = entry.args
	local duration = math.min(args.duration or 2.4, 2.8)

	uiController.SetNotification({
		text = args.text,
		lastTime = duration,
		textColor = args.textColor,
		soundName = args.soundName,
		channel = "tableAnnouncement",
		priority = entry.priority,
	})

	if args.playTableBonusWave == true then
		local effectSystem = SystemMgr.systems.EffectSystem
		if effectSystem then
			effectSystem:PlayTableBonusCelebration(nil, nil, {
				seatId = args.recipientSeatId,
			})
		end
	end

	task.delay(duration + 0.08, function()
		if token ~= announcementToken then
			AnnouncementUi.PlayNextAnnouncement()
			return
		end
		activeAnnouncement = nil
		AnnouncementUi.PlayNextAnnouncement()
	end)
end

function AnnouncementUi.GetAnnouncementPriority(args)
	if typeof(args.priorityOverride) == "number" then
		return args.priorityOverride
	end
	if args.kind == "comboMilestone" and (args.comboTier or 0) >= 5 then
		return 4
	end
	if args.kind == "bestStreak" or (args.comboTier or 0) >= 4 then
		return 3
	end
	if args.kind == "streakMilestone" and (args.streak or 0) >= 10 then
		return 2
	end
	return 1
end

return AnnouncementUi
