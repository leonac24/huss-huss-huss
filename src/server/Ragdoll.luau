--!strict
-- Server-side ragdoll: swaps Motor6Ds for ball sockets, and back again.
-- The client owns its character's physics, so the Ragdoll/Unragdoll remotes
-- tell it to flip the humanoid state (see WorldFX.client.luau).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local RagdollRemote = Remotes.event("Ragdoll")
local UnragdollRemote = Remotes.event("Unragdoll")

local Ragdoll = {}

function Ragdoll.enable(player: Player, fling: Vector3)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (character and humanoid) then
		return
	end
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.AutoRotate = false
	for _, m in character:GetDescendants() do
		if m:IsA("Motor6D") and m.Enabled and m.Part0 and m.Part1 and m.Name ~= "RootJoint" and m.Name ~= "Root" then
			local a0 = Instance.new("Attachment")
			a0.Name = "RagdollA0"
			a0.CFrame = m.C0
			a0.Parent = m.Part0
			local a1 = Instance.new("Attachment")
			a1.Name = "RagdollA1"
			a1.CFrame = m.C1
			a1.Parent = m.Part1
			local socket = Instance.new("BallSocketConstraint")
			socket.Name = "RagdollSocket"
			socket.Attachment0 = a0
			socket.Attachment1 = a1
			socket.LimitsEnabled = true
			socket.TwistLimitsEnabled = true
			socket.UpperAngle = 70
			socket.TwistLowerAngle = -45
			socket.TwistUpperAngle = 45
			socket.Parent = m.Part0
			m.Enabled = false
			local limb = m.Part1 :: BasePart
			if limb.Name ~= "HumanoidRootPart" and limb:GetAttribute("RagdollCollide") == nil then
				limb:SetAttribute("RagdollCollide", limb.CanCollide)
				limb.CanCollide = true
			end
		end
	end
	RagdollRemote:FireClient(player, fling)
end

function Ragdoll.disable(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (character and humanoid) then
		return
	end
	for _, d in character:GetDescendants() do
		if d:IsA("BallSocketConstraint") and d.Name == "RagdollSocket" then
			d:Destroy()
		elseif d:IsA("Attachment") and (d.Name == "RagdollA0" or d.Name == "RagdollA1") then
			d:Destroy()
		elseif d:IsA("Motor6D") then
			d.Enabled = true
		elseif d:IsA("BasePart") then
			local was = d:GetAttribute("RagdollCollide")
			if typeof(was) == "boolean" then
				d.CanCollide = was
				d:SetAttribute("RagdollCollide", nil)
			end
		end
	end
	humanoid.AutoRotate = true
	UnragdollRemote:FireClient(player)
end

return Ragdoll
