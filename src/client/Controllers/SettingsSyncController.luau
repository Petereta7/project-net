--!strict
-- SettingsSyncController (T-041): keeps ClientSettings and the server's saved copy in step.
--
-- * Net.SettingsState (server -> this client, once after join): the saved settings. Re-checked with
--   SettingsSchema.sanitize, then ClientSettings.applySaved (fires Changed, not Edited, so it is not sent back).
-- * ClientSettings.Edited (a player change: menu, Ctrl shift-lock toggle, ...): restarts a Config.Settings.SaveDebounce
--   timer; when it runs out, Net.SettingsSave(ClientSettings.export()) sends everything. The server validates,
--   rate-limits and writes (SettingsService).

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local SettingsSchema = require(ReplicatedStorage.Shared.SettingsSchema)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

local SettingsSyncController = {}

local serial = 0

local function encode(value: any): string
	return HttpService:JSONEncode(value)
end

local function scheduleSave()
	serial += 1
	local mine = serial
	task.delay(Config.Settings.SaveDebounce, function()
		if serial == mine then
			Net.SettingsSave():FireServer(ClientSettings.export())
		end
	end)
end

function SettingsSyncController:Init() end

function SettingsSyncController:Start()
	Net.SettingsState().OnClientEvent:Connect(function(payload: unknown)
		local clean = SettingsSchema.sanitize(payload, encode)
		if clean then
			ClientSettings.applySaved(clean)
		end
	end)
	ClientSettings.Edited:Connect(scheduleSave)
end

return SettingsSyncController
