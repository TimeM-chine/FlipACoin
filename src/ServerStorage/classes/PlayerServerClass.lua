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
		local ok, err =
			pcall(AnalyticsService.LogOnboardingFunnelStepEvent, AnalyticsService, self.player, step, stepName)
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

local MAX_SAFE_INTEGER = 9007199254740991
local DEFAULT_SOFT_GRANT = 10000
local DEFAULT_RP_GRANT = 10
local DEFAULT_EXP_GRANT = 100

-- Server-only entry point shared by TextChatCommand callbacks.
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
	local applied, result

	if normalized == "/resetdata" then
		return playerIns:ResetPlayerData()
	elseif
		normalized == "/soft"
		or normalized == "/cash"
		or normalized == "/wins"
		or string.match(normalized, "^/soft%s+%d+$")
		or string.match(normalized, "^/cash%s+%d+$")
		or string.match(normalized, "^/wins%s+%d+$")
	then
		local rawCount = string.match(normalized, "(%d+)$")
		local count = if rawCount then tonumber(rawCount) else DEFAULT_SOFT_GRANT
		if not count or count <= 0 or count > MAX_SAFE_INTEGER or count % 1 ~= 0 then
			applied, result = false, "Use /soft [positive integer]."
		else
			local balance = playerIns:GetOneData(dataKey.wins)
			if type(balance) ~= "number" or balance ~= balance or balance + count > MAX_SAFE_INTEGER then
				applied, result = false, "Cash balance would exceed the safe integer limit."
			else
				local ok, total = SystemMgr.systems.EcoSystem:AddResource(SENDER, player, {
					resourceType = dataKey.wins,
					count = count,
					reason = "dev_command",
					deferClientSync = true,
				})
				if ok then
					SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
					applied, result =
						true,
						`Cash +$ {Util.FormatNumber(count, true)} (Total: $ {Util.FormatNumber(total or 0, true)})`
				else
					applied, result = false, "Failed to update Cash."
				end
			end
		end
	elseif normalized == "/rp" or string.match(normalized, "^/rp%s+%d+$") then
		local rawCount = string.match(normalized, "(%d+)$")
		local count = if rawCount then tonumber(rawCount) else DEFAULT_RP_GRANT
		if not count or count <= 0 or count > MAX_SAFE_INTEGER or count % 1 ~= 0 then
			applied, result = false, "Use /rp [positive integer]."
		else
			local currentRp = playerIns:GetOneData(dataKey.fateShards) or 0
			if type(currentRp) ~= "number" or currentRp ~= currentRp or currentRp + count > MAX_SAFE_INTEGER then
				applied, result = false, "RP balance would exceed the safe integer limit."
			else
				local newRp = currentRp + count
				local saved = playerIns:SetOneData(dataKey.fateShards, newRp)
				if saved then
					SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
					applied, result =
						true, `RP +{Util.FormatNumber(count, true)} (Total: {Util.FormatNumber(newRp, true)} RP)`
				else
					applied, result = false, "Failed to update RP."
				end
			end
		end
	elseif string.match(normalized, "^/spread%s+%d+$") then
		local RebirthPresets = require(Replicated.Systems.RebirthSystem.Presets)
		local spreadCfg = RebirthPresets.GetFlipACoinUpgradeConfig("polishedStart")
		local maxLevel = (spreadCfg and spreadCfg.maxLevel) or 4
		local level = tonumber(string.match(normalized, "(%d+)$"))
		if not level or level < 0 or level > maxLevel or level % 1 ~= 0 then
			applied, result = false, `Use /spread <0-{maxLevel}>.`
		else
			local rebirthTree = playerIns:GetOneData(dataKey.rebirthTree)
			rebirthTree = if type(rebirthTree) == "table" then table.clone(rebirthTree) else {}
			rebirthTree.polishedStart = level
			local runData = playerIns:GetOneData(dataKey.runData)
			runData = if type(runData) == "table" then table.clone(runData) else {}
			runData.coinCountLevel = level
			local saved = playerIns:SetDataTable({
				[dataKey.rebirthTree] = rebirthTree,
				[dataKey.runData] = runData,
			})
			if saved then
				SystemMgr.systems.PlayerSystem:EvaluateAchievements(SENDER, player, {
					source = "dev_command",
				})
				SystemMgr.systems.PlayerSystem:UpdatePlayerHeadGui(player)
				SystemMgr.systems.TableSeatSystem:RefreshAudienceState(SENDER)
				SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
				applied, result = true, `Coin Spread set to Lv.{level} ({level + 1} coins/flip)`
			else
				applied, result = false, "Failed to update Coin Spread."
			end
		end
	elseif normalized == "/exp" or string.match(normalized, "^/exp%s+%d+$") then
		local rawExp = string.match(normalized, "(%d+)$")
		local exp = if rawExp then tonumber(rawExp) else DEFAULT_EXP_GRANT
		if not exp or exp <= 0 or exp > 100000000 or exp % 1 ~= 0 then
			applied, result = false, "Use /exp [positive integer]."
		else
			SystemMgr.systems.PlayerSystem:AddExp(SENDER, player, {
				exp = exp,
				reason = "dev_command",
			})
			SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
			applied, result = true, `Added {Util.FormatNumber(exp, true)} XP`
		end
	else
		applied, result = false, "Commands: /soft [amount], /rp [amount], /spread <0-4>, /exp [amount], /resetdata"
	end

	SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
		text = tostring(result),
		lastTime = 3,
		soundName = "notification",
	})
	return applied, result
end

return PlayerServerClass
