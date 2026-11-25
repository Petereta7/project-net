--!strict
-- T-039: ClientSettings store (shared/SettingsStore with Config.Settings.Defaults) + the ShiftLock action.

local Actions = require("../src/shared/Actions")
local Config = require("../src/shared/Config")
local SettingsStore = require("../src/shared/SettingsStore")
local expect = require("./expect")

return function(test)
	test("defaults: ShiftLock starts on", function()
		local store = SettingsStore.new(Config.Settings.Defaults)
		expect.equal(store:get("ShiftLock"), true)
	end)

	test("set changes get and fires Changed once per real change", function()
		local store = SettingsStore.new(Config.Settings.Defaults)
		local log = {}
		store.Changed:Connect(function(key, value)
			table.insert(log, `{key}={value}`)
		end)
		store:set("ShiftLock", false)
		expect.equal(store:get("ShiftLock"), false)
		store:set("ShiftLock", false) -- same value: no event
		store:set("ShiftLock", true)
		expect.equal(table.concat(log, ","), "ShiftLock=false,ShiftLock=true")
	end)

	test("reset restores the defaults; stores are independent", function()
		local a = SettingsStore.new(Config.Settings.Defaults)
		local b = SettingsStore.new(Config.Settings.Defaults)
		a:set("ShiftLock", false)
		expect.equal(b:get("ShiftLock"), true)
		a:reset()
		expect.equal(a:get("ShiftLock"), true)
	end)

	test("unknown keys and wrong types error", function()
		local store = SettingsStore.new(Config.Settings.Defaults)
		expect.throws(function()
			store:get("Nope")
		end)
		expect.throws(function()
			store:set("Nope", 1)
		end)
		expect.throws(function()
			store:set("ShiftLock", 1)
		end)
	end)

	test("Actions: ShiftLock listed, bound to LeftControl, labelled", function()
		expect.truthy(table.find(Actions.List, "ShiftLock"), "in Actions.List")
		local bindings = Actions.DefaultBindings.ShiftLock
		expect.equal(#bindings, 1)
		expect.equal(bindings[1], Enum.KeyCode.LeftControl)
		expect.equal(Actions.Labels.ShiftLock, "Shift lock")
	end)
end
