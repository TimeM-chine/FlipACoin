local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Util = require(ReplicatedStorage.modules.Util)

local AnalyticsQueue = {}

local MAX_PENDING_ITEMS = 240
local MAX_FIELD_LEN = 50
local DEFAULT_RESOURCE_ID = "wins"

local defaultQueue = { pending = {}, running = false, lastAttemptAt = 0 }
local loggedFunnelKeys = setmetatable({}, { __mode = "k" })

local CUSTOM_FIELD_KEYS = {
	Enum.AnalyticsCustomFieldKeys.CustomField01.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField02.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField03.Name,
}

local function isActivePlayer(player: Player): boolean
	return typeof(player) == "Instance"
		and player:IsA("Player")
		and player.Parent == Players
		and Util.IsPlayerActive(player)
end

local function isFiniteNumber(value): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isSupportedFunnelStep(stepValue): boolean
	return type(stepValue) == "number" and stepValue == math.floor(stepValue) and stepValue >= 1 and stepValue <= 100
end

local function getDynamicInterval(): number
	-- Roblox AnalyticsService rate budget is 120 + 20 * CCU requests/minute.
	-- Keep roughly 15% headroom so spikes never trigger throttling.
	local ccu = math.max(1, #Players:GetPlayers())
	local targetPerMinute = 100 + 16 * ccu
	return math.clamp(60 / targetPerMinute, 0.25, 0.55)
end

local function getFunnelQueueKey(userId: number, funnelName: string, funnelSessionId: string, stepValue: number): string
	return `{userId}:funnel:{funnelName}:{funnelSessionId}:{stepValue}`
end

local function getOnboardingKey(userId: number, version: number, stepNumber: number): string
	return `{userId}:onboarding:{version}:{stepNumber}`
end

local function markPlayerKeyLogged(player: Player, key: string)
	local playerKeys = loggedFunnelKeys[player]
	if not playerKeys then
		playerKeys = {}
		loggedFunnelKeys[player] = playerKeys
	end
	playerKeys[key] = true
end

local function isPlayerKeyLogged(player: Player, key: string): boolean
	local playerKeys = loggedFunnelKeys[player]
	return playerKeys ~= nil and playerKeys[key] == true
end

function AnalyticsQueue.BuildCustomFields(cf1: any?, cf2: any?, cf3: any?): { [string]: string }?
	local fields: { [string]: string } = {}
	local values = { cf1, cf2, cf3 }
	local hasAny = false
	for index = 1, 3 do
		local raw = values[index]
		if raw ~= nil then
			local text = tostring(raw)
			if #text > 0 then
				if #text > MAX_FIELD_LEN then
					text = string.sub(text, 1, MAX_FIELD_LEN)
				end
				fields[CUSTOM_FIELD_KEYS[index]] = text
				hasAny = true
			end
		end
	end
	return if hasAny then fields else nil
end

local function sanitizeCustomFields(customFields: any): { [string]: string }?
	if type(customFields) ~= "table" then
		return nil
	end
	return AnalyticsQueue.BuildCustomFields(
		customFields[CUSTOM_FIELD_KEYS[1]] or customFields[1],
		customFields[CUSTOM_FIELD_KEYS[2]] or customFields[2],
		customFields[CUSTOM_FIELD_KEYS[3]] or customFields[3]
	)
end

function AnalyticsQueue.ResolveEconomyTransactionType(reason: string): string
	if type(reason) ~= "string" then
		return Enum.AnalyticsEconomyTransactionType.Gameplay.Name
	end
	if
		reason == "robuxProduct"
		or reason == "robuxDuplicateBundle"
		or reason == "Store"
		or string.find(reason, "^iap_")
		or string.find(reason, "^robux_")
		or string.find(reason, "^DevProduct")
	then
		return Enum.AnalyticsEconomyTransactionType.IAP.Name
	end
	if reason == "dailyGoal" or reason == "group_reward" or string.find(reason, "^daily_") then
		return Enum.AnalyticsEconomyTransactionType.TimedReward.Name
	end
	if string.find(reason, "^onboarding_") then
		return Enum.AnalyticsEconomyTransactionType.Onboarding.Name
	end
	if
		reason == "runUpgrade"
		or reason == "shop"
		or reason == "buyPotion"
		or string.find(reason, "^buy_")
		or string.find(reason, "^upgrade_")
	then
		return Enum.AnalyticsEconomyTransactionType.Shop.Name
	end
	return Enum.AnalyticsEconomyTransactionType.Gameplay.Name
end

local function getItemDescription(item): string
	local playerDescription = `{item.player.Name} ({item.player.UserId})`
	if item.kind == "resource" then
		return `player={playerDescription} event=Economy resource={item.resourceId} amount={item.amount} endingBalance={item.endingBalance} reason={item.reason}`
	elseif item.kind == "custom" then
		return `player={playerDescription} event=Custom name={item.eventName} value={tostring(item.value)}`
	end
	return `player={playerDescription} event=Unknown kind={tostring(item.kind)}`
end

local function logItem(item)
	if RunService:IsStudio() then
		return true
	end
	if item.kind == "resource" then
		local logEconomyEvent = AnalyticsService.LogEconomyEvent
		if type(logEconomyEvent) ~= "function" then
			return false, "LogEconomyEvent unavailable"
		end
		local amount = math.abs(item.amount)
		local flowType = if item.amount > 0
			then Enum.AnalyticsEconomyFlowType.Source
			else Enum.AnalyticsEconomyFlowType.Sink
		local reason = item.reason
		return pcall(
			logEconomyEvent,
			AnalyticsService,
			item.player,
			flowType,
			item.resourceId,
			amount,
			item.endingBalance or 0,
			AnalyticsQueue.ResolveEconomyTransactionType(reason),
			reason,
			item.customFields
		)
	elseif item.kind == "custom" then
		return pcall(
			AnalyticsService.LogCustomEvent,
			AnalyticsService,
			item.player,
			item.eventName,
			item.value,
			item.customFields
		)
	end
	return false, "unknown analytics queue item"
end

local function hasQueueCapacity(): boolean
	return #defaultQueue.pending < MAX_PENDING_ITEMS
end

local function runWorker(queue)
	if queue.running then
		return
	end
	queue.running = true
	task.spawn(function()
		while #queue.pending > 0 do
			local item = table.remove(queue.pending, 1)
			if isActivePlayer(item.player) then
				local waitTime = getDynamicInterval() - (os.clock() - queue.lastAttemptAt)
				if waitTime > 0 then
					task.wait(waitTime)
				end
				if isActivePlayer(item.player) then
					queue.lastAttemptAt = os.clock()
					local success, result = logItem(item)
					if not success then
						local description = getItemDescription(item)
						warn(`[AnalyticsService] Failed {description} error={tostring(result)}`)
					end
				end
			end
		end
		queue.running = false
	end)
end

function AnalyticsQueue.LogOnboardingStepDirect(
	player: Player,
	version: number,
	stepNumber: number,
	eventName: string,
	customFields: { [string]: string }?
): boolean
	if
		not isActivePlayer(player)
		or type(version) ~= "number"
		or version ~= math.floor(version)
		or version < 1
		or not isSupportedFunnelStep(stepNumber)
		or type(eventName) ~= "string"
		or eventName == ""
	then
		return false
	end
	local key = getOnboardingKey(player.UserId, version, stepNumber)
	if isPlayerKeyLogged(player, key) then
		return true
	end
	if RunService:IsStudio() then
		markPlayerKeyLogged(player, key)
		return true
	end
	local ok, err = pcall(
		AnalyticsService.LogOnboardingFunnelStepEvent,
		AnalyticsService,
		player,
		stepNumber,
		eventName,
		sanitizeCustomFields(customFields)
	)
	if not ok then
		warn(
			`[AnalyticsService] Direct LogOnboardingFunnelStepEvent failed player={player.Name} ({player.UserId}) step={stepNumber} name={eventName} error={tostring(
				err
			)}`
		)
		return false
	end
	markPlayerKeyLogged(player, key)
	return true
end

function AnalyticsQueue.LogFunnelStepDirect(
	player: Player,
	funnelName: string,
	funnelSessionId: string,
	stepValue: number,
	stepName: string,
	customFields: { [string]: string }?
): boolean
	if
		not isActivePlayer(player)
		or type(funnelName) ~= "string"
		or funnelName == ""
		or type(funnelSessionId) ~= "string"
		or funnelSessionId == ""
		or not isSupportedFunnelStep(stepValue)
		or type(stepName) ~= "string"
		or stepName == ""
	then
		return false
	end
	local key = getFunnelQueueKey(player.UserId, funnelName, funnelSessionId, stepValue)
	if isPlayerKeyLogged(player, key) then
		return true
	end
	if RunService:IsStudio() then
		markPlayerKeyLogged(player, key)
		return true
	end
	local ok, err = pcall(
		AnalyticsService.LogFunnelStepEvent,
		AnalyticsService,
		player,
		funnelName,
		funnelSessionId,
		stepValue,
		stepName,
		sanitizeCustomFields(customFields)
	)
	if not ok then
		warn(
			`[AnalyticsService] Direct LogFunnelStepEvent failed player={player.Name} ({player.UserId}) funnel={funnelName} step={stepValue} name={stepName} error={tostring(
				err
			)}`
		)
		return false
	end
	markPlayerKeyLogged(player, key)
	return true
end

function AnalyticsQueue.QueueResourceChange(
	player: Player,
	amount: number,
	endingBalance: number,
	reason: string,
	customFields: { [string]: string }?,
	resourceId: string?
): boolean
	if
		not isActivePlayer(player)
		or not isFiniteNumber(amount)
		or amount == 0
		or not isFiniteNumber(endingBalance)
		or endingBalance < 0
		or type(reason) ~= "string"
		or reason == ""
	then
		return false
	end
	if not hasQueueCapacity() then
		return false
	end
	local item = {
		kind = "resource",
		player = player,
		amount = amount,
		resourceId = if type(resourceId) == "string" and resourceId ~= "" then resourceId else DEFAULT_RESOURCE_ID,
		endingBalance = endingBalance,
		reason = reason,
		customFields = sanitizeCustomFields(customFields),
	}
	table.insert(defaultQueue.pending, item)
	runWorker(defaultQueue)
	return true
end

function AnalyticsQueue.QueueCustomEvent(
	player: Player,
	eventName: string,
	value: number?,
	customFields: { [string]: string }?
): boolean
	if not isActivePlayer(player) or type(eventName) ~= "string" or eventName == "" then
		return false
	end
	local numericValue = if value == nil then 1 else value
	if not isFiniteNumber(numericValue) then
		return false
	end
	if not hasQueueCapacity() then
		return false
	end
	local item = {
		kind = "custom",
		player = player,
		eventName = eventName,
		value = numericValue,
		customFields = sanitizeCustomFields(customFields),
	}
	table.insert(defaultQueue.pending, item)
	runWorker(defaultQueue)
	return true
end

function AnalyticsQueue.LogCustomEventDirect(
	player: Player,
	eventName: string,
	value: number?,
	customFields: { [string]: string }?
): boolean
	if typeof(player) ~= "Instance" or not player:IsA("Player") or type(eventName) ~= "string" or eventName == "" then
		return false
	end
	local numericValue = if value == nil then 1 else value
	if not isFiniteNumber(numericValue) then
		return false
	end
	if RunService:IsStudio() then
		return true
	end
	local ok, err = pcall(
		AnalyticsService.LogCustomEvent,
		AnalyticsService,
		player,
		eventName,
		numericValue,
		sanitizeCustomFields(customFields)
	)
	if not ok then
		warn(`[AnalyticsQueue] Direct LogCustomEvent failed {eventName}: {tostring(err)}`)
		return false
	end
	return true
end

function AnalyticsQueue.LogResourceChangeDirect(
	player: Player,
	amount: number,
	endingBalance: number,
	reason: string,
	customFields: { [string]: string }?,
	resourceId: string?
): boolean
	if
		typeof(player) ~= "Instance"
		or not player:IsA("Player")
		or not isFiniteNumber(amount)
		or amount == 0
		or not isFiniteNumber(endingBalance)
		or endingBalance < 0
		or type(reason) ~= "string"
		or reason == ""
	then
		return false
	end
	if RunService:IsStudio() then
		return true
	end
	local logEconomyEvent = AnalyticsService.LogEconomyEvent
	if type(logEconomyEvent) ~= "function" then
		return false
	end
	local resolvedResource = if type(resourceId) == "string" and resourceId ~= ""
		then resourceId
		else DEFAULT_RESOURCE_ID
	local flowType = if amount > 0 then Enum.AnalyticsEconomyFlowType.Source else Enum.AnalyticsEconomyFlowType.Sink
	local ok, err = pcall(
		logEconomyEvent,
		AnalyticsService,
		player,
		flowType,
		resolvedResource,
		math.abs(amount),
		endingBalance,
		AnalyticsQueue.ResolveEconomyTransactionType(reason),
		reason,
		sanitizeCustomFields(customFields)
	)
	if not ok then
		warn(`[AnalyticsQueue] Direct LogEconomyEvent failed {reason}: {tostring(err)}`)
		return false
	end
	return true
end

function AnalyticsQueue.RunTransitionMatrix(): (boolean, string?)
	local testPlayer = {
		Name = "TestPlayer",
		UserId = 123,
	}
	local resourceDescription = getItemDescription({
		kind = "resource",
		player = testPlayer,
		resourceId = "wins",
		amount = -12,
		endingBalance = 18,
		reason = "runUpgrade",
	})
	if
		resourceDescription
		~= "player=TestPlayer (123) event=Economy resource=wins amount=-12 endingBalance=18 reason=runUpgrade"
	then
		return false, "Economy Analytics log description mismatch"
	end

	if
		AnalyticsQueue.ResolveEconomyTransactionType("flip") ~= Enum.AnalyticsEconomyTransactionType.Gameplay.Name
		or AnalyticsQueue.ResolveEconomyTransactionType("runUpgrade") ~= Enum.AnalyticsEconomyTransactionType.Shop.Name
		or AnalyticsQueue.ResolveEconomyTransactionType("shop") ~= Enum.AnalyticsEconomyTransactionType.Shop.Name
		or AnalyticsQueue.ResolveEconomyTransactionType("dailyGoal")
			~= Enum.AnalyticsEconomyTransactionType.TimedReward.Name
		or AnalyticsQueue.ResolveEconomyTransactionType("robuxProduct") ~= Enum.AnalyticsEconomyTransactionType.IAP.Name
	then
		return false, "economy transactionType mapping mismatch"
	end

	local fields = AnalyticsQueue.BuildCustomFields("Heads", "1/1", "coin1")
	if
		not fields
		or fields[CUSTOM_FIELD_KEYS[1]] ~= "Heads"
		or fields[CUSTOM_FIELD_KEYS[2]] ~= "1/1"
		or fields[CUSTOM_FIELD_KEYS[3]] ~= "coin1"
	then
		return false, "custom field builder mismatch"
	end
	if AnalyticsQueue.BuildCustomFields(nil, "", nil) ~= nil then
		return false, "empty custom fields must return nil"
	end
	local longFields = AnalyticsQueue.BuildCustomFields(string.rep("A", 80))
	if not longFields or #longFields[CUSTOM_FIELD_KEYS[1]] ~= MAX_FIELD_LEN then
		return false, "oversized custom field was not clamped"
	end

	return true
end

return AnalyticsQueue
