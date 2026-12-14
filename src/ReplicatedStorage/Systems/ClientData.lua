local ClientData = {}
ClientData._Data = {}
ClientData.Initialized = Instance.new("BindableEvent")

local initialized = false
local initializing = false
local pendingPatches = {}
local subscriptionsByKey = {}
local subscriptionStates = setmetatable({}, { __mode = "k" })

local function assertInitialized(methodName: string)
	assert(
		initialized,
		`[ClientData] {methodName} requires initialized profile data; call AwaitInitialized or use the client PlayerAdded lifecycle`
	)
end

local function validatePatch(values)
	assert(type(values) == "table", "[ClientData] ApplyPatch requires a table")
	for key in values do
		assert(type(key) == "string", "[ClientData] ApplyPatch keys must be strings")
	end
end

local function normalizeObserveKeys(keys)
	assert(type(keys) == "table", "[ClientData] ObserveKeys requires a table of keys")

	local normalized = {}
	local count = 0
	local largestIndex = 0
	for index, key in keys do
		assert(
			type(index) == "number" and index >= 1 and index == math.floor(index),
			"[ClientData] ObserveKeys keys must be a positive integer array"
		)
		assert(type(key) == "string", "[ClientData] ObserveKeys keys must be strings")
		assert(not normalized[key], `[ClientData] ObserveKeys duplicate key {key}`)
		normalized[key] = true
		count += 1
		largestIndex = math.max(largestIndex, index)
	end
	assert(count > 0, "[ClientData] ObserveKeys requires at least one key")
	assert(count == largestIndex, "[ClientData] ObserveKeys keys must be contiguous")
	return normalized
end

local function createSubscription(keys, callback)
	local subscription = {}
	local state

	local function disconnect()
		if not state.connected then
			return
		end

		state.connected = false
		for key in state.keys do
			local subscribers = subscriptionsByKey[key]
			if subscribers then
				subscribers[subscription] = nil
				if next(subscribers) == nil then
					subscriptionsByKey[key] = nil
				end
			end
		end
		subscriptionStates[subscription] = nil
		table.clear(state.keys)
		state.callback = nil
	end

	state = {
		connected = true,
		keys = keys,
		callback = callback,
		disconnect = disconnect,
	}
	subscriptionStates[subscription] = state

	setmetatable(subscription, {
		__index = function(_, property)
			if property == "Connected" then
				return state.connected
			elseif property == "Disconnect" then
				return state.disconnect
			end
			return nil
		end,
		__newindex = function(_, property)
			error(`[ClientData] Subscription.{property} is read-only`, 2)
		end,
	})

	for key in keys do
		local subscribers = subscriptionsByKey[key]
		if not subscribers then
			subscribers = {}
			subscriptionsByKey[key] = subscribers
		end
		subscribers[subscription] = true
	end

	return subscription
end

local function dispatchChanged(changedKeys)
	local affectedSubscriptions = {}
	for key in changedKeys do
		local subscribers = subscriptionsByKey[key]
		if subscribers then
			for subscription in subscribers do
				affectedSubscriptions[subscription] = true
			end
		end
	end

	for subscription in affectedSubscriptions do
		local state = subscriptionStates[subscription]
		if state and state.connected then
			local currentSubscription = subscription
			local callback = state.callback
			task.spawn(function()
				local currentState = subscriptionStates[currentSubscription]
				if not currentState or not currentState.connected then
					return
				end

				local success, errorMessage = xpcall(function()
					callback(changedKeys, false)
				end, debug.traceback)
				if not success then
					warn(`[ClientData] ObserveKeys callback failed:\n{errorMessage}`)
				end
			end)
		end
	end
end

local function applyPatch(values, notify)
	local changedKeys = {}
	for key, value in values do
		if ClientData._Data[key] ~= value then
			ClientData._Data[key] = value
			changedKeys[key] = true
		end
	end

	if notify and next(changedKeys) ~= nil then
		dispatchChanged(table.freeze(changedKeys))
	end
end

function ClientData.IsInitialized(): boolean
	return initialized
end

function ClientData.InitData(data)
	assert(type(data) == "table", "[ClientData] InitData requires a table")
	if initialized or initializing then
		return false
	end

	initializing = true
	ClientData._Data = data
	local patchIndex = 1
	while patchIndex <= #pendingPatches do
		applyPatch(pendingPatches[patchIndex], false)
		patchIndex += 1
	end
	table.clear(pendingPatches)
	initialized = true
	initializing = false

	local flag = Instance.new("BoolValue")
	flag.Name = "initialized"
	flag.Parent = script
	ClientData.Initialized:Fire(ClientData._Data)
	return true
end

function ClientData.AwaitInitialized(timeoutSeconds: number?): boolean
	if initialized then
		return true
	end
	local timeout = if type(timeoutSeconds) == "number" and timeoutSeconds >= 0 then timeoutSeconds else 10
	return script:WaitForChild("initialized", timeout) ~= nil and initialized
end

function ClientData:GetOneData(key)
	assertInitialized("GetOneData")
	return self._Data[key]
end

function ClientData:GetAllData()
	assertInitialized("GetAllData")
	return self._Data
end

function ClientData:ApplyPatch(values)
	validatePatch(values)
	if not initialized then
		table.insert(pendingPatches, table.clone(values))
		return
	end
	applyPatch(values, true)
end

function ClientData:ObserveKeys(keys, callback)
	assertInitialized("ObserveKeys")
	assert(type(callback) == "function", "[ClientData] ObserveKeys callback must be a function")

	local normalizedKeys = normalizeObserveKeys(keys)
	local subscription = createSubscription(normalizedKeys, callback)
	local initialKeys = table.freeze(table.clone(normalizedKeys))
	local success, errorMessage = xpcall(function()
		callback(initialKeys, true)
	end, debug.traceback)
	if not success then
		subscription:Disconnect()
		error(errorMessage, 0)
	end
	return subscription
end

return ClientData
