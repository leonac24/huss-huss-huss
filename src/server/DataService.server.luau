--!strict
-- Load/save with session locking.
-- Stored value per player: { Data = Profile, Lock = { Job = JobId, Time = os.time() }? }
--   * Load: take the lock (waits/retries if another live server holds it, steals if stale).
--   * Save: only if we still own the lock. Release on leave.
--   * Autosave on interval, save on leave and on BindToClose, retry with backoff.
-- If DataStores are unavailable (Studio without API access), play continues unsaved.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))

local DC = Config.Data
-- All Studio test sessions share one id so a crashed test never locks you out of the next.
local JOB_ID = if game.JobId ~= "" then game.JobId else "studio"

local store: DataStore? = nil
local storeDisabled = false

do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(DC.StoreName)
	end)
	if ok then
		store = result
	else
		storeDisabled = true
		warn("[DataService] DataStores unavailable, progress will NOT save:", result)
	end
end

local function keyFor(player: Player): string
	return "u_" .. player.UserId
end

local function disableStore(reason: any)
	if not storeDisabled then
		storeDisabled = true
		warn(
			"[DataService] DataStore error, progress will NOT save this session. "
				.. "In Studio: Game Settings > Security > Enable Studio Access to API Services. Error:",
			reason
		)
	end
end

local function isApiAccessError(err: any): boolean
	local s = tostring(err)
	return s:find("StudioAccessToApisNotAllowed") ~= nil
		or s:find("403") ~= nil
		or s:find("not allowed") ~= nil
		or s:find("published") ~= nil
end

-- Fill in fields added after a profile was first saved.
local function reconcile(data: any): PlayerData.Profile
	local profile = PlayerData.defaultProfile()
	if typeof(data) ~= "table" then
		return profile
	end
	for key, default in profile :: any do
		local v = data[key]
		if typeof(v) == typeof(default) then
			(profile :: any)[key] = v
		end
	end
	profile.OwnedTrails.Dust = true
	if type(profile.BestWorld) ~= "number" or profile.BestWorld < 1 then
		profile.BestWorld = 1
	end
	profile.BestWorld = math.min(profile.BestWorld, #Config.Worlds)
	return profile
end

local saving: { [Player]: boolean } = {}
local cachedProfile: { [Player]: PlayerData.Profile } = {}

local function loadProfile(player: Player): PlayerData.Profile
	if storeDisabled or not store then
		return PlayerData.defaultProfile()
	end
	local ds = store :: DataStore
	local key = keyFor(player)
	for attempt = 1, DC.LoadAttempts do
		local lockedByOther = false
		local isLast = attempt == DC.LoadAttempts
		local ok, result = pcall(function()
			return ds:UpdateAsync(key, function(old: any)
				old = if typeof(old) == "table" then old else { Data = nil }
				local lock = old.Lock
				if
					not isLast
					and typeof(lock) == "table"
					and lock.Job ~= JOB_ID
					and os.time() - (tonumber(lock.Time) or 0) < DC.SessionLockTimeout
				then
					lockedByOther = true
					return nil -- abort; someone else's live session
				end
				old.Lock = { Job = JOB_ID, Time = os.time() }
				return old
			end)
		end)
		if ok and not lockedByOther then
			return reconcile(if typeof(result) == "table" then result.Data else nil)
		end
		if not ok then
			warn(string.format("[DataService] load attempt %d for %s failed: %s", attempt, player.Name, tostring(result)))
			if isApiAccessError(result) then
				disableStore(result)
				return PlayerData.defaultProfile()
			end
		end
		if player.Parent ~= Players then
			break
		end
		task.wait(math.min(2 ^ attempt, 10))
	end
	-- Last attempt steals the lock, so we only get here on repeated errors.
	disableStore("could not load data for " .. player.Name)
	return PlayerData.defaultProfile()
end

-- Returns true if saved (or saving is disabled).
local function saveProfile(player: Player, release: boolean): boolean
	local profile = PlayerData.get(player) or cachedProfile[player]
	if not profile then
		return false
	end
	if storeDisabled or not store then
		return true
	end
	local ds = store :: DataStore
	-- Wait for any in-flight save so saves never interleave.
	local waitStart = os.clock()
	while saving[player] and os.clock() - waitStart < 30 do
		task.wait(0.1)
	end
	saving[player] = true
	local saved = false
	for attempt = 1, DC.SaveAttempts do
		local stolen = false
		local ok, err = pcall(function()
			ds:UpdateAsync(keyFor(player), function(old: any)
				if typeof(old) == "table" and typeof(old.Lock) == "table" and old.Lock.Job ~= JOB_ID then
					stolen = true
					return nil -- another server owns this player now
				end
				return {
					Data = profile,
					Lock = if release then nil else { Job = JOB_ID, Time = os.time() },
				}
			end)
		end)
		if ok then
			if stolen then
				warn("[DataService] session for " .. player.Name .. " is owned by another server, not saving")
			end
			saved = not stolen
			break
		end
		warn(string.format("[DataService] save attempt %d for %s failed: %s", attempt, player.Name, tostring(err)))
		if isApiAccessError(err) then
			disableStore(err)
			saved = true
			break
		end
		task.wait(2 ^ attempt)
	end
	saving[player] = nil
	return saved
end

PlayerData.setSaver(function(player: Player): boolean
	return saveProfile(player, false)
end)

local function onPlayerAdded(player: Player)
	local profile = loadProfile(player)
	if player.Parent ~= Players then
		-- Left while loading: give the lock back.
		cachedProfile[player] = profile
		saveProfile(player, true)
		cachedProfile[player] = nil
		return
	end
	cachedProfile[player] = profile
	PlayerData.register(player, profile)
end

local function onPlayerRemoving(player: Player)
	if PlayerData.get(player) then
		saveProfile(player, true)
	end
	PlayerData.unregister(player)
	cachedProfile[player] = nil
	saving[player] = nil
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end

-- Autosave, spread across the interval.
task.spawn(function()
	while true do
		task.wait(DC.AutosaveInterval)
		local list = Players:GetPlayers()
		for _, p in list do
			if PlayerData.get(p) then
				task.spawn(saveProfile, p, false)
			end
			task.wait(math.min(1, DC.AutosaveInterval / math.max(#list, 1) / 2))
		end
	end
end)

game:BindToClose(function()
	if RunService:IsStudio() and storeDisabled then
		return
	end
	local pending = 0
	for _, p in Players:GetPlayers() do
		if PlayerData.get(p) then
			pending += 1
			task.spawn(function()
				saveProfile(p, true)
				pending -= 1
			end)
		end
	end
	local start = os.clock()
	while pending > 0 and os.clock() - start < 25 do
		task.wait(0.1)
	end
end)
