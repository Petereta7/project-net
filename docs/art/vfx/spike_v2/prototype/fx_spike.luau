-- Spike look-dev prototype v2 (stage only, throwaway: never enters the repo). Runs as a netfilm cue body.
-- Locals from the cue: i, kind, contact, velocity, ball. Ribbon (the v2 block) is inlined above this by gen_cue.py.
-- Every layer is a closed-form function of e = seconds since the contact (one clock), except the particles, which
-- are emitted on f0 / f1 / f2 with their whole life in their sequences (the engine's clock, started on the beat).
-- Art: rbxasset://textures/netlookdev/*.png (see tex() below).

local RunService = game:GetService("RunService")
local SCALE = __SCALE__ -- take knob: x every size
local RIBBON_LEN = __RIBBON_LEN__

-- Art: the converted sheets copied into Studio's local content folder (content\textures\netlookdev\, look-dev only:
-- no upload; EditableImage does not render on ParticleEmitter / Beam, found 2026-12-08)
local NO_ART = __NO_ART__
local function tex(name: string): string?
	return if NO_ART then nil else `rbxasset://textures/netlookdev/{name}.png`
end

local holder = Instance.new("Part")
holder.Name = "SpikeFxProto"
holder.Anchored, holder.CanCollide, holder.CanQuery, holder.CanTouch = true, false, false, false
holder.Transparency = 1
holder.Size = Vector3.one * 0.1
holder.CFrame = CFrame.identity
holder.Parent = workspace

local c = contact
local d = velocity.Unit
local w = d:Cross(Vector3.yAxis).Unit
local u = w:Cross(d).Unit
local rng = Random.new(7)
local function jit(a: number, b: number): number
	return a + (b - a) * rng:NextNumber()
end
local function clamp01(x: number): number
	return if x < 0 then 0 elseif x > 1 then 1 else x
end
local function outc(x: number): number
	x = clamp01(x)
	return 1 - (1 - x) ^ 3
end

local G = (ball:GetAttribute("Gravity") :: number?) or 55.436
local K = (ball:GetAttribute("Drag") :: number?) or 0.2038
local function pathAt(t: number): Vector3
	if t <= 0 then
		return c + velocity * t
	end
	local e = (1 - math.exp(-K * t)) / K
	local vt = -G / K
	return Vector3.new(c.X + velocity.X * e, c.Y + vt * t + (velocity.Y - vt) * e, c.Z + velocity.Z * e)
end

-- ---------------------------------------------------------------- palette (colour over life)
local WHITE = Color3.fromRGB(255, 255, 255)
local PALE = Color3.fromRGB(255, 224, 244)
local PINK = Color3.fromRGB(255, 95, 200)
local HOT = Color3.fromRGB(255, 60, 175)
local VIOLET = Color3.fromRGB(155, 77, 255)
local DEEP = Color3.fromRGB(80, 36, 150)
local INK = Color3.fromRGB(31, 11, 24)
local COOL = Color3.fromRGB(150, 205, 255)
local RAMP = { { 0, WHITE }, { 0.08, PALE }, { 0.25, PINK }, { 0.7, VIOLET }, { 1, DEEP } }
local function ramp(x: number): Color3
	x = clamp01(x)
	for j = 2, #RAMP do
		if x <= RAMP[j][1] then
			local a, b = RAMP[j - 1], RAMP[j]
			return (a[2] :: Color3):Lerp(b[2] :: Color3, (x - a[1]) / (b[1] - a[1]))
		end
	end
	return DEEP
end
-- a ColorSequence for a particle whose life runs over `life` s: the shared ramp read at e = age (white-hot at birth)
local function lifeColors(life: number, span: number, start: number?): ColorSequence
	local ks = {}
	for j = 0, 7 do
		local x = j / 7
		table.insert(ks, ColorSequenceKeypoint.new(x, ramp((start or 0) + x * life / span)))
	end
	return ColorSequence.new(ks)
end
-- bodies (star, rings, sweeps): white only on the contact frame, then straight to hot pink: a pale-pink body over a
-- third of the own view read as a 35 % white flash (qa.py net, N3 own, 2026-12-08)
local function bodyColors(life: number): ColorSequence
	local k1 = math.clamp(0.025 / life, 0.02, 0.3)
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, WHITE),
		ColorSequenceKeypoint.new(k1, HOT),
		ColorSequenceKeypoint.new(math.min(0.6, k1 + 0.5), VIOLET),
		ColorSequenceKeypoint.new(1, DEEP),
	})
end
local COLS = table.create(41)
for j = 0, 40 do
	COLS[j + 1] = ColorSequence.new(ramp(j / 40))
end
local INKCOL = ColorSequence.new(INK)
local function colAt(x: number): ColorSequence
	return COLS[math.floor(clamp01(x) * 40 + 0.5) + 1]
end
local TIP, FLAT, MID = {}, {}, {}
for j = 0, 20 do
	local a = j / 20
	TIP[j + 1] = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1 - a), NumberSequenceKeypoint.new(0.65, 1 - a * 0.85), NumberSequenceKeypoint.new(1, 1) })
	FLAT[j + 1] = NumberSequence.new(1 - a)
	MID[j + 1] = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 1 - a), NumberSequenceKeypoint.new(0.8, 1 - a), NumberSequenceKeypoint.new(1, 1) })
end
local function alphaSeq(set, a: number): NumberSequence
	return set[math.floor(clamp01(a) * 20 + 0.5) + 1]
end
local function nseq(pts: { { number } }): NumberSequence
	local ks = {}
	for _, p in pts do
		table.insert(ks, NumberSequenceKeypoint.new(p[1], p[2]))
	end
	return NumberSequence.new(ks)
end

-- ---------------------------------------------------------------- beams
type B = { b: Beam, a0: Attachment, a1: Attachment }
local function beam(le: number, z: number, segs: number?): B
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	a0.Parent, a1.Parent = holder, holder
	local b = Instance.new("Beam")
	b.Attachment0, b.Attachment1 = a0, a1
	b.FaceCamera = true
	b.LightInfluence = 0
	b.LightEmission = le
	b.ZOffset = z
	b.Segments = segs or 1
	b.Texture = ""
	b.Width0, b.Width1 = 0, 0
	b.Enabled = false
	b.Parent = holder
	return { b = b, a0 = a0, a1 = a1 }
end
local function line(o: B, p0: Vector3, p1: Vector3, w0: number, w1: number)
	o.a0.WorldPosition, o.a1.WorldPosition = p0, p1
	o.b.CurveSize0, o.b.CurveSize1 = 0, 0
	o.b.Width0, o.b.Width1 = w0, w1
	o.b.Enabled = w0 + w1 > 0.002 and (p1 - p0).Magnitude > 0.01
end
local function arc(o: B, ctr: Vector3, x: Vector3, y: Vector3, r: number, a: number, b: number, w0: number, w1: number)
	local p0 = ctr + (x * math.cos(a) + y * math.sin(a)) * r
	local p1 = ctr + (x * math.cos(b) + y * math.sin(b)) * r
	local t0 = -x * math.sin(a) + y * math.cos(a)
	local t1 = -x * math.sin(b) + y * math.cos(b)
	local n = x:Cross(y)
	o.a0.WorldCFrame = CFrame.fromMatrix(p0, t0, n:Cross(t0))
	o.a1.WorldCFrame = CFrame.fromMatrix(p1, t1, n:Cross(t1))
	local h = 4 / 3 * math.tan((b - a) / 4) * r
	o.b.CurveSize0, o.b.CurveSize1 = h, h
	o.b.Width0, o.b.Width1 = w0, w1
	o.b.Enabled = w0 + w1 > 0.002 and r > 0.01 and b - a > 0.01
end
local function off(o: B)
	o.b.Enabled = false
end

-- ---------------------------------------------------------------- particles (emitted on their beat)
local cam = workspace.CurrentCamera
-- the screen angle of a world direction (degrees, counter-clockwise from screen right): the sheets' +x = the ball out
local function screenDeg(dir: Vector3): number
	local cf = cam.CFrame
	return math.deg(math.atan2(dir:Dot(cf.UpVector), dir:Dot(cf.RightVector)))
end
local ROT_SIGN = __ROT_SIGN__ -- Studio check: +1 if Rotation is counter-clockwise on screen
local function emitter(name: string, at: CFrame, props: { [string]: any }): ParticleEmitter?
	local t = tex(name)
	if not t then
		return nil
	end
	local a = Instance.new("Attachment")
	a.WorldCFrame = at
	a.Parent = holder
	local p = Instance.new("ParticleEmitter")
	p.Texture = t
	p.Rate = 0
	p.LightInfluence = 0
	p.LockedToPart = false
	p.EmissionDirection = Enum.NormalId.Top
	p.Speed = NumberRange.new(0)
	p.SpreadAngle = Vector2.zero
	p.RotSpeed = NumberRange.new(0)
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = a
	return p
end
local function at(pos: Vector3, yAxis: Vector3): CFrame -- an attachment frame whose +Y (Top) is yAxis
	local x = yAxis:Cross(Vector3.xAxis)
	if x.Magnitude < 0.1 then
		x = yAxis:Cross(Vector3.zAxis)
	end
	x = x.Unit
	return CFrame.fromMatrix(pos, x, yAxis.Unit)
end
local beats: { { t: number, fn: () -> () } } = {}
local function onBeat(t: number, fn: () -> ())
	table.insert(beats, { t = t, fn = fn })
end
local dAng = screenDeg(d)
-- the burst blooms forward along the ball's path: off the hitter's lens (WCAG general-flash area from `own`: N4
-- covered 42 % of the screen at f6 with the burst on the contact), still huge from the side
local FWD = __FWD__
local ringAxis = (d * math.cos(math.rad(35)) + w * math.sin(math.rad(35))).Unit

-- 3a. the painted aimed star (yours: spike_star_aimed_13 v2), OneShot from f0, +x = the ball out
local STAR_LIFE = 0.22
local star = emitter("star", at(c + d * 1.5 * FWD, Vector3.yAxis), {
	FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
	FlipbookMode = Enum.ParticleFlipbookMode.OneShot,
	Lifetime = NumberRange.new(STAR_LIFE),
	Size = nseq({ { 0, 7.5 * SCALE }, { 0.15, 9 * SCALE }, { 1, 11 * SCALE } }),
	Transparency = nseq({ { 0, 0 }, { 0.55, 0 }, { 0.82, 0.45 }, { 1, 1 } }),
	Color = bodyColors(STAR_LIFE),
	LightEmission = 0.15,
	Brightness = 1,
	ZOffset = 0.2,
	Orientation = Enum.ParticleOrientation.FacingCamera,
	Rotation = NumberRange.new(ROT_SIGN * (dAng - 14), ROT_SIGN * (dAng + 14)),
})
onBeat(0, function()
	if star then
		star:Emit(2)
	end
end)
-- 3b. the star behind: library impact_stars, x1.4, rotated 25 deg, alpha 0.7, violet-leaning
local back = emitter("backstar", at(c + d * 3.5 * FWD, Vector3.yAxis), {
	FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
	FlipbookMode = Enum.ParticleFlipbookMode.Random,
	Lifetime = NumberRange.new(0.2),
	Size = nseq({ { 0, 6 * SCALE }, { 0.25, 12 * SCALE }, { 1, 13 * SCALE } }),
	Transparency = nseq({ { 0, 0.62 }, { 0.35, 0.66 }, { 0.75, 0.92 }, { 1, 1 } }),
	Color = ColorSequence.new(PINK, DEEP),
	LightEmission = 0.1,
	ZOffset = -0.5,
	Rotation = NumberRange.new(ROT_SIGN * (dAng + 25)),
})
onBeat(0.017, function()
	if back then
		back:Emit(1)
	end
end)
-- 3c. long code spears along the ball (the reference's long hairlines in a cone): line, not mass
type Spear = { dir: Vector3, len: number, w: number, life: number, o: B, ink: B }
local spears: { Spear } = {}
for j = 1, 6 do
	local th = math.rad(jit(2, 18))
	local ph = jit(0, 2 * math.pi)
	local dir = (d * math.cos(th) + (u * math.cos(ph) + w * math.sin(ph)) * math.sin(th)).Unit
	table.insert(spears, { dir = dir, len = jit(10, 18) * SCALE, w = jit(0.3, 0.5) * SCALE, life = jit(0.18, 0.3), o = beam(0.3, 0.1), ink = beam(0, -0.1) })
end

-- 4. the beam ribbon (Ribbon v2 block) wearing ball_trail v3 (stand-in for P2)
local P = {
	Segments = 6,
	Length = RIBBON_LEN,
	HeadGap = 1.9,
	MaxLag = 0.03,
	LeadTime = 0.045,
	LeadOver = 0.10,
	ErodeTime = 0.12,
	CoolTime = 0.12,
	CoolFloor = 0.35,
}
local trailTex = tex(__RIBBON_TEX__)
local P_TEXSPEED = 0.6
local look = {
	width = (if trailTex then 3.1 else 1.4) * SCALE,
	profile = { { 0, 0.45 }, { 0.1667, 1 }, { 0.5, 0.7 }, { 1, 0.05 } },
	fade = { { 0, 0.85 }, { 0.1667, 1 }, { 0.6, 0.75 }, { 1, 0 } },
	zOffset = 0,
	beamSegments = 6,
	textureSpeed = P_TEXSPEED,
	coolWidth = 0.6,
	layers = {
		{ name = "Backing", texture = "", wrap = trailTex ~= nil, width = 1.35, alpha = 0.6, color = { { 0, 31, 11, 24 }, { 1, 19, 9, 31 } }, colorPlain = { { 0, 31, 11, 24 }, { 1, 19, 9, 31 } }, lightEmission = 0, zOffset = -0.2, hot = false },
		{ name = "Body", texture = "", wrap = trailTex ~= nil, width = 1, alpha = 1, color = { { 0, 255, 255, 255 }, { 0.1, 255, 224, 244 }, { 0.35, 255, 95, 200 }, { 1, 155, 77, 255 } }, colorPlain = { { 0, 255, 224, 244 }, { 0.3, 255, 95, 200 }, { 1, 155, 77, 255 } }, lightEmission = 0.55, zOffset = 0, hot = false },
		{ name = "Solid", texture = "", wrap = false, width = 0.26, alpha = 0.9, color = { { 0, 255, 255, 255 }, { 0.08, 255, 224, 244 }, { 0.3, 255, 95, 200 }, { 1, 155, 77, 255 } }, colorPlain = { { 0, 255, 224, 244 }, { 0.3, 255, 95, 200 }, { 1, 155, 77, 255 } }, lightEmission = 0.6, zOffset = 0.05, hot = false },
		{ name = "Core", texture = "", wrap = false, width = if trailTex then 0.07 else 0.2, alpha = 1, color = { { 0, 255, 255, 255 }, { 1, 255, 224, 244 } }, colorPlain = { { 0, 255, 255, 255 }, { 1, 255, 224, 244 } }, lightEmission = 1, zOffset = 0.1, hot = true },
	},
	classes = { all = { width = 1, alpha = 1, white = true } },
}
local rib = Ribbon.new(P.Segments)
local ribView = Ribbon.build(holder, P.Segments, look :: any)
if trailTex then
	for li = 1, 2 do
		for _, b in ribView.layers[li].beams do
			b.Texture = trailTex
		end
	end
end
Ribbon.setClass(ribView, "all")
-- a Beam restarts its texture at u = 0, so one tile per segment repeats the painting's pieces at an even spacing
-- (N8, 2026-12-09): give every segment its own tile length and scroll speed, so the phases never line up
local TILE_MUL = { 1.0, 1.37, 0.81, 1.19, 0.92, 1.53, 0.74, 1.26 }
local SPEED_MUL = { 1.0, 0.71, 1.29, 0.86, 1.43, 0.64, 1.17, 0.93 }
if trailTex then
	for li = 1, 2 do
		for i, b in ribView.layers[li].beams do
			b.TextureSpeed = P_TEXSPEED * SPEED_MUL[(i - 1) % #SPEED_MUL + 1]
		end
	end
end
local RELEASE = 0.45
local speed = velocity.Magnitude

-- 4b. cool speed streaks riding the path (library wind_streaks, VelocityParallel, cool -> violet)
local streaks = emitter("streaks", at(pathAt(0.03), d), {
	FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
	FlipbookMode = Enum.ParticleFlipbookMode.Random,
	Orientation = Enum.ParticleOrientation.VelocityParallel,
	Lifetime = NumberRange.new(0.16, 0.26),
	Speed = NumberRange.new(speed * 0.45, speed * 0.7),
	SpreadAngle = Vector2.new(7, 7),
	Drag = 6,
	Size = nseq({ { 0, 1.3 * SCALE }, { 1, 0.6 * SCALE } }),
	Squash = nseq({ { 0, 1.6 }, { 1, 1 } }),
	Transparency = nseq({ { 0, 0.15 }, { 0.5, 0.3 }, { 1, 1 } }),
	Color = ColorSequence.new(COOL, VIOLET),
	LightEmission = 0.4,
	ZOffset = 0.05,
})
onBeat(0.017, function()
	if streaks then
		streaks:Emit(3)
	end
end)

-- ---------------------------------------------------------------- 5. rings
-- 5a. two thorny broken rings across the ball's direction at the contact (library shock_rings, Random members)
local function thornRing(t: number, pos: Vector3, s0: number, s1: number, life: number, alpha: number, z: number)
	local p = emitter("rings", at(pos, ringAxis), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
		FlipbookMode = Enum.ParticleFlipbookMode.Random,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Lifetime = NumberRange.new(life),
		Speed = NumberRange.new(2),
		Drag = 10,
		Size = nseq({ { 0, s0 * SCALE }, { 0.35, s1 * 0.9 * SCALE }, { 1, s1 * SCALE } }),
		Transparency = nseq({ { 0, 1 - alpha }, { 0.55, 1 - alpha }, { 1, 1 } }),
		Color = bodyColors(life),
		LightEmission = 0.2,
		ZOffset = z,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-60, 60),
	})
	onBeat(t, function()
		if p then
			p:Emit(1)
		end
	end)
end
thornRing(0.017, c + d * 3 * FWD, 4.8, 11.2, 0.26, 1, 0.05) -- the ring sizes are diameters: 5.6 and 7.5 studs radius at the end
thornRing(0.033, c + d * 5 * FWD, 5.6, 15, 0.3, 0.8, 0)
-- 5b. floor ring under the hitter (library shockwave flipbook, flat)
local floor = emitter("floor", at(Vector3.new(c.X - d.X * 2, 0.15, c.Z - d.Z * 2), Vector3.yAxis), {
	FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
	FlipbookMode = Enum.ParticleFlipbookMode.OneShot,
	Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
	Lifetime = NumberRange.new(0.3),
	Speed = NumberRange.new(0.5),
	Size = nseq({ { 0, 5 * SCALE }, { 1, 13 * SCALE } }),
	Transparency = nseq({ { 0, 0 }, { 0.7, 0.1 }, { 1, 1 } }),
	Color = ColorSequence.new(PINK, VIOLET),
	LightEmission = 0.1,
})
onBeat(0.017, function()
	if floor then
		floor:Emit(1)
	end
end)
-- 5c. thin sonic rings strung along the path where the ball passes (code arcs: exact and thin)
type Ring = { t0: number, ctr: Vector3, x: Vector3, y: Vector3, r0: number, r1: number, w: number, life: number,
	segs: { { a: number, b: number, o: B, die: number } }, thorns: { { a: number, len: number, o: B } } }
local rings: { Ring } = {}
local function ringAt(t0: number, pos: Vector3, axis: Vector3, r0: number, r1: number, wd: number, life: number, n: number)
	local x = axis:Cross(Vector3.yAxis)
	if x.Magnitude < 0.1 then
		x = axis:Cross(Vector3.xAxis)
	end
	x = x.Unit
	local y = axis:Cross(x).Unit
	local R: Ring = { t0 = t0, ctr = pos, x = x, y = y, r0 = r0 * SCALE, r1 = r1 * SCALE, w = wd * SCALE, life = life, segs = {}, thorns = {} }
	local step = 2 * math.pi / n
	local start = jit(0, step)
	for j = 0, n - 1 do
		if rng:NextNumber() > 0.22 then
			local a = start + j * step + jit(0, 0.12)
			local b = start + (j + 1) * step - jit(0.08, 0.3)
			table.insert(R.segs, { a = a, b = b, o = beam(0.3, 0.05, 6), die = jit(0.45, 0.85) })
		end
	end
	for _ = 1, 5 do
		table.insert(R.thorns, { a = jit(0, 2 * math.pi), len = jit(0.6, 1.4) * SCALE, o = beam(0.3, 0.05) })
	end
	table.insert(rings, R)
end
local function tiltAt(t: number): Vector3
	local tg = (pathAt(t + 0.007) - pathAt(t - 0.007)).Unit
	return (tg * math.cos(math.rad(35)) + tg:Cross(Vector3.yAxis).Unit * math.sin(math.rad(35))).Unit
end
ringAt(0.033, pathAt(0.033), tiltAt(0.033), 1.8, 4.6, 0.42, 0.24, 10)
ringAt(0.067, pathAt(0.067), tiltAt(0.067), 1.4, 3.6, 0.36, 0.22, 9)
ringAt(0.1, pathAt(0.1), tiltAt(0.1), 1.1, 2.8, 0.3, 0.2, 8)

-- ---------------------------------------------------------------- 6. the sweep: two painted strokes on 3D arcs
local strokeTex = tex("stroke")
local sweepAxis = (d * math.cos(math.rad(25)) + u * math.sin(math.rad(25))).Unit
local function plane(axis: Vector3): (Vector3, Vector3)
	local x = axis:Cross(Vector3.yAxis).Unit
	return x, axis:Cross(x).Unit
end
type Sweep = { o: B, ink: B, ctr: Vector3, x: Vector3, y: Vector3, r: number, w: number, t0: number, turn: number, span: number, grow: number, life: number }
local sweeps: { Sweep } = {}
local function addSweep(t0: number, axis: Vector3, ctr: Vector3, r: number, wd: number, turn: number, life: number, phase: number)
	local x, y = plane(axis)
	local cph, sph = math.cos(phase), math.sin(phase)
	x, y = x * cph + y * sph, -x * sph + y * cph
	if turn < 0 then -- a stroke always runs tail (u = 0) -> head (u = 1) with increasing angle: mirror the plane
		y, turn = -y, -turn
	end
	local o = beam(0.25, 0.02, 10)
	local ink = beam(0, -0.15, 10)
	if strokeTex then
		for _, b in { o.b, ink.b } do
			b.Texture = strokeTex
			b.TextureMode = Enum.TextureMode.Stretch
			b.TextureLength = 1
		end
	end
	table.insert(sweeps, { o = o, ink = ink, ctr = ctr, x = x, y = y, r = r * SCALE, w = wd * SCALE, t0 = t0, turn = turn, span = math.rad(165), grow = 0.06, life = life })
end
addSweep(0.017, sweepAxis, c + d * (1.5 + 2.5 * FWD) * SCALE, 4.6, 3.4, math.rad(300), 0.3, 0)
addSweep(0.05, (d * math.cos(math.rad(-20)) + w * math.sin(math.rad(-20))).Unit, c + d * (3 + 3 * FWD) * SCALE, 3.6, 2.4, math.rad(-260), 0.26, 2.2)

-- droplets shed by the sweep (library dots, Random members)
local drops = emitter("dots", at(c + d * 1.5, d), {
	FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
	FlipbookMode = Enum.ParticleFlipbookMode.Random,
	Lifetime = NumberRange.new(0.22, 0.38),
	Speed = NumberRange.new(10 * SCALE, 20 * SCALE),
	SpreadAngle = Vector2.new(80, 80),
	Drag = 5,
	Acceleration = Vector3.new(0, -12, 0),
	Size = nseq({ { 0, 0.9 * SCALE }, { 1, 0.1 } }),
	Transparency = nseq({ { 0, 0 }, { 0.7, 0.2 }, { 1, 1 } }),
	Color = ColorSequence.new(PINK, VIOLET),
	LightEmission = 0.3,
})
onBeat(0.05, function()
	if drops then
		drops:Emit(5)
	end
end)
onBeat(0.1, function()
	if drops then
		drops:Emit(4)
	end
end)

-- ---------------------------------------------------------------- 7. ink (yours: ink_flecks v3), behind everything
local tongues = emitter("ink", at(c, -d), {
	FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
	FlipbookMode = Enum.ParticleFlipbookMode.Random,
	Lifetime = NumberRange.new(0.26, 0.36),
	Speed = NumberRange.new(9, 16),
	SpreadAngle = Vector2.new(60, 60),
	Drag = 4,
	Size = nseq({ { 0, 3.5 * SCALE }, { 0.15, 6 * SCALE }, { 1, 2.5 * SCALE } }),
	Transparency = nseq({ { 0, 0 }, { 0.45, 0.1 }, { 1, 1 } }),
	RotSpeed = NumberRange.new(-90, 90),
	LightEmission = 0,
	ZOffset = -0.8,
	Rotation = NumberRange.new(ROT_SIGN * (screenDeg(-d) - 60), ROT_SIGN * (screenDeg(-d) + 60)),
})
local flecks = emitter("ink", at(c, -d), {
	FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
	FlipbookMode = Enum.ParticleFlipbookMode.Random,
	Lifetime = NumberRange.new(0.24, 0.4),
	Speed = NumberRange.new(14 * SCALE, 26 * SCALE),
	SpreadAngle = Vector2.new(100, 100),
	Drag = 4,
	Acceleration = Vector3.new(0, -16, 0),
	Size = nseq({ { 0, 1.8 * SCALE }, { 1, 0.6 * SCALE } }),
	Transparency = nseq({ { 0, 0.05 }, { 0.7, 0.2 }, { 1, 1 } }),
	LightEmission = 0,
	ZOffset = -0.4,
	Rotation = NumberRange.new(0, 360),
})
onBeat(0, function()
	if tongues then
		tongues:Emit(7)
	end
	if flecks then
		flecks:Emit(9)
	end
end)

-- ---------------------------------------------------------------- 8. sparks (library spark_streaks), outlive the rest
local sparks = emitter("sparks", at(c, d), {
	FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
	FlipbookMode = Enum.ParticleFlipbookMode.Random,
	Orientation = Enum.ParticleOrientation.VelocityParallel,
	Lifetime = NumberRange.new(0.2, 0.5),
	Speed = NumberRange.new(32 * SCALE, 72 * SCALE),
	SpreadAngle = Vector2.new(35, 35),
	Drag = 6,
	Acceleration = Vector3.new(0, -15, 0),
	Size = nseq({ { 0, 2.2 * SCALE }, { 1, 0.4 } }),
	Squash = nseq({ { 0, 1.5 }, { 1, 0.5 } }),
	Transparency = nseq({ { 0, 0 }, { 0.7, 0.1 }, { 1, 1 } }),
	Color = lifeColors(0.5, 0.5),
	LightEmission = 0.5,
	ZOffset = 0.3,
})
onBeat(0, function()
	if sparks then
		sparks:Emit(10)
	end
end)

-- ---------------------------------------------------------------- 1. core and 2. lens cross (code)
local core = Instance.new("Part")
core.Shape = Enum.PartType.Ball
core.Material = Enum.Material.Neon
core.Anchored, core.CanCollide, core.CanQuery, core.CanTouch, core.CastShadow = true, false, false, false, false
core.Color = WHITE
core.Size = Vector3.one * 0.1
core.Transparency = 1
core.Parent = holder
local cross = {}
for j = 1, 4 do
	cross[j] = { hot = beam(1, 0.4), ink = beam(0, 0.15) }
end

-- ---------------------------------------------------------------- the clock
local t0 = os.clock()
local DONE = 0.95
local fired = 0

local function update(e: number)
	for j = fired + 1, #beats do -- beats are in time order per layer; fire every due one once
		local bt = beats[j]
		if bt and bt.t <= e + 1e-6 and not (bt :: any).done then
			(bt :: any).done = true
			bt.fn()
		end
	end

	-- 1. core: full white on f0, gone by f3 (a core: the flash rule measures it)
	local kc = 1 - clamp01(e / 0.05)
	if kc > 0 then
		core.Size = Vector3.one * (2.4 * SCALE * (0.55 + 0.45 * kc))
		core.Position = c
		core.Color = WHITE:Lerp(PALE, 1 - kc)
		core.Transparency = 1 - kc ^ 0.5
	else
		core.Transparency = 1
	end

	-- 2. lens cross: hairlines across the screen; the long arm along the ball's screen direction, a pulse on f2-f4
	local cf = cam.CFrame
	local lookv = cf.LookVector
	local dp = d - lookv * d:Dot(lookv)
	local ax = if dp.Magnitude > 0.35 then dp.Unit else cf.RightVector
	local pr = lookv:Cross(ax).Unit
	local grow = outc(e / 0.05)
	local die = clamp01((e - 0.1) / 0.1)
	local pulse = if e > 0.03 and e < 0.07 then 1.6 else 1
	local lenF = (5 + 13 * grow) * (1 - die) * SCALE
	local lenP = (3 + 7 * outc(e / 0.035)) * (1 - clamp01((e - 0.07) / 0.09)) * SCALE
	local wc = 0.42 * pulse * (1 - die) * SCALE
	local col = colAt(e / 0.3)
	local arms = { { ax, lenF }, { -ax, lenF * 0.55 }, { pr, lenP }, { -pr, lenP * 0.8 } }
	for j, arm in arms do
		local dir, L = arm[1] :: Vector3, arm[2] :: number
		local q = cross[j]
		line(q.hot, c, c + dir * L, wc, 0)
		q.hot.b.Color = col
		q.hot.b.Transparency = alphaSeq(TIP, 1)
		q.hot.b.Brightness = if e < 0.034 then 3 else 1.5
		line(q.ink, c, c + dir * L * 0.9, wc * 2.4, 0)
		q.ink.b.Color = INKCOL
		q.ink.b.Transparency = alphaSeq(TIP, 0.45 * (1 - die))
	end

	-- 3c. spears: snap on f0, detach after f3 and travel out thinning
	for _, s in spears do
		if e > s.life then
			off(s.o)
			off(s.ink)
		else
			local x = e / s.life
			local tip = s.len * (0.9 + 0.1 * outc(e / 0.033) + 0.6 * (1 - math.exp(-math.max(e - 0.033, 0) / 0.09)))
			local root = math.min(s.len * 1.1 * (1 - math.exp(-math.max(e - 0.05, 0) / 0.06)), tip * 0.97)
			local wd = s.w * (1 - x) ^ 1.2
			line(s.o, c + s.dir * root, c + s.dir * tip, wd, 0)
			s.o.b.Color = colAt(e / 0.3)
			s.o.b.Transparency = alphaSeq(TIP, 1 - clamp01((x - 0.6) / 0.4))
			s.o.b.Brightness = if e < 0.034 then 2.5 else 1
			line(s.ink, c + s.dir * root, c + s.dir * tip * 0.95, wd * 1.9, 0)
			s.ink.b.Color = INKCOL
			s.ink.b.Transparency = alphaSeq(TIP, 0.5 * (1 - x))
		end
	end

	-- 4. ribbon (the block)
	local now = t0 + e
	local released = if e >= RELEASE then t0 + RELEASE else nil
	local headT, tailT, erode = Ribbon.span(now, t0, released, speed, P, P.LeadTime)
	if Ribbon.sample(rib, function(t)
		return pathAt(t - t0)
	end, headT, tailT, P.Length / P.Segments) then
		Ribbon.write(ribView, rib, 1, erode, Ribbon.heat(e, P))
		if trailTex then
			for li = 1, 2 do
				for i, b in ribView.layers[li].beams do
					b.TextureLength = rib.tile[i] * TILE_MUL[(i - 1) % #TILE_MUL + 1]
				end
			end
		end
	else
		Ribbon.hide(ribView)
	end

	-- 5c. sonic rings: grow out, thin, tear into thorns, erode segment by segment
	for _, R in rings do
		local a = e - R.t0
		local x = a / R.life
		if a < 0 or x > 1 then
			for _, s in R.segs do
				off(s.o)
			end
			for _, t in R.thorns do
				off(t.o)
			end
		else
			local r = R.r0 + (R.r1 - R.r0) * (1 - math.exp(-a / 0.06))
			local wd = R.w * (1 - x) ^ 1.4
			local col2 = colAt(0.25 + x * 0.7)
			for _, s in R.segs do
				if x > s.die then
					off(s.o)
				else
					local shrink = (s.b - s.a) * 0.25 * x
					arc(s.o, R.ctr, R.x, R.y, r, s.a + shrink, s.b - shrink, wd, wd * 0.4)
					s.o.b.Color = col2
					s.o.b.Transparency = alphaSeq(MID, 1)
				end
			end
			for _, t in R.thorns do
				local dir = R.x * math.cos(t.a) + R.y * math.sin(t.a)
				local r2 = r * (1 + 0.15 * x)
				line(t.o, R.ctr + dir * r2, R.ctr + dir * (r2 + t.len * (0.4 + 0.9 * x)), wd * 0.9, 0)
				t.o.b.Color = col2
				t.o.b.Transparency = alphaSeq(TIP, 1 - x)
			end
		end
	end

	-- 6. sweeps: the head turns (out-cubic, never stopping before death), the stroke grows to its span, then the tail
	-- catches up; one Beam per stroke so the painted strip runs tail -> head once
	for _, s in sweeps do
		local a = e - s.t0
		local x = a / s.life
		if a < 0 or x > 1 then
			off(s.o)
			off(s.ink)
		else
			local head = s.turn * (1 - (1 - x) ^ 2.2)
			local span = s.span * outc(a / s.grow) * (1 - clamp01((x - 0.55) / 0.45))
			local sg = if s.turn >= 0 then 1 else -1
			local a0, a1 = head - sg * span, head
			if sg < 0 then
				a0, a1 = a1, a0
			end
			local wd = s.w * (1 - 0.6 * x)
			-- tail (a0) thin, head (a1) full: for a negative turn the head is a0, so swap the widths
			local wt, wh = wd * 0.35, wd
			arc(s.o, s.ctr, s.x, s.y, s.r, a0, a1, if sg > 0 then wt else wh, if sg > 0 then wh else wt)
			s.o.b.Color = colAt(0.25 + x * 0.65)
			s.o.b.Transparency = alphaSeq(FLAT, 1 - clamp01((x - 0.6) / 0.4))
			arc(s.ink, s.ctr, s.x, s.y, s.r * 1.02, a0, a1, (if sg > 0 then wt else wh) * 1.5, (if sg > 0 then wh else wt) * 1.5)
			s.ink.b.Color = INKCOL
			s.ink.b.Transparency = alphaSeq(FLAT, 0.4 * (1 - x))
		end
	end
end

update(0) -- the contact frame itself: white-hot, the star and the ink emitted, the ribbon already on the path
local conn
conn = RunService.PreRender:Connect(function()
	local e = os.clock() - t0
	if e > DONE or not holder.Parent then
		conn:Disconnect()
		holder:Destroy()
		return
	end
	update(e)
end)
