--!strict
-- Tune (T-031): live tuning overrides over Config defaults (allowlist TuneList). Every test starts from resetAll().

local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local function entry(path: string): TuneList.Entry
	for _, e in TuneList.Entries do
		if e.path == path then
			return e
		end
	end
	error(`no entry {path}`)
end

return function(test)
	test = require("./BallTime1")(test, {
		"builder reads Tune at use time: MaxSpeed 100 -> charge-1 spike speed 100 before drag",
	})
	test("get returns the Config default with no overrides", function()
		Tune.resetAll()
		expect.equal(Tune.get("Spike.MaxSpeed"), 194.13) -- T-226 (was 140)
		expect.equal(Tune.get("Spike.MaxSpeed"), Config.Spike.MaxSpeed)
		expect.equal(Tune.get("BallFeel.Spike.Spin"), -0.0409) -- T-226 (was 0.45; T-155 was BallFeel.Set.GravityScale 0.82)
	end)

	test("get on an unlisted path errors", function()
		Tune.resetAll()
		expect.throws(function()
			Tune.get("Stamina.Max")
		end)
	end)

	test("set stores and get returns the override", function()
		Tune.resetAll()
		local ok, stored = Tune.set("Spike.MaxSpeed", 120)
		expect.equal(ok, true)
		expect.equal(stored, 120)
		expect.equal(Tune.get("Spike.MaxSpeed"), 120)
	end)

	test("set clamps to the entry max", function()
		Tune.resetAll()
		local ok, stored = Tune.set("Spike.MaxSpeed", 1000)
		expect.equal(ok, true)
		expect.equal(stored, entry("Spike.MaxSpeed").max)
		expect.equal(Tune.get("Spike.MaxSpeed"), entry("Spike.MaxSpeed").max)
	end)

	test("pair rule: a value pushed past its partner clamps to it", function()
		Tune.resetAll()
		Tune.set("Spike.MaxSpeed", 120)
		local ok, stored = Tune.set("Spike.MinSpeed", 130)
		expect.equal(ok, true)
		expect.equal(stored, 120)
		expect.equal(Tune.get("Spike.MinSpeed"), 120)
		local _, maxStored = Tune.set("Spike.MaxSpeed", 50)
		expect.equal(maxStored, 120, "MaxSpeed stays >= MinSpeed")
		Tune.resetAll()
		local _, shortStored = Tune.set("Receive.ShortDistance", 24)
		expect.equal(shortStored, 24, "within LongDistance 26")
		local _, longStored = Tune.set("Receive.LongDistance", 10)
		expect.equal(longStored, 24, "LongDistance clamps up to ShortDistance")
	end)

	test("invalid sets are rejected and change nothing", function()
		Tune.resetAll()
		Tune.set("Spike.MaxSpeed", 120)
		local bad: { { any } } = {
			{ "Spike.MaxSpeed", 0 / 0 },
			{ "Spike.MaxSpeed", math.huge },
			{ "Spike.MaxSpeed", -math.huge },
			{ "Spike.MaxSpeed", "5" },
			{ "Spike.MaxSpeed", nil },
			{ "Spike.Nope", 5 },
			{ "Stamina.Max", 50 },
			{ 5, 5 },
		}
		for i, case in bad do
			local ok, stored = Tune.set(case[1], case[2])
			expect.equal(ok, false, `case {i} ok`)
			expect.equal(stored, nil, `case {i} stored`)
		end
		expect.equal(Tune.get("Spike.MaxSpeed"), 120, "unchanged")
		expect.equal(#Tune.exportLines(), 1, "no other overrides")
	end)

	test("reset and resetAll restore defaults", function()
		Tune.resetAll()
		Tune.set("Spike.MaxSpeed", 120)
		Tune.set("Set.TravelTime", 1.5)
		Tune.reset("Spike.MaxSpeed")
		expect.equal(Tune.get("Spike.MaxSpeed"), Config.Spike.MaxSpeed)
		expect.equal(Tune.get("Set.TravelTime"), 1.5)
		Tune.resetAll()
		expect.equal(Tune.get("Set.TravelTime"), 1.1)
		expect.equal(next(Tune.snapshot()), nil, "empty snapshot")
	end)

	test("snapshot -> applySnapshot round trip", function()
		Tune.resetAll()
		Tune.set("Spike.MaxSpeed", 120)
		Tune.set("BallFeel.Spike.Drag", 0.5)
		Tune.set("Spike.MinSpeed", 30)
		local snap = Tune.snapshot()
		Tune.resetAll()
		Tune.set("Set.TravelTime", 2)
		Tune.applySnapshot(snap)
		expect.equal(Tune.get("Spike.MaxSpeed"), 120)
		expect.equal(Tune.get("BallFeel.Spike.Drag"), 0.5)
		expect.equal(Tune.get("Spike.MinSpeed"), 30)
		expect.equal(Tune.get("Set.TravelTime"), 1.1, "applySnapshot starts from resetAll")
	end)

	test("applySnapshot: a pair moved together past its default partner lands as in the snapshot", function()
		Tune.resetAll()
		Tune.applySnapshot({ ["Spike.MinSpeed"] = 150, ["Spike.MaxSpeed"] = 160 })
		expect.equal(Tune.get("Spike.MinSpeed"), 150)
		expect.equal(Tune.get("Spike.MaxSpeed"), 160)
		Tune.applySnapshot({ ["Spike.MinSpeed"] = 30, ["Spike.MaxSpeed"] = 50 })
		expect.equal(Tune.get("Spike.MinSpeed"), 30)
		expect.equal(Tune.get("Spike.MaxSpeed"), 50)
		Tune.applySnapshot({ ["Spike.MaxSpeed"] = "x", ["Nope"] = 1 })
		expect.equal(next(Tune.snapshot()), nil, "junk entries ignored")
		Tune.applySnapshot("junk")
		expect.equal(next(Tune.snapshot()), nil, "non-table -> defaults")
	end)

	test("Changed fires once per change, not for no-ops", function()
		Tune.resetAll()
		local fired = 0
		local conn = Tune.Changed:Connect(function()
			fired += 1
		end)
		Tune.set("Spike.MaxSpeed", 120)
		Tune.set("Spike.MaxSpeed", 120)
		Tune.set("Spike.Nope", 1)
		expect.equal(fired, 1, "after set")
		Tune.applySnapshot({ ["Spike.MaxSpeed"] = 120, ["Set.TravelTime"] = 2 })
		expect.equal(fired, 2, "applySnapshot fires once")
		Tune.resetAll()
		Tune.resetAll()
		expect.equal(fired, 3, "resetAll fires only when something changed")
		conn:Disconnect()
	end)

	test("exportLines", function()
		Tune.resetAll()
		Tune.set("Spike.MaxSpeed", 120)
		Tune.set("BallFeel.Spike.Drag", 0.5)
		local lines = Tune.exportLines()
		expect.equal(#lines, 2)
		expect.equal(lines[1], "BallFeel.Spike.Drag = 0.5 -- was 0.2398") -- T-226 defaults
		expect.equal(lines[2], "Spike.MaxSpeed = 120 -- was 194.1") -- Tune.exportLines prints %.4g
		Tune.resetAll()
	end)

	test("exportReport: empty with no overrides", function()
		Tune.resetAll()
		expect.equal(#Tune.exportReport(), 0)
	end)

	test("exportReport: header + prefixed sorted lines", function()
		Tune.resetAll()
		Tune.set("Spike.MaxSpeed", 120)
		Tune.set("BallFeel.Spike.Drag", 0.5)
		local report = Tune.exportReport()
		expect.equal(#report, 3)
		expect.equal(
			report[1],
			'[NET] Tune export (session end): 2 override(s) — paste under "Feel-test notes" in coord/HUMAN.md to keep them'
		)
		expect.equal(report[2], "[NET] TUNE BallFeel.Spike.Drag = 0.5 -- was 0.2398")
		expect.equal(report[3], "[NET] TUNE Spike.MaxSpeed = 120 -- was 194.1") -- Tune.exportLines prints %.4g
		Tune.resetAll()
	end)

	test("canEdit (T-126: third argument = the owner bit)", function()
		expect.equal(Tune.canEdit(true, false, false), true)
		expect.equal(Tune.canEdit(false, false, true), false)
		expect.equal(Tune.canEdit(false, true, true), true)
		expect.equal(Tune.canEdit(false, true, false), false)
	end)

	test("builder reads Tune at use time: MaxSpeed 100 -> charge-1 spike speed 100 before drag", function()
		Tune.resetAll()
		Tune.set("Spike.MaxSpeed", 100)
		local old = Trajectory.new(Vector3.new(-3, 12, 0), Vector3.new(0, 5, 0), 0)
		local traj = TouchMath.buildSpike(old, 0.1, Vector3.new(1, -0.3, 0), 1, 1)
		expect.near(traj.v0.Magnitude, 100, 1e-4, "launch speed (Vector3 is float32)")
		expect.near(TouchMath.spikeSpeed(1), 100, 1e-9)
		Tune.resetAll()
		expect.near(TouchMath.spikeSpeed(1), Config.Spike.MaxSpeed, 1e-9, "default again")
	end)

	-- T-108: a scoped per-team override layer (MatchSim wraps each team's planner / driver calls in it).
	test(
		"withOverrides: get sees the layer inside fn only, over live overrides; returns fn's results",
		function()
			Tune.resetAll()
			Tune.set("Bot.ReadTemperature", 0.2)
			local inside, extra = Tune.withOverrides({ ["Bot.ReadTemperature"] = 0.4 }, function(a: number)
				return Tune.get("Bot.ReadTemperature"), a + Tune.get("Spike.MaxSpeed")
			end, 1)
			expect.equal(inside, 0.4)
			expect.equal(extra, 1 + Config.Spike.MaxSpeed)
			expect.equal(Tune.get("Bot.ReadTemperature"), 0.2, "live override back after the call")
			expect.equal(Tune.snapshot()["Bot.ReadTemperature"], 0.2, "the layer never reaches snapshot")
			Tune.resetAll()
		end
	)

	test("withOverrides: nested layers stack (inner wins) and unwind", function()
		Tune.resetAll()
		Tune.withOverrides({ ["Bot.ReadTemperature"] = 0.3, ["Bot.AimTemperature"] = 0.1 }, function()
			Tune.withOverrides({ ["Bot.ReadTemperature"] = 0.05 }, function()
				expect.equal(Tune.get("Bot.ReadTemperature"), 0.05)
				expect.equal(Tune.get("Bot.AimTemperature"), 0.1, "outer layer still visible")
			end)
			expect.equal(Tune.get("Bot.ReadTemperature"), 0.3)
		end)
		expect.equal(Tune.get("Bot.ReadTemperature"), Tune.default("Bot.ReadTemperature"))
	end)

	test("withOverrides: the layer is popped when fn errors, and the error is re-raised", function()
		Tune.resetAll()
		local ok, err = pcall(function()
			Tune.withOverrides({ ["Bot.ReadTemperature"] = 0.3 }, function()
				error("boom")
			end)
		end)
		expect.equal(ok, false)
		expect.truthy(string.find(tostring(err), "boom", 1, true) ~= nil, tostring(err))
		expect.equal(Tune.get("Bot.ReadTemperature"), Tune.default("Bot.ReadTemperature"))
	end)

	test(
		"withOverrides: refuses unlisted, non-finite, out-of-range, pair out of order; no Changed",
		function()
			Tune.resetAll()
			local fired = 0
			local conn = Tune.Changed:Connect(function()
				fired += 1
			end)
			local function refused(map: any, why: string)
				expect.throws(function()
					Tune.withOverrides(map, function() end)
				end, why)
			end
			refused({ ["Stamina.Max"] = 1 }, "unlisted")
			refused({ ["Bot.ReadTemperature"] = 0 / 0 }, "NaN")
			refused({ ["Bot.ReadTemperature"] = "0.1" }, "string")
			refused({ ["Bot.ReadTemperature"] = 0.51 }, "above max")
			refused({ ["Spike.MinSpeed"] = 139, ["Spike.MaxSpeed"] = 100 }, "pair low > high")
			Tune.withOverrides({ ["Bot.ReadTemperature"] = 0.3 }, function() end)
			expect.equal(fired, 0, "Changed fired")
			conn:Disconnect()
		end
	)
	-- R-159: a Config number that is not in TuneList (the first in sorted path order, found by walking Config).
	local function unlistedConfigPath(): (string, number)
		local found: { string } = {}
		local function walk(node: any, prefix: string, depth: number)
			if depth > 4 then
				return
			end
			for k, v in node do
				if type(k) ~= "string" then
					continue
				end
				local path = if prefix == "" then k else prefix .. "." .. k
				if type(v) == "number" and not Tune.isListed(path) and TuneList.defaultOf(path) == v then
					table.insert(found, path)
				elseif type(v) == "table" then
					walk(v, path, depth + 1)
				end
			end
		end
		walk(Config, "", 1)
		table.sort(found)
		assert(found[1], "no unlisted Config number")
		return found[1], TuneList.defaultOf(found[1]) :: number
	end

	test(
		"R-159: Tune.get on an unlisted path: lenient = Config value + one warning; strict = error",
		function()
			local path, value = unlistedConfigPath()
			local warnings: { string } = {}
			local ok, err = pcall(function()
				Tune.setStrict(false, function(line: string)
					table.insert(warnings, line)
				end)
				for _ = 1, 3 do
					expect.equal(Tune.get(path), value, `lenient {path} = Config`)
				end
				expect.equal(#warnings, 1, "exactly one warning over 3 calls")
				expect.equal(warnings[1], `[NET] Tune.get: {path} is not in TuneList (using Config)`)
				-- a typo (not a Config number) errors even when lenient
				expect.throws(function()
					Tune.get("Spike.NoSuchValueR159")
				end, "lenient typo errors")
				expect.throws(function()
					Tune.get("Spike")
				end, "lenient table path errors")
				expect.equal(#warnings, 1, "no warning for a typo")
				-- listed paths are unaffected
				local listed = TuneList.Entries[1].path
				expect.equal(Tune.get(listed), Tune.default(listed), "listed path unchanged")
			end)
			Tune.setStrict(true)
			if not ok then
				error(err, 0)
			end
			expect.throws(function()
				Tune.get(path)
			end, "strict unlisted errors")
			expect.throws(function()
				Tune.get("Spike.NoSuchValueR159")
			end, "strict typo errors")
		end
	)
end
