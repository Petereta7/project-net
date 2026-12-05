--!strict
-- FreezeController (T-067, GDD 3.12b Stillpoint part 1): what every client does while the world is frozen.
--
-- Driven by GameClock.Changed (the replicated NetFreezeClock attribute), so it is in step with every other client system
-- that reads GameClock:
--   freeze   -> a ColorCorrectionEffect "NetFreezeGray" in Lighting (Saturation -1, slight darken); our own root is
--               anchored (client-owned physics) with its linear / angular velocity stored; every character's playing
--               Animator tracks are paused (AdjustSpeed 0, BodyAnimator holds its own last pose on top).
--   unfreeze -> the effect is removed, our root unanchored (always: see onUnfreeze) with its velocities restored (a jump continues the same
--               jump), the tracks resume at their old speeds.
-- Net.Freeze only adds the console line `[NET] Stillpoint freeze by <name> at (x, y, z)` (a bot's rig name; R-052: the
-- unfreeze line is the server's only). Input is dropped by InputController and ActionController while frozen.
--
-- R-038 slice 2 (A-110 §3): the Stillpoint hitter predicts its own freeze. ActionController calls Predict at the press when
-- the local checks pass (FreezePredict.canPredict): GameClock.predictFreeze holds the local clock at the press and
-- fires Changed(true), so the gray, the anchor and the paused tracks above start at the press, not a round trip later.
-- FreezePredict decides the exits: accepted / our Net.Freeze -> keep (the server's attribute takes the clock over);
-- another player's freeze won (their Net.Freeze, or our answer "frozen") -> stay gray for theirs; any other rejection,
-- no answer within Ball.PredictionTimeout, the prediction's until passing, or a reset of our character ->
-- GameClock.cancelPrediction (Changed(false): ungray, unanchor, velocities back). Every activation answer also sets
-- the client's cooldown mirror (readyAt = now + cooldownLeft) for the next press's check.
--
-- R-038 slice 3 (fix 3): every other player's character blends into the place the server holds it at (FreezeBodies)
-- over Stillpoint.BodyBlendTime instead of snapping when the server's anchor replicates (the hitter's anchor is his
-- root at the press, about d x his speed behind where this client drew him). Bots aren't anchored: they stop with game time.
--
-- T-194 part 3: the grey grade tweens in over Anim.Fx.Stillpoint.GrayTween (real time; it was a snap) and back out on the
-- unfreeze (StillpointFxModel gray: a release mid-tween starts from the share shown). The effect stays in Lighting until
-- the tween-out ends. Target: saturation -1 / brightness -0.08 for everyone, -Stillpoint.MapGray for the hitter (here,
-- from the press or from Net.Freeze naming us; StillpointController no longer writes it). A successful prediction also
-- plays the hitter's StillpointFx activation at the press.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameClock = require(ReplicatedStorage.Shared.GameClock)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Config = require(ReplicatedStorage.Shared.Config)
local FreezeBodies = require(ReplicatedStorage.Shared.FreezeBodies)
local FreezePredict = require(ReplicatedStorage.Shared.FreezePredict)
local Net = require(ReplicatedStorage.Shared.Net)
local StillpointFxModel = require(ReplicatedStorage.Shared.StillpointFxModel)
local Types = require(ReplicatedStorage.Shared.Types)
local Tune = require(ReplicatedStorage.Shared.Tune)
local StillpointFx = require(script.Parent.StillpointFx)

local EFFECT_NAME = "NetFreezeGray"

local FreezeController = {}

local player = Players.LocalPlayer

type HeldRoot = { root: BasePart, velocity: Vector3, angular: Vector3 }

local heldRoot: HeldRoot? = nil
-- Our root's velocities on the last frame it was free: the server's Anchored = true can replicate before the freeze
-- attribute, and an anchored part reads zero velocity, so the freeze stores these instead of the current reading.
local lastFree: { root: BasePart?, velocity: Vector3, angular: Vector3 } =
	{ root = nil, velocity = Vector3.zero, angular = Vector3.zero }
local pausedTracks: { [AnimationTrack]: number } = {}
local effect: ColorCorrectionEffect? = nil
local gray = StillpointFxModel.newGray() -- T-194 part 3: the grade's tween in / out
local ownFreeze = false -- T-194 part 3: we are this freeze's hitter (predicted at the press, or named by Net.Freeze)

-- T-194 part 3: the grade at real time `now`; the effect goes once the tween-out is over.
local function writeGray()
	local now = GameClock.realNow()
	local saturation, brightness, needed = StillpointFxModel.grayValues(gray, now)
	local e = effect
	if not needed then
		if e then
			e:Destroy()
			effect = nil
		end
		return
	end
	if not e then
		local made = Instance.new("ColorCorrectionEffect")
		made.Name = EFFECT_NAME
		made.Parent = Lighting
		effect = made
		e = made
	end
	if e then
		e.Saturation = saturation
		e.Brightness = brightness
	end
end

local function ownRoot(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function pauseCharacter(character: Instance?)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if animator then
		for _, track in animator:GetPlayingAnimationTracks() do
			pausedTracks[track] = track.Speed
			track:AdjustSpeed(0)
		end
	end
end

local function pauseTracks()
	for _, p in Players:GetPlayers() do
		pauseCharacter(p.Character)
	end
	-- T-088: practice bots play locomotion tracks too (BotLocomotion)
	local bots = Workspace:FindFirstChild("NetBots")
	for _, rig in if bots then bots:GetChildren() else {} do
		if rig:IsA("Model") then
			pauseCharacter(rig)
		end
	end
end

local function resumeTracks()
	for track, speed in pausedTracks do
		if track.IsPlaying then
			track:AdjustSpeed(speed)
		end
	end
	pausedTracks = {}
end

local function onFreeze()
	StillpointFxModel.grayIn(gray, GameClock.realNow(), ownFreeze or GameClock.isPredicted())
	writeGray()
	local root = ownRoot()
	if root and not heldRoot then
		local fresh = lastFree.root == root
		heldRoot = {
			root = root,
			velocity = if fresh then lastFree.velocity else root.AssemblyLinearVelocity,
			angular = if fresh then lastFree.angular else root.AssemblyAngularVelocity,
		}
		root.Anchored = true
	end
	pauseTracks()
end

local function onUnfreeze()
	ownFreeze = false
	StillpointFxModel.grayOut(gray, GameClock.realNow()) -- T-194 part 3: tweens back (writeGray removes the effect)
	writeGray()
	local h = heldRoot
	heldRoot = nil
	if h and h.root.Parent then
		-- Characters are only ever anchored by a freeze (the server unanchors its side too), so always let go: what
		-- the root read at the freeze may already have been the server's replicated anchor.
		h.root.Anchored = false
		h.root.AssemblyLinearVelocity = h.velocity
		h.root.AssemblyAngularVelocity = h.angular
	end
	resumeTracks()
end

local function onFreezeEvent(payload: Types.FreezePayload)
	if type(payload) ~= "table" or typeof(payload.contactPos) ~= "Vector3" then
		return
	end
	if not payload.active then
		return -- R-052: the server prints the unfreeze line (one line, not two in a Play Solo output)
	end
	local hitter = Players:GetPlayerByUserId(payload.hitterId)
	local name = if hitter then hitter.Name else nil
	if not name then
		-- R-052: a bot hitter's name (its rig in Workspace.NetBots carries NetBotId = its negative UserId)
		local bots = Workspace:FindFirstChild("NetBots")
		for _, rig in (if bots then bots:GetChildren() else {}) do
			if rig:GetAttribute("NetBotId") == payload.hitterId then
				name = rig.Name
			end
		end
	end
	local p = payload.contactPos
	print(
		string.format(
			"[NET] Stillpoint freeze by %s at (%.2f, %.2f, %.2f)",
			name or tostring(payload.hitterId),
			p.X,
			p.Y,
			p.Z
		)
	)
end

-- R-038 slice 3: other players' roots, blended into their held place (FreezeBodies.step, once per frame each).
local bodies = FreezeBodies.new()
-- R-151: an active Net.Freeze arrived and its inactive one hasn't (the attribute can land a frame after it, or before)
local freezeSignal = false
local bodiesSeen: { [BasePart]: boolean } = {} -- T-139 suspect 10: the roots blended this frame, cleared and reused

local function blendBodies()
	local at = GameClock.realNow()
	local blendTime = Config.Techniques.Stillpoint.BodyBlendTime
	local freezeSeen = GameClock.isFrozen() or freezeSignal
	local pendingMax = Config.Net.MaxRewind
	local seen = bodiesSeen
	table.clear(seen)
	for _, p in Players:GetPlayers() do
		local character = p.Character
		local root = if p ~= player and character then character:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			seen[root] = true
			local cf = FreezeBodies.step(
				bodies,
				root,
				root.CFrame,
				root.Anchored,
				at,
				blendTime,
				freezeSeen,
				pendingMax
			)
			if cf then
				root.CFrame = cf -- local only: the server owns the anchored root until the unfreeze
			end
		end
	end
	for key in bodies.last do
		if not seen[key] then
			FreezeBodies.forget(bodies, key)
		end
	end
	for key in bodies.blends do
		if not seen[key] then
			FreezeBodies.forget(bodies, key)
		end
	end
end

-- R-038: the hitter's prediction (FreezePredict) and the cooldown mirror (game time the next press may predict).
local predict = FreezePredict.new()
local readyAt = 0

local function act(action: FreezePredict.Action, why: string)
	if action == "cancel" and GameClock.cancelPrediction() then
		print(`[NET] Stillpoint prediction cancelled ({why})`)
	end
end

-- R-038: the local Stillpoint press (clientTime = the drawn ball's time, `facts` from ActionController, `alive` etc.
-- without the cooldown, which is ours). Predicts the freeze when the checks pass; the request is sent either way.
-- The predicted freeze ends FreezeTime after the press in real time (the server's untilReal = realNow - d + FreezeTime).
function FreezeController:Predict(clientTime: number, facts: FreezePredict.Facts): boolean
	facts.cooldownReady = GameClock.now() >= readyAt
	facts.frozen = facts.frozen or GameClock.frozenUntil() ~= nil
	if predict.phase ~= "idle" or not FreezePredict.canPredict(facts) then
		return false
	end
	local real = GameClock.realNow()
	local pressReal = real - math.max(0, GameClock.now() - clientTime)
	local untilReal = pressReal + Tune.get("Techniques.Stillpoint.FreezeTime")
	if not GameClock.predictFreeze(clientTime, untilReal) then
		return false
	end
	FreezePredict.start(predict, clientTime, real)
	ownFreeze = true
	StillpointFxModel.grayHitter(gray, true)
	StillpointFx:Activate(player.Character, true) -- T-194 part 3: the activation at the press, with the grey
	return true
end

-- T-067: is the world frozen right now (as this client sees it)?
function FreezeController:IsFrozen(): boolean
	return GameClock.isFrozen()
end

function FreezeController:Init() end

function FreezeController:Start()
	Net.TechniqueResult().OnClientEvent:Connect(function(payload: Types.TechniqueResultPayload)
		if
			type(payload) ~= "table"
			or payload.kind ~= nil -- R-041: pick answers are StillpointController's
			or type(payload.result) ~= "string"
		then
			return
		end
		if type(payload.cooldownLeft) == "number" then
			readyAt = GameClock.now() + payload.cooldownLeft
		end
		local clientTime = if type(payload.clientTime) == "number" then payload.clientTime else nil
		act(FreezePredict.onResult(predict, payload.result, clientTime), `rejected {payload.result}`)
	end)
	Net.Freeze().OnClientEvent:Connect(function(payload: Types.FreezePayload)
		if type(payload) == "table" then
			freezeSignal = payload.active == true -- R-151
		end
		if type(payload) == "table" and payload.active == true then
			if payload.hitterId == player.UserId then
				ownFreeze = true -- T-194 part 3: our map's lighter grey
				StillpointFxModel.grayHitter(gray, true)
			end
			act(FreezePredict.onFreeze(predict, payload.hitterId == player.UserId), "freeze")
		end
	end)
	player.CharacterRemoving:Connect(function()
		act(FreezePredict.onReset(predict), "reset")
	end)
	GameClock.Changed:Connect(function(frozen: boolean)
		if frozen then
			onFreeze()
		else
			onUnfreeze()
		end
	end)
	Net.Freeze().OnClientEvent:Connect(onFreezeEvent)
	RunService.Heartbeat:Connect(PerfProbe.wrap("FreezeController.heartbeat", function()
		local untilReal = GameClock.frozenUntil()
		act(
			FreezePredict.tick(
				predict,
				GameClock.isPredicted(),
				GameClock.realNow(),
				Config.Ball.PredictionTimeout,
				untilReal ~= nil and GameClock.realNow() >= untilReal
			),
			"timeout"
		)
		blendBodies()
		writeGray() -- T-194 part 3: the grade's tween (real time: it runs through the freeze)
		local root = ownRoot()
		if root and not root.Anchored then
			lastFree.root = root
			lastFree.velocity = root.AssemblyLinearVelocity
			lastFree.angular = root.AssemblyAngularVelocity
		end
	end))
	-- R-039: a new character of ours during a freeze (respawn) is held too, with zero velocity (the server anchors it
	-- on its side as well).
	player.CharacterAdded:Connect(function(character: Model)
		if not GameClock.isFrozen() then
			return
		end
		local root = character:WaitForChild("HumanoidRootPart", 5)
		if not root or not root:IsA("BasePart") or not GameClock.isFrozen() then
			return
		end
		heldRoot = { root = root, velocity = Vector3.zero, angular = Vector3.zero }
		root.Anchored = true
	end)
	if GameClock.isFrozen() then
		onFreeze() -- joined mid-freeze
	end
end

return FreezeController
