--!strict
-- StillpointFx (T-194 part 3): the Stillpoint's pass 2 VFX (docs/art/vfx/SPIKE_STILLPOINT_VFX.md, pass2/recipe.json):
--   * the activation at the hitter's torso, once per freeze: the ice core flash (Flash effects), the expanding ripple,
--     the floor ripple and the inward lines; it plays while FreezeController's grey grade tweens in (GrayTween);
--     signalled by the hitter's own prediction at the press (FreezeController:Predict) and by Net.Freeze for everyone
--     (the first one plays: StillpointFxModel.activate);
--   * the pick: a small ice floor ripple on the cell the hitter clicked (StillpointController, at the send);
--   * the release: an outward ripple at the hitter when the clock thaws (only after an activation this freeze);
--   * T-196: the release burst (SpikeFx:ReleaseBurst) at the ball when the drawn ball leaves the hold on the pick's
--     spike (BallRenderer's hold release -> Leave; StillpointFxModel.leave: once per activation).
-- Pooled: every attachment and emitter is made in Init; an effect only moves attachments, sets Size / Transparency /
-- ZOffset / Lifetime and calls :Emit. Bookkeeping: shared/StillpointFxModel (pure, Lune).
-- Gates: ClientSettings ImpactEffects (off = nothing) and FlashEffects (off = no core), SavedQualityLevel (<= LowQuality:
-- core + ripple + the pick only). Until every Stillpoint texture is uploaded (FxMath.texturesReady) nothing here plays
-- (the grey tween is FreezeController's and runs regardless).
-- Cosmetic, client only: no remotes, no sim input; the default hash doesn't move.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local FlashLimit = require(ReplicatedStorage.Shared.FlashLimit)
local FxMath = require(ReplicatedStorage.Shared.FxMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local SpikeFxModel = require(ReplicatedStorage.Shared.SpikeFxModel)
local SpikeFx = require(script.Parent.SpikeFx)
local StillpointFxModel = require(ReplicatedStorage.Shared.StillpointFxModel)
local Types = require(ReplicatedStorage.Shared.Types)
local ClientSettings = require(script.Parent.Parent.ClientSettings)
local FlashGate = require(script.Parent.Parent.FlashGate)

local FX = Config.Anim.Fx :: any
local TORSO = { "UpperTorso", "Torso", "HumanoidRootPart" }

type Layer = FxMath.Layer
type Emitter = { layer: Layer, attachment: Attachment, emitter: ParticleEmitter }

local StillpointFx = {}

local model = StillpointFxModel.new()
local emitters: { [string]: Emitter } = {} -- layer name -> its pooled emitter (the 4 activation layers + SpPick; the
-- release replays SpRipple's)
local hitterPos: Vector3? = nil -- where the activation played (the release ripple goes there)
local hitterOwn = false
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

local function makeEmitter(layer: Layer): Emitter
	local a = Instance.new("Attachment")
	a.Name = `NetStillpointFx{layer.Name}`
	a.Parent = Workspace.Terrain
	local e = Instance.new("ParticleEmitter")
	e.Name = layer.Name
	local id = FX.Textures[layer.Texture]
	e.Texture = if type(id) == "string" then id else ""
	e.Enabled = false
	e.Rate = 0
	e.Color = colorSeq(layer.Color)
	e.Transparency = numberSeq(layer.Transparency)
	e.Size = numberSeq(layer.Size)
	e.LightEmission = layer.LightEmission
	e.LightInfluence = 0
	e.ZOffset = layer.ZOffset
	e.Lifetime = NumberRange.new(layer.Lifetime)
	e.Rotation = NumberRange.new(layer.Rotation[1], layer.Rotation[2])
	local speed = layer.Speed or { 0, 0 }
	e.Speed = NumberRange.new(speed[1], speed[2])
	e.SpreadAngle = Vector2.zero
	e.EmissionDirection = Enum.NormalId.Front -- the attachment's look vector (A-275: FxMath.applyFace per emit)
	e.Orientation = (Enum.ParticleOrientation :: any)[layer.Orientation]
	if layer.Flipbook == "Grid4x4" then
		e.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
		e.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	end
	e.Parent = a
	return { layer = layer, attachment = a, emitter = e }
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

-- Pass 2 plays only once every Stillpoint texture is uploaded.
function StillpointFx:Active(): boolean
	return FxMath.texturesReady("Stillpoint")
end

-- Emits `what`'s layers at `pos` (the torso; floor layers go to the floor below it).
local function play(what: string, pos: Vector3, own: boolean)
	for _, layer in StillpointFxModel.layers(what, viewer(own)) do
		local em = emitters[layer.Name]
		-- T-188 part A: the ice core flash asks the global flash limit first (refused = skipped, never later)
		if em and (not layer.Flash or FlashGate.tryStart()) then
			local at = FxMath.anchorPos(layer, pos, nil, Court.FLOOR_Y)
			-- A-273: the floor ring (Along "Up" + VelocityPerpendicular) points down so its visible face is up
			em.attachment.WorldCFrame = if layer.Along == "Up"
				then CFrame.lookAt(at, at + FxMath.emitDir(layer, nil, false), Vector3.xAxis)
				else CFrame.new(at)
			local p = SpikeFxModel.props(layer, { own = own, aligned = false })
			local e = em.emitter
			-- A-275: SpFloor / the pick ripple draw face-up only with EmissionDirection Back (written on every emit)
			FxMath.applyFace({ e }, layer, Enum.NormalId)
			e.Size = numberSeq(p.size)
			e.Transparency = numberSeq(
				if layer.Flash
					then SpikeFxModel.fade(
						p.transparency,
						FlashLimit.intensity(ClientSettings.get("ReduceFlashing") == true)
					)
					else p.transparency
			)
			e.ZOffset = p.zOffset
			e.Lifetime = NumberRange.new(layer.Lifetime)
			e:Emit(layer.Count)
		end
	end
end

local function torsoOf(character: Instance?): Vector3?
	if not character then
		return nil
	end
	for _, name in TORSO do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part.Position
		end
	end
	return nil
end

-- The activation for the hitter whose character is `character` (own = the local player's Stillpoint).
function StillpointFx:Activate(character: Instance?, own: boolean)
	local pos = torsoOf(character)
	if not pos or not StillpointFx:Active() then
		return
	end
	if StillpointFxModel.activate(model, GameClock.realNow()) then
		hitterPos, hitterOwn = pos, own
		play("Activate", pos, own)
	end
end

-- The hitter's pick (cell centre on the floor), at the send.
function StillpointFx:Pick(cell: Vector3)
	if StillpointFx:Active() then
		play("Pick", Vector3.new(cell.X, Court.FLOOR_Y, cell.Z), true)
	end
end

-- T-196: BallRenderer released the freeze's hold: the drawn ball leaves `pos` on a `kind` path launched at `vOut`
-- (`own` = the local player hit it); `cancelled` = the predicted freeze was cancelled since the hold began.
function StillpointFx:Leave(pos: Vector3, kind: string?, vOut: Vector3, own: boolean, cancelled: boolean)
	if
		StillpointFxModel.leave(model, kind, vOut.Magnitude, cancelled, GameClock.realNow())
		and StillpointFx:Active()
	then
		SpikeFx:ReleaseBurst(pos, vOut, own)
	end
end

-- Practice reset, death, rally end, the replay opening: every emitter goes now (L6).
function StillpointFx:ClearAll(_reason: string)
	StillpointFxModel.clearAll(model)
	hitterPos = nil
	for _, em in emitters do
		em.emitter:Clear()
	end
end

local function characterOf(userId: number): Instance?
	local p = Players:GetPlayerByUserId(userId)
	if p then
		return p.Character
	end
	local bots = Workspace:FindFirstChild("NetBots") -- a bot's rig carries NetBotId = its negative UserId (R-052)
	for _, rig in (if bots then bots:GetChildren() else {}) do
		if rig:GetAttribute("NetBotId") == userId then
			return rig
		end
	end
	return nil
end

function StillpointFx:Init()
	for _, layer in FxMath.layers("Stillpoint") do
		emitters[layer.Name] = makeEmitter(layer)
	end
	local pick = StillpointFxModel.pickLayer()
	emitters[pick.Name] = makeEmitter(pick)
	local ok, settingsService = pcall(function()
		return UserSettings():GetService("UserGameSettings")
	end)
	gameSettings = if ok then settingsService else nil
end

function StillpointFx:Start()
	local localPlayer = Players.LocalPlayer
	Net.Freeze().OnClientEvent:Connect(function(payload: Types.FreezePayload)
		if type(payload) ~= "table" or payload.active ~= true or type(payload.hitterId) ~= "number" then
			return
		end
		StillpointFx:Activate(characterOf(payload.hitterId), payload.hitterId == localPlayer.UserId)
	end)
	GameClock.Changed:Connect(function(frozen: boolean)
		local release = StillpointFxModel.freeze(model, frozen, GameClock.realNow())
		local pos = hitterPos
		if release and pos and StillpointFx:Active() then
			play("Release", pos, hitterOwn)
		end
		if not frozen then
			hitterPos = nil
		end
	end)
	localPlayer.CharacterRemoving:Connect(function()
		if hitterOwn and hitterPos then
			StillpointFx:ClearAll("death") -- our own Stillpoint's effects go with our character
		end
	end)
	ClientSettings.Changed:Connect(function(key: string, value: any)
		if key == "ImpactEffects" and value ~= true then
			StillpointFx:ClearAll("setting")
		end
	end)
end

return StillpointFx
