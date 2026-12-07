--!strict
-- TuneList (T-031): the live tuning allowlist is consistent with Config.

local Config = require("../src/shared/Config")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")
local fs = require("@lune/fs")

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

	test(
		"spec ranges: BallFeel Spin 0-2 (T-155; was GravityScale 0.3-3; Spike -0.5-2, T-226) / Drag 0-2, MaxSpeed step 5",
		function()
			for _, e in TuneList.Entries do
				if string.match(e.path, "Spin$") then
					expect.equal(e.min, if e.path == "BallFeel.Spike.Spin" then -0.5 else 0)
					expect.equal(e.max, 2)
				elseif string.match(e.path, "^BallFeel%..*Drag$") then
					expect.equal(e.min, 0)
					expect.equal(e.max, 2)
				elseif e.path == "Spike.MaxSpeed" then
					expect.equal(e.step, 5)
					expect.equal(e.min, Config.Spike.MaxSpeed * 0.25) -- T-226: 48.53 .. 582.39 (was 35 .. 420)
					expect.equal(e.max, Config.Spike.MaxSpeed * 3)
				end
			end
		end
	)

	test("T-038: every timing path present, FloatSpeedWindow gone, float labels", function()
		local byPath: { [string]: any } = {}
		for _, e in TuneList.Entries do
			byPath[e.path] = e
		end
		for _, path in
			{
				"Jump.FloatTime",
				"Jump.FloatGravityCut",
				"Jump.RunFloatGravityCut", -- T-241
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
		expect.equal(byPath["Jump.FloatTime"].max, 1.5) -- T-235: was 1.0 (default 1.085)
		expect.equal(byPath["Jump.FloatTime"].step, 0.01)
		expect.equal(byPath["Jump.FloatGravityCut"].label, "Float strength")
		expect.equal(byPath["Jump.RunFloatGravityCut"].label, "Running float strength") -- T-241
		expect.equal(byPath["Jump.RunFloatGravityCut"].min, 0)
		expect.equal(byPath["Jump.RunFloatGravityCut"].max, 0.9)
		expect.equal(byPath["Stamina.Max"], nil)
	end)

	-- R-156: Tune.get errors on an unlisted path. R-127 read Serve.TossEchoTimeout without listing it; the client threw
	-- on every frame and every press, which killed Jump / Dive / shift lock live. Every literal Tune.get path in src/
	-- must be listed (template paths like `Anim.OneShots.{name}.Duration` are covered by their own lists' rows).
	test("R-156: every literal Tune.get path in src/ is listed", function()
		local listed: { [string]: boolean } = {}
		for _, e in TuneList.Entries do
			listed[e.path] = true
		end
		local function walk(dir: string, out: { string })
			for _, entry in fs.readDir(dir) do
				local path = dir .. "/" .. entry
				if fs.isDir(path) then
					walk(path, out)
				elseif string.sub(entry, -5) == ".luau" then
					table.insert(out, path)
				end
			end
		end
		local files: { string } = {}
		walk("src", files)
		expect.truthy(#files > 50, "src files found")
		local sources: { [string]: string } = {}
		for _, file in files do
			sources[file] = fs.readFile(file)
		end
		local function scan(allowed: { [string]: boolean }): (number, string)
			local seen, missing = 0, {}
			for file, src in sources do
				for path in string.gmatch(src, 'Tune%.get%(%s*"([^"]+)"%s*%)') do
					seen += 1
					if not allowed[path] then
						table.insert(missing, `{file}: {path}`)
					end
				end
			end
			table.sort(missing)
			return seen, table.concat(missing, "; ")
		end
		local seen, missing = scan(listed)
		expect.truthy(seen > 100, `literal Tune.get calls found ({seen})`)
		expect.equal(missing, "", "unlisted Tune.get paths")
		-- mutation: the R-127 path unlisted again (the shipped bug) -> the scan names it
		listed["Serve.TossEchoTimeout"] = nil
		local _, mutated = scan(listed)
		expect.truthy(
			string.find(mutated, "ActionController.luau: Serve.TossEchoTimeout", 1, true) ~= nil,
			mutated
		)
	end)
end
