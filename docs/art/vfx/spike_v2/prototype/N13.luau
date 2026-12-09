local Ribbon = (function()

-- Ribbon v2 (net template): the layered aimed beam on the ball's real path (the spike / jump serve trail).
--
-- His Fire.ribbon (Fire.luau:1205-1284) and Fx.arc / Fx.streak (Fx.luau:132-272): three Beam layers on one curve, a
-- dark backing (alpha, wider), a textured body and an untextured white-hot core ("thin-line textures vanish on narrow
-- beams", roblox-kit.md); drawn head-first, the tail chases, the stroke dissolves head -> tail while it still moves.
-- He builds it per cast (Instance.new, a `pts` table and a NumberSequence per beam per frame) and destroys it.
-- Ours (v2; v1 was one layer, Stretch, uniform Catmull-Rom):
--   * PURE (top): span() gives the head and tail TIMES on the ball's path for this frame (the aim lead at the contact,
--     the gap behind the ball, the release); sample() / sampleHistory() fill preallocated arrays: node positions, exact
--     Hermite handles (each segment's two CurveSizes), the tile length. Nothing is allocated per frame;
--   * the nodes are a fixed time step apart (Length / Segments) counted back from the head and clamped at the path's
--     start: a fresh spike grows its ribbon out of the hand one segment at a time (`live` segments), and each full
--     segment is exactly one tile of the strip, so the body never squashes while it grows;
--   * tangents are the three-point derivative of the path at each node (one-sided 2 d / h - v at the two ends): a
--     ballistic path (a parabola) is reproduced exactly, drag and lateral curves to third order
--     (selftest_blocks.py: "hermite");
--   * VIEW (bottom, client only): build() makes every attachment and beam and EVERY sequence at Init: per viewer class
--     and per segment a base and an eroded-edge Transparency, a white and a no-white Color. By default there is ONE
--     class, "all": every viewer sees the same ribbon (three layers, the white-hot core, the lead). More classes
--     exist only when the interview asked for a smaller look on other screens.
--     write() sets attachment frames, CurveSizes, TextureLength, widths and the core's Brightness (numbers only) and
--     swaps a cached sequence only when a segment's state changes (off / edge / base).
--
--     local r = Ribbon.new(P.Segments)                                              -- Init
--     local view = Ribbon.build(holder, P.Segments, look)                           -- Init
--     Ribbon.setClass(view, "all")                                                  -- the contact
--     local headT, tailT, erode = Ribbon.span(now, t0, released, speed, P, P.LeadTime) -- every frame it is on
--     if Ribbon.sample(r, pathAt, headT, tailT, P.Length / P.Segments) then
--         Ribbon.write(view, r, scale, erode, Ribbon.heat(now - t0, P))
--     else
--         Ribbon.hide(view)
--     end
--
-- Formulas (Beam reference: P1 = Attachment0 + its +X x CurveSize0, P2 = Attachment1 - its +X x CurveSize1; a cubic
-- Bezier; Transparency / Color need Segments >= keypoints - 1; TextureSpeed > 0 runs Attachment0 -> Attachment1; Wrap:
-- repeats = length / TextureLength; ZOffset in studs toward the camera):
--   node i at tau_i = min(i x step, headT - tailT) seconds behind the head, p_i = path(headT - tau_i);
--   v_i = dp/dtau: interior (d0 / h0 x h1 + d1 / h1 x h0) / (h0 + h1), ends 2 d / h - v_neighbour;
--   segment i: both attachments' +X = v.Unit (head -> tail), CurveSize0 = |v_i| h_i / 3, CurveSize1 = |v_i+1| h_i / 3;
--   TextureLength_i = mean speed x step (a full segment = one tile; the cut tail segment shows part of one, anchored
--   at its head-side attachment, so the joints stay continuous in Wrap);
--   the head sits HeadGap studs behind the ball once the lead is over (lag = HeadGap / speed, <= MaxLag). During
--   the lead (the first LeadOver s) the beam runs ahead of the ball along its real path; whether it draws over or
--   behind the ball is Look.zOffset: 0 by default (maximum impact), <= -(ball radius + margin) only when the
--   interview said "keep the ball visible".
--
-- `pathAt` must be the function the ball is DRAWN from (NET: BallRenderer's drawn position for the current track) or
-- the ribbon detaches from the ball; where only drawn samples exist (a warped remote clock) push() them and use
-- sampleHistory(). NET: the pure half goes to src/shared/RibbonMath.luau with a spec, the view half into SpikeFx
-- (it replaces the Trail; mode() says when the plain Trail stays). Numbers: Config.Anim.Fx.Ribbon (net-blocks-v2.md).

local Ribbon = {}

-- ===================================================================================== pure (shared, Lune-testable)

type Key = { number } -- { s, value } or { s, r, g, b }: s = 0 at the head (the ball) .. 1 at the tail

type Params = {
	Segments: number, -- beams per layer (4-8)
	Length: number, -- s of path the full ribbon covers (starts at 0.15; longer = a longer beam, no cap)
	HeadGap: number, -- studs the head stays behind the ball's centre (one ball width)
	MaxLag: number, -- s: the gap's cap as a time (a slow ball)
	LeadTime: number, -- s the head is AHEAD of the ball at the contact (0 = none): the aimed beam from frame 0
	LeadOver: number, -- s after the contact by which the ball has passed the head (> LeadTime + MaxLag)
	ErodeTime: number, -- s the head -> tail erosion takes after the release
	CoolTime: number, -- s the core takes to cool from white-hot to CoolFloor
	CoolFloor: number, -- the core's heat once cool (0..1)
}

type State = {
	n: number, -- segments; nodes 0..n are stored at 1..n + 1
	live: number, -- segments with a span this frame (0 = nothing to draw); nodes 1..live + 1 are valid
	pos: { Vector3 }, -- node positions, head first
	vel: { Vector3 }, -- dp/dtau at each node (studs/s, pointing head -> tail)
	axis: { Vector3 }, -- vel's unit
	tau: { number }, -- seconds behind the head, per node
	curve0: { number }, -- per segment: CurveSize0 (along node i's axis)
	curve1: { number }, -- per segment: CurveSize1 (back along node i + 1's axis)
	tile: { number }, -- per segment: TextureLength in studs (Wrap), = a full segment's length
	shown: boolean,
}

type History = {
	cap: number,
	count: number,
	newest: number, -- index of the newest sample (0 = empty)
	t: { number },
	p: { Vector3 },
}

local EPS = 1e-4

local function clamp01(x: number): number
	return if x ~= x then 0 elseif x < 0 then 0 elseif x > 1 then 1 else x
end

function Ribbon.new(segments: number): State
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

-- Seconds the head sits behind the ball so that it is `gap` studs back at `speed` (capped: a slow ball).
function Ribbon.lag(speed: number, gap: number, maxLag: number): number
	if speed ~= speed or speed <= EPS then
		return math.max(maxLag, 0)
	end
	return math.clamp(gap / speed, 0, math.max(maxLag, 0))
end

-- The head's offset from the ball in seconds at `e` s after the contact: +lead at the contact (the beam is there on
-- frame 0, aimed along the real path), falling linearly to -lag by LeadOver. Linear on purpose: the head's own speed
-- is 1 - (lead + lag) / LeadOver of the ball's, never negative (check()), so the head never runs backward.
function Ribbon.offset(e: number, lead: number, lag: number, leadOver: number): number
	if lead <= 0 or leadOver <= 0 then
		return -lag
	end
	return lead - (lead + lag) * clamp01(e / leadOver)
end

-- This frame's head and tail times on the path, and the erosion (0..1), for a ribbon started at `t0` (the contact).
-- `released` = when the ribbon was let go (the trail window closed, the ball slowed, the next touch), nil while on:
-- from then the head stays where it was and erodes toward the tail while the tail keeps chasing. `lead` = the lead
-- (p.LeadTime for EVERY viewer by default: the path after the contact is public; 0 = no lead). The ribbon is over
-- when erode >= 1 or headT - tailT < EPS (sample() returns false).
function Ribbon.span(
	now: number,
	t0: number,
	released: number?,
	speed: number,
	p: Params,
	lead: number
): (number, number, number)
	local at = if released ~= nil then math.min(released, now) else now
	local lag = Ribbon.lag(speed, p.HeadGap, p.MaxLag)
	local headT = at + Ribbon.offset(at - t0, math.max(lead, 0), lag, p.LeadOver)
	local tailT = math.max(now - lag - p.Length, t0) -- the full ribbon is Length long behind its lagged head
	local erode = if released ~= nil and p.ErodeTime > 0 then clamp01((now - released) / p.ErodeTime) else 0
	if released ~= nil and p.ErodeTime <= 0 then
		erode = 1
	end
	return headT, tailT, erode
end

-- The core's heat at `e` s after the contact: 1 (white-hot) on the contact frame, cooling to CoolFloor by CoolTime
-- (a square fall: most of the cooling in the first frames). The view writes it to the core's Brightness and width.
function Ribbon.heat(e: number, p: Params): number
	local x = if p.CoolTime > 0 then clamp01(e / p.CoolTime) else 1
	return p.CoolFloor + (1 - p.CoolFloor) * (1 - x) * (1 - x)
end

-- Tangents, handles and tiles from the nodes sample() / sampleHistory() wrote (pos, tau, live).
local function finish(r: State, step: number): boolean
	local live = r.live
	local pos, vel, tau = r.pos, r.vel, r.tau
	if live < 1 then
		r.shown = false
		return false
	end
	if live == 1 then
		local v = (pos[2] - pos[1]) / math.max(tau[2] - tau[1], EPS)
		vel[1], vel[2] = v, v
	else
		for i = 2, live do
			local h0, h1 = tau[i] - tau[i - 1], tau[i + 1] - tau[i]
			local d0, d1 = pos[i] - pos[i - 1], pos[i + 1] - pos[i]
			vel[i] = (d0 * (h1 / h0) + d1 * (h0 / h1)) / (h0 + h1)
		end
		-- the ends: exact for a quadratic path; a chord if noise turns the extrapolation around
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
		if len > EPS then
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
		r.tile[i] = math.max((s0 + s1) * 0.5 * step, EPS)
	end
	r.shown = any
	return any
end

-- The node times for a head at headT and a tail at tailT, `step` s apart: tau and live. False = nothing to draw.
local function nodes(r: State, headT: number, tailT: number, step: number): boolean
	local span = headT - tailT
	if span ~= span or step ~= step or step <= 0 or span < EPS then
		r.live, r.shown = 0, false
		return false
	end
	local n = r.n
	local live = 0
	for i = 0, n do
		local tau = math.min(i * step, span)
		r.tau[i + 1] = tau
		if i > 0 and tau - r.tau[i] > EPS then
			live = i
		end
	end
	r.live = live
	return live > 0
end

-- Fill the ribbon from `pathAt` (time -> position): the head at headT, nodes every `step` s back, none past tailT.
-- Returns false (nothing to draw) while the span is too short. Deterministic in (pathAt, headT, tailT, step).
function Ribbon.sample(
	r: State,
	pathAt: (number) -> Vector3,
	headT: number,
	tailT: number,
	step: number
): boolean
	if not nodes(r, headT, tailT, step) then
		return false
	end
	for i = 1, r.live + 1 do
		r.pos[i] = pathAt(headT - r.tau[i])
	end
	return finish(r, step)
end

-- ---- drawn samples (when there is no path function: a warped remote clock, a path that is not analytic)

function Ribbon.history(cap: number): History
	local c = math.max(math.floor(cap), 2)
	return { cap = c, count = 0, newest = 0, t = table.create(c, 0), p = table.create(c, Vector3.zero) }
end

function Ribbon.reset(h: History)
	h.count, h.newest = 0, 0
end

-- One drawn ball sample per frame (time must increase; anything else is ignored). A ring: no allocation.
function Ribbon.push(h: History, t: number, p: Vector3)
	if t ~= t or (h.count > 0 and t <= h.t[h.newest]) then
		return
	end
	local i = h.newest % h.cap + 1
	h.t[i], h.p[i] = t, p
	h.newest = i
	h.count = math.min(h.count + 1, h.cap)
end

-- The drawn position at `t`: linear between the two samples around it (a ballistic path sags a x h^2 / 8 off the
-- chord: 0.011 studs at 80 studs/s^2 and 30 fps), the oldest sample before the ring, and the newest pair's velocity
-- carried forward after it (the lead: prefer sample() with the path function for that).
function Ribbon.at(h: History, t: number): Vector3
	if h.count == 0 then
		return Vector3.zero
	end
	local i = h.newest
	if h.count == 1 then
		return h.p[i]
	end
	if t >= h.t[i] then
		local j = (i - 2) % h.cap + 1
		local dt = h.t[i] - h.t[j]
		return h.p[i] + (h.p[i] - h.p[j]) * ((t - h.t[i]) / dt)
	end
	for _ = 2, h.count do
		local j = (i - 2) % h.cap + 1
		if t >= h.t[j] then
			return h.p[j] + (h.p[i] - h.p[j]) * ((t - h.t[j]) / (h.t[i] - h.t[j]))
		end
		i = j
	end
	return h.p[i]
end

-- sample() from the ring; the tail never reaches past the oldest sample kept.
function Ribbon.sampleHistory(r: State, h: History, headT: number, tailT: number, step: number): boolean
	if h.count < 2 then
		r.live, r.shown = 0, false
		return false
	end
	local oldest = h.t[(h.newest - h.count) % h.cap + 1]
	if not nodes(r, headT, math.max(tailT, oldest), step) then
		return false
	end
	for i = 1, r.live + 1 do
		r.pos[i] = Ribbon.at(h, headT - r.tau[i])
	end
	return finish(r, step)
end

-- A key list's value at s (linear, clamped at the ends); key[2] only.
function Ribbon.along(keys: { Key }, s: number): number
	if s <= keys[1][1] then
		return keys[1][2]
	end
	for i = 2, #keys do
		local a, b = keys[i - 1], keys[i]
		if s <= b[1] then
			local span = b[1] - a[1]
			return a[2] + (b[2] - a[2]) * (if span > 0 then (s - a[1]) / span else 1)
		end
	end
	return keys[#keys][2]
end

-- Init: each segment's Width0 / Width1 for a ribbon `width` studs wide, shaped by `profile` (0..1 at s).
function Ribbon.widths(n: number, width: number, profile: { Key }): ({ number }, { number })
	local w0: { number } = table.create(n, 0)
	local w1: { number } = table.create(n, 0)
	for i = 1, n do
		w0[i] = width * Ribbon.along(profile, (i - 1) / n)
		w1[i] = width * Ribbon.along(profile, i / n)
	end
	return w0, w1
end

-- The erosion's state for `live` segments at erode 0..1: segments 1..gone are off, segment gone + 1 is the edge with
-- its head end `f` of the way eroded (its Width0 x (1 - f), the edge Transparency), the rest are whole.
function Ribbon.edge(live: number, erode: number): (number, number)
	local x = clamp01(erode) * live
	local gone = math.min(math.floor(x), live)
	return gone, x - gone
end

-- Node i's attachment frame: at the node, X along its axis (the Beam's curve direction), Y any perpendicular (the
-- beams face the camera, so only X matters).
function Ribbon.frame(r: State, i: number): CFrame
	local x = r.axis[i]
	local ref = if math.abs(x.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
	local z = x:Cross(ref).Unit
	return CFrame.fromMatrix(r.pos[i], x, z:Cross(x))
end

-- Which trail a viewer gets: "ribbon", the plain "trail" (T-267: Reduce Motion, quality <= LowQuality, a strip not
-- uploaded yet) or "off" (ImpactEffects off, not a spike / jump serve path, too slow).
function Ribbon.mode(
	on: boolean,
	impactEffects: boolean,
	reducedMotion: boolean,
	lowQuality: boolean,
	texturesReady: boolean
): string
	if not on or not impactEffects then
		return "off"
	end
	if reducedMotion or lowQuality or not texturesReady then
		return "trail"
	end
	return "ribbon"
end

-- A Params table's problems (for its spec row). {} = fine.
function Ribbon.check(p: Params): { string }
	local problems: { string } = {}
	if p.Segments < 1 or p.Segments % 1 ~= 0 then
		table.insert(problems, `Segments {p.Segments} is not a whole number >= 1`)
	end
	if not (p.Length > 0) then
		table.insert(problems, `Length {p.Length} is not > 0 s`)
	end
	if p.HeadGap < 0 or p.MaxLag < 0 or p.LeadTime < 0 or p.ErodeTime < 0 or p.CoolTime < 0 then
		table.insert(problems, "a negative gap / lag / lead / erode / cool time")
	end
	if p.LeadTime > 0 and p.LeadOver <= p.LeadTime + p.MaxLag then
		table.insert(problems, `LeadOver {p.LeadOver} <= LeadTime + MaxLag: the head would run backward`)
	end
	if p.CoolFloor < 0 or p.CoolFloor > 1 then
		table.insert(problems, `CoolFloor {p.CoolFloor} is not in 0..1`)
	end
	return problems
end

-- ========================================================================== view (client only: the controller's)

-- One Beam layer. The three of his stack: backing (the body's strip, dark, alpha, wider, behind), body (the strip,
-- Wrap, LightEmission 0), core (no texture, thin, additive, `hot`). Every viewer gets all three by default.
type Layer = {
	name: string,
	texture: string, -- an uploaded Image id from Config; "" = untextured (the core)
	wrap: boolean, -- true: TextureMode Wrap, one tile per full segment; false: Stretch (untextured: no matter)
	width: number, -- x Look.width
	alpha: number, -- the layer's peak opacity (0..1) before the viewer's
	color: { Key }, -- { s, r, g, b } along s for a viewer who may see white (born white at the head)
	colorPlain: { Key }, -- the same without white (others: starts at the palette's hot colour)
	lightEmission: number, -- 0 on the backing and the body; 1 only on the core
	zOffset: number, -- added to Look.zOffset (backing < body < core, all behind the ball)
	hot: boolean, -- true: Brightness and width follow the heat (the core cooling)
}

-- A viewer class. By default there is ONE, "all" = { width = 1, alpha = 1, white = true }: every viewer sees the
-- same ribbon. A smaller class (e.g. "small") is added only when the interview asked for it; the player opt-outs
-- (Reduce Motion, ImpactEffects, low quality) are mode()'s, not a class.
type Class = {
	width: number, -- x the ribbon's width
	alpha: number, -- x every layer's alpha
	white: boolean, -- false: this class's colours start at the palette's hot colour, and `hot` layers are not drawn
}

type Look = {
	width: number, -- studs at the profile's 1
	profile: { Key }, -- width 0..1 along s: a short taper at the head, a long needle to the tail
	fade: { Key }, -- opacity 0..1 along s (1 = the layer's full alpha)
	zOffset: number, -- studs: 0 by default; < 0 (the ball's radius + a margin) only with the "ball visible" limit
	beamSegments: number, -- Beam.Segments per segment (curve smoothness; 4-8)
	textureSpeed: number, -- tiles/s head -> tail (0 = the pattern rides with the ball); set once, never per frame
	coolWidth: number, -- the hot layer's width at heat 0, x its width at heat 1
	layers: { Layer },
	classes: { [string]: Class },
}

type LayerView = {
	look: Layer,
	beams: { Beam },
	w0: { number },
	w1: { number },
	state: { number }, -- per segment: what is applied (OFF / EDGE / BASE / UNSET)
	base: { [string]: { NumberSequence } }, -- per class, per segment
	edge: { [string]: { NumberSequence } },
	white: { ColorSequence },
	plain: { ColorSequence },
}

type View = {
	atts: { Attachment },
	layers: { LayerView },
	classes: { [string]: Class },
	class: string,
	coolWidth: number,
	scale: number, -- the width scale last written
	on: boolean,
}

local UNSET, OFF, EDGE, BASE = 0, 1, 2, 3

-- A colour key list's channel `c` (2 = r, 3 = g, 4 = b) at s (linear, clamped).
local function channel(keys: { Key }, s: number, c: number): number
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

local function rgbAt(keys: { Key }, s: number): Color3
	return Color3.fromRGB(channel(keys, s, 2), channel(keys, s, 3), channel(keys, s, 4))
end

local function colorSeqs(keys: { Key }, n: number): { ColorSequence }
	local out: { ColorSequence } = table.create(n)
	for i = 1, n do
		out[i] = ColorSequence.new(rgbAt(keys, (i - 1) / n), rgbAt(keys, i / n))
	end
	return out
end

-- Init only: n + 1 attachments under `holder`, n beams per layer, every static property and every sequence built.
function Ribbon.build(holder: Instance, segments: number, look: Look): View
	local n = math.max(math.floor(segments), 1)
	local atts: { Attachment } = table.create(n + 1)
	for i = 1, n + 1 do
		local a = Instance.new("Attachment")
		a.Name = `Node{i - 1}`
		a.Parent = holder
		atts[i] = a
	end
	local layers: { LayerView } = table.create(#look.layers)
	for li, L in look.layers do
		local w0, w1 = Ribbon.widths(n, look.width * L.width, look.profile)
		local base: { [string]: { NumberSequence } } = {}
		local edge: { [string]: { NumberSequence } } = {}
		for name, class in look.classes do
			local b: { NumberSequence } = table.create(n)
			local e: { NumberSequence } = table.create(n)
			local a = math.clamp(L.alpha * class.alpha, 0, 1)
			for i = 1, n do
				local t0 = 1 - a * Ribbon.along(look.fade, (i - 1) / n)
				local t1 = 1 - a * Ribbon.along(look.fade, i / n)
				b[i] = NumberSequence.new(t0, t1)
				e[i] = NumberSequence.new(1, t1) -- the eroding head end of this segment: clear -> its tail value
			end
			base[name], edge[name] = b, e
		end
		local beams: { Beam } = table.create(n)
		for i = 1, n do
			local b = Instance.new("Beam")
			b.Name = `{L.name}{i}`
			b.Attachment0, b.Attachment1 = atts[i], atts[i + 1]
			b.Texture = L.texture
			b.TextureMode = if L.wrap then Enum.TextureMode.Wrap else Enum.TextureMode.Stretch
			b.TextureLength = 1
			b.TextureSpeed = if L.wrap then look.textureSpeed else 0
			b.FaceCamera = true
			b.Segments = look.beamSegments
			b.LightEmission = L.lightEmission
			b.LightInfluence = 0
			b.Brightness = 1
			b.ZOffset = look.zOffset + L.zOffset
			b.Width0, b.Width1 = w0[i], w1[i]
			b.Enabled = false
			b.Parent = holder
			beams[i] = b
		end
		layers[li] = {
			look = L,
			beams = beams,
			w0 = w0,
			w1 = w1,
			state = table.create(n, UNSET),
			base = base,
			edge = edge,
			white = colorSeqs(L.color, n),
			plain = colorSeqs(L.colorPlain, n),
		}
	end
	local view: View = {
		atts = atts,
		layers = layers,
		classes = look.classes,
		class = "",
		coolWidth = look.coolWidth,
		scale = 1,
		on = false,
	}
	return view
end

-- The contact (or whenever the viewer's class for this ball changes): this class's colours by reference; the
-- transparencies follow on the next write().
function Ribbon.setClass(v: View, class: string)
	if v.class == class or v.classes[class] == nil then
		return
	end
	v.class = class
	local white = v.classes[class].white
	for _, L in v.layers do
		local colors = if white then L.white else L.plain
		for i, b in L.beams do
			b.Color = colors[i]
			L.state[i] = UNSET
			b.Enabled = false
		end
	end
	v.on = false
end

-- Every frame the ribbon is shown. `scale` x the class's width (distance compensation, the heavy spike);
-- `erode` 0..1 from span(); `heat` 0..1 from heat(). Numbers and CFrames only; a sequence is assigned (by
-- reference) only when a segment changes state.
function Ribbon.write(v: View, r: State, scale: number, erode: number, heat: number)
	local class = v.classes[v.class]
	if class == nil or not r.shown then
		Ribbon.hide(v)
		return
	end
	local live = r.live
	for i = 1, live + 1 do
		v.atts[i].WorldCFrame = Ribbon.frame(r, i)
	end
	local gone, f = Ribbon.edge(live, erode)
	local k = scale * class.width
	local rescale = k ~= v.scale
	for _, L in v.layers do
		local look = L.look
		local skip = look.hot and not class.white
		local hot = if look.hot then v.coolWidth + (1 - v.coolWidth) * heat else 1
		local base, edge = L.base[v.class], L.edge[v.class]
		for i, b in L.beams do
			local want = if skip
					or i > live
					or i <= gone
				then OFF
				elseif i == gone + 1 and erode > 0 then EDGE
				else BASE
			local changed = want ~= L.state[i]
			if changed then
				L.state[i] = want
				if want == OFF then
					b.Enabled = false
				else
					b.Transparency = if want == EDGE then edge[i] else base[i]
					b.Enabled = true
				end
			end
			if want ~= OFF then
				b.CurveSize0, b.CurveSize1 = r.curve0[i], r.curve1[i]
				if look.wrap then
					b.TextureLength = r.tile[i]
				end
				if want == EDGE then
					b.Width0, b.Width1 = L.w0[i] * k * hot * (1 - f), L.w1[i] * k * hot
				elseif changed or rescale or look.hot then
					b.Width0, b.Width1 = L.w0[i] * k * hot, L.w1[i] * k * hot
				end
				if look.hot then
					b.Brightness = heat
				end
			end
		end
	end
	v.scale, v.on = k, true
end

function Ribbon.hide(v: View)
	if not v.on then
		return
	end
	for _, L in v.layers do
		for i, b in L.beams do
			if L.state[i] ~= OFF then
				b.Enabled = false
				L.state[i] = OFF
			end
		end
	end
	v.on = false
end


return Ribbon
end)()
-- Spike look-dev prototype v2 (stage only, throwaway: never enters the repo). Runs as a netfilm cue body.
-- Locals from the cue: i, kind, contact, velocity, ball. Ribbon (the v2 block) is inlined above this by gen_cue.py.
-- Every layer is a closed-form function of e = seconds since the contact (one clock), except the particles, which
-- are emitted on f0 / f1 / f2 with their whole life in their sequences (the engine's clock, started on the beat).
-- Art: rbxasset://textures/netlookdev/*.png (see tex() below).

local RunService = game:GetService("RunService")
local SCALE = 1.15 -- take knob: x every size
local RIBBON_LEN = 0.3

-- Art: the converted sheets copied into Studio's local content folder (content\textures\netlookdev\, look-dev only:
-- no upload; EditableImage does not render on ParticleEmitter / Beam, found 2026-12-08)
local NO_ART = false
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
-- N13: an arc that also advances along `ax` (zr studs per radian): one cubic, handles from the helix's tangents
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
local ROT_SIGN = 1 -- Studio check: +1 if Rotation is counter-clockwise on screen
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
-- N13 (rule 2.11): how much of d lies across the screen (1 = side-on, 0 = straight at / away from the camera);
-- aimed sprites have no direction head-on, so they go radial there
local dScr = Vector2.new(d:Dot(cam.CFrame.RightVector), d:Dot(cam.CFrame.UpVector)).Magnitude
local HEADON = dScr < 0.35
-- the burst blooms forward along the ball's path: off the hitter's lens (WCAG general-flash area from `own`: N4
-- covered 42 % of the screen at f6 with the burst on the contact), still huge from the side
local FWD = 1.8
local ringAxis = d -- N11: rings square to the ball's path (N2-N10 yawed them 35 deg sideways)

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
	Rotation = if HEADON then NumberRange.new(0, 360) else NumberRange.new(ROT_SIGN * (dAng - 14), ROT_SIGN * (dAng + 14)),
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
	Rotation = if HEADON then NumberRange.new(0, 360) else NumberRange.new(ROT_SIGN * (dAng + 25)),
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
	local th = math.rad(jit(7, 22)) -- N13: was 2-18 deg (end-on they shrank to dots)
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
local trailTex = tex("beamstrip2")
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
local TILE_MUL = { 1 }
local SPEED_MUL = { 1 }
if trailTex then
	for li = 1, 2 do
		for i, b in ribView.layers[li].beams do
			b.TextureSpeed = P_TEXSPEED * SPEED_MUL[(i - 1) % #SPEED_MUL + 1]
		end
	end
end
local RELEASE = 0.45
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
-- N13 (rule 2.11): a flat ring is edge-on from the side; each thorny ring gets a cone of shock lines along d (wider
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
-- 5b'. (N13, rule 2.11) a crown standing on the floor ring: the flat ring is edge-on from a low camera
local FLOOR_C = Vector3.new(c.X - d.X * 2, 0.15, c.Z - d.Z * 2)
local crown: { { a: number, h: number, o: B } } = {}
for j = 0, 15 do
	table.insert(crown, { a = j * 2 * math.pi / 16 + jit(-0.1, 0.1), h = jit(0.7, 1.2), o = beam(0.3, 0.02) })
end
-- 5c. thin sonic rings strung along the path where the ball passes (code arcs: exact and thin)
type Ring = { ax: Vector3, t0: number, ctr: Vector3, x: Vector3, y: Vector3, r0: number, r1: number, w: number, life: number,
	segs: { { a: number, b: number, o: B, die: number } }, thorns: { { a: number, len: number, o: B } } }
local rings: { Ring } = {}
local function ringAt(t0: number, pos: Vector3, axis: Vector3, r0: number, r1: number, wd: number, life: number, n: number)
	local x = axis:Cross(Vector3.yAxis)
	if x.Magnitude < 0.1 then
		x = axis:Cross(Vector3.xAxis)
	end
	x = x.Unit
	local y = axis:Cross(x).Unit
	local R: Ring = { ax = axis.Unit, t0 = t0, ctr = pos, x = x, y = y, r0 = r0 * SCALE, r1 = r1 * SCALE, w = wd * SCALE, life = life, segs = {}, thorns = {} }
	local step = 2 * math.pi / n
	local start = jit(0, step)
	for j = 0, n - 1 do
		if rng:NextNumber() > 0.22 then
			local a = start + j * step + jit(0, 0.12)
			local b = start + (j + 1) * step - jit(0.08, 0.3)
			table.insert(R.segs, { a = a, b = b, o = beam(0.3, 0.05, 6), die = jit(0.45, 0.85) })
		end
	end
	for _ = 1, 9 do -- N13: 9 thorns, raked back along the flight (was 5, flat in the ring's plane)
		table.insert(R.thorns, { a = jit(0, 2 * math.pi), len = jit(0.6, 1.4) * SCALE, o = beam(0.3, 0.05) })
	end
	table.insert(rings, R)
end
local function tiltAt(t: number): Vector3
	local tg = (pathAt(t + 0.007) - pathAt(t - 0.007)).Unit
	return tg -- N11: square to the path at that point, no sideways yaw
end
ringAt(0.033, pathAt(0.033), tiltAt(0.033), 1.8, 4.6, 0.42, 0.24, 10)
ringAt(0.067, pathAt(0.067), tiltAt(0.067), 1.4, 3.6, 0.36, 0.22, 9)
ringAt(0.1, pathAt(0.1), tiltAt(0.1), 1.1, 2.8, 0.3, 0.2, 8)

-- ---------------------------------------------------------------- 6. the sweep: two painted strokes on 3D arcs
local strokeTex = tex("stroke")
local sweepAxis = d -- N12: the swirl turns around the hit direction (N2-N11 tilted it 25 deg up)
local function plane(axis: Vector3): (Vector3, Vector3)
	local x = axis:Cross(Vector3.yAxis).Unit
	return x, axis:Cross(x).Unit
end
type Sweep = { ax: Vector3, zr: number, o: B, ink: B, ctr: Vector3, x: Vector3, y: Vector3, r: number, w: number, t0: number, turn: number, span: number, grow: number, life: number }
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
	table.insert(sweeps, { ax = axis.Unit, zr = 4.2 * SCALE / (2 * math.pi), o = o, ink = ink, ctr = ctr, x = x, y = y, r = r * SCALE, w = wd * SCALE, t0 = t0, turn = turn, span = math.rad(165), grow = 0.06, life = life })
end
addSweep(0.017, sweepAxis, c + d * (1.5 + 2.5 * FWD) * SCALE, 4.6, 3.4, math.rad(300), 0.3, 0)
addSweep(0.05, d, -- N12: square to the hit (N2-N11: 20 deg sideways)
	 c + d * (3 + 3 * FWD) * SCALE, 3.6, 2.4, math.rad(-260), 0.26, 2.2)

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
	local arms = if dp.Magnitude > 0.35 then { { ax, lenF }, { -ax, lenF * 0.55 }, { pr, lenP }, { -pr, lenP * 0.8 } }
		else { { ax, lenF * 0.75 }, { -ax, lenF * 0.75 }, { pr, lenF * 0.75 }, { -pr, lenF * 0.75 } } -- N13: radial head-on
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
	-- 4c. the head (N13)
	if e < HEAD_END then
		local hp = pathAt(e)
		local k = 1 - clamp01((e - 0.12) / (HEAD_END - 0.12))
		headGlow.Position = hp
		headGlow.Color = HOT:Lerp(VIOLET, clamp01(e / HEAD_END))
		-- flash safety (1A.1): a ball flying at a lens (a receiver, the floor camera) must not wash the screen,
		-- so the head fades over its last 9 studs to the camera and leaves no puffs within 10 studs of it
		local camD = (hp - cam.CFrame.Position).Magnitude
		local near = clamp01((camD - 3) / 6)
		headGlow.Transparency = 1 - 0.6 * k * outc(e / 0.02) * near
		if puffs and e > 0.015 and camD > 10 then
			puffAtt.WorldPosition = hp
			puffs:Emit(2)
		end
	else
		headGlow.Transparency = 1
	end

	-- 5b'. floor crown (N13): on the floor ring's radius, strokes leaning out, short-lived like the ring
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

	-- 5a'. shock cones (N13)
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
				local tl = t.len * (0.4 + 0.9 * x)
				line(t.o, R.ctr + dir * r2, R.ctr + dir * (r2 + tl) - R.ax * (tl * 1.6), wd * 0.9, 0)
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
			helixArc(s.o, s.ctr, s.x, s.y, s.ax, s.zr, s.r, a0, a1, if sg > 0 then wt else wh, if sg > 0 then wh else wt)
			s.o.b.Color = colAt(0.25 + x * 0.65)
			s.o.b.Transparency = alphaSeq(FLAT, 1 - clamp01((x - 0.6) / 0.4))
			helixArc(s.ink, s.ctr, s.x, s.y, s.ax, s.zr, s.r * 1.02, a0, a1, (if sg > 0 then wt else wh) * 1.5, (if sg > 0 then wh else wt) * 1.5)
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
