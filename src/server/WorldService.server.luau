--!strict
-- Builds the worlds, then handles: spawning on the track, Win gates (once per lap),
-- lap completion, world unlocks, world teleports, and rebirth.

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
local WorldBuilder = require(script.Parent:WaitForChild("WorldBuilder"))
local Guard = require(script.Parent:WaitForChild("Guard"))

local LockedWorld = Remotes.event("LockedWorld")
local TeleportWorld = Remotes.event("TeleportWorld")
local RebirthRemote = Remotes.event("Rebirth")

WorldBuilder.buildAll()

--------------------------------------------------------------------------------
-- Spawning
--------------------------------------------------------------------------------
local function placeCharacter(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not root then
		return
	end
	if not character:IsDescendantOf(workspace) then
		character.AncestryChanged:Wait()
	end
	task.wait()
	local run = PlayerData.run(player)
	if run and player.Character == character then
		run.caught = false
		run.tripped = false
		World.pivot(player, World.respawnCFrame(player))
	end
end

PlayerData.onLoaded(function(player: Player)
	player.CharacterAdded:Connect(function(character)
		placeCharacter(player, character)
	end)
	if player.Character then
		task.spawn(placeCharacter, player, player.Character)
	end
end)

--------------------------------------------------------------------------------
-- World unlocks
--------------------------------------------------------------------------------
local function checkUnlocks(player: Player)
	local p = PlayerData.get(player)
	if not p then
		return
	end
	local nextWorld = p.BestWorld + 1
	while Config.Worlds[nextWorld] and p.Huss >= Config.Worlds[nextWorld].UnlockHuss do
		PlayerData.set(player, "BestWorld", nextWorld)
		World.notify(player, "🌍 UNLOCKED " .. string.upper(Config.Worlds[nextWorld].Name) .. "! Finish this lap to go.", "unlock")
		nextWorld += 1
	end
end

PlayerData.Changed:Connect(function(player: Player, key: string)
	if key == "Huss" then
		checkUnlocks(player)
	end
end)
PlayerData.onLoaded(checkUnlocks)

--------------------------------------------------------------------------------
-- Gates + laps
--------------------------------------------------------------------------------
local function lapComplete(player: Player)
	local p = PlayerData.get(player)
	local run = PlayerData.run(player)
	if not (p and run) then
		return
	end
	local w = run.world
	run.claimed = {}
	run.respawn = nil
	task.delay(0.35, function()
		if not player.Parent then
			return
		end
		if Config.Worlds[w + 1] and p.BestWorld >= w + 1 then
			World.teleportTo(player, w + 1)
		else
			World.teleportTo(player, w)
			if Config.Worlds[w + 1] then
				LockedWorld:FireClient(player, w + 1, Config.Worlds[w + 1].UnlockHuss)
			else
				World.notify(player, "You beat every world! Rebirth to go even faster.", "unlock")
			end
		end
	end)
end

local function claimGate(player: Player, world: number, index: number)
	local run = PlayerData.run(player)
	if not run then
		return
	end
	run.claimed[index] = true
	local gate = Config.Worlds[world].Gates[index]
	local OC = Config.Obstacles
	local comboBonus = 1 + math.min(run.combo, OC.ComboMax) * OC.ComboWinsBonus
	local wins = math.max(1, math.floor(gate.Wins * PlayerData.winsMultiplier(player) * comboBonus))
	PlayerData.addWins(player, wins)
	local suffix = if run.combo > 0 then string.format("  (combo x%.2g)", comboBonus) else ""
	World.notify(player, "+" .. Format.number(wins) .. " WINS" .. suffix, "wins")
	-- Falling / getting caught now respawns you here.
	run.respawn = Tracks.cframeAt(world, gate.Distance + 5)
	run.checkpoint = math.max(run.checkpoint, gate.Distance)
	if index == #Config.Worlds[world].Gates then
		lapComplete(player)
	end
end

local lastTick: { [Player]: number } = {}
local ObstacleEvent = Remotes.event("ObstacleEvent")
-- os.clock() of the last fall / out-of-bounds rescue, so one fall isn't counted
-- again while the teleport replicates.
local lastRescue: { [Player]: number } = {}

-- Fell into the pit: small Huss loss, combo gone, back to the last checkpoint.
local function fell(player: Player, run: PlayerData.Run)
	run.lastDistance = nil
	run.combo = 0
	local p = PlayerData.get(player)
	local loss = 0
	if p and not run.tripped then
		loss = math.floor(p.Huss * Config.Obby.FallHussLoss)
		if loss > 0 then
			PlayerData.setHuss(player, p.Huss - loss)
			-- The Revive product gives this back.
			run.lastLoss = loss
			run.lastLossTime = os.clock()
		end
	end
	if not run.tripped then
		ObstacleEvent:FireClient(player, "fell", loss)
	end
	task.spawn(World.pivot, player, World.respawnCFrame(player))
end

RunService.Heartbeat:Connect(function()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local run = PlayerData.run(player)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (run and root and humanoid) or run.caught then
			continue
		end
		local dt = now - (lastTick[player] or now)
		lastTick[player] = now

		local pos = root.Position
		if now - (lastRescue[player] or 0) < 0.6 then
			continue
		end
		if pos.Y < Config.Obby.FallY then
			lastRescue[player] = now
			fell(player, run)
			continue
		end
		if Tracks.worldAt(pos) ~= run.world then
			run.lastDistance = nil
			continue
		end
		-- Somehow got onto the grass beside the course: straight back to the checkpoint.
		if math.abs(pos.X - Tracks.origin(run.world).X) > Config.Track.PlayWidth / 2 + Config.Obby.OutOfBoundsSlack then
			lastRescue[player] = now
			run.lastDistance = nil
			World.notify(player, "Stay on the course!", "error")
			task.spawn(World.pivot, player, World.respawnCFrame(player))
			continue
		end

		local d = Tracks.distanceAlong(run.world, pos)
		local lastD = run.lastDistance
		run.lastDistance = d
		player:SetAttribute("Distance", math.floor(d))
		if not lastD or d <= lastD then
			continue
		end
		-- Ignore impossible jumps (teleports), so gates can't be skipped through.
		local maxStep = humanoid.WalkSpeed * math.max(dt, 1 / 60) * 1.6 + 12
		if d - lastD > maxStep then
			continue
		end
		for i, gate in Config.Worlds[run.world].Gates do
			if not run.claimed[i] and lastD < gate.Distance and d >= gate.Distance then
				claimGate(player, run.world, i)
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	lastTick[player] = nil
	lastRescue[player] = nil
end)

--------------------------------------------------------------------------------
-- Remotes
--------------------------------------------------------------------------------
TeleportWorld.OnServerEvent:Connect(function(player: Player, world: any)
	if typeof(world) ~= "number" or world ~= math.floor(world) then
		return
	end
	if not Guard.allow(player, "TeleportWorld", 1) then
		return
	end
	local p = PlayerData.get(player)
	local run = PlayerData.run(player)
	if not (p and run) or run.caught then
		return
	end
	if world < 1 or world > p.BestWorld or not Config.Worlds[world] then
		World.notify(player, "That world is still locked!", "error")
		return
	end
	World.teleportTo(player, world)
end)

RebirthRemote.OnServerEvent:Connect(function(player: Player)
	if not Guard.allow(player, "Rebirth", 2) then
		return
	end
	local p = PlayerData.get(player)
	local run = PlayerData.run(player)
	if not (p and run) or run.caught then
		return
	end
	local cost = Config.rebirthCost(p.Rebirths)
	if p.Huss < cost then
		World.notify(player, "Need " .. Format.number(cost) .. " Huss to rebirth", "error")
		return
	end
	run.hussRemainder = 0
	PlayerData.set(player, "Rebirths", p.Rebirths + 1)
	PlayerData.set(player, "BestWorld", 1)
	PlayerData.setHuss(player, 0)
	World.teleportTo(player, 1)
	World.notify(
		player,
		string.format("♻️ REBIRTH %d! Huss x%.2g forever", p.Rebirths, PlayerData.multiplier(player)),
		"rebirth"
	)
	task.spawn(PlayerData.saveNow, player)
end)
