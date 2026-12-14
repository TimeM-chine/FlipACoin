--!nonstrict
-- Studio-only SystemMgr framework regression. Not a system; never registered.
-- server.server.lua calls Install() in Studio, which exposes a BindableFunction
-- ServerStorage.SystemMgrRegression whose OnInvoke runs inside the game VM.
-- Run during Play from the Command Bar or MCP execute_luau (Server):
--   game.ServerStorage.SystemMgrRegression:Invoke()
-- Do NOT require this module from the Command Bar: that yields an isolated
-- SystemMgr copy (see BOOTSTRAP), and Start() on it would double-initialize.
-- Transport cases need one client in the session; the client half lives in
-- StarterPlayerScripts/SystemMgrRegressionClient.client.lua and fires the
-- rejection matrix through the production SystemMgr RemoteEvent.
--
-- The harness is project-independent: every rejection target is derived from the
-- live registry at run time, never from a hard-coded system name. A target that
-- this project cannot supply is reported as "not-covered" with a reason instead
-- of failing, so the same file runs unchanged in every project.
--
-- The forged-second-slot case fires a declared ClientToServer method with the
-- player slot filled. The dispatcher must let it through. The method itself must
-- call Util.ResolveRequestingPlayer with that forged (Player, Player) pair and
-- get nil back. Whole-profile equality stays informational: other systems may
-- write during the window. The identity matrix is resolve-requesting-player.

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local LogService = game:GetService("LogService")
local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")

local REMOTE_NAME = "SystemMgrRegressionRemote"
local CLIENT_TIMEOUT = 10
local SETTLE_SECONDS = 1

local Regression = {}

if not RunService:IsStudio() or not RunService:IsServer() then
	function Regression.Run()
		return { ok = false, error = "Studio server only", cases = {} }
	end
	function Regression.Install()
		return nil
	end
	return Regression
end

local SystemMgr = require(Replicated.Systems.SystemMgr)
local Util = require(Replicated.modules.Util)
local PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)

local LIFECYCLE_METHODS = { Init = true, PlayerAdded = true, PlayerRemoving = true }

-- status: "pass" | "fail" | "not-verified" | "not-covered" | "info". Only "fail"
-- clears report.ok; "not-verified", "not-covered" and "info" never count as PASS.
local function addCase(report, name, transport, status, detail)
	if status == true then
		status = "pass"
	elseif status == false then
		status = "fail"
	end
	table.insert(
		report.cases,
		{ name = name, transport = transport, status = status, pass = status == "pass", detail = detail }
	)
	if status == "fail" then
		report.ok = false
	end
	local tag = if transport then "transport" else "no-transport"
	print(`[SystemMgrRegression] {string.upper(status)} {name} ({tag}) {detail}`)
end

local function runGuarded(report, name, transport, body)
	local success, err = xpcall(body, debug.traceback)
	if not success then
		addCase(report, name, transport, "fail", `case threw: {tostring(err)}`)
	end
end

local function sameList(left, right)
	if #left ~= #right then
		return false
	end
	for index, value in left do
		if right[index] ~= value then
			return false
		end
	end
	return true
end

local function findMessage(messages, needle)
	for _, message in messages do
		if string.find(message, needle, 1, true) then
			return message
		end
	end
	return nil
end

local function listContains(list, name)
	return type(list) == "table" and table.find(list, name) ~= nil
end

local function getRemoteMethods(system)
	return system and rawget(system, "RemoteMethods")
end

local function isDeclaredFunction(system, methodName)
	return typeof(rawget(system, methodName)) == "function"
end

local function deepCopy(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, inner in value do
		copy[key] = deepCopy(inner)
	end
	return copy
end

local function deepEqual(left, right)
	if type(left) ~= type(right) then
		return false
	end
	if type(left) ~= "table" then
		return left == right
	end
	for key, value in left do
		if not deepEqual(value, right[key]) then
			return false
		end
	end
	for key in right do
		if left[key] == nil then
			return false
		end
	end
	return true
end

-- ---- registry-driven target selection ----
-- Each picker returns nil when this project's registry offers no suitable target;
-- the caller then records "not-covered" rather than failing.

-- A real PlayerAdded implementation, so the dispatcher's lifecycle guard has a target.
local function pickLifecycleTarget()
	for _, name in SystemMgr.GetRegisteredSystemNames() do
		local system = rawget(SystemMgr.systems, name)
		if isDeclaredFunction(system, "PlayerAdded") then
			return name, "PlayerAdded"
		end
	end
	return nil, nil
end

-- A method declared local-only on a registered system. The dispatcher resolves the
-- system and the method before it consults localOnlyMethods, so the name must also
-- be a real function or the call is rejected earlier as unknown.
local function pickLocalOnlyTarget()
	for _, name in SystemMgr.GetRegisteredSystemNames() do
		local system = rawget(SystemMgr.systems, name)
		for _, methodName in rawget(system, "localOnlyMethods") or {} do
			if not LIFECYCLE_METHODS[methodName] and isDeclaredFunction(system, methodName) then
				return name, methodName
			end
		end
	end
	return nil, nil
end

-- A ServerToClient method that is neither declared ClientToServer nor local-only,
-- so the dispatcher must classify it as wrong-direction rather than undeclared.
local function pickWrongDirectionTarget()
	for _, name in SystemMgr.GetRegisteredSystemNames() do
		local system = rawget(SystemMgr.systems, name)
		local remoteMethods = getRemoteMethods(system)
		if type(remoteMethods) ~= "table" then
			continue
		end
		for _, methodName in remoteMethods.ServerToClient or {} do
			if
				not LIFECYCLE_METHODS[methodName]
				and isDeclaredFunction(system, methodName)
				and not listContains(remoteMethods.ClientToServer, methodName)
				and not listContains(rawget(system, "localOnlyMethods"), methodName)
			then
				return name, methodName
			end
		end
	end
	return nil, nil
end

-- A declared ClientToServer method, the target of the forged-second-slot probe.
local function pickForgedTarget()
	for _, name in SystemMgr.GetRegisteredSystemNames() do
		local system = rawget(SystemMgr.systems, name)
		local remoteMethods = getRemoteMethods(system)
		if type(remoteMethods) ~= "table" then
			continue
		end
		for _, methodName in remoteMethods.ClientToServer or {} do
			if not LIFECYCLE_METHODS[methodName] and isDeclaredFunction(system, methodName) then
				return name, methodName
			end
		end
	end
	return nil, nil
end

-- Picks a registered system function that is neither lifecycle, local-only, nor
-- declared in either RemoteMethods direction, so the dispatcher must reject it
-- as undeclared. Returns nil when no registered system has one.
local function pickUndeclaredMethod()
	for _, name in SystemMgr.GetRegisteredSystemNames() do
		local system = rawget(SystemMgr.systems, name)
		local remoteMethods = getRemoteMethods(system)
		if type(remoteMethods) ~= "table" then
			continue
		end
		local declared = {}
		for _, list in
			{ remoteMethods.ClientToServer, remoteMethods.ServerToClient, rawget(system, "localOnlyMethods") }
		do
			for _, methodName in list or {} do
				declared[methodName] = true
			end
		end
		local candidates = {}
		for key, value in system do
			if
				type(key) == "string"
				and typeof(value) == "function"
				and not LIFECYCLE_METHODS[key]
				and not declared[key]
			then
				table.insert(candidates, key)
			end
		end
		table.sort(candidates)
		if candidates[1] then
			return name, candidates[1]
		end
	end
	return nil, nil
end

local function caseStartIdempotent(report)
	local before = SystemMgr.GetInitializedSystems()
	local firstOk, firstError = SystemMgr.Start()
	local secondOk, secondError = SystemMgr.Start()
	local after = SystemMgr.GetInitializedSystems()
	local startedAt = os.clock()
	local awaited, awaitError = SystemMgr.AwaitStart(0)
	local elapsed = os.clock() - startedAt
	local state = SystemMgr.GetStartState()
	local pass = firstOk == true
		and secondOk == true
		and firstError == nil
		and secondError == nil
		and sameList(before, after)
		and awaited == true
		and awaitError == nil
		and elapsed < 0.05
		and state == "ready"
	addCase(
		report,
		"start-idempotent",
		false,
		pass,
		`Start()x2=({tostring(firstOk)},{tostring(secondOk)}) systems={#before}->{#after} AwaitStart(0)={tostring(
			awaited
		)} in {string.format("%.4f", elapsed)}s state={state}`
	)
end

local function caseResolveRequestingPlayer(report, player)
	local sender = SystemMgr.SENDER
	local rows = {
		{ "Player,nil", Util.ResolveRequestingPlayer(player, nil), player },
		{ "Player,Player", Util.ResolveRequestingPlayer(player, player), nil },
		{ "SENDER,Player", Util.ResolveRequestingPlayer(sender, player), player },
		{ "SENDER,string", Util.ResolveRequestingPlayer(sender, "forged"), nil },
		{ "otherNumber,Player", Util.ResolveRequestingPlayer(sender + 1, player), nil },
	}
	local failures = {}
	for _, row in rows do
		if row[2] ~= row[3] then
			table.insert(failures, row[1])
		end
	end
	addCase(
		report,
		"resolve-requesting-player",
		false,
		#failures == 0,
		if #failures == 0 then `{#rows} rows match` else `mismatch: {table.concat(failures, ", ")}`
	)
end

local function ensureRemote()
	local remote = Replicated:FindFirstChild(REMOTE_NAME)
	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = REMOTE_NAME
		remote.Parent = Replicated
	end
	return remote
end

local function caseTransportMatrix(report, player)
	local blocked = {}
	local failed = {}
	local serverErrors = {}
	local forgedArrivals = 0
	local forgedIdentityHits = 0
	local connections = {}
	local forgedMethodName = nil
	local restoreForgedProbe = function() end

	local function cleanup()
		restoreForgedProbe()
		for _, connection in connections do
			connection:Disconnect()
		end
		SystemMgr.SetErrorReporter(nil)
	end

	-- Wraps only the selected method. While it runs, ResolveRequestingPlayer is
	-- observed; a forged (Player, Player) that returns nil counts. The wrapper
	-- restores the function before returning, including when the method errors.
	local function armForgedIdentityProbe(systemName: string, methodName: string)
		local system = rawget(SystemMgr.systems, systemName)
		local original = system and rawget(system, methodName)
		if typeof(original) ~= "function" then
			return
		end
		local resolve = Util.ResolveRequestingPlayer
		local wrapped
		wrapped = function(self, sender, explicitPlayer, ...)
			local sawForgedNil = false
			local callSender = sender
			local callExplicit = explicitPlayer
			Util.ResolveRequestingPlayer = function(resolveSender, resolvePlayer)
				local resolved = resolve(resolveSender, resolvePlayer)
				if
					resolveSender == callSender
					and resolvePlayer == callExplicit
					and typeof(callSender) == "Instance"
					and callSender:IsA("Player")
					and callExplicit == callSender
					and resolved == nil
				then
					sawForgedNil = true
				end
				return resolved
			end
			local packedArgs = table.pack(self, sender, explicitPlayer, ...)
			local callOk, results = xpcall(function()
				return table.pack(original(table.unpack(packedArgs, 1, packedArgs.n)))
			end, debug.traceback)
			Util.ResolveRequestingPlayer = resolve
			if sawForgedNil then
				forgedIdentityHits += 1
			end
			if not callOk then
				error(results)
			end
			return table.unpack(results, 1, results.n)
		end
		system[methodName] = wrapped
		restoreForgedProbe = function()
			if rawget(system, methodName) == wrapped then
				system[methodName] = original
			end
			Util.ResolveRequestingPlayer = resolve
		end
	end

	-- Targets are resolved from the live registry so the harness needs no edit when
	-- a project activates or deactivates systems.
	local lifecycleSystem = pickLifecycleTarget()
	local localOnlySystem, localOnlyMethod = pickLocalOnlyTarget()
	local wrongDirectionSystem, wrongDirectionMethod = pickWrongDirectionTarget()
	local forgedSystem, forgedMethod = pickForgedTarget()
	local undeclaredSystem, undeclaredMethod = pickUndeclaredMethod()
	forgedMethodName = forgedMethod

	local playerIns = PlayerServerClass.GetIns(player, false)
	local dataBefore = playerIns and deepCopy(playerIns:GetAllData()) or nil

	local success, err = xpcall(function()
		if forgedSystem and forgedMethod then
			armForgedIdentityProbe(forgedSystem, forgedMethod)
		end

		local remote = ensureRemote()
		local productionRemote = Replicated.Systems.SystemMgr:FindFirstChild("RemoteEvent")
		assert(productionRemote, "production SystemMgr RemoteEvent missing")

		SystemMgr.SetErrorReporter(function(message)
			if string.find(message, "Blocked ", 1, true) then
				table.insert(blocked, message)
			else
				table.insert(failed, message)
			end
		end)
		table.insert(
			connections,
			LogService.MessageOut:Connect(function(message, messageType)
				if messageType == Enum.MessageType.MessageError then
					table.insert(serverErrors, message)
				end
			end)
		)
		-- Read-only observer on the production remote: positive server-side evidence that the
		-- forged row arrived with the player slot filled. Does not affect SystemMgr's own handler.
		table.insert(
			connections,
			productionRemote.OnServerEvent:Connect(function(sender, ...)
				local args = table.pack(...)
				local envelope = args[args.n]
				if
					sender == player
					and args[1] == player
					and forgedMethodName
					and type(envelope) == "table"
					and envelope.funName == forgedMethodName
				then
					forgedArrivals += 1
				end
			end)
		)

		local clientReady = false
		local clientReport = nil
		table.insert(
			connections,
			remote.OnServerEvent:Connect(function(sender, kind, payload)
				if sender ~= player then
					return
				end
				if kind == "ready" then
					clientReady = true
				elseif kind == "matrix-done" and type(payload) == "table" then
					clientReport = payload
				end
			end)
		)

		-- Handshake: a FireClient issued in the same frame the RemoteEvent was created can
		-- reach the client before its LocalScript has bound. "hello" is idempotent, so repeat
		-- it until the client answers "ready"; "run-matrix" is then fired exactly once.
		local deadline = os.clock() + CLIENT_TIMEOUT
		while not clientReady and os.clock() < deadline do
			remote:FireClient(player, "hello")
			task.wait(0.25)
		end
		if not clientReady then
			addCase(
				report,
				"transport-matrix",
				true,
				"fail",
				`client never answered hello within {CLIENT_TIMEOUT}s (is the client LocalScript synced?)`
			)
			return
		end

		remote:FireClient(player, "run-matrix", {
			lifecycleSystem = lifecycleSystem,
			localOnlySystem = localOnlySystem,
			localOnlyMethod = localOnlyMethod,
			wrongDirectionSystem = wrongDirectionSystem,
			wrongDirectionMethod = wrongDirectionMethod,
			forgedSystem = forgedSystem,
			forgedMethod = forgedMethod,
			undeclaredSystem = undeclaredSystem,
			undeclaredMethod = undeclaredMethod,
		})
		while clientReport == nil and os.clock() < deadline do
			task.wait(0.05)
		end
		task.wait(SETTLE_SECONDS)
		local dataAfter = playerIns and playerIns:GetAllData() or nil

		if clientReport == nil then
			addCase(
				report,
				"transport-matrix",
				true,
				"fail",
				`client accepted run-matrix but sent no matrix-done within {CLIENT_TIMEOUT}s`
			)
			return
		end

		-- Cases whose target exists in this project must produce the dispatcher's
		-- rejection message; cases without a target are recorded as not-covered.
		local consumed = {}
		local expectations = {
			{ "reject-malformed-envelope", "<invalid envelope>: malformed envelope" },
			{ "reject-unknown-system", "NoSuchSystem.Ping: unknown system" },
			{ "reject-lifecycle", lifecycleSystem and `{lifecycleSystem}.PlayerAdded: lifecycle method` or nil },
			{
				"reject-local-only",
				localOnlySystem and `{localOnlySystem}.{localOnlyMethod}: local-only method` or nil,
			},
			{
				"reject-wrong-direction",
				wrongDirectionSystem and `{wrongDirectionSystem}.{wrongDirectionMethod}: wrong-direction method` or nil,
			},
			{ "nil-hole-envelope", "NoSuchSystem.NilHole: unknown system" },
			{
				"reject-undeclared",
				undeclaredSystem and `{undeclaredSystem}.{undeclaredMethod}: undeclared client-to-server method` or nil,
			},
		}
		for _, expectation in expectations do
			local name = expectation[1]
			local needle = expectation[2]
			if not needle then
				addCase(report, name, true, "not-covered", `no registered system supplies a target for {name}`)
			else
				local message = findMessage(blocked, needle)
				if message then
					consumed[message] = true
				end
				addCase(
					report,
					name,
					true,
					message ~= nil,
					if message then message else `no Blocked message containing "{needle}"`
				)
			end
		end

		-- Forged second slot. The row must arrive with the player slot filled, the
		-- dispatcher must not block it, and the method must consult
		-- ResolveRequestingPlayer with that forged pair and get nil. Profile
		-- equality stays informational below.
		local forgedNeedle = forgedSystem and `{forgedSystem}.{forgedMethod}` or nil
		local forgedBlocked = forgedNeedle and findMessage(blocked, forgedNeedle) or nil
		if forgedBlocked then
			consumed[forgedBlocked] = true
		end
		if not forgedNeedle then
			addCase(
				report,
				"forged-second-slot-rejected",
				true,
				"not-covered",
				"no registered system declares a ClientToServer method"
			)
		else
			local forgedPass = forgedArrivals == 1
				and forgedBlocked == nil
				and #serverErrors == 0
				and forgedIdentityHits == 1
			addCase(
				report,
				"forged-second-slot-rejected",
				true,
				forgedPass,
				`target={forgedNeedle} arrivals={forgedArrivals} noBlocked={tostring(forgedBlocked == nil)} serverErrors={#serverErrors} identityHits={forgedIdentityHits}`
			)
		end

		-- Informational: whether the persistent profile changed during the window. Not a
		-- pass/fail signal, because unrelated systems may legitimately write on a timer.
		if dataBefore ~= nil and dataAfter ~= nil then
			addCase(
				report,
				"profile-unchanged-during-forgery",
				false,
				"info",
				`profile {if deepEqual(dataBefore, dataAfter) then "unchanged" else "changed"} during the forged window`
			)
		end

		addCase(
			report,
			"client-rows-fired",
			false,
			"info",
			`client self-report (not evidence): {table.concat(clientReport.fired or {}, ", ")}`
		)

		for _, message in blocked do
			if not consumed[message] then
				print(`[SystemMgrRegression] unexpected Blocked capture: {message}`)
			end
		end
		for _, message in failed do
			print(`[SystemMgrRegression] unexpected reporter capture: {message}`)
		end
		for _, message in serverErrors do
			print(`[SystemMgrRegression] server error during matrix window: {message}`)
		end
	end, debug.traceback)

	cleanup()
	if not success then
		addCase(report, "transport-matrix", true, "fail", `case threw: {tostring(err)}`)
	end
end

local function caseClientDataIsolated(report)
	local clone = Replicated.Systems.ClientData:Clone()
	local success, result = xpcall(function()
		local ClientData = require(clone)
		ClientData:ApplyPatch({ a = 1 })
		ClientData:ApplyPatch({ a = 2, b = "x" })
		assert(not ClientData.IsInitialized(), "initialized before InitData")
		assert(ClientData.InitData({ a = 0, c = true }) == true, "InitData returned false")
		assert(ClientData:GetOneData("a") == 2, "early patches not merged in order")
		assert(ClientData:GetOneData("b") == "x", "early patch key missing")
		assert(ClientData:GetOneData("c") == true, "InitData key missing")
		assert(ClientData:GetAllData() == ClientData._Data, "GetAllData must return the live table")

		local calls = {}
		local subscription = ClientData:ObserveKeys({ "a", "b" }, function(keys, initial)
			table.insert(calls, { keys = keys, initial = initial })
		end)
		assert(#calls == 1 and calls[1].initial == true, "initial callback missing")

		ClientData:ApplyPatch({ a = 2 })
		task.wait()
		assert(#calls == 1, "same-value patch fired a callback")

		ClientData:ApplyPatch({ a = 3, b = "y" })
		task.wait()
		assert(#calls == 2, `two-key patch fired {#calls - 1} callbacks, expected 1`)
		assert(calls[2].keys.a and calls[2].keys.b, "callback did not carry both keys")

		subscription:Disconnect()
		subscription:Disconnect()
		assert(subscription.Connected == false, "Disconnect did not clear Connected")
		ClientData:ApplyPatch({ a = 4 })
		task.wait()
		assert(#calls == 2, "callback fired after Disconnect")
		return `{#calls} callbacks, values a={ClientData:GetOneData("a")} b={ClientData:GetOneData("b")}`
	end, debug.traceback)
	clone:Destroy()
	addCase(report, "clientdata-isolated-copy", false, success, if success then result else tostring(result))
end

function Regression.Run()
	local report = {
		ok = true,
		placeId = game.PlaceId,
		placeVersion = game.PlaceVersion,
		cases = {},
	}
	local player = Players:GetPlayers()[1]

	runGuarded(report, "start-idempotent", false, function()
		caseStartIdempotent(report)
	end)
	if player then
		runGuarded(report, "resolve-requesting-player", false, function()
			caseResolveRequestingPlayer(report, player)
		end)
		caseTransportMatrix(report, player) -- guards and cleans up internally
	else
		addCase(report, "resolve-requesting-player", false, "fail", "no player in session")
		addCase(report, "transport-matrix", true, "fail", "no player in session")
	end
	caseClientDataIsolated(report) -- xpcall inside

	local notVerified, notCovered = 0, 0
	for _, case in report.cases do
		if case.status == "not-verified" then
			notVerified += 1
		elseif case.status == "not-covered" then
			notCovered += 1
		end
	end
	report.notVerified = notVerified
	report.notCovered = notCovered
	local summary = HttpService:JSONEncode({
		ok = report.ok,
		notVerified = notVerified,
		notCovered = notCovered,
		placeId = report.placeId,
		placeVersion = report.placeVersion,
		cases = #report.cases,
	})
	print(`[SystemMgrRegression] summary {summary}`)
	return report
end

-- Called by server.server.lua in Studio only. The OnInvoke closure runs in the
-- game VM, so Run() sees the live SystemMgr instance rather than an isolated copy.
function Regression.Install(): BindableFunction
	local existing = ServerStorage:FindFirstChild("SystemMgrRegression")
	if existing and existing:IsA("BindableFunction") then
		return existing
	end
	local entry = Instance.new("BindableFunction")
	entry.Name = "SystemMgrRegression"
	entry.OnInvoke = function()
		local success, result = xpcall(Regression.Run, debug.traceback)
		if success then
			return result
		end
		return { ok = false, error = tostring(result), cases = {} }
	end
	entry.Parent = ServerStorage
	return entry
end

return Regression
