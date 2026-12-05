--!strict
-- SpikeFxModel (T-194 part 2): the pure bookkeeping behind the pooled spike VFX view (client/Controllers/SpikeFx).
-- No Instances, no clock reads: the view passes `now` (GameClock.localNow) and applies what comes back.
--
--   * Impacts: a fixed pool of rigs (Config.Anim.Fx.Spike.Pool). contact() takes a free rig (or the oldest one, which
--     the view clears first), step() hands out this frame's :Emit calls (FxMath.due: each once, at any fps) and frees
--     the rig once the plan's last particle is dead.
--   * Wind-ups: one per charging hitter (keyed by its character), from a pool of WindupPool. windup() says when to
--     start the rate emitter + the first core, when to rewrite the own size (ChargeWriteRate), when to re-emit the core
--     (its Lifetime is over and the hold goes on) and when to clear (the hold ended, the contact, the character left).
--   * The trail: on while a spike path is drawn, inside Trail.Window, at speed (FxMath.trailOn). A new non-spike path
--     clears it; the server's echo of the same spike (a new Spike path inside the window) keeps the spike's clock.
--   * clearAll(): practice reset, death, rally end, replay: every rig, every wind-up and the trail (L6).
--
-- Cosmetic, client only: nothing here feeds the sim, so the default hash doesn't move.

local Config = require("./Config")
local FxMath = require("./FxMath")
local Tune = require("./Tune")

local SpikeFxModel = {}

export type Impact = {
	plan: { FxMath.Emit },
	start: number,
	last: number?, -- the previous step's time since the contact (nil before the first step)
	ends: number, -- seconds after the contact when the last particle dies
}

export type Windup = {
	slot: number,
	since: number,
	coreAt: number, -- when the core was last emitted
	lastWrite: number?, -- the own size's last rewrite
}

export type Model = {
	impacts: { [number]: Impact }, -- rig -> what it plays (absent = free)
	pool: number,
	windups: { [any]: Windup },
	freeWindups: { number },
	trailAt: number?, -- when the drawn spike path began (nil = no spike path drawn)
	windupPool: number,
}

export type Fired = { slot: number, emit: FxMath.Emit }

-- "start": take a rig, start the rate emitter, emit the core; "write": rewrite the own size; "core": re-emit the core;
-- "clear": stop + clear the rig and give it back; "none": nothing this frame.
export type WindupAction = "start" | "write" | "core" | "clear" | "none"

function SpikeFxModel.new(pool: number?, windupPool: number?): Model
	local n = pool or Config.Anim.Fx.Spike.Pool
	local w = windupPool or Config.Anim.Fx.Spike.WindupPool
	local free: { number } = {}
	for i = w, 1, -1 do
		table.insert(free, i) -- popped from the end: rig 1 first
	end
	return { impacts = {}, pool = n, windups = {}, freeWindups = free, trailAt = nil, windupPool = w }
end

-- A spike contact at `now` with this viewer's plan: the rig it plays on, and whether that rig was still playing an
-- older spike (the view clears it before the new emits).
function SpikeFxModel.contact(m: Model, now: number, plan: { FxMath.Emit }): (number, boolean)
	local slot, oldest = nil :: number?, math.huge
	for i = 1, m.pool do
		local imp = m.impacts[i]
		if not imp then
			slot = i
			break
		elseif imp.start < oldest then
			slot, oldest = i, imp.start
		end
	end
	local i = slot :: number
	local stolen = m.impacts[i] ~= nil
	m.impacts[i] = { plan = plan, start = now, last = nil, ends = FxMath.endTime(plan) }
	return i, stolen
end

-- This frame's emits on every rig (in rig order, each rig's in plan order); rigs whose particles are all dead are
-- freed. A rig freed here needs nothing from the view (its particles have died on their own).
function SpikeFxModel.step(m: Model, now: number): { Fired }
	local out: { Fired } = {}
	for i = 1, m.pool do
		local imp = m.impacts[i]
		if imp then
			local t = now - imp.start
			for _, e in FxMath.due(imp.plan, imp.last, t) do
				table.insert(out, { slot = i, emit = e })
			end
			imp.last = t
			if t >= imp.ends then
				m.impacts[i] = nil
			end
		end
	end
	return out
end

-- Rigs still playing (the view's render skips its work at 0).
function SpikeFxModel.active(m: Model): number
	local n = 0
	for _ in m.impacts do
		n += 1
	end
	for _ in m.windups do
		n += 1
	end
	return n
end

local function coreLife(): number
	local core = FxMath.layer("Spike", "ChargeCore")
	return if core then core.Lifetime else math.huge
end

-- One hitter's wind-up this frame. `charging` = its hold is SpikeCharge (and the viewer sees wind-ups at all);
-- `own` = the local player's (only the own size follows the charge: R5). Returns the action and the rig.
function SpikeFxModel.windup(
	m: Model,
	key: any,
	charging: boolean,
	own: boolean,
	now: number
): (WindupAction, number?)
	local w = m.windups[key]
	if not charging then
		if w then
			m.windups[key] = nil
			table.insert(m.freeWindups, w.slot)
			return "clear", w.slot
		end
		return "none", nil
	end
	if not w then
		local slot = table.remove(m.freeWindups)
		if not slot then
			return "none", nil -- every rig busy: this hitter shows no wind-up (never steals a live one)
		end
		m.windups[key] = { slot = slot, since = now, coreAt = now, lastWrite = if own then now else nil }
		return "start", slot
	end
	if now - w.coreAt >= coreLife() - 1e-9 then
		w.coreAt = now
		if own then
			w.lastWrite = now
		end
		return "core", w.slot
	end
	if own and FxMath.chargeWriteDue(w.lastWrite, now) then
		w.lastWrite = now
		return "write", w.slot
	end
	return "none", w.slot
end

-- Wind-ups whose key is not in `present` (the character left / died / respawned): cleared. Returns their rigs.
function SpikeFxModel.sweep(m: Model, present: { [any]: boolean }): { number }
	local out: { number } = {}
	for key, w in m.windups do
		if not present[key] then
			m.windups[key] = nil
			table.insert(m.freeWindups, w.slot)
			table.insert(out, w.slot)
		end
	end
	table.sort(out)
	return out
end

-- The drawn ball changed path. `spike` = the new path is a spike. Returns true when the trail must be cleared now
-- (a spike's trail was showing and this path is not the same spike).
function SpikeFxModel.path(m: Model, spike: boolean, now: number): boolean
	local at = m.trailAt
	local inWindow = at ~= nil and now - at < Tune.get("Anim.Fx.Trail.Window")
	if spike then
		if inWindow then
			return false -- the server's echo of the spike we already draw: one trail, one clock
		end
		m.trailAt = now
		return at ~= nil
	end
	m.trailAt = nil
	return at ~= nil
end

-- Is the trail on this frame (the drawn ball's speed in studs/s)?
function SpikeFxModel.trailOn(m: Model, now: number, speed: number): boolean
	local at = m.trailAt
	return FxMath.trailOn(if at then now - at else nil, speed)
end

export type Cleared = { impacts: { number }, windups: { number }, trail: boolean }

-- Practice reset, death, rally end, replay: every rig, wind-up and the trail go. Returns what was live, for the view.
function SpikeFxModel.clearAll(m: Model): Cleared
	local out: Cleared = { impacts = {}, windups = {}, trail = m.trailAt ~= nil }
	for i = 1, m.pool do
		if m.impacts[i] then
			table.insert(out.impacts, i)
			m.impacts[i] = nil
		end
	end
	for key, w in m.windups do
		table.insert(out.windups, w.slot)
		table.insert(m.freeWindups, w.slot)
		m.windups[key] = nil
	end
	table.sort(out.windups)
	m.trailAt = nil
	return out
end

-- UserGameSettings.SavedQualityLevel's value (0 = Automatic, 1..10) -> FxMath's quality.
function SpikeFxModel.quality(saved: number?): number
	if saved == nil or saved ~= saved or saved < 1 then
		return Config.Anim.Fx.AutoQuality
	end
	return math.clamp(math.floor(saved), 1, 10)
end

export type Props = {
	size: { FxMath.Key },
	transparency: { FxMath.Key },
	zOffset: number,
	lifetime: number,
}

-- One layer's per-viewer emitter values: Size keys x FxMath.sizeScale, the aligned variant's transparency and
-- ZOffset, the (Spike.Life-scaled) lifetime. Set on the pooled emitter right before its :Emit. `mul` (T-196): the
-- impact's chargeScale / the Stillpoint release's releaseScale.
function SpikeFxModel.props(
	layer: FxMath.Layer,
	v: {
		own: boolean,
		charge: number?,
		dist: number?,
		aligned: boolean,
		mul: number?,
	}
): Props
	local s = FxMath.sizeScale(layer, v)
	local size: { FxMath.Key } = {}
	for _, k in layer.Size do
		table.insert(size, { k[1], k[2] * s })
	end
	return {
		size = size,
		transparency = FxMath.transparency(layer, v.aligned),
		zOffset = FxMath.zOffset(layer, v.aligned),
		lifetime = FxMath.lifetime(layer),
	}
end

return SpikeFxModel
