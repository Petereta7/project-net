--!strict
-- T-271 (A-283, Coder C): the one place the game makes its FxKit (docs/art/vfx/fxkit/README.md §5). FxKit.luau is the
-- reference kit byte for byte (the lab runs the same bytes); every game-only job is an `opts` field here, never an
-- edit to the kit:
--   textures      Config.Anim.Fx.Kit.Textures (a Look's texture key -> uploaded id; "" = not uploaded: layer skipped)
--   viewer        ClientSettings ImpactEffects / FlashEffects / ReduceFlashing / ReduceMotion (T-257) + quality <=
--                 Config.Anim.Fx.LowQuality (FxKitOpts.viewer)
--   flashGate     FlashGate.tryStart (asked once per play by the kit), wrapped by FxKitOpts.answerGate so the host
--                 records the kit's answer (R-254: FxKitHost.takeFlashAnswer; our body flash rides that one answer)
--   onFallback    the Look's named fallback (`look.fallback.name`), registered by whoever owns those rows
--                 (FxKitHost.setFallback; item 2 registers "SpikeRows" = today's spike rows)
--   deterministic Config.Anim.Fx.Deterministic; watchWorkspace / record = RunService:IsStudio()
-- The kit is made on the first get() (its holder Part goes into Workspace then) and stepped on PreRender through
-- PerfProbe.wrap (README §2's "or call kit.step() from your own render step"; kit.connect has no probe).
-- Cosmetic, client only: no remotes, no sim input; the default hash can't move.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local FxKitOpts = require(ReplicatedStorage.Shared.FxKitOpts)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local SpikeFxModel = require(ReplicatedStorage.Shared.SpikeFxModel)
local ClientSettings = require(script.Parent.Parent.ClientSettings)
local FlashGate = require(script.Parent.Parent.FlashGate)
local FxKit = require(script.Parent.FxKit)

local FX = Config.Anim.Fx :: any

local FxKitHost = {}

type Fallback = (look: FxKit.Look, args: FxKit.PlayArgs, reason: string) -> ()

local kit: FxKit.Kit? = nil
local fallbacks: { [string]: Fallback } = {}
local flashGate, takeFlashAnswer = FxKitOpts.answerGate(function(): boolean
	return FlashGate.tryStart()
end)
local gameSettings: any = nil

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

local function viewer(_own: boolean): FxKit.ViewerIn
	return FxKitOpts.viewer({
		impact = ClientSettings.get("ImpactEffects"),
		flash = ClientSettings.get("FlashEffects"),
		reduceFlashing = ClientSettings.get("ReduceFlashing"),
		reduceMotion = ClientSettings.get("ReduceMotion"),
	}, quality(), FX.LowQuality)
end

local function onFallback(look: FxKit.Look, args: FxKit.PlayArgs, reason: string)
	local fb = look.fallback
	local name = if fb then fb.name else nil
	local play = if type(name) == "string" then fallbacks[name] else nil
	if play then
		play(look, args, reason)
	end
end

-- The game's kit (made and stepped on the first call).
function FxKitHost.get(): FxKit.Kit
	local made = kit
	if made then
		return made
	end
	local studio = RunService:IsStudio()
	local k = FxKit.new({
		textures = FxKitOpts.textures(FX.Kit.Textures),
		viewer = viewer,
		flashGate = flashGate,
		onFallback = onFallback,
		deterministic = FX.Deterministic == true,
		watchWorkspace = studio,
		record = studio,
	})
	RunService.PreRender:Connect(PerfProbe.wrap("FxKit.step", k.step)) -- not kit.connect: probed per frame
	kit = k
	return k
end

-- R-254: the kit's FlashGate answer recorded since the last call (cleared): true / false = the kit asked and got that
-- answer for its play; nil = it did not ask (flash off, Reduce flashing on, impact-off or a fallback).
function FxKitHost.takeFlashAnswer(): boolean?
	return takeFlashAnswer()
end

-- The rows a Look's `fallback.name` plays under Reduce Motion / low quality (nil = nothing).
function FxKitHost.setFallback(name: string, play: Fallback?)
	if play then
		fallbacks[name] = play
	else
		fallbacks[name] = nil
	end
end

return FxKitHost
