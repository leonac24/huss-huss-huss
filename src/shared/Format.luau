--!strict
-- Big number formatting: 999, 1.2K, 3.4M, 5.6B, ...

local Format = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

function Format.number(n: number): string
	local sign = if n < 0 then "-" else ""
	n = math.abs(n)
	if n < 1000 then
		return sign .. tostring(math.floor(n))
	end
	local tier = math.min(math.floor(math.log10(n) / 3), #SUFFIXES - 1)
	local scaled = n / 10 ^ (tier * 3)
	-- Truncate (not round) so 999.99K never shows as "1000K".
	local text = if scaled >= 100
		then tostring(math.floor(scaled))
		else string.format("%.1f", math.floor(scaled * 10) / 10)
	text = text:gsub("%.0$", "")
	return sign .. text .. SUFFIXES[tier + 1]
end

return Format
