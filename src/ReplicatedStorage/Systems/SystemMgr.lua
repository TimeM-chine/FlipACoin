--[[
--Author: TimeM_chine
--Created Date: Mon Apr 08 2024
--Description: SystemMgr.lua
--Version: 5.4 deterministic serial init, explicit RemoteMethods allowlist, orchestrated client/server lifecycle
--Last Modified: 2026-12-14
--]]

local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Util = require(Replicated.modules.Util)
local Types = require(Replicated.configs.Types)

local IsServer = RunService:IsServer()
local IsStudio = RunService:IsStudio()
local ClientData = if IsServer then nil else require(Replicated.Systems.ClientData)
local ListenAdded = {}
local ListenMoving = {}

local SENDER = math.random(1, 18965235)
local lifecycleMethods = {
	Init = true,
	PlayerAdded = true,
	PlayerRemoving = true,
}

local errorReporter = nil

-- Central error sink for the framework's protected dispatch/lifecycle paths.
local function reportError(message: string)
	local fullMessage = `[SystemMgr] {message}`
	if errorReporter then
		local success, reporterError = pcall(errorReporter, fullMessage)
		if not success then
			warn(`[SystemMgr] Error reporter failed: {tostring(reporterError)}`)
		end
	else
		warn(fullMessage)
	end
end

local mt = {
	__index = function(t, k)
		-- when access unloaded system, return a safe proxy object
		warn(`[SystemMgr] Unloaded system: {k}\nStack trace:\n{debug.traceback()}`)

		local safeProxy = {}
		local safeMt = {
			__index = function(_, methodName)
				warn(`[SystemMgr] Unloaded system {k} method: {methodName}\nStack trace:\n{debug.traceback()}`)
				return function(...)
					return nil
				end
			end,
		}
		setmetatable(safeProxy, safeMt)
		safeProxy.Client = setmetatable({}, safeMt)
		safeProxy.Server = setmetatable({}, safeMt)
		safeProxy.AllClients = setmetatable({}, safeMt)
		return safeProxy
	end,
}

local registeredSystems = {
	-- Keep these section comments and alphabetical order for quick system lookup.
	-- [[ Active registered systems (alphabetical order). ]] --
	AnalyticsSystem = require(Replicated.Systems.AnalyticsSystem),
	AnimateSystem = require(Replicated.Systems.AnimateSystem),
	AnnouncementSystem = require(Replicated.Systems.AnnouncementSystem),
	BuffSystem = require(Replicated.Systems.BuffSystem),
	CharacterSystem = require(Replicated.Systems.CharacterSystem),
	CoinFlipSystem = require(Replicated.Systems.CoinFlipSystem),
	DecorationSystem = require(Replicated.Systems.DecorationSystem),
	EcoSystem = require(Replicated.Systems.EcoSystem),
	EffectSystem = require(Replicated.Systems.EffectSystem),
	FakePlayerSystem = require(Replicated.Systems.FakePlayerSystem),
	GuiSystem = require(Replicated.Systems.GuiSystem),
	MusicSystem = require(Replicated.Systems.MusicSystem),
	PlayerSystem = require(Replicated.Systems.PlayerSystem),
	PotionSystem = require(Replicated.Systems.PotionSystem),
	RebirthSystem = require(Replicated.Systems.RebirthSystem),
	SettingSystem = require(Replicated.Systems.SettingSystem),
	TableSeatSystem = require(Replicated.Systems.TableSeatSystem),
	-- [[ Inactive legacy systems retained for Studio asset verification. ]] --
	-- BackpackSystem = require(Replicated.Systems.BackpackSystem),
	-- DropSystem = require(Replicated.Systems.DropSystem),
	-- PetSystem = require(Replicated.Systems.PetSystem),
	-- QuestSystem = require(Replicated.Systems.QuestSystem),
	-- TrailSystem = require(Replicated.Systems.TrailSystem),
	-- WeaponSystem = require(Replicated.Systems.WeaponSystem),
	-- WeatherSystem = require(Replicated.Systems.WeatherSystem),
}

if IsStudio then
	registeredSystems.TestSystem = require(Replicated.Systems.TestSystem)
end

-- All registered systems declare explicit RemoteMethods; no compatibility overrides remain.
local compatibilityRemoteSystems = {}

local systems = setmetatable(registeredSystems, mt)

local LoadOrder = {
	"PlayerSystem",
	"CharacterSystem",
}

local SystemMgr = {}
SystemMgr.systems = systems

local initializedSystems = {}
local lifecyclePlayers = {}
local pendingClientLifecycle
local clientLifecyclePlayer: Player?
local startError
local startFinished = Instance.new("BindableEvent")
local startState = "not_started"
local startThread = nil
local systemStates: { [string]: Types.SystemLoadState } = {}

local function readStartState()
	return startState
end

local function isLocalOnlyMethod(system, methodName: string): boolean
	return type(system.localOnlyMethods) == "table" and table.find(system.localOnlyMethods, methodName) ~= nil
end

local function getRemoteMethods(system): Types.RemoteMethods?
	return rawget(system, "RemoteMethods")
end

local function isDeclaredRemoteMethod(system, direction: Types.RemoteMethodDirection, methodName: string): boolean
	local remoteMethods = getRemoteMethods(system)
	return remoteMethods ~= nil and table.find(remoteMethods[direction], methodName) ~= nil
end

local function validateRemoteMethodList(name: string, system, direction: Types.RemoteMethodDirection)
	local remoteMethods = getRemoteMethods(system) :: Types.RemoteMethods
	local methods = remoteMethods[direction]
	assert(type(methods) == "table", `[SystemMgr] {name}.RemoteMethods.{direction} must be an array`)

	local seen = {}
	local count = 0
	local largestIndex = 0
	for index, methodName in methods do
		assert(
			type(index) == "number" and index >= 1 and index == math.floor(index),
			`[SystemMgr] {name}.RemoteMethods.{direction} must use positive integer indexes`
		)
		assert(type(methodName) == "string", `[SystemMgr] {name}.RemoteMethods.{direction}[{index}] must be a string`)
		assert(not seen[methodName], `[SystemMgr] Duplicate {direction} method {name}.{methodName}`)
		assert(not lifecycleMethods[methodName], `[SystemMgr] Lifecycle method {name}.{methodName} cannot be remote`)
		assert(
			not isLocalOnlyMethod(system, methodName),
			`[SystemMgr] Local-only method {name}.{methodName} cannot be remote`
		)
		assert(
			typeof(rawget(system, methodName)) == "function",
			`[SystemMgr] Unknown declared method {name}.{methodName}`
		)
		seen[methodName] = true
		count += 1
		largestIndex = math.max(largestIndex, index)
	end
	assert(count == largestIndex, `[SystemMgr] {name}.RemoteMethods.{direction} must be contiguous`)
end

local function validateRemoteContract(name: string, system)
	local remoteMethods = getRemoteMethods(system)
	if remoteMethods == nil then
		assert(
			compatibilityRemoteSystems[name] == true,
			`[SystemMgr] New system {name} must declare RemoteMethods.ClientToServer and RemoteMethods.ServerToClient`
		)
		return
	end

	assert(type(remoteMethods) == "table", `[SystemMgr] {name}.RemoteMethods must be a table`)
	assert(
		compatibilityRemoteSystems[name] == nil,
		`[SystemMgr] Remove {name} from compatibilityRemoteSystems when adding RemoteMethods`
	)
	for key in remoteMethods do
		assert(
			key == "ClientToServer" or key == "ServerToClient",
			`[SystemMgr] Unknown {name}.RemoteMethods field {tostring(key)}`
		)
	end
	validateRemoteMethodList(name, system, "ClientToServer")
	validateRemoteMethodList(name, system, "ServerToClient")
end

local RemoteEvent, UnreliableRemoteEvent
if IsServer then
	local function resolveClientRequest(args: Types.PackedArguments): (any?, Types.ClientRequestMethod?, string?)
		local player = args[1]
		if typeof(player) ~= "Instance" or not player:IsA("Player") or not Util.IsPlayerActive(player) then
			return nil, nil, "invalid player"
		end

		local info = args[args.n]
		if type(info) ~= "table" or type(info.sysName) ~= "string" or type(info.funName) ~= "string" then
			return nil, nil, "malformed envelope"
		end
		local envelope = info :: Types.RemoteEnvelope

		local system = rawget(registeredSystems :: any, envelope.sysName)
		if type(system) ~= "table" then
			return nil, nil, "unknown system"
		end
		if startState ~= "ready" or systemStates[envelope.sysName] ~= "ready" then
			return nil, nil, "system not ready"
		end

		local method = rawget(system, envelope.funName)
		if typeof(method) ~= "function" then
			return nil, nil, "unknown or non-function method"
		end

		if lifecycleMethods[envelope.funName] then
			return nil, nil, "lifecycle method"
		end

		if isLocalOnlyMethod(system, envelope.funName) then
			return nil, nil, "local-only method"
		end

		local remoteMethods = getRemoteMethods(system)
		if remoteMethods and not isDeclaredRemoteMethod(system, "ClientToServer", envelope.funName) then
			if isDeclaredRemoteMethod(system, "ServerToClient", envelope.funName) then
				return nil, nil, "wrong-direction method"
			end
			return nil, nil, "undeclared client-to-server method"
		end

		return system, method :: Types.ClientRequestMethod, nil
	end

	local function dispatchClientRequest(transport, ...)
		local args = table.pack(...)
		local info = args[args.n]
		local system, method, rejection = resolveClientRequest(args)
		if rejection then
			local target = type(info) == "table" and `{tostring(info.sysName)}.{tostring(info.funName)}`
				or "<invalid envelope>"
			reportError(`Blocked {transport} client request to {target}: {rejection}`)
			return
		end

		if IsStudio and isLocalOnlyMethod(system, "ObserveClientTransport") then
			local transportObserver = rawget(system, "ObserveClientTransport")
			if typeof(transportObserver) == "function" then
				transportObserver(system, transport, table.unpack(args, 1, args.n - 1))
			end
		end

		args[args.n] = nil
		args.n -= 1
		if IsStudio then
			method(system, table.unpack(args, 1, args.n))
		else
			local success, result = pcall(method, system, table.unpack(args, 1, args.n))
			if not success then
				reportError(`Failed {transport} client request: {tostring(result)}`)
			end
		end
	end

	RemoteEvent = Instance.new("RemoteEvent")
	RemoteEvent.Parent = script

	RemoteEvent.OnServerEvent:Connect(function(...)
		dispatchClientRequest("reliable", ...)
	end)

	UnreliableRemoteEvent = Instance.new("UnreliableRemoteEvent")
	UnreliableRemoteEvent.Parent = script
	UnreliableRemoteEvent.OnServerEvent:Connect(function(...)
		dispatchClientRequest("unreliable", ...)
	end)
else
	RemoteEvent = script:WaitForChild("RemoteEvent")
	UnreliableRemoteEvent = script:WaitForChild("UnreliableRemoteEvent")

	local function dispatchServerMessage(transport, ...)
		local args = table.pack(...)
		local info = args[args.n]
		if type(info) ~= "table" or type(info.sysName) ~= "string" or type(info.funName) ~= "string" then
			warn(`[SystemMgr] Blocked {transport} server message: malformed envelope`)
			return
		end

		local envelope = info :: Types.RemoteEnvelope
		local system = rawget(registeredSystems :: any, envelope.sysName)
		if type(system) ~= "table" then
			warn(
				`[SystemMgr] Blocked {transport} server message to {envelope.sysName}.{envelope.funName}: unknown system`
			)
			return
		end
		if lifecycleMethods[envelope.funName] then
			warn(
				`[SystemMgr] Blocked {transport} server message to {envelope.sysName}.{envelope.funName}: lifecycle method`
			)
			return
		end
		if isLocalOnlyMethod(system, envelope.funName) then
			warn(
				`[SystemMgr] Blocked {transport} server message to {envelope.sysName}.{envelope.funName}: local-only method`
			)
			return
		end
		if not isDeclaredRemoteMethod(system, "ServerToClient", envelope.funName) then
			local rejection = if isDeclaredRemoteMethod(system, "ClientToServer", envelope.funName)
				then "wrong-direction method"
				else "undeclared server-to-client method"
			warn(`[SystemMgr] Blocked {transport} server message to {envelope.sysName}.{envelope.funName}: {rejection}`)
			return
		end

		args[args.n] = nil
		args.n -= 1
		if systemStates[envelope.sysName] ~= "ready" then
			Replicated.Systems[envelope.sysName]:WaitForChild("IsLoaded")
		end
		local method = rawget(system, envelope.funName)
		if typeof(method) ~= "function" then
			warn(
				`[SystemMgr] Blocked {transport} server message to {envelope.sysName}.{envelope.funName}: unknown method`
			)
			return
		end
		if IsStudio then
			method(system, table.unpack(args, 1, args.n))
		else
			local success, result = pcall(function()
				method(system, table.unpack(args, 1, args.n))
			end)
			if not success then
				reportError(`Failed {transport} server message to {envelope.sysName}.{envelope.funName}: {result}`)
			end
		end
	end

	RemoteEvent.OnClientEvent:Connect(function(...)
		dispatchServerMessage("reliable", ...)
	end)

	UnreliableRemoteEvent.OnClientEvent:Connect(function(...)
		dispatchServerMessage("unreliable", ...)
	end)
end

SystemMgr.SENDER = SENDER
SystemMgr.Version = "5.4"

local function installServerBridge(name: string, system)
	local clientBridge = system.Client :: Types.ClientBridge
	local remoteMethods = getRemoteMethods(system)
	for funName, fun in system do
		if typeof(fun) ~= "function" or lifecycleMethods[funName] or isLocalOnlyMethod(system, funName) then
			continue
		end
		if remoteMethods and not isDeclaredRemoteMethod(system, "ServerToClient", funName) then
			continue
		end

		clientBridge[funName] = function(inst, player, ...)
			local args = { ... }
			table.insert(args, { sysName = name, funName = funName })
			if type(args[1]) == "table" and args[1].unreliable == true then
				UnreliableRemoteEvent:FireClient(player, nil, nil, table.unpack(args))
			else
				RemoteEvent:FireClient(player, nil, nil, table.unpack(args))
			end
		end

		if system.AllClients then
			local allClientsBridge = system.AllClients :: Types.AllClientsBridge
			allClientsBridge[funName] = function(inst, ...)
				local args = { ... }
				table.insert(args, { sysName = name, funName = funName })
				if type(args[1]) == "table" and args[1].unreliable == true then
					UnreliableRemoteEvent:FireAllClients(nil, nil, table.unpack(args))
				else
					RemoteEvent:FireAllClients(nil, nil, table.unpack(args))
				end
			end
		end
	end

	if system.PlayerAdded then
		table.insert(ListenAdded, name)
	end
	if system.PlayerRemoving then
		table.insert(ListenMoving, name)
	end
end

local function installClientBridge(name: string, system)
	local serverBridge = system.Server :: Types.ServerBridge
	local remoteMethods = getRemoteMethods(system)
	for funName, fun in system do
		if typeof(fun) ~= "function" or lifecycleMethods[funName] or isLocalOnlyMethod(system, funName) then
			continue
		end
		if remoteMethods and not isDeclaredRemoteMethod(system, "ClientToServer", funName) then
			continue
		end

		serverBridge[funName] = function(inst, ...)
			local args = { ... }
			table.insert(args, { sysName = name, funName = funName })
			if type(args[1]) == "table" and args[1].unreliable == true then
				UnreliableRemoteEvent:FireServer(nil, table.unpack(args))
			else
				RemoteEvent:FireServer(nil, table.unpack(args))
			end
		end
	end
end

local function publishClientReadiness(name)
	local readiness = Instance.new("Folder")
	readiness.Name = "IsLoaded"
	readiness.Parent = Replicated.Systems[name]
end

local function loadSystem(name)
	local system = rawget(registeredSystems :: any, name)
	assert(system, `[SystemMgr] LoadOrder references unknown system {name}`)
	assert(systemStates[name] == nil, `[SystemMgr] Duplicate initialization for {name}`)
	validateRemoteContract(name, system)
	systemStates[name] = "initializing"

	local success, result = xpcall(function()
		if IsServer then
			installServerBridge(name, system)
		else
			installClientBridge(name, system)
		end

		if system.Init then
			local initSuccess, initError = system:Init()
			if initSuccess == false then
				error(initError or `{name}.Init returned false`)
			end
		end
	end, debug.traceback)

	if not success then
		systemStates[name] = "failed"
		error(`[SystemMgr] Failed to initialize {name}: {result}`)
	end

	system.IsLoaded = true
	systemStates[name] = "ready"
	table.insert(initializedSystems, name)
	if not IsServer then
		publishClientReadiness(name)
	end
end

local function getOrderedSystemNames()
	local orderedNames = {}
	local seen = {}
	for _, name in ipairs(LoadOrder) do
		assert(not seen[name], `[SystemMgr] Duplicate LoadOrder entry {name}`)
		assert(rawget(registeredSystems :: any, name), `[SystemMgr] LoadOrder references unknown system {name}`)
		seen[name] = true
		table.insert(orderedNames, name)
	end

	local remainingNames = {}
	for name in pairs(registeredSystems) do
		if not seen[name] then
			table.insert(remainingNames, name)
		end
	end
	table.sort(remainingNames)
	for _, name in ipairs(remainingNames) do
		table.insert(orderedNames, name)
	end
	return orderedNames
end

local function runPendingClientLifecycle(): boolean
	if
		IsServer
		or startState ~= "ready"
		or clientLifecyclePlayer
		or not pendingClientLifecycle
		or not ClientData.IsInitialized()
	then
		return false
	end

	local player = pendingClientLifecycle.player
	local args = pendingClientLifecycle.args
	pendingClientLifecycle = nil
	if player ~= Players.LocalPlayer or player.Parent ~= Players then
		return false
	end

	-- Mark before invoking systems so a re-entrant InitializePlayer cannot duplicate
	-- UI handlers, schedules, rows, or pendingCalls replay.
	clientLifecyclePlayer = player
	for _, name in ipairs(getOrderedSystemNames()) do
		local system = rawget(registeredSystems :: any, name)
		local method = system and rawget(system, "PlayerAdded")
		if typeof(method) ~= "function" then
			continue
		end
		local success, result = xpcall(function()
			method(system, SENDER, player, args)
		end, debug.traceback)
		if not success then
			reportError(`Client {name}.PlayerAdded failed for {player.Name}: {result}`)
		end
	end
	return true
end

function SystemMgr.RunClientPlayerAdded(player: Player, args: any?): boolean
	if IsServer then
		return false
	end
	if player ~= Players.LocalPlayer then
		return false
	end
	if player.Parent ~= Players then
		return false
	end
	if clientLifecyclePlayer then
		return false
	end
	if not pendingClientLifecycle then
		pendingClientLifecycle = {
			player = player,
			args = args,
		}
	end
	return runPendingClientLifecycle()
end

if not IsServer then
	ClientData.Initialized.Event:Connect(function()
		if pendingClientLifecycle and not clientLifecyclePlayer then
			runPendingClientLifecycle()
		end
	end)
end

local function callPlayerLifecycle(systemName: string, methodName: string, player: Player)
	local system = rawget(registeredSystems :: any, systemName)
	local method = (system :: any)[methodName] :: Types.LifecycleMethod
	local success, result = xpcall(function()
		method(system, SENDER, player)
	end, debug.traceback)
	if not success then
		reportError(`{systemName}.{methodName} failed for {player.Name}: {result}`)
	end
end

local function clearSystemPlayerCaches(player)
	for _, system in pairs(registeredSystems) do
		for _, cacheName in ipairs({ "players", "tasks" }) do
			local cache = rawget(system, cacheName)
			if type(cache) == "table" then
				cache[player] = nil
				cache[player.UserId] = nil
			end
		end
	end
end

local function connectServerLifecycle()
	local ServerStorage = game:GetService("ServerStorage")
	local DataManager = require(ServerStorage.modules.DataManager)
	local PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)

	local function runPlayerAdded(player, lifecycleState)
		local playerIns = PlayerServerClass.GetIns(player, true)
		if not playerIns or not Util.IsPlayerActive(player) or lifecycleState.cancelled then
			return
		end

		for _, name in ipairs(ListenAdded) do
			if not Util.IsPlayerActive(player) or lifecycleState.cancelled then
				return
			end
			callPlayerLifecycle(name, "PlayerAdded", player)
			if not Util.IsPlayerActive(player) or lifecycleState.cancelled then
				return
			end
		end
	end

	local function handlePlayerAdded(player)
		if lifecyclePlayers[player] then
			return
		end
		local lifecycleState = {
			cancelled = false,
			finished = false,
			finishedEvent = Instance.new("BindableEvent"),
		}
		lifecyclePlayers[player] = lifecycleState

		local success, result = xpcall(function()
			runPlayerAdded(player, lifecycleState)
		end, debug.traceback)
		lifecycleState.finished = true
		lifecycleState.finishedEvent:Fire()
		if not success then
			reportError(`PlayerAdded failed for {player.Name}: {result}`)
		end
	end

	Players.PlayerAdded:Connect(function(player)
		task.spawn(handlePlayerAdded, player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		player:SetAttribute(Util.PlayerRemovingAttribute, true)
		local lifecycleState = lifecyclePlayers[player]
		lifecyclePlayers[player] = nil
		if lifecycleState and not lifecycleState.finished then
			lifecycleState.cancelled = true
			lifecycleState.finishedEvent.Event:Wait()
		end
		for _, name in ipairs(ListenMoving) do
			callPlayerLifecycle(name, "PlayerRemoving", player)
		end
		clearSystemPlayerCaches(player)
		PlayerServerClass.PlayerRemoving(player)
		DataManager.PlayerRemoving(player)
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(handlePlayerAdded, player)
	end
end

local function startSystems()
	for _, name in ipairs(getOrderedSystemNames()) do
		loadSystem(name)
	end

	if IsServer then
		connectServerLifecycle()
	end
end

function SystemMgr.GetInitializedSystems()
	return table.clone(initializedSystems)
end

function SystemMgr.GetRegisteredSystemNames()
	return getOrderedSystemNames()
end

function SystemMgr.GetStartState()
	return startState, startError
end

function SystemMgr.GetSystemState(name)
	return systemStates[name] or "not_started"
end

function SystemMgr.SetErrorReporter(reporter: ((message: string) -> ())?)
	errorReporter = reporter
end

function SystemMgr.AwaitStart(timeoutSeconds: number?): (boolean, string?)
	if startState == "starting" and startThread == coroutine.running() then
		error("SystemMgr.AwaitStart must not be called from the thread running Start()", 2)
	end

	local deadline = nil
	if type(timeoutSeconds) == "number" and timeoutSeconds >= 0 then
		deadline = os.clock() + timeoutSeconds
	end

	while startState ~= "ready" and startState ~= "failed" do
		if deadline and os.clock() >= deadline then
			return false, "SystemMgr.AwaitStart timed out"
		end
		task.wait(0.05)
	end

	return startState == "ready", startError
end

function SystemMgr.Start()
	if startState == "ready" then
		return true
	end
	if startState == "failed" then
		return false, startError
	end
	if startState == "starting" then
		startFinished.Event:Wait()
		return readStartState() == "ready", startError
	end

	startState = "starting"
	startThread = coroutine.running()
	local success, result = xpcall(startSystems, debug.traceback)
	if success then
		startState = "ready"
		runPendingClientLifecycle()
	else
		startState = "failed"
		startError = result
	end
	startFinished:Fire()
	return success, startError
end

return SystemMgr
