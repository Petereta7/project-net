--!strict
-- R-117: the twitch / stuck detector (src/shared/StuckDetect) on hand-made tracks, its MatchSim hook-up
-- (tests/StuckSim) and the role hand-off model (tests/RoleSwitch).

local MatchSim = require("./MatchSim")
local RoleSwitch = require("./RoleSwitch")
local StuckDetect = require("../src/shared/StuckDetect")
local StuckSim = require("./StuckSim")
local expect = require("./expect")

local DT = 1 / 60

-- Feeds `frames` frames of actor 1: pos(f) / goal(f) / live(f) (f = 0, 1, ...).
local function feed(
	frames: number,
	pos: (f: number) -> Vector3,
	goal: (f: number) -> Vector3?,
	live: ((f: number) -> boolean)?,
	tOf: ((f: number) -> number)?
): StuckDetect.Detector
	local d = StuckDetect.new()
	for f = 0, frames - 1 do
		local t = if tOf then tOf(f) else f * DT
		StuckDetect.push(d, 1, t, pos(f), goal(f), if live then live(f) else true, nil)
	end
	return d
end

local FAR = Vector3.new(30, 0, 0)

return function(test)
	test("R-117: a straight run to a far goal is no event", function()
		local d = feed(180, function(f)
			return Vector3.new(f * DT * 16, 0, 0)
		end, function()
			return Vector3.new(100, 0, 0)
		end)
		expect.equal(#d.events, 0, "events")
	end)

	test("R-117: a frame-rate oscillation (goal flips every frame) is one twitch episode", function()
		-- +-0.27 stud a frame (16 studs/s back and forth), goal 30 studs away the whole time
		local d = feed(150, function(f)
			return Vector3.new(if f % 2 == 0 then 0 else 0.27, 0, 0)
		end, function()
			return FAR
		end)
		local c = StuckDetect.counts(d)
		expect.equal(c.twitch, 1, "one episode")
		expect.equal(c.stuck, 0, "stuck")
		local e = d.events[1]
		expect.truthy(math.abs(e.at - 60 * DT) < 1e-6, `opens once the window is covered (at {e.at})`)
		expect.truthy(e.untilT > 149 * DT - 1e-6, "lasts while it holds")
		expect.truthy(e.reversals >= 50, `reversals {e.reversals}`)
	end)

	test("R-117: a body pinned against the net with its goal across is stuck", function()
		local d = feed(90, function()
			return Vector3.new(-1, 0, 4)
		end, function()
			return Vector3.new(6, 0, 4)
		end)
		local c = StuckDetect.counts(d)
		expect.equal(c.stuck, 1, "stuck")
		expect.equal(c.twitch, 0, "twitch")
	end)

	test("R-117: one out-and-back run (a re-plan turnaround) is a turnaround, not a twitch", function()
		-- 0.5 s out at 16 studs/s, 0.5 s back: net 0, path 16, one reversal
		local d = feed(61, function(f)
			local x = if f <= 30 then f * DT * 16 else (60 - f) * DT * 16
			return Vector3.new(x, 0, 0)
		end, function(f)
			return if f <= 30 then Vector3.new(40, 0, 0) else Vector3.new(-40, 0, 0)
		end)
		local c = StuckDetect.counts(d)
		expect.equal(c.twitch, 0, "twitch")
		expect.equal(c.turnaround, 1, "turnaround")
		-- two re-plans in a second (set -> commit -> spike) is still normal play
		local d2 = feed(61, function(f)
			local leg = f * DT * 16
			local x = if f <= 20 then leg elseif f <= 40 then (40 - f) * DT * 16 else (f - 40) * DT * 16
			return Vector3.new(x, 0, 0)
		end, function()
			return FAR
		end)
		local c2 = StuckDetect.counts(d2)
		expect.equal(c2.twitch, 0, "two re-plans: twitch")
	end)

	test("R-117: no event with the goal within GOAL_FAR (arrived and shuffling)", function()
		local d = feed(150, function(f)
			return Vector3.new(if f % 2 == 0 then 0 else 0.27, 0, 0)
		end, function()
			return Vector3.new(0.5, 0, 0)
		end)
		expect.equal(#d.events, 0, "events")
		local d2 = feed(150, function()
			return Vector3.zero
		end, function()
			return nil -- no task
		end)
		expect.equal(#d2.events, 0, "no goal")
	end)

	test("R-117: dead-ball / busy frames clear the window; a frozen clock adds no samples", function()
		-- stuck for 2 s, but a dead frame every 50 frames: the window is never covered
		local d = feed(120, function()
			return Vector3.zero
		end, function()
			return FAR
		end, function(f)
			return f % 50 ~= 49
		end)
		expect.equal(#d.events, 0, "never a covered window")
		-- a Stillpoint freeze: game time stands still for 60 frames (same t); no samples, the window spans game time
		local d2 = feed(
			150,
			function()
				return Vector3.zero
			end,
			function()
				return FAR
			end,
			nil,
			function(f)
				return (if f < 30 then f elseif f < 90 then 30 else f - 60) * DT
			end
		)
		local e = d2.events[1]
		expect.truthy(e ~= nil and math.abs(e.at - 60 * DT) < 1e-6, "opens at game time 1 s (frame 120)")
		-- stuck, freed, stuck again = two episodes
		local d3 = feed(300, function(f)
			return if f >= 100 and f < 160
				then Vector3.new((f - 100) * DT * 10, 0, 0)
				else Vector3.new(if f < 100 then 0 else 10, 0, 0)
		end, function()
			return FAR
		end)
		expect.equal(StuckDetect.counts(d3).stuck, 2, "two episodes")
	end)

	-- R-125: a root pinned at one spot that only jitters (7 Hz push-pull, net 0) with its goal 10 studs away, fed 3 s at
	-- the live track's 10 Hz and at 30 / 60 Hz. `replan` = the goal switches between two far spots every 0.4 s (2-3
	-- re-plans in every 1 s window); `goalAt` = the plan's arrival time (nil = none).
	local function jitter(amp: number, hz: number, replan: boolean, goalAt: number?): StuckDetect.Detector
		local d = StuckDetect.new()
		for k = 0, 3 * hz do
			local t = k / hz
			local pos = Vector3.new(amp * math.sin(2 * math.pi * 7 * t), 0, 0)
			local g = if replan and math.floor(t / 0.4) % 2 == 1
				then Vector3.new(0, 0, 10)
				else Vector3.new(10, 0, 0)
			StuckDetect.push(d, 1, t, pos, g, true, nil, goalAt)
		end
		return d
	end
	local function failures(d: StuckDetect.Detector): number
		local n = 0
		for _, e in d.events do
			n += if StuckDetect.FAILURES[e.kind] then 1 else 0
		end
		return n
	end

	test("R-125: a pinned root jittering 0.03-0.30 stud is exactly one failure at 10 / 30 / 60 Hz", function()
		for _, amp in { 0.03, 0.08, 0.15, 0.30 } do
			for _, hz in { 10, 30, 60 } do
				local d = jitter(amp, hz, false, nil)
				expect.equal(failures(d), 1, `amp {amp} @ {hz} Hz: failure events`)
				expect.equal(#d.events, 1, `amp {amp} @ {hz} Hz: events`)
				local e = d.events[1]
				expect.truthy(e.untilT > 3 - 1.5 / hz, `amp {amp} @ {hz} Hz: lasts to the end ({e.untilT})`)
			end
		end
	end)

	test("R-125: the same jitter with the goal re-planning twice per window is no failure", function()
		for _, amp in { 0.03, 0.08, 0.15, 0.30 } do
			for _, hz in { 10, 30, 60 } do
				expect.equal(failures(jitter(amp, hz, true, nil)), 0, `amp {amp} @ {hz} Hz`)
			end
		end
	end)

	test(
		"R-125: on-schedule exemption: a slow approach with time to spare is fine; late or no goalAt fails",
		function()
			-- 0.2 studs/s toward a goal 10 studs away (net and shrink 0.2 < NET_MAX per window), 3 s at 60 Hz
			local function approach(goalAt: number?): StuckDetect.Detector
				local d = StuckDetect.new()
				for f = 0, 180 do
					local t = f / 60
					StuckDetect.push(
						d,
						1,
						t,
						Vector3.new(0.2 * t, 0, 0),
						Vector3.new(10, 0, 0),
						true,
						nil,
						goalAt
					)
				end
				return d
			end
			expect.equal(#approach(60).events, 0, "goalAt 60 s: needs 0.15 studs/s < 0.5")
			expect.equal(failures(approach(nil)), 1, "no goalAt: no exemption")
			expect.equal(failures(approach(10)), 1, "goalAt 10 s: needs ~1 stud/s, late")
			-- the exemption is judged at the window's last sample: a 0.03 jitter with goalAt 60 s is fine too
			expect.equal(failures(jitter(0.03, 10, false, 60)), 0, "pinned jitter on schedule")
			-- the rate-scaled path threshold
			expect.equal(StuckDetect.twitchPath(60), StuckDetect.TWITCH_PATH, "60 Hz = the R-117 threshold")
			expect.truthy(
				math.abs(StuckDetect.twitchPath(10) - StuckDetect.TWITCH_PATH / 6) < 1e-9,
				"10 Hz = 1/6"
			)
		end
	)

	-- Mutation rows (STANDBY, Coder B): a 43-mutant sweep over src/shared/StuckDetect.luau against this spec (its only
	-- requirer; tests/StuckSim and tools/stuck_detect feed it) left 23 survivors on the fast tier. The four rows below kill 20.
	-- The 3 left are equivalent: classify's `(px ~= 0 or pz ~= 0) and` guard (the dot with the zero vector is 0, never < 0);
	-- reset's close() (the next push always finds the window uncovered and closes it); the compaction threshold 256 (any
	-- threshold gives the same events: housekeeping only).
	local function sample(t: number, gd: number, goalAt: number?): StuckDetect.Sample
		return {
			t = t,
			x = 0,
			z = 0,
			far = gd > StuckDetect.GOAL_FAR,
			goal = Vector3.new(gd, 0, 0),
			gd = gd,
			goalAt = goalAt,
		}
	end

	test(
		"mutation: onSchedule's speed (GOAL_FAR slack, time left, strict <); a near-goal sample anywhere in the window",
		function()
			-- need = (gd - GOAL_FAR) / (goalAt - t) < NET_MAX / WINDOW (0.5)
			expect.truthy(
				StuckDetect.onSchedule(sample(0, 10, 19.5)),
				"9 / 19.5 = 0.46: the GOAL_FAR slack counts"
			)
			expect.truthy(
				not StuckDetect.onSchedule(sample(100, 10, 110)),
				"9 / 10 s left = 0.9: time left, not goalAt"
			)
			expect.truthy(not StuckDetect.onSchedule(sample(0, 2, 2)), "1 / 2 = 0.5 exactly: not < 0.5")
			expect.truthy(StuckDetect.onSchedule(sample(0, 2, 2.1)), "1 / 2.1: on schedule")
			-- a still body, goal 0.9 (near) or 1.2 (far) studs away: an event needs every sample in the window far
			local function opensAt(near: (f: number) -> boolean): number?
				local d = feed(150, function()
					return Vector3.zero
				end, function(f)
					return Vector3.new(if near(f) then 0.9 else 1.2, 0, 0)
				end)
				local e = d.events[1]
				return if e then e.at else nil
			end
			local a1 = opensAt(function(f)
				return f < 30
			end)
			expect.truthy(
				a1 ~= nil and math.abs(a1 - 90 * DT) < 1e-6,
				`near at the window's start: opens at frame 90 ({a1})`
			)
			local a2 = opensAt(function(f)
				return f >= 30 and f < 40
			end)
			expect.truthy(
				a2 ~= nil and math.abs(a2 - 100 * DT) < 1e-6,
				`near in the window's middle: opens at frame 100 ({a2})`
			)
		end
	)

	test(
		"mutation: twitch by path or by reversals; the path bound follows the sample rate; a turnaround needs the path",
		function()
			local function kinds(d: StuckDetect.Detector): string
				local k = {}
				for _, e in d.events do
					table.insert(k, `{e.kind}:{e.reversals}`)
				end
				return table.concat(k, ",")
			end
			-- 0.01-stud wiggle every frame, far goal: path 0.6 < 2 but ~59 reversals -> twitch
			local d1 = feed(61, function(f)
				return Vector3.new(if f % 2 == 0 then 0 else 0.01, 0, 0)
			end, function()
				return FAR
			end)
			expect.equal(d1.events[1] and d1.events[1].kind, "twitch", "tiny wiggle: twitch by reversals")
			-- exactly MIN_REVERSALS (4) reversals, path 0.05: twitch on the first covered window
			local d2 = feed(61, function(f)
				return Vector3.new(
					if f >= 10 and f <= 14 and f % 2 == 0 then 0.01 elseif f > 14 then 0.01 else 0,
					0,
					0
				)
			end, function()
				return FAR
			end)
			expect.equal(kinds(d2), "twitch:4", "4 reversals")
			-- 10 Hz, a sideways creep of 0.035 stud a sample: net 0.35 < NET_MAX, path 0.35 > 2 x 10 / 60 = 0.333, 0 reversals
			local d3 = StuckDetect.new()
			for k = 0, 10 do
				StuckDetect.push(
					d3,
					1,
					k / 10,
					Vector3.new(0, 0, 0.035 * k),
					Vector3.new(10, 0, 0),
					true,
					nil
				)
			end
			expect.equal(kinds(d3), "twitch:0", "10 Hz creep: twitch by path at hz 10")
			-- 60 Hz out 1.2 and back (path 2.4 > 2, 1 reversal), the goal 30 studs away and stable: twitch by path
			local function outBack(g: number): Vector3
				return Vector3.new(if g <= 30 then g * 0.04 else (60 - g) * 0.04, 0, 0)
			end
			local d4 = feed(61, outBack, function()
				return FAR
			end)
			expect.equal(kinds(d4), "twitch:1", "out and back: twitch by path")
			-- the same with a 60-frame freeze at the turn: frozen frames add no samples, so the rate stays 60 Hz
			local function g(f: number): number
				return if f <= 30 then f elseif f <= 90 then 30 else f - 60
			end
			local d5 = feed(
				121,
				function(f)
					return outBack(g(f))
				end,
				function()
					return FAR
				end,
				nil,
				function(f)
					return g(f) * DT
				end
			)
			expect.equal(kinds(d5), "twitch:1", "out and back across a freeze")
			-- one re-plan at the turn (the goal flips sides): a turnaround, path 2.4 > 2
			local d6 = feed(61, outBack, function(f)
				return if f <= 30 then FAR else -FAR
			end)
			expect.equal(kinds(d6), "turnaround:1", "re-plan at the turn")
		end
	)

	test(
		"mutation: goal drift (from the window's first goal, jumps > GOAL_FAR, toward / away) and the net bound",
		function()
			local still = function()
				return Vector3.zero
			end
			-- a goal sliding 3 studs sideways over 1 s (0.05 a frame) is a re-plan, not a stable goal: no event
			local d1 = feed(61, still, function(f)
				return Vector3.new(10, 0, 0.05 * f)
			end)
			expect.equal(#d1.events, 0, "a sliding goal")
			-- the goal stepping 0.8 stud every 10 frames: no step > GOAL_FAR, so no flapping plan: no event
			local d2 = feed(61, still, function(f)
				return Vector3.new(10, 0, 0.8 * (f // 10))
			end)
			expect.equal(#d2.events, 0, "0.8-stud goal steps")
			-- the goal drifts 0.8 stud closer over the window (goal stable, distance shrank >= NET_MAX): no event;
			-- 0.8 stud away: stuck
			local d3 = feed(61, still, function(f)
				return Vector3.new(10 - 0.8 * f / 60, 0, 0)
			end)
			expect.equal(#d3.events, 0, "goal drifting closer")
			local d4 = feed(61, still, function(f)
				return Vector3.new(10 + 0.8 * f / 60, 0, 0)
			end)
			expect.equal(StuckDetect.counts(d4).stuck, 1, "goal drifting away")
			-- a body creeping 0.7 stud a second sideways: net 0.7 >= NET_MAX in every window: no event
			local d5 = feed(181, function(f)
				return Vector3.new(0, 0, 0.7 * f / 60)
			end, function()
				return Vector3.new(10, 0, 0)
			end)
			expect.equal(#d5.events, 0, "sideways creep 0.7 stud/s")
		end
	)

	test(
		"mutation: episodes: a reset restarts the window, 6 s stuck is one episode, stuck -> twitch upgrades it",
		function()
			-- stuck, one dead frame at frame 30, stuck again: the window restarts at frame 31 and opens at frame 91
			local d1 = feed(150, function()
				return Vector3.zero
			end, function()
				return FAR
			end, function(f)
				return f ~= 30
			end)
			local e1 = d1.events[1]
			expect.truthy(
				e1 ~= nil and math.abs(e1.at - 91 * DT) < 1e-6,
				`opens at frame 91 ({e1 and e1.at})`
			)
			expect.truthy(
				e1 ~= nil and math.abs(e1.from - 31 * DT) < 1e-6,
				`from frame 31 ({e1 and e1.from})`
			)
			-- 6 s stuck at 60 Hz (past the 256-sample compaction): one episode to the end
			local d2 = feed(361, function()
				return Vector3.zero
			end, function()
				return FAR
			end)
			expect.equal(#d2.events, 1, "6 s stuck: one episode")
			expect.truthy(
				math.abs(d2.events[1].untilT - 360 * DT) < 1e-6,
				`to the last frame ({d2.events[1].untilT})`
			)
			-- stuck 1.5 s, then a +-0.27 frame-rate oscillation 1.5 s: one episode, upgraded to twitch, reversals kept
			local d3 = feed(180, function(f)
				return Vector3.new(if f >= 90 and f % 2 == 1 then 0.27 else 0, 0, 0)
			end, function()
				return FAR
			end)
			expect.equal(#d3.events, 1, "one failure episode")
			local e3 = d3.events[1]
			expect.equal(e3.kind, "twitch", "upgraded")
			expect.truthy(e3.reversals >= 50, `reversals {e3.reversals}`)
			expect.truthy(
				math.abs(e3.at - 60 * DT) < 1e-6 and math.abs(e3.from) < 1e-6,
				`at 1 s from 0 ({e3.at}, {e3.from})`
			)
		end
	)

	test("R-117: the sim hook finds a twitch planted in a real match (goal flips every frame)", function()
		local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8500, practice = false, difficulty = 1 })
		local d = StuckDetect.new()
		-- planted before the detector's hook: bot 3's goal flips 8 studs either side of it every frame from 0.3 s in
		sim.onFrame = function(s: MatchSim.Sim)
			local b = s.byId[3]
			local task = b.task
			if task and s.game - s.rallyStart > 0.3 and StuckSim.free(b) then
				local side = if s.frame % 2 == 0 then 1 else -1
				b.task = table.clone(task);
				(b.task :: any).goal = b.pos + Vector3.new(0, 0, 8 * side);
				(b.task :: any).goalAt = s.game
			end
		end
		StuckSim.attach(sim, d)
		for _ = 1, 2 do
			MatchSim.rally(sim)
		end
		local found = 0
		for _, e in d.events do
			if e.id == 3 and e.kind == "twitch" then
				found += 1
			end
		end
		expect.truthy(found >= 1, `planted twitch found ({found})`)
	end)

	test(
		"R-117: 6v6 match, 0 twitch / stuck; with 2 humans going Player -> Spectator -> Player too",
		function()
			for _, roles in { false, true } do
				local sim =
					MatchSim.new({ fps = 60, teamSize = 6, seed = 8503, practice = false, difficulty = 1 })
				local d = StuckDetect.new()
				local st: RoleSwitch.State? = nil
				if roles then
					st = RoleSwitch.attach(sim, RoleSwitch.parse("humans=2,every=3") :: RoleSwitch.Spec)
				end
				StuckSim.attach(sim, d)
				local slotsOk = true
				for _ = 1, 24 do
					MatchSim.rally(sim)
					-- the roster: team A always 6 bodies in slots 1..6, at most 2 humans, byId matches
					local seen: { [number]: boolean } = {}
					local humans = 0
					for _, b in sim.bots do
						if b.team == "A" then
							if seen[b.slot] then
								slotsOk = false
							end
							seen[b.slot] = true
							humans += if b.human then 1 else 0
						end
						if sim.byId[b.id] ~= b then
							slotsOk = false
						end
					end
					for slot = 1, 6 do
						slotsOk = slotsOk and seen[slot] == true
					end
					slotsOk = slotsOk and humans <= 2
				end
				local c = StuckDetect.counts(d)
				local label = if roles then "roles" else "bots"
				expect.truthy(slotsOk, `{label}: roster`)
				expect.equal(c.twitch, 0, `{label}: twitch`)
				expect.equal(c.stuck, 0, `{label}: stuck`)
				if st then
					expect.truthy(
						(st.counts.leave or 0) >= 2 and (st.counts.join or 0) >= 2,
						"hand-offs happened"
					)
					expect.truthy((st.counts.spectate or 0) >= 2, "mid-rally spectate sets")
				end
			end
		end,
		{ slow = true }
	)

	test("R-117: RoleSwitch.parse", function()
		local a = RoleSwitch.parse("humans=2,every=4") :: RoleSwitch.Spec
		expect.equal(a.humans, 2, "humans")
		expect.equal(a.every, 4, "every")
		local b = RoleSwitch.parse("3:1:Spectator@0.25,6:2:Player") :: RoleSwitch.Spec
		expect.equal(#b.list, 2, "list")
		expect.equal(b.list[1].frac, 0.25, "frac")
		expect.equal(b.list[2].frac, 0.5, "default frac")
		expect.equal(b.humans, 2, "humans from the list")
		for _, bad in
			{ "", "humans=3,every=4", "humans=1,every=1", "3:1:Coach", "3:5:Player", "3:1:Player@2" }
		do
			expect.equal(RoleSwitch.parse(bad), nil, `refused: {bad}`)
		end
	end)
end
