local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local SystemMgr = require(Replicated.Systems.SystemMgr)
local ClientData = require(Replicated.Systems.ClientData)
local Keys = require(Replicated.configs.Keys)
local CoinFlipPresets = require(Replicated.Systems.CoinFlipSystem.Presets)
local RebirthPresets = require(script.Parent.Presets)
local Util = require(Replicated.modules.Util)

local dataKey = Keys.DataKey

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local UIRuntime = PlayerGui:WaitForChild("UIRuntime")
local UIRoot = PlayerGui:WaitForChild("UIRoot")
local TopNav = UIRoot:WaitForChild("Persistent"):WaitForChild("TopNav")
local RebirthWindow = UIRoot:WaitForChild("Windows"):WaitForChild("Rebirth")
local uiController = require(UIRuntime:WaitForChild("uiController"))

local RebirthHeader = RebirthWindow:WaitForChild("Header")
local RebirthRpPillValue = RebirthHeader:WaitForChild("RpPill"):WaitForChild("Value")
local RebirthCloseButton = RebirthHeader:WaitForChild("CloseButton")
local RebirthBody = RebirthWindow:WaitForChild("Body")
local RebirthSummary = RebirthBody:WaitForChild("Summary")
local HeroCard = RebirthSummary:WaitForChild("HeroCard")
local HeroGainValue = HeroCard:WaitForChild("GainValue")
local HeroSubLabel = HeroCard:WaitForChild("SubLabel")
local HeroProgressFill = HeroCard:WaitForChild("ProgressTrack"):WaitForChild("ProgressFill")
local HeroProgressCaption = HeroCard:WaitForChild("ProgressCaption")
local StatsCard = RebirthSummary:WaitForChild("StatsCard")
local CashCompareValue = StatsCard:WaitForChild("CashCompare"):WaitForChild("Value")
local PointGainValue = StatsCard:WaitForChild("PointGain"):WaitForChild("Value")
local ThresholdHint = RebirthSummary:WaitForChild("ThresholdHint")
local RebirthConfirmButton = RebirthSummary:WaitForChild("ConfirmButton")
local RebirthPerks = RebirthBody:WaitForChild("PerksColumn"):WaitForChild("Perks")
local RebirthPerkCards = {
	RebirthPerks:WaitForChild("Perk1"),
	RebirthPerks:WaitForChild("Perk2"),
	RebirthPerks:WaitForChild("Perk3"),
	RebirthPerks:WaitForChild("Perk4"),
}

local COLOR_READY_CYAN = Color3.fromRGB(122, 54, 184)
local COLOR_READY_GOLD = Color3.fromRGB(42, 168, 84)
local COLOR_DISABLED = Color3.fromRGB(214, 198, 170)
local COLOR_MAX = Color3.fromRGB(240, 178, 42)
local COLOR_TEXT_INK = Color3.fromRGB(54, 34, 20)
local COLOR_TEXT_CREAM = Color3.fromRGB(255, 252, 244)
local COLOR_TEXT_MUTED = Color3.fromRGB(118, 86, 58)
local PENDING_TIMEOUT_SECONDS = 1.2

local RebirthUi = {}
local initialized = false
local currentRebirthState = {}
local canRequestRebirth = false
local purchasableRebirthUpgrades = {}
local pendingRebirthToken = 0
local pendingRebirthRequest = false
local pendingRebirthExpectedCount = nil
local pendingUpgradeKey = nil
local pendingUpgradeExpectedLevel = nil
local pendingUpgradeToken = 0
local rebirthNavButton = nil

local function getLiveCash(): number
	local rawCash = ClientData:GetOneData(dataKey.wins) or 0
	local mask = ClientData:GetOneData("flipCashMask") or 0
	return math.max(0, rawCash - mask)
end

local function getCurrentPerkLevel(upgradeKey: string): number
	for _, entry in ipairs(currentRebirthState.rebirthUpgrades or {}) do
		if entry.key == upgradeKey then
			return entry.level or 0
		end
	end
	local tree = ClientData:GetOneData(dataKey.rebirthTree)
	return (tree and tree[upgradeKey]) or 0
end

local function getLastInputTypeName()
	local inputType = UserInputService:GetLastInputType()
	return if inputType then inputType.Name else "unknown"
end

local function setButtonStyle(button: TextButton, text: string, enabled: boolean, bgColor: Color3, textColor: Color3)
	button.Text = text
	button.Active = enabled
	button.AutoButtonColor = false
	button.BackgroundColor3 = bgColor
	button.TextColor3 = textColor
end

local function playSfx(soundName)
	if typeof(soundName) ~= "string" or soundName == "" then
		return
	end
	SystemMgr.systems.MusicSystem:PlayLocalSfx({
		musicName = soundName,
	})
end

local function formatPerkProgression(upgradeKey: string, level: number, maxLevel: number): string
	if upgradeKey == "polishedStart" then
		local currentCoins = CoinFlipPresets.GetCoinCount({ coinCountLevel = level })
		if level >= maxLevel then
			return `{currentCoins} coins/flip (MAX)`
		end
		local nextCoins = CoinFlipPresets.GetCoinCount({ coinCountLevel = level + 1 })
		return `{currentCoins} -> {nextCoins} coins/flip`
	end

	local statName = if upgradeKey == "chainStart"
		then "Combo"
		elseif upgradeKey == "quickStart" then "Speed"
		elseif upgradeKey == "luckyStart" then "Luck"
		else "Start"
	if level >= maxLevel then
		return `Start {statName} Lv.{level} (MAX)`
	end
	return `Start {statName} Lv.{level} -> Lv.{level + 1}`
end

local function updateRebirthPanel()
	local liveCash = getLiveCash()
	local rebirthCount = currentRebirthState.rebirth or ClientData:GetOneData(dataKey.rebirth) or 0
	local minCash = RebirthPresets.GetFlipACoinRebirthMinCash(rebirthCount)
	local cashPerPoint = RebirthPresets.GetFlipACoinRebirthCashPerPoint(rebirthCount)
	local cashAfterReset = currentRebirthState.rebirthCashAfterReset or RebirthPresets.FlipACoin.Rebirth.CashAfterReset
	local pointGain = RebirthPresets.GetFlipACoinPointGain(liveCash, rebirthCount)
	local rebirthPoints = currentRebirthState.rebirthPoints
		or currentRebirthState.fateShards
		or ClientData:GetOneData(dataKey.fateShards)
		or 0
	local canRebirth = pointGain > 0
	canRequestRebirth = canRebirth
	table.clear(purchasableRebirthUpgrades)

	RebirthRpPillValue.Text = `{Util.FormatNumber(rebirthPoints, true)} RP Banked`
	CashCompareValue.Text = `$ {Util.FormatNumber(liveCash, true)} -> $ {Util.FormatNumber(cashAfterReset, true)}`
	PointGainValue.Text =
		`{Util.FormatNumber(rebirthPoints, true)} -> {Util.FormatNumber(rebirthPoints + pointGain, true)} RP`

	local maxPointGain = RebirthPresets.FlipACoin.Rebirth.MaxPointGain
	HeroGainValue.Text = `+{Util.FormatNumber(pointGain, true)} RP`
	if canRebirth then
		HeroGainValue.TextColor3 = Color3.fromRGB(255, 232, 134)
		HeroSubLabel.Text = `Rebirth #{rebirthCount + 1} · Ready to claim!`
		if pointGain >= maxPointGain then
			HeroProgressFill.Size = UDim2.fromScale(1, 1)
			HeroProgressFill.BackgroundColor3 = Color3.fromRGB(246, 196, 62)
			HeroProgressCaption.Text = `Max gain reached (+{Util.FormatNumber(maxPointGain, true)} RP cap)`
		else
			local currentTierCash = pointGain * cashPerPoint
			local nextTierCash = (pointGain + 1) * cashPerPoint
			local span = math.max(nextTierCash - currentTierCash, 1)
			local ratio = math.clamp((liveCash - currentTierCash) / span, 0.06, 1)
			HeroProgressFill.Size = UDim2.fromScale(ratio, 1)
			HeroProgressFill.BackgroundColor3 = Color3.fromRGB(78, 214, 128)
			local toNext = math.max(nextTierCash - liveCash, 0)
			HeroProgressCaption.Text =
				`$ {Util.FormatNumber(toNext, true)} more for +{Util.FormatNumber(pointGain + 1, true)} RP`
		end
	else
		HeroGainValue.TextColor3 = Color3.fromRGB(224, 206, 242)
		HeroSubLabel.Text = `Rebirth #{rebirthCount + 1} · Collect Cash to unlock`
		local ratio = math.clamp(liveCash / math.max(minCash, 1), 0.04, 1)
		HeroProgressFill.Size = UDim2.fromScale(ratio, 1)
		HeroProgressFill.BackgroundColor3 = Color3.fromRGB(244, 186, 64)
		HeroProgressCaption.Text =
			`$ {Util.FormatNumber(liveCash, true)} / $ {Util.FormatNumber(minCash, true)} to unlock`
	end

	if canRebirth then
		ThresholdHint.Text = `Ready! $ {Util.FormatNumber(cashPerPoint, true)} Cash per RP`
		ThresholdHint.TextColor3 = Color3.fromRGB(28, 126, 62)
		if pendingRebirthRequest then
			setButtonStyle(RebirthConfirmButton, "Rebirthing...", false, COLOR_DISABLED, COLOR_TEXT_MUTED)
		else
			setButtonStyle(
				RebirthConfirmButton,
				`Rebirth (+{Util.FormatNumber(pointGain, true)} RP)`,
				true,
				COLOR_READY_CYAN,
				COLOR_TEXT_CREAM
			)
		end
	else
		local remaining = math.max(minCash - liveCash, 0)
		ThresholdHint.Text =
			`Need $ {Util.FormatNumber(remaining, true)} more ($ {Util.FormatNumber(minCash, true)} min)`
		ThresholdHint.TextColor3 = Color3.fromRGB(112, 68, 34)
		setButtonStyle(
			RebirthConfirmButton,
			`Need $ {Util.FormatNumber(minCash, true)}`,
			false,
			COLOR_DISABLED,
			COLOR_TEXT_MUTED
		)
	end

	local upgradesByKey = {}
	for _, entry in ipairs(currentRebirthState.rebirthUpgrades or {}) do
		upgradesByKey[entry.key] = entry
	end

	local canAffordCoinSpread = false
	for index, upgradeKey in ipairs(RebirthPresets.FlipACoin.UpgradeOrder) do
		local card = RebirthPerkCards[index]
		if not card then
			continue
		end
		card.Visible = true
		local config = RebirthPresets.GetFlipACoinUpgradeConfig(upgradeKey)
		local entry = upgradesByKey[upgradeKey]
			or {
				level = 0,
				maxLevel = config.maxLevel,
				cost = RebirthPresets.GetFlipACoinUpgradeCost(upgradeKey, 0),
			}

		card.Title.Text = config.displayName
		card.Chip.Text = `Lv.{entry.level}/{entry.maxLevel}`
		card.EffectLine.Text = formatPerkProgression(upgradeKey, entry.level, entry.maxLevel)
		card.Desc.Text = config.description

		if entry.cost then
			local affordable = rebirthPoints >= entry.cost
			purchasableRebirthUpgrades[upgradeKey] = affordable
			if upgradeKey == "polishedStart" and affordable then
				canAffordCoinSpread = true
			end
			if pendingUpgradeKey == upgradeKey then
				setButtonStyle(card.UpgradeButton, "Upgrading...", false, COLOR_DISABLED, COLOR_TEXT_MUTED)
			elseif affordable then
				setButtonStyle(
					card.UpgradeButton,
					`Upgrade ({entry.cost} RP)`,
					true,
					COLOR_READY_GOLD,
					COLOR_TEXT_CREAM
				)
			else
				setButtonStyle(card.UpgradeButton, `Need {entry.cost} RP`, false, COLOR_DISABLED, COLOR_TEXT_MUTED)
			end
		else
			setButtonStyle(card.UpgradeButton, "MAX", false, COLOR_MAX, COLOR_TEXT_INK)
		end
	end

	if rebirthNavButton then
		local badge = rebirthNavButton:FindFirstChild("Badge")
		if badge and badge:IsA("GuiObject") then
			badge.Visible = canRebirth or canAffordCoinSpread
		end
	end
end

local function openRebirthWindow(source)
	currentRebirthState = ClientData:GetOneData("rebirthState") or currentRebirthState
	updateRebirthPanel()
	SystemMgr.systems.RebirthSystem.Server:ReportGrowthPanelOpened({
		panel = "Rebirth",
		source = source,
		inputType = getLastInputTypeName(),
	})
	uiController.OpenWindow("Windows.Rebirth")
end

local function bindButtons()
	rebirthNavButton = TopNav:FindFirstChild("RebirthButton", true)
	if rebirthNavButton and rebirthNavButton:IsA("GuiButton") then
		uiController.BindButton(rebirthNavButton, function()
			if uiController.GetOpenWindowId() == "Windows.Rebirth" then
				uiController.CloseWindow("Windows.Rebirth")
			else
				openRebirthWindow("topNavRebirth")
			end
		end)
	end

	uiController.BindButton(RebirthCloseButton, function()
		uiController.CloseWindow("Windows.Rebirth")
	end)

	uiController.BindButton(RebirthConfirmButton, function()
		if not canRequestRebirth or pendingRebirthRequest then
			return
		end
		pendingRebirthRequest = true
		pendingRebirthExpectedCount = currentRebirthState.rebirth or ClientData:GetOneData(dataKey.rebirth) or 0
		pendingRebirthToken += 1
		local token = pendingRebirthToken
		updateRebirthPanel()
		SystemMgr.systems.RebirthSystem.Server:RequestRebirth()
		task.delay(PENDING_TIMEOUT_SECONDS, function()
			if pendingRebirthToken == token and pendingRebirthRequest then
				pendingRebirthRequest = false
				pendingRebirthExpectedCount = nil
				updateRebirthPanel()
			end
		end)
	end)

	for index, upgradeKey in ipairs(RebirthPresets.FlipACoin.UpgradeOrder) do
		local boundUpgradeKey = upgradeKey
		local card = RebirthPerkCards[index]
		if card then
			uiController.BindButton(card.UpgradeButton, function()
				if not purchasableRebirthUpgrades[boundUpgradeKey] or pendingUpgradeKey ~= nil then
					return
				end
				local expectedLevel = getCurrentPerkLevel(boundUpgradeKey)
				pendingUpgradeKey = boundUpgradeKey
				pendingUpgradeExpectedLevel = expectedLevel
				pendingUpgradeToken += 1
				local token = pendingUpgradeToken
				updateRebirthPanel()
				SystemMgr.systems.RebirthSystem.Server:RequestRebirthUpgrade({
					upgradeKey = boundUpgradeKey,
					expectedLevel = expectedLevel,
				})
				task.delay(PENDING_TIMEOUT_SECONDS, function()
					if pendingUpgradeToken == token and pendingUpgradeKey == boundUpgradeKey then
						pendingUpgradeKey = nil
						pendingUpgradeExpectedLevel = nil
						updateRebirthPanel()
					end
				end)
			end)
		end
	end
end

function RebirthUi.Init()
	if initialized then
		return
	end
	initialized = true

	RebirthWindow.Visible = false
	currentRebirthState = ClientData:GetOneData("rebirthState") or currentRebirthState
	bindButtons()
	uiController.SetWindowDefaultSelection("Windows.Rebirth", RebirthConfirmButton)
	ClientData:ObserveKeys({ dataKey.wins, "flipCashMask" }, function()
		updateRebirthPanel()
	end)
	updateRebirthPanel()
end

function RebirthUi.SyncRebirthState(args)
	if args and args.rebirthState then
		currentRebirthState = args.rebirthState
	end

	local rebirthCount = currentRebirthState.rebirth or ClientData:GetOneData(dataKey.rebirth) or 0
	if pendingRebirthRequest then
		if
			(args and args.rebirthed)
			or (pendingRebirthExpectedCount ~= nil and rebirthCount ~= pendingRebirthExpectedCount)
			or RebirthPresets.GetFlipACoinPointGain(getLiveCash(), rebirthCount) <= 0
		then
			pendingRebirthRequest = false
			pendingRebirthExpectedCount = nil
		end
	end

	if pendingUpgradeKey ~= nil then
		local currentLevel = getCurrentPerkLevel(pendingUpgradeKey)
		if
			(args and args.rebirthUpgradePurchased == pendingUpgradeKey)
			or (pendingUpgradeExpectedLevel ~= nil and currentLevel ~= pendingUpgradeExpectedLevel)
		then
			pendingUpgradeKey = nil
			pendingUpgradeExpectedLevel = nil
		end
	end

	if initialized then
		updateRebirthPanel()
	end

	if args and args.rebirthed then
		playSfx("rebirth")
	elseif args and args.rebirthUpgradePurchased then
		playSfx("shopPurchase")
	end
end

function RebirthUi.OpenGuideRebirth()
	if not initialized then
		return nil
	end
	openRebirthWindow("guide")
	return RebirthConfirmButton
end

function RebirthUi.UpdateUi(args)
	RebirthUi.SyncRebirthState({
		cash = args and args.wins,
		rebirthState = args,
	})
end

return RebirthUi
