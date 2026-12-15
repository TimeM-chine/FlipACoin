--[[
--Author: TimeM_chine
--Created Date: Wed Feb 21 2024
--Description: init.lua
--Version: 1.1 add cover
--Last Modified: 2024-05-23 7:34:00
--]]

---- services ----
local Players = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

---- requires ----
local MusicPresets = require(script.Presets)
local Types = require(Replicated.configs.Types)

---- common variables ----
local IsServer = RunService:IsServer()
local SENDER, SystemMgr

---- server variables ----
local PlayerServerClass

---- client variables ----
local LocalPlayer, sfxVolume
local recentSfxPlayTimes = {}

local MusicSystem = {
	localOnlyMethods = {
		"PlayLocalSfx",
		"PlayTimedLocalSfx",
		"SetBgmVolume",
		"SetSfxVolume",
		"SetWeatherSfxVolume",
	},
	RemoteMethods = {
		ClientToServer = {},
		ServerToClient = {
			"PlayMusic",
			"Play2dMusic",
			"Stop2dMusic",
		},
	},
	players = {},
	tasks = {},
	IsLoaded = false,
}
MusicSystem.__index = MusicSystem

if IsServer then
	MusicSystem.Client = setmetatable({}, MusicSystem)
	MusicSystem.AllClients = setmetatable({}, MusicSystem)
	local ServerStorage = game:GetService("ServerStorage")
	PlayerServerClass = require(ServerStorage.classes.PlayerServerClass)
else
	MusicSystem.Server = setmetatable({}, MusicSystem)
	LocalPlayer = Players.LocalPlayer
end

function GetSystemMgr()
	if not SystemMgr then
		SystemMgr = require(Replicated.Systems.SystemMgr)
		SENDER = SystemMgr.SENDER
	end
	return SystemMgr
end
local LoopedMusic = {}

local function GetGlobalSoundVolumeFactor()
	return 1
end

local function PlayBGMusic(musicData, fadeIn)
	fadeIn = fadeIn or 2
	local musicName = musicData.name
	local volume = musicData.volume or 1
	local resId = MusicPresets.Definition[musicName]
	if resId == nil then
		warn(`music {musicName} is not exist`)
		return
	end
	local _name = "BGSound." .. musicName
	local music = workspace["BGSoundsFolder"]:FindFirstChild(_name) :: Sound
	if music == nil then
		music = Instance.new("Sound")
		music.Volume = 0
		music.Name = _name
		music.SoundId = resId
		music.Parent = workspace["BGSoundsFolder"]
		-- AllPlayedMusic[music] = volume
	end
	music.Looped = true
	music:Play()
	volume *= GetGlobalSoundVolumeFactor()
	local tweenTime = (math.max(volume - music.Volume, 0) / volume) * fadeIn
	if tweenTime == 0 then
		return
	end
	local tween = TweenService:Create(music, TweenInfo.new(tweenTime, Enum.EasingStyle.Linear), {
		Volume = volume,
	})
	tween:Play()
end

local function StopBgMusic(musicData, fadeOut)
	fadeOut = fadeOut or 2
	local musicName = musicData.name
	local volume = musicData.volume or 1
	volume *= GetGlobalSoundVolumeFactor()
	local _name = "BGSound." .. musicName
	local music = workspace["BGSoundsFolder"]:FindFirstChild(_name) :: Sound
	if music ~= nil then
		local tweenTime = math.min((music.Volume / volume), 1.0) * fadeOut
		local tween = TweenService:Create(music, TweenInfo.new(tweenTime, Enum.EasingStyle.Linear), {
			Volume = 0,
		})
		tween.Completed:Connect(function(playState)
			if playState == Enum.PlaybackState.Completed then
				music:Pause()
			end
		end)
		tween:Play()
	end
end

function MusicSystem:Init()
	GetSystemMgr()
end

function MusicSystem:PlayLocalSfx(args: {
	musicName: string,
	musicGroup: string?,
	looped: boolean?,
	playbackSpeed: number?,
	volumeScale: number?,
	isObserved: boolean?,
	isAutoFlip: boolean?,
	streak: number?,
})
	if IsServer then
		return nil
	end
	if typeof(args) ~= "table" then
		return nil
	end

	local musicName = args.musicName
	local musicGroup = args.musicGroup or "SFX"
	local groupVolume = getSoundGroupVolume(musicGroup)
	if groupVolume <= 0 then
		return nil
	end

	local mix = MusicPresets.SfxMix
	local isObserved = args.isObserved == true
	local isAutoFlip = args.isAutoFlip == true
	if isObserved and not mix.ObservedAllowedSounds[musicName] then
		return nil
	end

	if isObserved or isAutoFlip then
		local minInterval = mix.AutoMinIntervalBySound[musicName]
		if minInterval then
			local throttleKey = `{if isObserved then "obs" else "auto"}:{musicName}`
			local now = os.clock()
			local previous = recentSfxPlayTimes[throttleKey]
			if previous and (now - previous) < minInterval then
				return nil
			end
			recentSfxPlayTimes[throttleKey] = now
		end
	end

	local sound = getSoundTemplate(musicGroup, musicName)
	if not sound then
		return nil
	end

	local volumeScale = args.volumeScale or 1
	if isObserved then
		volumeScale *= mix.ObservedVolumeScale
	elseif isAutoFlip then
		volumeScale *= mix.AutoVolumeScale
	end
	local finalVolume = sound.Volume * groupVolume * volumeScale
	if finalVolume <= 0.001 then
		return nil
	end

	local playbackSpeed = args.playbackSpeed or sound.PlaybackSpeed
	if not isObserved and musicName == "headsWin" and typeof(args.streak) == "number" and args.streak > 1 then
		local streakOffset = math.min((args.streak - 1) * mix.HeadsPitchStepPerStreak, mix.HeadsMaxPitchOffset)
		playbackSpeed += streakOffset
	end

	local clone = sound:Clone()
	clone.Looped = args.looped == true
	clone.PlaybackSpeed = playbackSpeed
	clone.Volume = finalVolume
	clone.SoundGroup = nil
	clone.Parent = sound.Parent
	clone:Play()
	if not clone.Looped then
		Debris:AddItem(clone, math.max(clone.TimeLength / math.max(playbackSpeed, 0.25), 2.5) + 0.2)
	end
	return clone
end

function MusicSystem:PlayTimedLocalSfx(args: {
	musicName: string,
	musicGroup: string?,
	duration: number,
	playbackSpeed: number?,
	volumeScale: number?,
	isObserved: boolean?,
	isAutoFlip: boolean?,
})
	if IsServer then
		return nil
	end
	if typeof(args) ~= "table" then
		return nil
	end

	local duration = args.duration or 0
	if duration <= 0 then
		return self:PlayLocalSfx({
			musicName = args.musicName,
			musicGroup = args.musicGroup,
			playbackSpeed = args.playbackSpeed,
			volumeScale = args.volumeScale,
			isObserved = args.isObserved,
			isAutoFlip = args.isAutoFlip,
		})
	end

	local clone = self:PlayLocalSfx({
		musicName = args.musicName,
		musicGroup = args.musicGroup,
		looped = true,
		playbackSpeed = args.playbackSpeed,
		volumeScale = args.volumeScale,
		isObserved = args.isObserved,
		isAutoFlip = args.isAutoFlip,
	})
	if not clone then
		return nil
	end

	task.delay(duration, function()
		if clone.Parent then
			clone:Stop()
		end
	end)
	Debris:AddItem(clone, duration + 0.3)
	return clone
end

function MusicSystem:PlayMusic(
	sender,
	player,
	args: {
		musicKey: string,
		musicName: string,
		part: Instance?,
		looped: boolean?,
		volume: number?,
	}
)
	if IsServer then
		if sender ~= SENDER then
			return
		end
		if (not player) or (not player:IsA("Player")) then
			args.unreliable = true
			self.AllClients:PlayMusic(args)
		else
			self.Client:PlayMusic(player, args)
		end
	else
		local musicGroup = args.musicGroup or "SFX"
		local musicName = args.musicName
		local part = args.part or LocalPlayer.Character.HumanoidRootPart
		if not part then
			return
		end

		local volume = SoundService[musicGroup].Volume
		local oldMusic = part:FindFirstChild(`{musicGroup}_{musicName}`)
		if oldMusic then
			oldMusic.Volume = volume
			oldMusic:Play()
			return
		end
		local music = SoundService[musicGroup]:FindFirstChild(musicName):Clone()
		music.Name = `{musicGroup}_{musicName}`
		music.Parent = part
		music.Looped = args.looped or false
		music.Volume = volume
		music.PlaybackSpeed = args.playbackSpeed or 1
		music:Play()

		if music.Looped then
			table.insert(LoopedMusic, music)
		end
	end
end

function MusicSystem:Play2dMusic(sender, player, args: { musicName: string, cover: boolean, musicGroup: string })
	if IsServer then
		if sender ~= SENDER then
			return
		end
		self.Client:Play2dMusic(player, args)
	else
		local musicName = args.musicName
		local cover = args.cover or false
		local musicGroup = args.musicGroup or "SFX"
		local music = SoundService:FindFirstChild(musicGroup):FindFirstChild(musicName) :: Sound
		if music then
			if cover or not music.IsPlaying then
				music:Play()
			end
		else
			warn(`music {musicName} is not exist`)
		end
	end
end

function MusicSystem:Stop2dMusic(sender, player, args)
	if IsServer then
		if sender ~= SENDER then
			return
		end
		self.Client:Stop2dMusic(player, args)
	else
		local musicName = args.musicName
		local musicGroup = args.musicGroup or "SFX"
		local music = SoundService:FindFirstChild(musicGroup):FindFirstChild(musicName) :: Sound
		if music then
			music:Stop()
		end
	end
end

function MusicSystem:SetBgmVolume(volume)
	SoundService.bgm.Volume = volume * SoundService.bgm:GetAttribute("factor")
	for i = #LoopedMusic, 1, -1 do
		local music = LoopedMusic[i]
		if music.Parent then
			music.Volume = volume * music:GetAttribute("factor")
		else
			table.remove(LoopedMusic, i)
		end
	end
end

function MusicSystem:SetSfxVolume(volume)
	SoundService.SFX.Volume = volume * 0.5
	-- SoundService.pet.Volume = volume * 0.5
end

function MusicSystem:SetWeatherSfxVolume(volume)
	SoundService.weather.Volume = volume
end

function getSoundTemplate(musicGroup, musicName)
	if typeof(musicName) ~= "string" or musicName == "" then
		return nil
	end

	local soundGroup = SoundService:FindFirstChild(musicGroup)
	local sound = soundGroup and soundGroup:FindFirstChild(musicName)
	if not sound or not sound:IsA("Sound") or sound.SoundId == "" then
		return nil
	end

	return sound
end

function getSoundGroupVolume(musicGroup)
	local soundGroup = SoundService:FindFirstChild(musicGroup)
	if soundGroup and soundGroup:IsA("SoundGroup") then
		return soundGroup.Volume
	end

	return 1
end

return MusicSystem
