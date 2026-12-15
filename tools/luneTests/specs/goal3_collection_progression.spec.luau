-- Deterministic regression matrix for GOAL-003 (Collection, Achievements, Titles, Records, Daily Goals, Economy Isolation).
local h = require("../harness")
local suite = h.newSuite("Goal3CollectionProgression")

local clientEnv = h.env({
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
local Keys = h.load("src/ReplicatedStorage/configs/Keys.lua", clientEnv)
local DefaultData = h.load("src/ReplicatedStorage/configs/DefaultData.lua", clientEnv)
local GameConfig = h.load("src/ReplicatedStorage/configs/GameConfig.lua", clientEnv)

local sharedEnv = h.env({
	services = {
		HttpService = {},
		UserInputService = {},
		ReplicatedStorage = {
			configs = {
				Keys = Keys,
				GameConfig = GameConfig,
			},
			ExcelConfig = {
				PlayerLevel = {
					{ levelId = 1, levelUpExp = 10 },
					{ levelId = 2, levelUpExp = 20 },
				},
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

local EcoPresets = h.load("src/ReplicatedStorage/Systems/EcoSystem/Presets.lua", sharedEnv)
local PlayerPresets = h.load("src/ReplicatedStorage/Systems/PlayerSystem/Presets.lua", sharedEnv)
local CoinFlipPresets = h.load("src/ReplicatedStorage/Systems/CoinFlipSystem/Presets.lua", sharedEnv)
local RebirthPresets = h.load("src/ReplicatedStorage/Systems/RebirthSystem/Presets.lua", sharedEnv)

-- 1. Schema defaults & Keys parity
for _, fieldName in ipairs({ "trackedGoal", "achievements", "equippedTitle", "records" }) do
	suite:check(Keys.DataKey[fieldName] == fieldName, `Keys.DataKey must define {fieldName}`)
	suite:check(DefaultData[fieldName] ~= nil, `DefaultData must define {fieldName}`)
end
suite:check(DefaultData.trackedGoal == "", "trackedGoal default must be empty string")
suite:check(DefaultData.equippedTitle == "", "equippedTitle default must be empty string")
suite:check(
	DefaultData.records.bestSingleFlip == 0
		and DefaultData.records.perfectFives == 0
		and DefaultData.records.edgeStands == 0
		and DefaultData.records.luckyRerolls == 0,
	"records defaults must all start at 0 (no fabricated history)"
)

-- 2. Catalog source metadata & shop-purchase authority guard
local ember = EcoPresets.GetShopItem("coin", "coin_ember")
local twin = EcoPresets.GetShopItem("coin", "coin_twin_crest")
local coin1 = EcoPresets.GetShopItem("coin", "coin1")
local coin2 = EcoPresets.GetShopItem("coin", "coin2")
suite:check(ember ~= nil and EcoPresets.GetItemSource(ember) == "achievement", "coin_ember must be achievement-sourced")
suite:check(
	twin ~= nil and EcoPresets.GetItemSource(twin) == "achievement",
	"coin_twin_crest must be achievement-sourced"
)
suite:check(not EcoPresets.IsShopPurchasableItem(ember), "coin_ember must not be purchasable in shop")
suite:check(not EcoPresets.IsShopPurchasableItem(twin), "coin_twin_crest must not be purchasable in shop")
suite:check(not EcoPresets.IsShopPurchasableItem(coin1), "starter coin1 must not be purchasable in shop")
suite:check(EcoPresets.IsShopPurchasableItem(coin2), "shop coin2 must be purchasable in shop")
suite:check(
	ember.stats.coinMultiplier == 1
		and ember.stats.luckBonus == 0
		and twin.stats.coinMultiplier == 1
		and twin.stats.luckBonus == 0,
	"Approved achievement coins must keep baseline 1.0x / +0% Luck stats (0% economy drift)"
)

-- 3. Tracked goal formatting & parsing
suite:check(
	EcoPresets.FormatTrackedGoal("coins", "coin_ember") == "coin:coin_ember",
	"FormatTrackedGoal normalizes category"
)
local parsedCat, parsedItem = EcoPresets.ParseTrackedGoal("coin:coin_twin_crest")
suite:check(
	parsedCat == "coin" and parsedItem and parsedItem.id == "coin_twin_crest",
	"ParseTrackedGoal resolves valid item"
)
local badCat, badItem = EcoPresets.ParseTrackedGoal("coin:nonexistent")
suite:check(badCat == nil and badItem == nil, "ParseTrackedGoal rejects invalid item")

-- 4. Collection count excludes unknown/corrupted keys
local counts = EcoPresets.GetCollectionCounts({ coin1 = true, ghostCoin = true }, { ["1"] = true }, { ["1"] = true })
suite:check(
	counts.coin.owned == 1 and counts.coin.total == #EcoPresets.GrowthShopItems.coin,
	"Owned count ignores stale keys"
)

-- 5. Achievement evaluation matrix: exact threshold, duplicate trigger, retroactive, simultaneous & chained milestone
local validCoinLookup = {}
for _, item in ipairs(EcoPresets.GrowthShopItems.coin) do
	validCoinLookup[item.id] = true
end

-- 5a. Below threshold -> no unlock
local evalNone = PlayerPresets.EvaluateAchievements({}, { coin1 = true }, {
	bestStreak = 2,
	coinSpreadLevel = 0,
	edgeStands = 0,
	perfectFives = 0,
}, validCoinLookup)
suite:check(
	#evalNone.newlyUnlocked == 0 and evalNone.ownedCoins.coin_ember == nil,
	"Below streak 3 must not unlock Ember"
)

-- 5b. Exact threshold -> unlocks Ember once
local evalEmber = PlayerPresets.EvaluateAchievements({}, { coin1 = true }, {
	bestStreak = 3,
	coinSpreadLevel = 0,
	edgeStands = 0,
	perfectFives = 0,
}, validCoinLookup)
suite:check(
	#evalEmber.newlyUnlocked == 1
		and evalEmber.newlyUnlocked[1].id == "streak_3"
		and evalEmber.ownedCoins.coin_ember == true,
	"Streak 3 must unlock streak_3 and coin_ember"
)

-- 5c. Duplicate trigger / rejoin -> idempotent (0 newlyUnlocked)
local evalRepeat = PlayerPresets.EvaluateAchievements(evalEmber.achievements, evalEmber.ownedCoins, {
	bestStreak = 5,
	coinSpreadLevel = 0,
	edgeStands = 0,
	perfectFives = 0,
}, validCoinLookup)
suite:check(
	#evalRepeat.newlyUnlocked == 0 and not evalRepeat.achievementsChanged and not evalRepeat.ownedChanged,
	"Repeat trigger must be strictly idempotent"
)

-- 5d. Simultaneous & chained unlock: 3 existing coins + streak 3 + Coin Spread Lv.1 -> unlocks Ember + Twin Crest -> reaches 5 coins -> chains collector_5!
local evalChain = PlayerPresets.EvaluateAchievements({}, {
	coin1 = true,
	coin2 = true,
	coin3 = true,
}, {
	bestStreak = 4,
	coinSpreadLevel = 1,
	edgeStands = 1,
	perfectFives = 1,
}, validCoinLookup)
suite:check(
	#evalChain.newlyUnlocked == 5
		and evalChain.achievements.streak_3 == true
		and evalChain.achievements.twin_coins == true
		and evalChain.achievements.collector_5 == true
		and evalChain.achievements.hidden_edge_stand == true
		and evalChain.achievements.hidden_perfect_five == true
		and evalChain.ownedCoins.coin_ember == true
		and evalChain.ownedCoins.coin_twin_crest == true,
	"Simultaneous + chained unlocks must resolve atomically in one fixed-point pass"
)

-- 6. Title authorization & hide behavior
suite:check(not PlayerPresets.IsTitleUnlocked("hot_hand", {}), "Locked title must fail authorization")
suite:check(PlayerPresets.IsTitleUnlocked("hot_hand", { streak_3 = true }), "Unlocked title must pass authorization")
suite:check(PlayerPresets.GetTitleDisplayName("") == "", "Empty title ID maps to hidden/empty display")

-- 7. Records normalization rejects corrupted/negative/infinite values and extra keys (B-6)
local normRec, recChanged = PlayerPresets.NormalizeRecords({
	bestSingleFlip = -50,
	perfectFives = 2.9,
	edgeStands = "bad",
	luckyRerolls = math.huge,
	unexpectedKey = 99,
})
suite:check(
	recChanged
		and normRec.bestSingleFlip == 0
		and normRec.perfectFives == 2
		and normRec.edgeStands == 0
		and normRec.luckyRerolls == 0
		and normRec.unexpectedKey == nil,
	"NormalizeRecords must sanitize corrupted/negative/infinite values and extra keys"
)

-- 8. Onboarding isolation: owning/equipping achievement coins must NOT skip coinBuy or hijack coinEquip (B-2)
local onboardingEnv = h.env({
	services = {
		ReplicatedStorage = {
			configs = {
				Keys = Keys,
				GameConfig = GameConfig,
			},
			Systems = {
				EcoSystem = { Presets = EcoPresets },
				RebirthSystem = { Presets = RebirthPresets },
			},
		},
	},
})
onboardingEnv.script = {
	Parent = {
		Parent = {
			Presets = CoinFlipPresets,
		},
	},
}
local Onboarding = h.load("src/ReplicatedStorage/Systems/CoinFlipSystem/Modules/Onboarding.lua", onboardingEnv)
local mockData = {
	wins = 500,
	rebirth = 1,
	lifetimeFlips = 10,
	runData = { valueLevel = 1, comboLevel = 0, speedLevel = 0, biasLevel = 0, coinCountLevel = 0, flipsThisRun = 10 },
	rebirthTree = { polishedStart = 1, chainStart = 0, quickStart = 0, luckyStart = 0 },
	ownedCoins = { coin1 = true, coin_ember = true, coin_twin_crest = true },
	equippedCoin = "coin_ember",
	guideData = {},
}
local mockPlayerIns = {
	GetOneData = function(_, key)
		return mockData[key]
	end,
	SetOneData = function(_, key, value)
		mockData[key] = value
	end,
}
local onboardingState = Onboarding.BuildState(mockPlayerIns)
suite:check(
	onboardingState.currentStep == "coinBuy" and onboardingState.targetCoinId == "coin2",
	"Owning/equipping achievement coins must not skip Onboarding coinBuy step"
)
local equipChanged = Onboarding.ApplyAction(mockPlayerIns, "coinEquip", { itemId = "coin_ember" })
suite:check(not equipChanged, "Equipping achievement coin must not complete Onboarding coinEquip")

-- 9. Daily goals: single claim + server-day rollover
local dailyClaim = {}
local day1Goals = CoinFlipPresets.NormalizeDailyGoals(dailyClaim, 100)
local completed1 = CoinFlipPresets.ApplyDailyGoalProgress(day1Goals, { headsCount = 1 }, { currentStreak = 3 })
suite:check(
	#completed1 == 1 and completed1[1].id == "streak3" and day1Goals.claimed.streak3 == true,
	"Daily streak3 completes once"
)
local completedDup = CoinFlipPresets.ApplyDailyGoalProgress(day1Goals, { headsCount = 1 }, { currentStreak = 4 })
suite:check(#completedDup == 0, "Already-claimed daily goal must never double-claim on same day")
local sameDayProg, sameDayClaimed = CoinFlipPresets.GetDisplayDailyGoals(dailyClaim, 100 * GameConfig.OneDay + 10)
suite:check(
	sameDayClaimed.streak3 == true and (sameDayProg.streak3 or 0) >= 3,
	"GetDisplayDailyGoals shows same-day progress and claimed state"
)
local rolledProg, rolledClaimed = CoinFlipPresets.GetDisplayDailyGoals(dailyClaim, 101 * GameConfig.OneDay + 10)
suite:check(
	next(rolledProg) == nil and next(rolledClaimed) == nil,
	"GetDisplayDailyGoals resets stale previous-day display to 0 across midnight rollover"
)
local day2Goals, rolledOver = CoinFlipPresets.NormalizeDailyGoals(dailyClaim, 101)
suite:check(
	rolledOver and day2Goals.day == 101 and day2Goals.claimed.streak3 == nil,
	"Server day rollover resets daily goals"
)

-- 9. Paid entitlement & baseline economy preservation
suite:check(EcoPresets.GamePassEffects.vip.unlocks.coin[1] == "coin6", "VIP coin6 entitlement preserved")
suite:check(
	EcoPresets.Products.flipACoin.apexLoadoutBundle.unlocks.coin[1] == "coin10",
	"Apex coin10 entitlement preserved"
)
suite:check(RebirthPresets.FlipACoin.Rebirth.MinCash == 250, "Rebirth MinCash baseline preserved")

return suite:finish()
