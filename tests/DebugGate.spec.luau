--!strict
-- T-114 part 2: src/server/DebugGate, the one rule for when the NetDebug bridges exist (Studio, or an engine-test task).

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local DebugGate = require("../src/server/DebugGate")
local expect = require("./expect")

local function strip(src: string): string
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

-- DebugGate.luau loaded with a fake `game` / `workspace`, so a row can run `on()` itself (Lune has no engine globals).
-- `asked` collects the attribute names `on()` reads.
local function gateWith(studio: boolean, attrs: { [string]: unknown }, asked: { string }): typeof(DebugGate)
	local runService = {
		IsStudio = function(_self)
			return studio
		end,
	}
	local env = {
		game = {
			GetService = function(_self, name: string)
				assert(name == "RunService", `unexpected service {name}`)
				return runService
			end,
		},
		workspace = {
			GetAttribute = function(_self, name: string)
				table.insert(asked, name)
				return attrs[name]
			end,
		},
	}
	local chunk =
		luau.load(fs.readFile("src/server/DebugGate.luau"), { debugName = "DebugGateEnv", environment = env })
	return chunk()
end

return function(test)
	test("rule: Studio, or the engine attribute is exactly true", function()
		expect.equal(DebugGate.allowed(true, nil), true)
		expect.equal(DebugGate.allowed(false, true), true)
		expect.equal(DebugGate.allowed(false, nil), false)
		expect.equal(DebugGate.allowed(false, "true"), false)
		expect.equal(DebugGate.allowed(false, 1), false)
		expect.equal(DebugGate.allowed(false, false), false)
		expect.equal(DebugGate.ENGINE_ATTRIBUTE, "NetEngineTest")
	end)

	test(
		"source: every NetDebug bridge is gated; only DebugGate reads the attribute; nothing in src sets it",
		function()
			local dir = "src/server/Services"
			for _, name in fs.readDir(dir) do
				local src = strip(fs.readFile(`{dir}/{name}`))
				if string.find(src, 'Instance.new("BindableFunction")', 1, true) then
					expect.truthy(
						string.find(src, "DebugGate.on()", 1, true)
							or string.find(src, "RunService:IsStudio()", 1, true),
						`{name}: a debug bridge outside a gate`
					)
				end
				expect.truthy(
					string.find(src, "NetEngineTest", 1, true) == nil,
					`{name}: reads the attribute itself`
				)
			end
			-- the engine-gated services (the scenarios use these bridges): through DebugGate, not a copy of the rule
			for _, name in { "BotService", "BallService", "TuneService", "RecorderService" } do
				local src = strip(fs.readFile(`{dir}/{name}.luau`))
				expect.truthy(string.find(src, "DebugGate.on()", 1, true), `{name} uses DebugGate`)
			end
			local function walk(path: string)
				for _, name in fs.readDir(path) do
					local p = `{path}/{name}`
					if fs.isDir(p) then
						walk(p)
					elseif string.sub(name, -5) == ".luau" then
						local src = strip(fs.readFile(p))
						expect.truthy(
							string.find(src, "SetAttribute(DebugGate.ENGINE_ATTRIBUTE", 1, true) == nil
								and string.find(src, 'SetAttribute("NetEngineTest"', 1, true) == nil,
							`{p} sets the engine attribute`
						)
					end
				end
			end
			walk("src")
			-- the recorder records in an engine task too (scenario parity reads its log)
			local rec = strip(fs.readFile(`{dir}/RecorderService.luau`))
			expect.truthy(
				string.find(rec, "RecordMatches == true and DebugGate.on()", 1, true),
				"recorder gate"
			)
		end
	)

	-- Mutation rows (STANDBY, Coder C, Dec 5): a 13-mutant sweep over src/server/DebugGate.luau, run against this spec,
	-- left 7 survivors, all in `on()` (no row ran it: `return true` there would open every NetDebug bridge on a live
	-- server). The row below kills 4 (on() always true, IsStudio() replaced by true / negated, the attribute read replaced
	-- by true). The other 3 are equivalent (no result differs):
	-- * on() reading the literal "NetEngineTest" instead of ENGINE_ATTRIBUTE: the same name (row 1 pins it);
	-- * allowed's `isStudio == true` -> `isStudio`: isStudio is a boolean (IsStudio() returns one);
	-- * on() passing (attribute == true, IsStudio()) swapped: allowed is an `or` of the two `== true` tests.
	test(
		"mutation: on() is Studio or the engine attribute exactly true, read from the live engine",
		function()
			local values: { unknown } = { true, "true", 1, false, 0 }
			for _, studio in { true, false } do
				for i = 0, #values do
					local attr = values[i] -- i = 0: attribute not set (nil)
					local asked = {}
					local gate = gateWith(studio, { NetEngineTest = attr, NetEngineTest2 = true }, asked)
					local want = studio or attr == true
					expect.equal(gate.on(), want, `studio {studio}, attribute {tostring(attr)}`)
					if not studio then
						expect.equal(asked[1], "NetEngineTest", "reads the engine attribute")
					end
				end
			end
			-- a live server (not Studio, no attribute) never has the bridges
			expect.equal(gateWith(false, {}, {}).on(), false)
		end
	)
end
