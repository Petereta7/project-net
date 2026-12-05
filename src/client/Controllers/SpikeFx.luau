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
-- Cosmetic, client only: no remotes, no sim input; the default hash doesn't move.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local FxMath = require(ReplicatedStorage.Shared.FxMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local PoseMath = require(ReplicatedStorage.Shared.PoseMath)
local SpikeFxModel = require(ReplicatedStorage.Shared.SpikeFxModel)
local Tune = require(ReplicatedStorage.Shared.Tune)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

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
local gameSettings: any = nil

local function numberSeq(keys: { FxMath.Key }): NumberSequence
	local points = {}
	for _, k in keys do
		table.insert(points, NumberSequenceKeypoint.new(k[1], math.clamp(k[2], 0, math.huge)))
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

local function texture(layer: Layer): string
	local id = FX.Textures[layer.Texture]
	return if type(id) == "string" then id else ""
end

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
	e.Lifetime = NumberRange.new(layer.Lifetime)
	e.Rotation = NumberRange.new(layer.Rotation[1], layer.Rotation[2])
	local speed = layer.Speed or { 0, 0 }
	e.Speed = NumberRange.new(speed[1], speed[2])
	e.Drag = layer.Drag or 0
	e.SpreadAngle = Vector2.zero
	e.EmissionDirection = Enum.NormalId.Front -- the attachment's look vector (set per contact)
	e.Orientation = (Enum.ParticleOrientation :: any)[layer.Orientation]
	e.LockedToPart = layer.Locked == true
	if layer.Flipbook == "Grid4x4" then
		e.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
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
			for i = 1, layer.Count do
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
	e.Lifetime = NumberRange.new(p.lifetime)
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

-- The impact's per-contact data, kept for the delayed emits of its rig.
type Shot = { pos: Vector3, vOut: Vector3?, own: boolean, dist: number, aligned: boolean, mul: number }
local shots: { [number]: Shot } = {}

local function place(em: Emitter, shot: Shot)
	local layer = em.layer
	local floorY = Court.FLOOR_Y
	local pos = FxMath.anchorPos(layer, shot.pos, shot.vOut, floorY)
	local dir = if layer.Along == "Up"
		then Vector3.yAxis
		else (if shot.vOut and shot.vOut.Magnitude > 1e-6 then shot.vOut.Unit else Vector3.yAxis)
	local up = if math.abs(dir.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
	em.attachment.WorldCFrame = CFrame.lookAt(pos, pos + dir, up)
	if layer.SpreadDeg then
		local dirs = FxMath.sparkDirs(dir, #em.emitters, layer.SpreadDeg[1], layer.SpreadDeg[2])
		for i, e in em.emitters do
			local d = dirs[i]
			local u = if math.abs(d.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
			local child = e.Parent :: Attachment
			child.WorldCFrame = CFrame.lookAt(pos, pos + d, u)
		end
	end
end

local function fire(slot: number, emit: FxMath.Emit)
	local shot = shots[slot]
	local em = impactRigs[slot][emit.layer.Name]
	if not shot or not em then
		return
	end
	place(em, shot)
	local p = SpikeFxModel.props(
		emit.layer,
		{ own = shot.own, dist = shot.dist, aligned = shot.aligned, mul = shot.mul }
	)
	for _, e in em.emitters do
		apply(e, p)
		e:Emit(if #em.emitters > 1 then 1 else emit.count)
	end
end

-- Plays `plan` on a pooled impact rig at `pos` (the ball leaving at `vOut`), sizes x `mul`.
local function play(plan: { FxMath.Emit }, pos: Vector3, vOut: Vector3?, own: boolean, mul: number)
	local camera = Workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else Vector3.zAxis
	local dist = if camera then (camera.CFrame.Position - pos).Magnitude else 0
	local now = GameClock.localNow()
	local slot, stolen = SpikeFxModel.contact(model, now, plan)
	if stolen then
		clearRig(impactRigs[slot])
	end
	shots[slot] =
		{ pos = pos, vOut = vOut, own = own, dist = dist, aligned = FxMath.isAligned(look, vOut), mul = mul }
	for _, f in SpikeFxModel.step(model, now) do -- the t = 0 emits on this frame itself
		fire(f.slot, f.emit)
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
		play(plan, pos, vOut, own, FxMath.chargeScale(FxMath.contactCharge(vOut))) -- T-196
	end
	return true
end

-- T-196: the Stillpoint release burst: the ball at `pos` leaves the freeze at `vOut` toward the picked cell.
function SpikeFx:ReleaseBurst(pos: Vector3, vOut: Vector3?, own: boolean)
	if not SpikeFx:Active() then
		return
	end
	local plan = FxMath.releasePlan(viewer(own))
	if #plan > 0 then
		play(plan, pos, vOut, own, FxMath.releaseScale())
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
	local now = GameClock.localNow()
	windups(now)
	for _, f in SpikeFxModel.step(model, now) do
		fire(f.slot, f.emit)
	end
end

local function clearTrail()
	trail.Enabled = false
	trail:Clear()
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
	end
	if track ~= lastTrack then
		lastTrack = track
		if SpikeFxModel.path(model, kind == "Spike", now) then
			clearTrail()
		end
	end
	local speed = 0
	local lp, la = lastBallPos, lastBallAt
	if lp and la and now > la then
		speed = (pos - lp).Magnitude / (now - la)
	end
	lastBallPos, lastBallAt = pos, now
	local on = ClientSettings.get("ImpactEffects") == true and SpikeFxModel.trailOn(model, now, speed)
	if on and not trail.Enabled then
		local half = Tune.get("Anim.Fx.Trail.Width") / 2
		trailTop.Position = Vector3.new(0, half, 0)
		trailBottom.Position = Vector3.new(0, -half, 0)
		trail.Lifetime = Tune.get("Anim.Fx.Trail.Life")
	end
	trail.Enabled = on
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
	lastTrack, lastBallPos, lastBallAt = nil, nil, nil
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
	for i = 1, Config.Anim.Fx.Spike.Pool do
		impactRigs[i] = makeRig(`NetSpikeFx{i}`, impactLayers)
	end
	for i = 1, Config.Anim.Fx.Spike.WindupPool do
		windupRigs[i] = makeRig(`NetSpikeWindup{i}`, windupLayers)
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
	local colours, transparency = {}, {}
	for _, k in FX.Trail.Color do
		table.insert(colours, ColorSequenceKeypoint.new(k[1], Color3.fromRGB(k[2], k[3], k[4])))
		table.insert(transparency, NumberSequenceKeypoint.new(k[1], k[5]))
	end
	trail.Color = ColorSequence.new(colours)
	trail.Transparency = NumberSequence.new(transparency)
	trail.Parent = folder

	local ok, settingsService = pcall(function()
		return UserSettings():GetService("UserGameSettings")
	end)
	gameSettings = if ok then settingsService else nil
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
