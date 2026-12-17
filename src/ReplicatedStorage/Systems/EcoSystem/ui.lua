local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local SystemMgr = require(Replicated.Systems.SystemMgr)
local ClientData = require(Replicated.Systems.ClientData)
local Keys = require(Replicated.configs.Keys)
local Textures = require(Replicated.configs.Textures)
local EcoPresets = require(script.Parent.Presets)
local PlayerPresets = require(Replicated.Systems.PlayerSystem.Presets)
local Util = require(Replicated.modules.Util)

local dataKey = Keys.DataKey
local NARROW_COLLECTION_WIDTH = 880
local PENDING_TIMEOUT_SECONDS = 1.2

local COLOR_GOLD = Color3.fromRGB(246, 186, 56)
local COLOR_EMERALD = Color3.fromRGB(42, 168, 84)
local COLOR_CYAN = Color3.fromRGB(48, 134, 198)
local COLOR_BG_INSET = Color3.fromRGB(242, 231, 208)
local COLOR_BORDER_BRASS = Color3.fromRGB(194, 146, 72)
local COLOR_BORDER_GOLD = Color3.fromRGB(246, 186, 56)
local COLOR_BORDER_SOFT = Color3.fromRGB(218, 194, 154)
local COLOR_DISABLED = Color3.fromRGB(214, 198, 170)
local COLOR_EQUIPPED = Color3.fromRGB(42, 168, 84)
local COLOR_TEXT_INK = Color3.fromRGB(54, 34, 20)
local COLOR_TEXT_CREAM = Color3.fromRGB(255, 252, 244)
local COLOR_TEXT_MUTED = Color3.fromRGB(118, 86, 58)

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local UIRuntime = PlayerGui:WaitForChild("UIRuntime")
local UIRoot = PlayerGui:WaitForChild("UIRoot")
local TopNav = UIRoot:WaitForChild("Persistent"):WaitForChild("TopNav")
local WindowsFolder = UIRoot:WaitForChild("Windows")
local uiController = require(UIRuntime:WaitForChild("uiController"))

local CollectionWindow = WindowsFolder:WaitForChild("Collection")
local CollectionHeader = CollectionWindow:WaitForChild("Header")
local CollectionProgressValue = CollectionHeader:WaitForChild("ProgressPill"):WaitForChild("Value")
local CollectionBalanceValue = CollectionHeader:WaitForChild("BalancePill"):WaitForChild("Value")
local CollectionCloseButton = CollectionHeader:WaitForChild("CloseButton")
local CollectionBody = CollectionWindow:WaitForChild("Body")
local CollectionToolbar = CollectionBody:WaitForChild("Toolbar")
local CategoryTabs = CollectionToolbar:WaitForChild("CategoryTabs")
local FilterTabs = CollectionToolbar:WaitForChild("FilterTabs")
local CollectionContent = CollectionBody:WaitForChild("Content")
local CollectionItemsPanel = CollectionContent:WaitForChild("ItemsPanel")
local CollectionItems = CollectionItemsPanel:WaitForChild("Items")
local CollectionEmptyLabel = CollectionItemsPanel:WaitForChild("EmptyLabel")
local CollectionDetailPane = CollectionContent:WaitForChild("DetailPane")
local CollectionDetailOverlay = CollectionWindow:WaitForChild("DetailOverlay")
local CollectionItemTemplate = CollectionItems:WaitForChild("Template")

local BoostsWindow = WindowsFolder:WaitForChild("Boosts")
local BoostsCloseButton = BoostsWindow:WaitForChild("Header"):WaitForChild("CloseButton")
local BoostsBody = BoostsWindow:WaitForChild("Body")
local BoostsItems = BoostsBody:WaitForChild("ItemsPanel"):WaitForChild("Items")
local BoostsPreview = BoostsBody:WaitForChild("Preview")
local BoostsItemTemplate = BoostsItems:WaitForChild("Template")

local EcoUi = {}
local initialized = false
local currentLoadoutState = {}
local currentGamePasses = {}
local selectedCategory = "coin"
local selectedFilter = "all"
local selectedItemIds = {
	coin = EcoPresets.LoadoutDefaults.equippedCoin,
	desk = EcoPresets.LoadoutDefaults.equippedDeskSetup,
	chair = EcoPresets.LoadoutDefaults.equippedChair,
}
-- Keeps a just-purchased item displayed in detail under the "unowned" filter so it never silently swaps to another unowned item.
local pinnedPurchasedTarget: { category: string, itemId: string }? = nil
local displayedCollectionTarget: { category: string, itemId: string }? = nil
local selectedBoostItemKey = nil
local displayedBoostItem = nil
local generatedCollectionCards = {}
local renderedCollectionListSignature = ""
local generatedBoostCards = {}
local pendingAction: { key: string, category: string, itemId: string, action: string }? = nil
local purchaseTransitionGuardUntil = {}
local PURCHASE_EQUIP_GUARD_SECONDS = 0.35
local narrowOverlayOpen = false
local narrowOverlayReturnScrollY = 0
local narrowOverlayReturnKey = nil
local isNarrowCollectionMode = false
local collectionNavButton = nil
local boostsNavButton = nil
local viewportConn = nil

local function getLiveCash(): number
	local rawCash = ClientData:GetOneData(dataKey.wins) or 0
	local mask = ClientData:GetOneData("flipCashMask") or 0
	return math.max(0, rawCash - mask)
end

local function getCardKey(category: string, itemId: string): string
	return `{category}:{itemId}`
end

local function getLastInputTypeName(): string
	local inputType = UserInputService:GetLastInputType()
	return if inputType then inputType.Name else "unknown"
end

local function reportPurchaseFunnel(stage, purchaseType, storeId, purchased)
	SystemMgr.systems.AnalyticsSystem.Server:ReportPurchaseFunnel({
		stage = stage,
		purchaseType = purchaseType,
		storeId = storeId,
		purchased = purchased,
	})
end

local function playSfx(soundName)
	if typeof(soundName) ~= "string" or soundName == "" then
		return
	end
	SystemMgr.systems.MusicSystem:PlayLocalSfx({
		musicName = soundName,
	})
end

local function getOwnedItems(category: string)
	if category == "coin" then
		return currentLoadoutState.ownedCoins or {}
	end
	if category == "desk" then
		return currentLoadoutState.ownedDeskSetups or {}
	end
	if category == "chair" then
		return currentLoadoutState.ownedChairs or {}
	end
	return {}
end

local function getTrackedGoal(): string
	local tracked = ClientData:GetOneData(dataKey.trackedGoal)
	return if typeof(tracked) == "string" then tracked else ""
end

local function getAchievementProgressForItem(item): (number, number)
	local achievement = item and PlayerPresets.GetAchievementById(item.achievementId)
	if not achievement then
		return 0, 1
	end
	local ownedCoins = getOwnedItems("coin")
	local ownedCoinCount = EcoPresets.CountOwnedInCategory("coin", ownedCoins)
	local rebirthTree = ClientData:GetOneData(dataKey.rebirthTree) or {}
	local runData = ClientData:GetOneData(dataKey.runData) or {}
	local records = PlayerPresets.NormalizeRecords(ClientData:GetOneData(dataKey.records))
	return PlayerPresets.GetAchievementProgress(achievement, {
		bestStreak = ClientData:GetOneData(dataKey.bestStreak) or 0,
		currentStreak = runData.currentStreak or 0,
		coinSpreadLevel = rebirthTree.polishedStart or 0,
		ownedCoinCount = ownedCoinCount,
		edgeStands = records.edgeStands or 0,
		perfectFives = records.perfectFives or 0,
	})
end

local function buildSourceCaption(item, isOwned: boolean): string
	local source = EcoPresets.GetItemSource(item)
	if source == "starter" then
		return "Source: Starter Item"
	end
	if source == "achievement" then
		if isOwned then
			return "Source: Achievement (Unlocked)"
		end
		local cur, target = getAchievementProgressForItem(item)
		return `Achievement: {item.unlockHint or "Complete milestone"} ({cur}/{target})`
	end
	local costText = `$ {Util.FormatNumber(item.cost or 0, true)}`
	if typeof(item.bundleHint) == "string" and item.bundleHint ~= "" then
		return `Source: Shop ({costText}) · Also in {item.bundleHint}`
	end
	return `Source: Shop ({costText})`
end

local function getEquippedItemId(category: string): string
	if category == "coin" then
		return currentLoadoutState.equippedCoin or EcoPresets.LoadoutDefaults.equippedCoin
	end
	if category == "desk" then
		return currentLoadoutState.equippedDeskSetup or EcoPresets.LoadoutDefaults.equippedDeskSetup
	end
	if category == "chair" then
		return currentLoadoutState.equippedChair or EcoPresets.LoadoutDefaults.equippedChair
	end
	return ""
end

local function formatMultiplier(multiplier: number?): string
	return `x{math.round((multiplier or 1) * 100) / 100}`
end

local function formatLuck(luckBonus: number?): string
	return `+{math.round((luckBonus or 0) * 1000) / 10}% Luck`
end

local function describeShortStats(stats): string
	return `{formatMultiplier(stats and stats.coinMultiplier)} | {formatLuck(stats and stats.luckBonus)}`
end

local CREAM_RARITY_COLORS = {
	Common = Color3.fromRGB(118, 92, 68),
	Uncommon = Color3.fromRGB(34, 146, 72),
	Rare = Color3.fromRGB(36, 114, 188),
	Epic = Color3.fromRGB(132, 62, 188),
	Legendary = Color3.fromRGB(196, 126, 16),
	Mythic = Color3.fromRGB(196, 48, 68),
}

local function getRarityColor(rarity: string?): Color3
	return (rarity and (CREAM_RARITY_COLORS[rarity] or Textures.RarityColor[rarity])) or COLOR_BORDER_BRASS
end

local function setButtonStyle(button: TextButton, text: string, enabled: boolean, bgColor: Color3, textColor: Color3)
	button.Text = text
	button.Active = enabled
	button.AutoButtonColor = false
	button.BackgroundColor3 = bgColor
	button.TextColor3 = textColor
end

local function clearGeneratedCards(container: Instance)
	for _, child in ipairs(container:GetChildren()) do
		if child:GetAttribute("GeneratedItemCard") == true then
			child:Destroy()
		end
	end
end

local function isNarrowViewport(): boolean
	local camera = Workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	return viewport.X <= NARROW_COLLECTION_WIDTH
end

local function getFilteredItems(category: string, filterKey: string)
	local allItems = EcoPresets.GrowthShopItems[category] or {}
	local owned = getOwnedItems(category)
	local result = {}
	for _, item in ipairs(allItems) do
		local isOwned = owned[item.id] == true
		if filterKey == "all" or (filterKey == "owned" and isOwned) or (filterKey == "unowned" and not isOwned) then
			table.insert(result, item)
		end
	end
	return result
end

local function getSelectedCollectionItem(filteredItems)
	if pinnedPurchasedTarget and pinnedPurchasedTarget.category == selectedCategory then
		local pinnedItem = EcoPresets.GetShopItem(selectedCategory, pinnedPurchasedTarget.itemId)
		if pinnedItem then
			selectedItemIds[selectedCategory] = pinnedItem.id
			return pinnedItem
		end
		pinnedPurchasedTarget = nil
	end

	local preferredId = selectedItemIds[selectedCategory]
	for _, item in ipairs(filteredItems) do
		if item.id == preferredId then
			return item
		end
	end
	local first = filteredItems[1]
	if first then
		selectedItemIds[selectedCategory] = first.id
	end
	return first
end

local function buildComparisonText(category: string, selectedItem): (string, Color3)
	if not selectedItem then
		return "Select an item to compare.", COLOR_TEXT_MUTED
	end
	local equippedId = getEquippedItemId(category)
	if selectedItem.id == equippedId then
		local stats = selectedItem.stats or {}
		local baseLine =
			`Currently equipped: {formatMultiplier(stats.coinMultiplier)} Cash | {formatLuck(stats.luckBonus)}`
		if (stats.tailsRerollChance or 0) > 0 then
			baseLine ..= `\nTrait: +{math.round((stats.tailsRerollChance or 0) * 1000) / 10}% Tails reroll`
		end
		return baseLine, COLOR_EMERALD
	end

	local equippedItem = EcoPresets.GetShopItem(category, equippedId)
	local eqStats = (equippedItem and equippedItem.stats) or { coinMultiplier = 1, luckBonus = 0 }
	local selStats = selectedItem.stats or { coinMultiplier = 1, luckBonus = 0 }
	local eqMult = eqStats.coinMultiplier or 1
	local selMult = selStats.coinMultiplier or 1
	local multDiff = math.round((selMult - eqMult) * 100) / 100
	local eqLuck = math.round((eqStats.luckBonus or 0) * 1000) / 10
	local selLuck = math.round((selStats.luckBonus or 0) * 1000) / 10
	local luckDiff = math.round((selLuck - eqLuck) * 10) / 10

	local multSign = if multDiff >= 0 then "+" else ""
	local luckSign = if luckDiff >= 0 then "+" else ""
	local lines =
		`Cash: {formatMultiplier(eqMult)} -> {formatMultiplier(selMult)} ({multSign}{multDiff})\nLuck: +{eqLuck}% -> +{selLuck}% ({luckSign}{luckDiff}%)`
	if (selStats.tailsRerollChance or 0) > 0 then
		lines ..= `\nLucky Trait: {math.round(selStats.tailsRerollChance * 1000) / 10}% Tails reroll`
	end
	local color = if multDiff > 0 or luckDiff > 0
		then COLOR_EMERALD
		elseif multDiff < 0 or luckDiff < 0 then Color3.fromRGB(178, 52, 38)
		else COLOR_TEXT_INK
	return lines, color
end

local function buildLoadoutSummaryStrings(): (string, string)
	local eqCoin = getEquippedItemId("coin")
	local eqDesk = getEquippedItemId("desk")
	local eqChair = getEquippedItemId("chair")
	local coinName = EcoPresets.GetShopItemDisplayName("coin", eqCoin)
	local deskName = EcoPresets.GetShopItemDisplayName("desk", eqDesk)
	local chairName = EcoPresets.GetShopItemDisplayName("chair", eqChair)
	local bonuses = EcoPresets.BuildLoadoutBonuses(eqCoin, eqDesk, eqChair, currentGamePasses)
	return `Coin: {coinName} | Desk: {deskName} | Chair: {chairName}`,
		`Total: {formatMultiplier(bonuses.coinMultiplier)} Cash | {formatLuck(bonuses.luckBonus)}`
end

local updateCollectionPanel

local function startPendingAction(category: string, itemId: string, action: string)
	local request = {
		key = getCardKey(category, itemId),
		category = category,
		itemId = itemId,
		action = action,
	}
	pendingAction = request
	updateCollectionPanel()
	task.delay(PENDING_TIMEOUT_SECONDS, function()
		if pendingAction == request then
			pendingAction = nil
			updateCollectionPanel()
		end
	end)
end

local function executeCollectionPrimaryAction()
	if pendingAction ~= nil then
		return
	end
	local target = displayedCollectionTarget
	if not target then
		return
	end
	local expectedCategory = target.category
	local expectedItemId = target.itemId
	if selectedCategory ~= expectedCategory or selectedItemIds[expectedCategory] ~= expectedItemId then
		updateCollectionPanel()
		return
	end
	local item = EcoPresets.GetShopItem(expectedCategory, expectedItemId)
	if not item then
		return
	end

	local owned = getOwnedItems(expectedCategory)
	local equippedId = getEquippedItemId(expectedCategory)
	local key = getCardKey(expectedCategory, expectedItemId)

	if owned[expectedItemId] == true then
		if equippedId == expectedItemId then
			return
		end
		-- Prevent habitual double-clicks on Buy from immediately auto-equipping once Buy turns into Equip.
		local guardUntil = purchaseTransitionGuardUntil[key]
		if guardUntil and os.clock() < guardUntil then
			return
		end
		startPendingAction(expectedCategory, expectedItemId, "equip")
		SystemMgr.systems.EcoSystem.Server:RequestEquipItem({
			category = expectedCategory,
			itemId = expectedItemId,
		})
		return
	end

	if not EcoPresets.IsShopPurchasableItem(item) then
		updateCollectionPanel()
		return
	end

	if getLiveCash() < item.cost then
		updateCollectionPanel()
		return
	end

	startPendingAction(expectedCategory, expectedItemId, "buy")
	SystemMgr.systems.EcoSystem.Server:RequestShopPurchase({
		category = expectedCategory,
		itemId = expectedItemId,
	})
end

local function executeTrackToggle()
	if pendingAction ~= nil then
		return
	end
	local target = displayedCollectionTarget
	if not target then
		return
	end
	local expectedCategory = target.category
	local expectedItemId = target.itemId
	local item = EcoPresets.GetShopItem(expectedCategory, expectedItemId)
	if not item then
		return
	end
	local owned = getOwnedItems(expectedCategory)
	if owned[expectedItemId] == true then
		updateCollectionPanel()
		return
	end

	local formatted = EcoPresets.FormatTrackedGoal(expectedCategory, expectedItemId)
	local isTracked = getTrackedGoal() == formatted
	startPendingAction(expectedCategory, expectedItemId, "track")
	if isTracked then
		SystemMgr.systems.EcoSystem.Server:RequestSetTrackedGoal({
			clear = true,
		})
	else
		SystemMgr.systems.EcoSystem.Server:RequestSetTrackedGoal({
			category = expectedCategory,
			itemId = expectedItemId,
		})
	end
end

local function populateDetailContainer(container: Frame, item, ownedItems, equippedId: string)
	local equippedSummaryText, totalBonusText = buildLoadoutSummaryStrings()
	container.LoadoutBox.EquippedSummary.Text = equippedSummaryText
	container.LoadoutBox.TotalBonus.Text = totalBonusText
	local trackButton = container:FindFirstChild("TrackButton")

	if not item then
		container.Icon.Image = ""
		container.ItemTitle.Text = "No Item Selected"
		container.ItemMeta.Text = "Try switching filter or category"
		container.CompareBox.Caption.Text = "Compared to Equipped"
		container.CompareBox.DeltaText.Text = "No items match this filter."
		container.CompareBox.DeltaText.TextColor3 = COLOR_TEXT_MUTED
		container.ActionButton.AnchorPoint = Vector2.new(0.5, 1)
		container.ActionButton.Position = UDim2.fromScale(0.5, 1)
		container.ActionButton.Size = UDim2.fromScale(1, 0.135)
		if trackButton and trackButton:IsA("TextButton") then
			trackButton.Visible = false
		end
		setButtonStyle(container.ActionButton, "Unavailable", false, COLOR_DISABLED, COLOR_TEXT_MUTED)
		return
	end

	local key = getCardKey(selectedCategory, item.id)
	local isOwned = ownedItems[item.id] == true
	local isEquipped = equippedId == item.id
	local source = EcoPresets.GetItemSource(item)
	local sourceLabel = if source == "achievement"
		then "Achievement"
		elseif source == "starter" then "Starter"
		elseif typeof(item.bundleHint) == "string" and item.bundleHint ~= "" then `Shop / {item.bundleHint}`
		else "Shop"

	container.Icon.Image = Textures.GetFlipACoinItemIcon(selectedCategory, item.id)
	container.ItemTitle.Text = item.displayName
	container.ItemMeta.Text = `{item.rarity}  |  {sourceLabel}`
	container.ItemMeta.TextColor3 = getRarityColor(item.rarity)
	container.CompareBox.Caption.Text = buildSourceCaption(item, isOwned)

	local deltaText, deltaColor = buildComparisonText(selectedCategory, item)
	container.CompareBox.DeltaText.Text = deltaText
	container.CompareBox.DeltaText.TextColor3 = deltaColor

	if trackButton and trackButton:IsA("TextButton") then
		if isOwned then
			trackButton.Visible = false
			container.ActionButton.AnchorPoint = Vector2.new(0.5, 1)
			container.ActionButton.Position = UDim2.fromScale(0.5, 1)
			container.ActionButton.Size = UDim2.fromScale(1, 0.135)
		else
			trackButton.Visible = true
			container.ActionButton.AnchorPoint = Vector2.new(0, 1)
			container.ActionButton.Position = UDim2.fromScale(0, 1)
			container.ActionButton.Size = UDim2.fromScale(0.62, 0.135)
			local isTracked = getTrackedGoal() == EcoPresets.FormatTrackedGoal(selectedCategory, item.id)
			if pendingAction ~= nil and pendingAction.key == key and pendingAction.action == "track" then
				setButtonStyle(trackButton, "...", false, COLOR_DISABLED, COLOR_TEXT_MUTED)
			elseif isTracked then
				setButtonStyle(trackButton, "Tracked ✓", true, COLOR_CYAN, COLOR_TEXT_CREAM)
			else
				setButtonStyle(trackButton, "Track", true, COLOR_BG_INSET, COLOR_TEXT_INK)
			end
		end
	end

	if pendingAction ~= nil and pendingAction.key == key and pendingAction.action ~= "track" then
		setButtonStyle(container.ActionButton, "Working...", false, COLOR_DISABLED, COLOR_TEXT_MUTED)
	elseif isEquipped then
		setButtonStyle(container.ActionButton, "Equipped", false, COLOR_EQUIPPED, COLOR_TEXT_CREAM)
	elseif isOwned then
		setButtonStyle(container.ActionButton, "Equip", true, COLOR_CYAN, COLOR_TEXT_CREAM)
	elseif not EcoPresets.IsShopPurchasableItem(item) then
		local cur, target = getAchievementProgressForItem(item)
		setButtonStyle(container.ActionButton, `Locked ({cur}/{target})`, false, COLOR_DISABLED, COLOR_TEXT_MUTED)
	elseif getLiveCash() >= item.cost then
		setButtonStyle(
			container.ActionButton,
			`Buy  $ {Util.FormatNumber(item.cost, true)}`,
			true,
			COLOR_GOLD,
			COLOR_TEXT_INK
		)
	else
		setButtonStyle(
			container.ActionButton,
			`Need $ {Util.FormatNumber(item.cost, true)}`,
			false,
			COLOR_DISABLED,
			COLOR_TEXT_MUTED
		)
	end
end

local function applyCollectionResponsiveMode()
	isNarrowCollectionMode = isNarrowViewport()
	if isNarrowCollectionMode then
		CollectionDetailPane.Visible = false
		CollectionItemsPanel.Size = UDim2.fromScale(1, 1)
		CollectionDetailOverlay.Visible = narrowOverlayOpen
	else
		narrowOverlayOpen = false
		CollectionDetailOverlay.Visible = false
		CollectionDetailPane.Visible = true
		CollectionItemsPanel.Size = UDim2.fromScale(0.57, 1)
	end
end

local function refreshWindowGamepadFocus(windowFrame: GuiObject, preferredTarget: GuiObject?)
	if not windowFrame.Visible or not uiController.IsUsingGamepad() then
		return
	end
	task.defer(function()
		if not windowFrame.Visible or not uiController.IsUsingGamepad() then
			return
		end
		uiController.ConfigureGrowthFrameGamepad(windowFrame)
		if preferredTarget and preferredTarget:IsDescendantOf(windowFrame) and preferredTarget.Visible then
			GuiService.SelectedObject = preferredTarget
		end
	end)
end

local function closeNarrowDetailOverlay(): boolean
	if not narrowOverlayOpen then
		return false
	end
	narrowOverlayOpen = false
	pinnedPurchasedTarget = nil
	CollectionDetailOverlay.Visible = false
	CollectionItems.CanvasPosition = Vector2.new(0, narrowOverlayReturnScrollY)
	local returnCard = narrowOverlayReturnKey and generatedCollectionCards[narrowOverlayReturnKey]
	refreshWindowGamepadFocus(CollectionWindow, returnCard)
	return true
end

local function styleTabButton(btn: TextButton, isActive: boolean, activeBg: Color3)
	btn.BackgroundColor3 = if isActive then activeBg else COLOR_BG_INSET
	btn.TextColor3 = if isActive
		then (if activeBg == COLOR_GOLD then COLOR_TEXT_INK else COLOR_TEXT_CREAM)
		else COLOR_TEXT_INK
end

local function buildCollectionListSignature(category: string, filterKey: string, items): string
	local parts = { category, filterKey }
	for _, item in ipairs(items) do
		table.insert(parts, item.id)
	end
	return table.concat(parts, "|")
end

local function refreshCollectionCardStates(items, selectedItem, ownedItems, equippedId: string)
	local liveCash = getLiveCash()
	local trackedGoal = getTrackedGoal()
	for _, item in ipairs(items) do
		local key = getCardKey(selectedCategory, item.id)
		local card = generatedCollectionCards[key]
		if not card then
			continue
		end
		local isOwned = ownedItems[item.id] == true
		local isEquipped = equippedId == item.id
		local isSelected = selectedItem ~= nil and selectedItem.id == item.id
		local isTracked = not isOwned and trackedGoal == EcoPresets.FormatTrackedGoal(selectedCategory, item.id)
		local source = EcoPresets.GetItemSource(item)

		local stroke = card:FindFirstChild("SelectionStroke")
		if stroke and stroke:IsA("UIStroke") then
			stroke.Color = if isSelected then COLOR_BORDER_GOLD elseif isTracked then COLOR_CYAN else COLOR_BORDER_SOFT
			stroke.Transparency = if isSelected or isTracked then 0 else 0.25
		end

		if isEquipped then
			card.StatusBadge.Text = "EQUIPPED"
			card.StatusBadge.TextColor3 = COLOR_EMERALD
			card.PriceLabel.Text = "Equipped"
			card.PriceLabel.BackgroundColor3 = Color3.fromRGB(38, 146, 68)
			card.PriceLabel.TextColor3 = COLOR_TEXT_CREAM
		elseif isOwned then
			card.StatusBadge.Text = "OWNED"
			card.StatusBadge.TextColor3 = COLOR_CYAN
			card.PriceLabel.Text = "Equip"
			card.PriceLabel.BackgroundColor3 = Color3.fromRGB(48, 126, 184)
			card.PriceLabel.TextColor3 = COLOR_TEXT_CREAM
		elseif source == "achievement" then
			local cur, target = getAchievementProgressForItem(item)
			card.StatusBadge.Text = if isTracked then "TRACKED" else "ACHIEVE"
			card.StatusBadge.TextColor3 = if isTracked then COLOR_CYAN else Color3.fromRGB(186, 108, 22)
			card.PriceLabel.Text = `{cur}/{target}`
			card.PriceLabel.BackgroundColor3 = Color3.fromRGB(132, 74, 28)
			card.PriceLabel.TextColor3 = Color3.fromRGB(255, 228, 154)
		else
			card.StatusBadge.Text = if isTracked then "TRACKED" else item.rarity
			card.StatusBadge.TextColor3 = if isTracked then COLOR_CYAN else getRarityColor(item.rarity)
			local priceText = `$ {Util.FormatNumber(item.cost or 0, true)}`
			card.PriceLabel.Text = priceText
			card.PriceLabel.BackgroundColor3 = if liveCash >= item.cost
				then Color3.fromRGB(98, 56, 24)
				else Color3.fromRGB(134, 112, 90)
			card.PriceLabel.TextColor3 = if liveCash >= item.cost
				then Color3.fromRGB(255, 224, 102)
				else Color3.fromRGB(240, 228, 210)
		end
	end
end

local function selectCollectionItem(item, openNarrow: boolean, preferredFocus: GuiObject?)
	pinnedPurchasedTarget = nil
	selectedItemIds[selectedCategory] = item.id
	displayedCollectionTarget = { category = selectedCategory, itemId = item.id }
	local key = getCardKey(selectedCategory, item.id)
	if openNarrow and isNarrowCollectionMode then
		narrowOverlayReturnScrollY = CollectionItems.CanvasPosition.Y
		narrowOverlayReturnKey = key
		narrowOverlayOpen = true
		CollectionDetailOverlay.Visible = true
	end

	local ownedItems = getOwnedItems(selectedCategory)
	local equippedId = getEquippedItemId(selectedCategory)
	local items = getFilteredItems(selectedCategory, selectedFilter)
	refreshCollectionCardStates(items, item, ownedItems, equippedId)
	populateDetailContainer(CollectionDetailPane, item, ownedItems, equippedId)
	populateDetailContainer(CollectionDetailOverlay, item, ownedItems, equippedId)
	if preferredFocus then
		refreshWindowGamepadFocus(CollectionWindow, preferredFocus)
	end
end

local function rebuildCollectionCards(items)
	clearGeneratedCards(CollectionItems)
	generatedCollectionCards = {}

	for index, item in ipairs(items) do
		local card = CollectionItemTemplate:Clone()
		card.Name = `Item_{item.id}`
		card:SetAttribute("GeneratedItemCard", true)
		card.LayoutOrder = index
		card.Visible = true
		card.Parent = CollectionItems

		local key = getCardKey(selectedCategory, item.id)
		generatedCollectionCards[key] = card

		card.Icon.Image = Textures.GetFlipACoinItemIcon(selectedCategory, item.id)
		card.ItemName.Text = item.displayName
		card.StatLine.Text = describeShortStats(item.stats)
		card.RarityBar.BackgroundColor3 = getRarityColor(item.rarity)

		local capturedItem = item
		uiController.BindButton(card, function()
			local focusBtn = if isNarrowCollectionMode
				then CollectionDetailOverlay.ActionButton
				else CollectionDetailPane.ActionButton
			selectCollectionItem(capturedItem, true, focusBtn)
		end)

		card.SelectionGained:Connect(function()
			if selectedItemIds[selectedCategory] ~= capturedItem.id then
				selectCollectionItem(capturedItem, false, nil)
			end
		end)
	end
end

updateCollectionPanel = function(preferredGamepadFocus: GuiObject?)
	applyCollectionResponsiveMode()
	CollectionWindow:SetAttribute("GrowthCategory", selectedCategory)
	CollectionBalanceValue.Text = `$ {Util.FormatNumber(getLiveCash(), true)}`
	local ownedInCategory, totalInCategory =
		EcoPresets.CountOwnedInCategory(selectedCategory, getOwnedItems(selectedCategory))
	local categoryPlural = if selectedCategory == "coin"
		then "Coins"
		elseif selectedCategory == "desk" then "Desks"
		else "Chairs"
	CollectionProgressValue.Text = `{ownedInCategory} / {totalInCategory} {categoryPlural}`

	styleTabButton(CategoryTabs.CoinTab, selectedCategory == "coin", COLOR_GOLD)
	styleTabButton(CategoryTabs.DeskTab, selectedCategory == "desk", COLOR_GOLD)
	styleTabButton(CategoryTabs.ChairTab, selectedCategory == "chair", COLOR_GOLD)

	styleTabButton(FilterTabs.AllFilter, selectedFilter == "all", COLOR_BORDER_BRASS)
	styleTabButton(FilterTabs.OwnedFilter, selectedFilter == "owned", COLOR_EMERALD)
	styleTabButton(FilterTabs.UnownedFilter, selectedFilter == "unowned", COLOR_CYAN)

	local ownedItems = getOwnedItems(selectedCategory)
	local equippedId = getEquippedItemId(selectedCategory)
	local items = getFilteredItems(selectedCategory, selectedFilter)
	local selectedItem = getSelectedCollectionItem(items)
	displayedCollectionTarget = if selectedItem then { category = selectedCategory, itemId = selectedItem.id } else nil

	local prevSelection = GuiService.SelectedObject
	local keepPrevTabFocus = prevSelection
		and (prevSelection:IsDescendantOf(CollectionToolbar) or prevSelection == CollectionDetailPane.ActionButton)
		and prevSelection

	local signature = buildCollectionListSignature(selectedCategory, selectedFilter, items)
	local didRebuild = signature ~= renderedCollectionListSignature
	if didRebuild then
		renderedCollectionListSignature = signature
		rebuildCollectionCards(items)
	end
	CollectionEmptyLabel.Visible = #items == 0
	refreshCollectionCardStates(items, selectedItem, ownedItems, equippedId)

	populateDetailContainer(CollectionDetailPane, selectedItem, ownedItems, equippedId)
	populateDetailContainer(CollectionDetailOverlay, selectedItem, ownedItems, equippedId)

	if didRebuild or preferredGamepadFocus then
		local focusTarget = preferredGamepadFocus
		if not focusTarget then
			if narrowOverlayOpen then
				focusTarget = CollectionDetailOverlay.ActionButton
			elseif keepPrevTabFocus then
				focusTarget = keepPrevTabFocus
			elseif selectedItem then
				focusTarget = generatedCollectionCards[getCardKey(selectedCategory, selectedItem.id)]
			end
		end
		refreshWindowGamepadFocus(CollectionWindow, focusTarget)
	end
end

-- =====================================================================
-- Separate Boosts Window (Robux Products & GamePasses ONLY)
-- =====================================================================
local function getOrderedBoostItems()
	local items = {}
	for productKey, productInfo in pairs(EcoPresets.Products.flipACoin) do
		table.insert(items, {
			itemType = "product",
			key = productKey,
			order = productInfo.order or 100,
			displayName = productInfo.productName,
			description = productInfo.description,
			price = productInfo.price,
			storeId = productInfo.productId,
			configured = typeof(productInfo.productId) == "number" and productInfo.productId > 0,
		})
	end
	for gamePassName, gamePassInfo in pairs(EcoPresets.GamePasses) do
		if not gamePassInfo.hideInShop then
			table.insert(items, {
				itemType = "gamePass",
				key = gamePassName,
				order = 100 + (gamePassInfo.order or 100),
				displayName = gamePassInfo.title,
				description = gamePassInfo.description,
				price = gamePassInfo.price,
				storeId = gamePassInfo.gamePassId,
				configured = typeof(gamePassInfo.gamePassId) == "number" and gamePassInfo.gamePassId > 0,
			})
		end
	end
	table.sort(items, function(a, b)
		return a.order < b.order
	end)
	return items
end

local function getBoostKey(item): string
	return `{item.itemType}:{item.key}`
end

local function promptBoostPurchase(item)
	if not item or not item.configured then
		return
	end
	if item.itemType == "product" then
		reportPurchaseFunnel("entry", "product", item.storeId)
		MarketplaceService:PromptProductPurchase(LocalPlayer, item.storeId)
	elseif item.itemType == "gamePass" and not currentGamePasses[item.key] then
		reportPurchaseFunnel("entry", "gamePass", item.storeId)
		MarketplaceService:PromptGamePassPurchase(LocalPlayer, item.storeId)
	end
end

local function updateBoostsPreview(item)
	displayedBoostItem = item
	if not item then
		BoostsPreview.Icon.Image = ""
		BoostsPreview.Title.Text = "Select Boost"
		BoostsPreview.Desc.Text = ""
		BoostsPreview.PriceText.Text = ""
		setButtonStyle(BoostsPreview.BuyButton, "Unavailable", false, COLOR_DISABLED, COLOR_TEXT_MUTED)
		return
	end
	local isOwnedPass = item.itemType == "gamePass" and currentGamePasses[item.key] == true
	BoostsPreview.Icon.Image = Textures.GetFlipACoinItemIcon(item.itemType, item.key)
	BoostsPreview.Title.Text = item.displayName
	BoostsPreview.Desc.Text = item.description or "Optional Robux boost"
	if isOwnedPass then
		BoostsPreview.PriceText.Text = "Owned"
		setButtonStyle(BoostsPreview.BuyButton, "Owned", false, COLOR_EQUIPPED, COLOR_TEXT_CREAM)
	elseif item.configured then
		local priceText = if item.price then Util.GetRobuxText(item.price) else "Robux"
		BoostsPreview.PriceText.Text = priceText
		setButtonStyle(BoostsPreview.BuyButton, priceText, true, COLOR_GOLD, COLOR_TEXT_INK)
	else
		BoostsPreview.PriceText.Text = "Unavailable"
		setButtonStyle(BoostsPreview.BuyButton, "Set ID", false, COLOR_DISABLED, COLOR_TEXT_MUTED)
	end
end

local function updateBoostsPanel(preferredFocusKey: string?)
	local items = getOrderedBoostItems()
	local selectedItem = nil
	for _, item in ipairs(items) do
		if getBoostKey(item) == selectedBoostItemKey then
			selectedItem = item
			break
		end
	end
	if not selectedItem and items[1] then
		selectedItem = items[1]
		selectedBoostItemKey = getBoostKey(selectedItem)
	end

	clearGeneratedCards(BoostsItems)
	generatedBoostCards = {}

	for index, item in ipairs(items) do
		local card = BoostsItemTemplate:Clone()
		card.Name = `Boost_{item.key}`
		card:SetAttribute("GeneratedItemCard", true)
		card.LayoutOrder = index
		card.Visible = true
		card.Parent = BoostsItems

		local key = getBoostKey(item)
		generatedBoostCards[key] = card
		local isSelected = selectedItem ~= nil and getBoostKey(selectedItem) == key
		local isOwnedPass = item.itemType == "gamePass" and currentGamePasses[item.key] == true

		card.Icon.Image = Textures.GetFlipACoinItemIcon(item.itemType, item.key)
		card.ItemName.Text = item.displayName
		card.StatLine.Text = item.description or "Premium boost"
		card.StatusBadge.Text = if item.itemType == "gamePass" then "PASS" else "BOOST"
		card.StatusBadge.TextColor3 = if item.itemType == "gamePass" then COLOR_CYAN else COLOR_GOLD
		card.RarityBar.BackgroundColor3 = if item.itemType == "gamePass" then COLOR_CYAN else COLOR_GOLD

		local stroke = card:FindFirstChild("SelectionStroke")
		if stroke and stroke:IsA("UIStroke") then
			stroke.Color = if isSelected then COLOR_BORDER_GOLD else COLOR_BORDER_SOFT
			stroke.Transparency = if isSelected then 0 else 0.25
		end

		if isOwnedPass then
			setButtonStyle(card.ActionButton, "Owned", false, COLOR_EQUIPPED, COLOR_TEXT_CREAM)
		elseif item.configured then
			local priceText = if item.price then Util.GetRobuxText(item.price) else "Robux"
			setButtonStyle(card.ActionButton, priceText, true, COLOR_GOLD, COLOR_TEXT_INK)
		else
			setButtonStyle(card.ActionButton, "Set ID", false, COLOR_DISABLED, COLOR_TEXT_MUTED)
		end

		local capturedItem = item
		uiController.BindButton(card, function()
			selectedBoostItemKey = key
			updateBoostsPanel(key)
		end)
		uiController.BindButton(card.ActionButton, function()
			selectedBoostItemKey = key
			promptBoostPurchase(capturedItem)
			updateBoostsPanel(key)
		end)
		card.ActionButton.SelectionGained:Connect(function()
			selectedBoostItemKey = key
			updateBoostsPreview(capturedItem)
		end)
	end

	updateBoostsPreview(selectedItem)
	local focusKey = preferredFocusKey or (selectedItem and getBoostKey(selectedItem))
	local focusCard = focusKey and generatedBoostCards[focusKey]
	refreshWindowGamepadFocus(BoostsWindow, focusCard and focusCard.ActionButton or nil)
end

local function openGrowthWindow(windowId: string, panelName: string, source: string)
	currentLoadoutState = ClientData:GetOneData("loadoutState") or currentLoadoutState
	currentGamePasses = ClientData:GetOneData(dataKey.gamePasses) or currentGamePasses
	SystemMgr.systems.EcoSystem.Server:ReportGrowthPanelOpened({
		panel = panelName,
		source = source,
		inputType = getLastInputTypeName(),
	})
	if windowId == "Windows.Collection" then
		pinnedPurchasedTarget = nil
		narrowOverlayOpen = false
		CollectionItems.CanvasPosition = Vector2.zero
		updateCollectionPanel()
	else
		BoostsItems.CanvasPosition = Vector2.zero
		updateBoostsPanel()
	end
	uiController.OpenWindow(windowId)
end

local function refreshVisiblePanels()
	if CollectionWindow.Visible then
		updateCollectionPanel()
	end
	if BoostsWindow.Visible then
		updateBoostsPanel()
	end
end

local function bindButtons()
	collectionNavButton = TopNav:FindFirstChild("CollectionButton", true)
	if collectionNavButton and collectionNavButton:IsA("GuiButton") then
		uiController.BindButton(collectionNavButton, function()
			if uiController.GetOpenWindowId() == "Windows.Collection" then
				uiController.CloseWindow("Windows.Collection")
			else
				openGrowthWindow("Windows.Collection", "Shop", "topNavCollection")
			end
		end)
	end

	boostsNavButton = TopNav:FindFirstChild("BoostsButton", true)
	if boostsNavButton and boostsNavButton:IsA("GuiButton") then
		uiController.BindButton(boostsNavButton, function()
			if uiController.GetOpenWindowId() == "Windows.Boosts" then
				uiController.CloseWindow("Windows.Boosts")
			else
				openGrowthWindow("Windows.Boosts", "Boosts", "topNavBoosts")
			end
		end)
	end

	uiController.BindButton(CollectionCloseButton, function()
		pinnedPurchasedTarget = nil
		narrowOverlayOpen = false
		CollectionDetailOverlay.Visible = false
		uiController.CloseWindow("Windows.Collection")
	end)
	uiController.BindButton(BoostsCloseButton, function()
		uiController.CloseWindow("Windows.Boosts")
	end)

	-- Bind static primary action & track buttons once to preserve click debounce across refreshes.
	uiController.BindButton(CollectionDetailPane.ActionButton, executeCollectionPrimaryAction)
	uiController.BindButton(CollectionDetailOverlay.ActionButton, executeCollectionPrimaryAction)
	local paneTrackBtn = CollectionDetailPane:FindFirstChild("TrackButton")
	if paneTrackBtn and paneTrackBtn:IsA("TextButton") then
		uiController.BindButton(paneTrackBtn, executeTrackToggle)
	end
	local overlayTrackBtn = CollectionDetailOverlay:FindFirstChild("TrackButton")
	if overlayTrackBtn and overlayTrackBtn:IsA("TextButton") then
		uiController.BindButton(overlayTrackBtn, executeTrackToggle)
	end
	uiController.BindButton(BoostsPreview.BuyButton, function()
		if displayedBoostItem then
			promptBoostPurchase(displayedBoostItem)
		end
	end)

	local backBtn = CollectionDetailOverlay:FindFirstChild("BackButton")
	if backBtn and backBtn:IsA("GuiButton") then
		uiController.BindButton(backBtn, function()
			closeNarrowDetailOverlay()
		end)
	end
	uiController.SetWindowBackHandler("Windows.Collection", closeNarrowDetailOverlay)

	for _, tabInfo in ipairs({
		{ btn = CategoryTabs.CoinTab, category = "coin" },
		{ btn = CategoryTabs.DeskTab, category = "desk" },
		{ btn = CategoryTabs.ChairTab, category = "chair" },
	}) do
		tabInfo.btn:SetAttribute("GrowthCategory", tabInfo.category)
		uiController.BindButton(tabInfo.btn, function()
			if selectedCategory == tabInfo.category then
				return
			end
			pinnedPurchasedTarget = nil
			selectedCategory = tabInfo.category
			narrowOverlayOpen = false
			CollectionItems.CanvasPosition = Vector2.zero
			updateCollectionPanel(tabInfo.btn)
		end)
	end

	for _, filterInfo in ipairs({
		{ btn = FilterTabs.AllFilter, filter = "all" },
		{ btn = FilterTabs.OwnedFilter, filter = "owned" },
		{ btn = FilterTabs.UnownedFilter, filter = "unowned" },
	}) do
		uiController.BindButton(filterInfo.btn, function()
			if selectedFilter == filterInfo.filter then
				return
			end
			pinnedPurchasedTarget = nil
			selectedFilter = filterInfo.filter
			narrowOverlayOpen = false
			CollectionItems.CanvasPosition = Vector2.zero
			updateCollectionPanel(filterInfo.btn)
		end)
	end
end

local function openGuideCollectionItem(args, filterKey: string, source: string)
	if not initialized then
		return nil
	end
	currentLoadoutState = ClientData:GetOneData("loadoutState") or currentLoadoutState
	local category = EcoPresets.ResolveShopCategory(args and args.category) or "coin"
	local itemId = args and args.itemId
	if not EcoPresets.GrowthShopItems[category] then
		return nil
	end

	pinnedPurchasedTarget = nil
	selectedCategory = category
	selectedFilter = filterKey
	if typeof(itemId) == "string" then
		selectedItemIds[category] = itemId
	end
	narrowOverlayOpen = false
	CollectionItems.CanvasPosition = Vector2.zero
	updateCollectionPanel()

	local targetKey = typeof(itemId) == "string" and getCardKey(category, itemId) or nil
	local targetCard = targetKey and generatedCollectionCards[targetKey] or nil
	if targetCard and isNarrowViewport() then
		narrowOverlayReturnScrollY = 0
		narrowOverlayReturnKey = targetKey
		narrowOverlayOpen = true
		applyCollectionResponsiveMode()
	end

	SystemMgr.systems.EcoSystem.Server:ReportGrowthPanelOpened({
		panel = if filterKey == "owned" then "Inventory" else "Shop",
		source = source,
		inputType = getLastInputTypeName(),
	})
	uiController.OpenWindow("Windows.Collection")

	if targetCard then
		uiController.ScrollGrowthButtonIntoView(targetCard)
	end
	local activeDetail = if narrowOverlayOpen then CollectionDetailOverlay else CollectionDetailPane
	return activeDetail.ActionButton
end

local function bindViewportResize()
	if viewportConn then
		viewportConn:Disconnect()
		viewportConn = nil
	end
	local camera = Workspace.CurrentCamera
	if camera then
		viewportConn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			if CollectionWindow.Visible then
				applyCollectionResponsiveMode()
			end
		end)
	end
end

function EcoUi.Init()
	if initialized then
		return
	end
	initialized = true

	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId, productId, purchased)
		if userId == LocalPlayer.UserId then
			reportPurchaseFunnel("prompt_result", "product", productId, purchased)
		end
	end)
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, gamePassId, purchased)
		if player == LocalPlayer then
			reportPurchaseFunnel("prompt_result", "gamePass", gamePassId, purchased)
		end
	end)

	CollectionWindow.Visible = false
	BoostsWindow.Visible = false
	CollectionDetailOverlay.Visible = false
	CollectionItemTemplate.Visible = false
	BoostsItemTemplate.Visible = false

	currentLoadoutState = ClientData:GetOneData("loadoutState") or currentLoadoutState
	currentGamePasses = ClientData:GetOneData(dataKey.gamePasses) or currentGamePasses

	bindButtons()
	bindViewportResize()
	ClientData:ObserveKeys({
		dataKey.wins,
		"flipCashMask",
		dataKey.trackedGoal,
		dataKey.achievements,
		dataKey.bestStreak,
		dataKey.rebirthTree,
		dataKey.ownedCoins,
		dataKey.ownedDeskSetups,
		dataKey.ownedChairs,
	}, function()
		if pendingAction ~= nil and pendingAction.action == "track" then
			pendingAction = nil
		end
		if initialized and CollectionWindow.Visible then
			updateCollectionPanel()
		end
	end)
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		bindViewportResize()
		if CollectionWindow.Visible then
			applyCollectionResponsiveMode()
		end
	end)

	uiController.OnWindowStateChanged(function(hasOpen, openId)
		if not hasOpen or openId ~= "Windows.Collection" then
			pinnedPurchasedTarget = nil
			narrowOverlayOpen = false
			CollectionDetailOverlay.Visible = false
		end
	end)
end

function EcoUi.SyncLoadoutState(args)
	if args and args.loadoutState then
		currentLoadoutState = args.loadoutState
	end
	currentGamePasses = ClientData:GetOneData(dataKey.gamePasses) or currentGamePasses

	local purchasedId = if args and typeof(args.purchasedItem) == "string" then args.purchasedItem else nil
	local purchasedCategory = if args and typeof(args.purchasedCategory) == "string"
		then args.purchasedCategory
		else nil
	local equippedId = if args and typeof(args.equippedItem) == "string" then args.equippedItem else nil
	local equippedCategory = if args and typeof(args.equippedCategory) == "string" then args.equippedCategory else nil

	-- Only clear an in-flight Collection request when this sync actually completes or supersedes it.
	if pendingAction ~= nil then
		local act = pendingAction
		local isPurchaseMatch = act.action == "buy"
			and (
				(purchasedId == act.itemId and (purchasedCategory == nil or purchasedCategory == act.category))
				or getOwnedItems(act.category)[act.itemId] == true
			)
		local isEquipMatch = act.action == "equip"
			and (
				(equippedId == act.itemId and (equippedCategory == nil or equippedCategory == act.category))
				or getEquippedItemId(act.category) == act.itemId
			)
		if isPurchaseMatch or isEquipMatch then
			pendingAction = nil
		end
	end

	if purchasedId and purchasedCategory and EcoPresets.GetShopItem(purchasedCategory, purchasedId) then
		-- Protect Buy -> Equip semantic transition on the same button against habitual double-clicks.
		purchaseTransitionGuardUntil[getCardKey(purchasedCategory, purchasedId)] = os.clock()
			+ PURCHASE_EQUIP_GUARD_SECONDS
		-- Pin the purchased item only if the player is still viewing that exact item under the Unowned filter.
		if
			selectedFilter == "unowned"
			and purchasedCategory == selectedCategory
			and selectedItemIds[selectedCategory] == purchasedId
		then
			pinnedPurchasedTarget = { category = purchasedCategory, itemId = purchasedId }
		end
	end

	if initialized then
		refreshVisiblePanels()
	end

	if purchasedId then
		playSfx("shopPurchase")
	elseif equippedId then
		playSfx("equipItem")
	end
end

function EcoUi.OpenGuideShopItem(args)
	return openGuideCollectionItem(args, "all", "guideShop")
end

function EcoUi.OpenGuideInventoryItem(args)
	return openGuideCollectionItem(args, "owned", "guideInventory")
end

-- Balance updates are driven cleanly via ClientData:ObserveKeys({ dataKey.wins }); keep export as no-op for caller compatibility.
function EcoUi.UpdateWins() end

function EcoUi.BuyGamePass(args)
	if args and args.gamePasses then
		currentGamePasses = args.gamePasses
	else
		currentGamePasses = ClientData:GetOneData(dataKey.gamePasses) or currentGamePasses
	end
	if initialized then
		refreshVisiblePanels()
	end
end

function EcoUi.GiveItem() end
function EcoUi.UpdateWinsStore() end
function EcoUi.BuyLimitedPet() end
function EcoUi.BuyStarterPack() end
function EcoUi.UpdatePotion() end
function EcoUi.UpdateGamePassesBar() end
function EcoUi.UpdateStrengthBoost() end

return EcoUi
