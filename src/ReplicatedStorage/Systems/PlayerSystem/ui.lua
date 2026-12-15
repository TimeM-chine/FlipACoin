---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

---- requires ----
local SystemMgr = require(Replicated.Systems.SystemMgr)
local ClientData = require(Replicated.Systems.ClientData)
local GameConfig = require(Replicated.configs.GameConfig)
local Keys = require(Replicated.configs.Keys)
local Textures = require(Replicated.configs.Textures)
local CoinFlipPresets = require(Replicated.Systems.CoinFlipSystem.Presets)
local EcoPresets = require(Replicated.Systems.EcoSystem.Presets)
local PlayerPresets = require(script.Parent.Presets)
local Util = require(Replicated.modules.Util)

local dataKey = Keys.DataKey

---- ui variables ----
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local UIRuntime = PlayerGui:WaitForChild("UIRuntime")
local UIRoot = PlayerGui:WaitForChild("UIRoot")
local TopNav = UIRoot:WaitForChild("Persistent"):WaitForChild("TopNav")
local WindowsFolder = UIRoot:WaitForChild("Windows")
local uiController = require(UIRuntime:WaitForChild("uiController"))

local ProfileWindow = WindowsFolder:WaitForChild("Profile")
local ProfileHeader = ProfileWindow:WaitForChild("Header")
local LevelPillValue = ProfileHeader:WaitForChild("LevelPill"):WaitForChild("Value")
local CloseButton = ProfileHeader:WaitForChild("CloseButton")
local ProfileBody = ProfileWindow:WaitForChild("Body")
local TabsBar = ProfileBody:WaitForChild("Tabs")
local RecordsTab = TabsBar:WaitForChild("RecordsTab")
local DailyTab = TabsBar:WaitForChild("DailyTab")
local AchievementsTab = TabsBar:WaitForChild("AchievementsTab")

local PagesFolder = ProfileBody:WaitForChild("Pages")
local RecordsPage = PagesFolder:WaitForChild("RecordsPage")
local LifetimeGrid = RecordsPage:WaitForChild("LifetimeGrid")
local EventRow = RecordsPage:WaitForChild("EventSection"):WaitForChild("Row")
local AutoSummaryCard = RecordsPage:WaitForChild("AutoSummaryCard")

local DailyPage = PagesFolder:WaitForChild("DailyPage")
local DailyList = DailyPage:WaitForChild("List")
local DailyTemplate = DailyList:WaitForChild("Template")

local AchievementsPage = PagesFolder:WaitForChild("AchievementsPage")
local EquippedTitleBar = AchievementsPage:WaitForChild("EquippedTitleBar")
local CurrentTitleLabel = EquippedTitleBar:WaitForChild("CurrentTitleLabel")
local HideTitleButton = EquippedTitleBar:WaitForChild("HideTitleButton")
local AchievementsList = AchievementsPage:WaitForChild("List")
local AchievementTemplate = AchievementsList:WaitForChild("Template")

---- colors ----
local COLOR_GOLD = Color3.fromRGB(246, 186, 56)
local COLOR_EMERALD = Color3.fromRGB(42, 168, 84)
local COLOR_CYAN = Color3.fromRGB(48, 134, 198)
local COLOR_BG_INSET = Color3.fromRGB(242, 231, 208)
local COLOR_DISABLED = Color3.fromRGB(214, 198, 170)
local COLOR_INK = Color3.fromRGB(54, 34, 20)
local COLOR_MUTED = Color3.fromRGB(118, 86, 58)
local COLOR_CREAM = Color3.fromRGB(255, 252, 244)
local COLOR_BRASS = Color3.fromRGB(194, 146, 72)

---- logic variables ----
local PlayerUi = {}
local initialized = false
local activeTab = "records"
local pendingTitleId: string? = nil
local pendingTitleToken = 0

local function clearGeneratedRows(container: Instance)
	for _, child in ipairs(container:GetChildren()) do
		if child:GetAttribute("GeneratedProfileRow") == true then
			child:Destroy()
		end
	end
end

local function formatDuration(seconds: number): string
	local clamped = math.max(math.floor(seconds or 0), 0)
	local mins = math.floor(clamped / 60)
	local secs = clamped % 60
	return `{mins}:{if secs < 10 then "0" else ""}{secs}`
end

local function setButtonStyle(button: TextButton, text: string, enabled: boolean, bgColor: Color3, textColor: Color3)
	button.Text = text
	button.Active = enabled
	button.AutoButtonColor = false
	button.BackgroundColor3 = bgColor
	button.TextColor3 = textColor
end

local function styleTab(btn: TextButton, isActive: boolean)
	btn.BackgroundColor3 = if isActive then COLOR_GOLD else COLOR_BG_INSET
	btn.TextColor3 = COLOR_INK
end

local function getProgressSnapshot()
	local ownedCoins = ClientData:GetOneData(dataKey.ownedCoins) or {}
	local ownedCoinCount = EcoPresets.CountOwnedInCategory("coin", ownedCoins)
	local rebirthTree = ClientData:GetOneData(dataKey.rebirthTree) or {}
	local runData = ClientData:GetOneData(dataKey.runData) or {}
	local records = PlayerPresets.NormalizeRecords(ClientData:GetOneData(dataKey.records))
	return {
		bestStreak = ClientData:GetOneData(dataKey.bestStreak) or 0,
		currentStreak = runData.currentStreak or 0,
		coinSpreadLevel = rebirthTree.polishedStart or 0,
		ownedCoinCount = ownedCoinCount,
		edgeStands = records.edgeStands or 0,
		perfectFives = records.perfectFives or 0,
	}
end

local function renderHeader()
	local level = ClientData:GetOneData(dataKey.level) or 1
	local exp = ClientData:GetOneData(dataKey.exp) or 0
	local levelCfg = PlayerPresets.Levels[level]
	local nextExp = levelCfg and levelCfg.levelUpExp or 0
	if nextExp > 0 then
		LevelPillValue.Text = `Lv.{level} · {Util.FormatNumber(exp, true)}/{Util.FormatNumber(nextExp, true)} XP`
	else
		LevelPillValue.Text = `Lv.{level} · MAX`
	end
end

local function renderRecordsPage()
	local bestStreak = ClientData:GetOneData(dataKey.bestStreak) or 0
	local lifetimeFlips = ClientData:GetOneData(dataKey.lifetimeFlips) or 0
	local lifetimeHeads = ClientData:GetOneData(dataKey.lifetimeHeads) or 0
	local lifetimeCash = ClientData:GetOneData(dataKey.lifetimeCashEarned) or 0
	local rebirths = ClientData:GetOneData(dataKey.rebirth) or 0
	local ownedCoins = ClientData:GetOneData(dataKey.ownedCoins) or {}
	local ownedDesks = ClientData:GetOneData(dataKey.ownedDeskSetups) or {}
	local ownedChairs = ClientData:GetOneData(dataKey.ownedChairs) or {}
	local counts = EcoPresets.GetCollectionCounts(ownedCoins, ownedDesks, ownedChairs)
	local records = PlayerPresets.NormalizeRecords(ClientData:GetOneData(dataKey.records))

	LifetimeGrid.BestStreakCard.Value.Text = tostring(bestStreak)
	LifetimeGrid.TotalFlipsCard.Value.Text = Util.FormatNumber(lifetimeFlips, true)
	LifetimeGrid.TotalHeadsCard.Value.Text = Util.FormatNumber(lifetimeHeads, true)
	LifetimeGrid.FlipCashCard.Value.Text = `$ {Util.FormatNumber(lifetimeCash, true)}`
	LifetimeGrid.RebirthsCard.Value.Text = Util.FormatNumber(rebirths, true)
	LifetimeGrid.CollectionCard.Value.Text = `{counts.all.owned} / {counts.all.total}`

	EventRow.BestFlipCard.Value.Text = `$ {Util.FormatNumber(records.bestSingleFlip, true)}`
	EventRow.PerfectFiveCard.Value.Text = Util.FormatNumber(records.perfectFives, true)
	EventRow.LuckyEventsCard.Value.Text = `{records.edgeStands} Edge · {records.luckyRerolls} Reroll`

	local autoSummary = ClientData:GetOneData("autoSummary")
	if typeof(autoSummary) == "table" and (autoSummary.flips or 0) > 0 then
		local endTime = autoSummary.endedAt or os.clock()
		local duration = math.max(0, endTime - (autoSummary.startedAt or endTime))
		AutoSummaryCard.Heading.Text = "Auto Flip Summary · Last Continuous Run"
		AutoSummaryCard.StatsLine.Text =
			`{autoSummary.flips} flips · {formatDuration(duration)} · +$ {Util.FormatNumber(
				autoSummary.cash or 0,
				true
			)} flip Cash`
		AutoSummaryCard.StatsLine.TextColor3 = COLOR_INK
	else
		AutoSummaryCard.Heading.Text = "Auto Flip Summary · Idle"
		AutoSummaryCard.StatsLine.Text = "Turn on Auto Flip to track confirmed Auto flip results here."
		AutoSummaryCard.StatsLine.TextColor3 = COLOR_MUTED
	end
end

local function renderDailyPage()
	clearGeneratedRows(DailyList)
	local dailyClaim = ClientData:GetOneData(dataKey.dailyClaim)
	local progressMap, claimedMap = CoinFlipPresets.GetDisplayDailyGoals(dailyClaim, Workspace:GetServerTimeNow())

	for index, goalCfg in ipairs(GameConfig.FlipACoin.DailyGoals or {}) do
		local row = DailyTemplate:Clone()
		row.Name = `Daily_{goalCfg.id}`
		row:SetAttribute("GeneratedProfileRow", true)
		row.LayoutOrder = index
		row.Visible = true
		row.Parent = DailyList

		local isClaimed = claimedMap[goalCfg.id] == true
		local progress = math.clamp(math.floor(progressMap[goalCfg.id] or 0), 0, goalCfg.target)
		if isClaimed then
			progress = goalCfg.target
		end
		local ratio = math.clamp(progress / math.max(goalCfg.target, 1), 0, 1)

		row.GoalTitle.Text = goalCfg.displayName
		row.ProgressLabel.Text =
			`{progress} / {goalCfg.target} · Auto Reward +$ {Util.FormatNumber(goalCfg.reward, true)}`
		row.ProgressTrack.Fill.Size = UDim2.fromScale(math.max(ratio, if progress > 0 then 0.04 else 0), 1)
		row.ProgressTrack.Fill.BackgroundColor3 = if isClaimed then COLOR_EMERALD else COLOR_GOLD

		if isClaimed then
			row.StatusBadge.Text = "Claimed ✓"
			row.StatusBadge.BackgroundColor3 = COLOR_EMERALD
			row.StatusBadge.TextColor3 = COLOR_CREAM
		else
			row.StatusBadge.Text = `{math.floor(ratio * 100)}%`
			row.StatusBadge.BackgroundColor3 = COLOR_BG_INSET
			row.StatusBadge.TextColor3 = COLOR_MUTED
		end
	end
end

local renderProfile

local function requestEquipTitle(titleId: string)
	if pendingTitleId ~= nil then
		return
	end
	pendingTitleId = titleId
	pendingTitleToken += 1
	local token = pendingTitleToken
	renderProfile()
	SystemMgr.systems.PlayerSystem.Server:RequestEquipTitle({
		titleId = titleId,
	})
	task.delay(1.2, function()
		if pendingTitleToken == token and pendingTitleId ~= nil then
			pendingTitleId = nil
			if ProfileWindow.Visible then
				renderProfile()
			end
		end
	end)
end

local function renderAchievementsPage()
	clearGeneratedRows(AchievementsList)
	local achievements = PlayerPresets.NormalizeAchievements(ClientData:GetOneData(dataKey.achievements))
	local equippedTitle = ClientData:GetOneData(dataKey.equippedTitle)
	if typeof(equippedTitle) ~= "string" then
		equippedTitle = ""
	end
	if equippedTitle ~= "" and not PlayerPresets.IsTitleUnlocked(equippedTitle, achievements) then
		equippedTitle = ""
	end

	local titleName = PlayerPresets.GetTitleDisplayName(equippedTitle)
	if titleName ~= "" then
		CurrentTitleLabel.Text = `Head Title: {titleName}`
		setButtonStyle(HideTitleButton, "Hide Title", pendingTitleId == nil, COLOR_GOLD, COLOR_INK)
	else
		CurrentTitleLabel.Text = "Head Title: Hidden (None)"
		setButtonStyle(HideTitleButton, "Hidden", false, COLOR_DISABLED, COLOR_MUTED)
	end

	local snapshot = getProgressSnapshot()
	for index, ach in ipairs(PlayerPresets.Achievements) do
		local row = AchievementTemplate:Clone()
		row.Name = `Ach_{ach.id}`
		row:SetAttribute("GeneratedProfileRow", true)
		row.LayoutOrder = index
		row.Visible = true
		row.Parent = AchievementsList

		local isUnlocked = achievements[ach.id] == true
		local isHiddenLocked = ach.hidden == true and not isUnlocked

		if isHiddenLocked then
			row.Icon.Image = Textures.UI.hiddenClue
			row.Title.Text = "??? · Hidden Milestone"
			row.Desc.Text = ach.hiddenHint or "Discover a rare table event."
			row.RewardLine.Text = "Reward: Secret Stamp & Title"
			row.RewardLine.TextColor3 = COLOR_MUTED
			setButtonStyle(row.ActionButton, "Hidden", false, COLOR_DISABLED, COLOR_MUTED)
		else
			local iconAsset = (ach.iconKey and Textures.UI[ach.iconKey]) or Textures.UI.trophy
			if ach.rewardCoinId then
				iconAsset = Textures.GetFlipACoinItemIcon("coin", ach.rewardCoinId)
			end
			row.Icon.Image = iconAsset
			row.Title.Text = ach.displayName
			row.Desc.Text = ach.description

			local rewardParts = {}
			if ach.rewardCoinId then
				table.insert(rewardParts, EcoPresets.GetShopItemDisplayName("coin", ach.rewardCoinId))
			end
			if ach.titleName then
				table.insert(rewardParts, `Title "{ach.titleName}"`)
			end
			row.RewardLine.Text = `Reward: {table.concat(rewardParts, " · ")}`
			row.RewardLine.TextColor3 = if isUnlocked then COLOR_EMERALD else COLOR_BRASS

			if isUnlocked and ach.titleId then
				local isEquipped = equippedTitle == ach.titleId
				if pendingTitleId == ach.titleId then
					setButtonStyle(row.ActionButton, "Working...", false, COLOR_DISABLED, COLOR_MUTED)
				elseif isEquipped then
					setButtonStyle(row.ActionButton, "Equipped", false, COLOR_EMERALD, COLOR_CREAM)
				else
					setButtonStyle(row.ActionButton, "Equip Title", true, COLOR_CYAN, COLOR_CREAM)
					local capturedTitleId = ach.titleId
					uiController.BindButton(row.ActionButton, function()
						requestEquipTitle(capturedTitleId)
					end)
				end
			else
				local cur, target = PlayerPresets.GetAchievementProgress(ach, snapshot)
				setButtonStyle(row.ActionButton, `{cur} / {target}`, false, COLOR_DISABLED, COLOR_MUTED)
			end
		end
	end
end

renderProfile = function()
	renderHeader()
	styleTab(RecordsTab, activeTab == "records")
	styleTab(DailyTab, activeTab == "daily")
	styleTab(AchievementsTab, activeTab == "achievements")

	RecordsPage.Visible = activeTab == "records"
	DailyPage.Visible = activeTab == "daily"
	AchievementsPage.Visible = activeTab == "achievements"

	if activeTab == "records" then
		renderRecordsPage()
	elseif activeTab == "daily" then
		renderDailyPage()
	else
		renderAchievementsPage()
	end
end

function PlayerUi.Init()
	if initialized then
		return
	end
	initialized = true

	ProfileWindow.Visible = false
	DailyTemplate.Visible = false
	AchievementTemplate.Visible = false

	local profileNavButton = TopNav:FindFirstChild("ProfileButton", true)
	if profileNavButton and profileNavButton:IsA("GuiButton") then
		uiController.BindButton(profileNavButton, function()
			if uiController.GetOpenWindowId() == "Windows.Profile" then
				uiController.CloseWindow("Windows.Profile")
			else
				renderProfile()
				uiController.OpenWindow("Windows.Profile")
			end
		end)
	end

	uiController.BindButton(CloseButton, function()
		uiController.CloseWindow("Windows.Profile")
	end)

	uiController.BindButton(RecordsTab, function()
		activeTab = "records"
		renderProfile()
	end)
	uiController.BindButton(DailyTab, function()
		activeTab = "daily"
		renderProfile()
	end)
	uiController.BindButton(AchievementsTab, function()
		activeTab = "achievements"
		renderProfile()
	end)
	uiController.BindButton(HideTitleButton, function()
		local current = ClientData:GetOneData(dataKey.equippedTitle)
		if typeof(current) == "string" and current ~= "" then
			requestEquipTitle("")
		end
	end)

	ProfileWindow:GetPropertyChangedSignal("Visible"):Connect(function()
		if ProfileWindow.Visible then
			local requestedTab = ProfileWindow:GetAttribute("RequestedTab")
			if requestedTab == "records" or requestedTab == "daily" or requestedTab == "achievements" then
				activeTab = requestedTab
				ProfileWindow:SetAttribute("RequestedTab", nil)
			end
			renderProfile()
		end
	end)

	ClientData:ObserveKeys({
		dataKey.level,
		dataKey.exp,
		dataKey.bestStreak,
		dataKey.lifetimeFlips,
		dataKey.lifetimeHeads,
		dataKey.lifetimeCashEarned,
		dataKey.rebirth,
		dataKey.ownedCoins,
		dataKey.ownedDeskSetups,
		dataKey.ownedChairs,
		dataKey.records,
		dataKey.achievements,
		dataKey.equippedTitle,
		dataKey.dailyClaim,
		dataKey.rebirthTree,
		"autoSummary",
	}, function()
		if pendingTitleId ~= nil then
			local current = ClientData:GetOneData(dataKey.equippedTitle)
			if current == pendingTitleId then
				pendingTitleId = nil
			end
		end
		if ProfileWindow.Visible then
			renderProfile()
		end
	end)
end

function PlayerUi.AddExp(_args)
	if initialized and ProfileWindow.Visible then
		renderHeader()
	end
end

return PlayerUi
