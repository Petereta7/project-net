import sys
src = open("cues/N12.luau", encoding="utf-8").read()
def rep(old, new, n=1):
    global src
    assert src.count(old) == n, (src.count(old), old[:80])
    src = src.replace(old, new)

# --- B. head-on awareness for the aimed sprites
rep("local dAng = screenDeg(d)\n", """local dAng = screenDeg(d)
-- N13 (rule 2.11): how much of d lies across the screen (1 = side-on, 0 = straight at / away from the camera);
-- aimed sprites have no direction head-on, so they go radial there
local dScr = Vector2.new(d:Dot(cam.CFrame.RightVector), d:Dot(cam.CFrame.UpVector)).Magnitude
local HEADON = dScr < 0.35
""")
rep("	Rotation = NumberRange.new(ROT_SIGN * (dAng - 14), ROT_SIGN * (dAng + 14)),",
    "	Rotation = if HEADON then NumberRange.new(0, 360) else NumberRange.new(ROT_SIGN * (dAng - 14), ROT_SIGN * (dAng + 14)),")
rep("	Rotation = NumberRange.new(ROT_SIGN * (dAng + 25)),",
    "	Rotation = if HEADON then NumberRange.new(0, 360) else NumberRange.new(ROT_SIGN * (dAng + 25)),")
rep("	local arms = { { ax, lenF }, { -ax, lenF * 0.55 }, { pr, lenP }, { -pr, lenP * 0.8 } }",
    "	local arms = if dp.Magnitude > 0.35 then { { ax, lenF }, { -ax, lenF * 0.55 }, { pr, lenP }, { -pr, lenP * 0.8 } }\n\t\telse { { ax, lenF * 0.75 }, { -ax, lenF * 0.75 }, { pr, lenF * 0.75 }, { -pr, lenF * 0.75 } } -- N13: radial head-on")

# --- A. spears: a wider cone, so end-on they are spokes, not dots
rep("	local th = math.rad(jit(2, 18))", "	local th = math.rad(jit(7, 22)) -- N13: was 2-18 deg (end-on they shrank to dots)")

# --- C. ribbon head + glow puffs
rep("local RELEASE = 0.45\n", """local RELEASE = 0.45
-- 4c. (N13, rule 2.11) the ribbon's camera-facing head: end-on (own, floor) the ribbon is a dot, so a neon glow shell
-- rides the ball and glow puffs are left on the path; side-on they sit under the ribbon
local HEAD_END = 0.3
local headGlow = Instance.new("Part")
headGlow.Shape = Enum.PartType.Ball
headGlow.Material = Enum.Material.Neon
headGlow.Anchored, headGlow.CanCollide, headGlow.CanQuery, headGlow.CanTouch, headGlow.CastShadow = true, false, false, false, false
headGlow.Size = Vector3.one * 2.9 * SCALE
headGlow.Color = HOT
headGlow.Transparency = 1
headGlow.Parent = holder
local puffAtt = Instance.new("Attachment")
puffAtt.Parent = holder
local puffs: ParticleEmitter? = nil
if tex("dots") then
	local p = Instance.new("ParticleEmitter")
	p.Texture = tex("dots") :: string
	p.Rate = 0
	p.LightInfluence = 0
	p.LockedToPart = false
	p.Speed = NumberRange.new(0)
	p.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2
	p.FlipbookMode = Enum.ParticleFlipbookMode.Random
	p.Orientation = Enum.ParticleOrientation.FacingCamera
	p.Lifetime = NumberRange.new(0.12, 0.22)
	p.Size = nseq({ { 0, 1.7 * SCALE }, { 1, 0.3 * SCALE } })
	p.Transparency = nseq({ { 0, 0.1 }, { 0.6, 0.35 }, { 1, 1 } })
	p.Color = ColorSequence.new(HOT, VIOLET)
	p.LightEmission = 0.5
	p.Rotation = NumberRange.new(0, 360)
	p.ZOffset = 0.1
	p.Parent = puffAtt
	puffs = p
end
""")
rep("""	else
		Ribbon.hide(ribView)
	end
""", """	else
		Ribbon.hide(ribView)
	end
	-- 4c. the head (N13)
	if e < HEAD_END then
		local hp = pathAt(e)
		local k = 1 - clamp01((e - 0.12) / (HEAD_END - 0.12))
		headGlow.Position = hp
		headGlow.Color = HOT:Lerp(VIOLET, clamp01(e / HEAD_END))
		headGlow.Transparency = 1 - 0.6 * k * outc(e / 0.02)
		if puffs and e > 0.015 then
			puffAtt.WorldPosition = hp
			puffs:Emit(2)
		end
	else
		headGlow.Transparency = 1
	end
""")

# --- D. thorny rings: a shock cone of lines along the hit
rep("""local function thornRing(t: number, pos: Vector3, s0: number, s1: number, life: number, alpha: number, z: number)
""", """-- N13 (rule 2.11): a flat ring is edge-on from the side; each thorny ring gets a cone of shock lines along d (wider
-- ahead), rotationally even around d: spokes from the front, a fan with depth from the side
type Cone = { t0: number, pos: Vector3, s0: number, s1: number, life: number, alpha: number, lines: { { a: number, o: B } } }
local cones: { Cone } = {}
local function thornRing(t: number, pos: Vector3, s0: number, s1: number, life: number, alpha: number, z: number)
	local K: Cone = { t0 = t, pos = pos, s0 = s0, s1 = s1, life = life, alpha = alpha, lines = {} }
	local n = 12
	local st = jit(0, 2 * math.pi / n)
	for j = 0, n - 1 do
		table.insert(K.lines, { a = st + j * 2 * math.pi / n + jit(-0.12, 0.12), o = beam(0.3, 0.02) })
	end
	table.insert(cones, K)
""")
rep("""	-- 5c. sonic rings: grow out, thin, tear into thorns, erode segment by segment
""", """	-- 5a'. shock cones (N13)
	for _, K in cones do
		local a = e - K.t0
		local x = a / K.life
		if a < 0 or x > 1 then
			for _, L in K.lines do
				off(L.o)
			end
		else
			local sz = if x < 0.35 then K.s0 + (K.s1 * 0.9 - K.s0) * (x / 0.35) else K.s1 * (0.9 + 0.1 * (x - 0.35) / 0.65)
			local R = sz * 0.5 * 0.9 * SCALE
			local al = K.alpha * (1 - clamp01((x - 0.5) / 0.5))
			local col = colAt(0.25 + x * 0.7)
			local wd = 0.24 * SCALE * (1 - x) ^ 1.2
			for _, L in K.lines do
				local dir = w * math.cos(L.a) + u * math.sin(L.a)
				line(L.o, K.pos - d * (1.2 * SCALE) + dir * R * 0.4, K.pos + d * (2.2 * SCALE) + dir * R, wd * 0.5, wd)
				L.o.b.Color = col
				L.o.b.Transparency = alphaSeq(MID, al)
			end
		end
	end

	-- 5c. sonic rings: grow out, thin, tear into thorns, erode segment by segment
""")

# --- E. sonic ring thorns rake back along the flight (and more of them)
rep("	local R: Ring = { t0 = t0, ctr = pos, x = x, y = y,", "	local R: Ring = { ax = axis.Unit, t0 = t0, ctr = pos, x = x, y = y,")
rep("type Ring = { t0: number,", "type Ring = { ax: Vector3, t0: number,")
rep("""	for _ = 1, 5 do
		table.insert(R.thorns""", """	for _ = 1, 9 do -- N13: 9 thorns, raked back along the flight (was 5, flat in the ring's plane)
		table.insert(R.thorns""")
rep("				line(t.o, R.ctr + dir * r2, R.ctr + dir * (r2 + t.len * (0.4 + 0.9 * x)), wd * 0.9, 0)",
    "				local tl = t.len * (0.4 + 0.9 * x)\n\t\t\t\tline(t.o, R.ctr + dir * r2, R.ctr + dir * (r2 + tl) - R.ax * (tl * 1.6), wd * 0.9, 0)")

# --- F. sweeps: a forward helix around d
rep("""local function off(o: B)""", """-- N13: an arc that also advances along `ax` (zr studs per radian): one cubic, handles from the helix's tangents
local function helixArc(o: B, ctr: Vector3, x: Vector3, y: Vector3, ax: Vector3, zr: number, r: number, a: number, b: number, w0: number, w1: number)
	local p0 = ctr + (x * math.cos(a) + y * math.sin(a)) * r + ax * (zr * a)
	local p1 = ctr + (x * math.cos(b) + y * math.sin(b)) * r + ax * (zr * b)
	local d0 = (-x * math.sin(a) + y * math.cos(a)) * r + ax * zr
	local d1 = (-x * math.sin(b) + y * math.cos(b)) * r + ax * zr
	local h0 = d0.Magnitude * 4 / 3 * math.tan((b - a) / 4)
	local h1 = d1.Magnitude * 4 / 3 * math.tan((b - a) / 4)
	local t0, t1 = d0.Unit, d1.Unit
	o.a0.WorldCFrame = CFrame.fromMatrix(p0, t0, ax:Cross(t0).Unit)
	o.a1.WorldCFrame = CFrame.fromMatrix(p1, t1, ax:Cross(t1).Unit)
	o.b.CurveSize0, o.b.CurveSize1 = h0, h1
	o.b.Width0, o.b.Width1 = w0, w1
	o.b.Enabled = w0 + w1 > 0.002 and r > 0.01 and b - a > 0.01
end
local function off(o: B)""")
rep("type Sweep = { o: B,", "type Sweep = { ax: Vector3, zr: number, o: B,")
rep("	table.insert(sweeps, { o = o, ink = ink,", "	table.insert(sweeps, { ax = axis.Unit, zr = 4.2 * SCALE / (2 * math.pi), o = o, ink = ink,")
rep("			arc(s.o, s.ctr, s.x, s.y, s.r, a0, a1, if sg > 0 then wt else wh, if sg > 0 then wh else wt)",
    "			helixArc(s.o, s.ctr, s.x, s.y, s.ax, s.zr, s.r, a0, a1, if sg > 0 then wt else wh, if sg > 0 then wh else wt)")
rep("			arc(s.ink, s.ctr, s.x, s.y, s.r * 1.02, a0, a1, (if sg > 0 then wt else wh) * 1.5, (if sg > 0 then wh else wt) * 1.5)",
    "			helixArc(s.ink, s.ctr, s.x, s.y, s.ax, s.zr, s.r * 1.02, a0, a1, (if sg > 0 then wt else wh) * 1.5, (if sg > 0 then wh else wt) * 1.5)")

# --- G. floor crown
rep("""-- 5c. thin sonic rings strung along the path""", """-- 5b'. (N13, rule 2.11) a crown standing on the floor ring: the flat ring is edge-on from a low camera
local FLOOR_C = Vector3.new(c.X - d.X * 2, 0.15, c.Z - d.Z * 2)
local crown: { { a: number, h: number, o: B } } = {}
for j = 0, 15 do
	table.insert(crown, { a = j * 2 * math.pi / 16 + jit(-0.1, 0.1), h = jit(0.7, 1.2), o = beam(0.3, 0.02) })
end
-- 5c. thin sonic rings strung along the path""")
rep("""	-- 5a'. shock cones (N13)""", """	-- 5b'. floor crown (N13): on the floor ring's radius, strokes leaning out, short-lived like the ring
	do
		local x = (e - 0.017) / 0.3
		for _, s in crown do
			if x < 0 or x > 1 then
				off(s.o)
			else
				local r = 0.5 * (5 + 8 * x) * SCALE * 0.82
				local hgt = 2.6 * SCALE * s.h * (1 - x) ^ 1.1 * outc(x / 0.12)
				local dir = Vector3.new(math.cos(s.a), 0, math.sin(s.a))
				local base = FLOOR_C + dir * r
				line(s.o, base, base + Vector3.yAxis * hgt + dir * hgt * 0.35, 0.34 * SCALE * (1 - x), 0.02)
				s.o.b.Color = colAt(0.25 + x * 0.7)
				s.o.b.Transparency = alphaSeq(TIP, 1 - clamp01((x - 0.5) / 0.5))
			end
		end
	end

	-- 5a'. shock cones (N13)""")

# --- H. camera-facing glints with the sparks and streaks
rep("""onBeat(0, function()
	if sparks then
		sparks:Emit(10)
	end
end)""", """onBeat(0, function()
	if sparks then
		sparks:Emit(10)
	end
end)
-- 8b. (N13, rule 2.11) glints: the sparks and streaks are VelocityParallel, end-on they vanish; round camera-facing
-- glints fly the same cone and read from every side
local glints = emitter("dots", at(c, d), {
	FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
	FlipbookMode = Enum.ParticleFlipbookMode.Random,
	Orientation = Enum.ParticleOrientation.FacingCamera,
	Lifetime = NumberRange.new(0.2, 0.45),
	Speed = NumberRange.new(30 * SCALE, 70 * SCALE),
	SpreadAngle = Vector2.new(35, 35),
	Drag = 6,
	Acceleration = Vector3.new(0, -15, 0),
	Size = nseq({ { 0, 0.9 * SCALE }, { 1, 0.15 } }),
	Transparency = nseq({ { 0, 0 }, { 0.7, 0.15 }, { 1, 1 } }),
	Color = lifeColors(0.45, 0.5, 0.1),
	LightEmission = 0.6,
	ZOffset = 0.3,
})
onBeat(0, function()
	if glints then
		glints:Emit(8)
	end
end)
onBeat(0.017, function()
	if glints then
		glints:Emit(4)
	end
end)""")
open("cues/N13.luau", "w", encoding="utf-8").write(src)
print("ok", len(src))
