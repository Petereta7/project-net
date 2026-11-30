--!strict
-- R-129: the Stillpoint hitter's reset (InputLogic.reset + armed buffers: the spike is used up by the freeze) is due at
-- untilT, not when the freeze attribute arrives. On a timeout the client mirror (GameClock.isFrozen = `t < untilT` per
-- use) stops being frozen at untilT, so InputController stops deferring there; the attribute (GameClock.Changed(false),
-- which delivers the releases held back during the freeze) comes a one-way latency + a server frame later. A release
-- in that gap used to reach releaseSpike with the stale charge (Spike pose + predicted spike, then `spike_lost` and the
-- ball snaps back).
--
-- Harness = ActionController's paths as an event loop in real server time, with the real InputLogic and the real
-- TechniqueMath.hitterResetDue: the freeze (Net.Freeze + attribute at F0), frames (stepBuffers -> resetHitterIfDue),
-- the LMB release at untilT + k frames (InputController: deferred while the mirror is frozen, else Changed ->
-- resetHitterIfDue -> InputLogic.onEvent), the unfreeze attribute at untilT + 0.1 (InputController delivers the
-- deferred release first, the worst order, then ActionController's Changed(false) reset).
-- Rows: hitter, k = -3..+3 frames x 30 / 60 / 144 -> 0 SpikeRelease; non-hitter control -> 1; Net.Freeze before the
-- attribute -> no reset at the freeze start; a pick (early unfreeze) -> reset at the attribute; the helper's table.
-- Mutation: the reset only on Changed(false) (due never) -> the k >= 0 rows send a SpikeRelease at every fps.
-- Source rows: ActionController calls resetHitterIfDue in stepBuffers, OnTakeoff and the Changed handler before onEvent.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local TechniqueMath = require("../src/shared/TechniqueMath")
local expect = require("./expect")

type DueFn = (h: TechniqueMath.HitterReset, frozen: boolean, realNow: number) -> boolean

local F0 = 1000.0123 -- freeze start (real server time); off the frame grid on purpose
local FREEZE = Config.Techniques.Stillpoint.FreezeTime
local UNTIL = F0 + FREEZE
local ATTR_LATE = 0.1 -- the unfreeze attribute arrives this long after untilT

type Opts = {
	fps: number,
	k: number?, -- release at UNTIL + k frames (nil = no release)
	isHitter: boolean,
	due: DueFn,
	attrStartAt: number?, -- the freeze attribute arrives (default F0, with Net.Freeze)
	attrEndAt: number?, -- the unfreeze attribute arrives (default UNTIL + ATTR_LATE)
	releaseAt: number?, -- overrides k
}

type Result = { spikes: number, chargingAt: { [number]: boolean } }

local function run(o: Opts): Result
	local dt = 1 / o.fps
	local attrStartAt = o.attrStartAt or F0
	local attrEndAt = o.attrEndAt or (UNTIL + ATTR_LATE)
	local mirrorUntil = if o.attrEndAt and o.attrEndAt < UNTIL then o.attrEndAt else UNTIL
	local releaseAt = o.releaseAt or (if o.k then UNTIL + o.k * dt else math.huge)

	local st = InputLogic.new()
	local hitter = TechniqueMath.hitterIdle()
	local spikes = 0
	local deferred = false
	local released = false
	local attrStarted, attrEnded = false, false
	local chargingAt: { [number]: boolean } = {}

	-- GameClock.isFrozen() on the client: the mirror from the attribute, judged per use.
	local function frozen(t: number): boolean
		return attrStarted and not attrEnded and t >= F0 and t < mirrorUntil
	end
	local function env(t: number): InputLogic.Env
		return {
			now = t,
			airborne = true,
			holdingServe = false,
			ownTossLive = false,
			diving = false,
			primaryDown = not released,
			bumpDown = false,
			grace = 0.15,
			tossLandBuffer = 0.12,
		}
	end
	local function resetHitter()
		hitter = TechniqueMath.hitterIdle()
		InputLogic.reset(st)
	end
	local function resetHitterIfDue(t: number)
		local fz = frozen(t)
		if fz and hitter.wasHitter then
			hitter.sawFrozen = true
		end
		if o.due(hitter, fz, t) then
			resetHitter()
		end
	end
	local function changed(t: number, action: string, isDown: boolean)
		resetHitterIfDue(t)
		for _, e in InputLogic.onEvent(st, action, isDown, nil, env(t)) do
			if e == "SpikeRelease" then
				spikes += 1
			end
		end
	end

	-- The hitter is in the air charging the spike when they activate Stillpoint.
	local fx = InputLogic.onInput(st, "PrimaryHit", true, env(F0 - 0.3))
	expect.equal(fx[1], "SpikeStart", "setup: spike charge running")

	-- Events in real-time order: frames, Net.Freeze, the attributes, the release.
	type Ev = { t: number, order: number, kind: string }
	local evs: { Ev } = {
		{ t = F0, order = 0, kind = "netFreeze" },
		{ t = attrStartAt, order = 1, kind = "attrStart" },
		{ t = attrEndAt, order = 1, kind = "attrEnd" },
		{ t = releaseAt, order = 2, kind = "release" }, -- input runs before the frame's render step
	}
	local n = 0
	while true do
		local t = F0 - 0.25 + n * dt
		if t > attrEndAt + 0.25 then
			break
		end
		table.insert(evs, { t = t, order = 3, kind = "frame" })
		n += 1
	end
	table.sort(evs, function(a, b)
		if a.t ~= b.t then
			return a.t < b.t
		end
		return a.order < b.order
	end)

	for _, ev in evs do
		local t = ev.t
		if ev.kind == "netFreeze" then
			hitter = { wasHitter = o.isHitter, untilT = UNTIL, sawFrozen = frozen(t) }
		elseif ev.kind == "attrStart" then
			attrStarted = true
			if hitter.wasHitter then
				hitter.sawFrozen = true -- GameClock.Changed(true)
			end
		elseif ev.kind == "attrEnd" then
			attrEnded = true
			-- InputController's Changed(false) first (the deferred release), then ActionController's reset.
			if deferred then
				deferred = false
				changed(t, "PrimaryHit", false)
			end
			if hitter.wasHitter then
				resetHitter()
			end
		elseif ev.kind == "release" then
			released = true
			if frozen(t) then
				deferred = true
			else
				changed(t, "PrimaryHit", false)
			end
		else
			resetHitterIfDue(t) -- stepBuffers
			chargingAt[t] = st.spikeCharging
		end
	end
	return { spikes = spikes, chargingAt = chargingAt }
end

local FPS = { 30, 60, 144 }

local function never(_h: TechniqueMath.HitterReset, _frozen: boolean, _now: number): boolean
	return false
end

local function count(hay: string, needle: string): number
	local c, from = 0, 1
	while true do
		local i = string.find(hay, needle, from, true)
		if not i then
			return c
		end
		c += 1
		from = i + #needle
	end
end

return function(test)
	test(
		"hitter, timeout unfreeze, attribute 0.1 s late: a release at untilT -3..+3 frames never spikes",
		function()
			for _, fps in FPS do
				for k = -3, 3 do
					local r = run({ fps = fps, k = k, isHitter = true, due = TechniqueMath.hitterResetDue })
					expect.equal(r.spikes, 0, `fps={fps} k={k}`)
				end
			end
		end
	)

	test("control: a non-hitter's release at the same offsets spikes once (the harness can fire)", function()
		for _, fps in FPS do
			for k = -3, 3 do
				local r = run({ fps = fps, k = k, isHitter = false, due = TechniqueMath.hitterResetDue })
				expect.equal(r.spikes, 1, `fps={fps} k={k}`)
			end
		end
	end)

	test(
		"mutation: reset only on the attribute (Changed(false)) -> releases in the gap spike at every fps",
		function()
			for _, fps in FPS do
				-- k < 0 is deferred to the attribute, where the handler order decides; k at / past the attribute (30 fps,
				-- k = 3 = 0.1 s) is after the old reset. Every release inside the gap [untilT, attribute) spikes.
				local inGap = 0
				for k = 0, 3 do
					if k / fps < ATTR_LATE - 1e-9 then
						inGap += 1
						local r = run({ fps = fps, k = k, isHitter = true, due = never })
						expect.equal(r.spikes, 1, `mutated fps={fps} k={k}`)
					end
				end
				expect.truthy(inGap >= 3, `fps={fps}: {inGap} offsets in the gap`)
			end
		end
	)

	test("Net.Freeze before the attribute: no reset at the freeze start; reset by untilT", function()
		for _, fps in FPS do
			local dt = 1 / fps
			local r = run({
				fps = fps,
				isHitter = true,
				due = TechniqueMath.hitterResetDue,
				attrStartAt = F0 + 2.5 * dt,
			})
			local before, after = 0, 0
			for t, charging in r.chargingAt do
				if t >= F0 and t < UNTIL and charging then
					before += 1
				elseif t >= UNTIL and charging then
					after += 1
				end
			end
			-- every frame of the freeze still holds the charge (2 s of frames), none at / after untilT does
			expect.truthy(
				before >= math.floor(FREEZE * fps) - 1,
				`fps={fps}: charge kept through the freeze ({before})`
			)
			expect.equal(after, 0, `fps={fps}: charge forgotten from untilT on`)
		end
	end)

	test(
		"pick (early unfreeze by the attribute before untilT): reset at the attribute, a later release never spikes",
		function()
			for _, fps in FPS do
				local pickAt = F0 + 0.5
				for k = -3, 3 do
					local r = run({
						fps = fps,
						isHitter = true,
						due = TechniqueMath.hitterResetDue,
						attrEndAt = pickAt,
						releaseAt = pickAt + k / fps,
					})
					expect.equal(r.spikes, 0, `fps={fps} k={k}`)
				end
			end
		end
	)

	test("hitterResetDue table", function()
		local due = TechniqueMath.hitterResetDue
		local function h(was: boolean, untilT: number?, saw: boolean): TechniqueMath.HitterReset
			return { wasHitter = was, untilT = untilT, sawFrozen = saw }
		end
		local rows: { { any } } = {
			{ h(false, 10, true), false, 11, false, "not the hitter" },
			{ h(true, 10, false), false, 9.99, false, "Net.Freeze before the attribute: not due yet" },
			{ h(true, 10, true), true, 9.99, false, "frozen, before untilT" },
			{ h(true, 10, true), true, 10, true, "untilT reached (mirror not updated yet)" },
			{ h(true, 10, false), false, 10, true, "untilT reached, never seen frozen" },
			{ h(true, 10, true), false, 5, true, "seen frozen, not frozen now (pick)" },
			{ h(true, nil, true), true, 99, false, "no untilT, still frozen" },
			{ h(true, nil, true), false, 99, true, "no untilT, unfrozen" },
			{ TechniqueMath.hitterIdle(), false, 1e9, false, "idle" },
		}
		for _, row in rows do
			expect.equal(due(row[1], row[2], row[3]), row[4], row[5])
		end
	end)

	test(
		"source: ActionController runs resetHitterIfDue before stepBuffers / OnTakeoff / the Changed handler's onEvent",
		function()
			local s = fs.readFile("src/client/Controllers/ActionController.luau")
			expect.equal(
				count(s, "TechniqueMath.hitterResetDue(hitter, frozen, GameClock.realNow())"),
				1,
				"one decision site"
			)
			expect.equal(count(s, "resetHitterIfDue() -- R-129"), 3, "three call sites")
			for _, head in
				{
					"local function stepBuffers()\n\tresetHitterIfDue()",
					"function ActionController:OnTakeoff(at: number)\n\tresetHitterIfDue()",
					"InputController.Changed:Connect(function(action, isDown, tag)\n\t\tresetHitterIfDue()",
				}
			do
				expect.truthy(string.find(s, head, 1, true) ~= nil, `first line: {head}`)
			end
			expect.truthy(
				string.find(
					s,
					'untilT = if type(payload.untilT) == "number" then payload.untilT else nil',
					1,
					true
				) ~= nil,
				"Net.Freeze keeps untilT"
			)
			expect.equal(count(s, "wasHitter = false"), 0, "no bare wasHitter flag left")
		end
	)
end
