--!strict
-- T-185 part C: the ball-control pass keys (docs/research/library/ANIM_BALL_CONTROL.md §3-§4, GAMEFEEL_CASE_STUDIES §3.4),
-- what is left of them after T-198 (the receive keys), T-210 (the set window: SetReady / SetExtend / SetFollow /
-- BackSetExtend supersede §3's set rows and its deeper SetReady legs), T-211 (ServeStop replaced §3's ServeStop / the
-- 0.12 / 0.25 serve keys) and T-212 (Ready, the split step). FK on the T062 rig (tests/RigFK, root at the origin facing
-- -Z, feet on Y 0); client pose only (no hitbox, ball, contact, toss or set travel). Rows:
--   1. the set's extension lands 0.06 after the touch (Set and BackSet, was 0.12): every joint on the extension key at
--      0.06, at least one drawn in-between at 30 fps (soft, a "command", not a zero-in-between hit), knees first, then
--      shoulders / elbows, wrists last, all chains done by the key; at 30 / 60 / 144;
--   2. no dead holds: BackSet's 0.06-0.30 (into the new BackSetFollow) and ServeToss's 0.3-1.2 plateau (into the new
--      ServeDraw) keep moving (rule 4, mean > 5 deg/s on every 0.05 s window up to 0.1 s before the next key), and the
--      toss arm stays up through the plateau;
--   3. the float serve's weight transfer and off arm (ServePunch / ServeStop): the CoM >= 0.39 stud forward of
--      ServeTossUp's (0.370 at the old Root Z -0.12, 0.402 now), the left hand >= 0.30 clear of the torso's side from
--      behind (0.171 at the old roll 10, 0.389 now);
--   4. shared/ContactSnap (the hands snapped to the touch, 0.75x-1.33x): inside the band the contact key is drawn on the
--      touch at 30 / 60 / 144 for press offsets -3..+3 frames (rule 3), outside it the rate clamps and the miss is the
--      grade's to show; the clock is continuous at the key and 1x after it (the follow-through keeps its length); bad
--      input -> today's timing; Config / TuneList;
--   5. every new or changed key passes T-214's PoseGuard;
--   6. mutation rows: the pre-T-185 values fail rows 1-3.
-- Also re-run for this task (unchanged rows): Balance (Set's KNOWN margin not worse, BackSet / Serve / ServeToss pass, the
-- pinned legs <= 20 deg a 60 fps frame: the extension segment eases Linear, as T-198's receive), ServeAnim (the plateau
-- row now accepts ServeDraw with the toss arm unchanged), AngleSpikes, SetBlockKeys, HitboxBody, AttackServeKeys.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-07): see the STATUS-B entry for T-185 part C.

local Config = require("../src/shared/Config") :: any
local ContactSnap = require("../src/shared/ContactSnap")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

type Pose = PoseMath.Pose

local ANIM = Config.Anim
local POSES = ANIM.Poses
local SHOTS = ANIM.OneShots
local FPS_SET = { 30, 60, 144 }
local JOINTS = {
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"RightShoulder",
	"LeftElbow",
	"RightElbow",
	"LeftWrist",
	"RightWrist",
	"LeftHip",
	"RightHip",
	"LeftKnee",
	"RightKnee",
}

local function fmt(x: number): string
	return string.format("%.3f", x)
end

local function expand(name: string): Pose
	return PoseMath.expand(POSES[name])
end

local function jointAngle(name: string, a: Pose, b: Pose): number
	local ca = PoseMath.toCFrame(name, a[name] or {})
	local _, angle = ca:ToObjectSpace(PoseMath.toCFrame(name, b[name] or {})):ToAxisAngle()
	return math.deg(math.abs(angle))
end

local function maxJointDiff(a: Pose, b: Pose): (number, string)
	local worst, at = 0, ""
	for _, j in JOINTS do
		local d = jointAngle(j, a, b)
		if d > worst then
			worst, at = d, j
		end
	end
	return worst, at
end

local function with(base: any, over: { [string]: any }): any
	local out = table.clone(base)
	for k, v in over do
		out[k] = v
	end
	return out
end

-- A one-shot definition sampled like BodyAnimator.sampleOneShot at full weight (no pin: the pinned legs are Balance's).
local function sampleShot(def: any, from: Pose, hold: Pose, t: number, poses: any?): Pose
	local src = poses or POSES
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		keys[i] = {
			t = k.t,
			pose = if k.pose == "@from"
				then from
				elseif k.pose == "@hold" then hold
				else PoseMath.expand(src[k.pose]),
			easing = k.Easing,
		}
	end
	return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
end

local function keyOf(def: any, i: number): any
	return def.Keys[i]
end

-- Row 1 on one shot definition: the failures (empty = pass).
local SET_CASES = {
	{ shot = "Set", key = "SetExtend" },
	{ shot = "BackSet", key = "BackSetExtend" },
}
local function extensionFails(def: any, keyPose: string): { string }
	local out = {}
	local from, hold = expand("SetReady"), expand("SetReady")
	local k = keyOf(def, 2)
	if k.pose ~= keyPose then
		table.insert(out, `key 2 is {k.pose}`)
		return out
	end
	if math.abs(k.t - 0.06) > 1e-9 then
		table.insert(out, `contact key at {k.t} (0.06)`)
	end
	local target = expand(keyPose)
	local d, j = maxJointDiff(sampleShot(def, from, hold, k.t), target)
	if d > 0.5 then
		table.insert(out, `{j} {fmt(d)} deg off the extension at the key`)
	end
	-- every chain finishes by the key (Ends <= key t), wrists last, knees first (no delay on the legs)
	local delays, ends = def.Delays or {}, def.Ends or {}
	for _, chain in { "Shoulders", "Elbows", "Wrists" } do
		if (ends[chain] or 0) > k.t + 1e-9 then
			table.insert(out, `{chain} end {ends[chain]} after the key`)
		end
	end
	if
		not ((delays.Shoulders or 0) <= (delays.Elbows or 0) and (delays.Elbows or 0) < (delays.Wrists or 0))
	then
		table.insert(out, "chain order (shoulders <= elbows < wrists)")
	end
	if (delays.Knees or delays.LeftKnee or 0) > 0 then
		table.insert(out, "the knees are delayed")
	end
	for _, fps in FPS_SET do
		-- the drawn frames up to the key: at least one in-between (neither @from nor the key)
		local inBetween = 0
		local f = 1
		while f / fps < k.t - 1e-9 do
			local p = sampleShot(def, from, hold, f / fps)
			local dFrom = maxJointDiff(p, from)
			local dKey = maxJointDiff(p, target)
			if dFrom > 1 and dKey > 1 then
				inBetween += 1
			end
			f += 1
		end
		if inBetween < 1 then
			table.insert(out, `{fps} fps: {inBetween} in-betweens before the key`)
		end
		-- the first drawn frame after the key is no further than 1 frame of follow drift from it (the key is reached,
		-- not skipped through)
		local after = sampleShot(def, from, hold, f / fps)
		local dAfter = maxJointDiff(after, target)
		if dAfter > 6 then
			table.insert(out, `{fps} fps: first frame past the key {fmt(dAfter)} deg off it`)
		end
	end
	return out
end

-- Row 2: the slowest 0.05 s window's mean joint speed (deg/s) between keys a and b - 0.1.
local function slowestWindow(
	def: any,
	from: Pose,
	hold: Pose,
	a: number,
	b: number,
	poses: any?
): (number, number)
	local worst, at = math.huge, a
	local t = a
	while t + 0.05 <= b - 0.1 + 1e-9 do
		local d =
			maxJointDiff(sampleShot(def, from, hold, t, poses), sampleShot(def, from, hold, t + 0.05, poses))
		if d / 0.05 < worst then
			worst, at = d / 0.05, t
		end
		t += 0.05
	end
	return worst, at
end

-- Row 3: CoM (Z, - = forward) and the left hand's clearance outside the UpperTorso's left face (from behind).
local function serveBody(pose: Pose): (number, number)
	local rig = RigFK.fk(PoseMath.footPlant(pose))
	local com = RigBalance.com(rig)
	local torso = rig.UpperTorso
	local hand = torso.cf:PointToObjectSpace(rig.LeftHand.cf.Position)
	local clear = -hand.X - torso.size.X / 2 - rig.LeftHand.size.X / 2
	return com.Z, clear
end

return function(test)
	test(
		"T-185 row 1: the set's extension lands 0.06 after the touch, soft (>= 1 in-between), chains in order",
		function()
			for _, c in SET_CASES do
				local fails = extensionFails(SHOTS[c.shot], c.key)
				expect.equal(#fails, 0, `{c.shot}: {table.concat(fails, "; ")}`)
			end
		end
	)

	test(
		"T-185 row 2: BackSet and the floater toss keep moving through their holds (no dead holds)",
		function()
			local bs = SHOTS.BackSet
			expect.equal(keyOf(bs, 3).pose, "BackSetFollow", "BackSet's follow key")
			local v, at =
				slowestWindow(bs, expand("SetReady"), expand("SetReady"), keyOf(bs, 2).t, keyOf(bs, 3).t)
			print(`[BallControlPass] BackSet 0.06-0.30 slowest window {fmt(v)} deg/s at {fmt(at)}`)
			expect.truthy(v > 5, `BackSet still {fmt(v)} deg/s at {fmt(at)}`)
			local st = SHOTS.ServeToss
			expect.equal(keyOf(st, 3).pose, "ServeTossUp")
			expect.equal(keyOf(st, 4).pose, "ServeDraw", "the toss plateau drifts into ServeDraw")
			local v2, at2 =
				slowestWindow(st, expand("ServeHold"), expand("ServeHold"), keyOf(st, 3).t, keyOf(st, 4).t)
			print(`[BallControlPass] ServeToss 0.3-1.2 slowest window {fmt(v2)} deg/s at {fmt(at2)}`)
			expect.truthy(v2 > 5, `ServeToss plateau still {fmt(v2)} deg/s at {fmt(at2)}`)
			-- the toss arm: ServeDraw keeps ServeTossUp's left arm and legs; only the bow (right arm, Waist) moves
			for _, j in
				{
					"LeftShoulder",
					"LeftElbow",
					"LeftHip",
					"RightHip",
					"LeftKnee",
					"RightKnee",
					"Root",
					"Neck",
				}
			do
				expect.truthy(
					jointAngle(j, expand("ServeDraw"), expand("ServeTossUp")) < 1e-6,
					`ServeDraw moved {j}`
				)
			end
			-- BackSetFollow keeps BackSetExtend's body (the legs under the pinned feet, the trunk arch): only the arms push on
			for _, j in { "Root", "Waist", "Neck", "LeftHip", "RightHip", "LeftKnee", "RightKnee" } do
				expect.truthy(
					jointAngle(j, expand("BackSetFollow"), expand("BackSetExtend")) < 1e-6,
					`BackSetFollow moved {j}`
				)
			end
		end
	)

	test("T-185 row 3: the float serve steps through the ball and the off arm splays clear", function()
		local z0 = serveBody(expand("ServeTossUp"))
		for _, name in { "ServePunch", "ServeStop" } do
			local z, clear = serveBody(expand(name))
			print(
				`[BallControlPass] {name}: CoM {fmt(z0 - z)} forward of ServeTossUp, left hand clear {fmt(
					clear
				)}`
			)
			expect.truthy(z0 - z >= 0.39, `{name} CoM forward {fmt(z0 - z)}`)
			expect.truthy(clear >= 0.3, `{name} left hand clear {fmt(clear)}`)
		end
	end)

	test("T-185 row 4: ContactSnap lands the contact key on the touch inside 0.75x-1.33x", function()
		local band = ANIM.ContactSnap
		expect.equal(band.MinRate, 0.75)
		expect.equal(band.MaxRate, 1.33)
		local lo, hi = ContactSnap.band(band)
		expect.equal(lo, 0.75)
		expect.equal(hi, 1.33)
		local keyT = ContactSnap.contactKey(SHOTS.Set, "SetExtend") :: number
		expect.equal(keyT, 0.06)
		expect.equal(ContactSnap.contactKey(SHOTS.BackSet, "BackSetExtend"), 0.06)
		expect.equal(ContactSnap.contactKey(SHOTS.Set, "Nope"), nil)
		-- rule 3: the press offsets -3..+3 frames around an on-time start (untilTouch = keyT) at 30 / 60 / 144
		for _, fps in FPS_SET do
			local dt = 1 / fps
			for k = -3, 3 do
				local u = keyT + k * dt
				local r = ContactSnap.rate(keyT, u, lo, hi)
				local inBand = u >= keyT / hi - 1e-9 and u <= keyT / lo + 1e-9
				local miss = ContactSnap.miss(keyT, u, r)
				if inBand then
					expect.near(miss, 0, 1e-9, `{fps} fps offset {k}: in the band, miss {miss}`)
					-- the drawn frame nearest the touch shows the shot within one frame's travel of its contact key
					local f = math.floor(u / dt + 0.5)
					local st = ContactSnap.shotTime(f * dt, keyT, r)
					expect.truthy(
						math.abs(st - keyT) <= dt * math.max(r, 1) / 2 + 1e-9,
						`{fps} fps {k}: {st}`
					)
				else
					expect.truthy(r == lo or r == hi, `{fps} fps offset {k}: rate {r} clamps`)
					expect.truthy(math.abs(miss) > 0, `{fps} fps offset {k}: the miss shows`)
				end
				expect.truthy(r >= lo and r <= hi, `rate {r} inside the band`)
			end
		end
		-- clamps and the late start
		expect.equal(ContactSnap.rate(0.06, 1.0, lo, hi), lo, "very early: the slowest approach")
		expect.equal(ContactSnap.rate(0.06, 0.01, lo, hi), hi, "very late: the fastest approach")
		expect.equal(ContactSnap.rate(0.06, 0, lo, hi), hi, "on the touch")
		expect.equal(ContactSnap.rate(0.06, -0.1, lo, hi), hi, "after the touch")
		expect.near(
			ContactSnap.miss(0.06, -0.1, hi),
			0.06 / 1.33 + 0.1,
			1e-12,
			"a late start counts its lateness"
		)
		-- bad input -> today's timing
		for _, u in { 0 / 0, math.huge, -math.huge } do
			expect.equal(ContactSnap.rate(0.06, u, lo, hi), 1, `untilTouch {u}`)
		end
		expect.equal(ContactSnap.rate(0.06, nil, lo, hi), 1, "untilTouch nil")
		expect.equal(ContactSnap.rate(0, 0.05, lo, hi), 1, "keyT 0")
		expect.equal(ContactSnap.rate(0 / 0, 0.05, lo, hi), 1, "keyT NaN")
		expect.equal(ContactSnap.rate(0.06, 0.05, 1.2, 0.8), 1, "inverted band")
		expect.equal(ContactSnap.rate(0.06, 0.05, 0, 1.33), 1, "MinRate 0")
		expect.equal(ContactSnap.rate(0.06, 0.03, 1, 1), 1, "MinRate = MaxRate = 1 is off")
		expect.equal(ContactSnap.band(nil), 1)
		-- the clock: identity at rate 1, continuous at the key, 1x after it, the shot's end moved only by the approach
		for _, r in { 0.75, 1, 1.1, 1.33 } do
			local reach = ContactSnap.landsAt(keyT, r)
			expect.near(ContactSnap.shotTime(reach - 1e-7, keyT, r), keyT, 1e-6, `rate {r}: left of the key`)
			expect.near(ContactSnap.shotTime(reach + 1e-7, keyT, r), keyT, 1e-6, `rate {r}: right of the key`)
			expect.near(
				ContactSnap.shotTime(reach + 0.2, keyT, r),
				keyT + 0.2,
				1e-12,
				`rate {r}: 1x after the key`
			)
			expect.near(
				ContactSnap.shotTime(reach / 2, keyT, r),
				keyT / 2,
				1e-12,
				`rate {r}: approach scaled`
			)
			local dur = SHOTS.Set.Duration
			expect.near(
				ContactSnap.shotTime(dur - keyT + reach, keyT, r),
				dur,
				1e-12,
				`rate {r}: the shot's end`
			)
			local prev = -1
			for i = 0, 100 do
				local s = ContactSnap.shotTime(i * 0.005, keyT, r)
				expect.truthy(s >= prev, "monotone")
				prev = s
			end
		end
		for _, e in { 0, 0.01, 0.06, 0.3 } do
			expect.equal(ContactSnap.shotTime(e, keyT, 1), e, "rate 1 is the identity")
		end
		expect.equal(ContactSnap.shotTime(-0.1, keyT, 1.2), 0, "before the start")
		expect.equal(ContactSnap.shotTime(0.1, keyT, 0 / 0), 0.1, "a bad rate is 1x")
		-- TuneList
		local found = {}
		for _, e in TuneList.Entries do
			found[e.path] = e
		end
		for _, path in { "Anim.ContactSnap.MinRate", "Anim.ContactSnap.MaxRate" } do
			expect.truthy(found[path] ~= nil, `TuneList has {path}`)
		end
		expect.truthy(found["Anim.ContactSnap.MinRate"].max <= 1, "MinRate's range stays <= 1")
		expect.truthy(found["Anim.ContactSnap.MaxRate"].min >= 1, "MaxRate's range stays >= 1")
	end)

	test("T-185 row 5: every new or changed key passes T-214's PoseGuard", function()
		for _, name in { "SetExtend", "BackSetExtend", "BackSetFollow" } do
			local g = PoseGuard.check((RigFK.fk(expand(name))))
			expect.equal(#g, 0, `{name}: {table.concat(g, ", ")}`)
		end
		for _, name in { "ServePunch", "ServeStop", "ServeDraw", "ServeTossUp" } do
			local g = PoseGuard.check((RigFK.fk(PoseMath.footPlant(expand(name)), true)))
			expect.equal(#g, 0, `{name}: {table.concat(g, ", ")}`)
		end
		-- the drawn frames of the changed shots too (Set / BackSet from SetReady, the toss from ServeHold) at 60 fps
		local cases = {
			{ "Set", "SetReady", "SetReady", false },
			{ "BackSet", "SetReady", "SetReady", false },
			{ "ServeToss", "ServeHold", "ServeHold", true },
			{ "Serve", "ServeDraw", "Ready", true },
		}
		for _, c in cases do
			local def = SHOTS[c[1]]
			local from, hold = expand(c[2]), expand(c[3])
			local dur = def.Keys[#def.Keys].t
			for f = 0, math.floor(dur * 60) do
				local p = sampleShot(def, from, hold, f / 60)
				local g = PoseGuard.check((RigFK.fk(PoseMath.footPlant(p), c[4])))
				expect.equal(#g, 0, `{c[1]} t={fmt(f / 60)}: {table.concat(g, ", ")}`)
			end
		end
	end)

	test("T-185 mutation rows: the pre-T-185 values fail rows 1-3", function()
		-- row 1: the 0.12 contact key and its chain timing
		local oldSet = with(SHOTS.Set, {
			Keys = {
				{ t = 0, pose = "@from" },
				{ t = 0.12, pose = "SetExtend" },
				{ t = 0.3, pose = "SetFollow" },
				{ t = 0.55, pose = "@hold" },
			},
			Delays = { Shoulders = 0.02, Elbows = 0.02, Wrists = 0.05 },
			Ends = { Shoulders = 0.12, Elbows = 0.12, Wrists = 0.12 },
		})
		expect.truthy(#extensionFails(oldSet, "SetExtend") > 0, "the 0.12 key")
		-- the 0.06 key with the old 0.12 Ends: the arms arrive after the key
		local lateArms = with(SHOTS.Set, { Ends = { Shoulders = 0.12, Elbows = 0.12, Wrists = 0.12 } })
		expect.truthy(#extensionFails(lateArms, "SetExtend") > 0, "the arms' 0.12 Ends")
		-- a zero-in-between snap (the key on the first 30 fps frame) is a hit, not a set
		local snap = with(SHOTS.Set, {
			Keys = {
				{ t = 0, pose = "@from" },
				{ t = 0.02, pose = "SetExtend" },
				{ t = 0.3, pose = "SetFollow" },
				{ t = 0.55, pose = "@hold" },
			},
			Delays = {},
			Ends = { Shoulders = 0.02, Elbows = 0.02, Wrists = 0.02 },
		})
		expect.truthy(#extensionFails(snap, "SetExtend") > 0, "the zero-in-between snap")
		-- row 2: the dead holds
		local deadBack = with(SHOTS.BackSet, {
			Keys = {
				{ t = 0, pose = "@from" },
				{ t = 0.06, pose = "BackSetExtend", Easing = "Linear" },
				{ t = 0.3, pose = "BackSetExtend" },
				{ t = 0.55, pose = "@hold" },
			},
		})
		local v = slowestWindow(deadBack, expand("SetReady"), expand("SetReady"), 0.06, 0.3)
		expect.truthy(v <= 5, `the dead BackSet hold moves {fmt(v)} deg/s`)
		local deadToss = with(SHOTS.ServeToss, {
			Keys = {
				{ t = 0, pose = "@from" },
				{ t = 0.1, pose = "ServeTossRelease" },
				{ t = 0.3, pose = "ServeTossUp" },
				{ t = 1.2, pose = "ServeTossUp", Easing = "Linear" },
				{ t = 1.4, pose = "@hold" },
			},
		})
		local v2 = slowestWindow(deadToss, expand("ServeHold"), expand("ServeHold"), 0.3, 1.2)
		expect.truthy(v2 <= 5, `the dead toss plateau moves {fmt(v2)} deg/s`)
		-- row 3: the old ServePunch (Root Z -0.12, off-arm roll 10)
		local z0 = serveBody(expand("ServeTossUp"))
		local oldPunch = PoseMath.expand(with(POSES.ServePunch, {
			Root = { yaw = 10, offset = Vector3.new(0, -0.09, -0.12) },
			LeftShoulder = { pitch = 60, roll = 10 },
		}))
		local z, clear = serveBody(oldPunch)
		expect.truthy(z0 - z < 0.39, `old ServePunch's weight transfer {fmt(z0 - z)}`)
		expect.truthy(clear < 0.3, `old ServePunch's off arm clear {fmt(clear)}`)
		local _, clearOldArm =
			serveBody(PoseMath.expand(with(POSES.ServePunch, { LeftShoulder = { pitch = 60, roll = 10 } })))
		expect.truthy(clearOldArm < 0.3, `old off arm clear {fmt(clearOldArm)}`)
	end)
end
