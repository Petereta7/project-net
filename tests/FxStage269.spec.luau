--!strict
-- T-269: FxStage, the Studio-only stage that serves a ball and fires any touch at any grade (shared/FxStageMath + the
-- client FxStageController). Pure rows on the math, source pins on the wiring; the film itself is lane A's.
-- Rows: (1) every kind x grade (19) plans through the real builders: the outgoing path starts at the incoming ball's contact
-- point at the contact time, the grade is passed through unchanged, an unknown grade / kind errors; (2) the own view's
-- tier per grade (Spike / JumpServe / Receive / Dig / Set perfect -> perfect etc., Block stuff / soft, FloatServe float);
-- (3) the touch / impact / incoming kinds: a Spike off a Set stays a spike, off a JumpToss it is the jump serve
-- (RallyAudio.isServeTouch + FeedbackMath.impactKind), the floater is the serve; (4) mirror = the same touch on side B
-- (Court.sideOf flips, the outgoing flies toward -X); (5) camera presets: side d studs off the contact, level, looking at
-- it, square to the flight; top above; own = nil; (6) schedule: starts / contacts with the gap at any leads; (7)
-- remoteStage = the onTrajectory remote publish (stage remote, no grade, predict layers, marker from perfect); (8) the
-- gate: Studio or the engine attribute exactly true; (9) pins: the bridge exists only behind the gate, touch goes through
-- BallRenderer:PracticeTouch with the plan's grade, remote through the remote stage (never the own publish), reset gives
-- the camera back and clears the effects.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-08, .cache/t269-mut.py):
--   (m1) plan passes the kind's default grade instead of the requested one: rows 1 and 2 fail.
--   (m2) remoteStage stage "echo" (the remote drawn as own): row 7 fails.
--   (m3) reset without SetExternal(nil) (the camera not restored): row 9 fails.
--   (m4) a plain Spike's incoming "Toss" (every spike drawn as the jump serve): row 3 fails.
--   (m5) the bridge built without the gate: row 9 fails.
--   (m6) schedule's next start at the previous START + gap: row 6 fails.
-- R-240 row 10: the refusal table (match ball live / holding the serve ball / neither) + pins: serveIncoming refuses
-- before GivePracticeBall, touch and remote refuse before place(). (m7, hand-run 2026-12-09, .cache/r240-mut.py: the
-- check dropped from serveIncoming -> row 10 fails.)
-- A-274 row 11: plan("Block", "stuff" / "soft") own + mirrored: FeedbackMath.blockOutcome (the match judge, with the
-- own root look and the remote side look) gives back the asked grade. (m8, hand-run 2026-12-09, .cache/a274-mut.py:
-- one shared Block path (the standing root for both grades) -> row 11 fails.)
-- T-270 row 12: the floor / floor_noball cameras for every kind, own + mirrored: on the outgoing path at FLOOR_EYE, looking
-- straight back up it (the ball's path just before reads dead centre, < 0.5 deg), floor_noball = floor + hidesBall; the
-- no-path fallbacks; pins (the controller passes lastPath, hides on floor_noball, shows on reset; BallRenderer's stage
-- hide never clears the effects). (Hand-run 2026-12-09, .cache/t270s1-mut.py: (m9) the camera looks along +v (down the
-- path) -> row 12 fails; (m10) reset without SetStageHidden(false) -> row 12 fails; (m11) timeAtEye bisects the floor
-- (Y 0) instead of the eye -> row 12 fails.)
-- R-247 row 13: every kind x each grade x side A + the mirror: BallSim.plan(outgoing) has no netPos / tapePos / faultPos
-- (Block excepted: its intended side instead, stuff lands on the hitter's side, soft on ours); the crossing kinds (Spike,
-- JumpServe, FloatServe, Feint) pass x = 0 at >= NetHeight + Ball.Diameter / 2 + 0.5 and land IN on the far side;
-- netWarning is nil on each, names the net / tape / antenna with the spot on forced overrides; pin: touch and remote both
-- print it. (Hand-run 2026-12-09, .cache/r247-mut.py: (m12) the old Spike contact (-2.2, 9.5, 0) / from y 7 -> row 13
-- fails; (m13) the old JumpServe layout (contact y 10, from y 5) -> row 13 fails.)
-- R-250 (row 13's Block exemption narrowed): Block stuff and soft, own + mirror, also have no netPos / tapePos / faultPos
-- and keep their side; the incoming spike of each Block plan passes x = 0 at >= NetHeight + Ball.Diameter / 2 (it went
-- through the tape at 9.85); row 11's blockOutcome rows unchanged. (Hand-run 2026-12-09, .cache/r250-mut.py: (m14) the
-- stuff raise 0 (today's contact 9.6) -> row 13's Block net row fails; (m15) the soft raise 0 -> row 13's incoming row
-- fails.)

local fs = require("@lune/fs")
local BallSim = require("../src/shared/BallSim")
local Court = require("../src/shared/Court")
local FeedbackMath = require("../src/shared/FeedbackMath")
local FxStageMath = require("../src/shared/FxStageMath")
local RallyAudio = require("../src/shared/RallyAudio")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

-- The kind's grades as plan arguments ("" = ungraded = nil).
local function asGrade(g: string): string?
	return if g == "" then nil else g
end

return function(test: any)
	test("1. every kind x grade plans through the real builders, grade passed through", function()
		local n = 0
		for _, kind in FxStageMath.ORDER do
			for _, raw in FxStageMath.KINDS[kind].grades do
				local g = asGrade(raw)
				local p = FxStageMath.plan(kind, g)
				n += 1
				expect.equal(p.grade, g, `{kind} grade`)
				expect.equal(p.kind, kind)
				expect.near(p.incoming.t0, 0, 1e-12)
				expect.near(p.outgoing.t0, p.contactT, 1e-12, `{kind} outgoing t0 = contact`)
				expect.vecNear(
					p.outgoing.p0,
					Trajectory.positionAt(p.incoming, p.contactT),
					1e-6,
					`{kind} outgoing starts at the contact`
				)
				expect.truthy(p.outgoing.v0.Magnitude > 1, `{kind} the ball leaves`)
				expect.truthy(p.contactT > 0, `{kind} lead`)
			end
		end
		expect.equal(n, 19, "9 kinds, 19 kind x grade rows")
		expect.equal(FxStageMath.plan("Spike").grade, "perfect", "nil grade = the kind's default")
		expect.equal(FxStageMath.plan("FloatServe").grade, nil, "ungraded kind")
		expect.throws(function()
			FxStageMath.plan("Spike", "stuff")
		end, "a grade the kind doesn't take")
		expect.throws(function()
			FxStageMath.plan("Smash", "perfect")
		end, "unknown kind")
		-- speed override keeps the direction
		local base = FxStageMath.plan("Spike", "good")
		local fast = FxStageMath.plan("Spike", "good", { speed = 150 })
		expect.near(fast.outgoing.v0.Magnitude, 150, 1e-6)
		expect.vecNear(fast.outgoing.v0.Unit, base.outgoing.v0.Unit, 1e-6)
	end)

	test("2. the own view's tier per grade", function()
		for _, kind in { "Spike", "JumpServe", "Receive", "Dig" } do
			for _, g in { "perfect", "good", "late" } do
				expect.equal(FxStageMath.plan(kind, g).tier, g, `{kind} {g}`)
			end
		end
		expect.equal(FxStageMath.plan("Set", "perfect").tier, "perfect")
		expect.equal(FxStageMath.plan("Set", "good").tier, "good")
		expect.equal(FxStageMath.plan("Block", "stuff").tier, "stuff")
		expect.equal(FxStageMath.plan("Block", "soft").tier, "soft")
		expect.equal(FxStageMath.plan("FloatServe").tier, "float")
		local dive = FxStageMath.plan("Dive")
		expect.truthy(dive.tier == "soft" or dive.tier == "hard", "dive by speed")
		expect.truthy(FxStageMath.plan("Feint").tier ~= nil, "feint draws the set rows")
	end)

	test("3. touch / impact / incoming kinds: spike vs jump serve vs floater", function()
		local function shown(kind: string): string
			local p = FxStageMath.plan(kind)
			local serve = RallyAudio.isServeTouch(p.touch, nil, p.incomingKind)
			return FeedbackMath.impactKind(p.touch, serve)
		end
		expect.equal(shown("Spike"), "Spike", "a spike off a set stays a spike")
		expect.equal(shown("JumpServe"), "JumpServe", "a spike off the jump toss is the jump serve")
		expect.equal(shown("FloatServe"), "Serve")
		for _, kind in { "Set", "Receive", "Dive", "Block", "Feint" } do
			expect.equal(shown(kind), kind, kind)
		end
		expect.equal(FxStageMath.KINDS.Dig.touch, "Receive", "a dig is a receive touch")
		expect.equal(FxStageMath.KINDS.Dig.impact, "Dig", "drawn with the Dig rows")
	end)

	test("4. mirror = the same touch on side B", function()
		for _, kind in FxStageMath.ORDER do
			local a = FxStageMath.plan(kind)
			local b = FxStageMath.plan(kind, nil, { mirror = true })
			expect.equal(Court.sideOf(a.stand.Position), "A", `{kind} own spot on A`)
			expect.equal(Court.sideOf(b.stand.Position), "B", `{kind} mirrored spot on B`)
			expect.near(b.outgoing.p0.X, -a.outgoing.p0.X, 1e-6)
			expect.near(b.outgoing.p0.Y, a.outgoing.p0.Y, 1e-6)
			expect.near(b.outgoing.v0.X, -a.outgoing.v0.X, 1e-4, `{kind} vx mirrored`)
			expect.near(b.outgoing.v0.Y, a.outgoing.v0.Y, 1e-4, `{kind} vy kept`)
			expect.equal(b.tier, a.tier, `{kind} same tier`)
		end
	end)

	test("5. camera presets", function()
		local contact = Vector3.new(-2, 9, 1)
		local out = Vector3.new(60, -20, 0)
		for _, d in { 10, 30, 60 } do
			local cf = FxStageMath.cameraCFrame(`side{d}`, contact, out) :: CFrame
			expect.near((cf.Position - contact).Magnitude, d, 1e-6, `side{d} distance`)
			expect.near(cf.Position.Y, contact.Y, 1e-6, "level")
			expect.vecNear(cf.LookVector, (contact - cf.Position).Unit, 1e-6, "looks at the contact")
			expect.near((cf.Position - contact):Dot(Vector3.new(1, 0, 0)), 0, 1e-6, "square to the flight")
		end
		local top = FxStageMath.cameraCFrame("top", contact, out) :: CFrame
		expect.vecNear(top.Position, contact + Vector3.new(0, 30, 0), 1e-6)
		expect.vecNear(top.LookVector, Vector3.new(0, -1, 0), 1e-6)
		expect.equal(FxStageMath.cameraCFrame("own", contact, out), nil)
		expect.equal(FxStageMath.cameraCFrame("bogus", contact, out), nil)
		-- a vertical flight still gives a camera
		expect.truthy(FxStageMath.cameraCFrame("side30", contact, Vector3.new(0, 30, 0)) ~= nil)
	end)

	test("6. schedule: each touch starts gap after the previous contact", function()
		local starts, contacts = FxStageMath.schedule({ 0.9, 0.4, 1.2 }, 1.5)
		expect.near(starts[1], 0, 1e-12)
		expect.near(contacts[1], 0.9, 1e-12)
		expect.near(starts[2], 2.4, 1e-12)
		expect.near(contacts[2], 2.8, 1e-12)
		expect.near(starts[3], 4.3, 1e-12)
		expect.near(contacts[3], 5.5, 1e-12)
		local _, d = FxStageMath.schedule({ 1, 1 })
		expect.near(d[2], 1 + FxStageMath.DEFAULT_GAP + 1, 1e-12, "default gap")
		local s0, c0 = FxStageMath.schedule({})
		expect.equal(#s0 + #c0, 0)
	end)

	test("7. remoteStage = the onTrajectory remote publish", function()
		local r = FxStageMath.remoteStage("Spike", "perfect")
		expect.equal(r.stage, "remote")
		expect.equal(r.kind, "Spike")
		expect.equal(r.grade, nil, "a remote viewer never gets the grade")
		local want = FeedbackMath.confirmLayers("predict")
		for k, v in want :: any do
			expect.equal((r.layers :: any)[k], v, `layer {k}`)
		end
		expect.equal(r.perfect, true)
		expect.equal(FxStageMath.remoteStage("Set", "good").perfect, false)
		expect.equal(FxStageMath.remoteStage("JumpServe").kind, "JumpServe")
		expect.equal(FxStageMath.remoteStage("Dig", "perfect").kind, "Dig")
	end)

	test("8. the gate", function()
		expect.equal(FxStageMath.allowed(true, nil), true)
		expect.equal(FxStageMath.allowed(false, true), true)
		expect.equal(FxStageMath.allowed(false, nil), false, "a published client: no bridge")
		expect.equal(FxStageMath.allowed(false, "true"), false)
		expect.equal(FxStageMath.allowed(false, 1), false)
	end)

	test("9. pins: gate, practice path with the grade, remote stage, reset", function()
		local src = fs.readFile("src/client/Controllers/FxStageController.luau"):gsub("\r", "")
		local startAt = string.find(src, "function FxStageController:Start", 1, true) :: number
		local body = string.sub(src, startAt)
		local gateAt = string.find(body, "FxStageMath.allowed(", 1, true)
		local makeAt = string.find(body, 'Instance.new("BindableFunction")', 1, true)
		expect.truthy(
			gateAt ~= nil and makeAt ~= nil and gateAt < makeAt,
			"the bridge is built behind the gate"
		)
		expect.truthy(
			string.find(body, "if not FxStageMath.allowed(", 1, true) ~= nil,
			"Start returns early when not allowed"
		)
		expect.truthy(
			string.find(src, "p.touch, p.grade, impactOf(p))", 1, true) ~= nil,
			"own touch through PracticeTouch with the plan's grade"
		)
		expect.truthy(
			string.find(src, "BallRenderer:StageRemoteTouch(", 1, true) ~= nil
				and string.find(src, "FxStageMath.remoteStage(", 1, true) ~= nil,
			"remote through the remote stage"
		)
		local resetAt = string.find(src, "local function reset", 1, true) :: number
		local resetEnd = string.find(src, "\nend\n", resetAt, true) :: number
		local reset = string.sub(src, resetAt, resetEnd)
		expect.truthy(
			string.find(reset, "CameraController:SetExternal(nil)", 1, true) ~= nil,
			"reset restores the camera"
		)
		expect.truthy(string.find(reset, "SpikeFx:ClearAll(", 1, true) ~= nil, "reset clears the effects")
		expect.truthy(
			string.find(reset, "BallRenderer:RemovePracticeBall()", 1, true) ~= nil,
			"reset removes the ball"
		)
		-- ContactFeedback's stage entry publishes on the remote stage, never "own"
		local cf = fs.readFile("src/client/Controllers/ContactFeedback.luau"):gsub("\r", "")
		local at = string.find(cf, "function ContactFeedback:StageRemote", 1, true) :: number
		expect.truthy(at ~= nil, "ContactFeedback:StageRemote exists")
		local stage = string.sub(cf, at, string.find(cf, "\nend\n", at, true) :: number)
		expect.truthy(
			string.find(stage, "publish(\n\t\ts.stage,", 1, true) ~= nil,
			"publishes the remote stage (A-268: one arg a line)"
		)
		expect.truthy(string.find(stage, '"own"', 1, true) == nil, "never as own")
	end)

	test("10. R-240: refusal while the match ball is live / the serve ball is held", function()
		expect.equal(FxStageMath.refusal({ ballLive = true, holdingServe = false }), "match ball live")
		expect.equal(FxStageMath.refusal({ ballLive = false, holdingServe = true }), "holding the serve ball")
		expect.equal(
			FxStageMath.refusal({ ballLive = true, holdingServe = true }),
			"match ball live",
			"live wins"
		)
		expect.equal(FxStageMath.refusal({ ballLive = false, holdingServe = false }), nil, "neither: go")
		local src = fs.readFile("src/client/Controllers/FxStageController.luau"):gsub("\r", "")
		local at = string.find(src, "local function serveIncoming", 1, true) :: number
		local body = string.sub(src, at, string.find(src, "\nend\n", at, true) :: number)
		local checkAt = string.find(body, "refused()", 1, true)
		local giveAt = string.find(body, "BallRenderer:GivePracticeBall()", 1, true)
		expect.truthy(
			checkAt ~= nil and giveAt ~= nil and checkAt < giveAt,
			"serveIncoming refuses before GivePracticeBall"
		)
		local refusedAt = string.find(src, "local function refused", 1, true) :: number
		local refusedFn = string.sub(src, refusedAt, string.find(src, "\nend\n", refusedAt, true) :: number)
		expect.truthy(
			string.find(refusedFn, "FxStageMath.refusal(", 1, true) ~= nil
				and string.find(refusedFn, "BallRenderer:IsMatchBallLive()", 1, true) ~= nil
				and string.find(refusedFn, '"NetServeHold"', 1, true) ~= nil,
			"refused reads the live ball and the serve hold"
		)
		for _, name in { "touch", "remote" } do
			local fa = string.find(src, `local function {name}(args: Args)`, 1, true) :: number
			local fb = string.sub(src, fa, string.find(src, "\nend\n", fa, true) :: number)
			local r = string.find(fb, "refused()", 1, true)
			local pl = string.find(fb, "place(", 1, true)
			expect.truthy(r ~= nil and pl ~= nil and r < pl, `{name} refuses before place()`)
		end
	end)

	test("11. A-274: Block stuff / soft are made by the geometry; the match judge reads them back", function()
		for _, mirror in { false, true } do
			for _, g in { "stuff", "soft" } do
				local p = FxStageMath.plan("Block", g, { mirror = mirror })
				local vOut = p.outgoing.v0
				local where = `{g} mirror {tostring(mirror)}`
				-- own stage: ContactFeedback's stuffed() reads our root, placed at p.stand (facing the net)
				expect.equal(
					FeedbackMath.blockOutcome(vOut, p.stand.LookVector, nil),
					g,
					`{where} own (root look)`
				)
				-- remote stage: no toucher root -> the touch side's look toward the net
				local look = Vector3.new(if Court.sideOf(p.outgoing.p0) == "A" then 1 else -1, 0, 0)
				expect.equal(FeedbackMath.blockOutcome(vOut, look, nil), g, `{where} remote (side look)`)
				expect.equal(p.grade, g, `{where} grade passed through`)
				if g == "stuff" then
					expect.truthy(vOut.Y < 0, `{where} the ball goes down`)
					local toNet = if mirror then -1 else 1
					expect.truthy(vOut.X * toNet > 0, `{where} onto the hitter's side`)
				else
					expect.truthy(vOut.Y > 0, `{where} the wipe lifts the ball`)
				end
			end
		end
	end)

	test("12. T-270: floor / floor_noball cameras ride the path head-on", function()
		local eye = FxStageMath.FLOOR_EYE
		local n = 0
		for _, kind in FxStageMath.ORDER do
			for _, mirror in { false, true } do
				local p = FxStageMath.plan(kind, nil, { mirror = mirror })
				local path, contact, out = p.outgoing, p.outgoing.p0, p.outgoing.v0
				local where = `{kind} mirror {tostring(mirror)}`
				local cf = FxStageMath.cameraCFrame("floor", contact, out, path) :: CFrame
				expect.truthy(cf ~= nil, `{where} a camera`)
				local nb = FxStageMath.cameraCFrame("floor_noball", contact, out, path) :: CFrame
				expect.vecNear(nb.Position, cf.Position, 1e-9, `{where} noball = floor (position)`)
				expect.vecNear(nb.LookVector, cf.LookVector, 1e-9, `{where} noball = floor (look)`)
				expect.near(cf.Position.Y, eye, 1e-4, `{where} at eye height`)
				local t = FxStageMath.timeAtEye(path, eye)
				if contact.Y > eye and t then
					n += 1
					expect.vecNear(cf.Position, Trajectory.positionAt(path, t), 1e-4, `{where} on the path`)
					local v = Trajectory.velocityAt(path, t)
					expect.vecNear(cf.LookVector, -v.Unit, 1e-5, `{where} looks back up the path`)
					-- the ball 0.02 s before the lens is dead centre (square to the hit, head-on)
					local before = Trajectory.positionAt(path, t - 0.02)
					local off =
						math.deg(math.acos(math.clamp(cf.LookVector:Dot((before - cf.Position).Unit), -1, 1)))
					expect.truthy(off < 0.5, `{where} the ball arrives centred ({off} deg)`)
					expect.truthy(t > path.t0, `{where} after the contact`)
				end
			end
		end
		expect.truthy(n >= 14, `most kinds ride their path ({n})`)
		-- the spike: a downward hit, the lens is ahead of the contact along the flight and below it
		local sp = FxStageMath.plan("Spike", "perfect")
		local scf = FxStageMath.cameraCFrame("floor", sp.outgoing.p0, sp.outgoing.v0, sp.outgoing) :: CFrame
		expect.truthy(
			(scf.Position - sp.outgoing.p0):Dot(sp.outgoing.v0) > 0,
			"spike: the lens is down the flight"
		)
		expect.truthy(scf.LookVector.Y > 0, "spike: the lens looks up at the contact")
		-- no path: the straight line along a downward `out`; an upward one -> FLOOR_FALLBACK along the flat flight
		local c = Vector3.new(-2, 9, 1)
		local down = Vector3.new(60, -20, 0)
		local a = FxStageMath.cameraCFrame("floor", c, down) :: CFrame
		expect.near(a.Position.Y, eye, 1e-6, "fallback line: eye height")
		expect.near((a.Position - c).Unit:Dot(down.Unit), 1, 1e-6, "fallback line: on the line")
		expect.vecNear(a.LookVector, -down.Unit, 1e-6, "fallback line: looks back up it")
		local b = FxStageMath.cameraCFrame("floor", c, Vector3.new(30, 20, 0)) :: CFrame
		expect.vecNear(
			b.Position,
			Vector3.new(-2 + FxStageMath.FLOOR_FALLBACK, eye, 1),
			1e-6,
			"fallback flat spot"
		)
		expect.vecNear(b.LookVector, (c - b.Position).Unit, 1e-6, "fallback looks at the contact")
		-- hidesBall and the preset list
		expect.equal(FxStageMath.hidesBall("floor_noball"), true)
		for _, preset in { "own", "side10", "side30", "side60", "top", "floor" } do
			expect.equal(FxStageMath.hidesBall(preset), false, preset)
		end
		expect.truthy(table.find(FxStageMath.PRESETS, "floor") ~= nil, "floor listed")
		expect.truthy(table.find(FxStageMath.PRESETS, "floor_noball") ~= nil, "floor_noball listed")
		-- pins
		local src = fs.readFile("src/client/Controllers/FxStageController.luau"):gsub("\r", "")
		expect.truthy(
			string.find(src, "FxStageMath.cameraCFrame(preset, contact, out, lastPath)", 1, true) ~= nil,
			"camera passes the last path"
		)
		expect.truthy(
			string.find(src, "BallRenderer:SetStageHidden(FxStageMath.hidesBall(preset))", 1, true) ~= nil,
			"camera hides the ball on floor_noball"
		)
		local resetAt = string.find(src, "local function reset()", 1, true) :: number
		local resetBody = string.sub(src, resetAt, string.find(src, "\nend\n", resetAt, true) :: number)
		expect.truthy(
			string.find(resetBody, "BallRenderer:SetStageHidden(false)", 1, true) ~= nil,
			"reset shows the ball"
		)
		local br = fs.readFile("src/client/Controllers/BallRenderer.luau"):gsub("\r", "")
		expect.truthy(
			string.find(br, "local m = if hidden or stageHidden then 1 else 0", 1, true) ~= nil,
			"the stage hide uses the replay's transparency path"
		)
		local shAt = string.find(br, "function BallRenderer:SetStageHidden", 1, true) :: number
		local shBody = string.sub(br, shAt, string.find(br, "\nend\n", shAt, true) :: number)
		expect.equal(string.find(shBody, "ClearAll", 1, true), nil, "the stage hide keeps the effects")
	end)

	test(
		"13. R-247 / R-250: no staged path is planned into the net; crossing kinds clear the bar and land in",
		function()
			local bar = Court.netTopY() + BallSim.radius() + 0.5
			local blockBar = Court.netTopY() + BallSim.radius()
			local crossing = { Spike = true, JumpServe = true, FloatServe = true, Feint = true }
			local n, nCross, nBlock = 0, 0, 0
			for _, kind in FxStageMath.ORDER do
				for _, raw in FxStageMath.KINDS[kind].grades do
					for _, mirror in { false, true } do
						local g = asGrade(raw)
						local p = FxStageMath.plan(kind, g, { mirror = mirror })
						local where = `{kind} {raw} mirror {tostring(mirror)}`
						local pl = BallSim.plan(p.outgoing)
						n += 1
						expect.equal(pl.netPos, nil, `{where} net`)
						expect.equal(pl.tapePos, nil, `{where} tape`)
						expect.equal(pl.faultPos, nil, `{where} antenna`)
						expect.equal(FxStageMath.netWarning(kind, p.outgoing), nil, `{where} no warning`)
						if kind == "Block" then
							nBlock += 1
							-- the hitter's side (+X for side A) on a stuff, our side on a soft (A-274's geometry)
							local hitterSide = if mirror then -1 else 1
							local want = if g == "stuff" then hitterSide else -hitterSide
							expect.equal(
								Court.sideOf(pl.landPos),
								Court.sideOf(Vector3.new(want, 0, 0)),
								`{where} side`
							)
							-- R-250: the incoming spike it blocks clears the tape (ball centre over the net top + radius)
							local it = Trajectory.planeCrossTime(p.incoming, "X", 0, p.contactT)
							expect.truthy(it ~= nil, `{where} the incoming crosses the net plane`)
							local iy = Trajectory.positionAt(p.incoming, it :: number).Y
							expect.truthy(
								iy >= blockBar,
								`{where} incoming over the tape ({iy} < {blockBar})`
							)
						end
						if crossing[kind] then
							nCross += 1
							local ct = Trajectory.planeCrossTime(p.outgoing, "X", 0, pl.landTime)
							expect.truthy(ct ~= nil, `{where} crosses the net plane`)
							local y = Trajectory.positionAt(p.outgoing, ct :: number).Y
							expect.truthy(y >= bar, `{where} over the bar ({y} < {bar})`)
							expect.truthy(Court.isIn(pl.landPos), `{where} lands IN ({pl.landPos})`)
							local far = if mirror then -1 else 1
							expect.truthy(pl.landPos.X * far > 0, `{where} on the far side`)
						end
					end
				end
			end
			expect.equal(n, 38, "19 kind x grade x 2 sides")
			expect.equal(nCross, 16, "crossing plans")
			expect.equal(nBlock, 4, "Block stuff / soft x 2 sides")
			-- forced overrides into the net / an antenna: the warning names it and the spot
			local into = FxStageMath.plan("Spike", "perfect", { aim = Vector3.new(1, -1.5, 0) })
			local pl = BallSim.plan(into.outgoing)
			expect.truthy(pl.netPos ~= nil, "a steep spike override hits the net")
			local w = FxStageMath.netWarning("Spike", into.outgoing) :: string
			expect.truthy(
				w ~= nil
					and string.find(
							w,
							"[NET] FxStage Spike: the outgoing path hits the net at (",
							1,
							true
						)
						== 1,
				w
			)
			local np = pl.netPos :: Vector3
			expect.truthy(
				string.find(w, string.format("%.2f, %.2f, %.2f)", np.X, np.Y, np.Z), 1, true) ~= nil,
				"the spot"
			)
			local wide = FxStageMath.plan("JumpServe", "perfect", { aim = Vector3.new(1, -0.12, 1.3) })
			local wl = FxStageMath.netWarning("JumpServe", wide.outgoing) :: string
			expect.truthy(
				wl ~= nil and string.find(wl, "hits the antenna", 1, true) ~= nil,
				`antenna: {tostring(wl)}`
			)
			-- pin: touch and remote both print it once
			local src = fs.readFile("src/client/Controllers/FxStageController.luau"):gsub("\r", "")
			local _, count =
				string.gsub(src, "local netLine = FxStageMath.netWarning%(p.kind, p.outgoing%)", "")
			expect.equal(count, 2, "touch + remote print the net warning")
		end
	)
end
