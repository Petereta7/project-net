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
--   pending change in parallel and waits at most CloseWaitTime s. R-113: when to write is shared/SettingsWriter (pure,
--   table-tested): a save made while a write is in flight is written when that write ends (right away if the player
--   has left or the server is closing, else after the interval); a failed write is retried after WriteInterval
--   (LeftWriteRetries times once the player has left); BindToClose also waits for writes already in flight.
-- * R-136: a player who rejoins this server while their left slot still has a write in flight / scheduled / retrying
--   takes that slot back (SettingsWriter.find + rejoin) and gets its data on SettingsState with no GetAsync: the
--   store may still hold an older copy, and a second slot would write over the newer one.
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
local SettingsWriter = require(ReplicatedStorage.Shared.SettingsWriter)

local STORE_NAME = "PlayerSettings_v1"
local S = Config.Settings

type Entry = {
	slot: SettingsWriter.Slot, -- slot.data = the player's settings; dirty / in-flight state is the writer's (R-113)
	loaded: boolean, -- R-014: false until the join load returns; no write is scheduled before that
	pending: { [string]: any }?, -- clean edits received while loading (win per key over the loaded copy)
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

-- The writer's store write (yields): a copy of the data, after waiting for StandardWrite budget. Session-only mode
-- counts as written (the settings stay in memory).
local function save(userId: number, data: { [string]: any }): (boolean, string?)
	local ds = store
	if not available or not ds then
		return true
	end
	if not waitForBudget(Enum.DataStoreRequestType.StandardWrite, os.clock() + S.CloseWaitTime) then
		return false, "no StandardWrite budget"
	end
	local ok, err = pcall(function()
		ds:SetAsync(key(userId), data, { userId })
	end)
	if ok then
		return true
	end
	return false, tostring(err)
end

local writer = SettingsWriter.new({
	now = os.clock,
	delay = function(seconds: number, fn: () -> ())
		task.delay(seconds, fn)
	end,
	spawn = function(fn: () -> ())
		task.spawn(fn)
	end,
	save = save,
	warn = function(message: string)
		warn(message)
	end,
	interval = S.WriteInterval,
	leftRetries = S.LeftWriteRetries,
})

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
	local merged = SettingsSchema.merge(entry.slot.data, clean)
	if encode(merged) == encode(entry.slot.data) then
		return -- nothing valid in it (or no change): nothing to write
	end
	entry.slot.data = merged
	writer.changed(entry.slot)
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
	local kept = writer.find(player.UserId)
	if kept then
		writer.rejoin(kept)
		entries[player] = {
			slot = kept,
			loaded = true,
			pending = nil,
			windowStart = 0,
			windowCount = 0,
		}
		Net.SettingsState():FireClient(player, kept.data)
		return
	end
	local entry: Entry = {
		slot = writer.slot(player.UserId),
		loaded = false,
		pending = nil,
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
		entry.slot.data = data
		entry.pending = nil
		entry.loaded = true
		Net.SettingsState():FireClient(player, data)
		if changed then
			writer.changed(entry.slot)
		end
	end)
end

local function onPlayerRemoving(player: Player)
	local entry = entries[player]
	entries[player] = nil
	if entry then
		writer.leave(entry.slot) -- writes a pending change now, or when the write in flight ends (R-113)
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
		-- every dirty slot (left players' pending retries too) is written; writes already in flight finish and then
		-- write the latest copy if it changed meanwhile (R-113). Wait for all of them, at most CloseWaitTime s.
		writer.close()
		local deadline = os.clock() + S.CloseWaitTime
		while writer.inFlight() > 0 and os.clock() < deadline do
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
					return entry.slot.data
				end
			end
			return nil
		end
		debug.Parent = folder
	end
end

return SettingsService
