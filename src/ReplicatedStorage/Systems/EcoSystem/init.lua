--[[
--Author: TimeM_chine
--Created Date: Mon Feb 26 2024
--Description: EcoSystem init.lua (SystemMgr 5.4 + ProfileStore receipt idempotency)
--Version: 2.0
--Last Modified: 2026-12-14
--]]
---- services ----
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

---- requires ----
local EcoPresets = require(script.Presets)
local GameConfig = require(Replicated.configs.GameConfig)
local Keys = require(Replicated.configs.Keys)
local RateLimit = require(Replicated.modules.RateLimit)
local Textures = require(Replicated.configs.Textures)
local Types = require(Replicated.configs.Types)
local Util = require(Replicated.modules.Util)
local dataKey = Keys.DataKey
local ItemType = Keys.ItemType

---- common variables ----
local IsServer = RunService:IsServer()
local SENDER, SystemMgr
local PRODUCT_INFO_CACHE_TTL = 600
local PRODUCT_INFO_RETRY_DELAYS = { 0.5, 1.5, 3.0 }
local productInfoCache: { [string]: { info: any, fetchedAt: number } } = {}
local productInfoInFlight: { [string]: { waiters: { thread } } } = {}

---- server variables ----
local PlayerServerClass, AnalyticsQueue
local productFunctions = {}
local gamePassFunctions = {}
local processingReceipts = {}
local loggedDeliveryReceipts = {}
local trackedGoalRateLimits: { [number]: number } = {}
local TRACKED_GOAL_COOLDOWN_SECONDS = 0.2

---- client variables ----
local LocalPlayer, ClientData
local latestLoadoutStateVersion = 0
local EcoUi: any = { pendingCalls = {} }
setmetatable(EcoUi, Types.mt)

local EcoSystem = {
	localOnlyMethods = {
		"AddResource",
		"GetLoadoutState",
		"GetLoadoutBonuses",
		"GetProductInfoAsync",
		"GrantFlipACoinProduct",
		"GrantPotionProduct",
		"GiveItem",
		"OpenGuideShopItem",
		"OpenGuideInventoryItem",
	},
	RemoteMethods = {
		ClientToServer = {
			"ReportGrowthPanelOpened",
			"RequestShopPurchase",
			"RequestEquipItem",
			"RequestSetTrackedGoal",
			"RedeemCode",
			"BuyPotionByWins",
		},
		ServerToClient = {
			"ResourceUpdated",
			"SyncLoadoutState",
			"ItemGranted",
			"BuyGamePass",
		},
	},
	players = {},
	tasks = {},
	IsLoaded = false,
}
EcoSystem.__index = EcoSystem
EcoSystem.OnBuySuccess = nil :: BindableEvent?
EcoSystem.OnDataSyc = nil :: BindableEvent?
EcoSystem.OnResourceSyc = nil :: BindableEvent?

if IsServer then
	EcoSystem.Client = setmetatable({}, EcoSystem)
	local ServerStorage = game:GetService("ServerStorage")
	PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)
	AnalyticsQueue = require(ServerStorage.modules.AnalyticsQueue)
else
	EcoSystem.Server = setmetatable({}, EcoSystem)
	LocalPlayer = Players.LocalPlayer
	ClientData = require(Replicated.Systems.ClientData)
end

local function getSystemMgr()
	if not SystemMgr then
		SystemMgr = require(Replicated.Systems.SystemMgr)
		SENDER = SystemMgr.SENDER
	end
	return SystemMgr
end

local function isStoreIdConfigured(id): boolean
	return typeof(id) == "number" and id > 0 and id == math.floor(id)
end

local function fetchProductInfoWithRetry(assetId: number, infoType: Enum.InfoType): (boolean, any)
	if not isStoreIdConfigured(assetId) or typeof(infoType) ~= "EnumItem" then
		return false, "invalid arguments"
	end
	local cacheKey = `{infoType.Name}:{assetId}`
	local cached = productInfoCache[cacheKey]
	if cached and os.clock() - cached.fetchedAt < PRODUCT_INFO_CACHE_TTL then
		return true, cached.info
	end
	local inFlight = productInfoInFlight[cacheKey]
	if inFlight then
		table.insert(inFlight.waiters, coroutine.running())
		return coroutine.yield()
	end
	local entry = { waiters = {} }
	productInfoInFlight[cacheKey] = entry
	local ok = false
	local info: any = nil
	for attempt = 1, #PRODUCT_INFO_RETRY_DELAYS + 1 do
		ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(assetId, infoType)
		end)
		if ok and type(info) == "table" then
			break
		end
		local delaySeconds = PRODUCT_INFO_RETRY_DELAYS[attempt]
		if delaySeconds then
			task.wait(delaySeconds)
		end
	end
	local succeeded = ok and type(info) == "table"
	if succeeded then
		productInfoCache[cacheKey] = { info = info, fetchedAt = os.clock() }
	end
	productInfoInFlight[cacheKey] = nil
	for _, waiter in entry.waiters do
		if coroutine.status(waiter) == "suspended" then
			task.spawn(waiter, succeeded, info)
		end
	end
	return succeeded, info
end

function EcoSystem:GetProductInfoAsync(assetId: number, infoType: Enum.InfoType): (boolean, any)
	return fetchProductInfoWithRetry(assetId, infoType)
end

---- [[ Receipt & GamePass Handlers ]] ----
local function receiptDecision(granted: boolean)
	return if granted
		then Enum.ProductPurchaseDecision.PurchaseGranted
		else Enum.ProductPurchaseDecision.NotProcessedYet
end

local function isValidReceiptPlayerId(userId): boolean
	if type(userId) ~= "number" or userId ~= math.floor(userId) then
		return false
	end
	return userId > 0 or (RunService:IsStudio() and userId < 0)
end

local function processReceiptLocked(receiptInfo)
	local handler = productFunctions[receiptInfo.ProductId]
	if not handler then
		warn(`[EcoSystem] Missing product handler for product {receiptInfo.ProductId}; keeping receipt pending.`)
		return receiptDecision(false)
	end

	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	local playerIns = player and PlayerServerClass.GetIns(player)
	-- Wait for ProfileStore session load on rejoin so pending Roblox receipts settle on first delivery.
	local waitDeadline = os.clock() + 15
	while player and not playerIns and Util.IsPlayerActive(player) and os.clock() < waitDeadline do
		task.wait(0.1)
		playerIns = PlayerServerClass.GetIns(player)
	end
	if not player or not playerIns or not Util.IsPlayerActive(player) then
		return receiptDecision(false)
	end

	local purchaseId = tostring(receiptInfo.PurchaseId)
	local profileReceipts = playerIns:GetOneData(dataKey.processedReceipts)
	if type(profileReceipts) ~= "table" then
		return receiptDecision(false)
	end

	-- Already applied in this profile: only grant after ProfileStore confirms persistence.
	if profileReceipts[purchaseId] == true then
		local confirmed = playerIns:ConfirmReceiptSaved(purchaseId)
		if confirmed and not loggedDeliveryReceipts[purchaseId] then
			loggedDeliveryReceipts[purchaseId] = true
			getSystemMgr().systems.AnalyticsSystem:LogPurchaseDelivery(SENDER, player, {
				purchaseType = "product",
				storeId = receiptInfo.ProductId,
			})
		end
		return receiptDecision(confirmed)
	end

	local grantSuccess, grantResult = pcall(handler, receiptInfo, player)
	if not grantSuccess or not grantResult then
		warn(`[EcoSystem] Error processing product {receiptInfo.ProductId} for {player.Name}: {tostring(grantResult)}`)
		return receiptDecision(false)
	end

	local nextReceipts = table.clone(profileReceipts)
	nextReceipts[purchaseId] = true
	local recorded, recordErr = playerIns:SetOneData(dataKey.processedReceipts, nextReceipts)
	if not recorded then
		warn(
			`[EcoSystem] Failed to record processedReceipts for {receiptInfo.PlayerId}:{receiptInfo.ProductId}:{purchaseId}: {tostring(
				recordErr
			)}`
		)
		return receiptDecision(false)
	end

	local profileConfirmed = playerIns:ConfirmReceiptSaved(purchaseId)
	if not profileConfirmed then
		warn(
			`[EcoSystem] ProfileStore save not confirmed for receipt {receiptInfo.PlayerId}:{receiptInfo.ProductId}:{purchaseId}; keeping receipt pending.`
		)
		return receiptDecision(false)
	end

	if not loggedDeliveryReceipts[purchaseId] then
		loggedDeliveryReceipts[purchaseId] = true
		getSystemMgr().systems.AnalyticsSystem:LogPurchaseDelivery(SENDER, player, {
			purchaseType = "product",
			storeId = receiptInfo.ProductId,
		})
	end
	return receiptDecision(true)
end

local function processReceipt(receiptInfo)
	if
		type(receiptInfo) ~= "table"
		or not isValidReceiptPlayerId(receiptInfo.PlayerId)
		or not isStoreIdConfigured(receiptInfo.ProductId)
		or (type(receiptInfo.PurchaseId) ~= "string" and type(receiptInfo.PurchaseId) ~= "number")
	then
		return receiptDecision(false)
	end

	local receiptKey = `{receiptInfo.PlayerId}:{receiptInfo.ProductId}:{receiptInfo.PurchaseId}`
	if processingReceipts[receiptKey] then
		return receiptDecision(false)
	end
	processingReceipts[receiptKey] = true

	local ok, result = xpcall(function()
		return processReceiptLocked(receiptInfo)
	end, debug.traceback)
	processingReceipts[receiptKey] = nil

	if not ok then
		warn(`[EcoSystem] Unexpected ProcessReceipt error for {receiptKey}: {tostring(result)}`)
		return receiptDecision(false)
	end
	return result
end

local function gamePassPurchaseFinished(player, purchasedPassID, purchaseSuccess)
	if purchaseSuccess and purchasedPassID and Util.IsPlayerActive(player) then
		local func = gamePassFunctions[purchasedPassID]
		if not func then
			warn(`[EcoSystem] Player {player.Name} bought game pass {purchasedPassID}, but there is no handler.`)
			return
		end
		func(player)
		getSystemMgr().systems.AnalyticsSystem:LogPurchaseDelivery(SENDER, player, {
			purchaseType = "gamePass",
			storeId = purchasedPassID,
		})
	end
end

local function getOwnedKey(category)
	if category == "coin" then
		return dataKey.ownedCoins
	end
	if category == "desk" then
		return dataKey.ownedDeskSetups
	end
	if category == "chair" then
		return dataKey.ownedChairs
	end

	return nil
end

local function getEquippedKey(category)
	if category == "coin" then
		return dataKey.equippedCoin
	end
	if category == "desk" then
		return dataKey.equippedDeskSetup
	end
	if category == "chair" then
		return dataKey.equippedChair
	end

	return nil
end

local function normalizeLoadoutData(playerIns)
	local ownedCoins = playerIns:GetOneData(dataKey.ownedCoins)
	local equippedCoin = playerIns:GetOneData(dataKey.equippedCoin)
	local ownedDeskSetups = playerIns:GetOneData(dataKey.ownedDeskSetups)
	local equippedDeskSetup = playerIns:GetOneData(dataKey.equippedDeskSetup)
	local ownedChairs = playerIns:GetOneData(dataKey.ownedChairs)
	local equippedChair = playerIns:GetOneData(dataKey.equippedChair)

	if typeof(ownedCoins) ~= "table" then
		ownedCoins = {
			[EcoPresets.LoadoutDefaults.equippedCoin] = true,
		}
		playerIns:SetOneData(dataKey.ownedCoins, ownedCoins)
	end
	if not EcoPresets.GetShopItem("coin", equippedCoin) or not ownedCoins[equippedCoin] then
		equippedCoin = EcoPresets.LoadoutDefaults.equippedCoin
		ownedCoins[equippedCoin] = true
		playerIns:SetOneData(dataKey.equippedCoin, equippedCoin)
		playerIns:SetOneData(dataKey.ownedCoins, ownedCoins)
	end

	if typeof(ownedDeskSetups) ~= "table" then
		ownedDeskSetups = {
			[EcoPresets.LoadoutDefaults.equippedDeskSetup] = true,
		}
		playerIns:SetOneData(dataKey.ownedDeskSetups, ownedDeskSetups)
	end
	if not EcoPresets.GetShopItem("desk", equippedDeskSetup) or not ownedDeskSetups[equippedDeskSetup] then
		equippedDeskSetup = EcoPresets.LoadoutDefaults.equippedDeskSetup
		ownedDeskSetups[equippedDeskSetup] = true
		playerIns:SetOneData(dataKey.equippedDeskSetup, equippedDeskSetup)
		playerIns:SetOneData(dataKey.ownedDeskSetups, ownedDeskSetups)
	end

	if typeof(ownedChairs) ~= "table" then
		ownedChairs = {
			[EcoPresets.LoadoutDefaults.equippedChair] = true,
		}
		playerIns:SetOneData(dataKey.ownedChairs, ownedChairs)
	end
	if not EcoPresets.GetShopItem("chair", equippedChair) or not ownedChairs[equippedChair] then
		equippedChair = EcoPresets.LoadoutDefaults.equippedChair
		ownedChairs[equippedChair] = true
		playerIns:SetOneData(dataKey.equippedChair, equippedChair)
		playerIns:SetOneData(dataKey.ownedChairs, ownedChairs)
	end

	return {
		ownedCoins = ownedCoins,
		equippedCoin = equippedCoin,
		ownedDeskSetups = ownedDeskSetups,
		equippedDeskSetup = equippedDeskSetup,
		ownedChairs = ownedChairs,
		equippedChair = equippedChair,
	}
end

local function normalizeTrackedGoal(playerIns, loadoutData): string
	local trackedGoal = playerIns:GetOneData(dataKey.trackedGoal)
	if typeof(trackedGoal) ~= "string" or trackedGoal == "" then
		if trackedGoal ~= "" then
			playerIns:SetOneData(dataKey.trackedGoal, "")
		end
		return ""
	end

	local category, item = EcoPresets.ParseTrackedGoal(trackedGoal)
	if not category or not item then
		playerIns:SetOneData(dataKey.trackedGoal, "")
		return ""
	end

	local ownedMap = if category == "coin"
		then loadoutData.ownedCoins
		elseif category == "desk" then loadoutData.ownedDeskSetups
		else loadoutData.ownedChairs
	if typeof(ownedMap) == "table" and ownedMap[item.id] == true then
		playerIns:SetOneData(dataKey.trackedGoal, "")
		return ""
	end

	local canonical = EcoPresets.FormatTrackedGoal(category, item.id)
	if canonical ~= trackedGoal then
		playerIns:SetOneData(dataKey.trackedGoal, canonical)
	end
	return canonical
end

local function refreshCashDisplays(player)
	SystemMgr.systems.PlayerSystem:UpdateLeaderStats(player)
	SystemMgr.systems.PlayerSystem:UpdatePlayerHeadGui(player)
end

local function refreshDecoration(player, category)
	if category == "desk" or category == "chair" then
		SystemMgr.systems.DecorationSystem:RefreshPlayerDecoration(SENDER, player)
	end
end

local function notifyLoadoutChanged(player, actionText, item)
	SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
		text = `{actionText} {item.displayName}`,
		lastTime = 2.4,
		textColor = Color3.fromRGB(255, 224, 158),
	})
end

local function applyLoadoutUnlocks(playerIns, unlocks)
	if typeof(unlocks) ~= "table" then
		return false
	end

	local unlocked = false
	local loadoutData = normalizeLoadoutData(playerIns)
	for category, itemIds in pairs(unlocks) do
		local resolvedCategory = EcoPresets.ResolveShopCategory(category)
		local ownedKey = getOwnedKey(resolvedCategory)
		if not ownedKey or typeof(itemIds) ~= "table" then
			continue
		end

		local ownedItems = playerIns:GetOneData(ownedKey)
		for _, itemId in ipairs(itemIds) do
			local item = EcoPresets.GetShopItem(resolvedCategory, itemId)
			if item and not ownedItems[item.id] then
				ownedItems[item.id] = true
				unlocked = true
			end
		end
		playerIns:SetOneData(ownedKey, ownedItems)
	end

	if unlocked then
		normalizeTrackedGoal(playerIns, loadoutData)
	end

	return unlocked
end

local function refreshPlayerAfterPremiumChange(player, extraArgs)
	refreshCashDisplays(player)
	SystemMgr.systems.TableSeatSystem:RefreshAudienceState(SENDER)
	SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player, extraArgs)
end

local function getPlayerGamePasses(player)
	local playerIns = PlayerServerClass.GetIns(player)
	if not playerIns then
		return nil
	end

	return playerIns:GetOneData(dataKey.gamePasses)
end

function EcoSystem:Init()
	getSystemMgr()
	if IsServer then
		MarketplaceService.ProcessReceipt = processReceipt
		MarketplaceService.PromptGamePassPurchaseFinished:Connect(gamePassPurchaseFinished)

		---- [[ Flip A Coin Products ]] ----
		local flipACoinProducts = EcoPresets.Products.flipACoin
		if type(flipACoinProducts) == "table" then
			for productKey, productInfo in pairs(flipACoinProducts) do
				if not isStoreIdConfigured(productInfo.productId) then
					continue
				end
				productFunctions[productInfo.productId] = function(receiptInfo, player)
					return self:GrantFlipACoinProduct(SENDER, player, {
						productKey = productKey,
						productInfo = productInfo,
					})
				end
			end
		end

		local potionProducts = EcoPresets.Products.potions
		if type(potionProducts) == "table" then
			for _, productInfo in pairs(potionProducts) do
				if not isStoreIdConfigured(productInfo.productId) then
					continue
				end
				productFunctions[productInfo.productId] = function(receiptInfo, player)
					return SystemMgr.systems.PotionSystem:AddPotion(SENDER, player, {
						potionName = productInfo.potionName,
						count = productInfo.count,
					})
				end
			end
		end

		---- [[ Game Passes ]] ----
		for gamePassName, gamePassConfig in EcoPresets.GamePasses do
			if not isStoreIdConfigured(gamePassConfig.gamePassId) then
				continue
			end
			gamePassFunctions[gamePassConfig.gamePassId] = function(player)
				local playerIns = PlayerServerClass.GetIns(player)
				if not playerIns then
					return
				end
				local passes = playerIns:GetOneData(dataKey.gamePasses)
				passes[gamePassName] = true
				self:BuyGamePass(SENDER, player, {
					gamePasses = passes,
					gamePassName = gamePassName,
					source = "purchase",
				})
			end
		end
	end
end

function EcoSystem:PlayerAdded(sender, player, args)
	if IsServer then
		if sender ~= SENDER or not Util.IsPlayerActive(player) then
			return
		end
		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end

		local gamePasses = playerIns:GetOneData(dataKey.gamePasses)
		for gamePassName, gamePassConfig in EcoPresets.GamePasses do
			if gamePasses[gamePassName] or not isStoreIdConfigured(gamePassConfig.gamePassId) then
				continue
			end
			local suc, result = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, gamePassConfig.gamePassId)
			end)
			if suc and result and Util.IsPlayerActive(player) then
				local passes = playerIns:GetOneData(dataKey.gamePasses)
				passes[gamePassName] = true
				task.delay(1, function()
					if not Util.IsPlayerActive(player) then
						return
					end
					self:BuyGamePass(SENDER, player, {
						gamePasses = passes,
						gamePassName = gamePassName,
						source = "ownershipSync",
					})
				end)
			end
		end

		if not Util.IsPlayerActive(player) then
			return
		end

		-- Route initial loadout sync through CoinFlipSystem so every SyncLoadoutState carries a monotonic stateVersion.
		SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
	else
		local uiLoaded = false
		local uiLoading = false
		local characterAdded
		local function initUi()
			if uiLoaded or uiLoading then
				return
			end
			uiLoading = true
			local pendingCalls = EcoUi.pendingCalls
			local ok, err = pcall(function()
				local loadedUi = require(script.ui)
				loadedUi.Init()
				local callIndex = 1
				while callIndex <= #pendingCalls do
					local call = pendingCalls[callIndex]
					loadedUi[call.functionName](table.unpack(call.args))
					callIndex += 1
				end
				EcoUi = loadedUi
			end)
			uiLoading = false
			if not ok then
				warn(`[EcoSystem] Client UI failed to load: {tostring(err)}`)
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

function EcoSystem:PlayerRemoving(sender, player)
	if not IsServer then
		return
	end
	if sender ~= SENDER then
		return
	end
	trackedGoalRateLimits[player.UserId] = nil
end

function EcoSystem:AddResource(
	sender,
	player,
	args: { resourceType: string, count: number, reason: string?, deferClientSync: boolean? }
)
	if not IsServer then
		return false, nil
	end
	if sender ~= SENDER or not Util.IsPlayerActive(player) then
		return false, nil
	end

	local resourceType = args.resourceType
	local count = args.count
	local playerIns = PlayerServerClass.GetIns(player)
	if not playerIns then
		return false, nil
	end

	local applied = playerIns:AddOneData(resourceType, count)
	if not applied then
		return false, nil
	end
	if resourceType == "wins" then
		SystemMgr.systems.PlayerSystem:UpdateLeaderStats(player)
		SystemMgr.systems.PlayerSystem:UpdatePlayerHeadGui(player)
	end

	local total = playerIns:GetOneData(resourceType)
	AnalyticsQueue.QueueResourceChange(player, count, total or 0, args.reason or "unknown", nil, resourceType)

	if args.deferClientSync ~= true then
		self.Client:ResourceUpdated(player, {
			resourceType = resourceType,
			total = total,
			count = count,
		})
	end

	return true, total
end

function EcoSystem:ResourceUpdated(sender, player, args)
	if IsServer then
		return
	end
	if type(args) ~= "table" or type(args.resourceType) ~= "string" then
		return
	end
	ClientData:ApplyPatch({
		[args.resourceType] = args.total,
	})
	if args.resourceType == "wins" then
		EcoUi.UpdateWins(args)
	end
end

function EcoSystem:GetLoadoutState(sender, player)
	if IsServer then
		if sender ~= SENDER then
			return nil
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return nil
		end

		local loadoutData = normalizeLoadoutData(playerIns)
		local trackedGoal = normalizeTrackedGoal(playerIns, loadoutData)
		local gamePasses = playerIns:GetOneData(dataKey.gamePasses)
		return {
			equippedCoin = loadoutData.equippedCoin,
			equippedDeskSetup = loadoutData.equippedDeskSetup,
			equippedChair = loadoutData.equippedChair,
			ownedCoins = table.clone(loadoutData.ownedCoins),
			ownedDeskSetups = table.clone(loadoutData.ownedDeskSetups),
			ownedChairs = table.clone(loadoutData.ownedChairs),
			trackedGoal = trackedGoal,
			collectionCounts = EcoPresets.GetCollectionCounts(
				loadoutData.ownedCoins,
				loadoutData.ownedDeskSetups,
				loadoutData.ownedChairs
			),
			shopItems = EcoPresets.GrowthShopItems,
			derivedStats = EcoPresets.BuildLoadoutBonuses(
				loadoutData.equippedCoin,
				loadoutData.equippedDeskSetup,
				loadoutData.equippedChair,
				gamePasses
			),
		}
	else
		return ClientData:GetOneData("loadoutState")
	end
end

function EcoSystem:GetLoadoutBonuses(sender, player)
	if IsServer then
		if sender ~= SENDER then
			return {
				coinMultiplier = 1,
				premiumCoinMultiplier = 1,
				luckBonus = 0,
			}
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return {
				coinMultiplier = 1,
				premiumCoinMultiplier = 1,
				luckBonus = 0,
			}
		end

		local loadoutData = normalizeLoadoutData(playerIns)
		local gamePasses = playerIns:GetOneData(dataKey.gamePasses)
		return EcoPresets.BuildLoadoutBonuses(
			loadoutData.equippedCoin,
			loadoutData.equippedDeskSetup,
			loadoutData.equippedChair,
			gamePasses
		)
	else
		local loadoutState = ClientData:GetOneData("loadoutState") or {}
		return loadoutState.derivedStats
	end
end

function EcoSystem:ReportGrowthPanelOpened(sender, player, args)
	if not IsServer then
		return
	end

	local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
	if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) or typeof(args) ~= "table" then
		return
	end
	player = requestingPlayer

	local panel = args.panel
	if panel ~= "Shop" and panel ~= "Boosts" and panel ~= "Inventory" then
		return
	end

	SystemMgr.systems.AnalyticsSystem:LogFirstGrowthPanelOpen(SENDER, player, {
		panel = panel,
		source = typeof(args.source) == "string" and args.source or "unknown",
		inputType = typeof(args.inputType) == "string" and args.inputType or "unknown",
	})
end

function EcoSystem:RequestShopPurchase(sender, player, args)
	if IsServer then
		local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
		if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) or typeof(args) ~= "table" then
			return
		end
		player = requestingPlayer

		local category = EcoPresets.ResolveShopCategory(args.category)
		local item = EcoPresets.GetShopItem(category, args.itemId)
		if not category or not item then
			return
		end
		if not EcoPresets.IsShopPurchasableItem(item) then
			SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
			return
		end

		local ownedKey = getOwnedKey(category)
		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end

		local loadoutData = normalizeLoadoutData(playerIns)
		local ownedItems = playerIns:GetOneData(ownedKey)
		if ownedItems[item.id] then
			refreshCashDisplays(player)
			SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
			return
		end

		local wins = playerIns:GetOneData(dataKey.wins)
		if wins < item.cost then
			SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
				text = "Not enough Cash",
				lastTime = 2,
				soundName = "notification",
			})
			SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
			return
		end

		self:AddResource(SENDER, player, {
			resourceType = dataKey.wins,
			count = -item.cost,
			reason = "shop",
			deferClientSync = true,
		})
		ownedItems[item.id] = true
		playerIns:SetOneData(ownedKey, ownedItems)
		normalizeTrackedGoal(playerIns, loadoutData)

		SystemMgr.systems.AnalyticsSystem:LogShopItemPurchased(SENDER, player, {
			category = category,
			itemId = item.id,
			rarity = item.rarity,
			cost = item.cost,
		})
		notifyLoadoutChanged(player, "Purchased", item)
		if category == "coin" then
			SystemMgr.systems.CoinFlipSystem:HandleGuideCoinPurchased(SENDER, player, {
				itemId = item.id,
			})
		end
		SystemMgr.systems.PlayerSystem:EvaluateAchievements(SENDER, player, {
			source = "purchase",
		})
		SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player, {
			purchasedItem = item.id,
			purchasedCategory = category,
		})
	else
		--
	end
end

function EcoSystem:RequestEquipItem(sender, player, args)
	if IsServer then
		local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
		if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) or typeof(args) ~= "table" then
			return
		end
		player = requestingPlayer

		local category = EcoPresets.ResolveShopCategory(args.category)
		local item = EcoPresets.GetShopItem(category, args.itemId)
		if not category or not item then
			return
		end

		local ownedKey = getOwnedKey(category)
		local equippedKey = getEquippedKey(category)
		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end

		normalizeLoadoutData(playerIns)
		local ownedItems = playerIns:GetOneData(ownedKey)
		if ownedItems[item.id] ~= true then
			return
		end

		playerIns:SetOneData(equippedKey, item.id)
		refreshCashDisplays(player)
		refreshDecoration(player, category)
		notifyLoadoutChanged(player, "Equipped", item)
		SystemMgr.systems.AnalyticsSystem:LogItemEquipped(SENDER, player, {
			category = category,
			itemId = item.id,
			source = "inventory",
		})
		if category == "coin" then
			SystemMgr.systems.CoinFlipSystem:HandleGuideCoinEquipped(SENDER, player, {
				itemId = item.id,
			})
		end
		SystemMgr.systems.TableSeatSystem:RefreshAudienceState(SENDER)
		SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player, {
			equippedItem = item.id,
			equippedCategory = category,
		})
	else
		--
	end
end

function EcoSystem:RequestSetTrackedGoal(sender, player, args)
	if IsServer then
		local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
		if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) then
			return
		end
		player = requestingPlayer
		if not RateLimit.TryConsume(trackedGoalRateLimits, player.UserId, TRACKED_GOAL_COOLDOWN_SECONDS) then
			return
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns or not playerIns:GetAllData() then
			return
		end

		local loadoutData = normalizeLoadoutData(playerIns)
		local currentTracked = normalizeTrackedGoal(playerIns, loadoutData)
		if typeof(args) ~= "table" or args.clear == true or args.itemId == nil or args.itemId == "" then
			if currentTracked == "" then
				return
			end
			playerIns:SetOneData(dataKey.trackedGoal, "")
			SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
			return
		end

		local category = EcoPresets.ResolveShopCategory(args.category)
		local item = EcoPresets.GetShopItem(category, args.itemId)
		if not category or not item then
			return
		end

		local ownedKey = getOwnedKey(category)
		local ownedItems = playerIns:GetOneData(ownedKey)
		if typeof(ownedItems) == "table" and ownedItems[item.id] == true then
			if currentTracked ~= "" then
				normalizeTrackedGoal(playerIns, loadoutData)
				SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
			end
			return
		end

		local nextTracked = EcoPresets.FormatTrackedGoal(category, item.id)
		if nextTracked == currentTracked then
			return
		end
		playerIns:SetOneData(dataKey.trackedGoal, nextTracked)
		SystemMgr.systems.CoinFlipSystem:SyncPlayerState(SENDER, player)
	else
		--
	end
end

function EcoSystem:SyncLoadoutState(sender, player, args)
	if IsServer then
		return
	end
	if typeof(args) ~= "table" then
		return
	end

	local stateVersion = args.stateVersion
	if typeof(stateVersion) == "number" then
		local latestRunVersion = getSystemMgr().systems.CoinFlipSystem:GetLatestClientStateVersion()
		if stateVersion <= latestLoadoutStateVersion or stateVersion < latestRunVersion then
			return
		end
		latestLoadoutStateVersion = stateVersion
	end

	local patch = {}
	local loadoutState = args.loadoutState
	if loadoutState then
		patch.loadoutState = loadoutState
		patch[dataKey.equippedCoin] = loadoutState.equippedCoin
		patch[dataKey.ownedCoins] = loadoutState.ownedCoins
		patch[dataKey.equippedDeskSetup] = loadoutState.equippedDeskSetup
		patch[dataKey.ownedDeskSetups] = loadoutState.ownedDeskSetups
		patch[dataKey.equippedChair] = loadoutState.equippedChair
		patch[dataKey.ownedChairs] = loadoutState.ownedChairs
		if typeof(loadoutState.trackedGoal) == "string" then
			patch[dataKey.trackedGoal] = loadoutState.trackedGoal
		end
	end
	if args and args.gamePasses then
		patch[dataKey.gamePasses] = args.gamePasses
	end
	if args and type(args.cash) == "number" then
		patch[dataKey.wins] = args.cash
	end
	if next(patch) ~= nil then
		ClientData:ApplyPatch(patch)
	end

	EcoUi.SyncLoadoutState(args)
end

function EcoSystem:OpenGuideShopItem(args)
	if IsServer then
		return nil
	end

	return EcoUi.OpenGuideShopItem(args)
end

function EcoSystem:OpenGuideInventoryItem(args)
	if IsServer then
		return nil
	end

	return EcoUi.OpenGuideInventoryItem(args)
end

function EcoSystem:GrantFlipACoinProduct(sender, player, args)
	if not IsServer then
		return false
	end
	if sender ~= SENDER or not Util.IsPlayerActive(player) then
		return false
	end
	if typeof(args) ~= "table" or typeof(args.productInfo) ~= "table" then
		return false
	end

	local playerIns = PlayerServerClass.GetIns(player)
	if not playerIns then
		return false
	end

	local productInfo = args.productInfo
	local productKey = args.productKey
	local grantType = productInfo.grantType
	if grantType == "cash" then
		self:AddResource(SENDER, player, {
			resourceType = dataKey.wins,
			count = productInfo.count,
			reason = "robuxProduct",
		})
		refreshPlayerAfterPremiumChange(player, {
			purchasedItem = productKey,
			equippedCategory = "boost",
		})
		return true
	end

	if grantType == "rebirthPoints" then
		playerIns:AddOneData(dataKey.fateShards, productInfo.count)
		refreshPlayerAfterPremiumChange(player, {
			purchasedItem = productKey,
			equippedCategory = "boost",
		})
		return true
	end

	if grantType == "potion" then
		local granted = self:GrantPotionProduct(SENDER, player, {
			productKey = productKey,
			productInfo = productInfo,
			source = "product",
		})
		if granted then
			refreshPlayerAfterPremiumChange(player, {
				purchasedItem = productKey,
				equippedCategory = "boost",
			})
		end
		return granted
	end

	if grantType == "loadoutBundle" then
		local unlocked = applyLoadoutUnlocks(playerIns, productInfo.unlocks)
		if unlocked then
			refreshDecoration(player, "desk")
			refreshDecoration(player, "chair")
			SystemMgr.systems.PlayerSystem:EvaluateAchievements(SENDER, player, {
				source = "entitlement",
			})
			SystemMgr.systems.AnalyticsSystem:LogShopItemPurchased(SENDER, player, {
				category = "boost",
				itemId = productKey,
				rarity = "Robux",
				cost = productInfo.price or 0,
			})
			refreshPlayerAfterPremiumChange(player, {
				purchasedItem = productKey,
				equippedCategory = "boost",
			})
		elseif (productInfo.fallbackCash or 0) > 0 then
			self:AddResource(SENDER, player, {
				resourceType = dataKey.wins,
				count = productInfo.fallbackCash,
				reason = "robuxDuplicateBundle",
			})
			refreshPlayerAfterPremiumChange(player, {
				purchasedItem = productKey,
				equippedCategory = "boost",
			})
		end
		return true
	end

	warn(`[EcoSystem] Unsupported FlipACoin product grant type: {tostring(grantType)}`)
	return false
end

function EcoSystem:GrantPotionProduct(sender, player, args)
	if not IsServer then
		return false
	end
	if sender ~= SENDER or not Util.IsPlayerActive(player) then
		return false
	end
	if typeof(args) ~= "table" or typeof(args.productInfo) ~= "table" then
		return false
	end

	local potionName = args.productInfo.potionName
	if typeof(potionName) ~= "string" then
		return false
	end

	local granted = SystemMgr.systems.PotionSystem:GrantAndUsePotion(SENDER, player, {
		potionName = potionName,
		count = 1,
		source = args.source or "product",
	})
	if granted then
		SystemMgr.systems.AnalyticsSystem:LogShopItemPurchased(SENDER, player, {
			category = "boost",
			itemId = args.productKey or potionName,
			rarity = "Robux",
			cost = args.productInfo.price or 0,
		})
	end

	return granted
end

function EcoSystem:GiveItem(
	sender,
	player,
	args: { itemType: string, count: number, name: string?, itemName: string?, reason: string? }
)
	if not IsServer then
		return
	end
	if sender ~= SENDER or not Util.IsPlayerActive(player) then
		return
	end

	local itemType = args.itemType
	local count = args.count
	local name = args.name or args.itemName

	if itemType == ItemType.wins then
		self:AddResource(SENDER, player, {
			resourceType = "wins",
			count = count,
			reason = args.reason or "unknown",
		})
	elseif itemType == ItemType.potion then
		SystemMgr.systems.PotionSystem:AddPotion(SENDER, player, {
			potionName = name,
			count = count,
		})
	else
		warn(`[EcoSystem] Unsupported gift type: {tostring(itemType)}`)
		return
	end

	self.Client:ItemGranted(player, args)
end

function EcoSystem:ItemGranted(sender, player, args)
	if IsServer then
		return
	end
	EcoUi.GiveItem(args)
end

function EcoSystem:RedeemCode(sender, player, args)
	if IsServer then
		local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
		if
			not requestingPlayer
			or not Util.IsPlayerActive(requestingPlayer)
			or type(args) ~= "table"
			or type(args.code) ~= "string"
		then
			return
		end
		player = requestingPlayer
		local code = string.upper(args.code)
		if not EcoPresets.redeemCodes or not EcoPresets.redeemCodes[code] then
			SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
				text = "Invalid code",
			})
			return
		end
		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end
		local redeemCode = playerIns:GetOneData(dataKey.redeemCode)
		if redeemCode[code] then
			SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
				text = "Code already redeemed",
			})
			return
		end

		local expireTime = EcoPresets.redeemCodes[code].expireTime
		if os.time() > expireTime then
			SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
				text = "Code expired",
			})
			return
		end

		redeemCode[code] = true
		local rewards = EcoPresets.redeemCodes[code].rewards
		for _, reward in rewards do
			self:GiveItem(SENDER, player, reward)
		end
	else
		--
	end
end

function EcoSystem:BuyGamePass(sender, player, args)
	if IsServer then
		if sender ~= SENDER or not Util.IsPlayerActive(player) then
			return
		end
		local gamePassName = args.gamePassName
		local gamePassConfig = EcoPresets.GamePasses[gamePassName]
		local effect = EcoPresets.GamePassEffects[gamePassName]
		local playerIns = PlayerServerClass.GetIns(player)
		if playerIns and effect and effect.unlocks then
			if applyLoadoutUnlocks(playerIns, effect.unlocks) then
				SystemMgr.systems.PlayerSystem:EvaluateAchievements(SENDER, player, {
					source = "entitlement",
					silent = args.source == "ownershipSync",
				})
			end
		end

		args.gamePasses = getPlayerGamePasses(player) or args.gamePasses
		self.Client:BuyGamePass(player, args)

		if gamePassName == "vip" then
			SystemMgr.systems.PlayerSystem:UpdatePlayerHeadGui(player)
		end
		refreshPlayerAfterPremiumChange(player, {
			gamePassPurchased = gamePassName,
			equippedCategory = "boost",
		})
		SystemMgr.systems.AnalyticsSystem:LogGamePassGranted(SENDER, player, {
			gamePassName = gamePassName,
			source = args.source or "unknown",
			effect = gamePassConfig.title,
			price = gamePassConfig.price,
		})
	else
		ClientData:ApplyPatch({
			[dataKey.gamePasses] = args.gamePasses,
		})
		EcoUi.BuyGamePass(args)
	end
end

function EcoSystem:BuyPotionByWins(sender, player, args)
	if IsServer then
		local requestingPlayer = Util.ResolveRequestingPlayer(sender, player)
		if not requestingPlayer or not Util.IsPlayerActive(requestingPlayer) or type(args) ~= "table" then
			return
		end
		player = requestingPlayer

		local potionName = args.potionName
		local count = args.count
		if type(potionName) ~= "string" or type(count) ~= "number" or count <= 0 or count ~= math.floor(count) then
			return
		end
		local potionConfig = EcoPresets.Products.potions and EcoPresets.Products.potions[potionName]
		if not potionConfig or type(potionConfig.winsPrice) ~= "number" then
			return
		end

		local playerIns = PlayerServerClass.GetIns(player)
		if not playerIns then
			return
		end
		local wins = playerIns:GetOneData(dataKey.wins)
		local price = potionConfig.winsPrice
		if wins < price * count then
			SystemMgr.systems.GuiSystem:SetNotification(SENDER, player, {
				text = "Not enough Cash",
			})
			return
		end
		self:AddResource(SENDER, player, {
			resourceType = "wins",
			count = -price * count,
			reason = "buyPotion",
		})

		SystemMgr.systems.PotionSystem:AddPotion(SENDER, player, {
			potionName = potionName,
			count = count,
		})
	else
		--
	end
end

return EcoSystem
