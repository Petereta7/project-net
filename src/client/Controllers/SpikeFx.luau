--!strict
-- SpikeFx (T-194 part 2): the spike's pass 2 VFX (docs/art/vfx/SPIKE_STILLPOINT_VFX.md, pass2/recipe.json):
--   * the wind-up at the hitting hand while a hitter's hold is SpikeCharge (charge lines at Rate + the charge core; the
--     own size follows the charge, everyone else sees RemoteSize: R5), cleared at the contact;
--   * the layered impact at a spike contact (core on the hitter's own screen for 3 frames, then the burst, shock ring,
--     5 fanned sparks and the floor ring at +0.03 s), inside the existing 3-frame hit-stop;
--   * the speed-gated trail on the drawn ball for Trail.Window after a spike (BallRenderer:render -> BallFrame).
--   * T-196: the impact's sizes x FxMath.chargeScale(the contact charge its launch speed shows), for every viewer; and
--     the Stillpoint release burst (ReleaseBurst: the burst + shock ring at the ball x ReleaseBurstScale, on the same
--     pooled impact rigs, spike colours) when the ball leaves the freeze toward the picked cell (StillpointFx:Leave).
-- Pooled: every emitter, attachment and the trail are made in Init; a contact only moves attachments, sets the
-- per-viewer Size / Transparency / ZOffset / Lifetime and calls :Emit. Bookkeeping: shared/SpikeFxModel (pure, Lune).
-- Gates: ClientSettings ImpactEffects (off = nothing) and FlashEffects (off = no white cores), SavedQualityLevel
-- (<= LowQuality: core + burst only, no wind-up). Until every spike texture is uploaded (FxMath.texturesReady), Active()
-- is false: ContactFeedback keeps today's puff and nothing here plays.
-- T-188 part A: every touch with impact rows (ContactFeedback.Impact -> Touch) plays on the same pooled rigs in its own
-- palette (the pass-2 sheets are luminance-only: FeedbackMath.impactColors recolours each layer's ColorSequence), sized,
-- timed and faded by its tier (SpikeFxModel.touchView): the burst on the input frame, the graded sparks / white core on
-- the echo in time (T-251: only the layers the touch's row names; sizes in absolute studs, T-256); plus our own body's flash (one pooled Highlight, SpikeFxModel.ownFlash,
-- the perfect spike's 1-frame rim). Every white core and the flash ask FlashGate.tryStart() first (a refused flash is
-- skipped, never late; a touch asks once for its core and body flash together, R-224) and scale their peak by
-- FlashLimit.intensity (Reduce flashing).
-- T-256 part C item 3: each touch draws its own pass-5 painted sheet where Config.Anim.Fx.Sheets.Touch names one (the
-- spike's star 13, the jump serve / stuff star 12, the block band, the thump ring, the dive dust, the serve pop, the set
-- glints; SpikeFxModel.sheetDraw, written on every emit), and the spike trail draws the pass-5 strip.
-- T-251 slice 2 / T-256 item 2: the touch-only layers (Config.Anim.Fx.Layers.Touch) on the same impact rigs: the set's
-- glints, the receive's puffs, the dive's floor dust and the lingering forward sparks, each at its own studs / lifetime.
-- T-188 part A slice 2: the per-touch shapes on the same layers (SpikeFxModel.shapes: the block's band + net-plane
-- sparks, the net-plane ring of a stuff / soft block; the Sparks rigs fan one direction per spark,
-- SpikeFxModel.sparkFan), and the heavier trail + crackle after a spike at charge >= Trail.Heavy.Power
-- (SpikeFxModel.trailLook, from the drawn path's launch velocity: public, after contact).
-- T-258 part C slice 3 (item 5): the jump take-off swirl (Takeoff, from BodyAnimator's take-off edge, own + others) on
-- its own pooled rigs (Config.Anim.Fx.Takeoff.Pool; SpikeFxModel.takeoffView), so a jump never takes a touch's rig.
-- R-253 (flash safety): the trail fades by the camera's distance to its nearest live segment (FxMath.trailNearFade over
-- the drawn ball's positions of the last trail.Lifetime), so a spike past the floor / receiver lens leaves no slab.
-- T-271 item 2 (A-283): a spike touch (every grade, own and remote) plays the human's keeper spike, Looks/Spike (N13
-- on FxKit, docs/art/vfx/fxkit/looks/Spike.luau byte for byte, numbers Config.Anim.Fx.Looks.Spike assigned at Init),
-- on the game's kit (FxKitHost), once per touch (FxKitOpts.route: the echo of our own predicted spike is skipped), on
-- the drawn path (FxKitOpts.pathAt of the Impact's path). Its named fallback "SpikeRows" (Reduce Motion / low quality)
-- is today's spike rows below plus the plain trail; while the Look draws the latest spike, the trail stays off (the
-- Look's ribbon replaces it). Our own body's flash and the wind-up's end are not rows: they stay on every spike.
-- Cosmetic, client only: no remotes, no sim input; the default hash doesn't move.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local FeedbackMath = require(ReplicatedStorage.Shared.FeedbackMath)
local FlashLimit = require(ReplicatedStorage.Shared.FlashLimit)
local FxKitOpts = require(ReplicatedStorage.Shared.FxKitOpts)
local FxMath = require(ReplicatedStorage.Shared.FxMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local PoseMath = require(ReplicatedStorage.Shared.PoseMath)
local SpikeFxModel = require(ReplicatedStorage.Shared.SpikeFxModel)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Tune = require(ReplicatedStorage.Shared.Tune)
local ClientSettings = require(script.Parent.Parent.ClientSettings)
local FlashGate = require(script.Parent.Parent.FlashGate)
local FxKitHost = require(script.Parent.Parent.Fx.FxKitHost)
local SpikeLook = require(script.Parent.Parent.Fx.Looks.Spike)

local FX = Config.Anim.Fx :: any
local HAND = "RightHand" -- the spike's hitting hand (the cocked arm of POSES.SpikeCocked)

type Layer = FxMath.Layer
-- One emitter of a rig; Sparks has one per fanned child attachment.
type Emitter = { layer: Layer, attachment: Attachment, emitters: { ParticleEmitter } }
type Rig = { [string]: Emitter }

local SpikeFx = {}

local model = SpikeFxModel.new()
local folder: Folder
local impactRigs: { Rig } = {}
local windupRigs: { Rig } = {}
local trail: Trail
local trailTop: Attachment
local trailBottom: Attachment
local trailBall: BasePart? = nil
local lastTrack: any = nil
local lastBallPos: Vector3? = nil
local lastBallAt: number? = nil
local crackle: ParticleEmitter -- T-188 part A slice 2: the heavy trail's crackle (pooled, on the drawn ball)
local crackleAt: Attachment
local trailLook: SpikeFxModel.TrailLook = SpikeFxModel.trailLook(nil) -- the drawn path's trail look
-- R-253 (flash safety): the drawn ball's positions over the trail's Lifetime while it is on (FxMath.trailKeep), the
-- authored transparency (FX.Trail.Color's alpha column), its sequence, and the fade factor the trail shows now.
local trailPoints: { Vector3 } = {}
local trailStamps: { number } = {}
local trailAlpha: { FxMath.Key } = {}
local trailBaseSeq: NumberSequence
local trailFade = 1
local gameSettings: any = nil
local flash: Highlight -- T-188 part A: our own body's flash (pooled)
local flashAt: number? = nil -- GameClock.localNow() of the first frame that drew the flash (nil = idle or pending)
local flashPending = false -- R-224: asked for, not yet stamped (the next RenderStepped stamps it: SpikeFxModel.flashStart)
local flashFrames = 0 -- its length, frames at 60 fps (SpikeFxModel.flashShown)
local rimFrames = 0 -- of which with the rim
-- T-271 item 2: what our last predicted spike played (FxKitOpts.route skips its echo when the Look drew it), whether
-- the kit's last play fell back to the rows (set by the "SpikeRows" fallback during kit.play), and whether the Look
-- draws the latest spike (the plain trail stays off then).
-- R-254 / R-255: SpikeFxModel.lookTouch keeps both (`pending` = the last spike predict's entry incl. its body flash's
-- answer, `trail` = the Look draws the ball's latest path).
local lookState: SpikeFxModel.LookState = { pending = nil, trail = false }
local fellBack = false

local function numberSeq(keys: { FxMath.Key }): NumberSequence
	local points = {}
	for _, k in keys do
		table.insert(points, NumberSequenceKeypoint.new(k[1], math.clamp(k[2], 0, math.huge)))
	end
	return NumberSequence.new(points)
end

-- Squash keys are signed (numberSeq clamps at 0 for sizes / transparency).
local function numberSeqSigned(keys: { FxMath.Key }): NumberSequence
	local points = {}
	for _, k in keys do
		table.insert(points, NumberSequenceKeypoint.new(k[1], k[2]))
	end
	return NumberSequence.new(points)
end

local function colorSeq(keys: { FxMath.Key }): ColorSequence
	local points = {}
	for _, k in keys do
		table.insert(points, ColorSequenceKeypoint.new(k[1], Color3.fromRGB(k[2], k[3], k[4])))
	end
	return ColorSequence.new(points)
end

-- T-250: the layer's own sheet once uploaded, else its pass-2 fallback (FxMath.textureKey: never blank).
local function texture(layer: Layer): string
	local key = FxMath.textureKey(layer)
	local id = if key then FX.Textures[key] else nil
	return if type(id) == "string" then id else ""
end

-- T-258 part C item 1: FlipbookFramerate per emit (a Random sheet holds one cell; OneShot plays over the lifetime and
-- ignores it: Roblox's default 1)
local STATIC_CELL = NumberRange.new(0)
local ONE_FPS = NumberRange.new(1)

-- The static part of a layer's emitter (everything but the per-viewer Size / Transparency / ZOffset / Lifetime).
local function makeEmitter(layer: Layer, parent: Attachment): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Name = layer.Name
	e.Texture = texture(layer)
	e.Enabled = false
	e.Rate = layer.Rate or 0
	e.Color = colorSeq(layer.Color)
	e.Transparency = numberSeq(layer.Transparency)
	e.Size = numberSeq(layer.Size)
	e.LightEmission = layer.LightEmission
	e.ZOffset = layer.ZOffset
	local lo, hi = FxMath.lifetimeRange(layer)
	e.Lifetime = NumberRange.new(lo, hi)
	e.Rotation = NumberRange.new(layer.Rotation[1], layer.Rotation[2])
	if layer.Squash then
		e.Squash = numberSeqSigned(layer.Squash)
	end
	local speed = layer.Speed or { 0, 0 }
	e.Speed = NumberRange.new(speed[1], speed[2])
	e.Drag = layer.Drag or 0
	e.SpreadAngle = Vector2.zero
	e.EmissionDirection = Enum.NormalId.Front -- the attachment's look vector (A-275: FxMath.applyFace per emit)
	e.Orientation = (Enum.ParticleOrientation :: any)[layer.Orientation]
	e.LockedToPart = layer.Locked == true
	if layer.Flipbook == "Grid4x4" then
		e.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
		e.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	elseif layer.Flipbook == "Grid2x2" then -- T-251 slice 2: puff_2x2
		e.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2
		e.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	end
	e.Parent = parent
	return e
end

local function makeRig(name: string, layers: { Layer }): Rig
	local rig: Rig = {}
	for _, layer in layers do
		local a = Instance.new("Attachment")
		a.Name = `{name}{layer.Name}`
		a.Parent = Workspace.Terrain
		local emitters: { ParticleEmitter } = {}
		if layer.SpreadDeg then
			-- a hollow cone: one emitter per fanned child attachment (SpreadAngle has no minimum)
			for i = 1, SpikeFxModel.sparkFan(layer) do -- slice 2: one direction per spark (the star)
				local child = Instance.new("Attachment")
				child.Name = `{layer.Name}{i}`
				child.Parent = Workspace.Terrain
				emitters[i] = makeEmitter(layer, child)
			end
		else
			emitters[1] = makeEmitter(layer, a)
		end
		rig[layer.Name] = { layer = layer, attachment = a, emitters = emitters }
	end
	return rig
end

local function clearRig(rig: Rig)
	for _, em in rig do
		for _, e in em.emitters do
			e.Enabled = false
			e:Clear()
		end
	end
end

local function apply(e: ParticleEmitter, p: SpikeFxModel.Props)
	e.Size = numberSeq(p.size)
	e.Transparency = numberSeq(p.transparency)
	e.ZOffset = p.zOffset
	e.Lifetime = NumberRange.new(p.lifetimeMin, p.lifetime)
	-- A-281: every emit (pooled: an InkFleck's fall must not carry into the next layer drawn on this emitter)
	e.Acceleration = Vector3.new(p.acceleration[1], p.acceleration[2], p.acceleration[3])
end

local function quality(): number
	local ok, level = pcall(function()
		return gameSettings.SavedQualityLevel.Value
	end)
	return SpikeFxModel.quality(if ok and type(level) == "number" then level else nil)
end

local function viewer(own: boolean): FxMath.Viewer
	return {
		own = own,
		impact = ClientSettings.get("ImpactEffects") == true,
		flash = ClientSettings.get("FlashEffects") == true,
		quality = quality(),
	}
end

-- Pass 2 plays only once every spike texture is uploaded; until then ContactFeedback keeps the puff.
function SpikeFx:Active(): boolean
	return FxMath.texturesReady("Spike")
end

-- The impact's per-contact data, kept for the delayed emits of its rig. T-188 part A: a touch's palette / white core,
-- lifetime / opacity factors (SpikeFxModel.touchView); the spike's own paths use the spike
-- palette at 1.
type Shot = {
	pos: Vector3,
	vOut: Vector3?,
	own: boolean,
	dist: number,
	aligned: boolean,
	angle: number?, -- T-250: v_out's screen angle for this viewer at the contact (FxMath.screenAngle; nil = not aimed)
	across: number?, -- T-270: how much of v_out lies across this viewer's screen (FxMath.screenAcross; head-on = radial)
	mul: number,
	palette: string,
	white: boolean,
	life: number,
	alpha: number,
	flashOk: boolean?, -- R-224: the touch's one FlashGate answer (nil = ask at the core: the spike / release paths)
	shapes: { [string]: SpikeFxModel.Shape }, -- slice 2: the touch's shapes by layer (empty = the recipe's own)
}
local shots: { [number]: Shot } = {}

-- T-258 part C slice 3: a set of pooled rigs with its own bookkeeping: the touches' impact rigs, and the take-off
-- swirl's (Config.Anim.Fx.Takeoff.Pool, one floor-ring emitter each).
type Bank = { model: SpikeFxModel.Model, rigs: { Rig }, shots: { [number]: Shot } }
local impacts: Bank = { model = model, rigs = impactRigs, shots = shots }
local takeoffs: Bank = { model = SpikeFxModel.new(FX.Takeoff.Pool, 0), rigs = {}, shots = {} }

-- `fan` = the spark directions this emit uses (SpikeFxModel.fan); `shape` = the touch's shape for the layer; `layer`
-- = the layer as this touch draws it (T-258: FxMath.touchLook's Offset / SpreadDeg, else the rig's own).
local function place(em: Emitter, shot: Shot, fan: number, shape: SpikeFxModel.Shape?, layer: Layer)
	local floorY = Court.FLOOR_Y
	local pos = FxMath.anchorPos(layer, shot.pos, shot.vOut, floorY)
	-- A-273: a floor-flat ring points down (its visible face up), a net shape along the net's normal, else v_out
	local dir = FxMath.emitDir(layer, shot.vOut, shape ~= nil and shape.net == true)
	local up = if math.abs(dir.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
	em.attachment.WorldCFrame = CFrame.lookAt(pos, pos + dir, up)
	-- A-275: the visible face of a floor-flat ring comes from EmissionDirection (Back), written on every emit (pooled)
	FxMath.applyFace(em.emitters, layer, Enum.NormalId)
	local spread = if shape and shape.spread then shape.spread else layer.SpreadDeg
	if spread then
		local dirs = FxMath.sparkDirs(dir, fan, spread[1], spread[2])
		for i = 1, math.min(fan, #em.emitters) do
			local d = dirs[i]
			local u = if math.abs(d.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
			local child = em.emitters[i].Parent :: Attachment
			child.WorldCFrame = CFrame.lookAt(pos, pos + d, u)
		end
	end
end

-- T-188 part A: a layer's Color keys in a palette, cached per (layer, palette, white). T-258 part C slice 2: keyed by
-- the layer table itself (FxMath.touchLook caches one table per touch look), so a touch whose look replaces Color (the
-- receive's orange swirl, the stuff's blue ink) never shares the plain layer's sequence under the same name.
local paletteCache: { [Layer]: { [string]: ColorSequence } } = setmetatable({}, { __mode = "k" }) :: any
local function paletteSeq(layer: Layer, palette: string, white: boolean): ColorSequence
	local byLayer = paletteCache[layer]
	if not byLayer then
		byLayer = {}
		paletteCache[layer] = byLayer
	end
	local k = `{palette}|{white}`
	local c = byLayer[k]
	if not c then
		c = colorSeq(FeedbackMath.impactColors(layer.Color, palette, white))
		byLayer[k] = c
	end
	return c
end

local function fire(bank: Bank, slot: number, emit: FxMath.Emit)
	local shot = bank.shots[slot]
	local rig = bank.rigs[slot] -- nil only before Init has built the rigs
	local em = if rig then rig[emit.layer.Name] else nil
	if not shot or not em then
		return
	end
	local layer = emit.layer
	local alpha = shot.alpha
	if layer.Flash then
		-- a white core: the global flash limit first (refused = skipped, never later), its peak x intensity. A touch
		-- asked once for its core and body flash together (R-224): use that answer, never a second ask.
		local ok = shot.flashOk
		if ok == nil then
			ok = FlashGate.tryStart()
		end
		if not ok then
			return
		end
		alpha *= FlashLimit.intensity(ClientSettings.get("ReduceFlashing") == true)
	end
	local shape = shot.shapes[layer.Name]
	local fan = SpikeFxModel.fan(emit.count, #em.emitters)
	place(em, shot, fan, shape, layer)
	-- T-251 slice 2: a touch-only layer keeps its own absolute size (shape.mul) and lifetime (shape.ownLife)
	local mul = if shape and shape.mul then shape.mul else shot.mul
	local p =
		SpikeFxModel.props(layer, { own = shot.own, dist = shot.dist, aligned = shot.aligned, mul = mul })
	local counts = SpikeFxModel.spread(emit.count, fan)
	local colour = paletteSeq(layer, shot.palette, shot.white)
	-- slice 2: a squashed (flat / band) burst is drawn upright; T-250: the layer's own squash (needle sparks) and the
	-- burst aimed along v_out's screen angle. Every emit sets these (the rigs are pooled).
	local look = SpikeFxModel.emitLook(layer, shape, shot.angle, shot.across)
	local squash = numberSeqSigned(look.squash)
	local orientation = if look.upright
		then Enum.ParticleOrientation.FacingCameraWorldUp
		else (Enum.ParticleOrientation :: any)[layer.Orientation]
	local rotation = NumberRange.new(look.rotation[1], look.rotation[2])
	-- T-256 part C item 3: the touch's pass-5 sheet for this layer, else the layer's own (set on every emit: pooled)
	local draw = SpikeFxModel.sheetDraw(layer, shape)
	local id = if draw.key then FX.Textures[draw.key] else nil
	local tex = if type(id) == "string" then id else ""
	local flipbook = (Enum.ParticleFlipbookLayout :: any)[draw.flipbook]
	local mode = (Enum.ParticleFlipbookMode :: any)[draw.mode]
	local speed = layer.Speed or { 0, 0 }
	local spin = layer.RotSpeed or { 0, 0 } -- T-258 slice 3 / R-238: the take-off swirl and the ink spin (pooled: every emit)
	for i, e in em.emitters do
		apply(e, p)
		if alpha < 1 then
			e.Transparency = numberSeq(SpikeFxModel.fade(p.transparency, alpha))
		end
		if shape and shape.life then
			e.Lifetime = NumberRange.new(shape.life)
		elseif shot.life ~= 1 and not (shape and shape.ownLife) then
			e.Lifetime = NumberRange.new(p.lifetimeMin * shot.life, p.lifetime * shot.life)
		end
		e.Color = colour
		e.Squash = squash
		e.Orientation = orientation
		e.Rotation = rotation
		e.RotSpeed = NumberRange.new(spin[1], spin[2])
		e.Texture = tex
		e.FlipbookLayout = flipbook
		e.FlipbookMode = mode
		-- T-258 part C item 1: a Random sheet = one static cell per particle; T-258 slice 1: the touch's look (pooled)
		e.FlipbookStartRandom = draw.random
		e.FlipbookFramerate = if draw.random then STATIC_CELL else ONE_FPS
		e.Speed = NumberRange.new(speed[1], speed[2])
		e.Drag = layer.Drag or 0
		e.LightEmission = layer.LightEmission
		local c = counts[i] or 0
		if c > 0 then
			e:Emit(c)
		end
	end
end

-- Plays `plan` on one of `bank`'s pooled rigs (the impact rigs, or the take-off swirl's) at `pos` (the ball leaving at `vOut`), sizes x `mul`; `view` = a touch's
-- palette / factors (T-188 part A; nil = the spike's own at 1); `flashOk` = the touch's FlashGate answer (R-224; nil =
-- the core asks itself).
local function play(
	bank: Bank,
	plan: { FxMath.Emit },
	pos: Vector3,
	vOut: Vector3?,
	own: boolean,
	mul: number,
	view: SpikeFxModel.TouchView?,
	flashOk: boolean?
)
	local camera = Workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else Vector3.zAxis
	local dist = if camera then (camera.CFrame.Position - pos).Magnitude else 0
	local now = GameClock.localNow()
	local slot, stolen = SpikeFxModel.contact(bank.model, now, plan)
	if stolen then
		clearRig(bank.rigs[slot])
	end
	bank.shots[slot] = {
		pos = pos,
		vOut = vOut,
		own = own,
		dist = dist,
		aligned = FxMath.isAligned(look, vOut),
		angle = if camera then FxMath.screenAngle(camera.CFrame, pos, vOut) else nil, -- T-250 (per viewer, R5: after contact)
		across = if camera then FxMath.screenAcross(camera.CFrame, vOut) else nil, -- T-270 (N13: radial head-on)
		mul = mul,
		palette = if view then view.palette else "Spike",
		white = if view then view.white else true,
		life = if view then view.life else 1,
		alpha = if view then view.alpha else 1,
		flashOk = flashOk,
		shapes = if view then view.shapes else {},
	}
	for _, f in SpikeFxModel.step(bank.model, now) do -- the t = 0 emits on this frame itself
		fire(bank, f.slot, f.emit)
	end
end

-- A spike contact at `pos` sending the ball off at `vOut`; `own` = the local player's spike (the hitter's screen).
-- Returns true when pass 2 played it (or deliberately showed nothing: ImpactEffects off), so the caller skips the puff.
function SpikeFx:Impact(pos: Vector3, vOut: Vector3?, own: boolean): boolean
	if not SpikeFx:Active() then
		return false
	end
	if own then
		local character = Players.LocalPlayer.Character
		if character then
			SpikeFx:EndWindup(character) -- the wind-up is cleared at the contact, not when the pose replicates
		end
	end
	local plan = FxMath.plan("Spike", viewer(own))
	if #plan > 0 then
		play(impacts, plan, pos, vOut, own, FxMath.chargeScale(FxMath.contactCharge(vOut))) -- T-196
	end
	return true
end

-- T-188 part A: one touch from ContactFeedback.Impact (the same fields; typed here: ContactFeedback requires this
-- module). Draws(kind) tells ContactFeedback to skip the puff for it.
export type TouchImpact = {
	stage: "predict" | "echo" | "remote",
	kind: string,
	pos: Vector3,
	vOut: Vector3?,
	tier: FeedbackMath.ImpactTier,
	layers: FeedbackMath.Layers,
	marker: number?,
	scale: number,
	path: Trajectory.Trajectory?, -- T-271 item 2: the launched path (ContactFeedback.Impact.path)
}

-- Does the live Impact view draw a touch of this kind (instead of ContactFeedback's puff)? Once the pass-2 sheets are
-- uploaded, with ImpactEffects on, every kind with impact rows; a toss, or ImpactEffects off, keeps the puff path.
function SpikeFx:Draws(kind: string): boolean
	return SpikeFx:Active()
		and ClientSettings.get("ImpactEffects") == true
		and FeedbackMath.impactKnown(FeedbackMath.impactKind(kind))
end

-- Our own body's flash `f` (SpikeFxModel.ownFlash) on `character`. The FlashGate ask is the touch's (R-224: one ask
-- for the core and this flash; SpikeFx:Touch passes only a granted flash here).
local function ownFlash(f: SpikeFxModel.OwnFlash, character: Model)
	flashAt, flashPending, flashFrames, rimFrames = nil, true, f.frames, f.rimFrames
	flash.Adornee = character
	flash.FillTransparency = f.fill
	flash.OutlineTransparency = if rimFrames > 0 then f.outline else 1
	-- On now; it draws on the next frame that renders. The echo's handler may run before or after this frame's
	-- RenderStepped, so the timer starts at the first stepFlash after this (flashPending), not here (R-224).
	flash.Enabled = true
end

local function endFlash()
	flashAt, flashPending = nil, false
	flash.Enabled = false
	flash.FillTransparency = 1 -- idle: FillTransparency 1 (GAMEFEEL_IMPACT_VFX §4)
	flash.OutlineTransparency = 1
	flash.Adornee = nil
end

-- Every frame: the own flash for its frames, the rim for its own (SpikeFxModel.flashShown), then off.
local function stepFlash()
	local now = GameClock.localNow()
	local at = SpikeFxModel.flashStart(flashPending, flashAt, now)
	flashAt, flashPending = at, false
	if at == nil then
		return
	end
	local elapsed = now - at
	if not SpikeFxModel.flashShown(elapsed, flashFrames) then
		endFlash()
	elseif not SpikeFxModel.flashShown(elapsed, rimFrames) then
		flash.OutlineTransparency = 1
	end
end

-- T-271 item 2: route one published touch (FxKitOpts.route) and play Looks/Spike on the kit when it says so
-- (SpikeFxModel.lookTouch). Returns whether today's rows draw this touch (true for every other kind, a culled tier, a
-- fallen-back play, or the echo of a predict that fell back). R-254: our body flash on a Look-drawn own spike rides
-- the kit's one FlashGate answer, in the play frame; a skipped echo never asks again (same-frame rim upgrade only).
local function spikeLook(imp: TouchImpact, own: boolean): boolean
	local character = Players.LocalPlayer.Character
	local vOut = imp.vOut
	local out = SpikeFxModel.lookTouch(lookState, {
		kind = imp.kind,
		stage = imp.stage,
		tier = imp.tier,
		layers = imp.layers,
		aimed = vOut ~= nil and vOut.Magnitude >= 1e-3,
		body = own and character ~= nil and ClientSettings.get("ImpactEffects") == true,
		flashOn = ClientSettings.get("FlashEffects") == true,
		reduced = ClientSettings.get("ReduceFlashing") == true,
		flashPending = flashPending,
	}, {
		now = GameClock.localNow(),
		timeout = Config.Ball.PredictionTimeout,
		play = function(): boolean
			fellBack = false
			FxKitHost.get().play(SpikeLook :: any, {
				contact = imp.pos,
				velocity = vOut :: Vector3,
				pathAt = FxKitOpts.pathAt(imp.path),
				own = own,
				kind = "Spike",
				grade = imp.tier.tier,
			})
			return not fellBack
		end,
		take = FxKitHost.takeFlashAnswer,
		ask = function(): boolean
			return FlashGate.tryStart()
		end,
	})
	local f = out.body
	if f and character then
		ownFlash(f, character)
	end
	return out.rows
end

-- T-188 part A: a touch's view (SpikeFxModel.touchView) on a pooled rig, and our own body's flash on its echo.
function SpikeFx:Touch(imp: TouchImpact)
	if not SpikeFx:Active() then
		return
	end
	local own = imp.stage ~= "remote"
	if own and (imp.kind == "Spike" or imp.kind == "JumpServe") then
		local character = Players.LocalPlayer.Character
		if character then
			SpikeFx:EndWindup(character) -- the wind-up is cleared at the contact, not when the pose replicates
		end
	end
	-- T-271 item 2: a spike plays Looks/Spike once (FxKitOpts.route); the rows below only when it falls back / for others
	local rows = spikeLook(imp, own)
	if not rows then
		return -- the Look drew it (R-254: its body flash too, on the kit's one answer; never a second ask here)
	end
	local charge = if imp.tier.kind == "Spike" then FxMath.contactCharge(imp.vOut) else nil
	local view =
		SpikeFxModel.touchView(imp.stage, imp.tier, imp.layers, imp.marker, imp.scale, charge, viewer(own))
	local character = Players.LocalPlayer.Character
	local f = if own
			and character
			and ClientSettings.get("ImpactEffects") == true
		then SpikeFxModel.ownFlash(
			imp.stage,
			imp.tier,
			imp.layers,
			ClientSettings.get("ReduceFlashing") == true
		)
		else nil
	-- R-224: one FlashGate ask per touch for its white core and our body flash together (refused = neither, never later)
	local lit = SpikeFxModel.wantsFlash(view, f) and FlashGate.tryStart()
	if view then
		play(impacts, view.plan, imp.pos, imp.vOut, own, view.mul, view, lit)
	end
	if f and character and lit then
		ownFlash(f, character)
	end
end

-- T-196: the Stillpoint release burst: the ball at `pos` leaves the freeze at `vOut` toward the picked cell.
function SpikeFx:ReleaseBurst(pos: Vector3, vOut: Vector3?, own: boolean)
	if not SpikeFx:Active() then
		return
	end
	local plan = FxMath.releasePlan(viewer(own))
	if #plan > 0 then
		play(impacts, plan, pos, vOut, own, FxMath.releaseScale())
	end
end

-- T-258 part C slice 3 (item 5): a jump's take-off swirl, flat on the floor under `root` (the jumper's root on its
-- take-off edge: BodyAnimator's startTakeoff, once per jump), `own` = our own jump (others see x0.6), on the take-off
-- rigs. No v_out: the ring lies on the floor and spins on its own (RotSpeed).
function SpikeFx:Takeoff(root: Vector3, own: boolean)
	if not SpikeFx:Active() then
		return
	end
	local view = SpikeFxModel.takeoffView(viewer(own))
	if view then
		play(takeoffs, view.plan, root, nil, own, view.mul, view)
	end
end

-- The local hold, straight from CharacterController (the attributes reach the server a round trip later). Set in
-- Start: CharacterController requires (via ActionController) BallRenderer, which requires this module.
local ownNetPose: (() -> (string, number))? = nil

-- Is this character's hold SpikeCharge, and at what charge (BodyAnimator's netPose source, the same rule).
local function windupCharge(character: Model, own: boolean): (boolean, number)
	local get = ownNetPose
	if own and get then
		local p, c = get()
		return p == "SpikeCharge", c
	end
	local p, c =
		PoseMath.validNetPose(character:GetAttribute("NetPose"), character:GetAttribute("NetPoseCharge"))
	return p == "SpikeCharge", c
end

local windupKeys: { [Model]: boolean } = {}

local function windupRig(slot: number): Rig
	return windupRigs[slot]
end

local function emitWindupCore(rig: Rig, own: boolean, charge: number)
	local core = rig.ChargeCore
	if core then
		local p = SpikeFxModel.props(core.layer, { own = own, charge = charge, aligned = false })
		apply(core.emitters[1], p)
		core.emitters[1]:Emit(core.layer.Count)
	end
end

local function writeWindupSize(rig: Rig, own: boolean, charge: number)
	local lines = rig.ChargeLines
	if lines then
		apply(
			lines.emitters[1],
			SpikeFxModel.props(lines.layer, { own = own, charge = charge, aligned = false })
		)
	end
end

-- Clears one character's wind-up at once (the own contact).
function SpikeFx:EndWindup(character: Model)
	local action, slot = SpikeFxModel.windup(model, character, false, false, GameClock.localNow())
	if action == "clear" and slot then
		clearRig(windupRig(slot))
	end
end

local function windups(now: number)
	local v = viewer(false)
	local shows = #FxMath.windupLayers(v) > 0
	table.clear(windupKeys)
	local localCharacter = Players.LocalPlayer.Character
	local bots = Workspace:FindFirstChild("NetBots")
	local characters: { Model } = {}
	for _, player in Players:GetPlayers() do
		local c = player.Character
		if c then
			table.insert(characters, c)
		end
	end
	if bots then
		for _, c in bots:GetChildren() do
			if c:IsA("Model") then
				table.insert(characters, c)
			end
		end
	end
	for _, character in characters do
		local hand = character:FindFirstChild(HAND) :: BasePart?
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local alive = hand ~= nil and humanoid ~= nil and humanoid.Health > 0
		if alive then
			windupKeys[character] = true
		end
		local own = character == localCharacter
		local charging, charge = windupCharge(character, own)
		local action, slot = SpikeFxModel.windup(model, character, shows and alive and charging, own, now)
		if slot and hand then
			local rig = windupRig(slot)
			if action == "clear" then
				clearRig(rig)
			else
				for _, em in rig do
					em.attachment.WorldPosition = hand.Position
				end
				if action == "start" then
					writeWindupSize(rig, own, charge)
					local lines = rig.ChargeLines
					if lines and FxMath.shows(lines.layer, viewer(own)) then
						lines.emitters[1].Enabled = true
					end
					emitWindupCore(rig, own, charge)
				elseif action == "core" then
					writeWindupSize(rig, own, charge)
					emitWindupCore(rig, own, charge)
				elseif action == "write" then
					writeWindupSize(rig, own, charge)
				end
			end
		elseif action == "clear" and slot then
			clearRig(windupRig(slot))
		end
	end
	for _, slot in SpikeFxModel.sweep(model, windupKeys) do
		clearRig(windupRig(slot))
	end
end

local function render()
	if not SpikeFx:Active() then
		return
	end
	stepFlash()
	local now = GameClock.localNow()
	windups(now)
	for _, bank in { impacts, takeoffs } do
		for _, f in SpikeFxModel.step(bank.model, now) do
			fire(bank, f.slot, f.emit)
		end
	end
end

local function setTrailFade(f: number)
	trailFade = f
	trail.Transparency = if f >= 1 then trailBaseSeq else numberSeq(FxMath.nearFadeKeys(trailAlpha, f))
end

local function clearTrail()
	trail.Enabled = false
	trail:Clear()
	table.clear(trailPoints)
	table.clear(trailStamps)
	if trailFade ~= 1 then
		setTrailFade(1)
	end
	crackle.Enabled = false
	crackle:Clear()
end

-- The trail's width / life / crackle rate from its look (slice 2: heavy after a charge >= Heavy.Power spike).
local function writeTrail(look: SpikeFxModel.TrailLook)
	local half = look.width / 2
	trailTop.Position = Vector3.new(0, half, 0)
	trailBottom.Position = Vector3.new(0, -half, 0)
	trail.Lifetime = look.life
	crackle.Rate = look.crackle
end

-- BallRenderer, every drawn frame: the drawn ball, its path's identity + kind, and where it is drawn.
function SpikeFx:BallFrame(ball: BasePart, track: any, kind: string?, pos: Vector3)
	if not SpikeFx:Active() then
		return
	end
	local now = GameClock.localNow()
	if ball ~= trailBall then
		trailBall = ball
		trailTop.Parent = ball
		trailBottom.Parent = ball
		crackleAt.Parent = ball
	end
	local relook = false
	if track ~= lastTrack then
		lastTrack = track
		if SpikeFxModel.path(model, kind == "Spike", now) then
			clearTrail()
		end
		-- slice 2: the look from this path's launch velocity (a spike's echo re-reads the server's)
		local traj = if kind == "Spike" and type(track) == "table" then track.traj else nil
		local v0 = if type(traj) == "table" then traj.v0 else nil
		local look = SpikeFxModel.trailLook(if typeof(v0) == "Vector3" then FxMath.contactCharge(v0) else nil)
		relook = look.heavy ~= trailLook.heavy
		trailLook = look
	end
	local speed = 0
	local lp, la = lastBallPos, lastBallAt
	if lp and la and now > la then
		speed = (pos - lp).Magnitude / (now - la)
	end
	lastBallPos, lastBallAt = pos, now
	-- T-271 item 2: the Look's ribbon replaces the plain trail while the Look draws the latest spike
	local on = ClientSettings.get("ImpactEffects") == true
		and not lookState.trail
		and SpikeFxModel.trailOn(model, now, speed)
	if on and (not trail.Enabled or relook) then
		writeTrail(trailLook)
	end
	trail.Enabled = on
	crackle.Enabled = on and trailLook.crackle > 0
	-- R-253: fade by the camera's distance to the trail's nearest live segment (not the ball's: the segments by the lens
	-- outlive the ball's pass by Lifetime). Cleared when the trail is off.
	if not on then
		if #trailStamps > 0 or trailFade ~= 1 then
			table.clear(trailPoints)
			table.clear(trailStamps)
			setTrailFade(1)
		end
		return
	end
	FxMath.trailKeep(trailPoints, trailStamps, pos, now, trail.Lifetime)
	local camera = Workspace.CurrentCamera
	if camera then
		local f = FxMath.trailNearFade(
			trailPoints,
			camera.CFrame.Position,
			Tune.get("Anim.Fx.NearFade.Near"),
			Tune.get("Anim.Fx.NearFade.Span")
		)
		if FxMath.nearFadeDue(trailFade, f, FX.NearFade.Step) then
			setTrailFade(f)
		end
	end
end

-- Practice reset, death, rally end, the replay opening: every rig, every wind-up and the trail go now (L6).
function SpikeFx:ClearAll(_reason: string)
	local cleared = SpikeFxModel.clearAll(model)
	for _, slot in cleared.impacts do
		clearRig(impactRigs[slot])
	end
	for _, slot in cleared.windups do
		clearRig(windupRig(slot))
	end
	table.clear(shots)
	for _, slot in SpikeFxModel.clearAll(takeoffs.model).impacts do -- T-258 part C slice 3: the take-off swirls too
		clearRig(takeoffs.rigs[slot])
	end
	table.clear(takeoffs.shots)
	lastTrack, lastBallPos, lastBallAt = nil, nil, nil
	trailLook = SpikeFxModel.trailLook(nil)
	FxKitHost.get().stop() -- T-271 item 2: the Look's plays go too
	lookState.pending, lookState.trail = nil, false
	if flash and (flashAt ~= nil or flashPending) then
		endFlash()
	end
	if trail then
		clearTrail()
	end
end

function SpikeFx:Init()
	folder = Instance.new("Folder")
	folder.Name = "NetSpikeFx"
	folder.Parent = Workspace
	local impactLayers: { Layer } = {}
	local windupLayers: { Layer } = {}
	for _, layer in FxMath.layers("Spike") do
		table.insert(if layer.EmitAt < 0 then windupLayers else impactLayers, layer)
	end
	for _, layer in FxMath.layers("Touch") do -- T-251 slice 2: glints / puffs / dust / linger on the same rigs
		table.insert(impactLayers, layer)
	end
	for i = 1, Config.Anim.Fx.Spike.Pool do
		impactRigs[i] = makeRig(`NetSpikeFx{i}`, impactLayers)
	end
	for i = 1, Config.Anim.Fx.Spike.WindupPool do
		windupRigs[i] = makeRig(`NetSpikeWindup{i}`, windupLayers)
	end
	-- T-258 part C slice 3: the take-off swirl's rigs (one floor-ring emitter each)
	local ring = FxMath.layer("Spike", FX.Takeoff.Layer) :: Layer
	for i = 1, FX.Takeoff.Pool do
		takeoffs.rigs[i] = makeRig(`NetTakeoffFx{i}`, { ring })
	end

	trailTop = Instance.new("Attachment")
	trailTop.Name = "NetTrailTop"
	trailBottom = Instance.new("Attachment")
	trailBottom.Name = "NetTrailBottom"
	trail = Instance.new("Trail")
	trail.Name = "NetSpikeTrail"
	trail.Attachment0 = trailTop
	trail.Attachment1 = trailBottom
	trail.Enabled = false
	trail.FaceCamera = true
	trail.LightEmission = FX.Trail.LightEmission
	trail.Lifetime = FX.Trail.Life
	trail.WidthScale = NumberSequence.new(1, 0)
	-- T-256 part C item 3: the pass-5 strip on the trail once uploaded (else the plain trail, as before)
	local trailId = FX.Textures[FX.Sheets.Trail]
	if type(trailId) == "string" and trailId ~= "" then
		trail.Texture = trailId
		trail.TextureMode = (Enum.TextureMode :: any)[FX.Sheets.TrailMode]
	end
	local colours, transparency = {}, {}
	for _, k in FX.Trail.Color do
		table.insert(colours, ColorSequenceKeypoint.new(k[1], Color3.fromRGB(k[2], k[3], k[4])))
		table.insert(transparency, NumberSequenceKeypoint.new(k[1], k[5]))
		table.insert(trailAlpha, { k[1], k[5] })
	end
	trail.Color = ColorSequence.new(colours)
	trailBaseSeq = NumberSequence.new(transparency)
	trail.Transparency = trailBaseSeq
	trail.Parent = folder

	-- slice 2: the heavy trail's crackle: the spark streak, in the spike's colours (never yellow), off the drawn ball
	local heavy = FX.Trail.Heavy
	local sparks = FxMath.layer("Spike", "Sparks") :: Layer
	crackleAt = Instance.new("Attachment")
	crackleAt.Name = "NetTrailCrackle"
	crackle = Instance.new("ParticleEmitter")
	crackle.Name = "NetSpikeCrackle"
	crackle.Texture = texture(sparks)
	crackle.Enabled = false
	crackle.Rate = 0
	crackle.Color = colorSeq(sparks.Color)
	crackle.Transparency = numberSeq(sparks.Transparency)
	crackle.Size = NumberSequence.new(heavy.CrackleSize, 0)
	crackle.LightEmission = sparks.LightEmission
	crackle.Lifetime = NumberRange.new(heavy.CrackleLife)
	crackle.Speed = NumberRange.new(heavy.CrackleSpeed)
	crackle.SpreadAngle = Vector2.new(180, 180)
	crackle.Orientation = Enum.ParticleOrientation.VelocityParallel
	crackle.Parent = crackleAt

	flash = Instance.new("Highlight") -- T-188 part A: our own body's flash; idle = disabled, FillTransparency 1
	flash.Name = "NetOwnFlash"
	flash.Enabled = false
	flash.FillColor = Color3.new(1, 1, 1)
	flash.OutlineColor = Color3.new(1, 1, 1)
	flash.FillTransparency = 1
	flash.OutlineTransparency = 1
	flash.DepthMode = Enum.HighlightDepthMode.Occluded
	flash.Parent = folder

	local ok, settingsService = pcall(function()
		return UserSettings():GetService("UserGameSettings")
	end)
	gameSettings = if ok then settingsService else nil

	-- T-271 item 2 (README §5): the game's numbers into the Look, its fallback = these rows, two plays prewarmed
	SpikeLook.N = FX.Looks.Spike
	FxKitHost.setFallback("SpikeRows", function()
		fellBack = true -- SpikeFx:Touch plays the rows for this touch (spikeLook returns true)
	end)
	FxKitHost.get().prewarm(SpikeLook :: any, FX.Kit.Prewarm)
end

function SpikeFx:Start()
	local CharacterController = require(script.Parent.CharacterController) :: any
	ownNetPose = function(): (string, number)
		return CharacterController:GetNetPose()
	end
	RunService.RenderStepped:Connect(PerfProbe.wrap("SpikeFx.render", render))
	ClientSettings.Changed:Connect(function(key: string, value: any)
		if key == "ImpactEffects" and value ~= true then
			SpikeFx:ClearAll("setting")
		end
	end)
end

return SpikeFx
