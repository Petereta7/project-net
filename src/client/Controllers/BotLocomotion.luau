--!strict
-- BotLocomotion (T-088): practice bots move with the same locomotion animations as players. Cosmetic, client-only.
--
-- A bot rig (Workspace.NetBots, BotService) has an anchored root moved by CFrame, so:
--   1. its AssemblyLinearVelocity is 0 - this observes it instead, every frame, from the replicated root position
--      (PoseMath.observedVelocity, smoothed over Anim.BotVelocitySmooth; zero after a teleport > Net.MaxRootStep).
--      BodyAnimator reads it through BotLocomotion.velocity (shuffle / run blend / approach / flight / landing).
--   2. no Animate script runs for it - this loads the local player's Animate idle / walk / run / jump / fall
--      animations (the same asset ids; Roblox's default R15 ids when they can't be read) on the bot's Animator and
--      drives them like Animate does (LocomotionMath: idle below 0.75 studs/s, the walk / run blend at speed / 16,
--      jump while rising, fall while descending; airborne from the rig's NetBotAir attribute).
-- Runs on PreAnimation, so the track weights apply this frame; BodyAnimator layers on top on PreSimulation exactly as
-- for remote players (base = the Animator's value this frame). While the world is frozen (Stillpoint) nothing is
-- updated: FreezeController pauses the bot tracks with every player's and restores them by track.
-- A rig that leaves NetBots has its tracks stopped and destroyed.
--
-- T-091 render interpolation: the server sets each bot root's CFrame every Heartbeat, which a client receives as
-- ~30 Hz steps (anchored CFrames are not interpolated by Roblox). On PreRender this records every replicated root
-- CFrame with its receive time (GameClock.localNow, which stands still in a freeze) and writes the root locally to
-- BotInterp.sample(now - Anim.BotRenderDelay): a lerp / slerp between the two samples around that time, a snap on a
-- teleport (> Net.MaxRootStep), a hold when updates stop. Our own writes are told apart from replicated ones by
-- comparing the root's CFrame with the value read back right after our last write. Replicated updates land between
-- Heartbeat and the next frame (Studio probe), so PreRender draws them; PreAnimation repeats the (idempotent) step
-- for frames that have no PreRender. The write is local only (the
-- server owns the root), so touches, blocks and the Stillpoint map still use the server's positions. The velocity
-- above is observed from the interpolated root.
-- R-198: the rig's NetBotAir attribute is recorded on the same timeline (BotInterp.pushFlag: read on PreRender with the
-- root samples) and read back at the drawn time (BotLocomotion.airborne), so BodyAnimator's take-off / landing edges
-- and the Animate jump / fall tracks meet the drawn root instead of arriving ~1/30 s ahead of it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BotInterp = require(ReplicatedStorage.Shared.BotInterp)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local LocomotionMath = require(ReplicatedStorage.Shared.LocomotionMath)
local PoseMath = require(ReplicatedStorage.Shared.PoseMath)
local Tune = require(ReplicatedStorage.Shared.Tune)

local BotLocomotion = {}

local player = Players.LocalPlayer
local FADE = 0.2 -- s: Animate's playAnimation transition time
local TRACKS = { "idle", "walk", "run", "jump", "fall" }
-- Roblox's default R15 Animate ids (fallback only: the local player's Animate values are read first)
local DEFAULT_IDS: { [string]: string } = {
	idle = "rbxassetid://507766666",
	walk = "rbxassetid://507777826",
	run = "rbxassetid://507767714",
	jump = "rbxassetid://507765000",
	fall = "rbxassetid://507767968",
}
-- the Animate script's Animation child per StringValue (idle has Animation1 / Animation2; Animation1 is the main one)
local CHILD_NAMES: { [string]: string } = {
	idle = "Animation1",
	walk = "WalkAnim",
	run = "RunAnim",
	jump = "JumpAnim",
	fall = "FallAnim",
}

type Rig = {
	character: Model,
	root: BasePart,
	humanoid: Humanoid,
	tracks: { [string]: AnimationTrack },
	playing: { [string]: boolean },
	prevPos: Vector3?,
	vel: Vector3,
	source: string, -- "Animate" or "default" (Studio readout)
	interp: BotInterp.Buffer, -- T-091: replicated root samples
	written: CFrame?, -- T-091: the root CFrame as read back after our last local write
	drawnPos: Vector3?, -- T-091: the interpolated root position drawn this frame (the velocity reads it)
	air: BotInterp.FlagBuffer, -- R-198: NetBotAir changes on the drawn timeline
	airNow: boolean?, -- R-198: the flag at the drawn time (set by interpRig)
}

local rigs: { [Model]: Rig } = {}

-- The local player's Animate animation ids (the same set the player moves with), else Roblox's defaults.
local function animationIds(): ({ [string]: string }, string)
	local character = player.Character
	local animate = character and character:FindFirstChild("Animate")
	local ids: { [string]: string } = {}
	local fromAnimate = animate ~= nil
	for _, name in TRACKS do
		local folder = animate and animate:FindFirstChild(name)
		local anim = folder
			and (folder:FindFirstChild(CHILD_NAMES[name]) or folder:FindFirstChildOfClass("Animation"))
		if anim and anim:IsA("Animation") and anim.AnimationId ~= "" then
			ids[name] = anim.AnimationId
		else
			ids[name] = DEFAULT_IDS[name]
			fromAnimate = false
		end
	end
	return ids, if fromAnimate then "Animate" else "default"
end

local function release(rig: Rig)
	for _, track in rig.tracks do
		track:Stop(0)
		track:Destroy()
	end
	rig.tracks = {}
	rig.playing = {}
end

local function setup(character: Model): Rig?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		return nil
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		local a = Instance.new("Animator")
		a.Parent = humanoid
		animator = a
	end
	local ids, source = animationIds()
	local tracks: { [string]: AnimationTrack } = {}
	for _, name in TRACKS do
		local anim = Instance.new("Animation")
		anim.AnimationId = ids[name]
		local ok, track = pcall(function()
			return (animator :: Animator):LoadAnimation(anim)
		end)
		if ok and track then
			track.Looped = name ~= "jump" -- Animate: jump is a one-shot into fall; the rest loop
			tracks[name] = track
		else
			warn(`[NET] BotLocomotion: could not load {name} for {character.Name}: {track}`)
		end
	end
	local rig: Rig = {
		character = character,
		root = root,
		humanoid = humanoid,
		tracks = tracks,
		playing = {},
		prevPos = nil,
		vel = Vector3.zero,
		source = source,
		interp = BotInterp.new(),
		written = nil,
		drawnPos = nil,
		air = BotInterp.newFlags(),
		airNow = nil,
	}
	rigs[character] = rig
	character:SetAttribute("NetBotLocoSource", source) -- Studio readout
	return rig
end

-- Play exactly the named tracks (fading the others out): `nameA` at weight / speed `wA` / `sA`, and `nameB` (if any)
-- at `wB` / `sB`. T-139 suspect 10: plain arguments instead of two tables per bot per frame, and the per-frame
-- AdjustWeight / AdjustSpeed calls are skipped only when they would change nothing (the fade has finished at that
-- weight; the track already plays at that speed). FreezeController's pause (AdjustSpeed 0) is never seen here:
-- step returns before drive while the world is frozen.
local function drive(rig: Rig, nameA: string, wA: number, sA: number, nameB: string?, wB: number, sB: number)
	for name, track in rig.tracks do
		local w, s
		if name == nameA then
			w, s = wA, sA
		elseif name == nameB then
			w, s = wB, sB
		end
		if w then
			if not rig.playing[name] then
				track:Play(FADE, w, s)
				rig.playing[name] = true
			else
				if not LocomotionMath.weightSettled(track.WeightTarget, track.WeightCurrent, w) then
					track:AdjustWeight(w, FADE)
				end
				if track.Speed ~= s then
					track:AdjustSpeed(s)
				end
			end
		elseif rig.playing[name] then
			track:Stop(FADE)
			rig.playing[name] = nil
		end
	end
end

local function heightScale(humanoid: Humanoid): number
	-- Animate's getHeightScale: HipHeight / 2 when the avatar auto-scales, else 1
	if humanoid.AutomaticScalingEnabled then
		return humanoid.HipHeight / 2
	end
	return 1
end

local function stepRig(rig: Rig, dt: number)
	local pos = rig.drawnPos or rig.root.Position
	rig.vel = PoseMath.observedVelocity(
		rig.prevPos,
		pos,
		dt,
		rig.vel,
		Tune.get("Anim.BotVelocitySmooth"),
		Config.Net.MaxRootStep
	)
	rig.prevPos = pos
	local v = rig.vel
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	local airborne = rig.airNow == true -- R-198: the drawn timeline's flag
	local hs = heightScale(rig.humanoid)
	local state = LocomotionMath.state(speed, airborne, v.Y, hs)
	if state == "Idle" then
		drive(rig, "idle", 1, 1, nil, 0, 1)
	elseif state == "Walk" or state == "Run" then
		local ww, rw, wsp, rsp = LocomotionMath.blendValues(speed, hs)
		drive(rig, "walk", ww, wsp, "run", rw, rsp)
	elseif state == "Jump" then
		drive(rig, "jump", 1, 1, nil, 0, 1)
	else
		drive(rig, "fall", 1, 1, nil, 0, 1)
	end
end

-- T-091: record a newly replicated root CFrame and draw the root at the interpolated one.
local function interpRig(rig: Rig, now: number, delay: number)
	local root = rig.root
	local cur = root.CFrame
	if rig.written == nil or cur ~= rig.written then
		BotInterp.push(rig.interp, now, cur, Config.Net.MaxRootStep, math.max(delay, 1 / 30))
	end
	BotInterp.pushFlag(rig.air, rig.interp, now, rig.character:GetAttribute("NetBotAir") == true) -- R-198
	rig.airNow = BotInterp.flagAt(rig.air, now - delay)
	local cf = BotInterp.sample(rig.interp, now - delay)
	if cf then
		root.CFrame = cf
		local back = root.CFrame
		rig.written = back
		rig.drawnPos = back.Position
	end
end

local function render()
	local bots = Workspace:FindFirstChild("NetBots")
	if not bots then
		return
	end
	local now = GameClock.localNow()
	local delay = Tune.get("Anim.BotRenderDelay")
	for _, character in bots:GetChildren() do
		if character:IsA("Model") then
			local rig = rigs[character] or setup(character)
			if rig and rig.root.Parent then
				interpRig(rig, now, delay)
			end
		end
	end
end

local lastStepNow: number? = nil -- R-138: localNow of the last stepped frame
local stepSeen: { [Model]: boolean } = {} -- T-139 suspect 10: the rigs stepped this frame, cleared and reused

local function step(frameDt: number)
	render() -- T-091: again here (idempotent within a frame) for frames without a PreRender (a client not drawing)
	-- T-067: FreezeController paused the tracks; positions don't move, so the observed velocity is kept as is.
	-- R-138: the same while localNow (the interpolation clock) is still stopped after the freeze ends (one one-way
	-- latency): the drawn roots don't move then either, and the velocity is observed over localNow's own dt.
	local now = GameClock.localNow()
	local dt = PoseMath.animTick(GameClock.isFrozen(), now, lastStepNow, frameDt)
	if dt == nil then
		return
	end
	lastStepNow = now
	local bots = Workspace:FindFirstChild("NetBots")
	local seen = stepSeen
	table.clear(seen)
	if bots then
		for _, character in bots:GetChildren() do
			if character:IsA("Model") then
				local rig = rigs[character] or setup(character)
				if rig and rig.root.Parent then
					seen[character] = true
					stepRig(rig, dt)
				end
			end
		end
	end
	for character, rig in rigs do
		if not seen[character] then
			release(rig)
			rigs[character] = nil
		end
	end
end

-- T-088: a bot's observed velocity (nil for anything that is not a tracked bot rig).
function BotLocomotion.velocity(character: Model): Vector3?
	local rig = rigs[character]
	return if rig then rig.vel else nil
end

-- R-198: a bot's airborne flag at its drawn time (nil for anything that is not a tracked bot rig).
function BotLocomotion.airborne(character: Model): boolean?
	local rig = rigs[character]
	return if rig then rig.airNow else nil
end

function BotLocomotion:Init() end

function BotLocomotion:Start()
	RunService.PreRender:Connect(PerfProbe.wrap("BotLocomotion.render", render))
	RunService.PreAnimation:Connect(PerfProbe.wrap("BotLocomotion.step", step))
end

return BotLocomotion
