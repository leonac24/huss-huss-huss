--!strict
-- Obstacles, pads and Huss orbs on every track.
-- Parts are visual only (CanCollide off); the server decides every hit by checking
-- where the player crossed each obstacle's line (interpolated, so it works at
-- any speed). Hit = trip ragdoll; clean pass = +combo.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Tracks = require(Shared:WaitForChild("Tracks"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local Ragdoll = require(script.Parent:WaitForChild("Ragdoll"))

local ObstacleEvent = Remotes.event("ObstacleEvent")
local HussGained = Remotes.event("HussGained")

local OC = Config.Obstacles
local HALF = Config.Track.PlayWidth / 2

type Obstacle = {
	kind: string,
	id: number,
	d: number, -- distance along the track
	x: number, -- center offset (pads/orbs) or gap center (walls)
	amp: number,
	period: number,
	phase: number,
	value: number, -- orb Huss
}

local byWorld: { [number]: { Obstacle } } = {}

--------------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------------
local function part(props: { [string]: any }, parent: Instance): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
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

local THEME_COLORS: { [string]: { Wall: Color3, Mover: Color3 } } = {
	Valley = { Wall = Color3.fromRGB(150, 110, 80), Mover = Color3.fromRGB(120, 80, 45) },
	Party = { Wall = Color3.fromRGB(255, 120, 200), Mover = Color3.fromRGB(255, 90, 170) },
	Moon = { Wall = Color3.fromRGB(170, 170, 180), Mover = Color3.fromRGB(200, 200, 210) },
}

local nextId = 0
local function newId(): number
	nextId += 1
	return nextId
end

local function obstacle(kind: string, d: number): Obstacle
	return { kind = kind, id = newId(), d = d, x = 0, amp = 0, period = 1, phase = 0, value = 0 }
end

local function buildWorld(world: number, folder: Folder): { Obstacle }
	local def = Config.Worlds[world]
	local o = Tracks.origin(world)
	local colors = THEME_COLORS[def.Theme] or THEME_COLORS.Valley
	local mix = OC.Mix[def.Theme] or OC.Mix.Valley
	local rng = Random.new(world * 7919)
	local list: { Obstacle } = {}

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

	local function pick(): string
		local total = 0
		for _, w in mix do
			total += w
		end
		local r = rng:NextNumber() * total
		for kind, w in mix do
			r -= w
			if r <= 0 then
				return kind
			end
		end
		return "Hurdle"
	end

	local function addOrbs(d: number, value: number)
		local span = (OC.OrbsPerLine - 1) * OC.OrbSpacing
		if nearGate(d, span) or d + span > def.Length - 20 then
			return
		end
		local pattern = rng:NextInteger(1, 3)
		local base = rng:NextNumber(-HALF + 6, HALF - 6)
		local dir = if rng:NextNumber() < 0.5 then -1 else 1
		for i = 0, OC.OrbsPerLine - 1 do
			local x
			if pattern == 1 then
				x = base
			elseif pattern == 2 then
				x = if i % 2 == 0 then -11 else 11
			else
				x = dir * (-HALF + 6 + (HALF * 2 - 12) * i / (OC.OrbsPerLine - 1))
			end
			local ob = obstacle("Orb", d + i * OC.OrbSpacing)
			ob.x = x
			ob.value = value
			local orb = part({
				Name = "HussOrb",
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * 2.6,
				CFrame = CFrame.new(o.X + x, 3, z(ob.d)),
				Color = Color3.fromRGB(255, 220, 40),
				Material = Enum.Material.Neon,
				CastShadow = false,
			}, folder)
			orb:SetAttribute("OrbId", ob.id)
			CollectionService:AddTag(orb, "HussOrb")
			table.insert(list, ob)
		end
	end

	local d = Config.Track.SafeZone + 60
	while d < def.Length - 60 do
		local section = Tracks.sectionAt(world, d)
		local expected = def.Gates[section].ExpectedHuss
		local gap = math.max(OC.MinSpacing, Config.speedForHuss(expected) * OC.SecondsApart)
		local orbValue = math.max(OC.OrbMinHuss, math.floor(expected * OC.OrbHussFraction))

		if nearGate(d, 4) then
			d += OC.GateClearance
			continue
		end

		local kind = pick()
		if kind == "Hurdle" then
			table.insert(list, obstacle("Hurdle", d))
			local h = OC.HurdleHeight
			part({ Size = Vector3.new(HALF * 2, 0.7, 0.8), CFrame = CFrame.new(o.X, h - 0.35, z(d)), Color = Color3.fromRGB(230, 40, 50) }, folder)
			part({ Size = Vector3.new(HALF * 2, 0.15, 0.85), CFrame = CFrame.new(o.X, h, z(d)), Color = Color3.new(1, 1, 1), Material = Enum.Material.Neon }, folder)
			for _, lx in { -HALF + 1, 0, HALF - 1 } do
				part({ Size = Vector3.new(0.5, h, 0.5), CFrame = CFrame.new(o.X + lx, h / 2, z(d)), Color = Color3.new(1, 1, 1) }, folder)
			end
		elseif kind == "Wall" then
			local ob = obstacle("Wall", d)
			local gapHalf = OC.WallGap / 2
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
		elseif kind == "Mover" then
			local ob = obstacle("Mover", d)
			local ms = OC.MoverSize
			ob.amp = HALF - ms.X / 2
			ob.period = rng:NextNumber(OC.MoverPeriodMin, OC.MoverPeriodMax)
			ob.phase = rng:NextNumber(0, math.pi * 2)
			table.insert(list, ob)
			local mover
			if def.Theme == "Valley" then
				mover = part({
					Name = "Log",
					Shape = Enum.PartType.Cylinder,
					Size = Vector3.new(ms.X, ms.Y, ms.Y),
					CFrame = CFrame.new(o.X, ms.Y / 2, z(d)),
					Color = colors.Mover,
					Material = Enum.Material.Wood,
				}, folder)
			else
				mover = part({
					Name = if def.Theme == "Party" then "PartyGuest" else "Rover",
					Size = ms,
					CFrame = CFrame.new(o.X, ms.Y / 2, z(d)),
					Color = colors.Mover,
					Material = if def.Theme == "Party" then Enum.Material.Neon else Enum.Material.Metal,
				}, folder)
				label(mover, if def.Theme == "Party" then "🎉 PARTY GUEST 🎉" else "🛰 ROVER", Enum.NormalId.Back, Color3.fromRGB(30, 30, 30))
			end
			mover:SetAttribute("CenterX", o.X)
			mover:SetAttribute("Amp", ob.amp)
			mover:SetAttribute("Period", ob.period)
			mover:SetAttribute("Phase", ob.phase)
			mover:SetAttribute("World", world)
			CollectionService:AddTag(mover, "Mover")
		elseif kind == "JumpPad" or kind == "Boost" then
			local ob = obstacle(kind, d)
			ob.x = rng:NextNumber(-HALF + 7, HALF - 7)
			table.insert(list, ob)
			local isJump = kind == "JumpPad"
			local pad = part({
				Name = kind,
				Size = Vector3.new(12, 0.4, if isJump then 8 else 14),
				CFrame = CFrame.new(o.X + ob.x, 0.3, z(d)),
				Color = if isJump then Color3.fromRGB(90, 255, 90) else Color3.fromRGB(60, 220, 255),
				Material = Enum.Material.Neon,
			}, folder)
			label(pad, if isJump then "JUMP ⬆" else "BOOST >>>", Enum.NormalId.Top, Color3.fromRGB(20, 20, 20))
		else
			addOrbs(d, orbValue)
		end

		if kind ~= "Orbs" and rng:NextNumber() < OC.OrbChance then
			addOrbs(d + gap * 0.45, orbValue)
		end
		d += gap * rng:NextNumber(0.85, 1.25)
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
	maxD: number, -- hazards only trigger past the furthest point reached this life
}

local states: { [Player]: State } = {}

local function footY(humanoid: Humanoid, root: BasePart): number
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		return root.Position.Y - 3
	end
	return root.Position.Y - (humanoid.HipHeight + root.Size.Y / 2)
end

local function moverX(ob: Obstacle, t: number): number
	return ob.amp * math.sin(2 * math.pi * t / ob.period + ob.phase)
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
		end
	end
	local fwd = math.clamp(humanoid.WalkSpeed * 0.6, 30, 140)
	local fling = if kind == "Wall"
		then Vector3.new(0, 45, 70) -- SMACK, bounce back
		elseif kind == "Mover" then Vector3.new(side * 80, 40, -fwd * 0.5)
		else Vector3.new(0, 30, -fwd) -- faceplant forward
	Ragdoll.enable(player, fling)
	ObstacleEvent:FireClient(player, "trip", kind, loss)

	local character = player.Character
	task.delay(OC.TripTime, function()
		if player.Character == character and run.tripped and not run.caught then
			run.tripped = false
			Ragdoll.disable(player)
		end
	end)
end

local function clear(player: Player, run: PlayerData.Run)
	run.combo += 1
	ObstacleEvent:FireClient(player, "clear", run.combo)
end

local function handle(player: Player, run: PlayerData.Run, humanoid: Humanoid, ob: Obstacle, x: number, fy: number, hazardsLive: boolean)
	local L = OC.Leniency
	if ob.kind == "Orb" then
		if not run.orbs[ob.id] and math.abs(x - ob.x) <= OC.PickupRadius and fy < 6 then
			run.orbs[ob.id] = true
			local bonus = 1 + math.min(run.combo, OC.ComboMax) * OC.ComboOrbBonus
			local added = PlayerData.addHuss(player, ob.value * PlayerData.multiplier(player) * bonus)
			local p = PlayerData.get(player)
			if added > 0 and p then
				HussGained:FireClient(player, added, p.Huss)
			end
			ObstacleEvent:FireClient(player, "orb", ob.id, added)
		end
		return
	end
	if not hazardsLive or run.tripped then
		return
	end
	if ob.kind == "Hurdle" then
		if fy < OC.HurdleHeight - L then
			trip(player, run, "Hurdle", humanoid, 0)
		else
			clear(player, run)
		end
	elseif ob.kind == "Wall" then
		local free = OC.WallGap / 2 - 1 + L
		if fy < OC.WallHeight and math.abs(x - ob.x) > free then
			trip(player, run, "Wall", humanoid, 0)
		else
			clear(player, run)
		end
	elseif ob.kind == "Mover" then
		-- The server sees the player ~ping late, so look at where the mover was then.
		local t = workspace:GetServerTimeNow() - player:GetNetworkPing() - 0.05
		local mx = moverX(ob, t)
		local ms = OC.MoverSize
		if math.abs(x - mx) < ms.X / 2 + 1 - L and fy < ms.Y - L then
			trip(player, run, "Mover", humanoid, if x >= mx then 1 else -1)
		else
			clear(player, run)
		end
	elseif ob.kind == "JumpPad" then
		if math.abs(x - ob.x) <= 6 + L and fy < 3 then
			ObstacleEvent:FireClient(player, "launch", OC.JumpPadLaunch)
		end
	elseif ob.kind == "Boost" then
		if math.abs(x - ob.x) <= 6 + L and fy < 3 then
			run.boostUntil = os.clock() + OC.BoostSeconds
			PlayerData.notifyChanged(player, "Boost")
			ObstacleEvent:FireClient(player, "boost", OC.BoostSeconds)
		end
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
		if not s or s.character ~= character or s.world ~= w or not s.lastPos then
			states[player] = { character = character, world = w, lastPos = pos, lastFoot = fy, maxD = d }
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
