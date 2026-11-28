--!strict
-- Single source of truth for every player's saved profile and per-run state.
-- DataService loads/saves profiles; every other service reads and writes through here.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local ProfileSync = Remotes.event("ProfileSync")

export type Profile = {
	Huss: number,
	Wins: number,
	Rebirths: number,
	BestWorld: number,
	Upgrades: { [string]: number },
	OwnedTrails: { [string]: boolean },
	EquippedTrail: string,
	Receipts: { string },
}

-- Not saved. Reset on join; parts reset on lap / rebirth.
export type Run = {
	world: number,
	claimed: { [number]: boolean }, -- gates claimed this lap
	respawn: CFrame?, -- where the next character spawns
	lastDistance: number?, -- for gate crossing detection
	caught: boolean,
	lastLoss: number, -- Huss lost on the most recent fall / knockdown (for Revive)
	lastLossTime: number,
	hussRemainder: number, -- fractional Huss from multipliers
	passes: { [string]: boolean },
	tripped: boolean, -- ragdolled by an obstacle
	combo: number, -- clean obstacles in a row
	boostUntil: number, -- os.clock() when a boost pad wears off
	coins: { [number]: boolean }, -- coin ids collected this lap
	checkpoint: number, -- distance of the furthest checkpoint this lap
	stage: number, -- obby stage number of that checkpoint
	pivots: number, -- bumps every teleport so trackers can reset
}

local PlayerData = {}

local profiles: { [Player]: Profile } = {}
local runs: { [Player]: Run } = {}
local syncQueued: { [Player]: boolean } = {}
local saver: ((Player) -> boolean)? = nil

local loadedEvent = Instance.new("BindableEvent")
local changedEvent = Instance.new("BindableEvent")

-- (player)
PlayerData.Loaded = loadedEvent.Event
-- (player, key)
PlayerData.Changed = changedEvent.Event

local MIRRORED = { Huss = true, Wins = true, Rebirths = true }

function PlayerData.defaultProfile(): Profile
	return {
		Huss = 0,
		Wins = 0,
		Rebirths = 0,
		BestWorld = 1,
		Upgrades = {},
		OwnedTrails = { Dust = true },
		EquippedTrail = "Dust",
		Receipts = {},
	}
end

local function upgradeDef(id: string): Config.UpgradeDef?
	for _, def in Config.Upgrades do
		if def.Id == id then
			return def
		end
	end
	return nil
end

function PlayerData.get(player: Player): Profile?
	return profiles[player]
end

function PlayerData.run(player: Player): Run?
	return runs[player]
end

function PlayerData.hasPass(player: Player, name: string): boolean
	local run = runs[player]
	return run ~= nil and run.passes[name] == true
end

function PlayerData.upgradeLevel(player: Player, id: string): number
	local p = profiles[player]
	return if p then p.Upgrades[id] or 0 else 0
end

function PlayerData.multiplier(player: Player): number
	local p = profiles[player]
	if not p then
		return 1
	end
	local m = 1 + p.Rebirths * Config.Rebirth.MultiplierPerRebirth
	local lungs = upgradeDef("Lungs")
	if lungs then
		m *= 1 + PlayerData.upgradeLevel(player, "Lungs") * lungs.PerLevel
	end
	if PlayerData.hasPass(player, "DoubleHuss") then
		m *= Config.PassEffects.DoubleHussMultiplier
	end
	return m
end

function PlayerData.winsMultiplier(player: Player): number
	return if PlayerData.hasPass(player, "VIP") then 1 + Config.PassEffects.VIPWinsBonus else 1
end

-- Sideways coin pickup reach (base + Coin Magnet upgrade).
function PlayerData.coinReach(player: Player): number
	local magnet = upgradeDef("Magnet")
	local bonus = if magnet then PlayerData.upgradeLevel(player, "Magnet") * magnet.PerLevel else 0
	return Config.Coins.PickupRadius + bonus
end

local function snapshot(player: Player): { [string]: any }
	local p = profiles[player]
	local run = runs[player]
	if not (p and run) then
		return {}
	end
	return {
		Wins = p.Wins,
		Rebirths = p.Rebirths,
		BestWorld = p.BestWorld,
		Upgrades = table.clone(p.Upgrades),
		OwnedTrails = table.clone(p.OwnedTrails),
		EquippedTrail = p.EquippedTrail,
		Passes = table.clone(run.passes),
		Multiplier = PlayerData.multiplier(player),
		WinsMultiplier = PlayerData.winsMultiplier(player),
		RebirthCost = Config.rebirthCost(p.Rebirths),
		World = run.world,
	}
end

-- Push non-Huss state to the client (coalesced to once per frame).
function PlayerData.sync(player: Player)
	if syncQueued[player] then
		return
	end
	syncQueued[player] = true
	task.defer(function()
		syncQueued[player] = nil
		if profiles[player] and player.Parent then
			player:SetAttribute("HussMultiplier", PlayerData.multiplier(player))
			player:SetAttribute("VIP", PlayerData.hasPass(player, "VIP"))
			ProfileSync:FireClient(player, snapshot(player))
		end
	end)
end

local function fireChanged(player: Player, key: string)
	local p = profiles[player]
	if p and MIRRORED[key] then
		local ls = player:FindFirstChild("leaderstats")
		local v = ls and ls:FindFirstChild(key) :: IntValue?
		if v then
			v.Value = math.floor((p :: any)[key])
		end
	end
	changedEvent:Fire(player, key)
	if key ~= "Huss" then
		PlayerData.sync(player)
	end
end

-- Generic setter for top-level profile keys.
function PlayerData.set(player: Player, key: string, value: any)
	local p = profiles[player]
	if not p then
		return
	end
	(p :: any)[key] = value
	fireChanged(player, key)
end

-- Fire Changed without touching the profile (e.g. "Boost" for HussService).
function PlayerData.notifyChanged(player: Player, key: string)
	changedEvent:Fire(player, key)
end

-- Call after mutating nested tables (Upgrades, OwnedTrails...) directly.
function PlayerData.touch(player: Player, key: string)
	fireChanged(player, key)
end

-- Adds Huss; fractional amounts accumulate. Returns whole Huss actually added.
function PlayerData.addHuss(player: Player, amount: number): number
	local p = profiles[player]
	local run = runs[player]
	if not (p and run) or amount <= 0 then
		return 0
	end
	local total = run.hussRemainder + amount
	local whole = math.floor(total)
	run.hussRemainder = total - whole
	if whole > 0 then
		p.Huss += whole
		fireChanged(player, "Huss")
	end
	return whole
end

function PlayerData.setHuss(player: Player, value: number)
	local p = profiles[player]
	if not p then
		return
	end
	p.Huss = math.max(0, math.floor(value))
	fireChanged(player, "Huss")
end

function PlayerData.addWins(player: Player, amount: number)
	local p = profiles[player]
	if not p then
		return
	end
	p.Wins += math.max(0, math.floor(amount))
	fireChanged(player, "Wins")
end

function PlayerData.setPass(player: Player, name: string, owned: boolean)
	local run = runs[player]
	if not run then
		return
	end
	run.passes[name] = owned
	changedEvent:Fire(player, "Passes")
	PlayerData.sync(player)
end

function PlayerData.setWorld(player: Player, world: number)
	local run = runs[player]
	if not run then
		return
	end
	run.world = world
	player:SetAttribute("World", world)
	changedEvent:Fire(player, "World")
	PlayerData.sync(player)
end

local function makeLeaderstats(player: Player, p: Profile)
	local old = player:FindFirstChild("leaderstats")
	if old then
		old:Destroy()
	end
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	for _, key in { "Huss", "Wins", "Rebirths" } do
		local v = Instance.new("IntValue")
		v.Name = key
		v.Value = math.floor((p :: any)[key])
		v.Parent = ls
	end
	ls.Parent = player
end

-- Called by DataService once the profile is loaded (or created).
function PlayerData.register(player: Player, profile: Profile)
	if RunService:IsStudio() and Config.Debug.StudioStartingHuss > 0 then
		profile.Huss = math.max(profile.Huss, Config.Debug.StudioStartingHuss)
	end
	-- "Huss Capacity" (max steps/sec) became "Coin Magnet" when Huss moved to coins.
	if profile.Upgrades.Capacity then
		profile.Upgrades.Magnet = math.max(profile.Upgrades.Magnet or 0, profile.Upgrades.Capacity)
		profile.Upgrades.Capacity = nil
	end
	profiles[player] = profile
	runs[player] = {
		world = 1,
		claimed = {},
		respawn = nil,
		lastDistance = nil,
		caught = false,
		lastLoss = 0,
		lastLossTime = 0,
		hussRemainder = 0,
		passes = {},
		tripped = false,
		combo = 0,
		boostUntil = 0,
		coins = {},
		checkpoint = 0,
		stage = 0,
		pivots = 0,
	}
	player:SetAttribute("World", 1)
	makeLeaderstats(player, profile)
	loadedEvent:Fire(player)
	PlayerData.sync(player)
end

function PlayerData.unregister(player: Player)
	profiles[player] = nil
	runs[player] = nil
	syncQueued[player] = nil
end

function PlayerData.isLoaded(player: Player): boolean
	return profiles[player] ~= nil
end

-- Runs fn for every loaded player now and every player loaded later.
function PlayerData.onLoaded(fn: (Player) -> ())
	loadedEvent.Event:Connect(fn)
	for player in profiles do
		task.spawn(fn, player)
	end
end

function PlayerData.waitForProfile(player: Player, timeout: number): Profile?
	local start = os.clock()
	while not profiles[player] do
		if player.Parent ~= Players or os.clock() - start > timeout then
			return nil
		end
		task.wait(0.1)
	end
	return profiles[player]
end

function PlayerData.setSaver(fn: (Player) -> boolean)
	saver = fn
end

-- Saves immediately. Returns true only if the save succeeded.
function PlayerData.saveNow(player: Player): boolean
	if not saver then
		return false
	end
	return saver(player)
end

return PlayerData
