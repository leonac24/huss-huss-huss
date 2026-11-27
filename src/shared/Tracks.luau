--!strict
-- Track geometry math shared by server and client.
-- World w's start line sits at origin(w); the track runs toward -Z.
-- "Distance" = studs from the start line along the track.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Tracks = {}

function Tracks.count(): number
	return #Config.Worlds
end

function Tracks.origin(world: number): Vector3
	return Vector3.new((world - 1) * Config.Track.WorldSpacing, 0, 0)
end

function Tracks.distanceAlong(world: number, pos: Vector3): number
	return Tracks.origin(world).Z - pos.Z
end

-- Which world's track a position is on (nil if off every track).
function Tracks.worldAt(pos: Vector3): number?
	local spacing = Config.Track.WorldSpacing
	local index = math.floor(pos.X / spacing + 0.5) + 1
	if index < 1 or index > #Config.Worlds then
		return nil
	end
	local dx = math.abs(pos.X - Tracks.origin(index).X)
	if dx > Config.Track.GroundWidth / 2 + 20 then
		return nil
	end
	return index
end

-- Standing position at a distance along the track, facing forward (-Z).
function Tracks.cframeAt(world: number, distance: number, xOffset: number?): CFrame
	local o = Tracks.origin(world)
	return CFrame.new(o.X + (xOffset or 0), 4, o.Z - distance)
end

function Tracks.startCFrame(world: number): CFrame
	return Tracks.cframeAt(world, -20)
end

-- Section index = the gate you're running toward (clamped to the last gate).
function Tracks.sectionAt(world: number, distance: number): number
	local gates = Config.Worlds[world].Gates
	for i, gate in gates do
		if distance < gate.Distance then
			return i
		end
	end
	return #gates
end

function Tracks.sectionStartDistance(world: number, section: number): number
	if section <= 1 then
		return 0
	end
	return Config.Worlds[world].Gates[section - 1].Distance
end

return Tracks
