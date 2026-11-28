--!strict
-- One low-poly chaser per player. Spawns behind you on the track, runs along the
-- road at a speed slightly below the section's expected speed. Catch = ragdoll,
-- lose a % of current-run Huss, respawn at the section start.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Format"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Tracks = require(Shared:WaitForChild("Tracks"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local World = require(script.Parent:WaitForChild("World"))
local Ragdoll = require(script.Parent:WaitForChild("Ragdoll"))

local CaughtRemote = Remotes.event("Caught")

local CC = Config.Chasers

local folder = Instance.new("Folder")
folder.Name = "Chasers"
folder.Parent = workspace

type Chaser = {
	model: Model,
	world: number,
	distance: number,
	x: number, -- offset from track center
	size: number,
	phase: number,
}

local chasers: { [Player]: Chaser } = {}
local cooldownUntil: { [Player]: number } = {}

type Look = { Name: string, Body: Color3, Accent: Color3, Shape: Enum.PartType, Size: number, Extra: string }
local LOOKS: { [string]: Look } = {
	Valley = { Name = "Hill Gremlin", Body = Color3.fromRGB(122, 84, 150), Accent = Color3.fromRGB(255, 170, 60), Shape = Enum.PartType.Ball, Size = 8, Extra = "Horns" },
	Party = { Name = "Party Bouncer", Body = Color3.fromRGB(255, 90, 170), Accent = Color3.fromRGB(80, 230, 255), Shape = Enum.PartType.Block, Size = 9, Extra = "Hat" },
	Moon = { Name = "Moon Thing", Body = Color3.fromRGB(120, 255, 120), Accent = Color3.fromRGB(255, 255, 255), Shape = Enum.PartType.Ball, Size = 9, Extra = "Antenna" },
}

local function bit(model: Model, props: { [string]: any }, class: string?): BasePart
	local p = Instance.new(class or "Part") :: BasePart
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = model
	return p
end

local function makeChaser(world: number): (Model, number)
	local look = LOOKS[Config.Worlds[world].Theme] or LOOKS.Valley
	local s = look.Size
	local model = Instance.new("Model")
	model.Name = look.Name
	local origin = CFrame.new(0, 0, 0)
	local body = bit(model, { Name = "Body", Shape = look.Shape, Size = Vector3.one * s, CFrame = origin, Color = look.Body })
	model.PrimaryPart = body
	-- Googly eyes on the front (-Z).
	for _, side in { -1, 1 } do
		bit(model, {
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * s * 0.32,
			CFrame = origin * CFrame.new(side * s * 0.2, s * 0.18, -s * 0.42),
			Color = Color3.new(1, 1, 1),
		})
		bit(model, {
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * s * 0.14,
			CFrame = origin * CFrame.new(side * s * 0.2, s * 0.18, -s * 0.56),
			Color = Color3.new(0, 0, 0),
		})
	end
	-- Mouth.
	bit(model, { Size = Vector3.new(s * 0.5, s * 0.08, 0.3), CFrame = origin * CFrame.new(0, -s * 0.15, -s * 0.5), Color = Color3.fromRGB(40, 0, 0) })
	-- Stubby legs.
	for _, side in { -1, 1 } do
		bit(model, { Size = Vector3.new(s * 0.18, s * 0.35, s * 0.18), CFrame = origin * CFrame.new(side * s * 0.25, -s * 0.55, 0), Color = look.Accent })
	end
	if look.Extra == "Horns" then
		for _, side in { -1, 1 } do
			bit(model, {
				Size = Vector3.new(s * 0.12, s * 0.35, s * 0.2),
				CFrame = origin * CFrame.new(side * s * 0.3, s * 0.55, 0) * CFrame.Angles(0, 0, math.rad(-side * 20)),
				Color = look.Accent,
			}, "WedgePart")
		end
	elseif look.Extra == "Hat" then
		bit(model, { Size = Vector3.new(s * 0.4, s * 0.5, s * 0.4), CFrame = origin * CFrame.new(0, s * 0.72, 0), Color = look.Accent, Material = Enum.Material.Neon }, "WedgePart")
	elseif look.Extra == "Antenna" then
		bit(model, { Size = Vector3.new(0.3, s * 0.5, 0.3), CFrame = origin * CFrame.new(0, s * 0.7, 0), Color = look.Accent })
		bit(model, { Shape = Enum.PartType.Ball, Size = Vector3.one * s * 0.18, CFrame = origin * CFrame.new(0, s * 0.98, 0), Color = Color3.fromRGB(255, 60, 60), Material = Enum.Material.Neon })
	end
	-- Name tag.
	local tag = Instance.new("BillboardGui")
	tag.Size = UDim2.fromOffset(160, 30)
	tag.StudsOffset = Vector3.new(0, s * 0.9 + 2, 0)
	tag.MaxDistance = 250
	tag.AlwaysOnTop = false
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = look.Body
	t.TextStrokeTransparency = 0
	t.Text = look.Name
	t.Parent = tag
	tag.Adornee = body
	tag.Parent = body
	return model, s
end

local function removeChaser(player: Player, cooldown: number?)
	local c = chasers[player]
	if c then
		c.model:Destroy()
		chasers[player] = nil
	end
	if cooldown then
		cooldownUntil[player] = os.clock() + cooldown
	end
end

local function chaserSpeed(world: number, distance: number): number
	local section = Tracks.sectionAt(world, distance)
	local expected = Config.Worlds[world].Gates[section].ExpectedHuss
	return math.max(CC.MinSpeed, Config.speedForHuss(expected) * CC.SpeedFactor)
end

local function catch(player: Player, chaser: Chaser)
	local run = PlayerData.run(player)
	local p = PlayerData.get(player)
	local character = player.Character
	if not (run and p and character) or run.caught then
		return
	end
	run.caught = true

	local loss = math.floor(p.Huss * CC.HussLossPercent)
	run.lastLoss = loss
	run.lastLossTime = os.clock()
	PlayerData.setHuss(player, p.Huss - loss)

	run.combo = 0
	run.tripped = false
	Ragdoll.enable(player, Vector3.new((math.random() - 0.5) * 40, 70, -90))
	CaughtRemote:FireClient(player, loss, CC.ReviveWindow)
	World.notify(player, chaser.model.Name .. " GOT YOU! -" .. Format.number(loss) .. " Huss", "caught")

	-- Chaser hangs around for the moment, then leaves.
	task.delay(1.2, function()
		if chasers[player] == chaser then
			removeChaser(player, CC.RagdollTime + CC.RespawnCooldown)
		end
	end)
	cooldownUntil[player] = os.clock() + CC.RagdollTime + CC.RespawnCooldown

	task.delay(CC.RagdollTime, function()
		if player.Parent == Players then
			player:LoadCharacter() -- WorldService places it at the section start
		end
	end)
end

--------------------------------------------------------------------------------
-- Main loop
--------------------------------------------------------------------------------
RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local run = PlayerData.run(player)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local chaser = chasers[player]

		if not (run and root and humanoid) or humanoid.Health <= 0 then
			if chaser then
				removeChaser(player)
			end
			continue
		end
		if run.caught then
			continue
		end

		local w = run.world
		local pos = root.Position
		local onTrack = Tracks.worldAt(pos) == w
		local d = Tracks.distanceAlong(w, pos)
		local o = Tracks.origin(w)

		if not onTrack or d < Config.Track.SafeZone or d > Config.Worlds[w].Length then
			if chaser then
				removeChaser(player, 1.5)
			end
			continue
		end

		if not chaser then
			if now >= (cooldownUntil[player] or 0) and humanoid.MoveDirection.Magnitude > 0 then
				local model, size = makeChaser(w)
				local startD = math.max(d - CC.SpawnBehind, 0)
				chaser = {
					model = model,
					world = w,
					distance = startD,
					x = pos.X - o.X,
					size = size,
					phase = math.random() * 10,
				}
				model:PivotTo(CFrame.new(o.X + chaser.x, size * 0.8, o.Z - startD))
				model.Parent = folder
				chasers[player] = chaser
			end
			continue
		end

		if chaser.world ~= w then
			removeChaser(player, 1)
			continue
		end
		-- You respawned at a checkpoint behind it: it loses track of you.
		if d < chaser.distance - 5 then
			removeChaser(player, CC.RespawnCooldown)
			continue
		end

		local speed = chaserSpeed(w, chaser.distance)
		chaser.distance = math.min(chaser.distance + speed * dt, d)
		local targetX = pos.X - o.X
		local dx = targetX - chaser.x
		chaser.x += math.clamp(dx, -speed * 0.7 * dt, speed * 0.7 * dt)
		chaser.phase += dt * math.clamp(speed / 6, 4, 30)

		local hop = math.abs(math.sin(chaser.phase)) * chaser.size * 0.35
		local cpos = Vector3.new(o.X + chaser.x, chaser.size * 0.8 + hop, o.Z - chaser.distance)
		local lookAt = Vector3.new(pos.X, cpos.Y, pos.Z)
		if (lookAt - cpos).Magnitude > 0.1 then
			chaser.model:PivotTo(CFrame.lookAt(cpos, lookAt) * CFrame.Angles(0, 0, math.sin(chaser.phase) * 0.15))
		end

		local gap = d - chaser.distance
		if gap <= CC.CatchDistance and math.abs(dx) <= CC.CatchDistance + chaser.size * 0.5 then
			catch(player, chaser)
		elseif gap > CC.DespawnBehind then
			removeChaser(player, CC.RespawnCooldown)
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	removeChaser(player)
	cooldownUntil[player] = nil
end)
