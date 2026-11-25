--!strict
-- T-041: SettingsSchema — saved settings validation, bindings allowlist, conflict swap.

local serde = require("@lune/serde")

local Actions = require("../src/shared/Actions")
local Config = require("../src/shared/Config")
local SettingsSchema = require("../src/shared/SettingsSchema")
local expect = require("./expect")

local function encode(value: any): string
	return serde.encode("json", value)
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

return function(test)
	test("defaults round-trip through sanitize unchanged", function()
		local defaults = SettingsSchema.defaults()
		local clean, why = SettingsSchema.sanitize(defaults, encode)
		expect.equal(why, nil)
		assert(clean)
		expect.equal(count(clean), count(defaults))
		expect.equal(clean.ShiftLock, Config.Settings.Defaults.ShiftLock)
		for action, names in defaults.Bindings do
			expect.equal(table.concat(clean.Bindings[action], ","), table.concat(names, ","), action)
		end
		-- every default binding is on the allowlist and maps back to the same Enum
		for action, list in Actions.DefaultBindings do
			for _, binding in list do
				local name = SettingsSchema.nameOf(binding)
				expect.truthy(SettingsSchema.isInputName(name), `{action}: {name} allowlisted`)
				expect.equal(SettingsSchema.toBinding(name), binding, action)
			end
		end
	end)

	test("every allowlisted name resolves to an Enum item", function()
		for _, name in SettingsSchema.KeyNames do
			expect.equal(SettingsSchema.toBinding(name), (Enum.KeyCode :: any)[name], name)
		end
		for _, name in SettingsSchema.MouseNames do
			expect.equal(SettingsSchema.toBinding(name), (Enum.UserInputType :: any)[name], name)
		end
	end)

	test("unknown keys dropped, wrong types dropped", function()
		local clean = SettingsSchema.sanitize({ ShiftLock = false, Nope = 1, [1] = true }, encode)
		assert(clean)
		expect.equal(clean.ShiftLock, false)
		expect.equal(clean.Nope, nil)
		expect.equal(count(clean), 1)
		local wrong = SettingsSchema.sanitize({ ShiftLock = "yes" }, encode)
		assert(wrong)
		expect.equal(wrong.ShiftLock, nil)
	end)

	test("bad binding names / actions dropped entry by entry", function()
		local clean = SettingsSchema.sanitize({
			Bindings = {
				Jump = { "E", "Escape", "LeftSuper", "Unknown", "NotAKey" },
				Dive = { "Escape" },
				Move = { "Up" },
				Bogus = { "K" },
				Sprint = "LeftShift",
				Zone = { "W" },
			},
		}, encode)
		assert(clean)
		expect.equal(table.concat(clean.Bindings.Jump, ","), "E")
		expect.equal(clean.Bindings.Dive, nil)
		expect.equal(clean.Bindings.Move, nil)
		expect.equal(clean.Bindings.Bogus, nil)
		expect.equal(clean.Bindings.Sprint, nil)
		expect.equal(clean.Bindings.Zone, nil, "W A S D are movement")
		local many = SettingsSchema.sanitize({ Bindings = { Jump = { "E", "G", "H" } } }, encode)
		assert(many)
		expect.equal(#many.Bindings.Jump, Config.Settings.MaxBindingsPerAction)
	end)

	test('"LeftControl" accepted for ShiftLock, mouse buttons accepted', function()
		local clean = SettingsSchema.sanitize(
			{ Bindings = { ShiftLock = { "LeftControl" }, PrimaryHit = { "MouseButton1" } } },
			encode
		)
		assert(clean)
		expect.equal(clean.Bindings.ShiftLock[1], "LeftControl")
		expect.equal(clean.Bindings.PrimaryHit[1], "MouseButton1")
	end)

	test("oversize / non-table / unencodable payloads rejected", function()
		local big = { ShiftLock = true, Filler = string.rep("x", 10 * 1024) }
		local clean, why = SettingsSchema.sanitize(big, encode)
		expect.equal(clean, nil)
		expect.equal(why, "too large")
		expect.equal(select(2, SettingsSchema.sanitize("hi", encode)), "not a table")
		expect.equal(select(2, SettingsSchema.sanitize(nil, encode)), "not a table")
		local failing = function(_: any): string
			error("cannot encode")
		end
		expect.equal(select(2, SettingsSchema.sanitize({}, failing)), "not encodable")
	end)

	test("numbers clamped to their range, non-finite dropped", function()
		local schema: SettingsSchema.Schema = {
			defaults = { Sensitivity = 1, Flag = true },
			ranges = { Sensitivity = { min = 0.2, max = 3 } },
		}
		local function sens(v: number): number?
			local clean = SettingsSchema.sanitize({ Sensitivity = v }, function()
				return "{}"
			end, schema)
			return (clean :: any).Sensitivity
		end
		expect.equal(sens(10), 3)
		expect.equal(sens(-5), 0.2)
		expect.equal(sens(1.5), 1.5)
		expect.equal(sens(math.huge), nil)
		expect.equal(sens(0 / 0), nil)
	end)

	test("swap: binding Dive to F (SetForward's key) gives SetForward Q", function()
		local before = SettingsSchema.defaultBindings()
		local after, other = SettingsSchema.rebind(before, "Dive", "F")
		expect.equal(other, "SetForward")
		expect.equal(table.concat(after.Dive, ","), "F")
		expect.equal(table.concat(after.SetForward, ","), "Q")
		expect.equal(before.Dive[1], "Q", "input table unchanged")
		expect.equal(SettingsSchema.userOf(after, "F", "Dive"), nil, "F used once")
	end)

	test("rebind with a dev binding swaps too; no conflict -> no swap; same key -> nothing", function()
		local after, other = SettingsSchema.rebind(SettingsSchema.defaultBindings(), "Jump", "P")
		expect.equal(other, "TuneMenu")
		expect.equal(after.TuneMenu[1], "Space")
		local free, none = SettingsSchema.rebind(SettingsSchema.defaultBindings(), "Jump", "E")
		expect.equal(none, nil)
		expect.equal(free.Jump[1], "E")
		local same, n2 = SettingsSchema.rebind(SettingsSchema.defaultBindings(), "Jump", "Space")
		expect.equal(n2, nil)
		expect.equal(same.Jump[1], "Space")
	end)

	test(
		"mergeBindings fills missing actions with defaults; Controls rows are labelled and bindable",
		function()
			local merged = SettingsSchema.mergeBindings({ Jump = { "E" } })
			expect.equal(merged.Jump[1], "E")
			expect.equal(merged.Dive[1], "Q")
			for _, action in SettingsSchema.ControlsRows do
				expect.truthy(Actions.Labels[action], `{action} has a label`)
				expect.truthy(SettingsSchema.isBindable(action), `{action} bindable`)
			end
			expect.equal(SettingsSchema.isBindable("Move"), false)
			expect.equal(SettingsSchema.displayName("LeftControl"), "L-Ctrl")
			expect.equal(SettingsSchema.displayName("MouseButton2"), "RMB")
			expect.equal(SettingsSchema.displayName("KeypadFour"), "Num 4")
			expect.equal(SettingsSchema.displayName("E"), "E")
		end
	)
	test("merge: clean values over the saved copy; an all-dropped payload changes nothing", function()
		local saved = { ShiftLock = true, Bindings = { Jump = { "E" }, Dive = { "F" } } }
		local junk = SettingsSchema.sanitize(
			{ ShiftLock = "yes", Nope = 1, Bindings = { Jump = { "Escape" }, Bogus = { "K" } } },
			encode
		)
		assert(junk)
		local same = SettingsSchema.merge(saved, junk)
		expect.equal(same.ShiftLock, true)
		expect.equal(same.Bindings.Jump[1], "E")
		expect.equal(same.Bindings.Dive[1], "F")
		local edit = SettingsSchema.sanitize({ ShiftLock = false, Bindings = { Jump = { "G" } } }, encode)
		assert(edit)
		local merged = SettingsSchema.merge(saved, edit)
		expect.equal(merged.ShiftLock, false)
		expect.equal(merged.Bindings.Jump[1], "G")
		expect.equal(merged.Bindings.Dive[1], "F")
		expect.equal(saved.Bindings.Jump[1], "E", "input unchanged")
		local fromEmpty = SettingsSchema.merge({}, junk)
		expect.equal(fromEmpty.Bindings, nil, "no empty Bindings table created")
	end)
end
