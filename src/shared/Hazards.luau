--!strict
-- Time-based hazard formulas shared by server (hit checks) and client (animation),
-- so what you see is what the server checks. `t` is workspace:GetServerTimeNow().

local Hazards = {}

local TAU = math.pi * 2

-- Side-to-side offset (movers, wrecking balls, sliding wall gaps).
function Hazards.slide(amp: number, period: number, phase: number, t: number): number
	return amp * math.sin(TAU * t / period + phase)
end

-- Velocity of slide/bob motion, so moving platforms carry you (d/dt of the above).
function Hazards.slideVelocity(amp: number, period: number, phase: number, t: number): number
	return amp * (TAU / period) * math.cos(TAU * t / period + phase)
end

-- Height of a wrecking ball hanging `length` below `pivotY`, swung `x` sideways.
-- It rises toward the ends of the swing, so you can sneak under it there.
function Hazards.pendulumY(x: number, pivotY: number, length: number): number
	return pivotY - math.sqrt(math.max(length * length - x * x, 0))
end

-- Spinner arm angle (radians). Arm direction in the XZ plane is (cos a, sin a).
function Hazards.spin(period: number, phase: number, t: number): number
	return TAU * t / period + phase
end

-- Vertical offset of the limbo bar from its middle height.
function Hazards.bob(amp: number, period: number, phase: number, t: number): number
	return amp * math.sin(TAU * t / period + phase)
end

-- Where a laser is in its cycle, 0..1. On for the first `duty` of the cycle.
function Hazards.laserCycle(period: number, phase: number, t: number): number
	return ((t / period) + phase) % 1
end

function Hazards.laserOn(period: number, phase: number, duty: number, t: number): boolean
	return Hazards.laserCycle(period, phase, t) < duty
end

-- True during the last `warn` seconds before the laser turns on (client flicker).
function Hazards.laserWarning(period: number, phase: number, warn: number, t: number): boolean
	return Hazards.laserCycle(period, phase, t) > 1 - warn / period
end

return Hazards
