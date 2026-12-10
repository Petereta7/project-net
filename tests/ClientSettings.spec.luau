--!strict
-- T-039: ClientSettings store (shared/SettingsStore with Config.Settings.Defaults) + the ShiftLock action.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local Actions = require("../src/shared/Actions")
local Config = require("../src/shared/Config")
local SettingsSchema = require("../src/shared/SettingsSchema")
local SettingsStore = require("../src/shared/SettingsStore")
local HUDMath = require("../src/shared/HUDMath")
local Signal = require("../src/shared/Signal")
local expect = require("./expect")

-- src/client/ClientSettings.luau itself, loaded with a fake `game` and `require` (Lune has no engine globals; the three
-- modules it requires are the real shared ones). Every call gives a fresh module with its own store.
local function load(): any
	local modules: { [string]: any } =
		{ SettingsSchema = SettingsSchema, SettingsStore = SettingsStore, Signal = Signal }
	local env = {
		game = {
			GetService = function(_self, name: string)
				assert(name == "ReplicatedStorage", `unexpected service {name}`)
				return {
					Shared = {
						SettingsSchema = "SettingsSchema",
						SettingsStore = "SettingsStore",
						Signal = "Signal",
					},
				}
			end,
		},
		require = function(token: string)
			return assert(modules[token], `unexpected require {tostring(token)}`)
		end,
	}
	local chunk = luau.load(
		fs.readFile("src/client/ClientSettings.luau"),
		{ debugName = "ClientSettingsEnv", environment = env }
	)
	return chunk()
end

-- Two Bindings tables hold the same actions with the same input names in the same order.
local function sameBindings(actual: any, expected: any)
	local function flat(bindings: { [string]: { string } }): string
		local lines = {}
		for action, names in bindings do
			table.insert(lines, `{action}={table.concat(names, "+")}`)
		end
		table.sort(lines)
		return table.concat(lines, " ")
	end
	expect.equal(flat(actual), flat(expected))
end

-- Every Changed / Edited event of one loaded module, as "C key" / "E key" in firing order.
local function listen(cs: any): { string }
	local log: { string } = {}
	cs.Changed:Connect(function(key: string, value: any)
		expect.equal(cs.get(key), value, `Changed {key} carries the stored value`)
		table.insert(log, `C {key}`)
	end)
	cs.Edited:Connect(function(key: string, value: any)
		expect.equal(cs.get(key), value, `Edited {key} carries the stored value`)
		table.insert(log, `E {key}`)
	end)
	return log
end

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

	-- Mutation rows (STANDBY, Coder C, Dec 5): the rows above only run shared/SettingsStore; nothing loaded
	-- src/client/ClientSettings.luau, so every mutant of it survived. A 26-mutant sweep of that file against the four rows
	-- below: 24 killed (get, the store's defaults, set's Edited rule / order / payload, Changed and Edited being two
	-- signals, bindings(), applySaved's Bindings merge, type gate, no-Edited rule and loop, export). 2 are equivalent:
	-- * applySaved without `defaults[key] ~= nil`: an unknown key's default type is "nil", and no iterated value has it;
	-- * the store built from a clone of `defaults`: SettingsStore.new clones its values itself and never writes defaults.
	test("mutation: the module starts at SettingsSchema.defaults() and get reads the store", function()
		local cs = load()
		local defaults = SettingsSchema.defaults()
		local n = 0
		for key, value in defaults do
			n += 1
			if key == "Bindings" then
				sameBindings(cs.get(key), value)
			else
				expect.equal(cs.get(key), value, key)
			end
		end
		expect.truthy(n > 5, "the full schema, not an empty table")
		expect.throws(function()
			cs.get("Nope")
		end)
		-- two loads are two stores
		local other = load()
		cs.set("ShiftLock", false)
		expect.equal(other.get("ShiftLock"), true)
	end)

	test(
		"mutation: set fires Changed then Edited once per real change, nothing for the same value",
		function()
			local cs = load()
			local log = listen(cs)
			cs.set("ShiftLock", false)
			expect.equal(cs.get("ShiftLock"), false)
			cs.set("ShiftLock", false) -- the same value: not saved again
			expect.equal(table.concat(log, ","), "C ShiftLock,E ShiftLock")
			cs.set("StartZoom", cs.get("StartZoom") + 1)
			cs.set("ShiftLock", true)
			expect.equal(
				table.concat(log, ","),
				"C ShiftLock,E ShiftLock,C StartZoom,E StartZoom,C ShiftLock,E ShiftLock"
			)
			-- a bad edit errors (the store's type check) and fires nothing
			expect.throws(function()
				cs.set("ShiftLock", 1)
			end)
			expect.throws(function()
				cs.set("Nope", 1)
			end)
			expect.equal(#log, 6)
		end
	)

	test(
		"mutation: applySaved applies the server's values without Edited, and skips unknown keys and wrong types",
		function()
			local cs = load()
			local log = listen(cs)
			local zoom = cs.get("StartZoom") + 2
			cs.applySaved({ ShiftLock = false, StartZoom = zoom })
			expect.equal(cs.get("ShiftLock"), false)
			expect.equal(cs.get("StartZoom"), zoom)
			table.sort(log)
			expect.equal(table.concat(log, ","), "C ShiftLock,C StartZoom") -- Changed only: not sent back to the server
			-- an unknown key or a wrong type is skipped, without an error (the store alone would throw), and the rest applies
			cs.applySaved({
				Nope = 1,
				ShiftLock = "yes",
				StartZoom = false,
				TouchReadout = not cs.get("TouchReadout"),
			})
			expect.equal(cs.get("ShiftLock"), false)
			expect.equal(cs.get("StartZoom"), zoom)
			expect.equal(cs.get("TouchReadout"), not SettingsSchema.defaults().TouchReadout)
			expect.equal(#log, 3)
			expect.equal(log[3], "C TouchReadout")
		end
	)

	test(
		"mutation: saved Bindings land over the defaults; bindings() fills every action; export is every key",
		function()
			local cs = load()
			local log = listen(cs)
			local defaults = SettingsSchema.defaultBindings()
			sameBindings(cs.bindings(), defaults)
			-- the server sends only the actions the player changed
			cs.applySaved({ Bindings = { ShiftLock = { "LeftAlt" } } })
			expect.equal(table.concat(log, ","), "C Bindings")
			local want = SettingsSchema.defaultBindings()
			want.ShiftLock = { "LeftAlt" }
			sameBindings(cs.get("Bindings"), want) -- the store holds the merged table, not the partial one
			sameBindings(cs.bindings(), want)
			-- a player edit that stores a partial table: bindings() still has every action
			cs.set("Bindings", { ShiftLock = { "RightAlt" } })
			want.ShiftLock = { "RightAlt" }
			sameBindings(cs.bindings(), want)
			expect.equal(log[#log], "E Bindings")
			-- export: every default key at its current value, nothing else
			cs.set("StartZoom", cs.get("StartZoom") + 1)
			local out = cs.export()
			local n = 0
			for key in SettingsSchema.defaults() do
				n += 1
				expect.equal(out[key], cs.get(key), `export {key}`)
			end
			local m = 0
			for _ in out do
				m += 1
			end
			expect.equal(m, n)
		end
	)

	test(
		"T-221: the hitbox button flips HitboxVisuals itself, the M menu row and the drawing read the same value",
		function()
			local cs = load()
			local log = listen(cs)
			local start = cs.get("HitboxVisuals")
			expect.equal(start, Config.Debug.ShowHitboxes)
			HUDMath.toggleHitboxes(cs)
			expect.equal(cs.get("HitboxVisuals"), not start, "one press flips it")
			expect.equal(
				table.concat(log, ","),
				"C HitboxVisuals,E HitboxVisuals",
				"a player edit: Changed + Edited (saved)"
			)
			HUDMath.toggleHitboxes(cs)
			expect.equal(cs.get("HitboxVisuals"), start, "a second press flips it back")
			expect.equal(cs.export().HitboxVisuals, start, "SettingsSave carries it")
			-- the same key everywhere: the M menu's Graphics row, the drawing's gate and the button's press handler
			local menu = fs.readFile("src/client/Controllers/SettingsMenuController.luau")
			expect.truthy(
				string.find(menu, 'toggleRow(graphics, 5, "Hitbox visuals", "HitboxVisuals")', 1, true) ~= nil,
				"the M menu row"
			)
			local viz = fs.readFile("src/client/Controllers/HitboxVisualizer.luau")
			expect.truthy(
				string.find(viz, 'ClientSettings.get("HitboxVisuals")', 1, true) ~= nil,
				"the drawing's gate"
			)
			local button = fs.readFile("src/client/Controllers/HitboxButtonController.luau")
			expect.truthy(
				string.find(
					button,
					"button%.Activated:Connect%(function%(%)%s+HUDMath%.toggleHitboxes%(ClientSettings%)"
				) ~= nil,
				"the button's press"
			)
			expect.equal(
				string.find(button, "ClientSettings.set(", 1, true),
				nil,
				"the button writes no setting of its own"
			)
			expect.truthy(
				string.find(button, "ClientSettings.get(HUDMath.HITBOX_SETTING)", 1, true) ~= nil,
				"its label reads the same key"
			)
		end
	)
	test(
		"every ClientSettings.get literal in src names a Config.Settings.Defaults key (R-246 rows: FxKitHost read an undefined ReduceMotion and threw inside the own-spike prediction)",
		function()
			local defaults = Config.Settings.Defaults :: { [string]: any }
			local seen = 0
			local function scan(dir: string)
				for _, name in fs.readDir(dir) do
					local path = `{dir}/{name}`
					if fs.isDir(path) then
						scan(path)
					elseif string.sub(name, -5) == ".luau" then
						local src = fs.readFile(path)
						for key in string.gmatch(src, 'ClientSettings%.get%("([%w_]+)"%)') do
							seen += 1
							expect.truthy(
								defaults[key] ~= nil,
								`{path}: ClientSettings.get("{key}") is not a setting`
							)
						end
					end
				end
			end
			scan("src")
			expect.truthy(seen >= 10, `scanned {seen} reads`)
			-- mutation: the scan flags a key that isn't a default
			expect.equal(defaults.NoSuchSettingKey, nil)
			expect.truthy(
				string.match('ClientSettings.get("ReduceMotion")', 'ClientSettings%.get%("([%w_]+)"%)')
					== "ReduceMotion"
			)
		end
	)
end
