local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Background = script.Parent:WaitForChild("Background")
local CenterCard = Background:FindFirstChild("CenterCard") or Background
local CoinStage = CenterCard:WaitForChild("CoinStage")
local Coin = CoinStage:WaitForChild("Coin")
local CoinShadow = CoinStage:WaitForChild("CoinShadow")
local CoinGlow = CoinStage:FindFirstChild("CoinGlow")
local Progress = CenterCard:WaitForChild("Progress")
local ProgressBar = Progress:WaitForChild("ProgressBar")
local ProgressLabel = CenterCard:WaitForChild("ProgressLabel")
local StatusHint = CenterCard:FindFirstChild("StatusHint")
local SkipButton = CenterCard:WaitForChild("Skip")

local Loader = {}

local isFinishing = false
local skipUnlocked = false
local renderConnection
local skipConnection

local function isLocalPlayerSeated(): boolean
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return false
	end
	if localPlayer:GetAttribute("TableSeatedReady") == true then
		return true
	end
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.SeatPart ~= nil then
		return true
	end
	return false
end

function Loader.Start()
	Loader.ResetUi()
	local config = require(script.Parent.Config)
	local startTime = os.clock()
	local preloadComplete = false
	local preloadFinishedAt = nil
	local displayedProgress = 0

	Loader.StartAnimation(config, startTime, function()
		local elapsed = os.clock() - startTime
		local seated = isLocalPlayerSeated()
		displayedProgress = Loader.GetDisplayProgress(elapsed, preloadComplete, seated, config)
		Loader.SetProgress(displayedProgress, preloadComplete, seated)

		if displayedProgress >= config.SkipUnlockProgress or elapsed >= config.SkipUnlockSeconds then
			Loader.UnlockSkip()
		end

		if elapsed >= config.MaximumDuration then
			Loader.Finish()
			return
		end

		if preloadComplete and elapsed >= config.MinimumDuration then
			if seated then
				Loader.Finish()
				return
			end
			if preloadFinishedAt and (os.clock() - preloadFinishedAt) >= config.SeatWaitGraceSeconds then
				Loader.Finish()
				return
			end
		end
	end)

	skipConnection = SkipButton.Activated:Connect(function()
		if not skipUnlocked or isFinishing then
			return
		end

		if StatusHint and StatusHint:IsA("TextLabel") then
			StatusHint.Text = "Entering the tavern..."
		end
		ProgressLabel.Text = "Entering..."
		Loader.Finish()
	end)

	local assets = {}
	local preloadBucket = Instance.new("Frame")
	preloadBucket.Name = "PreloadBucket"
	preloadBucket.Size = UDim2.fromScale(0, 0)
	preloadBucket.BackgroundTransparency = 1
	preloadBucket.Parent = Background

	for _, assetId in ipairs(config.ImageAssets) do
		local image = Instance.new("ImageLabel")
		image.Name = "Asset"
		image.Image = assetId
		image.Size = UDim2.fromScale(0, 0)
		image.BackgroundTransparency = 1
		image.Parent = preloadBucket
		table.insert(assets, image)
	end

	local total = #assets
	if total == 0 then
		preloadComplete = true
		preloadFinishedAt = os.clock()
	end

	local success = true
	local err = nil
	if total > 0 then
		success, err = pcall(function()
			ContentProvider:PreloadAsync(assets)
		end)
	end

	preloadBucket:Destroy()

	if not success then
		warn(`LoadingScreen preload failed: {err}`)
	end

	preloadComplete = true
	preloadFinishedAt = os.clock()
	if not isFinishing and os.clock() - startTime >= config.MinimumDuration and isLocalPlayerSeated() then
		Loader.SetProgress(1, true, true)
		Loader.Finish()
	end
end

function Loader.ResetUi()
	isFinishing = false
	skipUnlocked = false

	Background.Visible = true
	Coin.Visible = true
	Coin.ScaleType = Enum.ScaleType.Stretch
	CoinShadow.Visible = true
	SkipButton.Visible = false
	SkipButton.Active = false
	SkipButton.Selectable = false
	SkipButton.AutoButtonColor = false
	ProgressBar.Size = UDim2.fromScale(0, 1)
	ProgressLabel.Text = "0%"
	if StatusHint and StatusHint:IsA("TextLabel") then
		StatusHint.Text = "Polishing the tavern coins..."
	end

	for _, descendant in ipairs(Background:GetDescendants()) do
		if descendant:IsA("UIAspectRatioConstraint") and descendant.Parent == Coin then
			descendant:Destroy()
			continue
		end

		if descendant:IsA("Frame") then
			descendant.BackgroundTransparency = descendant:GetAttribute("DefaultBackgroundTransparency")
				or descendant.BackgroundTransparency
		elseif descendant:IsA("UIStroke") then
			descendant.Transparency = descendant:GetAttribute("DefaultTransparency") or descendant.Transparency
		elseif descendant:IsA("TextLabel") or descendant:IsA("TextButton") then
			descendant.TextTransparency = descendant:GetAttribute("DefaultTextTransparency")
				or descendant.TextTransparency
			descendant.BackgroundTransparency = descendant:GetAttribute("DefaultBackgroundTransparency")
				or descendant.BackgroundTransparency
		elseif descendant:IsA("ImageLabel") or descendant:IsA("ImageButton") then
			descendant.ImageTransparency = descendant:GetAttribute("DefaultImageTransparency")
				or descendant.ImageTransparency
			descendant.BackgroundTransparency = descendant:GetAttribute("DefaultBackgroundTransparency")
				or descendant.BackgroundTransparency
		end
	end
end

function Loader.StartAnimation(config, startTime, updateProgress)
	local startPosition = Coin.Position
	local shadowStartSize = CoinShadow.Size
	local baseCoinWidth = Coin.Size.X.Scale > 0 and Coin.Size.X.Scale or 0.42
	local glowBaseSize = if CoinGlow and CoinGlow:IsA("ImageLabel") then CoinGlow.Size else nil

	renderConnection = RunService.RenderStepped:Connect(function()
		if isFinishing then
			return
		end

		local elapsed = os.clock()
		local phase = (elapsed % 1.35) / 1.35
		local lift = math.sin(phase * math.pi)
		local flipAngle = phase * math.pi * 6
		local projectedFaceHeight = math.abs(math.sin(flipAngle))
		if projectedFaceHeight < 0.06 then
			projectedFaceHeight = 0.06
		end
		local shadowScale = 1 - lift * 0.36

		Coin.Position = UDim2.fromScale(startPosition.X.Scale, startPosition.Y.Scale - lift * 0.22)
		Coin.Size = UDim2.fromScale(baseCoinWidth, baseCoinWidth * projectedFaceHeight)
		Coin.Rotation = math.sin(phase * math.pi * 2) * 5
		CoinShadow.Size = UDim2.fromScale(shadowStartSize.X.Scale * shadowScale, shadowStartSize.Y.Scale * shadowScale)
		CoinShadow.ImageTransparency = 0.45 + lift * 0.35

		if CoinGlow and CoinGlow:IsA("ImageLabel") and glowBaseSize then
			local pulse = 0.94 + lift * 0.14
			CoinGlow.Size = UDim2.fromScale(glowBaseSize.X.Scale * pulse, glowBaseSize.Y.Scale * pulse)
			CoinGlow.ImageTransparency = 0.34 - lift * 0.16
		end

		updateProgress(elapsed - startTime, config)
	end)
end

function Loader.SetProgress(progress, preloadComplete, seated)
	local clampedProgress = math.clamp(progress, 0, 1)
	ProgressBar.Size = UDim2.fromScale(clampedProgress, 1)
	local pct = math.floor(clampedProgress * 100 + 0.5)
	ProgressLabel.Text = `{pct}%`
	if StatusHint and StatusHint:IsA("TextLabel") then
		if seated and preloadComplete and clampedProgress >= 0.99 then
			StatusHint.Text = "Seat ready! Welcome to the table."
		elseif preloadComplete and not seated then
			StatusHint.Text = "Taking your seat at the table..."
		else
			StatusHint.Text = "Polishing the tavern coins..."
		end
	end
end

function Loader.UnlockSkip()
	if skipUnlocked then
		return
	end

	skipUnlocked = true
	SkipButton.Visible = true
	SkipButton.Active = true
	SkipButton.Selectable = true
	SkipButton.AutoButtonColor = false
	SkipButton.BackgroundTransparency = 1
	SkipButton.TextTransparency = 1

	local stroke = SkipButton:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Transparency = 1
		TweenService:Create(stroke, TweenInfo.new(0.25), {
			Transparency = 0.25,
		}):Play()
	end

	local tween = TweenService:Create(SkipButton, TweenInfo.new(0.25), {
		BackgroundTransparency = 0.12,
		TextTransparency = 0,
	})
	tween:Play()
end

function Loader.Finish()
	if isFinishing then
		return
	end

	isFinishing = true
	SkipButton.Active = false
	SkipButton.Selectable = false
	SkipButton.AutoButtonColor = false

	if skipConnection then
		skipConnection:Disconnect()
		skipConnection = nil
	end

	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end

	Loader.SetProgress(1, true, isLocalPlayerSeated())

	local fadeTweens = {}
	for _, descendant in ipairs(Background:GetDescendants()) do
		local tween = Loader.CreateFadeTween(descendant)
		if tween then
			table.insert(fadeTweens, tween)
			tween:Play()
		end
	end

	local backgroundTween =
		TweenService:Create(Background, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
		})
	backgroundTween:Play()
	table.insert(fadeTweens, backgroundTween)

	local lastTween = fadeTweens[#fadeTweens]
	if lastTween then
		lastTween.Completed:Wait()
	end

	script.Parent:Destroy()
end

function Loader.CreateFadeTween(instance)
	local tweenInfo = TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	if instance:IsA("TextButton") then
		return TweenService:Create(instance, tweenInfo, {
			BackgroundTransparency = 1,
			TextTransparency = 1,
		})
	elseif instance:IsA("ImageButton") then
		return TweenService:Create(instance, tweenInfo, {
			BackgroundTransparency = 1,
			ImageTransparency = 1,
		})
	elseif instance:IsA("Frame") then
		return TweenService:Create(instance, tweenInfo, {
			BackgroundTransparency = 1,
		})
	elseif instance:IsA("UIStroke") then
		return TweenService:Create(instance, tweenInfo, {
			Transparency = 1,
		})
	elseif instance:IsA("TextLabel") then
		return TweenService:Create(instance, tweenInfo, {
			BackgroundTransparency = 1,
			TextTransparency = 1,
		})
	elseif instance:IsA("ImageLabel") then
		return TweenService:Create(instance, tweenInfo, {
			ImageTransparency = 1,
			BackgroundTransparency = 1,
		})
	end

	return nil
end

function Loader.GetDisplayProgress(elapsed, preloadComplete, seated, config)
	if elapsed >= config.MaximumDuration then
		return 1
	end

	if preloadComplete and seated and elapsed >= config.MinimumDuration then
		return 1
	end

	local baseProgress = math.clamp(elapsed / config.MinimumDuration, 0, 1)
	local eased = 1 - (1 - baseProgress) ^ 2
	if preloadComplete then
		if seated then
			return math.max(eased, 0.96)
		end
		return math.clamp(0.78 + math.min(elapsed / config.MaximumDuration, 1) * 0.18, 0.78, 0.96)
	end

	return math.min(eased * 0.78, 0.78)
end

return Loader
