local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local DataManager = require(ServerStorage.modules.DataManager)
local GameConfig = require(Replicated.configs.GameConfig)
local Keys = require(Replicated.configs.Keys)
local PlayerLeaderstats = require(ServerStorage.modules.PlayerLeaderstats)
local Util = require(Replicated.modules.Util)

local dataKey = Keys.DataKey
local playerInstances = {}

local PlayerServerClass = {}
PlayerServerClass.__index = PlayerServerClass

local function createPlayerIns(player: Player)
	if not Util.IsPlayerActive(player) then
		return nil
	end
	local playerIns = setmetatable({
		player = player,
		connections = {},
	}, PlayerServerClass)
	if not playerIns:WaitForDataLoaded() then
		return nil
	end
	if not Util.IsPlayerActive(player) then
		return nil
	end
	if not playerInstances[player.UserId] then
		table.insert(
			playerIns.connections,
			player.Chatted:Connect(function(message)
				PlayerServerClass.ExecuteCommand(player, message)
			end)
		)
		playerInstances[player.UserId] = playerIns
	end
	return playerInstances[player.UserId]
end

function PlayerServerClass.GetIns(player: Player, createIfNil: boolean?)
	if not player then
		return nil
	end
	local playerIns = playerInstances[player.UserId]
	if playerIns then
		return playerIns
	end
	if not Util.IsPlayerActive(player) then
		return nil
	end
	if createIfNil then
		return createPlayerIns(player)
	end
	return nil
end

function PlayerServerClass.PlayerRemoving(player: Player)
	if not player then
		return
	end
	local playerIns = playerInstances[player.UserId]
	if playerIns and type(playerIns.connections) == "table" then
		for _, connection in playerIns.connections do
			connection:Disconnect()
		end
		table.clear(playerIns.connections)
	end
	playerInstances[player.UserId] = nil
end

function PlayerServerClass:WaitForDataLoaded(): boolean
	local deadline = os.clock() + 15
	local profileLoaded = self.player:FindFirstChild("profileLoaded")
	while not profileLoaded and Util.IsPlayerActive(self.player) and os.clock() < deadline do
		task.wait(0.1)
		profileLoaded = self.player:FindFirstChild("profileLoaded")
	end
	if not profileLoaded and Util.IsPlayerActive(self.player) then
		self.player:Kick("There seems to be some problem with your network, please try again later.")
		return false
	end
	return profileLoaded ~= nil and Util.IsPlayerActive(self.player)
end

function PlayerServerClass:GetOneData(key: string)
	return DataManager:GetPlayerOneData(self.player, key)
end

function PlayerServerClass:GetAllData()
	return DataManager:GetPlayerAllData(self.player)
end

function PlayerServerClass:SetOneData(key: string, value)
	local applied, result = DataManager:SetPlayerOneData(self.player, key, value)
	if applied then
		PlayerLeaderstats.Update(self.player, { [key] = value })
	end
	return applied, result
end

function PlayerServerClass:SetDataTable(updates: { [string]: any })
	local applied, result = DataManager:SetPlayerDataTable(self.player, updates)
	if applied then
		PlayerLeaderstats.Update(self.player, updates)
	end
	return applied, result
end

function PlayerServerClass:AddOneData(key: string, num: number)
	local oldValue = self:GetOneData(key)
	if type(oldValue) ~= "number" then
		warn(`[PlayerServerClass] Numeric value not found for {self.player.Name}: {key}`)
		return false, "invalid value"
	end
	return self:SetOneData(key, oldValue + num)
end

function PlayerServerClass:ResetPlayerData()
	if self.resetRequested then
		return false, "reset already requested"
	end
	local applied, reason = DataManager:ResetPlayerData(self.player)
	if applied then
		self.resetRequested = true
	end
	return applied, reason
end

function PlayerServerClass:ResetPlayerOneData(key: string)
	return DataManager:ResetPlayerOneData(self.player, key)
end

function PlayerServerClass:ConfirmReceiptSaved(purchaseId: string): boolean
	return DataManager:ConfirmReceiptSaved(self.player, purchaseId)
end

function PlayerServerClass:LogOnboarding(step: number, stepName: string)
	local onboardingFunnelStep = self:GetOneData(dataKey.onboardingFunnelStep)
	if type(onboardingFunnelStep) ~= "number" or onboardingFunnelStep >= step then
		return
	end
	if not RunService:IsStudio() then
		local ok, err = pcall(AnalyticsService.LogOnboardingFunnelStepEvent, AnalyticsService, self.player, step, stepName)
		if not ok then
			warn(`[PlayerServerClass] LogOnboardingFunnelStepEvent failed step={step} name={stepName}: {tostring(err)}`)
			return
		end
	end
	self:SetOneData(dataKey.onboardingFunnelStep, step)
	self.player:SetAttribute("onboardingFunnelStep", step)
end

function PlayerServerClass:IsVip(): boolean
	local gamePasses = self:GetOneData(dataKey.gamePasses)
	return type(gamePasses) == "table" and gamePasses.vip == true
end

function PlayerServerClass.ExecuteCommand(player: Player, message: string)
	if
		not Util.IsPlayerActive(player) or not (RunService:IsStudio() or table.find(GameConfig.DevIds, player.UserId))
	then
		return false, "unauthorized"
	end
	local playerIns = PlayerServerClass.GetIns(player)
	if not playerIns or playerIns.resetRequested or not playerIns:GetAllData() then
		return false, "profile unavailable"
	end
	if type(message) ~= "string" or #message > 128 then
		return false, "invalid command"
	end
	local normalized = string.lower(string.match(message, "^%s*(.-)%s*$") or "")
	local SystemMgr = require(Replicated.Systems.SystemMgr)
	local SENDER = SystemMgr.SENDER
	if normalized == "/resetdata" or normalized == "/reset data" then
		return playerIns:ResetPlayerData()
	elseif string.match(normalized, "^/wins%s+(%d+)$") then
		local count = tonumber(string.match(normalized, "^/wins%s+(%d+)$"))
		if not count or count <= 0 then
			return false, "invalid wins amount"
		end
		SystemMgr.systems.EcoSystem:AddResource(SENDER, player, {
			resourceType = dataKey.wins,
			count = count,
			reason = "dev_command",
		})
		return true, `Added {count} Cash`
	elseif string.match(normalized, "^/exp%s+(%d+)$") then
		local exp = tonumber(string.match(normalized, "^/exp%s+(%d+)$"))
		if not exp or exp <= 0 then
			return false, "invalid exp amount"
		end
		SystemMgr.systems.PlayerSystem:AddExp(SENDER, player, {
			exp = exp,
			reason = "devCommand",
		})
		return true, `Added {exp} XP`
	end
	return false, "unknown command"
end

return PlayerServerClass
