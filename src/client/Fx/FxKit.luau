--!strict
-- FxKit (T-271 item 1, Coder C): the game-owned VFX runtime every Look runs on (docs/art/vfx/SKILL_V23_PLAN.md). The
-- pure half (pools, the property bag reset, the effect clock, beats, the deterministic switch, the recorder) is
-- shared/FxKitCore (Lune rows: tests/FxKit.spec.luau); this file is its Host on the real engine plus the frame loop.
--
--     local FxKit = require(<client>.Fx.FxKit)
--     local effect, mode = FxKit.play(require(<client>.Fx.Looks.Spike), ctx) -- mode "look" | "fallback" | "none"
--     if mode == "fallback" then <today's rows> end
--     FxKit.freeze(e) / FxKit.freeze(nil)   -- FxStage `step { e }` (item 3)
--     FxKit.snapshot()                      -- the recorder's dump (FxStage `snapshot`, item 3)
--
-- Gates: ClientSettings ImpactEffects off = "none"; Reduce Motion (ClientSettings ReduceMotion, T-257) or
-- SavedQualityLevel <= Config.Anim.Fx.LowQuality = "fallback" (the caller plays the Look's named fallback); a Look's
-- flash asks FlashGate.tryStart once per effect (kit.flash). Deterministic switch: Config.Anim.Fx.Deterministic or
-- Workspace NetFxDeterministic (read once per effect; Workspace NetFxDeterministicAck mirrors it).
-- Pooled: an instance is made the first time a Look needs one more of its class and reused after; the frame loop is
-- connected only while an effect is live. Cosmetic, client only: no remotes, no sim input; the default hash doesn't move.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local FxKitCore = require(ReplicatedStorage.Shared.FxKitCore)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local SpikeFxModel = require(ReplicatedStorage.Shared.SpikeFxModel)
local ClientSettings = require(script.Parent.Parent.ClientSettings)
local FlashGate = require(script.Parent.Parent.FlashGate)

local FX = Config.Anim.Fx :: any

local FxKit = {}

local folder: Folder? = nil
local rng = Random.new()
local gameSettings: any = nil
local stepConn: RBXScriptConnection? = nil

local function home(className: string): Instance
	if className == "Attachment" then
		return Workspace.Terrain -- world-space attachments
	end
	local f = folder
	if f == nil or f.Parent == nil then
		local made = Instance.new("Folder")
		made.Name = "NetFxKit"
		made.Parent = Workspace
		folder = made
		f = made
	end
	return f :: Folder
end

local function deterministic(): boolean
	local on = FX.Deterministic == true or Workspace:GetAttribute("NetFxDeterministic") == true
	Workspace:SetAttribute("NetFxDeterministicAck", if on then true else nil)
	return on
end

local function encode(v: any): any
	local t = typeof(v)
	if t == "number" or t == "string" or t == "boolean" then
		return v
	elseif t == "Vector3" then
		return { v.X, v.Y, v.Z }
	elseif t == "Vector2" then
		return { v.X, v.Y }
	elseif t == "Color3" then
		return { v.R, v.G, v.B }
	elseif t == "NumberRange" then
		return { v.Min, v.Max }
	elseif t == "CFrame" then
		return { v:GetComponents() }
	elseif t == "NumberSequence" then
		local out = {}
		for _, k in v.Keypoints do
			table.insert(out, { k.Time, k.Value, k.Envelope })
		end
		return out
	elseif t == "ColorSequence" then
		local out = {}
		for _, k in v.Keypoints do
			table.insert(out, { k.Time, k.Value.R, k.Value.G, k.Value.B })
		end
		return out
	elseif t == "Instance" then
		return v.Name
	end
	return tostring(v)
end

local function describe(inst: any, className: string): any
	if className == "Attachment" then
		local cf = inst.WorldCFrame
		return { pos = encode(cf.Position), axis = encode(cf.XVector), up = encode(cf.YVector) }
	elseif className == "Part" then
		return { pos = encode(inst.Position), size = encode(inst.Size), look = encode(inst.CFrame.LookVector) }
	elseif className == "Beam" then
		local a0, a1 = inst.Attachment0, inst.Attachment1
		return {
			from = if a0 then encode(a0.WorldPosition) else nil,
			to = if a1 then encode(a1.WorldPosition) else nil,
		}
	end
	return nil
end

local pristines: { [string]: Instance } = {}

local host: FxKitCore.Host = {
	create = function(className: string): any
		local inst = Instance.new(className :: any) -- parked by the core (FxKitCore.PARK, tracked)
		inst.Parent = home(className)
		return inst
	end,
	pristine = function(className: string): any
		local p: Instance? = pristines[className]
		if p ~= nil then
			return p
		end
		local made = Instance.new(className :: any)
		pristines[className] = made
		return made
	end,
	home = home,
	emit = function(inst: any, count: number)
		inst:Emit(count)
	end,
	clear = function(inst: any, className: string)
		if className == "ParticleEmitter" or className == "Trail" then
			inst:Clear()
		end
	end,
	range = function(min: number, max: number): any
		return NumberRange.new(math.min(min, max), math.max(min, max))
	end,
	zero2 = function(): any
		return Vector2.zero
	end,
	random = function(): number
		return rng:NextNumber()
	end,
	tex = function(key: string): string?
		local id = (FX.Textures :: any)[key]
		return if type(id) == "string" then id else nil
	end,
	flashOk = function(): boolean
		return FlashGate.tryStart()
	end,
	deterministic = deterministic,
	encode = encode,
	describe = describe,
}

local rt = FxKitCore.new(host, FX.Kit.MaxLife)

local function quality(): number
	if gameSettings == nil then
		local ok, s = pcall(function()
			return UserSettings():GetService("UserGameSettings")
		end)
		gameSettings = if ok then s else false
	end
	local level = nil
	if gameSettings then
		local ok, v = pcall(function()
			return gameSettings.SavedQualityLevel.Value
		end)
		level = if ok and type(v) == "number" then v else nil
	end
	return SpikeFxModel.quality(level)
end

local function stepFrame()
	FxKitCore.stepAll(rt, GameClock.localNow())
	if #rt.live == 0 and stepConn then
		stepConn:Disconnect()
		stepConn = nil
	end
end

-- Which path this viewer takes for a Look right now ("look" | "fallback" | "none").
function FxKit.mode(): string
	return FxKitCore.mode(
		ClientSettings.get("ImpactEffects") == true,
		quality(),
		ClientSettings.get("ReduceMotion") == true,
		FX.LowQuality
	)
end

-- Play `look` (a Looks/<Name> module) with `ctx` from now (the contact). Returns the effect when the Look plays, and
-- the mode; "fallback" / "none" play nothing here.
function FxKit.play(look: any, ctx: any): (FxKitCore.Effect?, string)
	local mode = FxKit.mode()
	if mode ~= "look" then
		return nil, mode
	end
	local effect = FxKitCore.play(rt, look, ctx, GameClock.localNow())
	FxKitCore.step(rt, effect, GameClock.localNow()) -- the contact frame draws (beats at e = 0)
	if stepConn == nil and #rt.live > 0 then
		stepConn = RunService.RenderStepped:Connect(PerfProbe.wrap("FxKit.step", stepFrame))
	end
	return effect, mode
end

function FxKit.stop(effect: FxKitCore.Effect)
	FxKitCore.stop(rt, effect)
end

-- Practice reset, death, rally end, replay: every live effect back to the pool.
function FxKit.stopAll()
	FxKitCore.stopAll(rt)
end

-- Pin every effect clock at e seconds since its contact (nil = run again from there).
function FxKit.freeze(e: number?)
	FxKitCore.freeze(rt, e, GameClock.localNow())
	if e ~= nil then
		FxKitCore.stepAll(rt, GameClock.localNow())
	end
end

-- The recorder's dump (every live instance with its effective properties; the skill's props.json shape).
function FxKit.snapshot(): any
	return FxKitCore.snapshot(rt)
end

return FxKit
