local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local Types = require(ReplicatedStorage.configs.Types)
local Util = require(ReplicatedStorage.modules.Util)
local SystemMgr = require(ReplicatedStorage.Systems.SystemMgr)
local IsStudio = RunService:IsStudio()
local IsServer = RunService:IsServer()
local Context: Types.StudioTestBridgeContext = if IsServer then "server" else "client"
local BridgeName = "StudioTestBridge"
local RemoteName = "StudioTestBridgeRemote"
local lifecycleMethods = { Init = true, PlayerAdded = true, PlayerRemoving = true }
local pending = {}
local requestCount = 0
local bridge: BindableFunction?
local remote: RemoteEvent?
local installed = false

local function makeResult(ok, values, errorMessage, trace, context): Types.StudioTestBridgeResult
	return { ok = ok, values = values, error = errorMessage, traceback = trace, context = context }
end
local function fail(message, trace)
	return makeResult(false, { n = 0 }, message, trace, Context)
end
local function playerInfo(value): (Player?, number?, string?)
	if value == nil then
		return nil, nil, nil
	end
	if typeof(value) ~= "Instance" or not value:IsA("Player") then
		return nil, nil, "invalid player"
	end
	local player = Players:GetPlayerByUserId(value.UserId)
	if not player or not Util.IsPlayerActive(player) then
		return nil, nil, "invalid player"
	end
	if not IsServer and player ~= Players.LocalPlayer then
		return nil, nil, "invalid player"
	end
	return player, player.UserId, nil
end

local function resolve(systemName, methodName)
	if type(systemName) ~= "string" or type(methodName) ~= "string" then
		return nil, nil, "malformed request"
	end
	local system = rawget(SystemMgr.systems :: any, systemName)
	if type(system) ~= "table" then
		return nil, nil, "unknown system"
	end
	if SystemMgr.GetSystemState(systemName) ~= "ready" then
		return nil, nil, "system not ready"
	end
	local method = rawget(system, methodName)
	if typeof(method) ~= "function" then
		return nil, nil, "unknown or non-function method"
	end
	if lifecycleMethods[methodName] then
		return nil, nil, "lifecycle method"
	end
	return system, method, nil
end

-- Studio-only helpers for MCP-driven tests. They run in the live game VM, so
-- they reach state a fresh MCP/Command Bar require cannot (module caches, UI
-- callbacks). They never replace production remotes or business validation.
local helpers = {}
-- callModule(ModuleScript, "Fn" | ":Method", ...) on the live VM's module copy.
function helpers.callModule(module, functionName, ...)
	if typeof(module) ~= "Instance" or not module:IsA("ModuleScript") or type(functionName) ~= "string" then
		error("callModule expects (ModuleScript, functionName, ...)")
	end
	local loaded = require(module)
	local isMethod = string.sub(functionName, 1, 1) == ":"
	local fn = loaded[if isMethod then string.sub(functionName, 2) else functionName]
	if type(fn) ~= "function" then
		error(`unknown module function {functionName}`)
	end
	if isMethod then
		return fn(loaded, ...)
	end
	return fn(...)
end
if IsServer then
	-- Profile reads/writes for the Studio owner's own test player only.
	local function playerIns(player)
		local ins = require(game:GetService("ServerStorage").classes.PlayerServerClass).GetIns(player)
		if not ins then
			error("player instance unavailable")
		end
		return ins
	end
	function helpers.getData(player, key)
		return playerIns(player):GetOneData(key)
	end
	-- Writes one key and mirrors it to ClientData through the existing patch path.
	function helpers.setData(player, key, value)
		if value == nil then
			error("setData requires a value; nil cannot be mirrored to ClientData")
		end
		local applied, result = playerIns(player):SetOneData(key, value)
		if not applied then
			error(`setData rejected: {tostring(result)}`)
		end
		SystemMgr.systems.PlayerSystem:InitializePlayer(SystemMgr.SENDER, player, { data = { [key] = value } })
		return true
	end
else
	-- Runs the uiController callback bound to a button (logic, not physical input).
	function helpers.click(button)
		local playerGui = Players.LocalPlayer.PlayerGui
		local uiContainer = playerGui:FindFirstChild("UIRuntime") or playerGui:WaitForChild("Main")
		local controller = require(uiContainer.uiController)
		local recall = typeof(button) == "Instance" and controller.GetButtonRecall(button)
		if not recall then
			error("button has no uiController binding")
		end
		recall()
		return true
	end
end

local playerHelpers = { getData = true, setData = true }

local function runHelper(request, argCount)
	local helper = helpers[request.helper]
	if type(helper) ~= "function" then
		return fail("unknown helper")
	end
	-- Profile helpers act only on the requesting test player, never another player.
	local target = request.args[1]
	if
		playerHelpers[request.helper]
		and (
			typeof(target) ~= "Instance"
			or not target:IsA("Player")
			or request.playerUserId == nil
			or target.UserId ~= request.playerUserId
		)
	then
		return fail("invalid player")
	end
	local packed = table.pack(xpcall(function()
		return helper(table.unpack(request.args, 1, argCount))
	end, debug.traceback))
	if not packed[1] then
		return fail("helper error", tostring(packed[2]))
	end
	return makeResult(true, table.pack(table.unpack(packed, 2, packed.n)), nil, nil, Context)
end

local function execute(request, expectedUserId)
	if type(request) ~= "table" or request.kind ~= "request" or type(request.requestId) ~= "string" then
		return fail("malformed request")
	end
	if expectedUserId ~= nil and request.playerUserId ~= expectedUserId then
		return fail("invalid player")
	end
	if request.playerUserId ~= nil and type(request.playerUserId) ~= "number" then
		return fail("invalid player")
	end
	if type(request.args) ~= "table" then
		return fail("malformed args")
	end
	local argCount = if type(request.argCount) == "number"
		then request.argCount
		elseif type(request.args.n) == "number" then request.args.n
		else #request.args
	if argCount < 0 or argCount % 1 ~= 0 then
		return fail("malformed args")
	end
	if request.helper ~= nil then
		return runHelper(request, argCount)
	end
	local system, method, rejection = resolve(request.system, request.method)
	if rejection then
		return fail(rejection)
	end
	local callArgs = {}
	local offset = if request.injectSender == true then 1 else 0
	if offset == 1 then
		callArgs[1] = SystemMgr.SENDER
	end
	for index = 1, argCount do
		callArgs[index + offset] = request.args[index]
	end
	local packed = table.pack(xpcall(function()
		return method(system, table.unpack(callArgs, 1, argCount + offset))
	end, debug.traceback))
	if not packed[1] then
		return fail("method error", tostring(packed[2]))
	end
	return makeResult(true, table.pack(table.unpack(packed, 2, packed.n)), nil, nil, Context)
end

local function normalizeTimeout(value): number
	if type(value) ~= "number" then
		return 5
	end
	return math.clamp(value, 0, 60)
end
local function nextRequestId(): string
	requestCount += 1
	return string.format("%s:%d:%s", Context, requestCount, HttpService:GenerateGUID(false))
end
local function normalize(request)
	if type(request) ~= "table" then
		return nil, nil, "malformed request"
	end
	if request.target ~= "server" and request.target ~= "client" then
		return nil, nil, "invalid target context"
	end
	if request.helper ~= nil then
		if type(request.helper) ~= "string" then
			return nil, nil, "malformed request"
		end
	elseif type(request.system) ~= "string" or type(request.method) ~= "string" then
		return nil, nil, "malformed request"
	end
	if type(request.args) ~= "table" then
		return nil, nil, "malformed args"
	end
	local argCount = if type(request.args.n) == "number" then request.args.n else #request.args
	local player, userId, rejection = playerInfo(request.player)
	if rejection then
		return nil, nil, rejection
	end
	if request.target == "server" and not IsServer and userId == nil then
		userId = Players.LocalPlayer.UserId
	end
	if request.target == "client" and player == nil then
		if IsServer or not Players.LocalPlayer or not Util.IsPlayerActive(Players.LocalPlayer) then
			return nil, nil, "invalid player"
		end
		player = Players.LocalPlayer
		userId = player.UserId
	end
	local wire = {
		kind = "request",
		requestId = nextRequestId(),
		sourceContext = Context,
		targetContext = request.target,
		playerUserId = userId,
		system = request.system,
		method = request.method,
		helper = request.helper,
		args = request.args,
		argCount = argCount,
		injectSender = request.injectSender == true,
		timeoutSeconds = normalizeTimeout(request.timeoutSeconds),
	}
	return wire, player, nil
end

local function resolveResponse(response, sender)
	if type(response) ~= "table" or response.kind ~= "response" or type(response.requestId) ~= "string" then
		return
	end
	local entry = pending[response.requestId]
	if not entry or entry.done then
		return
	end
	if response.context ~= entry.context or response.requestContext ~= Context then
		return
	end
	if response.playerUserId ~= entry.userId then
		return
	end
	if sender and sender.UserId ~= entry.userId then
		return
	end
	entry.result = makeResult(
		response.ok == true,
		type(response.values) == "table" and response.values or { n = 0 },
		type(response.error) == "string" and response.error or nil,
		type(response.traceback) == "string" and response.traceback or nil,
		response.context
	)
	entry.done = true
end

local function awaitResponse(request, player)
	if
		(not IsServer and (not Players.LocalPlayer or not Util.IsPlayerActive(Players.LocalPlayer)))
		or (request.targetContext == "client" and (not player or not Util.IsPlayerActive(player)))
	then
		return fail("invalid player")
	end
	local entry = { context = request.targetContext, userId = request.playerUserId, done = false }
	pending[request.requestId] = entry
	if request.targetContext == "server" then
		remote:FireServer(request)
	else
		remote:FireClient(player, request)
	end
	local deadline = os.clock() + request.timeoutSeconds
	while not entry.done and os.clock() < deadline do
		task.wait()
	end
	pending[request.requestId] = nil
	return if entry.result then entry.result else fail("timeout")
end

local function invoke(request)
	if not IsStudio then
		return fail("bridge unavailable")
	end
	local wire, player, rejection = normalize(request)
	if rejection then
		return fail(rejection)
	end
	if wire.targetContext == Context then
		return execute(wire, wire.playerUserId)
	end
	return awaitResponse(wire, player)
end

local function installTransport()
	if IsServer then
		remote.OnServerEvent:Connect(function(player, message)
			if type(message) ~= "table" or not Util.IsPlayerActive(player) then
				return
			end
			if
				message.kind == "request"
				and message.sourceContext == "client"
				and message.targetContext == "server"
			then
				local response = execute(message, player.UserId)
				response.kind, response.requestId, response.requestContext, response.playerUserId =
					"response", message.requestId, "client", player.UserId
				remote:FireClient(player, response)
			elseif message.kind == "response" then
				resolveResponse(message, player)
			end
		end)
	else
		remote.OnClientEvent:Connect(function(message)
			if type(message) ~= "table" or not Players.LocalPlayer or not Util.IsPlayerActive(Players.LocalPlayer) then
				return
			end
			if
				message.kind == "request"
				and message.sourceContext == "server"
				and message.targetContext == "client"
				and message.playerUserId == Players.LocalPlayer.UserId
			then
				local response = execute(message, Players.LocalPlayer.UserId)
				response.kind, response.requestId, response.requestContext, response.playerUserId =
					"response", message.requestId, "server", Players.LocalPlayer.UserId
				remote:FireServer(response)
			elseif message.kind == "response" then
				resolveResponse(message, nil)
			end
		end)
	end
end

local StudioTestBridge = {}
function StudioTestBridge.Install(): BindableFunction?
	if not IsStudio then
		return nil
	end
	if installed then
		return bridge
	end
	if IsServer then
		remote = ReplicatedStorage:FindFirstChild(RemoteName)
		if not remote then
			remote = Instance.new("RemoteEvent")
			remote.Name = RemoteName
			remote.Parent = ReplicatedStorage
		end
		if not remote:IsA("RemoteEvent") then
			error("[StudioTestBridge] invalid transport")
		end
	else
		remote = ReplicatedStorage:WaitForChild(RemoteName, 10)
		if not remote or not remote:IsA("RemoteEvent") then
			return nil
		end
	end
	local parent = if IsServer
		then game:GetService("ServerStorage")
		else Players.LocalPlayer:WaitForChild("PlayerScripts")
	local existing = parent:FindFirstChild(BridgeName)
	if existing then
		if not existing:IsA("BindableFunction") then
			error("[StudioTestBridge] invalid bridge")
		end
		bridge = existing
	else
		bridge = Instance.new("BindableFunction")
		bridge.Name, bridge.Parent = BridgeName, parent
	end
	bridge.OnInvoke = invoke
	installTransport()
	installed = true
	return bridge
end
return StudioTestBridge
