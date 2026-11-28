--!strict
-- All tunable numbers live here.

local Config = {}

--------------------------------------------------------------------------------
-- Huss gain rules (server-side). Huss comes from coins on the track; see Coins below.
--------------------------------------------------------------------------------
Config.Huss = {
	-- How often the server checks the Auto Huss pass (seconds).
	TickInterval = 0.1,
}

--------------------------------------------------------------------------------
-- Huss -> WalkSpeed curve. Displayed Huss grows forever; speed flattens out.
--   speed = Base + CurveScale * ln(1 + huss / CurveDivisor), capped at HardCap
--   Huss 10 ~ 44, 100 ~ 112, 1K ~ 200, 10K ~ 292, 100K ~ 384, 1M ~ 476
--------------------------------------------------------------------------------
Config.Speed = {
	Base = 16,
	CurveScale = 40,
	CurveDivisor = 10,
	HardCap = 500,
}

function Config.speedForHuss(huss: number): number
	local s = Config.Speed
	local speed = s.Base + s.CurveScale * math.log(1 + math.max(huss, 0) / s.CurveDivisor)
	return math.min(speed, s.HardCap)
end

--------------------------------------------------------------------------------
-- Huss sound + feel (client)
--------------------------------------------------------------------------------
Config.Sound = {
	-- Upload assets/huss.wav and assets/huss_triple.wav (Studio: View > Asset Manager >
	-- Bulk Import, or Creator Dashboard > Audio) and paste the ids like "rbxassetid://123".
	-- Until then a sound that ships with Roblox is used so it works out of the box.
	HussId = "rbxassetid://120105311693323",
	-- Played on milestone popups. Falls back to HussId when empty.
	HussTripleId = "rbxassetid://104031308573146",
	-- Coin "ching" layered on top of the huss when you grab a coin.
	CoinId = "rbxasset://sounds/electronicpingshort.wav",
	-- Seconds between huss sounds at walking speed / at max speed.
	SlowInterval = 0.85,
	FastInterval = 0.09,
	MinPlaybackSpeed = 0.9,
	MaxPlaybackSpeed = 1.7,
	MinVolume = 0.45,
	MaxVolume = 1.0, -- clamped so it stays funny, not painful
	PitchJitter = 0.06, -- random +/- per huss so it doesn't sound like a loop
	-- Optional party music for The Party Street (0 = none). Paste an audio asset id number.
	PartyMusicId = 0,
	-- Looping background music everywhere (assets/bgm_loop.wav, the music from the huss video).
	-- Empty string = no music.
	BgmId = "rbxassetid://106251651315624",
	BgmVolume = 0.35,
	-- BGM fades to this volume in The Party Street when PartyMusicId is set, so the speakers win.
	BgmPartyVolume = 0.08,
}

Config.Camera = {
	BaseFOV = 70,
	MaxFOV = 110,
	-- Speed lines appear above this speed.
	SpeedLinesFrom = 90,
	-- Camera shake starts above this speed.
	ShakeFrom = 300,
}

Config.Popups = {
	-- Max "+N" popups per second (gains in between are summed into the next one).
	MaxPerSecond = 7,
}

-- Milestone popups when Huss first crosses these values this run.
Config.Milestones = {
	{ Huss = 100, Text = "HUSS 100" },
	{ Huss = 500, Text = "HUSS 500!" },
	{ Huss = 1_000, Text = "HUSS 1K!!" },
	{ Huss = 5_000, Text = "LUNGS ON FIRE" },
	{ Huss = 10_000, Text = "HUSS 10K!!!" },
	{ Huss = 50_000, Text = "HUSSING TOO HARD" },
	{ Huss = 100_000, Text = "HUSS 100K" },
	{ Huss = 1_000_000, Text = "HUSS 1M?!" },
	{ Huss = 10_000_000, Text = "THE HUSS IS ETERNAL" },
	{ Huss = 1_000_000_000, Text = "HUSS GOD" },
}

--------------------------------------------------------------------------------
-- Worlds. Each is a straight track along -Z. Gates award Wins once per lap.
-- Section i = the stretch leading up to Gates[i]. ExpectedHuss sizes the course
-- for that section (platform lengths, coin values).
--------------------------------------------------------------------------------
Config.Track = {
	WorldSpacing = 4000, -- studs between world origins along X
	RoadWidth = 44,
	PlayWidth = 60, -- invisible walls keep you in this lane (obstacles span all of it)
	GroundWidth = 320, -- scenery width
	SpawnAreaLength = 120, -- grass behind the start line
	SafeZone = 150, -- warm-up runway before the first stage
	MarkerEvery = 250,
}

--------------------------------------------------------------------------------
-- Obby. The lane is a pit (lava / punch / space); the course is stages of
-- platforms over it with a checkpoint after every stage. Gaps are sized so they
-- stay jumpable at a "safe" speed for the section, and platforms get longer the
-- faster you're expected to be going.
--------------------------------------------------------------------------------
Config.Obby = {
	JumpVelocity = 50, -- Humanoid default JumpPower
	-- Safe Huss for gap sizing = max(world UnlockHuss * a, section ExpectedHuss * b).
	SafeUnlockFraction = 0.5,
	SafeSectionFraction = 0.25,
	-- Biggest gap = this x jump distance at the safe speed, easy -> hard.
	GapFractionEasy = 0.28,
	GapFractionHard = 0.5,
	MinGap = 3,
	MaxGap = 70,
	PitTop = -14, -- top of the lava / void
	FallY = -8, -- HumanoidRootPart below this = fell
	FallHussLoss = 0.01, -- of Huss, per fall
	-- Runway (safe ground with coins) after every stage.
	RunwaySeconds = 0.9,
	RunwayMin = 34,
	RunwayMax = 320,
	-- Don't start a stage unless this many jump-lengths fit before the next gate.
	StageRoomJumps = 4,
	StageRoomMin = 90,
	StageRoomMax = 500,
	-- Hitting these sends you back to your checkpoint (others just knock you down).
	Deadly = { Laser = true, Spinner = true, KillRow = true } :: { [string]: boolean },
	-- Standing this far outside the lane (on the grass) sends you back to your checkpoint.
	OutOfBoundsSlack = 2,
}

--------------------------------------------------------------------------------
-- Difficulty: 0 at the first stage of Huss Valley, 1 at the end of the Moon
-- (each world covers a third, rising along its length). Every stage reads it to
-- pick how wide, slow and forgiving to be. Built for ~10 year olds: the start
-- should be easy for a little kid.
--------------------------------------------------------------------------------
Config.Difficulty = {
	-- A stage type only shows up once difficulty reaches this.
	Unlock = {
		Coins = 0, Hurdle = 0, PlatformHop = 0, Boost = 0.02, LaunchGap = 0.04,
		TrussWall = 0.07, Wall = 0.09, Tightrope = 0.12, Peels = 0.14, MovingPlatforms = 0.17,
		FallingTiles = 0.2, Limbo = 0.23, Mover = 0.25, KillTiles = 0.28, HurdleRun = 0.31,
		Doors = 0.34, SlideWall = 0.38, Wrecking = 0.4, Sweeper = 0.44, Conveyor = 0.5, Laser = 0.55,
	} :: { [string]: number },
	-- The first few stages of the game are always one of these.
	WarmupStages = 3,
	Warmup = { "PlatformHop", "Coins", "Hurdle" },
}

export type GateDef ={ Distance: number, Wins: number, ExpectedHuss: number }
export type WorldDef = {
	Name: string,
	Theme: string,
	UnlockHuss: number,
	Length: number,
	Gates: { GateDef },
}

Config.Worlds = {
	{
		Name = "Huss Valley",
		Theme = "Valley",
		UnlockHuss = 0,
		Length = 4000,
		Gates = {
			{ Distance = 800, Wins = 1, ExpectedHuss = 0 },
			{ Distance = 1800, Wins = 2, ExpectedHuss = 40 },
			{ Distance = 3000, Wins = 4, ExpectedHuss = 150 },
			{ Distance = 4000, Wins = 8, ExpectedHuss = 400 },
		},
	},
	{
		Name = "The Party Street",
		Theme = "Party",
		UnlockHuss = 2_000,
		Length = 8000,
		Gates = {
			{ Distance = 1500, Wins = 10, ExpectedHuss = 1_500 },
			{ Distance = 3500, Wins = 20, ExpectedHuss = 3_000 },
			{ Distance = 5500, Wins = 35, ExpectedHuss = 6_000 },
			{ Distance = 8000, Wins = 60, ExpectedHuss = 10_000 },
		},
	},
	{
		Name = "The Moon",
		Theme = "Moon",
		UnlockHuss = 25_000,
		Length = 12000,
		Gates = {
			{ Distance = 3000, Wins = 100, ExpectedHuss = 20_000 },
			{ Distance = 6000, Wins = 200, ExpectedHuss = 40_000 },
			{ Distance = 9000, Wins = 350, ExpectedHuss = 80_000 },
			{ Distance = 12000, Wins = 600, ExpectedHuss = 150_000 },
		},
	},
} :: { WorldDef }

Config.MoonGravityScale = 0.3

--------------------------------------------------------------------------------
-- Ragdoll: how hard trips/catches throw you and how floppy the body is.
--------------------------------------------------------------------------------
Config.Ragdoll = {
	FlingScale = 0.45, -- multiplier on every fling velocity
	MaxHorizontal = 40, -- studs/s cap on sideways/forward fling after scaling
	MaxUp = 30, -- studs/s cap on upward fling after scaling
	Spin = 2.5, -- max random tumble (rad/s) per axis
	JointFriction = 12, -- resists limbs swinging freely
	SettleDelay = 0.4, -- seconds before we start bleeding off slide/tumble
	SettleDamping = 0.9, -- per-frame (60fps) velocity keep once settling
	-- { UpperAngle, TwistLimit } in degrees, by joint name; Default for the rest
	Joints = {
		Neck = { 25, 15 },
		Waist = { 15, 10 },
		LeftShoulder = { 55, 30 },
		RightShoulder = { 55, 30 },
		["Left Shoulder"] = { 55, 30 },
		["Right Shoulder"] = { 55, 30 },
		LeftHip = { 40, 15 },
		RightHip = { 40, 15 },
		["Left Hip"] = { 40, 15 },
		["Right Hip"] = { 40, 15 },
		Default = { 30, 15 }, -- elbows, knees, wrists, ankles
	},
}

--------------------------------------------------------------------------------
-- Coins: the only way to earn Huss while running. The server checks every pickup.
-- Coin value = max(MinValue, ExpectedHuss of the section * ValueFraction), then
-- x your Huss multiplier x combo bonus.
--------------------------------------------------------------------------------
Config.Coins = {
	MinValue = 3,
	ValueFraction = 0.0008,
	MegaMultiplier = 10, -- big coins in risky spots
	MegaChance = 0.35, -- per obstacle that has a risky spot
	-- Coin rows fill the road between obstacles.
	RowEvery = 42, -- studs between row starts
	RowChance = 0.75,
	PerRow = 5,
	Spacing = 7, -- studs between coins in a row
	PickupRadius = 4, -- sideways; the Coin Magnet upgrade adds to this
	Height = 3, -- coin center above the road
}

--------------------------------------------------------------------------------
-- Obstacles (server checks every hit; parts are visual only)
--------------------------------------------------------------------------------
Config.Obstacles = {
	GateClearance = 35, -- keep obstacles off the gates
	Leniency = 0.6, -- studs of forgiveness on every hitbox

	HurdleHeight = 2.2,
	-- Hurdle Run: 3 hurdles spaced so you land between them.
	HurdleRunCount = 3,
	HurdleRunSeconds = 0.6, -- spacing = max(HurdleRunMinGap, speed * this)
	HurdleRunMinGap = 16,

	WallHeight = 14,
	WallGap = 13,
	-- Sliding Wall: the gap moves side to side.
	SlideWallPeriodMin = 3.0,
	SlideWallPeriodMax = 4.8,

	MoverSize = Vector3.new(12, 4, 4),
	MoverPeriodMin = 2.6,
	MoverPeriodMax = 4.4,
	WreckingBallSize = 7,

	-- Spinner: a hurdle-height bar spinning around a hub. Jump it or time it.
	SpinnerHeight = 2.2,
	SpinnerPeriodMin = 2.2,
	SpinnerPeriodMax = 3.4,

	-- Laser gate: full-width beams that blink. Pure timing, jumping won't save you.
	LaserPeriodMin = 1.8,
	LaserPeriodMax = 2.8,
	LaserDuty = 0.45, -- fraction of the cycle the beams are on
	LaserWarn = 0.35, -- seconds of flicker before they turn on
	LaserHeight = 7,

	-- Limbo bar: bobs up and down. Jump it when low, run under when high.
	LimboLow = 1.0, -- bar center at its lowest
	LimboHigh = 9.5, -- bar center at its highest
	LimboThickness = 1,
	LimboPeriodMin = 2.0,
	LimboPeriodMax = 3.2,
	BodyHeight = 5, -- feet to head, for limbo checks

	-- Banana peels scattered on the road. Step on one = slip.
	PeelCountMin = 4,
	PeelCountMax = 8,
	PeelRadius = 1.6,
	PeelFieldLength = 40,

	JumpPadLaunch = 105, -- upward velocity (moon gravity makes this huge)
	BoostSeconds = 3,
	BoostMultiplier = 1.5,
	BoostCap = 600, -- boosted speed may exceed the normal hard cap a bit

	TripTime = 1.4,
	TripHussLoss = 0.02,

	ComboMax = 20,
	ComboCoinBonus = 0.1, -- +10% coin Huss per combo
	ComboWinsBonus = 0.05, -- +5% gate Wins per combo

	-- Obby stages over the pit.
	HopCountMin = 4, -- Platform Hop: floating blocks
	HopCountMax = 7,
	BeamSegments = 4, -- Tightrope: zigzag beams
	MovingCount = 4, -- Moving Platforms: slide sideways / bob up and down
	FallingRows = 6, -- Falling Tiles: vanish after you step on them
	FallingDelay = 0.35, -- seconds before a touched tile drops
	FallingRespawn = 2.5,
	KillColumns = 4, -- Kill Tiles: don't step on red
	ConveyorSegments = 3, -- Conveyor: belts that shove you sideways off a narrow strip
	ConveyorSpeedFraction = 0.25, -- of section speed
	ClimbHeight = 16, -- Truss Wall
	DoorCount = 3, -- Pick a Door: some floors are fake
	LaunchAirtime = 1.07, -- seconds in the air off a launch pad (earth gravity)

	-- Weighted mix per world theme. Ground kinds sit on a runway, the rest are
	-- platforms over the pit.
	Mix = {
		Valley = {
			Hurdle = 8, HurdleRun = 5, Wall = 5, SlideWall = 3, Mover = 5, Peels = 6, Limbo = 3, Laser = 0,
			Coins = 4, Boost = 3,
			PlatformHop = 14, Tightrope = 8, MovingPlatforms = 8, FallingTiles = 6, KillTiles = 8,
			Sweeper = 5, Conveyor = 4, TrussWall = 4, Doors = 4, LaunchGap = 5,
		},
		Party = {
			Hurdle = 3, HurdleRun = 4, Wall = 3, SlideWall = 5, Mover = 5, Peels = 5, Limbo = 5, Laser = 6,
			Coins = 3, Boost = 3,
			PlatformHop = 10, Tightrope = 7, MovingPlatforms = 9, FallingTiles = 8, KillTiles = 8,
			Sweeper = 7, Conveyor = 6, TrussWall = 3, Doors = 5, LaunchGap = 5,
		},
		Moon = {
			Hurdle = 3, HurdleRun = 5, Wall = 3, SlideWall = 5, Mover = 4, Peels = 3, Limbo = 5, Laser = 8,
			Coins = 3, Boost = 3,
			PlatformHop = 12, Tightrope = 6, MovingPlatforms = 9, FallingTiles = 7, KillTiles = 6,
			Sweeper = 8, Conveyor = 5, TrussWall = 2, Doors = 5, LaunchGap = 9,
		},
	} :: { [string]: { [string]: number } },
}

--------------------------------------------------------------------------------
-- Rebirth
--------------------------------------------------------------------------------
Config.Rebirth = {
	BaseCost = 50_000, -- Huss needed for rebirth #1
	CostGrowth = 1.0, -- cost = BaseCost * (1 + rebirths * CostGrowth)
	MultiplierPerRebirth = 0.5, -- permanent +0.5x Huss per rebirth
}

function Config.rebirthCost(rebirths: number): number
	return math.floor(Config.Rebirth.BaseCost * (1 + rebirths * Config.Rebirth.CostGrowth))
end

--------------------------------------------------------------------------------
-- Upgrades bought with Wins
--------------------------------------------------------------------------------
export type UpgradeDef = {
	Id: string,
	Name: string,
	Description: string,
	BaseCost: number,
	CostGrowth: number,
	MaxLevel: number,
	PerLevel: number,
}

Config.Upgrades = {
	{
		Id = "Lungs",
		Name = "Bigger Lungs",
		Description = "+0.25x Huss per level",
		BaseCost = 10,
		CostGrowth = 1.6,
		MaxLevel = 25,
		PerLevel = 0.25,
	},
	{
		Id = "Magnet",
		Name = "Coin Magnet",
		Description = "+0.6 studs coin pickup reach per level",
		BaseCost = 25,
		CostGrowth = 1.8,
		MaxLevel = 10,
		PerLevel = 0.6,
	},
} :: { UpgradeDef }

function Config.upgradeCost(def: UpgradeDef, level: number): number
	return math.floor(def.BaseCost * def.CostGrowth ^ level)
end

--------------------------------------------------------------------------------
-- Trails
--------------------------------------------------------------------------------
export type TrailDef = { Id: string, Name: string, Cost: number, VIPOnly: boolean?, Colors: { Color3 } }

Config.Trails = {
	{ Id = "Dust", Name = "Dust", Cost = 0, Colors = { Color3.fromRGB(196, 164, 120), Color3.fromRGB(140, 110, 80) } },
	{ Id = "Bubblegum", Name = "Bubblegum", Cost = 30, Colors = { Color3.fromRGB(255, 120, 200), Color3.fromRGB(255, 200, 240) } },
	{ Id = "Fire", Name = "Fire", Cost = 150, Colors = { Color3.fromRGB(255, 220, 60), Color3.fromRGB(255, 60, 20) } },
	{
		Id = "Rainbow",
		Name = "Rainbow",
		Cost = 600,
		Colors = {
			Color3.fromRGB(255, 60, 60),
			Color3.fromRGB(255, 200, 40),
			Color3.fromRGB(60, 220, 90),
			Color3.fromRGB(60, 140, 255),
			Color3.fromRGB(190, 80, 255),
		},
	},
	{ Id = "Galaxy", Name = "Galaxy", Cost = 2500, Colors = { Color3.fromRGB(40, 0, 90), Color3.fromRGB(120, 60, 255), Color3.fromRGB(255, 255, 255) } },
	{ Id = "Gold", Name = "Golden (VIP)", Cost = 0, VIPOnly = true, Colors = { Color3.fromRGB(255, 215, 0), Color3.fromRGB(255, 250, 200) } },
} :: { TrailDef }

--------------------------------------------------------------------------------
-- Monetization. Create these in the Creator Dashboard and paste the ids.
-- While an id is 0 the button shows but purchases are faked in Studio only.
--------------------------------------------------------------------------------
Config.GamePasses = {
	DoubleHuss = 0,
	AutoHuss = 0,
	VIP = 0,
}

Config.Products = {
	Huss1000 = 0,
	SkipWorld = 0,
	Revive = 0,
}

Config.PassEffects = {
	DoubleHussMultiplier = 2,
	AutoHussPerSecond = 5, -- Huss per second while standing still (x multiplier)
	VIPWinsBonus = 0.10,
}

Config.ProductEffects = {
	HussBoost = 1000,
}

--------------------------------------------------------------------------------
-- Saving
--------------------------------------------------------------------------------
Config.Data = {
	StoreName = "HussPlayerData_v1",
	AutosaveInterval = 60,
	SessionLockTimeout = 1800, -- seconds before a lock from a crashed server is considered stale
	LoadAttempts = 5,
	SaveAttempts = 4,
}

--------------------------------------------------------------------------------
-- Studio-only testing helpers. Ignored in live servers.
--------------------------------------------------------------------------------
Config.Debug = {
	-- Every player starts with this much Huss in Studio (0 = off).
	StudioStartingHuss = 0,
	-- In Studio, buttons for passes/products with id 0 grant for free so you can test.
	StudioFakePurchases = true,
}

return Config
