local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(Replicated.configs.GameConfig)
local Keys = require(Replicated.configs.Keys)
local SystemMgr = require(Replicated.Systems.SystemMgr)
local ClientData = require(Replicated.Systems.ClientData)
local Presets = require(script.Parent.Presets)
local EcoPresets = require(Replicated.Systems.EcoSystem.Presets)
local PlayerPresets = require(Replicated.Systems.PlayerSystem.Presets)
local RebirthPresets = require(Replicated.Systems.RebirthSystem.Presets)
local ScheduleModule = require(Replicated.modules.ScheduleModule)
local Util = require(Replicated.modules.Util)
local dataKey = Keys.DataKey

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local UIRuntime = PlayerGui:WaitForChild("UIRuntime")
local UIRoot = PlayerGui:WaitForChild("UIRoot")
local TopNav = UIRoot:WaitForChild("Persistent"):WaitForChild("TopNav")
local SceneFolder = UIRoot:WaitForChild("Scene")
local OverlayFolder = UIRoot:WaitForChild("Overlay")
local uiController = require(UIRuntime:WaitForChild("uiController"))

local CoinFlipSystem = SystemMgr.systems.CoinFlipSystem
local TableSeatSystem = SystemMgr.systems.TableSeatSystem
local EffectSystem = SystemMgr.systems.EffectSystem
local FirstPersonCamera =
	require(LocalPlayer:WaitForChild("PlayerScripts"):WaitForChild("Modules"):WaitForChild("FirstPersonCamera"))

local Hud = SceneFolder:WaitForChild("CoinFlipHUD")
local TopLeft = Hud:WaitForChild("TopLeft")
local CashCard = TopLeft:WaitForChild("Cash")
local StreakCard = TopLeft:WaitForChild("Streak")
local StreakStroke = StreakCard:FindFirstChildOfClass("UIStroke")
local StreakIcon = StreakCard:FindFirstChild("Icon")
local StreakTextCol = StreakCard:WaitForChild("TextCol")
local StreakLabel = StreakTextCol:WaitForChild("Label")
local CashValue = CashCard:WaitForChild("TextCol"):WaitForChild("Value")
local StreakValue = StreakTextCol:WaitForChild("Value")

local GoalBar = Hud:WaitForChild("GoalBar")
local GoalText = GoalBar:WaitForChild("GoalText")
local GoalProgressFill = GoalBar:WaitForChild("ProgressTrack"):WaitForChild("ProgressFill")
local GoalActionChip = GoalBar:WaitForChild("ActionChip")
local GoalModeChip = GoalBar:WaitForChild("ModeChip")
local ProfileWindow = UIRoot:WaitForChild("Windows"):WaitForChild("Profile")

local BottomCenter = Hud:WaitForChild("BottomCenter")
local AutoSummaryPill = BottomCenter:WaitForChild("AutoSummaryPill")
local AutoSummaryLabel = AutoSummaryPill:WaitForChild("SummaryLabel")
local ResultBanner = BottomCenter:WaitForChild("ResultBanner")
local ResultBannerStroke = ResultBanner:FindFirstChildOfClass("UIStroke")
local ResultLabel = ResultBanner:WaitForChild("ResultLabel")
local ActionRow = BottomCenter:WaitForChild("ActionRow")
local FlipButton = ActionRow:WaitForChild("FlipButton")
local FlipTitle = FlipButton:WaitForChild("Title")
local FlipKeyBadge = FlipButton:WaitForChild("InputKeyBadge")
local FlipKeyText = FlipKeyBadge:WaitForChild("KeyText")
local AutoButton = ActionRow:WaitForChild("AutoButton")
local AutoButtonLabel = AutoButton:WaitForChild("Label")
local AutoButtonStroke = AutoButton:WaitForChild("UIStroke")
local AutoGamepadHint = AutoButton:WaitForChild("GamepadHint")

local UpgradePanel = Hud:WaitForChild("UpgradePanel")
local UpgradeMap = {
	valueLevel = UpgradePanel:WaitForChild("ValueButton"),
	comboLevel = UpgradePanel:WaitForChild("ComboButton"),
	speedLevel = UpgradePanel:WaitForChild("SpeedButton"),
	biasLevel = UpgradePanel:WaitForChild("BiasButton"),
}

local GuidePrompt = OverlayFolder:WaitForChild("GuidePrompt")
local GuideMessage = GuidePrompt:WaitForChild("Message")
local GuideActionButton = GuidePrompt:WaitForChild("ActionButton")
local UnlockBanner = OverlayFolder:WaitForChild("UnlockBanner")
local UnlockBannerTitle = UnlockBanner:WaitForChild("Title")
local UnlockBannerDesc = UnlockBanner:WaitForChild("Desc")
local UnlockBannerCount = UnlockBanner:WaitForChild("Count")
local FirstMultiCoinBanner = OverlayFolder:WaitForChild("FirstMultiCoinBanner")
local FirstMultiCoinTitle = FirstMultiCoinBanner:WaitForChild("Title")
local FirstMultiCoinDesc = FirstMultiCoinBanner:WaitForChild("Desc")

local UpgradeTitles = {
	valueLevel = "Value",
	comboLevel = "Combo",
	speedLevel = "Speed",
	biasLevel = "Luck",
}

local COLOR_GOLD = Color3.fromRGB(246, 186, 56)
local COLOR_BORDER_BRASS = Color3.fromRGB(194, 146, 72)
local COLOR_BORDER_MUTED = Color3.fromRGB(108, 78, 52)
local COLOR_EMERALD = Color3.fromRGB(62, 192, 112)
local COLOR_CYAN = Color3.fromRGB(68, 194, 232)
local COLOR_CREAM = Color3.fromRGB(255, 246, 228)
local COLOR_MUTED = Color3.fromRGB(182, 162, 138)
local COLOR_COST_AFFORDABLE_BG = Color3.fromRGB(46, 174, 86)
local COLOR_COST_UNAFFORDABLE_BG = Color3.fromRGB(214, 198, 170)
local COLOR_COST_MAX_BG = Color3.fromRGB(238, 176, 44)

local FLIP_KEYBOARD_KEY = Enum.KeyCode.Space
local FLIP_GAMEPAD_KEY = Enum.KeyCode.ButtonR2
local FlipInputActionName = "COIN_FLIP_REQUEST"
local FAKE_COIN_LOOK_DURATION = 1.02
local FAKE_COIN_LOOK_RESTORE_DURATION = 0.18
local FAKE_COIN_LOOK_PITCH_LIMIT = math.rad(35)
local FAKE_COIN_LOOK_UP_PITCH_LIMIT = math.rad(18)
local FAKE_COIN_LOOK_YAW_LIMIT = math.rad(50)
local FAKE_COIN_LOOK_NECK_PITCH_WEIGHT = 0.7
local FAKE_COIN_LOOK_NECK_YAW_WEIGHT = 0.72
local FAKE_COIN_LOOK_WAIST_YAW_WEIGHT = 0.2

local CoinFlipUi = {}
local initialized = false
local flipInputBound = false
local inputActionContext = nil
local viewportSizeConnection = nil
local currentSeatId = nil
local currentFlipInterval = GameConfig.FlipACoin.BaseFlipInterval
local localFlipCooldownEndsAt = 0
local activeFlipRequestToken = 0
local awaitingFlipResponse = false
local currentFlipInProgress = false
local resultFlashToken = 0
local defaultResultTextTransparency = ResultLabel.TextTransparency
local defaultResultStrokeTransparency = ResultLabel.TextStrokeTransparency
local autoFlipEnabled = false
local autoFlipToken = 0
local autoSessionId = 0
local autoSummary = {
	active = false,
	sessionId = 0,
	flips = 0,
	cash = 0,
	startedAt = 0,
	endedAt = 0,
	hasSentRequest = false,
}
local previousAutoSummary = nil
local autoSummaryScheduleId = nil
local autoSummaryHideToken = 0
local goalBarMode = "goal"
local unlockBannerToken = 0
local firstMultiCoinBannerToken = 0
local firstMultiCoinFlipShown = false
local pendingFirstMultiCoinFlip = false
local pendingUnlockBannerCoinCount = nil
local pendingUpgradeKey = nil
local pendingUpgradeExpectedLevel = nil
local pendingUpgradeToken = 0
local flipPresentationVersion = 0
local hasReceivedLiveSeatState = false
local scheduleAutoFlipRequest
local currentGoalAction = nil
local currentRunSnapshot = {
	runData = {},
	nextCosts = {},
	derivedStats = {},
	rebirthState = nil,
	loadoutState = nil,
}
local currentOnboarding = nil
local currentGuideButton = nil
local latestRunStateVersion = 0
local initialTableLookRequested = false
local fakeCoinLookTokens = {}
local lastKnownStreak = 0
local streakFlashToken = 0
local pendingObservedMilestones = {}
local STREAK_MILESTONES = { 3, 5, 10, 20 }

local function getLiveCash(): number
	return ClientData:GetOneData(dataKey.wins) or 0
end

local function getDisplayCash(): number
	local mask = ClientData:GetOneData("flipCashMask") or 0
	return math.max(0, getLiveCash() - mask)
end

local function playSfx(soundName, options)
	if typeof(soundName) ~= "string" or soundName == "" then
		return
	end
	local payload = {
		musicName = soundName,
	}
	if typeof(options) == "table" then
		payload.isAutoFlip = options.isAutoFlip
		payload.streak = options.streak
		payload.volumeScale = options.volumeScale
		payload.playbackSpeed = options.playbackSpeed
	end
	SystemMgr.systems.MusicSystem:PlayLocalSfx(payload)
end

local function getNextStreakMilestone(streak: number): number?
	for _, threshold in ipairs(STREAK_MILESTONES) do
		if streak < threshold then
			return threshold
		end
	end
	return nil
end

local function updateStreakDisplay(
	streak: number,
	options: { streakBroken: boolean?, isBestStreak: boolean?, animate: boolean? }?
)
	local clampedStreak = math.max(math.floor(streak or 0), 0)
	local nextMilestone = getNextStreakMilestone(clampedStreak)
	StreakValue.Text = tostring(clampedStreak)

	local strokeColor = Color3.fromRGB(238, 206, 148)
	local strokeTransparency = 0.45
	local valueColor = COLOR_CREAM
	local iconTint = Color3.fromRGB(255, 255, 255)
	local labelText = "STREAK"

	if clampedStreak >= 20 then
		strokeColor = Color3.fromRGB(255, 232, 120)
		strokeTransparency = 0
		valueColor = Color3.fromRGB(255, 240, 146)
		iconTint = Color3.fromRGB(255, 236, 136)
		labelText = "ON FIRE"
	elseif clampedStreak >= 10 then
		strokeColor = Color3.fromRGB(255, 104, 48)
		strokeTransparency = 0.06
		valueColor = Color3.fromRGB(255, 208, 124)
		iconTint = Color3.fromRGB(255, 170, 96)
		labelText = `NEXT {nextMilestone}`
	elseif clampedStreak >= 5 then
		strokeColor = Color3.fromRGB(255, 146, 54)
		strokeTransparency = 0.14
		valueColor = Color3.fromRGB(255, 224, 128)
		iconTint = Color3.fromRGB(255, 210, 128)
		labelText = `NEXT {nextMilestone}`
	elseif clampedStreak >= 3 then
		strokeColor = Color3.fromRGB(255, 192, 68)
		strokeTransparency = 0.22
		valueColor = Color3.fromRGB(255, 234, 152)
		iconTint = Color3.fromRGB(255, 234, 178)
		labelText = `NEXT {nextMilestone}`
	elseif clampedStreak >= 1 then
		strokeColor = Color3.fromRGB(246, 212, 118)
		strokeTransparency = 0.34
		valueColor = Color3.fromRGB(255, 244, 206)
		labelText = `NEXT {nextMilestone}`
	end

	StreakLabel.Text = labelText
	StreakValue.TextColor3 = valueColor
	if StreakIcon and StreakIcon:IsA("ImageLabel") then
		StreakIcon.ImageColor3 = iconTint
	end

	local tipText = if nextMilestone
		then `Round streak: {clampedStreak} winning rounds in a row (next milestone: {nextMilestone}).`
		else `Round streak: {clampedStreak} winning rounds in a row (max milestone reached!).`
	uiController.SetOneLineTip(StreakCard, { text = tipText })

	streakFlashToken += 1
	local token = streakFlashToken
	if options and options.animate == true and options.streakBroken == true then
		if StreakStroke and StreakStroke:IsA("UIStroke") then
			StreakStroke.Color = Color3.fromRGB(235, 116, 94)
			StreakStroke.Transparency = 0.08
			TweenService:Create(StreakStroke, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Color = strokeColor,
				Transparency = strokeTransparency,
			}):Play()
		end
		return
	end

	if StreakStroke and StreakStroke:IsA("UIStroke") then
		StreakStroke.Color = strokeColor
		StreakStroke.Transparency = strokeTransparency
	end

	if options and options.animate == true and (clampedStreak >= 3 or options.isBestStreak == true) then
		if streakFlashToken == token then
			uiController.SetUnitJump(StreakCard, if options.isBestStreak == true then 0.07 else 0.045)
		end
	end
end

local function getReadyPrompt(): string
	return if UserInputService.TouchEnabled then "Tap FLIP" else "Click FLIP"
end

local function isGamepadInputType(inputType): boolean
	return inputType == Enum.UserInputType.Gamepad1
		or inputType == Enum.UserInputType.Gamepad2
		or inputType == Enum.UserInputType.Gamepad3
		or inputType == Enum.UserInputType.Gamepad4
		or inputType == Enum.UserInputType.Gamepad5
		or inputType == Enum.UserInputType.Gamepad6
		or inputType == Enum.UserInputType.Gamepad7
		or inputType == Enum.UserInputType.Gamepad8
end

local function isCurrentlyUsingGamepad(): boolean
	local lastInput = UserInputService:GetLastInputType()
	return isGamepadInputType(lastInput) or (UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled)
end

local function getInputTypeName(inputObject): string
	if inputObject and inputObject.UserInputType then
		return inputObject.UserInputType.Name
	end
	return UserInputService:GetLastInputType().Name
end

local function getSeatPart(seatId)
	if typeof(seatId) ~= "string" then
		return nil
	end
	local seatRecord = TableSeatSystem:GetSeatRecordByDisplayId(seatId)
	if seatRecord and seatRecord.seat then
		return seatRecord.seat
	end
	local tableModel = Workspace:FindFirstChild("CoinFlipTable")
	local seatsFolder = tableModel and tableModel:FindFirstChild("Seats")
	return seatsFolder and seatsFolder:FindFirstChild(seatId)
end

local function hideLegacySeatBillboards(seatState)
	if not seatState or not seatState.seatDisplayEntries then
		return
	end
	for _, entry in ipairs(seatState.seatDisplayEntries) do
		local seatPart = getSeatPart(entry.seatId)
		local billboard = seatPart and seatPart:FindFirstChild("SeatInfoBillboard")
		if billboard and billboard:IsA("BillboardGui") then
			billboard.Enabled = false
		end
	end
end

local TOP_LEFT_DEFAULT_POS = TopLeft.Position
local GOAL_BAR_DEFAULT_POS = GoalBar.Position

local function refreshTopSafeClearance()
	local topInset = GuiService.TopbarInset
	local rootPos = UIRoot.AbsolutePosition
	local rootSize = UIRoot.AbsoluteSize
	local rootWidth = rootSize.X
	local rootHeight = rootSize.Y
	if rootWidth <= 0 or rootHeight <= 0 then
		local camera = Workspace.CurrentCamera
		local vp = if camera
				and camera.ViewportSize.X > 0
				and camera.ViewportSize.Y > 0
			then camera.ViewportSize
			else Vector2.new(1280, 720)
		rootWidth = vp.X
		rootHeight = vp.Y
	end

	local minTopScale = if topInset.Max.Y > 0 then (topInset.Max.Y + 6) / rootHeight else TOP_LEFT_DEFAULT_POS.Y.Scale
	TopLeft.Position =
		UDim2.fromScale(TOP_LEFT_DEFAULT_POS.X.Scale, math.max(TOP_LEFT_DEFAULT_POS.Y.Scale, minTopScale))

	-- Prefer centering GoalBar at X=0.50 (aligned with Notifications.Box on phones/tablets)
	-- while clamping cleanly between the Roblox top-left CoreGui inset and TopNav.
	local navLeftPx = rootPos.X + rootWidth
	for _, child in ipairs(TopNav:GetChildren()) do
		if child:IsA("GuiButton") and child.Visible and child.AbsoluteSize.X > 0 then
			navLeftPx = math.min(navLeftPx, child.AbsolutePosition.X)
		end
	end
	local navLeftScale = (navLeftPx - rootPos.X) / rootWidth
	local goalHalfScale = if GoalBar.AbsoluteSize.X > 0 then (GoalBar.AbsoluteSize.X * 0.5) / rootWidth else 0.145
	local leftSafeScale = if topInset.Min.X > rootPos.X then (topInset.Min.X - rootPos.X) / rootWidth else 0.02
	local gapScale = 0.015
	local minCenterX = leftSafeScale + goalHalfScale + gapScale
	local maxCenterX = navLeftScale - goalHalfScale - gapScale
	local targetCenterX = if minCenterX <= maxCenterX
		then math.clamp(0.50, minCenterX, maxCenterX)
		else (minCenterX + maxCenterX) * 0.5
	GoalBar.Position = UDim2.fromScale(targetCenterX, GOAL_BAR_DEFAULT_POS.Y.Scale)
end

local function refreshFlipInputHint(canRequestFlip: boolean)
	if UserInputService.TouchEnabled then
		FlipKeyBadge.Visible = false
		FlipTitle.Position = UDim2.fromScale(0.5, 0.5)
		AutoGamepadHint.Visible = false
		return
	end

	local usingGamepad = isCurrentlyUsingGamepad()
	AutoGamepadHint.Visible = usingGamepad
	FlipKeyBadge.Visible = canRequestFlip
	FlipTitle.Position = if canRequestFlip then UDim2.fromScale(0.49, 0.48) else UDim2.fromScale(0.54, 0.48)

	if not canRequestFlip then
		return
	end

	local keyCode = if usingGamepad then FLIP_GAMEPAD_KEY else FLIP_KEYBOARD_KEY
	local image = UserInputService:GetImageForKeyCode(keyCode)
	if usingGamepad and image ~= "" then
		FlipKeyBadge.Image = image
		FlipKeyBadge.ImageTransparency = 0
		FlipKeyBadge.BackgroundTransparency = 1
		FlipKeyText.Visible = false
		local stroke = FlipKeyBadge:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Enabled = false
		end
	else
		FlipKeyBadge.Image = ""
		FlipKeyBadge.ImageTransparency = 1
		FlipKeyBadge.BackgroundTransparency = 0.1
		FlipKeyText.Visible = true
		FlipKeyText.Text = if usingGamepad then "R2" else "SPACE"
		local stroke = FlipKeyBadge:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Enabled = true
		end
	end
end

local function updateGoalBarVisibility()
	local showHud = currentSeatId ~= nil and not uiController.HasOpenWindow()
	GoalBar.Visible = showHud and GoalText.Text ~= ""
end

local function formatShortDuration(seconds: number): string
	local clamped = math.max(math.floor(seconds or 0), 0)
	local mins = math.floor(clamped / 60)
	local secs = clamped % 60
	return `{mins}:{if secs < 10 then "0" else ""}{secs}`
end

local function getDisplayAutoSummary()
	if not autoSummary.active and autoSummary.flips <= 0 and previousAutoSummary and previousAutoSummary.flips > 0 then
		return previousAutoSummary
	end
	return autoSummary
end

local function getPublishedAutoSummary()
	local source = getDisplayAutoSummary()
	return {
		active = source.active,
		sessionId = source.sessionId,
		flips = source.flips,
		cash = source.cash,
		startedAt = source.startedAt,
		endedAt = source.endedAt,
	}
end

local function publishAutoSummary()
	ClientData:ApplyPatch({
		autoSummary = getPublishedAutoSummary(),
	})
end

local function refreshAutoSummaryPill()
	local showHud = currentSeatId ~= nil and not uiController.HasOpenWindow()
	if not showHud then
		AutoSummaryPill.Visible = false
		return
	end
	if autoSummary.active then
		local elapsed = math.max(0, os.clock() - autoSummary.startedAt)
		AutoSummaryLabel.Text =
			`Auto · {autoSummary.flips} flips · {formatShortDuration(elapsed)} · +$ {Util.FormatNumber(
				autoSummary.cash,
				true
			)}`
		AutoSummaryPill.Visible = true
		return
	end
	local stoppedSummary = getDisplayAutoSummary()
	if stoppedSummary.flips > 0 and AutoSummaryPill.Visible then
		local elapsed = math.max(0, (stoppedSummary.endedAt or os.clock()) - stoppedSummary.startedAt)
		AutoSummaryLabel.Text =
			`Last Auto · {stoppedSummary.flips} flips · {formatShortDuration(elapsed)} · +$ {Util.FormatNumber(
				stoppedSummary.cash,
				true
			)}`
	else
		AutoSummaryPill.Visible = false
	end
end

local function applyGameplayVisibility(isSeated: boolean)
	local showHud = isSeated == true and not uiController.HasOpenWindow()
	local canRequestFlip = showHud and not currentFlipInProgress and not awaitingFlipResponse

	Hud.Visible = showHud
	FlipButton.Active = canRequestFlip
	AutoButton.Active = showHud
	refreshFlipInputHint(canRequestFlip)
	updateGoalBarVisibility()
	refreshAutoSummaryPill()

	if not showHud then
		UnlockBanner.Visible = false
		FirstMultiCoinBanner.Visible = false
		if not isSeated then
			currentFlipInProgress = false
		end
	end
end

local function updateAutoButtonVisual()
	AutoButtonLabel.Text = if autoFlipEnabled then "Auto: On" else "Auto: Off"
	AutoButtonLabel.TextColor3 = Color3.fromRGB(255, 252, 244)
	AutoButton.BackgroundColor3 = if autoFlipEnabled then Color3.fromRGB(42, 168, 84) else Color3.fromRGB(36, 25, 19)
	AutoButton.BackgroundTransparency = if autoFlipEnabled then 0.04 else 0.16
	if AutoButtonStroke and AutoButtonStroke:IsA("UIStroke") then
		AutoButtonStroke.Color = if autoFlipEnabled
			then Color3.fromRGB(168, 248, 192)
			else Color3.fromRGB(238, 206, 148)
		AutoButtonStroke.Transparency = if autoFlipEnabled then 0.15 else 0.35
	end
end

local function stopAutoSummarySchedule()
	if autoSummaryScheduleId ~= nil then
		ScheduleModule.CancelSchedule(autoSummaryScheduleId)
		autoSummaryScheduleId = nil
	end
end

local function showStoppedAutoSummaryPill()
	local stoppedSummary = getDisplayAutoSummary()
	if stoppedSummary.flips > 0 and currentSeatId ~= nil and not uiController.HasOpenWindow() then
		AutoSummaryPill.Visible = true
		refreshAutoSummaryPill()
		autoSummaryHideToken += 1
		local hideToken = autoSummaryHideToken
		task.delay(6, function()
			if hideToken == autoSummaryHideToken and not autoSummary.active then
				AutoSummaryPill.Visible = false
			end
		end)
	else
		AutoSummaryPill.Visible = false
	end
end

local function setAutoFlipEnabled(isEnabled: boolean)
	local shouldEnable = isEnabled == true and currentSeatId ~= nil and not uiController.HasOpenWindow()
	if autoFlipEnabled == shouldEnable then
		updateAutoButtonVisual()
		return
	end
	autoFlipEnabled = shouldEnable
	autoFlipToken += 1
	updateAutoButtonVisual()

	if shouldEnable then
		if autoSummary.sessionId > 0 and (autoSummary.flips > 0 or autoSummary.hasSentRequest) then
			previousAutoSummary = autoSummary
		end
		autoSummaryHideToken += 1
		autoSessionId += 1
		autoSummary = {
			active = true,
			sessionId = autoSessionId,
			flips = 0,
			cash = 0,
			startedAt = os.clock(),
			endedAt = 0,
			hasSentRequest = false,
		}
		publishAutoSummary()
		refreshAutoSummaryPill()
		stopAutoSummarySchedule()
		autoSummaryScheduleId = ScheduleModule.AddSchedule(1, function()
			if not autoSummary.active then
				stopAutoSummarySchedule()
				return
			end
			publishAutoSummary()
			refreshAutoSummaryPill()
		end)
	else
		stopAutoSummarySchedule()
		if autoSummary.active then
			autoSummary.active = false
			autoSummary.endedAt = os.clock()
			if autoSummary.flips > 0 then
				previousAutoSummary = nil
			end
			publishAutoSummary()
			showStoppedAutoSummaryPill()
		end
	end
end

local function updateResultText(text: string, tone: string)
	resultFlashToken += 1
	local token = resultFlashToken
	local resultColor = COLOR_CREAM
	local strokeColor = Color3.fromRGB(238, 206, 148)
	local strokeTransparency = 0.55
	local shouldJump = false

	if tone == "Heads" then
		resultColor = Color3.fromRGB(255, 228, 118)
		strokeColor = COLOR_GOLD
		strokeTransparency = 0.25
	elseif tone == "Tails" then
		resultColor = Color3.fromRGB(255, 178, 156)
		strokeColor = Color3.fromRGB(184, 110, 92)
		strokeTransparency = 0.45
	elseif tone == "Edge" then
		resultColor = Color3.fromRGB(146, 238, 255)
		strokeColor = Color3.fromRGB(118, 232, 255)
		strokeTransparency = 0.1
		shouldJump = true
	elseif tone == "Lucky" then
		resultColor = Color3.fromRGB(142, 248, 184)
		strokeColor = Color3.fromRGB(82, 232, 146)
		strokeTransparency = 0.12
		shouldJump = true
	elseif tone == "Combo" then
		resultColor = Color3.fromRGB(255, 236, 134)
		strokeColor = Color3.fromRGB(255, 198, 68)
		strokeTransparency = 0.12
		shouldJump = true
	elseif tone == "Jackpot" then
		resultColor = Color3.fromRGB(255, 246, 168)
		strokeColor = Color3.fromRGB(255, 234, 118)
		strokeTransparency = 0.04
		shouldJump = true
	end

	ResultLabel.Text = text
	ResultLabel.TextColor3 = resultColor
	ResultLabel.TextTransparency = 0.22
	ResultLabel.TextStrokeTransparency = 0.45
	if ResultBannerStroke and ResultBannerStroke:IsA("UIStroke") then
		ResultBannerStroke.Color = strokeColor
		ResultBannerStroke.Transparency = strokeTransparency
	end
	if shouldJump then
		uiController.SetUnitJump(ResultBanner, if tone == "Jackpot" then 0.06 else 0.04)
	end

	local tween =
		TweenService:Create(ResultLabel, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			TextTransparency = defaultResultTextTransparency,
			TextStrokeTransparency = defaultResultStrokeTransparency,
		})
	tween:Play()
	tween.Completed:Once(function()
		if resultFlashToken == token then
			ResultLabel.TextColor3 = resultColor
		end
	end)
end

local function showUnlockBanner(coinCount: number)
	unlockBannerToken += 1
	local token = unlockBannerToken
	if not Hud.Visible then
		pendingUnlockBannerCoinCount = coinCount
		return
	end
	-- Keep the two celebration banners mutually exclusive so they never overlap.
	firstMultiCoinBannerToken += 1
	FirstMultiCoinBanner.Visible = false
	UnlockBannerTitle.Text = "Coin Spread Unlocked!"
	UnlockBannerDesc.Text = "More coins per flip starts now."
	UnlockBannerCount.Text = `{coinCount} coins`
	UnlockBanner.Visible = true
	UnlockBanner.Position = UDim2.fromScale(0.5, 0.10)
	UnlockBanner.BackgroundTransparency = 0.04

	TweenService:Create(UnlockBanner, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5, 0.12),
	}):Play()

	task.delay(2.4, function()
		if token ~= unlockBannerToken then
			return
		end
		local tween = TweenService:Create(
			UnlockBanner,
			TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1, Position = UDim2.fromScale(0.5, 0.09) }
		)
		tween:Play()
		tween.Completed:Once(function()
			if token == unlockBannerToken then
				UnlockBanner.Visible = false
			end
		end)
	end)
end

local function showFirstMultiCoinBanner(coinCount: number)
	firstMultiCoinBannerToken += 1
	local token = firstMultiCoinBannerToken
	-- Dismiss UnlockBanner immediately if the player flips right after unlocking Coin Spread.
	unlockBannerToken += 1
	UnlockBanner.Visible = false
	FirstMultiCoinTitle.Text = "First Multi-Coin Flip!"
	FirstMultiCoinDesc.Text = `{coinCount} coins, one bigger Cash moment.`
	FirstMultiCoinBanner.Visible = true
	FirstMultiCoinBanner.Position = UDim2.fromScale(0.5, 0.10)
	FirstMultiCoinBanner.BackgroundTransparency = 0.04

	TweenService:Create(FirstMultiCoinBanner, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5, 0.12),
	}):Play()

	task.delay(2.0, function()
		if token ~= firstMultiCoinBannerToken then
			return
		end
		local tween = TweenService:Create(
			FirstMultiCoinBanner,
			TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1, Position = UDim2.fromScale(0.5, 0.09) }
		)
		tween:Play()
		tween.Completed:Once(function()
			if token == firstMultiCoinBannerToken then
				FirstMultiCoinBanner.Visible = false
			end
		end)
	end)
end

local function buildResultCopy(args, streakBroken: boolean): (string, string)
	local reward = args.reward or 0
	local rewardCopy = `+$ {Util.FormatNumber(reward, true)}`
	local audienceReward = args.tableJackpotAudienceReward or 0
	local recipientCount = args.tableJackpotRecipientCount or 0
	local tableBonusCopy = if audienceReward > 0 and recipientCount > 0
		then ` · Table +$ {Util.FormatNumber(audienceReward, true)}`
		else ""
	local coinCount = args.coinCount or 1
	local headsCount = args.headsCount or (if args.result == "Heads" then 1 else 0)
	local roundSuccess = args.roundSuccess == true or args.result == "Heads"
	local luckyReroll = args.luckyCoinReroll == true
	local isBestStreak = args.isBestStreak == true and (args.streak or 0) >= 3

	if args.edgeStand == true then
		if luckyReroll then
			return `Lucky Reroll + Edge Stand! Streak kept · {rewardCopy}`, "Edge"
		end
		return `Edge Stand! Streak kept · {rewardCopy}`, "Edge"
	end

	if args.comboKey == "jackpot" then
		local prefix = if luckyReroll then "Lucky 5/5" else "5/5"
		return `{prefix} Perfect Five! {rewardCopy}{tableBonusCopy}`, "Jackpot"
	end

	if luckyReroll then
		if coinCount <= 1 then
			if roundSuccess then
				return `Lucky Reroll -> Heads! {rewardCopy}`, "Lucky"
			end
			if reward > 0 then
				return `Lucky Reroll -> Tails · {rewardCopy}`, "Lucky"
			end
			return "Lucky Reroll -> Tails", "Lucky"
		end

		if roundSuccess then
			local comboName = args.comboName
			local comboSuffix = if comboName and comboName ~= "Heads" then `{comboName}! ` else "Heads! "
			return `Lucky Reroll! {headsCount}/{coinCount} {comboSuffix}{rewardCopy}`, "Lucky"
		end
		if reward > 0 then
			return `Lucky Reroll -> {headsCount}/{coinCount} Heads · {rewardCopy}`, "Lucky"
		end
		return `Lucky Reroll -> {headsCount}/{coinCount} Heads`, "Lucky"
	end

	if coinCount <= 1 then
		if roundSuccess then
			if isBestStreak then
				return `Heads! New Best {args.streak} · {rewardCopy}`, "Combo"
			end
			return `Heads! {rewardCopy}`, "Heads"
		end
		if streakBroken then
			if reward > 0 then
				return `Tails · Streak ended · {rewardCopy}`, "Tails"
			end
			return "Tails · Streak ended", "Tails"
		end
		if reward > 0 then
			return `Tails! {rewardCopy}`, "Tails"
		end
		return "Tails!", "Tails"
	end

	if roundSuccess then
		local comboName = args.comboName
		if args.comboKey == "perfect" then
			return `{headsCount}/{coinCount} {comboName}! {rewardCopy}`, "Combo"
		end
		if comboName and comboName ~= "Heads" then
			local tone = if (args.comboTier or 0) >= 2 or isBestStreak then "Combo" else "Heads"
			return `{headsCount}/{coinCount} {comboName}! {rewardCopy}`, tone
		end
		if isBestStreak then
			return `{headsCount}/{coinCount} Heads · New Best {args.streak}! {rewardCopy}`, "Combo"
		end
		return `{headsCount}/{coinCount} Heads! {rewardCopy}`, "Heads"
	end

	if streakBroken then
		if reward > 0 then
			return `{headsCount}/{coinCount} Heads · Streak ended · {rewardCopy}`, "Tails"
		end
		return `{headsCount}/{coinCount} Heads · Streak ended`, "Tails"
	end
	if reward > 0 then
		return `{headsCount}/{coinCount} Heads · {rewardCopy}`, "Tails"
	end
	return `{headsCount}/{coinCount} Heads`, "Tails"
end

local function getCelebrationMilestone(args)
	if args.comboMilestone and (args.comboMilestone.comboTier or 0) >= 5 then
		return args.comboMilestone
	end
	if args.comboMilestone and (args.comboMilestone.comboTier or 0) >= 4 then
		if not args.streakMilestone or args.streakMilestone.kind ~= "bestStreak" then
			return args.comboMilestone
		end
	end
	return args.streakMilestone or args.comboMilestone
end

local function requestFlip(inputSource, inputObject): boolean
	if uiController.HasOpenWindow() then
		return false
	end

	local now = os.clock()
	if awaitingFlipResponse or currentFlipInProgress or now < localFlipCooldownEndsAt then
		return false
	end

	if not currentSeatId then
		updateResultText("Waiting for seat...", "Neutral")
		return false
	end

	awaitingFlipResponse = true
	currentFlipInProgress = true
	activeFlipRequestToken += 1
	local requestToken = activeFlipRequestToken
	localFlipCooldownEndsAt = now + math.max(0.15, currentFlipInterval + 0.05)
	applyGameplayVisibility(true)
	local isAutoRequest = autoFlipEnabled
		and (inputSource == "autoFlip" or inputSource == "hudAuto" or inputSource == "inputActionAuto")
	local requestAutoSessionId = if isAutoRequest and autoSummary.active then autoSummary.sessionId else nil
	if requestAutoSessionId ~= nil then
		autoSummary.hasSentRequest = true
	end
	CoinFlipSystem.Server:RequestFlip({
		inputSource = inputSource or "hud",
		inputType = getInputTypeName(inputObject),
		isAutoFlip = isAutoRequest,
		autoSessionId = requestAutoSessionId,
	})
	updateResultText("Flipping...", "Neutral")
	playSfx("flipPress", { isAutoFlip = autoFlipEnabled })

	task.delay(0.85, function()
		if activeFlipRequestToken ~= requestToken or not awaitingFlipResponse then
			return
		end
		awaitingFlipResponse = false
		currentFlipInProgress = false
		localFlipCooldownEndsAt = math.max(localFlipCooldownEndsAt, os.clock() + 0.15)
		applyGameplayVisibility(currentSeatId ~= nil)
		updateResultText("Flip not ready.", "Neutral")
		if autoFlipEnabled and currentSeatId ~= nil and not uiController.HasOpenWindow() then
			scheduleAutoFlipRequest()
		end
	end)

	return true
end

local function clearGuideHighlight()
	if not currentGuideButton then
		return
	end
	uiController.SetGuideButton(nil)
	currentGuideButton = nil
end

local function setGuideHighlight(button)
	if currentGuideButton == button then
		return
	end
	clearGuideHighlight()
	if not button then
		return
	end
	uiController.SetGuideButton(button)
	currentGuideButton = button
end

local function setGoalTextLayout(hasActionChip: boolean, hasModeChip: boolean)
	local textWidthScale = 0.86
	if hasActionChip then
		textWidthScale = 0.515
	elseif hasModeChip then
		textWidthScale = 0.70
	end
	GoalText.Size = UDim2.fromScale(textWidthScale, 0.56)
	GoalText.TextXAlignment = Enum.TextXAlignment.Left
end

-- Update single-line GoalBar (strictly non-blocking, reflects real authoritative state)
local function refreshGoalBar()
	local cash = getDisplayCash()
	local derived = currentRunSnapshot.derivedStats or {}
	local rebirthState = currentRunSnapshot.rebirthState or ClientData:GetOneData("rebirthState") or {}
	local loadoutState = currentRunSnapshot.loadoutState or ClientData:GetOneData("loadoutState") or {}
	local stepKey = currentOnboarding and currentOnboarding.currentStep

	currentGoalAction = nil
	GoalActionChip.Visible = false
	GoalModeChip.Visible = false
	setGoalTextLayout(false, false)

	if stepKey == "firstFlip" then
		GoalText.Text = "Goal: Flip your first coin"
		GoalProgressFill.Size = UDim2.fromScale(0.08, 1)
		GoalProgressFill.BackgroundColor3 = COLOR_GOLD
		updateGoalBarVisibility()
		return
	end

	if stepKey == "buyUpgrade" then
		local targetCost = (currentOnboarding and currentOnboarding.targetUpgradeCost) or 12
		local ratio = math.clamp(cash / math.max(targetCost, 1), 0, 1)
		if ratio >= 1 then
			GoalText.Text = `Goal: Buy your first upgrade ($ {Util.FormatNumber(targetCost, true)})`
			GoalProgressFill.BackgroundColor3 = COLOR_EMERALD
		else
			GoalText.Text =
				`Next: First Upgrade ($ {Util.FormatNumber(cash, true)} / $ {Util.FormatNumber(targetCost, true)})`
			GoalProgressFill.BackgroundColor3 = COLOR_GOLD
		end
		GoalProgressFill.Size = UDim2.fromScale(math.max(ratio, 0.06), 1)
		updateGoalBarVisibility()
		return
	end

	-- Post-basic-tutorial: allow lightweight toggle between Progression/Tracked Goal and Daily Goals
	GoalModeChip.Visible = true
	GoalModeChip.Text = if goalBarMode == "daily" then "Goal" else "Daily"

	if goalBarMode == "daily" then
		local dailyClaim = ClientData:GetOneData(dataKey.dailyClaim)
		local progressMap, claimedMap = Presets.GetDisplayDailyGoals(dailyClaim, Workspace:GetServerTimeNow())
		local dailyDefs = GameConfig.FlipACoin.DailyGoals or {}
		local activeGoal = nil
		local completedCount = 0
		for _, goalCfg in ipairs(dailyDefs) do
			if claimedMap[goalCfg.id] == true then
				completedCount += 1
			elseif not activeGoal then
				activeGoal = goalCfg
			end
		end

		GoalActionChip.Text = "View"
		GoalActionChip.Visible = true
		currentGoalAction = "profileDaily"
		setGoalTextLayout(true, true)
		if activeGoal then
			local cur = math.clamp(math.floor(progressMap[activeGoal.id] or 0), 0, activeGoal.target)
			local ratio = math.clamp(cur / math.max(activeGoal.target, 1), 0, 1)
			GoalText.Text = `Daily: {activeGoal.displayName} ({cur}/{activeGoal.target})`
			GoalProgressFill.Size = UDim2.fromScale(math.max(ratio, 0.04), 1)
			GoalProgressFill.BackgroundColor3 = COLOR_GOLD
		else
			GoalText.Text = `Daily Goals: {completedCount}/{#dailyDefs} Claimed ✓`
			GoalProgressFill.Size = UDim2.fromScale(1, 1)
			GoalProgressFill.BackgroundColor3 = COLOR_EMERALD
		end
		updateGoalBarVisibility()
		return
	end

	-- Tracked Collection target replaces GoalBar until cancelled or owned
	local trackedGoal = ClientData:GetOneData(dataKey.trackedGoal)
	local trackedCategory, trackedItem = EcoPresets.ParseTrackedGoal(trackedGoal)
	if trackedCategory and trackedItem then
		local ownedMap = if trackedCategory == "coin"
			then (loadoutState.ownedCoins or ClientData:GetOneData(dataKey.ownedCoins) or {})
			elseif trackedCategory == "desk" then (loadoutState.ownedDeskSetups or ClientData:GetOneData(
				dataKey.ownedDeskSetups
			) or {})
			else (loadoutState.ownedChairs or ClientData:GetOneData(dataKey.ownedChairs) or {})
		if ownedMap[trackedItem.id] ~= true then
			GoalActionChip.Text = "View"
			GoalActionChip.Visible = true
			currentGoalAction = { kind = "collectionItem", category = trackedCategory, itemId = trackedItem.id }
			setGoalTextLayout(true, true)
			if EcoPresets.GetItemSource(trackedItem) == "achievement" then
				local ach = PlayerPresets.GetAchievementById(trackedItem.achievementId)
				local rebirthTree = ClientData:GetOneData(dataKey.rebirthTree) or {}
				local records = PlayerPresets.NormalizeRecords(ClientData:GetOneData(dataKey.records))
				local ownedCoinCount = EcoPresets.CountOwnedInCategory(
					"coin",
					loadoutState.ownedCoins or ClientData:GetOneData(dataKey.ownedCoins) or {}
				)
				local cur, target = PlayerPresets.GetAchievementProgress(ach, {
					bestStreak = ClientData:GetOneData(dataKey.bestStreak) or 0,
					currentStreak = currentRunSnapshot.runData.currentStreak or 0,
					coinSpreadLevel = rebirthTree.polishedStart or 0,
					ownedCoinCount = ownedCoinCount,
					edgeStands = records.edgeStands or 0,
					perfectFives = records.perfectFives or 0,
				})
				local ratio = math.clamp(cur / math.max(target, 1), 0, 1)
				GoalText.Text = `Track: {trackedItem.displayName} ({cur}/{target})`
				GoalProgressFill.Size = UDim2.fromScale(math.max(ratio, 0.04), 1)
				GoalProgressFill.BackgroundColor3 = COLOR_CYAN
			else
				local cost = math.max(trackedItem.cost or 0, 1)
				local ratio = math.clamp(cash / cost, 0, 1)
				if cash >= cost then
					GoalText.Text = `Ready: {trackedItem.displayName}!`
					GoalProgressFill.BackgroundColor3 = COLOR_EMERALD
				else
					GoalText.Text =
						`Track: {trackedItem.displayName} ($ {Util.FormatNumber(cash, true)}/$ {Util.FormatNumber(
							cost,
							true
						)})`
					GoalProgressFill.BackgroundColor3 = COLOR_GOLD
				end
				GoalProgressFill.Size = UDim2.fromScale(math.max(ratio, 0.04), 1)
			end
			updateGoalBarVisibility()
			return
		end
	end

	-- Default progression goals (restored cleanly when no tracked target)
	local rebirthCount = rebirthState.rebirth or ClientData:GetOneData(dataKey.rebirth) or 0
	local minCash = rebirthState.rebirthMinCash
		or (currentOnboarding and currentOnboarding.rebirthMinCash)
		or RebirthPresets.GetFlipACoinRebirthMinCash(rebirthCount)
	local pointGain = RebirthPresets.GetFlipACoinPointGain(cash, rebirthCount)
	local canRebirth = pointGain > 0
	local rebirthPoints = rebirthState.rebirthPoints or ClientData:GetOneData(dataKey.fateShards) or 0
	local coinCount = derived.coinCount or 1
	local coinSpreadCost = (currentOnboarding and currentOnboarding.coinSpreadCost) or 1

	if coinCount <= 1 and rebirthPoints >= coinSpreadCost then
		GoalText.Text = `Unlock 2 Coins/Flip ({coinSpreadCost} RP)`
		GoalProgressFill.Size = UDim2.fromScale(1, 1)
		GoalProgressFill.BackgroundColor3 = COLOR_GOLD
		GoalActionChip.Text = "Unlock"
		GoalActionChip.Visible = true
		currentGoalAction = "rebirth"
		setGoalTextLayout(true, true)
		updateGoalBarVisibility()
		return
	end

	if rebirthCount == 0 or canRebirth then
		if canRebirth then
			local hint = if coinCount <= 1 then "-> 2 Coins!" else ""
			GoalText.Text = `Rebirth Ready! +{Util.FormatNumber(pointGain, true)} RP {hint}`
			GoalProgressFill.Size = UDim2.fromScale(1, 1)
			GoalProgressFill.BackgroundColor3 = COLOR_EMERALD
			GoalActionChip.Text = "Rebirth"
			GoalActionChip.Visible = true
			currentGoalAction = "rebirth"
			setGoalTextLayout(true, true)
		else
			local ratio = math.clamp(cash / math.max(minCash, 1), 0, 1)
			local pct = math.floor(ratio * 100)
			GoalText.Text = `Next Goal: Rebirth at $ {Util.FormatNumber(minCash, true)} ({pct}%)`
			GoalProgressFill.Size = UDim2.fromScale(math.max(ratio, 0.04), 1)
			GoalProgressFill.BackgroundColor3 = COLOR_CYAN
			setGoalTextLayout(false, true)
		end
		updateGoalBarVisibility()
		return
	end

	-- After first rebirth + multi-coin unlocked: show next unowned shop Coin target (excluding achievement coins)
	local ownedCoins = loadoutState.ownedCoins or ClientData:GetOneData(dataKey.ownedCoins) or {}
	local nextCoin = nil
	for _, item in ipairs(EcoPresets.GrowthShopItems.coin or {}) do
		if EcoPresets.IsShopPurchasableItem(item) and ownedCoins[item.id] ~= true then
			nextCoin = item
			break
		end
	end
	if nextCoin then
		local ratio = math.clamp(cash / math.max(nextCoin.cost, 1), 0, 1)
		if cash >= nextCoin.cost then
			GoalText.Text = `Can Buy: {nextCoin.displayName}`
			GoalActionChip.Text = "View"
			GoalActionChip.Visible = true
			currentGoalAction = { kind = "collectionItem", category = "coin", itemId = nextCoin.id }
			setGoalTextLayout(true, true)
		else
			GoalText.Text = `Next Coin: {nextCoin.displayName} ($ {Util.FormatNumber(cash, true)}/$ {Util.FormatNumber(
				nextCoin.cost,
				true
			)})`
			setGoalTextLayout(false, true)
		end
		GoalProgressFill.Size = UDim2.fromScale(math.max(ratio, 0.04), 1)
		GoalProgressFill.BackgroundColor3 = COLOR_GOLD
	else
		GoalText.Text = `Rebirth Progress: $ {Util.FormatNumber(cash, true)} / $ {Util.FormatNumber(minCash, true)}`
		GoalProgressFill.Size = UDim2.fromScale(math.clamp(cash / math.max(minCash, 1), 0.04, 1), 1)
		GoalProgressFill.BackgroundColor3 = COLOR_CYAN
		setGoalTextLayout(false, true)
	end
	updateGoalBarVisibility()
end

-- Basic tutorial ONLY guides firstFlip & first upgrade (buyUpgrade). Never mutates v4 server milestones.
local function refreshGuide()
	refreshGoalBar()

	if not currentOnboarding or currentSeatId == nil or uiController.HasOpenWindow() then
		GuidePrompt.Visible = false
		clearGuideHighlight()
		return
	end

	local stepKey = currentOnboarding.currentStep
	GuideActionButton.Visible = false

	if stepKey == "firstFlip" then
		GuideMessage.Text = "Flip your coin! Heads pay Cash and build your Streak."
		GuidePrompt.Visible = Hud.Visible
		setGuideHighlight(FlipButton)
		return
	end

	if stepKey == "buyUpgrade" then
		local targetCost = currentOnboarding.targetUpgradeCost or 12
		local canBuy = getDisplayCash() >= targetCost
		if canBuy then
			local targetKey = currentOnboarding.targetUpgradeKey
			local targetButton = UpgradeMap[targetKey] or UpgradeMap.valueLevel
			GuideMessage.Text = "Tap Value (or any upgrade) to earn more Cash per Heads!"
			GuidePrompt.Visible = Hud.Visible
			setGuideHighlight(targetButton)
		else
			GuideMessage.Text = `Flip again to reach $ {Util.FormatNumber(targetCost, true)} for your first upgrade.`
			GuidePrompt.Visible = Hud.Visible
			setGuideHighlight(FlipButton)
		end
		return
	end

	-- Basic tutorial complete: no persistent guide prompt or forced highlight
	GuidePrompt.Visible = false
	clearGuideHighlight()
end

scheduleAutoFlipRequest = function()
	if not autoFlipEnabled then
		return
	end
	if currentSeatId == nil or uiController.HasOpenWindow() then
		setAutoFlipEnabled(false)
		return
	end

	autoFlipToken += 1
	local token = autoFlipToken
	local delaySeconds = math.max(localFlipCooldownEndsAt - os.clock(), 0.05)

	task.delay(delaySeconds, function()
		if token ~= autoFlipToken or not autoFlipEnabled then
			return
		end
		if currentSeatId == nil or uiController.HasOpenWindow() then
			setAutoFlipEnabled(false)
			return
		end
		requestFlip("autoFlip")
	end)
end

local function updateInputActionContextState()
	if inputActionContext then
		inputActionContext.Enabled = not uiController.HasOpenWindow()
	end
end

local function createInputBinding(action, name, keyCode)
	local binding = Instance.new("InputBinding")
	binding.Name = name
	binding.KeyCode = keyCode
	binding.Parent = action
end

local function bindInputActionSystem(): boolean
	local context
	local success = pcall(function()
		context = Instance.new("InputContext")
		context.Name = "CoinFlipGameplayInputContext"
		context.Priority = 2000
		context.Sink = true
		context.Parent = UIRuntime

		local flipAction = Instance.new("InputAction")
		flipAction.Name = "FlipCoin"
		flipAction.Type = Enum.InputActionType.Bool
		flipAction.Parent = context
		createInputBinding(flipAction, "KeyboardSpace", FLIP_KEYBOARD_KEY)
		createInputBinding(flipAction, "GamepadR2", FLIP_GAMEPAD_KEY)
		flipAction.Pressed:Connect(function(inputObject)
			if UserInputService:GetFocusedTextBox() then
				return
			end
			requestFlip("inputAction", inputObject)
		end)

		local autoAction = Instance.new("InputAction")
		autoAction.Name = "ToggleAutoFlip"
		autoAction.Type = Enum.InputActionType.Bool
		autoAction.Parent = context
		createInputBinding(autoAction, "GamepadY", Enum.KeyCode.ButtonY)
		autoAction.Pressed:Connect(function(inputObject)
			if UserInputService:GetFocusedTextBox() or currentSeatId == nil then
				return
			end
			CoinFlipSystem.Server:ReportInputAction({
				action = "ToggleAutoFlip",
				source = "inputAction",
				inputType = getInputTypeName(inputObject),
				enabled = not autoFlipEnabled,
			})
			setAutoFlipEnabled(not autoFlipEnabled)
			if autoFlipEnabled then
				local didRequestFlip = requestFlip("inputActionAuto", inputObject)
				if not didRequestFlip and not currentFlipInProgress then
					scheduleAutoFlipRequest()
				end
			end
		end)
	end)
	if not success then
		if context then
			context:Destroy()
		end
		return false
	end

	inputActionContext = context
	updateInputActionContextState()
	return true
end

local function bindFlipInput()
	if flipInputBound then
		return
	end
	flipInputBound = true
	if bindInputActionSystem() then
		return
	end

	ContextActionService:BindActionAtPriority(FlipInputActionName, function(_, inputState)
		if inputState ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() then
			return Enum.ContextActionResult.Pass
		end
		requestFlip("contextAction")
		return Enum.ContextActionResult.Sink
	end, false, 3, FLIP_KEYBOARD_KEY, FLIP_GAMEPAD_KEY)
end

local function updateTableOverview(seatState)
	hideLegacySeatBillboards(seatState)
	if seatState and seatState.seatDisplayEntries then
		local occupiedSeats = {}
		for _, entry in ipairs(seatState.seatDisplayEntries) do
			if entry.isOccupied and typeof(entry.seatId) == "string" then
				occupiedSeats[entry.seatId] = true
			end
		end
		for seatId in pairs(pendingObservedMilestones) do
			if not occupiedSeats[seatId] then
				pendingObservedMilestones[seatId] = nil
			end
		end
		EffectSystem:RefreshPersistentSeatCoins(nil, nil, {
			seatDisplayEntries = seatState.seatDisplayEntries,
		})
	end
end

local function requestInitialTableLookIfNeeded(isSeated: boolean)
	if initialTableLookRequested or not isSeated then
		return
	end
	initialTableLookRequested = true
	FirstPersonCamera.RequestInitialTableLook()
end

local function buildUpgradeEffectAndTip(upgradeKey: string, runData, derivedStats, isMaxed: boolean): (string, string)
	local currentLevel = runData[upgradeKey] or 0
	local nextRunData = table.clone(runData)
	nextRunData[upgradeKey] = currentLevel + 1
	local bonusStats = {
		coinMultiplier = derivedStats.coinMultiplier or 1,
		luckBonus = derivedStats.luckBonus or 0,
		flipIntervalMultiplier = 1,
	}

	if upgradeKey == "valueLevel" then
		local currCash = math.round(
			GameConfig.FlipACoin.BaseReward * Presets.GetValueMultiplier(runData) * bonusStats.coinMultiplier
		)
		if isMaxed then
			return `$ {Util.FormatNumber(currCash, true)}/Heads`,
				`Value MAX: $ {Util.FormatNumber(currCash, true)} base Cash per Heads.`
		end
		local nextCash = math.round(
			GameConfig.FlipACoin.BaseReward * Presets.GetValueMultiplier(nextRunData) * bonusStats.coinMultiplier
		)
		return `$ {Util.FormatNumber(currCash, true)}/Heads`,
			`More Cash per Heads: $ {Util.FormatNumber(currCash, true)} -> $ {Util.FormatNumber(nextCash, true)}`
	end

	if upgradeKey == "comboLevel" then
		local currPct = math.round(Presets.GetComboStep(runData) * 100)
		if isMaxed then
			return `+{currPct}%/streak`, `Combo MAX: +{currPct}% Cash bonus per streak step.`
		end
		local nextPct = math.round(Presets.GetComboStep(nextRunData) * 100)
		return `+{currPct}%/streak`, `Bigger streak bonus: +{currPct}% -> +{nextPct}% per streak step`
	end

	if upgradeKey == "speedLevel" then
		local currInterval = derivedStats.flipInterval or Presets.GetFlipInterval(runData, bonusStats)
		local currText = `{math.round(currInterval * 100) / 100}s`
		if isMaxed then
			return `{currText} flip`, `Speed MAX: {currText} between flips.`
		end
		-- Derive next interval proportionally from current authoritative flipInterval without guessing hidden multipliers
		local nextInterval =
			math.max(GameConfig.FlipACoin.MinFlipInterval, currInterval * GameConfig.FlipACoin.SpeedDecay)
		local nextText = `{math.round(nextInterval * 100) / 100}s`
		return `{currText} flip`, `Flip sooner: {currText} -> {nextText} per flip`
	end

	-- biasLevel ("Luck") — explicitly distinguish visible base Heads chance vs settlement bonus traits
	local currChance = derivedStats.headsChance or Presets.GetHeadsChance(runData, bonusStats)
	local currPct = math.round(currChance * 1000) / 10
	if isMaxed then
		return `{currPct}% Heads`, `Luck MAX: {currPct}% visible base Heads chance (before coin traits).`
	end
	local nextChance = math.min(GameConfig.FlipACoin.MaxHeadsChance, currChance + GameConfig.FlipACoin.BiasStep)
	local nextPct = math.round(nextChance * 1000) / 10
	return `{currPct}% Heads`, `Visible base Heads chance: {currPct}% -> {nextPct}% (before coin traits)`
end

local function updateUpgradeCard(upgradeKey: string, button: TextButton, cash: number, runData, derivedStats, cost)
	local level = runData[upgradeKey] or 0
	local isMaxed = cost == nil
	local affordable = not isMaxed and cash >= cost
	local isPending = pendingUpgradeKey == upgradeKey
	local effectText, tipText = buildUpgradeEffectAndTip(upgradeKey, runData, derivedStats, isMaxed)

	button.TopRow.Title.Text = UpgradeTitles[upgradeKey]
	button.TopRow.Level.Text = `Lv.{level}`
	button.Effect.Text = effectText

	local costPill = button.CostPill
	local costLabel = costPill.Cost
	local cardStroke = button:FindFirstChild("CardStroke")

	if isMaxed then
		costLabel.Text = "MAX"
		costLabel.TextColor3 = Color3.fromRGB(54, 34, 20)
		costPill.BackgroundColor3 = COLOR_COST_MAX_BG
		if cardStroke and cardStroke:IsA("UIStroke") then
			cardStroke.Color = COLOR_GOLD
			cardStroke.Transparency = 0.1
		end
		button.Active = false
	elseif isPending then
		costLabel.Text = "..."
		costLabel.TextColor3 = Color3.fromRGB(92, 68, 44)
		costPill.BackgroundColor3 = COLOR_COST_UNAFFORDABLE_BG
		button.Active = false
	elseif affordable then
		costLabel.Text = `$ {Util.FormatNumber(cost, true)}`
		costLabel.TextColor3 = Color3.fromRGB(255, 252, 244)
		costPill.BackgroundColor3 = COLOR_COST_AFFORDABLE_BG
		if cardStroke and cardStroke:IsA("UIStroke") then
			cardStroke.Color = Color3.fromRGB(244, 186, 56)
			cardStroke.Transparency = 0
		end
		button.Active = true
	else
		costLabel.Text = `$ {Util.FormatNumber(cost, true)}`
		costLabel.TextColor3 = Color3.fromRGB(112, 82, 54)
		costPill.BackgroundColor3 = COLOR_COST_UNAFFORDABLE_BG
		if cardStroke and cardStroke:IsA("UIStroke") then
			cardStroke.Color = Color3.fromRGB(218, 194, 154)
			cardStroke.Transparency = 0
		end
		button.Active = false
	end

	uiController.SetOneLineTip(button, { text = tipText })
end

local function showUpgradePurchasedFeedback(upgradeKey, previousSnapshot, currentSnapshot)
	local button = UpgradeMap[upgradeKey]
	if not button then
		return
	end
	local detail = `Lv.{previousSnapshot.runData[upgradeKey] or 0} -> Lv.{currentSnapshot.runData[upgradeKey] or 0}`
	if upgradeKey == "valueLevel" then
		local prevVal = math.round(
			GameConfig.FlipACoin.BaseReward
				* (previousSnapshot.derivedStats.valueMultiplier or 1)
				* (previousSnapshot.derivedStats.coinMultiplier or 1)
		)
		local nextVal = math.round(
			GameConfig.FlipACoin.BaseReward
				* (currentSnapshot.derivedStats.valueMultiplier or 1)
				* (currentSnapshot.derivedStats.coinMultiplier or 1)
		)
		detail = `$ {Util.FormatNumber(prevVal, true)} -> $ {Util.FormatNumber(nextVal, true)} / Heads`
	elseif upgradeKey == "comboLevel" then
		detail = `+{math.round((previousSnapshot.derivedStats.comboStep or 0) * 100)}% -> +{math.round(
			(currentSnapshot.derivedStats.comboStep or 0) * 100
		)}% / streak`
	elseif upgradeKey == "speedLevel" then
		detail = `{math.round((previousSnapshot.derivedStats.flipInterval or 0) * 100) / 100}s -> {math.round(
			(currentSnapshot.derivedStats.flipInterval or 0) * 100
		) / 100}s`
	elseif upgradeKey == "biasLevel" then
		detail = `{math.round((previousSnapshot.derivedStats.headsChance or 0) * 1000) / 10}% -> {math.round(
			(currentSnapshot.derivedStats.headsChance or 0) * 1000
		) / 10}% Heads`
	end

	uiController.SetUnitJump(button, 0.06)
	updateResultText(`{UpgradeTitles[upgradeKey]} upgraded: {detail}`, "Heads")
end

local function setVisible(isSeated: boolean, skipGuideRefresh: boolean?)
	applyGameplayVisibility(isSeated)
	if not isSeated then
		setAutoFlipEnabled(false)
		currentFlipInProgress = false
		updateResultText("Waiting for seat assignment...", "Neutral")
	end
	if not skipGuideRefresh then
		refreshGuide()
	end
end

local function refreshCashAndUpgradeDisplays()
	local displayCash = getDisplayCash()
	CashValue.Text = `$ {Util.FormatNumber(displayCash, true)}`
	if currentRunSnapshot.runData.valueLevel == nil then
		return
	end
	for upgradeKey, button in pairs(UpgradeMap) do
		updateUpgradeCard(
			upgradeKey,
			button,
			displayCash,
			currentRunSnapshot.runData,
			currentRunSnapshot.derivedStats,
			currentRunSnapshot.nextCosts[upgradeKey]
		)
	end
end

function CoinFlipUi.Init()
	if initialized then
		return
	end
	initialized = true

	setVisible(false)
	updateAutoButtonVisual()
	GuidePrompt.Visible = false
	UnlockBanner.Visible = false
	FirstMultiCoinBanner.Visible = false
	local topLayoutRefreshQueued = false
	local function scheduleTopLayoutRefresh()
		if topLayoutRefreshQueued then
			return
		end
		topLayoutRefreshQueued = true
		task.defer(function()
			topLayoutRefreshQueued = false
			refreshTopSafeClearance()
		end)
	end
	scheduleTopLayoutRefresh()

	local function bindViewport()
		if viewportSizeConnection then
			viewportSizeConnection:Disconnect()
			viewportSizeConnection = nil
		end
		local camera = Workspace.CurrentCamera
		if camera then
			viewportSizeConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(scheduleTopLayoutRefresh)
		end
	end
	bindViewport()
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(scheduleTopLayoutRefresh)
	UIRoot:GetPropertyChangedSignal("AbsoluteSize"):Connect(scheduleTopLayoutRefresh)
	TopNav.ChildAdded:Connect(scheduleTopLayoutRefresh)
	TopNav.ChildRemoved:Connect(scheduleTopLayoutRefresh)
	local moreButton = TopNav:FindFirstChild("MoreButton")
	if moreButton and moreButton:IsA("GuiObject") then
		moreButton:GetPropertyChangedSignal("Visible"):Connect(scheduleTopLayoutRefresh)
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		bindViewport()
		scheduleTopLayoutRefresh()
	end)

	uiController.OnWindowStateChanged(function(hasOpenWindow)
		if hasOpenWindow then
			-- Stop Auto when any window opens; never auto-resume on close.
			setAutoFlipEnabled(false)
		end
		updateInputActionContextState()
		applyGameplayVisibility(currentSeatId ~= nil)
		if not hasOpenWindow and pendingUnlockBannerCoinCount then
			local coinCount = pendingUnlockBannerCoinCount
			pendingUnlockBannerCoinCount = nil
			showUnlockBanner(coinCount)
		end
		refreshGuide()
	end)

	ClientData:ObserveKeys({
		dataKey.wins,
		dataKey.trackedGoal,
		dataKey.dailyClaim,
		dataKey.achievements,
		dataKey.bestStreak,
		dataKey.rebirthTree,
	}, function(_, isInitial)
		if initialized and not isInitial then
			refreshCashAndUpgradeDisplays()
			refreshGuide()
		end
	end)

	UserInputService.LastInputTypeChanged:Connect(function()
		applyGameplayVisibility(currentSeatId ~= nil)
	end)
	UserInputService.GamepadConnected:Connect(function()
		applyGameplayVisibility(currentSeatId ~= nil)
	end)
	UserInputService.GamepadDisconnected:Connect(function()
		applyGameplayVisibility(currentSeatId ~= nil)
	end)

	bindFlipInput()

	uiController.BindButton(FlipButton, function()
		requestFlip("hudButton")
	end)

	uiController.BindButton(AutoButton, function()
		CoinFlipSystem.Server:ReportInputAction({
			action = "ToggleAutoFlip",
			source = "hudAuto",
			inputType = getInputTypeName(),
			enabled = not autoFlipEnabled,
		})
		setAutoFlipEnabled(not autoFlipEnabled)
		if autoFlipEnabled then
			local didRequestFlip = requestFlip("hudAuto")
			if not didRequestFlip and not currentFlipInProgress then
				scheduleAutoFlipRequest()
			end
		end
	end)

	uiController.BindButton(GoalActionChip, function()
		if currentGoalAction == "rebirth" then
			SystemMgr.systems.RebirthSystem:OpenGuideRebirth()
		elseif currentGoalAction == "profileDaily" then
			ProfileWindow:SetAttribute("RequestedTab", "daily")
			uiController.OpenWindow("Windows.Profile")
		elseif typeof(currentGoalAction) == "table" and currentGoalAction.kind == "collectionItem" then
			SystemMgr.systems.EcoSystem:OpenGuideShopItem({
				category = currentGoalAction.category or "coin",
				itemId = currentGoalAction.itemId,
			})
		end
	end)

	uiController.BindButton(GoalModeChip, function()
		goalBarMode = if goalBarMode == "daily" then "goal" else "daily"
		refreshGoalBar()
	end)

	uiController.SetOneLineTip(StreakCard, {
		text = "Round streak: successful flips in a row.",
	})

	for upgradeKey, button in pairs(UpgradeMap) do
		local capturedKey = upgradeKey
		button.Selectable = true
		uiController.BindButton(button, function()
			if pendingUpgradeKey ~= nil then
				return
			end
			local cost = currentRunSnapshot.nextCosts[capturedKey]
			local liveCash = getDisplayCash()
			if cost == nil or liveCash < cost then
				return
			end
			local expectedLevel = currentRunSnapshot.runData[capturedKey] or 0
			pendingUpgradeKey = capturedKey
			pendingUpgradeExpectedLevel = expectedLevel
			pendingUpgradeToken += 1
			local token = pendingUpgradeToken
			updateUpgradeCard(
				capturedKey,
				button,
				liveCash,
				currentRunSnapshot.runData or {},
				currentRunSnapshot.derivedStats or {},
				cost
			)
			CoinFlipSystem.Server:BuyUpgrade({
				upgradeType = capturedKey,
				expectedLevel = expectedLevel,
			})
			task.delay(1.5, function()
				if pendingUpgradeToken == token and pendingUpgradeKey == capturedKey then
					pendingUpgradeKey = nil
					pendingUpgradeExpectedLevel = nil
					refreshCashAndUpgradeDisplays()
					refreshGuide()
				end
			end)
		end)
	end
end

local function applyRunStateSnapshot(args, options)
	local stateVersion = args.stateVersion
	if typeof(stateVersion) == "number" then
		if stateVersion <= latestRunStateVersion then
			return false
		end
		latestRunStateVersion = stateVersion
	end

	local incomingRunData = args.runData or {}
	local rebirthChanged = args.rebirthState
		and currentRunSnapshot.rebirthState
		and args.rebirthState.rebirth ~= currentRunSnapshot.rebirthState.rebirth
	if rebirthChanged then
		-- Invalidate any in-flight coin reveal from the previous run so old reward masks never bleed into the new run.
		flipPresentationVersion += 1
		ClientData:ApplyPatch({
			flipCashMask = 0,
		})
		currentFlipInProgress = false
		lastKnownStreak = 0
		setAutoFlipEnabled(false)
		if currentSeatId then
			EffectSystem:CancelSeatVisual(nil, nil, {
				seatId = currentSeatId,
				hide = false,
			})
		end
		updateResultText(getReadyPrompt(), "Neutral")
	end

	if pendingUpgradeKey ~= nil then
		local updatedLevel = incomingRunData[pendingUpgradeKey]
		if
			args.upgradePurchased == pendingUpgradeKey
			or (typeof(updatedLevel) == "number" and updatedLevel ~= pendingUpgradeExpectedLevel)
			or rebirthChanged
		then
			pendingUpgradeKey = nil
			pendingUpgradeExpectedLevel = nil
		end
	end

	local seatState = args.seatState or {}
	local payloadIsSeated = seatState.isSeated == true or seatState.seatId ~= nil
	if payloadIsSeated then
		currentSeatId = seatState.seatId
	elseif currentSeatId then
		seatState = table.clone(seatState)
		seatState.seatId = currentSeatId
		seatState.isSeated = true
	end
	local isSeated = currentSeatId ~= nil
	currentFlipInterval = (args.derivedStats and args.derivedStats.flipInterval) or currentFlipInterval
	local cash = args.cash or args.wins or getLiveCash()
	local previousRunSnapshot = currentRunSnapshot
	local previousCoinCount = previousRunSnapshot.derivedStats.coinCount or 1
	currentRunSnapshot = {
		runData = incomingRunData,
		nextCosts = args.nextCosts or {},
		derivedStats = args.derivedStats or {},
		rebirthState = args.rebirthState or previousRunSnapshot.rebirthState,
		loadoutState = args.loadoutState or previousRunSnapshot.loadoutState,
	}

	if options and options.delayCashReveal then
		local cashMask = math.max(options.delayCashReveal, 0)
		-- CoinFlipSystem/init.lua patches all non-wins fields at the version-gated boundary;
		-- FlipResolved patches wins and flipCashMask atomically here to mask reward across all UI until landing.
		ClientData:ApplyPatch({
			[dataKey.wins] = cash,
			flipCashMask = cashMask,
		})
	end

	if not (options and options.deferVisualReveal) then
		local streakNow = currentRunSnapshot.runData.currentStreak or 0
		lastKnownStreak = streakNow
		updateStreakDisplay(streakNow)
	end
	refreshCashAndUpgradeDisplays()

	if args.upgradePurchased then
		showUpgradePurchasedFeedback(args.upgradePurchased, previousRunSnapshot, currentRunSnapshot)
	end

	currentOnboarding = args.onboarding
	setVisible(isSeated, true)
	if not (options and options.skipSeatBroadcast) and not hasReceivedLiveSeatState then
		updateTableOverview(seatState)
	end
	requestInitialTableLookIfNeeded(isSeated)
	refreshGuide()

	if isSeated and ResultLabel.Text == "Waiting for seat assignment..." then
		updateResultText(getReadyPrompt(), "Neutral")
	end

	local coinCount = currentRunSnapshot.derivedStats.coinCount or 1
	if args.rebirthUpgradePurchased == "polishedStart" and coinCount > previousCoinCount then
		pendingFirstMultiCoinFlip = firstMultiCoinFlipShown ~= true and previousCoinCount <= 1
		updateResultText(`Coin Spread unlocked {coinCount} coins per flip.`, "Heads")
		showUnlockBanner(coinCount)
	end

	return true
end

function CoinFlipUi.SyncRunState(args)
	return applyRunStateSnapshot(args, nil)
end

function CoinFlipUi.FlipResolved(args)
	awaitingFlipResponse = false
	currentFlipInProgress = true
	flipPresentationVersion += 1
	local flipVersion = flipPresentationVersion
	local previousStreak = lastKnownStreak
	local newStreak = (args.runData and args.runData.currentStreak) or args.streak or 0
	local streakBroken = previousStreak >= 2 and newStreak == 0 and args.edgeStand ~= true
	local isAutoSnapshot = autoFlipEnabled
	-- Accumulate Auto Summary strictly from server-confirmed Auto flips matching their originating Auto session.
	-- Retains the sessionId across stop/window-open so an already in-flight Auto flip is not dropped, while
	-- isolating it into previousAutoSummary if a new Auto session started before the old response returned.
	-- Uses only outcome.reward (excludes manual clicks, spending, top-ups, daily rewards, table bonuses, and rebirth).
	if args.isAutoFlip == true and typeof(args.autoSessionId) == "number" then
		local rewardCash = math.max(0, args.reward or 0)
		if args.autoSessionId == autoSummary.sessionId then
			autoSummary.flips += 1
			autoSummary.cash += rewardCash
			if not autoSummary.active then
				autoSummary.endedAt = math.max(autoSummary.endedAt or 0, os.clock())
			end
			previousAutoSummary = nil
			publishAutoSummary()
			if autoSummary.active then
				refreshAutoSummaryPill()
			else
				showStoppedAutoSummaryPill()
			end
		elseif previousAutoSummary ~= nil and args.autoSessionId == previousAutoSummary.sessionId then
			previousAutoSummary.flips += 1
			previousAutoSummary.cash += rewardCash
			previousAutoSummary.endedAt = math.max(previousAutoSummary.endedAt or 0, os.clock())
			publishAutoSummary()
			if not autoSummary.active and autoSummary.flips <= 0 then
				showStoppedAutoSummaryPill()
			end
		end
	end
	-- Apply authoritative server state immediately so mid-flight bonuses (e.g. Table Bonus)
	-- are never overwritten by a stale pre-animation snapshot when the coin lands.
	-- Mask both the flip reward and any daily goal reward earned on this flip until landing.
	local totalFlipReward = math.max(args.reward or 0, 0) + math.max(args.dailyGoalReward or 0, 0)
	applyRunStateSnapshot(args, {
		delayCashReveal = totalFlipReward,
		deferVisualReveal = true,
		skipSeatBroadcast = true,
	})
	local isFirstMultiCoinFlip = args.coinCount and args.coinCount > 1 and pendingFirstMultiCoinFlip == true
	if isFirstMultiCoinFlip then
		pendingFirstMultiCoinFlip = false
		firstMultiCoinFlipShown = true
		showFirstMultiCoinBanner(args.coinCount)
	end

	local revealed = false
	local function revealFlipOutcome()
		if revealed or flipVersion ~= flipPresentationVersion then
			return
		end
		revealed = true
		currentFlipInProgress = false
		ClientData:ApplyPatch({
			flipCashMask = 0,
		})
		lastKnownStreak = newStreak
		updateStreakDisplay(newStreak, {
			streakBroken = streakBroken,
			isBestStreak = args.isBestStreak == true,
			animate = true,
		})
		refreshCashAndUpgradeDisplays()
		applyGameplayVisibility(currentSeatId ~= nil)
		refreshGuide()

		local resultCopy, resultTone = buildResultCopy(args, streakBroken)
		updateResultText(resultCopy, resultTone)
		if (args.reward or 0) > 0 then
			playSfx("cashReward", { isAutoFlip = isAutoSnapshot })
		end

		local seatId = args.seatState and args.seatState.seatId
		if args.comboKey == "jackpot" then
			EffectSystem:PlayTableBonusCelebration(nil, nil, {
				seatId = seatId,
			})
		end
		if isFirstMultiCoinFlip then
			EffectSystem:PlayStreakMilestone(nil, nil, {
				seatId = seatId,
				vfx = "multiCoinReveal",
				sfx = "streak3",
				isAutoFlip = isAutoSnapshot,
				lifeTime = 2.2,
				cameraShake = {
					duration = 0.22,
					amplitude = 0.08,
					frequency = 16,
					rotation = 0.35,
					fadeOut = true,
				},
			})
		end
		local celebrationMilestone = getCelebrationMilestone(args)
		if celebrationMilestone then
			celebrationMilestone = table.clone(celebrationMilestone)
			celebrationMilestone.isAutoFlip = isAutoSnapshot
			EffectSystem:PlayStreakMilestone(nil, nil, celebrationMilestone)
		end
		scheduleAutoFlipRequest()
	end

	-- Safety recovery guard so an interrupted visual can never stall manual or Auto flips.
	task.delay(2.2, function()
		if not revealed and flipVersion == flipPresentationVersion then
			revealFlipOutcome()
		end
	end)

	EffectSystem:PlayCoinFlipVisual(nil, nil, {
		seatId = args.seatState and args.seatState.seatId,
		result = args.result,
		coinCount = args.coinCount,
		coinResults = args.coinResults,
		edgeStand = args.edgeStand,
		edgeStandCoinIndex = args.edgeStandCoinIndex,
		luckyCoinReroll = args.luckyCoinReroll,
		luckyCoinRerollCoinIndex = args.luckyCoinRerollCoinIndex,
		luckyCoinRerollResult = args.luckyCoinRerollResult,
		coinId = args.equippedCoin or (args.loadoutState and args.loadoutState.equippedCoin),
		shouldFollowCamera = not autoFlipEnabled,
		visualOptions = {
			isObserved = false,
			isAutoFlip = isAutoSnapshot,
			streak = newStreak,
			streakBroken = streakBroken,
		},
		landedCallback = revealFlipOutcome,
	})
end

function CoinFlipUi.SeatStateChanged(args)
	hasReceivedLiveSeatState = true
	local previousSeatId = currentSeatId
	local isSeated = args and args.seatState and args.seatState.isSeated == true
	currentSeatId = if isSeated then args.seatState.seatId else nil
	if not isSeated then
		flipPresentationVersion += 1
		ClientData:ApplyPatch({
			flipCashMask = 0,
		})
		localFlipCooldownEndsAt = 0
		awaitingFlipResponse = false
		currentFlipInProgress = false
		setAutoFlipEnabled(false)
		if previousSeatId then
			EffectSystem:CancelSeatVisual(nil, nil, {
				seatId = previousSeatId,
				hide = true,
			})
		end
	end
	setVisible(isSeated, true)
	updateTableOverview(args and args.seatState)
	requestInitialTableLookIfNeeded(isSeated)
	refreshGuide()
	if isSeated and ResultLabel.Text == "Waiting for seat assignment..." then
		updateResultText(getReadyPrompt(), "Neutral")
	end
end

function CoinFlipUi.UpdateOnboarding(onboarding)
	currentOnboarding = onboarding
	refreshGuide()
end

local function findFakeActorModel(fakeId)
	local tableModel = Workspace:FindFirstChild("CoinFlipTable")
	local assetsFolder = tableModel and tableModel:FindFirstChild("Assets")
	local runtimeFolder = assetsFolder and assetsFolder:FindFirstChild("FakePlayersRuntime")
	local model = runtimeFolder and runtimeFolder:FindFirstChild(fakeId)
	if model and model:IsA("Model") then
		return model
	end
	model = Workspace:FindFirstChild(fakeId, true)
	if model and model:IsA("Model") then
		return model
	end
	return nil
end

local function getFakeHeadPoseMotor(model, motorName)
	for _, descendant in ipairs(model:GetDescendants()) do
		if
			descendant.Name == motorName
			and (descendant:IsA("Motor6D") or descendant.ClassName == "AnimationConstraint")
		then
			return descendant
		end
	end
	return nil
end

local function getFakeHeadPoseJointBase(joint)
	if joint.ClassName == "AnimationConstraint" then
		return joint.Transform
	end
	return joint.C0
end

local function setFakeHeadPoseJoint(joint, baseCFrame, offsetCFrame)
	if joint.ClassName == "AnimationConstraint" then
		joint.Transform = baseCFrame * offsetCFrame
	else
		joint.C0 = baseCFrame * offsetCFrame
	end
end

local function restoreFakeCoinLookMotor(joint, baseCFrame)
	if not joint or not joint.Parent then
		return
	end
	local propertyName = if joint.ClassName == "AnimationConstraint" then "Transform" else "C0"
	TweenService:Create(joint, TweenInfo.new(FAKE_COIN_LOOK_RESTORE_DURATION, Enum.EasingStyle.Quad), {
		[propertyName] = baseCFrame,
	}):Play()
end

local function playFakeActorCoinLook(fakeId, focusPart)
	if typeof(fakeId) ~= "string" or not focusPart or not focusPart:IsA("BasePart") then
		return
	end
	local model = findFakeActorModel(fakeId)
	local root = model and model:FindFirstChild("HumanoidRootPart")
	if not model or not root or not root:IsA("BasePart") then
		return
	end
	local neck = getFakeHeadPoseMotor(model, "Neck")
	if not neck then
		return
	end
	local waist = getFakeHeadPoseMotor(model, "Waist")
	local neckBaseC0 = getFakeHeadPoseJointBase(neck)
	local waistBaseC0 = if waist then getFakeHeadPoseJointBase(waist) else nil
	local token = (fakeCoinLookTokens[fakeId] or 0) + 1
	fakeCoinLookTokens[fakeId] = token
	local startedAt = os.clock()
	local connection

	connection = RunService.RenderStepped:Connect(function()
		if fakeCoinLookTokens[fakeId] ~= token then
			connection:Disconnect()
			return
		end
		if not model:IsDescendantOf(Workspace) or not focusPart:IsDescendantOf(Workspace) then
			fakeCoinLookTokens[fakeId] = nil
			connection:Disconnect()
			restoreFakeCoinLookMotor(neck, neckBaseC0)
			if waist and waistBaseC0 then
				restoreFakeCoinLookMotor(waist, waistBaseC0)
			end
			return
		end

		local alpha = (os.clock() - startedAt) / FAKE_COIN_LOOK_DURATION
		if alpha >= 1 then
			fakeCoinLookTokens[fakeId] = nil
			connection:Disconnect()
			restoreFakeCoinLookMotor(neck, neckBaseC0)
			if waist and waistBaseC0 then
				restoreFakeCoinLookMotor(waist, waistBaseC0)
			end
			return
		end

		local target = root.CFrame:PointToObjectSpace(focusPart.Position)
		local horizontalMagnitude = math.max(Vector2.new(target.X, target.Z).Magnitude, 0.1)
		local pitch = math.clamp(
			math.atan2(target.Y, horizontalMagnitude),
			-FAKE_COIN_LOOK_PITCH_LIMIT,
			FAKE_COIN_LOOK_UP_PITCH_LIMIT
		)
		local yaw = math.clamp(math.atan2(-target.X, -target.Z), -FAKE_COIN_LOOK_YAW_LIMIT, FAKE_COIN_LOOK_YAW_LIMIT)
		local blend = math.clamp(alpha / 0.12, 0, 1)

		setFakeHeadPoseJoint(
			neck,
			neckBaseC0,
			CFrame.Angles(
				pitch * FAKE_COIN_LOOK_NECK_PITCH_WEIGHT * blend,
				yaw * FAKE_COIN_LOOK_NECK_YAW_WEIGHT * blend,
				0
			)
		)
		if waist and waistBaseC0 then
			setFakeHeadPoseJoint(waist, waistBaseC0, CFrame.Angles(0, yaw * FAKE_COIN_LOOK_WAIST_YAW_WEIGHT * blend, 0))
		end
	end)
end

local function flushPendingObservedMilestone(seatId)
	if typeof(seatId) ~= "string" then
		return
	end
	local pending = pendingObservedMilestones[seatId]
	if not pending then
		return
	end
	pendingObservedMilestones[seatId] = nil
	EffectSystem:PlayStreakMilestone(nil, nil, pending)
end

function CoinFlipUi.ObservedFlip(args)
	if args.userId == LocalPlayer.UserId then
		return
	end
	local seatId = args.seatId
	-- Flush any unplayed milestone from a rapid previous flip (e.g. max-speed Lucky Reroll / Edge Stand)
	-- before the new ObservedFlip preempts the previous seat visual.
	flushPendingObservedMilestone(seatId)

	local celebrationMilestone = getCelebrationMilestone(args)
	if celebrationMilestone and typeof(seatId) == "string" then
		local observedMilestone = table.clone(celebrationMilestone)
		observedMilestone.suppressSfx = true
		observedMilestone.suppressCameraShake = true
		pendingObservedMilestones[seatId] = observedMilestone
	end

	local visual = EffectSystem:PlayCoinFlipVisual(nil, nil, {
		seatId = seatId,
		result = args.result,
		coinCount = args.coinCount,
		coinResults = args.coinResults,
		edgeStand = args.edgeStand,
		edgeStandCoinIndex = args.edgeStandCoinIndex,
		luckyCoinReroll = args.luckyCoinReroll,
		luckyCoinRerollCoinIndex = args.luckyCoinRerollCoinIndex,
		luckyCoinRerollResult = args.luckyCoinRerollResult,
		coinId = args.equippedCoin,
		shouldFollowCamera = false,
		visualOptions = {
			isObserved = true,
			streak = args.streak or 0,
			isMilestone = celebrationMilestone ~= nil,
			playResultSfx = false,
		},
		landedCallback = function()
			flushPendingObservedMilestone(seatId)
		end,
	})
	if args.isFake then
		playFakeActorCoinLook(args.fakeId, visual and visual.focusPart)
	end
end

return CoinFlipUi
