--!strict
-- Procedurally builds every world track from Config so nothing is hand-placed.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Format"))
local Tracks = require(Shared:WaitForChild("Tracks"))

local T = Config.Track
local SEGMENT = 2000 -- max part length

local WorldBuilder = {}

local function part(props: { [string]: any }, parent: Instance): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

local function wedge(props: { [string]: any }, parent: Instance): WedgePart
	local p = Instance.new("WedgePart")
	p.Anchored = true
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

-- Text that faces players running toward -Z (the part's Back face).
local function label(target: BasePart, text: string, color: Color3?, face: Enum.NormalId?)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face or Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 20
	gui.LightInfluence = 0
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = color or Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.3
	t.Text = text
	t.Parent = gui
	gui.Parent = target
end

type Theme = {
	Ground: Color3,
	Road: Color3,
	RoadMaterial: Enum.Material,
	GateColor: Color3,
	MarkerColor: Color3,
	Pit: Color3,
	PitMaterial: Enum.Material,
}

local THEMES: { [string]: Theme } = {
	Valley = {
		Ground = Color3.fromRGB(106, 176, 76),
		Road = Color3.fromRGB(156, 116, 74),
		RoadMaterial = Enum.Material.Ground,
		GateColor = Color3.fromRGB(255, 196, 40),
		MarkerColor = Color3.fromRGB(240, 240, 220),
		Pit = Color3.fromRGB(255, 90, 20), -- lava
		PitMaterial = Enum.Material.CrackedLava,
	},
	Party = {
		Ground = Color3.fromRGB(70, 120, 66),
		Road = Color3.fromRGB(58, 58, 64),
		RoadMaterial = Enum.Material.Asphalt,
		GateColor = Color3.fromRGB(255, 60, 200),
		MarkerColor = Color3.fromRGB(255, 255, 255),
		Pit = Color3.fromRGB(255, 40, 150), -- a pool of glowing punch
		PitMaterial = Enum.Material.Neon,
	},
	Moon = {
		Ground = Color3.fromRGB(140, 140, 148),
		Road = Color3.fromRGB(205, 205, 212),
		RoadMaterial = Enum.Material.Slate,
		GateColor = Color3.fromRGB(90, 220, 255),
		MarkerColor = Color3.fromRGB(200, 255, 255),
		Pit = Color3.fromRGB(8, 6, 20), -- the void of space
		PitMaterial = Enum.Material.SmoothPlastic,
	},
}

local function buildBase(world: number, def: Config.WorldDef, theme: Theme, folder: Folder)
	local o = Tracks.origin(world)
	local startZ = o.Z + T.SpawnAreaLength
	local endZ = o.Z - def.Length - 250

	-- Cliffs on both sides, the pit in the lane. ObstacleService builds the
	-- platforms over it; only the spawn area is solid ground here.
	local sideWidth = (T.GroundWidth - T.PlayWidth) / 2
	local pitTop = Config.Obby.PitTop
	local z = startZ
	while z > endZ do
		local len = math.min(SEGMENT, z - endZ)
		local zc = z - len / 2
		for _, side in { -1, 1 } do
			part({
				Name = "Ground",
				Size = Vector3.new(sideWidth, 40, len),
				CFrame = CFrame.new(o.X + side * (T.PlayWidth / 2 + sideWidth / 2), -20, zc),
				Color = theme.Ground,
			}, folder)
		end
		part({
			Name = "Pit",
			Size = Vector3.new(T.PlayWidth + 2, 4, len),
			CFrame = CFrame.new(o.X, pitTop - 2, zc),
			Color = theme.Pit,
			Material = theme.PitMaterial,
		}, folder)
		z -= len
	end
	part({
		Name = "SpawnPad",
		Size = Vector3.new(T.PlayWidth, 2, T.SpawnAreaLength),
		CFrame = CFrame.new(o.X, -1, o.Z + T.SpawnAreaLength / 2),
		Color = theme.Road,
		Material = theme.RoadMaterial,
	}, folder)

	-- Invisible walls on all four sides keep you off the grass. Tall and thick so
	-- launch pads and ragdoll flings can't get over or through them.
	local wallH, wallT = 400, 8
	-- Parts max out at 2048 studs, so the long walls go in segments like the ground.
	local wz = startZ + wallT
	local stopZ = endZ - wallT
	while wz > stopZ do
		local len = math.min(SEGMENT, wz - stopZ)
		local zc = wz - len / 2
		for _, side in { -1, 1 } do
			part({
				Name = "Wall",
				Size = Vector3.new(wallT, wallH, len),
				CFrame = CFrame.new(o.X + side * (T.PlayWidth / 2 + wallT / 2), wallH / 2 - 30, zc),
				Transparency = 1,
			}, folder)
		end
		-- A ceiling, so nothing flies out over the top.
		part({
			Name = "Ceiling",
			Size = Vector3.new(T.PlayWidth + wallT * 2, wallT, len),
			CFrame = CFrame.new(o.X, wallH - 30 + wallT / 2, zc),
			Transparency = 1,
		}, folder)
		wz -= len
	end
	for _, ez in { startZ + wallT / 2, endZ - wallT / 2 } do
		part({
			Name = "Wall",
			Size = Vector3.new(T.PlayWidth + wallT * 2, wallH, wallT),
			CFrame = CFrame.new(o.X, wallH / 2 - 30, ez),
			Transparency = 1,
		}, folder)
	end


	-- Start line + title arch.
	part({
		Name = "StartLine",
		Size = Vector3.new(T.RoadWidth, 0.2, 3),
		CFrame = CFrame.new(o.X, 0.15, o.Z),
		Color = Color3.new(1, 1, 1),
		Material = Enum.Material.Neon,
	}, folder)
	local title = part({
		Name = "Title",
		Size = Vector3.new(T.RoadWidth + 10, 10, 1),
		CFrame = CFrame.new(o.X, 26, o.Z - 30),
		Color = theme.GateColor,
	}, folder)
	label(title, string.upper(def.Name) .. "  ·  OBBY", Color3.new(1, 1, 1))
	for _, side in { -1, 1 } do
		part({
			Size = Vector3.new(3, 26, 3),
			CFrame = CFrame.new(o.X + side * (T.RoadWidth / 2 + 3.5), 13, o.Z - 30),
			Color = theme.GateColor,
			CanCollide = false,
		}, folder)
	end

	-- Distance markers.
	local d = T.MarkerEvery
	while d < def.Length do
		local x = o.X + T.PlayWidth / 2 + 4
		part({ Size = Vector3.new(0.6, 8, 0.6), CFrame = CFrame.new(x, 4, o.Z - d), Color = theme.MarkerColor, CanCollide = false }, folder)
		local board = part({
			Size = Vector3.new(8, 4, 0.4),
			CFrame = CFrame.new(x, 9, o.Z - d),
			Color = Color3.fromRGB(30, 30, 36),
			CanCollide = false,
		}, folder)
		label(board, Format.number(d), theme.MarkerColor)
		d += T.MarkerEvery
	end

	-- Win gates.
	for i, gate in def.Gates do
		local gz = o.Z - gate.Distance
		local isFinal = i == #def.Gates
		local color = if isFinal then Color3.fromRGB(255, 255, 255) else theme.GateColor
		for _, side in { -1, 1 } do
			part({
				Size = Vector3.new(4, 34, 4),
				CFrame = CFrame.new(o.X + side * (T.RoadWidth / 2 + 4), 17, gz),
				Color = color,
				Material = Enum.Material.Neon,
				CanCollide = false,
			}, folder)
		end
		local beam = part({
			Name = "Gate" .. i,
			Size = Vector3.new(T.RoadWidth + 12, 9, 2),
			CFrame = CFrame.new(o.X, 34, gz),
			Color = Color3.fromRGB(25, 25, 30),
			CanCollide = false,
		}, folder)
		local text = if isFinal
			then string.format("FINISH  ·  +%s WINS", Format.number(gate.Wins))
			else string.format("GATE %d  ·  +%s WINS", i, Format.number(gate.Wins))
		label(beam, text, color)
		part({
			Size = Vector3.new(T.RoadWidth, 0.2, 2),
			CFrame = CFrame.new(o.X, 0.15, gz),
			Color = color,
			Material = Enum.Material.Neon,
			CanCollide = false,
		}, folder)
	end

	-- Portal past the finish.
	local nextName = if Config.Worlds[world + 1] then Config.Worlds[world + 1].Name else "REBIRTH TIME"
	local portal = part({
		Name = "Portal",
		Size = Vector3.new(T.RoadWidth + 20, 40, 2),
		CFrame = CFrame.new(o.X, 20, o.Z - def.Length - 120),
		Color = Color3.fromRGB(150, 80, 255),
		Material = Enum.Material.Neon,
		Transparency = 0.3,
		CanCollide = false,
	}, folder)
	label(portal, "→ " .. string.upper(nextName), Color3.new(1, 1, 1))
end

local function sides(): { number }
	return { -1, 1 }
end

local function buildValley(world: number, def: Config.WorldDef, folder: Folder, rng: Random)
	local o = Tracks.origin(world)
	local greens = { Color3.fromRGB(86, 156, 66), Color3.fromRGB(120, 186, 84), Color3.fromRGB(72, 136, 60) }
	local z = 40
	while z < def.Length + 200 do
		for _, side in sides() do
			if rng:NextNumber() < 0.8 then
				local size = rng:NextNumber(40, 130)
				local x = o.X + side * (T.RoadWidth / 2 + 25 + size * 0.35 + rng:NextNumber(0, 60))
				x = math.clamp(x, o.X - T.GroundWidth / 2 + size * 0.3, o.X + T.GroundWidth / 2 - size * 0.3)
				part({
					Name = "Hill",
					Shape = Enum.PartType.Ball,
					Size = Vector3.one * size,
					CFrame = CFrame.new(x, -size * 0.32, o.Z - z),
					Color = greens[rng:NextInteger(1, #greens)],
				}, folder)
			end
		end
		z += rng:NextNumber(55, 90)
	end
	-- Low-poly trees.
	z = 25
	while z < def.Length + 200 do
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local x = o.X + side * (T.PlayWidth / 2 + rng:NextNumber(6, 40))
		local h = rng:NextNumber(8, 16)
		part({ Size = Vector3.new(2, h, 2), CFrame = CFrame.new(x, h / 2, o.Z - z), Color = Color3.fromRGB(110, 76, 48), CanCollide = false }, folder)
		local c = rng:NextNumber(8, 14)
		part({
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * c,
			CFrame = CFrame.new(x, h + c * 0.3, o.Z - z),
			Color = greens[rng:NextInteger(1, #greens)],
			CanCollide = false,
		}, folder)
		z += rng:NextNumber(30, 70)
	end
end

local PARTY_SIGNS = {
	"everybody's partying except you",
	"PRIVATE PARTY",
	"you are not invited",
	"no hussers allowed",
	"party's full, sorry",
	"we can hear you hussing",
	"everybody's partying except you",
}

local function buildParty(world: number, def: Config.WorldDef, folder: Folder, rng: Random)
	local o = Tracks.origin(world)
	local walls = {
		Color3.fromRGB(255, 214, 165),
		Color3.fromRGB(180, 220, 255),
		Color3.fromRGB(255, 190, 210),
		Color3.fromRGB(210, 255, 200),
		Color3.fromRGB(240, 240, 240),
	}
	local lightColors = {
		Color3.fromRGB(255, 0, 170),
		Color3.fromRGB(0, 200, 255),
		Color3.fromRGB(255, 220, 0),
		Color3.fromRGB(120, 255, 0),
	}
	-- Sidewalks.
	for _, side in sides() do
		part({
			Size = Vector3.new(8, 1, def.Length + 300),
			CFrame = CFrame.new(o.X + side * (T.PlayWidth / 2 + 4), -0.3, o.Z - def.Length / 2 + 20),
			Color = Color3.fromRGB(190, 190, 195),
		}, folder)
	end
	local count = 0
	local z = 40
	while z < def.Length + 150 do
		for _, side in sides() do
			count += 1
			local hx = o.X + side * (T.RoadWidth / 2 + 48)
			local hz = o.Z - z
			local w, h, dpt = 40, rng:NextNumber(20, 28), 34
			part({ Name = "House", Size = Vector3.new(dpt, h, w), CFrame = CFrame.new(hx, h / 2, hz), Color = walls[rng:NextInteger(1, #walls)] }, folder)
			-- Gable roof from two wedges.
			local roofColor = Color3.fromRGB(rng:NextInteger(90, 150), 50, 50)
			for _, r in { -1, 1 } do
				wedge({
					Size = Vector3.new(w, 10, dpt / 2),
					CFrame = CFrame.new(hx + r * dpt / 4, h + 5, hz) * CFrame.Angles(0, math.rad(-r * 90), 0),
					Color = roofColor,
				}, folder)
			end
			-- Door and glowing windows facing the street.
			local faceX = hx - side * (dpt / 2 + 0.1)
			local firstWindow: Part? = nil
			part({ Size = Vector3.new(0.4, 9, 5), CFrame = CFrame.new(faceX, 4.5, hz), Color = Color3.fromRGB(90, 55, 30), CanCollide = false }, folder)
			for i, wz in { -12, 12 } do
				local win = part({
					Name = "PartyWindow",
					Size = Vector3.new(0.4, 6, 7),
					CFrame = CFrame.new(faceX, h * 0.6, hz + wz),
					Color = lightColors[rng:NextInteger(1, #lightColors)],
					Material = Enum.Material.Neon,
					CanCollide = false,
				}, folder)
				CollectionService:AddTag(win, "PartyLight")
				if i == 1 then
					firstWindow = win
					local light = Instance.new("PointLight")
					light.Range = 22
					light.Brightness = 3
					light.Color = win.Color
					light.Parent = win
				end
			end
			if Config.Sound.PartyMusicId ~= 0 and count % 6 == 0 and firstWindow then
				local music = Instance.new("Sound")
				music.SoundId = "rbxassetid://" .. tostring(Config.Sound.PartyMusicId)
				music.Looped = true
				music.Volume = 0.6
				music.RollOffMaxDistance = 140
				music.RollOffMinDistance = 20
				music.Playing = true
				music.Parent = firstWindow
			end
		end
		z += 90
	end
	-- Signs.
	local d = 300
	local i = 0
	while d < def.Length do
		i += 1
		local side = if i % 2 == 0 then -1 else 1
		local x = o.X + side * (T.PlayWidth / 2 + 10)
		part({ Size = Vector3.new(0.8, 10, 0.8), CFrame = CFrame.new(x, 5, o.Z - d), Color = Color3.fromRGB(80, 80, 80), CanCollide = false }, folder)
		local board = part({
			Size = Vector3.new(20, 7, 0.5),
			CFrame = CFrame.new(x, 12, o.Z - d),
			Color = Color3.fromRGB(255, 255, 255),
			CanCollide = false,
		}, folder)
		label(board, PARTY_SIGNS[(i - 1) % #PARTY_SIGNS + 1], Color3.fromRGB(230, 30, 90))
		d += 650
	end
end

local function buildMoon(world: number, def: Config.WorldDef, folder: Folder, rng: Random)
	local o = Tracks.origin(world)
	local z = 30
	while z < def.Length + 200 do
		for _, side in sides() do
			if rng:NextNumber() < 0.7 then
				local dia = rng:NextNumber(14, 60)
				local x = o.X + side * (T.PlayWidth / 2 + dia / 2 + rng:NextNumber(2, 80))
				x = math.clamp(x, o.X - T.GroundWidth / 2 + dia / 2, o.X + T.GroundWidth / 2 - dia / 2)
				-- Rim + darker floor.
				part({
					Shape = Enum.PartType.Cylinder,
					Size = Vector3.new(1.2, dia, dia),
					CFrame = CFrame.new(x, 0.3, o.Z - z) * CFrame.Angles(0, 0, math.rad(90)),
					Color = Color3.fromRGB(160, 160, 168),
					CanCollide = false,
				}, folder)
				part({
					Shape = Enum.PartType.Cylinder,
					Size = Vector3.new(1.3, dia * 0.8, dia * 0.8),
					CFrame = CFrame.new(x, 0.35, o.Z - z) * CFrame.Angles(0, 0, math.rad(90)),
					Color = Color3.fromRGB(105, 105, 112),
					CanCollide = false,
				}, folder)
			end
			if rng:NextNumber() < 0.5 then
				local s = rng:NextNumber(2, 7)
				part({
					Shape = Enum.PartType.Ball,
					Size = Vector3.one * s,
					CFrame = CFrame.new(o.X + side * (T.PlayWidth / 2 + s + rng:NextNumber(2, 110)), s * 0.25, o.Z - z - 20),
					Color = Color3.fromRGB(120, 120, 128),
				}, folder)
			end
		end
		z += rng:NextNumber(50, 80)
	end
	-- Earth hanging in the sky.
	part({
		Name = "Earth",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * 500,
		CFrame = CFrame.new(o.X + 1400, 700, o.Z - def.Length * 0.6),
		Color = Color3.fromRGB(60, 120, 255),
		CanCollide = false,
		CastShadow = false,
	}, folder)
	-- Flag at the start.
	part({ Size = Vector3.new(0.5, 14, 0.5), CFrame = CFrame.new(o.X - 30, 7, o.Z + 10), Color = Color3.fromRGB(220, 220, 220), CanCollide = false }, folder)
	local flag = part({ Size = Vector3.new(10, 6, 0.3), CFrame = CFrame.new(o.X - 25, 11, o.Z + 10), Color = Color3.fromRGB(255, 255, 255), CanCollide = false }, folder)
	label(flag, "HUSS WAS HERE", Color3.fromRGB(220, 30, 30))
	label(flag, "HUSS WAS HERE", Color3.fromRGB(220, 30, 30), Enum.NormalId.Front)
end

function WorldBuilder.buildAll(): Folder
	local old = workspace:FindFirstChild("Worlds")
	if old then
		old:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name = "Worlds"

	for world, def in Config.Worlds do
		local folder = Instance.new("Folder")
		folder.Name = def.Name
		local theme = THEMES[def.Theme] or THEMES.Valley
		buildBase(world, def, theme, folder)
		local rng = Random.new(world * 1337)
		if def.Theme == "Valley" then
			buildValley(world, def, folder, rng)
		elseif def.Theme == "Party" then
			buildParty(world, def, folder, rng)
		elseif def.Theme == "Moon" then
			buildMoon(world, def, folder, rng)
		end
		folder.Parent = root
	end

	-- Everyone spawns at the start of world 1.
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = Vector3.new(14, 1, 14)
	spawn.CFrame = Tracks.startCFrame(1) - Vector3.new(0, 4.4, 0)
	spawn.Material = Enum.Material.Neon
	spawn.Color = Color3.fromRGB(255, 196, 40)
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.Parent = root

	root.Parent = workspace
	return root
end

return WorldBuilder
