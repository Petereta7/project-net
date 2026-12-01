--!strict
-- R-173: a dive started on the first frame after the previous dive's recovery must restart the dive one-shot.
-- BodyAnimator's holdTarget rebuilt the shot only when the hold name changed ("None" -> "Dive"); locally the new dive
-- starts in the input phase of the frame after stepDive's endDive (Heartbeat), before BodyAnimator samples
-- (PreSimulation), so no "None" frame is ever seen at gap 0 and the old shot was sampled past its end (ready pose for the
-- whole lunge). PoseMath.diveShotStale keys the shot on the dive's start stamp. This spec replays BodyAnimator's
-- decision (the same lines: stale -> new shot + forget shotFor; a known stamp is adopted) over a frame loop:
--   * local: CharacterController's diveStartClock, exact on every frame;
--   * remote: NetPose and the Player's NetDiveAt replicate separately: with / without a None sample between the dives,
--     and the stamp arriving 0 / 1 / 2 frames after the pose.
-- Mutation: the holdName-only rule is red at gap 0.

local PoseMath = require("../src/shared/PoseMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Rule = (holdName: string, shotAge: number?, shotFor: number?, stamp: number?, minAge: number) -> boolean

local function holdNameOnly(holdName: string, shotAge: number?, _: number?, _: number?, _: number): boolean
	return holdName ~= "Dive" or shotAge == nil
end

type Opts = {
	fps: number,
	gap: number, -- free frames between the first dive's end and the second dive's first sampled frame
	remote: boolean,
	noneSample: boolean?, -- remote: the None between the dives is seen for one frame even at gap 0
	stampLag: number?, -- remote: frames the NetDiveAt change arrives after the NetPose change
}

type Run = {
	starts: { number }, -- shot start times, in order
	dive2At: number, -- the second dive's first sampled frame time
	dive2Stamp: number, -- the frame on which dive 2's stamp is first visible
	diveT: { [number]: number }, -- frame index -> NetAnimDiveT (now - shot.start) on Dive frames
	readyFrames: number, -- dive 2's frames sampled past the shot's end (the R-173 symptom: ready pose)
}

local function simulate(o: Opts, rule: Rule): Run
	local dt = 1 / o.fps
	local total = Tune.get("Dive.Duration") + Tune.get("Dive.Recovery")
	local minAge = Tune.get("Dive.Duration")
	local t0 = 100 + dt * 0.37 -- off the frame grid
	-- dive 1 runs from frame 1; stepDive ends it in the Heartbeat of the first frame whose elapsed >= total, so the
	-- PreSimulation sample of that frame still sees Dive. Free frames follow; then dive 2 starts in an input phase.
	local endFrame = 1
	while (endFrame - 1) * dt < total do
		endFrame += 1
	end
	local dive2Frame = endFrame + 1 + o.gap
	local s1, s2 = t0, t0 + (dive2Frame - 1) * dt
	local lag = if o.remote then o.stampLag or 0 else 0
	local lastFrame = dive2Frame + math.ceil(total / dt) - 1 -- dive 2 still running

	local holdName = "None"
	local shot: number? = nil -- start time
	local shotFor: number? = nil
	local run: Run = {
		starts = {},
		dive2At = t0 + (dive2Frame - 1) * dt,
		dive2Stamp = dive2Frame + lag,
		diveT = {},
		readyFrames = 0,
	}
	local seenStamp: number? = nil
	for k = 1, lastFrame do
		local now = t0 + (k - 1) * dt
		local pose = if k <= endFrame or k >= dive2Frame then "Dive" else "None"
		if o.remote and o.noneSample and o.gap == 0 and k == dive2Frame then
			pose = "None" -- the coalesced None did arrive: one None frame, dive 2 seen a frame later
		end
		-- the stamp seen this frame
		local stamp: number?
		if o.remote then
			if k >= dive2Frame + lag then
				seenStamp = s2
			elseif k >= 1 + lag then
				seenStamp = s1
			end
			stamp = seenStamp -- NetDiveAt is never cleared on the server
		else
			stamp = if k < dive2Frame and k <= endFrame then s1 elseif k >= dive2Frame then s2 else nil
		end
		if pose == "Dive" then
			local age = if shot then now - shot else nil
			if rule(holdName, age, shotFor, stamp, minAge) then
				shot = now
				shotFor = nil
				table.insert(run.starts, now)
			end
			if stamp ~= nil then
				shotFor = stamp
			end
			local s = shot :: number
			run.diveT[k] = now - s
			-- dive 2 only: dive 1's own last sample (its end frame, before stepDive's Heartbeat) is not this bug
			if k >= dive2Frame and now - s >= total then
				run.readyFrames += 1
			end
		end
		holdName = pose
	end
	return run
end

-- The verdict: exactly two shots; the second starts on dive 2's first sampled Dive frame on which its stamp (or the
-- None -> Dive entry) is visible, so NetAnimDiveT reads 0 there; no Dive frame samples a finished shot except the frames
-- before the remote stamp arrived.
local function check(o: Opts, r: Run): (boolean, string)
	if #r.starts ~= 2 then
		return false, `{#r.starts} shot starts (want 2)`
	end
	local dt = 1 / o.fps
	local lag = if o.remote then o.stampLag or 0 else 0
	local sawNone = o.gap > 0 or (o.remote and o.noneSample == true)
	-- with a None frame the entry rebuilds the shot on dive 2's first Dive frame (one frame later for a 0-gap None sample)
	local firstDive = r.dive2At + (if o.remote and o.noneSample and o.gap == 0 then dt else 0)
	local want = if sawNone then firstDive else r.dive2At + lag * dt
	if math.abs(r.starts[2] - want) > 1e-6 then
		return false,
			string.format(
				"second shot at %+.4f s from dive 2 (want %+.4f)",
				r.starts[2] - r.dive2At,
				want - r.dive2At
			)
	end
	local allowedReady = if sawNone then 0 else lag
	if r.readyFrames > allowedReady then
		return false, `{r.readyFrames} Dive frames drawn as the ready pose (allowed {allowedReady})`
	end
	return true, "ok"
end

local FPS = { 30, 60, 144 }

return function(test)
	test("helper table: entry, same stamp, a late stamp for the same dive, a new dive's stamp", function()
		local m = 0.35
		for _, row in
			{
				-- holdName, shotAge, shotFor, stamp, stale
				{ "None", nil, nil, nil, true, "entry, no stamp (holdName fall-back)" },
				{ "None", 2.0, 10, 11, true, "entry with a running old shot" },
				{ "Recharge", 0.1, 10, 10, true, "entry from another hold" },
				{ "Dive", nil, nil, 5, true, "Dive hold but no shot (replay seek)" },
				{ "Dive", 0.5, 10, 10, false, "same dive" },
				{ "Dive", 1.2, 10, 10, false, "same dive past its end (stamp unchanged) never restarts" },
				{ "Dive", 0.5, 10, nil, false, "no stamp known: holdName rule" },
				{ "Dive", 0.02, nil, 10, false, "stamp arrives late for this dive (unknown before): adopt" },
				{
					"Dive",
					0.02,
					7,
					10,
					false,
					"the entry saw the old dive's stamp; the new one arrives 1 frame later: adopt",
				},
				{ "Dive", 1.15, 10, 11.15, true, "gap 0: a new dive's stamp on an old shot -> restart" },
				{ "Dive", m, 10, 10.35, true, "at minAge exactly -> restart" },
				{ "Dive", m - 1e-3, 10, 10.35, false, "just under minAge -> adopt" },
			} :: { any }
		do
			expect.equal(PoseMath.diveShotStale(row[1], row[2], row[3], row[4], m), row[5], row[6])
		end
	end)

	test(
		"local: a second dive 0-3 frames after the recovery restarts the shot on its first frame (30/60/144 fps)",
		function()
			for _, fps in FPS do
				for gap = 0, 3 do
					local o: Opts = { fps = fps, gap = gap, remote = false }
					local r = simulate(o, PoseMath.diveShotStale)
					local ok, why = check(o, r)
					expect.truthy(ok, `local {fps} fps gap {gap}: {why}`)
					expect.equal(
						r.starts[2],
						r.dive2At,
						`local {fps} fps gap {gap}: NetAnimDiveT 0 on the first frame`
					)
				end
			end
		end
	)

	test(
		"remote: with / without a None sample, the stamp 0-2 frames after the pose (30/60/144 fps)",
		function()
			for _, fps in FPS do
				for gap = 0, 3 do
					for _, none in { false, true } do
						for lag = 0, 2 do
							local o: Opts =
								{ fps = fps, gap = gap, remote = true, noneSample = none, stampLag = lag }
							local ok, why = check(o, simulate(o, PoseMath.diveShotStale))
							expect.truthy(ok, `remote {fps} fps gap {gap} none {none} stamp lag {lag}: {why}`)
						end
					end
				end
			end
		end
	)

	test("a stamp that doesn't change never restarts the shot (a long held Dive pose)", function()
		local m = Tune.get("Dive.Duration")
		local shotFor = 50
		for age = 0, 5, 0.01 do
			expect.equal(PoseMath.diveShotStale("Dive", age, shotFor, 50, m), false, `age {age}`)
		end
	end)

	test(
		"mutation: the holdName-only rule is red at gap 0 (local, and remote without a None sample)",
		function()
			for _, fps in FPS do
				local o: Opts = { fps = fps, gap = 0, remote = false }
				local ok = check(o, simulate(o, holdNameOnly))
				expect.equal(ok, false, `local {fps} fps: the mutant must fail`)
				local orm: Opts = { fps = fps, gap = 0, remote = true, noneSample = false, stampLag = 0 }
				expect.equal(
					check(orm, simulate(orm, holdNameOnly)),
					false,
					`remote {fps} fps: the mutant must fail`
				)
				-- with a free frame the mutant still passes: the bug is the gap-0 case only
				local o1: Opts = { fps = fps, gap = 1, remote = false }
				expect.equal(
					check(o1, simulate(o1, holdNameOnly)),
					true,
					`local {fps} fps gap 1: the old rule was fine`
				)
			end
		end
	)

	test("BodyAnimator wires the helper with both stamps", function()
		local fs = require("@lune/fs")
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		expect.truthy(
			string.find(src, "PoseMath.diveShotStale(", 1, true) ~= nil,
			"holdTarget calls the helper"
		)
		expect.truthy(string.find(src, "CharacterController:GetDiveStart()", 1, true) ~= nil, "local stamp")
		expect.truthy(string.find(src, 'st.source:getAttribute("NetDiveAt")', 1, true) ~= nil, "remote stamp")
		expect.equal(
			string.find(src, 'if st.holdName ~= "Dive" or not shot then', 1, true),
			nil,
			"the holdName-only rule is gone"
		)
	end)
end
