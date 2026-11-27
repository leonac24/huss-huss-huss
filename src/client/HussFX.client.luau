--!strict
-- The whole joke: huss sound cadence, FOV, speed lines, camera shake, +1 popups.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Format"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local SC = Config.Sound
local CamC = Config.Camera
local SpeedC = Config.Speed

--------------------------------------------------------------------------------
-- Huss sound pool (round-robin so fast hussing overlaps instead of cutting off)
--------------------------------------------------------------------------------
local soundFolder = Instance.new("Folder")
soundFolder.Name = "HussSounds"
soundFolder.Parent = SoundService

local pool: { Sound } = {}
local echoes: { EchoSoundEffect } = {}
for i = 1, 6 do
	local s = Instance.new("Sound")
	s.Name = "Huss" .. i
	s.SoundId = SC.HussId
	s.Volume = SC.MinVolume
	s.Parent = soundFolder
	local echo = Instance.new("EchoSoundEffect")
	echo.Delay = 0.22
	echo.Feedback = 0.45
	echo.WetLevel = -4
	echo.Enabled = false
	echo.Parent = s
	table.insert(pool, s)
	table.insert(echoes, echo)
end
local nextSound = 1

if not string.find(SC.HussId, "rbxassetid://") then
	warn(
		"[HussFX] Playing the PLACEHOLDER whoosh, not your huss. Upload assets/huss.wav to Roblox and paste "
			.. 'its id into Config.Sound.HussId as "rbxassetid://<id>".'
	)
end

local function setEcho(on: boolean)
	for _, e in echoes do
		e.Enabled = on
	end
end
setEcho(player:GetAttribute("World") == 3)
player:GetAttributeChangedSignal("World"):Connect(function()
	setEcho(player:GetAttribute("World") == 3)
end)

local function playHuss(f: number)
	local s = pool[nextSound]
	nextSound = nextSound % #pool + 1
	local jitter = 1 + (math.random() * 2 - 1) * SC.PitchJitter
	s.PlaybackSpeed = (SC.MinPlaybackSpeed + (SC.MaxPlaybackSpeed - SC.MinPlaybackSpeed) * f) * jitter
	s.Volume = math.clamp(SC.MinVolume + (SC.MaxVolume - SC.MinVolume) * f, 0, SC.MaxVolume)
	s.TimePosition = 0
	s:Play()
end

--------------------------------------------------------------------------------
-- Speed lines (local-only thin neon streaks that whip past the camera)
--------------------------------------------------------------------------------
local lineFolder = Instance.new("Folder")
lineFolder.Name = "SpeedLines"
lineFolder.Parent = camera

type Line = { part: Part, life: number, maxLife: number, vel: Vector3 }
local lines: { Line } = {}
local freeLines: { Part } = {}

local function getLinePart(): Part
	local p = table.remove(freeLines)
	if p then
		return p
	end
	local np = Instance.new("Part")
	np.Anchored = true
	np.CanCollide = false
	np.CanQuery = false
	np.CanTouch = false
	np.CastShadow = false
	np.Material = Enum.Material.Neon
	np.Color = Color3.new(1, 1, 1)
	np.Parent = lineFolder
	return np
end

local function spawnLine(velocity: Vector3)
	local speed = velocity.Magnitude
	if speed < 1 then
		return
	end
	local dir = velocity.Unit
	local camCF = camera.CFrame
	local ahead = camCF.Position + dir * math.random(25, 60)
	local right = camCF.RightVector
	local up = camCF.UpVector
	local angle = math.random() * math.pi * 2
	local radius = math.random(5, 16)
	local pos = ahead + right * math.cos(angle) * radius + up * math.sin(angle) * radius * 0.7
	local p = getLinePart()
	local len = math.clamp(speed / 25, 3, 18)
	p.Size = Vector3.new(0.06, 0.06, len)
	p.CFrame = CFrame.lookAt(pos, pos + dir)
	p.Transparency = 0.35
	table.insert(lines, { part = p, life = 0, maxLife = 0.35, vel = -dir * speed * 0.6 })
end

local function updateLines(dt: number)
	for i = #lines, 1, -1 do
		local l = lines[i]
		l.life += dt
		if l.life >= l.maxLife then
			l.part.Transparency = 1
			table.insert(freeLines, l.part)
			table.remove(lines, i)
		else
			l.part.CFrame += l.vel * dt
			l.part.Transparency = 0.35 + 0.65 * (l.life / l.maxLife)
		end
	end
end

--------------------------------------------------------------------------------
-- Main loop
--------------------------------------------------------------------------------
local hussTimer = 0
local lineBudget = 0

-- 0 at walking speed, 1 at the speed cap; eased so it gets silly early.
local function speedFraction(speed: number): number
	local f = math.clamp((speed - SpeedC.Base) / (SpeedC.HardCap - SpeedC.Base), 0, 1)
	return f ^ 0.55
end

RunService.RenderStepped:Connect(function(dt)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not (humanoid and root) then
		return
	end
	local vel = root.AssemblyLinearVelocity
	local flatVel = Vector3.new(vel.X, 0, vel.Z)
	local speed = flatVel.Magnitude
	local ragdolled = humanoid:GetState() == Enum.HumanoidStateType.Physics
	local moving = humanoid.MoveDirection.Magnitude > 0 and speed > 2 and not ragdolled

	-- Huss cadence follows the target WalkSpeed so it doesn't stutter on bumps.
	local f = speedFraction(humanoid.WalkSpeed)
	if moving then
		local interval = SC.SlowInterval * (SC.FastInterval / SC.SlowInterval) ^ f
		hussTimer += dt
		if hussTimer >= interval then
			hussTimer = 0
			playHuss(f)
		end
	else
		hussTimer = SC.SlowInterval * 0.6 -- first step husses quickly
	end

	-- FOV widens with real speed.
	local realF = speedFraction(speed)
	local targetFov = CamC.BaseFOV + (CamC.MaxFOV - CamC.BaseFOV) * realF
	camera.FieldOfView += (targetFov - camera.FieldOfView) * math.min(1, dt * 6)

	-- Speed lines.
	if speed > CamC.SpeedLinesFrom and not ragdolled then
		lineBudget += dt * math.clamp((speed - CamC.SpeedLinesFrom) / 4, 4, 90)
		while lineBudget >= 1 do
			lineBudget -= 1
			spawnLine(flatVel)
		end
	else
		lineBudget = 0
	end
	updateLines(dt)

	-- Camera shake at silly speeds.
	if speed > CamC.ShakeFrom and not ragdolled then
		local amp = math.clamp((speed - CamC.ShakeFrom) / (SpeedC.HardCap - CamC.ShakeFrom), 0, 1) * 0.3
		humanoid.CameraOffset = Vector3.new((math.random() - 0.5) * amp, (math.random() - 0.5) * amp, 0)
	elseif humanoid.CameraOffset ~= Vector3.zero then
		humanoid.CameraOffset = Vector3.zero
	end
end)

--------------------------------------------------------------------------------
-- "+N" popups above your head (throttled; gains in between are summed)
--------------------------------------------------------------------------------
local popupGui = Instance.new("Folder")
popupGui.Name = "HussPopups"
popupGui.Parent = player:WaitForChild("PlayerGui")

local POP_COLORS = {
	Color3.fromRGB(255, 255, 255),
	Color3.fromRGB(255, 230, 80),
	Color3.fromRGB(120, 255, 140),
	Color3.fromRGB(110, 220, 255),
	Color3.fromRGB(255, 140, 220),
}

local pending = 0

local function spawnPopup(amount: number)
	local character = player.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	if not head then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Adornee = head
	bb.Size = UDim2.fromOffset(140, 48)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	local startOffset = Vector3.new((math.random() - 0.5) * 3, 2.5, 0)
	bb.StudsOffset = startOffset
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = POP_COLORS[math.random(1, #POP_COLORS)]
	t.TextStrokeTransparency = 0.2
	t.Text = "+" .. Format.number(amount)
	t.Rotation = (math.random() - 0.5) * 20
	t.Parent = bb
	bb.Parent = popupGui
	local info = TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(bb, info, { StudsOffset = startOffset + Vector3.new(0, 3.5, 0) }):Play()
	local fade = TweenService:Create(t, info, { TextTransparency = 1, TextStrokeTransparency = 1 })
	fade:Play()
	fade.Completed:Once(function()
		bb:Destroy()
	end)
end

Remotes.event("HussGained").OnClientEvent:Connect(function(amount: number)
	if typeof(amount) == "number" then
		pending += amount
	end
end)

task.spawn(function()
	local interval = 1 / Config.Popups.MaxPerSecond
	while true do
		task.wait(interval)
		if pending > 0 then
			local amount = pending
			pending = 0
			spawnPopup(amount)
		end
	end
end)
