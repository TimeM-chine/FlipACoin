-- Deterministic pure-logic regression spec for Flip A Coin presets.
-- Tests invariants and boundaries without freezing editable balance literals.
local h = require("../harness")
local suite = h.newSuite("FlipACoinPresets")

local gameConfigEnv = h.env({
	services = {
		RunService = {
			IsServer = function()
				return false
			end,
			IsClient = function()
				return true
			end,
			IsStudio = function()
				return false
			end,
		},
	},
})
local GameConfig = h.load("src/ReplicatedStorage/configs/GameConfig.lua", gameConfigEnv)

suite:check(GameConfig.IsPublished == false, "GameConfig.IsPublished must remain false for unpublished Flip A Coin")
suite:check(type(GameConfig.FlipACoin) == "table", "GameConfig.FlipACoin must exist")
suite:check(GameConfig.FlipACoin.SeatCount == 8, "Single table must configure 8 seats")

local sharedEnv = h.env({
	services = {
		ReplicatedStorage = {
			configs = {
				GameConfig = GameConfig,
			},
		},
		RunService = {
			IsServer = function()
				return true
			end,
			IsClient = function()
				return false
			end,
			IsStudio = function()
				return false
			end,
		},
	},
})

local CoinFlipPresets = h.load("src/ReplicatedStorage/Systems/CoinFlipSystem/Presets.lua", sharedEnv)
local RebirthPresets = h.load("src/ReplicatedStorage/Systems/RebirthSystem/Presets.lua", sharedEnv)

local baseRun = table.clone(CoinFlipPresets.RunDataDefaults)
local c0 = CoinFlipPresets.GetCoinCount(baseRun)
local c4 = CoinFlipPresets.GetCoinCount({ coinCountLevel = 4 })
suite:check(c0 >= 1 and c4 >= c0, "Coin count must be monotonic with Coin Spread level")

local chance0 = CoinFlipPresets.GetHeadsChance(baseRun, nil)
local chanceMax = CoinFlipPresets.GetHeadsChance({ biasLevel = 999 }, { luckBonus = 10 })
suite:check(chance0 > 0 and chance0 < 1, "Base heads chance must be within (0, 1)")
suite:check(chanceMax <= GameConfig.FlipACoin.MaxHeadsChance, "Heads chance must clamp at MaxHeadsChance")

local interval0 = CoinFlipPresets.GetFlipInterval(baseRun, nil)
local intervalFast = CoinFlipPresets.GetFlipInterval({ speedLevel = 999 }, { flipIntervalMultiplier = 0.1 })
suite:check(intervalFast <= interval0, "Speed upgrades must not slow down flip interval")

local minCash0 = RebirthPresets.GetFlipACoinRebirthMinCash(0)
local minCash1 = RebirthPresets.GetFlipACoinRebirthMinCash(1)
suite:check(minCash0 > 0 and minCash1 >= minCash0, "Rebirth min cash must be positive and non-decreasing")
suite:check(RebirthPresets.GetFlipACoinPointGain(0, 0) == 0, "Zero cash must grant zero Rebirth Points")
suite:check(RebirthPresets.GetFlipACoinPointGain(minCash0, 0) >= 1, "Meeting rebirth threshold must grant >= 1 RP")

local baseline = RebirthPresets.BuildFlipACoinRunBaseline({ polishedStart = 2, chainStart = 1, quickStart = 1, luckyStart = 1 }, 1)
suite:check(baseline.coinCountLevel == 2, "Coin Spread must map to coinCountLevel")
suite:check(baseline.comboLevel >= 1 and baseline.speedLevel >= 1 and baseline.biasLevel >= 1, "Permanent start upgrades must populate run baseline")

return suite:finish()
