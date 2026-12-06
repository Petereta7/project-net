--!strict
-- HighReceive (T-213 part C; OVERHEAD_HIGH.md, docs/research/library/overhead-high/report.md §6): the pure half of "high
-- receives use the hands". Client presentation only: the real ball, its path, the receive box and the touch time never
-- change (THE BALL'S REAL MOVEMENT NEVER CHANGES); this only says which arm shape to draw and how far the drawn body
-- steps back. T-213 part A wires it into the receive layer (BodyAnimator / ReceiveContact) with the hand solve.
--
--   HighReceive.select(h, v, prev, p)  the variant for a ball whose centre is `h` studs above the root at the touch,
--       incoming at `v` studs/s: "pass" (soft, hands apart) when h >= HandsY, "dig" (v >= DigSpeed, hands joined) when
--       h >= HardHandsY, else "platform" (the forearms, today's layer / T-208). Hysteresis: a hands pick (`prev` "pass"
--       or "dig") stays hands until h < threshold - Hysteresis; entering needs the threshold itself. Soft / hard is
--       read from `v` alone (the incoming speed of one path doesn't change).
--   HighReceive.canSwitch(tau, p)  a new pick may start blending only while tau (= tc - now) >= Blend + LastWindow, so a
--       blend always ends before the last LastWindow s and the arms are never caught half-way at contact. nil tau (no
--       contact ahead) = yes.
--   HighReceive.step(state, h, v, tau, dt, p)  the per-frame state { pick, from, w }: the first frame takes the pick at
--       w = 1 (the layer's own ZoneLead envelope already fades the whole layer in); later a different pick starts a blend
--       from the current one (w 0 -> 1 over Blend s) when canSwitch allows and no blend is running. Time-based, so 30 /
--       60 / 144 fps switch within one frame of each other.
--   HighReceive.weight(w)  the blend weight to draw (smoothstep of w).
--   HighReceive.backShift(f, ball, head, p)  studs the drawn body steps back (along the root's +Z) for a hands variant:
--       the base BackMax x (1 - f) for 0 <= f <= 1 (f = ball centre ahead of the root), growing to BackBehind for a ball
--       behind the root (f = -1), and more until the ball centre is HeadClear from the head centre (`ball`, `head` in the
--       root's frame, forward = -Z), capped at ClearMax. Second value `rest` = the step the cap left out
--       (max(0, needed - ClearMax), R-215): part A hands it to T-208's footwork (ReceiveContact.footwork's travel, added
--       to the travel it already computes), so the body drawn with s + rest keeps the ball HeadClear from the head.
--   HighReceive.sideShift(x, p)  studs the drawn hips move sideways toward a ball `x` studs to the side ("get behind
--       the ball", report §6.2: hips <= SideMax): x clamped to +-SideMax; T-208's footwork / travel takes the rest.
--   HighReceive.bodyShift(ball, head, p)  both together as one root-frame offset (X sideways, Z back), plus backShift's
--       `rest` as a second value (studs back, for the footwork).
--   HighReceive.sideTilt(x, p)  the Waist roll (degrees) that tilts the trunk toward a ball `x` studs to the side
--       (report (c), R-215): 0 while |x| <= TiltFrom, then linear to TiltMax at |x| >= TiltFull. Sign measured on the
--       T062 rig (tests/HighReceive.spec row "sideTilt"): + Waist roll moves the head to the root's -X, so a ball at +x
--       gets a negative roll. A separate value from bodyShift (a rotation, not a position): the wiring adds it to the key's Waist
--       roll, so both shoulder pivots move together (the R-211 rule: tilt through the trunk, never one arm), and
--       computes the head for bodyShift on the tilted key.
--   HighReceive.rise(h, p)  studs the drawn Root rises (Y, back toward standing) for a very high ball (A-210, Q-159: a
--       passer meets it by extending the legs, overhead-high/report.md reached h +2.58 standing): clamp((h - RiseFrom) /
--       RiseSpan, 0, 1) x RiseMax; 0 for h <= RiseFrom and for a NaN h. Applied to the key BEFORE bodyShift, so the head
--       bodyShift clears (and `rest`) is the risen head. Part A adds it to the Root offset with the shift (a position,
--       faded by the same time-based `weight`, no new blend) and keeps the feet planted (PoseMath.pinFeet on the key's
--       own ankles: FootPin.Reach drops the Root again before a knee locks).
--   HighReceive.offsets(variant, p)  the ArmReach.targets offsets for the variant (nil for "platform").
--
-- Rows: tests/HighReceive.spec.luau.

local Config = require("./Config")
local Tune = require("./Tune")

local HighReceive = {}

export type Variant = "platform" | "pass" | "dig"
export type Offsets = { Side: number, Down: number, Back: number }
export type Params = {
	HandsY: number,
	HardHandsY: number,
	Hysteresis: number,
	DigSpeed: number,
	Blend: number,
	LastWindow: number,
	BackMax: number,
	BackBehind: number,
	HeadClear: number,
	ClearMax: number,
	SideMax: number,
	TiltMax: number,
	TiltFrom: number,
	TiltFull: number,
	RiseFrom: number,
	RiseSpan: number,
	RiseMax: number,
	PassOffsets: Offsets,
	DigOffsets: Offsets,
}
export type State = { pick: Variant, from: Variant, w: number }

local H = Config.Anim.HighReceive

-- The live params (Tune reads at use time, so a Studio slider applies on the next frame).
function HighReceive.params(): Params
	return {
		HandsY = Tune.get("Anim.HighReceive.HandsY"),
		HardHandsY = Tune.get("Anim.HighReceive.HardHandsY"),
		Hysteresis = Tune.get("Anim.HighReceive.Hysteresis"),
		DigSpeed = Config.Anim.ReceiveContact.DigSpeed,
		Blend = Tune.get("Anim.HighReceive.Blend"),
		LastWindow = Config.Anim.ReceiveContact.LastWindow,
		BackMax = Tune.get("Anim.HighReceive.BackMax"),
		BackBehind = Tune.get("Anim.HighReceive.BackBehind"),
		HeadClear = Tune.get("Anim.HighReceive.HeadClear"),
		ClearMax = Tune.get("Anim.HighReceive.ClearMax"),
		SideMax = Tune.get("Anim.HighReceive.SideMax"),
		TiltMax = Tune.get("Anim.HighReceive.TiltMax"),
		TiltFrom = Tune.get("Anim.HighReceive.TiltFrom"),
		TiltFull = Tune.get("Anim.HighReceive.TiltFull"),
		RiseFrom = Tune.get("Anim.HighReceive.RiseFrom"),
		RiseSpan = Tune.get("Anim.HighReceive.RiseSpan"),
		RiseMax = Tune.get("Anim.HighReceive.RiseMax"),
		PassOffsets = H.PassOffsets,
		DigOffsets = H.DigOffsets,
	}
end

local function isHands(v: Variant?): boolean
	return v == "pass" or v == "dig"
end

function HighReceive.select(h: number, v: number, prev: Variant?, p: Params): Variant
	local hard = v >= p.DigSpeed
	local threshold = if hard then p.HardHandsY else p.HandsY
	if isHands(prev) then
		threshold -= p.Hysteresis
	end
	if h >= threshold then
		return if hard then "dig" else "pass"
	end
	return "platform"
end

function HighReceive.canSwitch(tau: number?, p: Params): boolean
	return tau == nil or tau >= p.Blend + p.LastWindow - 1e-6 -- 1e-6: frame clocks summed in floats
end

function HighReceive.step(state: State?, h: number, v: number, tau: number?, dt: number, p: Params): State
	if state == nil then
		local pick: Variant = HighReceive.select(h, v, nil, p)
		local first: State = { pick = pick, from = pick, w = 1 }
		return first
	end
	local w = if state.w < 1 then math.min(1, state.w + dt / p.Blend) else 1
	local out: State = { pick = state.pick, from = state.from, w = w }
	if state.w >= 1 then -- no blend running at the start of this frame
		local want: Variant = HighReceive.select(h, v, state.pick, p)
		if want ~= state.pick and HighReceive.canSwitch(tau, p) then
			local from: Variant = state.pick
			local switched: State = { pick = want, from = from, w = math.min(1, dt / p.Blend) }
			out = switched
		end
	end
	return out
end

function HighReceive.weight(w: number): number
	local x = math.clamp(w, 0, 1)
	return x * x * (3 - 2 * x)
end

function HighReceive.backShift(f: number, ball: Vector3, head: Vector3, p: Params): (number, number)
	local base
	if f >= 0 then
		base = p.BackMax * math.clamp(1 - f, 0, 1)
	else
		base = math.min(p.BackMax + (p.BackBehind - p.BackMax) * -f, p.BackBehind)
	end
	-- the head moves back with the body: d(s) = ball - (head + (0, 0, s)), clear when |d.Z - s| >= need, i.e.
	-- s <= d.Z - need (the head still in front of a ball behind it) or s >= d.Z + need; the least such s >= base
	local d = ball - head
	local perp2 = d.X * d.X + d.Y * d.Y
	local r2 = p.HeadClear * p.HeadClear
	local s = base
	if perp2 < r2 then
		local need = math.sqrt(r2 - perp2)
		if s > d.Z - need and s < d.Z + need then
			s = d.Z + need
		end
	end
	return math.min(s, p.ClearMax), math.max(0, s - p.ClearMax)
end

function HighReceive.sideShift(x: number, p: Params): number
	return math.clamp(x, -p.SideMax, p.SideMax)
end

-- The drawn body's whole shift in the root's frame (X sideways toward the ball, Z back): sideShift first, then
-- backShift against the head where the sideways shift has put it. `head` = the head centre for the key, unshifted.
function HighReceive.bodyShift(ball: Vector3, head: Vector3, p: Params): (Vector3, number)
	local sx = HighReceive.sideShift(ball.X, p)
	local back, rest = HighReceive.backShift(-ball.Z, ball, head + Vector3.new(sx, 0, 0), p)
	return Vector3.new(sx, 0, back), rest
end

function HighReceive.sideTilt(x: number, p: Params): number
	local a = math.abs(x)
	if a <= p.TiltFrom then
		return 0
	end
	local span = p.TiltFull - p.TiltFrom
	local k = if span > 1e-9 then math.clamp((a - p.TiltFrom) / span, 0, 1) else 1
	return (if x > 0 then -1 else 1) * p.TiltMax * k -- + Waist roll moves the head to -X (measured, RigFK)
end

function HighReceive.rise(h: number, p: Params): number
	if h ~= h or h <= p.RiseFrom then -- NaN or below the band
		return 0
	end
	local k = if p.RiseSpan > 1e-9 then math.min((h - p.RiseFrom) / p.RiseSpan, 1) else 1
	return k * p.RiseMax
end

function HighReceive.offsets(variant: Variant, p: Params): Offsets?
	if variant == "pass" then
		return p.PassOffsets
	elseif variant == "dig" then
		return p.DigOffsets
	end
	return nil
end

return HighReceive
