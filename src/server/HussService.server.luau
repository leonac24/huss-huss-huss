--!strict
-- Huss -> WalkSpeed, plus the Auto Huss pass.
--
-- Huss is earned from coins on the track (ObstacleService checks every pickup).
-- Auto Huss pass: standing still earns AutoHussPerSecond x multiplier.
-- WalkSpeed is driven from the profile's Huss, so anything that changes Huss
-- (coins, saves, purchases, getting caught, rebirth) updates speed automatically.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))

local HussGained = Remotes.event("HussGained")
local HC = Config.Huss
local OC = Config.Obstacles

type State = {
	lastPos: Vector3?,
}

local states: { [Player]: State } = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function targetSpeed(player: Player): number
	local p = PlayerData.get(player)
	local speed = Config.speedForHuss(if p then p.Huss else 0)
	local run = PlayerData.run(player)
	if run and run.boostUntil > os.clock() then
		speed = math.min(speed * OC.BoostMultiplier, math.max(OC.BoostCap, speed))
	end
	return speed
end

local function applySpeed(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = targetSpeed(player)
	end
end

local function onCharacterAdded(player: Player, character: Model)
	local state = states[player]
	if state then
		state.lastPos = nil
	end
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	applySpeed(player)
	-- Anything else resetting WalkSpeed gets corrected.
	humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		local target = targetSpeed(player)
		if humanoid.WalkSpeed ~= target then
			humanoid.WalkSpeed = target
		end
	end)
end

PlayerData.onLoaded(function(player: Player)
	states[player] = { lastPos = nil }
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end)

PlayerData.Changed:Connect(function(player: Player, key: string)
	if key == "Huss" or key == "Boost" then
		applySpeed(player)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	states[player] = nil
end)

local function tickPlayer(player: Player, state: State, dt: number)
	local run = PlayerData.run(player)
	if run and run.boostUntil > 0 and os.clock() >= run.boostUntil then
		run.boostUntil = 0
		applySpeed(player)
	end
	if not PlayerData.hasPass(player, "AutoHuss") then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not (run and humanoid and root) or humanoid.Health <= 0 or run.caught or run.tripped then
		state.lastPos = nil
		return
	end

	-- Standing still = not trying to move and not actually moving.
	local pos = flat(root.Position)
	local lastPos = state.lastPos
	state.lastPos = pos
	if not lastPos or humanoid.MoveDirection.Magnitude > 0 or (pos - lastPos).Magnitude > 0.5 then
		return
	end
	local gain = Config.PassEffects.AutoHussPerSecond * dt * PlayerData.multiplier(player)
	local added = PlayerData.addHuss(player, gain)
	if added > 0 then
		local p = PlayerData.get(player)
		HussGained:FireClient(player, added, if p then p.Huss else 0)
	end
end

local elapsed = 0
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed < HC.TickInterval then
		return
	end
	local tickDt = elapsed
	elapsed = 0
	for player, state in states do
		tickPlayer(player, state, tickDt)
	end
end)
