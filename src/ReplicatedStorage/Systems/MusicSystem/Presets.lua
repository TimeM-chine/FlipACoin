local MusicPresets = {}

local other = {
	train = {
		tireHitLand = {
			id = "rbxassetid://18573568052",
			looped = false,
			volume = 0.5,
		},
	},
}

MusicPresets.Musics = {}

for k, v in pairs(other) do
	for name, config in pairs(v) do
		MusicPresets.Musics[k] = MusicPresets.Musics[k] or {}
		config.looped = config.looped or false
		config.volume = config.volume or 0.5
		MusicPresets.Musics[k][name] = config
	end
end

MusicPresets.SfxMix = table.freeze({
	ObservedVolumeScale = 0.32,
	AutoVolumeScale = 0.78,
	HeadsPitchStepPerStreak = 0.025,
	HeadsMaxPitchOffset = 0.22,
	ObservedAllowedSounds = table.freeze({
		coinToss = true,
		coinSpin = true,
		coinLand = true,
		tableKnock = true,
	}),
	AutoMinIntervalBySound = table.freeze({
		coinToss = 0.14,
		coinSpin = 0.24,
		coinLand = 0.1,
		tableKnock = 0.18,
		cashReward = 0.12,
	}),
})

return MusicPresets
