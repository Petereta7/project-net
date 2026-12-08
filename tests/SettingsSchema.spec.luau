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

	test(
		"T-189 C: an old save's CameraKick loads as Screen effects 100 / 0 %, never over a saved ScreenEffects",
		function()
			local on = SettingsSchema.sanitize({ CameraKick = true }, encode) :: any
			expect.equal(on.ScreenEffects, 100, "kick on -> 100 %")
			expect.equal(on.CameraKick, nil, "the old key is dropped")
			local off = SettingsSchema.sanitize({ CameraKick = false }, encode) :: any
			expect.equal(off.ScreenEffects, 0, "kick off -> 0 %")
			local both = SettingsSchema.sanitize({ CameraKick = false, ScreenEffects = 40 }, encode) :: any
			expect.equal(both.ScreenEffects, 40, "a saved ScreenEffects wins")
			local junk = SettingsSchema.sanitize({ CameraKick = "no" }, encode) :: any
			expect.equal(junk.ScreenEffects, nil, "a non-boolean CameraKick is ignored")
			local clamped = SettingsSchema.sanitize({ ScreenEffects = 400, CrowdVolume = -1 }, encode) :: any
			expect.equal(clamped.ScreenEffects, 100, "clamped to 100 %")
			expect.equal(clamped.CrowdVolume, 0, "volume clamped")
			expect.equal(
				(SettingsSchema.sanitize({ ReduceFlashing = 1 }, encode) :: any).ReduceFlashing,
				nil,
				"type checked"
			)
		end
	)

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

	test(
		"rebind with Menu's key swaps too; T-118 P is free; no conflict -> no swap; same key -> nothing",
		function()
			local after, other = SettingsSchema.rebind(SettingsSchema.defaultBindings(), "Jump", "M")
			expect.equal(other, "Menu")
			expect.equal(after.Menu[1], "Space")
			local p, noneP = SettingsSchema.rebind(SettingsSchema.defaultBindings(), "Jump", "P")
			expect.equal(noneP, nil, "T-118: P (was tuning) is bound to nothing")
			expect.equal(p.Jump[1], "P")
			local free, none = SettingsSchema.rebind(SettingsSchema.defaultBindings(), "Jump", "E")
			expect.equal(none, nil)
			expect.equal(free.Jump[1], "E")
			local same, n2 = SettingsSchema.rebind(SettingsSchema.defaultBindings(), "Jump", "Space")
			expect.equal(n2, nil)
			expect.equal(same.Jump[1], "Space")
		end
	)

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
	test("R-014 joinMerge: edits made during the join load win per key, the loaded copy is kept", function()
		local loaded = { ShiftLock = false, Bindings = { Jump = { "E" } } }
		local pending = SettingsSchema.merge({}, { ShiftLock = true })
		local data, changed = SettingsSchema.joinMerge(loaded, pending, encode)
		expect.equal(data.ShiftLock, true)
		expect.equal(data.Bindings.Jump[1], "E")
		expect.equal(changed, true)
		expect.equal(loaded.ShiftLock, false, "input unchanged")
		-- two saves during the load, a binding edit merged action by action
		local p2 = SettingsSchema.merge(pending, { Bindings = { Dive = { "F" } } })
		local d2 = SettingsSchema.joinMerge(loaded, p2, encode)
		expect.equal(d2.Bindings.Jump[1], "E")
		expect.equal(d2.Bindings.Dive[1], "F")
		expect.equal(d2.ShiftLock, true)
		-- an edit equal to what's stored: nothing to write
		local _, same = SettingsSchema.joinMerge(loaded, { ShiftLock = false }, encode)
		expect.equal(same, false)
		-- no edits during the load
		local d3, c3 = SettingsSchema.joinMerge(loaded, nil, encode)
		expect.equal(c3, false)
		expect.equal(d3.Bindings.Jump[1], "E")
		expect.truthy(d3 ~= loaded, "a copy, not the loaded table")
	end)
	test("T-042: every new setting has its default, type and range", function()
		local d = Config.Settings.Defaults
		local r = Config.Settings.Ranges :: any
		expect.equal(d.MouseSensitivity, 1)
		expect.equal(r.MouseSensitivity.min, 0.2)
		expect.equal(r.MouseSensitivity.max, 3)
		expect.equal(r.MouseSensitivity.step, 0.05)
		expect.equal(d.InvertY, false)
		expect.equal(d.FieldOfView, 80) -- T-255 part C (was 70)
		expect.equal(r.FieldOfView.min, 50)
		expect.equal(r.FieldOfView.max, 110)
		expect.equal(d.StartZoom, 12)
		expect.equal(d.StartZoom, Config.Camera.Distance)
		expect.equal(r.StartZoom.min, 6)
		expect.equal(r.StartZoom.max, 60)
		expect.equal(d.Shadows, true)
		expect.equal(d.PostEffects, true)
		expect.equal(d.BallShadow, Config.Ball.ShowShadow)
		expect.equal(d.LandingMarker, Config.Ball.ShowLandingMarker)
		expect.equal(d.HitboxVisuals, Config.Debug.ShowHitboxes)
		expect.equal(d.TouchReadout, Config.Debug.ShowTouchReadout)
		expect.equal(d.FpsCounter, false)
		for key, range in r do
			expect.equal(type(d[key]), "number", key)
			expect.truthy(d[key] >= range.min and d[key] <= range.max, `{key} default in range`)
		end
		-- clamped through the real schema; booleans typed
		local clean = SettingsSchema.sanitize({
			MouseSensitivity = 9,
			FieldOfView = 10,
			StartZoom = 30,
			InvertY = "yes",
			Shadows = false,
			FpsCounter = 1,
		}, encode)
		assert(clean)
		expect.equal(clean.MouseSensitivity, 3)
		expect.equal(clean.FieldOfView, 50)
		expect.equal(clean.StartZoom, 30)
		expect.equal(clean.InvertY, nil)
		expect.equal(clean.Shadows, false)
		expect.equal(clean.FpsCounter, nil)
	end)

	test("T-042: snap clamps and rounds to the slider step", function()
		local sens = (Config.Settings.Ranges :: any).MouseSensitivity
		expect.equal(SettingsSchema.snap(1.0512, sens), 1.05)
		expect.equal(SettingsSchema.snap(1.074, sens), 1.05)
		expect.equal(SettingsSchema.snap(1.076, sens), 1.1)
		expect.equal(SettingsSchema.snap(0, sens), 0.2)
		expect.equal(SettingsSchema.snap(99, sens), 3)
		local fov = (Config.Settings.Ranges :: any).FieldOfView
		expect.equal(SettingsSchema.snap(89.6, fov), 90)
		expect.equal(SettingsSchema.snap(5, { min = 0, max = 10 }), 5, "no step: clamp only")
	end)
	-- Mutation rows (STANDBY, Coder C, Dec 5): a 65-mutant sweep over src/shared/SettingsSchema.luau, run against this spec,
	-- left 32 survivors. The 6 rows below kill 27 (each mutant survived before the rows and fails them now). The other 5 are
	-- equivalent (no result differs):
	-- * isInputName without `type(name) == "string"`: a non-string key reads nil from both sets (NaN included);
	-- * sanitizeBindings' `break` -> `continue`: every name after the cap is past it too;
	-- * sanitize without `type(key) ~= "string"`: a non-string key has no default, so the next test drops it;
	-- * sanitize without `default == nil`: a present value is never of type "nil", so the type test drops it;
	-- * rebind without `previous ~= name`: when previous == name, `other` holds name, so `table.find(list, previous)` is
	--   truthy and the same branch (remove) runs;
	test(
		"mutation: the allowlist refuses Escape / W A S D / Slash / Super, keeps every other letter, digit and mouse button; every labelled action is one Controls row",
		function()
			for _, refused in
				{ "Escape", "W", "A", "S", "D", "Slash", "LeftSuper", "RightSuper", "Unknown", "Menu", "" }
			do
				expect.equal(SettingsSchema.isInputName(refused), false, refused)
			end
			for _, letter in string.split("BCEFGHIJKLMNOPQRTUVXYZ", "") do
				expect.truthy(SettingsSchema.isInputName(letter), letter)
			end
			for _, digit in { "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" } do
				expect.truthy(SettingsSchema.isInputName(digit), digit)
				expect.truthy(SettingsSchema.isInputName(`Keypad{digit}`), `Keypad{digit}`)
			end
			for _, mouse in { "MouseButton1", "MouseButton2", "MouseButton3" } do
				expect.truthy(SettingsSchema.isInputName(mouse), mouse)
				expect.truthy(SettingsSchema.isMouseName(mouse), mouse)
			end
			expect.equal(SettingsSchema.isMouseName("E"), false)
			expect.equal(SettingsSchema.isMouseName("Space"), false)
			local seen = {}
			for _, action in SettingsSchema.ControlsRows do
				expect.equal(seen[action], nil, `{action} listed once`)
				seen[action] = true
			end
			for action in Actions.Labels do
				expect.truthy(seen[action], `{action} has a Controls row`)
			end
		end
	)

	test(
		"mutation: snap clamps without a step, ignores a step of 0, trims float noise and never rounds past max",
		function()
			expect.equal(SettingsSchema.snap(15, { min = 0, max = 10 }), 10)
			expect.equal(SettingsSchema.snap(-3, { min = 0, max = 10 }), 0)
			expect.equal(SettingsSchema.snap(1.5, { min = 0, max = 3, step = 0 }), 1.5, "step 0: clamp only")
			local sens = (Config.Settings.Ranges :: any).MouseSensitivity
			-- 0.2 + 2 * 0.05 is 0.30000000000000004 in doubles; the trim makes it 0.3
			expect.equal(SettingsSchema.snap(0.31, sens), 0.3)
			expect.equal(SettingsSchema.snap(1.16, sens), 1.15)
			-- max isn't on the step grid: 1 rounds up to 3 * 0.4 = 1.2, then is clamped back to 1
			expect.equal(SettingsSchema.snap(1, { min = 0, max = 1, step = 0.4 }), 1)
		end
	)

	test(
		"mutation: defaults reads the given schema; mergeBindings copies, and drops Move / unknown actions",
		function()
			local d = SettingsSchema.defaults({ defaults = { Volume = 5 }, ranges = {} })
			expect.equal(d.Volume, 5)
			expect.equal(d.ShiftLock, nil, "not the default schema")
			expect.equal(d.Bindings.Jump[1], "Space")
			local saved = { Jump = { "E" }, Move = { "Up" }, Bogus = { "K" } }
			local merged = SettingsSchema.mergeBindings(saved :: any)
			expect.equal(merged.Bogus, nil)
			local defaultMove = SettingsSchema.defaultBindings().Move
			expect.equal(
				merged.Move and table.concat(merged.Move, ","),
				defaultMove and table.concat(defaultMove, ",")
			)
			expect.truthy(merged.Jump ~= saved.Jump, "a copy")
			merged.Jump[1] = "X"
			expect.equal(saved.Jump[1], "E", "saved unchanged")
		end
	)

	test(
		"mutation: rebind leaves the input untouched, binds an action that had nothing, and never duplicates a name",
		function()
			local before = SettingsSchema.defaultBindings()
			SettingsSchema.rebind(before, "Dive", "F")
			expect.equal(
				table.concat(before.SetForward, ","),
				"F",
				"the other action's list in the input is unchanged"
			)
			-- an action with no bindings yet takes the key; the old user is left with nothing to swap
			local fresh, other = SettingsSchema.rebind({ Jump = { "Space" } }, "Dive", "Space")
			expect.equal(other, "Jump")
			expect.equal(table.concat(fresh.Dive, ","), "Space")
			expect.equal(#fresh.Jump, 0)
			-- the other action already holds our previous key: it drops the taken key instead of holding ours twice
			local dup, other2 =
				SettingsSchema.rebind({ Jump = { "Space" }, Dive = { "E", "Space" } }, "Jump", "E")
			expect.equal(other2, "Dive")
			expect.equal(table.concat(dup.Dive, ","), "Space")
			expect.equal(table.concat(dup.Jump, ","), "E")
		end
	)

	test(
		"mutation: sanitize drops a non-table Bindings, duplicate names, -inf; a non-string encoding is refused; the size limit is inclusive",
		function()
			local clean = SettingsSchema.sanitize({ Bindings = "Space", ShiftLock = true }, encode) :: any
			expect.equal(clean.Bindings, nil)
			expect.equal(clean.ShiftLock, true)
			local dup = SettingsSchema.sanitize({ Bindings = { Jump = { "E", "E", "G" } } }, encode) :: any
			expect.equal(
				table.concat(dup.Bindings.Jump, ","),
				"E",
				"the cap counts entries, the duplicate is dropped"
			)
			local schema: SettingsSchema.Schema = { defaults = { Sensitivity = 1 }, ranges = {} }
			local neg = SettingsSchema.sanitize({ Sensitivity = -math.huge }, encode, schema) :: any
			expect.equal(neg.Sensitivity, nil, "-inf dropped")
			local _, why = SettingsSchema.sanitize({}, function(_: any): any
				return 5
			end)
			expect.equal(why, "not encodable")
			local limit = Config.Settings.MaxPayloadBytes
			local atLimit, whyAt = SettingsSchema.sanitize({ ShiftLock = true }, function(_: any): string
				return string.rep("x", limit)
			end)
			expect.equal(whyAt, nil)
			expect.equal((atLimit :: any).ShiftLock, true)
			local _, whyOver = SettingsSchema.sanitize({ ShiftLock = true }, function(_: any): string
				return string.rep("x", limit + 1)
			end)
			expect.equal(whyOver, "too large")
		end
	)

	test(
		"mutation: an old CameraKick needs a numeric ScreenEffects default; without a range it loads as 100 / 0",
		function()
			local none: SettingsSchema.Schema = { defaults = { ShiftLock = true }, ranges = {} }
			local a = SettingsSchema.sanitize({ CameraKick = true }, encode, none) :: any
			expect.equal(count(a), 0, "no ScreenEffects setting -> nothing added")
			local noRange: SettingsSchema.Schema = { defaults = { ScreenEffects = 50 }, ranges = {} }
			expect.equal(
				(SettingsSchema.sanitize({ CameraKick = true }, encode, noRange) :: any).ScreenEffects,
				100
			)
			expect.equal(
				(SettingsSchema.sanitize({ CameraKick = false }, encode, noRange) :: any).ScreenEffects,
				0
			)
		end
	)
end
