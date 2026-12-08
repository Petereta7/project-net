--!strict
-- T-212 part C: stance, split step, landings and take-off by real technique (docs/research/library/technique-audit/
-- stance_movement.md §1, §3, §7, §8; faults 2, 3, 4, 5). FK on the T062 rig (tests/RigFK, root at the origin facing -Z,
-- feet on Y 0), the pose as BodyAnimator writes it (PoseMath.footPlant). Client pose only: no movement speed, jump,
-- timing or root change (row 6 pins it). Items 1 / 2 of the task (the direction-aware Move hold, the shuffle cadence)
-- are paused by T-215 and not here. Rows:
--   1. Ready (item 3): lower (knee ~130 deg, head down), soles on the floor, weight on the balls of the feet, hands at
--      waist height above the knees and <= 3.0 apart (elbows in); PoseGuard clean;
--   2. the split step's cue (item 4, SplitStepCue): the other side's Spike / Serve contact, on the floor in Ready /
--      Stance, once per contact; junk payloads say no; the attack side from v0 (a net contact a hair past the plane);
--      rule 3: the contact at -3 .. +3 frames around a touchdown and a Run -> Ready change fires exactly from frame 0,
--      and the additive is off zero on the next frame at 30 / 60 / 144;
--   3. the split step's keys (item 4): a small unweighting (soles lift <= 0.10), a drop that lands wider than the hold
--      and adds no sink (each sole >= the hold's - 0.02) over Ready and Stance; 0.20 s (up 0.07, down 0.13); every joint
--      <= 12 deg a frame at 30 / 60 / 144;
--   4. landings (item 5): feet at shoulder width (1.8 .. 1.95) at the key at every LandScale, soles within 0.05, the
--      fall already >= 1.8 wide; the low point at 0.19 +- 0.02 s at 30 / 60 / 144 and the rise >= 0.2 s after it;
--   5. take-off (item 5, A-221): hips / Root / knees / ankles within 5 deg and the hip height within 0.05 of the key by the
--      legs' Ends (the first frame at or after the latest of Hips / RootOffset / Knees / Ankles, <= 0.15 s: Takeoff,
--      ApproachTakeoff, BlockTakeoff), the arm >= 10 deg from its key at the hips' End (still rising), and every
--      leg step <= 720 deg/s (T-214's 12 deg a 60 fps frame) over the whole shot from the full dip at 30 / 60 / 144;
--   6. source: the movement speeds and jump heights pinned, and Config.Anim's poses / one-shots read only by pose code;
--   7. mutation rows: the pre-T-212 values fail rows 1, 3, 4 and 5; a cue on our own side / any hold fails row 2; A-221:
--      T-212's QuadOut 0.04 / 0.05 / 0.06, today's Ends under QuadOut and Linear with the hips at 0.12 fail row 5's step.
--   8. (part A) our own press (entering Stance) plays SplitDrop: no hop (no sole over the hold's, 1/1200 s), a wider
--      no-sink drop that loads the knees, <= 12 deg a frame at 30 / 60 / 144; never over a running split; rule 3 around
--      the end of the opponent's split at -3 .. +3 frames;
--   9. (part A) the opponent's SplitStep replacing a running SplitDrop at every drop frame: the replace frame draws what
--      was on screen (Root move 0), every joint <= 12 deg a frame, the Root <= 1.25 x the split's own speed; mutant: no
--      carry moves the Root >= 0.1 in the replace frame;
--  10. (part A) source needles (splitOnContact defined + called live and in the replay, SplitStep started only there,
--      pressShot / carryWeight used, splitT0 checkpointed, the old press cue gone) + AnimSource keeps a recorded p0.
-- Mutations by hand (each seen failing, then reverted): see the STATUS-C entry for T-212 part C and STATUS-A's part A.

local fs = require("@lune/fs")
local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local SplitStepCue = require("../src/shared/SplitStepCue")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local expect = require("./expect")

type Pose = PoseMath.Pose

local POSES = Config.Anim.Poses
local SHOTS = Config.Anim.OneShots
local FPS = { 30, 60, 144 }
local LEG = RigFK.leg()

local function fmt(x: number): string
	return string.format("%.3f", x)
end

local function with(base: any, over: { [string]: any }): any
	local t = table.clone(base)
	for k, v in over do
		t[k] = v
	end
	return t
end

local function E(def: any): Pose
	return PoseMath.expand(def)
end

-- The pre-T-212 values (the mutation rows).
local OLD = {
	Ready = with(POSES.Ready, {
		Root = { pitch = -8, offset = Vector3.new(0, -0.15, -0.05) },
		Shoulders = { pitch = 45, roll = 10, yaw = 10 },
		Elbows = { pitch = 60 },
		Hips = { pitch = 30, roll = 24, yaw = 3 },
		Knees = { pitch = -40 },
	}),
	SplitUp = { Root = { offset = Vector3.new(0, 0.15, 0) }, Knees = { pitch = 15 } },
	SplitDown = { Root = { offset = Vector3.new(0, -0.1, 0) }, Knees = { pitch = -10 } },
	SplitStep = with(SHOTS.SplitStep, {
		Duration = 0.12,
		Keys = {
			{ t = 0, pose = "@zero" },
			{ t = 0.04, pose = "SplitUp" },
			{ t = 0.08, pose = "SplitDown" },
			{ t = 0.12, pose = "@zero" },
		},
	}),
	Landing = with(POSES.Landing, { Hips = { pitch = 70, roll = 17 } }),
	FlightFall = with(POSES.FlightFall, { Hips = { pitch = 22, roll = 11 } }),
	LandingShot = with(SHOTS.Landing, {
		Duration = 0.35,
		Keys = {
			{ t = 0, pose = "@from" },
			{ t = 0.08, pose = "Landing" },
			{ t = 0.35, pose = "@hold", Easing = "QuadInOut" },
		},
		Ends = { Knees = 0.11, Hips = 0.13, Root = 0.13, Waist = 0.13 },
	}),
	TakeoffShot = with(SHOTS.Takeoff, {
		Delays = { Knees = 0.03, Ankles = 0.06 },
		Ends = { Knees = 0.13, Ankles = 0.15, Shoulders = 0.15, Elbows = 0.15 },
	}),
	-- A-221's mutants: T-212 part C's take-off (QuadOut, legs straight by 0.04 / 0.05 / 0.06)
	T212Takeoff = with(SHOTS.Takeoff, {
		Keys = {
			{ t = 0, pose = "@from" },
			{ t = 0.1, pose = "Takeoff" },
			{ t = 0.15, pose = "Takeoff" },
			{ t = 0.35, pose = "@hold" },
		},
		Ends = {
			Hips = 0.04,
			RootOffset = 0.04,
			Knees = 0.05,
			Ankles = 0.06,
			Shoulders = 0.15,
			Elbows = 0.15,
		},
	}),
}

-- A one-shot sampled like BodyAnimator.sampleOneShot at full weight (@zero = the additive's empty pose; `poses` overrides
-- a key's pose by name).
local function sampleShot(def: any, from: Pose, hold: Pose, t: number, poses: { [string]: any }?): Pose
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		local pose: Pose = if k.pose == "@from"
			then from
			elseif k.pose == "@hold" then hold
			elseif k.pose == "@zero" then {}
			else E((poses and poses[k.pose]) or POSES[k.pose])
		keys[i] = { t = k.t, pose = pose, easing = k.Easing }
	end
	return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
end

local function jointAngle(name: string, a: Pose, b: Pose): number
	local ca = PoseMath.toCFrame(name, a[name] or {})
	local _, angle = ca:ToObjectSpace(PoseMath.toCFrame(name, b[name] or {})):ToAxisAngle()
	return math.deg(math.abs(angle))
end

type Body = {
	soleL: number,
	soleR: number,
	feet: number, -- foot centres apart, floor plane
	handY: number,
	handsApart: number,
	kneeY: number,
	kneeAngle: number, -- included, left leg (180 = straight)
	head: number,
	com: number,
	guards: { string },
}

local function body(pose: Pose): Body
	local rig, j = RigFK.fk(PoseMath.footPlant(pose), nil, RigBalance.RIG)
	local lf, rf = rig.LeftFoot, rig.RightFoot
	local lh, rh = rig.LeftHand.cf.Position, rig.RightHand.cf.Position
	local a, b = (j.LeftHip - j.LeftKnee).Unit, (j.LeftAnkle - j.LeftKnee).Unit
	local d = lf.cf.Position - rf.cf.Position
	return {
		soleL = lf.cf.Position.Y - lf.size.Y / 2,
		soleR = rf.cf.Position.Y - rf.size.Y / 2,
		feet = Vector3.new(d.X, 0, d.Z).Magnitude,
		handY = (lh.Y + rh.Y) / 2,
		handsApart = (lh - rh).Magnitude,
		kneeY = (j.LeftKnee.Y + j.RightKnee.Y) / 2,
		kneeAngle = math.deg(math.acos(math.clamp(a:Dot(b), -1, 1))),
		head = rig.Head.cf.Position.Y,
		com = RigBalance.comPercent(rig),
		guards = PoseGuard.check(rig),
	}
end

-- Row 1 bars.
local IDLE_HEAD = body(E(POSES.Idle)).head
local function readyFails(def: any): { string }
	local b = body(E(def))
	local out = {}
	local function bar(ok: boolean, msg: string)
		if not ok then
			table.insert(out, msg)
		end
	end
	bar(
		b.soleL >= -0.02 and b.soleL <= 0.03 and b.soleR >= -0.02 and b.soleR <= 0.03,
		`soles {fmt(b.soleL)} / {fmt(b.soleR)} (-0.02 .. 0.03)`
	)
	bar(b.kneeAngle >= 125 and b.kneeAngle <= 135, `knee {fmt(b.kneeAngle)} deg (125 .. 135)`)
	bar(IDLE_HEAD - b.head >= 0.3, `head {fmt(IDLE_HEAD - b.head)} below Idle (>= 0.3)`)
	bar(b.com >= 76, `COM {fmt(b.com)} % heel-to-toe (>= 76)`)
	bar(b.handY >= 2.2 and b.handY <= 2.5, `hands Y {fmt(b.handY)} (2.2 .. 2.5: waist height)`)
	bar(b.handY >= b.kneeY + 0.8, `hands {fmt(b.handY - b.kneeY)} above the knees (>= 0.8)`)
	bar(b.handsApart <= 3.0, `hands {fmt(b.handsApart)} apart (<= 3.0: elbows in)`)
	bar(#b.guards == 0, table.concat(b.guards, "; "))
	return out
end

-- Row 3: the split step over `holdDef`, its keys and shot from `poses` / `shot` (default Config's).
local function splitFails(holdDef: any, poses: { [string]: any }?, shot: any?): { string }
	local def = shot or SHOTS.SplitStep
	local base = E(holdDef)
	local b0 = body(base)
	local up = body(PoseMath.addRaw(base, sampleShot(def, {}, {}, def.Keys[2].t, poses)))
	local down = body(PoseMath.addRaw(base, sampleShot(def, {}, {}, def.Keys[3].t, poses)))
	local out = {}
	local function bar(ok: boolean, msg: string)
		if not ok then
			table.insert(out, msg)
		end
	end
	local lift = math.max(up.soleL - b0.soleL, up.soleR - b0.soleR)
	bar(lift > 0 and lift <= 0.10, `hop lifts the soles {fmt(lift)} (0 .. 0.10)`)
	bar(down.feet > b0.feet + 0.05, `drop lands {fmt(down.feet)} wide on a base of {fmt(b0.feet)} (wider)`)
	bar(
		down.soleL >= math.min(b0.soleL, 0) - 0.02 and down.soleR >= math.min(b0.soleR, 0) - 0.02,
		`drop soles {fmt(down.soleL)} / {fmt(down.soleR)} on a base of {fmt(b0.soleL)} / {fmt(b0.soleR)} (no added sink)`
	)
	bar(down.kneeAngle < b0.kneeAngle, `drop loads the knees ({fmt(down.kneeAngle)} vs {fmt(b0.kneeAngle)})`)
	return out
end

return function(test: any)
	do
		test(
			"1. Ready: lower, soles down, weight forward, hands at the waist above the knees, <= 3.0 apart",
			function()
				local fails = readyFails(POSES.Ready)
				expect.equal(#fails, 0, table.concat(fails, "; "))
				local b = body(E(POSES.Ready))
				print(
					`  [T-212 Ready] knee {fmt(b.kneeAngle)} soles {fmt(b.soleL)} / {fmt(b.soleR)} head {fmt(
						b.head
					)} (Idle {fmt(IDLE_HEAD)}) COM {fmt(b.com)} % feet {fmt(b.feet)} hands Y {fmt(
						b.handY
					)} apart {fmt(b.handsApart)}`
				)
			end
		)

		test(
			"2. cue: the other side's Spike / Serve, on the floor in Ready / Stance, once per contact",
			function()
				local function fire(
					kind: any,
					side: any,
					mine: any,
					hold: any,
					air: boolean,
					last: number?
				): boolean
					return SplitStepCue.shouldFire(
						{ kind = kind, contactSide = side, t0 = 10 },
						mine,
						hold,
						air,
						last
					)
				end
				for _, kind in { "Spike", "Serve" } do
					for _, hold in { "Ready", "Stance" } do
						expect.equal(fire(kind, "B", "A", hold, false), true, `{kind} from B, A in {hold}`)
						expect.equal(fire(kind, "A", "B", hold, false), true, `{kind} from A, B in {hold}`)
						expect.equal(fire(kind, "A", "A", hold, false), false, `own side's {kind}`)
						expect.equal(fire(kind, "B", "A", hold, true), false, `{kind} while airborne`)
						expect.equal(
							fire(kind, "B", "A", hold, false, 10),
							false,
							`{kind} already fired for t0 10`
						)
						expect.equal(
							fire(kind, "B", "A", hold, false, 9.5),
							true,
							`{kind}, the last one was t0 9.5`
						)
					end
				end
				for _, kind in
					{ "Receive", "Set", "Block", "Feint", "Dive", "Toss", "JumpToss", "Bounce", "", 5 }
				do
					expect.equal(fire(kind, "B", "A", "Ready", false), false, `kind {kind}`)
				end
				for _, hold in
					{ "Run", "Move", "JumpCharge", "Dive", "BlockReady", "SetReady", "Idle", "None", "", nil }
				do
					expect.equal(fire("Spike", "B", "A", hold, false), false, `hold {hold}`)
				end
				expect.equal(fire("Spike", nil, "A", "Ready", false), false, "no contact side")
				expect.equal(fire("Spike", "B", nil, "Ready", false), false, "no side of ours")
				expect.equal(
					SplitStepCue.shouldFire(
						{ kind = "Spike", contactSide = "B", t0 = 0 / 0 },
						"A",
						"Ready",
						false,
						nil
					),
					false,
					"NaN t0"
				)
				expect.equal(
					SplitStepCue.shouldFire({ kind = "Spike", contactSide = "B" }, "A", "Ready", false, nil),
					false,
					"no t0"
				)
				-- the attack side from v0 (court side A is X < 0): a spike from A contacted 0.2 past the net plane, heading +X
				expect.equal(SplitStepCue.attackSide(Vector3.new(0.2, 9, 0), Vector3.new(60, -30, 0)), "A")
				expect.equal(SplitStepCue.attackSide(Vector3.new(-0.2, 9, 0), Vector3.new(-60, -30, 0)), "B")
				expect.equal(SplitStepCue.attackSide(Vector3.new(-20, 3, 0), nil), "A")
				expect.equal(SplitStepCue.attackSide(Vector3.new(20, 3, 0), Vector3.new(0, 30, 0)), "B")
				-- the payload form; junk reads as no
				local spikeFromA =
					{ kind = "Spike", p0 = Vector3.new(0.2, 9, 0), v0 = Vector3.new(60, -30, 0), t0 = 3 }
				expect.equal(
					SplitStepCue.fromPayload(spikeFromA, Vector3.new(12, 3, 0), "Stance", false, nil),
					true
				)
				expect.equal(
					SplitStepCue.fromPayload(spikeFromA, Vector3.new(-12, 3, 0), "Stance", false, nil),
					false
				)
				local jumpServe = {
					kind = "Spike",
					serve = true,
					p0 = Vector3.new(28, 11, 4),
					v0 = Vector3.new(-80, -5, 0),
					t0 = 4,
				}
				expect.equal(
					SplitStepCue.fromPayload(jumpServe, Vector3.new(-12, 3, 0), "Ready", false, nil),
					true
				)
				local junk: { any } = {
					nil,
					5,
					"x",
					{},
					{ kind = "Spike", p0 = "x", t0 = 3 },
					{ kind = 7, p0 = Vector3.new(5, 3, 0), t0 = 3 },
					{ kind = "Spike", p0 = Vector3.new(5, 3, 0), t0 = "3" },
					{ kind = "Spike", p0 = Vector3.new(5, 3, 0), v0 = "fast", t0 = 3 },
				}
				for i = 1, 8 do
					local ok, res =
						pcall(SplitStepCue.fromPayload, junk[i], Vector3.new(-12, 3, 0), "Ready", false, nil)
					expect.truthy(ok, `junk {i} errors: {res}`)
					-- a junk v0 falls back to p0 (X 5 = side B), which is still a valid attack from B: only row 8 may fire
					expect.equal(res, i == 8, `junk {i}`)
				end
				expect.equal(SplitStepCue.fromPayload(spikeFromA, nil, "Ready", false, nil), false, "no root")
			end
		)

		test(
			"2. rule 3: a contact -3 .. +3 frames around a touchdown / Run -> Ready fires from frame 0, the pose starts next frame",
			function()
				for _, fps in FPS do
					-- the state change happens at frame 0: airborne -> on the floor (in Stance), and Run -> Ready
					local changes = {
						touchdown = function(f: number): (string, boolean)
							return "Stance", f < 0
						end,
						stop = function(f: number): (string, boolean)
							return if f < 0 then "Run" else "Ready", false
						end,
					}
					for name, at in changes do
						for k = -3, 3 do
							local hold, air = at(k)
							local fired = SplitStepCue.shouldFire(
								{ kind = "Spike", contactSide = "B", t0 = 1 },
								"A",
								hold,
								air,
								nil
							)
							expect.equal(fired, k >= 0, `{fps} fps {name}: contact at frame {k}`)
							-- a second copy of the same contact one frame later does nothing once it fired
							if fired then
								local hold2, air2 = at(k + 1)
								expect.equal(
									SplitStepCue.shouldFire(
										{ kind = "Spike", contactSide = "B", t0 = 1 },
										"A",
										hold2,
										air2,
										1
									),
									false,
									`{fps} fps {name}: the same contact again at frame {k + 1}`
								)
							end
						end
					end
					-- the additive is off zero on the first frame after the cue
					local first = sampleShot(SHOTS.SplitStep, {}, {}, 1 / fps)
					local y = (((first.Root or {}) :: any).offset or Vector3.zero).Y
					expect.truthy(y > 0, `{fps} fps: SplitStep Root Y {y} on its first frame`)
				end
			end
		)

		test(
			"3. split step keys: small hop, wider no-sink drop over Ready and Stance; 0.20 s; <= 12 deg a frame",
			function()
				for _, hold in { "Ready", "Stance" } do
					local fails = splitFails(POSES[hold])
					expect.equal(#fails, 0, `{hold}: {table.concat(fails, "; ")}`)
					local base = E(POSES[hold])
					local b0 = body(base)
					local down = body(PoseMath.addRaw(base, sampleShot(SHOTS.SplitStep, {}, {}, 0.13)))
					print(
						`  [T-212 split over {hold}] feet {fmt(b0.feet)} -> {fmt(down.feet)}, soles {fmt(
							b0.soleL
						)} / {fmt(b0.soleR)} -> {fmt(down.soleL)} / {fmt(down.soleR)}`
					)
				end
				local def = SHOTS.SplitStep
				expect.near(def.Duration, 0.2, 1e-9)
				expect.near(def.Keys[2].t, 0.07, 1e-9)
				expect.near(def.Keys[3].t, 0.13, 1e-9)
				expect.near(def.Keys[#def.Keys].t, def.Duration, 1e-9)
				for _, hold in { "Ready", "Stance" } do
					local base = E(POSES[hold])
					for _, fps in FPS do
						local prev = PoseMath.addRaw(base, sampleShot(def, {}, {}, 0))
						local worst, at = 0, ""
						for f = 1, math.ceil(def.Duration * fps) do
							local pose = PoseMath.addRaw(
								base,
								sampleShot(def, {}, {}, math.min(f / fps, def.Duration))
							)
							local step, joint = PoseGuard.maxStep(prev, pose)
							if step > worst then
								worst, at = step, `{joint} frame {f}`
							end
							prev = pose
						end
						expect.truthy(
							worst <= PoseGuard.STEP_MAX,
							`{hold} at {fps} fps: {fmt(worst)} deg ({at})`
						)
					end
				end
			end
		)

		-- Row 4: the landing key's feet / soles at a LandScale (as BodyAnimator: PoseMath.landingKey).
		local function landKey(def: any, s: number): Body
			return body(PoseMath.landingKey(E(def), s, LEG.thigh, LEG.shin))
		end
		local SCALES = { Config.Anim.LandScale.Min, 1, Config.Anim.LandScale.Max }
		-- the low point: the frame where the Root is lowest, from FlightFall into Ready
		local function lowPoint(def: any, fps: number): number
			local from, hold = E(POSES.FlightFall), E(POSES.Ready)
			local low, at = math.huge, 0
			for f = 0, math.floor(def.Duration * fps + 1e-9) do
				local t = f / fps
				local p = sampleShot(def, from, hold, t)
				local y = (((p.Root or {}) :: any).offset or Vector3.zero).Y
				if y < low - 1e-9 then
					low, at = y, t
				end
			end
			return at
		end

		test(
			"4. landings: shoulder-width feet at every LandScale, soles on the floor; low point ~0.19 s, the rise >= 0.2 s",
			function()
				for _, name in { "Landing", "BlockLanding" } do
					for _, s in SCALES do
						local b = landKey(POSES[name], s)
						expect.truthy(
							b.feet >= 1.8 and b.feet <= 1.95,
							`{name} x{s}: feet {fmt(b.feet)} (1.8 .. 1.95)`
						)
						expect.truthy(
							math.min(b.soleL, b.soleR) >= -0.05 and math.max(b.soleL, b.soleR) <= 0.05,
							`{name} x{s}: soles {fmt(b.soleL)} / {fmt(b.soleR)}`
						)
						expect.equal(#b.guards, 0, `{name} x{s}: {table.concat(b.guards, "; ")}`)
					end
					local def = SHOTS[name]
					for _, fps in FPS do
						local at = lowPoint(def, fps)
						expect.truthy(
							math.abs(at - 0.19) <= 0.02,
							`{name} at {fps} fps: low point {fmt(at)} s (0.19 +- 0.02)`
						)
						expect.truthy(
							def.Duration - at >= 0.2,
							`{name} at {fps} fps: rise {fmt(def.Duration - at)} s (>= 0.2)`
						)
					end
				end
				local fall = body(E(POSES.FlightFall))
				expect.truthy(
					fall.feet >= 1.8,
					`FlightFall feet {fmt(fall.feet)} (>= 1.8: no narrowing into the landing)`
				)
				print(
					`  [T-212 landing] Landing x1 feet {fmt(landKey(POSES.Landing, 1).feet)}, FlightFall {fmt(
						fall.feet
					)}, low point {fmt(lowPoint(SHOTS.Landing, 60))} s at 60 fps`
				)
			end
		)

		-- Row 5: the legs' worst distance from the take-off key at `at` (the first frame at or after it), the arm's, and
		-- the hip height's.
		local LEGS = { "Root", "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }
		local function takeoffAt(
			def: any,
			keyName: string,
			from: Pose,
			fps: number,
			at: number
		): (number, string, number, number)
			local key = E(POSES[keyName])
			local t = math.ceil(at * fps - 1e-9) / fps
			local p = sampleShot(def, from, E(POSES.Airborne), t)
			local worst, joint = 0, ""
			for _, j in LEGS do
				local a = jointAngle(j, p, key)
				if a > worst then
					worst, joint = a, j
				end
			end
			local function offsetOf(q: Pose): Vector3
				return ((q.Root or {}) :: any).offset or Vector3.zero
			end
			return worst, joint, jointAngle("RightShoulder", p, key), (offsetOf(p) - offsetOf(key)).Magnitude
		end
		-- the legs' Ends: the latest of Hips / RootOffset / Knees / Ankles
		local function legsEnd(def: any): number
			local e = def.Ends
			return math.max(e.Hips, e.RootOffset, e.Knees, e.Ankles)
		end
		-- the largest leg step a frame over the whole shot, as a share of 720 * dt (A-221: <= 1)
		local function legStep(def: any, from: Pose, fps: number): (number, string)
			local hold = E(POSES.Airborne)
			local prev = sampleShot(def, from, hold, 0)
			local worst, at = 0, ""
			for f = 1, math.ceil(def.Duration * fps - 1e-9) do
				local p = sampleShot(def, from, hold, f / fps)
				for _, j in LEGS do
					local share = jointAngle(j, prev, p) / (720 / fps)
					if share > worst then
						worst, at = share, `{j} frame {f}`
					end
				end
				prev = p
			end
			return worst, at
		end
		local TAKEOFFS = {
			{ shot = "Takeoff", key = "Takeoff", from = "Dip" },
			{ shot = "ApproachTakeoff", key = "ApproachTakeoff", from = "Dip" },
			{ shot = "BlockTakeoff", key = "BlockTakeoff", from = "BlockReady" },
		}
		local function fromOf(c: any): Pose
			return if c.from == "Dip" then PoseMath.dipPose(E(POSES.Dip), 1) else E(POSES[c.from])
		end

		test(
			"5. take-off: legs and hip height at the key by the legs' Ends, the arms still rising, every leg step <= 720 deg/s (30 / 60 / 144)",
			function()
				for _, c in TAKEOFFS do
					local def, from = SHOTS[c.shot], fromOf(c)
					local done = legsEnd(def)
					expect.truthy(done <= 0.15, `{c.shot}: the legs end at {fmt(done)} s (<= 0.15)`)
					-- the arm as the hips straighten (the time itself, not a frame: 30 fps's next frame is past the arms' end)
					local arm = jointAngle(
						"RightShoulder",
						sampleShot(def, from, E(POSES.Airborne), def.Ends.Hips),
						E(POSES[c.key])
					)
					expect.truthy(
						arm >= 10,
						`{c.shot}: the arm {fmt(arm)} deg from the key as the hips straighten (still rising)`
					)
					for _, fps in FPS do
						local legs, joint, _, height = takeoffAt(def, c.key, from, fps, done)
						expect.truthy(
							legs <= 5,
							`{c.shot} at {fps} fps: {joint} {fmt(legs)} deg from the key at {fmt(done)} s`
						)
						expect.truthy(
							height <= 0.05,
							`{c.shot} at {fps} fps: hip height {fmt(height)} from the key at {fmt(done)} s`
						)
						local share, at = legStep(def, from, fps)
						expect.truthy(
							share <= 1,
							`{c.shot} at {fps} fps: leg step {fmt(share * 720 / fps)} deg ({at}) > 720 * dt`
						)
					end
					local share, at = legStep(def, from, 60)
					print(
						`  [A-221 {c.shot}] legs straight by {fmt(done)} s; largest leg step {fmt(share * 12)} deg / 60 fps frame ({at})`
					)
				end
			end
		)

		test(
			"6. source: movement speeds and jump heights unchanged; Config.Anim poses / one-shots read only by pose code",
			function()
				local M, J = Config.Movement, Config.Jump
				expect.equal(M.WalkSpeed, 16)
				expect.equal(M.SprintSpeed, 24.4)
				expect.equal(M.BumpStanceSpeedMultiplier, 1) -- T-247 human 10:05 PM Dec 7 (was 0.6)
				expect.equal(J.ChargeTime, 0.33) -- T-246 human 10:02 PM Dec 7 (was 0.5)
				expect.equal(J.MinHeight, 7)
				expect.near(J.MaxHeight, 13, 1e-9)
				expect.equal(J.RunMinHeight, 9)
				expect.equal(J.RunMaxHeight, 14.8)
				expect.equal(J.FloatTime, 1.12) -- T-241 (was 1.085 T-235, 0.49)
				-- every src file that names the pose / one-shot tables is client pose, editor or tuning code
				local allowed = {
					["src/client/Controllers/BodyAnimator.luau"] = true,
					["src/shared/Config.luau"] = true,
					["src/shared/HighReceive.luau"] = true, -- T-213 part A: the overhead keys (client pose only)
					["src/shared/HitboxEditorModel.luau"] = true,
					["src/shared/PoseMath.luau"] = true,
					["src/shared/ReceiveContact.luau"] = true,
					["src/shared/SplitStepCue.luau"] = true,
					["src/shared/TuneList.luau"] = true,
				}
				local readers = {}
				local function scan(dir: string)
					for _, name in fs.readDir(dir) do
						local path = `{dir}/{name}`
						if fs.isDir(path) then
							scan(path)
						elseif string.match(name, "%.luau$") then
							local src = fs.readFile(path)
							if
								string.find(src, "Anim.Poses", 1, true)
								or string.find(src, "OneShots", 1, true)
							then
								table.insert(readers, path)
							end
						end
					end
				end
				scan("src")
				expect.truthy(#readers >= 3, `only {#readers} readers found`)
				for _, path in readers do
					expect.truthy(allowed[path] == true, `{path} reads Config.Anim's poses / one-shots`)
				end
			end
		)

		test("7. mutation: the pre-T-212 values fail rows 1, 3, 4 and 5", function()
			-- row 1: the old Ready floats and holds the hands high and wide
			expect.truthy(#readyFails(OLD.Ready) >= 3, "old Ready should fail soles / knee / hands")
			-- row 3: the old split step sinks and lands narrower over Stance; its hop is too big over Ready
			local oldSplit = { SplitUp = OLD.SplitUp, SplitDown = OLD.SplitDown }
			expect.truthy(#splitFails(POSES.Stance, oldSplit, OLD.SplitStep) >= 2, "old split over Stance")
			expect.truthy(#splitFails(POSES.Ready, oldSplit, OLD.SplitStep) >= 1, "old split over Ready")
			-- row 4: the old roll 17 lands 1.62 wide; the old timing reaches the low point at 0.13
			expect.truthy(landKey(OLD.Landing, 1).feet < 1.8, "old Landing width")
			expect.truthy(body(E(OLD.FlightFall)).feet < 1.8, "old FlightFall width")
			expect.truthy(math.abs(lowPoint(OLD.LandingShot, 60) - 0.19) > 0.02, "old landing low point")
			-- row 5: the pre-T-212 take-off is still bending at T-212's 0.06 s and steps over 720 deg/s (QuadOut)
			local dip = PoseMath.dipPose(E(POSES.Dip), 1)
			local legs, _, _, height = takeoffAt(OLD.TakeoffShot, "Takeoff", dip, 60, 0.06)
			expect.truthy(height > 0.05, `old Takeoff hip height {fmt(height)} from the key at 0.06 s`)
			expect.truthy(legs > 5, `old Takeoff legs {fmt(legs)} deg from the key at 0.06 s`)
			expect.truthy(legStep(OLD.TakeoffShot, dip, 60) > 1, "old Takeoff leg step")
		end)

		test("7b. mutation (A-221): faster or eased take-off legs break the 720 deg/s step", function()
			local dip = PoseMath.dipPose(E(POSES.Dip), 1)
			local quad = with(SHOTS.Takeoff, { Keys = OLD.T212Takeoff.Keys })
			local fast = with(SHOTS.Takeoff, {
				Ends = with(
					SHOTS.Takeoff.Ends,
					{ Hips = 0.12, RootOffset = 0.12, Knees = 0.12, Ankles = 0.12 }
				),
			})
			for _, fps in FPS do
				local t212 = legStep(OLD.T212Takeoff, dip, fps)
				expect.truthy(
					t212 > 4,
					`T-212 take-off at {fps} fps: step share {fmt(t212)} (was 61.7 deg at 60)`
				)
				local eased = legStep(quad, dip, fps)
				expect.truthy(eased > 1.2, `QuadOut with today's Ends at {fps} fps: step share {fmt(eased)}`)
				local early = legStep(fast, dip, fps)
				expect.truthy(
					early > 1.05,
					`Linear with the legs at 0.12 at {fps} fps: step share {fmt(early)}`
				)
			end
			-- the approach take-off's clone keeps the Linear key (a clone that drops Easing fails row 5)
			local dropped = table.clone(SHOTS.ApproachTakeoff)
			local keys = {}
			for i, k in SHOTS.ApproachTakeoff.Keys do
				keys[i] = { t = k.t, pose = k.pose }
			end
			dropped.Keys = keys
			expect.truthy(legStep(dropped, dip, 60) > 1.2, "ApproachTakeoff without the Linear key")
			expect.equal(SHOTS.ApproachTakeoff.Keys[2].Easing, "Linear")
		end)
	end

	-- T-212 part A: the wiring (BodyAnimator: SplitStepCue.pressShot on a hold change, splitOnContact on the live
	-- broadcast and the replay, the additive carry). Rows 8 - 11.
	local DROP_T = SHOTS.SplitDrop.Keys[2].t
	test("8. part A: our press plays the drop only (no hop), never over a running split", function()
		local cases = {
			{ "Stance", nil, "SplitDrop" },
			{ "Stance", "BlockPress", "SplitDrop" },
			{ "Stance", "SplitStep", nil },
			{ "Stance", "SplitDrop", nil },
			{ "Ready", nil, nil },
			{ "Run", nil, nil },
			{ "JumpCharge", nil, nil },
			{ "SetReady", nil, nil },
		}
		for _, c in cases do
			expect.equal(SplitStepCue.pressShot(c[1], c[2]), c[3], `pressShot({c[1]}, {tostring(c[2])})`)
		end
		expect.equal(SplitStepCue.pressShot(nil, nil), nil, "no hold")
		local def = SHOTS.SplitDrop
		expect.truthy(def.Additive == true, "SplitDrop is additive")
		expect.near(def.Keys[#def.Keys].t, def.Duration, 1e-9)
		for _, hold in { "Ready", "Stance" } do
			local base = E(POSES[hold])
			local b0 = body(base)
			-- no hop: no sole rises over the hold's at any 1/1200 s of the shot
			local rise = -math.huge
			for i = 0, math.floor(def.Duration * 1200) do
				local b = body(PoseMath.addRaw(base, sampleShot(def, {}, {}, i / 1200)))
				rise = math.max(rise, b.soleL - b0.soleL, b.soleR - b0.soleR)
			end
			expect.truthy(rise <= 0.005, `{hold}: the drop lifts a sole {fmt(rise)} (no hop)`)
			local down = body(PoseMath.addRaw(base, sampleShot(def, {}, {}, DROP_T)))
			expect.truthy(
				down.feet > b0.feet + 0.05,
				`{hold}: drop feet {fmt(down.feet)} on {fmt(b0.feet)} (wider)`
			)
			expect.truthy(
				down.soleL >= math.min(b0.soleL, 0) - 0.02 and down.soleR >= math.min(b0.soleR, 0) - 0.02,
				`{hold}: drop soles {fmt(down.soleL)} / {fmt(down.soleR)} (no added sink)`
			)
			expect.truthy(down.kneeAngle < b0.kneeAngle, `{hold}: the drop loads the knees`)
			for _, fps in FPS do
				local prev = base
				local worst = 0
				for f = 1, math.ceil(def.Duration * fps) do
					local pose =
						PoseMath.addRaw(base, sampleShot(def, {}, {}, math.min(f / fps, def.Duration)))
					worst = math.max(worst, (PoseGuard.maxStep(prev, pose)))
					prev = pose
				end
				expect.truthy(
					worst <= PoseGuard.STEP_MAX,
					`{hold} drop at {fps} fps: {fmt(worst)} deg a frame`
				)
			end
			print(
				`  [T-212 A drop over {hold}] lift {fmt(rise)}, feet {fmt(b0.feet)} -> {fmt(down.feet)}, soles {fmt(
					down.soleL
				)} / {fmt(down.soleR)}`
			)
		end
		-- rule 3: a press -3 .. +3 frames around the end of the opponent's split step: the drop from the first frame
		-- the split no longer plays (BodyAnimator: the shot plays while its clock < the last key), never before
		local split = SHOTS.SplitStep
		for _, fps in FPS do
			local endF = math.ceil(split.Duration * fps - 1e-9)
			for d = -3, 3 do
				local t = (endF + d) / fps
				local running = if t < split.Keys[#split.Keys].t then "SplitStep" else nil
				local want = if d >= 0 then "SplitDrop" else nil
				expect.equal(
					SplitStepCue.pressShot("Stance", running),
					want,
					`{fps} fps, frame {d} around the end`
				)
			end
		end
	end)

	-- T-181 part 4 (A-189 item 1, Q-139 item 1): a bump held through a touchdown enters Stance on the landing frame;
	-- the drop must not play over Landing / BlockLanding. Rule 3: the hold change to Stance at -3 .. +3 frames around
	-- the touchdown, with the real edge (PoseMath.jumpEdgeStep) and BodyAnimator's touchdown flag (this frame's
	-- landing edge, or airborne last frame). `touchdown` ignored = the mutant (the drop on the landing frame).
	test("8b. T-181 part 4: no drop on a touchdown hold change (-3 .. +3 frames, 30 / 60 / 144)", function()
		expect.equal(SplitStepCue.pressShot("Stance", nil, true), nil, "a touchdown entry plays nothing")
		expect.equal(SplitStepCue.pressShot("Stance", nil, false), "SplitDrop", "a grounded press drops")
		expect.equal(
			SplitStepCue.pressShot("Stance", nil, nil),
			"SplitDrop",
			"no flag = grounded (old callers)"
		)
		expect.equal(SplitStepCue.pressShot("Ready", nil, false), nil, "only Stance")
		local LAND_MIN_AIR = Config.Anim.LandMinAir
		for _, fps in FPS do
			local dt = 1 / fps
			for k = -3, 3 do
				for _, block in { false, true } do
					-- a jump of 0.5 s, touchdown on frame 0; the hold becomes Stance on frame k
					local e = PoseMath.newJumpEdge()
					local start = -math.ceil(0.5 * fps)
					local wasAir = false
					local fired: string? = nil
					local mutant: string? = nil
					local landed: string? = nil
					for f = start - 2, 3 do
						local now = 10 + f * dt
						local air = f >= start and f < 0
						if f == start then
							e.jumpShot, e.jumpShotAt = true, now -- the take-off one-shot (startTakeoff)
						end
						if block and air then
							e.blockedInAir = true
						end
						local edge =
							PoseMath.jumpEdgeStep(e, air, now, if air then 10 else 0, 30, LAND_MIN_AIR)
						if f == 0 then
							landed = edge
						end
						if f == k then
							local touchdown = (edge ~= nil and edge ~= "Takeoff") or wasAir
							fired = SplitStepCue.pressShot("Stance", nil, touchdown)
							mutant = SplitStepCue.pressShot("Stance", nil)
						end
						wasAir = air
					end
					local tag = `{fps} fps, Stance at frame {k}{if block then " (blocked)" else ""}`
					expect.equal(
						landed,
						if block then "BlockLanding" else "Landing",
						`{tag}: the landing edge`
					)
					expect.equal(fired, if k >= 1 then "SplitDrop" else nil, tag)
					if k == 0 then
						expect.equal(mutant, "SplitDrop", `{tag}: without the flag the drop plays (mutant)`)
					end
				end
			end
		end
	end)

	-- Row 9: the drawn additive when the opponent's SplitStep replaces a running SplitDrop at drop frame k: the new
	-- shot from @zero + the drop's last drawn delta x carryWeight (BodyAnimator's additive path). `carry` false = the
	-- mutant (the replaced delta dropped at once).
	local function replaceRun(base: Pose, fps: number, k: number, carry: boolean): (number, number, number)
		local dt = 1 / fps
		local drop, split = SHOTS.SplitDrop, SHOTS.SplitStep
		local fade = split.Keys[2].t
		local prev = PoseMath.addRaw(base, sampleShot(drop, {}, {}, (k - 1) * dt))
		local last = sampleShot(drop, {}, {}, (k - 1) * dt)
		local worstAngle, worstY, switchY = 0, 0, 0
		for f = 0, math.ceil(split.Duration * fps) do
			local t = f * dt
			local d = sampleShot(split, {}, {}, math.min(t, split.Duration))
			if carry then
				d = PoseMath.addRaw(d, PoseMath.scale(last, SplitStepCue.carryWeight(t, fade)))
			end
			local pose = PoseMath.addRaw(base, d)
			worstAngle = math.max(worstAngle, (PoseGuard.maxStep(prev, pose)))
			local y0 = if prev.Root and prev.Root.offset then prev.Root.offset.Y else 0
			local y1 = if pose.Root and pose.Root.offset then pose.Root.offset.Y else 0
			worstY = math.max(worstY, math.abs(y1 - y0) / dt)
			if f == 0 then
				switchY = math.abs(y1 - y0) -- the replace frame's Root move (studs)
			end
			prev = pose
		end
		return worstAngle, worstY, switchY
	end
	-- the split's own Root speed (from rest), the bar's unit
	local function ownRootSpeed(base: Pose, fps: number): number
		local split = SHOTS.SplitStep
		local prev, worst = base, 0
		for f = 1, math.ceil(split.Duration * fps) do
			local pose = PoseMath.addRaw(base, sampleShot(split, {}, {}, math.min(f / fps, split.Duration)))
			local y0 = if prev.Root and prev.Root.offset then prev.Root.offset.Y else 0
			local y1 = if pose.Root and pose.Root.offset then pose.Root.offset.Y else 0
			worst = math.max(worst, math.abs(y1 - y0) * fps)
			prev = pose
		end
		return worst
	end

	test(
		"9. part A: the opponent's split over a running drop carries the drop out (no snap) at 30 / 60 / 144",
		function()
			expect.near(SplitStepCue.carryWeight(0, 0.07), 1, 1e-9)
			expect.near(SplitStepCue.carryWeight(0.035, 0.07), 0.5, 1e-9)
			expect.near(SplitStepCue.carryWeight(0.07, 0.07), 0, 1e-9)
			expect.near(SplitStepCue.carryWeight(1, 0.07), 0, 1e-9)
			expect.near(SplitStepCue.carryWeight(0.01, 0), 0, 1e-9)
			expect.near(SplitStepCue.carryWeight(0 / 0, 0.07), 0, 1e-9)
			for _, hold in { "Ready", "Stance" } do
				local base = E(POSES[hold])
				for _, fps in FPS do
					local own = ownRootSpeed(base, fps)
					local bar = 1.25 * own -- the carry's fade and the split's rise together stay at the split's own speed
					local wA, wY, wS = 0, 0, 0
					for k = 1, math.ceil(SHOTS.SplitDrop.Duration * fps) do
						local a, y, sw = replaceRun(base, fps, k, true)
						wA, wY, wS = math.max(wA, a), math.max(wY, y), math.max(wS, sw)
					end
					expect.truthy(wA <= PoseGuard.STEP_MAX, `{hold} {fps} fps: {fmt(wA)} deg a frame`)
					expect.truthy(wY <= bar, `{hold} {fps} fps: Root {fmt(wY)} studs/s (bar {fmt(bar)})`)
					-- the replace frame draws what was on screen (the carry at weight 1 over the split's @zero)
					expect.truthy(wS <= 1e-9, `{hold} {fps} fps: the replace frame moves the Root {fmt(wS)}`)
					-- mutant: without the carry the replaced drop vanishes in one frame (at its deepest frame)
					local deepest = math.round(DROP_T * fps) + 1
					local _, _, mS = replaceRun(base, fps, deepest, false)
					expect.truthy(
						mS >= 0.1,
						`{hold} {fps} fps mutant (no carry): the replace frame moves the Root {fmt(mS)}`
					)
					print(
						`  [T-212 A carry over {hold} @{fps}] worst {fmt(wA)} deg, Root {fmt(wY)} studs/s (own {fmt(
							own
						)}, bar {fmt(bar)}); replace frame {fmt(wS)}, no carry {fmt(mS)}`
					)
				end
			end
		end
	)

	test(
		"10. part A: the wiring in BodyAnimator / AnimSource (source needles) and the recorded payload's p0",
		function()
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local function count(needle: string): number
				local n, at = 0, 1
				while true do
					local i = string.find(src, needle, at, true)
					if not i then
						return n
					end
					n += 1
					at = i + #needle
				end
			end
			expect.equal(
				count("splitOnContact("),
				3,
				"splitOnContact: the definition + the live broadcast + the replay"
			)
			expect.equal(
				count('startOneShot(st, "SplitStep")'),
				1,
				"SplitStep starts only from splitOnContact"
			)
			expect.equal(
				count("SplitStepCue.pressShot(name, "),
				1,
				"the press goes through pressShot on the new hold"
			)
			expect.equal(count("startOneShot(st, press)"), 1, "and pressShot's answer is what starts")
			-- T-181 part 4: the touchdown flag is this frame's landing edge or last frame's airborne, read before
			-- st.wasAirborne is updated
			expect.equal(
				count('local touchdown = (edgeShot ~= nil and edgeShot ~= "Takeoff") or st.wasAirborne'),
				1,
				"pressShot's touchdown flag"
			)
			expect.equal(count("SplitStepCue.pressShot(name, addName, touchdown)"), 1, "passed to pressShot")
			expect.equal(
				count("SplitStepCue.carryWeight("),
				2,
				"the carry in the additive path + additiveLive"
			)
			expect.equal(count('"splitT0", -- T-212 part A'), 1, "splitT0 is a checkpoint field")
			expect.truthy(
				string.find(src, 'elseif name == "Stance" then\n\t\t\tstartOneShot(st, "SplitStep")', 1, true)
					== nil,
				"the old press cue is gone"
			)
			local AnimSource = require("../src/shared/AnimSource")
			local ReplayTrack = require("../src/shared/ReplayTrack")
			local data = ReplayTrack.encodeData({
				kind = "Spike",
				toucher = 7,
				t0 = 12.5,
				p0 = { 0.2, 9, 3 },
				v0 = { 0, 30, 0 },
			})
			local p = AnimSource.touchPayload(data)
			expect.truthy(p ~= nil and p.p0 ~= nil, "p0 recorded")
			local got = (p :: any).p0 :: Vector3
			expect.near((got - Vector3.new(0.2, 9, 3)).Magnitude, 0, 1e-6)
			-- a vertical v0 falls back to p0: the recorded payload names the same side as the live one
			expect.equal(
				SplitStepCue.fromPayload(p :: any, Vector3.new(-12, 3, 0), "Ready", false, nil),
				true
			)
			expect.equal(
				SplitStepCue.fromPayload(p :: any, Vector3.new(12, 3, 0), "Ready", false, nil),
				false
			)
		end
	)
end
