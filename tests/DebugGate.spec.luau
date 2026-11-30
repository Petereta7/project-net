--!strict
-- T-114 part 2: src/server/DebugGate, the one rule for when the NetDebug bridges exist (Studio, or an engine-test task).

local fs = require("@lune/fs")
local DebugGate = require("../src/server/DebugGate")
local expect = require("./expect")

local function strip(src: string): string
	return (string.gsub(src, "%-%-[^\n]*", ""))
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
end
