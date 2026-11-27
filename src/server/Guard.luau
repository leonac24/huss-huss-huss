--!strict
-- Per-player cooldowns for client -> server remotes.

local Players = game:GetService("Players")

local Guard = {}

local last: { [Player]: { [string]: number } } = {}

function Guard.allow(player: Player, key: string, cooldown: number): boolean
	local t = last[player]
	if not t then
		t = {}
		last[player] = t
	end
	local now = os.clock()
	local prev = t[key]
	if prev and now - prev < cooldown then
		return false
	end
	t[key] = now
	return true
end

Players.PlayerRemoving:Connect(function(player)
	last[player] = nil
end)

return Guard
