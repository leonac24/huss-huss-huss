--!strict
-- Client-side mirror of the profile snapshot + shared helpers (toasts, purchase prompts).

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local player = Players.LocalPlayer

local ClientState = {}

ClientState.data = {
	Wins = 0,
	Rebirths = 0,
	BestWorld = 1,
	Upgrades = {},
	OwnedTrails = { Dust = true },
	EquippedTrail = "Dust",
	Passes = {},
	Multiplier = 1,
	WinsMultiplier = 1,
	MaxSteps = Config.Huss.MaxStepsPerSecond,
	RebirthCost = Config.rebirthCost(0),
	World = 1,
} :: { [string]: any }

local changed = Instance.new("BindableEvent")
ClientState.Changed = changed.Event

local toast = Instance.new("BindableEvent")
-- (text, kind)
ClientState.Toast = toast.Event

function ClientState.toast(text: string, kind: string?)
	toast:Fire(text, kind or "info")
end

function ClientState.ownsPass(name: string): boolean
	return ClientState.data.Passes[name] == true
end

local StudioFakePurchase = Remotes.event("StudioFakePurchase")

local function fallback(kind: string, name: string)
	if RunService:IsStudio() and Config.Debug.StudioFakePurchases then
		StudioFakePurchase:FireServer(kind, name)
	else
		ClientState.toast("Coming soon!", "error")
	end
end

function ClientState.promptPass(name: string)
	if ClientState.ownsPass(name) then
		ClientState.toast("You already own this!", "info")
		return
	end
	local id = (Config.GamePasses :: any)[name] or 0
	if id == 0 then
		fallback("Pass", name)
		return
	end
	MarketplaceService:PromptGamePassPurchase(player, id)
end

function ClientState.promptProduct(name: string)
	local id = (Config.Products :: any)[name] or 0
	if id == 0 then
		fallback("Product", name)
		return
	end
	MarketplaceService:PromptProductPurchase(player, id)
end

Remotes.event("ProfileSync").OnClientEvent:Connect(function(snapshot: { [string]: any })
	if typeof(snapshot) == "table" and next(snapshot) then
		ClientState.data = snapshot
		changed:Fire()
	end
end)

task.defer(function()
	Remotes.event("RequestSync"):FireServer()
end)

return ClientState
