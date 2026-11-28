--!strict
-- Obstacles, pads and Huss coins on every track.
-- Parts are visual only (CanCollide off); the server decides every hit by checking
-- where the player crossed each obstacle's line (interpolated, so it works at
-- any speed). Hit = trip ragdoll; clean pass = +combo. Coins are the only way
-- to earn Huss while running.
--
-- Moving hazards use the formulas in Shared/Hazards so the client animation
-- matches what the server checks.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Tracks = require(Shared:WaitForChild("Tracks"))
local Hazards = require(Shared:WaitForChild("Hazards"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local Ragdoll = require(script.Parent:WaitForChild("Ragdoll"))
local World = require(script.Parent:WaitForChild("World"))

local ObstacleEvent = Remotes.event("ObstacleEvent")
local HussGained = Remotes.event("HussGained")

local OC = Config.Obstacles
local CC = Config.Coins
local HALF = Config.Track.PlayWidth / 2
local COIN_RADIUS = 1.6
local MEGA_RADIUS = 3

type Obstacle = {
	kind: string,
	id: number,
	d: number, -- distance along the track
	x: number, -- center offset (pads/coins/peels/hubs) or gap center (walls)
	y: number, -- coin height / wrecking ball pivot height / limbo middle
	amp: number,
	period: number,
	phase: number,
	size: number, -- spinner arm length / wrecking ball diameter / limbo bob amp
	value: number, -- coin Huss
	mega: boolean,
	mask: { boolean }?, -- kill tile rows: which columns are deadly
}

-- What a stage builder needs to know about the section it's in.
type Ctx = {
	speed: number, -- expected speed here
	jump: number, -- studs one jump covers at that speed
	gapMax: number, -- biggest gap that's jumpable at the section's safe speed
	safeSpeed: number,
	airtime: number,
	room: number, -- studs available before the next gate
	color: Color3, -- this stage's platform color
	diff: number, -- 0 = first stage of the game (little-kid easy), 1 = end of the Moon
}

-- Blend from the easy value to the hard value by difficulty.
local function ease(c: Ctx, easy: number, hard: number): number
	return easy + (hard - easy) * c.diff
end

-- Moving hazards run slower when it's easy (up to ~1.9x the period).
local function slow(c: Ctx): number
	return ease(c, 1.9, 1)
end

local byWorld: { [number]: { Obstacle } } = {}

--------------------------------------------------------------------------------
-- Building helpers
--------------------------------------------------------------------------------
local function part(props: { [string]: any }, parent: Instance): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

local function label(target: BasePart, text: string, face: Enum.NormalId, color: Color3?)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.LightInfluence = 0
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 20
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = color or Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.2
	t.Text = text
	t.Parent = gui
	gui.Parent = target
end

-- Tags a part for client animation (see ObstacleFX). Attributes carry the formula inputs.
local function animate(p: BasePart, anim: string, world: number, attrs: { [string]: any })
	p:SetAttribute("Anim", anim)
	p:SetAttribute("World", world)
	for k, v in attrs do
		p:SetAttribute(k, v)
	end
	CollectionService:AddTag(p, "Hazard")
end

type Theme = { Wall: Color3, Mover: Color3, Accent: Color3 }
local THEME_COLORS: { [string]: Theme } = {
	Valley = { Wall = Color3.fromRGB(150, 110, 80), Mover = Color3.fromRGB(120, 80, 45), Accent = Color3.fromRGB(255, 170, 40) },
	Party = { Wall = Color3.fromRGB(255, 120, 200), Mover = Color3.fromRGB(255, 90, 170), Accent = Color3.fromRGB(120, 80, 255) },
	Moon = { Wall = Color3.fromRGB(170, 170, 180), Mover = Color3.fromRGB(200, 200, 210), Accent = Color3.fromRGB(80, 220, 255) },
}

local nextId = 0
local function obstacle(kind: string, d: number): Obstacle
	nextId += 1
	return {
		kind = kind,
		id = nextId,
		d = d,
		x = 0,
		y = 0,
		amp = 0,
		period = 1,
		phase = 0,
		size = 0,
		value = 0,
		mega = false,
	}
end

--------------------------------------------------------------------------------
-- World generation
--------------------------------------------------------------------------------
local function buildWorld(world: number, folder: Folder): { Obstacle }
	local def = Config.Worlds[world]
	local o = Tracks.origin(world)
	local theme = def.Theme
	local colors = THEME_COLORS[theme] or THEME_COLORS.Valley
	local mix = OC.Mix[theme] or OC.Mix.Valley
	local rng = Random.new(world * 7919)
	local list: { Obstacle } = {}
	local coinValue = 0 -- set per section in the main loop

	local function z(d: number): number
		return o.Z - d
	end

	local function nearGate(d: number, span: number): boolean
		for _, g in def.Gates do
			if d < g.Distance + OC.GateClearance and d + span > g.Distance - OC.GateClearance then
				return true
			end
		end
		return false
	end

	local unlock = Config.Difficulty.Unlock
	local function unlocked(kind: string, diff: number): boolean
		return diff >= (unlock[kind] or 0)
	end

	-- Weighted pick among the stage types unlocked at this difficulty.
	local function pick(diff: number): string
		local total = 0
		for kind, w in mix do
			if unlocked(kind, diff) then
				total += w
			end
		end
		local r = rng:NextNumber() * total
		for kind, w in mix do
			if unlocked(kind, diff) then
				r -= w
				if r <= 0 then
					return kind
				end
			end
		end
		return "PlatformHop"
	end

	----------------------------------------------------------------------------
	-- Coins
	----------------------------------------------------------------------------
	local function coin(d: number, x: number, y: number, mega: boolean)
		if nearGate(d, 1) or d > def.Length - 20 then
			return
		end
		local ob = obstacle("Coin", d)
		ob.x = math.clamp(x, -HALF + 2, HALF - 2)
		ob.y = y
		ob.mega = mega
		ob.value = if mega then coinValue * CC.MegaMultiplier else coinValue
		table.insert(list, ob)

		local scale = if mega then MEGA_RADIUS / COIN_RADIUS else 1
		-- Cylinder axis is X; turn it so the coin faces down the track.
		local cf = CFrame.new(o.X + ob.x, y, z(d)) * CFrame.Angles(0, math.pi / 2, 0)
		local rim = part({
			Name = "HussCoin",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.45, 3.2, 3.2) * scale,
			CFrame = cf,
			Color = if mega then Color3.fromRGB(255, 150, 20) else Color3.fromRGB(232, 168, 20),
			Material = Enum.Material.Metal,
			Reflectance = 0.25,
			CastShadow = false,
		}, folder)
		-- Raised, brighter center so it reads as a stamped coin from the side.
		part({
			Name = "Face",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.65, 2.4, 2.4) * scale,
			CFrame = cf,
			Color = if mega then Color3.fromRGB(255, 235, 90) else Color3.fromRGB(255, 214, 60),
			Material = Enum.Material.Neon,
			CastShadow = false,
		}, rim)
		if mega then
			local sparkles = Instance.new("Sparkles")
			sparkles.SparkleColor = Color3.fromRGB(255, 240, 150)
			sparkles.Parent = rim
		end
		rim:SetAttribute("CoinId", ob.id)
		rim:SetAttribute("World", world)
		rim:SetAttribute("Mega", mega)
		CollectionService:AddTag(rim, "HussCoin")
	end

	local function coinRow(d: number)
		local n = CC.PerRow
		local span = (n - 1) * CC.Spacing
		if nearGate(d, span) or d + span > def.Length - 20 then
			return
		end
		local edge = HALF - 4
		local pattern = rng:NextInteger(1, 5)
		local base = rng:NextNumber(-edge + 4, edge - 4)
		local dir = if rng:NextNumber() < 0.5 then -1 else 1
		local wave = rng:NextNumber(0, math.pi * 2)
		for i = 0, n - 1 do
			local cd = d + i * CC.Spacing
			if pattern == 1 then -- straight line
				coin(cd, base, CC.Height, false)
			elseif pattern == 2 then -- zigzag
				coin(cd, base + (if i % 2 == 0 then -6 else 6), CC.Height, false)
			elseif pattern == 3 then -- diagonal sweep across the road
				coin(cd, dir * (-edge + 2 * edge * i / (n - 1)), CC.Height, false)
			elseif pattern == 4 then -- snake
				coin(cd, (edge - 6) * math.sin(wave + i * 0.9), CC.Height, false)
			else -- two lanes
				coin(cd, -12, CC.Height, false)
				coin(cd, 12, CC.Height, false)
			end
		end
	end

	-- An arc of coins over a jump: the top ones only count if you're in the air.
	local function coinArc(d: number, x: number, peak: number)
		for k = -2, 2 do
			local y = CC.Height + peak * (1 - (k / 2) ^ 2)
			coin(d + k * 3, x, y, false)
		end
	end

	local function maybeMega(d: number, x: number, y: number)
		if rng:NextNumber() < CC.MegaChance then
			coin(d, x, y, true)
		end
	end

	----------------------------------------------------------------------------
	-- Obstacles. Each returns how many studs of track it takes up.
	----------------------------------------------------------------------------
	local function hurdle(d: number)
		table.insert(list, obstacle("Hurdle", d))
		local h = OC.HurdleHeight
		part({ Size = Vector3.new(HALF * 2, 0.7, 0.8), CFrame = CFrame.new(o.X, h - 0.35, z(d)), Color = Color3.fromRGB(230, 40, 50) }, folder)
		part({ Size = Vector3.new(HALF * 2, 0.15, 0.85), CFrame = CFrame.new(o.X, h, z(d)), Color = Color3.new(1, 1, 1), Material = Enum.Material.Neon }, folder)
		for _, lx in { -HALF + 1, 0, HALF - 1 } do
			part({ Size = Vector3.new(0.5, h, 0.5), CFrame = CFrame.new(o.X + lx, h / 2, z(d)), Color = Color3.new(1, 1, 1) }, folder)
		end
	end

	local function sidePosts(d: number, height: number, color: Color3, material: Enum.Material?)
		for _, sx in { -HALF - 0.8, HALF + 0.8 } do
			part({
				Size = Vector3.new(1.6, height, 1.6),
				CFrame = CFrame.new(o.X + sx, height / 2, z(d)),
				Color = color,
				Material = material or Enum.Material.Metal,
			}, folder)
		end
	end

	local builders: { [string]: (number, Ctx) -> number } = {}

	builders.Hurdle = function(d: number, _c: Ctx): number
		hurdle(d)
		if rng:NextNumber() < 0.6 then
			coinArc(d, rng:NextNumber(-HALF + 6, HALF - 6), 5)
		end
		return 4
	end

	builders.HurdleRun = function(d: number, c: Ctx): number
		local gap = math.max(OC.HurdleRunMinGap, c.speed * OC.HurdleRunSeconds)
		local x = rng:NextNumber(-HALF + 6, HALF - 6)
		for i = 0, OC.HurdleRunCount - 1 do
			hurdle(d + i * gap)
			coinArc(d + i * gap, x, 5)
		end
		local sign = part({
			Size = Vector3.new(16, 3, 0.4),
			CFrame = CFrame.new(o.X, 9, z(d - 6)),
			Color = Color3.fromRGB(230, 40, 50),
		}, folder)
		label(sign, "HURDLE RUN x" .. OC.HurdleRunCount, Enum.NormalId.Back)
		return (OC.HurdleRunCount - 1) * gap + 4
	end

	builders.Wall = function(d: number, c: Ctx): number
		local ob = obstacle("Wall", d)
		ob.size = ease(c, 24, OC.WallGap) -- gap width
		local gapHalf = ob.size / 2
		ob.x = rng:NextNumber(-HALF + gapHalf + 1, HALF - gapHalf - 1)
		table.insert(list, ob)
		local wh = OC.WallHeight
		local leftEdge, rightEdge = ob.x - gapHalf, ob.x + gapHalf
		local lw = leftEdge + HALF
		local rw = HALF - rightEdge
		if lw > 0.5 then
			local w = part({ Size = Vector3.new(lw, wh, 2), CFrame = CFrame.new(o.X - HALF + lw / 2, wh / 2, z(d)), Color = colors.Wall }, folder)
			label(w, "SQUEEZE →", Enum.NormalId.Back)
		end
		if rw > 0.5 then
			local w = part({ Size = Vector3.new(rw, wh, 2), CFrame = CFrame.new(o.X + HALF - rw / 2, wh / 2, z(d)), Color = colors.Wall }, folder)
			label(w, "← SQUEEZE", Enum.NormalId.Back)
		end
		for _, ex in { leftEdge, rightEdge } do
			part({ Size = Vector3.new(0.5, wh, 2.2), CFrame = CFrame.new(o.X + ex, wh / 2, z(d)), Color = Color3.fromRGB(80, 255, 120), Material = Enum.Material.Neon }, folder)
		end
		-- Coins lead you into the gap.
		for k = -3, -1 do
			coin(d + k * 6, ob.x, CC.Height, false)
		end
		maybeMega(d + 4, ob.x, CC.Height)
		return 4
	end

	builders.SlideWall = function(d: number, c: Ctx): number
		local ob = obstacle("SlideWall", d)
		ob.size = ease(c, 20, OC.WallGap) -- gap width
		local gapHalf = ob.size / 2
		ob.amp = HALF - gapHalf - 1
		ob.period = rng:NextNumber(OC.SlideWallPeriodMin, OC.SlideWallPeriodMax) * slow(c)
		ob.phase = rng:NextNumber(0, math.pi * 2)
		table.insert(list, ob)
		local wh = OC.WallHeight
		local attrs = { CenterX = o.X, Half = HALF, GapHalf = gapHalf, Amp = ob.amp, Period = ob.period, Phase = ob.phase }
		-- The client resizes the two halves every frame so they stay inside the lane.
		for _, side in { "L", "R" } do
			local w = part({
				Name = "SlideWall" .. side,
				Size = Vector3.new(HALF - gapHalf, wh, 2),
				CFrame = CFrame.new(o.X + (if side == "L" then -1 else 1) * (HALF + gapHalf) / 2, wh / 2, z(d)),
				Color = colors.Wall,
				Material = Enum.Material.SmoothPlastic,
			}, folder)
			label(w, "IT MOVES", Enum.NormalId.Back)
			animate(w, "SlideWall" .. side, world, attrs)
		end
		for _, ex in { -gapHalf, gapHalf } do
			local post = part({
				Size = Vector3.new(0.5, wh, 2.2),
				CFrame = CFrame.new(o.X + ex, wh / 2, z(d)),
				Color = Color3.fromRGB(80, 255, 120),
				Material = Enum.Material.Neon,
			}, folder)
			animate(post, "Slide", world, { Amp = ob.amp, Period = ob.period, Phase = ob.phase })
		end
		maybeMega(d + 6, 0, CC.Height)
		return 4
	end

	builders.Mover = function(d: number, c: Ctx): number
		local ob = obstacle("Mover", d)
		local ms = OC.MoverSize
		ob.amp = HALF - ms.X / 2
		ob.period = rng:NextNumber(OC.MoverPeriodMin, OC.MoverPeriodMax) * slow(c)
		ob.phase = rng:NextNumber(0, math.pi * 2)
		table.insert(list, ob)
		local attrs = { Amp = ob.amp, Period = ob.period, Phase = ob.phase }
		if theme == "Valley" then
			local log = part({
				Name = "Log",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(ms.X, ms.Y, ms.Y),
				CFrame = CFrame.new(o.X, ms.Y / 2, z(d)),
				Color = colors.Mover,
				Material = Enum.Material.Wood,
			}, folder)
			animate(log, "Log", world, attrs)
		else
			local mover = part({
				Name = if theme == "Party" then "PartyGuest" else "Rover",
				Size = ms,
				CFrame = CFrame.new(o.X, ms.Y / 2, z(d)),
				Color = colors.Mover,
				Material = if theme == "Party" then Enum.Material.Neon else Enum.Material.Metal,
			}, folder)
			label(mover, if theme == "Party" then "🎉 PARTY GUEST 🎉" else "🛰 ROVER", Enum.NormalId.Back, Color3.fromRGB(30, 30, 30))
			animate(mover, "Slide", world, attrs)
		end
		return 4
	end

	builders.Wrecking = function(d: number, c: Ctx): number
		local ob = obstacle("Wrecking", d)
		local size = OC.WreckingBallSize
		ob.size = size
		ob.amp = HALF - 2
		ob.y = 40 -- pivot height
		ob.period = rng:NextNumber(OC.MoverPeriodMin + 0.6, OC.MoverPeriodMax + 0.8) * slow(c)
		ob.phase = rng:NextNumber(0, math.pi * 2)
		table.insert(list, ob)
		local length = ob.y - size / 2 - 0.3
		local attrs = { CenterX = o.X, Amp = ob.amp, Period = ob.period, Phase = ob.phase, PivotY = ob.y, Length = length }
		-- Frame it hangs from.
		sidePosts(d, ob.y + 1, Color3.fromRGB(70, 70, 80))
		part({ Size = Vector3.new(HALF * 2 + 3.2, 1.6, 1.6), CFrame = CFrame.new(o.X, ob.y + 0.2, z(d)), Color = Color3.fromRGB(70, 70, 80), Material = Enum.Material.Metal }, folder)
		local ball = part({
			Name = if theme == "Party" then "DiscoBall" elseif theme == "Moon" then "Asteroid" else "WreckingBall",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * size,
			CFrame = CFrame.new(o.X, ob.y - length, z(d)),
			Color = if theme == "Party" then Color3.fromRGB(220, 220, 240) elseif theme == "Moon" then Color3.fromRGB(120, 115, 110) else Color3.fromRGB(40, 40, 45),
			Material = if theme == "Party" then Enum.Material.Foil elseif theme == "Moon" then Enum.Material.Slate else Enum.Material.Metal,
			Reflectance = if theme == "Party" then 0.5 else 0,
		}, folder)
		animate(ball, "WreckingBall", world, attrs)
		local rope = part({
			Name = "Rope",
			Size = Vector3.new(0.35, 0.35, length),
			CFrame = CFrame.new(o.X, ob.y - length / 2, z(d)) * CFrame.Angles(math.pi / 2, 0, 0),
			Color = Color3.fromRGB(30, 30, 30),
			Material = Enum.Material.Metal,
		}, folder)
		animate(rope, "Rope", world, attrs)
		return 4
	end

	-- One or two spinning bars centered on line d. Used by the Sweeper stage.
	local function spinnerAt(d: number, c: Ctx): number
		local double = c.diff > 0.6 and rng:NextNumber() < 0.5
		local hubs = if double then { -HALF / 2, HALF / 2 } else { 0 }
		local armLength = if double then HALF / 2 - 0.5 else HALF - 1
		local period = rng:NextNumber(OC.SpinnerPeriodMin, OC.SpinnerPeriodMax) * slow(c)
		local phase = rng:NextNumber(0, math.pi * 2)
		local h = OC.SpinnerHeight
		for i, hx in hubs do
			local ob = obstacle("Spinner", d)
			ob.x = hx
			ob.size = armLength
			-- Double spinners turn opposite ways, a quarter turn apart.
			ob.period = if i == 2 then -period else period
			ob.phase = phase + (i - 1) * math.pi / 2
			table.insert(list, ob)
			local attrs = { PivotX = o.X + hx, PivotZ = z(d), Period = ob.period, Phase = ob.phase }
			local hub = part({
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(h, 3, 3),
				CFrame = CFrame.new(o.X + hx, h / 2, z(d)) * CFrame.Angles(0, 0, math.pi / 2),
				Color = colors.Accent,
				Material = Enum.Material.Neon,
			}, folder)
			animate(hub, "Spin", world, attrs)
			local arm = part({
				Size = Vector3.new(armLength * 2, 0.6, 0.8),
				CFrame = CFrame.new(o.X + hx, h - 0.3, z(d)),
				Color = Color3.fromRGB(255, 255, 255),
				Material = Enum.Material.SmoothPlastic,
			}, folder)
			animate(arm, "Spin", world, attrs)
			for _, ex in { -armLength, armLength } do
				local tip = part({
					Size = Vector3.new(1, 0.9, 1.1),
					CFrame = CFrame.new(o.X + hx + ex, h - 0.3, z(d)),
					Color = Color3.fromRGB(230, 40, 50),
					Material = Enum.Material.Neon,
				}, folder)
				animate(tip, "Spin", world, attrs)
			end
			-- Jump over the hub to grab the big one.
			maybeMega(d, hx, 6.5)
		end
		return armLength + 2
	end

	builders.Laser = function(d: number, c: Ctx): number
		local ob = obstacle("Laser", d)
		ob.period = rng:NextNumber(OC.LaserPeriodMin, OC.LaserPeriodMax) * slow(c)
		ob.phase = rng:NextNumber(0, 1)
		ob.size = ease(c, 0.3, OC.LaserDuty) -- fraction of the time the beams are on
		table.insert(list, ob)
		sidePosts(d, OC.LaserHeight + 1, Color3.fromRGB(50, 50, 60))
		local attrs = { Period = ob.period, Phase = ob.phase, Duty = ob.size, Warn = OC.LaserWarn * slow(c) }
		for _, y in { 1, 3.5, 6 } do
			local beam = part({
				Name = "Laser",
				Size = Vector3.new(HALF * 2, 0.3, 0.3),
				CFrame = CFrame.new(o.X, y, z(d)),
				Color = Color3.fromRGB(255, 30, 30),
				Material = Enum.Material.Neon,
				CastShadow = false,
			}, folder)
			animate(beam, "Laser", world, attrs)
		end
		local sign = part({
			Size = Vector3.new(14, 2.4, 0.4),
			CFrame = CFrame.new(o.X, OC.LaserHeight + 2.6, z(d)),
			Color = Color3.fromRGB(40, 40, 40),
		}, folder)
		label(sign, "⚡ WAIT FOR IT ⚡", Enum.NormalId.Back, Color3.fromRGB(255, 80, 80))
		-- Coins right through the beams.
		for k = -1, 1 do
			coin(d + k * 4, 0, CC.Height, false)
		end
		return 4
	end

	builders.Limbo = function(d: number, c: Ctx): number
		local ob = obstacle("Limbo", d)
		ob.y = (OC.LimboLow + OC.LimboHigh) / 2
		ob.size = (OC.LimboHigh - OC.LimboLow) / 2
		ob.period = rng:NextNumber(OC.LimboPeriodMin, OC.LimboPeriodMax) * slow(c)
		ob.phase = rng:NextNumber(0, math.pi * 2)
		table.insert(list, ob)
		sidePosts(d, OC.LimboHigh + 2, colors.Accent, Enum.Material.Neon)
		local bar = part({
			Name = "LimboBar",
			Size = Vector3.new(HALF * 2 + 1, OC.LimboThickness, 0.8),
			CFrame = CFrame.new(o.X, ob.y, z(d)),
			Color = Color3.fromRGB(255, 220, 40),
			Material = Enum.Material.Neon,
		}, folder)
		label(bar, "LIMBO", Enum.NormalId.Back, Color3.fromRGB(30, 30, 30))
		animate(bar, "Bob", world, { Amp = ob.size, Period = ob.period, Phase = ob.phase })
		coinRow(d - 2 * CC.Spacing)
		return 4
	end

	builders.Peels = function(d: number, c: Ctx): number
		local n = math.floor(ease(c, OC.PeelCountMin - 1, OC.PeelCountMax) + 0.5)
		local placed: { Vector2 } = {}
		local tries = 0
		while #placed < n and tries < 60 do
			tries += 1
			local p = Vector2.new(rng:NextNumber(-HALF + 2, HALF - 2), d + rng:NextNumber(0, OC.PeelFieldLength))
			local ok = true
			for _, q in placed do
				if (p - q).Magnitude < 6 then
					ok = false
					break
				end
			end
			if ok then
				table.insert(placed, p)
				local ob = obstacle("Peel", p.Y)
				ob.x = p.X
				table.insert(list, ob)
				local base = CFrame.new(o.X + p.X, 0.25, z(p.Y)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
				local yellow = Color3.fromRGB(255, 225, 50)
				part({ Name = "Peel", Shape = Enum.PartType.Ball, Size = Vector3.new(1.3, 0.55, 2.4), CFrame = base, Color = yellow }, folder)
				for k = 0, 2 do
					local flap = base * CFrame.Angles(0, k * math.pi * 2 / 3, 0) * CFrame.new(0, -0.05, 1.3) * CFrame.Angles(-0.25, 0, 0)
					part({ Size = Vector3.new(0.7, 0.15, 1.6), CFrame = flap, Color = yellow }, folder)
				end
				part({ Size = Vector3.new(0.3, 0.3, 0.5), CFrame = base * CFrame.new(0, 0.2, -1.3), Color = Color3.fromRGB(90, 60, 20) }, folder)
			end
		end
		local sign = part({
			Size = Vector3.new(12, 2.4, 0.4),
			CFrame = CFrame.new(o.X - HALF + 7, 6, z(d - 4)),
			Color = Color3.fromRGB(255, 225, 50),
		}, folder)
		label(sign, "🍌 CAREFUL 🍌", Enum.NormalId.Back, Color3.fromRGB(40, 30, 10))
		-- Coins snake through the peels.
		coinRow(d + 4)
		return OC.PeelFieldLength
	end

	local function pad(kind: string, d: number)
		local ob = obstacle(kind, d)
		ob.x = rng:NextNumber(-HALF + 7, HALF - 7)
		table.insert(list, ob)
		local isJump = kind == "JumpPad"
		local p = part({
			Name = kind,
			Size = Vector3.new(12, 0.4, if isJump then 8 else 14),
			CFrame = CFrame.new(o.X + ob.x, 0.3, z(d)),
			Color = if isJump then Color3.fromRGB(90, 255, 90) else Color3.fromRGB(60, 220, 255),
			Material = Enum.Material.Neon,
		}, folder)
		label(p, if isJump then "JUMP ⬆" else "BOOST >>>", Enum.NormalId.Top, Color3.fromRGB(20, 20, 20))
		return ob
	end

	builders.Boost = function(d: number, _c: Ctx): number
		local ob = pad("Boost", d)
		-- A straight line of coins to cash in on the boost.
		for i = 1, CC.PerRow + 2 do
			coin(d + 6 + i * CC.Spacing, ob.x, CC.Height, false)
		end
		return 8
	end

	builders.Coins = function(d: number, _c: Ctx): number
		coinRow(d)
		coinRow(d + CC.PerRow * CC.Spacing + 8)
		return 2 * CC.PerRow * CC.Spacing + 8
	end

	----------------------------------------------------------------------------
	-- Obby pieces. Floors are real, collidable parts; the pit is below.
	----------------------------------------------------------------------------
	local GROUND: { [string]: boolean } = {
		Hurdle = true, HurdleRun = true, Wall = true, SlideWall = true, Mover = true, Wrecking = true,
		Laser = true, Limbo = true, Peels = true, Boost = true, Coins = true, TrussWall = true,
	}

	-- A platform from d0 to d1 whose top is at y.
	local function floor(d0: number, d1: number, x: number, width: number, y: number, color: Color3, material: Enum.Material?): Part
		local len = math.max(d1 - d0, 0.5)
		return part({
			Name = "Floor",
			Size = Vector3.new(width, 2, len),
			CFrame = CFrame.new(o.X + x, y - 1, z(d0 + len / 2)),
			Color = color,
			Material = material or Enum.Material.SmoothPlastic,
			CanCollide = true,
			CanQuery = true,
		}, folder)
	end

	local runwayColor = Color3.fromRGB(235, 235, 240)
	local PALETTE = {
		Color3.fromRGB(255, 70, 70),
		Color3.fromRGB(255, 160, 40),
		Color3.fromRGB(255, 220, 50),
		Color3.fromRGB(80, 220, 100),
		Color3.fromRGB(60, 160, 255),
		Color3.fromRGB(170, 90, 255),
	}

	-- Safe ground with coins on it.
	local function runway(d0: number, d1: number)
		floor(d0, d1, 0, HALF * 2, 0, runwayColor)
		local rowLen = (CC.PerRow - 1) * CC.Spacing
		local rd = d0 + 10
		while rd + rowLen < d1 - 10 do
			if rng:NextNumber() < CC.RowChance then
				coinRow(rd)
			end
			rd += math.max(CC.RowEvery, rowLen + 10)
		end
	end

	local function checkpoint(d: number, stage: number)
		local ob = obstacle("Checkpoint", d)
		ob.value = stage
		table.insert(list, ob)
		part({
			Name = "Checkpoint",
			Size = Vector3.new(HALF * 2, 0.1, 3),
			CFrame = CFrame.new(o.X, 0.05, z(d + 1.5)),
			Color = Color3.fromRGB(80, 255, 120),
			Material = Enum.Material.Neon,
		}, folder)
		part({ Size = Vector3.new(0.5, 9, 0.5), CFrame = CFrame.new(o.X + HALF - 2, 4.5, z(d + 1.5)), Color = Color3.new(1, 1, 1) }, folder)
		local flag = part({
			Size = Vector3.new(7, 3, 0.3),
			CFrame = CFrame.new(o.X + HALF - 5.75, 7.5, z(d + 1.5)),
			Color = Color3.fromRGB(80, 255, 120),
		}, folder)
		label(flag, "STAGE " .. stage, Enum.NormalId.Back, Color3.fromRGB(20, 60, 20))
	end

	local function stageSign(d: number, text: string, color: Color3?)
		local sign = part({
			Size = Vector3.new(12, 2.4, 0.4),
			CFrame = CFrame.new(o.X - HALF + 7, 6, z(d - 3)),
			Color = color or Color3.fromRGB(40, 40, 50),
		}, folder)
		label(sign, text, Enum.NormalId.Back)
	end

	builders.PlatformHop = function(d: number, c: Ctx): number
		local n = math.floor(ease(c, 3, OC.HopCountMax) + rng:NextNumber(0, 1))
		local cur = d
		local x, y, w = 0, 0, HALF * 2
		for _ = 1, n do
			local gap = rng:NextNumber(0.55, 1) * c.gapMax
			-- Long, wide platforms early; short narrow ones later.
			local len = math.clamp(c.jump * rng:NextNumber(ease(c, 0.6, 0.35), ease(c, 0.9, 0.6)), ease(c, 12, 6), 90)
			if cur + gap + len + c.gapMax - d > c.room then
				break
			end
			local nw = rng:NextNumber(ease(c, 16, 7), ease(c, 22, 14))
			-- Shift sideways but keep overlapping the last one, so only the forward gap matters.
			local shift = math.min((w + nw) / 2 - 1, 16)
			x = math.clamp(x + rng:NextNumber(-shift, shift), -HALF + nw / 2, HALF - nw / 2)
			y = math.clamp(y + rng:NextNumber(-2, 2.5) * c.diff, 0, 5)
			floor(cur + gap, cur + gap + len, x, nw, y, c.color)
			coin(cur + gap + len / 2, x, y + CC.Height, false)
			if rng:NextNumber() < 0.5 then
				coin(cur + gap / 2, x, y + 5, false) -- grab it mid-jump
			end
			cur += gap + len
			w = nw
		end
		return cur + rng:NextNumber(0.5, 0.9) * c.gapMax - d
	end

	builders.Tightrope = function(d: number, c: Ctx): number
		local bw = math.clamp(math.max(c.speed / 25, ease(c, 7, 2.5)), 2, 8)
		local segLen = math.clamp(c.jump * 0.7, 14, 90)
		local segments = math.floor(ease(c, 2, OC.BeamSegments) + 0.5)
		local n = math.max(1, math.min(segments, math.floor((c.room - 10) / segLen)))
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local last = Vector3.new(o.X + rng:NextNumber(-6, 6), -0.5, z(d))
		for i = 1, n do
			local x = side * rng:NextNumber(6, math.min(HALF - bw, segLen * 0.6))
			side = -side
			local nextP = Vector3.new(o.X + x, -0.5, z(d + i * segLen))
			local len = (nextP - last).Magnitude + bw
			part({
				Name = "Beam",
				Size = Vector3.new(bw, 1, len),
				CFrame = CFrame.lookAt((last + nextP) / 2, nextP),
				Color = c.color,
				CanCollide = true,
				CanQuery = true,
			}, folder)
			-- Corner pad so the turns are fair.
			floor(d + i * segLen - bw * 0.8, d + i * segLen + bw * 0.8, x, bw * 1.6, 0, c.color)
			local mid = (last + nextP) / 2
			coin(o.Z - mid.Z, mid.X - o.X, CC.Height, false)
			last = nextP
		end
		stageSign(d, "DON'T LOOK DOWN")
		return n * segLen
	end

	builders.MovingPlatforms = function(d: number, c: Ctx): number
		local cur = d
		for _ = 1, math.floor(ease(c, 2, OC.MovingCount) + 0.5) do
			local gap = rng:NextNumber(0.45, 0.8) * c.gapMax
			local len = math.clamp(c.jump * ease(c, 0.7, 0.45), ease(c, 14, 8), 70)
			if cur + gap + len + c.gapMax - d > c.room then
				break
			end
			local width = ease(c, 18, 12)
			local vertical = rng:NextNumber() < 0.3
			local x = if vertical then rng:NextNumber(-HALF + width / 2, HALF - width / 2) else 0
			local y = if vertical then 2.5 else 0
			local p = floor(cur + gap, cur + gap + len, x, width, y, c.color, Enum.Material.Neon)
			p.Name = "MovingPlatform"
			if vertical then
				animate(p, "Bob", world, { Amp = 2.5, Period = rng:NextNumber(2.4, 3.6) * slow(c), Phase = rng:NextNumber(0, math.pi * 2), Carry = true })
				label(p, "↕", Enum.NormalId.Top, Color3.fromRGB(30, 30, 30))
			else
				animate(p, "Slide", world, {
					Amp = ease(c, 12, HALF - width / 2 - 1),
					Period = rng:NextNumber(2.8, 4.5) * slow(c),
					Phase = rng:NextNumber(0, math.pi * 2),
					Carry = true,
				})
				label(p, "↔", Enum.NormalId.Top, Color3.fromRGB(30, 30, 30))
			end
			cur += gap + len
		end
		return cur + rng:NextNumber(0.45, 0.8) * c.gapMax - d
	end

	builders.FallingTiles = function(d: number, c: Ctx): number
		local rowLen = math.clamp(c.jump * 0.3, 6, 50)
		local rows = math.max(2, math.min(math.floor(ease(c, 3, OC.FallingRows) + 0.5), math.floor(c.room / (rowLen + 1.5))))
		local cols = 3
		local colW = HALF * 2 / cols
		local cur = d + 1.5
		for _ = 1, rows do
			for col = 1, cols do
				local x = -HALF + colW * (col - 0.5)
				local tile = floor(cur, cur + rowLen, x, colW - 1.5, 0, c.color, Enum.Material.Glass)
				tile.Name = "FallingTile"
				tile.Transparency = 0.15
				tile.CanTouch = true
				tile:SetAttribute("Delay", ease(c, 1, OC.FallingDelay))
				tile:SetAttribute("Respawn", OC.FallingRespawn)
				CollectionService:AddTag(tile, "FallingTile")
			end
			if rng:NextNumber() < 0.5 then
				coin(cur + rowLen / 2, -HALF + colW * (rng:NextInteger(1, cols) - 0.5), CC.Height, false)
			end
			cur += rowLen + 1.5
		end
		stageSign(d, "KEEP MOVING")
		return cur - d
	end

	builders.KillTiles = function(d: number, c: Ctx): number
		local cols = OC.KillColumns
		local colW = HALF * 2 / cols
		local rowLen = math.clamp(c.speed * 0.12, 6, 40)
		local rows = math.clamp(math.floor(c.jump * 1.5 / rowLen), 4, math.floor(ease(c, 5, 10)))
		rows = math.max(2, math.min(rows, math.floor(c.room / rowLen)))
		local path = rng:NextInteger(1, cols)
		for r = 0, rows - 1 do
			-- A safe path wanders one column at a time; other tiles are usually red.
			path = math.clamp(path + rng:NextInteger(-1, 1), 1, cols)
			local mask: { boolean } = {}
			local anyRed = false
			for col = 1, cols do
				mask[col] = col ~= path and rng:NextNumber() < ease(c, 0.3, 0.6)
				anyRed = anyRed or mask[col]
			end
			if not anyRed then
				local col = rng:NextInteger(1, cols - 1)
				mask[if col >= path then col + 1 else col] = true
			end
			local rd = d + r * rowLen
			for col = 1, cols do
				local red = mask[col]
				floor(
					rd,
					rd + rowLen,
					-HALF + colW * (col - 0.5),
					colW,
					0,
					if red then Color3.fromRGB(255, 30, 30) else Color3.fromRGB(240, 240, 240),
					if red then Enum.Material.Neon else Enum.Material.SmoothPlastic
				)
			end
			local ob = obstacle("KillRow", rd + rowLen / 2)
			ob.mask = mask
			table.insert(list, ob)
			if rng:NextNumber() < 0.4 then
				coin(rd + rowLen / 2, -HALF + colW * (path - 0.5), CC.Height, false)
			end
		end
		stageSign(d, "RED = BAD", Color3.fromRGB(255, 30, 30))
		return rows * rowLen
	end

	builders.Sweeper = function(d: number, c: Ctx): number
		local r = HALF - 1
		local center = d + r - 6 -- the disc overlaps both runways a bit
		part({
			Name = "SweeperDisc",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(2, r * 2, r * 2),
			CFrame = CFrame.new(o.X, -1, z(center)) * CFrame.Angles(0, 0, math.pi / 2),
			Color = c.color,
			CanCollide = true,
			CanQuery = true,
		}, folder)
		spinnerAt(center, c)
		return r * 2 - 12
	end

	builders.Conveyor = function(d: number, c: Ctx): number
		local cw = ease(c, 14, 10)
		local x = rng:NextNumber(-HALF + cw / 2 + 4, HALF - cw / 2 - 4)
		local segLen = math.clamp(c.jump * 0.5, 16, 100)
		local n = math.max(1, math.min(OC.ConveyorSegments, math.floor(c.room / segLen)))
		local push = math.clamp(c.speed * ease(c, 0.1, OC.ConveyorSpeedFraction), 6, 70)
		local dir = if rng:NextNumber() < 0.5 then -1 else 1
		for i = 0, n - 1 do
			local belt = floor(d + i * segLen, d + (i + 1) * segLen, x, cw, 0, Color3.fromRGB(70, 70, 80), Enum.Material.DiamondPlate)
			belt.Name = "Conveyor"
			local v = dir * push
			belt.AssemblyLinearVelocity = Vector3.new(v, 0, 0)
			animate(belt, "Conveyor", world, { VelX = v })
			label(belt, if dir > 0 then "→  →  →" else "←  ←  ←", Enum.NormalId.Top, Color3.fromRGB(255, 220, 50))
			coin(d + (i + 0.5) * segLen, x - dir * 2, CC.Height, false)
			dir = -dir
		end
		stageSign(d, "HOLD ON")
		return n * segLen
	end

	builders.TrussWall = function(d: number, _c: Ctx): number
		local h = OC.ClimbHeight
		local wall = part({
			Name = "ClimbWall",
			Size = Vector3.new(HALF * 2, h, 6),
			CFrame = CFrame.new(o.X, h / 2, z(d + 5)),
			Color = colors.Wall,
			CanCollide = true,
			CanQuery = true,
		}, folder)
		label(wall, "CLIMB!", Enum.NormalId.Back)
		for _, tx in { -18, 0, 18 } do
			local truss = Instance.new("TrussPart")
			truss.Anchored = true
			truss.Size = Vector3.new(2, h, 2)
			truss.CFrame = CFrame.new(o.X + tx, h / 2, z(d + 1))
			truss.Color = Color3.fromRGB(60, 60, 70)
			truss.Parent = folder
		end
		-- Coins on top of the wall.
		for k = 0, 2 do
			coin(d + 3.5 + k * 1.5, rng:NextNumber(-HALF + 4, HALF - 4), h + CC.Height, false)
		end
		maybeMega(d + 5, 0, h + 4)
		return 10
	end

	local DOOR_TEXT = { "THIS ONE", "NOT THIS ONE", "TRUST ME", "?", "100% REAL", "huss?", "SAFE", "probably fine" }

	builders.Doors = function(d: number, c: Ctx): number
		local n = OC.DoorCount
		local laneW = (HALF * 2 - 2 * (n - 1)) / n
		local wh = 14
		local laneLen = math.clamp(c.jump * 0.5, 20, 60)
		local fakes = if c.diff < 0.6 then 1 else n - 1
		-- Shuffle to pick which lanes are fake.
		local order = {}
		for i = 1, n do
			order[i] = i
		end
		for i = n, 2, -1 do
			local j = rng:NextInteger(1, i)
			order[i], order[j] = order[j], order[i]
		end
		local fake: { [number]: boolean } = {}
		for i = 1, fakes do
			fake[order[i]] = true
		end

		floor(d, d + 2, 0, HALF * 2, 0, runwayColor)
		local front = d + 1
		local edge = -HALF
		local function wallChunk(from: number, to: number)
			if to - from > 0.2 then
				part({
					Size = Vector3.new(to - from, wh, 2),
					CFrame = CFrame.new(o.X + (from + to) / 2, wh / 2, z(front)),
					Color = colors.Wall,
					CanCollide = true,
					CanQuery = true,
				}, folder)
			end
		end
		for i = 1, n do
			local cx = -HALF + (laneW + 2) * (i - 1) + laneW / 2
			local doorW = laneW - 5
			wallChunk(edge, cx - doorW / 2)
			edge = cx + doorW / 2
			local door = part({
				Name = "Door",
				Size = Vector3.new(doorW, 9, 0.6),
				CFrame = CFrame.new(o.X + cx, 4.5, z(front)),
				Color = Color3.fromRGB(150, 95, 55),
				Material = Enum.Material.Wood,
				Transparency = 0.15,
			}, folder)
			label(door, DOOR_TEXT[rng:NextInteger(1, #DOOR_TEXT)], Enum.NormalId.Back)
			part({
				Size = Vector3.new(doorW, wh - 9, 2),
				CFrame = CFrame.new(o.X + cx, 9 + (wh - 9) / 2, z(front)),
				Color = colors.Wall,
				CanCollide = true,
			}, folder)
			-- The floor behind it. Fake ones look identical but you fall right through.
			local f = floor(d + 2, d + 2 + laneLen, cx, laneW, 0, runwayColor)
			if fake[i] then
				f.CanCollide = false
			end
			coin(d + 2 + laneLen / 2, cx, CC.Height, false) -- bait in every lane
			if i < n then
				part({
					Size = Vector3.new(2, wh, laneLen),
					CFrame = CFrame.new(o.X + cx + laneW / 2 + 1, wh / 2, z(d + 2 + laneLen / 2)),
					Color = colors.Wall,
					CanCollide = true,
					CanQuery = true,
				}, folder)
			end
		end
		wallChunk(edge, HALF)
		return 2 + laneLen
	end

	builders.LaunchGap = function(d: number, c: Ctx): number
		floor(d, d + 10, 0, HALF * 2, 0, runwayColor)
		local ob = obstacle("JumpPad", d + 6)
		ob.size = HALF + 1 -- the whole width launches you
		table.insert(list, ob)
		local p = part({
			Name = "LaunchPad",
			Size = Vector3.new(HALF * 2, 0.4, 8),
			CFrame = CFrame.new(o.X, 0.2, z(d + 6)),
			Color = Color3.fromRGB(90, 255, 90),
			Material = Enum.Material.Neon,
		}, folder)
		label(p, "YEET ⬆", Enum.NormalId.Top, Color3.fromRGB(20, 20, 20))
		-- Low gravity = longer flight; scale the earth airtime by the same ratio as a jump.
		local flight = OC.LaunchAirtime * c.airtime / (2 * Config.Obby.JumpVelocity / 196.2)
		local gap = math.clamp(flight * c.safeSpeed * ease(c, 0.4, 0.6), 16, 400)
		-- A column of coins mid-air; you'll fly through one of them.
		local mid = d + 10 + gap / 2
		for _, y in { 8, 14, 20 } do
			coin(mid, 0, y, false)
		end
		maybeMega(mid, 0, 27)
		return 10 + gap
	end

	-- Some movers swap for a wrecking ball (disco ball at the party, asteroid on the moon).
	local function chooseKind(stage: number, diff: number): string
		local D = Config.Difficulty
		if stage <= D.WarmupStages then
			return D.Warmup[rng:NextInteger(1, #D.Warmup)]
		end
		local kind = pick(diff)
		if kind == "Mover" and unlocked("Wrecking", diff) and rng:NextNumber() < 0.4 then
			return "Wrecking"
		end
		return kind
	end

	-- Jump physics for this world (the Moon has low gravity).
	local gravity = 196.2 * (if theme == "Moon" then Config.MoonGravityScale else 1)
	local airtime = 2 * Config.Obby.JumpVelocity / gravity

	local function nextGate(d: number): number
		for _, g in def.Gates do
			if g.Distance + OC.GateClearance > d then
				return g.Distance
			end
		end
		return math.huge
	end

	-- Warm-up stretch from the start line.
	coinValue = math.max(CC.MinValue, math.floor(def.Gates[1].ExpectedHuss * CC.ValueFraction))
	runway(0, Config.Track.SafeZone)
	local d = Config.Track.SafeZone
	local stage = 0
	while d < def.Length - 60 do
		local section = Tracks.sectionAt(world, d)
		local expected = def.Gates[section].ExpectedHuss
		local speed = Config.speedForHuss(expected)
		local safeHuss = math.max(def.UnlockHuss * Config.Obby.SafeUnlockFraction, expected * Config.Obby.SafeSectionFraction)
		local safeSpeed = Config.speedForHuss(safeHuss)
		local jump = airtime * speed
		coinValue = math.max(CC.MinValue, math.floor(expected * CC.ValueFraction))

		-- Not enough room for a stage before the next gate: run straight through it.
		local gateD = nextGate(d)
		local room = gateD - OC.GateClearance - d
		if room < math.clamp(jump * Config.Obby.StageRoomJumps, Config.Obby.StageRoomMin, Config.Obby.StageRoomMax) then
			local stop = math.min(gateD + OC.GateClearance, def.Length + 250)
			runway(d, stop)
			d = stop
			continue
		end

		stage += 1
		-- Each world is a third of the ramp, rising along its length.
		local diff = math.clamp(((world - 1) + d / def.Length) / #Config.Worlds, 0, 1)
		local gapFraction = Config.Obby.GapFractionEasy + (Config.Obby.GapFractionHard - Config.Obby.GapFractionEasy) * diff
		local ctx: Ctx = {
			diff = diff,
			speed = speed,
			jump = jump,
			gapMax = math.clamp(gapFraction * airtime * safeSpeed, Config.Obby.MinGap, Config.Obby.MaxGap),
			safeSpeed = safeSpeed,
			airtime = airtime,
			room = room,
			color = PALETTE[(stage - 1) % #PALETTE + 1],
		}
		local kind = chooseKind(stage, diff)
		local span = builders[kind](d, ctx)
		if GROUND[kind] then
			floor(d - 1, d + span + 1, 0, HALF * 2, 0, runwayColor)
		end
		d += span
		checkpoint(d, stage)
		local len = math.clamp(speed * Config.Obby.RunwaySeconds, Config.Obby.RunwayMin, Config.Obby.RunwayMax)
		runway(d, d + len)
		d += len
	end
	-- Finish stretch out to the portal.
	if d < def.Length + 250 then
		runway(d, def.Length + 250)
	end

	table.sort(list, function(a, b)
		return a.d < b.d
	end)
	return list
end

do
	local root = Instance.new("Folder")
	root.Name = "Obstacles"
	for world, def in Config.Worlds do
		local folder = Instance.new("Folder")
		folder.Name = def.Name
		byWorld[world] = buildWorld(world, folder)
		folder.Parent = root
	end
	root.Parent = workspace
end

--------------------------------------------------------------------------------
-- Hit detection
--------------------------------------------------------------------------------
type State = {
	character: Model?,
	world: number,
	lastPos: Vector3?,
	lastFoot: number,
	pivots: number, -- run.pivots when tracking started
	maxD: number, -- hazards only trigger past the furthest point reached this life
}

local states: { [Player]: State } = {}

local function footY(humanoid: Humanoid, root: BasePart): number
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		return root.Position.Y - 3
	end
	return root.Position.Y - (humanoid.HipHeight + root.Size.Y / 2)
end

-- The server sees the player ~ping late, so check hazards where they were then.
local function hazardTime(player: Player): number
	return workspace:GetServerTimeNow() - player:GetNetworkPing() - 0.05
end

local function trip(player: Player, run: PlayerData.Run, kind: string, humanoid: Humanoid, side: number)
	if run.tripped or run.caught then
		return
	end
	run.tripped = true
	run.combo = 0
	local p = PlayerData.get(player)
	local loss = 0
	if p then
		loss = math.floor(p.Huss * OC.TripHussLoss)
		if loss > 0 then
			PlayerData.setHuss(player, p.Huss - loss)
			run.lastLoss = loss -- the Revive product gives this back
			run.lastLossTime = os.clock()
		end
	end
	local fwd = math.clamp(humanoid.WalkSpeed * 0.6, 30, 140)
	local fling: Vector3
	if kind == "Wall" or kind == "SlideWall" then
		fling = Vector3.new(0, 45, 70) -- SMACK, bounce back
	elseif kind == "Mover" or kind == "Spinner" then
		fling = Vector3.new(side * 80, 40, -fwd * 0.5)
	elseif kind == "Wrecking" then
		fling = Vector3.new(side * 130, 60, -fwd * 0.3)
	elseif kind == "Laser" or kind == "KillRow" then
		fling = Vector3.new(0, 65, 15) -- ZAP straight up
	elseif kind == "Limbo" then
		fling = Vector3.new(0, 25, 55) -- clotheslined
	elseif kind == "Peel" then
		fling = Vector3.new(0, 55, -fwd * 0.9) -- feet fly out
	else
		fling = Vector3.new(0, 30, -fwd) -- faceplant forward
	end
	Ragdoll.enable(player, fling)
	ObstacleEvent:FireClient(player, "trip", kind, loss)

	local character = player.Character
	local deadly = Config.Obby.Deadly[kind] == true
	task.delay(OC.TripTime, function()
		if player.Character == character and run.tripped and not run.caught then
			run.tripped = false
			Ragdoll.disable(player)
			if deadly then
				-- Obby rules: back to your checkpoint.
				World.pivot(player, World.respawnCFrame(player))
			end
		end
	end)
end

local function clear(player: Player, run: PlayerData.Run)
	run.combo += 1
	ObstacleEvent:FireClient(player, "clear", run.combo)
end

local function collectCoin(player: Player, run: PlayerData.Run, ob: Obstacle, x: number, fy: number)
	if run.coins[ob.id] then
		return
	end
	local r = if ob.mega then MEGA_RADIUS else COIN_RADIUS
	local reach = PlayerData.coinReach(player) + (r - COIN_RADIUS)
	local L = OC.Leniency
	-- Sideways within reach, and the coin overlaps your body from feet to head.
	if math.abs(x - ob.x) > reach or fy > ob.y + r + L or fy + OC.BodyHeight < ob.y - r - L then
		return
	end
	run.coins[ob.id] = true
	local bonus = 1 + math.min(run.combo, OC.ComboMax) * OC.ComboCoinBonus
	local added = PlayerData.addHuss(player, ob.value * PlayerData.multiplier(player) * bonus)
	local p = PlayerData.get(player)
	if added > 0 and p then
		HussGained:FireClient(player, added, p.Huss)
	end
	ObstacleEvent:FireClient(player, "coin", ob.id, added, ob.mega)
end

local function handle(player: Player, run: PlayerData.Run, humanoid: Humanoid, ob: Obstacle, x: number, fy: number, hazardsLive: boolean)
	local L = OC.Leniency
	local kind = ob.kind
	if kind == "Coin" then
		collectCoin(player, run, ob, x, fy)
		return
	end
	if kind == "Checkpoint" then
		if ob.d > run.checkpoint then
			run.checkpoint = ob.d
			run.stage = ob.value
			run.respawn = Tracks.cframeAt(run.world, ob.d + 4)
			player:SetAttribute("Stage", ob.value)
			ObstacleEvent:FireClient(player, "checkpoint", ob.value)
			clear(player, run)
		end
		return
	end
	if kind == "JumpPad" or kind == "Boost" then
		local halfWidth = if ob.size > 0 then ob.size else 6
		if math.abs(x - ob.x) <= halfWidth + L and fy < 3 then
			if kind == "JumpPad" then
				ObstacleEvent:FireClient(player, "launch", OC.JumpPadLaunch)
			else
				run.boostUntil = os.clock() + OC.BoostSeconds
				PlayerData.notifyChanged(player, "Boost")
				ObstacleEvent:FireClient(player, "boost", OC.BoostSeconds)
			end
		end
		return
	end
	if not hazardsLive or run.tripped then
		return
	end

	local hit = false
	local side = 0
	if kind == "Hurdle" then
		hit = fy < OC.HurdleHeight - L
	elseif kind == "Wall" then
		hit = fy < OC.WallHeight and math.abs(x - ob.x) > ob.size / 2 - 1 + L
	elseif kind == "SlideWall" then
		local gx = Hazards.slide(ob.amp, ob.period, ob.phase, hazardTime(player))
		hit = fy < OC.WallHeight and math.abs(x - gx) > ob.size / 2 - 1 + L
	elseif kind == "Mover" then
		local mx = Hazards.slide(ob.amp, ob.period, ob.phase, hazardTime(player))
		local ms = OC.MoverSize
		hit = math.abs(x - mx) < ms.X / 2 + 1 - L and fy < ms.Y - L
		side = if x >= mx then 1 else -1
	elseif kind == "Wrecking" then
		local bx = Hazards.slide(ob.amp, ob.period, ob.phase, hazardTime(player))
		local length = ob.y - ob.size / 2 - 0.3
		local by = Hazards.pendulumY(bx, ob.y, length)
		local r = ob.size / 2
		hit = math.abs(x - bx) < r + 1 - L and fy < by + r - L and fy + OC.BodyHeight > by - r + L
		side = if x >= bx then 1 else -1
	elseif kind == "Spinner" then
		local px = x - ob.x
		if math.abs(px) <= ob.size + 0.5 and fy < OC.SpinnerHeight - L then
			-- Hub always blocks; the arm blocks when it's lying across where you cross.
			local a = Hazards.spin(ob.period, ob.phase, hazardTime(player))
			hit = math.abs(px) < 2.5 - L or math.abs(px * math.sin(a)) < 1.4 - L
			side = if px >= 0 then 1 else -1
		end
	elseif kind == "Laser" then
		-- Only a hit if the beams were solidly on (forgiving right at the edges).
		local t = hazardTime(player)
		local g = 0.07
		hit = fy < OC.LaserHeight
			and Hazards.laserOn(ob.period, ob.phase, ob.size, t - g)
			and Hazards.laserOn(ob.period, ob.phase, ob.size, t + g)
	elseif kind == "Limbo" then
		local c = ob.y + Hazards.bob(ob.size, ob.period, ob.phase, hazardTime(player))
		local half = OC.LimboThickness / 2
		hit = c - half < fy + OC.BodyHeight - L and c + half > fy + L
	elseif kind == "KillRow" then
		-- Feet on a red tile. Jumping over them is fine.
		local mask = ob.mask
		if mask and fy < 1.2 then
			local col = math.clamp(math.floor((x + HALF) / (HALF * 2 / #mask)) + 1, 1, #mask)
			hit = mask[col] == true
		end
	elseif kind == "Peel" then
		-- Peels don't count toward your combo; they just ruin your day.
		if fy < 1 and math.abs(x - ob.x) < OC.PeelRadius + 0.5 - L then
			trip(player, run, "Peel", humanoid, 0)
		end
		return
	end

	if hit then
		trip(player, run, kind, humanoid, side)
	elseif kind ~= "Spinner" or math.abs(x - ob.x) <= ob.size + 0.5 then
		clear(player, run)
	end
end

RunService.Heartbeat:Connect(function(dt)
	for _, player in Players:GetPlayers() do
		local run = PlayerData.run(player)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (run and character and root and humanoid) or run.caught or humanoid.Health <= 0 then
			states[player] = nil
			continue
		end
		local w = run.world
		local pos = root.Position
		if Tracks.worldAt(pos) ~= w then
			states[player] = nil
			continue
		end
		local d = Tracks.distanceAlong(w, pos)
		local fy = footY(humanoid, root)

		local s = states[player]
		if not s or s.character ~= character or s.world ~= w or not s.lastPos or s.pivots ~= run.pivots then
			-- New character, new world or just teleported (respawn at a checkpoint):
			-- start tracking fresh so hazards behind you count again.
			states[player] = { character = character, world = w, lastPos = pos, lastFoot = fy, maxD = d, pivots = run.pivots }
			continue
		end

		local lastPos = s.lastPos :: Vector3
		local lastD = Tracks.distanceAlong(w, lastPos)
		local maxStep = humanoid.WalkSpeed * math.max(dt, 1 / 60) * 1.6 + 12
		if d - lastD > maxStep or d < lastD - 40 then
			-- Teleported / respawned: don't trigger anything in between.
			s.lastPos = pos
			s.lastFoot = fy
			s.maxD = d
			continue
		end

		if d > lastD then
			local o = Tracks.origin(w)
			local lastX = lastPos.X - o.X
			local curX = pos.X - o.X
			for _, ob in byWorld[w] do
				if ob.d > d then
					break
				end
				if ob.d > lastD then
					local f = (ob.d - lastD) / (d - lastD)
					local x = lastX + (curX - lastX) * f
					local y = s.lastFoot + (fy - s.lastFoot) * f
					handle(player, run, humanoid, ob, x, y, ob.d > s.maxD)
				end
			end
		end
		s.maxD = math.max(s.maxD, d)
		s.lastPos = pos
		s.lastFoot = fy
	end
end)

Players.PlayerRemoving:Connect(function(player)
	states[player] = nil
end)
