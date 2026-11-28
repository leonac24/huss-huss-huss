--!strict
-- Game passes, developer products (ProcessReceipt), the Wins shop (upgrades +
-- trails), and trail visuals. Everything is validated here on the server.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Format = require(Shared:WaitForChild("Format"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local World = require(script.Parent:WaitForChild("World"))
local Guard = require(script.Parent:WaitForChild("Guard"))

local BuyUpgrade = Remotes.event("BuyUpgrade")
local BuyTrail = Remotes.event("BuyTrail")
local EquipTrail = Remotes.event("EquipTrail")
local RequestSync = Remotes.event("RequestSync")
local StudioFakePurchase = Remotes.event("StudioFakePurchase")

--------------------------------------------------------------------------------
-- Trails
--------------------------------------------------------------------------------
local function trailDef(id: string): Config.TrailDef?
	for _, def in Config.Trails do
		if def.Id == id then
			return def
		end
	end
	return nil
end

local function applyTrail(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local p = PlayerData.get(player)
	if not (root and p) then
		return
	end
	local old = root:FindFirstChild("HussTrail")
	if old then
		old:Destroy()
	end
	local id = p.EquippedTrail
	if PlayerData.hasPass(player, "VIP") and id == "Dust" then
		id = "Gold" -- VIP default
	end
	local def = trailDef(id) or trailDef("Dust")
	if not def then
		return
	end
	local holder = Instance.new("Folder")
	holder.Name = "HussTrail"
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 1.2, 0.6)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -1.6, 0.6)
	a1.Parent = root
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.45
	trail.MinLength = 0.2
	trail.LightEmission = if def.Id == "Dust" then 0 else 0.6
	trail.FaceCamera = true
	local keypoints = {}
	for i, c in def.Colors do
		local t = if #def.Colors == 1 then 0 else (i - 1) / (#def.Colors - 1)
		table.insert(keypoints, ColorSequenceKeypoint.new(t, c))
	end
	if #keypoints == 1 then
		table.insert(keypoints, ColorSequenceKeypoint.new(1, def.Colors[1]))
	end
	trail.Color = ColorSequence.new(keypoints)
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new(1, 0.2)
	trail.Parent = holder
	-- Attachments live directly in the root; clean them up with the trail.
	holder.Destroying:Connect(function()
		a0:Destroy()
		a1:Destroy()
	end)
	holder.Parent = root
end

PlayerData.onLoaded(function(player: Player)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("HumanoidRootPart", 10)
		applyTrail(player)
	end)
	if player.Character then
		applyTrail(player)
	end
end)

PlayerData.Changed:Connect(function(player: Player, key: string)
	if key == "EquippedTrail" or key == "Passes" then
		applyTrail(player)
	end
end)

--------------------------------------------------------------------------------
-- Wins shop
--------------------------------------------------------------------------------
BuyUpgrade.OnServerEvent:Connect(function(player: Player, id: any)
	if typeof(id) ~= "string" or not Guard.allow(player, "BuyUpgrade", 0.2) then
		return
	end
	local p = PlayerData.get(player)
	if not p then
		return
	end
	local def: Config.UpgradeDef? = nil
	for _, d in Config.Upgrades do
		if d.Id == id then
			def = d
		end
	end
	if not def then
		return
	end
	local level = p.Upgrades[def.Id] or 0
	if level >= def.MaxLevel then
		World.notify(player, def.Name .. " is maxed!", "error")
		return
	end
	local cost = Config.upgradeCost(def, level)
	if p.Wins < cost then
		World.notify(player, "Need " .. Format.number(cost) .. " Wins", "error")
		return
	end
	p.Wins -= cost
	p.Upgrades[def.Id] = level + 1
	PlayerData.touch(player, "Wins")
	PlayerData.touch(player, "Upgrades")
	World.notify(player, string.format("%s level %d!", def.Name, level + 1), "wins")
end)

BuyTrail.OnServerEvent:Connect(function(player: Player, id: any)
	if typeof(id) ~= "string" or not Guard.allow(player, "BuyTrail", 0.3) then
		return
	end
	local p = PlayerData.get(player)
	local def = trailDef(id)
	if not (p and def) or def.VIPOnly or p.OwnedTrails[def.Id] then
		return
	end
	if p.Wins < def.Cost then
		World.notify(player, "Need " .. Format.number(def.Cost) .. " Wins", "error")
		return
	end
	p.Wins -= def.Cost
	p.OwnedTrails[def.Id] = true
	PlayerData.touch(player, "Wins")
	PlayerData.touch(player, "OwnedTrails")
	PlayerData.set(player, "EquippedTrail", def.Id)
	World.notify(player, def.Name .. " trail unlocked!", "wins")
end)

EquipTrail.OnServerEvent:Connect(function(player: Player, id: any)
	if typeof(id) ~= "string" or not Guard.allow(player, "EquipTrail", 0.3) then
		return
	end
	local p = PlayerData.get(player)
	local def = trailDef(id)
	if not (p and def) then
		return
	end
	local owned = p.OwnedTrails[def.Id] or (def.VIPOnly and PlayerData.hasPass(player, "VIP"))
	if not owned then
		return
	end
	PlayerData.set(player, "EquippedTrail", def.Id)
end)

RequestSync.OnServerEvent:Connect(function(player: Player)
	if Guard.allow(player, "RequestSync", 1) then
		PlayerData.sync(player)
	end
end)

--------------------------------------------------------------------------------
-- Game passes
--------------------------------------------------------------------------------
local function passNameForId(passId: number): string?
	for name, id in Config.GamePasses do
		if id ~= 0 and id == passId then
			return name
		end
	end
	return nil
end

local function grantPass(player: Player, name: string)
	PlayerData.setPass(player, name, true)
	if name == "VIP" then
		local p = PlayerData.get(player)
		if p then
			p.OwnedTrails.Gold = true
			PlayerData.touch(player, "OwnedTrails")
		end
	end
end

PlayerData.onLoaded(function(player: Player)
	for name, id in Config.GamePasses do
		if id ~= 0 then
			task.spawn(function()
				local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, id)
				if ok and owns and player.Parent then
					grantPass(player, name)
				elseif not ok then
					warn("[PurchaseService] pass check failed for " .. name .. ":", owns)
				end
			end)
		end
	end
end)

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, purchased: boolean)
	if not purchased then
		return
	end
	local name = passNameForId(passId)
	if name then
		grantPass(player, name)
		World.notify(player, "Thanks! " .. name .. " unlocked 🎉", "unlock")
	end
end)

--------------------------------------------------------------------------------
-- Developer products
--------------------------------------------------------------------------------
-- Each handler applies the reward. They must not yield for long.
local productHandlers: { [string]: (Player) -> () } = {
	Huss1000 = function(player)
		PlayerData.addHuss(player, Config.ProductEffects.HussBoost)
		World.notify(player, "+" .. Format.number(Config.ProductEffects.HussBoost) .. " HUSS!", "unlock")
	end,
	SkipWorld = function(player)
		if not World.skipToNext(player) then
			-- Nothing left to skip to: give the Huss boost instead so the purchase isn't wasted.
			PlayerData.addHuss(player, Config.ProductEffects.HussBoost)
			World.notify(player, "No more worlds to skip! Here's +" .. Format.number(Config.ProductEffects.HussBoost) .. " Huss", "unlock")
		end
	end,
	Revive = function(player)
		local run = PlayerData.run(player)
		local p = PlayerData.get(player)
		if run and p and run.lastLoss > 0 then
			PlayerData.setHuss(player, p.Huss + run.lastLoss)
			World.notify(player, "REVIVED! Got back your " .. Format.number(run.lastLoss) .. " Huss", "unlock")
			run.lastLoss = 0
		else
			PlayerData.addHuss(player, Config.ProductEffects.HussBoost)
			World.notify(player, "Nothing to revive. Here's +" .. Format.number(Config.ProductEffects.HussBoost) .. " Huss", "unlock")
		end
	end,
}

local function productNameForId(productId: number): string?
	for name, id in Config.Products do
		if id ~= 0 and id == productId then
			return name
		end
	end
	return nil
end

local MAX_RECEIPTS = 50

MarketplaceService.ProcessReceipt = function(receipt: { [string]: any }): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if not player then
		-- Left mid-purchase; Roblox retries on their next join.
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local profile = PlayerData.waitForProfile(player, 15)
	if not profile then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local purchaseId = tostring(receipt.PurchaseId)
	if table.find(profile.Receipts, purchaseId) then
		-- Already granted earlier; just make sure that's saved.
		return if PlayerData.saveNow(player)
			then Enum.ProductPurchaseDecision.PurchaseGranted
			else Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local name = productNameForId(receipt.ProductId)
	local handler = name and productHandlers[name]
	if not handler then
		warn("[PurchaseService] unknown product id", receipt.ProductId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local ok, err = pcall(handler, player)
	if not ok then
		warn("[PurchaseService] grant failed:", err)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	table.insert(profile.Receipts, purchaseId)
	while #profile.Receipts > MAX_RECEIPTS do
		table.remove(profile.Receipts, 1)
	end

	-- Only report granted once the reward is saved.
	if PlayerData.saveNow(player) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

--------------------------------------------------------------------------------
-- Studio testing: fake purchases for ids that aren't set up yet.
--------------------------------------------------------------------------------
StudioFakePurchase.OnServerEvent:Connect(function(player: Player, kind: any, name: any)
	if not (RunService:IsStudio() and Config.Debug.StudioFakePurchases) then
		return
	end
	if typeof(kind) ~= "string" or typeof(name) ~= "string" then
		return
	end
	if kind == "Pass" and (Config.GamePasses :: any)[name] ~= nil then
		grantPass(player, name)
		World.notify(player, "[Studio] Fake-bought pass " .. name, "unlock")
	elseif kind == "Product" and productHandlers[name] then
		productHandlers[name](player)
	end
end)
