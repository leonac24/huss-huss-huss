--!strict
-- Looping background music for the whole game. Ducks under The Party Street speakers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local SC = Config.Sound

if SC.BgmId == "" then
	return
end

local player = Players.LocalPlayer

local music = Instance.new("Sound")
music.Name = "BackgroundMusic"
music.SoundId = SC.BgmId
music.Looped = true
music.Volume = 0
music.Parent = SoundService
music:Play()

local function targetVolume(): number
	local world = player:GetAttribute("World")
	local def = Config.Worlds[if typeof(world) == "number" then world else 1]
	if SC.PartyMusicId ~= 0 and def and def.Theme == "Party" then
		return SC.BgmPartyVolume
	end
	return SC.BgmVolume
end

local function fadeTo(volume: number, seconds: number)
	TweenService:Create(music, TweenInfo.new(seconds, Enum.EasingStyle.Sine), { Volume = volume }):Play()
end

fadeTo(targetVolume(), 2)
player:GetAttributeChangedSignal("World"):Connect(function()
	fadeTo(targetVolume(), 1)
end)
