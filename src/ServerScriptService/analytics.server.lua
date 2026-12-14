-- ---- services ----
-- local Replicated = game:GetService("ReplicatedStorage")
-- local RunService = game:GetService("RunService")
-- local ServerStorage = game:GetService("ServerStorage")

-- ---- requires ----
-- local GameConfig = require(Replicated.configs.GameConfig)
-- local GameAnalytics = require(ServerStorage.modules.GameAnalyticsBridge)

-- ---- server variables ----
-- Fill in Flip A Coin's own GameAnalytics keys before enabling in production.
-- local GAME_ANALYTICS_GAME_KEY = "<FLIPACOIN_GAME_KEY>"
-- local GAME_ANALYTICS_SECRET_KEY = "<FLIPACOIN_SECRET_KEY>"

-- if not RunService:IsStudio() then
-- 	GameAnalytics:initialize({
-- 		gameKey = GAME_ANALYTICS_GAME_KEY,
-- 		secretKey = GAME_ANALYTICS_SECRET_KEY,
-- 		build = GameConfig.Version,
-- 		enableInfoLog = false,
-- 		enableDebugLog = false,
-- 		automaticSendBusinessEvents = false,
-- 		reportErrors = false,
-- 		useCustomUserId = false,
-- 	})
-- end
