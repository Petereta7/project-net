--!strict
-- SettingsStore (T-039): pure key/value store behind client/ClientSettings, so it can be tested in Lune.
--
--     local store = SettingsStore.new(Config.Settings.Defaults)
--     store:get("ShiftLock") --> true (the default until set)
--     store.Changed:Connect(function(key, value) ... end)
--     store:set("ShiftLock", false) -- fires Changed("ShiftLock", false); setting the same value again fires nothing
--
-- Only keys present in the defaults exist; get / set on any other key errors (catches typos). A value must keep the
-- default's type. T-041 adds saving + the settings menu on top of this.

local Signal = require("./Signal")

export type Store = {
	Changed: Signal.Signal<string, any>,
	get: (self: Store, key: string) -> any,
	set: (self: Store, key: string, value: any) -> (),
	reset: (self: Store) -> (),
}

local SettingsStore = {}

function SettingsStore.new(defaults: { [string]: any }): Store
	local values: { [string]: any } = table.clone(defaults)
	local store = {} :: Store
	store.Changed = Signal.new() :: Signal.Signal<string, any>

	local function check(key: string)
		if defaults[key] == nil then
			error(`unknown setting "{key}"`, 3)
		end
	end

	function store.get(_self: Store, key: string): any
		check(key)
		return values[key]
	end

	function store.set(_self: Store, key: string, value: any)
		check(key)
		if typeof(value) ~= typeof(defaults[key]) then
			error(`setting "{key}" must be a {typeof(defaults[key])}, got {typeof(value)}`, 2)
		end
		if values[key] == value then
			return
		end
		values[key] = value
		store.Changed:Fire(key, value)
	end

	function store.reset(self: Store)
		for key, value in defaults do
			self:set(key, value)
		end
	end

	return store
end

return SettingsStore
