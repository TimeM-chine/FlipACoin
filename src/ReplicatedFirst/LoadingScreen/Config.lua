local Replicated = game:GetService("ReplicatedStorage")

local Textures = require(Replicated:WaitForChild("configs"):WaitForChild("Textures"))

local config = {}

config.SkipUnlockProgress = 0.4
config.SkipUnlockSeconds = 1.2
config.MinimumDuration = 1.6
config.SeatWaitGraceSeconds = 3.5
config.MaximumDuration = 7.5
config.LoadingScreenImages = {
	Textures.UI.flip,
	Textures.UI.decorPedestalGlow,
	Textures.UI.decorVignette,
}

config.ImageAssets = {}

local seenAssets = {}

local function addImageAsset(assetId)
	if typeof(assetId) ~= "string" or assetId == "" or seenAssets[assetId] then
		return
	end

	seenAssets[assetId] = true
	table.insert(config.ImageAssets, assetId)
end

for _, assetId in ipairs(config.LoadingScreenImages) do
	addImageAsset(assetId)
end

for _, assetId in pairs(Textures.UI) do
	addImageAsset(assetId)
end

for _, fallbackConfig in pairs(Textures.FlipACoinItems.fallback) do
	addImageAsset(fallbackConfig.icon)
end

for _, categoryConfig in pairs(Textures.FlipACoinItems.coin) do
	addImageAsset(categoryConfig.icon)
end

for _, categoryConfig in pairs(Textures.FlipACoinItems.desk) do
	addImageAsset(categoryConfig.icon)
end

for _, categoryConfig in pairs(Textures.FlipACoinItems.chair) do
	addImageAsset(categoryConfig.icon)
end

for _, categoryConfig in pairs(Textures.FlipACoinItems.product) do
	addImageAsset(categoryConfig.icon)
end

for _, categoryConfig in pairs(Textures.FlipACoinItems.gamePass) do
	addImageAsset(categoryConfig.icon)
end

return config
