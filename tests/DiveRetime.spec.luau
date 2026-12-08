--!strict
-- T-186 part C slice 2 (docs/research/library/ANIM_DEFENSE_ATHLETIC.md §3, visual only): the dive's retime, the moving
-- hold on the contact (DivePhases.ContactHold, Poses.DiveContactHold), the straighter kick knee, the 12-frame get-up,
-- and the dive's hit-stop contact (HitStop.diveContactAt, Anim.HitStop.Shots.Dive; armed on a real dig touch by part A).
-- The dive's gameplay (Dive.Duration / Dive.Recovery, the box, the lunge) is untouched. Sampled as BodyAnimator plays it
-- (tests/DiveSample: spline + clamp, R15 FK on T062).

local Config = require("../src/shared/Config") :: any
local HitStop = require("../src/shared/HitStop")
local PoseMath = require("../src/shared/PoseMath")
local DiveSample = require("./DiveSample")
local expect = require("./expect")

local PHASES = Config.Anim.DivePhases
local POSES = Config.Anim.Poses

-- The pancake's line (§3: the reach past the head, the trunk, the straight kick leg): the joints that make the contact
-- read. The support arm is on its way down to absorb and is not part of the drawing.
local LINE = { "Root", "Waist", "Neck", "RightShoulder", "RightElbow", "RightHip", "RightKnee" }
local READ_TOL = 6 -- deg: a frame "shows the contact" when every LINE joint is within this of DiveContact

local function lineDev(p: PoseMath.Pose, c: PoseMath.Pose): number
	local m = 0
	for _, j in LINE do
		m = math.max(m, math.abs(((p[j] or {}).pitch or 0) - ((c[j] or {}).pitch or 0)))
	end
	return m
end

-- The fewest drawn frames (over 20 frame phases at `fps`) that show the contact, unmirrored and mirrored.
local function contactFrames(fps: number): number
	local worst = math.huge
	for _, mirror in { false, true } do
		local tl = DiveSample.timeline(mirror)
		local c = PoseMath.expand(POSES.DiveContact)
		c = if mirror then PoseMath.mirror(c) else c
		local line = if mirror
			then { "Root", "Waist", "Neck", "LeftShoulder", "LeftElbow", "LeftHip", "LeftKnee" }
			else LINE
		for k = 0, 19 do
			local n, t = 0, k / 20 / fps
			while t < PHASES.Land do
				local p = DiveSample.pose(tl, t)
				local m = 0
				for _, j in line do
					m = math.max(m, math.abs(((p[j] or {}).pitch or 0) - ((c[j] or {}).pitch or 0)))
				end
				if m <= READ_TOL then
					n += 1
				end
				t += 1 / fps
			end
			worst = math.min(worst, n)
		end
	end
	return worst
end

local function withPhases(ph: PoseMath.DivePhases, f: () -> ())
	DiveSample.phases = ph
	local ok, err = pcall(f)
	DiveSample.phases = nil
	assert(ok, err)
end

return function(test)
	test(
		"T-186 §3 retime: the phase table, the 8-frame drift (was 12) and the 12-frame get-up at 30 fps; gameplay unchanged",
		function()
			expect.near(Config.Dive.Duration, 0.35, 1e-12, "Dive.Duration unchanged (gameplay)")
			expect.near(Config.Dive.Recovery, 0.8, 1e-12, "Dive.Recovery unchanged (gameplay)")
			local want = {
				PushOff = 0.16,
				KickRise = 0.2,
				Contact = 0.25,
				ContactHold = 0.3,
				Land = 0.34,
				Slide = 0.4,
				KickPeak = 0.47,
				RecoverTime = 0.4,
				HandsUnder = 0.1,
				Push = 0.24,
			}
			for k, v in want do
				expect.near((PHASES :: any)[k], v, 1e-12, k)
			end
			local total = Config.Dive.Duration + Config.Dive.Recovery
			local recoverAt = PoseMath.diveRecoverAt(total, PHASES)
			local f = function(s: number): number
				return math.floor(s * 30 + 0.5)
			end
			expect.equal(
				f(recoverAt - PHASES.KickPeak),
				8,
				"the drift after the kick peak: 8.4 frames (was 12)"
			)
			expect.equal(f(PHASES.HandsUnder), 3, "3 frames to lift the chest")
			expect.equal(f(PHASES.Push - PHASES.HandsUnder), 4, "4 to push")
			expect.equal(f(PHASES.RecoverTime - PHASES.Push), 5, "5 to Ready")
			expect.equal(f(PHASES.RecoverTime), 12, "the get-up is 12 frames (was 9)")
			local keys = PoseMath.diveKeys(total, PHASES)
			expect.near(keys[#keys].t, total, 1e-9, "the shot still ends at Duration + Recovery")
			-- the hold sits between the contact and the chest landing, and the kick-hip window still opens at KickRise
			expect.truthy(
				PHASES.Contact < PHASES.ContactHold and PHASES.ContactHold < PHASES.Land,
				"hold inside"
			)
			expect.equal(PoseMath.diveKickHip(PHASES.ContactHold, total, PHASES, false), "RightHip")
		end
	)

	test(
		"T-186 §3 the contact reads: >= 2 drawn frames at 30 fps (every frame phase, both sides), >= 4 at 60",
		function()
			local at30, at60 = contactFrames(30), contactFrames(60)
			expect.truthy(at30 >= 2, `30 fps: {at30} frames show the contact`)
			expect.truthy(at60 >= 4, `60 fps: {at60} frames show the contact`)
			-- mutation: the hold collapsed onto the contact (today's spline pass-through) -> one frame at some phase
			local ph = table.clone(PHASES) :: any
			ph.ContactHold = PHASES.Contact + 1e-3
			withPhases(ph, function()
				local n = contactFrames(30)
				expect.truthy(n < 2, `collapsed hold: {n} frames at 30 fps (must fail the bar)`)
			end)
		end
	)

	test(
		"T-186 §3 the moving hold: the reach on +3 deg, every joint moves between the keys, the kick leg straight",
		function()
			local c = PoseMath.expand(POSES.DiveContact)
			local h = PoseMath.expand(POSES.DiveContactHold)
			local l = PoseMath.expand(POSES.DiveLand)
			expect.near(
				(h.RightShoulder.pitch :: number) - (c.RightShoulder.pitch :: number),
				3,
				1e-9,
				"the reach goes on 3 deg"
			)
			for _, j in PoseMath.Joints do
				local a, b = c[j] or {}, h[j] or {}
				local moved = false
				for _, ax in { "pitch", "roll", "yaw" } do
					if math.abs(((a :: any)[ax] or 0) - ((b :: any)[ax] or 0)) > 0.1 then
						moved = true
					end
				end
				expect.truthy(moved, `{j} moves from DiveContact to DiveContactHold (a moving hold, rule 4)`)
			end
			-- the line holds: within READ_TOL of the contact; the support arm keeps going toward DiveLand
			expect.truthy(lineDev(h, c) <= READ_TOL, `line dev {lineDev(h, c)}`)
			local sc, sh, sl =
				c.LeftShoulder.pitch :: number, h.LeftShoulder.pitch :: number, l.LeftShoulder.pitch :: number
			expect.truthy(sc > sh and sh > sl, `support shoulder {sc} > {sh} > {sl}`)
			-- §3: the kick knee straight from KickRise through the hold (<= 13 deg), folding at Land (>= 25) as overlap
			local function knee(name: string): number
				return -(PoseMath.expand(POSES[name]).RightKnee.pitch :: number)
			end
			expect.near(knee("DiveKickRise"), 6, 1e-9, "KickRise knee -6")
			expect.near(knee("DiveContact"), 10, 1e-9, "Contact knee -10")
			expect.truthy(knee("DiveContactHold") <= 13, `hold knee {knee("DiveContactHold")}`)
			expect.truthy(knee("DiveLand") >= 25, `Land knee {knee("DiveLand")}`)
		end
	)

	test(
		"T-186 §3 the chest lifts in the first 3 frames of the get-up, >= 0.1 s before Ready (both sides)",
		function()
			local total = Config.Dive.Duration + Config.Dive.Recovery
			local recoverAt = PoseMath.diveRecoverAt(total, PHASES)
			for _, mirror in { false, true } do
				local tl = DiveSample.timeline(mirror)
				local function chest(t: number): number
					local p, kick = DiveSample.pose(tl, t)
					return DiveSample.lowest(DiveSample.fk(p, kick).UpperTorso)
				end
				local y0 = chest(recoverAt)
				local lifted: number? = nil
				for i = 0, 72 do
					local t = recoverAt + i / 60
					if chest(t) >= y0 + 0.1 then
						lifted = t
						break
					end
				end
				expect.truthy(lifted ~= nil, "the chest lifts")
				local at = lifted :: number
				expect.truthy(
					at <= recoverAt + PHASES.HandsUnder + 1e-9,
					`chest +0.1 at {at - recoverAt} s into the get-up`
				)
				expect.truthy(tl.finish - at >= 0.1, `{tl.finish - at} s before Ready`)
			end
		end
	)

	test(
		"T-186 §3 the dive's hit-stop holds the pancake: Shots.Dive, contactAt = the DiveContact key, not the lunge",
		function()
			expect.truthy(HitStop.holdsOn("Dive"), "Dive holds (on a real dig touch: part A arms it)")
			local total = Config.Dive.Duration + Config.Dive.Recovery
			local keys = PoseMath.diveKeys(total, PHASES)
			local contactKey: number? = nil
			for _, k in keys do
				if k.pose == "DiveContact" then
					contactKey = k.t
				end
			end
			expect.near(HitStop.diveContactAt(PHASES), contactKey :: number, 1e-12, "the DiveContact key")
			local def = { Duration = total, Keys = keys, ContactAt = HitStop.diveContactAt(PHASES) }
			expect.near(HitStop.contactAt(def), PHASES.Contact, 1e-12, "contactAt reads ContactAt")
			expect.near(HitStop.stopAt("Dive", def), PHASES.Contact, 1e-12, "stopAt: not an AtTouch shot")
			-- without ContactAt the generic rule (keys[2]) would hold the lunge: the reason the def carries it
			local bare = { Duration = total, Keys = keys }
			expect.near(HitStop.contactAt(bare), PHASES.Lunge, 1e-12, "keys[2] = the lunge")
			-- the hold stands the clock on the contact, then the shot runs on from it (T-162's warp)
			local stop = HitStop.new(HitStop.diveContactAt(PHASES), Config.Anim.HitStopFrames) :: HitStop.Stop
			expect.near(HitStop.warp(PHASES.Contact + stop.len / 2, stop, 1), PHASES.Contact, 1e-12, "held")
			expect.near(
				HitStop.warp(PHASES.Contact + stop.len + 0.01, stop, 1),
				PHASES.Contact + 0.01,
				1e-9,
				"runs on"
			)
			-- the other shots keep the generic rule
			expect.equal(HitStop.contactAt({ Keys = { { t = 0 }, { t = 0.06 } } }), 0.06)
		end
	)
end
