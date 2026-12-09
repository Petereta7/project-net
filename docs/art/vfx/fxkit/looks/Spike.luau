--!strict
-- Looks/Spike: the human's keeper spike ("N13", 2026-12-09) on FxKit.
--
-- This is docs/art/vfx/spike_v2/prototype/N13.luau re-expressed 1:1: the same layers in the same order, the same
-- values, curves, counts, colours, placements and timing (seconds since the contact). Only the plumbing changed:
--   * instances come from kit.emitter / kit.beam / kit.part / kit.attachment (pooled), never Instance.new;
--   * textures are keys resolved by kit.tex (the game: uploaded ids; the lab: local files);
--   * script randomness is kit.rand, drawn in N13's order from N13's seed (the random take repeats N13's), emitter
--     ranges are kit.range / kit.spread (the deterministic switch collapses both);
--   * the clock is the kit's (update(e)), the ball's path is ctx.pathAt (the path the ball is DRAWN from), the
--     camera is ctx.cam();
--   * every number is in N below (the game mirrors N into Config.Anim.Fx.Looks.Spike and hands it back as Look.N).
-- Each section names its N13.luau line range. The section table: references/net-fxkit.md 6 (README.md in the repo's
-- docs/art/vfx/fxkit/). What is NOT carried over, and why (the same table, "plumbing"): N13's stand-in ball path
-- (G / K, lines 689-698: ctx.pathAt replaces it), its holder Part and RunService loop (the kit's), os.clock. The kit
-- runs update(0) on the contact itself (N13:1499) and its step replaces the PreRender loop (N13:1500-1509).
--
-- Allocation: build() makes this play's small state tables (as N13 did per cast); every sequence is built once per N
-- and cached. update() allocates no table and no closure; it does make CFrame / Color3 values (attachment frames,
-- the core's and the head's colour), as N13 did.

-- N:BEGIN (net_export.py copies this table into look/Spike.config.luau as Config.Anim.Fx.Looks.Spike)
local N = {
	Seed = 7, -- N13:677
	Done = 0.95, -- N13:1286 s: the play ends, every instance returns to the pool
	Scale = 1.15, -- N13:655 x every size marked "x Scale"
	RotSign = 1, -- N13:829 +1: Rotation is counter-clockwise on screen
	HeadOn = 0.35, -- N13:869 below this share of d across the screen, aimed sprites go radial
	Fwd = 1.8, -- N13:872 the burst blooms forward along the path, off the hitter's lens
	AxisGuard = 0.1, -- N13:855, 1098 a cross product shorter than this picks the other reference axis
	Palette = { -- N13:701-708
		White = { 255, 255, 255 },
		Pale = { 255, 224, 244 },
		Pink = { 255, 95, 200 },
		Hot = { 255, 60, 175 },
		Violet = { 155, 77, 255 },
		Deep = { 80, 36, 150 },
		Ink = { 31, 11, 24 },
		Cool = { 150, 205, 255 },
	},
	Ramp = { -- N13:709
		{ At = 0, Color = "White" },
		{ At = 0.08, Color = "Pale" },
		{ At = 0.25, Color = "Pink" },
		{ At = 0.7, Color = "Violet" },
		{ At = 1, Color = "Deep" },
	},
	Curves = {
		OutPow = 3, -- N13:686 the out-cubic
		LifeKeys = 7, -- N13:723-724 lifeColors: keypoints 0..7
		BodyWhite = 0.025, -- N13:732 s a body stays white
		BodyK1 = { 0.02, 0.3 }, -- N13:732
		BodyViolet = { 0.6, 0.5 }, -- N13:736 min(0.6, k1 + 0.5)
		ColSteps = 40, -- N13:740-746 the colour table's steps
		AlphaSteps = 20, -- N13:749-756 the alpha tables' steps
		Round = 0.5, -- N13:746, 756 round to the nearest step
		Tip = { 0.65, 0.85 }, -- N13:751 TIP: at 0.65 the alpha is x 0.85
		Mid = { 0.2, 0.8 }, -- N13:753 MID: clear at both ends, full between
	},
	Beam = { MinWidth = 0.002, MinLength = 0.01, MinRadius = 0.01, MinArc = 0.01 }, -- N13:788, 801, 816
	Star = { -- N13:875-894
		Tex = "star",
		Life = 0.22,
		At = 1.5, -- x Fwd studs along d
		Size = { { 0, 7.5 }, { 0.15, 9 }, { 1, 11 } }, -- x Scale
		Transparency = { { 0, 0 }, { 0.55, 0 }, { 0.82, 0.45 }, { 1, 1 } },
		LightEmission = 0.15,
		Brightness = 1,
		ZOffset = 0.2,
		RotHeadOn = { 0, 360 },
		RotSpread = 14,
		Beat = 0,
		Count = 2,
	},
	Back = { -- N13:895-911
		Tex = "backstar",
		At = 3.5,
		Life = 0.2,
		Size = { { 0, 6 }, { 0.25, 12 }, { 1, 13 } },
		Transparency = { { 0, 0.62 }, { 0.35, 0.66 }, { 0.75, 0.92 }, { 1, 1 } },
		LightEmission = 0.1,
		ZOffset = -0.5,
		RotHeadOn = { 0, 360 },
		RotOffset = 25,
		Beat = 0.017,
		Count = 1,
	},
	Spears = { -- N13:912-920 (made), 1336-1354 (every frame)
		Count = 6,
		ConeDeg = { 7, 22 },
		Len = { 10, 18 }, -- x Scale
		Width = { 0.3, 0.5 }, -- x Scale
		Life = { 0.18, 0.3 },
		LightEmission = 0.3,
		ZOffset = 0.1,
		InkLightEmission = 0,
		InkZOffset = -0.1,
		TipBase = 0.9,
		TipSnap = 0.1,
		SnapTime = 0.033,
		TipTravel = 0.6,
		TravelTau = 0.09,
		RootMul = 1.1,
		RootDelay = 0.05,
		RootTau = 0.06,
		RootCap = 0.97,
		WidthPow = 1.2,
		ColorSpan = 0.3,
		Fade = { 0.6, 0.4 },
		HotUntil = 0.034,
		HotBrightness = 2.5,
		Brightness = 1,
		InkTip = 0.95,
		InkWidth = 1.9,
		InkAlpha = 0.5,
	},
	Ribbon = { -- N13:922-973 (made), 1356-1373 (every frame); the block: N13:1-647
		Tex = "beamstrip2",
		Segments = 6,
		Length = 0.3, -- N13:656
		HeadGap = 1.9,
		MaxLag = 0.03,
		LeadTime = 0.045,
		LeadOver = 0.10,
		ErodeTime = 0.12,
		CoolTime = 0.12,
		CoolFloor = 0.35,
		TextureSpeed = 0.6,
		Width = 3.1, -- x Scale
		WidthNoArt = 1.4,
		Profile = { { 0, 0.45 }, { 0.1667, 1 }, { 0.5, 0.7 }, { 1, 0.05 } },
		Fade = { { 0, 0.85 }, { 0.1667, 1 }, { 0.6, 0.75 }, { 1, 0 } },
		ZOffset = 0,
		BeamSegments = 6,
		CoolWidth = 0.6,
		TexturedLayers = 2, -- N13:955, 967, 1365 the first two layers wear the strip
		CoreWidthNoArt = 0.2,
		Layers = {
			{
				Name = "Backing",
				Width = 1.35,
				Alpha = 0.6,
				Color = { { 0, 31, 11, 24 }, { 1, 19, 9, 31 } },
				LightEmission = 0,
				ZOffset = -0.2,
				Hot = false,
			},
			{
				Name = "Body",
				Width = 1,
				Alpha = 1,
				Color = {
					{ 0, 255, 255, 255 },
					{ 0.1, 255, 224, 244 },
					{ 0.35, 255, 95, 200 },
					{ 1, 155, 77, 255 },
				},
				LightEmission = 0.55,
				ZOffset = 0,
				Hot = false,
			},
			{
				Name = "Solid",
				Width = 0.26,
				Alpha = 0.9,
				Color = {
					{ 0, 255, 255, 255 },
					{ 0.08, 255, 224, 244 },
					{ 0.3, 255, 95, 200 },
					{ 1, 155, 77, 255 },
				},
				LightEmission = 0.6,
				ZOffset = 0.05,
				Hot = false,
			},
			{
				Name = "Core",
				Width = 0.07,
				Alpha = 1,
				Color = { { 0, 255, 255, 255 }, { 1, 255, 224, 244 } },
				LightEmission = 1,
				ZOffset = 0.1,
				Hot = true,
			},
		},
		Class = { Width = 1, Alpha = 1 }, -- N13:950 one viewer class: everyone sees the same ribbon
		TileMul = { 1 }, -- N13:964 one tile per segment
		SpeedMul = { 1 }, -- N13:965
		Release = 0.45, -- N13:973
		WriteScale = 1, -- N13:1363
		Eps = 1e-4, -- N13:93
		FrameUp = 0.9, -- N13:350
		TextureLength = 1, -- N13:517 until the first frame writes the tile
		LightInfluence = 0, -- N13:522
		Brightness = 1, -- N13:523
	},
	Head = { -- N13:974-984 (made), 1374-1391 (every frame)
		End = 0.3,
		Size = 2.9, -- x Scale
		FadeFrom = 0.12,
		NearStart = 3, -- studs from the camera: fully faded
		NearSpan = 6, -- full again 6 studs further
		Alpha = 0.6,
		InTime = 0.02,
		PuffFrom = 0.015,
		PuffMinCam = 10, -- no puffs within 10 studs of the camera
		PuffCount = 2,
	},
	Puffs = { -- N13:985-1007
		Tex = "dots",
		Speed = 0,
		Life = { 0.12, 0.22 },
		Size = { { 0, 1.7 }, { 1, 0.3 } }, -- x Scale
		Transparency = { { 0, 0.1 }, { 0.6, 0.35 }, { 1, 1 } },
		LightEmission = 0.5,
		Rot = { 0, 360 },
		ZOffset = 0.1,
	},
	Streaks = { -- N13:1010-1030
		Tex = "streaks",
		PathT = 0.03,
		Life = { 0.16, 0.26 },
		Speed = { 0.45, 0.7 }, -- x the ball's speed
		Spread = { 7, 7 },
		Drag = 6,
		Size = { { 0, 1.3 }, { 1, 0.6 } }, -- x Scale
		Squash = { { 0, 1.6 }, { 1, 1 } },
		Transparency = { { 0, 0.15 }, { 0.5, 0.3 }, { 1, 1 } },
		LightEmission = 0.4,
		ZOffset = 0.05,
		Beat = 0.017,
		Count = 3,
	},
	Thorn = { -- N13:1032-1068 (made), 1411-1432 (the shock cones, every frame)
		Tex = "rings",
		Lines = 12,
		LineJitter = 0.12,
		LineLightEmission = 0.3,
		LineZOffset = 0.02,
		Speed = 2,
		Drag = 10,
		SizeMid = { 0.35, 0.9 }, -- at 0.35 of the life the ring is 0.9 of its end size
		FadeFrom = 0.55,
		LightEmission = 0.2,
		Rot = { 0, 360 },
		RotSpeed = { -60, 60 },
		Count = 1,
		Rings = { -- T s, At x Fwd studs along d, S0 -> S1 studs across (x Scale), Life s, Alpha, ZOffset
			{ T = 0.017, At = 3, S0 = 4.8, S1 = 11.2, Life = 0.26, Alpha = 1, ZOffset = 0.05 },
			{ T = 0.033, At = 5, S0 = 5.6, S1 = 15, Life = 0.3, Alpha = 0.8, ZOffset = 0 },
		},
		ConeEnd = { 0.1, 0.65 }, -- N13:1420 the last 0.1 of the size over the last 0.65 of the life
		ConeRadius = { 0.5, 0.9 }, -- N13:1421
		ConeFade = { 0.5, 0.5 }, -- N13:1422
		ConeColor = { 0.25, 0.7 }, -- N13:1423
		ConeWidth = 0.24, -- x Scale
		ConeWidthPow = 1.2,
		ConeBack = 1.2, -- x Scale studs behind the ring
		ConeFwd = 2.2, -- x Scale studs ahead of it
		ConeInner = 0.4,
		ConeTail = 0.5,
	},
	Floor = { -- N13:1069-1085
		Tex = "floor",
		Back = 2, -- studs behind the contact along d (flat)
		Y = 0.15,
		Life = 0.3,
		Speed = 0.5,
		Size = { { 0, 5 }, { 1, 13 } }, -- x Scale
		Transparency = { { 0, 0 }, { 0.7, 0.1 }, { 1, 1 } },
		LightEmission = 0.1,
		Beat = 0.017,
		Count = 1,
	},
	Crown = { -- N13:1086-1091 (made), 1393-1409 (every frame)
		Count = 16,
		AngleJitter = 0.1,
		Height = { 0.7, 1.2 },
		LightEmission = 0.3,
		ZOffset = 0.02,
		T0 = 0.017,
		Life = 0.3,
		Radius = { 0.5, 5, 8, 0.82 }, -- 0.5 x (5 + 8 x) x Scale x 0.82
		HeightMul = 2.6, -- x Scale
		HeightPow = 1.1,
		Rise = 0.12,
		Lean = 0.35,
		Width = 0.34, -- x Scale
		TipWidth = 0.02,
		Color = { 0.25, 0.7 },
		Fade = { 0.5, 0.5 },
	},
	Sonic = { -- N13:1092-1124 (made), 1434-1468 (every frame)
		Gap = 0.22, -- the share of segments left out
		StartJitter = 0.12,
		EndJitter = { 0.08, 0.3 },
		LightEmission = 0.3,
		ZOffset = 0.05,
		Segments = 6,
		Die = { 0.45, 0.85 },
		Thorns = 9,
		ThornLen = { 0.6, 1.4 }, -- x Scale
		TangentDt = 0.007,
		Rings = { -- T s (also the path time it sits at), R0 -> R1 studs radius (x Scale), Width (x Scale), Life, N
			{ T = 0.033, R0 = 1.8, R1 = 4.6, Width = 0.42, Life = 0.24, N = 10 },
			{ T = 0.067, R0 = 1.4, R1 = 3.6, Width = 0.36, Life = 0.22, N = 9 },
			{ T = 0.1, R0 = 1.1, R1 = 2.8, Width = 0.3, Life = 0.2, N = 8 },
		},
		GrowTau = 0.06,
		WidthPow = 1.4,
		Color = { 0.25, 0.7 },
		Shrink = 0.25,
		TailWidth = 0.4,
		Alpha = 1,
		ThornOut = 0.15,
		ThornGrow = { 0.4, 0.9 },
		ThornRake = 1.6,
		ThornWidth = 0.9,
	},
	Sweep = { -- N13:1126-1155 (made), 1470-1496 (every frame)
		Tex = "stroke",
		LightEmission = 0.25,
		ZOffset = 0.02,
		Segments = 10,
		InkLightEmission = 0,
		InkZOffset = -0.15,
		TextureLength = 1,
		Pitch = 4.2, -- x Scale studs forward per turn
		SpanDeg = 165,
		Grow = 0.06,
		Strokes = { -- T s; centre c + d x (At[1] + At[2] x Fwd) x Scale; R, Width x Scale; Turn deg; Life; Phase rad
			{ T = 0.017, At = { 1.5, 2.5 }, R = 4.6, Width = 3.4, TurnDeg = 300, Life = 0.3, Phase = 0 },
			{ T = 0.05, At = { 3, 3 }, R = 3.6, Width = 2.4, TurnDeg = -260, Life = 0.26, Phase = 2.2 },
		},
		HeadPow = 2.2,
		SpanFade = { 0.55, 0.45 },
		WidthLoss = 0.6,
		TailWidth = 0.35,
		Color = { 0.25, 0.65 },
		Fade = { 0.6, 0.4 },
		InkRadius = 1.02,
		InkWidth = 1.5,
		InkAlpha = 0.4,
	},
	Drops = { -- N13:1157-1180
		Tex = "dots",
		At = 1.5,
		Life = { 0.22, 0.38 },
		Speed = { 10, 20 }, -- x Scale
		Spread = { 80, 80 },
		Drag = 5,
		Acceleration = { 0, -12, 0 },
		Size = { { 0, 0.9 }, { 1, 0.1 } }, -- the first x Scale, the last as written
		Transparency = { { 0, 0 }, { 0.7, 0.2 }, { 1, 1 } },
		LightEmission = 0.3,
		Beats = { { 0.05, 5 }, { 0.1, 4 } }, -- { s, count }
	},
	Ink = { -- N13:1182-1218
		Tex = "ink",
		Beat = 0,
		Tongues = {
			Life = { 0.26, 0.36 },
			Speed = { 9, 16 }, -- as written (not x Scale)
			Spread = { 60, 60 },
			Drag = 4,
			Size = { { 0, 3.5 }, { 0.15, 6 }, { 1, 2.5 } }, -- x Scale
			Transparency = { { 0, 0 }, { 0.45, 0.1 }, { 1, 1 } },
			RotSpeed = { -90, 90 },
			LightEmission = 0,
			ZOffset = -0.8,
			RotSpread = 60,
			Count = 7,
		},
		Flecks = {
			Life = { 0.24, 0.4 },
			Speed = { 14, 26 }, -- x Scale
			Spread = { 100, 100 },
			Drag = 4,
			Acceleration = { 0, -16, 0 },
			Size = { { 0, 1.8 }, { 1, 0.6 } }, -- x Scale
			Transparency = { { 0, 0.05 }, { 0.7, 0.2 }, { 1, 1 } },
			LightEmission = 0,
			ZOffset = -0.4,
			Rot = { 0, 360 },
			Count = 9,
		},
	},
	Sparks = { -- N13:1220-1241
		Tex = "sparks",
		Life = { 0.2, 0.5 },
		Speed = { 32, 72 }, -- x Scale
		Spread = { 35, 35 },
		Drag = 6,
		Acceleration = { 0, -15, 0 },
		Size = { { 0, 2.2 }, { 1, 0.4 } }, -- the first x Scale, the last as written
		Squash = { { 0, 1.5 }, { 1, 0.5 } },
		Transparency = { { 0, 0 }, { 0.7, 0.1 }, { 1, 1 } },
		ColorLife = { 0.5, 0.5 }, -- lifeColors(life, span)
		LightEmission = 0.5,
		ZOffset = 0.3,
		Beat = 0,
		Count = 10,
	},
	Glints = { -- N13:1242-1268
		Tex = "dots",
		Life = { 0.2, 0.45 },
		Speed = { 30, 70 }, -- x Scale
		Spread = { 35, 35 },
		Drag = 6,
		Acceleration = { 0, -15, 0 },
		Size = { { 0, 0.9 }, { 1, 0.15 } }, -- the first x Scale, the last as written
		Transparency = { { 0, 0 }, { 0.7, 0.15 }, { 1, 1 } },
		ColorLife = { 0.45, 0.5, 0.1 }, -- lifeColors(life, span, start)
		LightEmission = 0.6,
		ZOffset = 0.3,
		Beats = { { 0, 8 }, { 0.017, 4 } },
	},
	Core = { -- N13:1270-1278 (made), 1298-1307 (every frame)
		InitSize = 0.1,
		Time = 0.05,
		Size = 2.4, -- x Scale
		SizeCurve = { 0.55, 0.45 },
		AlphaPow = 0.5,
	},
	Cross = { -- N13:1279-1282 (made), 1309-1334 (every frame)
		Arms = 4,
		HotLightEmission = 1,
		HotZOffset = 0.4,
		InkLightEmission = 0,
		InkZOffset = 0.15,
		AxisMin = 0.35,
		Grow = 0.05,
		Die = { 0.1, 0.1 },
		PulseSpan = { 0.03, 0.07 },
		Pulse = 1.6,
		LenF = { 5, 13 }, -- x Scale
		LenP = { 3, 7 }, -- x Scale
		LenPGrow = 0.035,
		LenPDie = { 0.07, 0.09 },
		Width = 0.42, -- x Scale
		ColorSpan = 0.3,
		BackArm = 0.55,
		SideBack = 0.8,
		Radial = 0.75,
		HotAlpha = 1,
		HotUntil = 0.034,
		HotBrightness = 3,
		Brightness = 1.5,
		InkLen = 0.9,
		InkWidth = 2.4,
		InkAlpha = 0.45,
	},
}
-- N:END

type Ctx = {
	contact: Vector3,
	velocity: Vector3,
	d: Vector3,
	speed: number,
	pathAt: (t: number) -> Vector3,
	cam: () -> CFrame,
	clock: () -> number,
	viewer: { flash: boolean, own: boolean },
	deterministic: boolean,
}
type Kit = any -- FxKit.Kit (the Look does not require the kit: it is handed in)
type Keys = { { number } }

local Look = {}
Look.name = "Spike"
Look.N = N :: any
-- Reduce Motion / quality <= LowQuality: the kit plays nothing of this Look and hands the play to the host's
-- fallback of this name (the game: today's spike rows in SpikeFx, with the plain Trail).
Look.fallback = { name = "SpikeRows", when = { "ReduceMotion", "LowQuality" } }

-- ============================================================================== helpers (N13:678-687, 700-764)

local function clamp01(x: number): number -- N13:681-683
	return if x < 0 then 0 elseif x > 1 then 1 else x
end

-- Everything built from N alone, made once per N table and reused by every play (N13 rebuilt it per cast).
type Tables = {
	outPow: number,
	color: { [string]: Color3 },
	cols: { ColorSequence }, -- N13:740-743
	inkCol: ColorSequence, -- N13:744
	tip: { NumberSequence }, -- N13:748-754
	flat: { NumberSequence },
	mid: { NumberSequence },
	seq: { [any]: NumberSequence }, -- by the N key list it was built from
	cseq: { [any]: ColorSequence },
	body: { [number]: ColorSequence }, -- by life
	derived: { [any]: { Keys } }, -- key lists worked out from a row of N (a thorn ring's size and alpha)
	names: { [string]: { [number]: string } },
	ribbon: any,
	rampAt: (x: number) -> Color3,
}
local tablesOf: { [any]: Tables } = setmetatable({}, { __mode = "k" }) :: any

local function tables(n: any): Tables
	local T = tablesOf[n]
	if T then
		return T
	end
	local C = n.Curves
	local color: { [string]: Color3 } = {}
	for name, rgb in n.Palette :: { [string]: { number } } do
		color[name] = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	end
	local ramp: { { At: number, Color: string } } = n.Ramp
	local function rampAt(x: number): Color3 -- N13:710-719
		x = clamp01(x)
		for j = 2, #ramp do
			if x <= ramp[j].At then
				local a, b = ramp[j - 1], ramp[j]
				return color[a.Color]:Lerp(color[b.Color], (x - a.At) / (b.At - a.At))
			end
		end
		return color.Deep
	end
	local cols: { ColorSequence } = table.create(C.ColSteps + 1)
	for j = 0, C.ColSteps do
		cols[j + 1] = ColorSequence.new(rampAt(j / C.ColSteps))
	end
	local tip: { NumberSequence }, flat: { NumberSequence }, mid: { NumberSequence } = {}, {}, {}
	for j = 0, C.AlphaSteps do
		local a = j / C.AlphaSteps
		tip[j + 1] = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1 - a),
			NumberSequenceKeypoint.new(C.Tip[1], 1 - a * C.Tip[2]),
			NumberSequenceKeypoint.new(1, 1),
		})
		flat[j + 1] = NumberSequence.new(1 - a)
		mid[j + 1] = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(C.Mid[1], 1 - a),
			NumberSequenceKeypoint.new(C.Mid[2], 1 - a),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
	local made: Tables = {
		outPow = C.OutPow,
		color = color,
		cols = cols,
		inkCol = ColorSequence.new(color.Ink),
		tip = tip,
		flat = flat,
		mid = mid,
		seq = {},
		cseq = {},
		body = {},
		derived = {},
		names = {},
		ribbon = nil,
		rampAt = rampAt,
	}
	tablesOf[n] = made
	return made
end

-- A layer's name from a format and one or two indices ("Spear%d", "Cone%dLine%d"): built once, so a play makes no
-- strings. The name is the instance's pool key in the kit.
local function nameOf(T: Tables, fmt: string, i: number, j: number?): string
	local list = T.names[fmt]
	if not list then
		list = {}
		T.names[fmt] = list
	end
	local key = i * 1000 + (j or 0) -- lint: plumbing (a cache key)
	local s = list[key]
	if not s then
		s = if j then string.format(fmt, i, j) else string.format(fmt, i)
		list[key] = s
	end
	return s
end

-- N13:758-764 nseq: { t, value } keys -> a NumberSequence, values x `scale` (the last one as written when `lastAbs`).
-- Cached by the keys table (each belongs to one layer of N).
local function nseq(T: Tables, keys: Keys, scale: number, lastAbs: boolean?): NumberSequence
	local s = T.seq[keys]
	if not s then
		local ks: { NumberSequenceKeypoint } = table.create(#keys)
		for i, p in keys do
			ks[i] = NumberSequenceKeypoint.new(p[1], if lastAbs and i == #keys then p[2] else p[2] * scale)
		end
		s = NumberSequence.new(ks)
		T.seq[keys] = s
	end
	return s
end

-- N13:721-728 lifeColors: the shared ramp read over a particle's life.
local function lifeColors(T: Tables, n: any, spec: { number }): ColorSequence
	local s = T.cseq[spec]
	if not s then
		local life, span, start = spec[1], spec[2], spec[3] or 0
		local keys: number = n.Curves.LifeKeys
		local ks: { ColorSequenceKeypoint } = table.create(keys + 1)
		for j = 0, keys do
			local x = j / keys
			ks[j + 1] = ColorSequenceKeypoint.new(x, T.rampAt(start + x * life / span))
		end
		s = ColorSequence.new(ks)
		T.cseq[spec] = s
	end
	return s
end

-- N13:729-739 bodyColors: white only on the contact frame, then straight to hot pink.
local function bodyColors(T: Tables, n: any, life: number): ColorSequence
	local s = T.body[life]
	if not s then
		local C = n.Curves
		local k1 = math.clamp(C.BodyWhite / life, C.BodyK1[1], C.BodyK1[2])
		s = ColorSequence.new({
			ColorSequenceKeypoint.new(0, T.color.White),
			ColorSequenceKeypoint.new(k1, T.color.Hot),
			ColorSequenceKeypoint.new(math.min(C.BodyViolet[1], k1 + C.BodyViolet[2]), T.color.Violet),
			ColorSequenceKeypoint.new(1, T.color.Deep),
		})
		T.body[life] = s
	end
	return s
end

-- N13:853-860 at: an attachment frame whose +Y (Top, the emission direction) is yAxis.
local function at(n: any, pos: Vector3, yAxis: Vector3): CFrame
	local x = yAxis:Cross(Vector3.xAxis)
	if x.Magnitude < n.AxisGuard then
		x = yAxis:Cross(Vector3.zAxis)
	end
	x = x.Unit
	return CFrame.fromMatrix(pos, x, yAxis.Unit)
end

-- ============================================================================== the ribbon's maths (N13:93-353)
-- The Ribbon v2 block's pure half, as N13 inlined it (only the functions N13 calls). Nothing here holds a look value.

type RibbonState = {
	n: number,
	live: number,
	pos: { Vector3 },
	vel: { Vector3 },
	axis: { Vector3 },
	tau: { number },
	curve0: { number },
	curve1: { number },
	tile: { number },
	shown: boolean,
}

local function ribbonNew(segments: number): RibbonState -- N13:99-113
	local n = math.max(math.floor(segments), 1)
	return {
		n = n,
		live = 0,
		pos = table.create(n + 1, Vector3.zero),
		vel = table.create(n + 1, Vector3.xAxis),
		axis = table.create(n + 1, Vector3.xAxis),
		tau = table.create(n + 1, 0),
		curve0 = table.create(n, 0),
		curve1 = table.create(n, 0),
		tile = table.create(n, 1),
		shown = false,
	}
end

local function ribbonLag(speed: number, gap: number, maxLag: number, eps: number): number -- N13:116-121
	if speed ~= speed or speed <= eps then
		return math.max(maxLag, 0)
	end
	return math.clamp(gap / speed, 0, math.max(maxLag, 0))
end

local function ribbonOffset(e: number, lead: number, lag: number, leadOver: number): number -- N13:126-131
	if lead <= 0 or leadOver <= 0 then
		return -lag
	end
	return lead - (lead + lag) * clamp01(e / leadOver)
end

-- N13:138-155 span: this frame's head and tail times on the path and the erosion. Times are seconds since the
-- contact (N13 added os.clock's t0 to both sides; here t0 = 0).
local function ribbonSpan(
	now: number,
	released: number?,
	speed: number,
	p: any,
	lead: number
): (number, number, number)
	local t = if released ~= nil then math.min(released, now) else now
	local lag = ribbonLag(speed, p.HeadGap, p.MaxLag, p.Eps)
	local headT = t + ribbonOffset(t, math.max(lead, 0), lag, p.LeadOver)
	local tailT = math.max(now - lag - p.Length, 0)
	local erode = if released ~= nil and p.ErodeTime > 0 then clamp01((now - released) / p.ErodeTime) else 0
	if released ~= nil and p.ErodeTime <= 0 then
		erode = 1
	end
	return headT, tailT, erode
end

local function ribbonHeat(e: number, p: any): number -- N13:159-162
	local x = if p.CoolTime > 0 then clamp01(e / p.CoolTime) else 1
	return p.CoolFloor + (1 - p.CoolFloor) * (1 - x) * (1 - x)
end

local function ribbonFinish(r: RibbonState, step: number, eps: number): boolean -- N13:165-208
	local live = r.live
	local pos, vel, tau = r.pos, r.vel, r.tau
	if live < 1 then
		r.shown = false
		return false
	end
	if live == 1 then
		local v = (pos[2] - pos[1]) / math.max(tau[2] - tau[1], eps)
		vel[1], vel[2] = v, v
	else
		for i = 2, live do
			local h0, h1 = tau[i] - tau[i - 1], tau[i + 1] - tau[i]
			local d0, d1 = pos[i] - pos[i - 1], pos[i + 1] - pos[i]
			vel[i] = (d0 * (h1 / h0) + d1 * (h0 / h1)) / (h0 + h1)
		end
		local c0 = (pos[2] - pos[1]) / (tau[2] - tau[1])
		local v0 = c0 * 2 - vel[2]
		vel[1] = if v0:Dot(c0) > 0 then v0 else c0
		local c1 = (pos[live + 1] - pos[live]) / (tau[live + 1] - tau[live])
		local v1 = c1 * 2 - vel[live]
		vel[live + 1] = if v1:Dot(c1) > 0 then v1 else c1
	end
	local any = false
	for i = 1, live + 1 do
		local len = vel[i].Magnitude
		if len > eps then
			any = true
			r.axis[i] = vel[i] / len
		else
			r.axis[i] = if i > 1 then r.axis[i - 1] else Vector3.xAxis
		end
	end
	for i = 1, live do
		local h = tau[i + 1] - tau[i]
		local s0, s1 = vel[i].Magnitude, vel[i + 1].Magnitude
		r.curve0[i] = s0 * h / 3
		r.curve1[i] = s1 * h / 3
		r.tile[i] = math.max((s0 + s1) * 0.5 * step, eps) -- lint: plumbing (the mean of two speeds)
	end
	r.shown = any
	return any
end

-- N13:211-246 nodes + sample: the head at headT, a node every `step` s back, none past tailT.
local function ribbonSample(
	r: RibbonState,
	pathAt: (number) -> Vector3,
	headT: number,
	tailT: number,
	step: number,
	eps: number
): boolean
	local span = headT - tailT
	if span ~= span or step ~= step or step <= 0 or span < eps then
		r.live, r.shown = 0, false
		return false
	end
	local live = 0
	for i = 0, r.n do
		local tau = math.min(i * step, span)
		r.tau[i + 1] = tau
		if i > 0 and tau - r.tau[i] > eps then
			live = i
		end
	end
	r.live = live
	if live <= 0 then
		return false
	end
	for i = 1, live + 1 do
		r.pos[i] = pathAt(headT - r.tau[i])
	end
	return ribbonFinish(r, step, eps)
end

local function along(
	keys: Keys,
	s: number,
	c: number
): number -- N13:313-325, 457-469 (channel c of a key list)
	if s <= keys[1][1] then
		return keys[1][c]
	end
	for i = 2, #keys do
		local a, b = keys[i - 1], keys[i]
		if s <= b[1] then
			local span = b[1] - a[1]
			return a[c] + (b[c] - a[c]) * (if span > 0 then (s - a[1]) / span else 1)
		end
	end
	return keys[#keys][c]
end

local function ribbonFrame(r: RibbonState, i: number, up: number): CFrame -- N13:348-353
	local x = r.axis[i]
	local ref = if math.abs(x.Y) < up then Vector3.yAxis else Vector3.xAxis
	local z = x:Cross(ref).Unit
	return CFrame.fromMatrix(r.pos[i], x, z:Cross(x))
end

-- N13:484-541 (Ribbon.build's Init half) + 936-951 (the look): per layer the widths, the base and eroded-edge
-- Transparency and the Color of every segment. From N alone, so made once.
type RibbonLayer = {
	nameFmt: string, -- "RibbonBody%d"

	hot: boolean,
	wrap: boolean,
	textured: boolean,
	lightEmission: number,
	zOffset: number,
	w0: { number },
	w1: { number },
	base: { NumberSequence },
	edge: { NumberSequence },
	color: { ColorSequence },
}

local function ribbonLayers(T: Tables, n: any, art: boolean): { RibbonLayer }
	local cache = T.ribbon
	if not cache then
		cache = {}
		T.ribbon = cache
	end
	local hit = cache[art]
	if hit then
		return hit
	end
	local R = n.Ribbon
	local segs: number = math.max(math.floor(R.Segments), 1)
	local width: number = (if art then R.Width else R.WidthNoArt) * n.Scale -- N13:937
	local layers: { RibbonLayer } = {}
	for li, L in R.Layers :: { any } do
		local textured = art and li <= R.TexturedLayers
		local lw: number = if L.Hot and not art then R.CoreWidthNoArt else L.Width -- N13:948
		local w0: { number }, w1: { number } = table.create(segs, 0), table.create(segs, 0)
		local base: { NumberSequence }, edge: { NumberSequence } = table.create(segs), table.create(segs)
		local color: { ColorSequence } = table.create(segs)
		local a = math.clamp(L.Alpha * R.Class.Alpha, 0, 1) -- N13:501
		for i = 1, segs do
			local s0, s1 = (i - 1) / segs, i / segs
			w0[i] = width * lw * along(R.Profile, s0, 2) -- N13:328-336
			w1[i] = width * lw * along(R.Profile, s1, 2)
			local t0 = 1 - a * along(R.Fade, s0, 2)
			local t1 = 1 - a * along(R.Fade, s1, 2)
			base[i] = NumberSequence.new(t0, t1)
			edge[i] = NumberSequence.new(1, t1) -- the eroding head end of this segment
			color[i] = ColorSequence.new( -- N13:471-481
				Color3.fromRGB(along(L.Color, s0, 2), along(L.Color, s0, 3), along(L.Color, s0, 4)),
				Color3.fromRGB(along(L.Color, s1, 2), along(L.Color, s1, 3), along(L.Color, s1, 4))
			)
		end
		layers[li] = {
			nameFmt = "Ribbon" .. L.Name .. "%d",
			hot = L.Hot,
			wrap = textured, -- N13:945-946 Backing and Body wrap when the strip is there
			textured = textured,
			lightEmission = L.LightEmission,
			zOffset = R.ZOffset + L.ZOffset,
			w0 = w0,
			w1 = w1,
			base = base,
			edge = edge,
			color = color,
		}
	end
	cache[art] = layers
	return layers
end

local UNSET, OFF, EDGE, BASE = 0, 1, 2, 3 -- N13:454

-- ============================================================================== build

function Look.build(ctx: Ctx, kit: Kit): (e: number) -> ()
	local n = Look.N
	local T = tables(n)
	local SCALE: number = n.Scale
	local FWD: number = n.Fwd
	local ROT: number = n.RotSign
	local WHITE, PALE, HOT, VIOLET = T.color.White, T.color.Pale, T.color.Hot, T.color.Violet
	local cols, inkCol, TIP, FLAT, MID = T.cols, T.inkCol, T.tip, T.flat, T.mid
	local colSteps: number, alphaSteps: number, round: number =
		n.Curves.ColSteps, n.Curves.AlphaSteps, n.Curves.Round
	local outPow = T.outPow
	local B = n.Beam

	-- N13:673-676
	local c = ctx.contact
	local d = ctx.d
	local w = d:Cross(Vector3.yAxis).Unit
	local u = w:Cross(d).Unit
	local pathAt = ctx.pathAt
	local speed = ctx.speed -- N13:1008

	local function outc(x: number): number -- N13:684-687
		x = clamp01(x)
		return 1 - (1 - x) ^ outPow
	end
	local function colAt(x: number): ColorSequence -- N13:745-747
		return cols[math.floor(clamp01(x) * colSteps + round) + 1]
	end
	local function alphaSeq(set: { NumberSequence }, a: number): NumberSequence -- N13:755-757
		return set[math.floor(clamp01(a) * alphaSteps + round) + 1]
	end

	-- ---- beams (N13:766-820)
	local function beam(name: string, le: number, z: number, segs: number?): (Beam, Attachment, Attachment)
		return kit.beam(name, {
			FaceCamera = true,
			LightInfluence = 0,
			LightEmission = le,
			ZOffset = z,
			Segments = segs or 1,
			Texture = "",
			Width0 = 0,
			Width1 = 0,
			Enabled = false,
		})
	end
	local function line(
		b: Beam,
		a0: Attachment,
		a1: Attachment,
		p0: Vector3,
		p1: Vector3,
		w0: number,
		w1: number
	)
		a0.WorldPosition, a1.WorldPosition = p0, p1
		b.CurveSize0, b.CurveSize1 = 0, 0
		b.Width0, b.Width1 = w0, w1
		b.Enabled = w0 + w1 > B.MinWidth and (p1 - p0).Magnitude > B.MinLength
	end
	local function arc(
		b: Beam,
		a0: Attachment,
		a1: Attachment,
		ctr: Vector3,
		x: Vector3,
		y: Vector3,
		r: number,
		a: number,
		bb: number,
		w0: number,
		w1: number
	)
		local p0 = ctr + (x * math.cos(a) + y * math.sin(a)) * r
		local p1 = ctr + (x * math.cos(bb) + y * math.sin(bb)) * r
		local t0 = -x * math.sin(a) + y * math.cos(a)
		local t1 = -x * math.sin(bb) + y * math.cos(bb)
		local nrm = x:Cross(y)
		a0.WorldCFrame = CFrame.fromMatrix(p0, t0, nrm:Cross(t0))
		a1.WorldCFrame = CFrame.fromMatrix(p1, t1, nrm:Cross(t1))
		local h = 4 / 3 * math.tan((bb - a) / 4) * r
		b.CurveSize0, b.CurveSize1 = h, h
		b.Width0, b.Width1 = w0, w1
		b.Enabled = w0 + w1 > B.MinWidth and r > B.MinRadius and bb - a > B.MinArc
	end
	-- N13:803-817 an arc that also advances along `ax` (zr studs per radian)
	local function helixArc(
		b: Beam,
		a0: Attachment,
		a1: Attachment,
		ctr: Vector3,
		x: Vector3,
		y: Vector3,
		ax: Vector3,
		zr: number,
		r: number,
		a: number,
		bb: number,
		w0: number,
		w1: number
	)
		local p0 = ctr + (x * math.cos(a) + y * math.sin(a)) * r + ax * (zr * a)
		local p1 = ctr + (x * math.cos(bb) + y * math.sin(bb)) * r + ax * (zr * bb)
		local d0 = (-x * math.sin(a) + y * math.cos(a)) * r + ax * zr
		local d1 = (-x * math.sin(bb) + y * math.cos(bb)) * r + ax * zr
		local h0 = d0.Magnitude * 4 / 3 * math.tan((bb - a) / 4)
		local h1 = d1.Magnitude * 4 / 3 * math.tan((bb - a) / 4)
		local t0, t1 = d0.Unit, d1.Unit
		a0.WorldCFrame = CFrame.fromMatrix(p0, t0, ax:Cross(t0).Unit)
		a1.WorldCFrame = CFrame.fromMatrix(p1, t1, ax:Cross(t1).Unit)
		b.CurveSize0, b.CurveSize1 = h0, h1
		b.Width0, b.Width1 = w0, w1
		b.Enabled = w0 + w1 > B.MinWidth and r > B.MinRadius and bb - a > B.MinArc
	end

	-- ---- particles (N13:822-873)
	local cam0 = ctx.cam()
	local function screenDeg(dir: Vector3): number -- N13:825-828
		return math.deg(math.atan2(dir:Dot(cam0.UpVector), dir:Dot(cam0.RightVector)))
	end
	-- N13:830-852 emitter: its texture, then N13's base (Rate 0, LightInfluence 0, unlocked, Top, no speed / spread /
	-- spin), then the layer's own properties over it. No texture (not uploaded / no art): the layer is not made.
	local function emitter(name: string, key: string, cf: CFrame, props: { [string]: any }): ParticleEmitter?
		local t: string = kit.tex(key)
		if t == "" then
			return nil
		end
		local bag: { [string]: any } = {
			Texture = t,
			Rate = 0,
			LightInfluence = 0,
			LockedToPart = false,
			EmissionDirection = Enum.NormalId.Top,
			Speed = kit.range(0),
			SpreadAngle = Vector2.zero,
			RotSpeed = kit.range(0),
		}
		for k, v in props do
			bag[k] = v
		end
		return (kit.emitter(name, bag, cf))
	end
	local dAng = screenDeg(d) -- N13:865
	-- N13:866-869 (rule 2.11): how much of d lies across the screen; aimed sprites go radial head-on
	local dScr = Vector2.new(d:Dot(cam0.RightVector), d:Dot(cam0.UpVector)).Magnitude
	local HEADON = dScr < n.HeadOn
	local ringAxis = d -- N13:873 rings square to the ball's path

	-- ---- 3a. the painted aimed star, OneShot from f0, +x = the ball out (N13:875-894)
	local S = n.Star
	local star = emitter("Star", S.Tex, at(n, c + d * S.At * FWD, Vector3.yAxis), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
		FlipbookMode = Enum.ParticleFlipbookMode.OneShot,
		Lifetime = kit.range(S.Life),
		Size = nseq(T, S.Size, SCALE),
		Transparency = nseq(T, S.Transparency, 1),
		Color = bodyColors(T, n, S.Life),
		LightEmission = S.LightEmission,
		Brightness = S.Brightness,
		ZOffset = S.ZOffset,
		Orientation = Enum.ParticleOrientation.FacingCamera,
		Rotation = if HEADON
			then kit.range(S.RotHeadOn[1], S.RotHeadOn[2])
			else kit.range(ROT * (dAng - S.RotSpread), ROT * (dAng + S.RotSpread)),
	})
	kit.onBeat(S.Beat, function()
		if star then
			kit.emit(star, S.Count)
		end
	end)

	-- ---- 3b. the star behind (N13:895-911)
	local K = n.Back
	local back = emitter("BackStar", K.Tex, at(n, c + d * K.At * FWD, Vector3.yAxis), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
		FlipbookMode = Enum.ParticleFlipbookMode.Random,
		Lifetime = kit.range(K.Life),
		Size = nseq(T, K.Size, SCALE),
		Transparency = nseq(T, K.Transparency, 1),
		Color = ColorSequence.new(T.color.Pink, T.color.Deep),
		LightEmission = K.LightEmission,
		ZOffset = K.ZOffset,
		Rotation = if HEADON
			then kit.range(K.RotHeadOn[1], K.RotHeadOn[2])
			else kit.range(ROT * (dAng + K.RotOffset)),
	})
	kit.onBeat(K.Beat, function()
		if back then
			kit.emit(back, K.Count)
		end
	end)

	-- ---- 3c. long code spears along the ball, in a cone around d (N13:912-920)
	local SP = n.Spears
	local spearN: number = SP.Count
	local spDir: { Vector3 }, spLen: { number }, spW: { number }, spLife: { number } = {}, {}, {}, {}
	local spB: { Beam }, spA0: { Attachment }, spA1: { Attachment } = {}, {}, {}
	local spInk: { Beam }, spI0: { Attachment }, spI1: { Attachment } = {}, {}, {}
	for j = 1, spearN do
		local th = math.rad(kit.rand(SP.ConeDeg[1], SP.ConeDeg[2])) -- the cone's half angle off d
		local ph = kit.rand(0, 2 * math.pi)
		spDir[j] = (d * math.cos(th) + (u * math.cos(ph) + w * math.sin(ph)) * math.sin(th)).Unit
		spLen[j] = kit.rand(SP.Len[1], SP.Len[2]) * SCALE
		spW[j] = kit.rand(SP.Width[1], SP.Width[2]) * SCALE
		spLife[j] = kit.rand(SP.Life[1], SP.Life[2])
		spB[j], spA0[j], spA1[j] = beam(nameOf(T, "Spear%d", j), SP.LightEmission, SP.ZOffset)
		spInk[j], spI0[j], spI1[j] = beam(nameOf(T, "SpearInk%d", j), SP.InkLightEmission, SP.InkZOffset)
	end

	-- ---- 4. the beam ribbon (N13:922-973; the view half of the block: N13:484-571)
	local R = n.Ribbon
	local trailTex: string = kit.tex(R.Tex) -- N13:934
	local art = trailTex ~= ""
	local segs: number = math.max(math.floor(R.Segments), 1)
	local layers = ribbonLayers(T, n, art)
	local rib = ribbonNew(segs) -- N13:952
	local nodes: { Attachment } = table.create(segs + 1)
	for i = 1, segs + 1 do
		nodes[i] = kit.attachment(nameOf(T, "RibbonNode%d", i - 1)) -- N13:487-492
	end
	local layerN = #layers
	local ribBeams: { { Beam } } = table.create(layerN)
	local ribState: { { number } } = table.create(layerN)
	for li, L in layers do
		local beams: { Beam } = table.create(segs)
		for i = 1, segs do
			beams[i] = kit.beam(nameOf(T, L.nameFmt, i), { -- N13:512-527, 954-972, 556-569
				Texture = if L.textured then trailTex else "",
				TextureMode = if L.wrap then Enum.TextureMode.Wrap else Enum.TextureMode.Stretch,
				TextureLength = R.TextureLength,
				TextureSpeed = if L.textured
					then R.TextureSpeed * R.SpeedMul[(i - 1) % #R.SpeedMul + 1]
					else 0,
				FaceCamera = true,
				Segments = R.BeamSegments,
				LightEmission = L.lightEmission,
				LightInfluence = R.LightInfluence,
				Brightness = R.Brightness,
				ZOffset = L.zOffset,
				Width0 = L.w0[i],
				Width1 = L.w1[i],
				Color = L.color[i],
				Enabled = false,
			}, nodes[i], nodes[i + 1])
		end
		ribBeams[li] = beams
		ribState[li] = table.create(segs, UNSET)
	end
	local ribScale = 1 -- N13:548 the width scale last written
	local ribOn = false
	local function ribbonHide() -- N13:630-643
		if not ribOn then
			return
		end
		for li = 1, layerN do
			local state = ribState[li]
			for i, b in ribBeams[li] do
				if state[i] ~= OFF then
					b.Enabled = false
					state[i] = OFF
				end
			end
		end
		ribOn = false
	end
	local function ribbonWrite(scale: number, erode: number, heat: number) -- N13:576-628
		if not rib.shown then
			ribbonHide()
			return
		end
		local live = rib.live
		for i = 1, live + 1 do
			nodes[i].WorldCFrame = ribbonFrame(rib, i, R.FrameUp)
		end
		local x = clamp01(erode) * live -- N13:340-344 edge
		local gone = math.min(math.floor(x), live)
		local f = x - gone
		local k = scale * R.Class.Width
		local rescale = k ~= ribScale
		for li = 1, layerN do
			local L = layers[li]
			local state = ribState[li]
			local hot = if L.hot then R.CoolWidth + (1 - R.CoolWidth) * heat else 1
			for i, b in ribBeams[li] do
				local want = if i > live or i <= gone
					then OFF
					elseif i == gone + 1 and erode > 0 then EDGE
					else BASE
				local changed = want ~= state[i]
				if changed then
					state[i] = want
					if want == OFF then
						b.Enabled = false
					else
						b.Transparency = if want == EDGE then L.edge[i] else L.base[i]
						b.Enabled = true
					end
				end
				if want ~= OFF then
					b.CurveSize0, b.CurveSize1 = rib.curve0[i], rib.curve1[i]
					if L.wrap then
						b.TextureLength = rib.tile[i]
					end
					if want == EDGE then
						b.Width0, b.Width1 = L.w0[i] * k * hot * (1 - f), L.w1[i] * k * hot
					elseif changed or rescale or L.hot then
						b.Width0, b.Width1 = L.w0[i] * k * hot, L.w1[i] * k * hot
					end
					if L.hot then
						b.Brightness = heat
					end
				end
			end
		end
		ribScale, ribOn = k, true
	end

	-- ---- 4c. the ribbon's camera-facing head: a neon glow shell on the ball + glow puffs left on the path
	-- (N13:974-1007, rule 2.11)
	local H = n.Head
	local headGlow: Part = kit.part("HeadGlow", {
		Shape = Enum.PartType.Ball,
		Material = Enum.Material.Neon,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Size = Vector3.one * H.Size * SCALE,
		Color = HOT,
		Transparency = 1,
	})
	local PF = n.Puffs
	local puffs: ParticleEmitter? = nil
	local puffAtt: Attachment? = nil
	local puffTex: string = kit.tex(PF.Tex)
	if puffTex ~= "" then
		-- N13:989-1005: this emitter is made by hand there (EmissionDirection, SpreadAngle and RotSpeed stay the
		-- engine's defaults: the kit's bag gives the same)
		puffs, puffAtt = kit.emitter("GlowPuffs", {
			Texture = puffTex,
			Rate = 0,
			LightInfluence = 0,
			LockedToPart = false,
			Speed = kit.range(PF.Speed),
			FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
			FlipbookMode = Enum.ParticleFlipbookMode.Random,
			Orientation = Enum.ParticleOrientation.FacingCamera,
			Lifetime = kit.range(PF.Life[1], PF.Life[2]),
			Size = nseq(T, PF.Size, SCALE),
			Transparency = nseq(T, PF.Transparency, 1),
			Color = ColorSequence.new(HOT, VIOLET),
			LightEmission = PF.LightEmission,
			Rotation = kit.range(PF.Rot[1], PF.Rot[2]),
			ZOffset = PF.ZOffset,
		})
	end

	-- ---- 4b. cool speed streaks riding the path (N13:1010-1030)
	local ST = n.Streaks
	local streaks = emitter("Streaks", ST.Tex, at(n, pathAt(ST.PathT), d), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
		FlipbookMode = Enum.ParticleFlipbookMode.Random,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Lifetime = kit.range(ST.Life[1], ST.Life[2]),
		Speed = kit.range(speed * ST.Speed[1], speed * ST.Speed[2]),
		SpreadAngle = kit.spread(ST.Spread[1], ST.Spread[2]),
		Drag = ST.Drag,
		Size = nseq(T, ST.Size, SCALE),
		Squash = nseq(T, ST.Squash, 1),
		Transparency = nseq(T, ST.Transparency, 1),
		Color = ColorSequence.new(T.color.Cool, VIOLET),
		LightEmission = ST.LightEmission,
		ZOffset = ST.ZOffset,
	})
	kit.onBeat(ST.Beat, function()
		if streaks then
			kit.emit(streaks, ST.Count)
		end
	end)

	-- ---- 5a. two thorny broken rings across d at the contact, each with a cone of shock lines along d
	-- (N13:1032-1068, rule 2.11)
	local TH = n.Thorn
	local coneN: number = #TH.Rings
	local lineN: number = TH.Lines
	local conePos: { Vector3 } = table.create(coneN)
	local coneA: { { number } }, coneB: { { Beam } } = table.create(coneN), table.create(coneN)
	local coneA0: { { Attachment } }, coneA1: { { Attachment } } = table.create(coneN), table.create(coneN)
	for q, ring in TH.Rings :: { any } do
		local pos = c + d * ring.At * FWD
		conePos[q] = pos
		local angles: { number }, beams: { Beam } = table.create(lineN), table.create(lineN)
		local a0s: { Attachment }, a1s: { Attachment } = table.create(lineN), table.create(lineN)
		local st = kit.rand(0, 2 * math.pi / lineN)
		for j = 0, lineN - 1 do
			angles[j + 1] = st + j * 2 * math.pi / lineN + kit.rand(-TH.LineJitter, TH.LineJitter)
			beams[j + 1], a0s[j + 1], a1s[j + 1] =
				beam(nameOf(T, "Cone%dLine%d", q, j + 1), TH.LineLightEmission, TH.LineZOffset)
		end
		coneA[q], coneB[q], coneA0[q], coneA1[q] = angles, beams, a0s, a1s
		local keys = T.derived[ring]
		if not keys then -- N13:1053-1054, once per N
			keys = {
				{ { 0, ring.S0 }, { TH.SizeMid[1], ring.S1 * TH.SizeMid[2] }, { 1, ring.S1 } },
				{ { 0, 1 - ring.Alpha }, { TH.FadeFrom, 1 - ring.Alpha }, { 1, 1 } },
			}
			T.derived[ring] = keys
		end
		local p = emitter(nameOf(T, "ThornRing%d", q), TH.Tex, at(n, pos, ringAxis), {
			FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
			FlipbookMode = Enum.ParticleFlipbookMode.Random,
			Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
			Lifetime = kit.range(ring.Life),
			Speed = kit.range(TH.Speed),
			Drag = TH.Drag,
			Size = nseq(T, keys[1], SCALE),
			Transparency = nseq(T, keys[2], 1),
			Color = bodyColors(T, n, ring.Life),
			LightEmission = TH.LightEmission,
			ZOffset = ring.ZOffset,
			Rotation = kit.range(TH.Rot[1], TH.Rot[2]),
			RotSpeed = kit.range(TH.RotSpeed[1], TH.RotSpeed[2]),
		})
		kit.onBeat(ring.T, function()
			if p then
				kit.emit(p, TH.Count)
			end
		end)
	end

	-- ---- 5b. floor ring under the hitter (N13:1069-1085)
	local FL = n.Floor
	local FLOOR_C = Vector3.new(c.X - d.X * FL.Back, FL.Y, c.Z - d.Z * FL.Back) -- N13:1070, 1087
	local floor = emitter("FloorRing", FL.Tex, at(n, FLOOR_C, Vector3.yAxis), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
		FlipbookMode = Enum.ParticleFlipbookMode.OneShot,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Lifetime = kit.range(FL.Life),
		Speed = kit.range(FL.Speed),
		Size = nseq(T, FL.Size, SCALE),
		Transparency = nseq(T, FL.Transparency, 1),
		Color = ColorSequence.new(T.color.Pink, VIOLET),
		LightEmission = FL.LightEmission,
	})
	kit.onBeat(FL.Beat, function()
		if floor then
			kit.emit(floor, FL.Count)
		end
	end)

	-- ---- 5b'. a crown standing on the floor ring (N13:1086-1091, rule 2.11)
	local CR = n.Crown
	local crownN: number = CR.Count
	local crA: { number }, crH: { number } = table.create(crownN), table.create(crownN)
	local crB: { Beam }, crA0: { Attachment }, crA1: { Attachment } = {}, {}, {}
	for j = 0, crownN - 1 do
		crA[j + 1] = j * 2 * math.pi / crownN + kit.rand(-CR.AngleJitter, CR.AngleJitter)
		crH[j + 1] = kit.rand(CR.Height[1], CR.Height[2])
		crB[j + 1], crA0[j + 1], crA1[j + 1] = beam(nameOf(T, "Crown%d", j + 1), CR.LightEmission, CR.ZOffset)
	end

	-- ---- 5c. thin sonic rings strung along the path where the ball passes (N13:1092-1124)
	local SO = n.Sonic
	local sonicN: number = #SO.Rings
	local soAx: { Vector3 }, soCtr: { Vector3 } = table.create(sonicN), table.create(sonicN)
	local soX: { Vector3 }, soY: { Vector3 } = table.create(sonicN), table.create(sonicN)
	-- per ring: its arcs { a, b, die } and thorns { a, len } as flat arrays beside their beams
	local sgA: { { number } }, sgB: { { number } }, sgDie: { { number } } = {}, {}, {}
	local sgBeam: { { Beam } }, sgA0: { { Attachment } }, sgA1: { { Attachment } } = {}, {}, {}
	local thA: { { number } }, thLen: { { number } } = {}, {}
	local thBeam: { { Beam } }, thA0: { { Attachment } }, thA1: { { Attachment } } = {}, {}, {}
	for q, ring in SO.Rings :: { any } do
		-- N13:1118-1121 tiltAt: the path's tangent there, no sideways yaw
		local axis = (pathAt(ring.T + SO.TangentDt) - pathAt(ring.T - SO.TangentDt)).Unit
		local x = axis:Cross(Vector3.yAxis) -- N13:1097-1102
		if x.Magnitude < n.AxisGuard then
			x = axis:Cross(Vector3.xAxis)
		end
		x = x.Unit
		soAx[q], soCtr[q], soX[q], soY[q] = axis.Unit, pathAt(ring.T), x, axis:Cross(x).Unit
		local a: { number }, b: { number }, die: { number } = {}, {}, {}
		local beams: { Beam }, a0s: { Attachment }, a1s: { Attachment } = {}, {}, {}
		local count: number = ring.N
		local step = 2 * math.pi / count
		local start = kit.rand(0, step)
		for j = 0, count - 1 do
			if kit.rand(0, 1) > SO.Gap then
				local k = #a + 1
				a[k] = start + j * step + kit.rand(0, SO.StartJitter)
				b[k] = start + (j + 1) * step - kit.rand(SO.EndJitter[1], SO.EndJitter[2])
				beams[k], a0s[k], a1s[k] =
					beam(nameOf(T, "Sonic%dSeg%d", q, j + 1), SO.LightEmission, SO.ZOffset, SO.Segments)
				die[k] = kit.rand(SO.Die[1], SO.Die[2])
			end
		end
		sgA[q], sgB[q], sgDie[q], sgBeam[q], sgA0[q], sgA1[q] = a, b, die, beams, a0s, a1s
		local ta: { number }, tl: { number } = {}, {}
		local tb: { Beam }, t0s: { Attachment }, t1s: { Attachment } = {}, {}, {}
		for k = 1, SO.Thorns do -- raked back along the flight
			ta[k] = kit.rand(0, 2 * math.pi)
			tl[k] = kit.rand(SO.ThornLen[1], SO.ThornLen[2]) * SCALE
			tb[k], t0s[k], t1s[k] = beam(nameOf(T, "Sonic%dThorn%d", q, k), SO.LightEmission, SO.ZOffset)
		end
		thA[q], thLen[q], thBeam[q], thA0[q], thA1[q] = ta, tl, tb, t0s, t1s
	end

	-- ---- 6. the sweep: two painted strokes on 3D arcs around d (N13:1126-1155)
	local SW = n.Sweep
	local strokeTex: string = kit.tex(SW.Tex)
	local sweepN: number = #SW.Strokes
	local swX: { Vector3 }, swY: { Vector3 }, swCtr: { Vector3 } = {}, {}, {}
	local swTurn: { number } = {}
	local swB: { Beam }, swA0: { Attachment }, swA1: { Attachment } = {}, {}, {}
	local swInk: { Beam }, swI0: { Attachment }, swI1: { Attachment } = {}, {}, {}
	local sweepAxis = d -- N13:1128, 1154 both strokes turn around the hit direction
	local swAx = sweepAxis.Unit
	local swZr = SW.Pitch * SCALE / (2 * math.pi)
	local swSpan = math.rad(SW.SpanDeg) -- the stroke's angular span
	for q, s in SW.Strokes :: { any } do
		local x = sweepAxis:Cross(Vector3.yAxis).Unit -- N13:1129-1132 plane
		local y = sweepAxis:Cross(x).Unit
		local cph, sph = math.cos(s.Phase), math.sin(s.Phase)
		x, y = x * cph + y * sph, -x * sph + y * cph
		local turn = math.rad(s.TurnDeg) -- the head's sweep around d
		if turn < 0 then -- a stroke always runs tail -> head with increasing angle: mirror the plane
			y, turn = -y, -turn
		end
		swB[q], swA0[q], swA1[q] = beam(nameOf(T, "Sweep%d", q), SW.LightEmission, SW.ZOffset, SW.Segments)
		swInk[q], swI0[q], swI1[q] =
			beam(nameOf(T, "SweepInk%d", q), SW.InkLightEmission, SW.InkZOffset, SW.Segments)
		if strokeTex ~= "" then -- N13:1144-1150
			swB[q].Texture, swInk[q].Texture = strokeTex, strokeTex
			swB[q].TextureMode, swInk[q].TextureMode = Enum.TextureMode.Stretch, Enum.TextureMode.Stretch
			swB[q].TextureLength, swInk[q].TextureLength = SW.TextureLength, SW.TextureLength
		end
		swX[q], swY[q], swTurn[q] = x, y, turn
		swCtr[q] = c + d * (s.At[1] + s.At[2] * FWD) * SCALE
	end

	-- droplets shed by the sweep (N13:1157-1180)
	local DR = n.Drops
	local drops = emitter("Drops", DR.Tex, at(n, c + d * DR.At, d), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
		FlipbookMode = Enum.ParticleFlipbookMode.Random,
		Lifetime = kit.range(DR.Life[1], DR.Life[2]),
		Speed = kit.range(DR.Speed[1] * SCALE, DR.Speed[2] * SCALE),
		SpreadAngle = kit.spread(DR.Spread[1], DR.Spread[2]),
		Drag = DR.Drag,
		Acceleration = Vector3.new(DR.Acceleration[1], DR.Acceleration[2], DR.Acceleration[3]),
		Size = nseq(T, DR.Size, SCALE, true),
		Transparency = nseq(T, DR.Transparency, 1),
		Color = ColorSequence.new(T.color.Pink, VIOLET),
		LightEmission = DR.LightEmission,
	})
	for _, beat in DR.Beats :: { { number } } do
		kit.onBeat(beat[1], function()
			if drops then
				kit.emit(drops, beat[2])
			end
		end)
	end

	-- ---- 7. ink, behind everything: tongues and flecks thrown back along -d (N13:1182-1218)
	local IK = n.Ink
	local TG, FK = IK.Tongues, IK.Flecks
	local inkAng = screenDeg(-d)
	local tongues = emitter("InkTongues", IK.Tex, at(n, c, -d), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
		FlipbookMode = Enum.ParticleFlipbookMode.Random,
		Lifetime = kit.range(TG.Life[1], TG.Life[2]),
		Speed = kit.range(TG.Speed[1], TG.Speed[2]),
		SpreadAngle = kit.spread(TG.Spread[1], TG.Spread[2]),
		Drag = TG.Drag,
		Size = nseq(T, TG.Size, SCALE),
		Transparency = nseq(T, TG.Transparency, 1),
		RotSpeed = kit.range(TG.RotSpeed[1], TG.RotSpeed[2]),
		LightEmission = TG.LightEmission,
		ZOffset = TG.ZOffset,
		Rotation = kit.range(ROT * (inkAng - TG.RotSpread), ROT * (inkAng + TG.RotSpread)),
	})
	local flecks = emitter("InkFlecks", IK.Tex, at(n, c, -d), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
		FlipbookMode = Enum.ParticleFlipbookMode.Random,
		Lifetime = kit.range(FK.Life[1], FK.Life[2]),
		Speed = kit.range(FK.Speed[1] * SCALE, FK.Speed[2] * SCALE),
		SpreadAngle = kit.spread(FK.Spread[1], FK.Spread[2]),
		Drag = FK.Drag,
		Acceleration = Vector3.new(FK.Acceleration[1], FK.Acceleration[2], FK.Acceleration[3]),
		Size = nseq(T, FK.Size, SCALE),
		Transparency = nseq(T, FK.Transparency, 1),
		LightEmission = FK.LightEmission,
		ZOffset = FK.ZOffset,
		Rotation = kit.range(FK.Rot[1], FK.Rot[2]),
	})
	kit.onBeat(IK.Beat, function()
		if tongues then
			kit.emit(tongues, TG.Count)
		end
		if flecks then
			kit.emit(flecks, FK.Count)
		end
	end)

	-- ---- 8. sparks, outliving the rest (N13:1220-1241)
	local SK = n.Sparks
	local sparks = emitter("Sparks", SK.Tex, at(n, c, d), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
		FlipbookMode = Enum.ParticleFlipbookMode.Random,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Lifetime = kit.range(SK.Life[1], SK.Life[2]),
		Speed = kit.range(SK.Speed[1] * SCALE, SK.Speed[2] * SCALE),
		SpreadAngle = kit.spread(SK.Spread[1], SK.Spread[2]),
		Drag = SK.Drag,
		Acceleration = Vector3.new(SK.Acceleration[1], SK.Acceleration[2], SK.Acceleration[3]),
		Size = nseq(T, SK.Size, SCALE, true),
		Squash = nseq(T, SK.Squash, 1),
		Transparency = nseq(T, SK.Transparency, 1),
		Color = lifeColors(T, n, SK.ColorLife),
		LightEmission = SK.LightEmission,
		ZOffset = SK.ZOffset,
	})
	kit.onBeat(SK.Beat, function()
		if sparks then
			kit.emit(sparks, SK.Count)
		end
	end)

	-- ---- 8b. glints: round camera-facing dots flying the sparks' cone (N13:1242-1268, rule 2.11)
	local GL = n.Glints
	local glints = emitter("Glints", GL.Tex, at(n, c, d), {
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
		FlipbookMode = Enum.ParticleFlipbookMode.Random,
		Orientation = Enum.ParticleOrientation.FacingCamera,
		Lifetime = kit.range(GL.Life[1], GL.Life[2]),
		Speed = kit.range(GL.Speed[1] * SCALE, GL.Speed[2] * SCALE),
		SpreadAngle = kit.spread(GL.Spread[1], GL.Spread[2]),
		Drag = GL.Drag,
		Acceleration = Vector3.new(GL.Acceleration[1], GL.Acceleration[2], GL.Acceleration[3]),
		Size = nseq(T, GL.Size, SCALE, true),
		Transparency = nseq(T, GL.Transparency, 1),
		Color = lifeColors(T, n, GL.ColorLife),
		LightEmission = GL.LightEmission,
		ZOffset = GL.ZOffset,
	})
	for _, beat in GL.Beats :: { { number } } do
		kit.onBeat(beat[1], function()
			if glints then
				kit.emit(glints, beat[2])
			end
		end)
	end

	-- ---- 1. core and 2. lens cross (N13:1270-1282). The core is the white flash: tagged, so the kit does not draw
	-- it when the viewer's flash is off or the flash gate refused it.
	local CO = n.Core
	local core: Part = kit.part("Core", {
		Shape = Enum.PartType.Ball,
		Material = Enum.Material.Neon,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Color = WHITE,
		Size = Vector3.one * CO.InitSize,
		Transparency = 1,
	}, { flash = true })
	local X = n.Cross
	local armN: number = X.Arms
	local xHot: { Beam }, xH0: { Attachment }, xH1: { Attachment } = {}, {}, {}
	local xInk: { Beam }, xI0: { Attachment }, xI1: { Attachment } = {}, {}, {}
	for j = 1, armN do
		xHot[j], xH0[j], xH1[j] = beam(nameOf(T, "CrossHot%d", j), X.HotLightEmission, X.HotZOffset)
		xInk[j], xI0[j], xI1[j] = beam(nameOf(T, "CrossInk%d", j), X.InkLightEmission, X.InkZOffset)
	end

	-- ============================================================================ update (N13:1289-1497)
	-- Beats are the kit's (N13:1290-1296): it fires every due one once, in declared order, before this runs.
	return function(e: number)
		-- 1. core: full white on f0, gone by f3 (N13:1298-1307)
		local kc = 1 - clamp01(e / CO.Time)
		if kc > 0 then
			core.Size = Vector3.one * (CO.Size * SCALE * (CO.SizeCurve[1] + CO.SizeCurve[2] * kc))
			core.Position = c
			core.Color = WHITE:Lerp(PALE, 1 - kc)
			core.Transparency = 1 - kc ^ CO.AlphaPow
		else
			core.Transparency = 1
		end

		-- 2. lens cross: hairlines across the screen, the long arm along the ball's screen direction, a pulse on
		-- f2-f4 (N13:1309-1334)
		local cf = ctx.cam()
		local lookv = cf.LookVector
		local dp = d - lookv * d:Dot(lookv)
		local across = dp.Magnitude > X.AxisMin
		local ax = if across then dp.Unit else cf.RightVector
		local pr = lookv:Cross(ax).Unit
		local grow = outc(e / X.Grow)
		local die = clamp01((e - X.Die[1]) / X.Die[2])
		local pulse = if e > X.PulseSpan[1] and e < X.PulseSpan[2] then X.Pulse else 1
		local lenF = (X.LenF[1] + X.LenF[2] * grow) * (1 - die) * SCALE
		local lenP = (X.LenP[1] + X.LenP[2] * outc(e / X.LenPGrow))
			* (1 - clamp01((e - X.LenPDie[1]) / X.LenPDie[2]))
			* SCALE
		local wc = X.Width * pulse * (1 - die) * SCALE
		local col = colAt(e / X.ColorSpan)
		for j = 1, armN do
			-- N13:1322-1323 the four arms: along, back, and the two sides; all alike head-on
			local dir: Vector3 = if j == 1 then ax elseif j == 2 then -ax elseif j == 3 then pr else -pr
			local len: number
			if across then
				len = if j == 1
					then lenF
					elseif j == 2 then lenF * X.BackArm
					elseif j == 3 then lenP
					else lenP * X.SideBack
			else
				len = lenF * X.Radial
			end
			local hot = xHot[j]
			line(hot, xH0[j], xH1[j], c, c + dir * len, wc, 0)
			hot.Color = col
			hot.Transparency = alphaSeq(TIP, X.HotAlpha)
			hot.Brightness = if e < X.HotUntil then X.HotBrightness else X.Brightness
			local ink = xInk[j]
			line(ink, xI0[j], xI1[j], c, c + dir * len * X.InkLen, wc * X.InkWidth, 0)
			ink.Color = inkCol
			ink.Transparency = alphaSeq(TIP, X.InkAlpha * (1 - die))
		end

		-- 3c. spears: snap on f0, detach after f3 and travel out thinning (N13:1336-1354)
		for j = 1, spearN do
			local life = spLife[j]
			if e > life then
				spB[j].Enabled = false
				spInk[j].Enabled = false
			else
				local x = e / life
				local len, dir = spLen[j], spDir[j]
				local tip = len
					* (
						SP.TipBase
						+ SP.TipSnap * outc(e / SP.SnapTime)
						+ SP.TipTravel * (1 - math.exp(-math.max(e - SP.SnapTime, 0) / SP.TravelTau))
					)
				local root = math.min(
					len * SP.RootMul * (1 - math.exp(-math.max(e - SP.RootDelay, 0) / SP.RootTau)),
					tip * SP.RootCap
				)
				local wd = spW[j] * (1 - x) ^ SP.WidthPow
				local b = spB[j]
				line(b, spA0[j], spA1[j], c + dir * root, c + dir * tip, wd, 0)
				b.Color = colAt(e / SP.ColorSpan)
				b.Transparency = alphaSeq(TIP, 1 - clamp01((x - SP.Fade[1]) / SP.Fade[2]))
				b.Brightness = if e < SP.HotUntil then SP.HotBrightness else SP.Brightness
				local ink = spInk[j]
				line(ink, spI0[j], spI1[j], c + dir * root, c + dir * tip * SP.InkTip, wd * SP.InkWidth, 0)
				ink.Color = inkCol
				ink.Transparency = alphaSeq(TIP, SP.InkAlpha * (1 - x))
			end
		end

		-- 4. ribbon (N13:1356-1373)
		local released: number? = if e >= R.Release then R.Release else nil
		local headT, tailT, erode = ribbonSpan(e, released, speed, R, R.LeadTime)
		if ribbonSample(rib, pathAt, headT, tailT, R.Length / R.Segments, R.Eps) then
			ribbonWrite(R.WriteScale, erode, ribbonHeat(e, R))
			if art then -- one tile per segment (TileMul = { 1 })
				for li = 1, R.TexturedLayers do
					for i, b in ribBeams[li] do
						b.TextureLength = rib.tile[i] * R.TileMul[(i - 1) % #R.TileMul + 1]
					end
				end
			end
		else
			ribbonHide()
		end

		-- 4c. the head (N13:1374-1391)
		if e < H.End then
			local hp = pathAt(e)
			local k = 1 - clamp01((e - H.FadeFrom) / (H.End - H.FadeFrom))
			headGlow.Position = hp
			headGlow.Color = HOT:Lerp(VIOLET, clamp01(e / H.End))
			-- flash safety (1A.1): a ball flying at a lens must not wash the screen: the head fades over its last
			-- studs to the camera and leaves no puffs near it
			local camD: number = kit.camDist(hp)
			local near = clamp01((camD - H.NearStart) / H.NearSpan)
			headGlow.Transparency = 1 - H.Alpha * k * outc(e / H.InTime) * near
			if puffs and puffAtt and e > H.PuffFrom and camD > H.PuffMinCam then
				puffAtt.WorldPosition = hp
				kit.emit(puffs, H.PuffCount)
			end
		else
			headGlow.Transparency = 1
		end

		-- 5b'. floor crown: on the floor ring's radius, strokes leaning out (N13:1393-1409)
		do
			local x = (e - CR.T0) / CR.Life
			for j = 1, crownN do
				local b = crB[j]
				if x < 0 or x > 1 then
					b.Enabled = false
				else
					local r = CR.Radius[1] * (CR.Radius[2] + CR.Radius[3] * x) * SCALE * CR.Radius[4]
					local hgt = CR.HeightMul * SCALE * crH[j] * (1 - x) ^ CR.HeightPow * outc(x / CR.Rise)
					local dir = Vector3.new(math.cos(crA[j]), 0, math.sin(crA[j]))
					local base = FLOOR_C + dir * r
					line(
						b,
						crA0[j],
						crA1[j],
						base,
						base + Vector3.yAxis * hgt + dir * hgt * CR.Lean,
						CR.Width * SCALE * (1 - x),
						CR.TipWidth
					)
					b.Color = colAt(CR.Color[1] + x * CR.Color[2])
					b.Transparency = alphaSeq(TIP, 1 - clamp01((x - CR.Fade[1]) / CR.Fade[2]))
				end
			end
		end

		-- 5a'. shock cones (N13:1411-1432)
		for q = 1, coneN do
			local ring = TH.Rings[q]
			local a = e - ring.T
			local x = a / ring.Life
			local beams = coneB[q]
			if a < 0 or x > 1 then
				for j = 1, lineN do
					beams[j].Enabled = false
				end
			else
				local mid: number, midMul: number = TH.SizeMid[1], TH.SizeMid[2]
				local sz: number = if x < mid
					then ring.S0 + (ring.S1 * midMul - ring.S0) * (x / mid)
					else ring.S1 * (midMul + TH.ConeEnd[1] * (x - mid) / TH.ConeEnd[2])
				local rad = sz * TH.ConeRadius[1] * TH.ConeRadius[2] * SCALE
				local al = ring.Alpha * (1 - clamp01((x - TH.ConeFade[1]) / TH.ConeFade[2]))
				local col2 = colAt(TH.ConeColor[1] + x * TH.ConeColor[2])
				local wd = TH.ConeWidth * SCALE * (1 - x) ^ TH.ConeWidthPow
				local pos = conePos[q]
				local angles, a0s, a1s = coneA[q], coneA0[q], coneA1[q]
				for j = 1, lineN do
					local dir = w * math.cos(angles[j]) + u * math.sin(angles[j])
					local b = beams[j]
					line(
						b,
						a0s[j],
						a1s[j],
						pos - d * (TH.ConeBack * SCALE) + dir * rad * TH.ConeInner,
						pos + d * (TH.ConeFwd * SCALE) + dir * rad,
						wd * TH.ConeTail,
						wd
					)
					b.Color = col2
					b.Transparency = alphaSeq(MID, al)
				end
			end
		end

		-- 5c. sonic rings: grow out, thin, tear into thorns, erode segment by segment (N13:1434-1468)
		for q = 1, sonicN do
			local ring = SO.Rings[q]
			local a = e - ring.T
			local x = a / ring.Life
			local segBeams, thornBeams = sgBeam[q], thBeam[q]
			if a < 0 or x > 1 then
				for k = 1, #segBeams do
					segBeams[k].Enabled = false
				end
				for k = 1, #thornBeams do
					thornBeams[k].Enabled = false
				end
			else
				local r0: number, r1: number = ring.R0 * SCALE, ring.R1 * SCALE
				local r = r0 + (r1 - r0) * (1 - math.exp(-a / SO.GrowTau))
				local wd = ring.Width * SCALE * (1 - x) ^ SO.WidthPow
				local col2 = colAt(SO.Color[1] + x * SO.Color[2])
				local ctr, rx, ry = soCtr[q], soX[q], soY[q]
				local sa, sb, sdie, s0, s1 = sgA[q], sgB[q], sgDie[q], sgA0[q], sgA1[q]
				for k = 1, #segBeams do
					local b = segBeams[k]
					if x > sdie[k] then
						b.Enabled = false
					else
						local shrink = (sb[k] - sa[k]) * SO.Shrink * x
						arc(
							b,
							s0[k],
							s1[k],
							ctr,
							rx,
							ry,
							r,
							sa[k] + shrink,
							sb[k] - shrink,
							wd,
							wd * SO.TailWidth
						)
						b.Color = col2
						b.Transparency = alphaSeq(MID, SO.Alpha)
					end
				end
				local ta, tl, t0s, t1s = thA[q], thLen[q], thA0[q], thA1[q]
				local rax = soAx[q]
				for k = 1, #thornBeams do
					local dir = rx * math.cos(ta[k]) + ry * math.sin(ta[k])
					local r2 = r * (1 + SO.ThornOut * x)
					local len = tl[k] * (SO.ThornGrow[1] + SO.ThornGrow[2] * x)
					local b = thornBeams[k]
					line(
						b,
						t0s[k],
						t1s[k],
						ctr + dir * r2,
						ctr + dir * (r2 + len) - rax * (len * SO.ThornRake),
						wd * SO.ThornWidth,
						0
					)
					b.Color = col2
					b.Transparency = alphaSeq(TIP, 1 - x)
				end
			end
		end

		-- 6. sweeps: the head turns (never stopping before death), the stroke grows to its span, then the tail
		-- catches up; one Beam per stroke so the painted strip runs tail -> head once (N13:1470-1496)
		for q = 1, sweepN do
			local s = SW.Strokes[q]
			local a = e - s.T
			local x = a / s.Life
			local b, ink = swB[q], swInk[q]
			if a < 0 or x > 1 then
				b.Enabled = false
				ink.Enabled = false
			else
				local turn = swTurn[q]
				local head = turn * (1 - (1 - x) ^ SW.HeadPow)
				local span = swSpan * outc(a / SW.Grow) * (1 - clamp01((x - SW.SpanFade[1]) / SW.SpanFade[2]))
				local sg = if turn >= 0 then 1 else -1
				local a0, a1 = head - sg * span, head
				if sg < 0 then
					a0, a1 = a1, a0
				end
				local r: number = s.R * SCALE
				local wd = s.Width * SCALE * (1 - SW.WidthLoss * x)
				-- tail (a0) thin, head (a1) full: for a negative turn the head is a0, so swap the widths
				local wt, wh = wd * SW.TailWidth, wd
				local wa, wb = if sg > 0 then wt else wh, if sg > 0 then wh else wt
				helixArc(b, swA0[q], swA1[q], swCtr[q], swX[q], swY[q], swAx, swZr, r, a0, a1, wa, wb)
				b.Color = colAt(SW.Color[1] + x * SW.Color[2])
				b.Transparency = alphaSeq(FLAT, 1 - clamp01((x - SW.Fade[1]) / SW.Fade[2]))
				helixArc(
					ink,
					swI0[q],
					swI1[q],
					swCtr[q],
					swX[q],
					swY[q],
					swAx,
					swZr,
					r * SW.InkRadius,
					a0,
					a1,
					wa * SW.InkWidth,
					wb * SW.InkWidth
				)
				ink.Color = inkCol
				ink.Transparency = alphaSeq(FLAT, SW.InkAlpha * (1 - x))
			end
		end
	end
end

return Look
