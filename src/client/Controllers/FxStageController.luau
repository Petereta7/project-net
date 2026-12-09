--!strict
-- FxStageController (T-269, Studio only): the stage that serves a ball and fires any touch at any grade on demand, so
-- lane A's film loop (the vfx-designer skill: shoot.py / stepcap.py + qa.py net) films the REAL game's effects
-- (ContactFeedback.Impact -> SpikeFx, BallRenderer's ball and trail, Config.Anim.Fx) in test spike, repeatably.
--
-- Debug bridge (Studio, or the engine-test attribute; FxStageMath.allowed = DebugGate's rule):
-- ReplicatedStorage.NetDebugClient.FxStage BindableFunction (op, args) -> result. (NetDebugClient, the client bridges'
-- folder, not the server's NetDebug: a client-made instance in ReplicatedStorage is local to this client anyway.)
--   * "touch", { kind, grade?, speed?, from?, aim? }: puts our character on the kind's spot (FxStageMath.plan), serves
--     the incoming ball on the practice ball (BallRenderer:TossPractice, the incoming kind), and at the contact plays our
--     touch through BallRenderer:PracticeTouch with the plan's grade (T-262: both Impact stages, like a match touch).
--     Kinds: Spike / JumpServe (perfect / good / late), FloatServe, Set (perfect / good), Receive / Dig (perfect / good /
--     late), Dive, Block (stuff / soft), Feint. Returns { kind, grade, tier, contact = {x, y, z}, lead }.
--   * "remote", { kind, grade?, view? = "remote" | "teammate", ... }: the same touch drawn as ANOTHER player's
--     (BallRenderer:StageRemoteTouch -> ContactFeedback:StageRemote: the remote Impact stage, FxStageMath.remoteStage).
--     "remote" mirrors the touch onto side B; our character watches from the viewer spot on side A. The first dummy in
--     Workspace.NetDummies (practice opponents on) is moved onto the toucher's spot on this client as the stand-in.
--   * "camera", { preset }: own (the real shoulder camera) / side10 / side30 / side60 / top / floor / floor_noball (T-270:
--     on the ball's path at eye height looking back up it; floor_noball hides the ball) at the last touch's contact.
--   * "sequence", { list?, gap?, remote? }: list = { { kind, grade? }, ... } (default every kind at its default grade,
--     FxStageMath.ORDER), gap s after each contact (default 1.2). Yields until done; returns { contacts = { s from the
--     start, as scheduled }, measured = { s from the start, GameClock } } for qa.py net --touches.
--   * "step", { e? } (T-271 item 3, A-283): kit.setClock(e); kit.step() on the game's FxKit (FxKitHost): every play's
--     effect clock (ctx.clock, seconds since its contact) pinned at e for frame-exact capture; plays started while
--     pinned start there; a pinned clock never ends a play; e = nil runs them on from where they were pinned. e in
--     [0, Config.Anim.Fx.Kit.MaxLife]. Returns { e, frozen, live = plays }. Only FxKit Looks have this clock: today's
--     SpikeFx particle rows and engine-simulated particles keep real time.
--   * "snapshot", { frames? } (A-283, README §4): { format = "net-props/1", source = "kit", fps = 60, frames = {
--     kit.snapshot() decoded at each frame } }, frames default 0 / 6 / 12 / 24 (FxStageMath.snapshotFrames); the clock
--     goes back to what `step` left it at (pinned e, or running).
--   * "reset": removes the practice ball, clears the effects (FxKit's too, its clock unpinned), gives the camera back,
--     puts the stand-in back.
-- Lab park (T-271 item 3): with Workspace NetFxLab = true on the server (Studio / engine test only), BotService and
-- PracticeService refuse every mode that serves a match ball and turn a running one Off (FxStageMath.parkAllows), so
-- the stage is never refused for "match ball live" in the lab.
-- Refusals (R-240, FxStageMath.refusal): touch / remote return { error = "match ball live" } while the match ball's
-- server path is in flight (a bot rally) and { error = "holding the serve ball" } while we hold it; nothing moves then.
-- Nothing is sent to the server through remotes (the practice ball is client-only); place() moves our character, which
-- replicates (the server and other clients see us teleport to the stage spot: don't expect a still character in a
-- 2-client capture); the default hash can't move.
-- Log: "[NET] FxStage <op> ..." per op.
-- R-247: touch / remote also print FxStageMath.netWarning once when the outgoing path (an override's `from` / `aim` /
-- `speed`) is planned into the net / tape / antenna ("[NET] FxStage <kind>: the outgoing path hits the net at (x, y, z)").

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CameraMath = require(ReplicatedStorage.Shared.CameraMath)
local Config = require(ReplicatedStorage.Shared.Config)
local FxStageMath = require(ReplicatedStorage.Shared.FxStageMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local BallRenderer = require(script.Parent.BallRenderer)
local CameraController = require(script.Parent.CameraController)
local SpikeFx = require(script.Parent.SpikeFx)
local FxKitHost = require(script.Parent.Parent.Fx.FxKitHost)

local FxStageController = {}

local VIEW_SPOT = Vector3.new(-20, 0, -10) -- our character's spot while a remote touch plays (side A, off the action)
local STAND_IN_ID = -269 -- the stand-in toucher's id (never a real UserId)
local OWN_PITCH = -8 -- deg: the own camera's pitch at a staged touch

local lastContact: Vector3? = nil
local pinned: number? = nil -- A-283: the e `step` pinned the kit's clock at (nil = running)
local lastOut: Vector3? = nil
local lastPath: Trajectory.Trajectory? = nil -- T-270: the last touch's outgoing path (the floor camera rides it)
local standIn: Model? = nil
local standInHome: CFrame? = nil

local function root(): BasePart?
	local character = Players.LocalPlayer.Character
	local r = character and character:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end

-- Our root's height above the floor (kept when we move: the stage's spots are floor spots).
local function rootHeight(r: BasePart): number
	local character = r.Parent
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid then humanoid.HipHeight + r.Size.Y / 2 else 3
end

local function place(at: CFrame)
	local r = root()
	if r then
		r.AssemblyLinearVelocity = Vector3.zero
		r.CFrame = at + Vector3.new(0, rootHeight(r), 0)
	end
end

local function cameraLook(dir: Vector3)
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient")
	local look = folder and folder:FindFirstChild("CameraLook")
	if look and look:IsA("BindableEvent") then
		look:Fire(CameraMath.yawFromLook(dir), OWN_PITCH)
	end
end

local function findStandIn(): Model?
	local dummies = Workspace:FindFirstChild("NetDummies")
	if dummies then
		for _, m in dummies:GetChildren() do
			if m:IsA("Model") then
				return m
			end
		end
	end
	return nil
end

-- R-240 item 1: why the stage may not serve now (the match ball live / our serve hold), else nil.
local function refused(): string?
	local character = Players.LocalPlayer.Character
	return FxStageMath.refusal({
		ballLive = BallRenderer:IsMatchBallLive(),
		holdingServe = character ~= nil and character:GetAttribute("NetServeHold") == true, -- ActionController's holdingServe
	})
end

-- Serve the plan's incoming ball on the practice ball (game clock) and wait for its contact. Returns (error?, t0): the
-- refusal, or "no practice ball" when the practice ended before the contact; nil = the ball reached the contact.
local function serveIncoming(p: FxStageMath.Plan): (string?, number)
	local why = refused() -- R-240: before GivePracticeBall, so a live match ball is never replaced
	if why then
		return why, 0
	end
	BallRenderer:GivePracticeBall()
	local t0 = GameClock.now()
	BallRenderer:TossPractice(FxStageMath.retime(p.incoming, t0), p.incomingKind)
	if not BallRenderer:IsPractice() then
		return "no practice ball", t0
	end
	task.wait(p.contactT)
	return if BallRenderer:IsPractice() then nil else "no practice ball", t0
end

-- FxStage's Dig: a Receive drawn on the Dig rows (nil = the touch's own impact kind).
local function impactOf(p: FxStageMath.Plan): string?
	return if p.impact ~= p.touch and p.impact ~= "JumpServe" then p.impact else nil
end

local function vec(v: Vector3): { number }
	return { v.X, v.Y, v.Z }
end

type Args = { [string]: any }

local function planOf(args: Args, mirror: boolean): FxStageMath.Plan
	return FxStageMath.plan(args.kind, args.grade, {
		speed = args.speed,
		from = args.from,
		aim = args.aim,
		mirror = mirror,
	})
end

local function touch(args: Args): { [string]: any }
	local p = planOf(args, false)
	local why = refused() -- R-240: refuse before moving our character
	if why then
		return { error = why }
	end
	place(p.stand)
	cameraLook(p.outgoing.v0)
	local err, t0 = serveIncoming(p)
	if err then
		return { error = err }
	end
	BallRenderer:PracticeTouch(FxStageMath.retime(p.outgoing, t0 + p.contactT), p.touch, p.grade, impactOf(p))
	lastContact, lastOut, lastPath = p.outgoing.p0, p.outgoing.v0, p.outgoing
	local netLine = FxStageMath.netWarning(p.kind, p.outgoing) -- R-247 item 3: once per touch
	if netLine then
		print(netLine)
	end
	print(`[NET] FxStage touch {p.kind} {p.grade or "-"} (tier {p.tier or "none"})`)
	return { kind = p.kind, grade = p.grade, tier = p.tier, contact = vec(p.outgoing.p0), lead = p.contactT }
end

local function remote(args: Args): { [string]: any }
	local view = if args.view == "teammate" then "teammate" else "remote"
	local p = planOf(args, view == "remote")
	local why = refused() -- R-240: refuse before moving our character or the stand-in
	if why then
		return { error = why }
	end
	place(CFrame.lookAt(VIEW_SPOT, p.outgoing.p0 * Vector3.new(1, 0, 1)))
	local rig = standIn or findStandIn()
	if rig then
		if standIn == nil then
			standIn, standInHome = rig, rig:GetPivot()
		end
		rig:PivotTo(p.stand + Vector3.new(0, 3, 0)) -- local only: a server rig's CFrame doesn't replicate back
	end
	local err, t0 = serveIncoming(p)
	if err then
		return { error = err }
	end
	local s = FxStageMath.remoteStage(p.kind, p.grade)
	BallRenderer:StageRemoteTouch(
		FxStageMath.retime(p.outgoing, t0 + p.contactT),
		p.touch,
		s,
		view,
		STAND_IN_ID
	)
	lastContact, lastOut, lastPath = p.outgoing.p0, p.outgoing.v0, p.outgoing
	local netLine = FxStageMath.netWarning(p.kind, p.outgoing) -- R-247 item 3: once per touch
	if netLine then
		print(netLine)
	end
	print(
		`[NET] FxStage remote {p.kind} {p.grade or "-"} ({view}, stand-in {if rig then rig.Name else "none"})`
	)
	return { kind = p.kind, grade = p.grade, view = view, contact = vec(p.outgoing.p0), lead = p.contactT }
end

local function camera(args: Args): { [string]: any }
	local preset = if type(args.preset) == "string" then args.preset else "own"
	local contact, out = lastContact, lastOut
	local cf = if contact and out then FxStageMath.cameraCFrame(preset, contact, out, lastPath) else nil
	BallRenderer:SetStageHidden(FxStageMath.hidesBall(preset)) -- T-270 floor_noball
	if cf then
		CameraController:SetExternal(function(cam: Camera, _dt: number)
			cam.CFrame = cf
			cam.Focus = CFrame.new(contact :: Vector3)
		end)
	else
		CameraController:SetExternal(nil) -- own (or no touch yet): the real camera
	end
	print(`[NET] FxStage camera {preset}`)
	return { preset = preset, fixed = cf ~= nil }
end

local function sequence(args: Args): { [string]: any }
	local list: { Args } = {}
	if type(args.list) == "table" then
		list = args.list
	else
		for _, kind in FxStageMath.ORDER do
			table.insert(list, { kind = kind })
		end
	end
	local leads: { number } = {}
	for i, entry in list do
		leads[i] = planOf(entry, false).contactT
	end
	local starts, contacts = FxStageMath.schedule(leads, args.gap)
	local measured: { number } = {}
	local begin = GameClock.now()
	for i, entry in list do
		local wait = starts[i] - (GameClock.now() - begin)
		if wait > 0 then
			task.wait(wait)
		end
		local result = if args.remote == true then remote(entry) else touch(entry)
		if result.error then
			return { error = result.error, at = i, contacts = contacts, measured = measured }
		end
		measured[i] = GameClock.now() - begin
	end
	print(`[NET] FxStage sequence of {#list} done`)
	return { contacts = contacts, measured = measured }
end

-- T-271 item 3 (A-283): pin (or run on) every FxKit play's effect clock (README §4).
local function step(args: Args): { [string]: any }
	local e, err = FxStageMath.stepArg(args.e, (Config.Anim.Fx :: any).Kit.MaxLife)
	if err then
		return { error = err }
	end
	local kit = FxKitHost.get()
	kit.setClock(e)
	kit.step()
	pinned = e
	local live = kit.stats().live
	print(`[NET] FxStage step {if e then string.format("%.4f", e) else "resume"} ({live} live)`)
	return { e = e, frozen = e ~= nil, live = live }
end

-- T-271 item 3 (A-283): the recorder at each frame, the skill's props.json (README §4) for net_props_diff.
local function snapshot(args: Args): { [string]: any }
	local frames, err = FxStageMath.snapshotFrames(args.frames, (Config.Anim.Fx :: any).Kit.MaxLife)
	if err then
		return { error = err }
	end
	local kit = FxKitHost.get()
	local out = { format = "net-props/1", source = "kit", fps = 60, frames = {} :: { any } }
	for _, f in frames :: { number } do
		kit.setClock(f / 60)
		kit.step()
		table.insert(out.frames, HttpService:JSONDecode(kit.snapshot()))
	end
	kit.setClock(pinned) -- back to what `step` left (pinned e, or running on)
	kit.step()
	print(`[NET] FxStage snapshot ({#out.frames} frames)`)
	return out
end

local function reset(): { [string]: any }
	BallRenderer:RemovePracticeBall()
	SpikeFx:ClearAll("stage")
	local kit = FxKitHost.get()
	kit.setClock(nil) -- T-271 item 3: unpinned before the stop, so nothing resumes frozen
	kit.stop()
	pinned = nil
	CameraController:SetExternal(nil)
	BallRenderer:SetStageHidden(false) -- T-270
	local rig, home = standIn, standInHome
	if rig and home and rig.Parent then
		rig:PivotTo(home)
	end
	standIn, standInHome, lastContact, lastOut, lastPath = nil, nil, nil, nil, nil
	print("[NET] FxStage reset")
	return { reset = true }
end

local OPS: { [string]: (Args) -> { [string]: any } } = {
	touch = touch,
	remote = remote,
	camera = camera,
	sequence = sequence,
	step = step,
	snapshot = snapshot,
	reset = function(_args: Args)
		return reset()
	end,
}

function FxStageController:Init() end

function FxStageController:Start()
	if not FxStageMath.allowed(RunService:IsStudio(), Workspace:GetAttribute("NetEngineTest")) then
		return
	end
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
	folder.Name = "NetDebugClient"
	folder.Parent = ReplicatedStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "FxStage"
	fn.OnInvoke = function(op: unknown, args: unknown): { [string]: any }
		local handler = if type(op) == "string" then OPS[op] else nil
		if handler == nil then
			return {
				error = "FxStage(op: touch | remote | camera | sequence | step | snapshot | reset, args)",
			}
		end
		local ok, result = pcall(handler, if type(args) == "table" then args :: Args else {})
		if not ok then
			warn(`[NET] FxStage {op}: {result}`)
			return { error = tostring(result) }
		end
		return result
	end
	fn.Parent = folder
end

return FxStageController
