--!strict
-- FxKitCore (T-271 item 1, Coder C): the pure half of FxKit, the game-owned VFX runtime every Look runs on
-- (docs/art/vfx/SKILL_V23_PLAN.md: "a Look module on a game-owned FxKit, no port at all"). The client binding
-- (src/client/Fx/FxKit.luau) gives it a Host (Instance.new, :Emit, FlashGate, the uploaded ids); Lune specs give it fake
-- instances (tests/FxKit.spec.luau). Skeleton from the plan until the skill's reference FxKit lands in
-- docs/art/vfx/fxkit/ (then its API wins and this file follows it).
--
-- A Look (src/client/Fx/Looks/<Name>.luau; numbers in Config.Anim.Fx.Looks.<Name>) has one shape:
--     return { build = function(ctx, kit) ... return update end }   -- update(clock) -> false when the effect is over
-- and makes things only through the kit:
--     kit.emitter(name, props) / kit.beam / kit.part / kit.attachment / kit.trail / kit.light(className, name, props)
--     kit.make(className, name, props)   any pooled class
--     kit.set(inst, props)               later writes (per-frame posing); tracked like the first bag
--     kit.emit(emitter, count)           ParticleEmitter:Emit, counted for the recorder
--     kit.onBeat(e, fn)                  fn(clock) once, on the first step with ctx.clock >= e (never early)
--     kit.rand(min, max) / kit.range(min, max)   randomness through the deterministic switch (midpoint when on)
--     kit.tex(key)                       the uploaded id ("" + recorded as missing when there is none)
--     kit.flash()                        may this effect flash? (FlashGate, asked once per effect: R-224)
--     kit.release(inst)                  give one instance back before the effect ends
-- ctx.clock = seconds since the effect's start (the contact), one clock for every layer; FxKitCore.freeze(rt, e) pins
-- every live effect's clock at e (FxStage `step { e }`, frame-exact capture).
--
-- Host.create only makes the instance and parents it home; the core parks a new one (PARK) through the tracking.
-- Property bag rule (the "LightInfluence leak" the plan names): a pooled instance remembers every property the kit
-- ever wrote to it; on acquire, each of those the new bag doesn't set goes back to the engine default (read once per
-- class from a pristine instance, Host.pristine), then the bag is written (Parent last). So a Look sees exactly the
-- engine defaults plus its own bag, whatever the instance drew before. Parking (end of effect) writes through the same
-- tracking (Enabled = false etc.), so it is undone on the next acquire too.
--
-- Deterministic switch (skill v2.2 contract (2)): when on (Config.Anim.Fx.Deterministic or Workspace
-- NetFxDeterministic, read by the Host once per effect), kit.rand / kit.range give the midpoint, and every bag's
-- Lifetime / Speed / Rotation / RotSpeed ranges collapse to their midpoint, SpreadAngle to 0 and FlipbookStartRandom to
-- false, on the first write and on kit.set.
--
-- Recorder: FxKitCore.snapshot(rt) lists every live (acquired) instance: effect id, class, name, the effective bag
-- (every property that differs from the pristine default because the kit wrote it, Host.encode'd), the emit count
-- and Host.describe (axis / extents) when the Host has one; plus the missing texture keys and per-class pool counts.
-- Cosmetic, client only: no sim input; the default hash doesn't move.

local FxKitCore = {}

-- s: a beat at e fires on a frame whose clock is within this of e (a real-time clock reads 0.0999999 on the 0.1 frame)
local BEAT_SLACK = 1e-6

export type Host = {
	-- a new instance of `className`, parked in the kit's home (never drawn until a bag says so)
	create: (className: string) -> any,
	-- an unparented instance only ever read (the engine defaults); one per class, cached by the core
	pristine: (className: string) -> any,
	-- the Parent a parked instance of `className` goes back to
	home: (className: string) -> any,
	emit: (inst: any, count: number) -> (),
	-- drop what is already drawn (ParticleEmitter:Clear); nil = nothing to clear
	clear: ((inst: any, className: string) -> ())?,
	range: (min: number, max: number) -> any, -- NumberRange.new
	zero2: () -> any, -- Vector2.zero (SpreadAngle)
	random: () -> number, -- [0, 1)
	tex: (key: string) -> string?, -- the uploaded id, nil / "" = none
	flashOk: () -> boolean, -- FlashGate.tryStart
	deterministic: () -> boolean,
	encode: ((value: any) -> any)?, -- JSON-able form for the recorder (default: numbers / strings / booleans as is, else tostring)
	describe: ((inst: any, className: string) -> any)?, -- axis / extents for the recorder
}

export type Effect = {
	id: number,
	t0: number,
	ctx: any,
	update: ((clock: number) -> boolean?)?,
	beats: { { e: number, fn: (clock: number) -> (), seq: number } },
	nextBeat: number,
	beatSeq: number,
	owned: { any },
	det: boolean,
	flash: boolean?,
	alive: boolean,
	clock: number,
}

export type Runtime = {
	host: Host,
	maxLife: number,
	pools: { [string]: { free: { any }, made: number, live: number } },
	class: { [any]: string }, -- instance -> class
	bag: { [any]: { [string]: any } }, -- instance -> every property the kit wrote (current value)
	owner: { [any]: Effect }, -- live instance -> its effect
	names: { [any]: string },
	emits: { [any]: number },
	defaults: { [string]: { [string]: any } },
	pristines: { [string]: any },
	missing: { [string]: boolean },
	live: { Effect },
	frozen: number?,
	nextId: number,
}

-- Properties collapsed by the deterministic switch: "range" = a NumberRange -> its midpoint.
local COLLAPSE: { [string]: string } = {
	Lifetime = "range",
	Speed = "range",
	Rotation = "range",
	RotSpeed = "range",
	SpreadAngle = "zero2",
	FlipbookStartRandom = "false",
}
FxKitCore.COLLAPSE = COLLAPSE

-- What parking writes (tracked, so the next acquire resets it to the default).
local PARK: { [string]: { [string]: any } } = {
	ParticleEmitter = { Enabled = false },
	Beam = { Enabled = false },
	Trail = { Enabled = false },
	PointLight = { Enabled = false },
	SpotLight = { Enabled = false },
	SurfaceLight = { Enabled = false },
	Part = { Transparency = 1, Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false },
}
FxKitCore.PARK = PARK

function FxKitCore.new(host: Host, maxLife: number?): Runtime
	return {
		host = host,
		maxLife = if maxLife and maxLife == maxLife and maxLife > 0 then maxLife else 3,
		pools = {},
		class = {},
		bag = {},
		owner = {},
		names = {},
		emits = {},
		defaults = {},
		pristines = {},
		missing = {},
		live = {},
		frozen = nil,
		nextId = 0,
	}
end

-- Which path a touch takes: "none" (ImpactEffects off), "fallback" (Reduce Motion, or quality <= LowQuality: the
-- Look's named fallback = today's rows), else "look".
function FxKitCore.mode(impact: boolean, quality: number, reduceMotion: boolean, lowQuality: number): string
	if not impact then
		return "none"
	end
	if reduceMotion or quality ~= quality or quality <= lowQuality then
		return "fallback"
	end
	return "look"
end

local function default(rt: Runtime, className: string, prop: string): any
	if prop == "Parent" then
		return rt.host.home(className)
	end
	local d = rt.defaults[className]
	if d == nil then
		d = {}
		rt.defaults[className] = d
	end
	local v = d[prop]
	if v == nil then
		local p = rt.pristines[className]
		if p == nil then
			p = rt.host.pristine(className)
			rt.pristines[className] = p
		end
		v = p[prop]
		d[prop] = v
	end
	return v
end

-- The value written for `prop` under the deterministic switch.
function FxKitCore.collapse(host: Host, prop: string, value: any): any
	local how = COLLAPSE[prop]
	if how == nil or type(value) == "number" then
		return value
	end
	if how == "range" then
		local mid = (value.Min + value.Max) / 2
		return host.range(mid, mid)
	elseif how == "zero2" then
		return host.zero2()
	end
	return false
end

-- Write one property through the tracking.
local function write(rt: Runtime, inst: any, prop: string, value: any, det: boolean)
	local v = if det then FxKitCore.collapse(rt.host, prop, value) else value
	inst[prop] = v
	rt.bag[inst][prop] = v
end

local function writeBag(rt: Runtime, inst: any, props: { [string]: any }?, det: boolean)
	if props == nil then
		return
	end
	local parent = nil
	for k, v in props do
		if k == "Parent" then
			parent = v
		else
			write(rt, inst, k, v, det)
		end
	end
	if parent ~= nil then
		write(rt, inst, "Parent", parent, false)
	end
end

-- Take a pooled instance of `className` for `effect`: reset every earlier-written property the new bag doesn't set,
-- then write the bag (Parent last).
function FxKitCore.acquire(
	rt: Runtime,
	effect: Effect,
	className: string,
	name: string,
	props: { [string]: any }?
): any
	local pool = rt.pools[className]
	if pool == nil then
		pool = { free = {}, made = 0, live = 0 }
		rt.pools[className] = pool
	end
	local inst: any = table.remove(pool.free)
	if inst == nil then
		inst = rt.host.create(className)
		pool.made += 1
		rt.class[inst] = className
		rt.bag[inst] = {}
		local park = PARK[className]
		if park then -- parked through the tracking, so the reset below gives the Look the engine defaults
			for k, v in park do
				write(rt, inst, k, v, false)
			end
		end
	end
	pool.live += 1
	local bag = rt.bag[inst]
	local resetParent = false
	for k in bag do
		if props == nil or props[k] == nil then
			if k == "Parent" then
				resetParent = true
			else
				inst[k] = default(rt, className, k)
			end
			bag[k] = nil
		end
	end
	if resetParent then
		inst.Parent = default(rt, className, "Parent")
	end
	rt.owner[inst] = effect
	rt.names[inst] = name
	rt.emits[inst] = 0
	table.insert(effect.owned, inst)
	inst.Name = name -- untracked: every acquire names it
	writeBag(rt, inst, props, effect.det)
	return inst
end

-- Give one instance back: park it (tracked writes + Host.clear) and free it.
function FxKitCore.release(rt: Runtime, inst: any)
	local effect = rt.owner[inst]
	if effect == nil then
		return
	end
	local className = rt.class[inst]
	local park = PARK[className]
	if park then
		for k, v in park do
			write(rt, inst, k, v, false)
		end
	end
	if rt.host.clear then
		rt.host.clear(inst, className)
	end
	rt.owner[inst] = nil
	rt.names[inst] = nil
	rt.emits[inst] = nil
	local pool = rt.pools[className]
	pool.live -= 1
	table.insert(pool.free, inst)
	local owned = effect.owned
	local i = table.find(owned, inst)
	if i then
		table.remove(owned, i)
	end
end

local function makeKit(rt: Runtime, effect: Effect): any
	local host = rt.host
	local kit = {}
	function kit.make(className: string, name: string, props: { [string]: any }?): any
		return FxKitCore.acquire(rt, effect, className, name, props)
	end
	function kit.emitter(name: string, props: { [string]: any }?): any
		return FxKitCore.acquire(rt, effect, "ParticleEmitter", name, props)
	end
	function kit.beam(name: string, props: { [string]: any }?): any
		return FxKitCore.acquire(rt, effect, "Beam", name, props)
	end
	function kit.part(name: string, props: { [string]: any }?): any
		return FxKitCore.acquire(rt, effect, "Part", name, props)
	end
	function kit.attachment(name: string, props: { [string]: any }?): any
		return FxKitCore.acquire(rt, effect, "Attachment", name, props)
	end
	function kit.trail(name: string, props: { [string]: any }?): any
		return FxKitCore.acquire(rt, effect, "Trail", name, props)
	end
	function kit.light(className: string, name: string, props: { [string]: any }?): any
		return FxKitCore.acquire(rt, effect, className, name, props)
	end
	function kit.set(inst: any, props: { [string]: any })
		if rt.owner[inst] == effect then
			writeBag(rt, inst, props, effect.det)
		end
	end
	function kit.emit(inst: any, count: number)
		if rt.owner[inst] == effect and count > 0 then
			host.emit(inst, count)
			rt.emits[inst] += count
		end
	end
	function kit.onBeat(e: number, fn: (clock: number) -> ())
		effect.beatSeq += 1
		local beat = { e = e, fn = fn, seq = effect.beatSeq }
		local beats = effect.beats
		-- sorted by e, ties in insertion order; never before the next unfired beat (a beat added late fires next step)
		local i = #beats + 1
		while i > effect.nextBeat and beats[i - 1].e > e do
			i -= 1
		end
		table.insert(beats, i, beat)
	end
	function kit.rand(min: number, max: number): number
		if effect.det then
			return (min + max) / 2
		end
		return min + (max - min) * host.random()
	end
	function kit.range(min: number, max: number): any
		if effect.det then
			local mid = (min + max) / 2
			return host.range(mid, mid)
		end
		return host.range(min, max)
	end
	function kit.tex(key: string): string
		local id = host.tex(key)
		if id == nil or id == "" then
			rt.missing[key] = true
			return ""
		end
		return id
	end
	function kit.flash(): boolean
		if effect.flash == nil then
			effect.flash = host.flashOk() == true
		end
		return effect.flash == true
	end
	function kit.release(inst: any)
		if rt.owner[inst] == effect then
			FxKitCore.release(rt, inst)
		end
	end
	kit.deterministic = effect.det
	return kit
end

-- Start a Look at real time `now` (its contact). ctx is the Look's input (contact, d, pathAt, cam, ...); the kit
-- writes ctx.clock. Returns the effect (already in rt.live; step it every frame).
function FxKitCore.play(rt: Runtime, look: any, ctx: any, now: number): Effect
	rt.nextId += 1
	local effect: Effect = {
		id = rt.nextId,
		t0 = now,
		ctx = ctx,
		update = nil,
		beats = {},
		nextBeat = 1,
		beatSeq = 0,
		owned = {},
		det = rt.host.deterministic() == true,
		flash = nil,
		alive = true,
		clock = 0,
	}
	ctx.clock = if rt.frozen ~= nil then rt.frozen else 0
	effect.clock = ctx.clock
	table.insert(rt.live, effect)
	local kit = makeKit(rt, effect)
	effect.update = look.build(ctx, kit)
	return effect
end

-- End an effect now: every instance it owns goes back to the pool.
function FxKitCore.stop(rt: Runtime, effect: Effect)
	effect.alive = false
	while #effect.owned > 0 do
		FxKitCore.release(rt, effect.owned[#effect.owned])
	end
	local i = table.find(rt.live, effect)
	if i then
		table.remove(rt.live, i)
	end
end

-- One frame of one effect at real time `now`: the clock (frozen or now - t0), every due beat once in order, then the
-- Look's update. Returns false (and stops it) when the update says so or the clock passed maxLife.
function FxKitCore.step(rt: Runtime, effect: Effect, now: number): boolean
	if not effect.alive then
		return false
	end
	local clock = if rt.frozen ~= nil then rt.frozen else now - effect.t0
	effect.clock = clock
	effect.ctx.clock = clock
	local beats = effect.beats
	while effect.nextBeat <= #beats and beats[effect.nextBeat].e <= clock + BEAT_SLACK do
		local beat = beats[effect.nextBeat]
		effect.nextBeat += 1
		beat.fn(clock)
		if not effect.alive then
			return false
		end
	end
	local alive = true
	if effect.update then
		alive = effect.update(clock) ~= false
	end
	if not alive or clock > rt.maxLife then
		FxKitCore.stop(rt, effect)
		return false
	end
	return true
end

-- Step every live effect (newest last; removal-safe).
function FxKitCore.stepAll(rt: Runtime, now: number)
	local live = rt.live
	local i = 1
	while i <= #live do
		local effect = live[i]
		if FxKitCore.step(rt, effect, now) then
			i += 1
		end
	end
end

function FxKitCore.stopAll(rt: Runtime)
	while #rt.live > 0 do
		FxKitCore.stop(rt, rt.live[#rt.live])
	end
end

-- Pin every effect clock at e (nil = run again; each running effect resumes from e: t0 shifted so there is no jump).
function FxKitCore.freeze(rt: Runtime, e: number?, now: number?)
	if e == nil and rt.frozen ~= nil and now ~= nil then
		for _, effect in rt.live do
			effect.t0 = now - rt.frozen
		end
	end
	rt.frozen = e
end

local function encode(rt: Runtime, v: any): any
	local enc = rt.host.encode
	if enc then
		return enc(v)
	end
	local t = type(v)
	if t == "number" or t == "string" or t == "boolean" then
		return v
	end
	return tostring(v)
end

-- The recorder's dump (the skill's props.json shape): every live instance with its effective bag.
function FxKitCore.snapshot(rt: Runtime): any
	local instances = {}
	for _, effect in rt.live do
		for _, inst in effect.owned do
			local className = rt.class[inst]
			local props = {}
			for k, v in rt.bag[inst] do
				props[k] = encode(rt, if k == "Parent" then rt.names[v] or tostring(v) else v)
			end
			table.insert(instances, {
				effect = effect.id,
				clock = effect.clock,
				class = className,
				name = rt.names[inst],
				props = props,
				count = rt.emits[inst],
				describe = if rt.host.describe then rt.host.describe(inst, className) else nil,
			})
		end
	end
	local missing = {}
	for k in rt.missing do
		table.insert(missing, k)
	end
	table.sort(missing)
	local pools = {}
	for className, pool in rt.pools do
		pools[className] = { made = pool.made, live = pool.live, free = #pool.free }
	end
	return {
		frozen = rt.frozen,
		instances = instances,
		missingTextures = missing,
		pools = pools,
	}
end

return FxKitCore
