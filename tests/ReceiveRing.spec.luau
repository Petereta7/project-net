--!strict
-- T-201: the receive timing ring (shared/ReceiveRing + client/Controllers/ReceiveRingController). Client-only, cosmetic.
-- Rows:
--   1. look: hidden past Lead, StartSize at Lead, EndSize at 0, linear between, fades over Fade at EndSize, hidden after;
--      the centre stays clear (EndSize well above the ball's diameter) and the ring shrinks (StartSize > EndSize);
--   2. mine: our own touch -> no; a path from our own half (a teammate's pass) -> no; from the other half (an opponent's
--      touch, a launch with no toucher) -> yes;
--   3. (slow) straight / lob / spiked balls from the far half into our receive box, frames at 30 / 60 / 144 fps (two phases):
--      the target is inside the PERFECT window (the server's grade rule, TouchCallout.predictGrade); it is the same
--      on every frame (the look-back keeps it once the window has started); the ring appears within one frame of Lead
--      out, never grows, closes (EndSize) on the first frame at or after the target, that frame or the one before
--      it grades PERFECT, and it is gone one frame after target + Fade; the ring starts near full size even on a spike
--      whose flight is shorter than Lead (leadFor); the window's edges match the unfiltered server rule (the scan's
--      near-bound filter skips work only);
--   4. not ours: the same balls with our root 9 studs to the side (the ball never reaches our perfect zone) -> no
--      target on any frame; a ball already past (well after the window) -> no target;
--   4b. an off-centre pass (near the Z edge of the perfect band): the window's edges match the unfiltered rule;
--   5. wiring: the controller reads the ReceiveRing setting (default ON, Graphics menu row), hides in a replay / after
--      a whiff / with no ball in flight, uses mine / target / look on the drawn clock, a clear-centre BillboardGui ring
--      in T-188's receive orange; no remotes; ActionController exposes the hitbox multiplier.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m1) look's lead-time sign flipped (1 + remaining / Lead): rows 1 and 3 fail.
--   (m2) target past the window (enter + 1.5 x (exit - enter)): row 3 fails (the target is not PERFECT).
--   (m3) mine ignores the side test: row 2 fails.
--   (m4) the scan's near bound shrunk to 0.2 x: row 4b fails (rows 3 / 4 alone missed it: their balls pass the centre).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local ReceiveRing = require("../src/shared/ReceiveRing")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local R = Config.HUD.ReceiveRing
local T0 = 1000
local ROOT = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0)) -- side A, facing the net (+X)
local G = Config.Ball.Gravity

-- T-203 (re-pinned): the balls aim at the platform sweet spot, where a Receive is now graded from (was the box centre).
local function centre(root: CFrame): Vector3
	return TouchMath.receiveSweetSpot(root)
end

-- A ball from `p0` that reaches the platform sweet spot `T` s after T0 under gravity `g` (no drag).
local function through(p0: Vector3, T: number, g: number): Trajectory.Trajectory
	local c = centre(ROOT)
	local v0 = (c - p0) / T + Vector3.new(0, 0.5 * g * T, 0)
	return Trajectory.new(p0, v0, T0, nil, g, 0)
end

local BALLS: { { name: string, traj: Trajectory.Trajectory, T: number } } = {
	{ name = "straight", traj = through(Vector3.new(6, 4, 0), 25 / 30, 1e-9), T = 25 / 30 },
	{ name = "lob", traj = through(Vector3.new(8, 5, 3), 1.4, G), T = 1.4 },
	{ name = "spike", traj = through(Vector3.new(2, 11, -1), 0.4, G), T = 0.4 },
}

local function read(path: string): string
	return fs.readFile(path)
end

return function(test)
	test("T-201 row 1: look (lead, lerp, fade, hidden, clear centre)", function()
		expect.truthy(R.StartSize > R.EndSize, "the ring shrinks")
		expect.truthy(
			R.EndSize >= Config.Ball.Diameter * 1.2,
			"the closed ring still clears the ball (centre clear)"
		)
		expect.equal((ReceiveRing.look(R.Lead + 1e-3)), nil, "hidden before Lead")
		expect.near(ReceiveRing.look(R.Lead) :: number, R.StartSize, 1e-9, "StartSize at Lead")
		expect.near(ReceiveRing.look(R.Lead / 2) :: number, (R.StartSize + R.EndSize) / 2, 1e-9, "halfway")
		local s0, a0 = ReceiveRing.look(0)
		expect.near(s0 :: number, R.EndSize, 1e-9, "EndSize at the perfect moment")
		expect.near(a0, R.Transparency, 1e-9, "full strength at the perfect moment")
		local sf, af = ReceiveRing.look(-R.Fade / 2)
		expect.near(sf :: number, R.EndSize, 1e-9, "stays closed while fading")
		expect.near(af, R.Transparency + (1 - R.Transparency) / 2, 1e-9, "half faded")
		expect.equal((ReceiveRing.look(-R.Fade - 1e-3)), nil, "gone after Fade")
		expect.equal((ReceiveRing.look(0 / 0)), nil, "NaN -> hidden")
		local last = math.huge
		for i = 0, 60 do
			local s = ReceiveRing.look(R.Lead * (1 - i / 60)) :: number
			expect.truthy(s <= last + 1e-9, `never grows (step {i})`)
			last = s
		end
	end)

	test("T-201 row 2: mine (own touch, own half, other half)", function()
		local me, mate, opp = 101, 102, -7
		local rootA = Vector3.new(-20, 3, 0)
		local farB = Vector3.new(6, 9, 0)
		expect.equal(ReceiveRing.mine(farB, rootA, me, me), false, "our own touch")
		expect.equal(
			ReceiveRing.mine(Vector3.new(-12, 6, 0), rootA, mate, me),
			false,
			"a teammate's pass (own half)"
		)
		expect.equal(ReceiveRing.mine(farB, rootA, opp, me), true, "an opponent's touch (a bot)")
		expect.equal(
			ReceiveRing.mine(farB, rootA, nil, me),
			true,
			"a launch with no toucher from the far half"
		)
		expect.equal(
			ReceiveRing.mine(Vector3.new(-6, 9, 0), Vector3.new(20, 3, 0), opp, me),
			true,
			"mirrored (side B)"
		)
	end)

	test("T-201 row 3: closes on the perfect frame at 30 / 60 / 144 fps (straight / lob / spike)", function()
		Tune.resetAll()
		for _, ball in BALLS do
			local traj = ball.traj
			-- the reference target, from a frame 0.2 s before the ball reaches the box centre
			local ref = ReceiveRing.target(traj, ROOT, 1, T0 + ball.T - 0.2, nil)
			expect.truthy(ref ~= nil, `{ball.name}: a target`)
			local target = ref :: number
			expect.truthy(
				ReceiveRing.perfectAt(traj, ROOT, 1, target),
				`{ball.name}: the target grades PERFECT`
			)
			local enter, exit = ReceiveRing.window(traj, ROOT, 1, T0 + ball.T - 0.2, nil)
			expect.truthy(
				enter ~= nil and exit ~= nil and (exit :: number) > (enter :: number),
				`{ball.name}: window`
			)
			-- the scan's near-bound filter changes no answer: the edges agree with the unfiltered server rule, and no
			-- unfiltered sample at 1/480 s before the window is PERFECT
			local e, x = enter :: number, exit :: number
			local eps = 2 * R.EdgeTolerance
			expect.truthy(
				ReceiveRing.perfectAt(traj, ROOT, 1, e + eps),
				`{ball.name}: perfect just inside the enter edge`
			)
			expect.truthy(
				not ReceiveRing.perfectAt(traj, ROOT, 1, e - eps),
				`{ball.name}: not perfect just before it`
			)
			expect.truthy(
				ReceiveRing.perfectAt(traj, ROOT, 1, x - eps),
				`{ball.name}: perfect just inside the exit edge`
			)
			expect.truthy(
				not ReceiveRing.perfectAt(traj, ROOT, 1, x + eps),
				`{ball.name}: not perfect just after it`
			)
			local u = T0
			while u < e - eps do
				expect.truthy(
					not ReceiveRing.perfectAt(traj, ROOT, 1, u),
					`{ball.name} t {u - T0}: no earlier perfect run`
				)
				u += 1 / 480
			end
			for _, fps in { 30, 60, 144 } do
				for _, phase in { 0, 0.37 } do
					local label = `{ball.name} {fps} fps phase {phase}`
					local dt = 1 / fps
					local firstShown: number? = nil
					local closedAt: number? = nil
					local lastSize = math.huge
					local lastShownAt: number? = nil
					local t = T0 + phase * dt
					while t <= T0 + ball.T + 0.6 do
						local tg = ReceiveRing.target(traj, ROOT, 1, t, nil)
						local size: number? = nil
						if tg then
							expect.near(tg, target, 2e-3, `{label} t {t - T0}: stable target`)
							size = ReceiveRing.look(tg - t, ReceiveRing.leadFor(tg, traj.t0))
						end
						if size then
							firstShown = firstShown or t
							lastShownAt = t
							expect.truthy(size <= lastSize + 1e-9, `{label} t {t - T0}: never grows`)
							lastSize = size
							if closedAt == nil and math.abs(size - R.EndSize) < 1e-9 then
								closedAt = t
							end
						end
						t += dt
					end
					expect.truthy(firstShown ~= nil and closedAt ~= nil, `{label}: shown and closed`)
					local shown, closed = firstShown :: number, closedAt :: number
					local lead = ReceiveRing.leadFor(target, traj.t0)
					expect.truthy(
						target - shown <= lead + 1e-6 and target - shown > lead - dt - 1e-6,
						`{label}: appears within a frame of the lead out ({target - shown} vs {lead})`
					)
					expect.truthy(
						ReceiveRing.look(target - shown, lead) :: number
							> R.EndSize + 0.5 * (R.StartSize - R.EndSize),
						`{label}: starts near full size`
					)
					expect.truthy(
						closed >= target - 1e-6 and closed < target + dt + 1e-6,
						`{label}: closes on the first frame at / after the target`
					)
					expect.truthy(
						ReceiveRing.perfectAt(traj, ROOT, 1, closed)
							or ReceiveRing.perfectAt(traj, ROOT, 1, closed - dt),
						`{label}: the closing frame (or the one before) grades PERFECT`
					)
					expect.truthy(
						(lastShownAt :: number) <= target + R.Fade + 1e-6,
						`{label}: gone after the fade`
					)
				end
			end
		end
	end, { slow = true })

	test("T-201 row 4: not ours / already past -> no ring", function()
		local aside = ROOT + Vector3.new(0, 0, 9)
		for _, ball in BALLS do
			local t = T0
			while t <= T0 + ball.T + 0.6 do
				expect.equal(
					ReceiveRing.target(ball.traj, aside, 1, t, nil),
					nil,
					`{ball.name} t {t - T0}: not ours`
				)
				t += 1 / 60
			end
			local _, exit = ReceiveRing.window(ball.traj, ROOT, 1, T0 + ball.T - 0.2, nil)
			local past = (exit :: number) + R.MaxWindow + R.Fade + 0.1
			expect.equal(ReceiveRing.target(ball.traj, ROOT, 1, past, nil), nil, `{ball.name}: already past`)
			expect.equal(
				ReceiveRing.target(ball.traj, ROOT, 1, T0, T0 + 0.05),
				nil,
				`{ball.name}: nothing scanned past the landing`
			)
		end
	end)

	test(
		"T-201 row 4b: an off-centre pass: the filtered window's edges match the unfiltered server rule",
		function()
			Tune.resetAll()
			local c = centre(ROOT)
			local inflate = Config.Ball.Diameter / 2 + Config.Net.HitTolerance
			local half = TouchMath.hitShape("Receive", ROOT, 1).size / 2 + Vector3.one * inflate
			-- through the perfect band near its Z edge (85 % of PerfectCentre x the Z reach), level, straight at the player
			local z = 0.85 * Tune.get("Feedback.Grade.PerfectCentre") * half.Z
			local T = 0.8
			local p0 = c + Vector3.new(24, 0, z)
			local traj = Trajectory.new(p0, (c + Vector3.new(0, 0, z) - p0) / T, T0, nil, 1e-9, 0)
			local enter, exit = ReceiveRing.window(traj, ROOT, 1, T0 + T - 0.2, nil)
			expect.truthy(enter ~= nil and exit ~= nil, "a perfect window off centre")
			local e, x = enter :: number, exit :: number
			local eps = 2 * R.EdgeTolerance
			expect.truthy(ReceiveRing.perfectAt(traj, ROOT, 1, e + eps), "perfect just inside the enter edge")
			expect.truthy(not ReceiveRing.perfectAt(traj, ROOT, 1, e - eps), "not perfect just before it")
			expect.truthy(ReceiveRing.perfectAt(traj, ROOT, 1, x - eps), "perfect just inside the exit edge")
			expect.truthy(not ReceiveRing.perfectAt(traj, ROOT, 1, x + eps), "not perfect just after it")
		end
	)

	test("T-201 row 5: wiring (setting, menu, hide rules, drawn clock, no remotes)", function()
		local ctl = read("src/client/Controllers/ReceiveRingController.luau")
		local menu = read("src/client/Controllers/SettingsMenuController.luau")
		local action = read("src/client/Controllers/ActionController.luau")
		expect.equal(Config.Settings.Defaults.ReceiveRing, true, "default ON (human pick)")
		expect.truthy(
			string.find(menu, '"Receive timing ring", "ReceiveRing")', 1, true),
			"Graphics menu row"
		)
		expect.truthy(string.find(menu, '\t"ReceiveRing",', 1, true), "GRAPHICS_KEYS lists it")
		expect.truthy(
			string.find(action, "function ActionController:GetHitboxMult(): number", 1, true),
			"mult getter"
		)
		for _, needle in
			{
				'ClientSettings.get("ReceiveRing") ~= true',
				'ReplayController:GetState() ~= "closed"',
				'report.outcome == "whiff"',
				"traj == whiffedOn",
				"BallRenderer:GetBallPosition()",
				"BallRenderer:GetBallTimes()",
				"ReceiveRing.mine(",
				"ReceiveRing.target(",
				"cached = if target then",
				"ReceiveRing.look(target - drawTime, ReceiveRing.leadFor(target, traj.t0))",
				"BallRenderer:GetToucher()",
				"BackgroundTransparency = 1",
				'Instance.new("UIStroke")',
				'Instance.new("BillboardGui")',
				"anchor.CanQuery = false",
			}
		do
			expect.truthy(string.find(ctl, needle, 1, true), `controller: {needle}`)
		end
		for _, banned in { "FireServer", "InvokeServer", "task.wait", "Net." } do
			expect.equal(string.find(ctl, banned, 1, true), nil, `controller has no {banned}`)
		end
		expect.equal(R.Colour.R, 255, "receive orange R")
		expect.equal(R.Colour.G, 154, "receive orange G (T-188 #FF9A3C)")
		expect.equal(R.Colour.B, 60, "receive orange B")
	end)
end
