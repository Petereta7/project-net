--!strict
-- T-096 part 3, the setter-call rule (human 1:25 PM PST Nov 30: "the setter communicates with their team what sets
-- they're going to do and the team adjusts"), behind Bot.SetByTempo (default 0: nothing here runs).
--   * BotBrain.calledSet: the called set's planned path is the server's own set (TouchMath.buildSet with the call's look
--     + charge at its planned power) from the planned contact; it passes the hitter's point at the tempo's time.
--   * BotBrain.calledPlan: the called hitter's attack, planned before the Set touch on that path: at Quick its
--     approach (the run-up, else the jump charge) starts before the set contact (Medium / High have room for today's
--     half-charge jump after it); at
--     every tempo its contact comes at the tempo's time (no earlier than the called point's time less Bot.CallEarly,
--     nor than the replan on the real set would put it, nor before the aim commit's lead), and a Medium set is met
--     with a stronger spike than the plan made at the touch could reach (Q-072's trace: half-charge jumps, power ~122).
--   * BotBrain.callHolds: the replan on the real set keeps the called task while the real ball at its contact time is
--     within Bot.CallKeep of the planned one; a passed contact or a plain attack is not kept.
--   * assign on worlds captured from a flag-1 match: the call is made at the pass (touch 2) and the other bots cover;
--     a different pass re-times the hitter in that one plan; the set-touch replan keeps a call that holds (no new task)
--     and replans one that doesn't; the other team's plan is the same with or without our call in `prev` (it reads the
--     set only from the ball, VisibleStateGuard).
--   * MatchSim (flag 1, 30 / 60 / 144 fps): every on-call tempo spike was planned before its Set touch.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local BotTeam = require("../src/shared/BotTeam")
local MatchLog = require("../src/shared/MatchLog")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local T0 = 1000
local POS_EPS = 0.05
local SIDE = BotBrain.sideSign("A")
-- R-194: the net plane, and how far a set's landing must be from it for a row to read its side. Nearer than this (or a set
-- that meets the net) is a float boundary: the landing X and the net clip move by an ulp of libm `exp` between platforms.
local NET_X = 0
local NET_CLEAR = 0.25

local function view(id: number, role: string, pos: Vector3): BotBrain.BotView
	return {
		id = id,
		team = "A",
		side = SIDE,
		pos = pos,
		facing = BotBrain.netFacing(SIDE),
		airborne = false,
		busy = false,
		stamina = 100,
		role = role,
		slot = id,
	}
end

-- A pass that falls through the setter's contact `contact` at T0 + 0.9, and the call: a set from there at T0 + 0.9 to
-- `option`'s point at `tempo` (nil when that tempo can't reach it).
local function call(option: string, tempo: string): (Trajectory.Trajectory, Vector3, BotBrain.TempoPlan?)
	local setter = BotTeam.setterTarget(SIDE)
	local contact = Vector3.new(setter.X, BotBrain.STANDING_Y + 3.5, setter.Z)
	local g, k = BallSim.feelFor("Receive")
	local start = contact + Vector3.new(SIDE * 20, 6, 6)
	local pass = Trajectory.new(start, BallSim.solveLaunch(start, contact, 0.9, g, k), T0, nil, g, k)
	local point = BotTeam.attackPoint(SIDE, option, contact.Z)
	local plan = BotBrain.tempoTarget(contact, point, tempo, 1) -- A-116 step 2: chooseSet's own target
	if plan then
		plan.at, plan.power = T0 + 0.9, 1
	end
	return pass, point, plan
end

-- The called hitter waits at its approach spot (the transition spot it walks to before a set).
local function hitterFor(option: string): BotBrain.BotView
	local role = if option == "pipe" then "outside" else option
	return view(4, role, BotTeam.approachSpot(SIDE, option))
end

local function approachStart(a: BotBrain.AttackPlan): number
	if a.running and a.runFrom then
		return a.runFrom
	end
	return a.jumpAt - a.charge * Tune.get("Jump.ChargeTime")
end

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deepCopy(x)
	end
	return out
end

local function events(lines: { string }): { any }
	local out = {}
	for _, line in lines do
		table.insert(out, MatchLog.decode(line))
	end
	return out
end

local function never(_: number): boolean
	return false
end

-- Runs a row with Bot.SetByTempo 1 (the captured worlds were planned with it; a replay must be too).
local function flagOn(fn: () -> ()): () -> ()
	return function()
		Tune.withOverrides({ ["Bot.SetByTempo"] = 1 }, fn)
	end
end

-- Field-by-field equality of two task maps (Vector3 by value).
local function sameTasks(a: { [number]: any }, b: { [number]: any }, what: string)
	for id, t in a do
		local u = b[id]
		expect.truthy(u ~= nil, `{what}: bot {id} has a task in both`)
		for k, x in t do
			if type(x) ~= "table" then
				expect.truthy(x == u[k], `{what}: bot {id} {k} {x} vs {u[k]}`)
			end
		end
	end
	for id in b do
		expect.truthy(a[id] ~= nil, `{what}: bot {id} has a task in both`)
	end
end

-- Worlds captured from one flag-1 match (seed 8402, difficulty 1): every assign call's world (deep-copied before the
-- plan) and its tasks, in order. Memoised per Ball.TimeScale (A-182 / R-194): a BallTime1-pinned row and an unpinned
-- row play different matches, so a shared memo made a row's scenes depend on which row ran first in the process.
-- T-244 batch report, slice 6: the same for a HitPre244-pinned row (the receive box, the jump charge, the buffers, the bot
-- stance speed): the key carries those values too, so the pinned row and its live twin each record their own match.
type Captured = { team: string, w: BotBrain.World, tasks: { [number]: BotBrain.Task } }
local captured: { [string]: { Captured } } = {}
local MEMO_KEYS = {
	"Ball.TimeScale",
	"Receive.BoxForward",
	"Receive.BoxUp",
	"Receive.BoxSize.Thickness",
	"Receive.ArcHeight",
	"Jump.ChargeTime",
	"Receive.BufferTime",
	"Set.BufferTime",
	"Spike.BufferTime",
	-- T-263: the charge times (a ChargePre263 row records on 0.57 s, the others on 0.45 s; one memo served both)
	"Spike.ChargeTime",
	"Set.ChargeTime",
	"Receive.ChargeTime",
}
local function memoKey(): string
	local parts = {}
	for _, k in MEMO_KEYS do
		table.insert(parts, tostring(Tune.get(k)))
	end
	table.insert(parts, tostring(BotBrain.motion.stanceSpeed(nil)))
	return table.concat(parts, "|")
end
local function capture(): { Captured }
	local scale = memoKey()
	local memo = captured[scale]
	if memo then
		return memo
	end
	local out: { Captured } = {}
	local assign = BotBrain.assign
	BotBrain.assign = function(w: any, team: any, ready: any): any
		local copy = deepCopy(w)
		local tasks = assign(w, team, ready)
		table.insert(out, { team = team, w = copy, tasks = deepCopy(tasks) })
		return tasks
	end :: any
	local ok, err = pcall(function()
		Tune.withOverrides({ ["Bot.SetByTempo"] = 1 }, function()
			MatchRecord.record({ fps = 60, teamSize = 6, seed = 8402, difficulty = 1 }, 4, "t")
		end)
	end)
	BotBrain.assign = assign
	if not ok then
		error(err, 0)
	end
	captured[scale] = out
	return out
end

-- The called attack task in `tasks` (nil = none).
local function calledIn(tasks: { [number]: BotBrain.Task }): (number?, BotBrain.Task?)
	for id, t in tasks do
		if t.kind == "attack" and t.callBall then
			return id, t
		end
	end
	return nil, nil
end

local OPTIONS = { "outside", "opposite", "middle", "pipe" }

return function(test)
	-- T-263 (Spike / Set / Receive.ChargeTime 0.57 -> 0.45): scenes found on the 0.57 s charge (tests/ChargePre263); live
	-- twins on 0.45 s owed. Applied first, so the older pins win where they overlap.
	test = require("./ChargePre263")(test, {
		"assign (flag 1): at the set touch a call that holds is kept (no new task), a missed one is replanned; the other team's plan ignores the call (live box)",
	})
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. T-253 B report slice 2: the live twin is the "(live box)" row below, which
	-- carries no pin, so it already runs on the slowed run-up.
	test = require("./RunPreSlow")(test, {
		"assign (flag 1): at the set touch a call that holds is kept (no new task), a missed one is replanned; the other team's plan ignores the call",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"assign (flag 1): at the set touch a call that holds is kept (no new task), a missed one is replanned; the other team's plan ignores the call",
	})
	-- T-227: scenes built on the pre-T-227 pass (ArcHeight 16, 52.9 / 16.3); the taller fitted pass changes the play
	-- (set options, timing, seeds), not the logic these rows check (tests/ReceivePre227)
	test = require("./ReceivePre227")(test, {
		"MatchSim (flag 1, 30 / 60 / 144 fps): every on-call tempo spike was planned before its Set touch",
	})
	test = require("./BallTime1")(test, {
		"calledSet: the server's own set from the planned contact; it passes the point at the tempo",
		"calledPlan: planned before the touch; a Quick / Medium approach starts before the set contact, a full-spike target gets a full jump; contact at the tempo's time, no earlier than the real-set replan's",
		"calledPlan vs the plan made at the touch: a Medium set is met with a stronger spike when the call comes first",
		"callHolds: kept within Bot.CallKeep of the planned ball, before the contact, called attacks only",
		"assign (flag 1): at the set touch a call that holds is kept (no new task), a missed one is replanned; the other team's plan ignores the call",
		"MatchSim (flag 1, 30 / 60 / 144 fps): every on-call tempo spike was planned before its Set touch",
	})
	test(
		"calledSet: the server's own set from the planned contact; it passes the point at the tempo",
		function()
			local rows = 0
			for _, option in OPTIONS do
				for _, tempo in { "Quick", "Medium", "High" } do
					local pass, _, plan = call(option, tempo)
					if plan then
						rows += 1
						local set = BotBrain.calledSet(pass, plan) :: Trajectory.Trajectory
						local server = TouchMath.buildSet(
							pass,
							plan.at :: number,
							Vector3.xAxis,
							plan.look,
							false,
							1,
							plan.charge
						)
						expect.truthy(
							set.v0 == server.v0 and set.p0 == server.p0 and set.t0 == server.t0,
							"buildSet"
						)
						local at = Trajectory.positionAt(set, (plan.at :: number) + plan.flight)
						expect.truthy(
							(at - plan.target).Magnitude < POS_EPS,
							`{option} {tempo}: {at} vs {plan.target}`
						)
					end
				end
			end
			expect.truthy(rows >= 6, `enough reachable calls ({rows})`)
			local pass, _, plan = call("outside", "High")
			local legacy = table.clone(plan :: BotBrain.TempoPlan)
			legacy.at = nil
			expect.equal(BotBrain.calledSet(pass, legacy), nil, "no contact time: no called set")
		end
	)

	test(
		"calledPlan: planned before the touch; a Quick / Medium approach starts before the set contact, a full-spike target gets a full jump; contact at the tempo's time, no earlier than the real-set replan's",
		function()
			local lead = BotBrain.aimCommitLead(1)
			local rows = 0
			for _, option in OPTIONS do
				for _, tempo in BotTeam.tempoOrder(option, 0) do
					local pass, _, plan = call(option, tempo)
					if plan then
						local at = plan.at :: number
						local hitter = hitterFor(option)
						local set = BotBrain.calledSet(pass, plan) :: Trajectory.Trajectory
						local a =
							BotBrain.calledPlan(hitter, set, plan, T0, BotBrain.netFacing(SIDE), 0, lead)
						expect.truthy(a ~= nil, `{option} {tempo}: the hitter has a called attack`)
						local p = a :: BotBrain.AttackPlan
						rows += 1
						-- Quick and Medium: the approach (run-up, else charge) starts before the set contact. A-116 step 2:
						-- the target is the full spike's hand (BotBrain.fullHitY), so a Medium hitter (0.8 s) charges a
						-- full jump and has to start before the touch; a High (1.05 s) has room for the full charge after
						-- it. Wherever the set reaches the full-spike hand, the jump is fully charged.
						if tempo == "Quick" or tempo == "Medium" then
							expect.truthy(
								approachStart(p) < at,
								`{option} {tempo}: approach starts {approachStart(p) - at} s after the set contact`
							)
						end
						if math.abs(plan.target.Y - BotBrain.fullHitY()) < 1e-9 and tempo ~= "Quick" then
							expect.truthy(
								p.charge >= 1 - 1e-9,
								`{option} {tempo}: jump charge {p.charge} at the full-spike target`
							)
						end
						if tempo == "Quick" then
							-- T-236 part B: the full-power Quick is met at its point (its own flight), within one grid step
							expect.truthy(
								p.tc >= at + plan.flight - 1e-9
									and p.tc <= at + plan.flight + BotBrain.ATTACK_STEP + 1e-9,
								`{option} Quick: contact {p.tc - at} s vs its point at {plan.flight} s`
							)
							expect.truthy(
								plan.flight < Tune.get("Set.TempoQuick"),
								"a faster Quick than the old one"
							)
						else
							expect.truthy(
								p.tc >= at + math.max(BotLimits.reaction() + 0.2, lead) - 1e-9,
								`{option} {tempo}: contact {p.tc - at} s after the set`
							)
						end
						expect.truthy(p.tc <= at + plan.flight + 0.5, "inside the set's window")
						-- timed to the tempo: not before the called point's time less Bot.CallEarly (a contact near the
						-- setter is a quick at every option)
						expect.truthy(
							p.tc >= at + plan.flight - Tune.get("Bot.CallEarly") - 1e-9,
							`{option} {tempo}: contact {p.tc - at} s vs the tempo's {plan.flight} s`
						)
						print(
							string.format(
								"    %-8s %-6s contact +%.3f s, approach %+.3f s, jump charge %.1f, %s, quality %.2f",
								option,
								tempo,
								p.tc - at,
								approachStart(p) - at,
								p.charge,
								if p.running then "run" else "stand",
								BotBrain.attackQuality(p)
							)
						)
					end
				end
			end
			expect.truthy(rows >= 6, `enough reachable calls ({rows})`)
		end
	)

	test(
		"calledPlan vs the plan made at the touch: a Medium set is met with a stronger spike when the call comes first",
		function()
			local better = 0
			for _, option in { "outside", "opposite", "pipe" } do
				local pass, _, plan = call(option, "Medium")
				if plan then
					local at = plan.at :: number
					local hitter = hitterFor(option)
					local facing = BotBrain.netFacing(SIDE)
					local set = BotBrain.calledSet(pass, plan) :: Trajectory.Trajectory
					local early =
						BotBrain.calledPlan(hitter, set, plan, T0, facing, 0, BotBrain.aimCommitLead(1))
					local late = BotBrain.planAttackChoice(hitter, set, at, at + plan.flight + 0.5, facing)
					expect.truthy(early ~= nil, `{option}: called plan`)
					local qe = BotBrain.attackQuality(early :: BotBrain.AttackPlan)
					local ql = if late then BotBrain.attackQuality(late) else 0
					expect.truthy(qe >= ql - 1e-9, `{option}: called {qe} vs at the touch {ql}`)
					if qe > ql + 0.05 then
						better += 1
					end
				end
			end
			expect.truthy(better >= 1, `a Medium call beats the touch-time plan somewhere ({better})`)
		end
	)

	test(
		"callHolds: kept within Bot.CallKeep of the planned ball, before the contact, called attacks only",
		function()
			local pass, _, plan = call("outside", "High")
			local p = plan :: BotBrain.TempoPlan
			local set = BotBrain.calledSet(pass, p) :: Trajectory.Trajectory
			local tc = (p.at :: number) + p.flight
			local ball = Trajectory.positionAt(set, tc)
			local task: BotBrain.Task = {
				kind = "attack",
				goal = Vector3.zero,
				goalAt = 0,
				facing = Vector3.xAxis,
				contactAt = tc,
				callBall = ball,
				callTakeoff = Vector3.zero,
			}
			local keep = Tune.get("Bot.CallKeep")
			local function shifted(d: number): Trajectory.Trajectory
				return Trajectory.new(
					set.p0 + Vector3.new(0, 0, d),
					set.v0,
					set.t0,
					nil,
					set.gravity,
					set.drag
				)
			end
			expect.truthy(BotBrain.callHolds(task, set, p.at :: number), "the planned set")
			expect.truthy(BotBrain.callHolds(task, shifted(keep - 0.05), p.at :: number), "just inside")
			expect.truthy(not BotBrain.callHolds(task, shifted(keep + 0.05), p.at :: number), "just outside")
			expect.truthy(BotBrain.callHolds(task, set, tc - 1 / 60), "a frame before the contact")
			expect.truthy(not BotBrain.callHolds(task, set, tc), "the contact passed")
			local plain = table.clone(task)
			plain.callBall = nil
			expect.truthy(not BotBrain.callHolds(plain, set, p.at :: number), "a plain attack")
			local other = table.clone(task)
			other.kind = "base"
			expect.truthy(not BotBrain.callHolds(other, set, p.at :: number), "not an attack")
			expect.truthy(not BotBrain.callHolds(nil, set, p.at :: number), "no task")
			Tune.withOverrides({ ["Bot.CallKeep"] = 0.5 }, function()
				expect.truthy(
					not BotBrain.callHolds(task, shifted(0.6), p.at :: number),
					"the TUNE moves the bound"
				)
			end)
		end
	)

	test(
		"assign (flag 1): the call is made at the pass, the others cover, and a different pass re-times the hitter in that plan",
		flagOn(function()
			local calls = 0
			for _, c in capture() do
				local id, t = calledIn(c.tasks)
				if id and t and c.w.kind ~= "Set" then
					calls += 1
					-- the plan that made it was a pass to our setter (touch 2), before any Set
					expect.equal(c.w.rally.possession, c.team, "our ball")
					expect.equal(c.w.rally.touches, 1, "touch 2's plan")
					local setT: number? = nil
					for _, task in c.tasks do
						if task.kind == "set" then
							setT = task.pressAt
						end
					end
					expect.truthy(setT ~= nil, "the setter sets in the same plan")
					expect.truthy(
						(t.contactAt :: number) > (setT :: number),
						"the contact comes after the set"
					)
					-- the others cover the called hitter's take-off (BotTeam.coverSpots), not stand in the base formation
					local spots = BotTeam.coverSpots(BotBrain.sideSign(c.team), t.callTakeoff :: Vector3)
					local covering = 0
					for _, task in c.tasks do
						if task.kind == "base" then
							for _, s in spots do
								if
									(Vector3.new(task.goal.X, 0, task.goal.Z) - Vector3.new(s.X, 0, s.Z)).Magnitude
									< 1e-3
								then
									covering += 1
								end
							end
						end
					end
					expect.truthy(covering >= 1, "someone covers the called attack")
					-- re-call: the same plan on a different pass (the ball 1.5 studs off) re-times the hitter at once
					if calls == 1 then
						local w = deepCopy(c.w)
						local again = BotBrain.assign(deepCopy(c.w), c.team, never)
						local _, same = calledIn(again)
						expect.truthy(same ~= nil and same.contactAt == t.contactAt, "deterministic")
						local tr = w.traj
						w.traj = Trajectory.new(
							tr.p0,
							tr.v0 + Vector3.new(0, 0, 1.5),
							tr.t0,
							tr.curves,
							tr.gravity,
							tr.drag
						)
						w.plan = BallSim.plan(w.traj)
						local moved = BotBrain.assign(w, c.team, never)
						local _, re = calledIn(moved)
						expect.truthy(re ~= nil, "still a call after the other pass")
						expect.truthy(
							(re :: BotBrain.Task).callBall ~= t.callBall,
							"re-timed on the new pass in the same plan"
						)
					end
				end
			end
			expect.truthy(calls >= 3, `calls made at the pass ({calls})`)
		end),
		{ slow = true }
	)

	local SET_TOUCH_ROW =
		"assign (flag 1): at the set touch a call that holds is kept (no new task), a missed one is replanned; the other team's plan ignores the call"
	local setTouchRow = flagOn(function()
		local kept, replanned, theirs, nearNet, readers, crossing = 0, 0, 0, 0, 0, 0
		for _, c in capture() do
			local prev = c.w.prev
			if c.w.kind == "Set" and prev then
				for id, old in prev do
					if
						old.kind == "attack"
						and old.callBall
						and old.contactAt
						and old.contactAt > c.w.now
					then
						local mine = false
						for _, b in c.w.bots do
							if b.id == id and b.team == c.team then
								mine = true
							end
						end
						if mine and BotBrain.callHolds(old, c.w.traj, c.w.now) then
							kept += 1
							-- the same world with the real set landing on the other side (a set that would cross the net
							-- untouched: the plan reads it as the other side's ball): still kept
							do
								local w = deepCopy(c.w)
								local land = w.plan.landPos
								local s = BotBrain.sideSign(c.team)
								w.plan.landPos =
									Vector3.new(-s * math.max(math.abs(land.X), 1), land.Y, land.Z)
								w.plan.netTime = nil -- a clean crossing: BotBrain reads the side from landPos alone
								expect.truthy(
									math.abs(w.plan.landPos.X - NET_X) >= NET_CLEAR,
									"the crossing scene is clear of the net"
								)
								expect.equal(
									BotBrain.assign(w, c.team, never)[id],
									nil,
									"kept on a set that would cross the net"
								)
								crossing += 1
							end
							expect.equal(c.tasks[id], nil, "kept: the plan gives the hitter no new task")
							local _, other = calledIn(c.tasks)
							expect.equal(other, nil, "and nobody else a called attack")
							-- the same world with the hitter still on the ground (a run-up, no charge yet): the call
							-- that holds is kept; the call 2 studs off is replanned on the real set in this plan (a
							-- busy hitter keeps its jump in the driver instead: BotDriver.replan)
							local function grounded(shift: number): { [number]: BotBrain.Task }
								local w = deepCopy(c.w)
								for _, b in w.bots do
									if b.id == id then
										b.busy, b.airborne = false, false
									end
								end
								w.prev[id].callBall = (old.callBall :: Vector3) + Vector3.new(0, 0, shift)
								return BotBrain.assign(w, c.team, never)
							end
							expect.equal(grounded(0)[id], nil, "grounded, the call holds: kept")
							local re = grounded(2)
							expect.truthy(re[id] ~= nil, "a missed call: the hitter gets a new task")
							local _, stale = calledIn(re)
							expect.equal(stale, nil, "a missed call is not kept")
							-- a set that lands on our side is attacked from the real path; one that would cross the
							-- net untouched is the other side's ball to the plan, with or without a call (flag 0 too)
							-- R-194: BotBrain's side read (assignTasks' landSide) is landPos.X, or the hit side (traj.p0)
							-- for a set that meets the net. The count is checked only on scenes clear of the net, where
							-- every platform agrees; a scene on the line is counted, not read.
							local landX = c.w.plan.landPos.X
							local clear = c.w.plan.netTime == nil and math.abs(landX - NET_X) >= NET_CLEAR
							local ours = landX * BotBrain.sideSign(c.team) > 0
							if not clear then
								nearNet += 1
							elseif ours then
								replanned += 1
							else
								theirs += 1
							end
							local attackers = 0
							for _, task in re do
								if task.kind == "attack" then
									attackers += 1
									expect.equal(task.callBall, nil, "planned on the real set, not a call")
								end
							end
							if clear then
								expect.truthy(
									math.abs(landX - NET_X) >= NET_CLEAR,
									"a read scene is clear of the net"
								)
								expect.equal(attackers, if ours then 1 else 0, "one attack from the real set")
							end
						elseif not mine then
							-- the other team: the same plan without our calls in prev
							readers += 1
							local a = BotBrain.assign(deepCopy(c.w), c.team, never)
							-- (every call of ours stripped: the called tasks become plain attacks)
							local w = deepCopy(c.w)
							for _, t in w.prev do
								t.callBall, t.callTakeoff = nil, nil
							end
							local b = BotBrain.assign(w, c.team, never)
							sameTasks(a, b, "the other team")
						end
					end
				end
			end
		end
		print(
			`    kept {kept} (set crossing the net untouched {crossing}), replanned {replanned}, their side {theirs}, on the net line {nearNet}, other team {readers}`
		)
		expect.truthy(kept >= 3, `kept calls ({kept})`)
		expect.truthy(crossing >= 1, `a kept call on a set that would cross the net ({crossing})`)
		expect.truthy(replanned >= 1, `replanned misses ({replanned})`)
		expect.truthy(readers >= 3, `other-team plans checked ({readers})`)
	end)
	test(SET_TOUCH_ROW, setTouchRow, { slow = true })
	-- T-244 batch report, slice 6: unpinned on bfbf7249 (Dec 8, seed 8402's flag-1 match recorded on today's Config) the
	-- row passes as it stands: kept 5 (5 on a set that would cross the net), replanned 1, their side 4, other team 5 (the
	-- pinned row, now on its own recording: 4 / 1 / 3 / 4).
	-- Mutant (by hand): callHolds always false fails both ("kept calls (0)").
	test(`{SET_TOUCH_ROW} (live box)`, setTouchRow, { slow = true })

	test(
		"MatchSim (flag 1, 30 / 60 / 144 fps): every on-call tempo spike was planned before its Set touch",
		function()
			local n, early = 0, 0
			local byTempo: { [string]: number } = {}
			for _, fps in { 30, 60, 144 } do
				local rec
				Tune.withOverrides({ ["Bot.SetByTempo"] = 1 }, function()
					rec =
						MatchRecord.record({ fps = fps, teamSize = 6, seed = 8403, difficulty = 1 }, 12, "t")
				end)
				expect.equal(rec.err, nil, `{fps} fps`)
				local lastAttack: { [number]: number } = {}
				local setT, tempo, called = nil :: number?, nil :: string?, nil :: number?
				local pending: any = nil
				local plans: { [string]: any } = {}
				local fn, fearly = 0, 0
				for _, e in events(rec.lines) do
					if e.ev == "decision" and e.action == "attack" and e.bot then
						lastAttack[e.bot] = tonumber(e.t) or 0
					elseif e.ev == "setplan" then
						plans[e.team] = e
					elseif e.ev == "setcontact" then
						pending = e
					elseif e.ev == "touch" and e.accepted and e.kind == "Set" then
						setT = tonumber(e.t)
						tempo = if pending then pending.tempo else nil
						local p = plans[e.team]
						called = if p and p.setter == e.who then p.hitter else nil
						pending = nil
					elseif e.ev == "touch" and e.accepted and e.kind == "Spike" and not e.serve then
						if setT and tempo and called == e.who then
							fn += 1
							byTempo[tempo] = (byTempo[tempo] or 0) + 1
							local t = lastAttack[e.who]
							if t and t < setT then
								fearly += 1
							end
						end
						setT = nil
					end
				end
				print(`    {fps} fps: on-call tempo spikes {fn}, planned before the set {fearly}`)
				expect.truthy(fn >= 3, `{fps} fps: on-call tempo spikes happen ({fn})`)
				expect.equal(
					fearly,
					fn,
					`{fps} fps: every on-call tempo spike was planned before its Set touch`
				)
				n += fn
				early += fearly
			end
			print(
				`    all: {n} (quick {byTempo.Quick or 0}, medium {byTempo.Medium or 0}, high {byTempo.High or 0}), planned before the set {early}`
			)
			expect.truthy(
				(byTempo.Medium or 0) >= 1 and (byTempo.High or 0) >= 1,
				"medium and high calls happen"
			)
		end,
		{ slow = true }
	)
end
