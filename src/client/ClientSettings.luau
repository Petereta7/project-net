--!strict
-- ClientSettings (T-039, T-041): this player's client-side settings. Defaults = SettingsSchema.defaults()
-- (Config.Settings.Defaults + Bindings from Actions.DefaultBindings, as input names); the store itself is
-- shared/SettingsStore (tested in Lune). Readers call ClientSettings.get(key) at use time and may listen to
-- ClientSettings.Changed(key, value).
--
--     local ClientSettings = require(script.Parent.Parent.ClientSettings) -- from a Controller
--     if ClientSettings.get("ShiftLock") then ... end
--     ClientSettings.set("ShiftLock", false)        -- a player edit: fires Changed and Edited (-> saved)
--     ClientSettings.applySaved(partial)            -- what the server loaded: fires Changed only (not re-saved)
--
-- Saving (SettingsSyncController): Edited -> debounced Net.SettingsSave(ClientSettings.export()).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SettingsSchema = require(ReplicatedStorage.Shared.SettingsSchema)
local SettingsStore = require(ReplicatedStorage.Shared.SettingsStore)
local Signal = require(ReplicatedStorage.Shared.Signal)

local defaults = SettingsSchema.defaults()
local store = SettingsStore.new(defaults)

local ClientSettings = {}

ClientSettings.Changed = store.Changed
ClientSettings.Edited = Signal.new() :: Signal.Signal<string, any>

function ClientSettings.get(key: string): any
	return store:get(key)
end

function ClientSettings.set(key: string, value: any)
	local before = store:get(key)
	store:set(key, value)
	if store:get(key) ~= before then
		ClientSettings.Edited:Fire(key, value)
	end
end

-- Bindings with every action filled in (saved over the defaults).
function ClientSettings.bindings(): SettingsSchema.Bindings
	return SettingsSchema.mergeBindings(store:get("Bindings"))
end

-- Applies an already-sanitized partial table from the server (no Edited, so it is not sent back).
function ClientSettings.applySaved(partial: { [string]: any })
	for key, value in partial do
		if key == "Bindings" then
			store:set("Bindings", SettingsSchema.mergeBindings(value))
		elseif defaults[key] ~= nil and typeof(value) == typeof(defaults[key]) then
			store:set(key, value)
		end
	end
end

-- Everything, for SettingsSave.
function ClientSettings.export(): { [string]: any }
	local out = {}
	for key in defaults do
		out[key] = store:get(key)
	end
	return out
end

return ClientSettings
