--!strict
-- R-069 fix 4: on a spike's arrival the dig plan sent every bot but the owner and the backup to its transition spot
-- (assignTasks' setPhase("transition")), so the cover committed at the hitter's take-off (commitDefence's runs) was
-- dropped before the dig. With Bot.CoverHold 1 a member the dig plan leaves on its transition spot keeps its commit
-- run (BotBrain.holdCover); the touch-2 plan after the dig moves everyone to transition.
--   * holdCover, pure: a commit / tip run on the phase task is held; an owner / backup / sticky task (not the phase
--     task) is never overwritten; a pre-dive, a read spot (no defence) or a plain base is not held; flag 0 / no prev
--     = nothing held;
--   * live: commitDefence at the take-off, then the spike to one read cell, then B's dig plan (BotBrain.assign):
--     flag 0 sends every committed non-owner to transition; flag 1 holds at least one commit run, and the owner and
--     backup tasks are the same at both flags; the touch-2 plan (after the dig) holds nothing;
--   * the TuneList row (0 .. 1, default 0).
-- Mutations (run, reverted; 8 of 8 killed): the flag test dropped -> rows 1 + 2; the phase-task check dropped (an owner
-- overwritten) -> rows 1 + 2; the defence check dropped -> row 1; "tip" dropped -> row 1; the kind check dropped (a
-- receive tagged commit) -> row 1; the touch-1 gate dropped -> row 2 (the low touch-2 pass); the end-of-plan holdCover
-- call dropped -> row 2; the held run not written -> rows 1 + 2. The `six` gate is equivalent (commitDefence makes runs
-- only in 6v6).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y

local function bot(id: number, team: string, pos: Vector3, position: number): BotBrain.BotView
	local side = if team == "A" then -1 else 1
	return {
		id = id,
		team = team,
		side = side,
		pos = pos,
		facing = BotBrain.netFacing(side),
		airborne = false,
		busy = false,
		stamina = 100,
		role = BotTeam.roleFor(position, 6),
		slot = position,
		position = position,
	}
end

local function base(goal: Vector3, defence: string?): BotBrain.Task
	return { kind = "base", goal = goal, goalAt = 1, facing = Vector3.xAxis, defence = defence } :: any
end

-- A's set to its opposite / outside pin
local function pinSet(option: string): Trajectory.Trajectory
	local from = Vector3.new(-10, 9, 0)
	local old = Trajectory.new(from, Vector3.zero, 0)
	local point = BotTeam.attackPoint(-1, option, 0)
	local dir, aim = BotBrain.setAim(from, point, -1)
	return TouchMath.buildSet(old, 0, dir, aim, false, 1)
end

local function world(traj: Trajectory.Trajectory, now: number, back: { Vector3 }): BotBrain.World
	local pin = Court.halfWidth() - Config.Bot.PinInset
	local bots: { BotBrain.BotView } = {
		bot(1, "A", Vector3.new(-10, STAND, 0), 1),
		bot(2, "A", Vector3.new(-6, STAND, pin), 2),
		bot(3, "A", Vector3.new(-30, STAND, -10), 3),
		bot(4, "A", Vector3.new(-40, STAND, 10), 4),
		bot(5, "A", Vector3.new(-40, STAND, -10), 5),
		bot(6, "A", Vector3.new(-25, STAND, 0), 6),
		bot(11, "B", Vector3.new(2, STAND, -pin), 2),
		bot(12, "B", Vector3.new(2, STAND, 0), 3),
		bot(13, "B", Vector3.new(2, STAND, pin), 4),
		bot(14, "B", back[1], 5),
		bot(15, "B", back[2], 1),
		bot(16, "B", back[3], 6),
	}
	return {
		now = now,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = "Set",
		toucher = 1,
		rally = {
			possession = "A",
			touches = 2,
			lastToucher = 1,
			lastWasBlock = false,
			servingTeam = "A",
			serveLive = false,
		},
		bots = bots,
		oneVsOne = false,
		rng = BotBrain.rng(9),
		difficulty = 1,
	} :: any
end

local LAYOUTS: { { Vector3 } } = {
	{ Vector3.new(40, STAND, 14), Vector3.new(40, STAND, -14), Vector3.new(26, STAND, 0) },
	{ Vector3.new(30, STAND, 10), Vector3.new(34, STAND, 14), Vector3.new(38, STAND, 6) },
	{ Vector3.new(24, STAND, 12), Vector3.new(28, STAND, 4), Vector3.new(47, STAND, -21) },
}

local function never(_id: number): boolean
	return false
end

type Scene = {
	commit: { [number]: BotBrain.Task }, -- commitDefence's tasks at the take-off
	runs: { number }, -- members on a commit run (sorted)
	dig: (flag: number) -> { [number]: BotBrain.Task }, -- B's dig plan on the spike at flag `flag`
	-- B's touch-2 plan after the dig at flag `flag`; low = a dig pass that never rises to the set box (no set: the plan
	-- falls through to the receive path's end)
	after: (flag: number, low: boolean?) -> { [number]: BotBrain.Task },
}

-- the take-off commit on `option`'s set for layout `back`, then the spike to read cell `cell` (1 = the most likely)
local function scene(option: string, back: { Vector3 }, cell: number): Scene?
	local set = pinSet(option)
	local tc = Trajectory.timeAtHeight(set, 14) :: number
	local contact = Trajectory.positionAt(set, tc)
	local facing = Vector3.xAxis
	local right = facing:Cross(Vector3.yAxis)
	local hand = Vector3.new(contact.X, STAND, contact.Z)
		- facing * Tune.get("Spike.HandForward")
		- right * Tune.get("Spike.HandSide")
	local w = world(set, tc - 0.5, back)
	w.bots[2].pos = hand
	w.bots[2].facing = facing
	w.bots[2].airborne = true
	local commit, odds = Tune.withOverrides({ ["Bot.IntentBoard"] = 0 }, function()
		return BotBrain.commitDefence(w, "B", w.bots[2], nil)
	end)
	if odds == nil or odds[cell] == nil then
		return nil
	end
	local runs: { number } = {}
	for id, t in commit do
		if t.kind == "base" and t.defence == "commit" then
			table.insert(runs, id)
		end
	end
	table.sort(runs)
	local spike = odds[cell].traj
	local function plan(
		flag: number,
		kind: string,
		touches: number,
		possession: string,
		low: boolean?
	): { [number]: BotBrain.Task }
		local v = world(spike, spike.t0 + 1 / 60, back)
		v.kind = kind
		v.toucher = if possession == "A" then 2 else 14
		v.rally.possession = possession
		v.rally.touches = touches
		v.rally.lastToucher = v.toucher
		v.prev = commit
		if kind ~= "Spike" then
			-- the dig: B's pass toward its setter from where the spike came down
			local from =
				Trajectory.positionAt(spike, (Trajectory.timeAtHeight(spike, STAND) or spike.t0 + 0.5))
			v.traj = if low
				then Trajectory.new(Vector3.new(from.X, 1, from.Z), Vector3.new(-12, 1, -from.Z * 0.5), v.now)
				else Trajectory.new(
					Vector3.new(from.X, 3, from.Z),
					Vector3.new(-12, 30, -from.Z * 0.5),
					v.now
				)
			v.plan = BallSim.plan(v.traj)
			v.prev = plan(flag, "Spike", 3, "A")
		end
		return Tune.withOverrides({ ["Bot.IntentBoard"] = 0, ["Bot.CoverHold"] = flag }, function()
			return BotBrain.assign(v, "B", never)
		end)
	end
	return {
		commit = commit,
		runs = runs,
		dig = function(flag: number)
			return plan(flag, "Spike", 3, "A")
		end,
		after = function(flag: number, low: boolean?)
			return plan(flag, "Dig", 1, "B", low)
		end,
	}
end

return function(test)
	test("R-069 fix 4: holdCover holds a commit / tip run left on its phase task, nothing else", function()
		local g = Vector3.new(30, STAND, 0)
		local phase: { [number]: BotBrain.Task } = {}
		for id = 1, 8 do
			phase[id] = base(Vector3.new(10, STAND, id), nil)
		end
		local receive: BotBrain.Task =
			{ kind = "receive", goal = g, goalAt = 1, facing = Vector3.xAxis } :: any
		local predive: BotBrain.Task = base(g, "predive")
		predive.kind = "predive"
		local prev: { [number]: BotBrain.Task } = {
			[1] = base(g, "commit"), -- held
			[2] = base(g, "tip"), -- held (board 1's block cover)
			[3] = base(g, "commit"), -- the owner now: its receive stays
			[4] = predive, -- never held
			[5] = base(g, "deep"), -- a read spot, not a commit
			[6] = base(g, nil), -- a plain base
			-- 7: no task before
			[8] = { kind = "receive", goal = g, goalAt = 1, facing = Vector3.xAxis, defence = "commit" } :: any, -- not a run
		}
		local function run(
			flag: number,
			p: { [number]: BotBrain.Task }?
		): ({ number }, { [number]: BotBrain.Task })
			local tasks = table.clone(phase)
			tasks[3] = receive
			return Tune.withOverrides({ ["Bot.CoverHold"] = flag }, function()
				return BotBrain.holdCover(p, tasks, phase)
			end),
				tasks
		end
		local held, tasks = run(1, prev)
		expect.equal(#held, 2)
		expect.equal(held[1], 1)
		expect.equal(held[2], 2)
		expect.truthy(tasks[1] == prev[1] and tasks[2] == prev[2], "the runs are the same task objects")
		expect.truthy(tasks[3] == receive, "the owner keeps its receive")
		for id = 4, 8 do
			expect.truthy(tasks[id] == phase[id], `member {id} keeps its transition spot`)
		end
		-- flag 0, or no prev: nothing held
		local h0, t0 = run(0, prev)
		expect.equal(#h0, 0)
		expect.truthy(t0[1] == phase[1], "flag 0: transition")
		local hn = run(1, nil)
		expect.equal(#hn, 0)
	end)

	test(
		"R-069 fix 4: live: flag 0 drops the take-off commit at the dig plan, flag 1 holds it; owner / backup unchanged",
		function()
			local scenes, heldAny = 0, 0
			for _, option in { "opposite", "outside" } do
				for li, back in LAYOUTS do
					for cell = 1, 2 do
						local s = scene(option, back, cell)
						if s == nil or #s.runs == 0 then
							continue
						end
						scenes += 1
						local label = `{option} layout {li} cell {cell}`
						local d0, d1 = s.dig(0), s.dig(1)
						local holds = 0
						for id = 11, 16 do
							local a, b = d0[id], d1[id]
							expect.truthy(a ~= nil and b ~= nil, `{label}: bot {id} has a task`)
							local committed = table.find(s.runs, id) ~= nil
							-- flag 0: no committed member keeps its run
							expect.truthy(
								a ~= s.commit[id] or not committed,
								`{label}: flag 0 kept bot {id}'s run`
							)
							if b == s.commit[id] then
								expect.truthy(
									committed,
									`{label}: bot {id} held a task that is not a commit run`
								)
								expect.equal(
									a.kind,
									"base",
									`{label}: a held bot {id} was on a base at flag 0`
								)
								expect.equal(
									a.defence,
									nil,
									`{label}: a held bot {id} was the owner / backup at flag 0`
								)
								holds += 1
							else
								-- not held: the same plan as flag 0 (owner, backup, blockers, transition)
								expect.equal(b.kind, a.kind, `{label}: bot {id} kind`)
								expect.equal(b.defence, a.defence, `{label}: bot {id} role`)
								expect.truthy(
									(b.goal - a.goal).Magnitude < 1e-6,
									`{label}: bot {id} goal moved at flag 1`
								)
							end
						end
						if holds > 0 then
							heldAny += 1
						end
						-- after the dig (touch 2) nobody holds a commit run
						for _, low in { false, true } do
							local after = s.after(1, low)
							for _, id in s.runs do
								expect.truthy(
									after[id] ~= s.commit[id],
									`{label}: bot {id} still on its run at touch 2 (low {low})`
								)
							end
						end
					end
				end
			end
			expect.truthy(scenes >= 4, `only {scenes} scenes with a commit run`)
			expect.truthy(heldAny >= 1, "no scene where flag 1 holds a commit run")
		end
	)

	test("R-069 fix 4: Bot.CoverHold TuneList row (0 .. 1 step 1, default 1: A-199)", function()
		local row = nil
		for _, e in TuneList.Entries do
			if e.path == "Bot.CoverHold" then
				row = e
			end
		end
		expect.truthy(row ~= nil, "TuneList Bot.CoverHold")
		local r = row :: any
		expect.equal(r.min, 0)
		expect.equal(r.max, 1)
		expect.equal(r.step, 1)
		expect.equal(Config.Bot.CoverHold, 1)
	end)
end
