--!strict
-- Per-world lighting + gravity, flashing party windows, and client-side ragdoll.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local player = Players.LocalPlayer
local DEFAULT_GRAVITY = 196.2

local PRESETS: { [string]: { [string]: any } } = {
	Valley = {
		ClockTime = 14.5,
		Brightness = 2.2,
		OutdoorAmbient = Color3.fromRGB(140, 140, 140),
		FogColor = Color3.fromRGB(190, 225, 255),
		FogEnd = 1800,
	},
	Party = {
		ClockTime = 20.6,
		Brightness = 1.2,
		OutdoorAmbient = Color3.fromRGB(80, 60, 120),
		FogColor = Color3.fromRGB(40, 20, 60),
		FogEnd = 1400,
	},
	Moon = {
		ClockTime = 0,
		Brightness = 1,
		OutdoorAmbient = Color3.fromRGB(150, 150, 175),
		FogColor = Color3.fromRGB(0, 0, 0),
		FogEnd = 100000,
	},
}

local currentTheme = ""

local function applyWorld(world: number)
	local def = Config.Worlds[world]
	if not def then
		return
	end
	workspace.Gravity = if def.Theme == "Moon" then DEFAULT_GRAVITY * Config.MoonGravityScale else DEFAULT_GRAVITY
	if def.Theme == currentTheme then
		return
	end
	local instant = currentTheme == ""
	currentTheme = def.Theme
	local preset = PRESETS[def.Theme] or PRESETS.Valley
	if instant then
		for k, v in preset do
			(Lighting :: any)[k] = v
		end
	else
		TweenService:Create(Lighting, TweenInfo.new(1.2), preset):Play()
	end
end

local function currentWorld(): number
	local w = player:GetAttribute("World")
	return if typeof(w) == "number" then w else 1
end

applyWorld(currentWorld())
player:GetAttributeChangedSignal("World"):Connect(function()
	applyWorld(currentWorld())
end)

--------------------------------------------------------------------------------
-- Party windows flash (only while you're on The Party Street)
--------------------------------------------------------------------------------
local PARTY_COLORS = {
	Color3.fromRGB(255, 0, 170),
	Color3.fromRGB(0, 200, 255),
	Color3.fromRGB(255, 220, 0),
	Color3.fromRGB(120, 255, 0),
	Color3.fromRGB(255, 80, 0),
	Color3.fromRGB(170, 60, 255),
}

local windows: { BasePart } = {}
local function addWindow(inst: Instance)
	if inst:IsA("BasePart") then
		table.insert(windows, inst)
	end
end
for _, inst in CollectionService:GetTagged("PartyLight") do
	addWindow(inst)
end
CollectionService:GetInstanceAddedSignal("PartyLight"):Connect(addWindow)
CollectionService:GetInstanceRemovedSignal("PartyLight"):Connect(function(inst)
	local i = table.find(windows, inst :: BasePart)
	if i then
		table.remove(windows, i)
	end
end)

task.spawn(function()
	while true do
		task.wait(0.22)
		if currentTheme == "Party" and #windows > 0 then
			for _ = 1, math.max(1, math.floor(#windows / 4)) do
				local w = windows[math.random(1, #windows)]
				local c = PARTY_COLORS[math.random(1, #PARTY_COLORS)]
				w.Color = c
				local light = w:FindFirstChildOfClass("PointLight")
				if light then
					light.Color = c
				end
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- Ragdoll: the server swaps joints for ball sockets; we own our character's
-- physics, so we flip the humanoid into Physics and fling.
--------------------------------------------------------------------------------
Remotes.event("Ragdoll").OnClientEvent:Connect(function(fling: Vector3)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not (humanoid and root) then
		return
	end
	humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	if typeof(fling) == "Vector3" then
		root.AssemblyLinearVelocity = fling
	end
	local spin = Config.Ragdoll.Spin
	root.AssemblyAngularVelocity = Vector3.new(
		(math.random() * 2 - 1) * spin,
		(math.random() * 2 - 1) * spin * 0.5,
		(math.random() * 2 - 1) * spin
	)
	-- After the initial hit, bleed off sliding and tumbling so the body settles.
	local started = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.Heartbeat:Connect(function(dt)
		if not root.Parent or humanoid:GetState() ~= Enum.HumanoidStateType.Physics then
			conn:Disconnect()
			return
		end
		if os.clock() - started < Config.Ragdoll.SettleDelay then
			return
		end
		local keep = Config.Ragdoll.SettleDamping ^ (dt * 60)
		local v = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(v.X * keep, v.Y, v.Z * keep)
		root.AssemblyAngularVelocity *= keep
	end)
end)

Remotes.event("Unragdoll").OnClientEvent:Connect(function()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
end)
