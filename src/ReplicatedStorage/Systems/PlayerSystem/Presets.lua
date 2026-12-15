local Replicated = game:GetService("ReplicatedStorage")
local PlayerPresets = {}

PlayerPresets.Levels = {}
local PlayerLevel = require(Replicated.ExcelConfig.PlayerLevel)
for _, level in PlayerLevel do
	PlayerPresets.Levels[level.levelId] = level
end

PlayerPresets.RecordsDefaults = table.freeze({
	bestSingleFlip = 0,
	perfectFives = 0,
	edgeStands = 0,
	luckyRerolls = 0,
})

PlayerPresets.Achievements = table.freeze({
	table.freeze({
		id = "streak_3",
		displayName = "Ember Ignited",
		description = "Reach a 3-round winning streak",
		metric = "bestStreak",
		target = 3,
		hidden = false,
		rewardCoinId = "coin_ember",
		titleId = "hot_hand",
		titleName = "Hot Hand",
		iconKey = "trophy",
	}),
	table.freeze({
		id = "twin_coins",
		displayName = "Double Toss",
		description = "Unlock 2 Coins/Flip via Coin Spread Lv.1",
		metric = "coinSpreadLevel",
		target = 1,
		hidden = false,
		rewardCoinId = "coin_twin_crest",
		titleId = "twin_tosser",
		titleName = "Twin Tosser",
		iconKey = "coinSpread",
	}),
	table.freeze({
		id = "collector_5",
		displayName = "Tavern Collector",
		description = "Collect 5 different coins",
		metric = "ownedCoinCount",
		target = 5,
		hidden = false,
		rewardCoinId = nil,
		titleId = "coin_collector",
		titleName = "Coin Collector",
		iconKey = "titleSeal",
	}),
	table.freeze({
		id = "hidden_edge_stand",
		displayName = "On the Edge",
		description = "Land a rare Edge Stand during a flip",
		hiddenHint = "A rare balance on the felt...",
		metric = "edgeStands",
		target = 1,
		hidden = true,
		rewardCoinId = nil,
		titleId = "edge_walker",
		titleName = "Edge Walker",
		iconKey = "hiddenClue",
	}),
	table.freeze({
		id = "hidden_perfect_five",
		displayName = "Table Legend",
		description = "Roll a 5/5 Perfect Five",
		hiddenHint = "Five golden suns in one toss...",
		metric = "perfectFives",
		target = 1,
		hidden = true,
		rewardCoinId = nil,
		titleId = "table_legend",
		titleName = "Table Legend",
		iconKey = "goalCrown",
	}),
})

PlayerPresets.AchievementById = {}
PlayerPresets.TitleById = {}
for _, achievement in ipairs(PlayerPresets.Achievements) do
	PlayerPresets.AchievementById[achievement.id] = achievement
	if typeof(achievement.titleId) == "string" and achievement.titleId ~= "" then
		PlayerPresets.TitleById[achievement.titleId] = table.freeze({
			id = achievement.titleId,
			displayName = achievement.titleName,
			achievementId = achievement.id,
		})
	end
end
table.freeze(PlayerPresets.AchievementById)
table.freeze(PlayerPresets.TitleById)

function PlayerPresets.GetAchievementById(achievementId)
	if typeof(achievementId) ~= "string" then
		return nil
	end
	return PlayerPresets.AchievementById[achievementId]
end

function PlayerPresets.GetTitleConfig(titleId)
	if typeof(titleId) ~= "string" or titleId == "" then
		return nil
	end
	return PlayerPresets.TitleById[titleId]
end

function PlayerPresets.GetTitleDisplayName(titleId): string
	local config = PlayerPresets.GetTitleConfig(titleId)
	return if config then config.displayName else ""
end

function PlayerPresets.IsTitleUnlocked(titleId, achievements): boolean
	local config = PlayerPresets.GetTitleConfig(titleId)
	if not config or typeof(achievements) ~= "table" then
		return false
	end
	return achievements[config.achievementId] == true
end

function PlayerPresets.NormalizeRecords(rawRecords)
	local normalized = {}
	local changed = typeof(rawRecords) ~= "table"
	for key, defaultValue in pairs(PlayerPresets.RecordsDefaults) do
		local value = if typeof(rawRecords) == "table" then rawRecords[key] else nil
		if typeof(value) == "number" and value >= 0 and value < math.huge and value == value then
			normalized[key] = math.floor(value)
			if normalized[key] ~= value then
				changed = true
			end
		else
			normalized[key] = defaultValue
			changed = true
		end
	end
	if typeof(rawRecords) == "table" and not changed then
		for key in pairs(rawRecords) do
			if PlayerPresets.RecordsDefaults[key] == nil then
				changed = true
				break
			end
		end
	end
	return normalized, changed
end

function PlayerPresets.NormalizeAchievements(rawAchievements)
	local normalized = {}
	local changed = typeof(rawAchievements) ~= "table"
	if typeof(rawAchievements) == "table" then
		for achievementId, unlocked in pairs(rawAchievements) do
			if PlayerPresets.AchievementById[achievementId] and unlocked == true then
				normalized[achievementId] = true
			else
				changed = true
			end
		end
	end
	return normalized, changed
end

function PlayerPresets.GetAchievementProgress(achievement, snapshot): (number, number)
	if typeof(achievement) ~= "table" then
		return 0, 1
	end
	local target = math.max(achievement.target or 1, 1)
	local rawValue = 0
	if typeof(snapshot) == "table" then
		local metric = achievement.metric
		if metric == "bestStreak" then
			rawValue = math.max(snapshot.bestStreak or 0, snapshot.currentStreak or 0)
		elseif metric == "coinSpreadLevel" then
			rawValue = snapshot.coinSpreadLevel or 0
		elseif metric == "ownedCoinCount" then
			rawValue = snapshot.ownedCoinCount or 0
		elseif metric == "edgeStands" then
			rawValue = math.max(snapshot.edgeStands or 0, if snapshot.eventEdgeStand then 1 else 0)
		elseif metric == "perfectFives" then
			rawValue = math.max(snapshot.perfectFives or 0, if snapshot.eventPerfectFive then 1 else 0)
		end
	end
	return math.clamp(math.floor(rawValue), 0, target), target
end

-- Pure fixed-point achievement evaluator.
-- Safely handles retroactive grants, simultaneous thresholds, and chained coin-count milestones without duplicates.
function PlayerPresets.EvaluateAchievements(currentAchievements, currentOwnedCoins, snapshot, validCoinLookup)
	local achievements = PlayerPresets.NormalizeAchievements(currentAchievements)
	local ownedCoins = if typeof(currentOwnedCoins) == "table" then table.clone(currentOwnedCoins) else {}
	local evalSnapshot = if typeof(snapshot) == "table" then table.clone(snapshot) else {}
	local newlyUnlocked = {}
	local newlyGrantedCoins = {}
	local ownedChanged = false
	local achievementsChanged = false

	local function countOwnedCoins(): number
		local total = 0
		if typeof(validCoinLookup) == "table" then
			for coinId in pairs(validCoinLookup) do
				if ownedCoins[coinId] == true then
					total += 1
				end
			end
			return total
		end
		for _, isOwned in pairs(ownedCoins) do
			if isOwned == true then
				total += 1
			end
		end
		return total
	end

	-- First ensure any already-unlocked achievement coin is present in ownedCoins (reconcile consistency without re-notifying).
	for _, achievement in ipairs(PlayerPresets.Achievements) do
		if
			achievements[achievement.id] == true
			and achievement.rewardCoinId
			and ownedCoins[achievement.rewardCoinId] ~= true
		then
			ownedCoins[achievement.rewardCoinId] = true
			ownedChanged = true
		end
	end

	for _ = 1, #PlayerPresets.Achievements do
		evalSnapshot.ownedCoinCount = countOwnedCoins()
		local progressed = false
		for _, achievement in ipairs(PlayerPresets.Achievements) do
			if achievements[achievement.id] ~= true then
				local current, target = PlayerPresets.GetAchievementProgress(achievement, evalSnapshot)
				if current >= target then
					achievements[achievement.id] = true
					achievementsChanged = true
					progressed = true
					table.insert(newlyUnlocked, achievement)
					if achievement.rewardCoinId and ownedCoins[achievement.rewardCoinId] ~= true then
						ownedCoins[achievement.rewardCoinId] = true
						ownedChanged = true
						table.insert(newlyGrantedCoins, achievement.rewardCoinId)
					end
				end
			end
		end
		if not progressed then
			break
		end
	end

	return {
		achievements = achievements,
		ownedCoins = ownedCoins,
		newlyUnlocked = newlyUnlocked,
		newlyGrantedCoins = newlyGrantedCoins,
		achievementsChanged = achievementsChanged,
		ownedChanged = ownedChanged,
	}
end

PlayerPresets.FakeUserIds = {
	4811108435,
	4126619853,
	1504566881,
	2264705988,
	2486328844,
	4569713631,
	4115108453,
	4112617557,
	3337104586,
	3523564575,
	4112556128,
	3685971753,
	4402877425,
	4402861743,
	1,
	156,
	261,
	5534677528,
	16,
	2191,
	17700,
	2032622,
	135637250,
	2207291,
	36598,
	314544530,
	66895609,
	121823922,
	284583184,
	30936636,
	84743203,
	140258990,
	95499539,
	8280112177,
	339310190,
	25016,
	4804428,
	398812,
	3456,
	28182827,
	9689946061,
	13416513,
	130749,
	80254,
	13268404,
	9241,
	617197,
	82471,
	247535,
	2553863395,
	59943819,
	554095479,
	290190914,
	2837719,
	2025110,
	3611061,
	13645,
	17643549,
	4397833,
	80119,
	338021,
	25828512,
	10916243,
	446043689,
	1863253,
	64516,
	31430731,
	83743239,
	533155982,
	17884881,
	3088210753,
	1882471107,
	33257163,
	1194210820,
	475140,
	1379118662,
	5000861,
	59967,
	82347291,
	22893678,
	1674652,
	8291118,
	30483959,
	348902,
	21978106,
	263675643,
	2155311,
	83348,
	525919,
	18807,
	18697683,
	71421065,
	12223981,
	2041187899,
	22129559,
	21645075,
	10724505,
	125775822,
	51823,
	483100,
}

PlayerPresets.FakeNames = {
	"xXProGamerXx",
	"BaconHair2010",
	"CoolKid_427",
	"SkyLover99",
	"DragonSlayer07",
	"NoobMaster42",
	"EpicBuilds_YT",
	"MiaPlaysRoblox",
	"ShadowNinja808",
	"CupcakeGirl23",
	"RobloxFan2019",
	"SuperSonicKid",
	"PizzaCat2012",
	"DarkKnight_X",
	"xXShadowWolfXx",
	"Guest666666",
	"BuilderPro2011",
	"NeonFox47",
	"TurboPenguin",
	"GoldenBacon99",
	"PixelHunter23",
	"BlueDragonYT",
	"TinyTimmy2014",
	"StarGirl_808",
	"RobloxKing2010",
	"NinjaCat777",
	"EpicNoob123",
	"RainbowUnicorn",
	"BlockMaster55",
	"CoolDude_2012",
	"FireStorm99",
	"SilverWolf_X",
	"PrincessMia07",
	"GamerBoy427",
	"HyperPanda2015",
	"DarkSoul666",
	"BubbleTeaGirl",
	"LegendaryNoob",
	"SkyBlockFan",
	"TurboBuilder",
	"NeonNinja2013",
	"CookieFan99",
	"RobloxGirl2011",
	"EpicGamer808",
	"ShadowFox2010",
	"ProBuilder_YT",
	"GoldenKnight",
	"BlueSkyKid23",
	"DragonFan2012",
	"SuperNoob777",
	"PixelCat2014",
	"CoolGirl_99",
	"IceCreamDude",
	"LuckyBlockFan",
	"oofMaster2010",
	"adoptme_fan99",
	"bloxburg_girl",
	"speedrun_kid",
	"xXEpicNoobXx",
	"OMGitsAlex",
	"lil_bro2012",
	"big_sis808",
	"IUseMobile23",
	"PCGamerOnly",
	"ControllerPro",
	"VoiceChatOff",
	"AFKingRightNow",
	"JustAFriend99",
	"DontTradeMe",
	"FreeRobuxNOT",
	"RealPlayer2010",
	"NotABot777",
	"AltAccount02",
	"MainAccount99",
	"TestAccount123",
	"GuestWasBest",
	"OldRobloxFan",
	"2010Nostalgia",
	"TixWereBetter",
	"BuildermanFan",
	"ShedletskyRox",
	"DominusKing",
	"SparklyHorse",
	"RainbowFace2011",
	"ZombieR15Fan",
	"R6OnlyPlayer",
	"SlenderHater99",
	"OdenyGaming",
	"DenisDailyFan",
	"FlamingoFan808",
	"KonekoKitten",
	"TanqrFan2012",
	"PrestonPlayzYT",
	"Thinknoodles88",
	"PokeFan2010",
	"AnimeLover99",
	"KawaiiDesu808",
	"NarutoRunPro",
	"AmongUsCrew",
	"MinecraftKid07",
}

return PlayerPresets
