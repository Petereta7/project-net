--!strict
-- T-268 B1 (docs/research/PUBLISHED_ONLY_AUDIT.md, P1, not lag; Coder A 2026-12-08): the Receive one-shot started on the
-- touch while the receive layers (step-shuffle feet, body layer, rigid hips) are live took its "@from" and its foot pin
-- from last frame's drawn output, which already carries those layers' shift; the layers are then drawn again on top of
-- the shot, and PoseMath.pinFeet dropped the Root by up to the hip height to reach ankles 1-2 studs off the shot's hips
-- (the human's "clip through the ground" on a reach). Fix: ReceiveContact.shotFrom (the layer-free pose while a layer
-- is live) + Anim.FootPin.MaxDrop on the shot's pin.
--  1. pure: shotFrom picks the layer-free pose only while a layer is live and one exists.
--  2. pure: the deepest legit pin drop (every PinFeet shot from every grounded hold, sampled over its keys) < MaxDrop,
--     and a pin 2 studs off the hips drops <= MaxDrop with the cap, > 1 without.
--  3. RigidDrive with the Receive shot sampled (opts.shot, BodyAnimator's order): the 1 s lead Studio balls 1.5 / 2 / 3 / 4
--     studs to each side, low (-1.2) and waist (0.2), at 30 / 60 / 144: on every frame both ankles >= the floor - 0.05,
--     the Root's height <= 9 studs/s, and the lowest Root within 0.05 of the same ball's run with no shot.
--     Mutants (60 fps): the drawn @from (the bug) fails; the drawn @from with no cap fails.
--  4. wiring pin: BodyAnimator's startOneShot takes @from through shotFrom(st.output, st.baseOutput, rcLayersLive(st)),
--     the shot's feetPin passes Anim.FootPin.MaxDrop, and stepCharacter sets st.baseOutput right before armReach.

local fs = require("@lune/fs")
local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local ReceiveContact = require("../src/shared/ReceiveContact")
local RigidDrive = require("./RigidDrive")
local expect = require("./expect")

local L = RigidDrive.LEGS
local FLOOR = (function()
	local a = PoseMath.anklePoints(RigidDrive.HOLD, L.hipHalfWidth, L.thigh, L.shin)
	return math.min(a.Left.Y, a.Right.Y)
end)()
local SIDES = { -4, -3, -2, -1.5, 1.5, 2, 3, 4 }
local HEIGHTS = { -1.2, 0.2 }
local ANKLE_TOL = 0.05
local ROOT_RATE = 9 -- studs/s (the no-shot layer's own <= 6.2; the bug 19-133)

local function rootY(pose: PoseMath.Pose): number
	local j = pose.Root
	return if j and j.offset then j.offset.Y else 0
end

type Stat = { ankle: number, rate: number, root: number }
local function measure(side: number, y: number, fps: number, opts: RigidDrive.Opts?): Stat
	local frames = RigidDrive.run(RigidDrive.studioPath(side, y), fps, opts)
	local s: Stat = { ankle = math.huge, rate = 0, root = math.huge }
	local prev: number? = nil
	local touched = false
	for _, f in frames do
		touched = touched or f.touch ~= nil
		local r = rootY(f.pose)
		s.root = math.min(s.root, r)
		if prev then
			s.rate = math.max(s.rate, math.abs(r - prev) * fps)
		end
		prev = r
		local a = PoseMath.anklePoints(f.pose, L.hipHalfWidth, L.thigh, L.shin)
		s.ankle = math.min(s.ankle, a.Left.Y - FLOOR, a.Right.Y - FLOOR)
	end
	assert(touched, `ball {side} / {y} at {fps} fps never touched`)
	return s
end

local function fails(label: string, s: Stat, ref: Stat?): { string }
	local out = {}
	if s.ankle < -ANKLE_TOL then
		table.insert(out, string.format("%s ankle %.3f under the floor", label, s.ankle))
	end
	if s.rate > ROOT_RATE then
		table.insert(out, string.format("%s Root %.2f studs/s", label, s.rate))
	end
	if ref and s.root < ref.root - 0.05 then
		table.insert(out, string.format("%s lowest Root %.3f vs %.3f with no shot", label, s.root, ref.root))
	end
	return out
end

local function pinDrop(def: any, hold: PoseMath.Pose, poses: { [string]: PoseMath.Pose }): number
	local pin = PoseMath.feetPin(hold, Config.Anim.FootPin.Reach, L.hipHalfWidth, L.thigh, L.shin)
	local keys = {}
	for i, k in def.Keys do
		local pose = if k.pose == "@from" or k.pose == "@hold"
			then hold
			elseif k.pose == "@zero" then {}
			else poses[k.pose]
		keys[i] = { t = k.t, pose = pose or {}, easing = k.Easing }
	end
	local worst = 0
	local n = 120
	for i = 0, n do
		local u = def.Keys[#def.Keys].t * i / n
		local pose = PoseMath.sampleKeys(keys, u, def.Delays, def.Easing, def.Ends)
		local pinned = PoseMath.pinFeet(pose, pin, PoseMath.pinWeight(def.Keys, u, def.Easing), hold)
		worst = math.max(worst, rootY(pose) - rootY(pinned))
	end
	return worst
end

return function(test)
	test("T-268 B1 row 1: shotFrom takes the layer-free pose only while a receive layer is live", function()
		local drawn, base = { "drawn" }, { "base" }
		expect.equal(ReceiveContact.shotFrom(drawn, base, true), base)
		expect.equal(ReceiveContact.shotFrom(drawn, base, false), drawn)
		expect.equal(ReceiveContact.shotFrom(drawn, nil, true), drawn)
	end)

	test(
		"T-268 B1 row 2: every legit pin drop < Anim.FootPin.MaxDrop; a pin out of reach drops <= MaxDrop",
		function()
			local maxDrop = Config.Anim.FootPin.MaxDrop :: number
			local poses: { [string]: PoseMath.Pose } = {}
			for name, def in Config.Anim.Poses :: any do
				poses[name] = PoseMath.expand(def)
			end
			local worst, at = 0, ""
			local holds =
				{ "Ready", "BlockReady", "Stance", "SetReady", "JumpCharge", "Recharge", "ServeHold", "Idle" }
			for name, def in Config.Anim.OneShots :: any do
				if def.PinFeet then
					for _, h in holds do
						if poses[h] then
							local d = pinDrop(def, PoseMath.footPlant(poses[h]), poses)
							if d > worst then
								worst, at = d, `{name} from {h}`
							end
						end
					end
				end
			end
			print(
				string.format("[T-268 B1] deepest legit pin drop %.3f (%s), MaxDrop %.2f", worst, at, maxDrop)
			)
			expect.truthy(worst > 0.1 and worst < maxDrop - 0.1, `legit drop {worst} vs MaxDrop {maxDrop}`)
			-- a pin taken 2 studs to the side of the hips (the shifted step-shuffle ankles)
			local stance = RigidDrive.HOLD
			local function farPin(cap: number?)
				local pin =
					PoseMath.feetPin(stance, Config.Anim.FootPin.Reach, L.hipHalfWidth, L.thigh, L.shin, cap)
				local moved = table.clone(pin) :: any
				moved.pin = {
					Left = pin.pin.Left + Vector3.new(-2, 0, 0),
					Right = pin.pin.Right + Vector3.new(2, 0, 0),
				}
				return rootY(stance) - rootY(PoseMath.pinFeet(stance, moved, 1))
			end
			local capped, uncapped = farPin(maxDrop), farPin(nil)
			print(
				string.format("[T-268 B1] pin 2 studs out: drop %.3f capped, %.3f uncapped", capped, uncapped)
			)
			expect.truthy(capped <= maxDrop + 1e-6, `capped drop {capped}`)
			expect.truthy(uncapped > 1, `uncapped drop {uncapped}`)
		end
	)

	test("T-268 B1 row 4: BodyAnimator wiring (shotFrom, MaxDrop, baseOutput before armReach)", function()
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function has(needle: string): number
			local at = string.find(src, needle, 1, true)
			expect.truthy(at ~= nil, `BodyAnimator: {needle}`)
			return at :: number
		end
		has("local from = ReceiveContact.shotFrom(st.output, st.baseOutput, rcLayersLive(st))")
		has("{ name = name, def = def, start = st.source:now() - (offset or 0), from = from }")
		has([[Tune.get("Anim.FootPin.MaxDrop") -- T-268 B1]])
		has("return st.rcFeet ~= nil or st.rcBody ~= nil or st.rcHip ~= nil or st.rcHigh ~= nil")
		local set = has(
			"{ pose = if drift then PoseMath.add(pose, drift, -1) else pose, w = out.w, legW = out.legW }"
		)
		has("st.baseOutput =")
		local reach = has("pose = armReach(st, pose, holdBase, now, dt, ballPos, ballVel, path, armed)")
		expect.truthy(set < reach and reach - set < 300, "baseOutput is set right before armReach")
	end)

	test(
		"T-268 B1 row 3: the Receive shot under the receive layers keeps the hips out of the floor (30 / 60 / 144)",
		function()
			local bad = {}
			for _, fps in { 30, 60, 144 } do
				local worst: Stat = { ankle = math.huge, rate = 0, root = math.huge }
				for _, side in SIDES do
					for _, y in HEIGHTS do
						local label = `{fps} fps side {side} y {y}`
						local ref = measure(side, y, fps)
						local s = measure(side, y, fps, { shot = "base" })
						for _, f in fails(label, s, ref) do
							table.insert(bad, f)
						end
						worst.ankle = math.min(worst.ankle, s.ankle)
						worst.rate = math.max(worst.rate, s.rate)
					end
				end
				print(
					string.format(
						"[T-268 B1] %d fps: lowest ankle %.3f, Root <= %.2f studs/s",
						fps,
						worst.ankle,
						worst.rate
					)
				)
			end
			expect.equal(#bad, 0, table.concat(bad, "; "))
			-- mutants at 60 fps: the drawn @from (the bug), and the drawn @from with no drop cap
			for _, m in { { "drawn @from", false }, { "drawn @from, no cap", true } } do
				local caught = 0
				local worst = math.huge
				for _, side in SIDES do
					for _, y in HEIGHTS do
						local s = measure(side, y, 60, { shot = "drawn", noDropCap = m[2] :: boolean })
						worst = math.min(worst, s.ankle)
						caught += if #fails("", s) > 0 then 1 else 0
					end
				end
				print(
					string.format(
						"[T-268 B1] mutant %s: %d / 16 balls fail, lowest ankle %.3f",
						m[1],
						caught,
						worst
					)
				)
				expect.truthy(caught > 0, `mutant {m[1]} is caught`)
			end
		end,
		{ slow = true }
	)
end
