--!strict
-- FxKit (reference implementation, vfx-designer v2.13.0 / Project NET T-271): the small runtime every Look runs on.
--
-- Why: a look-dev prototype used to be free-form code (per-cast Instance.new, its own clock, its own randomness) that a
-- coder then re-built on the game's particle-only row model, and every re-build drifted. With FxKit the prototype IS
-- the game code: a Look is one file in a fixed shape, it makes things only through the kit, and the same file runs in
-- the lab and in the game. Nothing is ported, so nothing is reinterpreted.
--
--     local kit = FxKit.new({ textures = ..., viewer = ..., flashGate = ..., deterministic = ... })   -- Init
--     kit.prewarm(Spike, 2)                                                                         -- Init (pool)
--     (a kit with mesh layers: opts.meshTemplates / opts.meshes too. FxKit.new and kit.prewarm are the only calls
--      that may YIELD, and only when a MeshPart or a SurfaceAppearance has to be created: see MESHES)
--     kit.connect()                                -- RunService.PreRender -> kit.step (or call kit.step yourself)
--     kit.play(Spike, { contact = p, velocity = v, pathAt = pathAt, own = true })                   -- the contact
--
-- A Look:
--     return {
--         name = "Spike",
--         N = { ... },                      -- every number (the game mirrors it into Config.Anim.Fx.Looks.Spike)
--         build = function(ctx, kit)        -- runs once per play, on the contact
--             ...                           -- kit.emitter / beam / part / light / attachment / onBeat / tex / rand
--             ...                           -- kit.mesh / kit.wake: authored 3D meshes, driven by the kit (MESHES below)
--             ...                           -- kit.highlight: the touching player's silhouette (v2.9.1; ctx.character)
--             ...                           -- kit.tint: a screen tint (v2.11: a pooled ColorCorrectionEffect)
--             ...                           -- kit.spinGroup / helixArc / beamTrio / feed: the pro helpers (v2.12)
--             ...                           -- kit.crossfade / warp / beamSmear / caps: alive surfaces (v2.13)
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
--     look-dev (the LightInfluence leak of the row model cannot happen). v2.11.1: one exception, KIT_DEFAULTS below:
--     an emitter's or a beam's LightInfluence is 0 unless the Look says otherwise (the engine's own default depends
--     on how the instance was made: 1 from Studio's tools, 0 from Instance.new).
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
--   * v2.11 (all opt-in; a Look that does not ask is drawn exactly as before): mesh layers may turn about any axis
--     (opts.axis) and ORBIT around it (opts.orbit, keys.Orbit / keys.Radius: crescents on tilted planes around the
--     player), anchor to the player ("character") or to the floor under them ("floor"), read as LIGHT (opts.look =
--     "light"), and keep under a size relative to the character's height (opts.maxSize). kit.tint is a screen tint
--     (a ColorCorrectionEffect, enveloped over e). kit.preload(Look) preloads the mesh templates and the textures a
--     Look uses (ContentProvider:PreloadAsync) before the first take.
--   * v2.11.2: the "character" anchor's frame is UPRIGHT whatever the shot (Y = world up, Z = the shot's FLAT
--     direction, X = right), so on a receive (the ball flies steeply up) an axis, an orbit plane or a tendril never
--     leans toward the ball; kit.anchorFrame(anchor) hands a Look that frame as a CFrame for its emitters, beams and
--     lights (a lightning squiggle placed with FxKit.basis(ctx.d) leans along the shot).
--   * v2.11.3 (opt-in): kit.mesh opts.pivotOffset = { x, y, z } (studs in the mesh's local space, scaled with Size):
--     the point the layer is placed by and turns about (Spin, Orbit, axis), instead of its box centre. An open arc
--     (a lightribbon / crescent / slash under 360 degrees) has its box centre off its own centre, so it wobbled when
--     spun; pivotOffset = the Blender report's arc_centre spins it about its own centre. Default nil: unchanged.
--
--   * v2.12 (opt-in): the pro helpers. kit.spinGroup: an invisible Part the kit turns about an axis (tps or a track,
--     a speed curve, a rise, a scale), carrying the emitters (LockedToPart), beams, meshes and attachments made
--     through it. kit.helixArc: a ribbon of short curved Beams along a helix in three layers (a soft glow, a pale
--     core that clips to white, a thin dark line), FaceCamera on by default, the texture continuous across the
--     segments, a head that grows along the path and a tail that erodes. kit.beamTrio: outer / core / ink Beams on
--     one curve. kit.feed: an emitter fed from the EFFECT clock (a count, then a rate for a while). All four are
--     pure in e and recorded by kit.snapshot (SPIN GROUPS, HELIX ARCS below; references/net-fxkit.md 9e).
--
--   * v2.13 (opt-in): alive surfaces, from two owner-supplied answer keys (a sun, a crescent slash). kit.crossfade:
--     a stack of layers ("front" bright and clean, "glow" its additive twin, "back" darker), each an emitter of
--     long-lived, nearly static copies at seeded random rotations that fade in and out, fed from the effect clock so
--     `copies` of them overlap at any moment (camera-facing, or flat sheets). kit.warp / `warp = ` / `detail = ` in
--     an emitter's bag: the ParticleEmitter Warp / Detail properties (maps that slide over a static sprite), written
--     only where kit.caps() finds them, with a fallback everywhere else (said once, recorded in the snapshot).
--     kit.beamSmear: N straight Beams on two attachments, each with its own TextureSpeed / TextureLength, a light ->
--     dark colour ramp and a Transparency window. A Look that uses none of them snapshots byte for byte as in v2.12
--     (ALIVE SURFACES, CAPS / WARP below; references/net-fxkit.md 9f).
--
--   * MESHES. kit.mesh / kit.wake layers are MeshParts (a clone of a template, or one made by
--     AssetService:CreateMeshPartAsync; a Part + SpecialMesh only as the last fallback), evaluated by the kit itself,
--     every frame, strictly from `e` (keyframe tracks for the part, its SurfaceAppearance and its bones, a visibility
--     window, two anchors, one basis: the contract is below, at MESHES). No beat moves a mesh, so a frozen clock
--     reproduces every frame, also when `e` jumps backward.
--
-- Allocation: kit.step, kit.emit, kit.rand, kit.camDist, FxKit.sample and the clock allocate nothing (tables and
-- closures); the mesh path of kit.step makes one CFrame per visible mesh, one per driven bone, and nothing else
-- (plus the interpolated Vector3 / Color3 of a track between two keys: values, not tables). Per PLAY the kit allocates
-- one ctx table, three closures, a Random, the beat entries and two small lists (and, per mesh layer that asks for
-- a surface with maps, one short string: the maps' signature); pooled records are reused.
-- Exceptions, all documented where they happen: the per-emit log (two number arrays that grow, only while
-- opts.record is on), the deterministic collapse of a range (a NumberRange per emitter per play, test runs only), and
-- kit.snapshot (a string; a test / capture call, never per frame). v2.13: a crossfade layer with a seeded random
-- rotation makes one NumberRange (a value) per copy it emits; kit.caps() returns one frozen table, made once.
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
	-- v2.9.1: the touching player's character (the receiver / hitter), for kit.highlight; nil when the host has none
	character: Model?,
	target: Instance?, -- what kit.highlight adorns by default (args.target, else the character)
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
	character: Model?, -- v2.9.1: the touching player's character (kit.highlight's default target)
	target: Instance?, -- v2.9.1: another Model / part to adorn instead
}

export type ViewerIn = {
	impact: boolean?,
	flash: boolean?,
	reduceFlashing: boolean?,
	reduceMotion: boolean?,
	lowQuality: boolean?,
}

-- One keyframe of a track. `ease` shapes the way FROM this key TO the next one: "linear" (the default), "outExpo",
-- "inQuad", "outCubic", "inOutCubic" (v2.7: at rest at both ends: a relax out of a held pose without a pop), or
-- "step" (hold this key's value, then jump: a 1-frame pop is { t = 0, ease = "step" }, { t = 1 / 60 }).
export type Key = { t: number, v: any, ease: string? }

-- A compiled track (FxKit.keys): parallel arrays, so FxKit.sample allocates nothing.
export type Track = {
	kind: string, -- "number" | "Vector3" | "Color3"
	n: number,
	t: { number },
	v: { any },
	ease: { number },
}

-- The tracks of a mesh layer: a Track (FxKit.keys / kit.keys), or a list of keys the kit compiles at build. A track
-- that is not given is a constant (Size / Color / Transparency: the layer's `props`; Spin and Offset: none).
export type MeshKeys = {
	Size: any?, -- Vector3, studs: the mesh's bounding box (X, Y across the shot axis, Z along it)
	Transparency: any?, -- number, 0 = opaque
	Color: any?, -- Color3: the tint (BasePart.Color; on the SpecialMesh fallback also the texture's VertexColor)
	Spin: any?, -- number, degrees around the shot axis (local +Z), applied after the basis
	Offset: any?, -- Vector3, studs in the basis: X right, Y up, Z along the shot axis
	SurfaceColor: any?, -- Color3: SurfaceAppearance.Color, the tint of its ColorMap (needs `surface`)
	EmissiveStrength: any?, -- number: SurfaceAppearance.EmissiveStrength, the glow of its emissive mask (0 = none)
	EmissiveTint: any?, -- Color3: SurfaceAppearance.EmissiveTint
	Orbit: any?, -- v2.11, number, degrees travelled around the layer's axis (opts.orbit): 0 = the axis basis's +X
	Radius: any?, -- v2.11, number, studs from the axis (opts.orbit; default orbit.radius)
}

-- v2.11: an orbit around the layer's axis (opts.orbit). The layer's centre goes round the anchor on the plane square
-- to the axis, at keys.Radius (else `radius`) studs, at the angle `phase` + keys.Orbit degrees. `face` says how the
-- mesh sits on its circle: "out" (default: +Z points out from the axis, +Y along the axis, +X the way it travels: a
-- crescent drawn in its XZ plane lies in the orbit plane, bulging outward), "axis" (+Z along the axis, +X outward: a
-- ring or disc parallel to the orbit plane), "along" (+Z the way it travels, +Y the axis: a comet head).
export type OrbitOpts = {
	radius: number?,
	phase: number?, -- degrees (default 0)
	face: string?,
}

-- A layer's SurfaceAppearance (MeshPart only). The maps are content ids (kit.tex): they are fixed when the instance is
-- made (the engine cannot swap a map afterwards), so the kit makes one per set of maps at Init
-- (AssetService:CreateSurfaceAppearanceAsync, in kit.prewarm) and clones it. With NO map named, the template
-- MeshPart's own SurfaceAppearance child is used. AlphaMode, Color, EmissiveStrength, EmissiveTint and ResampleMode
-- are script properties: the constants here, and Color / EmissiveStrength / EmissiveTint also as tracks (MeshKeys).
export type SurfaceOpts = {
	ColorMap: string?,
	EmissiveMask: string?, -- grayscale: where and how much it glows (like Neon, but painted)
	NormalMap: string?,
	RoughnessMap: string?,
	MetalnessMap: string?,
	AlphaMode: Enum.AlphaMode?, -- Transparency: the ColorMap's alpha cuts the mesh (default: the engine's, Overlay)
	Color: Color3?,
	EmissiveStrength: number?,
	EmissiveTint: Color3?,
	ResampleMode: Enum.ResamplerMode?,
	fallback: Props?, -- part properties that apply INSTEAD when no SurfaceAppearance can be shown (e.g. Material Neon)
	-- v2.7.2: an EXTRA fade, EmissiveStrength x (1 - the part's Transparency) every shown frame. Default false: the
	-- engine already fades the emissive with Transparency (verified in Studio 2026-12-10: about 1 - T), so true
	-- fades twice (about (1 - T)^2), for a layer that must die out faster than its body
	glowFade: boolean?,
}

-- The tracks of one driven bone of a skinned template (key times as the layer's other tracks). Each frame the kit
-- writes Bone.Transform = translation(Offset) x CFrame.Angles(rad(Rotate.X), rad(Rotate.Y), rad(Rotate.Z)), in the
-- bone's own frame. There is no Scale: a Transform is a CFrame (rotation and translation); stretch a span by moving
-- its bones apart with Offset.
export type BoneKeys = {
	Rotate: any?, -- Vector3, degrees
	Offset: any?, -- Vector3, studs
}

export type MeshOpts = {
	-- "contact" (default: ctx.contact + ctx.d) | "ball" (ctx.pathAt(e) + the path's tangent) | v2.11: "character"
	-- (the touching player's root at the contact, level: X right, Y world up, Z the shot's flat direction) | "floor"
	-- (the floor under the player, else under the contact, at opts.floorY of FxKit.new: the same level frame; the
	-- layer's +Z is world UP unless `axis` says otherwise, so a ring or a disc lies flat)
	anchor: string?,
	pivot: string?, -- "base" (default: the mesh's -Z face sits on the anchor) | "centre"
	startE: number?, -- visible from this e (default 0) ...
	endE: number?, -- ... to this one (default: to the play's end). Outside: Transparency 1, parked
	texture: string?, -- a content id from kit.tex(key) ("" / nil: untextured, tinted by Color alone): TextureID
	surface: SurfaceOpts?, -- a SurfaceAppearance on the MeshPart (overrides `texture`, as in the engine)
	bones: { [string]: BoneKeys }?, -- bone name -> its tracks (a skinned template only)
	keys: MeshKeys?, -- key times are `e` (seconds since the contact)
	-- v2.11: the layer's own +Z (its spin axis): { x, y, z } or a Vector3 in the anchor's frame, or in world axes with
	-- axisFrame = "world". The anchor's frame: "contact" / "ball": X right, Y up, Z ALONG the shot (it tips with a
	-- steep shot); v2.11.2 "character" / "floor": UPRIGHT whatever the shot: Y = world up, Z = the shot's FLAT
	-- direction, X = right, so { 0, 1, 0 } is world up even on a receive that flies straight up. Default: the
	-- anchor's own +Z (along the shot; "character": the flat shot; "floor": world up). A tilt only when the owner
	-- asked for one (SKILL.md 2.10)
	axis: any?,
	axisFrame: string?, -- "anchor" (default) | "world"
	orbit: OrbitOpts?, -- v2.11: go round the axis (with keys.Orbit / keys.Radius)
	maxSize: number?, -- v2.11: the largest side, in character heights (ctx.characterHeight); Size is scaled down to fit
	look: string?, -- v2.11: "light": read as light, not as a shaded solid (LIGHT below)
	-- v2.11.3: { x, y, z } or a Vector3, studs in the mesh's local space at the layer's props Size (scaled with the
	-- Size track): the point placed on the anchor and turned about (Spin, Orbit, axis) instead of the box centre.
	-- An open arc: the Blender report's arc_centre. Default nil = the box centre (unchanged)
	pivotOffset: any?,
}

export type WakeOpts = {
	count: number, -- meshes made at build (the Look's N): the wake never makes one later
	spacing: number, -- studs of path between two meshes
	first: number?, -- studs of path to the first one (default: `spacing`)
	life: number, -- s each one lives after its own spawn: they die in spawn order, contact outward
	startE: number?, -- the distance is measured from ctx.pathAt(startE) (default 0) ...
	endE: number?, -- ... and nothing spawns after this e (default: no end)
	pivot: string?,
	texture: string?,
	surface: SurfaceOpts?,
	bones: { [string]: BoneKeys }?,
	keys: MeshKeys?, -- key times are the mesh's AGE (e - its spawnE)
	maxSize: number?, -- v2.11: as kit.mesh's
	look: string?, -- v2.11: as kit.mesh's
}

-- v2.11: a screen tint (kit.tint): the tracks the kit samples at e (key times are e). A track that is not given is
-- the layer's `props` constant (the engine's default: no change to the picture).
export type TintKeys = {
	TintColor: any?, -- Color3: multiplies the picture (white = none)
	Saturation: any?, -- number, -1 .. 1 (0 = none; the game's own grade adds up with it)
	Brightness: any?, -- number (0 = none)
	Contrast: any?, -- number (0 = none)
}

export type TintOpts = {
	startE: number?, -- shown from this e (default 0) ...
	endE: number?, -- ... to this one (default: the play's end); outside it is disabled and off the DataModel
	keys: TintKeys?,
}

-- v2.9.1: a Highlight layer (kit.highlight): the tracks the kit samples at e (key times are e). A track that is not
-- given is the layer's `props` constant.
export type HighlightKeys = {
	FillColor: any?, -- Color3
	FillTransparency: any?, -- number, 0 = a solid silhouette
	OutlineColor: any?, -- Color3
	OutlineTransparency: any?, -- number
}

export type HighlightOpts = {
	target: Instance?, -- what it adorns (default: ctx.target, else ctx.character); none: the layer is not drawn
	startE: number?, -- drawn from this e (default 0) ...
	endE: number?, -- ... to this one (default: to the play's end); outside it is disabled and off the DataModel
	keys: HighlightKeys?,
}

-- v2.12 (all opt-in): the pro helpers. A SPIN GROUP is an invisible anchored Part the kit turns about an axis,
-- strictly from e; what is made THROUGH it rides it (the "Spin Model" of the pro kits). SPIN GROUPS below.
export type SpinKeys = {
	Spin: any?, -- number, degrees turned about the axis at e (replaces tps / ease)
	Rise: any?, -- number, studs climbed along the axis at e (replaces rise)
	Scale: any?, -- number, the scale of the children's places at e (replaces scale0 / scale1)
}

export type SpinOpts = {
	-- where it stands: "character" (default: the player's root, UPRIGHT; no character: the contact) | "floor" (under
	-- the player at opts.floorY: the feet) | "contact" | "ball" (its origin follows ctx.pathAt(e), upright)
	follow: string?,
	anchor: string?, -- the same thing under kit.mesh's name (`follow` wins)
	offset: any?, -- { x, y, z } or a Vector3, studs in that frame (X right, Y up, Z forward)
	axis: any?, -- { x, y, z } or a Vector3 in that frame (axisFrame = "world": world axes). Default { 0, 1, 0 }: up
	axisFrame: string?, -- "anchor" (default) | "world"
	tps: number?, -- turns per second; positive = counter-clockwise seen from the axis's tip (default 0)
	phase: number?, -- degrees at the start (default 0)
	startE: number?, -- it starts to turn / rise / scale at this e (default 0)
	duration: number?, -- s the speed curve and the scale run over (default: to the Look's N.Done)
	-- the speed curve: the turn goes 0 -> tps x duration turns over `duration`, shaped by this ease ("outCubic": fast
	-- at first, at rest at the end). nil: a steady tps for as long as the play lasts
	ease: string?,
	rise: any?, -- studs per second along the axis (a number), or a track of studs (FxKit.keys / a list of keys)
	scale0: number?, -- the children's places x this at startE (default 1) ...
	scale1: number?, -- ... to this at startE + duration (default scale0), eased by `scaleEase` (default "outCubic")
	scaleEase: string?,
	keys: SpinKeys?, -- tracks over e instead of the numbers above
}

-- What kit.spinGroup returns. Its methods are the kit's own makers with the same arguments, but `at` / `cf` are in
-- the GROUP's frame (X right, Y the axis, Z forward at angle 0), and what they make turns, rises and scales with it.
export type SpinGroup = {
	name: string,
	part: Part, -- the invisible carrier (anchored, no collisions, no shadow)
	-- `volume` ({ x, y, z } or a Vector3, studs): the emitter sits on its own invisible Part of that size instead of
	-- a point, so Shape (Cylinder, Sphere, Box, Disc) has a volume to fill: the engine gives a shape to an emitter on
	-- a Part only, an emitter on an Attachment emits from one point
	emitter: (
		self: SpinGroup,
		name: string,
		props: Props,
		at: CFrame?,
		tags: Tags?,
		volume: any?
	) -> (ParticleEmitter, Attachment),
	beam: (
		self: SpinGroup,
		name: string,
		props: Props,
		a0: Attachment?,
		a1: Attachment?,
		tags: Tags?
	) -> (Beam, Attachment, Attachment),
	mesh: (
		self: SpinGroup,
		name: string,
		key: string,
		props: Props,
		opts: MeshOpts?,
		tags: Tags?
	) -> BasePart?,
	attachment: (self: SpinGroup, name: string, cf: CFrame?) -> Attachment,
	helixArc: (self: SpinGroup, name: string, opts: HelixOpts?) -> HelixArc,
	cframe: (self: SpinGroup) -> CFrame, -- its frame at the last evaluated e
	angle: (self: SpinGroup) -> number, -- degrees turned at the last evaluated e
}

-- One layer of a helix arc / a beam trio: `width` (x the band's width) and `repeats` (helix: texture repeats along
-- the whole arc), plus any Beam property of the kit's list (Color: a Color3, { r, g, b } in 0..255 or a
-- ColorSequence; Transparency: one number, the layer's own see-through; Brightness, LightEmission, Texture,
-- TextureSpeed, ZOffset, FaceCamera, Segments ...).
export type BandLayer = { [string]: any }

export type HelixOpts = {
	group: SpinGroup?, -- ride this spin group (then follow / anchor do not apply)
	follow: string?, -- "character" (default) | "floor" | "contact": the frame it stands in (X right, Y up, Z forward)
	anchor: string?, -- the same (`follow` wins)
	offset: any?, -- { x, y, z } or a Vector3, studs in that frame: the helix's foot
	tilt: number?, -- degrees the helix's axis leans from the frame's up (the plane tilt; default 0) ...
	tiltDir: number?, -- ... about the level line at this azimuth, degrees (default 0)
	turns: number?, -- the arc's length in turns: 0.5 = half a turn (default 0.5)
	phase: number?, -- degrees round the axis where it starts (default 0: the frame's +X)
	dir: number?, -- 1 (default: counter-clockwise seen from the axis's tip, a spin group's positive sense) | -1
	-- studs, or { heights = n } (x the character's height, as opts.maxSize measures it)
	radius: any?, -- both ends (default 3)
	radius0: any?, -- at the tail (the start)
	radius1: any?, -- at the head (the end)
	height: any?, -- both ends, along the axis from the frame's origin (default 0)
	height0: any?,
	height1: any?,
	segments: number?, -- Beams along the arc (default 11 per turn, 22 for 2 turns, at least 2)
	width: any?, -- the BAND's width at its widest, studs or { heights = n } (default 1)
	taper0: number?, -- the width at the tail end, x width (default 0.3) ...
	taper1: number?, -- ... and at the head end (default 0.3) ...
	taperSpan: number?, -- ... each reached over this share of the arc (default 0.35)
	fade: any?, -- the share of the arc that fades out at each end: a number or { tail, head } (default 0.2)
	faceCamera: boolean?, -- default TRUE: a band keeps its width from any angle. false: a flat sheet ribbon
	color: any?, -- the element's hue: a Color3 or { r, g, b } in 0..255 (default white)
	layers: { string }?, -- which of "glow", "core", "ink" are made (default all three; drawn in that order)
	glow: BandLayer?,
	core: BandLayer?,
	ink: BandLayer?,
	props: Props?, -- Beam properties for every layer (a layer's own table wins)
	-- the head runs along the arc (a reveal): seconds from startE (a number), { t0, t1, ease? }, or a track 0..1
	grow: any?,
	erode: any?, -- the tail chases it, the same forms (default: never)
	edge: number?, -- the soft front of grow / erode, a share of the arc (default 0.08)
	startE: number?, -- drawn from this e (default 0) ...
	endE: number?, -- ... to this one (default: the play's end)
	zOffset: number?, -- the glow layer's ZOffset; core and ink sit 0.05 and 0.1 in front of it (default 0)
}

export type HelixArc = {
	name: string,
	segments: number,
	nodes: { Attachment }, -- segments + 1, tail first
	beams: { [string]: { Beam } }, -- layer -> its Beams, tail first
}

export type TrioOpts = {
	width: any?, -- the BAND's width at Attachment0, studs or { heights = n } (default 1) ...
	width1: any?, -- ... and at Attachment1 (default: width)
	curve0: number?, -- CurveSize0, studs along Attachment0's +X (default 0)
	curve1: number?, -- CurveSize1, studs against Attachment1's +X (default 0)
	segments: number?, -- Beam.Segments (default 16)
	fade: number?, -- the share of the curve that fades out at each end (default 0: none)
	faceCamera: boolean?, -- default TRUE
	color: any?, -- a Color3 or { r, g, b } in 0..255 (default white)
	layers: { string }?, -- which of "outer", "core", "ink" are made (default all three; drawn in that order)
	outer: BandLayer?,
	core: BandLayer?,
	ink: BandLayer?,
	props: Props?,
	zOffset: number?,
}

export type BeamTrio = {
	name: string,
	outer: Beam?,
	core: Beam?,
	ink: Beam?,
	beams: { Beam }, -- drawn order: outer, core, ink
}

export type FeedOpts = {
	count: number?, -- particles at `at` (default 0)
	rate: number?, -- then this many per second ... (default 0)
	duration: number?, -- ... for this long, s (default 0)
	at: number?, -- e of the first emit (default 0)
}

-- v2.13 (all opt-in): ALIVE SURFACES. What the two owner-supplied answer keys (a sun, a crescent slash) do, as a few
-- lines of a Look: kit.crossfade (a stack of long-lived, nearly static sprites that cross-fade), kit.warp (the
-- ParticleEmitter Warp / Detail properties behind a capability check, with a fallback) and kit.beamSmear (layered
-- straight Beams whose textures slide at different speeds). ALIVE SURFACES below; references/net-fxkit.md 9f.

-- What this client's engine can do (kit.caps()). Probed once, on a scratch ParticleEmitter, in a pcall.
export type Caps = {
	warp: boolean, -- every Warp* property can be read and written
	detail: boolean, -- every Detail* property can be read and written
	erosion: boolean, -- AlphaErosion can be read and written
	content: boolean, -- a Content value can be made from an id (Content.fromUri): Warp / Detail textures need it
}

-- What is drawn where Warp / Detail are not there. "default" (or nil): the kit's own (a slow turn of RotSpeed +-6
-- degrees a second when the Look gave the sprite none, and 1.5x the copies in a kit.crossfade layer); false / "none":
-- nothing in their place; a table: your own.
export type WarpFallback = {
	rotSpeed: any?, -- degrees a second: a number r (the range -r .. r), or { lo, hi }; 0 = no turn (a directional shape)
	copies: number?, -- x the copies of a kit.crossfade layer, 1 or more (kit.warp returns it for a Look's own feed)
	props: Props?, -- ParticleEmitter properties written on top (a rougher texture, a flipbook ...)
}

-- A value over a particle's life is a number, a NumberSequence, or a list of { t, v } pairs; a range is a number, a
-- NumberRange or { lo, hi } (its midpoint when deterministic).
export type WarpSpec = {
	texture: string?, -- the distortion map: a content id (kit.tex("key")) -> WarpContent
	strength: any?, -- BaseWarpStrength: how far the map pushes the picture (0.3 a clean layer .. 3 a torn one)
	size: any?, -- WarpSize: the map's scale on the sprite
	squash: any?, -- WarpSquash
	rotation: any?, -- WarpRotation, degrees (a range)
	rotSpeed: any?, -- WarpRotSpeed, degrees a second (a range)
	scrollX: any?, -- WarpScrollSpeedX: the map slides along the sprite's X ...
	scrollY: any?, -- ... and Y (WarpScrollSpeedY)
	fallback: any?, -- a WarpFallback, "default", or false
}

export type DetailSpec = {
	texture: string?, -- the detail map: a content id (kit.tex("key")) -> DetailContent
	size: any?, -- DetailSize
	squash: any?, -- DetailSquash
	warp: any?, -- DetailWarpStrength: how much the warp map bends the detail too
	rotation: any?, -- DetailRotation, degrees (a range)
	rotSpeed: any?, -- DetailRotSpeed, degrees a second (a range)
	scrollX: any?, -- DetailScrollSpeedX
	scrollY: any?, -- DetailScrollSpeedY: streaks running through the body
	fallback: any?,
}

export type WarpOpts = {
	warp: any?, -- a WarpSpec (false: none)
	detail: any?, -- a DetailSpec (false: none)
	erosion: any?, -- AlphaErosion over the particle's life (skipped where the engine has none; no fallback needed)
	fallback: any?, -- one fallback for the emitter (else warp.fallback, else detail.fallback, else "default")
}

-- What kit.warp returns, and what a kit.crossfade layer carries as `warp`.
export type WarpReport = {
	asked: { string }, -- "warp" / "detail" / "erosion", as asked
	-- "applied", "applied (refused: <props>)", "warp unsupported -> fallback", "... -> none", "erosion unsupported ->
	-- skipped", "off" (nothing asked): the snapshot row's warp.state
	state: string,
	supported: boolean, -- EVERYTHING asked for was written
	warp: string, -- "applied" | "fallback" | "off"
	detail: string,
	erosion: string, -- "applied" | "skipped" | "off"
	fallback: string, -- "" (not needed) | "default" | "custom" | "none"
	copies: number, -- the fallback's copies multiplier (1 when applied): scale your own feed by it
	rotSpeed: number, -- the fallback's turn AS WRITTEN, degrees a second (0: none written; 0 when deterministic)
	vals: { [string]: string }, -- the properties written (the snapshot's, as JSON text)
	refused: { string }, -- options of an applied part whose write the engine refused (then supported is false)
}

-- One layer of a kit.crossfade stack: its role's preset, then these, then any ParticleEmitter property of the kit's
-- list (Brightness, LightEmission, ZOffset, Squash, Acceleration ...).
export type CrossfadeLayer = { [string]: any }
--   role      "front" (the bright clean layer, nearest) | "glow" (its additive twin, LightEmission 1) | "back"
--             (a darker tint of the same hue, low Brightness, behind)
--   name      its suffix (default "Front" / "Glow" / "Back", "Back2" ...): the emitter is <stack name><suffix>
--   texture   a content id (kit.tex("key")); default: the stack's `textures` in turn, else `texture`
--   scale     x the stack's size        grow      x its size at the end of a copy's life
--   copies    alive at a time           prefill   emitted at startE          lifetime  s, or { lo, hi }
--   tint      its colour outright (a Color3, { r, g, b } or a ColorSequence); else the hue x `dark` (0..1)
--   alpha     Transparency where a copy is fully shown    fadeIn / fadeOut    shares of its life
--   rotation / rotSpeed / zOffset / warp / detail / erosion / fallback / flash: as the stack's

export type CrossfadeOpts = {
	group: SpinGroup?, -- ride this spin group (LockedToPart; then follow / at do not apply)
	follow: string?, -- "character" (default) | "floor" | "contact" | "ball" (at e = 0): the frame it stands in
	anchor: string?, -- the same (`follow` wins)
	at: CFrame?, -- a world frame outright (wins over follow)
	offset: any?, -- { x, y, z } or a Vector3, studs in that frame
	texture: string?, -- a content id (kit.tex("key")) for every layer ...
	textures: { string }?, -- ... or several, taken in turn by the layers (back to front)
	size: any?, -- a copy's ParticleEmitter Size, studs or { heights = n } (default 4)
	grow: number?, -- x its size at the end of its life (default 1; about 1.8 = a slow swell)
	lifetime: any?, -- s, or { lo, hi } (default 2)
	copies: number?, -- copies alive per layer once it runs (default 6): Rate x Lifetime, fed by the kit
	prefill: number?, -- copies emitted at startE so the surface is there at once (default half of `copies`)
	facing: string?, -- "camera" (default: FacingCamera) | "flat" (VelocityPerpendicular: a sheet facing `normal`)
	normal: any?, -- flat: the way the sheet faces, { x, y, z } or a Vector3 in the frame (default up)
	lift: number?, -- flat: studs between two layers along the normal (default 0: ZOffset alone orders them)
	rotation: any?, -- degrees: "random" (default: -180 .. 180, seeded), a number, or { lo, hi }
	rotSpeed: any?, -- degrees a second: a number or { lo, hi } (default 0: the cross-fade is the motion)
	speed: number?, -- studs a second (default 0.001: nearly static; flat needs a direction, so never 0)
	fadeIn: number?, -- the share of its life a copy fades in over (default 0.25) ...
	fadeOut: number?, -- ... and out over (default 0.35)
	alpha: number?, -- Transparency where a copy is fully shown (default: the role's)
	color: any?, -- the ONE hue: a Color3 or { r, g, b } in 0..255 (default white)
	layers: { any }?, -- roles or CrossfadeLayer tables (default { "back", "glow", "front" }); drawn back, glow, front
	zOffset: number?, -- the back-most layer's ZOffset (default 0) ...
	zStep: number?, -- ... and the step to the next one, front nearest (default 0.05)
	locked: boolean?, -- LockedToPart (default: true in a spin group, the engine's false otherwise)
	startE: number?, -- fed from this e (default 0) ...
	duration: number?, -- ... for this long (default: so the last copy has died by endE)
	endE: number?, -- default: the Look's N.Done
	warp: any?, -- a WarpSpec for every layer that has none of its own (a layer's `warp = false`: none)
	detail: any?,
	erosion: any?,
	fallback: any?,
	flash: boolean?, -- every layer is tagged a flash
	props: Props?, -- ParticleEmitter properties for every layer (a layer's own win)
}

export type CrossfadeLayerInfo = {
	name: string,
	role: string,
	emitter: ParticleEmitter,
	attachment: Attachment,
	copies: number, -- alive at a time (the fallback's multiplier included)
	rate: number, -- copies / the mean lifetime, a second
	total: number, -- particles it is fed over the play
	zOffset: number,
	warp: WarpReport?,
}

export type Crossfade = {
	name: string,
	layers: { CrossfadeLayerInfo }, -- drawn order: back, glow, front
	emitters: { ParticleEmitter },
	front: ParticleEmitter?, -- the first layer of each role
	glow: ParticleEmitter?,
	back: ParticleEmitter?,
	copies: number, -- alive at a time, all layers
	total: number, -- particles fed over the play, all layers
}

-- One layer of a kit.beamSmear: `role` ("dim" | "bright" | "glow"), `width` (x the smear's), `speed` (TextureSpeed),
-- `length` (TextureLength, studs), `texture`, `window`, `alpha`, `flash`, plus any Beam property of the kit's list.
export type SmearLayer = { [string]: any }

export type SmearOpts = {
	layers: any?, -- how many (default 5: dim, bright, dim, bright, glow), or a list of roles / SmearLayer tables
	width: any?, -- Width0 (at a0), studs or { heights = n } (default 1) ...
	width1: any?, -- ... and Width1 (at a1; default: width)
	color: any?, -- the hue: a Color3 or { r, g, b } in 0..255 (default white)
	dark: any?, -- the colour it runs to at a1 (default 0.3 x the hue): light -> hue -> dark along the Beam
	speed: any?, -- TextureSpeed over the layers: a number, or { lo, hi } (default 0.2 .. 1: every layer its own)
	length: any?, -- TextureLength over the layers, studs: a number or { lo, hi } (default 0.7 .. 2.5 x the width)
	texture: string?, -- a content id (kit.tex("key")) for every layer ...
	textures: { string }?, -- ... or several, taken in turn
	window: { number }?, -- { a, b, c, d } along the Beam: clear to a, shown from b to c, clear from d (default 0, 0.13, 0.42, 1)
	alpha: number?, -- Transparency inside the window (default: the role's)
	zOffset: number?, -- the first layer's ZOffset (default 0) ...
	zStep: number?, -- ... and the step to the next (default 0.02)
	faceCamera: boolean?, -- default FALSE: a flat sheet between the two attachments
	segments: number?, -- Beam.Segments (default 10)
	flash: boolean?,
	props: Props?, -- Beam properties for every layer (a layer's own win)
}

export type BeamSmear = {
	name: string,
	beams: { Beam }, -- drawn order, back to front
	layers: number,
}

export type Opts = {
	parent: Instance?, -- where the kit's holder goes (default: Workspace)
	textures: { [string]: string }?, -- key -> content id ("" = not uploaded). The game: its Config ids
	texturePath: string?, -- lab: a format for keys not in `textures`, e.g. "rbxasset://textures/netlookdev/%s.png"
	meshTemplates: Instance?, -- its children that are MeshParts, named by mesh key: cloned per layer (first choice)
	meshes: { [string]: string }?, -- mesh key -> content id ("" = not uploaded: that layer is skipped), like `textures`
	meshPath: string?, -- lab: a format for keys not in `meshes`, e.g. "rbxasset://meshes/netlookdev/%s.mesh"
	meshSizes: { [string]: Vector3 }?, -- SpecialMesh fallback: a file's own box in studs when it is not 1 x 1 x 1
	createMeshPart: ((id: string) -> MeshPart)?, -- default: AssetService:CreateMeshPartAsync (Init only; may yield)
	createSurface: ((maps: { [string]: string }) -> SurfaceAppearance)?, -- default: CreateSurfaceAppearanceAsync
	warn: ((message: string) -> ())?, -- default: warn. Each fallback is said once
	viewer: ((own: boolean) -> ViewerIn)?, -- the player's opt-outs, read at each play (default: everything on)
	flashGate: (() -> boolean)?, -- the global flash limiter, asked once per play (default: always yes)
	onFallback: ((look: Look, args: PlayArgs, reason: string) -> ())?, -- plays the Look's named fallback
	deterministic: boolean?, -- Config.Anim.Fx.Deterministic
	watchWorkspace: boolean?, -- honour Workspace.NetFxDeterministic (default true; the game passes IsStudio())
	now: (() -> number)?, -- the real clock (default os.clock)
	camera: (() -> CFrame)?, -- default: Workspace.CurrentCamera.CFrame
	emit: ((emitter: ParticleEmitter, count: number) -> ())?, -- default: emitter:Emit(count)
	record: boolean?, -- keep the per-emit log for snapshot() (default true; the game passes IsStudio())
	-- v2.7: is this Studio? (default: RunService:IsStudio(); true when it cannot be asked, e.g. under Lune). Outside
	-- Studio a local look-dev file (texturePath / meshPath "rbxasset://...", a "/netlookdev/" id) is ignored, said once
	studio: boolean?,
	-- v2.11: the floor's height for anchor = "floor" (default 0: NET's court floor)
	floorY: number?,
	-- v2.11: a character's height in studs when it cannot be measured (default 5); opts.maxSize is in these
	characterHeight: number?,
	-- v2.11: where kit.tint's ColorCorrectionEffect goes while shown (default: Lighting). v2.11.1: the kit runs on
	-- the client, so either way only this client sees it; Roblox documents that an effect under the Camera shows for
	-- that player only while one placed in Lighting by the place / the server shows for everyone, so the GAME passes
	-- workspace.CurrentCamera here (it also keeps the tint apart from the place's own Lighting effects).
	tintParent: Instance?,
	-- v2.11: kit.preload's engine call (default ContentProvider:PreloadAsync; tests replace it). It may yield
	preload: ((list: { Instance }, done: (id: string, status: any) -> ()) -> ())?,
	-- v2.13: overrides kit.caps()'s probe, per field (tests; or the game holding the fallback until the Warp / Detail
	-- beta is seen to render on a live client: caps = { warp = false, detail = false })
	caps: { warp: boolean?, detail: boolean?, erosion: boolean? }?,
	content: ((uri: string) -> any)?, -- v2.13: default Content.fromUri, when the Content global exists
	-- v2.13: one Warp / Detail property write (default: a pcall'd assignment; tests replace it). true = written
	warpWrite: ((emitter: ParticleEmitter, prop: string, value: any) -> boolean)?,
	clear: ((emitter: ParticleEmitter) -> ())?, -- v2.13: default emitter:Clear() (a crossfade layer, when its play ends)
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
	mesh: (name: string, key: string, props: Props, opts: MeshOpts?, tags: Tags?) -> BasePart?,
	anchorFrame: (anchor: string) -> CFrame, -- v2.11.2: "contact" | "character" | "floor" (X right, Y up, Z forward)
	wake: (name: string, key: string, props: Props, opts: WakeOpts, tags: Tags?) -> number,
	meshSource: (key: string) -> string, -- "template" | "created" | "special" | "none" (no template and no id)
	keys: (list: { Key }, as: string?) -> Track,
	sample: (track: Track, t: number) -> any,
	basis: (direction: Vector3, position: Vector3?) -> CFrame,
	light: (name: string, props: Props, at: CFrame?, tags: Tags?) -> (Light, Attachment),
	highlight: (name: string, props: Props, opts: HighlightOpts?, tags: Tags?) -> Highlight,
	tint: (name: string, props: Props, opts: TintOpts?, tags: Tags?) -> ColorCorrectionEffect,
	-- v2.12: the pro helpers (SPIN GROUPS, HELIX ARCS)
	spinGroup: (name: string, opts: SpinOpts?) -> SpinGroup,
	helixArc: (name: string, opts: HelixOpts?) -> HelixArc,
	beamTrio: (name: string, a0: Attachment, a1: Attachment, opts: TrioOpts?) -> BeamTrio,
	feed: (emitter: ParticleEmitter, opts: FeedOpts?) -> number,
	-- v2.13: alive surfaces (ALIVE SURFACES, CAPS / WARP)
	crossfade: (name: string, opts: CrossfadeOpts?) -> Crossfade,
	warp: (emitter: ParticleEmitter, opts: WarpOpts) -> WarpReport,
	beamSmear: (name: string, a0: Attachment, a1: Attachment, opts: SmearOpts?) -> BeamSmear,
	caps: () -> Caps,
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
	preload: (looks: any?) -> { [string]: any },
	snapshot: () -> string,
	deterministic: () -> boolean,
	stats: () -> { created: number, live: number, pooled: number },
}

-- Where a mesh key's geometry comes from, decided once (MESHES: the template chain).
type MeshSource = {
	source: string, -- "template" | "created" | "special"
	template: MeshPart?, -- what a layer clones (nil: the SpecialMesh fallback)
	id: string, -- the content id (the SpecialMesh fallback wears it)
	base: Props, -- what a layer's part is when the Look does not say (MESH_PART; Size = the template's)
	meshSize: Vector3?, -- v2.7: the template's MeshPart.MeshSize (the imported file's own box), when it can be read
}

-- The state of one mesh layer (a MeshPart clone, or a Part + its SpecialMesh). Made once per pooled record, rewritten
-- on every acquire.
type MeshState = {
	part: BasePart,
	sm: SpecialMesh?, -- the fallback only
	source: string, -- its MeshSource's
	key: string,
	anchor: string, -- "contact" | "ball"
	base: boolean, -- pivot at the base (false: at the centre)
	wake: boolean,
	startE: number,
	endE: number,
	life: number, -- wake: s after spawnE
	spawnE: number, -- wake: the e the ball passed this mesh's distance (math.huge: not yet)
	liveE: number, -- wake: the scan step that recorded it (visible from there: the same on every route to an e)
	pos: Vector3, -- contact / a spawned wake mesh: the anchor point and its basis
	r: Vector3,
	u: Vector3,
	f: Vector3,
	native: Vector3, -- the mesh file's own bounding box (studs)
	size0: Vector3, -- the constants of the tracks that are not given; with `home`, the parked state
	color0: Color3,
	alpha0: number,
	home: CFrame,
	size: Track?,
	alpha: Track?,
	color: Track?,
	spin: Track?,
	offset: Track?,
	shown: boolean, -- drawn on the last evaluation (false: parked)
	scan: WakeScan?, -- on a wake's first mesh: the wake's distance scan
	-- the SurfaceAppearance (a MeshPart only)
	sa: SurfaceAppearance?, -- the one under the part on this play (nil: none)
	saSource: string, -- "template" | "created" | "none"
	saOwn: SurfaceAppearance?, -- the one this clone got from its template
	saMade: { [string]: SurfaceAppearance }, -- this record's clone per set of maps
	saAll: { SurfaceAppearance }, -- every one this record owns (at most one is parented)
	surfColor0: Color3, -- the constants of the surface tracks that are not given
	surfGlow0: number,
	surfTint0: Color3,
	surfColor: Track?,
	surfGlow: Track?,
	surfTint: Track?,
	glowFade: boolean, -- v2.7.2: EmissiveStrength x (1 - Transparency) while shown, only when surface.glowFade == true
	surfaceAsked: boolean, -- v2.7: the Look asked for a surface (none shown = its fallback: the row says so)
	meshSize: Vector3?, -- v2.7: its MeshSource's (recorded in the snapshot row)
	-- the bones (a skinned template only)
	bones: { Bone }, -- every Bone of this clone: all are reset on acquire
	boneOf: { [string]: Bone },
	driven: number, -- how many are driven on this play: the four arrays below, 1 .. driven
	boneName: { string },
	boneInst: { Bone },
	boneRot: { [number]: Track? }, -- nil: that bone has no Rotate track
	boneOff: { [number]: Track? },
	bonesMissing: { string }, -- asked for by the Look, not in this mesh
	-- v2.11 (opt-in; every one off on acquire)
	axisOn: boolean, -- opts.axis given: the layer turns about it (a "ball" layer re-reads it every frame)
	axLocal: Vector3, -- the axis in the anchor's frame (axWorld: in world axes)
	axWorld: boolean,
	orbitOn: boolean, -- opts.orbit / keys.Orbit / keys.Radius: the layer goes round its axis
	orbitFace: number, -- 1 "out", 2 "axis", 3 "along"
	orbitR0: number, -- the radius when keys.Radius is not given
	orbitPhase: number, -- degrees
	orbitT: Track?,
	radiusT: Track?,
	orbitNow: number, -- the angle and radius of the last evaluation (the snapshot's)
	radiusNow: number,
	maxDim: number, -- the largest side allowed, studs (math.huge: no guard)
	maxK: number, -- opts.maxSize (character heights)
	charH: number, -- the height it was measured against
	charHFrom: string, -- "character" | "default" | "opts"
	clampNow: number, -- the scale the guard applied on the last evaluation (1 = none)
	pivotOn: boolean, -- v2.11.3: opts.pivotOffset given
	pivotOff: Vector3, -- its value (studs, mesh-local, at size0)
	pivotNow: Vector3, -- scaled with the last evaluation's Size (the snapshot's)
	lightOn: boolean, -- opts.look == "light"
	lightRoute: string, -- "surface" | "neon"
	lightRough: string, -- the shown SurfaceAppearance's RoughnessMap: "set" | "missing" | "unknown" | "none"
	lightMetal: string,
	group: SpinState?, -- v2.12: made through a spin group: moved with it (nil on acquire)
}

-- A wake's distance scan along ctx.pathAt, on a fixed time grid (WAKE_STEP). It only ever moves forward and what it
-- recorded stays, so a backward jump of `e` reads the same spawn times.
type WakeScan = {
	recs: { Rec },
	count: number,
	spacing: number,
	startE: number,
	endE: number,
	k: number, -- grid steps scanned
	dist: number, -- studs of path so far
	need: number, -- the distance of mesh `next`
	next: number,
	started: boolean,
	pos: Vector3,
	tan: Vector3, -- the last valid tangent
}

-- v2.9.1: the state of one Highlight layer, rewritten on every acquire.
type HighlightState = {
	target: Instance?,
	startE: number,
	endE: number,
	fill0: Color3, -- the constants of the tracks that are not given
	fillA0: number,
	line0: Color3,
	lineA0: number,
	fill: Track?,
	fillA: Track?,
	line: Track?,
	lineA: Track?,
	shown: boolean, -- drawn on the last evaluation
}

-- v2.11: the state of one screen tint (kit.tint), rewritten on every acquire.
type TintState = {
	startE: number,
	endE: number,
	tint0: Color3, -- the constants of the tracks that are not given
	sat0: number,
	bright0: number,
	con0: number,
	tint: Track?,
	sat: Track?,
	bright: Track?,
	con: Track?,
	shown: boolean,
}

-- v2.12: the state of one spin group (kit.spinGroup), rewritten on every acquire.
type SpinState = {
	name: string,
	part: Part,
	follow: string,
	ball: boolean, -- follow = "ball": the origin is re-read from ctx.pathAt(e)
	shift: Vector3, -- ball: the offset, in world axes
	base: CFrame, -- its frame at angle 0, no rise: X right, Y the axis, Z forward
	axis: Vector3, -- world
	startE: number,
	tps: number,
	phase: number,
	riseRate: number,
	scale0: number,
	spinT: Track?,
	riseT: Track?,
	scaleT: Track?,
	angleNow: number, -- the last evaluation (the snapshot's, and what its children read)
	riseNow: number,
	scaleNow: number,
	rel: CFrame, -- its frame now x the inverse of `base`: what moves a mesh child
	atts: { Attachment }, -- the children's attachments and their places at scale 1, 1 .. n
	home: { CFrame },
	n: number,
	scaleDone: number, -- the scale `atts` are written at
	vols: { Part }, -- the volume Parts of its emitters and the attachment each one follows, 1 .. nv
	volAtt: { Attachment },
	nv: number,
}

-- v2.12: one layer of a helix arc (kit.helixArc): its Beams, tail first.
type HelixLayer = {
	name: string,
	recs: { Rec },
	alpha0: number, -- the layer's own Transparency where the arc is fully drawn
	reps: number, -- TextureLength per segment (Stretch): a whole number keeps the texture continuous
	continuous: boolean,
}

-- v2.12: the state of one helix arc. Made per play (a build-time table, like a beat).
type HelixState = {
	name: string,
	n: number, -- segments
	layers: { HelixLayer },
	group: SpinState?,
	startE: number,
	endE: number,
	growT: Track?,
	erodeT: Track?,
	edge: number,
	fadeTail: number,
	fadeHead: number,
	curve0: { number }, -- per segment: CurveSize0 / CurveSize1 at scale 1
	curve1: { number },
	turns: number,
	headNow: number, -- the last evaluation
	tailNow: number,
	doneHead: number, -- what the Beams are written at (NaN: not yet)
	doneTail: number,
	doneScale: number,
}

-- v2.12: one fed burst (kit.feed).
type FeedState = {
	emitter: ParticleEmitter,
	count: number,
	rate: number,
	duration: number,
	at: number,
	total: number,
	sent: number,
}

-- v2.13: one layer of a kit.crossfade stack: its feed (FeedState's maths, plus a prefill, a phase and the seeded
-- angles).
type CrossState = {
	stack: string,
	role: string,
	index: number, -- 1 = the back-most layer made
	emitter: ParticleEmitter,
	copies: number,
	rate: number,
	lifeLo: number,
	lifeHi: number,
	prefill: number,
	duration: number,
	at: number,
	phase: number, -- 0 .. 1 of one emit interval: the layers never pulse together
	total: number,
	sent: number,
	rot: { number }?, -- one seeded angle per copy (nil: a fixed rotation, or deterministic)
	rotRange: NumberRange, -- the emitter's own Rotation, put back after a seeded emit
	fadeIn: number,
	fadeOut: number,
	flat: boolean,
}

-- One pooled thing: the instance and what it hangs on. Reused, never reallocated.
type Rec = {
	kind: string, -- "emitter" | "beam" | "part" | "light" | "attachment" | "mesh" | "highlight" | "tint"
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
	pool: string, -- its pool's key (the class; a mesh layer: MESH_POOL, or MESHPART_POOL .. its mesh key)
	mesh: MeshState?, -- kind "mesh" only
	hl: HighlightState?, -- kind "highlight" only
	tn: TintState?, -- kind "tint" only (v2.11)
	-- v2.12 (every one nil on acquire: `hold` clears them)
	spin: SpinState?, -- a spin group's Part
	feed: FeedState?, -- an emitter fed by kit.feed
	hx: HelixState?, -- a helix arc's Beam: its arc, its layer, its segment (1 = the tail)
	hxLayer: HelixLayer?,
	hxI: number?,
	trio: string?, -- a beam trio's Beam: the trio's name and its layer
	trioLayer: string?,
	volOf: string?, -- a volume Part: the emitter it carries (its row names it)
	volPart: Part?, -- an emitter on a volume Part: that Part
	-- v2.13 (nil on acquire, but warpDirty: it says the pooled instance still carries a warp to undo)
	cf: CrossState?, -- an emitter of a kit.crossfade stack
	warp: WarpReport?, -- an emitter that asked for Warp / Detail: what was written, or the fallback
	warpDirty: boolean?,
	smear: string?, -- a kit.beamSmear Beam: the smear's name, its layer, the layer count, its role
	smearI: number?,
	smearN: number?,
	smearRole: string?,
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
	meshes: { Rec }, -- the mesh layers, in declared order: the kit evaluates them every frame
	highlights: { Rec }, -- v2.9.1: the drawn Highlight layers, evaluated every frame like the meshes
	tints: { Rec }, -- v2.11: the drawn screen tints, evaluated every frame
	groups: { Rec }, -- v2.12: the spin groups, evaluated every frame before everything they carry
	helixes: { HelixState }, -- v2.12: the helix arcs
	feeds: { FeedState }, -- v2.12: the fed emitters
	trios: number, -- v2.12: beam trios made (the snapshot's ctx carries the ruler for a play that used a helper)
	crosses: { CrossState }, -- v2.13: the crossfade layers, fed every frame
	smears: number, -- v2.13: beam smears made
	wakes: { WakeScan },
	rng: Random,
	seed: number,
	silent: boolean, -- a prewarm: nothing drawn, nothing emitted
	ended: boolean, -- past its Done, kept only so snapshot() can still read it
	-- v2.11: the character, measured once at the first layer that needs it (pure in e: the contact's moment)
	charRead: boolean,
	charPos: Vector3, -- its root's position (else the contact)
	charFrom: string, -- "root" | "pivot" | "contact"
	charH: number,
	charHFrom: string, -- "character" | "opts" | "default"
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
--   * SpecialMesh.MeshId / TextureId are in the list (the pool rewrites them) but the recorder reports their KEYS.
--   * MeshPart: a Part's list without Shape, plus DoubleSided and TextureID (reported as its key). MeshId / MeshContent
--     are not there: a script cannot write them (a layer's mesh is its template's). Fidelity is fixed at creation.
--   * SurfaceAppearance: the five script-writable properties; its maps are fixed when it is made (MESHES).
--   * Bone: Transform, the one property the kit drives (a Bone's CFrame is its bind pose: the template's).
--   MeshPart, SurfaceAppearance and Bone are read on first use (LAZY), not at Init.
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
	SpecialMesh = { "MeshId", "MeshType", "Offset", "Scale", "TextureId", "VertexColor" }, -- the fallback's (MESHES)
	MeshPart = { -- a mesh layer's (MESHES)
		"Anchored",
		"AudioCanCollide",
		"CanCollide",
		"CanQuery",
		"CanTouch",
		"CastShadow",
		"CollisionGroup",
		"Color",
		"DoubleSided",
		"EnableFluidForces",
		"Locked",
		"Massless",
		"Material",
		"MaterialVariant",
		"Reflectance",
		"Size",
		"CFrame",
		"TextureID",
		"Transparency",
	},
	SurfaceAppearance = { "AlphaMode", "Color", "EmissiveStrength", "EmissiveTint", "ResampleMode" },
	Bone = { "Transform" },
	-- v2.9.1 (kit.highlight): Adornee is the kit's (the layer's target, recorded by name)
	Highlight = {
		"DepthMode",
		"Enabled",
		"FillColor",
		"FillTransparency",
		"OutlineColor",
		"OutlineTransparency",
	},
	-- v2.11 (kit.tint): a screen tint; its parent (Lighting) is the kit's
	ColorCorrectionEffect = { "Brightness", "Contrast", "Enabled", "Saturation", "TintColor" },
}
local LAZY: { [string]: boolean } =
	{ MeshPart = true, SurfaceAppearance = true, Bone = true, Highlight = true, ColorCorrectionEffect = true }

-- A Look may also write these (they are not in the bag because they are another view of a listed property).
local ALIASES: { [string]: { [string]: boolean } } = {
	Part = { Position = true, Orientation = true },
	MeshPart = { Position = true, Orientation = true },
	Attachment = { WorldCFrame = true, WorldPosition = true, Position = true },
}

-- KIT DEFAULTS (v2.11.1): the few properties whose "engine default" is NOT one value. Roblox documents that a
-- ParticleEmitter's LightInfluence is 1 when inserted with Studio's tools and 0 from Instance.new, and Brightness only
-- shows when LightInfluence is below 1 (references/net-web-research.md 1). The kit makes its instances with
-- Instance.new, so an emitter the Look left alone was already 0; these rows make that the KIT's rule for emitters and
-- beams whatever the engine build or the creation route says (a Beam's Instance.new default is not documented). A Look
-- that wants scene light (smoke) says LightInfluence itself. Under Lune (default 0) every snapshot is unchanged.
local KIT_DEFAULTS: { [string]: { [string]: any } } = {
	ParticleEmitter = { LightInfluence = 0 },
	Beam = { LightInfluence = 0 },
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

-- MESHES: the contract (references/net-fxkit.md 9; the engine facts: references/roblox-capabilities.md).
--   * MECHANISM. A mesh layer is a pooled MESHPART: the engine shows BasePart.Material (Neon), DoubleSided, a
--     SurfaceAppearance (emissive mask) and skinned bones on a MeshPart and on nothing else. A script cannot write
--     MeshPart.MeshId, so a layer is a CLONE of its key's template, pooled per (mesh key, layer name). The template
--     of a key is chosen ONCE, in this order:
--       1. "template": the child of opts.meshTemplates named by the key, when it is a MeshPart (the game ships them
--          as a Rojo .rbxm; a skinned mesh keeps its Bones only on this route). Never yields.
--       2. "created": AssetService:CreateMeshPartAsync for the key's id (opts.meshes / opts.meshPath), in a pcall.
--          It YIELDS, so it runs at Init only: in FxKit.new for every id of opts.meshes, in kit.prewarm for a key
--          the Look's build asks for. opts.createMeshPart replaces it (tests).
--       3. "special": a Part with a SpecialMesh (FileMesh) wearing the id, when 1 and 2 are not there or failed. The
--          engine does NOT show Material (no Neon glow), DoubleSided, a SurfaceAppearance or bones on a SpecialMesh:
--          the layer is still placed, sized, tinted and faded. The snapshot row says mesh_source "special" with the
--          warning, and opts.warn (warn) hears it once per key.
--     A key first asked for by a LIVE play (not listed in opts.meshes, never prewarmed) is not created there (a
--     play never yields): it takes route 1 or 3 for that play, and a later kit.prewarm settles it.
--   * THE BAG. On every acquire the kit writes every listed MeshPart property (CLASSES.MeshPart: the Look's value,
--     else MESH_PART, else the engine default; Size: else the template's), TextureID, every listed property of its
--     SurfaceAppearance, and Transform = identity on EVERY Bone of the clone. Nothing of the template's own look
--     (its Material, Color, DoubleSided, TextureID) is kept: the Look says everything, so the three routes agree.
--   * SURFACE. opts.surface asks for a SurfaceAppearance under the MeshPart. With maps (ColorMap, EmissiveMask,
--     NormalMap, RoughnessMap, MetalnessMap: content ids) the kit makes ONE per set of maps with
--     AssetService:CreateSurfaceAppearanceAsync (pcall; yields: in kit.prewarm only) and clones it per pooled
--     layer; with no map it is the template's own child. AlphaMode, Color, EmissiveStrength, EmissiveTint and
--     ResampleMode are written on acquire; Color / EmissiveStrength / EmissiveTint are also tracks. When none can be
--     shown (the "special" route, a failed or not-yet-prewarmed creation, no child on the template) the layer takes
--     surface.fallback's part properties instead (Material Neon is the usual one) and the row says source "none".
--     GLOW FADE (v2.7.2): the engine itself fades a SurfaceAppearance's emissive (and Neon's glow) with the part's
--     Transparency (verified in Studio 2026-12-10: EmissiveStrength 6 keeps about 0.55 of its glow at T 0.5, 0.08 at
--     T 0.9, about 1 - T). So by default the kit writes the track / constant as it is; surface.glowFade = true adds
--     an EXTRA fade (x (1 - Transparency): about (1 - T)^2 on screen). references/roblox-capabilities.md 5 #10.
--   * LOCAL FILES (v2.7). texturePath / meshPath that are "rbxasset://" paths (look-dev files in Studio's content
--     folder) and "/netlookdev/" ids exist only on the look-dev PC: outside Studio (RunService:IsStudio() false,
--     opts.studio) they are ignored and said once, so a key takes its template, else it is missing (no layer).
--   * MESH SIZE (v2.7). The snapshot row records the template's MeshPart.MeshSize (the imported file's own box):
--     net_lint compares its proportions with the mesh manifest (an importer that rescaled or swapped axes).
--   * BONES. opts.bones drives Bones of a skinned template by name: Bone.Transform = Offset then Rotate, both tracks
--     sampled at the layer's time, written every frame it is shown, identity when parked. A name the mesh does not
--     have is listed in the row (bonesMissing) and said once.
--   * ONE AXIS. Every mesh file is authored with its local +Z as the shot axis, centred on its bounding box; the
--     unskinned ones fill a 1 x 1 x 1 stud box. A layer's Size IS its bounding box in studs (MeshPart.Size; on the
--     fallback Scale = Size / the file's box, opts.meshSizes), and pivot "base" puts the mesh's -Z face on the
--     anchor: it grows forward from the hit. Spin turns it around +Z after the basis. A SKINNED mesh is authored at
--     its design size and keeps it (no Size track: its bones do not follow MeshPart.Size).
--   * ONE BASIS (FxKit.basis): forward = direction.Unit; up hint Vector3.yAxis, or Vector3.xAxis when
--     |forward.Y| > UP_SWITCH (a straight-down spike keeps its roll); right = hint x forward, up = forward x right.
--   * TWO ANCHORS. "contact": ctx.contact and ctx.d, fixed for the play. "ball": ctx.pathAt(e) and the path's
--     tangent there (a backward difference; when the ball all but stops, the last valid tangent before e).
--   * PURE IN e. Size, Transparency, Color, Spin, Offset, the surface's three channels and every bone's Rotate /
--     Offset are keyframe tracks sampled at e (a wake mesh: at its age, e - spawnE). Outside its window a mesh is
--     parked: Transparency 1, back in the state it was acquired in (surface constants, bones at identity).
--     Nothing is destroyed, nothing depends on the frames stepped before: e = 0.3, then 0.1, then 0.3 is one state.
--   * WAKES. kit.wake makes `count` meshes at build. The kit walks ctx.pathAt on a fixed grid (WAKE_STEP, never
--     ahead of e) and records a mesh's spawnE, place and tangent when the path's length passes its distance; each
--     then lives `life` s, so they die in spawn order, contact outward. The grid makes the spawn times the same at
--     any frame rate and on any route through e.
local UP_SWITCH = 0.98
local WAKE_STEP = 1 / 240 -- s: the wake scan's grid (a 60 fps frame is 4 steps)
local TANGENT_STEP = 1 / 120 -- s: the backward difference of the "ball" tangent
local TANGENT_BACK = 12 -- steps to look back for a valid tangent before falling back to ctx.d
local MIN_SPEED = 0.25 -- studs/s: below it a path segment has no direction
local MESH_POOL = "Part+SpecialMesh" -- the fallback's pool (a plain kit.part never gets a Part that wears a mesh)
local MESHPART_POOL = "MeshPart:" -- .. the mesh key: a clone can never change its mesh
local SPECIAL_NOTE =
	"drawn as a SpecialMesh: Material (Neon), DoubleSided, SurfaceAppearance and bones do not apply"
local SURFACE_MAPS: { string } = { "ColorMap", "EmissiveMask", "MetalnessMap", "NormalMap", "RoughnessMap" }
local SURFACE_KEYS: { [string]: boolean } = {
	ColorMap = true,
	EmissiveMask = true,
	MetalnessMap = true,
	NormalMap = true,
	RoughnessMap = true,
	AlphaMode = true,
	Color = true,
	EmissiveStrength = true,
	EmissiveTint = true,
	ResampleMode = true,
	fallback = true,
	glowFade = true,
}
local MESH_ONLY: { [string]: boolean } = { DoubleSided = true, TextureID = true } -- MeshPart's; kept out of a Part's bag
local TEXTURE_ONLY: { [string]: boolean } = { TextureID = true } -- written by the kit after the bag (props or opts.texture)
local EASES: { [string]: number } =
	{ linear = 1, outExpo = 2, inQuad = 3, step = 4, outCubic = 5, inOutCubic = 6 }
local EASE_OUT_EXPO, EASE_IN_QUAD, EASE_STEP, EASE_OUT_CUBIC, EASE_IN_OUT_CUBIC = 2, 3, 4, 5, 6
local EXPO = 10 -- outExpo: 1 - 2 ^ (-10 k)

-- What a mesh layer's part is when the Look does not say (the engine's defaults would collide and cast a shadow).
local MESH_PART: { [string]: any } = {
	Anchored = true,
	CanCollide = false,
	CanQuery = false,
	CanTouch = false,
	CastShadow = false,
	Size = Vector3.one,
}

-- v2.11 (all opt-in): the anchors, the orbit faces, the guard's default height and the LIGHT look.
--   * ANCHORS "character" / "floor": the touching player's root (HumanoidRootPart, else the Model's PrimaryPart /
--     pivot; no character: the contact) read ONCE per play, at its first layer that needs it, so a layer stays pure
--     in e (the player's later motion is not followed). The frame is UPRIGHT (level): Z = the shot's flat direction
--     (straight up or down: -Z), Y = world up, X = right, however steep the shot (a receive). "floor" sits at
--     (root.X, opts.floorY or 0, root.Z), its +Z world up. v2.11.2: kit.anchorFrame(anchor) returns that frame
--     (or "contact"'s) as a CFrame for emitters, beams and lights.
--   * AXIS: opts.axis replaces the layer's +Z; the rest of its basis follows the frame's up (a roll that cannot flip),
--     or the frame's forward when the axis is within 11.5 degrees of that up.
--   * ORBIT: the centre goes round the axis at Radius studs and angle phase + Orbit degrees; 0 is the axis basis's
--     +X. Offset and pivot then work in the orbiting frame, Spin last (around its +Z).
--   * PIVOT OFFSET (v2.11.3, opts.pivotOffset): after the basis, Orbit, Offset, the base shift and Spin, the part's
--     centre is moved by -(r x p.X + u x p.Y + f x p.Z), p = pivotOffset x (Size / the layer's props Size, per axis):
--     the mesh-local point p lands where the box centre would have been, and every rotation turns about it. Give it
--     at the layer's props Size (props.Size = the report's design_size_studs: pivotOffset = report.arc_centre).
--   * MAX SIZE: Size x min(1, maxSize x height / its largest side), every frame (the snapshot row says the scale).
--     height = the character's (GetExtentsSize().Y), else opts.characterHeight, else DEFAULT_HEIGHT.
--   * LIGHT (opts.look = "light", references/net-fxkit.md 9c): CastShadow false, Reflectance 0, Transparency at least
--     LIGHT_MIN_ALPHA (a soft blend, never an opaque solid); with a surface its EmissiveStrength defaults to LIGHT_GLOW
--     and its fallback to Neon; without one the Material defaults to Neon. What the kit cannot do: a script cannot set
--     a SurfaceAppearance's maps, and with no RoughnessMap the engine shades it at roughness 0.5 (Roblox staff,
--     DevForum t/2805864): white specular bands in daylight. So the row says whether the shown surface has a
--     RoughnessMap / MetalnessMap, and the kit says once when it has not (net_lab.py meshes surface --roughness).
local ORBIT_FACES: { [string]: number } = { out = 1, axis = 2, along = 3 }
local DEFAULT_HEIGHT = 5 -- studs: a character's height when it cannot be measured (opts.characterHeight)
local LIGHT_GLOW = 2 -- the light look's EmissiveStrength when the Look gives none
local LIGHT_MIN_ALPHA = 0.02 -- the light look's least Transparency (smooth blending, never an opaque solid)

-- v2.13: the ParticleEmitter Warp / Detail properties (a Studio beta when this was written: never in CLASSES, always
-- behind kit.caps()), and how a WarpSpec / DetailSpec option maps onto them ("seq": a NumberSequence, "range": a
-- NumberRange). Names and types as decoded from the owner's crescent answer key.
local WARP_PROPS: { string } = {
	"WarpEnabled",
	"WarpContent",
	"BaseWarpStrength",
	"WarpSize",
	"WarpSquash",
	"WarpRotation",
	"WarpRotSpeed",
	"WarpScrollSpeedX",
	"WarpScrollSpeedY",
}
local DETAIL_PROPS: { string } = {
	"DetailEnabled",
	"DetailContent",
	"DetailSize",
	"DetailSquash",
	"DetailWarpStrength",
	"DetailRotation",
	"DetailRotSpeed",
	"DetailScrollSpeedX",
	"DetailScrollSpeedY",
}
local EROSION_PROPS: { string } = { "AlphaErosion" }
local WARP_MAP: { { string } } = {
	{ "strength", "BaseWarpStrength", "seq" },
	{ "size", "WarpSize", "seq" },
	{ "squash", "WarpSquash", "seq" },
	{ "rotation", "WarpRotation", "range" },
	{ "rotSpeed", "WarpRotSpeed", "range" },
	{ "scrollX", "WarpScrollSpeedX", "seq" },
	{ "scrollY", "WarpScrollSpeedY", "seq" },
}
local DETAIL_MAP: { { string } } = {
	{ "size", "DetailSize", "seq" },
	{ "squash", "DetailSquash", "seq" },
	{ "warp", "DetailWarpStrength", "seq" },
	{ "rotation", "DetailRotation", "range" },
	{ "rotSpeed", "DetailRotSpeed", "range" },
	{ "scrollX", "DetailScrollSpeedX", "seq" },
	{ "scrollY", "DetailScrollSpeedY", "seq" },
}
local WARP_KEYS: { [string]: boolean } = { warp = true, detail = true, erosion = true, fallback = true }
local WARP_FALLBACK_ROT = 6 -- degrees a second, +-: the default fallback's slow turn
local WARP_FALLBACK_COPIES = 1.5 -- x the copies of a kit.crossfade layer: more overlap where nothing slides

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

-- Compile a list of keys { t, v, ease? } into a Track. `as` says what the values are when they are plain N values:
-- "Vector3" takes { x, y, z } or one number (all three axes), "Color3" takes { r, g, b } in 0..255, "number" a number.
-- Without `as` the first key's own type decides (number, Vector3, Color3). Keys must be sorted by t (strictly).
function FxKit.keys(list: { Key }, as: string?): Track
	local n = #list
	if n == 0 then
		error("FxKit.keys: no keys", 2)
	end
	local kind: string = as or typeof(list[1].v)
	if kind ~= "number" and kind ~= "Vector3" and kind ~= "Color3" then
		error(
			`FxKit.keys: values are number, Vector3 or Color3 (got {kind}; plain tables need the 'as' argument)`,
			2
		)
	end
	local track: Track =
		{ kind = kind, n = n, t = table.create(n), v = table.create(n), ease = table.create(n) }
	for i, key in list do
		local t, v = key.t, key.v
		if type(t) ~= "number" or t ~= t or (i > 1 and t <= track.t[i - 1]) then
			error(`FxKit.keys: key {i}: t must be a number greater than the key before it`, 2)
		end
		local ease = EASES[key.ease or "linear"]
		if ease == nil then
			error(
				`FxKit.keys: key {i}: ease "{key.ease}" (linear, outExpo, inQuad, step, outCubic, inOutCubic)`,
				2
			)
		end
		if type(v) == "table" and kind == "Vector3" and #v == 3 then
			v = Vector3.new(v[1], v[2], v[3])
		elseif type(v) == "number" and kind == "Vector3" then
			v = Vector3.new(v, v, v)
		elseif type(v) == "table" and kind == "Color3" and #v == 3 then
			v = Color3.new(v[1] / 255, v[2] / 255, v[3] / 255)
		end
		if typeof(v) ~= kind then
			error(`FxKit.keys: key {i}: v is a {typeof(v)}, the track is {kind}`, 2)
		end
		track.t[i], track.v[i], track.ease[i] = t, v, ease
	end
	return track
end

-- A track's value at t: the first key's before it, the last key's after it, eased between two keys by the earlier
-- key's ease. No table, no closure; a number track allocates nothing at all, a Vector3 / Color3 track returns a key's
-- own value when it can (clamped, "step", exactly on a key) and one interpolated value otherwise.
function FxKit.sample(track: Track, t: number): any
	local ts, vs = track.t, track.v
	local n = track.n
	if not (t > ts[1]) then -- also a NaN t
		return vs[1]
	elseif t >= ts[n] then
		return vs[n]
	end
	local i = 1
	while t >= ts[i + 1] do
		i += 1
	end
	local ease = track.ease[i]
	if ease == EASE_STEP then
		return vs[i]
	end
	local k = (t - ts[i]) / (ts[i + 1] - ts[i])
	if ease == EASE_OUT_EXPO then
		k = 1 - 2 ^ (-EXPO * k)
	elseif ease == EASE_IN_QUAD then
		k *= k
	elseif ease == EASE_OUT_CUBIC then -- v2.7: 1 - (1 - k)^3, a softer start than outExpo
		local u = 1 - k
		k = 1 - u * u * u
	elseif ease == EASE_IN_OUT_CUBIC then -- v2.7: starts and ends at rest (a relax out of a held pose: no pop)
		k = if k < 0.5 then 4 * k * k * k else 1 - 4 * (1 - k) * (1 - k) * (1 - k)
	end
	if k <= 0 then
		return vs[i]
	elseif track.kind == "number" then
		return vs[i] + (vs[i + 1] - vs[i]) * k
	end
	return vs[i]:Lerp(vs[i + 1], k)
end

-- The one basis of every mesh: (right, up, forward) for a direction. forward = direction.Unit (a zero or NaN
-- direction: -Z); the up hint is +Y, or +X when the direction is within about 11.5 degrees of vertical (|forward.Y| >
-- UP_SWITCH), so straight-up and straight-down shots have a defined roll instead of a degenerate cross product.
function FxKit.axes(direction: Vector3): (Vector3, Vector3, Vector3)
	local len = direction.Magnitude
	local f = if len > 1e-6 and len < math.huge then direction / len else Vector3.new(0, 0, -1)
	local hint = if math.abs(f.Y) > UP_SWITCH then Vector3.xAxis else Vector3.yAxis
	local r = hint:Cross(f).Unit
	return r, f:Cross(r), f
end

-- The same as a CFrame whose +Z axis (ZVector) is the direction: the frame a mesh file's shot axis (+Z) is laid in.
function FxKit.basis(direction: Vector3, position: Vector3?): CFrame
	local r, u, f = FxKit.axes(direction)
	return CFrame.fromMatrix(position or Vector3.zero, r, u, f)
end

-- A MeshKeys entry -> a Track (nil stays nil): a compiled Track as it is, a list of keys compiled as `as`.
local function trackOf(v: any, as: string, where: string): Track?
	if v == nil then
		return nil
	elseif type(v) ~= "table" then
		error(`FxKit: {where}: a track is FxKit.keys(...) or a list of keys`, 4)
	elseif type(v.n) == "number" and type(v.kind) == "string" then
		if v.kind ~= as then
			error(`FxKit: {where}: a {v.kind} track where a {as} track goes`, 4)
		end
		return v
	end
	return FxKit.keys(v, as)
end

-- v2.11: a basis (right, up, forward) whose forward is `a`, rolled so its up follows `hint` (or `alt` when `a` is
-- within about 11.5 degrees of `hint`): FxKit.axes with the frame's own up instead of world Y.
local function axesAbout(a: Vector3, hint: Vector3, alt: Vector3): (Vector3, Vector3, Vector3)
	local len = a.Magnitude
	local f = if len > 1e-6 and len < math.huge then a / len else hint
	local h = if math.abs(f:Dot(hint)) > UP_SWITCH then alt else hint
	local r = h:Cross(f).Unit
	return r, f:Cross(r), f
end

-- v2.11: { x, y, z } or a Vector3 -> a Vector3 (an error names the layer otherwise)
local function vec3Of(v: any, where: string): Vector3
	if typeof(v) == "Vector3" then
		return v
	elseif
		type(v) == "table"
		and type(v[1]) == "number"
		and type(v[2]) == "number"
		and type(v[3]) == "number"
	then
		return Vector3.new(v[1], v[2], v[3])
	end
	error(`FxKit: {where}: a Vector3 or \{ x, y, z }`, 4)
end

-- v2.11: a SurfaceAppearance map's content id ("" = none); nil when this engine build does not let a script read it.
local function mapId(sa: Instance, map: string): string?
	local ok, c = read(sa, map .. "Content")
	if ok and c ~= nil and type(c) ~= "string" then
		local okU, uri = pcall(function(): any
			return (c :: any).Uri
		end)
		if okU then
			return if type(uri) == "string" then uri else ""
		end
	end
	local okS, sv = read(sa, map)
	if okS and type(sv) == "string" then
		return sv
	end
	return nil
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
	local meshIds: { [string]: string } = opts.meshes or {}
	local meshPath = opts.meshPath
	local meshSizes: { [string]: Vector3 } = opts.meshSizes or {}
	local meshTemplates = opts.meshTemplates
	local say: (string) -> () = opts.warn or warn
	local createMeshPart: (string) -> MeshPart = opts.createMeshPart
		or function(id: string): MeshPart
			return game:GetService("AssetService"):CreateMeshPartAsync(
				Content.fromUri(id),
				{ CollisionFidelity = Enum.CollisionFidelity.Box }
			)
		end
	local createSurface: ({ [string]: string }) -> SurfaceAppearance = opts.createSurface
		or function(maps: { [string]: string }): SurfaceAppearance
			local content: { [string]: Content } = {}
			for map, id in maps do
				content[map] = Content.fromUri(id)
			end
			return game:GetService("AssetService"):CreateSurfaceAppearanceAsync(content)
		end
	local doEmit: (ParticleEmitter, number) -> () = opts.emit
		or function(emitter: ParticleEmitter, count: number)
			emitter:Emit(count)
		end
	local camera: () -> CFrame = opts.camera
		or function(): CFrame
			local cam = workspace.CurrentCamera
			return if cam then cam.CFrame else CFrame.identity
		end
	local floorY: number = if type(opts.floorY) == "number" then opts.floorY else 0 -- v2.11
	local tintParent: Instance? = opts.tintParent -- v2.11: resolved on the first tint shown (default Lighting)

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
				local kitDefault = KIT_DEFAULTS[class]
				made.defaults[prop] = if kitDefault and kitDefault[prop] ~= nil then kitDefault[prop] else v
			else
				table.insert(made.skipped, prop)
			end
		end
		fresh:Destroy()
		classes[class] = made
		return made
	end
	for class in CLASSES do
		if not LAZY[class] then
			classInfo(class)
		end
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
	local missingMeshes: { [string]: boolean } = {}
	local sources: { [string]: MeshSource } = {} -- mesh key -> where its geometry comes from (decided once)
	local lateSources: { [string]: MeshSource } = {} -- a key a live play met before any Init could create it
	local surfaces: { [string]: SurfaceAppearance } = {} -- set of maps -> the one made for it
	local surfaceFailed: { [string]: boolean } = {} -- set of maps -> its creation was tried and failed
	local said: { [string]: boolean } = {}

	local function sayOnce(key: string, message: string)
		if not said[key] then
			said[key] = true
			say(message)
		end
	end

	-- ---- LOCAL FILES: outside Studio a look-dev file (rbxasset:// in Studio's content folder) does not exist
	local studio: boolean
	if opts.studio ~= nil then
		studio = opts.studio == true
	else
		local ok, isStudio = pcall(function(): boolean
			return game:GetService("RunService"):IsStudio()
		end)
		studio = not ok or isStudio == true -- nothing to ask (Lune, a test): as in Studio
	end
	if not studio then
		if texturePath and string.sub(texturePath, 1, 11) == "rbxasset://" then
			sayOnce(
				"local:texturePath",
				`FxKit: texturePath {texturePath} is a look-dev file in Studio's content folder: ignored outside Studio (a texture key without an uploaded id makes no layer)`
			)
			texturePath = nil
		end
		if meshPath and string.sub(meshPath, 1, 11) == "rbxasset://" then
			sayOnce(
				"local:meshPath",
				`FxKit: meshPath {meshPath} is a look-dev file in Studio's content folder: ignored outside Studio (the template is used; a key with neither a template nor an uploaded id makes no layer)`
			)
			meshPath = nil
		end
		local function dropLocal(map: { [string]: string }, what: string): { [string]: string }
			local kept: { [string]: string } = {}
			for key, id in map do
				if
					string.sub(id, 1, 11) == "rbxasset://"
					and string.find(id, "/netlookdev/", 1, true) ~= nil
				then
					sayOnce(
						`local:{what}:{key}`,
						`FxKit: {what} "{key}" = {id} is a look-dev file in Studio's content folder: ignored outside Studio`
					)
				else
					kept[key] = id
				end
			end
			return kept
		end
		textures = dropLocal(textures, "texture")
		meshIds = dropLocal(meshIds, "mesh")
	end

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

	-- Every listed property: `over`'s value (a surface's fallback), else the Look's, else `base`'s (a mesh layer's
	-- part), else the engine default. Written only when it differs. A property named in `skip` is the caller's: not
	-- written here, and not an error in `props`.
	local function applyBag(
		inst: Instance,
		class: string,
		props: Props,
		where: string,
		base: Props?,
		over: Props?,
		skip: { [string]: boolean }?
	)
		local info = classInfo(class)
		for prop in props do
			if
				not info.listed[prop]
				and not (ALIASES[class] and ALIASES[class][prop])
				and not (skip and skip[prop])
			then
				error(
					`FxKit: {where}: {class}.{prop} is not in the kit's property list (a typo, or add it to CLASSES)`,
					4
				)
			end
		end
		if over then
			for prop in over do
				if not info.listed[prop] and not (skip and skip[prop]) then
					error(
						`FxKit: {where}: surface.fallback.{prop} is not a {class} property of the kit's list`,
						4
					)
				end
			end
		end
		local collapseIt = det and class == "ParticleEmitter"
		for _, prop in info.names do
			if not (skip and skip[prop]) then
				local v = if over then over[prop] else nil
				if v == nil then
					v = props[prop]
				end
				if v == nil and base then
					v = base[prop]
				end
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
		end
		for prop, v in props do -- aliases (Position ...) and listed properties this engine build skipped
			if not info.has[prop] and not (skip and skip[prop]) then
				write(inst, prop, v)
			end
		end
	end

	local function take(
		kind: string,
		class: string,
		name: string,
		poolKey: string?,
		template: Instance?
	): (Rec, boolean)
		local pool = poolKey or class
		local byName = pools[pool]
		if not byName then
			byName = {}
			pools[pool] = byName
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
		local inst = if template then template:Clone() else Instance.new(class)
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
			pool = pool,
			mesh = nil,
			hl = nil,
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
		rec.spin, rec.feed, rec.hx, rec.hxLayer, rec.hxI, rec.trio, rec.trioLayer =
			nil, nil, nil, nil, nil, nil, nil
		rec.volOf, rec.volPart = nil, nil
		rec.cf, rec.warp, rec.smear, rec.smearI, rec.smearN, rec.smearRole = nil, nil, nil, nil, nil, nil
		table.insert(play.held, rec)
	end

	local function setParent(inst: Instance, parent: Instance)
		if inst.Parent ~= parent then
			inst.Parent = parent
		end
	end

	local function unparent(inst: Instance)
		if inst.Parent ~= nil then
			inst.Parent = nil
		end
	end

	local function isMuted(play: Play, tags: Tags?): boolean
		return play.silent or (tags ~= nil and tags.flash == true and not play.ctx.viewer.flash)
	end

	-- v2.11: the touching player's root and height, read once per play (the contact's moment: pure in e).
	local function readCharacter(play: Play)
		if play.charRead then
			return
		end
		play.charRead = true
		local ctx = play.ctx
		play.charPos, play.charFrom = ctx.contact, "contact"
		play.charH, play.charHFrom = DEFAULT_HEIGHT, "default"
		if type(opts.characterHeight) == "number" and opts.characterHeight > 0 then
			play.charH, play.charHFrom = opts.characterHeight, "opts"
		end
		local ch = ctx.character
		if ch == nil then
			return
		end
		local root: Instance? = ch:FindFirstChild("HumanoidRootPart")
		if not (root and root:IsA("BasePart")) then
			root = if ch:IsA("Model") then ch.PrimaryPart else nil
		end
		if not root then
			root = ch:FindFirstChildWhichIsA("BasePart", true)
		end
		if root and root:IsA("BasePart") then
			play.charPos, play.charFrom = root.CFrame.Position, "root"
		end
		if ch:IsA("Model") and root then
			local ok, size = pcall(function(): any
				return (ch :: Model):GetExtentsSize()
			end)
			if ok and typeof(size) == "Vector3" and size.Y > 1 then
				play.charH, play.charHFrom = size.Y, "character"
			end
		end
	end

	-- v2.11: the level frame of the "character" / "floor" anchors: Z = the shot's flat direction, Y = world up.
	-- v2.11.2: this is what keeps a receive's arcs, axes and tendrils standing up: the shot's VERTICAL part never
	-- enters the frame (a straight-up or straight-down shot: Z = -Z world). Never FxKit.axes(ctx.d) here.
	local function levelFrame(ctx: Ctx): (Vector3, Vector3, Vector3)
		local d = ctx.d
		local flat = Vector3.new(d.X, 0, d.Z)
		return FxKit.axes(if flat.Magnitude > 1e-4 then flat else Vector3.new(0, 0, -1))
	end

	-- v2.11: opts.look = "light": the bag and the surface a layer is acquired with (LIGHT above). Copies; the Look's
	-- own tables are never written.
	local function lightBag(props: Props, surface: SurfaceOpts?): (Props, SurfaceOpts?)
		local b = table.clone(props)
		if b.CastShadow == nil then
			b.CastShadow = false
		end
		if b.Reflectance == nil then
			b.Reflectance = 0
		end
		if b.Transparency == nil then
			b.Transparency = LIGHT_MIN_ALPHA
		end
		local sf: SurfaceOpts? = nil
		if surface then
			local c = table.clone(surface :: any) :: SurfaceOpts
			if c.EmissiveStrength == nil then
				c.EmissiveStrength = LIGHT_GLOW
			end
			if c.fallback == nil then
				c.fallback = { Material = Enum.Material.Neon }
			end
			sf = c
		elseif b.Material == nil then
			b.Material = Enum.Material.Neon
		end
		return b, sf
	end

	-- ------------------------------------------------------------------------------ v2.13: caps and warp
	-- CAPS / WARP (references/net-fxkit.md 9f). The ParticleEmitter Warp / Detail properties (a distortion map and a
	-- detail map that SLIDE over a static sprite: motion with no flipbook) may still be a Studio beta: a live client
	-- may not have them, and Lune's roblox library does not. So the kit never names them in its property list
	-- (CLASSES, and so the bag and Lab.luau's walk, are what they were) and never writes one unchecked:
	--   * kit.caps() probes ONCE, on a scratch ParticleEmitter, in a pcall per property (read it, write it back):
	--     `warp` / `detail` are true only when every property of the set is there. That is the rule IN STUDIO
	--     (RunService:IsStudio(), opts.studio). In a LIVE GAME all three are OFF, whatever the probe would find (it
	--     proves a property can be written, not that the client renders it), until the game opts in per field:
	--     FxKit.new({ caps = { warp = true, detail = true } }), once Roblox ships Warp / Detail live. opts.caps
	--     always wins over the probe (tests; or caps = { warp = false } to film the fallback take in Studio).
	--   * supported: WarpEnabled / DetailEnabled = true, the map through Content.fromUri (opts.content replaces it;
	--     no Content global: that part falls back), then each option given. Every write is a pcall (opts.warpWrite
	--     replaces it in tests).
	--   * not supported: none of those properties is touched. The option's `fallback` is applied instead, the kit
	--     says so ONCE (opts.warn), and the snapshot row carries warp.state = "warp unsupported -> fallback".
	--   * POOL. An emitter that was warped is put back to the engine's own values (read by the probe) on its next
	--     acquire, before its bag: a pooled emitter never carries a warp over.
	-- Allocation: per warped emitter per play one state table and the JSON text of what was written; per frame nothing.
	local capsNow: Caps? = nil
	local capsHeld: { [string]: boolean } = {} -- a field held off because this is a live game and the game did not opt in
	local warpDefaults: { [string]: any } = {}
	local toContent: ((uri: string) -> any)? = opts.content
	local warpWrite: (ParticleEmitter, string, any) -> boolean = opts.warpWrite
		or function(em: ParticleEmitter, prop: string, v: any): boolean
			return write(em, prop, v)
		end

	local function capsOf(): Caps
		local known = capsNow
		if known then
			return known
		end
		if toContent == nil then
			local okC, has = pcall(function(): boolean
				local c: any = Content
				return c ~= nil and c.fromUri ~= nil
			end)
			if okC and has then
				toContent = function(uri: string): any
					return Content.fromUri(uri)
				end
			end
		end
		local probed: { [string]: boolean } = {}
		local okNew, scratch = pcall(function(): Instance
			return Instance.new("ParticleEmitter")
		end)
		if okNew then
			for _, list in { WARP_PROPS, DETAIL_PROPS, EROSION_PROPS } do
				for _, prop in list do
					local ok, v = read(scratch, prop)
					if ok and write(scratch, prop, v) then
						probed[prop] = true
						warpDefaults[prop] = v
					end
				end
			end
			scratch:Destroy()
		end
		local function all(list: { string }): boolean
			for _, prop in list do
				if not probed[prop] then
					return false
				end
			end
			return true
		end
		-- LIVE GAME: the probe only proves a property exists and can be written, not that the client RENDERS it (a
		-- beta property can be there and draw nothing). So outside Studio the three are OFF (the fallback is drawn)
		-- unless the game opts in, per field, with opts.caps: flip it on once Roblox ships Warp / Detail live.
		local given: any = opts.caps or {}
		local function cap(field: string, list: { string }): boolean
			if given[field] ~= nil then
				return given[field] == true
			elseif not studio then
				capsHeld[field] = true
				return false
			end
			return all(list)
		end
		local made: Caps = table.freeze({
			warp = cap("warp", WARP_PROPS),
			detail = cap("detail", DETAIL_PROPS),
			erosion = cap("erosion", EROSION_PROPS),
			content = toContent ~= nil,
		})
		capsNow = made
		return made
	end

	-- a value over a particle's life: a number, a NumberSequence, or a list of { t, v } pairs
	local function seqOf(v: any, where: string): NumberSequence
		if type(v) == "number" then
			return NumberSequence.new(v)
		elseif typeof(v) == "NumberSequence" then
			return v
		elseif type(v) == "table" and #v >= 2 then
			local keys: { NumberSequenceKeypoint } = table.create(#v)
			for i, k in v do
				if type(k) ~= "table" or type(k[1]) ~= "number" or type(k[2]) ~= "number" then
					error(`FxKit: {where}: a number, a NumberSequence, or a list of \{ t, v } pairs`, 5)
				end
				keys[i] = NumberSequenceKeypoint.new(k[1], k[2])
			end
			return NumberSequence.new(keys)
		end
		error(`FxKit: {where}: a number, a NumberSequence, or a list of \{ t, v } pairs`, 5)
	end

	-- a range: a number, a NumberRange, or { lo, hi }; its midpoint when deterministic
	local function rangeOf(v: any, where: string): NumberRange
		local lo: number, hi: number
		if type(v) == "number" then
			lo, hi = v, v
		elseif typeof(v) == "NumberRange" then
			lo, hi = v.Min, v.Max
		elseif type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" then
			lo, hi = math.min(v[1], v[2]), math.max(v[1], v[2])
		else
			error(`FxKit: {where}: a number, a NumberRange, or \{ lo, hi }`, 5)
		end
		return if det then NumberRange.new((lo + hi) / 2) else NumberRange.new(lo, hi)
	end

	-- a pooled emitter that was warped: back to the engine's own values, before its bag
	local function resetWarp(rec: Rec)
		local e = rec.inst :: ParticleEmitter
		rec.warpDirty = nil
		local c = capsOf()
		if c.warp then
			warpWrite(e, "WarpEnabled", false)
		end
		if c.detail then
			warpWrite(e, "DetailEnabled", false)
		end
		for prop, v in warpDefaults do
			warpWrite(e, prop, v)
		end
	end

	-- Warp / Detail / AlphaErosion on one emitter, or its fallback (CAPS / WARP above). Every option is checked and
	-- converted whether the engine has the properties or not: a typo is an error on every client.
	local function applyWarp(play: Play, rec: Rec, o: WarpOpts, where: string): WarpReport
		local e = rec.inst :: ParticleEmitter
		local c = capsOf()
		local st: WarpReport = {
			asked = {},
			state = "applied",
			supported = true,
			warp = "off",
			detail = "off",
			erosion = "off",
			fallback = "",
			copies = 1,
			rotSpeed = 0,
			vals = {},
			refused = {},
		}
		local lacking: { string } = {}
		local function part(
			what: string,
			spec: any,
			has: boolean,
			enabled: string,
			content: string,
			map: { { string } }
		): string
			if spec == nil or spec == false then
				return "off"
			elseif type(spec) ~= "table" then
				error(`FxKit: {where}.{what}: a table of options (or false)`, 4)
			end
			table.insert(st.asked, what)
			for k in spec do
				local known = k == "texture" or k == "fallback"
				for _, row in map do
					if row[1] == k then
						known = true
					end
				end
				if not known then
					error(
						`FxKit: {where}.{what}.{tostring(k)}: not an option (texture, strength, size, squash, warp, rotation, rotSpeed, scrollX, scrollY, fallback)`,
						4
					)
				end
			end
			local props: { string }, vals: { any } = {}, {}
			for _, row in map do
				local v = spec[row[1]]
				if v ~= nil then
					local at = `{where}.{what}.{row[1]}`
					table.insert(props, row[2])
					table.insert(vals, if row[3] == "range" then rangeOf(v, at) else seqOf(v, at))
				end
			end
			local tex = spec.texture
			if tex ~= nil and type(tex) ~= "string" then
				error(`FxKit: {where}.{what}.texture: a content id (kit.tex("key"))`, 4)
			end
			local make = toContent
			local why: string? = nil
			if not has then
				why = what .. (if capsHeld[what] then " not enabled in a live game" else " unsupported")
			elseif tex == "" then
				why = what .. " texture missing"
			elseif tex ~= nil and make == nil then
				why = what .. " content unsupported"
			end
			if why == nil then
				rec.warpDirty = true
				local ok = warpWrite(e, enabled, true)
				if ok and tex ~= nil and make ~= nil then
					local okC, made = pcall(make, tex)
					ok = okC and warpWrite(e, content, made)
				end
				if not ok then
					warpWrite(e, enabled, false)
					why = what .. " unsupported"
				end
			end
			if why ~= nil then
				table.insert(lacking, why)
				return "fallback"
			end
			st.vals[enabled] = "true"
			if tex ~= nil then
				st.vals[content] = str(texKeyOf[tex] or tex)
			end
			for i, prop in props do
				if warpWrite(e, prop, vals[i]) then
					st.vals[prop] = value(vals[i])
				else -- the part stays on (its switch and its map were taken): the row says which option was refused
					st.vals[prop] = "null"
					table.insert(st.refused, prop)
				end
			end
			return "applied"
		end
		st.warp = part("warp", o.warp, c.warp, "WarpEnabled", "WarpContent", WARP_MAP)
		st.detail = part("detail", o.detail, c.detail, "DetailEnabled", "DetailContent", DETAIL_MAP)
		if o.erosion ~= nil and o.erosion ~= false then
			table.insert(st.asked, "erosion")
			local seq = seqOf(o.erosion, where .. ".erosion")
			if c.erosion and warpWrite(e, "AlphaErosion", seq) then
				rec.warpDirty = true
				st.erosion = "applied"
				st.vals.AlphaErosion = value(seq)
			else
				st.erosion = "skipped"
			end
		end
		-- the fallback: read and checked whether it is needed or not
		local fb: any = o.fallback
		if fb == nil and type(o.warp) == "table" then
			fb = o.warp.fallback
		end
		if fb == nil and type(o.detail) == "table" then
			fb = o.detail.fallback
		end
		local kind = "default"
		local rot: any, copies: any = WARP_FALLBACK_ROT, WARP_FALLBACK_COPIES
		local extra: Props? = nil
		if fb == false or fb == "none" then
			kind = "none"
		elseif type(fb) == "table" then
			kind = "custom"
			for k in fb do
				if k ~= "rotSpeed" and k ~= "copies" and k ~= "props" then
					error(
						`FxKit: {where}.fallback.{tostring(k)}: a fallback takes rotSpeed, copies and props`,
						3
					)
				end
			end
			if fb.rotSpeed ~= nil then
				rot = fb.rotSpeed
			end
			if fb.copies ~= nil then
				copies = fb.copies
			end
			extra = fb.props
		elseif fb ~= nil and fb ~= "default" then
			error(
				`FxKit: {where}.fallback: "default", false / "none", or \{ rotSpeed = , copies = , props = }`,
				3
			)
		end
		if type(copies) ~= "number" or copies < 1 then
			error(`FxKit: {where}.fallback.copies: 1 or more (x the copies)`, 3)
		end
		local turn: NumberRange = if type(rot) == "number"
			then rangeOf({ -rot, rot }, where .. ".fallback.rotSpeed")
			else rangeOf(rot, where .. ".fallback.rotSpeed")
		if extra ~= nil then
			if type(extra) ~= "table" then
				error(`FxKit: {where}.fallback.props: a table of ParticleEmitter properties`, 3)
			end
			local info = classInfo("ParticleEmitter")
			for prop in extra do
				if not info.listed[prop] then
					error(
						`FxKit: {where}.fallback.props.{tostring(prop)}: not a ParticleEmitter property of the kit's list`,
						3
					)
				end
			end
		end
		if #st.asked == 0 then
			st.state = "off"
		end
		if #st.refused > 0 then
			st.supported = false
			st.state = `applied (refused: {table.concat(st.refused, ", ")})`
		end
		if st.erosion == "skipped" then -- no fallback for an erosion: it is simply not drawn, and the row says so
			st.supported = false
			st.state = if #lacking == 0 and #st.asked == 1
				then "erosion unsupported -> skipped"
				else st.state .. "; erosion unsupported -> skipped"
		end
		if #lacking == 0 then
			return st
		end
		local skipped = st.erosion == "skipped"
		st.supported = false
		st.fallback = kind
		local reason = table.concat(lacking, " + ")
		if kind == "none" then
			st.state = reason .. " -> none"
		else
			st.copies = copies
			-- a slow turn, only when the Look gave the sprite none of its own
			-- (the report says what was WRITTEN: a deterministic take collapses -6 .. 6 to 0, so nothing is)
			local had = e.RotSpeed
			if had.Min == 0 and had.Max == 0 and (turn.Min ~= 0 or turn.Max ~= 0) then
				e.RotSpeed = turn
				st.rotSpeed = math.max(math.abs(turn.Min), math.abs(turn.Max))
			end
			if extra then
				local info = classInfo("ParticleEmitter")
				for prop, v in extra do
					if info.has[prop] then
						(e :: any)[prop] = if det then collapse(prop, v) else v
					end
				end
			end
			st.state = reason .. " -> fallback"
		end
		if skipped then
			st.state ..= "; erosion unsupported -> skipped"
		end
		if not play.silent then
			local missingOnly = string.find(reason, "unsupported", 1, true) == nil
				and string.find(reason, "live game", 1, true) == nil
			sayOnce(
				if missingOnly then `warp-texture:{play.look.name}:{where}` else "warp-caps",
				`FxKit: {where}: {reason} here (the ParticleEmitter Warp / Detail properties may still be a Studio beta, and a map needs an uploaded texture): {if st.fallback
						== "none"
					then "nothing is drawn in its place (fallback = false)"
					else "the fallback is drawn instead (a slow turn and more overlapping copies, or the Look's own)"}. Said once; every layer's snapshot row carries warp.state`
			)
		end
		return st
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
	-- v2.13: the bag may also carry `warp = { ... }`, `detail = { ... }`, `erosion = ` and `fallback = ` (CAPS / WARP).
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
		if rec.warpDirty then -- v2.13: its last use warped it: back to the engine's own values first
			resetWarp(rec)
		end
		-- v2.13: `warp` / `detail` / `erosion` (+ `fallback`) in the bag are the kit's (kit.warp), not properties
		-- (`warp = false` asks for nothing: the key is the kit's, but the row gets no warp field)
		local keyed = props.warp ~= nil or props.detail ~= nil or props.erosion ~= nil
		local warped = (props.warp ~= nil and props.warp ~= false)
			or (props.detail ~= nil and props.detail ~= false)
			or (props.erosion ~= nil and props.erosion ~= false)
		applyBag(e, "ParticleEmitter", props, name, nil, nil, if keyed then WARP_KEYS else nil)
		setParent(a, if muted then shelf else holder)
		setParent(e, a)
		hold(play, rec, muted)
		if warped then
			rec.warp = applyWarp(play, rec, {
				warp = props.warp,
				detail = props.detail,
				erosion = props.erosion,
				fallback = props.fallback,
			}, name)
		end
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
			setParent(rec.a0 :: Attachment, holder) -- v2.12: a spin group may have carried them on its last use
			setParent(rec.a1 :: Attachment, holder)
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

	-- A mesh key -> where its geometry comes from (MESHES: the template chain), or nil when the key has neither a
	-- template nor a content id ("" = not uploaded: the layer is not made). `init` = the caller may yield (FxKit.new,
	-- kit.prewarm): only then is a MeshPart created.
	-- the imported file's own box, MeshPart.MeshSize (read-only; nil when it cannot be read)
	local function meshSizeOf(p: MeshPart): Vector3?
		local ok, v = read(p, "MeshSize")
		return if ok and typeof(v) == "Vector3" then v else nil
	end
	local function resolveMesh(key: string, init: boolean): MeshSource?
		local known = sources[key]
		if known then
			return known
		end
		local found = if meshTemplates then meshTemplates:FindFirstChild(key) else nil
		if found and found:IsA("MeshPart") then
			local base = table.clone(MESH_PART)
			base.Size = found.Size
			local src: MeshSource =
				{ source = "template", template = found, id = "", base = base, meshSize = meshSizeOf(found) }
			sources[key] = src
			return src
		end
		local id = meshIds[key]
		if id == nil and meshPath then
			id = string.format(meshPath, key)
		end
		if id == nil or id == "" then
			missingMeshes[key] = true
			return nil
		end
		if not init then
			local late = lateSources[key]
			if not late then
				late = { source = "special", template = nil, id = id, base = MESH_PART }
				lateSources[key] = late
				sayOnce(
					"late:" .. key,
					`FxKit: mesh "{key}" has no template and was first asked for by a live play (a MeshPart is only created at Init: list it in opts.meshes or kit.prewarm the Look): {SPECIAL_NOTE}`
				)
			end
			return late
		end
		local ok, made = pcall(createMeshPart, id)
		local src: MeshSource
		if ok and typeof(made) == "Instance" and made:IsA("MeshPart") then
			made.Name = key
			local base = table.clone(MESH_PART)
			base.Size = made.Size
			src = { source = "created", template = made, id = id, base = base, meshSize = meshSizeOf(made) }
		else
			src = { source = "special", template = nil, id = id, base = MESH_PART }
			sayOnce(
				"special:" .. key,
				`FxKit: mesh "{key}" has no template and CreateMeshPartAsync did not make one ({string.match(
					tostring(made),
					"[^\n]*"
				)}): {SPECIAL_NOTE}`
			)
		end
		sources[key] = src
		return src
	end
	for key, id in meshIds do -- Init: every listed id gets its MeshPart now (this is where FxKit.new may yield)
		if id ~= "" then
			resolveMesh(key, true)
		end
	end

	-- The SurfaceAppearance a layer shows on this play, or nil (-> surface.fallback). With maps: one is made per set
	-- of maps (Init only), and this record keeps its own clone of it; with none: the clone's own, from its template.
	local function surfaceFor(
		m: MeshState,
		surface: SurfaceOpts,
		init: boolean,
		where: string
	): (SurfaceAppearance?, string)
		for field in surface :: any do
			if not SURFACE_KEYS[field] then
				error(
					`FxKit: {where}: surface.{field} (maps, AlphaMode, Color, EmissiveStrength, EmissiveTint, fallback)`,
					4
				)
			end
		end
		local s = surface :: any
		local sig = ""
		for _, map in SURFACE_MAPS do
			local id = s[map]
			if id ~= nil and id ~= "" then
				sig ..= map .. "=" .. id .. ";"
			end
		end
		if sig == "" then
			return m.saOwn, if m.saOwn then "template" else "none"
		end
		local mine = m.saMade[sig]
		if mine then
			return mine, "created"
		end
		local known: SurfaceAppearance? = surfaces[sig]
		if known == nil and not surfaceFailed[sig] then
			if not init then
				sayOnce(
					"surface-late:" .. sig,
					`FxKit: {where}: its SurfaceAppearance is only created at Init (kit.prewarm the Look): surface.fallback is shown`
				)
				return nil, "none"
			end
			local maps: { [string]: string } = {}
			for _, map in SURFACE_MAPS do
				local id = s[map]
				if id ~= nil and id ~= "" then
					maps[map] = id
				end
			end
			local ok, got = pcall(createSurface, maps)
			if ok and typeof(got) == "Instance" and got:IsA("SurfaceAppearance") then
				known = got
				surfaces[sig] = got
			else
				surfaceFailed[sig] = true
				sayOnce(
					"surface:" .. sig,
					`FxKit: {where}: CreateSurfaceAppearanceAsync did not make its SurfaceAppearance ({string.match(
						tostring(got),
						"[^\n]*"
					)}): surface.fallback is shown`
				)
			end
		end
		if not known then
			-- step 2 (Dec 10): CreateSurfaceAppearanceAsync takes EditableImage content only (local rbxasset:// maps are
			-- refused), so the template's own SurfaceAppearance is the working route: show it when the maps fail
			return m.saOwn, if m.saOwn then "template" else "none"
		end
		local clone = known:Clone()
		clone.Name = "Surface"
		created += 1
		m.saMade[sig] = clone
		table.insert(m.saAll, clone)
		return clone, "created"
	end

	-- One mesh layer out of the pool, reset: the part's whole bag (the Look's values, else MESH_PART, else the
	-- engine's), its texture, its SurfaceAppearance or every SpecialMesh property, every Bone, then parked
	-- (Transparency 1 at the contact) until the kit shows it.
	local function acquireMesh(
		play: Play,
		name: string,
		key: string,
		src: MeshSource,
		props: Props,
		pivot: string?,
		texture: string?,
		surface: SurfaceOpts?,
		tags: Tags?
	): MeshState
		if pivot ~= nil and pivot ~= "base" and pivot ~= "centre" then
			error(`FxKit: {name}: pivot "{pivot}" (base, centre)`, 3)
		end
		local template = src.template
		local rec: Rec
		if template then
			rec = take("mesh", "MeshPart", name, MESHPART_POOL .. key, template)
		else
			rec = take("mesh", "Part", name, MESH_POOL)
		end
		local m: MeshState
		if rec.mesh then
			m = rec.mesh
		else
			local made: MeshState = {
				part = rec.inst :: BasePart,
				sm = nil,
				source = src.source,
				key = key,
				anchor = "contact",
				base = true,
				wake = false,
				startE = 0,
				endE = math.huge,
				life = 0,
				spawnE = math.huge,
				liveE = math.huge,
				pos = Vector3.zero,
				r = Vector3.xAxis,
				u = Vector3.yAxis,
				f = Vector3.zAxis,
				native = Vector3.one,
				size0 = Vector3.one,
				color0 = Color3.new(1, 1, 1),
				alpha0 = 0,
				home = CFrame.identity,
				size = nil,
				alpha = nil,
				color = nil,
				spin = nil,
				offset = nil,
				shown = false,
				scan = nil,
				sa = nil,
				saSource = "none",
				saOwn = nil,
				saMade = {},
				saAll = {},
				surfColor0 = Color3.new(1, 1, 1),
				surfGlow0 = 1,
				surfTint0 = Color3.new(1, 1, 1),
				surfColor = nil,
				surfGlow = nil,
				surfTint = nil,
				glowFade = false,
				surfaceAsked = false,
				meshSize = nil,
				bones = {},
				boneOf = {},
				driven = 0,
				boneName = {},
				boneInst = {},
				boneRot = {},
				boneOff = {},
				bonesMissing = {},
				axisOn = false,
				axLocal = Vector3.zAxis,
				axWorld = false,
				orbitOn = false,
				orbitFace = 1,
				orbitR0 = 0,
				orbitPhase = 0,
				orbitT = nil,
				radiusT = nil,
				orbitNow = 0,
				radiusNow = 0,
				maxDim = math.huge,
				maxK = 0,
				charH = 0,
				charHFrom = "",
				clampNow = 1,
				pivotOn = false,
				pivotOff = Vector3.zero,
				pivotNow = Vector3.zero,
				lightOn = false,
				lightRoute = "",
				lightRough = "",
				lightMetal = "",
			}
			if template then
				for _, child in rec.inst:GetDescendants() do
					if child:IsA("Bone") then
						table.insert(made.bones, child)
						made.boneOf[child.Name] = child
					elseif child:IsA("SurfaceAppearance") and made.saOwn == nil then
						made.saOwn = child
						table.insert(made.saAll, child)
					end
				end
			else
				local sm = Instance.new("SpecialMesh")
				sm.Name = name .. "Mesh"
				sm.Parent = rec.inst
				created += 1
				made.sm = sm
			end
			rec.mesh = made
			m = made
		end
		local part, sm = m.part, m.sm
		local muted = isMuted(play, tags)
		local id = props.TextureID or texture or ""
		-- the SurfaceAppearance of this play (a MeshPart only), or the surface's fallback properties
		local sa: SurfaceAppearance? = nil
		local saSource = "none"
		local over: Props? = nil
		if surface then
			if template then
				sa, saSource = surfaceFor(m, surface, play.silent, name)
			end
			if sa == nil then
				over = surface.fallback
			end
		end
		for _, other in m.saAll do
			if other == sa then
				setParent(other, part)
			else
				unparent(other)
			end
		end
		m.sa, m.saSource = sa, saSource
		m.surfColor, m.surfGlow, m.surfTint = nil, nil, nil
		m.glowFade = surface ~= nil and surface.glowFade == true
		m.surfaceAsked = surface ~= nil
		if sa then
			local info = classInfo("SurfaceAppearance")
			for _, prop in info.names do -- every property of CLASSES.SurfaceAppearance
				local v = (surface :: any)[prop]
				if v == nil then
					v = info.defaults[prop]
				end
				if (sa :: any)[prop] ~= v then
					(sa :: any)[prop] = v
				end
			end
			m.surfColor0, m.surfGlow0, m.surfTint0 = sa.Color, sa.EmissiveStrength, sa.EmissiveTint
		end
		if template then
			applyBag(part, "MeshPart", props, name, src.base, over, TEXTURE_ONLY)
			local mp = part :: MeshPart
			if mp.TextureID ~= id then
				mp.TextureID = id
			end
		else
			applyBag(part, "Part", props, name, src.base, over, MESH_ONLY)
		end
		-- the bones: every one back to its bind pose, none driven
		local bones = m.bones
		for i = 1, #bones do
			if bones[i].Transform ~= CFrame.identity then
				bones[i].Transform = CFrame.identity
			end
		end
		m.driven = 0
		table.clear(m.bonesMissing)
		local ctx = play.ctx
		m.source = src.source
		m.meshSize = src.meshSize
		m.key, m.anchor, m.base, m.wake = key, "contact", pivot ~= "centre", false
		m.startE, m.endE, m.life, m.spawnE, m.liveE = 0, math.huge, 0, math.huge, math.huge
		m.pos = ctx.contact
		m.r, m.u, m.f = FxKit.axes(ctx.d)
		m.native = meshSizes[key] or Vector3.one
		m.size0, m.color0, m.alpha0 = part.Size, part.Color, part.Transparency
		m.home = CFrame.new(ctx.contact)
		m.size, m.alpha, m.color, m.spin, m.offset = nil, nil, nil, nil, nil
		m.shown = false
		-- v2.11: nothing of the last use's axis, orbit, guard or light look stays (kit.mesh / kit.wake set them)
		m.axisOn, m.axLocal, m.axWorld = false, Vector3.zAxis, false
		m.orbitOn, m.orbitFace, m.orbitR0, m.orbitPhase, m.orbitT, m.radiusT = false, 1, 0, 0, nil, nil
		m.orbitNow, m.radiusNow = 0, 0
		m.maxDim, m.maxK, m.charH, m.charHFrom, m.clampNow = math.huge, 0, 0, "", 1
		m.pivotOn, m.pivotOff, m.pivotNow = false, Vector3.zero, Vector3.zero -- v2.11.3
		m.lightOn, m.lightRoute, m.lightRough, m.lightMetal = false, "", "", ""
		part.Transparency = 1
		m.group = nil -- v2.12
		part.CFrame = m.home
		if sm then -- every property of CLASSES.SpecialMesh
			local scale = m.size0 / m.native
			local tint = Vector3.new(m.color0.R, m.color0.G, m.color0.B)
			if sm.MeshType ~= Enum.MeshType.FileMesh then
				sm.MeshType = Enum.MeshType.FileMesh
			end
			if sm.MeshId ~= src.id then
				sm.MeshId = src.id
			end
			if sm.TextureId ~= id then
				sm.TextureId = id
			end
			if sm.Offset ~= Vector3.zero then
				sm.Offset = Vector3.zero
			end
			if sm.Scale ~= scale then
				sm.Scale = scale
			end
			if sm.VertexColor ~= tint then
				sm.VertexColor = tint
			end
		end
		setParent(part, if muted then shelf else holder)
		hold(play, rec, muted)
		table.insert(play.meshes, rec)
		return m
	end

	local function setTracks(m: MeshState, keys: MeshKeys?, name: string)
		if keys then
			m.size = trackOf(keys.Size, "Vector3", name .. ".keys.Size")
			m.alpha = trackOf(keys.Transparency, "number", name .. ".keys.Transparency")
			m.color = trackOf(keys.Color, "Color3", name .. ".keys.Color")
			m.spin = trackOf(keys.Spin, "number", name .. ".keys.Spin")
			m.offset = trackOf(keys.Offset, "Vector3", name .. ".keys.Offset")
			local surfColor = trackOf(keys.SurfaceColor, "Color3", name .. ".keys.SurfaceColor")
			local surfGlow = trackOf(keys.EmissiveStrength, "number", name .. ".keys.EmissiveStrength")
			local surfTint = trackOf(keys.EmissiveTint, "Color3", name .. ".keys.EmissiveTint")
			if m.sa then -- without a SurfaceAppearance these three have nothing to drive
				m.surfColor, m.surfGlow, m.surfTint = surfColor, surfGlow, surfTint
			end
		end
	end

	-- opts.bones -> the driven list of this play. A name the clone does not have (the "created" and "special"
	-- routes have no Bones at all) is listed, said once, and skipped.
	local function setBones(m: MeshState, bones: { [string]: BoneKeys }?, name: string)
		if not bones then
			return
		end
		local n = 0
		for boneName, keys in bones do
			local rot = trackOf(keys.Rotate, "Vector3", `{name}.bones.{boneName}.Rotate`)
			local off = trackOf(keys.Offset, "Vector3", `{name}.bones.{boneName}.Offset`)
			local bone: Bone? = m.boneOf[boneName]
			if bone == nil then
				table.insert(m.bonesMissing, boneName)
			elseif rot or off then
				n += 1
				m.boneName[n], m.boneInst[n] = boneName, bone
				m.boneRot[n], m.boneOff[n] = rot, off
			end
		end
		m.driven = n
		if #m.bonesMissing > 0 then
			table.sort(m.bonesMissing)
			sayOnce(
				`bones:{m.key}:{name}`,
				`FxKit: {name}: mesh "{m.key}" ({m.source}) has no Bone named {table.concat(
					m.bonesMissing,
					", "
				)}: not driven (a skinned mesh keeps its Bones only as a template MeshPart)`
			)
		end
	end

	-- A pooled mesh layer: the mesh `key` (its template: opts.meshTemplates, else opts.meshes / opts.meshPath) made
	-- with `props` (the MeshPart bag: Material, DoubleSided, Color, Size, Transparency ...; Size, Color and
	-- Transparency are the constants of the tracks that are not given). The kit places and animates it every frame
	-- from `e` alone (MESHES above): the Look writes nothing in update. Returns the part, or nil when the key has
	-- neither a template nor a content id (not uploaded yet: the layer is not made, the snapshot lists the key).
	-- v2.11: opts.maxSize and opts.look = "light" on a mesh layer (kit.mesh and every mesh of a wake).
	local function setGuard(play: Play, m: MeshState, maxSize: any, look: string?, name: string)
		if maxSize ~= nil then
			if type(maxSize) ~= "number" or not (maxSize > 0) then
				error(`FxKit: {name}: maxSize {maxSize} (character heights, > 0)`, 4)
			end
			readCharacter(play)
			m.maxK, m.charH, m.charHFrom = maxSize, play.charH, play.charHFrom
			m.maxDim = maxSize * play.charH
		end
		if look == "light" then
			m.lightOn = true
			local sa = m.sa
			if sa then
				local rough, metal = mapId(sa, "RoughnessMap"), mapId(sa, "MetalnessMap")
				m.lightRoute = "surface"
				m.lightRough = if rough == nil then "unknown" elseif rough == "" then "missing" else "set"
				m.lightMetal = if metal == nil then "unknown" elseif metal == "" then "missing" else "set"
				if m.lightRough == "missing" and not play.silent then
					sayOnce(
						`light:{m.key}`,
						`FxKit: {name}: look "light" on mesh "{m.key}": its SurfaceAppearance has no RoughnessMap, so the engine shades it at roughness 0.5 (white specular bands in daylight). Give the template flat maps: python scripts/tools/net_lab.py meshes surface --key {m.key} --roughness ID --metalness ID`
					)
				end
			else
				m.lightRoute, m.lightRough, m.lightMetal = "neon", "none", "none"
			end
		end
	end

	-- v2.11: a layer's axis turned into its basis (r, u, f = the axis), from the anchor's frame (r, u, f).
	local function turned(m: MeshState, r: Vector3, u: Vector3, f: Vector3): (Vector3, Vector3, Vector3)
		local a = m.axLocal
		local w = if m.axWorld then a else r * a.X + u * a.Y + f * a.Z
		return axesAbout(w, u, f)
	end

	function kit.mesh(name: string, key: string, props: Props, meshOpts: MeshOpts?, tags: Tags?): BasePart?
		local play = current("mesh")
		local o: MeshOpts = meshOpts or {}
		local anchor = o.anchor or "contact"
		if anchor ~= "contact" and anchor ~= "ball" and anchor ~= "character" and anchor ~= "floor" then
			error(`FxKit: {name}: anchor "{anchor}" (contact, ball, character, floor)`, 2)
		end
		if o.look ~= nil and o.look ~= "light" then
			error(`FxKit: {name}: look "{o.look}" (light)`, 2)
		end
		if o.axisFrame ~= nil and o.axisFrame ~= "anchor" and o.axisFrame ~= "world" then
			error(`FxKit: {name}: axisFrame "{o.axisFrame}" (anchor, world)`, 2)
		end
		local orbit = o.orbit
		if orbit ~= nil and orbit.face ~= nil and ORBIT_FACES[orbit.face] == nil then
			error(`FxKit: {name}: orbit.face "{orbit.face}" (out, axis, along)`, 2)
		end
		local src = resolveMesh(key, play.silent)
		if not src then
			return nil
		end
		local bag, surface = props, o.surface
		if o.look == "light" then
			bag, surface = lightBag(props, o.surface)
		end
		local m = acquireMesh(play, name, key, src, bag, o.pivot, o.texture, surface, tags)
		m.anchor = anchor
		m.startE, m.endE = o.startE or 0, o.endE or math.huge
		setTracks(m, o.keys, name)
		setBones(m, o.bones, name)
		-- v2.11 (opt-in): the two level anchors, the axis, the orbit, the guard, the light look
		if anchor == "character" or anchor == "floor" then
			readCharacter(play)
			local pos = play.charPos
			if anchor == "floor" then
				pos = Vector3.new(pos.X, floorY, pos.Z)
			end
			m.pos = pos
			m.r, m.u, m.f = levelFrame(play.ctx)
			m.home = CFrame.new(pos)
			if o.axis == nil and anchor == "floor" then -- flat on the floor: the layer's +Z is world up
				m.axisOn, m.axLocal = true, Vector3.yAxis
			end
		end
		if o.axis ~= nil then
			m.axisOn, m.axLocal, m.axWorld = true, vec3Of(o.axis, name .. ".axis"), o.axisFrame == "world"
		end
		if m.axisOn and anchor ~= "ball" then -- a fixed anchor: its basis once
			m.r, m.u, m.f = turned(m, m.r, m.u, m.f)
		end
		local keys = o.keys
		if orbit ~= nil or (keys and (keys.Orbit ~= nil or keys.Radius ~= nil)) then
			local ob: OrbitOpts = orbit or {}
			m.orbitOn = true
			m.orbitFace = ORBIT_FACES[ob.face or "out"]
			m.orbitR0 = if type(ob.radius) == "number" then ob.radius else 0
			m.orbitPhase = if type(ob.phase) == "number" then ob.phase else 0
			m.orbitT = trackOf(keys and keys.Orbit, "number", name .. ".keys.Orbit")
			m.radiusT = trackOf(keys and keys.Radius, "number", name .. ".keys.Radius")
			m.orbitNow, m.radiusNow = m.orbitPhase, m.orbitR0
		end
		setGuard(play, m, o.maxSize, o.look, name)
		if o.pivotOffset ~= nil then -- v2.11.3: turn about this mesh-local point, not the box centre
			m.pivotOn, m.pivotOff = true, vec3Of(o.pivotOffset, name .. ".pivotOffset")
			m.pivotNow = m.pivotOff
		end
		return m.part
	end

	-- v2.11.2: the frame a mesh layer of `anchor` stands in, as a CFrame (X right, Y up, Z forward), so a Look can
	-- place its emitters, beams and lights round the player the same way: "contact" (ctx.contact, Z along the shot:
	-- FxKit.basis), "character" (the player's root, UPRIGHT: Y world up, Z the shot's flat direction), "floor" (under
	-- the root at opts.floorY, the same upright frame). The player is read once per play, like the anchors: pure in e.
	function kit.anchorFrame(anchor: string): CFrame
		local play = current("anchorFrame")
		if anchor == "contact" then
			return FxKit.basis(play.ctx.d, play.ctx.contact)
		elseif anchor ~= "character" and anchor ~= "floor" then
			error(`FxKit: anchorFrame "{anchor}" (contact, character, floor)`, 2)
		end
		readCharacter(play)
		local pos = play.charPos
		if anchor == "floor" then
			pos = Vector3.new(pos.X, floorY, pos.Z)
		end
		local r, u, f = levelFrame(play.ctx)
		return CFrame.fromMatrix(pos, r, u, f)
	end

	-- A wake: `count` pooled mesh layers named name1 .. nameN, all made now, each shown when the ball has travelled
	-- its distance along ctx.pathAt (first, first + spacing, ...) at the ball's place and tangent of that moment, for
	-- `life` s (key times are its age). Returns how many were made (0 when the key has no template and no id).
	function kit.wake(name: string, key: string, props: Props, wakeOpts: WakeOpts, tags: Tags?): number
		local play = current("wake")
		local o = wakeOpts
		local count = o.count
		if type(count) ~= "number" or count < 1 or count ~= math.floor(count) then
			error(`FxKit: {name}: wake count {count}`, 2)
		elseif type(o.spacing) ~= "number" or not (o.spacing > 0) then
			error(`FxKit: {name}: wake spacing {o.spacing}`, 2)
		elseif type(o.life) ~= "number" or not (o.life > 0) then
			error(`FxKit: {name}: wake life {o.life}`, 2)
		end
		if o.look ~= nil and o.look ~= "light" then
			error(`FxKit: {name}: look "{o.look}" (light)`, 2)
		end
		local src = resolveMesh(key, play.silent)
		if not src then
			return 0
		end
		local bag, surface = props, o.surface
		if o.look == "light" then
			bag, surface = lightBag(props, o.surface)
		end
		local first = acquireMesh(play, name .. 1, key, src, bag, o.pivot, o.texture, surface, tags)
		setTracks(first, o.keys, name)
		setBones(first, o.bones, name)
		local s: WakeScan = first.scan -- the scan's table lives on the wake's first pooled record
			or {
				recs = table.create(count),
				count = 0,
				spacing = 0,
				startE = 0,
				endE = 0,
				k = 0,
				dist = 0,
				need = 0,
				next = 1,
				started = false,
				pos = Vector3.zero,
				tan = Vector3.zAxis,
			}
		first.scan = s
		table.clear(s.recs)
		s.count, s.spacing = count, o.spacing
		s.startE, s.endE = o.startE or 0, o.endE or math.huge
		s.k, s.dist, s.need, s.next = 0, 0, o.first or o.spacing, 1
		s.started = false
		s.pos, s.tan = play.ctx.contact, play.ctx.d
		table.insert(play.wakes, s)
		for i = 1, count do
			local m = if i == 1
				then first
				else acquireMesh(play, name .. i, key, src, bag, o.pivot, o.texture, surface, tags)
			m.anchor, m.wake, m.life = "ball", true, o.life
			setGuard(play, m, o.maxSize, o.look, name .. i) -- v2.11 (opt-in)
			if i > 1 then -- the first one's compiled tracks, on this one's own instances
				m.size, m.alpha, m.color, m.spin, m.offset =
					first.size, first.alpha, first.color, first.spin, first.offset
				if m.sa then
					m.surfColor, m.surfGlow, m.surfTint = first.surfColor, first.surfGlow, first.surfTint
				end
				local n = 0
				for j = 1, first.driven do
					local bone: Bone? = m.boneOf[first.boneName[j]]
					if bone then
						n += 1
						m.boneName[n], m.boneInst[n] = first.boneName[j], bone
						m.boneRot[n], m.boneOff[n] = first.boneRot[j], first.boneOff[j]
					end
				end
				m.driven = n
			end
			s.recs[i] = play.meshes[#play.meshes]
		end
		return count
	end

	-- Where a mesh key's geometry comes from: "template", "created", "special" (MESHES), or "none" (no template and
	-- no id). Outside a live play's build this may create the MeshPart (and yield), as kit.prewarm does.
	function kit.meshSource(key: string): string
		local play = building
		local src = resolveMesh(key, play == nil or play.silent)
		return if src then src.source else "none"
	end

	kit.keys = FxKit.keys
	kit.sample = FxKit.sample
	kit.basis = FxKit.basis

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

	-- v2.9.1: a pooled Highlight adorning the touching player's character (opts.target, else ctx.target, else
	-- ctx.character): a silhouette, a fill flash, an ink outline. The bag on acquire like every layer (Adornee is the
	-- kit's); FillColor / FillTransparency / OutlineColor / OutlineTransparency are tracks sampled at e (opts.keys),
	-- drawn from startE to endE. Outside its window, and when the play ends, it is disabled AND off the DataModel (a
	-- disabled Highlight still takes one of the client's 255 slots). No target: not drawn, said once.
	function kit.highlight(name: string, props: Props, hopts: HighlightOpts?, tags: Tags?): Highlight
		local play = current("highlight")
		local o: HighlightOpts = hopts or {}
		local rec = take("highlight", "Highlight", name)
		local h = rec.inst :: Highlight
		local target: Instance? = o.target or play.ctx.target or play.ctx.character
		if target == nil and not play.silent then
			sayOnce(
				`highlight:{play.look.name}:{name}`,
				`FxKit: {play.look.name}: highlight "{name}" has no target (ctx.character / ctx.target / opts.target): not drawn`
			)
		end
		local muted = isMuted(play, tags) or target == nil
		applyBag(h, "Highlight", props, name)
		local keys: HighlightKeys = o.keys or {}
		local st: HighlightState = {
			target = target,
			startE = o.startE or 0,
			endE = o.endE or math.huge,
			fill0 = h.FillColor,
			fillA0 = h.FillTransparency,
			line0 = h.OutlineColor,
			lineA0 = h.OutlineTransparency,
			fill = trackOf(keys.FillColor, "Color3", name .. ".keys.FillColor"),
			fillA = trackOf(keys.FillTransparency, "number", name .. ".keys.FillTransparency"),
			line = trackOf(keys.OutlineColor, "Color3", name .. ".keys.OutlineColor"),
			lineA = trackOf(keys.OutlineTransparency, "number", name .. ".keys.OutlineTransparency"),
			shown = false,
		}
		rec.hl = st
		if h.Enabled then
			h.Enabled = false -- the kit draws it inside its window
		end
		if h.Adornee ~= target then
			h.Adornee = target
		end
		setParent(h, shelf)
		hold(play, rec, muted)
		if not muted then
			table.insert(play.highlights, rec)
		end
		return h
	end

	-- v2.11: a pooled screen tint, a ColorCorrectionEffect (TintColor, Saturation, Brightness, Contrast as tracks
	-- sampled at e, drawn from startE to endE). Shown, it hangs under opts.tintParent (default Lighting); outside its
	-- window, at the play's end, on kit.stop and when the play is released it is disabled and off the DataModel, so the
	-- picture is back as it was (the game's own grade is never touched: ColorCorrectionEffects add up). Tag a strong
	-- pulse { flash = true }: Reduce flashing / FlashEffects off then keep it off. A tint is every viewer's whole
	-- screen: a Look decides with ctx.viewer.own whether the remote viewers get it.
	function kit.tint(name: string, props: Props, topts: TintOpts?, tags: Tags?): ColorCorrectionEffect
		local play = current("tint")
		local o: TintOpts = topts or {}
		local rec = take("tint", "ColorCorrectionEffect", name)
		local cc = rec.inst :: ColorCorrectionEffect
		local muted = isMuted(play, tags)
		applyBag(cc, "ColorCorrectionEffect", props, name)
		local keys: TintKeys = o.keys or {}
		rec.tn = {
			startE = o.startE or 0,
			endE = o.endE or math.huge,
			tint0 = cc.TintColor,
			sat0 = cc.Saturation,
			bright0 = cc.Brightness,
			con0 = cc.Contrast,
			tint = trackOf(keys.TintColor, "Color3", name .. ".keys.TintColor"),
			sat = trackOf(keys.Saturation, "number", name .. ".keys.Saturation"),
			bright = trackOf(keys.Brightness, "number", name .. ".keys.Brightness"),
			con = trackOf(keys.Contrast, "number", name .. ".keys.Contrast"),
			shown = false,
		}
		if cc.Enabled then
			cc.Enabled = false -- the kit shows it inside its window
		end
		setParent(cc, shelf)
		hold(play, rec, muted)
		if not muted then
			table.insert(play.tints, rec)
		end
		return cc
	end

	-- ------------------------------------------------------------------------------ v2.12: the pro helpers
	-- SPIN GROUPS, HELIX ARCS, BEAM TRIOS, FEEDS (references/net-fxkit.md 9e; all opt-in: a Look that calls none of
	-- them is drawn, and snapshots, byte for byte as before).
	--   * SPIN GROUP (kit.spinGroup): a pooled invisible Part (anchored, no collisions, no queries, no touches, no
	--     shadow) whose CFrame the kit writes every frame strictly from e: base frame x a turn about its Y (the axis),
	--     lifted along the axis by the rise. What a Look makes through the group (group:emitter / beam / attachment /
	--     helixArc) hangs on attachments PARENTED to that Part, so the engine carries them round; an emitter made
	--     through it gets LockedToPart = true unless the Look says otherwise, so its live particles ride too (the pro
	--     "Spin Model": Speed about 0, a Cylinder shape, and the sparks orbit). The engine gives an emitter's Shape a
	--     volume only on a Part (on an Attachment it is one point), so group:emitter's `volume` puts the emitter on
	--     its own invisible Part of that size, moved with the group every frame. group:mesh layers are moved by the kit
	--     (same turn, rise and scale about the group's origin). Scale moves the children's PLACES (radius), never a
	--     width or a particle size.
	--   * HELIX ARC (kit.helixArc): a ribbon of N short curved Beams along a helix, each layer ("glow", "core",
	--     "ink") its own set on shared nodes. Node frame = CFrame.fromMatrix(pos, tangent, tangent:Cross(radial)): X
	--     along travel on both ends of every Beam, so CurveSize0 and CurveSize1 are both POSITIVE (a negative one
	--     overshoots and leaves a bright crease at each joint); with FaceCamera off the width runs along the node's Y
	--     (the helix's axis for a level arc: a sheet wrapping a cylinder). FaceCamera is ON by default: a neon band
	--     keeps its width from any angle. TEXTURE: a Beam has no texture offset, so every segment is drawn in
	--     TextureMode Stretch with a WHOLE number of repeats (TextureLength): a texture that tiles along its length
	--     then runs through every joint without a seam, also while it scrolls (one TextureSpeed for the layer).
	--     grow / erode are tracks 0..1 of the head and the tail along the arc: the kit writes each Beam's Transparency
	--     (5 keypoints) and Enabled from them, only on a frame where they changed.
	--   * BEAM TRIO (kit.beamTrio): outer / core / ink Beams on one curve between two attachments.
	--   * FEED (kit.feed): `count` particles at `at`, then `rate` a second for `duration`, emitted by the kit from the
	--     EFFECT clock (kit.emit, so the recorder counts them): a frozen or stepped clock feeds exactly what real time
	--     would. Never Enabled + Rate (those run on real time: a preview and a take would disagree).
	-- CREDITS: the helix-of-Beam-segments ribbon (its node frame, the positive CurveSize rule, the taper and the end
	-- fades) and the readability rules behind the three band layers are adapted from the fwjelaa vault (FWJ STUDIOS)
	-- notes, CC BY 4.0. The spin group follows VFX Forge's "Spin Model". references/net-credits.md.
	-- Allocation: per play, one state table per group / arc / feed and the group's closures; per frame nothing for a
	-- group (one CFrame for the Part, one per child attachment only while its scale changes) and a feed; an arc
	-- writes one NumberSequence per Beam only on a frame where its head, its tail or its group's scale changed.
	local WHITE = Color3.new(1, 1, 1)
	local GROUP_PART: Props = {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.one * 0.1,
	}
	-- a band's layers: width x the band, the colour (the hue mixed toward white, then darkened), and the glow recipe
	-- that reads on the daylight court: a pale core that clips to white (Brightness 16, LightEmission 0), a soft wide
	-- glow behind it (Brightness 3, LightEmission 0.5), a thin dark saturated line in front
	local BAND: { [string]: { [string]: number } } = {
		glow = {
			width = 3.5,
			white = 0.25,
			dark = 1,
			Brightness = 3,
			LightEmission = 0.5,
			alpha = 0.35,
			z = 0,
		},
		core = {
			width = 1 / 3,
			white = 0.8,
			dark = 1,
			Brightness = 16,
			LightEmission = 0,
			alpha = 0,
			z = 0.05,
		},
		ink = { width = 0.1, white = 0, dark = 0.3, Brightness = 1, LightEmission = 0, alpha = 0, z = 0.1 },
	}
	BAND.outer = BAND.glow
	local HELIX_ORDER: { string } = { "glow", "core", "ink" } -- back to front
	local TRIO_ORDER: { string } = { "outer", "core", "ink" }
	local LAYER_SUFFIX: { [string]: string } = { glow = "Glow", core = "Core", ink = "Ink", outer = "Outer" }
	local ARC_KEYS = 4 -- an arc Beam's Transparency has ARC_KEYS + 1 keypoints
	local HELIX_MIN_SEGMENTS = 8 -- the default is 11 Beams a turn (22 for 2 turns), never under 8: a smooth half turn
	local MAX_BEND = 2 * math.pi / 3 -- the most one Beam segment may bend (a cubic Bezier stays a clean arc)

	local function smooth01(x: number): number
		local k = clamp01(x)
		return k * k * (3 - 2 * k)
	end

	-- studs (a number), or { heights = n } x the character's height (read once per play, as opts.maxSize does)
	local function studsOf(play: Play, v: any, default: number, where: string): number
		if v == nil then
			return default
		elseif type(v) == "number" then
			return v
		elseif type(v) == "table" and type(v.heights) == "number" then
			readCharacter(play)
			return v.heights * play.charH
		end
		error(`FxKit: {where}: studs (a number) or \{ heights = n }`, 3)
	end

	local function color3Of(v: any, default: Color3, where: string): Color3
		if v == nil then
			return default
		elseif typeof(v) == "Color3" then
			return v
		elseif
			type(v) == "table"
			and type(v[1]) == "number"
			and type(v[2]) == "number"
			and type(v[3]) == "number"
		then
			return Color3.new(v[1] / 255, v[2] / 255, v[3] / 255)
		end
		error(`FxKit: {where}: a Color3 or \{ r, g, b } in 0..255`, 3)
	end

	-- the frame a group or an arc stands in (X right, Y up, Z forward): kit.anchorFrame's, plus "ball" at e = 0
	local function frameOf(play: Play, follow: string, where: string): CFrame
		local ctx = play.ctx
		if follow == "contact" then
			return FxKit.basis(ctx.d, ctx.contact)
		elseif follow ~= "character" and follow ~= "floor" and follow ~= "ball" then
			error(`FxKit: {where}: follow "{follow}" (character, floor, contact, ball)`, 3)
		end
		local r, u, f = levelFrame(ctx)
		if follow == "ball" then
			return CFrame.fromMatrix(ctx.pathAt(0), r, u, f)
		end
		readCharacter(play)
		local pos = play.charPos
		if follow == "floor" then
			pos = Vector3.new(pos.X, floorY, pos.Z)
		end
		return CFrame.fromMatrix(pos, r, u, f)
	end

	local function listed(list: { string }, name: string): boolean
		for _, x in list do
			if x == name then
				return true
			end
		end
		return false
	end

	-- a spin group takes an attachment the kit just made: it hangs on the group's Part and scales with it
	local function adopt(st: SpinState, a: Attachment)
		if a.Parent == holder then
			a.Parent = st.part
		end
		local n = st.n + 1
		st.n = n
		st.atts[n] = a
		st.home[n] = a.CFrame
	end

	-- One layer's Beam bag: the role's defaults, then `common` (opts.props), then the layer's own table. Returns the
	-- bag (the caller adds widths and curves), its width x the band, its own Transparency (a number), its repeats and
	-- whether it is tagged a flash.
	local function bandBag(
		role: string,
		spec: BandLayer?,
		common: Props?,
		color: Color3,
		face: boolean,
		z0: number,
		where: string
	): (Props, number, number, number?, boolean)
		local d = BAND[role]
		local bag: Props = {}
		local wide, alpha = d.width, d.alpha
		local reps: number? = nil
		local flash = false
		if common then
			for k, v in common do
				bag[k] = v
			end
		end
		if spec then
			for k, v in spec do
				if k == "width" then
					wide = v
				elseif k == "repeats" then
					reps = v
				elseif k == "flash" then
					flash = v == true
				elseif type(k) == "string" and string.match(k, "^%u") ~= nil then
					bag[k] = v
				else
					error(
						`FxKit: {where}.{role}.{k}: a layer takes width, repeats, flash and Beam properties`,
						3
					)
				end
			end
		end
		if type(bag.Transparency) == "number" then
			alpha = bag.Transparency
			bag.Transparency = nil
		end
		local c = bag.Color
		if c == nil then
			local mixed = color:Lerp(WHITE, d.white)
			bag.Color = ColorSequence.new(Color3.new(mixed.R * d.dark, mixed.G * d.dark, mixed.B * d.dark))
		elseif typeof(c) ~= "ColorSequence" then
			bag.Color = ColorSequence.new(color3Of(c, WHITE, `{where}.{role}.Color`))
		end
		if bag.Brightness == nil then
			bag.Brightness = d.Brightness
		end
		if bag.LightEmission == nil then
			bag.LightEmission = d.LightEmission
		end
		if bag.LightInfluence == nil then
			bag.LightInfluence = 0
		end
		if bag.FaceCamera == nil then
			bag.FaceCamera = face
		end
		if bag.ZOffset == nil then
			bag.ZOffset = z0 + d.z
		end
		return bag, wide, alpha, reps, flash
	end

	-- grow / erode -> a track 0..1 over e: seconds from startE (a number), { t0 = , t1 = , ease = }, a list of keys,
	-- or a compiled track
	local function revealTrack(v: any, startE: number, where: string): Track?
		if v == nil then
			return nil
		elseif type(v) == "number" then
			if not (v > 0) then
				error(`FxKit: {where}: seconds (> 0), \{ t0 = , t1 = }, or a track 0..1`, 3)
			end
			return FxKit.keys({ { t = startE, v = 0 }, { t = startE + v, v = 1 } }, "number")
		elseif type(v) == "table" and (v.t0 ~= nil or v.t1 ~= nil) then
			local t0: number = if type(v.t0) == "number" then v.t0 else startE
			local t1: number = if type(v.t1) == "number" then v.t1 else t0
			if not (t1 > t0) then
				error(`FxKit: {where}: t1 must be after t0`, 3)
			end
			return FxKit.keys({ { t = t0, v = 0, ease = v.ease }, { t = t1, v = 1 } }, "number")
		end
		return trackOf(v, "number", where)
	end

	-- v2.12: a pooled invisible Part that turns about an axis, rises and scales, strictly from e (SPIN GROUPS above).
	-- Returns the group: make its children with group:emitter / beam / mesh / attachment / helixArc.
	function kit.spinGroup(name: string, spinOpts: SpinOpts?): SpinGroup
		local play = current("spinGroup")
		local o: SpinOpts = spinOpts or {}
		local follow: string = o.follow or o.anchor or "character"
		if o.axisFrame ~= nil and o.axisFrame ~= "anchor" and o.axisFrame ~= "world" then
			error(`FxKit: {name}: axisFrame "{o.axisFrame}" (anchor, world)`, 2)
		end
		if o.ease ~= nil and EASES[o.ease] == nil then
			error(`FxKit: {name}: ease "{o.ease}" (linear, outExpo, inQuad, step, outCubic, inOutCubic)`, 2)
		end
		local frame = frameOf(play, follow, name)
		local origin = frame.Position
		local shift = Vector3.zero
		if o.offset ~= nil then
			shift = frame:VectorToWorldSpace(vec3Of(o.offset, name .. ".offset"))
			origin += shift
		end
		local up, fwd = frame.YVector, frame.ZVector
		local axis = up
		if o.axis ~= nil then
			local a = vec3Of(o.axis, name .. ".axis")
			local w = if o.axisFrame == "world" then a else frame:VectorToWorldSpace(a)
			if w.Magnitude > 1e-6 then
				axis = w.Unit
			end
		end
		-- the base frame: Y = the axis, Z = the frame's forward (its up when the axis IS the forward), X = Y x Z.
		-- With the default axis it is the anchor's own frame
		local hint = if math.abs(axis:Dot(fwd)) > UP_SWITCH then up else fwd
		local bx = axis:Cross(hint).Unit
		local base = CFrame.fromMatrix(origin, bx, axis, bx:Cross(axis))
		local startE: number = o.startE or 0
		local duration: number = o.duration or math.max(play.done - startE, 1 / 60)
		if not (duration > 0) then
			error(`FxKit: {name}: duration {duration} (s, > 0)`, 2)
		end
		local tps: number = o.tps or 0
		local keys: SpinKeys = o.keys or {}
		local spinT = trackOf(keys.Spin, "number", name .. ".keys.Spin")
		if spinT == nil and o.ease ~= nil then -- the speed curve: 0 -> tps x duration turns, eased
			spinT = FxKit.keys({
				{ t = startE, v = 0, ease = o.ease },
				{ t = startE + duration, v = 360 * tps * duration },
			}, "number")
		end
		local riseT = trackOf(keys.Rise, "number", name .. ".keys.Rise")
		local riseRate = 0
		if riseT == nil and o.rise ~= nil then
			if type(o.rise) == "number" then
				riseRate = o.rise
			else
				riseT = trackOf(o.rise, "number", name .. ".rise")
			end
		end
		local scale0: number = o.scale0 or 1
		local scale1: number = o.scale1 or scale0
		local scaleT = trackOf(keys.Scale, "number", name .. ".keys.Scale")
		if scaleT == nil and scale1 ~= scale0 then
			scaleT = FxKit.keys({
				{ t = startE, v = scale0, ease = o.scaleEase or "outCubic" },
				{ t = startE + duration, v = scale1 },
			}, "number")
		end

		local rec = take("part", "Part", name)
		local part = rec.inst :: Part
		local bag = table.clone(GROUP_PART)
		bag.CFrame = base
		applyBag(part, "Part", bag, name)
		setParent(part, if play.silent then shelf else holder)
		hold(play, rec, play.silent)
		local st: SpinState = {
			name = name,
			part = part,
			follow = follow,
			ball = follow == "ball",
			shift = shift,
			base = base,
			axis = axis,
			startE = startE,
			tps = tps,
			phase = o.phase or 0,
			riseRate = riseRate,
			scale0 = scale0,
			spinT = spinT,
			riseT = riseT,
			scaleT = scaleT,
			angleNow = o.phase or 0,
			riseNow = 0,
			scaleNow = scale0,
			rel = CFrame.identity,
			atts = {},
			home = {},
			n = 0,
			scaleDone = 1,
			vols = {},
			volAtt = {},
			nv = 0,
		}
		rec.spin = st
		table.insert(play.groups, rec)

		local g = {} :: any
		g.name, g.part = name, part
		function g.emitter(_self: SpinGroup, n: string, props: Props, at: CFrame?, tags: Tags?, volume: any?)
			local own = props
			if props.LockedToPart == nil then -- the particles ride the group
				own = table.clone(props)
				own.LockedToPart = true
			end
			local e, a = kit.emitter(n, own, at, tags)
			adopt(st, a)
			if volume ~= nil then -- its own invisible Part: the volume its Shape fills (an Attachment is one point)
				local muted = isMuted(play, tags)
				local vrec = take("part", "Part", n .. "Volume")
				local vpart = vrec.inst :: Part
				local vbag = table.clone(GROUP_PART)
				vbag.Size = vec3Of(volume, n .. ".volume")
				vbag.CFrame = part.CFrame * a.CFrame
				applyBag(vpart, "Part", vbag, n)
				setParent(vpart, if muted then shelf else holder)
				hold(play, vrec, muted)
				vrec.volOf = n
				setParent(e, vpart)
				recOf[e].volPart = vpart
				local nv = st.nv + 1
				st.nv = nv
				st.vols[nv], st.volAtt[nv] = vpart, a
			end
			return e, a
		end
		function g.beam(
			_self: SpinGroup,
			n: string,
			props: Props,
			a0: Attachment?,
			a1: Attachment?,
			tags: Tags?
		)
			local b, x0, x1 = kit.beam(n, props, a0, a1, tags)
			if not (a0 and a1) then -- its own pair rides the group (given ones ride what made them)
				adopt(st, x0)
				adopt(st, x1)
			end
			return b, x0, x1
		end
		function g.mesh(_self: SpinGroup, n: string, key: string, props: Props, mo: MeshOpts?, tags: Tags?)
			local p = kit.mesh(n, key, props, mo, tags)
			local mrec = if p then recOf[p] else nil
			if mrec and mrec.mesh then
				mrec.mesh.group = st
			end
			return p
		end
		function g.attachment(_self: SpinGroup, n: string, cf: CFrame?)
			local a = kit.attachment(n, cf)
			adopt(st, a)
			return a
		end
		function g.helixArc(self: SpinGroup, n: string, ho: HelixOpts?)
			local own: HelixOpts = if ho then table.clone(ho) else {}
			own.group = self
			return kit.helixArc(n, own)
		end
		function g.cframe(_self: SpinGroup): CFrame
			return part.CFrame
		end
		function g.angle(_self: SpinGroup): number
			return st.angleNow
		end
		return g :: SpinGroup
	end

	-- v2.12: a ribbon of short curved Beams along a helix, in up to three layers (HELIX ARC above). The shape is fixed
	-- at build; grow / erode and a spin group move it.
	function kit.helixArc(name: string, helixOpts: HelixOpts?): HelixArc
		local play = current("helixArc")
		local o: HelixOpts = helixOpts or {}
		local gst: SpinState? = nil
		local frame: CFrame
		local group = o.group
		if group ~= nil then
			local grec = recOf[group.part]
			gst = if grec and grec.owner == play then grec.spin else nil
			if gst == nil then
				error(`FxKit: {name}: group is not a spin group of this play (kit.spinGroup)`, 2)
			end
			frame = CFrame.identity
		else
			frame = frameOf(play, o.follow or o.anchor or "character", name)
		end
		if o.offset ~= nil then
			frame *= CFrame.new(vec3Of(o.offset, name .. ".offset"))
		end
		frame *= CFrame.Angles(0, math.rad(o.tiltDir or 0), 0) * CFrame.Angles(math.rad(o.tilt or 0), 0, 0)
		local turns: number = o.turns or 0.5
		if o.dir ~= nil and o.dir ~= 1 and o.dir ~= -1 then
			error(`FxKit: {name}: dir {o.dir} (1 or -1)`, 2)
		end
		if not (math.abs(turns) > 1e-6) then
			error(`FxKit: {name}: turns {turns} (the arc's length in turns, not 0)`, 2)
		end
		local sweep = (o.dir or 1) * 2 * math.pi * turns
		local phase = math.rad(o.phase or 0)
		local both = o.radius
		local r0 = studsOf(play, if o.radius0 ~= nil then o.radius0 else both, 3, name .. ".radius0")
		local r1 = studsOf(play, if o.radius1 ~= nil then o.radius1 else both, r0, name .. ".radius1")
		local hBoth = o.height
		local h0 = studsOf(play, if o.height0 ~= nil then o.height0 else hBoth, 0, name .. ".height0")
		local h1 = studsOf(play, if o.height1 ~= nil then o.height1 else hBoth, h0, name .. ".height1")
		local n: number = o.segments or math.max(HELIX_MIN_SEGMENTS, math.ceil(11 * math.abs(turns) - 1e-9))
		if type(n) ~= "number" or n < 1 or n ~= math.floor(n) then
			error(`FxKit: {name}: segments {n} (a whole number, 1 or more)`, 2)
		end
		local bend = math.abs(sweep) / n
		if bend > MAX_BEND + 1e-9 then
			error(
				`FxKit: {name}: {n} segments for {turns} turns: one Beam bends at most 120 degrees (give it more segments)`,
				2
			)
		end
		local width = studsOf(play, o.width, 1, name .. ".width")
		local taper0: number, taper1: number = o.taper0 or 0.3, o.taper1 or 0.3
		local span = math.max(o.taperSpan or 0.35, 1e-3)
		local fadeTail, fadeHead = 0.2, 0.2
		local fade = o.fade
		if type(fade) == "number" then
			fadeTail, fadeHead = fade, fade
		elseif type(fade) == "table" then
			fadeTail, fadeHead = fade[1] or 0.2, fade[2] or 0.2
		elseif fade ~= nil then
			error(`FxKit: {name}: fade (a share of the arc, or \{ tail, head })`, 2)
		end
		local startE: number = o.startE or 0

		-- the nodes: pos on the helix, X = the tangent (along travel), Y = tangent x radial
		local nodes: { Attachment } = table.create(n + 1)
		local speed: { number } = table.create(n + 1) -- |dP/ds| at each node
		for i = 0, n do
			local s = i / n
			local th = phase + sweep * s
			local c, sn = math.cos(th), math.sin(th)
			local rho = Vector3.new(c, 0, -sn)
			local tau = Vector3.new(-sn, 0, -c)
			local radius = r0 + (r1 - r0) * s
			local pos = rho * radius + Vector3.new(0, h0 + (h1 - h0) * s, 0)
			local dP = rho * (r1 - r0) + tau * (radius * sweep) + Vector3.new(0, h1 - h0, 0)
			local len = dP.Magnitude
			local tangent = if len > 1e-6 then dP / len else tau
			local y = tangent:Cross(rho)
			y = if y.Magnitude > 1e-6 then y.Unit else Vector3.yAxis
			local a = kit.attachment(name .. "N" .. i, frame * CFrame.fromMatrix(pos, tangent, y))
			if gst then
				adopt(gst, a)
			end
			nodes[i + 1] = a
			speed[i + 1] = len
		end
		-- the handles of each segment's cubic Bezier: (4 / 3) tan(bend / 4) x the radius for a circle's arc
		local k = if bend > 1e-3 then (4 / 3) * math.tan(bend / 4) / bend else 1 / 3
		local curve0: { number }, curve1: { number } = table.create(n), table.create(n)
		for i = 1, n do
			curve0[i] = speed[i] / n * k
			curve1[i] = speed[i + 1] / n * k
		end
		local function widthAt(s: number): number
			return width
				* (taper0 + (1 - taper0) * smooth01(s / span))
				* (taper1 + (1 - taper1) * smooth01((1 - s) / span))
		end

		local want: { string } = o.layers or HELIX_ORDER
		for _, lname in want do
			if not listed(HELIX_ORDER, lname) then
				error(`FxKit: {name}: layer "{lname}" (glow, core, ink)`, 2)
			end
		end
		local color = color3Of(o.color, WHITE, name .. ".color")
		local face = o.faceCamera ~= false
		local z0: number = o.zOffset or 0
		local scale = if gst then gst.scaleNow else 1
		local h: HelixState = {
			name = name,
			n = n,
			layers = {},
			group = gst,
			startE = startE,
			endE = o.endE or math.huge,
			growT = revealTrack(o.grow, startE, name .. ".grow"),
			erodeT = revealTrack(o.erode, startE, name .. ".erode"),
			edge = math.max(o.edge or 0.08, 1e-3),
			fadeTail = fadeTail,
			fadeHead = fadeHead,
			curve0 = curve0,
			curve1 = curve1,
			turns = turns,
			headNow = 0,
			tailNow = 0,
			doneHead = 0 / 0,
			doneTail = 0 / 0,
			doneScale = scale,
		}
		local beams: { [string]: { Beam } } = {}
		for _, lname in HELIX_ORDER do -- back to front, whatever order the Look listed them in
			if listed(want, lname) then
				local bag, wide, alpha, reps, flash =
					bandBag(lname, (o :: any)[lname], o.props, color, face, z0, name)
				if bag.Transparency ~= nil then
					error(
						`FxKit: {name}.{lname}.Transparency: one number (the kit writes the fade, grow and erode)`,
						2
					)
				end
				local continuous = true
				local per = 1
				if bag.TextureMode == nil and bag.TextureLength == nil then
					per = math.max(1, math.floor((reps or n) / n + 0.5))
					if reps ~= nil and reps < n then
						-- fewer repeats than segments: the stroke would have to span several Beams, and a Beam has
						-- no texture offset, so it restarts on every segment. Said, and the row is honest about it
						continuous = false
						if not play.silent then
							sayOnce(
								`helix-repeats:{play.look.name}:{name}:{lname}`,
								`FxKit: {name}.{lname}: repeats {reps} is under its {n} segments: a Beam has no texture offset, so the texture restarts on every segment (it draws {n} repeats, and the row says continuous false). Use repeats >= segments with a texture that tiles along its length, or fewer segments (segments = {math.max(
									1,
									math.floor(reps)
								)})`
							)
						end
					end
					bag.TextureMode = Enum.TextureMode.Stretch
					bag.TextureLength = per
				else -- the Look's own mapping: continuous only in Stretch with a whole number of repeats
					local len = bag.TextureLength
					per = if type(len) == "number" then len else 1
					continuous = bag.TextureMode == Enum.TextureMode.Stretch
						and per >= 1
						and per == math.floor(per)
				end
				bag.Enabled = false -- the kit draws it from its window, grow and erode
				bag.Transparency = NumberSequence.new(1)
				local layer: HelixLayer = {
					name = lname,
					recs = table.create(n),
					alpha0 = alpha,
					reps = per,
					continuous = continuous,
				}
				local list: { Beam } = table.create(n)
				local tags: Tags? = if flash then { flash = true } else nil
				for i = 1, n do
					bag.Width0 = widthAt((i - 1) / n) * wide
					bag.Width1 = widthAt(i / n) * wide
					bag.CurveSize0 = curve0[i] * scale
					bag.CurveSize1 = curve1[i] * scale
					local b = kit.beam(name .. LAYER_SUFFIX[lname] .. i, bag, nodes[i], nodes[i + 1], tags)
					local brec = recOf[b]
					brec.hx, brec.hxLayer, brec.hxI = h, layer, i
					layer.recs[i] = brec
					list[i] = b
				end
				table.insert(h.layers, layer)
				beams[lname] = list
			end
		end
		table.insert(play.helixes, h)
		return { name = name, segments = n, nodes = nodes, beams = beams }
	end

	-- v2.12: outer / core / ink Beams on ONE curve between two attachments (kit.attachment / group:attachment): the
	-- curved Beam trio of a slash or a ring. The layers share the curve, so they cannot drift apart.
	function kit.beamTrio(name: string, a0: Attachment, a1: Attachment, trioOpts: TrioOpts?): BeamTrio
		local play = current("beamTrio")
		local o: TrioOpts = trioOpts or {}
		if typeof(a0) ~= "Instance" or typeof(a1) ~= "Instance" then
			error(`FxKit: {name}: beamTrio needs two attachments (kit.attachment / group:attachment)`, 2)
		end
		local w0 = studsOf(play, o.width, 1, name .. ".width")
		local w1 = studsOf(play, o.width1, w0, name .. ".width1")
		local fade: number = o.fade or 0
		if fade < 0 or fade >= 0.5 then
			error(`FxKit: {name}: fade {fade} (a share of the curve at each end, under 0.5)`, 2)
		end
		local want: { string } = o.layers or TRIO_ORDER
		for _, lname in want do
			if not listed(TRIO_ORDER, lname) then
				error(`FxKit: {name}: layer "{lname}" (outer, core, ink)`, 2)
			end
		end
		local color = color3Of(o.color, WHITE, name .. ".color")
		local trio: BeamTrio = { name = name, outer = nil, core = nil, ink = nil, beams = {} }
		play.trios += 1
		for _, lname in TRIO_ORDER do
			if listed(want, lname) then
				local bag, wide, alpha, reps, flash = bandBag(
					lname,
					(o :: any)[lname],
					o.props,
					color,
					o.faceCamera ~= false,
					o.zOffset or 0,
					name
				)
				bag.Width0, bag.Width1 = w0 * wide, w1 * wide
				if bag.CurveSize0 == nil then
					bag.CurveSize0 = o.curve0 or 0
				end
				if bag.CurveSize1 == nil then
					bag.CurveSize1 = o.curve1 or 0
				end
				if bag.Segments == nil then
					bag.Segments = o.segments or 16
				end
				if reps ~= nil then
					bag.TextureMode = Enum.TextureMode.Stretch
					bag.TextureLength = reps
				end
				if bag.Transparency == nil then
					bag.Transparency = if fade > 0
						then NumberSequence.new({
							NumberSequenceKeypoint.new(0, 1),
							NumberSequenceKeypoint.new(fade, alpha),
							NumberSequenceKeypoint.new(1 - fade, alpha),
							NumberSequenceKeypoint.new(1, 1),
						})
						else NumberSequence.new(alpha)
				end
				local b = kit.beam(
					name .. LAYER_SUFFIX[lname],
					bag,
					a0,
					a1,
					if flash then { flash = true } else nil
				)
				local brec = recOf[b]
				brec.trio, brec.trioLayer = name, lname
				table.insert(trio.beams, b);
				(trio :: any)[lname] = b
			end
		end
		return trio
	end

	-- v2.12: a fed burst: `count` particles at `at`, then `rate` a second for `duration`, emitted by the kit from the
	-- effect clock (FEED above). The burst is on screen for duration + the emitter's Lifetime. Returns the total.
	function kit.feed(emitter: ParticleEmitter, feedOpts: FeedOpts?): number
		local play = current("feed")
		local rec = recOf[emitter]
		if rec == nil or rec.kind ~= "emitter" or rec.owner ~= play then
			error("FxKit: kit.feed takes an emitter this Look made (kit.emitter / group:emitter)", 2)
		end
		if rec.feed ~= nil then
			error(`FxKit: {rec.name}: fed twice (one kit.feed per emitter)`, 2)
		end
		local o: FeedOpts = feedOpts or {}
		local count: number, rate: number, duration: number = o.count or 0, o.rate or 0, o.duration or 0
		if count < 0 or rate < 0 or duration < 0 or count ~= math.floor(count) then
			error(`FxKit: {rec.name}: feed count (a whole number), rate and duration are 0 or more`, 2)
		end
		-- the feed is the only source: the engine's own Rate (20 by default) and Enabled run on REAL time and would
		-- emit on top of it, differently in a preview and in a take
		if emitter.Rate ~= 0 then
			if not play.silent and (rec.inst :: ParticleEmitter).Rate ~= 20 then
				sayOnce(
					`feed-rate:{play.look.name}:{rec.name}`,
					`FxKit: {rec.name}: kit.feed sets its Rate {emitter.Rate} to 0 (a fed emitter emits from the effect clock only; put the per-second count in feed's rate)`
				)
			end
			emitter.Rate = 0
		end
		if emitter.Enabled then
			emitter.Enabled = false
		end
		local f: FeedState = {
			emitter = emitter,
			count = count,
			rate = rate,
			duration = duration,
			at = o.at or 0,
			total = count + math.floor(rate * duration + 1e-6),
			sent = 0,
		}
		rec.feed = f
		table.insert(play.feeds, f)
		return f.total
	end

	-- ------------------------------------------------------------------------------ v2.13: alive surfaces
	-- ALIVE SURFACES (references/net-fxkit.md 9f; all opt-in: a Look that calls none of this is drawn, and snapshots,
	-- byte for byte as before). Read from two owner-supplied answer keys, a sun and a crescent slash
	-- (references/net-answer-key-sun_env.md, net-answer-key-crescent_warp.md; references/net-credits.md):
	--   * CROSSFADE (kit.crossfade): a cloud, an aura, a sun, a shell or a blade's body is NOT one sprite that spins
	--     (that reads as dead). It is a STACK of layers, each an emitter of long-lived, nearly static copies of one
	--     texture at random rotations, each copy fading in and out (and swelling a little), fed at a steady rate so
	--     `copies` of them overlap at any moment: the surface boils and never freezes. Rate = copies / the mean
	--     lifetime. The layers have ROLES a hair apart in depth (ZOffset: front nearest): "front" a bright clean layer,
	--     "glow" its additive twin (LightEmission 1), "back" a darker tint of the same hue at a low Brightness. One
	--     hue: white textures tinted by Color, light and dark from Brightness and the tint. The role presets are for
	--     NET's DAYLIGHT court (no scene bloom): the glow comes from Brightness and layering.
	--     The kit feeds every layer from the EFFECT clock (Rate 0, never Enabled: kit.emit, so the recorder counts
	--     them), half the copies at startE and then the rate, each layer a share of a beat after the last. A random
	--     rotation is SEEDED on the kit's side: the angles are drawn from the play's stream at build (kit.rand) and
	--     each copy is REQUESTED at its own (Rotation is written, then one particle emitted), so a re-run asks for
	--     the same surface. That the engine reads Rotation at Emit time is a Studio test owed; if it does not, the
	--     copies still get random angles from the range, unseeded. A Rotation given in `props` or in a layer's table
	--     is the range (NumberRange 0 .. 0: every copy unturned). Deterministic: the midpoint, emitted in whole steps. The steady feed stops a lifetime
	--     before the play ends and the kit CLEARS a crossfade emitter when its play is hidden (ParticleEmitter:Clear;
	--     opts.clear in tests): nothing is left on screen.
	--     facing = "flat": Orientation VelocityPerpendicular with a near-zero Speed along the attachment's +Y, which
	--     the kit points along `normal`: a sheet that lies in a plane (a ground crescent). A sheet whose normal is
	--     exactly the world's up is tilted 0.1 degree (the engine bug net_lint's perp-level names).
	--   * BEAM SMEAR (kit.beamSmear): N straight Beams between two attachments, FaceCamera off, each with its own
	--     TextureSpeed and TextureLength (the textures slide past each other: motion with no flipbook), a ZOffset step
	--     apart, a ColorSequence from a light tint through the hue to a dark one, and a Transparency window (clear at
	--     the head end, shown for a stretch, a long fade). Roles: "dim" (a dark normal-blend body), "bright", "glow"
	--     (additive, in front).
	-- CREDITS: both answer keys are the owner's; the crescent's textures came from the ZonitoVisuals texture-library
	-- plugin and the sun was made with the Eclipse animator plugin (references/net-credits.md). No asset of either is
	-- in the kit: mechanics and numbers only.
	-- Allocation: per play, one state table per crossfade layer (plus its seeded angles: one number per copy) and the
	-- handle; per frame nothing while no copy is due; per seeded copy emitted one NumberRange (a value). A smear is
	-- made at build and never stepped.
	local EMPTY: { [string]: any } = table.freeze({})
	-- a crossfade layer's role: the look that reads on the daylight court, all overridable per layer
	local CROSS: { [string]: { [string]: number } } = {
		back = { Brightness = 0.6, LightEmission = 0, white = 0, dark = 0.55, alpha = 0.15, size = 0.95 },
		glow = { Brightness = 1.5, LightEmission = 1, white = 0, dark = 1, alpha = 0.3, size = 1.1 },
		front = { Brightness = 6, LightEmission = 0, white = 0.15, dark = 1, alpha = 0, size = 1 },
	}
	local CROSS_ORDER: { string } = { "back", "glow", "front" } -- back to front: the front is nearest
	local CROSS_SUFFIX: { [string]: string } = { back = "Back", glow = "Glow", front = "Front" }
	local CROSS_KEYS: { [string]: boolean } = {
		role = true,
		name = true,
		texture = true,
		scale = true,
		grow = true,
		copies = true,
		prefill = true,
		lifetime = true,
		tint = true,
		dark = true,
		alpha = true,
		fadeIn = true,
		fadeOut = true,
		rotation = true,
		rotSpeed = true,
		zOffset = true,
		warp = true,
		detail = true,
		erosion = true,
		fallback = true,
		flash = true,
	}
	local CROSS_LIFE = 2 -- s: a copy's life when the Look gives none
	local CROSS_COPIES = 6 -- alive per layer
	local CROSS_SPEED = 0.001 -- studs/s: nearly static (flat needs a direction: never 0)
	local PERP_TILT = 0.1 -- degrees: a flat sheet is never exactly level (net_lint perp-level)
	-- a smear layer's role
	local SMEAR: { [string]: { [string]: number } } = {
		dim = { Brightness = 0.15, LightEmission = 0, alpha = 0, width = 1 },
		bright = { Brightness = 2, LightEmission = 0, alpha = 0, width = 0.85 },
		glow = { Brightness = 0.4, LightEmission = 1, alpha = 0.2, width = 0.85 },
	}
	local SMEAR_KEYS: { [string]: boolean } = {
		role = true,
		width = true,
		speed = true,
		length = true,
		texture = true,
		window = true,
		alpha = true,
		flash = true,
	}
	local SMEAR_LAYERS = 5
	local SMEAR_WINDOW: { number } = { 0, 0.13, 0.42, 1 }

	-- Transparency along a Beam or over a copy's life: 1 up to a, `alpha` from b to c, 1 from d (0 <= a <= b <= c <=
	-- d <= 1). a = b = 0 starts shown, c = d = 1 ends shown; two keypoints never share a time.
	local function windowSeq(w: any, alpha: number, where: string): NumberSequence
		if type(w) ~= "table" or #w ~= 4 then
			error(`FxKit: {where}: a window is \{ a, b, c, d } (0 <= a <= b <= c <= d <= 1)`, 3)
		end
		local a: number, b: number, c: number, d: number = w[1], w[2], w[3], w[4]
		if
			type(a) ~= "number"
			or type(b) ~= "number"
			or type(c) ~= "number"
			or type(d) ~= "number"
			or a < 0
			or b < a
			or c < b
			or d < c
			or d > 1
		then
			error(`FxKit: {where}: a window is \{ a, b, c, d } (0 <= a <= b <= c <= d <= 1)`, 3)
		end
		local keys: { NumberSequenceKeypoint } = {}
		local function add(t: number, v: number)
			local last = keys[#keys]
			if last and t <= last.Time then
				t = last.Time + 1e-3
				if t > 1 then
					keys[#keys] = NumberSequenceKeypoint.new(last.Time, v)
					return
				end
			end
			table.insert(keys, NumberSequenceKeypoint.new(t, v))
		end
		if not (a == 0 and b == 0) then
			if a > 0 then
				add(0, 1)
			end
			add(a, 1)
		end
		if b > 0 and #keys == 0 then
			add(0, 1)
		end
		add(b, alpha)
		if c - b > 1e-6 then -- (two keypoints an ulp apart are one)
			add(c, alpha)
		end
		if not (c == 1 and d == 1) then
			add(d, 1)
		end
		local last = keys[#keys]
		if last.Time < 1 then
			add(1, last.Value)
		end
		return NumberSequence.new(keys)
	end

	-- a number, or { lo, hi }
	local function pairOf(v: any, lo: number, hi: number, where: string): (number, number)
		if v == nil then
			return lo, hi
		elseif type(v) == "number" then
			return v, v
		elseif type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" then
			return v[1], v[2]
		end
		error(`FxKit: {where}: a number or \{ lo, hi }`, 3)
	end

	-- v2.13: what this client's engine can do (CAPS / WARP above). The same frozen table every call.
	function kit.caps(): Caps
		return capsOf()
	end

	-- v2.13: Warp / Detail / AlphaErosion on an emitter this Look made, or the fallback where the engine has none.
	-- The same as `warp = ` / `detail = ` / `erosion = ` / `fallback = ` in the emitter's bag. Returns the report.
	function kit.warp(emitter: ParticleEmitter, warpOpts: WarpOpts): WarpReport
		local play = current("warp")
		local rec = recOf[emitter]
		if rec == nil or rec.kind ~= "emitter" or rec.owner ~= play then
			error("FxKit: kit.warp takes an emitter this Look made (kit.emitter / group:emitter)", 2)
		end
		if rec.warp ~= nil then
			error(
				`FxKit: {rec.name}: warped twice (one kit.warp per emitter, or warp / detail in its bag)`,
				2
			)
		end
		if type(warpOpts) ~= "table" then
			error(`FxKit: {rec.name}: kit.warp(emitter, \{ warp = , detail = , erosion = , fallback = })`, 2)
		end
		for k in warpOpts :: any do
			if not WARP_KEYS[k] then
				error(
					`FxKit: {rec.name}: kit.warp takes warp, detail, erosion and fallback (got {tostring(k)})`,
					2
				)
			end
		end
		local st = applyWarp(play, rec, warpOpts, rec.name)
		rec.warp = st
		return st
	end

	-- v2.13: an ALIVE layer stack (CROSSFADE above): per layer one emitter of long-lived, nearly static copies that
	-- cross-fade, fed from the effect clock. Returns the stack: its layers back to front, each with its emitter.
	function kit.crossfade(name: string, crossOpts: CrossfadeOpts?): Crossfade
		local play = current("crossfade")
		local o: CrossfadeOpts = crossOpts or {}
		local group = o.group
		local gst: SpinState? = nil
		local frame: CFrame
		if group ~= nil then
			local grec = recOf[group.part]
			gst = if grec and grec.owner == play then grec.spin else nil
			if gst == nil then
				error(`FxKit: {name}: group is not a spin group of this play (kit.spinGroup)`, 2)
			end
			frame = CFrame.identity
		elseif o.at ~= nil then
			if typeof(o.at) ~= "CFrame" then
				error(`FxKit: {name}: at is a CFrame (a world frame)`, 2)
			end
			frame = o.at :: CFrame
		else
			frame = frameOf(play, o.follow or o.anchor or "character", name)
		end
		if o.offset ~= nil then
			frame *= CFrame.new(vec3Of(o.offset, name .. ".offset"))
		end
		local facing: string = o.facing or "camera"
		if facing ~= "camera" and facing ~= "flat" then
			error(`FxKit: {name}: facing "{facing}" (camera, flat)`, 2)
		end
		local flat = facing == "flat"
		if flat then
			local normal = Vector3.yAxis
			if o.normal ~= nil then
				local nv = vec3Of(o.normal, name .. ".normal")
				if nv.Magnitude > 1e-6 then
					normal = nv.Unit
				end
			end
			-- the attachment's +Y (the emission direction: what a VelocityPerpendicular sprite faces) along the normal
			local ref = if math.abs(normal.Z) > UP_SWITCH then Vector3.xAxis else Vector3.zAxis
			local x = normal:Cross(ref).Unit
			frame *= CFrame.fromMatrix(Vector3.zero, x, normal, x:Cross(normal))
			local world = if gst then gst.base * frame else frame
			if math.abs(math.abs(world.YVector.Y) - 1) < 1e-6 then
				frame *= CFrame.Angles(math.rad(PERP_TILT), 0, 0)
			end
		elseif o.normal ~= nil or o.lift ~= nil then
			error(`FxKit: {name}: normal and lift are for facing = "flat"`, 2)
		end
		local size = studsOf(play, o.size, 4, name .. ".size")
		local function positive(v: any, default: number, what: string): number
			if v == nil then
				return default
			elseif type(v) ~= "number" or v ~= v or not (v > 0) then
				error(`FxKit: {what}: a number over 0 (got {tostring(v)})`, 3)
			end
			return v
		end
		local grow = positive(o.grow, 1, name .. ".grow")
		local copies = positive(o.copies, CROSS_COPIES, name .. ".copies")
		local lifeSaid = false -- "a copy outlives the stack" is said once per stack, not per layer
		local fadeIn: number, fadeOut: number = o.fadeIn or 0.25, o.fadeOut or 0.35
		local z0: number, zStep: number = o.zOffset or 0, o.zStep or 0.05
		local lift: number = o.lift or 0
		local startE: number = o.startE or 0
		local window = (o.endE or play.done) - startE
		local color = color3Of(o.color, WHITE, name .. ".color")
		local textures = o.textures
		if textures ~= nil and (type(textures) ~= "table" or #textures == 0) then
			error(`FxKit: {name}: textures is a list of content ids (kit.tex("key"))`, 2)
		end

		local function lifeOf(v: any, where: string): (number, number)
			if v == nil then
				return CROSS_LIFE, CROSS_LIFE
			elseif type(v) == "number" and v > 0 then
				return v, v
			elseif typeof(v) == "NumberRange" and v.Min > 0 then
				return v.Min, v.Max
			elseif
				type(v) == "table"
				and type(v[1]) == "number"
				and type(v[2]) == "number"
				and v[1] > 0
				and v[2] >= v[1]
			then
				return v[1], v[2]
			end
			error(`FxKit: {where}: seconds (over 0) or \{ lo, hi }`, 3)
		end
		local function rotOf(v: any, where: string): (number, number)
			if v == nil or v == "random" then
				return -180, 180
			end
			return pairOf(v, 0, 0, where)
		end

		-- the layers, back to front whatever order the Look lists them in (a role keeps its listed order)
		local listIn: { any } = o.layers or CROSS_ORDER
		if type(listIn) ~= "table" or #listIn == 0 then
			error(`FxKit: {name}: layers is a list of roles or layer tables (front, glow, back)`, 2)
		end
		local specs: { any }, roles: { string } = {}, {}
		for _, want in CROSS_ORDER do
			for _, item in listIn do
				local role: any = if type(item) == "string"
					then item
					elseif type(item) == "table" then item.role or "front"
					else nil
				if type(role) ~= "string" or CROSS[role] == nil then
					error(`FxKit: {name}: layer role "{tostring(role)}" (front, glow, back)`, 2)
				end
				if role == want then
					table.insert(specs, if type(item) == "table" then item else EMPTY)
					table.insert(roles, role)
				end
			end
		end
		local n = #specs
		local stack: Crossfade = {
			name = name,
			layers = {},
			emitters = {},
			front = nil,
			glow = nil,
			back = nil,
			copies = 0,
			total = 0,
		}
		local seen: { [string]: number } = {}
		for k = 1, n do
			local spec, role = specs[k], roles[k]
			local d = CROSS[role]
			local count = (seen[role] or 0) + 1
			seen[role] = count
			local lname = name
				.. (
					if type(spec.name) == "string"
						then spec.name
						else CROSS_SUFFIX[role] .. (if count > 1 then tostring(count) else "")
				)
			local bag: Props = {}
			if o.props then
				for p, v in o.props do
					bag[p] = v
				end
			end
			for key, v in spec do
				if type(key) == "string" and string.match(key, "^%u") ~= nil then
					bag[key] = v
				elseif not CROSS_KEYS[key] then
					error(
						`FxKit: {lname}.{tostring(key)}: a layer takes role, name, texture, scale, grow, copies, prefill, lifetime, tint, dark, alpha, fadeIn, fadeOut, rotation, rotSpeed, zOffset, warp, detail, erosion, fallback, flash and ParticleEmitter properties`,
						2
					)
				end
			end
			local tex: any = bag.Texture
			if tex == nil then
				tex = spec.texture
				if tex == nil and textures then
					tex = textures[(k - 1) % #textures + 1]
				end
				if tex == nil then
					tex = o.texture
				end
			end
			if tex == "" then -- a key that is not uploaded yet: that layer is not made (kit.tex's rule)
				if not play.silent then
					sayOnce(
						`crossfade-texture:{play.look.name}:{lname}`,
						`FxKit: {lname}: its texture has no id yet (kit.tex gave ""): the layer is skipped`
					)
				end
				continue
			end
			if tex ~= nil then
				bag.Texture = tex
			end
			positive(spec.copies, copies, lname .. ".copies")
			local lifeLo, lifeHi =
				lifeOf(if spec.lifetime ~= nil then spec.lifetime else o.lifetime, lname .. ".lifetime")
			local mean = (lifeLo + lifeHi) / 2
			local lsize = size * positive(spec.scale, d.size, lname .. ".scale")
			local lgrow = positive(spec.grow, grow, lname .. ".grow")
			local alpha: number = spec.alpha or o.alpha or d.alpha
			local fi: number, fo: number = spec.fadeIn or fadeIn, spec.fadeOut or fadeOut
			if fi < 0 or fo < 0 or fi + fo > 1 + 1e-9 then
				error(
					`FxKit: {lname}: fadeIn {fi} + fadeOut {fo} are shares of a copy's life (0 or more, 1 together)`,
					2
				)
			end
			local rotLo, rotHi =
				rotOf(if spec.rotation ~= nil then spec.rotation else o.rotation, lname .. ".rotation")
			local given = bag.Rotation -- a Rotation in `props` or in the layer's table IS the range (0 .. 0: unturned)
			if given ~= nil then
				if typeof(given) ~= "NumberRange" then
					error(`FxKit: {lname}.Rotation: a NumberRange (kit.range), or use rotation = `, 2)
				end
				rotLo, rotHi = given.Min, given.Max
			end
			if bag.Color == nil then
				local tint = spec.tint
				if tint ~= nil then
					bag.Color = if typeof(tint) == "ColorSequence"
						then tint
						else ColorSequence.new(color3Of(tint, WHITE, lname .. ".tint"))
				else
					local dark: number = spec.dark or d.dark
					local mixed = color:Lerp(WHITE, d.white)
					bag.Color = ColorSequence.new(Color3.new(mixed.R * dark, mixed.G * dark, mixed.B * dark))
				end
			end
			if bag.Brightness == nil then
				bag.Brightness = d.Brightness
			end
			if bag.LightEmission == nil then
				bag.LightEmission = d.LightEmission
			end
			if bag.LightInfluence == nil then
				bag.LightInfluence = 0
			end
			if bag.ZOffset == nil then
				bag.ZOffset = spec.zOffset or (z0 + (k - 1) * zStep)
			end
			if bag.Size == nil then
				bag.Size = if lgrow == 1
					then NumberSequence.new(lsize)
					else NumberSequence.new(lsize, lsize * lgrow)
			end
			if bag.Transparency == nil then
				-- (max: 1 - fo may land an ulp under fi when the two add up to 1, e.g. 0.1 + 0.9)
				bag.Transparency = windowSeq({ 0, fi, math.max(fi, 1 - fo), 1 }, alpha, lname)
			end
			bag.Lifetime = NumberRange.new(lifeLo, lifeHi)
			if bag.Speed == nil then
				bag.Speed = NumberRange.new(o.speed or CROSS_SPEED)
			end
			if bag.Rotation == nil then
				bag.Rotation = NumberRange.new(math.min(rotLo, rotHi), math.max(rotLo, rotHi))
			end
			if bag.RotSpeed == nil then
				local rs = if spec.rotSpeed ~= nil then spec.rotSpeed else o.rotSpeed
				if rs ~= nil then
					local rsLo, rsHi = pairOf(rs, 0, 0, lname .. ".rotSpeed")
					bag.RotSpeed = NumberRange.new(math.min(rsLo, rsHi), math.max(rsLo, rsHi))
				end
			end
			if bag.Orientation == nil then
				bag.Orientation = if flat
					then Enum.ParticleOrientation.VelocityPerpendicular
					else Enum.ParticleOrientation.FacingCamera
			end
			if bag.LockedToPart == nil and o.locked ~= nil then
				bag.LockedToPart = o.locked
			end
			bag.Rate = 0 -- the kit feeds it from the effect clock: never the engine's own Rate / Enabled (real time)
			bag.Enabled = false
			local w = if spec.warp ~= nil then spec.warp else o.warp
			local dt = if spec.detail ~= nil then spec.detail else o.detail
			local er = if spec.erosion ~= nil then spec.erosion else o.erosion
			if w ~= nil or dt ~= nil or er ~= nil then
				bag.warp, bag.detail, bag.erosion = w, dt, er
				bag.fallback = if spec.fallback ~= nil then spec.fallback else o.fallback
			end
			local tags: Tags? = if spec.flash == true or o.flash == true then { flash = true } else nil
			local lcf = if flat and lift ~= 0 then frame * CFrame.new(0, lift * (k - 1), 0) else frame
			local e: ParticleEmitter, att: Attachment
			if group ~= nil then
				e, att = group:emitter(lname, bag, lcf, tags)
			else
				e, att = kit.emitter(lname, bag, lcf, tags)
			end
			local rec = recOf[e]
			local report = rec.warp
			local mult = if report then report.copies else 1
			local lcopies: number = positive(spec.copies, copies, lname .. ".copies") * mult
			local rate = lcopies / mean
			local pre: any = if spec.prefill ~= nil then spec.prefill else o.prefill
			if pre ~= nil and (type(pre) ~= "number" or pre < 0) then
				error(`FxKit: {lname}: prefill (copies emitted at startE, 0 or more)`, 2)
			end
			local prefill = math.ceil((if pre ~= nil then pre * mult else lcopies / 2) - 1e-9)
			local duration: number = o.duration or math.max(window - lifeHi, 0)
			if duration < 0 then
				error(`FxKit: {lname}: duration {duration} (s, 0 or more)`, 2)
			end
			if lifeHi > window + 1e-6 and not play.silent and not lifeSaid then
				lifeSaid = true
				sayOnce(
					`crossfade-life:{play.look.name}:{name}`,
					`FxKit: {name} ({lname}): a copy lives {lifeHi} s but the stack has {window} s (startE to endE / the Look's N.Done): its copies are cleared mid-fade when the play ends. Shorten lifetime or lengthen Done`
				)
			end
			local phase = (k - 1) / n -- each layer a share of a beat after the last: they never pulse together
			local total = prefill + math.floor(rate * duration + phase + 1e-6)
			local rot: { number }? = nil
			if rotHi ~= rotLo and not det and not play.silent then -- seeded: one angle per copy, drawn now
				local angles: { number } = table.create(total)
				for j = 1, total do
					angles[j] = kit.rand(rotLo, rotHi)
				end
				rot = angles
			end
			local c: CrossState = {
				stack = name,
				role = role,
				index = #stack.layers + 1,
				emitter = e,
				copies = lcopies,
				rate = rate,
				lifeLo = lifeLo,
				lifeHi = lifeHi,
				prefill = prefill,
				duration = duration,
				at = startE,
				phase = phase,
				total = total,
				sent = 0,
				rot = rot,
				rotRange = e.Rotation,
				fadeIn = fi,
				fadeOut = fo,
				flat = flat,
			}
			rec.cf = c
			table.insert(play.crosses, c)
			table.insert(stack.layers, {
				name = lname,
				role = role,
				emitter = e,
				attachment = att,
				copies = lcopies,
				rate = rate,
				total = total,
				zOffset = e.ZOffset,
				warp = report,
			})
			table.insert(stack.emitters, e)
			if (stack :: any)[role] == nil then
				(stack :: any)[role] = e
			end
			stack.copies += lcopies
			stack.total += total
		end
		return stack
	end

	-- v2.13: N layered straight Beams between two attachments (BEAM SMEAR above): the smear behind a blade or a
	-- crescent. The layers share the two attachments (kit.attachment / group:attachment), so they move as one.
	function kit.beamSmear(name: string, a0: Attachment, a1: Attachment, smearOpts: SmearOpts?): BeamSmear
		local play = current("beamSmear")
		local o: SmearOpts = smearOpts or {}
		if typeof(a0) ~= "Instance" or typeof(a1) ~= "Instance" then
			error(`FxKit: {name}: beamSmear needs two attachments (kit.attachment / group:attachment)`, 2)
		end
		local w0 = studsOf(play, o.width, 1, name .. ".width")
		local w1 = studsOf(play, o.width1, w0, name .. ".width1")
		local list: { any }
		local asked: any = o.layers
		if asked == nil or type(asked) == "number" then
			local count: number = asked or SMEAR_LAYERS
			if count < 1 or count ~= math.floor(count) then
				error(`FxKit: {name}: layers {count} (a whole number, 1 or more, or a list)`, 2)
			end
			list = table.create(count)
			for i = 1, count do -- dark and bright bodies in turn, the additive glow last (in front)
				list[i] = if count >= 3 and i == count
					then "glow"
					elseif count > 1 and i % 2 == 1 then "dim"
					else "bright"
			end
		elseif type(asked) == "table" and #asked > 0 then
			list = asked
		else
			error(`FxKit: {name}: layers is a count or a list of roles / layer tables (dim, bright, glow)`, 2)
		end
		local n = #list
		local color = color3Of(o.color, WHITE, name .. ".color")
		local light = color:Lerp(WHITE, 0.35)
		local dark = if o.dark ~= nil
			then color3Of(o.dark, WHITE, name .. ".dark")
			else Color3.new(color.R * 0.3, color.G * 0.3, color.B * 0.3)
		local ramp = ColorSequence.new({
			ColorSequenceKeypoint.new(0, light),
			ColorSequenceKeypoint.new(0.4, color),
			ColorSequenceKeypoint.new(0.65, dark),
			ColorSequenceKeypoint.new(1, dark),
		})
		local mid = (w0 + w1) / 2
		local sLo, sHi = pairOf(o.speed, 0.2, 1, name .. ".speed")
		local lLo, lHi = pairOf(o.length, 0.7 * mid, 2.5 * mid, name .. ".length")
		local z0: number, zStep: number = o.zOffset or 0, o.zStep or 0.02
		local textures = o.textures
		if textures ~= nil and (type(textures) ~= "table" or #textures == 0) then
			error(`FxKit: {name}: textures is a list of content ids (kit.tex("key"))`, 2)
		end
		local smear: BeamSmear = { name = name, beams = {}, layers = n }
		play.smears += 1
		for i = 1, n do
			local item = list[i]
			local role: any = if type(item) == "string"
				then item
				elseif type(item) == "table" then item.role or "bright"
				else nil
			if type(role) ~= "string" or SMEAR[role] == nil then
				error(`FxKit: {name}: layer role "{tostring(role)}" (dim, bright, glow)`, 2)
			end
			local spec: any = if type(item) == "table" then item else EMPTY
			local d = SMEAR[role]
			local lname = name .. i
			local bag: Props = {}
			if o.props then
				for p, v in o.props do
					bag[p] = v
				end
			end
			for key, v in spec do
				if type(key) == "string" and string.match(key, "^%u") ~= nil then
					bag[key] = v
				elseif not SMEAR_KEYS[key] then
					error(
						`FxKit: {lname}.{tostring(key)}: a layer takes role, width, speed, length, texture, window, alpha, flash and Beam properties`,
						2
					)
				end
			end
			local tex: any = bag.Texture
			if tex == nil then
				tex = spec.texture
				if tex == nil and textures then
					tex = textures[(i - 1) % #textures + 1]
				end
				if tex == nil then
					tex = o.texture
				end
			end
			if tex == "" then
				if not play.silent then
					sayOnce(
						`smear-texture:{play.look.name}:{lname}`,
						`FxKit: {lname}: its texture has no id yet (kit.tex gave ""): the layer is skipped`
					)
				end
				continue
			end
			if tex ~= nil then
				bag.Texture = tex
			end
			local f = if n > 1 then (i - 1) / (n - 1) else 0
			local c = bag.Color
			if c == nil then
				bag.Color = ramp
			elseif typeof(c) ~= "ColorSequence" then
				bag.Color = ColorSequence.new(color3Of(c, WHITE, lname .. ".Color"))
			end
			if bag.Brightness == nil then
				bag.Brightness = d.Brightness
			end
			if bag.LightEmission == nil then
				bag.LightEmission = d.LightEmission
			end
			if bag.LightInfluence == nil then
				bag.LightInfluence = 0
			end
			if bag.FaceCamera == nil then
				bag.FaceCamera = o.faceCamera == true
			end
			if bag.ZOffset == nil then
				bag.ZOffset = z0 + (i - 1) * zStep
			end
			local wide: number = spec.width or d.width
			bag.Width0, bag.Width1 = w0 * wide, w1 * wide
			if bag.TextureSpeed == nil then -- every layer its own speed and length: the textures slide past each other
				bag.TextureSpeed = spec.speed or (sLo + (sHi - sLo) * f)
			end
			if bag.TextureLength == nil then
				bag.TextureLength = spec.length or (lHi + (lLo - lHi) * f)
			end
			if bag.TextureMode == nil then
				bag.TextureMode = Enum.TextureMode.Static
			end
			if bag.Segments == nil then
				bag.Segments = o.segments or 10
			end
			local t = bag.Transparency
			if t == nil or type(t) == "number" then
				local alpha: number = if type(t) == "number" then t else spec.alpha or o.alpha or d.alpha
				bag.Transparency =
					windowSeq(spec.window or o.window or SMEAR_WINDOW, alpha, lname .. ".window")
			end
			local b = kit.beam(
				lname,
				bag,
				a0,
				a1,
				if spec.flash == true or o.flash == true then { flash = true } else nil
			)
			local brec = recOf[b]
			brec.smear, brec.smearI, brec.smearN, brec.smearRole = name, i, n, role
			table.insert(smear.beams, b)
		end
		return smear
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

	local doClear: (ParticleEmitter) -> () = opts.clear
		or function(emitter: ParticleEmitter)
			pcall(function()
				emitter:Clear()
			end)
		end

	local function hide(play: Play)
		for _, rec in play.held do
			if rec.kind == "emitter" or rec.kind == "beam" or rec.kind == "light" then
				(rec.inst :: any).Enabled = false
				if rec.cf then -- v2.13: a crossfade's copies live for seconds: none is left on screen after the play
					doClear(rec.inst :: ParticleEmitter)
				end
			elseif rec.kind == "part" then
				(rec.inst :: Part).Transparency = 1
			elseif rec.kind == "mesh" then
				(rec.inst :: BasePart).Transparency = 1
				(rec.mesh :: MeshState).shown = false
			elseif rec.kind == "highlight" then
				local h = rec.inst :: Highlight
				h.Enabled = false
				local st = rec.hl :: HighlightState
				st.shown = false
				setParent(h, shelf) -- off the DataModel: no Highlight slot held
			elseif rec.kind == "tint" then -- v2.11: the screen back as it was
				local cc = rec.inst :: ColorCorrectionEffect
				local tn = rec.tn :: TintState
				cc.Enabled = false
				tn.shown = false
				cc.TintColor, cc.Saturation, cc.Brightness, cc.Contrast =
					tn.tint0, tn.sat0, tn.bright0, tn.con0
				setParent(cc, shelf)
			end
		end
	end

	local function release(play: Play)
		hide(play)
		for i = #play.held, 1, -1 do
			local rec = play.held[i]
			if rec.kind == "highlight" then
				(rec.inst :: Highlight).Adornee = nil -- never keep a character alive from the pool
			end
			rec.owner = nil
			table.insert(pools[rec.pool][rec.name], rec)
			pooled += 1
			play.held[i] = nil
		end
		play.update = nil
		table.clear(play.beats)
		table.clear(play.meshes)
		table.clear(play.wakes)
		table.clear(play.highlights)
		table.clear(play.tints)
		table.clear(play.groups)
		table.clear(play.helixes)
		table.clear(play.feeds)
		table.clear(play.crosses)
	end

	-- v2.11: a screen tint at e: its window, then its four tracks. Pure in e; allocates nothing.
	local function stepTint(rec: Rec, e: number)
		local tn = rec.tn :: TintState
		local cc = rec.inst :: ColorCorrectionEffect
		if not (e >= tn.startE and e <= tn.endE) then
			if tn.shown then -- park: disabled, the constants back, off the DataModel
				tn.shown = false
				cc.Enabled = false
				cc.TintColor, cc.Saturation, cc.Brightness, cc.Contrast =
					tn.tint0, tn.sat0, tn.bright0, tn.con0
				setParent(cc, shelf)
			end
			return
		end
		if not tn.shown then
			tn.shown = true
			local parent = tintParent
			if parent == nil then
				local ok, lighting = pcall(function(): Instance
					return game:GetService("Lighting")
				end)
				parent = if ok then lighting else holder
				tintParent = parent
			end
			setParent(cc, parent :: Instance)
			cc.Enabled = true
		end
		if tn.tint then
			local c: Color3 = FxKit.sample(tn.tint, e)
			if cc.TintColor ~= c then
				cc.TintColor = c
			end
		end
		if tn.sat then
			local x: number = FxKit.sample(tn.sat, e)
			if cc.Saturation ~= x then
				cc.Saturation = x
			end
		end
		if tn.bright then
			local x: number = FxKit.sample(tn.bright, e)
			if cc.Brightness ~= x then
				cc.Brightness = x
			end
		end
		if tn.con then
			local x: number = FxKit.sample(tn.con, e)
			if cc.Contrast ~= x then
				cc.Contrast = x
			end
		end
	end

	-- v2.9.1: a Highlight layer at e: its window, then its four tracks. Pure in e; allocates nothing.
	local function stepHighlight(rec: Rec, e: number)
		local st = rec.hl :: HighlightState
		local h = rec.inst :: Highlight
		if not (e >= st.startE and e <= st.endE) then
			if st.shown then -- park: disabled, the constants back, off the DataModel
				st.shown = false
				h.Enabled = false
				h.FillColor, h.FillTransparency = st.fill0, st.fillA0
				h.OutlineColor, h.OutlineTransparency = st.line0, st.lineA0
				setParent(h, shelf)
			end
			return
		end
		if not st.shown then
			st.shown = true
			setParent(h, holder)
			h.Enabled = true
		end
		local fill, fillA, line, lineA = st.fill, st.fillA, st.line, st.lineA
		if fill then
			local c: Color3 = FxKit.sample(fill, e)
			if h.FillColor ~= c then
				h.FillColor = c
			end
		end
		if fillA then
			local a: number = FxKit.sample(fillA, e)
			if h.FillTransparency ~= a then
				h.FillTransparency = a
			end
		end
		if line then
			local c: Color3 = FxKit.sample(line, e)
			if h.OutlineColor ~= c then
				h.OutlineColor = c
			end
		end
		if lineA then
			local a: number = FxKit.sample(lineA, e)
			if h.OutlineTransparency ~= a then
				h.OutlineTransparency = a
			end
		end
	end

	-- ---- v2.12: spin groups, helix arcs and feeds at e. Pure in e (a feed only ever adds: what was emitted stays).

	local function stepGroup(st: SpinState, ctx: Ctx, e: number)
		local t = math.max(e - st.startE, 0)
		local spinT, riseT, scaleT = st.spinT, st.riseT, st.scaleT
		local ang: number = st.phase + (if spinT then FxKit.sample(spinT, e) :: number else 360 * st.tps * t)
		local rise: number = if riseT then FxKit.sample(riseT, e) else st.riseRate * t
		local scale: number = if scaleT then FxKit.sample(scaleT, e) else st.scale0
		st.angleNow, st.riseNow, st.scaleNow = ang, rise, scale
		local base = st.base
		local at = base
		if st.ball then
			at = base - base.Position + (ctx.pathAt(e) + st.shift)
		end
		local cf = (at + st.axis * rise) * CFrame.Angles(0, math.rad(ang), 0)
		local part = st.part
		if part.CFrame ~= cf then
			part.CFrame = cf
		end
		st.rel = cf * base:Inverse()
		if scale ~= st.scaleDone then -- the children's places x the scale (their own turn is kept)
			st.scaleDone = scale
			local atts, home = st.atts, st.home
			for i = 1, st.n do
				local h = home[i]
				atts[i].CFrame = h - h.Position + h.Position * scale
			end
		end
		local vols, volAtt = st.vols, st.volAtt
		for i = 1, st.nv do -- an emitter's volume Part: where its attachment is, turned with the group
			local at2 = cf * volAtt[i].CFrame
			if vols[i].CFrame ~= at2 then
				vols[i].CFrame = at2
			end
		end
	end

	local arcKeys: { NumberSequenceKeypoint } = table.create(ARC_KEYS + 1)
	local function stepHelix(h: HelixState, e: number)
		local head, tail = 0, 0
		if e >= h.startE and e <= h.endE then
			local growT, erodeT = h.growT, h.erodeT
			head = if growT then clamp01(FxKit.sample(growT, e)) else 1
			tail = if erodeT then clamp01(FxKit.sample(erodeT, e)) else 0
		end
		h.headNow, h.tailNow = head, tail
		local group = h.group
		local scale = if group then group.scaleNow else 1
		local reshape = scale ~= h.doneScale
		if head == h.doneHead and tail == h.doneTail and not reshape then
			return
		end
		h.doneHead, h.doneTail, h.doneScale = head, tail, scale
		-- the drawn window along the arc: full up to front - edge, nothing from front; nothing up to back, full from
		-- back + edge. head 1 / tail 0 push both soft edges off the arc
		local n, edge = h.n, h.edge
		local front = head * (1 + edge)
		local back = tail * (1 + edge) - edge
		local fadeTail, fadeHead = h.fadeTail, h.fadeHead
		for _, layer in h.layers do
			local solid = 1 - layer.alpha0
			for i = 1, n do
				local rec = layer.recs[i]
				local b = rec.inst :: Beam
				local drawn = false
				for j = 0, ARC_KEYS do
					local s = (i - 1 + j / ARC_KEYS) / n
					local v = clamp01((front - s) / edge) * clamp01((s - back) / edge)
					if fadeTail > 0 then
						v *= smooth01(s / fadeTail)
					end
					if fadeHead > 0 then
						v *= smooth01((1 - s) / fadeHead)
					end
					if v > 1e-3 then
						drawn = true
					end
					arcKeys[j + 1] = NumberSequenceKeypoint.new(j / ARC_KEYS, 1 - solid * v)
				end
				if b.Enabled ~= drawn then
					b.Enabled = drawn
				end
				b.Transparency = NumberSequence.new(arcKeys) -- also when nothing is drawn: one state per e
				if reshape then
					b.CurveSize0 = h.curve0[i] * scale
					b.CurveSize1 = h.curve1[i] * scale
				end
			end
		end
	end

	local function stepFeed(f: FeedState, e: number)
		local t = e - f.at
		if t < -BEAT_EPS then
			return
		end
		local due = f.count + math.floor(f.rate * math.clamp(t, 0, f.duration) + 1e-6)
		if due > f.sent then
			local more = due - f.sent
			f.sent = due
			kit.emit(f.emitter, more)
		end
	end

	-- v2.13: one crossfade layer at e: `prefill` copies at `at`, then `rate` a second for `duration`, a share of a beat
	-- (`phase`) after the layer before it. It only ever adds, like a feed. A seeded copy is emitted with its own angle.
	local function stepCross(c: CrossState, e: number)
		local t = e - c.at
		if t < -BEAT_EPS then
			return
		end
		local due = c.prefill + math.floor(c.rate * math.clamp(t, 0, c.duration) + c.phase + 1e-6)
		local sent = c.sent
		if due <= sent then
			return
		end
		c.sent = due
		local rot = c.rot
		local em = c.emitter
		if rot == nil then
			kit.emit(em, due - sent)
			return
		end
		for j = sent + 1, due do
			em.Rotation = NumberRange.new(rot[j])
			kit.emit(em, 1)
		end
		em.Rotation = c.rotRange
	end

	-- ---- the mesh layers: everything below is a function of e (and of what the wake scans recorded on the way)

	-- The path's direction at e: the newest backward step (TANGENT_STEP) the ball really moved on; ctx.d at the
	-- contact, or when it has not moved for TANGENT_BACK steps.
	local function tangentAt(ctx: Ctx, e: number, p: Vector3): Vector3
		local pathAt = ctx.pathAt
		local t, b = e, p
		for _ = 1, TANGENT_BACK do
			if t <= 0 then
				break
			end
			local t0 = math.max(t - TANGENT_STEP, 0)
			local a = pathAt(t0)
			local len = (b - a).Magnitude
			if len > MIN_SPEED * (t - t0) then
				return (b - a) / len
			end
			t, b = t0, a
		end
		return ctx.d
	end

	-- Walk a wake's grid up to e: grid step k ends at startE + k x WAKE_STEP. A mesh whose distance falls inside a
	-- step gets its spawn time, place and tangent there (linear inside the step) and is live from the step's end.
	local function scanWake(s: WakeScan, ctx: Ctx, e: number)
		if s.next > s.count or e < s.startE then
			return
		end
		local pathAt = ctx.pathAt
		if not s.started then
			s.started = true
			s.pos = pathAt(s.startE)
		end
		local limit = math.min(e, s.endE)
		while s.next <= s.count do
			local t1 = s.startE + (s.k + 1) * WAKE_STEP
			if t1 > limit then
				break
			end
			local t0 = s.startE + s.k * WAKE_STEP
			local p0 = s.pos
			local p1 = pathAt(t1)
			local seg = (p1 - p0).Magnitude
			if seg > MIN_SPEED * WAKE_STEP then
				s.tan = (p1 - p0) / seg
			end
			while s.next <= s.count and s.dist + seg >= s.need do
				local m = s.recs[s.next].mesh :: MeshState
				local k = if seg > 0 then (s.need - s.dist) / seg else 0
				m.spawnE = t0 + (t1 - t0) * k
				m.liveE = t1
				m.pos = p0:Lerp(p1, k)
				m.r, m.u, m.f = FxKit.axes(s.tan)
				s.next += 1
				s.need += s.spacing
			end
			s.dist += seg
			s.pos = p1
			s.k += 1
		end
	end

	local function stepMesh(m: MeshState, ctx: Ctx, e: number)
		local part = m.part
		local sm = m.sm
		local sa = m.sa
		local t = e
		local on: boolean
		if m.wake then
			t = e - m.spawnE
			on = e >= m.liveE and t < m.life
		else
			on = e >= m.startE and e <= m.endE
		end
		if not on then
			if m.shown then -- park: back to the state it was acquired in
				m.shown = false
				part.Transparency = 1
				part.Size = m.size0
				part.Color = m.color0
				part.CFrame = m.home
				if sm then
					sm.Scale = m.size0 / m.native
					sm.VertexColor = Vector3.new(m.color0.R, m.color0.G, m.color0.B)
				end
				if sa then
					sa.Color = m.surfColor0
					sa.EmissiveStrength = m.surfGlow0
					sa.EmissiveTint = m.surfTint0
				end
				local boneInst = m.boneInst
				for i = 1, m.driven do
					boneInst[i].Transform = CFrame.identity
				end
				m.orbitNow, m.radiusNow, m.clampNow = m.orbitPhase, m.orbitR0, 1 -- v2.11: as acquired
			end
			return
		end
		m.shown = true
		local size: Vector3 = if m.size then FxKit.sample(m.size, t) else m.size0
		local alpha: number = if m.alpha then FxKit.sample(m.alpha, t) else m.alpha0
		if m.maxDim < math.huge then -- v2.11 MAX SIZE: the largest side at most maxSize character heights
			local big = math.max(size.X, size.Y, size.Z)
			if big > m.maxDim then
				m.clampNow = m.maxDim / big
				size *= m.clampNow
			else
				m.clampNow = 1
			end
		end
		if m.lightOn and alpha < LIGHT_MIN_ALPHA then -- v2.11 LIGHT: a soft blend, never an opaque solid
			alpha = LIGHT_MIN_ALPHA
		end
		local pos, r, u, f = m.pos, m.r, m.u, m.f
		if m.anchor == "ball" and not m.wake then
			pos = ctx.pathAt(e)
			r, u, f = FxKit.axes(tangentAt(ctx, e, pos))
			if m.axisOn then -- v2.11: its own axis in the ball's frame
				r, u, f = turned(m, r, u, f)
			end
		end
		if m.orbitOn then -- v2.11 ORBIT: round the axis f at Radius, angle phase + Orbit (0 = the basis's +X)
			local ang = m.orbitPhase + (if m.orbitT then FxKit.sample(m.orbitT, t) :: number else 0)
			local radius: number = if m.radiusT then FxKit.sample(m.radiusT, t) else m.orbitR0
			m.orbitNow, m.radiusNow = ang, radius
			local a = math.rad(ang)
			local rho = r * math.cos(a) + u * math.sin(a)
			local tau = f:Cross(rho)
			pos += rho * radius
			local face = m.orbitFace
			if face == 1 then -- "out": +Z outward, +Y the axis, +X the way it travels
				r, u, f = tau, f, rho
			elseif face == 2 then -- "axis": +Z the axis, +X outward
				r, u = rho, tau
			else -- "along": +Z the way it travels, +Y the axis
				r, u, f = -rho, f, tau
			end
		end
		local along = if m.base then size.Z / 2 else 0
		local offset = m.offset
		if offset then
			local o: Vector3 = FxKit.sample(offset, t)
			pos += r * o.X + u * o.Y
			along += o.Z
		end
		pos += f * along
		local spin = m.spin
		if spin then
			local a = math.rad(FxKit.sample(spin, t))
			local c, s = math.cos(a), math.sin(a)
			r, u = r * c + u * s, u * c - r * s
		end
		if m.pivotOn then -- v2.11.3 PIVOT OFFSET: the mesh-local point p sits at pos; every rotation turned about it
			local s0 = m.size0
			local p = m.pivotOff
				* Vector3.new(
					if s0.X ~= 0 then size.X / s0.X else 1,
					if s0.Y ~= 0 then size.Y / s0.Y else 1,
					if s0.Z ~= 0 then size.Z / s0.Z else 1
				)
			m.pivotNow = p
			pos -= r * p.X + u * p.Y + f * p.Z
		end
		local cf = CFrame.fromMatrix(pos, r, u, f)
		local grp = m.group
		if grp then -- v2.12: a spin group's child: turned, lifted and scaled about the group's origin
			local o = grp.base.Position
			cf = grp.rel * (cf - cf.Position + (o + (cf.Position - o) * grp.scaleNow))
		end
		if part.Transparency ~= alpha then
			part.Transparency = alpha
		end
		if part.Size ~= size then
			part.Size = size
			if sm then
				sm.Scale = size / m.native
			end
		end
		local color = m.color
		if color then
			local c: Color3 = FxKit.sample(color, t)
			if part.Color ~= c then
				part.Color = c
				if sm then
					sm.VertexColor = Vector3.new(c.R, c.G, c.B)
				end
			end
		end
		if part.CFrame ~= cf then
			part.CFrame = cf
		end
		if sa then -- the surface's three channels
			local surfColor, surfGlow, surfTint = m.surfColor, m.surfGlow, m.surfTint
			if surfColor then
				local c: Color3 = FxKit.sample(surfColor, t)
				if sa.Color ~= c then
					sa.Color = c
				end
			end
			if surfGlow or m.glowFade then -- GLOW FADE (opt-in): x (1 - Transparency)
				local g: number = if surfGlow then FxKit.sample(surfGlow, t) else m.surfGlow0
				if m.glowFade then
					g *= 1 - clamp01(alpha)
				end
				if sa.EmissiveStrength ~= g then
					sa.EmissiveStrength = g
				end
			end
			if surfTint then
				local c: Color3 = FxKit.sample(surfTint, t)
				if sa.EmissiveTint ~= c then
					sa.EmissiveTint = c
				end
			end
		end
		local driven = m.driven
		if driven > 0 then -- the bones: Transform = translation(Offset) x Angles(Rotate), one CFrame each
			local boneInst, boneRot, boneOff = m.boneInst, m.boneRot, m.boneOff
			for i = 1, driven do
				local x, y, z = 0, 0, 0
				local off = boneOff[i]
				if off then
					local o: Vector3 = FxKit.sample(off, t)
					x, y, z = o.X, o.Y, o.Z
				end
				local rot = boneRot[i]
				local pose: CFrame
				if rot then
					local a: Vector3 = FxKit.sample(rot, t)
					local ca, sa1 = math.cos(math.rad(a.X)), math.sin(math.rad(a.X))
					local cb, sb = math.cos(math.rad(a.Y)), math.sin(math.rad(a.Y))
					local cc, sc = math.cos(math.rad(a.Z)), math.sin(math.rad(a.Z))
					pose = CFrame.new( -- the matrix of CFrame.Angles(a.X, a.Y, a.Z): Rx x Ry x Rz
						x,
						y,
						z,
						cb * cc,
						-cb * sc,
						sb,
						ca * sc + sa1 * sb * cc,
						ca * cc - sa1 * sb * sc,
						-sa1 * cb,
						sa1 * sc - ca * sb * cc,
						sa1 * cc + ca * sb * sc,
						ca * cb
					)
				else
					pose = CFrame.new(x, y, z)
				end
				local bone = boneInst[i]
				if bone.Transform ~= pose then
					bone.Transform = pose
				end
			end
		end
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
		local groups = play.groups -- v2.12: the groups first (their children read them), then the arcs and feeds
		for i = 1, #groups do
			stepGroup(groups[i].spin :: SpinState, play.ctx, e)
		end
		local helixes = play.helixes
		for i = 1, #helixes do
			stepHelix(helixes[i], e)
		end
		local feeds = play.feeds
		for i = 1, #feeds do
			stepFeed(feeds[i], e)
		end
		local crosses = play.crosses -- v2.13
		for i = 1, #crosses do
			stepCross(crosses[i], e)
		end
		local meshes = play.meshes
		if #meshes > 0 then
			local ctx = play.ctx
			local wakes = play.wakes
			for i = 1, #wakes do
				scanWake(wakes[i], ctx, e)
			end
			for i = 1, #meshes do
				stepMesh(meshes[i].mesh :: MeshState, ctx, e)
			end
		end
		local highlights = play.highlights
		for i = 1, #highlights do
			stepHighlight(highlights[i], e)
		end
		local tints = play.tints
		for i = 1, #tints do
			stepTint(tints[i], e)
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
			character = args.character,
			target = args.target or args.character,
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
			meshes = {},
			highlights = {},
			tints = {},
			groups = {},
			helixes = {},
			feeds = {},
			trios = 0,
			crosses = {},
			smears = 0,
			wakes = {},
			rng = Random.new(seed),
			seed = seed,
			silent = false,
			ended = false,
			charRead = false,
			charPos = contact,
			charFrom = "contact",
			charH = DEFAULT_HEIGHT,
			charHFrom = "default",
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
				character = nil,
				target = nil,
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
				meshes = {},
				highlights = {},
				tints = {},
				groups = {},
				helixes = {},
				feeds = {},
				trios = 0,
				crosses = {},
				smears = 0,
				wakes = {},
				rng = Random.new(DEFAULT_SEED),
				seed = DEFAULT_SEED,
				silent = true,
				ended = false,
				charRead = false,
				charPos = Vector3.zero,
				charFrom = "contact",
				charH = DEFAULT_HEIGHT,
				charHFrom = "default",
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

	-- v2.11: preload what a Look draws before its first play is filmed or seen (Init; it YIELDS): each Look given is
	-- prewarmed (its meshes resolved, its textures asked for), then ContentProvider:PreloadAsync gets the template
	-- MeshParts of its mesh keys, the maps of their SurfaceAppearances and every texture id kit.tex handed out (each
	-- id through a Decal: PreloadAsync takes Instances, and does nothing with a SurfaceAppearance itself). No Look:
	-- every MeshPart of opts.meshTemplates. Returns { ok, templates, maps, textures, items, failed = { ids }, error? }.
	function kit.preload(looks: any?): { [string]: any }
		if building then
			error("FxKit: kit.preload is the host's (Init), never inside a Look's build", 2)
		end
		local list: { any } = {}
		if type(looks) == "table" and type(looks.build) == "function" then
			list = { looks }
		elseif type(looks) == "table" then
			list = looks
		end
		for _, look in list do
			kit.prewarm(look)
		end
		local report: { [string]: any } = { ok = true, templates = 0, maps = 0, textures = 0, failed = {} }
		local items: { Instance } = {}
		local temp: { Instance } = {}
		local seen: { [string]: boolean } = {}
		local function addId(id: string?, what: string)
			if id and id ~= "" and not seen[id] then
				seen[id] = true
				local d = Instance.new("Decal")
				d.Texture = id
				table.insert(items, d)
				table.insert(temp, d)
				report[what] += 1
			end
		end
		local tpls: { MeshPart } = {}
		local had: { [Instance]: boolean } = {}
		local function addTemplate(t: MeshPart?)
			if t and not had[t] then
				had[t] = true
				table.insert(tpls, t)
			end
		end
		local keys: { string } = {}
		for key in sources do
			table.insert(keys, key)
		end
		table.sort(keys)
		for _, key in keys do
			addTemplate(sources[key].template)
		end
		if #list == 0 and meshTemplates then
			for _, ch in meshTemplates:GetChildren() do
				if ch:IsA("MeshPart") then
					addTemplate(ch)
				end
			end
		end
		for _, t in tpls do
			table.insert(items, t)
			report.templates += 1
			for _, d in t:GetDescendants() do
				if d:IsA("SurfaceAppearance") then
					for _, map in SURFACE_MAPS do
						addId(mapId(d, map), "maps")
					end
				end
			end
		end
		local ids: { string } = {}
		for id in texKeyOf do
			table.insert(ids, id)
		end
		table.sort(ids)
		for _, id in ids do
			addId(id, "textures")
		end
		report.items = #items
		local engine = opts.preload
			or function(l: { Instance }, done: (string, any) -> ())
				game:GetService("ContentProvider"):PreloadAsync(l, done)
			end
		local ok, err = pcall(engine, items, function(id: string, status: any)
			local good = status == "Success"
				or (typeof(status) == "EnumItem" and (status :: any).Name == "Success")
			if not good then
				table.insert(report.failed, tostring(id))
			end
		end)
		for _, d in temp do
			d:Destroy()
		end
		if not ok then
			report.error = string.match(tostring(err), "[^\n]*")
		end
		report.ok = ok and #report.failed == 0
		return report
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
		local missingMeshKeys: { string } = {}
		for key in missingMeshes do
			table.insert(missingMeshKeys, key)
		end
		if #missingMeshKeys > 0 then -- only when a mesh key had no id (a play without meshes reads as before)
			table.sort(missingMeshKeys)
			top.missingMeshes = strings(missingMeshKeys)
		end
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
		local ctxRow: { [string]: string } = {
			contact = vec3(ctx.contact),
			velocity = vec3(ctx.velocity),
			d = vec3(d),
			speed = num(ctx.speed),
			cam = cframe(ctx.cam()),
			kind = value(ctx.kind),
			grade = value(ctx.grade),
		}
		-- v2.12: the ruler the tools measure against, only for a play that read the character (a "character" /
		-- "floor" anchor, maxSize, { heights = n }) or used a v2.12 helper: every other snapshot reads as before
		if
			play.charRead
			or #play.groups > 0
			or #play.helixes > 0
			or #play.feeds > 0
			or play.trios > 0
			or #play.crosses > 0 -- v2.13
			or play.smears > 0
		then
			ctxRow.floorY = num(floorY)
			ctxRow.charH = num(play.charH)
			if play.charRead then -- the feet the level anchors stand on: under the root, on the floor
				ctxRow.feet = vec3(Vector3.new(play.charPos.X, floorY, play.charPos.Z))
			end
		end
		top.ctx = object(ctxRow)
		top.viewer = object({
			own = value(ctx.viewer.own),
			flash = value(ctx.viewer.flash),
			reduceFlashing = value(ctx.viewer.reduceFlashing),
		})
		if #play.meshes > 0 then -- only for a play with mesh layers
			local active = 0
			for _, rec in play.meshes do
				if (rec.mesh :: MeshState).shown and not rec.muted then
					active += 1
				end
			end
			top.meshes = object({ layers = num(#play.meshes), active = num(active) })
		end
		-- v2.12: an attachment on a spin group's Part: its world frame is the Part's x its own (what WorldCFrame is in
		-- Roblox; pieced together here so Lune agrees), and the row names the group
		local function groupOf(att: Attachment): Rec?
			local parent = att.Parent
			local prec = if parent then recOf[parent] else nil
			return if prec and prec.spin then prec else nil
		end
		local function attWorld(att: Attachment): CFrame
			local prec = groupOf(att)
			if prec then
				return (prec.inst :: Part).CFrame * att.CFrame
			end
			return worldOf(att)
		end
		local warpAsked = false -- v2.13: a row asked for Warp / Detail: the snapshot says what this client can do
		local rows: { string } = table.create(#play.held)
		for i, rec in play.held do
			local inst = rec.inst
			local info = classInfo(rec.class)
			local props: { [string]: string } = {}
			for _, prop in info.names do
				if not (rec.kind == "mesh" and prop == "TextureID") then -- reported as its key: the row's `texture`
					props[prop] = value((inst :: any)[prop])
				end
			end
			local world: { [string]: string } = {}
			local axis: Vector3? = nil
			local extent = 0
			local carrier: Rec? = nil -- v2.12: the spin group this row rides
			if rec.kind == "attachment" then
				world.at = cframe(attWorld(inst :: Attachment))
				carrier = groupOf(inst :: Attachment)
			elseif rec.kind == "emitter" or rec.kind == "light" then
				local cf = attWorld(rec.a0 :: Attachment)
				carrier = groupOf(rec.a0 :: Attachment)
				world.at = cframe(cf)
				if rec.kind == "emitter" then
					local em = inst :: ParticleEmitter
					axis = cf:VectorToWorldSpace(NORMALS[em.EmissionDirection.Name] or NORMALS.Top)
					for _, k in em.Size.Keypoints do
						extent = math.max(extent, k.Value)
					end
				end
			elseif rec.kind == "beam" then
				local c0, c1 = attWorld(rec.a0 :: Attachment), attWorld(rec.a1 :: Attachment)
				carrier = groupOf(rec.a0 :: Attachment)
				world.a0, world.a1 = cframe(c0), cframe(c1)
				local chord = c1.Position - c0.Position
				extent = chord.Magnitude
				if extent > 1e-4 then
					axis = chord / extent
				end
			elseif rec.kind == "part" or rec.kind == "mesh" then
				local p = inst :: BasePart
				local okP, pos = read(p, "Position")
				world.at = cframe(
					if okP and typeof(pos) == "Vector3" then p.CFrame - p.CFrame.Position + pos else p.CFrame
				)
				extent = math.max(p.Size.X, p.Size.Y, p.Size.Z)
				if rec.kind == "mesh" then
					axis = p.CFrame.ZVector -- the mesh's shot axis
				end
			end
			local emits: { string } = table.create(rec.emits)
			for j = 1, rec.emits do
				emits[j] = "[" .. num(rec.emitE[j]) .. "," .. num(rec.emitN[j]) .. "]"
			end
			local okT, texture = read(inst, "Texture")
			local m = rec.mesh
			if rec.kind == "mesh" and m then
				local sm = m.sm
				okT, texture = true, if sm then sm.TextureId else (inst :: MeshPart).TextureID
			end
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
			if rec.kind == "mesh" and m then
				local part = m.part
				local fields: { [string]: string } = {
					key = str(m.key),
					anchor = str(m.anchor),
					pivot = str(if m.base then "base" else "centre"),
					wake = value(m.wake),
					active = value(m.shown),
					mesh_source = str(m.source),
					material = value(part.Material),
					doubleSided = "false", -- a SpecialMesh has none
					-- v2.7: asked for and not shown = the surface fallback is drawn instead (the tools judge it)
					surface = if m.surfaceAsked
						then object({ source = str("none"), wanted = "true" })
						else object({ source = str("none") }),
				}
				local sm = m.sm
				if sm then
					local smProps: { [string]: string } = {}
					for _, prop in classInfo("SpecialMesh").names do
						if prop ~= "MeshId" and prop ~= "TextureId" then -- reported as keys: `key` here, the row's `texture`
							smProps[prop] = value((sm :: any)[prop])
						end
					end
					fields.props = object(smProps)
					fields.warning = str(SPECIAL_NOTE)
				else
					fields.doubleSided = value((part :: MeshPart).DoubleSided)
				end
				local sa = m.sa
				if sa then
					fields.surface = object({
						source = str(m.saSource),
						color = value(sa.Color),
						emissiveStrength = num(sa.EmissiveStrength),
						emissiveTint = value(sa.EmissiveTint),
						alphaMode = value(sa.AlphaMode),
						glowFade = value(m.glowFade),
					})
				end
				local meshSize = m.meshSize
				if meshSize and not sm then -- v2.7: the template's imported box (net_lint compares it with the manifest)
					fields.meshSize = vec3(meshSize)
				end
				if m.driven > 0 then
					local poses: { [string]: string } = {}
					for j = 1, m.driven do
						poses[m.boneName[j]] = cframe(m.boneInst[j].Transform)
					end
					fields.bones = object(poses)
				end
				if #m.bonesMissing > 0 then
					fields.bonesMissing = strings(m.bonesMissing)
				end
				if m.wake and e >= m.liveE then -- a wake mesh's spawn time, once e has reached it
					fields.spawnE = num(m.spawnE)
				end
				-- v2.11: only the options a Look asked for (a Look without them reads byte for byte as before)
				if m.anchor == "character" or m.anchor == "floor" then
					fields.anchorFrom = str(play.charFrom)
				end
				if m.axisOn then
					fields.axis = vec3(m.axLocal)
					fields.axisFrame = str(if m.axWorld then "world" else "anchor")
				end
				if m.orbitOn then
					local faces = { "out", "axis", "along" }
					fields.orbit = object({
						angle = num(m.orbitNow),
						radius = num(m.radiusNow),
						face = str(faces[m.orbitFace]),
					})
				end
				if m.maxDim < math.huge then
					fields.maxSize = object({
						limit = num(m.maxK),
						height = num(m.charH),
						heightFrom = str(m.charHFrom),
						studs = num(m.maxDim),
						scale = num(m.clampNow),
						clamped = value(m.clampNow < 1),
					})
				end
				if m.pivotOn then -- v2.11.3
					fields.pivotOffset = vec3(m.pivotOff)
					fields.pivotScaled = vec3(m.pivotNow)
				end
				if m.group then -- v2.12
					fields.group = str(m.group.name)
				end
				if m.lightOn then
					fields.look = str("light")
					fields.light = object({
						route = str(m.lightRoute),
						roughnessMap = str(m.lightRough),
						metalnessMap = str(m.lightMetal),
						minAlpha = num(LIGHT_MIN_ALPHA),
					})
				end
				row.mesh = object(fields)
			end
			-- v2.12: only on the rows of a Look that uses the helpers (every other row reads as before)
			if carrier then
				row.group = str(carrier.name)
			end
			local sp = rec.spin
			if sp then -- a spin group's own Part
				row.spin = object({
					follow = str(sp.follow),
					axis = vec3(sp.axis),
					origin = vec3(sp.base.Position),
					tps = num(sp.tps),
					startE = num(sp.startE),
					angle = num(sp.angleNow),
					turns = num((sp.angleNow - sp.phase) / 360),
					rise = num(sp.riseNow),
					scale = num(sp.scaleNow),
					children = num(sp.n),
				})
			end
			local hx, hxLayer, hxI = rec.hx, rec.hxLayer, rec.hxI
			if hx and hxLayer and hxI then -- one Beam of a helix arc
				local b = inst :: Beam
				row.helix = object({
					arc = str(hx.name),
					layer = str(hxLayer.name),
					segment = num(hxI),
					segments = num(hx.n),
					s0 = num((hxI - 1) / hx.n),
					s1 = num(hxI / hx.n),
					turns = num(hx.turns),
					head = num(hx.headNow),
					tail = num(hx.tailNow),
					drawn = value(b.Enabled),
					u0 = num((hxI - 1) * hxLayer.reps),
					u1 = num(hxI * hxLayer.reps),
					continuous = value(hxLayer.continuous),
				})
			end
			if rec.volOf then -- the invisible Part an emitter's Shape fills
				row.volume = object({ emitter = str(rec.volOf), size = vec3((inst :: Part).Size) })
			end
			local vp = rec.volPart
			if vp then
				row.shape = object({ part = str(vp.Name), size = vec3(vp.Size) })
			end
			if rec.trio and rec.trioLayer then
				row.trio = object({ name = str(rec.trio), layer = str(rec.trioLayer) })
			end
			local fd = rec.feed
			if fd then
				row.feed = object({
					count = num(fd.count),
					rate = num(fd.rate),
					duration = num(fd.duration),
					at = num(fd.at),
					total = num(fd.total),
					sent = num(fd.sent),
				})
			end
			-- v2.13: only on the rows of a Look that uses the helpers
			local cs = rec.cf
			if cs then -- one layer of a kit.crossfade stack
				row.crossfade = object({
					stack = str(cs.stack),
					role = str(cs.role),
					layer = num(cs.index),
					copies = num(cs.copies),
					rate = num(cs.rate),
					lifetime = nums({ cs.lifeLo, cs.lifeHi }),
					prefill = num(cs.prefill),
					duration = num(cs.duration),
					at = num(cs.at),
					phase = num(cs.phase),
					total = num(cs.total),
					sent = num(cs.sent),
					fadeIn = num(cs.fadeIn),
					fadeOut = num(cs.fadeOut),
					facing = str(if cs.flat then "flat" else "camera"),
					-- one seeded angle was REQUESTED per copy (Rotation written, then Emit(1)); that the engine reads
					-- Rotation at Emit time is a Studio test owed (references/net-fxkit.md 9f)
					seedRequested = value(cs.rot ~= nil),
				})
			end
			local ws = rec.warp
			if ws then -- an emitter that asked for Warp / Detail
				warpAsked = true
				row.warp = object({
					asked = strings(ws.asked),
					state = str(ws.state),
					supported = value(ws.supported),
					warp = str(ws.warp),
					detail = str(ws.detail),
					erosion = str(ws.erosion),
					fallback = object({
						kind = str(ws.fallback),
						copies = num(ws.copies),
						rotSpeed = num(ws.rotSpeed),
					}),
					props = object(ws.vals),
					refused = strings(ws.refused),
				})
			end
			if rec.smear then -- one Beam of a kit.beamSmear
				row.smear = object({
					name = str(rec.smear),
					layer = num(rec.smearI or 0),
					layers = num(rec.smearN or 0),
					role = str(rec.smearRole or ""),
				})
			end
			local hl = rec.hl
			if rec.kind == "highlight" and hl then -- v2.9.1
				local target = hl.target
				row.highlight = object({
					target = str(if target then target.Name else ""),
					active = value(hl.shown),
					startE = num(hl.startE),
					endE = if hl.endE == math.huge then "null" else num(hl.endE),
				})
			end
			local tn = rec.tn
			if rec.kind == "tint" and tn then -- v2.11
				local parent = inst.Parent
				row.tint = object({
					active = value(tn.shown),
					startE = num(tn.startE),
					endE = if tn.endE == math.huge then "null" else num(tn.endE),
					parent = str(if tn.shown and parent then parent.ClassName else ""),
				})
			end
			rows[i] = object(row)
		end
		if warpAsked then
			local c = capsOf()
			top.caps = object({
				warp = value(c.warp),
				detail = value(c.detail),
				erosion = value(c.erosion),
				content = value(c.content),
			})
		end
		top.instances = "[" .. table.concat(rows, ",") .. "]"
		return object(top)
	end

	return kit
end

-- The class lists (for tools: tools/fx_schema, the kit's tests).
FxKit.CLASSES = CLASSES
FxKit.ALIASES = ALIASES
FxKit.EASES = EASES
FxKit.VERSION = "v2.13.0" -- the kit's version (the header names it too)

return FxKit
