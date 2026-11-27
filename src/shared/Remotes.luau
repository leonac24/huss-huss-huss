--!strict
-- RemoteEvent definitions. The server creates them; clients wait for them.
-- Clients never send "give me Huss": client -> server remotes are requests the
-- server validates (spend Wins, rebirth, teleport to an unlocked world).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local EVENT_NAMES = {
	-- server -> client
	"HussGained", -- (amount, total)
	"Notify", -- (text, kind?)
	"Caught", -- (lostHuss, reviveWindowSeconds)
	"Ragdoll", -- (flingVelocity: Vector3)
	"LockedWorld", -- (worldIndex, needHuss)
	"ProfileSync", -- (snapshot table)
	"WorldChanged", -- (worldIndex)
	"Unragdoll", -- ()
	"ObstacleEvent", -- (kind, a?, b?) trip/clear/coin/launch/boost/reset
	-- client -> server
	"BuyUpgrade", -- (upgradeId)
	"BuyTrail", -- (trailId)
	"EquipTrail", -- (trailId)
	"Rebirth", -- ()
	"TeleportWorld", -- (worldIndex)
	"RequestSync", -- ()
	"StudioFakePurchase", -- (kind: "Pass"|"Product", name) -- Studio only
}

local FOLDER_NAME = "Remotes"

local folder: Folder
if RunService:IsServer() then
	local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if existing then
		folder = existing :: Folder
	else
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end
	for _, name in EVENT_NAMES do
		if not folder:FindFirstChild(name) then
			local ev = Instance.new("RemoteEvent")
			ev.Name = name
			ev.Parent = folder
		end
	end
else
	folder = ReplicatedStorage:WaitForChild(FOLDER_NAME) :: Folder
end

local Remotes = {}

function Remotes.event(name: string): RemoteEvent
	assert(table.find(EVENT_NAMES, name), "Unknown remote: " .. name)
	if RunService:IsServer() then
		return folder:FindFirstChild(name) :: RemoteEvent
	end
	return folder:WaitForChild(name) :: RemoteEvent
end

return Remotes
