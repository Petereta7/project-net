--!strict
-- StillpointFxModel (T-194 part 3): the pure rules behind the Stillpoint VFX (docs/art/vfx/SPIKE_STILLPOINT_VFX.md
-- "Stillpoint (the ability)", pass2/recipe.json). No Instances, no clock reads: the views pass real time
-- (GameClock.realNow: the freeze stops game time, these play through it).
--
--   * The grey grade (FreezeController): instead of the old snap, the freeze's ColorCorrection tweens in over
--     Stillpoint.GrayTween (FxMath.grayShare, Quad Out) and back out on the release. A release during the tween-in (or a
--     re-freeze during the tween-out) starts from the share shown at that moment, so the grade never jumps. The target
--     is saturation -1 (brightness -0.08) for everyone, -MapGray for the hitter (the map's blue / red still read).
--   * The activation (StillpointFx): the recipe's 4 layers at the hitter's torso, once per freeze. Two sources signal
--     it (the hitter's own prediction at the press; Net.Freeze for everyone): the first plays, the rest of that freeze
--     is ignored. A signal older than one freeze (the unfreeze never came) no longer blocks the next one.
--   * The pick: a small ice floor ripple on the chosen cell (SpFloor's look, PickSize over PickLife).
--   * The release: an outward ripple (SpRipple) at the hitter while the grade tweens back, only when an activation
--     played for this freeze.
--   * T-196, the release burst: when the drawn ball leaves the freeze's hold on the pick's spike, the spike's burst +
--     shock ring at the ball (SpikeFx, x ReleaseBurstScale). Armed by the activation, spent by the first leave (once per
--     freeze); a timeout / "left" drop (no speed), a non-spike path or a cancelled prediction spend it with no burst.
--     The leave and the thaw arrive in either order (BallRenderer releases the hold on the thaw frame when the pick
--     path is already in), so the arm doesn't wait for freeze(false).
--
-- Cosmetic, client only: nothing here feeds the sim, so the default hash doesn't move.

local Config = require("./Config")
local FxMath = require("./FxMath")
local Tune = require("./Tune")

local StillpointFxModel = {}

local SATURATION = -1
local BRIGHTNESS = -0.08

-- ---------------------------------------------------------------------------------------------------------------
-- The grey grade

export type Gray = {
	from: number, -- the share (0..1) shown when the current tween began
	to: number, -- 0 (colour) or 1 (grey)
	at: number?, -- when the current tween began (nil = never frozen: colour)
	hitter: boolean, -- the local player is this freeze's hitter (target -MapGray)
}

function StillpointFxModel.newGray(): Gray
	return { from = 0, to = 0, at = nil, hitter = false }
end

-- The share of the full grade shown at `now` (0 = colour, 1 = the freeze's full grey).
function StillpointFxModel.grayShare(g: Gray, now: number): number
	local at = g.at
	if at == nil then
		return g.to
	end
	local k = FxMath.grayShare(now - at)
	return g.from + (g.to - g.from) * k
end

-- The freeze began (or was predicted) at `now`; `hitter` = ours (its target is -MapGray).
function StillpointFxModel.grayIn(g: Gray, now: number, hitter: boolean)
	g.from = StillpointFxModel.grayShare(g, now)
	g.to = 1
	g.at = now
	g.hitter = hitter
end

-- The hitter became known after the freeze began (Net.Freeze naming us after the attribute froze the clock).
function StillpointFxModel.grayHitter(g: Gray, hitter: boolean)
	if g.to == 1 then
		g.hitter = hitter
	end
end

-- The freeze ended at `now`: tween back to colour from wherever the grade is.
function StillpointFxModel.grayOut(g: Gray, now: number)
	g.from = StillpointFxModel.grayShare(g, now)
	g.to = 0
	g.at = now
end

-- Saturation + Brightness for the ColorCorrection at `now`, and whether the effect is still needed (false = the
-- release tween is over: the view removes it).
function StillpointFxModel.grayValues(g: Gray, now: number): (number, number, boolean)
	local share = StillpointFxModel.grayShare(g, now)
	local target = if g.hitter then -Config.Techniques.Stillpoint.MapGray else SATURATION
	local needed = g.to == 1 or share > 1e-6
	return target * share, BRIGHTNESS * share, needed
end

-- ---------------------------------------------------------------------------------------------------------------
-- The activation / pick / release particles

export type Model = {
	playedAt: number?, -- when this freeze's activation played (nil = none yet)
	burstAt: number?, -- T-196: when the release burst was armed (the activation); nil = spent / none
}

function StillpointFxModel.new(): Model
	return { playedAt = nil, burstAt = nil }
end

local function stale(m: Model, now: number): boolean
	local at = m.playedAt
	return at == nil
		or now - at > Tune.get("Techniques.Stillpoint.FreezeTime") + Config.Ball.PredictionTimeout
end

-- An activation signal at `now` (the own prediction at the press, or Net.Freeze active). true = play it now.
function StillpointFxModel.activate(m: Model, now: number): boolean
	if not stale(m, now) then
		return false
	end
	m.playedAt = now
	m.burstAt = now
	return true
end

-- The clock froze / thawed (GameClock.Changed). A thaw returns true when the release ripple plays (an activation
-- played for this freeze) and forgets that activation, so the next freeze plays its own.
function StillpointFxModel.freeze(m: Model, frozen: boolean, now: number): boolean
	if frozen then
		return false
	end
	local played = not stale(m, now)
	m.playedAt = nil
	return played
end

-- T-196: the speed (studs/s) above which the path the ball leaves the hold on is a hit (the timeout drop starts at 0).
StillpointFxModel.LEAVE_SPEED = 1

-- T-196: the drawn ball left the freeze's hold at `now` on a path of `kind` launched at `speed` studs/s; `cancelled` =
-- the predicted freeze was cancelled since the hold began. true = play the release burst now. Spends the arm whatever
-- the answer, so it plays at most once per activation; an arm older than a freeze plus two prediction timeouts (the
-- hold never released) is dead.
function StillpointFxModel.leave(
	m: Model,
	kind: string?,
	speed: number,
	cancelled: boolean,
	now: number
): boolean
	local at = m.burstAt
	m.burstAt = nil
	if at == nil or cancelled then
		return false
	end
	local life = Tune.get("Techniques.Stillpoint.FreezeTime") + 2 * Config.Ball.PredictionTimeout
	if now - at > life or now < at then
		return false
	end
	return kind == "Spike" and speed == speed and speed > StillpointFxModel.LEAVE_SPEED
end

-- Practice reset, death, rally end, replay (L6): forget the activation (the view clears every emitter).
function StillpointFxModel.clearAll(m: Model)
	m.playedAt = nil
	m.burstAt = nil
end

local function copy(layer: FxMath.Layer, name: string): any
	local out: any = table.clone(layer)
	out.Name = name
	return out
end

-- The pick's floor ripple: SpFloor's look (flat, ice), scaled so it ends at PickSize studs, living PickLife s.
function StillpointFxModel.pickLayer(): FxMath.Layer
	local floor = FxMath.layer("Stillpoint", "SpFloor") :: FxMath.Layer
	local out = copy(floor, "SpPick")
	local last = floor.Size[#floor.Size][2]
	local k = Tune.get("Anim.Fx.Stillpoint.PickSize") / last
	local size: { FxMath.Key } = {}
	for _, key in floor.Size do
		table.insert(size, { key[1], key[2] * k })
	end
	out.Size = size
	out.Lifetime = Tune.get("Anim.Fx.Stillpoint.PickLife")
	out.Scaled = false -- its own size knob
	out.LowQuality = true -- one particle on the hitter's own map
	return out
end

-- The release's outward ripple: the recipe's SpRipple layer itself (its size, RippleScale, lifetime; FxMath knows its
-- layers by identity), so the view plays it on the activation's pooled SpRipple emitter (that particle died 0.27 s
-- after the activation, long before any release).
function StillpointFxModel.releaseLayer(): FxMath.Layer
	return FxMath.layer("Stillpoint", "SpRipple") :: FxMath.Layer
end

-- The layers this viewer sees for "Activate" | "Pick" | "Release" (FxMath.shows: ImpactEffects, Flash, quality).
function StillpointFxModel.layers(what: string, v: FxMath.Viewer): { FxMath.Layer }
	local candidates: { FxMath.Layer } = if what == "Activate"
		then FxMath.layers("Stillpoint")
		elseif what == "Pick" then { StillpointFxModel.pickLayer() }
		elseif what == "Release" then { StillpointFxModel.releaseLayer() }
		else {}
	local out: { FxMath.Layer } = {}
	for _, l in candidates do
		if FxMath.shows(l, v) then
			table.insert(out, l)
		end
	end
	return out
end

-- When the last particle of `layers` dies (s after the emit; every Stillpoint layer emits at 0).
function StillpointFxModel.endTime(layers: { FxMath.Layer }): number
	local t = 0
	for _, l in layers do
		t = math.max(t, l.EmitAt + l.Lifetime)
	end
	return t
end

return StillpointFxModel
