--!strict
-- AnimSource (T-087 spec 1): the only inputs BodyAnimator's remote-character path may read, behind one typed interface.
-- Two implementations:
--   * LiveSource (client, BodyAnimator): what runs today — the rig's replicated root, its Net* attributes, the
--     airborne read (NetBotAir / the replicated Humanoid state / the local FloorMaterial), GameClock.localNow().
--   * ReplaySource (here, pure): one actor of a T-086 ReplayTrack at a frame cursor `k` — the recorded root, the
--     recorded airborne flag, the recorded Net* attribute changes, the frame's gameT; velocity is the recorded root's
--     finite difference over gameT (what BotLocomotion observes for a live bot).
-- Touch events reach the animator as BallTrajectory payloads: live from Net.BallTrajectory, replay from the recorded
-- "trajectory" events (`touchPayload` rebuilds the fields the animator reads; Vector3s were stored as arrays).
--
-- The rule (spec 1, "BodyAnimator may not read an input ReplaySource can't supply"): `AttrName` is the closed list of
-- attributes the path may read, and tests/AnimSource.spec.luau checks BodyAnimator's source for reads that bypass the
-- source (`st.root`, `st.humanoid` state, `GetAttribute` outside the Studio harness, BotLocomotion, GameClock).
-- The local player's own inputs (CharacterController, ActionController) are LiveSource-only by design: in a replay
-- every rig, the viewer's own included, is animated as a remote character.

local JumpMath = require("./JumpMath")
local ReceiveRecoil = require("./ReceiveRecoil")
local ReplayTrack = require("./ReplayTrack")
local ReplayView = require("./ReplayView")
local Trajectory = require("./Trajectory")

local AnimSource = {}

export type AttrName =
	"NetPose"
	| "NetPoseCharge"
	| "NetServeHold"
	| "NetBlockLean"
	| "NetDiveAt"
	| "NetJumpPress"

-- The attributes the remote-character path reads (AttrName as a list; the spec test compares the two).
-- T-109 part 3: NetBlockLean = the block lean, a fraction of Block.LeanAngle within +-TouchMath.leanBound (nil / 0
-- upright; TouchMath.netBlockLean, R-235), drawn as the whole-body
-- roll; ReplayService records every Net* character attribute, so a replay rolls the same body.
-- R-173: NetDiveAt = the running dive's start (server game time; on the Player for players, the rig for bots — the
-- LiveSource reads the holder, ReplayService records the holder's Net* attributes too), so a dive that starts on the
-- first frame after the previous one's recovery restarts the dive shot even when no None pose was seen in between.
-- T-253 part B: NetJumpPress = the current airtime's press speed (studs/s, the server's clamp of the jump's message; nil
-- on the ground or before it arrives): its running bonus picks the drawn float (JumpMath.remoteTakeoff).
AnimSource.ATTRIBUTES = table.freeze({
	"NetPose",
	"NetPoseCharge",
	"NetServeHold",
	"NetBlockLean",
	"NetDiveAt",
	"NetJumpPress",
}) :: { string }

-- Every input of the interface (the spec test lists them; a new one needs a ReplaySource answer first).
AnimSource.INPUTS = table.freeze({
	"getAttribute",
	"rootCFrame",
	"velocity",
	"airborne",
	"now",
	"hipHeight",
	"launchVy",
	"trajectory",
}) :: { string }

export type AnimSource = {
	kind: "live" | "replay",
	getAttribute: (self: AnimSource, name: AttrName) -> any,
	rootCFrame: (self: AnimSource) -> CFrame,
	velocity: (self: AnimSource) -> Vector3,
	airborne: (self: AnimSource) -> boolean,
	now: (self: AnimSource) -> number, -- game time (GameClock.localNow live, the frame's gameT in a replay)
	hipHeight: (self: AnimSource) -> number, -- the Humanoid's standing HipHeight (dive lift)
	-- R-198: the vy an airborne edge must pass to start a take-off one-shot: JumpMath.LAUNCH_VY, or
	-- PoseMath.BOT_LAUNCH_VY (no gate) for a live practice bot, whose airborne flag is on its drawn root's timeline.
	launchVy: (self: AnimSource) -> number,
}

-- The fields of a BallTrajectory payload the animator reads (Types.BallTrajectoryPayload is a superset).
export type TouchPayload = {
	kind: string,
	toucher: number?,
	requestTime: number?,
	serverResolved: boolean?,
	v0: Vector3,
	spike: any, -- untrusted: BlockReveal.spikeFromPayload checks it
	t0: number?, -- R-201: the new path's start = the server's contact time (game time)
	p0: Vector3?, -- T-212 part A: the new path's start point (SplitStepCue.attackSide's fallback)
	incoming: number?, -- R-201 (replay index only): |velocityAt| of the previous recorded path at t0, studs/s
	serve: boolean?, -- R-222 item 4: a serve's path (T-048): a Spike with serve true is a jump serve (FeedbackMath.impactKind)
}

type AttrChange = { k: number, value: any }

export type Index = {
	track: ReplayTrack.Track,
	attrs: { [number]: { [string]: { AttrChange } } }, -- actor -> name -> changes in frame order
	touchesAt: { [number]: { TouchPayload } }, -- frame -> the touch payloads fired on it, in order
	actorOf: { [number]: number }, -- toucher UserId (negative for bots) -> actor index
}

local WATCHED: { [string]: boolean } = {}
for _, n in AnimSource.ATTRIBUTES do
	WATCHED[n] = true
end

-- "p<UserId>" -> UserId, "bot<n>" -> -n (BotService's NetBotId), else nil.
function AnimSource.userIdOfKey(key: string): number?
	local p = string.match(key, "^p(%-?%d+)$")
	if p then
		return tonumber(p)
	end
	local b = string.match(key, "^bot(%d+)$")
	if b then
		return -(tonumber(b) :: number)
	end
	return nil
end

local function vec(v: any): Vector3?
	local out = ReplayTrack.vector(v)
	if out and out.X == out.X and out.Y == out.Y and out.Z == out.Z then
		return out
	end
	return nil
end

-- Converts the Vector3 arrays of a recorded spike back to Vector3 (anything else is left for BlockReveal to reject).
local function spikeOf(s: any): any
	if type(s) ~= "table" then
		return nil
	end
	local out = table.clone(s)
	out.p0 = vec(s.p0)
	out.v0 = vec(s.v0)
	if type(s.curves) == "table" then
		local curves = {}
		for i, c in s.curves do
			if type(c) == "table" then
				curves[i] = { amplitude = vec(c.amplitude), frequency = c.frequency, phase = c.phase }
			end
		end
		out.curves = curves
	end
	return out
end

-- A recorded trajectory event's JSON -> the animator's view of the payload, or nil (cleared ball, no kind, malformed).
function AnimSource.touchPayload(data: string?): TouchPayload?
	local ok, result = pcall(function(): TouchPayload?
		local t = ReplayTrack.decodeData(data)
		if type(t) ~= "table" or type(t.kind) ~= "string" then
			return nil
		end
		local v0 = vec(t.v0)
		if not v0 then
			return nil
		end
		local function num(x: any): number?
			return if type(x) == "number" and x == x then x else nil
		end
		return {
			kind = t.kind,
			toucher = num(t.toucher),
			requestTime = num(t.requestTime),
			serverResolved = if t.serverResolved == true then true else nil,
			serve = if t.serve == true then true else nil,
			v0 = v0,
			spike = spikeOf(t.spike),
			t0 = num(t.t0),
			p0 = vec(t.p0),
		}
	end)
	return if ok then result else nil
end

function AnimSource.index(track: ReplayTrack.Track): Index
	local attrs: { [number]: { [string]: { AttrChange } } } = {}
	local touchesAt: { [number]: { TouchPayload } } = {}
	local prevPath: Trajectory.Trajectory? = nil -- R-201: the path in effect before the event being read
	for _, e in track.events do
		local k = e.k or 1
		if e.kind == "attr" and e.actor and e.name and WATCHED[e.name] then
			local byName = attrs[e.actor] or {}
			attrs[e.actor] = byName
			local list = byName[e.name] or {}
			byName[e.name] = list
			table.insert(list, { k = k, value = e.value }) -- events are stored in write order = frame order
		elseif e.kind == "trajectory" then
			local p = AnimSource.touchPayload(e.data)
			if p then
				-- R-201: the incoming speed is the previous recorded path's at this touch's contact (the server's number)
				p.incoming = ReceiveRecoil.incomingSpeed(prevPath, p.t0)
				local list = touchesAt[k] or {}
				touchesAt[k] = list
				table.insert(list, p)
			end
			prevPath = ReplayView.trajFromData(e.data) -- nil for a cleared ball: the next touch has no incoming path
		end
	end
	local actorOf: { [number]: number } = {}
	for i, actor in track.header.actors do
		local id = AnimSource.userIdOfKey(actor.key)
		if id then
			actorOf[id] = i
		end
	end
	return { track = track, attrs = attrs, touchesAt = touchesAt, actorOf = actorOf }
end

-- The value of attribute `name` on actor `actor` as of frame k (the last change recorded on a frame ≤ k), nil before.
function AnimSource.attrAt(index: Index, actor: number, name: string, k: number): any
	local byName = index.attrs[actor]
	local list = byName and byName[name]
	if not list or #list == 0 or list[1].k > k then
		return nil
	end
	local lo, hi = 1, #list
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if list[mid].k <= k then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return list[lo].value
end

-- Actor `actor`'s root velocity on frame k: the finite difference to the previous frame over gameT. Frames where gameT
-- stands still (a Stillpoint freeze) are skipped back over (up to `MAX_BACK`); 0 when nothing earlier moves time.
local MAX_BACK = 8
function AnimSource.velocityAt(track: ReplayTrack.Track, actor: number, k: number): Vector3
	local here = track:sample(actor, k)
	if not here then
		return Vector3.zero
	end
	local gk = track.frames[k].gameT
	for j = k - 1, math.max(1, k - MAX_BACK), -1 do
		local prev = track:sample(actor, j)
		if not prev then
			return Vector3.zero
		end
		local dt = gk - track.frames[j].gameT
		if dt > 1e-6 then
			return (here.pos - prev.pos) / dt
		end
	end
	return Vector3.zero
end

export type ReplaySource = AnimSource & {
	k: number,
	actor: number,
	seek: (self: ReplaySource, k: number) -> (),
}

-- Actor `actor` of the indexed track, at frame 1 until `seek`. `hipHeight` = the rig template's standing HipHeight.
function AnimSource.replay(index: Index, actor: number, hipHeight: number): ReplaySource
	local track = index.track
	local s = { kind = "replay", k = 1, actor = actor } :: any
	function s.seek(self: ReplaySource, k: number)
		self.k = math.clamp(k, 1, math.max(#track.frames, 1))
	end
	function s.getAttribute(self: ReplaySource, name: AttrName): any
		return AnimSource.attrAt(index, self.actor, name, self.k)
	end
	function s.rootCFrame(self: ReplaySource): CFrame
		local smp = track:sample(self.actor, self.k)
		return if smp then smp.cf else CFrame.identity
	end
	function s.velocity(self: ReplaySource): Vector3
		return AnimSource.velocityAt(track, self.actor, self.k)
	end
	function s.airborne(self: ReplaySource): boolean
		local smp = track:sample(self.actor, self.k)
		return smp ~= nil and smp.airborne
	end
	function s.now(self: ReplaySource): number
		local f = track.frames[self.k]
		return if f then f.gameT else 0
	end
	function s.hipHeight(_self: ReplaySource): number
		return hipHeight
	end
	function s.launchVy(_self: ReplaySource): number
		-- R-198: a replay's airborne flag and root share one timeline (the recorded frame), so the player gate stays
		return JumpMath.LAUNCH_VY
	end
	return s :: ReplaySource
end

-- The frame range to re-simulate before showing frame `k` after a seek: poses depend on the last `preroll` seconds of
-- game time (blends, breath phase, running one-shots), so the animator restarts from the first frame within that
-- window. Deterministic: the same k always gives the same start.
function AnimSource.prerollStart(track: ReplayTrack.Track, k: number, preroll: number): number
	local frames = track.frames
	local f = frames[k]
	if not f then
		return 1
	end
	local j = k
	while j > 1 and f.gameT - frames[j - 1].gameT <= preroll do
		j -= 1
	end
	return j
end

return AnimSource
