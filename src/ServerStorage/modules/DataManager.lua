local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local ProfileStore = require(ServerStorage.libs.ProfileStore)
local DefaultData = require(Replicated.configs.DefaultData)
local DebugData = require(Replicated.configs.DebugData)
local GameConfig = require(Replicated.configs.GameConfig)
local Keys = require(Replicated.configs.Keys)
local TableModule = require(Replicated.modules.TableModule)
local Util = require(Replicated.modules.Util)

local ProfileStoreName = "FlipACoinPlayerData_v1"
local ProfileKeyPrefix = "Player_"
local PlayerDataStore = ProfileStore.New(ProfileStoreName, DefaultData)
local profiles = {}
local loadingPlayers = {}
local profileTags = {}
local resetOnLeave = {}

local DataManager = {}

local function getProfileKey(userId: number): string
	return ProfileKeyPrefix .. userId
end

local function applyDataUpdates(data, updates, playerName: string): (boolean, string?)
	if type(updates) ~= "table" then
		return false, "updates must be a table"
	end
	for key, value in updates do
		local current = data[key]
		if current == nil then
			if DefaultData[key] == nil then
				return false, `Can't find key {key} in {playerName}'s data`
			end
			current = DefaultData[key]
		end
		if type(current) ~= type(value) then
			return false, `data types don't match, key:{key}`
		end
	end
	for key, value in updates do
		data[key] = value
	end
	return true
end

local function clearProfile(player, profile)
	if profiles[player] ~= profile then
		return false
	end
	profiles[player] = nil
	local profileTag = profileTags[player]
	profileTags[player] = nil
	if profileTag then
		profileTag:Destroy()
	end
	return true
end

local function applyPendingReset(player, profile)
	if not resetOnLeave[player] then
		return
	end
	local data = TableModule.DeepCopy(DefaultData)
	-- Preserve purchase deduplication and permanent entitlements across a dev reset.
	for _, key in { Keys.DataKey.processedReceipts, Keys.DataKey.robuxSpent, Keys.DataKey.gamePasses, Keys.DataKey.redeemCode } do
		data[key] = profile.Data[key]
	end
	profile.Data = data
end

local function playerAdded(player: Player)
	if loadingPlayers[player] or profiles[player] then
		return
	end
	loadingPlayers[player] = true
	local profile
	local loadSuccess, loadError = xpcall(function()
		profile = PlayerDataStore:StartSessionAsync(getProfileKey(player.UserId), {
			Cancel = function()
				return not Util.IsPlayerActive(player)
			end,
		})
		if not profile then
			return
		end
		if GameConfig.isAlphaTest then
			warn("------ [[ Alpha test mode, using default data ]] ------")
			profile.Data = TableModule.DeepCopy(DefaultData)
		elseif GameConfig.IsDebug then
			warn("------ [[ Debug mode, using debug data ]] ------")
			profile.Data = TableModule.DeepCopy(DebugData)
		end
		profile:AddUserId(player.UserId)
		profile:Reconcile()
		local profileRef = profile
		profile.OnLastSave:Connect(function()
			applyPendingReset(player, profileRef)
		end)
		profile.OnSessionEnd:Connect(function()
			local ownedProfile = clearProfile(player, profileRef)
			if ownedProfile and not ProfileStore.IsClosing and Util.IsPlayerActive(player) then
				player:Kick("Your data session ended. Please rejoin.")
			end
		end)
		if not Util.IsPlayerActive(player) or not profile:IsActive() then
			profile:EndSession()
			profile = nil
			return
		end
		profiles[player] = profile
		local profileTag = Instance.new("BoolValue")
		profileTag.Name = "profileLoaded"
		profileTags[player] = profileTag
		profileTag.Parent = player
	end, debug.traceback)
	loadingPlayers[player] = nil
	if not loadSuccess then
		if profile and profile:IsActive() then
			profile:EndSession()
		end
		profile = nil
		warn(`[DataManager] Failed to load {player.Name}'s profile: {loadError}`)
	end
	if not profile and not ProfileStore.IsClosing and player.UserId > 0 and Util.IsPlayerActive(player) then
		player:Kick("Your data could not be loaded. Please rejoin.")
	end
end

Players.PlayerAdded:Connect(playerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(playerAdded, player)
end

-- NOTE: PlayerRemoving is orchestrated by SystemMgr (FRAMEWORK §3.7).
function DataManager.PlayerRemoving(player: Player)
	local profile = profiles[player]
	if profile then
		if resetOnLeave[player] then
			applyPendingReset(player, profile)
		end
		clearProfile(player, profile)
		profile:EndSession()
	end
	resetOnLeave[player] = nil
end

function DataManager:IsProfileActive(player: Player): boolean
	local profile = profiles[player]
	return profile ~= nil and profile:IsActive()
end

function DataManager:GetPlayerAllData(player: Player)
	local profile = profiles[player]
	return profile and profile.Data
end

function DataManager:GetPlayerOneData(player: Player, key: string)
	local data = DataManager:GetPlayerAllData(player)
	if not data then
		return nil
	end
	if data[key] == nil then
		warn(`[DataManager] Missing key {key} in {player.Name}'s data`)
		return nil
	end
	return data[key]
end

function DataManager:ResetPlayerData(player: Player)
	local profile = profiles[player]
	if not profile or not profile:IsActive() or not Util.IsPlayerActive(player) then
		return false, "profile unavailable"
	end
	resetOnLeave[player] = true
	player:Kick("Game data reset. Please rejoin.")
	return true
end

function DataManager:ResetPlayerOneData(player: Player, key: string)
	local defaultValue = DefaultData[key]
	if defaultValue == nil then
		return false
	end
	local value = if type(defaultValue) == "table" then TableModule.DeepCopy(defaultValue) else defaultValue
	return DataManager:SetPlayerOneData(player, key, value)
end

function DataManager:SetPlayerOneData(player: Player, key: string, value)
	local data = DataManager:GetPlayerAllData(player)
	if not data then
		return false, "profile unavailable"
	end
	return applyDataUpdates(data, { [key] = value }, player.Name)
end

function DataManager:SetPlayerDataTable(player: Player, updates: { [string]: any })
	local data = DataManager:GetPlayerAllData(player)
	if not data then
		return false, "profile unavailable"
	end
	return applyDataUpdates(data, updates, player.Name)
end

function DataManager:AddPlayerOneData(player: Player, key: string, addValue: number)
	local nowValue = DataManager:GetPlayerOneData(player, key)
	if type(nowValue) ~= "number" or type(addValue) ~= "number" then
		return false, `invalid numeric addition for key:{key}`
	end
	return DataManager:SetPlayerOneData(player, key, nowValue + addValue)
end

function DataManager:ConfirmReceiptSaved(player: Player, purchaseId: string): boolean
	local profile = profiles[player]
	if not profile or not profile:IsActive() then
		return false
	end
	profile:Save()
	local deadline = os.clock() + 15
	while profile:IsActive() and profiles[player] == profile and os.clock() < deadline do
		local saved = profile.LastSavedData[Keys.DataKey.processedReceipts]
		if type(saved) == "table" and saved[purchaseId] == true then
			return true
		end
		task.wait(0.25)
	end
	return false
end

return DataManager
