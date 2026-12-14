--!nonstrict
-- Studio-only client half of ServerStorage/tests/SystemMgrRegression.
-- Waits for the server harness's RemoteEvent and, on "run-matrix", fires the
-- Client→Server rejection matrix through the PRODUCTION SystemMgr RemoteEvent so
-- the server can judge dispatcher behavior from its own evidence. Inert outside Studio.
--
-- Every target arrives in the run-matrix payload, resolved by the server from the
-- live registry, so this file hard-codes no system or method name.

local RunService = game:GetService("RunService")
if not RunService:IsStudio() then
	return
end

local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")

local REMOTE_NAME = "SystemMgrRegressionRemote"
local bound = false

local function runMatrix(remote, options)
	local productionRemote = Replicated.Systems.SystemMgr:WaitForChild("RemoteEvent", 10)
	if not productionRemote then
		remote:FireServer("matrix-done", { fired = {}, error = "production RemoteEvent missing" })
		return
	end

	local opts = if type(options) == "table" then options else {}
	local fired = {}
	local function fire(name, ...)
		productionRemote:FireServer(...)
		table.insert(fired, name)
	end
	local function skip(name)
		table.insert(fired, `{name}:skipped`)
	end

	-- Envelope is always the last argument; the client bridge normally sends (nil, payload..., envelope).
	fire("malformed-envelope", nil, "not-a-table")
	fire("unknown-system", nil, { sysName = "NoSuchSystem", funName = "Ping" })

	if opts.lifecycleSystem then
		fire("lifecycle", nil, { sysName = opts.lifecycleSystem, funName = "PlayerAdded" })
	else
		skip("lifecycle")
	end

	if opts.localOnlySystem and opts.localOnlyMethod then
		fire("local-only", nil, { sysName = opts.localOnlySystem, funName = opts.localOnlyMethod })
	else
		skip("local-only")
	end

	if opts.wrongDirectionSystem and opts.wrongDirectionMethod then
		fire("wrong-direction", nil, { sysName = opts.wrongDirectionSystem, funName = opts.wrongDirectionMethod })
	else
		skip("wrong-direction")
	end

	if opts.undeclaredSystem and opts.undeclaredMethod then
		fire("undeclared", nil, { sysName = opts.undeclaredSystem, funName = opts.undeclaredMethod })
	else
		skip("undeclared")
	end

	-- nil holes before the envelope: the server must still find it via table.pack(...).n
	fire("nil-hole-envelope", nil, nil, nil, { sysName = "NoSuchSystem", funName = "NilHole" })

	-- Forged second slot: a declared ClientToServer method reached with the player
	-- slot filled. The server checks that this method called
	-- Util.ResolveRequestingPlayer with that pair and got nil. An empty payload
	-- can also no-op for shape reasons; that is not this case's pass condition.
	if opts.forgedSystem and opts.forgedMethod then
		fire(
			"forged-second-slot",
			Players.LocalPlayer,
			{},
			{ sysName = opts.forgedSystem, funName = opts.forgedMethod }
		)
	else
		skip("forged-second-slot")
	end

	remote:FireServer("matrix-done", { fired = fired })
end

local function bind(remote)
	if bound or not remote:IsA("RemoteEvent") then
		return
	end
	bound = true
	remote.OnClientEvent:Connect(function(kind, options)
		if kind == "hello" then
			remote:FireServer("ready")
		elseif kind == "run-matrix" then
			runMatrix(remote, options)
		end
	end)
end

local existing = Replicated:FindFirstChild(REMOTE_NAME)
if existing then
	bind(existing)
end
Replicated.ChildAdded:Connect(function(child)
	if child.Name == REMOTE_NAME then
		bind(child)
	end
end)
