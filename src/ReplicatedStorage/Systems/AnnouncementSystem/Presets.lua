local Presets = {}

Presets.DebounceSeconds = 0.75
Presets.DebounceCleanupSeconds = 12

Presets.NotificationDuration = 2.6
Presets.TableBonusNotificationDuration = 2.8
Presets.NotificationColor = Color3.fromRGB(255, 231, 163)
Presets.TableBonusColor = Color3.fromRGB(255, 238, 148)
Presets.MinBestStreakAnnouncement = 5

Presets.StreakEffects = {
	[3] = {
		sfx = "streak3",
		vfx = "streak3",
		cameraShake = false,
	},
	[5] = {
		sfx = "streak5",
		vfx = "streak5",
		cameraShake = false,
	},
	[10] = {
		sfx = "streak10",
		vfx = "streak10",
		cameraShake = {
			duration = 0.36,
			amplitude = 0.14,
			frequency = 20,
			rotation = 0.9,
			fadeOut = true,
		},
	},
	[20] = {
		sfx = "streak20",
		vfx = "streak20",
		cameraShake = {
			duration = 0.44,
			amplitude = 0.18,
			frequency = 22,
			rotation = 1.1,
			fadeOut = true,
		},
	},
}

Presets.BestStreakEffect = {
	sfx = "bestStreak",
	vfx = "bestStreak",
	cameraShake = false,
}

Presets.ComboEffects = {
	triple = {
		sfx = "streak3",
		vfx = "streak3",
		cameraShake = false,
		announce = false,
	},
	fourHeads = {
		sfx = "streak5",
		vfx = "streak5",
		cameraShake = false,
		announce = false,
	},
	perfect = {
		sfx = "streak7",
		vfx = "streak5",
		cameraShake = {
			duration = 0.24,
			amplitude = 0.08,
			frequency = 18,
			rotation = 0.45,
			fadeOut = true,
		},
		announce = false,
	},
	jackpot = {
		sfx = "tableBonus",
		vfx = "bestStreak",
		cameraShake = {
			duration = 0.34,
			amplitude = 0.12,
			frequency = 20,
			rotation = 0.75,
			fadeOut = true,
		},
		announce = true,
	},
}

function Presets.BuildText(player, streak)
	return `{player.DisplayName} hit a {streak} Round Streak!`
end

function Presets.BuildBestStreakText(player, streak)
	return `{player.DisplayName} set a new Round Streak record: {streak}!`
end

function Presets.BuildComboText(player, args)
	return `{player.DisplayName} hit {args.comboName}: {args.headsCount}/{args.coinCount} Heads!`
end

function Presets.BuildTableBonusRecipientText(player, audienceReward)
	return `Table Bonus! {player.DisplayName} hit Perfect Five (5/5) — You got +$ {audienceReward}!`
end

return Presets
