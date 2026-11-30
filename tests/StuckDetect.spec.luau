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
