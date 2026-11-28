--!strict
-- HUD, shop, rebirth, worlds, caught/revive, locked-world skip, toasts, milestones, VIP chat tag.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Format"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Tracks = require(Shared:WaitForChild("Tracks"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local player = Players.LocalPlayer
local leaderstats = player:WaitForChild("leaderstats")
local hussValue = leaderstats:WaitForChild("Huss") :: IntValue
local rebirthsValue = leaderstats:WaitForChild("Rebirths") :: IntValue

--------------------------------------------------------------------------------
-- Tiny UI helpers
--------------------------------------------------------------------------------
local FONT = Enum.Font.FredokaOne
local COLORS = {
	Panel = Color3.fromRGB(28, 24, 44),
	Row = Color3.fromRGB(48, 42, 72),
	Text = Color3.fromRGB(255, 255, 255),
	Muted = Color3.fromRGB(190, 185, 215),
	Yellow = Color3.fromRGB(255, 205, 40),
	Green = Color3.fromRGB(70, 210, 100),
	Red = Color3.fromRGB(240, 70, 80),
	Blue = Color3.fromRGB(70, 160, 255),
	Pink = Color3.fromRGB(255, 90, 190),
	Purple = Color3.fromRGB(150, 90, 255),
	Gray = Color3.fromRGB(110, 105, 130),
}

local function new(className: string, props: { [string]: any }, children: { Instance }?): any
	local inst = Instance.new(className)
	for k, v in props do
		if k ~= "Parent" then
			(inst :: any)[k] = v
		end
	end
	if children then
		for _, c in children do
			c.Parent = inst
		end
	end
	if props.Parent then
		inst.Parent = props.Parent
	end
	return inst
end

local function corner(r: number?): UICorner
	return new("UICorner", { CornerRadius = UDim.new(0, r or 12) })
end

local function stroke(color: Color3?, thickness: number?): UIStroke
	return new("UIStroke", {
		Color = color or Color3.new(0, 0, 0),
		Thickness = thickness or 2,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function text(props: { [string]: any }): TextLabel
	local base = {
		BackgroundTransparency = 1,
		Font = FONT,
		TextColor3 = COLORS.Text,
		TextScaled = true,
		TextStrokeTransparency = 0.4,
	}
	for k, v in props do
		base[k] = v
	end
	return new("TextLabel", base)
end

local function button(props: { [string]: any }, onClick: () -> ()): TextButton
	local base = {
		AutoButtonColor = true,
		Font = FONT,
		TextColor3 = COLORS.Text,
		TextScaled = true,
		TextStrokeTransparency = 0.4,
		BackgroundColor3 = COLORS.Blue,
	}
	for k, v in props do
		base[k] = v
	end
	local b: TextButton = new("TextButton", base, { corner(10), stroke(Color3.new(0, 0, 0), 2), new("UIPadding", {
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 6),
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 4),
	}) })
	b.Activated:Connect(onClick)
	return b
end

local function pop(inst: GuiObject)
	local scale = inst:FindFirstChildOfClass("UIScale") or new("UIScale", { Parent = inst })
	scale.Scale = 1.15
	TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back), { Scale = 1 }):Play()
end

local gui = new("ScreenGui", {
	Name = "HussUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})

--------------------------------------------------------------------------------
-- HUD: Huss + speed + track progress
--------------------------------------------------------------------------------
local hud = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 6),
	Size = UDim2.fromOffset(340, 96),
	BackgroundTransparency = 1,
	Parent = gui,
})
local hussLabel = text({
	Size = UDim2.new(1, 0, 0, 52),
	Text = "HUSS 0",
	TextColor3 = COLORS.Yellow,
	TextStrokeTransparency = 0,
	Parent = hud,
})
local speedLabel = text({
	Position = UDim2.fromOffset(0, 50),
	Size = UDim2.new(1, 0, 0, 22),
	Text = "",
	Parent = hud,
})
local progressBack = new("Frame", {
	Position = UDim2.fromOffset(20, 76),
	Size = UDim2.new(1, -40, 0, 14),
	BackgroundColor3 = Color3.fromRGB(20, 20, 30),
	BackgroundTransparency = 0.3,
	Parent = hud,
}, { corner(7) })
local progressFill = new("Frame", {
	Size = UDim2.fromScale(0, 1),
	BackgroundColor3 = COLORS.Green,
	Parent = progressBack,
}, { corner(7) })
local progressText = text({
	Size = UDim2.fromScale(1, 1),
	Text = "",
	TextStrokeTransparency = 0,
	ZIndex = 2,
	Parent = progressBack,
})

local function refreshHuss()
	hussLabel.Text = "HUSS " .. Format.number(hussValue.Value)
end
refreshHuss()
hussValue.Changed:Connect(refreshHuss)

local function currentWorld(): number
	local w = player:GetAttribute("World")
	return if typeof(w) == "number" and Config.Worlds[w] then w else 1
end

RunService.RenderStepped:Connect(function()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local speed = humanoid and humanoid.WalkSpeed or 0
	speedLabel.Text = string.format("speed %d  ·  x%.3g huss", math.floor(speed), ClientState.data.Multiplier or 1)

	local w = currentWorld()
	local def = Config.Worlds[w]
	local dAttr = player:GetAttribute("Distance")
	local d = if typeof(dAttr) == "number" then math.clamp(dAttr, 0, def.Length) else 0
	progressFill.Size = UDim2.fromScale(d / def.Length, 1)
	local section = Tracks.sectionAt(w, d)
	local gate = def.Gates[section]
	local toGo = math.max(0, gate.Distance - d)
	local gateName = if section == #def.Gates then "FINISH" else "GATE " .. section
	progressText.Text = string.format("%s  ·  %s → %s", def.Name, Format.number(toGo), gateName)
end)

--------------------------------------------------------------------------------
-- Left: stats + main buttons. Right: quick Robux buttons.
--------------------------------------------------------------------------------
local left = new("Frame", {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 10, 0.5, 0),
	Size = UDim2.fromOffset(150, 300),
	BackgroundTransparency = 1,
	Parent = gui,
}, {
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
})

local function statBox(order: number, color: Color3): TextLabel
	local box = new("Frame", {
		LayoutOrder = order,
		Size = UDim2.fromOffset(150, 40),
		BackgroundColor3 = COLORS.Panel,
		BackgroundTransparency = 0.15,
		Parent = left,
	}, { corner(10), stroke(color, 2) })
	return text({ Size = UDim2.new(1, -12, 1, -8), Position = UDim2.fromOffset(6, 4), TextColor3 = color, Parent = box })
end

local winsLabel = statBox(1, COLORS.Yellow)
local rebirthLabel = statBox(2, COLORS.Purple)

local panels: { [string]: Frame } = {}
local renderers: { [string]: () -> () } = {}
local openPanelName: string? = nil

local function openPanel(name: string?)
	for n, f in panels do
		f.Visible = n == name
	end
	openPanelName = name
	if name and renderers[name] then
		renderers[name]()
		pop(panels[name])
	end
end

local function togglePanel(name: string)
	openPanel(if openPanelName == name then nil else name)
end

button({ LayoutOrder = 3, Size = UDim2.fromOffset(150, 46), Text = "🛒 SHOP", BackgroundColor3 = COLORS.Green, Parent = left }, function()
	togglePanel("Shop")
end)
button({ LayoutOrder = 4, Size = UDim2.fromOffset(150, 46), Text = "♻️ REBIRTH", BackgroundColor3 = COLORS.Purple, Parent = left }, function()
	togglePanel("Rebirth")
end)
button({ LayoutOrder = 5, Size = UDim2.fromOffset(150, 46), Text = "🌍 WORLDS", BackgroundColor3 = COLORS.Blue, Parent = left }, function()
	togglePanel("Worlds")
end)

local right = new("Frame", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -10, 0.5, 0),
	Size = UDim2.fromOffset(140, 200),
	BackgroundTransparency = 1,
	Parent = gui,
}, {
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
})
local quick2x = button({ LayoutOrder = 1, Size = UDim2.fromOffset(140, 44), Text = "⚡ 2x HUSS", BackgroundColor3 = COLORS.Pink, Parent = right }, function()
	ClientState.promptPass("DoubleHuss")
end)
local quickAuto = button({ LayoutOrder = 2, Size = UDim2.fromOffset(140, 44), Text = "😴 AUTO HUSS", BackgroundColor3 = COLORS.Purple, Parent = right }, function()
	ClientState.promptPass("AutoHuss")
end)
button({ LayoutOrder = 3, Size = UDim2.fromOffset(140, 44), Text = "💨 +1K HUSS", BackgroundColor3 = COLORS.Yellow, Parent = right }, function()
	ClientState.promptProduct("Huss1000")
end)

local function refreshStats()
	local data = ClientState.data
	winsLabel.Text = "🏆 " .. Format.number(data.Wins)
	rebirthLabel.Text = "♻️ " .. Format.number(data.Rebirths)
	quick2x.Visible = not ClientState.ownsPass("DoubleHuss")
	quickAuto.Visible = not ClientState.ownsPass("AutoHuss")
end
refreshStats()

--------------------------------------------------------------------------------
-- Panels
--------------------------------------------------------------------------------
local function makePanel(name: string, title: string, color: Color3): ScrollingFrame
	local frame = new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Size = UDim2.new(0.9, 0, 0.7, 0),
		BackgroundColor3 = COLORS.Panel,
		Visible = false,
		ZIndex = 10,
		Parent = gui,
	}, {
		corner(16),
		stroke(color, 3),
		new("UISizeConstraint", { MaxSize = Vector2.new(520, 460) }),
	})
	text({ Size = UDim2.new(1, -60, 0, 40), Position = UDim2.fromOffset(14, 8), Text = title, TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, Parent = frame })
	button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 10),
		Size = UDim2.fromOffset(36, 36),
		Text = "X",
		BackgroundColor3 = COLORS.Red,
		ZIndex = 11,
		Parent = frame,
	}, function()
		openPanel(nil)
	end)
	local list = new("ScrollingFrame", {
		Position = UDim2.fromOffset(12, 56),
		Size = UDim2.new(1, -24, 1, -68),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ZIndex = 11,
		Parent = frame,
	})
	panels[name] = frame
	return list
end

local function clear(list: Instance)
	for _, c in list:GetChildren() do
		if not c:IsA("UIListLayout") then
			c:Destroy()
		end
	end
	if not list:FindFirstChildOfClass("UIListLayout") then
		new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	end
end

local function header(list: Instance, order: number, label: string)
	text({ LayoutOrder = order, Size = UDim2.new(1, -8, 0, 26), Text = label, TextColor3 = COLORS.Muted, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 12, Parent = list })
end

-- A row with a title, subtitle and a button on the right.
local function row(list: Instance, order: number, title: string, sub: string, btnText: string, btnColor: Color3, onClick: (() -> ())?, swatch: { Color3 }?)
	local r = new("Frame", {
		LayoutOrder = order,
		Size = UDim2.new(1, -8, 0, 62),
		BackgroundColor3 = COLORS.Row,
		ZIndex = 12,
		Parent = list,
	}, { corner(10) })
	local textLeft = 10
	if swatch then
		local keypoints = {}
		for i, c in swatch do
			table.insert(keypoints, ColorSequenceKeypoint.new(if #swatch == 1 then 0 else (i - 1) / (#swatch - 1), c))
		end
		if #keypoints == 1 then
			table.insert(keypoints, ColorSequenceKeypoint.new(1, swatch[1]))
		end
		new("Frame", {
			Position = UDim2.fromOffset(8, 11),
			Size = UDim2.fromOffset(40, 40),
			BackgroundColor3 = Color3.new(1, 1, 1),
			ZIndex = 13,
			Parent = r,
		}, { corner(20), new("UIGradient", { Color = ColorSequence.new(keypoints) }) })
		textLeft = 56
	end
	text({ Position = UDim2.fromOffset(textLeft, 6), Size = UDim2.new(1, -textLeft - 140, 0, 28), Text = title, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = r })
	text({ Position = UDim2.fromOffset(textLeft, 34), Size = UDim2.new(1, -textLeft - 140, 0, 20), Text = sub, TextColor3 = COLORS.Muted, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 13, Parent = r })
	local b = button({
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(124, 44),
		Text = btnText,
		BackgroundColor3 = btnColor,
		AutoButtonColor = onClick ~= nil,
		ZIndex = 13,
		Parent = r,
	}, function()
		if onClick then
			onClick()
		end
	end)
	return b
end

-- Robux prices (fetched once per id).
local priceCache: { [number]: string } = {}
local function priceText(id: number, infoType: Enum.InfoType): string
	if id == 0 then
		return if RunService:IsStudio() then "TEST" else "SOON"
	end
	local cached = priceCache[id]
	if cached then
		return cached
	end
	priceCache[id] = "R$ ..."
	task.spawn(function()
		local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, id, infoType)
		if ok and info and info.PriceInRobux then
			priceCache[id] = "R$ " .. tostring(info.PriceInRobux)
		else
			priceCache[id] = "BUY"
		end
		if openPanelName and renderers[openPanelName] then
			renderers[openPanelName]()
		end
	end)
	return priceCache[id]
end

-- Shop -------------------------------------------------------------------------
local shopTab = "Upgrades"
local shopList = makePanel("Shop", "🛒 SHOP", COLORS.Green)
-- Tabs sit just under the title.
local tabs = new("Frame", {
	Position = UDim2.fromOffset(150, 12),
	Size = UDim2.new(1, -210, 0, 32),
	BackgroundTransparency = 1,
	ZIndex = 11,
	Parent = panels.Shop,
}, { new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }) })
for _, tabName in { "Upgrades", "Trails", "Robux" } do
	button({ Size = UDim2.new(0.32, 0, 1, 0), Text = tabName, BackgroundColor3 = COLORS.Gray, ZIndex = 12, Parent = tabs }, function()
		shopTab = tabName
		renderers.Shop()
	end)
end

renderers.Shop = function()
	clear(shopList)
	local data = ClientState.data
	for _, b in tabs:GetChildren() do
		if b:IsA("TextButton") then
			b.BackgroundColor3 = if b.Text == shopTab then COLORS.Green else COLORS.Gray
		end
	end
	if shopTab == "Upgrades" then
		header(shopList, 0, "Spend Wins 🏆 (you have " .. Format.number(data.Wins) .. ")")
		for i, def in Config.Upgrades do
			local level = data.Upgrades[def.Id] or 0
			local maxed = level >= def.MaxLevel
			local cost = Config.upgradeCost(def, level)
			row(
				shopList,
				i,
				string.format("%s  Lv %d/%d", def.Name, level, def.MaxLevel),
				def.Description,
				if maxed then "MAX" else "🏆 " .. Format.number(cost),
				if maxed then COLORS.Gray elseif data.Wins >= cost then COLORS.Green else COLORS.Red,
				if maxed then nil else function()
					Remotes.event("BuyUpgrade"):FireServer(def.Id)
				end
			)
		end
	elseif shopTab == "Trails" then
		header(shopList, 0, "Trails (you have " .. Format.number(data.Wins) .. " Wins)")
		for i, def in Config.Trails do
			local owned = data.OwnedTrails[def.Id] == true
			local equipped = data.EquippedTrail == def.Id
			local label, color, action
			if equipped then
				label, color, action = "EQUIPPED", COLORS.Gray, nil
			elseif owned then
				label, color, action = "EQUIP", COLORS.Blue, function()
					Remotes.event("EquipTrail"):FireServer(def.Id)
				end
			elseif def.VIPOnly then
				label, color, action = "👑 VIP", COLORS.Yellow, function()
					ClientState.promptPass("VIP")
				end
			else
				label = "🏆 " .. Format.number(def.Cost)
				color = if data.Wins >= def.Cost then COLORS.Green else COLORS.Red
				action = function()
					Remotes.event("BuyTrail"):FireServer(def.Id)
				end
			end
			row(shopList, i, def.Name, if def.VIPOnly then "VIP only" else "Trail", label, color, action, def.Colors)
		end
	else
		header(shopList, 0, "Game passes (forever)")
		local passes = {
			{ "DoubleHuss", "⚡ 2x Huss", "Double every huss, forever" },
			{ "AutoHuss", "😴 Auto Huss", "Gain Huss while standing still" },
			{ "VIP", "👑 VIP", "Chat tag, golden trail, +10% Wins" },
		}
		for i, pdef in passes do
			local name = pdef[1]
			local owned = ClientState.ownsPass(name)
			local id = (Config.GamePasses :: any)[name] or 0
			row(shopList, i, pdef[2], pdef[3], if owned then "OWNED" else priceText(id, Enum.InfoType.GamePass), if owned then COLORS.Gray else COLORS.Pink, if owned then nil else function()
				ClientState.promptPass(name)
			end)
		end
		header(shopList, 10, "Boosts")
		local products = {
			{ "Huss1000", "💨 +1,000 Huss", "Instant boost" },
			{ "SkipWorld", "🚀 Skip World", "Jump to the next world" },
			{ "Revive", "❤️ Revive", "Get back the Huss you just lost" },
		}
		for i, pdef in products do
			local name = pdef[1]
			local id = (Config.Products :: any)[name] or 0
			local hidden = name == "SkipWorld" and data.BestWorld >= #Config.Worlds
			if not hidden then
				row(shopList, 10 + i, pdef[2], pdef[3], priceText(id, Enum.InfoType.Product), COLORS.Yellow, function()
					ClientState.promptProduct(name)
				end)
			end
		end
	end
end

-- Rebirth ----------------------------------------------------------------------
local rebirthList = makePanel("Rebirth", "♻️ REBIRTH", COLORS.Purple)
renderers.Rebirth = function()
	clear(rebirthList)
	local data = ClientState.data
	local cost = data.RebirthCost
	local per = Config.Rebirth.MultiplierPerRebirth
	local nowMult = 1 + data.Rebirths * per
	local nextMult = 1 + (data.Rebirths + 1) * per
	local can = hussValue.Value >= cost
	text({ LayoutOrder = 1, Size = UDim2.new(1, -8, 0, 34), Text = string.format("Rebirth multiplier: x%.2g → x%.2g", nowMult, nextMult), ZIndex = 12, Parent = rebirthList })
	text({ LayoutOrder = 2, Size = UDim2.new(1, -8, 0, 28), Text = string.format("Need %s Huss (you have %s)", Format.number(cost), Format.number(hussValue.Value)), TextColor3 = if can then COLORS.Green else COLORS.Red, ZIndex = 12, Parent = rebirthList })
	local bar = new("Frame", { LayoutOrder = 3, Size = UDim2.new(1, -8, 0, 18), BackgroundColor3 = Color3.fromRGB(15, 15, 25), ZIndex = 12, Parent = rebirthList }, { corner(9) })
	new("Frame", { Size = UDim2.fromScale(math.clamp(hussValue.Value / cost, 0, 1), 1), BackgroundColor3 = COLORS.Purple, ZIndex = 13, Parent = bar }, { corner(9) })
	text({ LayoutOrder = 4, Size = UDim2.new(1, -8, 0, 40), Text = "Resets your Huss and worlds.\nKeeps Wins, upgrades, trails and passes.", TextColor3 = COLORS.Muted, ZIndex = 12, Parent = rebirthList })
	button({ LayoutOrder = 5, Size = UDim2.new(1, -8, 0, 56), Text = if can then "♻️ REBIRTH NOW" else "🔒 NOT YET", BackgroundColor3 = if can then COLORS.Purple else COLORS.Gray, ZIndex = 12, Parent = rebirthList }, function()
		if hussValue.Value >= cost then
			Remotes.event("Rebirth"):FireServer()
			openPanel(nil)
		else
			ClientState.toast("Keep hussing! Need " .. Format.number(cost), "error")
		end
	end)
end

-- Worlds -----------------------------------------------------------------------
local worldsList = makePanel("Worlds", "🌍 WORLDS", COLORS.Blue)
renderers.Worlds = function()
	clear(worldsList)
	local data = ClientState.data
	for i, def in Config.Worlds do
		local unlocked = i <= data.BestWorld
		local here = currentWorld() == i
		local sub = if unlocked then "Unlocked" else "Unlocks at " .. Format.number(def.UnlockHuss) .. " Huss"
		if unlocked then
			row(worldsList, i, string.format("%d. %s", i, def.Name), sub, if here then "YOU'RE HERE" else "GO", if here then COLORS.Gray else COLORS.Green, if here then nil else function()
				Remotes.event("TeleportWorld"):FireServer(i)
				openPanel(nil)
			end)
		elseif i == data.BestWorld + 1 then
			row(worldsList, i, string.format("%d. %s", i, def.Name), sub, "🚀 SKIP", COLORS.Yellow, function()
				ClientState.promptProduct("SkipWorld")
			end)
		else
			row(worldsList, i, string.format("%d. %s", i, def.Name), sub, "🔒", COLORS.Gray, nil)
		end
	end
end

ClientState.Changed:Connect(function()
	refreshStats()
	if openPanelName and renderers[openPanelName] then
		renderers[openPanelName]()
	end
end)
hussValue.Changed:Connect(function()
	if openPanelName == "Rebirth" then
		renderers.Rebirth()
	end
end)

--------------------------------------------------------------------------------
-- Toasts
--------------------------------------------------------------------------------
local toastHolder = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -90),
	Size = UDim2.fromOffset(420, 200),
	BackgroundTransparency = 1,
	Parent = gui,
}, {
	new("UIListLayout", { VerticalAlignment = Enum.VerticalAlignment.Bottom, HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
})

local TOAST_COLORS: { [string]: Color3 } = {
	info = COLORS.Text,
	wins = COLORS.Yellow,
	unlock = COLORS.Green,
	world = COLORS.Blue,
	rebirth = COLORS.Purple,
	caught = COLORS.Red,
	error = COLORS.Red,
}

local toastOrder = 0
local function showToast(msg: string, kind: string?)
	toastOrder += 1
	local items = {}
	for _, c in toastHolder:GetChildren() do
		if c:IsA("TextLabel") then
			table.insert(items, c)
		end
	end
	if #items >= 4 then
		table.sort(items, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		items[1]:Destroy()
	end
	local t = text({
		LayoutOrder = toastOrder,
		Size = UDim2.fromOffset(420, 34),
		Text = msg,
		TextColor3 = TOAST_COLORS[kind or "info"] or COLORS.Text,
		TextStrokeTransparency = 0,
		Parent = toastHolder,
	})
	pop(t)
	task.delay(2.6, function()
		if t.Parent then
			local tw = TweenService:Create(t, TweenInfo.new(0.4), { TextTransparency = 1, TextStrokeTransparency = 1 })
			tw:Play()
			tw.Completed:Once(function()
				t:Destroy()
			end)
		end
	end)
end

ClientState.Toast:Connect(showToast)
Remotes.event("Notify").OnClientEvent:Connect(function(msg: any, kind: any)
	if typeof(msg) == "string" then
		showToast(msg, if typeof(kind) == "string" then kind else nil)
	end
end)

--------------------------------------------------------------------------------
-- Center overlays: caught/revive, locked world/skip
--------------------------------------------------------------------------------
local overlay = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.42),
	Size = UDim2.fromOffset(380, 190),
	BackgroundColor3 = COLORS.Panel,
	BackgroundTransparency = 0.05,
	Visible = false,
	ZIndex = 20,
	Parent = gui,
}, { corner(16), stroke(COLORS.Red, 3) })
local overlayTitle = text({ Position = UDim2.fromOffset(10, 8), Size = UDim2.new(1, -20, 0, 48), ZIndex = 21, Parent = overlay })
local overlaySub = text({ Position = UDim2.fromOffset(10, 58), Size = UDim2.new(1, -20, 0, 30), TextColor3 = COLORS.Muted, ZIndex = 21, Parent = overlay })
local overlayBuy = button({ Position = UDim2.fromOffset(16, 104), Size = UDim2.new(0.62, -20, 0, 64), ZIndex = 21, Parent = overlay }, function() end)
local overlayClose = button({ Position = UDim2.new(0.62, 4, 0, 104), Size = UDim2.new(0.38, -20, 0, 64), Text = "NO THX", BackgroundColor3 = COLORS.Gray, ZIndex = 21, Parent = overlay }, function()
	overlay.Visible = false
end)
local overlayStroke = overlay:FindFirstChildOfClass("UIStroke") :: UIStroke
local overlayAction: (() -> ())? = nil
local overlayToken = 0
overlayBuy.Activated:Connect(function()
	if overlayAction then
		overlayAction()
	end
	overlay.Visible = false
end)

local function showOverlay(title: string, sub: string, buyText: string, color: Color3, action: (() -> ())?, seconds: number)
	overlayToken += 1
	local token = overlayToken
	overlayTitle.Text = title
	overlayTitle.TextColor3 = color
	overlaySub.Text = sub
	overlayStroke.Color = color
	overlayBuy.Text = buyText
	overlayBuy.BackgroundColor3 = color
	overlayBuy.Visible = action ~= nil
	overlayClose.Text = if action then "NO THX" else "OK"
	overlayAction = action
	overlay.Visible = true
	pop(overlay)
	task.delay(seconds, function()
		if overlayToken == token then
			overlay.Visible = false
		end
	end)
end

Remotes.event("Caught").OnClientEvent:Connect(function(loss: any, window: any)
	local lost = if typeof(loss) == "number" then loss else 0
	local secs = if typeof(window) == "number" then window else 10
	if lost > 0 then
		showOverlay("CAUGHT!! 😵", "You lost " .. Format.number(lost) .. " Huss", "❤️ REVIVE", COLORS.Red, function()
			ClientState.promptProduct("Revive")
		end, secs)
	else
		showOverlay("CAUGHT!! 😵", "Run faster next time!", "", COLORS.Red, nil, 3)
	end
end)

Remotes.event("LockedWorld").OnClientEvent:Connect(function(world: any, need: any)
	local def = typeof(world) == "number" and Config.Worlds[world]
	if not def then
		return
	end
	local needHuss = if typeof(need) == "number" then need else def.UnlockHuss
	showOverlay(
		"🔒 " .. string.upper(def.Name),
		string.format("Needs %s Huss (you have %s)", Format.number(needHuss), Format.number(hussValue.Value)),
		"🚀 SKIP THERE",
		COLORS.Yellow,
		function()
			ClientState.promptProduct("SkipWorld")
		end,
		7
	)
end)

--------------------------------------------------------------------------------
-- Milestone popups (+ a non-blocking 2x offer)
--------------------------------------------------------------------------------
local milestoneLabel = text({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.3),
	Size = UDim2.fromOffset(600, 90),
	TextColor3 = COLORS.Yellow,
	TextStrokeTransparency = 0,
	Visible = false,
	ZIndex = 30,
	Parent = gui,
})
local milestoneScale = new("UIScale", { Parent = milestoneLabel })
local milestoneOffer = button({
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0.3, 50),
	Size = UDim2.fromOffset(200, 40),
	Text = "⚡ GET 2x HUSS",
	BackgroundColor3 = COLORS.Pink,
	Visible = false,
	ZIndex = 30,
	Parent = gui,
}, function()
	ClientState.promptPass("DoubleHuss")
end)

local tripleSound = new("Sound", {
	Name = "HussTriple",
	SoundId = if Config.Sound.HussTripleId ~= "" then Config.Sound.HussTripleId else Config.Sound.HussId,
	Volume = 1,
	Parent = SoundService,
})

local milestoneToken = 0
local function showMilestone(msg: string)
	milestoneToken += 1
	local token = milestoneToken
	milestoneLabel.Text = msg
	milestoneLabel.Visible = true
	milestoneLabel.Rotation = math.random(-6, 6)
	milestoneScale.Scale = 0.2
	TweenService:Create(milestoneScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	tripleSound.PlaybackSpeed = 1 + math.random() * 0.15
	tripleSound:Play()
	milestoneOffer.Visible = not ClientState.ownsPass("DoubleHuss")
	task.delay(2.8, function()
		if milestoneToken == token then
			milestoneLabel.Visible = false
			milestoneOffer.Visible = false
		end
	end)
end

local bestMilestone = 0
local function primeMilestones()
	bestMilestone = 0
	for _, m in Config.Milestones do
		if hussValue.Value >= m.Huss then
			bestMilestone = m.Huss
		end
	end
end
primeMilestones()

hussValue.Changed:Connect(function(value)
	local newest: string? = nil
	for _, m in Config.Milestones do
		if value >= m.Huss and m.Huss > bestMilestone then
			bestMilestone = m.Huss
			newest = m.Text
		end
	end
	if newest then
		showMilestone(newest)
	end
end)
-- New run after rebirth: milestones can trigger again.
rebirthsValue.Changed:Connect(function()
	bestMilestone = 0
end)

--------------------------------------------------------------------------------
-- VIP chat tag
--------------------------------------------------------------------------------
TextChatService.OnIncomingMessage = function(message: TextChatMessage)
	local props = Instance.new("TextChatMessageProperties")
	local source = message.TextSource
	if source then
		local sender = Players:GetPlayerByUserId(source.UserId)
		if sender and sender:GetAttribute("VIP") == true then
			props.PrefixText = "<font color='#FFD700'>[VIP]</font> " .. message.PrefixText
		end
	end
	return props
end
