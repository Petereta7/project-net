--!strict
-- TuneList (T-031): the live tuning allowlist is consistent with Config.

local Config = require("../src/shared/Config")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local function configValue(path: string): any
	local node: any = Config
	for part in string.gmatch(path, "[^%.]+") do
		if type(node) ~= "table" then
			return nil
		end
		node = node[part]
	end
	return node
end

return function(test)
	test("every path is a Config number inside its range, step > 0, no duplicates", function()
		local seen: { [string]: boolean } = {}
		expect.truthy(#TuneList.Entries > 40, "entries present")
		for _, e in TuneList.Entries do
			local v = configValue(e.path)
			expect.equal(type(v), "number", `{e.path} is a Config number`)
			expect.truthy(e.min <= v and v <= e.max, `{e.path} default {v} in [{e.min}, {e.max}]`)
			expect.truthy(e.step > 0, `{e.path} step`)
			expect.truthy(e.min < e.max, `{e.path} range`)
			expect.truthy(not seen[e.path], `{e.path} duplicate`)
			expect.truthy(table.find(TuneList.Groups, e.group) ~= nil, `{e.path} group {e.group}`)
			seen[e.path] = true
		end
	end)

	test("pairs refer to listed paths with low default <= high default", function()
		for _, p in TuneList.Pairs do
			local lo, hi = TuneList.defaultOf(p.low), TuneList.defaultOf(p.high)
			expect.truthy(lo ~= nil and hi ~= nil, p.low)
			expect.truthy((lo :: number) <= (hi :: number), p.low)
		end
	end)

	test("spec ranges: BallFeel 0.3-3 / 0-2, MaxSpeed step 5", function()
		for _, e in TuneList.Entries do
			if string.match(e.path, "GravityScale$") then
				expect.equal(e.min, 0.3)
				expect.equal(e.max, 3)
			elseif string.match(e.path, "^BallFeel%..*Drag$") then
				expect.equal(e.min, 0)
				expect.equal(e.max, 2)
			elseif e.path == "Spike.MaxSpeed" then
				expect.equal(e.step, 5)
				expect.equal(e.min, 35)
				expect.equal(e.max, 420)
			end
		end
	end)

	test("T-038: every timing path present, FloatSpeedWindow gone, float labels", function()
		local byPath: { [string]: any } = {}
		for _, e in TuneList.Entries do
			byPath[e.path] = e
		end
		for _, path in
			{
				"Jump.FloatTime",
				"Jump.FloatGravityCut",
				"Anim.BlendIn", -- T-044 (replaces the placeholder *.PoseDuration)
				"Anim.BlendOut",
				"Anim.OneShots.Receive.Duration",
				"Anim.OneShots.Set.Duration",
				"Anim.OneShots.Spike.Duration",
				"Dive.Duration",
				"Dive.Recovery",
				"Dive.LandBuffer",
				"Dive.HitWindowAfter",
				"Stamina.RegenDelay",
				"Stamina.RegenPerSecond",
				"Stamina.RechargePerSecond",
				"Stamina.SprintCostPerSecond",
				"Practice.Interval",
				"Practice.StartDelay",
				"Practice.ReceiveFlightTime",
				"Practice.SetFlightTime",
				"Zone.Duration",
				"HUD.GhostTime",
				"HUD.ChargeLinger",
				"HUD.WeakFlashTime",
			}
		do
			expect.truthy(byPath[path] ~= nil, `{path} listed`)
		end
		expect.truthy(byPath["Jump.FloatSpeedWindow"] == nil, "FloatSpeedWindow gone")
		expect.equal((Config.Jump :: any).FloatSpeedWindow, nil)
		expect.equal(byPath["Jump.FloatTime"].label, "Float time (s)")
		expect.equal(byPath["Jump.FloatTime"].min, 0)
		expect.equal(byPath["Jump.FloatTime"].max, 0.6)
		expect.equal(byPath["Jump.FloatTime"].step, 0.01)
		expect.equal(byPath["Jump.FloatGravityCut"].label, "Float strength")
		expect.equal(byPath["Stamina.Max"], nil)
	end)
end
