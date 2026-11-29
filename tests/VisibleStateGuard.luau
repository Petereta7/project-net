--!strict
-- Q-052 / A-087 item 3: the R-075 (A-059) invariance row as a callable check, so T-108's bot_tune can run it on every
-- candidate param set (`Tune.withOverrides(set, VisibleStateGuard.check)`) and the MatchSim.spec row stays the same code.
-- The body moved unchanged from MatchSim.spec > "R-075: the defence's plans don't change with the hitter's hidden
-- choices" (only re-indented); `check` returns nil when every assertion holds, else the first failure's message.
--
-- R-075 (A-059) invariance row, keep forever: the defence reads the hitter from visible state only. With the same
-- visible state, the hitter's hidden choices (planAttack grid phase, a planned charge / contactAt / jumpAt, an aim
-- commit, being a human) must give identical defence plans, before the take-off (block + read spots) and at it
-- (commitDefence). This is the row that would have caught R-066's oracle (predictedAttack re-ran planAttack).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local VisibleStateGuard = {}

-- A-089: the row's scenes. "outside" = the original R-075 scene (a 1.4 s set to the +z pin, the front-row outside hits);
-- "opposite" = the other pin (z mirrored for the set, the hitter and its hidden plan; a 1.2 s set; the front-row
-- opposite hits and the outside moves to the back row), so the block-path reads run on a second set and attack. The
-- defence (team B) and the rest of team A stand where they did. A candidate is vacuous for the tuner only if a
-- precondition fails in both scenes.
export type Scene = { name: string, z: number, setTime: number, hitterRole: string, otherRole: string }
VisibleStateGuard.SCENES = {
	{ name = "outside", z = 1, setTime = 1.4, hitterRole = "outside", otherRole = "opposite" },
	{ name = "opposite", z = -1, setTime = 1.2, hitterRole = "opposite", otherRole = "outside" },
} :: { Scene }

-- `pre(cond, message)` = a precondition (the row isn't vacuous: the defence blocks this set, the hidden phase moves the
-- hitter). check() asserts it like the original row; checkInvariance() only notes it and keeps comparing.
local function body(pre: (boolean, string) -> (), scene: Scene)
	local STAND = BotBrain.STANDING_Y
	local zs = scene.z
	local g, k = BallSim.feelFor("Set")
	local from = Vector3.new(-8, 10, 0)
	local set = Trajectory.new(
		from,
		BallSim.solveLaunch(from, Vector3.new(-3, STAND, 14 * zs), scene.setTime, g, k),
		0,
		nil,
		g,
		k
	)
	local function v(
		id: number,
		team: string,
		pos: Vector3,
		role: string,
		slot: number,
		position: number
	): any
		local side = BotBrain.sideSign(team)
		return {
			id = id,
			team = team,
			side = side,
			pos = Vector3.new(pos.X, STAND, pos.Z),
			facing = BotBrain.netFacing(side),
			airborne = false,
			busy = false,
			stamina = 100,
			role = role,
			slot = slot,
			position = position,
		}
	end
	local function views(hitterHuman: boolean, hitterAir: boolean): { BotBrain.BotView }
		local hitter = v(2, "A", Vector3.new(-9, 0, 13 * zs), scene.hitterRole, 2, 4)
		hitter.human = if hitterHuman then true else nil
		if hitterAir then
			hitter.pos = Vector3.new(-4.5, STAND + 2, 13.5 * zs)
			hitter.airborne, hitter.busy = true, true
		end
		return {
			v(1, "A", Vector3.new(-8, 0, 0), "setter", 1, 3),
			hitter,
			v(3, "A", Vector3.new(-6, 0, -2), "middle", 3, 2),
			v(4, "A", Vector3.new(-30, 0, -14), scene.otherRole, 4, 1),
			v(5, "A", Vector3.new(-40, 0, 14), "outside", 5, 5),
			v(6, "A", Vector3.new(-30, 0, 0), "middle", 6, 6),
			v(11, "B", Vector3.new(3, 0, -14), "outside", 1, 4),
			v(12, "B", Vector3.new(3, 0, 0), "middle", 2, 3),
			v(13, "B", Vector3.new(3, 0, 14), "opposite", 3, 2),
			v(14, "B", Vector3.new(36, 0, 16), "setter", 4, 1),
			v(15, "B", Vector3.new(40, 0, -16), "outside", 5, 5),
			v(16, "B", Vector3.new(44, 0, 0), "middle", 6, 6),
		}
	end
	local function world(now: number, o: { [string]: any }): BotBrain.World
		return {
			now = now,
			dt = 1 / 60,
			traj = set,
			plan = BallSim.plan(set),
			kind = "Set",
			toucher = 1,
			rally = {
				possession = "A",
				touches = 2,
				lastToucher = 1,
				lastWasBlock = false,
				servingTeam = "B",
				serveLive = false,
			},
			bots = views(o.human == true, o.air == true),
			oneVsOne = false,
			rng = BotBrain.rng(75),
			difficulty = o.difficulty or 1,
			attackPhase = o.phase,
			prev = o.prev or {},
		}
	end
	local function hidden(charge: number, contactAt: number): { [number]: any }
		return {
			[2] = {
				kind = "attack",
				goal = Vector3.new(-5, STAND, 13 * zs),
				goalAt = contactAt - 0.6,
				facing = Vector3.xAxis,
				jumpAt = contactAt - 0.35,
				jumpCharge = charge,
				contactAt = contactAt,
				aimCommit = {
					at = contactAt - 0.15,
					version = 1,
					cell = Vector3.new(30, 0, charge * 20 - 10),
					aim = Vector3.xAxis,
					yaw = charge,
				},
			},
		}
	end
	local function dump(tasks: { [number]: any }): string
		local ids = {}
		for id in tasks do
			table.insert(ids, id)
		end
		table.sort(ids)
		local out = {}
		for _, id in ids do
			local t = tasks[id]
			table.insert(
				out,
				`{id}:{t.kind}:{t.goal}:{t.goalAt}:{t.jumpAt}:{t.jumpCharge}:{t.diveAt}:{t.defence}`
			)
		end
		return table.concat(out, "|")
	end
	local variants = {
		{},
		{ phase = 1 / 60 },
		{ phase = 1 / 120, prev = hidden(1, 1.0) },
		{ prev = hidden(0, 1.3) },
		{ human = true, prev = hidden(0.5, 1.15) },
	}
	for _, d in { 1, 0 } do
		-- Before the take-off: block + read spots at the set.
		local base = dump(BotBrain.assign(world(0, { difficulty = d }), "B", function()
			return false
		end))
		pre(string.find(base, ":block:", 1, true) ~= nil, `{scene.name} d {d}: the defence blocks ({base})`)
		for i, o in variants do
			o.difficulty = d
			local got = dump(BotBrain.assign(world(0, o), "B", function()
				return false
			end))
			expect.equal(got, base, `{scene.name} d {d}: variant {i} (before take-off)`)
		end
		-- The hitter's planner itself is hidden: a defence that re-runs it (the R-066 oracle) moves with it.
		local planAttack = BotBrain.planAttack
		BotBrain.planAttack = function(b, traj, now, untilT, facing, running, serve, margin, phase, fullSpike)
			return planAttack(
				b,
				traj,
				now,
				untilT,
				facing,
				running,
				serve,
				margin,
				(phase or 0) + 1 / 60,
				fullSpike
			)
		end
		local ok, got = pcall(function()
			return dump(BotBrain.assign(world(0, { difficulty = d }), "B", function()
				return false
			end))
		end)
		BotBrain.planAttack = planAttack
		expect.truthy(ok, tostring(got))
		expect.equal(got, base, `{scene.name} d {d}: a shifted hitter planner (before take-off)`)
		-- At the take-off: commitDefence on the airborne hitter.
		local function commit(o: { [string]: any }): string
			o.air, o.difficulty = true, d
			local w = world(0.75, o)
			return dump((BotBrain.commitDefence(w, "B", w.bots[2], nil)))
		end
		local cbase = commit({})
		for i, o in variants do
			expect.equal(commit(table.clone(o)), cbase, `{scene.name} d {d}: variant {i} (at take-off)`)
		end
	end
	-- Not vacuous: the hidden grid phase does move the hitter's own plan.
	local function attackTc(phase: number?): number?
		local tasks = BotBrain.assign(world(0, { phase = phase }), "A", function()
			return false
		end)
		for _, t in tasks do
			if t.kind == "attack" then
				return t.contactAt
			end
		end
		return nil
	end
	local t0, t1 = attackTc(nil), attackTc(1 / 60)
	pre(t0 ~= nil and t1 ~= nil and t0 ~= t1, `{scene.name}: hitter tc {t0} vs {t1}`)
end

-- An error message without the machine's path to the repo ("tests/VisibleStateGuard:142: ...").
local function short(err: any): string
	return (string.gsub(tostring(err), "^.-[/\\]?tests[/\\]", "tests/"))
end

-- nil = the defence's plans don't move with the hitter's hidden choices in every scene (and no scene is vacuous); else
-- the reason. `scenes` (rows only) = a subset of SCENES. The MatchSim.spec R-075 row is `expect.equal(VisibleStateGuard.check(), nil)`.
function VisibleStateGuard.check(scenes: { Scene }?): string?
	local strict = function(cond: boolean, message: string)
		expect.truthy(cond, message)
	end
	for _, scene in scenes or VisibleStateGuard.SCENES do
		local ok, err = pcall(body, strict, scene)
		if not ok then
			return short(err)
		end
	end
	return nil
end

-- For bot_tune (Q-052 / Q-054 / A-089): the same comparisons in every scene, but a precondition that a candidate's
-- params change (e.g. a higher Bot.MinBlockValue so the defence doesn't block a set) is not an oracle: it is noted and
-- the invariance compares still run. Returns (reason?, notes, vacuous): reason = the first invariance failure
-- (disqualifies), notes = the failed preconditions, each with its scene name (reported, not disqualifying), vacuous =
-- a precondition failed in every scene (A-089: then the block-path reads weren't checked; the tuner may search such
-- a set but can't adopt it).
function VisibleStateGuard.checkInvariance(scenes: { Scene }?): (string?, { string }, boolean)
	local notes: { string } = {}
	local vacuous = true
	for _, scene in scenes or VisibleStateGuard.SCENES do
		local before = #notes
		local ok, err = pcall(body, function(cond: boolean, message: string)
			if not cond then
				table.insert(notes, message)
			end
		end, scene)
		if not ok then
			return short(err), notes, false
		end
		if #notes == before then
			vacuous = false
		end
	end
	return nil, notes, vacuous
end

return VisibleStateGuard
