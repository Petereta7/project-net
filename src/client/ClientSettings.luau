--!strict
-- ClientSettings (T-039): this player's client-side settings (in memory; T-041 adds saving + the settings menu).
-- Defaults come from Config.Settings.Defaults; the store itself is shared/SettingsStore (tested in Lune).
-- Readers call ClientSettings.get(key) at use time and may listen to ClientSettings.Changed(key, value).
--
--     local ClientSettings = require(script.Parent.Parent.ClientSettings) -- from a Controller
--     if ClientSettings.get("ShiftLock") then ... end
--     ClientSettings.set("ShiftLock", false)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local SettingsStore = require(ReplicatedStorage.Shared.SettingsStore)

local store = SettingsStore.new(Config.Settings.Defaults)

local ClientSettings = {}

ClientSettings.Changed = store.Changed

function ClientSettings.get(key: string): any
	return store:get(key)
end

function ClientSettings.set(key: string, value: any)
	store:set(key, value)
end

return ClientSettings
