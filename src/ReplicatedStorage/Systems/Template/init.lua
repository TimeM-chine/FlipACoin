--[[
--Author: TimeM_chine
--Created Date: Wed Feb 21 2024
--Description: init.lua
--Version: 1.2 Analysis
--Last Modified: 2024-04-24 4:19:09
--]]

---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

---- requires ----
local TemplatePresets = require(script.Presets)
local Types = require(Replicated.configs.Types)
local Util = require(Replicated.modules.Util)
local RateLimit = require(Replicated.modules.RateLimit)

---- common variables ----
local IsServer = RunService:IsServer()
local SENDER, SystemMgr
local REQUEST_COOLDOWN = 0.2

---- server variables ----
local PlayerServerClass, AnalyticsService

---- client variables ----
local LocalPlayer, ClientData
local TemplateUi: any = { pendingCalls = {} }
setmetatable(TemplateUi, Types.mt)

local Template = {
	localOnlyMethods = {},
	RemoteMethods = {
		ClientToServer = { "RequestExample" },
		ServerToClient = {},
	},
	players = {},
	lastRequestAt = {},
	tasks = {},
	IsLoaded = false,
}
Template.__index = Template

if IsServer then
	Template.Client = setmetatable({}, Template)
	-- Template.AllClients = setmetatable({}, Template)
	local ServerStorage = game:GetService("ServerStorage")
	PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)
	-- AnalyticsService = game:GetService("AnalyticsService")
else
	Template.Server = setmetatable({}, Template)
	LocalPlayer = Players.LocalPlayer
	ClientData = require(Replicated.Systems.ClientData)
end

function GetSystemMgr()
	if not SystemMgr then
		SystemMgr = require(Replicated.Systems.SystemMgr)
		SENDER = SystemMgr.SENDER
	end
	return SystemMgr
end

function Template:Init()
	GetSystemMgr()
end

function Template:PlayerAdded(sender, player, args)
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
			local pendingCalls = TemplateUi.pendingCalls
			local ok, err = pcall(function()
				local loadedUi = require(script.ui)
				loadedUi.Init()
				local callIndex = 1
				while callIndex <= #pendingCalls do
					local call = pendingCalls[callIndex]
					loadedUi[call.functionName](table.unpack(call.args))
					callIndex += 1
				end
				TemplateUi = loadedUi
			end)
			uiLoading = false
			if not ok then
				warn(`[Template] Client UI failed to load: {tostring(err)}`)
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

function Template:PlayerRemoving(sender, player)
	if IsServer and sender == SENDER then
		self.lastRequestAt[player.UserId] = nil
	end
end

---- [[ Both Sides ]] ----

---- [[ Server Only ]] ----

-- Minimal Client→Server request shape. The bridge delivers a client call as
-- (Player, nil, payload...); a server-internal caller passes (SENDER, player, payload...).
-- A client that fills the second slot resolves to nil and is rejected.
function Template:RequestExample(sender, player, payload)
	local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
	if not IsServer or not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) then
		return false, "invalid request"
	end
	if type(payload) ~= "table" then
		return false, "invalid payload"
	end
	-- RateLimit records os.clock() only when it admits the call, so a rejected
	-- request never pushes the next allowed time further out.
	if not RateLimit.TryConsume(self.lastRequestAt, requestingPlayer.UserId, REQUEST_COOLDOWN) then
		return false, "too fast"
	end
	-- business logic goes here; return a structured result the caller can consume
	return true, { userId = requestingPlayer.UserId }
end

---- [[ Client Only ]] ----

return Template
