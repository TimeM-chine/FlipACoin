-- Minimal deterministic Luau test harness for Lune.
-- Specs load real `src` modules with mocks; this file never touches Studio.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local luneRequire = require

local Harness = {}

local fallbackTask = {
	wait = function() end,
	spawn = function(callback)
		callback()
	end,
	defer = function(callback)
		callback()
	end,
	delay = function(_, callback)
		callback()
	end,
}

local runtimeTypeof = typeof or function(value)
	return type(value)
end

function Harness.env(overrides)
	overrides = overrides or {}
	local services = {
		ReplicatedStorage = {},
		ServerStorage = {},
		RunService = {
			IsServer = function()
				return true
			end,
			IsClient = function()
				return false
			end,
			IsStudio = function()
				return false
			end,
		},
		Players = { LocalPlayer = nil },
	}
	for name, service in pairs(overrides.services or {}) do
		services[name] = service
	end
	local env = {
		game = {
			GetService = function(_, name)
				return services[name] or {}
			end,
		},
		workspace = {},
		Vector3 = roblox.Vector3,
		CFrame = roblox.CFrame,
		Color3 = roblox.Color3,
		UDim2 = roblox.UDim2,
		Enum = roblox.Enum,
		task = task or fallbackTask,
		warn = warn or print,
		typeof = runtimeTypeof,
		require = function(target)
			if type(target) == "table" then
				return target
			end
			if type(target) ~= "string" or string.sub(target, 1, 1) ~= "@" then
				error(`harness require supports ModuleScript tables and @lune aliases only, got {tostring(target)}`, 2)
			end
			return luneRequire(target)
		end,
	}
	for key, value in pairs(overrides) do
		if key ~= "services" then
			env[key] = value
		end
	end
	return setmetatable(env, { __index = getfenv() })
end

function Harness.load(relativePath, env)
	local source = fs.readFile(relativePath)
	local chunk = luau.load(source, { environment = env })
	return chunk()
end

function Harness.signal()
	local listeners = {}
	local signal = {}
	function signal:Connect(callback)
		local connection = {}
		function connection:Disconnect()
			listeners[connection] = nil
		end
		listeners[connection] = callback
		return connection
	end
	function signal:Fire(...)
		local snapshot = table.clone(listeners)
		for connection, callback in pairs(snapshot) do
			if listeners[connection] then
				callback(...)
			end
		end
	end
	return signal
end

function Harness.newSuite(name)
	local suite = { name = name, passed = 0 }
	function suite:check(condition, message)
		if not condition then
			error(`[{self.name}] {message or "assertion failed"}`, 2)
		end
		self.passed += 1
	end
	function suite:finish()
		print(`PASS {self.name} checks={self.passed}`)
		return { name = self.name, passed = self.passed }
	end
	return suite
end

return Harness
