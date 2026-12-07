--!strict
-- T-135 slice 1: the Ball Physics editor's pure core (shared/BallPhysicsEdit).
--   * slider -> Tune path table: every mode's sliders, their paths (listed in TuneList), their ranges (inside every
--     path's TuneList range, containing the default), and the round trip through the real Tune (set -> read back) at
--     the ends and the middle of every range, going up and down; a pair (Min / Max speed, Short / Long distance) is
--     never cut by Tune.set's pair clamp. Mutation: the low path first going up is caught.
--   * Advanced: every TuneList entry of the mode's group + BallFeel.<Mode>.*, every slider path among them.
--   * the predicted path = the real flight: the drawn line at 10 sample times matches an independent RK4 integration of
--     the ball's equation of motion (gravity g x GravityScale, linear drag) within 0.05 studs, for every mode and several
--     looks, with the defaults and with the sliders moved (the line follows the live values). A net hit bends the line at
--     the net. Mutation: a line drawn with the default feel after a Drop change is caught.
--   * look yaw / pitch -> direction: the spike leaves along the aim, + yaw turns toward -Z, the set along the look, the
--     receive lands along the yaw.
--   * Export: only the editor's paths, and the text parses in tools/tune_apply (TuneApply.plan) with every value applied.
--   * the far-corner check (T-135 item 6): a corner spike and a straight spike with the same pitch fly the same flight
--     (time, distance, speed loss) and never leave their vertical plane.

local fs = require("@lune/fs")

local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneApply = require("./TuneApply")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local MODES = BallPhysicsEdit.MODES

local entryOf: { [string]: TuneList.Entry } = {}
for _, e in TuneList.Entries do
	entryOf[e.path] = e
end

local function apply(changes: { BallPhysicsEdit.Change })
	for _, c in changes do
		local ok = Tune.set(c.path, c.value)
		assert(ok, `Tune.set {c.path}`)
	end
end

-- Round trip of every slider through the real Tune; `order` reorders the changes (the mutation). Returns the first
-- failure text, or nil.
local function roundTrip(
	order: (({ BallPhysicsEdit.Change }, boolean) -> { BallPhysicsEdit.Change })?
): string?
	local failure: string? = nil
	for _, mode in MODES do
		for _, s in BallPhysicsEdit.sliders(mode) do
			Tune.resetAll()
			for _, v in { s.max, s.min, (s.min + s.max) / 2, s.max, 1 } do
				local before = BallPhysicsEdit.read(mode)[s.key]
				local ch = BallPhysicsEdit.changes(mode, s.key, v)
				if order then
					ch = order(ch, v >= before)
				end
				apply(ch)
				local back = BallPhysicsEdit.read(mode)[s.key]
				-- a path is stored at 4 decimals: the read-back multiplier is off by up to 0.00005 / its default
				-- (T-155: Spike Spin's default 0.45 makes that 1.1e-4)
				local tol = 1e-4
				for _, p in s.paths do
					tol = math.max(tol, 5.0001e-5 / math.abs(TuneList.defaultOf(p) :: number))
				end
				for _, p in s.paths do
					local want = TuneList.defaultOf(p) :: number * v
					if math.abs(Tune.get(p) - want) > 1e-3 then
						failure = failure or `{mode}.{s.key} = {v}: {p} is {Tune.get(p)}, want {want}`
					end
				end
				if math.abs(back - v) > tol then
					failure = failure or `{mode}.{s.key} = {v}: read back {back}`
				end
			end
		end
	end
	Tune.resetAll()
	return failure
end

-- Independent check: RK4 of dv/dt = (0, -g, 0) - k v from (p0, v0), positions at the given dt's.
local function rk4(p0: Vector3, v0: Vector3, g: number, k: number, dts: { number }): { Vector3 }
	local step = 1e-3
	local out: { Vector3 } = {}
	local p, v, t = p0, v0, 0
	local function acc(vel: Vector3): Vector3
		return Vector3.new(0, -g, 0) - vel * k
	end
	for _, target in dts do
		while t < target - 1e-12 do
			local h = math.min(step, target - t)
			local k1v, k1p = acc(v), v
			local k2v, k2p = acc(v + k1v * (h / 2)), v + k1v * (h / 2)
			local k3v, k3p = acc(v + k2v * (h / 2)), v + k2v * (h / 2)
			local k4v, k4p = acc(v + k3v * h), v + k3v * h
			p += (k1p + k2p * 2 + k3p * 2 + k4p) * (h / 6)
			v += (k1v + k2v * 2 + k3v * 2 + k4v) * (h / 6)
			t += h
		end
		table.insert(out, p)
	end
	return out
end

local LOOKS: { [string]: { { number } } } = {
	Spike = { { 0, -12 }, { 20, -6 }, { -25, -3 }, { 0, -20 } },
	Set = { { 0, 55 }, { 30, 70 }, { -15, 40 } },
	Receive = { { 0, 45 }, { 25, -30 }, { -20, 60 }, { 0, 0 } }, -- level = the long pass over the net (tape)
}

-- Max distance between the drawn line and the RK4 flight at 10 sample times of the first path (up to the landing, or
-- the net / tape / antenna point where BallService starts the next path).
-- `feelOverride` (mutation): the g, k the "real" flight uses instead of the trajectory's own.
local function pathError(
	mode: BallPhysicsEdit.Mode,
	yaw: number,
	pitch: number,
	feelOverride: { number }?
): number
	local traj = BallPhysicsEdit.demoShot(mode, yaw, pitch)
	local f = BallPhysicsEdit.flight(traj)
	local line = BallPhysicsEdit.path(f)
	local span = f.segments[1].endTime - traj.t0
	local dts: { number } = {}
	for i = 1, 10 do
		table.insert(dts, span * i / 10)
	end
	local g, k = traj.gravity, traj.drag
	if feelOverride then
		g, k = feelOverride[1], feelOverride[2]
	end
	local real = rk4(traj.p0, traj.v0, g, k, dts)
	local worst = 0
	for i, dt in dts do
		worst = math.max(worst, (BallPhysicsEdit.lineAt(line, traj.t0 + dt) - real[i]).Magnitude)
	end
	return worst
end

return function(test)
	test = require("./BallTime1")(test, {
		"T-135: look yaw / pitch -> direction (spike along the aim, + yaw toward -Z, set along the look, receive along the yaw)",
	})
	test(
		"T-135: slider table: modes, keys, paths listed, ranges inside TuneList and around the default",
		function()
			local keys = {}
			for _, mode in MODES do
				local ks = {}
				for _, s in BallPhysicsEdit.sliders(mode) do
					table.insert(ks, s.key)
					expect.equal(s.primary, s.paths[1], `{mode}.{s.key} primary`)
					expect.truthy(s.min <= 1 and s.max >= 1, `{mode}.{s.key} range has the default`)
					expect.truthy(s.min >= Config.BallPhysicsEditor.SliderMin - 1e-12, `{mode}.{s.key} min`)
					expect.truthy(s.max <= Config.BallPhysicsEditor.SliderMax + 1e-12, `{mode}.{s.key} max`)
					for _, p in s.paths do
						local e = entryOf[p]
						expect.truthy(e, `{p} listed`)
						local d = TuneList.defaultOf(p) :: number
						expect.truthy(d * s.min >= e.min - 1e-9 and d * s.max <= e.max + 1e-9, `{p} range`)
					end
					expect.truthy(s.label ~= "" and s.hint ~= "", `{mode}.{s.key} text`)
				end
				keys[mode] = table.concat(ks, ",")
			end
			-- T-150: the one global ball speed first in every mode, then the touch's own Power
			-- T-155 (one ball): Set / Receive have no Drop; their Curve is the global Ball.Drag. T-226: Spike's Drop
			-- (its Spin, now fitted to -0.04) is gone too: the Spin is in Advanced
			expect.equal(keys.Spike, "BallSpeed,Power,Curve")
			expect.equal(keys.Set, "BallSpeed,Power,Curve")
			expect.equal(keys.Receive, "BallSpeed,Power,Arc,Curve")
			for _, mode in MODES do
				for _, sl in BallPhysicsEdit.sliders(mode) do
					local global = sl.key == "BallSpeed" or (mode ~= "Spike" and sl.key == "Curve")
					expect.equal(sl.global, global, `{mode}.{sl.key} global`)
				end
				local g = BallPhysicsEdit.slider(mode, "BallSpeed") :: BallPhysicsEdit.Slider
				expect.equal(
					table.concat(g.paths, ","),
					"Ball.TimeScale",
					`{mode} ball speed = Ball.TimeScale`
				)
				expect.truthy(
					string.find(g.hint, "Spike, Set and Receive", 1, true) ~= nil,
					"says it is global"
				)
				expect.equal((BallPhysicsEdit.slider(mode, "Power") :: BallPhysicsEdit.Slider).label, "Power")
				expect.equal(
					BallPhysicsEdit.slider(mode, "Speed"),
					nil,
					`{mode}: no per-touch Speed any more`
				)
			end
			expect.equal(BallPhysicsEdit.slider("Receive", "Distance"), nil, "Receive Distance is Power now")
			expect.equal(#BallPhysicsEdit.changes("Spike", "Arc", 1), 0, "unknown key -> no change")
			expect.equal(#BallPhysicsEdit.changes("Spike", "Power", 0 / 0), 0, "NaN -> no change")
			expect.equal(#BallPhysicsEdit.changes("Spike", "Power", math.huge), 0, "inf -> no change")
			-- clamped to the slider range
			local s = BallPhysicsEdit.slider("Spike", "Curve") :: BallPhysicsEdit.Slider
			local ch = BallPhysicsEdit.changes("Spike", "Curve", 100)
			expect.near(ch[1].value, Config.BallFeel.Spike.Drag * s.max, 1e-4, "clamped high")
		end
	)

	test(
		"T-135: slider round trip through Tune (max -> min -> mid -> max -> default), pairs never cut + mutation",
		function()
			local ok, failure = pcall(roundTrip)
			Tune.resetAll()
			expect.truthy(ok, tostring(failure))
			expect.equal(failure, nil)
			-- Mutation: the low path first when going up -> Tune.set clamps it to the old high -> caught.
			local lowFirst = function(ch: { BallPhysicsEdit.Change }, up: boolean): { BallPhysicsEdit.Change }
				local out = table.clone(ch)
				table.sort(out, function(a, b)
					return string.find(a.path, "Min") ~= nil or string.find(a.path, "Short") ~= nil
				end)
				return out
			end
			local caught = roundTrip(lowFirst)
			Tune.resetAll()
			expect.truthy(caught ~= nil, "low-first order caught")
		end
	)

	test(
		"T-135: Advanced lists the mode's whole TuneList group + BallFeel.<Mode>.*, slider paths included",
		function()
			for _, mode in MODES do
				local listed: { [string]: boolean } = {}
				for _, e in BallPhysicsEdit.advanced(mode) do
					listed[e.path] = true
					expect.truthy(e.min <= e.max and e.label ~= "", `{e.path} entry`)
				end
				for _, e in TuneList.Entries do
					if e.group == mode or string.sub(e.path, 1, #mode + 10) == `BallFeel.{mode}.` then
						expect.truthy(listed[e.path], `{mode} Advanced has {e.path}`)
					end
				end
				expect.truthy(listed[`BallFeel.{mode}.Spin`], `{mode} feel: Spin (T-155)`)
				expect.equal(
					listed[`BallFeel.{mode}.Drag`] == true,
					mode == "Spike",
					`{mode}: a Drag override only on the Spike`
				)
				for _, s in BallPhysicsEdit.sliders(mode) do
					if not s.global then -- T-150: the global ball speed has its own bar, not a mode's Advanced row
						for _, p in s.paths do
							expect.truthy(listed[p], `{mode}.{s.key}: {p} in Advanced`)
						end
					end
				end
				for _, p in BallPhysicsEdit.resetPaths(mode) do
					expect.truthy(listed[p], `{mode} reset path {p}`)
					expect.truthy(p ~= "Ball.TimeScale", `{mode}: Reset mode leaves the global ball speed`)
				end
				expect.truthy(
					BallPhysicsEdit.paths()["Ball.TimeScale"],
					"the editor may change the ball speed"
				)
			end
		end
	)

	test(
		"T-135: the drawn path = the real flight (RK4) within 0.05 studs at 10 times, defaults and moved sliders + mutation",
		function()
			Tune.resetAll()
			for _, mode in MODES do
				for _, look in LOOKS[mode] do
					local e = pathError(mode, look[1], look[2])
					expect.truthy(e <= 0.05, `{mode} yaw {look[1]} pitch {look[2]}: {e}`)
				end
			end
			-- every slider moved to both ends: the line follows the live values
			for _, mode in MODES do
				for _, s in BallPhysicsEdit.sliders(mode) do
					for _, v in { s.min, s.max } do
						Tune.resetAll()
						apply(BallPhysicsEdit.changes(mode, s.key, v))
						local look = LOOKS[mode][1]
						local e = pathError(mode, look[1], look[2])
						expect.truthy(e <= 0.05, `{mode}.{s.key} = {v}: {e}`)
						local f = BallPhysicsEdit.flight(BallPhysicsEdit.demoShot(mode, look[1], look[2]))
						expect.near(f.landPos.Y, BallSim.floorContactY(), 1e-4, `{mode}.{s.key} = {v} lands`)
					end
				end
			end
			-- Mutation: Curve (the Spike drag; T-226: was Drop, the Spin) x 2, but the "line" drawn with the default
			-- feel -> caught.
			Tune.resetAll()
			apply(BallPhysicsEdit.changes("Spike", "Curve", 2))
			local gDefault = Config.Ball.Gravity * (1 + Config.BallFeel.Spike.Spin)
			local stale = pathError("Spike", 0, -12, { gDefault, Config.BallFeel.Spike.Drag })
			expect.truthy(stale > 0.05, `stale feel caught ({stale})`)
			Tune.resetAll()
		end
	)

	test("T-135: a spike into the net bends the line at the net (BallService chain)", function()
		Tune.resetAll()
		local f = BallPhysicsEdit.flight(BallPhysicsEdit.demoShot("Spike", 0, -75))
		expect.equal(f.events[1], "net")
		expect.truthy(#f.segments >= 2, "two paths")
		expect.near(f.segments[2].traj.p0.X, 0, 1e-6, "second path starts at the net")
		local line = BallPhysicsEdit.path(f)
		local atNet = false
		for _, pt in line do
			if math.abs(pt.t - f.segments[1].endTime) < 1e-12 then
				atNet = math.abs(pt.pos.X) < 1e-6
			end
		end
		expect.truthy(atNet, "the line has the net point")
		expect.truthy(f.landPos.X < 0, "bounces back to side A")
		for i = 2, #line do
			expect.truthy(line[i].t >= line[i - 1].t, "sorted")
		end
	end)

	test(
		"T-135: look yaw / pitch -> direction (spike along the aim, + yaw toward -Z, set along the look, receive along the yaw)",
		function()
			Tune.resetAll()
			for _, yaw in { -60, -25, 0, 25, 60 } do
				for _, pitch in { -30, -10, 0, 10 } do
					local aim = BallPhysicsEdit.aim(yaw, pitch)
					expect.near(aim.Magnitude, 1, 1e-6, "unit")
					expect.near(math.deg(math.asin(aim.Y)), pitch, 1e-3, "pitch")
					expect.near(-math.deg(math.atan2(aim.Z, aim.X)), yaw, 1e-3, "yaw (+ toward -Z)")
					local spike = BallPhysicsEdit.demoShot("Spike", yaw, pitch)
					expect.vecNear(spike.v0.Unit, aim, 1e-5, `spike along the aim {yaw}/{pitch}`)
					expect.near(spike.v0.Magnitude, Config.Spike.MaxSpeed, 1e-3, "full charge speed")
					expect.vecNear(spike.p0, BallPhysicsEdit.contact("Spike"), 1e-5, "from the contact")
				end
			end
			-- T-225 / T-242: the set leaves along the look's yaw at its lifted pitch (setLaunchPitch)
			local set = BallPhysicsEdit.demoShot("Set", 20, 55)
			expect.vecNear(
				set.v0.Unit,
				BallPhysicsEdit.aim(20, TouchMath.setLaunchPitch(55)),
				1e-5,
				"set along the look (lifted)"
			)
			for _, yaw in { -30, 0, 30 } do
				local f = BallPhysicsEdit.flight(BallPhysicsEdit.demoShot("Receive", yaw, 45))
				local d = f.landPos - BallPhysicsEdit.contact("Receive")
				expect.near(-math.deg(math.atan2(d.Z, d.X)), yaw, 1e-3, `receive lands along yaw {yaw}`)
			end
			-- clamps: a look past straight up / sideways is held at 89 degrees
			expect.vecNear(BallPhysicsEdit.aim(0, 120), BallPhysicsEdit.aim(0, 89), 1e-6, "pitch clamp")
			expect.vecNear(BallPhysicsEdit.aim(200, 0), BallPhysicsEdit.aim(89, 0), 1e-6, "yaw clamp")
		end
	)

	test(
		"T-154: every mode's Advanced ends with the Ball shadow rows; Reset mode leaves them; Export lists them once",
		function()
			local shadowPaths: { string } = {}
			for _, e in TuneList.Entries do
				if e.group == BallPhysicsEdit.SHADOW_GROUP then
					table.insert(shadowPaths, e.path)
				end
			end
			expect.equal(#shadowPaths, 5, "five shadow entries")
			for _, mode in MODES do
				local adv = BallPhysicsEdit.advanced(mode)
				for i, p in shadowPaths do
					expect.equal(adv[#adv - #shadowPaths + i].path, p, `{mode} Advanced ends with {p}`)
				end
				for _, p in BallPhysicsEdit.resetPaths(mode) do
					expect.truthy(
						string.find(p, "Ball.Shadow", 1, true) == nil,
						`{mode}: Reset mode leaves {p}`
					)
				end
			end
			expect.truthy(BallPhysicsEdit.paths()["Ball.ShadowScaleHigh"], "the editor may change the shadow")
			Tune.resetAll()
			Tune.set("Ball.ShadowScaleHigh", 7)
			apply(BallPhysicsEdit.changes("Spike", "Power", 1.2))
			local lines = BallPhysicsEdit.exportText(Tune.exportLines())
			Tune.resetAll()
			local text = table.concat(lines, " | ")
			expect.equal(
				text,
				"-- Spike | Spike.MaxSpeed = 233 -- was 194.1 | Spike.MinSpeed = 72 -- was 60" -- T-226 (was 168 / 140)
					.. " | -- Ball shadow (all touches) | Ball.ShadowScaleHigh = 7 -- was 6",
				"the shadow once, last, under its own comment"
			)
		end
	)

	test(
		"T-135 / T-150: Export = the global speed once, then each touch; parses + applies in tools/tune_apply",
		function()
			Tune.resetAll()
			apply(BallPhysicsEdit.changes("Spike", "Power", 1.2))
			apply(BallPhysicsEdit.changes("Receive", "Arc", 0.75))
			apply(BallPhysicsEdit.changes("Set", "Curve", 2))
			apply(BallPhysicsEdit.changes("Receive", "BallSpeed", 1.2)) -- set from any mode: one value
			Tune.set("Block.Height", 7) -- a hitbox path: not the editor's
			local lines = BallPhysicsEdit.exportText(Tune.exportLines())
			Tune.resetAll()
			local text = table.concat(lines, " | ")
			expect.equal(
				text,
				"-- Ball (all touches) | Ball.Drag = 0.4 -- was 0.2 | Ball.TimeScale = 1.02 -- was 0.85"
					.. " | -- Spike | Spike.MaxSpeed = 233 -- was 194.1 | Spike.MinSpeed = 72 -- was 60" -- T-226
					.. " | -- Receive | Receive.ArcHeight = 29.29 -- was 39.06 | Receive.ArcHeightSteep = 31.63 -- was 42.17", -- T-242: both apexes x 0.75 (39.057 / 42.167; the export shows 4 significant digits)
				"global first, once (T-155: the Set's Curve is the global Ball.Drag); then Spike, Receive"
			)
			local count = 0
			for _, line in lines do
				expect.truthy(string.find(line, "Block.", 1, true) == nil, "no hitbox line")
				if string.find(line, "Ball.TimeScale", 1, true) then
					count += 1
				end
			end
			expect.equal(count, 1, "the global speed listed once")
			local source = fs.readFile("src/shared/Config.luau")
			local plan = TuneApply.plan(source, table.concat(lines, "\n"), TuneList.Entries, TuneList.Pairs)
			expect.truthy(plan.ok, table.concat(plan.errors, "; "))
			expect.equal(plan.changed, 6, "every value applied (T-242: + ArcHeightSteep)")
			expect.truthy(
				string.find(plan.source, "MaxSpeed = 233,", 1, true) ~= nil,
				"Spike.MaxSpeed 194.13 x 1.2 (the export's %.4g; T-226, was 140 -> 168)"
			)
			expect.truthy(
				string.find(plan.source, "TimeScale = 1.02,", 1, true) ~= nil,
				"Ball.TimeScale 0.85 x 1.2"
			)
		end
	)

	test(
		"T-135 item 6: a far-corner spike flies the same flight as a straight one at the same pitch, in its plane",
		function()
			Tune.resetAll()
			for _, pitch in { -20, -12, -6, -3 } do
				local a = BallPhysicsEdit.flight(BallPhysicsEdit.demoShot("Spike", 0, pitch))
				local b = BallPhysicsEdit.flight(BallPhysicsEdit.demoShot("Spike", -24.34, pitch))
				local c = BallPhysicsEdit.contact("Spike")
				local da = Vector3.new(a.landPos.X - c.X, 0, a.landPos.Z - c.Z).Magnitude
				local db = Vector3.new(b.landPos.X - c.X, 0, b.landPos.Z - c.Z).Magnitude
				expect.near(b.landTime, a.landTime, 1e-5, `same flight time at pitch {pitch}`)
				expect.near(db, da, 1e-3, `same distance at pitch {pitch}`)
				local traj = b.segments[1].traj
				local side = Vector3.new(traj.v0.X, 0, traj.v0.Z).Unit:Cross(Vector3.yAxis)
				for i = 0, 20 do
					local p = Trajectory.positionAt(traj, b.landTime * i / 20) - c
					expect.near(p:Dot(side), 0, 1e-4, "no sideways bend (float32 Vector3)")
				end
			end
		end
	)
end
