--!strict
-- T-260 (A-262): the bots press a receive when the ball is nearest the platform's sweet point inside the same box
-- window, not at the box's top face (BotBrain.receivePressT / receiveWindowEnd / receiveSweet / receivePressAt,
-- Bot.ReceiveAtSweet, Bot.ReceiveSweet).
-- Rows:
--   1. Bot.ReceiveSweet = the ReceiveContact pose's forearm-mid in the root frame (ArmReach.platformPoint, the FK the
--      client draws; tools/receive_sweet prints the same), +-0.001; receiveSweet turns with the facing's yaw only.
--   2. receivePressT on a steep (60 deg descent), a 30 deg pass and a flat 10 deg drive x 30 / 70 / 120 studs/s, each
--      at scan spacings 1/30, 1/60, 1/144 (INTERCEPT_STEP set for the row) and 3 window phases: the result is inside
--      [tFrom, tTo] and within 1/240 s of the analytic nearest point (the stationary points of |p(t) - s|^2, a cubic
--      on a gravity-only arc, bisected to 1e-9 s); the steep rows press >= 60 % of the entry -> sweet travel time after the entry (mutant
--      `return tFrom` fails here).
--   3. a window whose entry is already the nearest point -> exactly tFrom; a ball that leaves the window before it
--      reaches the sweet point -> exactly tTo (the last in-box sample).
--   4. receiveWindowEnd on a real box: every INTERCEPT_STEP sample in [tFrom, tTo + step] holds (receiveHolds at the
--      margin), the next one doesn't (or is past the floor), tTo >= tFrom; a ball out of the box at tFrom -> tFrom.
--   5. receivePressAt: flag 0 = t - 0.05 + jitter (bit for bit, also with no root / no traj); flag 1 = clamp(receivePressT
--      + jitter, t, tTo), never before the entry, never after the last in-box sample.
--   6. end to end, flag 1, at 30 / 60 / 144 fps: a planned intercept (receiveIntercept) on 6 serves / passes, the body
--      stepped on its task (goal / facing as receiveTask): exactly one press (two consecutive frames inside the window
--      fire once), the press at pressAt, the ball inside the body's box at the press (tolerance 0) so the touch is at
--      the press, and the ball centre at the press nearer the sweet point than at the box entry (lower in the box).
--      (A-266: a sweet intercept presses at its t (receiveSweetPressAt); "nearer" / "lower" are against the box entry of
--      the chosen root's window, receiveWindowStart.)
--   7. A-266, flag 1: steep 60 / pass 30 / drive 10 deg x 30 / 70 / 120 studs/s x scan 1/30, 1/60, 1/144: the intercept
--      is a sweet candidate (`sweet`), its ball within Bot.ReceiveSweetBand of the sweet height, the root puts the ball
--      within 0.05 (flat) of the sweet point, the box holds it, the bot gets there by t - 0.1, the sample before was
--      not makeable; the press = t at no jitter and inside [receiveWindowStart, receiveWindowEnd] with any jitter.
--   8. a candidate the bot can't reach in time is skipped for a later one (still in the band).
--   9. no makeable candidate (the plan ends before the ball descends into the band; a hard flat dig) -> exactly flag
--      0's entry intercept (t, root), not sweet, and its press is the committed receivePressAt.
-- Mutants (run by hand, reverted; named in STATUS): receivePressT returning tFrom fails row 2 (steep) and row 6;
-- receiveWindowEnd without the `- step` fails row 4; receivePressAt ignoring the flag fails row 5. A-266: the candidate
-- root = the entry root fails row 7 (within 0.05); no band test fails rows 6-9; no cost test fails rows 7-9; the
-- sweet press unclamped fails row 7; no fallback (nil when no candidate) fails row 9.

local ArmReach = require("../src/shared/ArmReach")
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotLimits = require("../src/shared/BotLimits")
local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Body = BotDriver.Body
type Task = BotBrain.Task

local STAND = BotBrain.STANDING_Y
local SIDE = 1
local SETTER = Vector3.new(8, 0, 0)
local G = Config.Ball.Gravity
local FPS = { 30, 60, 144 }

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function facingFor(p: Vector3, target: Vector3): Vector3
	return TouchMath.flatUnit(flat(target) - flat(p)) or BotBrain.netFacing(SIDE)
end

-- A gravity-only ball (no drag) that passes `q` at time `tq` with velocity `v` there.
local function through(q: Vector3, v: Vector3, tq: number): Trajectory.Trajectory
	local p0 = q - v * tq - Vector3.new(0, 0.5 * G * tq * tq, 0)
	local v0 = v + Vector3.new(0, G * tq, 0)
	return Trajectory.new(p0, v0, 0, nil, G, 0)
end

-- The nearest time to `s` on [lo, hi] (gravity-only arc): the ends and every stationary point of |p(t) - s|^2
-- (sign changes of its derivative, a cubic, on a 1e-3 grid, bisected to 1e-9 s).
local function nearestT(traj: Trajectory.Trajectory, s: Vector3, lo: number, hi: number): number
	local function d2(t: number): number
		return (Trajectory.positionAt(traj, t) - s).Magnitude ^ 2
	end
	local function dd(t: number): number
		local p = Trajectory.positionAt(traj, t) - s
		return p:Dot(Trajectory.velocityAt(traj, t))
	end
	local best, bestD = lo, d2(lo)
	if d2(hi) < bestD then
		best, bestD = hi, d2(hi)
	end
	local n = math.ceil((hi - lo) / 1e-3)
	for i = 1, n do
		local a, b = lo + (i - 1) * (hi - lo) / n, lo + i * (hi - lo) / n
		if dd(a) < 0 and dd(b) >= 0 then
			for _ = 1, 60 do
				local m = (a + b) / 2
				if dd(m) < 0 then
					a = m
				else
					b = m
				end
			end
			local t = (a + b) / 2
			if d2(t) < bestD then
				best, bestD = t, d2(t)
			end
		end
	end
	return best
end

local function withStep(step: number, fn: () -> ())
	local was = BotBrain.INTERCEPT_STEP
	BotBrain.INTERCEPT_STEP = step
	local ok, err = pcall(fn)
	BotBrain.INTERCEPT_STEP = was
	if not ok then
		error(err, 0)
	end
end

local function withFlag(v: number, fn: () -> ())
	local was = Tune.get("Bot.ReceiveAtSweet")
	Tune.set("Bot.ReceiveAtSweet", v)
	local ok, err = pcall(fn)
	Tune.set("Bot.ReceiveAtSweet", was)
	if not ok then
		error(err, 0)
	end
end

local function newBody(pos: Vector3): Body
	return {
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BotBrain.netFacing(SIDE),
		side = SIDE,
		air = nil,
		lastAir = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = false,
		stance = false,
		dive = nil,
		press = nil,
		task = nil,
		passive = false,
	}
end

local function adapter(presses: { number }): BotDriver.Adapter
	return {
		staminaValue = function(): number
			return 100
		end,
		stamina = function(_dt: number, _g: number, _sprinting: boolean) end,
		jumpCharge = function(charge: number, _g: number): number
			return charge
		end,
		diveAllowed = function(_g: number): boolean
			return true
		end,
		takeoff = function(_g: number, _info: BotDriver.Takeoff) end,
		landed = function(_air: BotDriver.Air, _held: boolean, _g: number) end,
		grounded = function(_g: number) end,
		dove = function(_g: number, _predive: boolean) end,
		toss = function(task: Task, _g: number)
			task.tossAt = nil
		end,
		pressAllowed = function(_task: Task, _kind: string, _g: number): boolean
			return true
		end,
		pressed = function(_kind: string, g: number)
			table.insert(presses, g)
		end,
		pressExpired = function(_kind: string) end,
		finish = function(_g: number) end,
	}
end

-- The steep / pass / drive scenes: the bot at (20, STAND, 0) facing -X (toward the setter); the ball passes 0.3 stud
-- to the side of the sweet point at T, coming from the net side and descending at `deg` at `speed`.
local ROOT = Vector3.new(20, STAND, 0)
local FACE = Vector3.new(-1, 0, 0)
local T = 1

local function scene(deg: number, speed: number): (Trajectory.Trajectory, Vector3)
	local s = BotBrain.receiveSweet(ROOT, FACE)
	local r = math.rad(deg)
	local v = Vector3.new(math.cos(r) * speed, -math.sin(r) * speed, 0) -- toward +X (at the bot, which faces -X)
	return through(s + Vector3.new(0, 0, 0.3), v, T), s
end

return function(test)
	test("T-260 row 1: Bot.ReceiveSweet is the ReceiveContact pose's forearm-mid (FK)", function()
		local root = CFrame.lookAt(Vector3.new(0, STAND, 0), Vector3.new(10, STAND, 0))
		local pose = PoseMath.footPlant(PoseMath.expand(Config.Anim.Poses.ReceiveContact))
		local torso = ArmReach.torsoFrame(root, pose, ArmReach.T062)
		local fp = ArmReach.platformPoint(torso, pose, ArmReach.T062, Config.Anim.ReceiveContact.Proximal)
		local l = root:PointToObjectSpace(fp)
		local s = Config.Bot.ReceiveSweet
		expect.near(s.fwd, -l.Z, 1e-3, "fwd = the FK forearm-mid")
		expect.near(s.up, l.Y, 1e-3, "up = the FK forearm-mid")
		expect.near(l.X, 0, 1e-3, "on the body's midline")
		for _, deg in { 0, 37, 90, 200 } do
			local f = Vector3.new(math.cos(math.rad(deg)), 0, math.sin(math.rad(deg)))
			local p = BotBrain.receiveSweet(Vector3.new(4, 9, -2), f * 3 + Vector3.new(0, 5, 0))
			local want = Vector3.new(4, STAND, -2) + f * s.fwd + Vector3.new(0, s.up, 0)
			expect.vecNear(p, want, 1e-5, `yaw {deg}: the root's yaw only, at standing height`)
		end
	end)

	test(
		"T-260 row 2: receivePressT is the nearest point inside the window (steep / pass / drive x speed x fps)",
		function()
			local n = 0
			for _, deg in { 60, 30, 10 } do
				for _, speed in { 30, 70, 120 } do
					local traj, s = scene(deg, speed)
					-- the window: the ball 1.2 studs of travel before the sweet point to 0.8 after (a box's span)
					local span = 2 / speed
					for _, fps in FPS do
						withStep(1 / fps, function()
							for _, phase in { 0, 0.37, 0.81 } do
								local tFrom = T - 1.2 / speed - phase / fps
								local tTo = tFrom + span
								local got = BotBrain.receivePressT(traj, ROOT, FACE, tFrom, tTo, s)
								local want = nearestT(traj, s, tFrom, tTo)
								n += 1
								expect.truthy(
									got >= tFrom - 1e-12 and got <= tTo + 1e-12,
									`{deg}/{speed}/{fps}: in the window`
								)
								expect.truthy(
									math.abs(got - want) <= 1 / 240,
									`{deg} deg {speed} st/s 1/{fps} phase {phase}: {got} vs the nearest {want}`
								)
								if deg == 60 then
									expect.truthy(
										got - tFrom >= 0.6 * 1.2 / speed,
										`steep: pressed after the entry ({got - tFrom})`
									)
								end
							end
						end)
					end
				end
			end
			expect.equal(n, 81, "rows")
		end
	)

	test("T-260 row 3: entry already nearest -> tFrom; leaves before the sweet point -> tTo", function()
		for _, fps in FPS do
			withStep(1 / fps, function()
				for _, deg in { 60, 30, 10 } do
					local traj, s = scene(deg, 40)
					local tq = nearestT(traj, s, T - 0.2, T + 0.2)
					-- moving away from the sweet point for the whole window
					local a, b = tq + 0.02, tq + 0.15
					expect.equal(
						BotBrain.receivePressT(traj, ROOT, FACE, a, b, s),
						a,
						`{deg}/{fps}: entry nearest`
					)
					-- still coming in when the window ends
					local c, d = tq - 0.15, tq - 0.02
					expect.equal(
						BotBrain.receivePressT(traj, ROOT, FACE, c, d, s),
						d,
						`{deg}/{fps}: the last sample`
					)
					-- an empty window
					expect.equal(BotBrain.receivePressT(traj, ROOT, FACE, a, a, s), a, "empty window")
				end
			end)
		end
	end)

	test("T-260 row 4: receiveWindowEnd is the last in-box sample minus one step", function()
		local margin = Tune.get("Bot.ReceiveBoxMargin")
		local checked = 0
		for _, fps in FPS do
			withStep(1 / fps, function()
				local step = 1 / fps
				for _, deg in { 75, 60, 45, 30 } do
					for _, speed in { 30, 60 } do
						local traj, s = scene(deg, speed)
						-- the first sample (on this grid) in the box
						local tFrom: number? = nil
						for i = 0, math.floor(1.5 * fps) do
							local t = T - 0.6 + i * step
							if BotBrain.receiveHolds(Trajectory.positionAt(traj, t), ROOT, FACE, margin) then
								tFrom = t
								break
							end
						end
						if tFrom then
							checked += 1
							local tTo = BotBrain.receiveWindowEnd(traj, ROOT, FACE, tFrom, margin)
							expect.truthy(tTo >= tFrom, "never before the entry")
							local k = math.floor((tTo - tFrom) / step + 0.5)
							for i = 0, k + 1 do
								local p = Trajectory.positionAt(traj, tFrom + i * step)
								expect.truthy(
									BotBrain.receiveHolds(p, ROOT, FACE, margin),
									`{deg}/{speed}/{fps}: sample {i} of {k + 1} in the box`
								)
							end
							local after = Trajectory.positionAt(traj, tFrom + (k + 2) * step)
							expect.truthy(
								not BotBrain.receiveHolds(after, ROOT, FACE, margin) or after.Y < 0.94,
								`{deg}/{speed}/{fps}: the sample after the window is out`
							)
						end
					end
				end
				-- out of the box at tFrom: the window is just tFrom
				local traj = through(Vector3.new(0, 30, 40), Vector3.new(1, 0, 0), T)
				expect.equal(BotBrain.receiveWindowEnd(traj, ROOT, FACE, T, margin), T, "out at tFrom")
			end)
		end
		expect.truthy(checked >= 18, `{checked} scenes in the box`)
	end)

	test(
		"T-260 row 5: receivePressAt: flag 0 = t - 0.05 + jitter; flag 1 = the sweet press clamped to the window",
		function()
			local margin = Tune.get("Bot.ReceiveBoxMargin")
			local traj, s = scene(60, 40)
			local tIn = nearestT(traj, s, T - 0.3, T + 0.3) - 0.1
			while not BotBrain.receiveHolds(Trajectory.positionAt(traj, tIn), ROOT, FACE, margin) do
				tIn += 0.005
			end
			withFlag(0, function()
				for _, j in { 0, 0.004, -0.007 } do
					expect.equal(BotBrain.receivePressAt(traj, tIn, ROOT, FACE, j), tIn - 0.05 + j, "flag 0")
				end
			end)
			withFlag(1, function()
				expect.equal(
					BotBrain.receivePressAt(traj, tIn, nil, FACE, 0.003),
					tIn - 0.05 + 0.003,
					"no box root: old"
				)
				expect.equal(
					BotBrain.receivePressAt(nil, tIn, ROOT, FACE, 0.003),
					tIn - 0.05 + 0.003,
					"no traj: old"
				)
				local tTo = BotBrain.receiveWindowEnd(traj, ROOT, FACE, tIn, margin)
				local sweet = BotBrain.receivePressT(traj, ROOT, FACE, tIn, tTo, s)
				expect.truthy(sweet > tIn + 0.02, `the sweet press is later than the entry ({sweet - tIn})`)
				expect.equal(BotBrain.receivePressAt(traj, tIn, ROOT, FACE, 0), sweet, "flag 1, no jitter")
				expect.near(
					BotBrain.receivePressAt(traj, tIn, ROOT, FACE, 0.004),
					math.min(sweet + 0.004, tTo),
					1e-12,
					"+ jitter"
				)
				expect.equal(
					BotBrain.receivePressAt(traj, tIn, ROOT, FACE, -5),
					tIn,
					"never before the entry"
				)
				expect.equal(
					BotBrain.receivePressAt(traj, tIn, ROOT, FACE, 5),
					tTo,
					"never after the last in-box sample"
				)
			end)
		end
	)

	test(
		"T-260 row 6: end to end, one press per ball, the touch at the press, nearer the platform (30 / 60 / 144)",
		function()
			withFlag(1, function()
				local scenes = 0
				local lower = 0
				for _, start in { Vector3.new(-15, 9, 0), Vector3.new(-12, 12, 6), Vector3.new(-18, 7, -5) } do
					for _, land in { Vector3.new(22, STAND, 2), Vector3.new(26, STAND, -4) } do
						local flight = 1.25
						local v = (land - start) / flight + Vector3.new(0, 0.5 * G * flight, 0)
						local traj = Trajectory.new(start, v, 0, nil, G, 0)
						local from = Vector3.new(24, STAND, 0)
						local ic = BotBrain.receiveIntercept(traj, from, 0, 3, SIDE, SETTER, function(root)
							return 0.12 + (flat(root) - flat(from)).Magnitude / 24.4
						end)
						expect.truthy(ic ~= nil, `planned {start} -> {land}`)
						local i = ic :: BotBrain.Intercept
						local face = facingFor(i.ball, SETTER)
						-- receiveTask's press: a sweet intercept (A-266) at its t, else the entry window's sweet point
						local margin = Tune.get("Bot.ReceiveBoxMargin")
						local pressAt = if i.sweet
							then BotBrain.receiveSweetPressAt(traj, i.t, i.root, face, 0)
							else BotBrain.receivePressAt(traj, i.t, i.root, face, 0)
						local tFrom = BotBrain.receiveWindowStart(traj, i.root, face, i.t, margin)
						local tTo = BotBrain.receiveWindowEnd(traj, i.root, face, i.t, margin)
						expect.truthy(pressAt >= tFrom and pressAt <= tTo, "inside the window")
						local sweet = BotBrain.receiveSweet(i.root, face)
						local atPress = Trajectory.positionAt(traj, pressAt)
						local atEntry = Trajectory.positionAt(traj, tFrom)
						expect.truthy(
							(atPress - sweet).Magnitude <= (atEntry - sweet).Magnitude + 1e-9,
							"nearer the platform than at the box entry"
						)
						if atPress.Y < atEntry.Y - 0.25 then
							lower += 1
						end
						scenes += 1
						for _, fps in FPS do
							local dt = 1 / fps
							local presses: { number } = {}
							local a = adapter(presses)
							local b = newBody(from)
							b.task = {
								kind = "receive",
								goal = i.root,
								goalAt = i.t - 0.1,
								facing = face,
								pressKind = "Receive",
								pressAt = pressAt,
								aim = face,
								charge = 0,
								stanceFrom = i.t - BotBrain.STANCE_LEAD,
							}
							local g = 0
							local pressFrom: number? = nil
							local bodyAt: Vector3? = nil
							while g < tTo + 0.3 do
								local g1 = g + dt
								BotDriver.stepBody(b, a, g, g1)
								if b.press and pressFrom == nil then
									pressFrom = b.press.from
									bodyAt = b.pos
								end
								g = g1
							end
							expect.equal(#presses, 1, `{fps} fps: one press for the ball`)
							expect.near(presses[1], pressAt, 1e-9, `{fps} fps: the press at pressAt`)
							expect.near(
								pressFrom :: number,
								pressAt,
								1e-9,
								`{fps} fps: the buffer from pressAt`
							)
							local root = bodyAt :: Vector3
							expect.truthy(
								(flat(root) - flat(i.root)).Magnitude < 1e-3,
								`{fps} fps: the body on its goal`
							)
							local hit = TouchMath.receiveSweepFraction(
								atPress,
								atPress,
								CFrame.new(root, root + face),
								1,
								0
							)
							expect.truthy(
								hit ~= nil,
								`{fps} fps: the ball in the box at the press (the touch is the press)`
							)
						end
					end
				end
				expect.equal(scenes, 6, "scenes")
				expect.truthy(lower >= 3, `{lower} of 6 touches >= 0.25 lower than the box entry`)
			end)
		end
	)
	-- A-266 scenes: the ball passes Q (on our side, at the sweet height) at T descending at `deg` at `speed`, coming
	-- from the net; the bot starts at FROM; the pass target is the setter.
	local SWEET_Y = STAND + Config.Bot.ReceiveSweet.up
	local FROM = Vector3.new(21.8, STAND, 1.7) -- near the scenes' sweet root (the ball over the sweet point at T)
	-- the plan time: when the scene's arc last rose above the floor before T (it passes under the floor earlier)
	local function nowOf(traj: Trajectory.Trajectory): number
		local t = T
		while t > 0 and Trajectory.positionAt(traj, t - 1 / 240).Y > 1 do
			t -= 1 / 240
		end
		return t
	end
	local function a266scene(deg: number, speed: number): Trajectory.Trajectory
		local r = math.rad(deg)
		local v = Vector3.new(math.cos(r) * speed, -math.sin(r) * speed, 0)
		return through(Vector3.new(20, SWEET_Y, 1.5), v, T)
	end
	local function runCost(root: Vector3): number
		return 0.12 + (flat(root) - flat(FROM)).Magnitude / 24.4
	end
	local function sweetIc(traj: Trajectory.Trajectory, costOf: (Vector3) -> number): BotBrain.Intercept?
		local ic: BotBrain.Intercept? = nil
		withFlag(1, function()
			ic = BotBrain.receiveIntercept(traj, FROM, nowOf(traj), 3, SIDE, SETTER, costOf)
		end)
		return ic
	end

	test(
		"T-260 row 7 (A-266): flag 1 picks the root for the press: the ball over the sweet point, in the band, in the box",
		function()
			local margin = Tune.get("Bot.ReceiveBoxMargin")
			local band = Tune.get("Bot.ReceiveSweetBand")
			local n = 0
			for _, deg in { 60, 30, 10 } do
				for _, speed in { 30, 70, 120 } do
					local traj = a266scene(deg, speed)
					for _, fps in FPS do
						withStep(1 / fps, function()
							local ic = sweetIc(traj, runCost)
							expect.truthy(ic ~= nil, `{deg}/{speed}/{fps}: planned`)
							local i = ic :: BotBrain.Intercept
							expect.truthy(i.sweet == true, `{deg}/{speed}/{fps}: a sweet candidate exists`)
							expect.truthy(
								math.abs(i.ball.Y - SWEET_Y) <= band + 1e-9,
								`{deg}/{speed}/{fps}: in the band ({i.ball.Y - SWEET_Y})`
							)
							local face = facingFor(i.ball, SETTER)
							local sweet = BotBrain.receiveSweet(i.root, face)
							expect.truthy(
								(flat(i.ball) - flat(sweet)).Magnitude <= 0.05,
								`{deg}/{speed}/{fps}: over the sweet point ({(flat(i.ball) - flat(sweet)).Magnitude})`
							)
							expect.truthy(BotBrain.receiveHolds(i.ball, i.root, face, margin), "in the box")
							expect.truthy(runCost(i.root) <= i.t - 0.1 - nowOf(traj), "reached by t - 0.1")
							-- the earliest: no earlier sample on this grid is a makeable candidate
							local tPrev = i.t - 1 / fps
							local pPrev = Trajectory.positionAt(traj, tPrev)
							if
								math.abs(pPrev.Y - SWEET_Y) <= band
								and tPrev > nowOf(traj) + BotLimits.reaction()
							then
								local f = facingFor(pPrev, SETTER)
								local r = Vector3.new(pPrev.X, STAND, pPrev.Z)
									- f * Config.Bot.ReceiveSweet.fwd
								expect.truthy(
									runCost(r) > tPrev - 0.1 - nowOf(traj)
										or not BotBrain.receiveHolds(pPrev, r, f, margin),
									`{deg}/{speed}/{fps}: the sample before was not makeable`
								)
							end
							-- the press: t itself at no jitter, clamped into the root's box window with jitter
							expect.equal(
								BotBrain.receiveSweetPressAt(traj, i.t, i.root, face, 0),
								i.t,
								"press at t"
							)
							local lo = BotBrain.receiveWindowStart(traj, i.root, face, i.t, margin)
							local hi = BotBrain.receiveWindowEnd(traj, i.root, face, i.t, margin)
							for _, j in { -5, -0.01, 0.01, 5 } do
								local at = BotBrain.receiveSweetPressAt(traj, i.t, i.root, face, j)
								expect.truthy(
									at >= lo - 1e-12 and at <= hi + 1e-12,
									`jitter {j}: inside the window`
								)
								expect.truthy(
									BotBrain.receiveHolds(
										Trajectory.positionAt(traj, at),
										i.root,
										face,
										margin
									) or math.abs(at - i.t) < 1e-12,
									`jitter {j}: the ball in the box at the press`
								)
							end
							n += 1
						end)
					end
				end
			end
			expect.equal(n, 27, "rows")
		end
	)

	test("T-260 row 8 (A-266): a candidate the bot can't reach in time is skipped for a later one", function()
		local band = Tune.get("Bot.ReceiveSweetBand")
		for _, fps in FPS do
			withStep(1 / fps, function()
				for _, deg in { 60, 30 } do
					local traj = a266scene(deg, 30)
					local first = sweetIc(traj, runCost) :: BotBrain.Intercept
					expect.truthy(first ~= nil and first.sweet == true, "the free pick")
					-- a bot that needs the time up to one step after the free pick's (+ 0.1)
					local late = first.t + 1 / fps
					local ic = sweetIc(traj, function(_root: Vector3): number
						return late - 0.1 - nowOf(traj)
					end)
					expect.truthy(ic ~= nil, `{deg}/{fps}: planned`)
					local i = ic :: BotBrain.Intercept
					expect.truthy(i.sweet == true, `{deg}/{fps}: still a sweet candidate`)
					expect.truthy(i.t >= late - 1e-9, `{deg}/{fps}: a later sample ({i.t} vs {late})`)
					expect.truthy(math.abs(i.ball.Y - SWEET_Y) <= band + 1e-9, "in the band")
				end
			end)
		end
	end)

	test(
		"T-260 row 9 (A-266): no makeable candidate -> the entry root (flag 0's intercept), its committed press",
		function()
			local margin = Tune.get("Bot.ReceiveBoxMargin")
			for _, fps in FPS do
				withStep(1 / fps, function()
					-- the plan ends before the ball comes down into the band (the first descending sample in it)
					local traj = a266scene(60, 30)
					local firstBand: number? = nil
					for k = 1, 400 do
						local t = nowOf(traj) + k / 240
						if
							Trajectory.velocityAt(traj, t).Y < 0
							and Trajectory.positionAt(traj, t).Y
								<= SWEET_Y + Tune.get("Bot.ReceiveSweetBand")
						then
							firstBand = t
							break
						end
					end
					local untilT = (firstBand :: number) - 1e-3
					local got: BotBrain.Intercept? = nil
					local old: BotBrain.Intercept? = nil
					withFlag(1, function()
						got =
							BotBrain.receiveIntercept(traj, FROM, nowOf(traj), untilT, SIDE, SETTER, runCost)
					end)
					withFlag(0, function()
						old =
							BotBrain.receiveIntercept(traj, FROM, nowOf(traj), untilT, SIDE, SETTER, runCost)
					end)
					expect.truthy(old ~= nil, `{fps}: the entry intercept exists`)
					local g, o = got :: BotBrain.Intercept, old :: BotBrain.Intercept
					expect.truthy(g ~= nil and not g.sweet, `{fps}: the fallback is not sweet`)
					expect.equal(g.t, o.t, "the entry's t")
					expect.equal(g.root, o.root, "the entry's root")
					-- its press is the committed receivePressAt (nearest the sweet point inside the entry's window)
					withFlag(1, function()
						local face = facingFor(g.ball, SETTER)
						local tTo = BotBrain.receiveWindowEnd(traj, g.root, face, g.t, margin)
						local want = BotBrain.receivePressT(
							traj,
							g.root,
							face,
							g.t,
							tTo,
							BotBrain.receiveSweet(g.root, face)
						)
						expect.equal(
							BotBrain.receivePressAt(traj, g.t, g.root, face, 0),
							want,
							"the committed press"
						)
					end)
					-- a dig too fast and flat to reach: never sweet, the same as flag 0
					local hard = through(Vector3.new(30, SWEET_Y, 9), Vector3.new(90, -8, 0), T)
					local hg: BotBrain.Intercept? = nil
					local ho: BotBrain.Intercept? = nil
					withFlag(1, function()
						hg = BotBrain.receiveIntercept(hard, FROM, T - 0.1, 3, SIDE, SETTER, runCost)
					end)
					withFlag(0, function()
						ho = BotBrain.receiveIntercept(hard, FROM, T - 0.1, 3, SIDE, SETTER, runCost)
					end)
					expect.truthy(hg == nil or not hg.sweet, "the hard ball is not a sweet pick")
					expect.equal(hg and hg.t, ho and ho.t, "the hard ball: flag 0's intercept")
				end)
			end
		end
	)
end
