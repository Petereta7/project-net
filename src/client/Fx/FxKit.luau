--!strict
-- FxKit (reference implementation, vfx-designer v2.3 / Project NET T-271): the small runtime every Look runs on.
--
-- Why: a look-dev prototype used to be free-form code (per-cast Instance.new, its own clock, its own randomness) that a
-- coder then re-built on the game's particle-only row model, and every re-build drifted. With FxKit the prototype IS
-- the game code: a Look is one file in a fixed shape, it makes things only through the kit, and the same file runs in
-- the lab and in the game. Nothing is ported, so nothing is reinterpreted.
--
--     local kit = FxKit.new({ textures = ..., viewer = ..., flashGate = ..., deterministic = ... })   -- Init
--     kit.prewarm(Spike, 2)                                                                         -- Init (pool)
--     kit.connect()                                -- RunService.PreRender -> kit.step (or call kit.step yourself)
--     kit.play(Spike, { contact = p, velocity = v, pathAt = pathAt, own = true })                   -- the contact
--
-- A Look:
--     return {
--         name = "Spike",
--         N = { ... },                      -- every number (the game mirrors it into Config.Anim.Fx.Looks.Spike)
--         build = function(ctx, kit)        -- runs once per play, on the contact
--             ...                           -- kit.emitter / beam / part / light / attachment / onBeat / tex / rand
--             return function(e) ... end    -- update: runs every frame, e = seconds since the contact
--         end,
--         fallback = { name = "SpikeRows" }, -- what plays instead under Reduce Motion / low quality
--     }
--
-- What the kit guarantees:
--   * POOL. Every instance is pooled by (class, layer name); Instance.new happens only here (prewarm, or the first
--     play that needs one more). A Look never calls Instance.new.
--   * PROPERTY BAG. On every acquire the kit writes EVERY property of the class's list (CLASSES below): the value the
--     Look gave, else the engine default read once from a fresh Instance.new. A pooled instance can never carry a
--     value over from its last use, and a property the Look did not set is the engine default, exactly as it was in
--     look-dev (the LightInfluence leak of the row model cannot happen).
--   * ONE CLOCK. ctx.clock() = seconds since the contact. kit.setClock(e) freezes it for every play (frame-exact
--     capture: no real-time recorder needed); kit.setClock(nil) releases it. A Look never reads os.clock.
--   * DETERMINISTIC SWITCH. opts.deterministic (the game: Config.Anim.Fx.Deterministic) or the Workspace attribute
--     NetFxDeterministic = true collapses everything random to its midpoint (the contract is below, at DETERMINISTIC)
--     and sets Workspace.NetFxDeterministicAck = true while it is on.
--   * OPT-OUTS. ImpactEffects off: nothing plays. FlashEffects off / Reduce flashing / a refused FlashGate: instances
--     tagged { flash = true } (white cores) are not drawn. Reduce Motion / low quality: the Look's `fallback`.
--   * RECORDER. kit.snapshot() returns JSON: every instance of the latest play with kind, name, class, every
--     effective property, the attachments' world CFrames, its axis against d, its extent, texture key and emit
--     counts (the props.json format: references/net-fxkit.md 4). Lab and game snapshots are diffed by
--     net_props_diff.py: the 1:1 property check.
--
-- Allocation: kit.step, kit.emit, kit.rand, kit.camDist and the clock allocate nothing (tables and closures). Per
-- PLAY the kit allocates one ctx table, three closures, a Random and the beat entries; pooled records are reused.
-- Exceptions, all documented where they happen: the per-emit log (two number arrays that grow, only while
-- opts.record is on), the deterministic collapse of a range (a NumberRange per emitter per play, test runs only), and
-- kit.snapshot (a string; a test / capture call, never per frame).
--
-- Our own code, written for Project NET. No dependency: the game passes its Config / ClientSettings / FlashGate in
-- through `opts`, the lab passes a local texture map. Runs under Lune's roblox library for the kit's own tests
-- (scripts/tools/selftest_kit.py), with `opts.emit` standing in for ParticleEmitter:Emit.

local FxKit = {}

-- ================================================================================================= types

export type Viewer = {
	own: boolean, -- the viewer made this touch
	impact: boolean, -- ImpactEffects (false = nothing plays)
	flash: boolean, -- may a white core be drawn this play (FlashEffects, not Reduce flashing, FlashGate said yes)
	reduceFlashing: boolean,
	reduceMotion: boolean,
	lowQuality: boolean,
}

export type Ctx = {
	contact: Vector3, -- where the ball was hit
	velocity: Vector3, -- the ball's out velocity (studs/s)
	d: Vector3, -- velocity.Unit: the axis of everything
	speed: number, -- velocity.Magnitude
	pathAt: (t: number) -> Vector3, -- the DRAWN ball's position t seconds after the contact
	cam: () -> CFrame, -- the viewer's camera, now
	clock: () -> number, -- seconds since the contact (frozen by kit.setClock)
	viewer: Viewer,
	deterministic: boolean,
	kind: string?,
	grade: string?,
}

export type Update = (e: number) -> ()
export type Props = { [string]: any }
export type Tags = { flash: boolean? }

export type Look = {
	name: string,
	N: { [string]: any },
	build: (ctx: Ctx, kit: Kit) -> Update,
	fallback: { [string]: any }?,
}

export type PlayArgs = {
	contact: Vector3,
	velocity: Vector3,
	pathAt: ((t: number) -> Vector3)?, -- nil: a straight line along the velocity
	own: boolean?,
	kind: string?,
	grade: string?,
}

export type ViewerIn = {
	impact: boolean?,
	flash: boolean?,
	reduceFlashing: boolean?,
	reduceMotion: boolean?,
	lowQuality: boolean?,
}

export type Opts = {
	parent: Instance?, -- where the kit's holder goes (default: Workspace)
	textures: { [string]: string }?, -- key -> content id ("" = not uploaded). The game: its Config ids
	texturePath: string?, -- lab: a format for keys not in `textures`, e.g. "rbxasset://textures/netlookdev/%s.png"
	viewer: ((own: boolean) -> ViewerIn)?, -- the player's opt-outs, read at each play (default: everything on)
	flashGate: (() -> boolean)?, -- the global flash limiter, asked once per play (default: always yes)
	onFallback: ((look: Look, args: PlayArgs, reason: string) -> ())?, -- plays the Look's named fallback
	deterministic: boolean?, -- Config.Anim.Fx.Deterministic
	watchWorkspace: boolean?, -- honour Workspace.NetFxDeterministic (default true; the game passes IsStudio())
	now: (() -> number)?, -- the real clock (default os.clock)
	camera: (() -> CFrame)?, -- default: Workspace.CurrentCamera.CFrame
	emit: ((emitter: ParticleEmitter, count: number) -> ())?, -- default: emitter:Emit(count)
	record: boolean?, -- keep the per-emit log for snapshot() (default true; the game passes IsStudio())
}

export type Kit = {
	-- inside a Look's build
	emitter: (name: string, props: Props, at: CFrame?, tags: Tags?) -> (ParticleEmitter, Attachment),
	beam: (
		name: string,
		props: Props,
		a0: Attachment?,
		a1: Attachment?,
		tags: Tags?
	) -> (Beam, Attachment, Attachment),
	part: (name: string, props: Props, tags: Tags?) -> Part,
	light: (name: string, props: Props, at: CFrame?, tags: Tags?) -> (Light, Attachment),
	attachment: (name: string, cf: CFrame?) -> Attachment,
	onBeat: (t: number, fn: () -> ()) -> (),
	tex: (key: string) -> string,
	rand: (lo: number, hi: number) -> number,
	randInt: (lo: number, hi: number) -> number,
	range: (lo: number, hi: number?) -> NumberRange,
	spread: (x: number, y: number?) -> Vector2,
	-- inside build or update
	emit: (emitter: ParticleEmitter, count: number) -> (),
	camDist: (pos: Vector3) -> number,
	nearFade: (pos: Vector3, start: number, span: number) -> number,
	-- the host
	play: (look: Look, args: PlayArgs) -> (number?, string),
	step: () -> (),
	connect: () -> RBXScriptConnection,
	setClock: (e: number?) -> (),
	stop: () -> (),
	prewarm: (look: Look, copies: number?) -> (),
	snapshot: () -> string,
	deterministic: () -> boolean,
	stats: () -> { created: number, live: number, pooled: number },
}

-- One pooled thing: the instance and what it hangs on. Reused, never reallocated.
type Rec = {
	kind: string, -- "emitter" | "beam" | "part" | "light" | "attachment"
	class: string,
	name: string,
	inst: Instance,
	a0: Attachment?, -- emitter / light: its attachment; beam: Attachment0
	a1: Attachment?, -- beam: Attachment1
	ownAtts: boolean, -- false: the beam borrows attachments made with kit.attachment
	muted: boolean, -- acquired but not drawn (a flash the gate refused, a prewarm)
	emitted: number,
	emitE: { number }, -- the per-emit log: seconds since the contact
	emitN: { number }, -- and the count
	emits: number,
	owner: any, -- the Play holding it (nil while pooled)
}

type Beat = { t: number, fn: () -> (), done: boolean }

type Play = {
	id: number,
	look: Look,
	ctx: Ctx,
	t0: number,
	first: boolean, -- the contact frame has not been stepped yet (it runs at exactly e = 0)
	done: number,
	update: Update?,
	beats: { Beat },
	held: { Rec },
	rng: Random,
	seed: number,
	silent: boolean, -- a prewarm: nothing drawn, nothing emitted
	ended: boolean, -- past its Done, kept only so snapshot() can still read it
}

-- ================================================================================================= the class lists

-- The property list per class: every script-writable, non-deprecated property that changes what is drawn or how the
-- instance behaves. This is "the class's property list" of the bag and of the recorder. Left out on purpose:
--   * Name, Parent, Archivable, attributes, tags: pool bookkeeping (the kit's);
--   * Beam.Attachment0 / Attachment1: the kit's (recorded as world CFrames);
--   * Attachment world properties (WorldCFrame, WorldPosition, ...): the same frame as CFrame (the holder sits at the
--     origin); recorded as `world`;
--   * deprecated / hidden / plugin-only: VelocitySpread, LocalTransparencyModifier, FlipbookSizeX / Y,
--     FlipbookIncompatible, TextureContent (Texture is its string form), BrickColor (Color), surfaces, velocities.
-- A property this engine build does not let a script read or write is dropped at Init and listed in
-- snapshot().skipped, so a new engine property never breaks the kit; add it here to carry it.
-- selftest_kit.py checks these lists against Lune's reflection database.
local CLASSES: { [string]: { string } } = {
	ParticleEmitter = {
		"Acceleration",
		"Brightness",
		"Color",
		"Drag",
		"EmissionDirection",
		"Enabled",
		"FlipbookBlendFrames",
		"FlipbookFramerate",
		"FlipbookLayout",
		"FlipbookMode",
		"FlipbookStartRandom",
		"Lifetime",
		"LightEmission",
		"LightInfluence",
		"LockedToPart",
		"Orientation",
		"Rate",
		"RotSpeed",
		"Rotation",
		"Shape",
		"ShapeInOut",
		"ShapePartial",
		"ShapeStyle",
		"Size",
		"Speed",
		"SpreadAngle",
		"Squash",
		"Texture",
		"TimeScale",
		"Transparency",
		"VelocityInheritance",
		"WindAffectsDrag",
		"ZOffset",
	},
	Beam = {
		"Brightness",
		"Color",
		"CurveSize0",
		"CurveSize1",
		"Enabled",
		"FaceCamera",
		"LightEmission",
		"LightInfluence",
		"Segments",
		"Texture",
		"TextureLength",
		"TextureMode",
		"TextureSpeed",
		"Transparency",
		"Width0",
		"Width1",
		"ZOffset",
	},
	Attachment = { "CFrame", "Visible" },
	Part = {
		"Anchored",
		"AudioCanCollide",
		"CanCollide",
		"CanQuery",
		"CanTouch",
		"CastShadow",
		"CollisionGroup",
		"Color",
		"EnableFluidForces",
		"Locked",
		"Massless",
		"Material",
		"MaterialVariant",
		"Reflectance",
		"Shape", -- before Size: a Ball keeps one size on all three axes
		"Size",
		"CFrame",
		"Transparency",
	},
	PointLight = { "Brightness", "Color", "Enabled", "Range", "Shadows" },
	SpotLight = { "Angle", "Brightness", "Color", "Enabled", "Face", "Range", "Shadows" },
	SurfaceLight = { "Angle", "Brightness", "Color", "Enabled", "Face", "Range", "Shadows" },
}

-- A Look may also write these (they are not in the bag because they are another view of a listed property).
local ALIASES: { [string]: { [string]: boolean } } = {
	Part = { Position = true, Orientation = true },
	Attachment = { WorldCFrame = true, WorldPosition = true, Position = true },
}

-- DETERMINISTIC: the contract (the same one Emit.luau gave v2.2 cues; lab and game run this very code, so it holds on
-- both sides by construction):
--   emitter Lifetime, Speed, Rotation, RotSpeed, FlipbookFramerate   NumberRange(a, b) -> NumberRange((a + b) / 2)
--   emitter SpreadAngle                                              -> Vector2.zero
--   emitter FlipbookStartRandom                                      -> false
--   emitter Size / Transparency / Squash envelopes                   -> 0 (each keypoint's value is kept)
--   kit.rand(lo, hi)                                                 -> (lo + hi) / 2
--   kit.randInt(lo, hi)                                              -> floor((lo + hi) / 2)
--   kit.range(lo, hi) / kit.spread(x, y)                             -> the two emitter rules above
-- Nothing else changes: counts, textures, sizes, colours, times and placements stay as written. FlipbookMode Random
-- still picks a random frame (the engine has no seed): parity masks are measured on shape, so keep Random sheets'
-- frames alike in footprint or film those layers with the random take.
local RANGE_PROPS: { [string]: boolean } =
	{ Lifetime = true, Speed = true, Rotation = true, RotSpeed = true, FlipbookFramerate = true }
local ENVELOPE_PROPS: { [string]: boolean } = { Size = true, Transparency = true, Squash = true }

local DET_ATTR = "NetFxDeterministic"
local DET_ACK = "NetFxDeterministicAck"
local BEAT_EPS = 1e-6 -- a beat at t fires on the first frame with e >= t - BEAT_EPS (float noise on a frame boundary)
local DEFAULT_DONE = 1 -- s a play lasts when the Look's N has no `Done`
local DEFAULT_SEED = 7

type ClassInfo = {
	names: { string }, -- the listed properties this engine build reads and writes, in list order
	has: { [string]: boolean }, -- the same as a set
	defaults: { [string]: any },
	listed: { [string]: boolean },
	skipped: { string },
}

-- ================================================================================================= JSON (snapshot)

-- A tiny encoder with SORTED keys and numbers rounded to 5 decimals: two snapshots of the same state are the same
-- text (HttpService:JSONEncode keeps no key order). Only used by snapshot().
local function num(x: number): string
	if x ~= x or x == math.huge or x == -math.huge then
		return "null"
	end
	local r = math.floor(x * 100000 + 0.5) / 100000
	if r == math.floor(r) then
		return string.format("%d", r)
	end
	return (string.gsub(string.gsub(string.format("%.5f", r), "0+$", ""), "%.$", ""))
end

local function str(s: string): string
	local out = string.gsub(s, '[%c"\\]', function(c: string): string
		if c == '"' then
			return '\\"'
		elseif c == "\\" then
			return "\\\\"
		elseif c == "\n" then
			return "\\n"
		end
		return string.format("\\u%04x", string.byte(c))
	end)
	return '"' .. out .. '"'
end

local function nums(list: { number }): string
	local parts: { string } = table.create(#list)
	for i, x in list do
		parts[i] = num(x)
	end
	return "[" .. table.concat(parts, ",") .. "]"
end

local function vec3(v: Vector3): string
	return "[" .. num(v.X) .. "," .. num(v.Y) .. "," .. num(v.Z) .. "]"
end

local function cframe(cf: CFrame): string
	return nums({ cf:GetComponents() })
end

-- One property value as JSON. Each datatype has one fixed form (references/net-fxkit.md 4).
local function value(v: any): string
	local t = typeof(v)
	if t == "number" then
		return num(v)
	elseif t == "boolean" then
		return if v then "true" else "false"
	elseif t == "string" then
		return str(v)
	elseif t == "nil" then
		return "null"
	elseif t == "EnumItem" then
		return str(tostring(v))
	elseif t == "Vector3" then
		return vec3(v)
	elseif t == "Vector2" then
		return "[" .. num(v.X) .. "," .. num(v.Y) .. "]"
	elseif t == "Color3" then
		return "[" .. num(v.R * 255) .. "," .. num(v.G * 255) .. "," .. num(v.B * 255) .. "]"
	elseif t == "CFrame" then
		return cframe(v)
	elseif t == "NumberRange" then
		return '{"max":' .. num(v.Max) .. ',"min":' .. num(v.Min) .. "}"
	elseif t == "NumberSequence" then
		local parts: { string } = {}
		for i, k in (v :: NumberSequence).Keypoints do
			parts[i] = "[" .. num(k.Time) .. "," .. num(k.Value) .. "," .. num(k.Envelope) .. "]"
		end
		return "[" .. table.concat(parts, ",") .. "]"
	elseif t == "ColorSequence" then
		local parts: { string } = {}
		for i, k in (v :: ColorSequence).Keypoints do
			local c = k.Value
			parts[i] = "["
				.. num(k.Time)
				.. ","
				.. num(c.R * 255)
				.. ","
				.. num(c.G * 255)
				.. ","
				.. num(c.B * 255)
				.. "]"
		end
		return "[" .. table.concat(parts, ",") .. "]"
	elseif t == "Instance" then
		return str((v :: Instance).Name)
	end
	return str(tostring(v))
end

-- { key = already-encoded JSON } -> an object with sorted keys
local function object(fields: { [string]: string }): string
	local keys: { string } = {}
	for k in fields do
		table.insert(keys, k)
	end
	table.sort(keys)
	local parts: { string } = table.create(#keys)
	for i, k in keys do
		parts[i] = str(k) .. ":" .. fields[k]
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function strings(list: { string }): string
	local parts: { string } = table.create(#list)
	for i, s in list do
		parts[i] = str(s)
	end
	return "[" .. table.concat(parts, ",") .. "]"
end

-- ================================================================================================= helpers

local function clamp01(x: number): number
	return if x < 0 then 0 elseif x > 1 then 1 else x
end

local function read(inst: Instance, prop: string): (boolean, any)
	return pcall(function(): any
		return (inst :: any)[prop]
	end)
end

local function write(inst: Instance, prop: string, v: any): boolean
	return (pcall(function()
		(inst :: any)[prop] = v
	end))
end

-- The deterministic form of one emitter property (see DETERMINISTIC above).
local function collapse(prop: string, v: any): any
	if RANGE_PROPS[prop] and typeof(v) == "NumberRange" then
		local r = v :: NumberRange
		return if r.Min == r.Max then r else NumberRange.new((r.Min + r.Max) / 2)
	elseif prop == "SpreadAngle" then
		return Vector2.zero
	elseif prop == "FlipbookStartRandom" then
		return false
	elseif ENVELOPE_PROPS[prop] and typeof(v) == "NumberSequence" then
		local keys = (v :: NumberSequence).Keypoints
		local any = false
		for _, k in keys do
			if k.Envelope ~= 0 then
				any = true
			end
		end
		if not any then
			return v
		end
		local flat: { NumberSequenceKeypoint } = table.create(#keys)
		for i, k in keys do
			flat[i] = NumberSequenceKeypoint.new(k.Time, k.Value, 0)
		end
		return NumberSequence.new(flat)
	end
	return v
end

local NORMALS: { [string]: Vector3 } = {
	Top = Vector3.new(0, 1, 0),
	Bottom = Vector3.new(0, -1, 0),
	Front = Vector3.new(0, 0, -1),
	Back = Vector3.new(0, 0, 1),
	Right = Vector3.new(1, 0, 0),
	Left = Vector3.new(-1, 0, 0),
}

-- An attachment's world frame. In Roblox WorldCFrame is the answer; under Lune (the kit's tests) the property is only
-- what was last written, so the last written of WorldCFrame / WorldPosition / CFrame is pieced together.
local function worldOf(att: Attachment): CFrame
	local okC, cf = read(att, "WorldCFrame")
	local base: CFrame = if okC and typeof(cf) == "CFrame" then cf else att.CFrame
	local okP, pos = read(att, "WorldPosition")
	if okP and typeof(pos) == "Vector3" and (pos - base.Position).Magnitude > 1e-4 then
		return base - base.Position + pos
	end
	return base
end

-- ================================================================================================= the kit

function FxKit.new(options: Opts?): Kit
	local opts: Opts = options or {}
	local now: () -> number = opts.now or os.clock
	local record = opts.record ~= false
	local textures: { [string]: string } = opts.textures or {}
	local texturePath = opts.texturePath
	local doEmit: (ParticleEmitter, number) -> () = opts.emit
		or function(emitter: ParticleEmitter, count: number)
			emitter:Emit(count)
		end
	local camera: () -> CFrame = opts.camera
		or function(): CFrame
			local cam = workspace.CurrentCamera
			return if cam then cam.CFrame else CFrame.identity
		end

	-- ---- the holders. Everything drawn hangs on `holder` (at the origin, so an attachment's CFrame is its world
	-- frame); a muted instance hangs on `shelf`, which is never in the DataModel.
	local function holderPart(name: string): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
		p.Transparency = 1
		p.Size = Vector3.one * 0.1
		p.CFrame = CFrame.identity
		return p
	end
	local holder = holderPart("FxKit")
	local shelf = holderPart("FxKitShelf")
	holder.Parent = opts.parent or workspace

	-- ---- class defaults: read once from a fresh instance; a property that cannot be read and written back is skipped
	local classes: { [string]: ClassInfo } = {}
	local function classInfo(class: string): ClassInfo
		local info = classes[class]
		if info then
			return info
		end
		local list = CLASSES[class]
		if not list then
			error(`FxKit: no property list for class {class}`, 3)
		end
		local fresh = Instance.new(class)
		local made: ClassInfo = { names = {}, has = {}, defaults = {}, listed = {}, skipped = {} }
		for _, prop in list do
			made.listed[prop] = true
			local ok, v = read(fresh, prop)
			if ok and write(fresh, prop, v) then
				table.insert(made.names, prop)
				made.has[prop] = true
				made.defaults[prop] = v
			else
				table.insert(made.skipped, prop)
			end
		end
		fresh:Destroy()
		classes[class] = made
		return made
	end
	for class in CLASSES do
		classInfo(class)
	end

	-- ---- the deterministic switch
	local det = false
	local function refreshDeterministic()
		local want = opts.deterministic == true
			or (opts.watchWorkspace ~= false and workspace:GetAttribute(DET_ATTR) == true)
		if want ~= det or (workspace:GetAttribute(DET_ACK) == true) ~= want then
			det = want
			workspace:SetAttribute(DET_ACK, if want then true else nil)
		end
	end
	refreshDeterministic()
	if opts.watchWorkspace ~= false then
		pcall(function() -- the lab sets the attribute and waits for the ack (Lab.deterministic)
			workspace:GetAttributeChangedSignal(DET_ATTR):Connect(refreshDeterministic)
		end)
	end

	-- ---- the pool
	local pools: { [string]: { [string]: { Rec } } } = {} -- class -> name -> free records
	local recOf: { [Instance]: Rec } = {}
	local created = 0
	local pooled = 0

	local plays: { Play } = {}
	local latest: Play? = nil -- what snapshot() reports (kept after it ends, until the next play)
	local building: Play? = nil
	local nextId = 0
	local frozen: number? = nil
	local texKeyOf: { [string]: string } = {} -- content id -> key (for the recorder)
	local missing: { [string]: boolean } = {}

	local function current(what: string): Play
		local play = building
		if not play then
			error(`FxKit: kit.{what} is only valid inside a Look's build`, 3)
		end
		return play :: Play
	end

	local function newAttachment(name: string): Attachment
		local a = Instance.new("Attachment")
		a.Name = name
		a.Parent = holder
		created += 1
		return a
	end

	-- Every listed property: the Look's value, else the engine default. Written only when it differs.
	local function applyBag(inst: Instance, class: string, props: Props, where: string)
		local info = classInfo(class)
		for prop in props do
			if not info.listed[prop] and not (ALIASES[class] and ALIASES[class][prop]) then
				error(
					`FxKit: {where}: {class}.{prop} is not in the kit's property list (a typo, or add it to CLASSES)`,
					4
				)
			end
		end
		local collapseIt = det and class == "ParticleEmitter"
		for _, prop in info.names do
			local v = props[prop]
			if v == nil then
				v = info.defaults[prop]
			end
			if collapseIt then
				v = collapse(prop, v)
			end
			if (inst :: any)[prop] ~= v then
				(inst :: any)[prop] = v
			end
		end
		for prop, v in props do -- aliases (Position ...) and listed properties this engine build skipped
			if not info.has[prop] then
				write(inst, prop, v)
			end
		end
	end

	local function take(kind: string, class: string, name: string): (Rec, boolean)
		local byName = pools[class]
		if not byName then
			byName = {}
			pools[class] = byName
		end
		local free = byName[name]
		if not free then
			free = {}
			byName[name] = free
		end
		local n = #free
		if n > 0 then
			local rec = free[n]
			free[n] = nil
			pooled -= 1
			return rec, false
		end
		local inst = Instance.new(class)
		inst.Name = name
		created += 1
		local rec: Rec = {
			kind = kind,
			class = class,
			name = name,
			inst = inst,
			a0 = nil,
			a1 = nil,
			ownAtts = true,
			muted = false,
			emitted = 0,
			emitE = {},
			emitN = {},
			emits = 0,
			owner = nil,
		}
		recOf[inst] = rec
		return rec, true
	end

	local function hold(play: Play, rec: Rec, muted: boolean)
		for _, other in play.held do
			if other.class == rec.class and other.name == rec.name then
				error(
					`FxKit: {play.look.name} makes two {rec.class} named "{rec.name}" (a layer name is its pool key)`,
					4
				)
			end
		end
		rec.muted = muted
		rec.owner = play
		rec.emitted, rec.emits = 0, 0
		table.insert(play.held, rec)
	end

	local function setParent(inst: Instance, parent: Instance)
		if inst.Parent ~= parent then
			inst.Parent = parent
		end
	end

	local function isMuted(play: Play, tags: Tags?): boolean
		return play.silent or (tags ~= nil and tags.flash == true and not play.ctx.viewer.flash)
	end

	local kit = {} :: Kit

	-- ------------------------------------------------------------------------------------------ for a Look's build

	-- A pooled Attachment on the holder at world frame `cf` (the holder is at the origin).
	function kit.attachment(name: string, cf: CFrame?): Attachment
		local play = current("attachment")
		local rec = take("attachment", "Attachment", name)
		local a = rec.inst :: Attachment
		applyBag(a, "Attachment", { CFrame = cf or CFrame.identity }, name)
		setParent(a, holder)
		hold(play, rec, false)
		return a
	end

	-- A pooled ParticleEmitter on its own pooled Attachment at world frame `at`. Engine defaults apply to everything
	-- `props` does not name (Rate is 20 and Enabled true by default: a burst emitter sets Rate = 0).
	function kit.emitter(name: string, props: Props, at: CFrame?, tags: Tags?): (ParticleEmitter, Attachment)
		local play = current("emitter")
		local rec, fresh = take("emitter", "ParticleEmitter", name)
		local e = rec.inst :: ParticleEmitter
		if fresh then
			rec.a0 = newAttachment(name .. "At")
		end
		local a = rec.a0 :: Attachment
		local muted = isMuted(play, tags)
		applyBag(a, "Attachment", { CFrame = at or CFrame.identity }, name)
		applyBag(e, "ParticleEmitter", props, name)
		setParent(a, if muted then shelf else holder)
		setParent(e, a)
		hold(play, rec, muted)
		return e, a
	end

	-- A pooled Beam between two attachments: its own pooled pair, or `a0` / `a1` from kit.attachment (shared nodes: a
	-- ribbon's layers ride the same nodes).
	function kit.beam(
		name: string,
		props: Props,
		a0: Attachment?,
		a1: Attachment?,
		tags: Tags?
	): (Beam, Attachment, Attachment)
		local play = current("beam")
		local rec, fresh = take("beam", "Beam", name)
		local b = rec.inst :: Beam
		local muted = isMuted(play, tags)
		if a0 and a1 then
			rec.a0, rec.a1, rec.ownAtts = a0, a1, false
		else
			if fresh or not rec.ownAtts then
				rec.a0, rec.a1, rec.ownAtts = newAttachment(name .. "A0"), newAttachment(name .. "A1"), true
			end
			applyBag(rec.a0 :: Attachment, "Attachment", {}, name)
			applyBag(rec.a1 :: Attachment, "Attachment", {}, name)
		end
		applyBag(b, "Beam", props, name)
		if b.Attachment0 ~= rec.a0 then
			b.Attachment0 = rec.a0
		end
		if b.Attachment1 ~= rec.a1 then
			b.Attachment1 = rec.a1
		end
		setParent(b, if muted then shelf else holder)
		hold(play, rec, muted)
		return b, rec.a0 :: Attachment, rec.a1 :: Attachment
	end

	-- A pooled Part (engine defaults: unanchored, collidable, casting a shadow: a Look sets those it means).
	function kit.part(name: string, props: Props, tags: Tags?): Part
		local play = current("part")
		local rec = take("part", "Part", name)
		local p = rec.inst :: Part
		local muted = isMuted(play, tags)
		applyBag(p, "Part", props, name)
		setParent(p, if muted then shelf else holder)
		hold(play, rec, muted)
		return p
	end

	-- A pooled light on its own pooled Attachment. props.Class picks the class ("PointLight" by default).
	function kit.light(name: string, props: Props, at: CFrame?, tags: Tags?): (Light, Attachment)
		local play = current("light")
		local class: string = props.Class or "PointLight"
		if class ~= "PointLight" and class ~= "SpotLight" and class ~= "SurfaceLight" then
			error(`FxKit: {name}: light class {class}`, 2)
		end
		local rec, fresh = take("light", class, name)
		local l = rec.inst :: Light
		if fresh then
			rec.a0 = newAttachment(name .. "At")
		end
		local a = rec.a0 :: Attachment
		local muted = isMuted(play, tags)
		local bag = table.clone(props)
		bag.Class = nil
		applyBag(a, "Attachment", { CFrame = at or CFrame.identity }, name)
		applyBag(l, class, bag, name)
		setParent(a, if muted then shelf else holder)
		setParent(l, a)
		hold(play, rec, muted)
		return l, a
	end

	-- `fn` runs once, on the first frame whose e >= t. Beats that fall due on the same frame run in the order they
	-- were declared.
	function kit.onBeat(t: number, fn: () -> ())
		table.insert(current("onBeat").beats, { t = t, fn = fn, done = false })
	end

	-- A texture key -> its content id. The game: the uploaded id from Config ("" = not uploaded yet: the Look skips
	-- that layer). The lab: opts.textures, else opts.texturePath formatted with the key (a local rbxasset path).
	function kit.tex(key: string): string
		local id = textures[key]
		if id == nil and texturePath then
			id = string.format(texturePath, key)
		end
		if id == nil or id == "" then
			missing[key] = true
			return ""
		end
		texKeyOf[id] = key
		return id
	end

	-- A script-side random number in [lo, hi] from the play's seeded stream (Look.N.Seed): lo + (hi - lo) x
	-- NextNumber(), so a Look that draws in the prototype's order repeats the prototype's take. Midpoint when
	-- deterministic (the stream is not advanced: a deterministic take never depends on draw order).
	function kit.rand(lo: number, hi: number): number
		if det then
			return (lo + hi) / 2
		end
		return lo + (hi - lo) * current("rand").rng:NextNumber()
	end

	function kit.randInt(lo: number, hi: number): number
		if det then
			return math.floor((lo + hi) / 2)
		end
		return current("randInt").rng:NextInteger(lo, hi)
	end

	-- An emitter's NumberRange (Lifetime, Speed, Rotation, RotSpeed): as written, or its midpoint when deterministic.
	function kit.range(lo: number, hi: number?): NumberRange
		local top = hi or lo
		if det then
			return NumberRange.new((lo + top) / 2)
		end
		return NumberRange.new(lo, top)
	end

	-- An emitter's SpreadAngle in degrees: as written, or zero when deterministic.
	function kit.spread(x: number, y: number?): Vector2
		if det then
			return Vector2.zero
		end
		return Vector2.new(x, y or x)
	end

	-- ------------------------------------------------------------------------------------- for build and update

	-- emitter:Emit(count), counted for the recorder. A muted emitter emits nothing.
	function kit.emit(emitter: ParticleEmitter, count: number)
		local rec = recOf[emitter]
		if rec == nil or rec.muted then
			return
		end
		rec.emitted += count
		if record then -- the per-emit log: two arrays that grow (the one allocation on this path; off in the live game)
			local n = rec.emits + 1
			rec.emits = n
			rec.emitE[n] = (rec.owner :: Play).ctx.clock()
			rec.emitN[n] = count
		end
		doEmit(emitter, count)
	end

	-- Studs from the viewer's camera to `pos`.
	function kit.camDist(pos: Vector3): number
		return (pos - camera().Position).Magnitude
	end

	-- The near-camera fade (flash safety for a lens the ball flies at): 0 within `start` studs of the camera, 1 from
	-- start + span.
	function kit.nearFade(pos: Vector3, start: number, span: number): number
		return clamp01(((pos - camera().Position).Magnitude - start) / span)
	end

	-- ------------------------------------------------------------------------------------------------- the host

	local function hide(play: Play)
		for _, rec in play.held do
			if rec.kind == "emitter" or rec.kind == "beam" or rec.kind == "light" then
				(rec.inst :: any).Enabled = false
			elseif rec.kind == "part" then
				(rec.inst :: Part).Transparency = 1
			end
		end
	end

	local function release(play: Play)
		hide(play)
		for i = #play.held, 1, -1 do
			local rec = play.held[i]
			rec.owner = nil
			table.insert(pools[rec.class][rec.name], rec)
			pooled += 1
			play.held[i] = nil
		end
		play.update = nil
		table.clear(play.beats)
	end

	local function stepPlay(play: Play, e: number)
		local beats = play.beats
		for i = 1, #beats do
			local beat = beats[i]
			if not beat.done and beat.t <= e + BEAT_EPS then
				beat.done = true
				beat.fn()
			end
		end
		local update = play.update
		if update then
			update(e)
		end
	end

	-- Start `look` at a contact. Returns (play id, "played"), or (nil, why): "impact-off" (ImpactEffects is off:
	-- nothing plays) or "fallback" (Reduce Motion / low quality: opts.onFallback was called with the Look).
	function kit.play(look: Look, args: PlayArgs): (number?, string)
		refreshDeterministic()
		local own = args.own == true
		local vin: ViewerIn = if opts.viewer then opts.viewer(own) else {}
		if vin.impact == false then
			return nil, "impact-off"
		end
		if vin.reduceMotion == true or vin.lowQuality == true then
			if opts.onFallback then
				opts.onFallback(
					look,
					args,
					if vin.reduceMotion == true then "reduce-motion" else "low-quality"
				)
			end
			return nil, "fallback"
		end
		local old = latest
		if old and old.ended then -- the last play was only kept for snapshot(): its instances go back to the pool
			release(old)
			latest = nil
		end
		local flash = vin.flash ~= false and vin.reduceFlashing ~= true
		if flash and opts.flashGate then
			flash = opts.flashGate() -- asked once per play; a refused flash is skipped, never played late
		end

		nextId += 1
		local velocity = args.velocity
		local speed = velocity.Magnitude
		local contact = args.contact
		local t0 = now()
		local N = look.N
		local seed: number = if type(N.Seed) == "number" then N.Seed else DEFAULT_SEED
		local play: Play
		local ctx: Ctx = {
			contact = contact,
			velocity = velocity,
			d = if speed > 1e-6 then velocity / speed else Vector3.new(0, 0, -1),
			speed = speed,
			pathAt = args.pathAt or function(t: number): Vector3
				return contact + velocity * t
			end,
			cam = camera,
			clock = function(): number
				return if frozen ~= nil then frozen elseif play.first then 0 else now() - play.t0
			end,
			viewer = {
				own = own,
				impact = true,
				flash = flash,
				reduceFlashing = vin.reduceFlashing == true,
				reduceMotion = false,
				lowQuality = false,
			},
			deterministic = det,
			kind = args.kind,
			grade = args.grade,
		}
		play = {
			id = nextId,
			look = look,
			ctx = ctx,
			t0 = t0,
			first = true,
			done = if type(N.Done) == "number" then N.Done else DEFAULT_DONE,
			update = nil,
			beats = {},
			held = {},
			rng = Random.new(seed),
			seed = seed,
			silent = false,
			ended = false,
		}
		building = play
		local ok, result = pcall(look.build, ctx, kit)
		building = nil
		if not ok then
			release(play)
			error(`FxKit: {look.name}.build: {result}`, 2)
		end
		play.update = result :: Update
		table.insert(plays, play)
		latest = play
		stepPlay(play, ctx.clock()) -- the contact frame itself, at exactly e = 0 (or the frozen e)
		play.first = false
		return play.id, "played"
	end

	-- Every frame (kit.connect does it on PreRender): each live play's beats, then its update(e); a play ends when
	-- e passes its Look's N.Done and its instances go back to the pool. A frozen clock never ends a play.
	function kit.step()
		for i = #plays, 1, -1 do
			local play = plays[i]
			local e = play.ctx.clock()
			if frozen == nil and e > play.done then
				table.remove(plays, i)
				if play == latest then -- hidden, but its records stay readable for snapshot() until the next play
					hide(play)
					play.update = nil
					play.ended = true
				else
					release(play)
				end
			else
				stepPlay(play, e)
			end
		end
	end

	function kit.connect(): RBXScriptConnection
		return game:GetService("RunService").PreRender:Connect(kit.step)
	end

	-- Freeze the effect clock of every play at `e` seconds since its contact (frame-exact capture: setClock(f / 60),
	-- step, capture); nil = back to real time, continuing from `e`.
	function kit.setClock(e: number?)
		if e == nil and frozen ~= nil then
			local t = now()
			for _, play in plays do
				play.t0 = t - (frozen :: number)
			end
		end
		frozen = e
	end

	-- End every play now.
	function kit.stop()
		for i = #plays, 1, -1 do
			release(plays[i])
			plays[i] = nil
		end
		local last = latest
		if last then
			release(last)
		end
		latest = nil
	end

	-- Build `copies` sets of a Look's instances into the pool (Init: the first hits then create nothing). Nothing is
	-- drawn or emitted.
	function kit.prewarm(look: Look, copies: number?)
		refreshDeterministic()
		local made: { Play } = {}
		for i = 1, copies or 1 do
			local play: Play
			local ctx: Ctx = {
				contact = Vector3.zero,
				velocity = Vector3.new(0, 0, -1),
				d = Vector3.new(0, 0, -1),
				speed = 1,
				pathAt = function(t: number): Vector3
					return Vector3.new(0, 0, -t)
				end,
				cam = function(): CFrame
					return CFrame.new(10, 5, 10)
				end,
				clock = function(): number
					return 0
				end,
				viewer = {
					own = true,
					impact = true,
					flash = true,
					reduceFlashing = false,
					reduceMotion = false,
					lowQuality = false,
				},
				deterministic = true,
				kind = nil,
				grade = nil,
			}
			play = {
				id = 0,
				look = look,
				ctx = ctx,
				t0 = 0,
				first = false,
				done = 0,
				update = nil,
				beats = {},
				held = {},
				rng = Random.new(DEFAULT_SEED),
				seed = DEFAULT_SEED,
				silent = true,
				ended = false,
			}
			building = play
			local ok, result = pcall(look.build, ctx, kit)
			building = nil
			made[i] = play
			if not ok then
				for _, p in made do
					release(p)
				end
				error(`FxKit: prewarm {look.name}.build: {result}`, 2)
			end
		end
		for _, p in made do
			release(p)
		end
	end

	function kit.deterministic(): boolean
		refreshDeterministic()
		return det
	end

	function kit.stats(): { created: number, live: number, pooled: number }
		return { created = created, live = #plays, pooled = pooled }
	end

	-- The recorder: the latest play as JSON (the props.json snapshot; references/net-fxkit.md 4). Allocates.
	function kit.snapshot(): string
		local play = latest
		local skipped: { [string]: string } = {}
		for class, info in classes do
			if #info.skipped > 0 then
				skipped[class] = strings(info.skipped)
			end
		end
		local missingKeys: { string } = {}
		for key in missing do
			table.insert(missingKeys, key)
		end
		table.sort(missingKeys)
		local top: { [string]: string } = {
			format = str("net-fxkit-props/1"),
			deterministic = value(det),
			frozen = value(frozen ~= nil),
			skipped = object(skipped),
			missingTextures = strings(missingKeys),
			livePlays = num(#plays),
		}
		if not play then
			top.look = "null"
			top.instances = "[]"
			return object(top)
		end
		local ctx = play.ctx
		local d = ctx.d
		local e = ctx.clock()
		top.look = str(play.look.name)
		top.e = num(e)
		top.frame = num(math.floor(e * 60 + 0.5))
		top.seed = num(play.seed)
		top.ctx = object({
			contact = vec3(ctx.contact),
			velocity = vec3(ctx.velocity),
			d = vec3(d),
			speed = num(ctx.speed),
			cam = cframe(ctx.cam()),
			kind = value(ctx.kind),
			grade = value(ctx.grade),
		})
		top.viewer = object({
			own = value(ctx.viewer.own),
			flash = value(ctx.viewer.flash),
			reduceFlashing = value(ctx.viewer.reduceFlashing),
		})
		local rows: { string } = table.create(#play.held)
		for i, rec in play.held do
			local inst = rec.inst
			local info = classInfo(rec.class)
			local props: { [string]: string } = {}
			for _, prop in info.names do
				props[prop] = value((inst :: any)[prop])
			end
			local world: { [string]: string } = {}
			local axis: Vector3? = nil
			local extent = 0
			if rec.kind == "attachment" then
				world.at = cframe(worldOf(inst :: Attachment))
			elseif rec.kind == "emitter" or rec.kind == "light" then
				local cf = worldOf(rec.a0 :: Attachment)
				world.at = cframe(cf)
				if rec.kind == "emitter" then
					local em = inst :: ParticleEmitter
					axis = cf:VectorToWorldSpace(NORMALS[em.EmissionDirection.Name] or NORMALS.Top)
					for _, k in em.Size.Keypoints do
						extent = math.max(extent, k.Value)
					end
				end
			elseif rec.kind == "beam" then
				local c0, c1 = worldOf(rec.a0 :: Attachment), worldOf(rec.a1 :: Attachment)
				world.a0, world.a1 = cframe(c0), cframe(c1)
				local chord = c1.Position - c0.Position
				extent = chord.Magnitude
				if extent > 1e-4 then
					axis = chord / extent
				end
			elseif rec.kind == "part" then
				local p = inst :: Part
				local okP, pos = read(p, "Position")
				world.at = cframe(
					if okP and typeof(pos) == "Vector3" then p.CFrame - p.CFrame.Position + pos else p.CFrame
				)
				extent = math.max(p.Size.X, p.Size.Y, p.Size.Z)
			end
			local emits: { string } = table.create(rec.emits)
			for j = 1, rec.emits do
				emits[j] = "[" .. num(rec.emitE[j]) .. "," .. num(rec.emitN[j]) .. "]"
			end
			local okT, texture = read(inst, "Texture")
			local row: { [string]: string } = {
				index = num(i),
				kind = str(rec.kind),
				class = str(rec.class),
				name = str(rec.name),
				muted = value(rec.muted),
				props = object(props),
				world = object(world),
				axis = if axis then vec3(axis) else "null",
				axisDotD = if axis then num(axis:Dot(d)) else "null",
				extent = num(extent),
				texture = if okT and type(texture) == "string"
					then str(texKeyOf[texture] or texture)
					else "null",
				emitted = num(rec.emitted),
				emits = "[" .. table.concat(emits, ",") .. "]",
			}
			rows[i] = object(row)
		end
		top.instances = "[" .. table.concat(rows, ",") .. "]"
		return object(top)
	end

	return kit
end

-- The class lists (for tools: tools/fx_schema, the kit's tests).
FxKit.CLASSES = CLASSES
FxKit.ALIASES = ALIASES

return FxKit
