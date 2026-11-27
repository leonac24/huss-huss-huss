--!strict
-- Server-authoritative +1 Huss on movement, and Huss -> WalkSpeed.
--
-- Each tick, for every loaded player:
--   1. Humanoid must be alive, not ragdolled, and MoveDirection.Magnitude > 0.
--   2. Root part must have actually moved horizontally (and not teleported).
--   3. Distance moved accumulates into "steps" (Config.Huss.StepDistance studs each).
--   4. Steps are rate limited by a per-player token bucket.
--   5. Huss += steps * GainPerStep * multiplier.
-- Auto Huss pass: standing still still earns AutoHussStepsPerSecond.
-- WalkSpeed is driven from the profile's Huss, so anything that changes Huss
-- (saves, purchases, getting caught, rebirth) updates speed automatically.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))

local HussGained = Remotes.event("HussGained")
local HC = Config.Huss

type State = {
	lastPos: Vector3?,
	distance: number, -- unspent studs toward the next step
	tokens: number, -- rate-limit bucket
}

local states: { [Player]: State } = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local OC = Config.Obstacles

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
		state.distance = 0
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
	states[player] = { lastPos = nil, distance = 0, tokens = 0 }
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

local function grant(player: Player, steps: number)
	local gain = steps * HC.GainPerStep * PlayerData.multiplier(player)
	local added = PlayerData.addHuss(player, gain)
	if added > 0 then
		local p = PlayerData.get(player)
		HussGained:FireClient(player, added, if p then p.Huss else 0)
	end
end

local function tickPlayer(player: Player, state: State, dt: number)
	local maxSteps = PlayerData.maxStepsPerSecond(player)
	-- Refill rate-limit bucket (max one second of burst).
	state.tokens = math.min(state.tokens + maxSteps * dt, maxSteps)

	local run = PlayerData.run(player)
	if run and run.boostUntil > 0 and os.clock() >= run.boostUntil then
		run.boostUntil = 0
		applySpeed(player)
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not (run and humanoid and root) or humanoid.Health <= 0 or run.caught or run.tripped then
		state.lastPos = nil
		return
	end

	local pos = flat(root.Position)
	local lastPos = state.lastPos
	state.lastPos = pos
	if not lastPos then
		return
	end

	local moving = humanoid.MoveDirection.Magnitude > 0
	if not moving then
		if PlayerData.hasPass(player, "AutoHuss") then
			state.distance += Config.PassEffects.AutoHussStepsPerSecond * HC.StepDistance * dt
		else
			return
		end
	else
		local moved = (pos - lastPos).Magnitude
		local maxPlausible = humanoid.WalkSpeed * dt * HC.TeleportSlack + HC.TeleportGrace
		if moved <= 0.05 or moved > maxPlausible then
			return
		end
		state.distance += moved
	end

	local steps = math.min(math.floor(state.distance / HC.StepDistance), math.floor(state.tokens))
	if steps <= 0 then
		return
	end
	state.tokens -= steps
	state.distance -= steps * HC.StepDistance
	-- Movement beyond the rate limit is discarded, not banked.
	state.distance = math.min(state.distance, HC.StepDistance)
	grant(player, steps)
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
