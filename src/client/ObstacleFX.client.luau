--!strict
-- Client side of obstacles: animates moving hazards (same formulas the server
-- checks, from Shared/Hazards), spins coins and pops them when collected,
-- jump-pad launches, and trip/combo/boost feedback.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Format"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Hazards = require(Shared:WaitForChild("Hazards"))

local player = Players.LocalPlayer

local function currentWorld(): number
	local w = player:GetAttribute("World")
	return if typeof(w) == "number" then w else 1
end

local function num(inst: Instance, name: string, default: number): number
	local v = inst:GetAttribute(name)
	return if typeof(v) == "number" then v else default
end

--------------------------------------------------------------------------------
-- Moving hazards
--------------------------------------------------------------------------------
type Hazard = {
	part: BasePart,
	anim: string,
	world: number,
	base: CFrame, -- built position (slide/bob offset 0, spin angle 0)
	localCF: CFrame, -- spin: offset from the pivot at angle 0
	pivot: Vector3,
	amp: number,
	period: number,
	phase: number,
	-- slide walls
	centerX: number,
	half: number,
	gapHalf: number,
	-- wrecking balls
	pivotY: number,
	length: number,
	-- lasers
	duty: number,
	warn: number,
	carry: boolean, -- moving platform: set velocity so you ride along
}
local hazards: { [BasePart]: Hazard } = {}

local function addHazard(inst: Instance)
	if not inst:IsA("BasePart") then
		return
	end
	local anim = inst:GetAttribute("Anim")
	if typeof(anim) ~= "string" then
		return
	end
	if anim == "Conveyor" then
		-- Static belt: its velocity shoves whoever stands on it.
		inst.AssemblyLinearVelocity = Vector3.new(num(inst, "VelX", 0), 0, 0)
		return
	end
	local base = inst.CFrame
	local pivot = Vector3.new(num(inst, "PivotX", base.X), base.Y, num(inst, "PivotZ", base.Z))
	local period = num(inst, "Period", 3)
	if math.abs(period) < 0.1 then
		period = 3
	end
	hazards[inst] = {
		part = inst,
		anim = anim,
		world = num(inst, "World", 1),
		base = base,
		localCF = CFrame.new(pivot):Inverse() * base,
		pivot = pivot,
		amp = num(inst, "Amp", 0),
		period = period,
		phase = num(inst, "Phase", 0),
		centerX = num(inst, "CenterX", base.X),
		half = num(inst, "Half", 30),
		gapHalf = num(inst, "GapHalf", 6),
		pivotY = num(inst, "PivotY", base.Y),
		length = num(inst, "Length", 1),
		duty = num(inst, "Duty", 0.5),
		warn = num(inst, "Warn", 0.3),
		carry = inst:GetAttribute("Carry") == true,
	}
end
for _, inst in CollectionService:GetTagged("Hazard") do
	addHazard(inst)
end
CollectionService:GetInstanceAddedSignal("Hazard"):Connect(addHazard)
CollectionService:GetInstanceRemovedSignal("Hazard"):Connect(function(inst)
	hazards[inst :: BasePart] = nil
end)

local LASER_ON = Color3.fromRGB(255, 30, 30)
local LASER_WARN = Color3.fromRGB(255, 170, 40)

local function updateHazard(h: Hazard, t: number)
	local p = h.part
	local anim = h.anim
	if anim == "Slide" or anim == "Log" then
		local x = Hazards.slide(h.amp, h.period, h.phase, t)
		local cf = h.base + Vector3.new(x, 0, 0)
		if anim == "Log" then
			cf *= CFrame.Angles(t * 6, 0, 0)
		end
		p.CFrame = cf
		if h.carry then
			p.AssemblyLinearVelocity = Vector3.new(Hazards.slideVelocity(h.amp, h.period, h.phase, t), 0, 0)
		end
	elseif anim == "SlideWallL" or anim == "SlideWallR" then
		-- Each half stretches from the lane edge to the moving gap.
		local g = Hazards.slide(h.amp, h.period, h.phase, t)
		local from, to
		if anim == "SlideWallL" then
			from, to = -h.half, g - h.gapHalf
		else
			from, to = g + h.gapHalf, h.half
		end
		local w = math.max(to - from, 0.05)
		p.Transparency = if to - from < 0.1 then 1 else 0
		p.Size = Vector3.new(w, p.Size.Y, p.Size.Z)
		p.CFrame = CFrame.new(h.centerX + (from + to) / 2, h.base.Y, h.base.Z)
	elseif anim == "Spin" then
		local a = Hazards.spin(h.period, h.phase, t)
		-- Arm direction (cos a, sin a) in XZ == rotating -a about Y.
		p.CFrame = CFrame.new(h.pivot) * CFrame.Angles(0, -a, 0) * h.localCF
	elseif anim == "Bob" then
		p.CFrame = h.base + Vector3.new(0, Hazards.bob(h.amp, h.period, h.phase, t), 0)
		if h.carry then
			p.AssemblyLinearVelocity = Vector3.new(0, Hazards.slideVelocity(h.amp, h.period, h.phase, t), 0)
		end
	elseif anim == "WreckingBall" or anim == "Rope" then
		local x = Hazards.slide(h.amp, h.period, h.phase, t)
		local ballPos = Vector3.new(h.centerX + x, Hazards.pendulumY(x, h.pivotY, h.length), h.base.Z)
		if anim == "WreckingBall" then
			p.CFrame = CFrame.new(ballPos) * CFrame.Angles(0, t * 1.5, 0)
		else
			local top = Vector3.new(h.centerX, h.pivotY, h.base.Z)
			p.CFrame = CFrame.lookAt((top + ballPos) / 2, ballPos)
		end
	elseif anim == "Laser" then
		if Hazards.laserOn(h.period, h.phase, h.duty, t) then
			p.Transparency = 0.05
			p.Color = LASER_ON
		elseif Hazards.laserWarning(h.period, h.phase, h.warn, t) then
			-- Flicker so you know it's about to fire.
			p.Transparency = if math.floor(t * 16) % 2 == 0 then 0.3 else 0.85
			p.Color = LASER_WARN
		else
			p.Transparency = 0.9
			p.Color = LASER_ON
		end
	end
end

--------------------------------------------------------------------------------
-- Falling tiles: drop shortly after you step on them, come back later.
-- Only on this client, so everyone gets their own fresh tiles.
--------------------------------------------------------------------------------
local fallingBusy: { [BasePart]: boolean } = {}

local function addFallingTile(inst: Instance)
	if not inst:IsA("BasePart") then
		return
	end
	local tile = inst
	local baseColor = tile.Color
	local baseTransparency = tile.Transparency
	tile.Touched:Connect(function(hit)
		local character = player.Character
		if fallingBusy[tile] or not character or not hit:IsDescendantOf(character) then
			return
		end
		fallingBusy[tile] = true
		tile.Color = Color3.fromRGB(255, 80, 80)
		task.wait(num(tile, "Delay", 0.35))
		tile.CanCollide = false
		tile.Transparency = 0.85
		task.wait(num(tile, "Respawn", 2.5))
		tile.CanCollide = true
		tile.Transparency = baseTransparency
		tile.Color = baseColor
		fallingBusy[tile] = nil
	end)
end
for _, inst in CollectionService:GetTagged("FallingTile") do
	addFallingTile(inst)
end
CollectionService:GetInstanceAddedSignal("FallingTile"):Connect(addFallingTile)

--------------------------------------------------------------------------------
-- Coins
--------------------------------------------------------------------------------
type Coin = {
	rim: BasePart,
	face: BasePart?,
	world: number,
	pos: Vector3,
	seed: number,
	collectedAt: number?, -- os.clock() when popped
	hidden: boolean,
}
local coins: { [number]: Coin } = {}

local COIN_UPRIGHT = CFrame.Angles(0, math.pi / 2, 0)
local POP_TIME = 0.35

local function setCoinTransparency(c: Coin, v: number)
	c.rim.Transparency = v
	if c.face then
		c.face.Transparency = v
	end
	local sparkles = c.rim:FindFirstChildOfClass("Sparkles")
	if sparkles then
		sparkles.Enabled = v < 1
	end
end

local function addCoin(inst: Instance)
	local id = inst:GetAttribute("CoinId")
	if not (inst:IsA("BasePart") and typeof(id) == "number") then
		return
	end
	local face = inst:FindFirstChild("Face")
	coins[id] = {
		rim = inst,
		face = if face and face:IsA("BasePart") then face else nil,
		world = num(inst, "World", 1),
		pos = inst.Position,
		seed = id * 0.37,
		collectedAt = nil,
		hidden = false,
	}
end
for _, inst in CollectionService:GetTagged("HussCoin") do
	addCoin(inst)
end
CollectionService:GetInstanceAddedSignal("HussCoin"):Connect(addCoin)

local coinParts: { BasePart } = {}
local coinCFrames: { CFrame } = {}
local COIN_DRAW_RANGE = 450

local function updateCoins(t: number, w: number, camPos: Vector3)
	table.clear(coinParts)
	table.clear(coinCFrames)
	local now = os.clock()
	for _, c in coins do
		if c.world ~= w or c.hidden or math.abs(c.pos.Z - camPos.Z) > COIN_DRAW_RANGE then
			continue
		end
		local spin = t * 3 + c.seed
		local pos = c.pos + Vector3.new(0, math.sin(t * 2.5 + c.seed) * 0.35, 0)
		if c.collectedAt then
			-- Pop: shoot up, spin fast, fade out.
			local k = math.clamp((now - c.collectedAt) / POP_TIME, 0, 1)
			pos += Vector3.new(0, 6 * k, 0)
			spin += k * 20
			setCoinTransparency(c, k)
			if k >= 1 then
				c.hidden = true
				continue
			end
		end
		local cf = CFrame.new(pos) * CFrame.Angles(0, spin, 0) * COIN_UPRIGHT
		table.insert(coinParts, c.rim)
		table.insert(coinCFrames, cf)
		if c.face then
			table.insert(coinParts, c.face)
			table.insert(coinCFrames, cf)
		end
	end
	if #coinParts > 0 then
		workspace:BulkMoveTo(coinParts, coinCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function resetCoins()
	for _, c in coins do
		c.collectedAt = nil
		c.hidden = false
		setCoinTransparency(c, 0)
	end
end

local hussSound = Instance.new("Sound")
hussSound.Name = "CoinHuss"
hussSound.SoundId = Config.Sound.HussId
hussSound.Volume = 0.6
hussSound.Parent = SoundService

local chingSound = Instance.new("Sound")
chingSound.Name = "CoinChing"
chingSound.SoundId = Config.Sound.CoinId
chingSound.Volume = 0.45
chingSound.Parent = SoundService

local coinStreak = 0
local lastCoinTime = 0

--------------------------------------------------------------------------------
-- Per-frame
--------------------------------------------------------------------------------
RunService.RenderStepped:Connect(function()
	local t = workspace:GetServerTimeNow()
	local w = currentWorld()
	for _, h in hazards do
		if h.world == w then
			updateHazard(h, t)
		end
	end
	updateCoins(t, w, workspace.CurrentCamera.CFrame.Position)
end)

--------------------------------------------------------------------------------
-- Feedback UI
--------------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "ObstacleFX"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local flash = Instance.new("Frame")
flash.Size = UDim2.fromScale(1, 1)
flash.BackgroundColor3 = Color3.fromRGB(255, 40, 40)
flash.BackgroundTransparency = 1
flash.BorderSizePixel = 0
flash.ZIndex = 1
flash.Parent = gui

local function bigText(position: UDim2, size: UDim2, color: Color3): (TextLabel, UIScale)
	local t = Instance.new("TextLabel")
	t.AnchorPoint = Vector2.new(0.5, 0.5)
	t.Position = position
	t.Size = size
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = color
	t.TextStrokeTransparency = 0
	t.Visible = false
	t.ZIndex = 5
	t.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = t
	return t, scale
end

local shout, shoutScale = bigText(UDim2.fromScale(0.5, 0.42), UDim2.fromOffset(520, 100), Color3.fromRGB(255, 80, 80))
local stageLabel, stageScale = bigText(UDim2.new(0.5, 0, 0, 128), UDim2.fromOffset(260, 40), Color3.fromRGB(120, 255, 140))
local comboLabel, comboScale = bigText(UDim2.new(0.5, 0, 1, -150), UDim2.fromOffset(300, 46), Color3.fromRGB(120, 255, 140))

local shoutToken = 0
local function showShout(text: string, color: Color3, seconds: number)
	shoutToken += 1
	local token = shoutToken
	shout.Text = text
	shout.TextColor3 = color
	shout.Rotation = math.random(-8, 8)
	shout.Visible = true
	shoutScale.Scale = 0.3
	TweenService:Create(shoutScale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(seconds, function()
		if shoutToken == token then
			shout.Visible = false
		end
	end)
end

local function setCombo(n: number)
	if n <= 1 then
		comboLabel.Visible = false
		return
	end
	comboLabel.Visible = true
	comboLabel.Text = "CLEAN x" .. n .. "  🔥"
	comboLabel.TextColor3 = if n >= 10 then Color3.fromRGB(255, 200, 40) else Color3.fromRGB(120, 255, 140)
	comboScale.Scale = 1.35
	TweenService:Create(comboScale, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1 }):Play()
end

local function collectCoin(id: number, mega: boolean)
	local c = coins[id]
	if c and not c.collectedAt then
		c.collectedAt = os.clock()
	end
	local now = os.clock()
	coinStreak = if now - lastCoinTime < 0.8 then coinStreak + 1 else 0
	lastCoinTime = now
	-- Each coin in a row husses (and chings) a little higher.
	local rise = math.min(coinStreak, 12) * 0.08
	hussSound.PlaybackSpeed = 1.1 + rise
	hussSound.TimePosition = 0
	hussSound:Play()
	chingSound.PlaybackSpeed = (if mega then 0.8 else 1.4) + rise
	chingSound.TimePosition = 0
	chingSound:Play()
end

local TRIP_TEXT: { [string]: { string } } = {
	Hurdle = { "FACEPLANT", "TRIPPED!", "OOF", "SKILL ISSUE" },
	Wall = { "SMACK!", "BONK", "THAT'S A WALL", "SPLAT" },
	SlideWall = { "IT MOVED", "BONK", "WALL WON", "SQUISHED" },
	Mover = { "STEAMROLLED", "YOINKED", "GET OUT THE WAY", "BODIED" },
	Wrecking = { "WRECKED", "BALL'D", "HOME RUN", "YEETED" },
	Spinner = { "SPUN", "SWEPT", "WHEEEE", "CLOTHESLINED" },
	Laser = { "ZAPPED", "CRISPY", "BZZZT", "SHOULD'VE WAITED" },
	Limbo = { "HOW LOW?", "NOT LOW ENOUGH", "LIMBO'D", "FOREHEAD" },
	Peel = { "BANANA'D", "SLIPPED!", "WHOOPS", "CLASSIC" },
	KillRow = { "RED MEANS NO", "ZAPPED", "THAT WAS RED", "COLORBLIND?" },
}

local FALL_TEXT: { [string]: { string } } = {
	Valley = { "TOO HOT", "LAVA'D", "SIZZLE", "FLOOR IS LAVA" },
	Party = { "SPLASH!", "IN THE PUNCH", "PARTY FOUL", "SPLOOSH" },
	Moon = { "LOST IN SPACE", "BYE BYE", "INTO THE VOID", "HOUSTON..." },
}

local function setStage(n: number)
	stageLabel.Visible = n > 0
	stageLabel.Text = "STAGE " .. n
	stageScale.Scale = 1.5
	TweenService:Create(stageScale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
end

--------------------------------------------------------------------------------
-- Server events
--------------------------------------------------------------------------------
Remotes.event("ObstacleEvent").OnClientEvent:Connect(function(kind: any, a: any, b: any, c: any)
	if kind == "coin" and typeof(a) == "number" then
		local mega = c == true
		collectCoin(a, mega)
		if mega and typeof(b) == "number" then
			showShout("MEGA COIN!\n+" .. Format.number(b) .. " huss", Color3.fromRGB(255, 210, 40), 1.1)
		end
	elseif kind == "reset" then
		resetCoins()
		setCombo(0)
		setStage(0)
	elseif kind == "checkpoint" and typeof(a) == "number" then
		setStage(a)
	elseif kind == "fell" then
		setCombo(0)
		local def = Config.Worlds[currentWorld()]
		local options = FALL_TEXT[if def then def.Theme else "Valley"] or FALL_TEXT.Valley
		local msg = options[math.random(1, #options)]
		if typeof(a) == "number" and a > 0 then
			msg ..= "\n-" .. Format.number(a) .. " huss"
		end
		showShout(msg, Color3.fromRGB(255, 140, 40), 1.2)
	elseif kind == "clear" and typeof(a) == "number" then
		setCombo(a)
	elseif kind == "trip" then
		setCombo(0)
		local options = TRIP_TEXT[if typeof(a) == "string" then a else "Hurdle"] or TRIP_TEXT.Hurdle
		local msg = options[math.random(1, #options)]
		if typeof(b) == "number" and b > 0 then
			msg ..= "\n-" .. Format.number(b) .. " huss"
		end
		showShout(msg, Color3.fromRGB(255, 80, 80), 1.4)
		flash.BackgroundColor3 = if a == "Laser" then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(255, 40, 40)
		flash.BackgroundTransparency = 0.55
		TweenService:Create(flash, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
	elseif kind == "launch" and typeof(a) == "number" then
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid then
			humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			local v = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(v.X, a, v.Z)
		end
		showShout("YEET", Color3.fromRGB(90, 255, 90), 0.9)
	elseif kind == "boost" then
		showShout("BOOST!!", Color3.fromRGB(60, 220, 255), 0.9)
		local camera = workspace.CurrentCamera
		camera.FieldOfView = math.min(camera.FieldOfView + 15, 120)
	end
end)

Remotes.event("WorldChanged").OnClientEvent:Connect(function()
	resetCoins()
end)
