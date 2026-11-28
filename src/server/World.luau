--!strict
-- World actions shared by WorldService, ObstacleService and PurchaseService.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Tracks = require(Shared:WaitForChild("Tracks"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))

local WorldChanged = Remotes.event("WorldChanged")
local ObstacleEvent = Remotes.event("ObstacleEvent")
local Notify = Remotes.event("Notify")

local World = {}

function World.notify(player: Player, text: string, kind: string?)
	Notify:FireClient(player, text, kind or "info")
end

function World.pivot(player: Player, cf: CFrame)
	local okRead, streaming = pcall(function()
		return workspace.StreamingEnabled
	end)
	if okRead and streaming then
		pcall(function()
			player:RequestStreamAroundAsync(cf.Position, 3)
		end)
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if character and root then
		root.AssemblyLinearVelocity = Vector3.zero
		character:PivotTo(cf)
	end
	local run = PlayerData.run(player)
	if run then
		run.lastDistance = nil
		run.pivots += 1
	end
end

-- Resets the lap and moves the player to the start of a world.
function World.teleportTo(player: Player, world: number)
	local run = PlayerData.run(player)
	if not run then
		return
	end
	world = math.clamp(world, 1, #Config.Worlds)
	local changed = run.world ~= world
	run.claimed = {}
	run.coins = {}
	run.respawn = nil
	run.checkpoint = 0
	run.stage = 0
	player:SetAttribute("Stage", 0)
	ObstacleEvent:FireClient(player, "reset")
	PlayerData.setWorld(player, world)
	World.pivot(player, Tracks.startCFrame(world))
	if changed then
		WorldChanged:FireClient(player, world)
		World.notify(player, "Welcome to " .. Config.Worlds[world].Name .. "!", "world")
	end
end

-- Where the next character should appear.
function World.respawnCFrame(player: Player): CFrame
	local run = PlayerData.run(player)
	if not run then
		return Tracks.startCFrame(1)
	end
	return run.respawn or Tracks.startCFrame(run.world)
end

-- Dev product: unlock + jump to the next world, with enough Huss to keep up.
-- Returns false if there's nowhere further to go.
function World.skipToNext(player: Player): boolean
	local p = PlayerData.get(player)
	local run = PlayerData.run(player)
	if not (p and run) then
		return false
	end
	local nextWorld = math.min(math.max(run.world, p.BestWorld) + 1, #Config.Worlds)
	if nextWorld <= run.world and p.BestWorld >= #Config.Worlds then
		return false
	end
	local need = Config.Worlds[nextWorld].UnlockHuss
	if p.Huss < need then
		PlayerData.setHuss(player, need)
	end
	if p.BestWorld < nextWorld then
		PlayerData.set(player, "BestWorld", nextWorld)
	end
	World.teleportTo(player, nextWorld)
	return true
end

return World
