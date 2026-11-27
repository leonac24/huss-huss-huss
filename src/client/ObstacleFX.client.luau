--!strict
-- Client side of obstacles: animates movers (same formula the server checks),
-- hides collected orbs, jump-pad launches, and trip/combo/boost feedback.

local CollectionService = game:GetService("CollectionService")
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

--------------------------------------------------------------------------------
-- Movers
--------------------------------------------------------------------------------
type Mover = { part: BasePart, y: number, z: number, cx: number, amp: number, period: number, phase: number, world: number }
local movers: { [BasePart]: Mover } = {}

local function addMover(inst: Instance)
	if not inst:IsA("BasePart") then
		return
	end
	local function num(name: string, default: number): number
		local v = inst:GetAttribute(name)
		return if typeof(v) == "number" then v else default
	end
	movers[inst] = {
		part = inst,
		y = inst.Position.Y,
		z = inst.Position.Z,
		cx = num("CenterX", inst.Position.X),
		amp = num("Amp", 0),
		period = math.max(num("Period", 3), 0.1),
		phase = num("Phase", 0),
		world = num("World", 1),
	}
end
for _, inst in CollectionService:GetTagged("Mover") do
	addMover(inst)
end
CollectionService:GetInstanceAddedSignal("Mover"):Connect(addMover)
CollectionService:GetInstanceRemovedSignal("Mover"):Connect(function(inst)
	movers[inst :: BasePart] = nil
end)

local function currentWorld(): number
	local w = player:GetAttribute("World")
	return if typeof(w) == "number" then w else 1
end

RunService.RenderStepped:Connect(function()
	local t = workspace:GetServerTimeNow()
	local w = currentWorld()
	for part, m in movers do
		if m.world == w then
			local x = m.cx + m.amp * math.sin(2 * math.pi * t / m.period + m.phase)
			local spin = if part.Name == "Log" then CFrame.Angles(t * 6, 0, 0) else CFrame.identity
			part.CFrame = CFrame.new(x, m.y, m.z) * spin
		end
	end
end)

--------------------------------------------------------------------------------
-- Orbs
--------------------------------------------------------------------------------
local orbs: { [number]: BasePart } = {}
local function addOrb(inst: Instance)
	local id = inst:GetAttribute("OrbId")
	if inst:IsA("BasePart") and typeof(id) == "number" then
		orbs[id] = inst
	end
end
for _, inst in CollectionService:GetTagged("HussOrb") do
	addOrb(inst)
end
CollectionService:GetInstanceAddedSignal("HussOrb"):Connect(addOrb)

local orbSound = Instance.new("Sound")
orbSound.Name = "OrbHuss"
orbSound.SoundId = Config.Sound.HussId
orbSound.Volume = 0.7
orbSound.Parent = SoundService

local orbStreak = 0
local lastOrbTime = 0

local function collectOrb(id: number)
	local orb = orbs[id]
	if orb then
		orb.Transparency = 1
	end
	local now = os.clock()
	orbStreak = if now - lastOrbTime < 0.8 then orbStreak + 1 else 0
	lastOrbTime = now
	-- Each orb in a line husses a little higher.
	orbSound.PlaybackSpeed = 1.1 + math.min(orbStreak, 12) * 0.08
	orbSound.TimePosition = 0
	orbSound:Play()
end

local function resetOrbs()
	for _, orb in orbs do
		orb.Transparency = 0
	end
end

--------------------------------------------------------------------------------
-- Feedback UI
--------------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "ObstacleFX"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local flash = Instance.new("Frame")
flash.Size = UDim2.fromScale(1, 1)
flash.BackgroundColor3 = Color3.fromRGB(255, 40, 40)
flash.BackgroundTransparency = 1
flash.BorderSizePixel = 0
flash.ZIndex = 1
flash.Parent = gui

local function bigText(position: UDim2, size: UDim2, color: Color3): (TextLabel, UIScale)
	local t = Instance.new("TextLabel")
	t.AnchorPoint = Vector2.new(0.5, 0.5)
	t.Position = position
	t.Size = size
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = color
	t.TextStrokeTransparency = 0
	t.Visible = false
	t.ZIndex = 5
	t.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = t
	return t, scale
end

local shout, shoutScale = bigText(UDim2.fromScale(0.5, 0.42), UDim2.fromOffset(520, 100), Color3.fromRGB(255, 80, 80))
local comboLabel, comboScale = bigText(UDim2.new(0.5, 0, 1, -150), UDim2.fromOffset(300, 46), Color3.fromRGB(120, 255, 140))

local shoutToken = 0
local function showShout(text: string, color: Color3, seconds: number)
	shoutToken += 1
	local token = shoutToken
	shout.Text = text
	shout.TextColor3 = color
	shout.Rotation = math.random(-8, 8)
	shout.Visible = true
	shoutScale.Scale = 0.3
	TweenService:Create(shoutScale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(seconds, function()
		if shoutToken == token then
			shout.Visible = false
		end
	end)
end

local function setCombo(n: number)
	if n <= 1 then
		comboLabel.Visible = false
		return
	end
	comboLabel.Visible = true
	comboLabel.Text = "CLEAN x" .. n .. "  🔥"
	comboLabel.TextColor3 = if n >= 10 then Color3.fromRGB(255, 200, 40) else Color3.fromRGB(120, 255, 140)
	comboScale.Scale = 1.35
	TweenService:Create(comboScale, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1 }):Play()
end

local TRIP_TEXT: { [string]: { string } } = {
	Hurdle = { "FACEPLANT", "TRIPPED!", "OOF", "SKILL ISSUE" },
	Wall = { "SMACK!", "BONK", "THAT'S A WALL", "SPLAT" },
	Mover = { "STEAMROLLED", "YOINKED", "GET OUT THE WAY", "BODIED" },
}

--------------------------------------------------------------------------------
-- Server events
--------------------------------------------------------------------------------
Remotes.event("ObstacleEvent").OnClientEvent:Connect(function(kind: any, a: any, b: any)
	if kind == "orb" and typeof(a) == "number" then
		collectOrb(a)
	elseif kind == "reset" then
		resetOrbs()
		setCombo(0)
	elseif kind == "clear" and typeof(a) == "number" then
		setCombo(a)
	elseif kind == "trip" then
		setCombo(0)
		local options = TRIP_TEXT[if typeof(a) == "string" then a else "Hurdle"] or TRIP_TEXT.Hurdle
		local msg = options[math.random(1, #options)]
		if typeof(b) == "number" and b > 0 then
			msg ..= "\n-" .. Format.number(b) .. " huss"
		end
		showShout(msg, Color3.fromRGB(255, 80, 80), 1.4)
		flash.BackgroundTransparency = 0.55
		TweenService:Create(flash, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
	elseif kind == "launch" and typeof(a) == "number" then
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid then
			humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			local v = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(v.X, a, v.Z)
		end
		showShout("YEET", Color3.fromRGB(90, 255, 90), 0.9)
	elseif kind == "boost" then
		showShout("BOOST!!", Color3.fromRGB(60, 220, 255), 0.9)
		local camera = workspace.CurrentCamera
		camera.FieldOfView = math.min(camera.FieldOfView + 15, 120)
	end
end)

Remotes.event("WorldChanged").OnClientEvent:Connect(function()
	resetOrbs()
end)
