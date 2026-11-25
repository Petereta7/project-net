--!strict
-- SettingsService (T-041): saves each player's settings (shared/SettingsSchema shape) in a DataStore.
--
-- * Store: DataStore "PlayerSettings_v1", key "u_<UserId>", value = the sanitized settings table.
-- * Join: GetAsync in pcall, Config.Settings.LoadRetries extra attempts Config.Settings.RetryDelay s apart; the result
--   (or {} when nothing is saved / loading failed) goes to that client on Net.SettingsState. Saves that arrive before
--   the load returns are only collected (R-014): no write before the load; then SettingsSchema.joinMerge puts them over
--   the loaded copy per key and writes once if that changed anything.
-- * Net.SettingsSave(payload): dropped beyond Config.Settings.SaveRequestsPerSecond per player per second; otherwise
--   SettingsSchema.sanitize (table, JSON <= MaxPayloadBytes, known keys, allowlisted bindings, clamped numbers; a
--   refused payload changes nothing) and the clean values are merged over that player's copy (SettingsSchema.merge:
--   dropped entries change nothing; an unchanged copy is not written). Writes (SetAsync) are at most one
--   per player per Config.Settings.WriteInterval s: a save inside the interval is kept and written when it ends (only
--   the latest). Writes wait for StandardWrite budget. PlayerRemoving writes a pending change; BindToClose writes every
--   pending change in parallel and waits at most CloseWaitTime s.
-- * DataStores unavailable (unpublished place, Studio API access off: GetDataStore or a GetAsync fails in Studio /
--   with a 403): logs "[NET] Settings: DataStore unavailable - session only" once and keeps the settings in memory.
-- APIs checked on create.roblox.com (2026-11-25): GlobalDataStore:GetAsync(key, options?) / SetAsync(key, value,
-- userIds?, options?); DataStoreService:GetRequestBudgetForRequestType with the modern StandardRead / StandardWrite
-- request types (the legacy GetAsync / SetIncrementAsync values "should not be used").
--
-- Debug bridge (Studio only): ServerStorage.NetDebug.SettingsDebug BindableFunction (userId: number) -> that player's
-- in-memory settings table (or nil), so MCP playtests can check that malformed saves changed nothing. The NetDebug
-- folder's SettingsLoadDelay attribute (seconds, Studio only) delays the join load to test saves made while loading.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local SettingsSchema = require(ReplicatedStorage.Shared.SettingsSchema)

local STORE_NAME = "PlayerSettings_v1"
local S = Config.Settings

type Entry = {
	data: { [string]: any },
	loaded: boolean, -- R-014: false until the join load returns; no write is scheduled before that
	pending: { [string]: any }?, -- clean edits received while loading (win per key over the loaded copy)
	dirty: boolean,
	lastWrite: number,
	scheduled: boolean,
	writing: boolean,
	windowStart: number,
	windowCount: number,
}

local SettingsService = {}

local store: DataStore? = nil
local available = true
local entries: { [Player]: Entry } = {}

local function key(userId: number): string
	return `u_{userId}`
end

local function encode(value: any): string
	return HttpService:JSONEncode(value)
end

local function markUnavailable()
	if available then
		available = false
		print("[NET] Settings: DataStore unavailable - session only")
	end
end

local function isAccessError(err: string): boolean
	return RunService:IsStudio() or string.find(err, "403", 1, true) ~= nil
end

local function waitForBudget(requestType: Enum.DataStoreRequestType, deadline: number): boolean
	while DataStoreService:GetRequestBudgetForRequestType(requestType) <= 0 do
		if os.clock() > deadline then
			return false
		end
		task.wait(S.RetryDelay)
	end
	return true
end

-- Writes entry.data now (yields). Callers make sure only one write per player runs at a time.
local function write(userId: number, entry: Entry)
	local ds = store
	if not available or not ds then
		entry.dirty = false
		return
	end
	entry.writing = true
	entry.dirty = false
	entry.lastWrite = os.clock()
	local data = table.clone(entry.data)
	if waitForBudget(Enum.DataStoreRequestType.StandardWrite, os.clock() + S.CloseWaitTime) then
		local ok, err = pcall(function()
			ds:SetAsync(key(userId), data, { userId })
		end)
		if not ok then
			entry.dirty = true -- try again on the next save / leave
			warn(`[NET] Settings: save failed for {userId}: {err}`)
		end
	else
		entry.dirty = true
	end
	entry.writing = false
end

local function scheduleWrite(player: Player, entry: Entry)
	if entry.scheduled or entry.writing then
		return
	end
	local wait = math.max(0, entry.lastWrite + S.WriteInterval - os.clock())
	entry.scheduled = true
	task.delay(wait, function()
		entry.scheduled = false
		if entry.dirty and entries[player] == entry then
			write(player.UserId, entry)
		end
	end)
end

local function allowRate(entry: Entry): boolean
	local t = os.clock()
	if t - entry.windowStart >= 1 then
		entry.windowStart = t
		entry.windowCount = 0
	end
	entry.windowCount += 1
	return entry.windowCount <= S.SaveRequestsPerSecond
end

local function onSave(player: Player, payload: unknown)
	local entry = entries[player]
	if not entry or not allowRate(entry) then
		return
	end
	local clean = SettingsSchema.sanitize(payload, encode)
	if not clean then
		return
	end
	if not entry.loaded then
		entry.pending = SettingsSchema.merge(entry.pending or {}, clean)
		return
	end
	local merged = SettingsSchema.merge(entry.data, clean)
	if encode(merged) == encode(entry.data) then
		return -- nothing valid in it (or no change): nothing to write
	end
	entry.data = merged
	entry.dirty = true
	scheduleWrite(player, entry)
end

local function load(userId: number): { [string]: any }
	local ds = store
	if not available or not ds then
		return {}
	end
	for attempt = 1, 1 + S.LoadRetries do
		waitForBudget(Enum.DataStoreRequestType.StandardRead, os.clock() + S.CloseWaitTime)
		local ok, result = pcall(function()
			return ds:GetAsync(key(userId))
		end)
		if ok then
			local clean = if result == nil then {} else SettingsSchema.sanitize(result, encode)
			return clean or {}
		end
		if isAccessError(tostring(result)) then
			markUnavailable()
			return {}
		end
		if attempt <= S.LoadRetries then
			task.wait(S.RetryDelay)
		else
			warn(`[NET] Settings: load failed for {userId}: {result}`)
		end
	end
	return {}
end

-- Studio only: ServerStorage.NetDebug attribute SettingsLoadDelay (seconds) stubs a slow join load for playtests.
local function debugLoadDelay(): number
	if not RunService:IsStudio() then
		return 0
	end
	local folder = ServerStorage:FindFirstChild("NetDebug")
	local value = folder and folder:GetAttribute("SettingsLoadDelay")
	return if type(value) == "number" then value else 0
end

local function onPlayerAdded(player: Player)
	local entry: Entry = {
		data = {},
		loaded = false,
		pending = nil,
		dirty = false,
		lastWrite = -math.huge,
		scheduled = false,
		writing = false,
		windowStart = 0,
		windowCount = 0,
	}
	entries[player] = entry
	task.spawn(function()
		local loadDelay = debugLoadDelay()
		if loadDelay > 0 then
			task.wait(loadDelay)
		end
		local loaded = load(player.UserId)
		if entries[player] ~= entry then
			return -- left while loading: the stored copy stays as it was (pending edits are dropped, never written over it)
		end
		local data, changed = SettingsSchema.joinMerge(loaded, entry.pending, encode)
		entry.data = data
		entry.pending = nil
		entry.loaded = true
		Net.SettingsState():FireClient(player, entry.data)
		if changed then
			entry.dirty = true
			scheduleWrite(player, entry)
		end
	end)
end

local function onPlayerRemoving(player: Player)
	local entry = entries[player]
	entries[player] = nil
	if entry and entry.dirty and not entry.writing then
		task.spawn(write, player.UserId, entry)
	end
end

function SettingsService:Init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		markUnavailable()
	end
end

function SettingsService:Start()
	Net.SettingsSave().OnServerEvent:Connect(onSave)
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	game:BindToClose(function()
		if not available then
			return
		end
		local pending = 0
		for player, entry in entries do
			if entry.dirty and not entry.writing then
				pending += 1
				task.spawn(function()
					write(player.UserId, entry)
					pending -= 1
				end)
			end
		end
		local deadline = os.clock() + S.CloseWaitTime
		while pending > 0 and os.clock() < deadline do
			task.wait()
		end
	end)

	if RunService:IsStudio() then
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local debug = Instance.new("BindableFunction")
		debug.Name = "SettingsDebug"
		debug.OnInvoke = function(userId: unknown): any
			for player, entry in entries do
				if player.UserId == userId then
					return entry.data
				end
			end
			return nil
		end
		debug.Parent = folder
	end
end

return SettingsService
