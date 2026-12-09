--!strict
-- FeedbackMath (T-043): the pure rules behind the contact thump + air puff (ContactFeedback controller). No Instances.
--
--     local volume, pitch = FeedbackMath.touchSound("Spike", ClientSettings.get("SoundVolume")) -- 0.72, 0.85
--     local volume = FeedbackMath.bounceVolume(12, 1)  -- floor bounce at 12 studs/s -> 0.35
--     local played = FeedbackMath.newPlayed()
--     FeedbackMath.remember(played, clientTime)        -- the hitter played its predicted touch
--     FeedbackMath.shouldPlayTouch(payload, localUserId, played) -- false for that touch's server echo
--     FeedbackMath.playOnce(netMemo, netTime, hitPos)  -- R-146: false for the same net hit drawn again
--
-- Touch broadcasts: a BallTrajectory is a player touch when it carries a toucher and the echoed requestTime (the server
-- sets requestTime only for accepted TouchRequests; net bounces, tape deflections, antenna drops, practice / debug
-- launches have none; R-035: a player's serve toss carries one but is never a touch). The hitter's own touch plays at
-- prediction time, so its echo (same toucher + requestTime) is skipped; everyone else's touch plays when the broadcast arrives.

local Config = require("./Config")
local Tune = require("./Tune")

local FeedbackMath = {}

export type Played = {
	times: { number }, -- request times already played by the local player, oldest first
}

type SoundSpec = { Volume: number, Pitch: number }

-- Volume (already x master) and pitch of one touch kind's thump. Unknown kinds (e.g. "Toss") -> 0 volume.
--
-- T-189 part 0 (GAMEFEEL_CAMERA_AUDIO_HAPTICS §3): with a `power` the thump is tiered (Config.Feedback.Tiers):
-- - `power` (0..1, the outgoing |v0| / the kind's max speed): a Tiers.Power kind (Spike) is Soft below HeavyPower and
--   rises to Heavy at 1, its pitch falling to HeavySemitones;
-- - `incoming` (studs/s, the ball's speed before the touch): a Tiers.Incoming kind (Receive / Dive) adds the low thud,
--   linear from SoftSpeed to HardSpeed;
-- - `grade` (the T-165 timing grade, toucher only): Tiers.Grade's semitones (a perfect set rings higher);
-- - `jitter` (-1..1, the caller's random draw, e.g. Random:NextNumber(-1, 1)): +- SpreadSemitones on every play, so the
--   same touch never repeats exactly. Clamped, so the spread can never exceed SpreadSemitones.
-- No `power` -> exactly the flat Kinds values (today's callers unchanged).
function FeedbackMath.touchSound(
	kind: string,
	master: number,
	power: number?,
	incoming: number?,
	grade: string?,
	jitter: number?
): (number, number)
	local spec = (Config.Feedback.Kinds :: any)[kind] :: SoundSpec?
	if not spec then
		return 0, 1
	end
	local m = math.clamp(master, 0, 1)
	if power == nil then
		return spec.Volume * m, spec.Pitch
	end
	local tiers = Config.Feedback.Tiers
	local p = math.clamp(power, 0, 1)
	local volume = spec.Volume
	local semis = 0
	local ladder = (tiers.Power :: any)[kind]
	if ladder then
		local heavy = tiers.HeavyPower
		local u = if p > heavy and heavy < 1 then (p - heavy) / (1 - heavy) else 0
		volume = ladder.Soft + (ladder.Heavy - ladder.Soft) * u
		semis += ladder.HeavySemitones * u
	end
	local inc = tiers.Incoming
	if incoming ~= nil and (inc.Kinds :: any)[kind] then
		local u = math.clamp((incoming - inc.SoftSpeed) / (inc.HardSpeed - inc.SoftSpeed), 0, 1)
		semis += inc.HardSemitones * u
		volume *= 10 ^ (inc.HardGainDb * u / 20)
	end
	if grade ~= nil then
		local byGrade = (tiers.Grade :: any)[kind]
		semis += (byGrade and byGrade[grade]) or 0
	end
	local j = jitter or 0
	if j ~= j then
		j = 0 -- NaN: no spread rather than a NaN pitch
	end
	semis += math.clamp(j, -1, 1) * tiers.SpreadSemitones
	return math.clamp(volume, 0, 1) * m, spec.Pitch * 2 ^ (semis / 12)
end

-- T-187 item 4: the soft press tick (PressAck) for a touch kind: the kind's thump x Feedback.PressTickScale (< 1, so
-- always quieter than the thump), pitched up by Feedback.PressTickPitch. Unknown kinds -> 0 volume.
function FeedbackMath.pressTick(kind: string, master: number): (number, number)
	local volume, pitch = FeedbackMath.touchSound(kind, master)
	return volume * Config.Feedback.PressTickScale, pitch * Config.Feedback.PressTickPitch
end

-- Floor-bounce thump volume (x master): 0 at or below Bounce.MinSpeed (studs/s, vertical impact speed), rising
-- linearly to Bounce.MaxVolume at Bounce.FullSpeed and capped there.
function FeedbackMath.bounceVolume(speed: number, master: number): number
	local b = Config.Feedback.Bounce
	if speed <= b.MinSpeed then
		return 0
	end
	local f = math.clamp((speed - b.MinSpeed) / (b.FullSpeed - b.MinSpeed), 0, 1)
	return b.MaxVolume * f * math.clamp(master, 0, 1)
end

-- Puff start / end diameter for a touch kind (Spike x SpikePuffScale).
function FeedbackMath.puffSizes(kind: string): (number, number)
	local f = Config.Feedback
	local scale = if kind == "Spike" then f.SpikePuffScale else 1
	return f.PuffStartSize * scale, f.PuffEndSize * scale
end

-- T-187 item 2: where the puff of a touch at `contact` goes. Behind the ball, never on it: along -vOut (the ball's
-- outgoing velocity) by the ball's radius + the puff's END radius + Feedback.PuffBehindGap, so even the fully grown
-- puff stays clear of the ball at the contact, and the ball only moves away from it. A ball leaving at (almost) no speed
-- has no "behind": then `fallback` (unit, e.g. the camera look = away from the viewer) gives the direction; with no
-- fallback either, straight down.
function FeedbackMath.puffCentre(contact: Vector3, vOut: Vector3?, kind: string, fallback: Vector3?): Vector3
	local _, to = FeedbackMath.puffSizes(kind)
	local gap = Config.Ball.Diameter / 2 + to / 2 + Config.Feedback.PuffBehindGap
	local dir: Vector3
	if vOut and vOut.Magnitude > 1e-3 then
		dir = -vOut.Unit
	elseif fallback and fallback.Magnitude > 1e-3 then
		dir = fallback.Unit
	else
		dir = Vector3.new(0, -1, 0)
	end
	return contact + dir * gap
end

function FeedbackMath.newPlayed(): Played
	return { times = {} }
end

-- Remember a request time the local player already played (keeps the last Config.Feedback.DedupeMemory).
function FeedbackMath.remember(played: Played, requestTime: number)
	table.insert(played.times, requestTime)
	while #played.times > Config.Feedback.DedupeMemory do
		table.remove(played.times, 1)
	end
end

-- Is this BallTrajectory payload a player touch that should play now? Removes a matched request time (each echo
-- is suppressed once).
function FeedbackMath.shouldPlayTouch(
	payload: { toucher: number?, requestTime: number?, kind: string? },
	localUserId: number,
	played: Played
): boolean
	local requestTime = payload.requestTime
	if payload.toucher == nil or requestTime == nil then
		return false -- bounce / tape / drop / launch, not a touch
	end
	if payload.kind == "Toss" or payload.kind == "JumpToss" then
		return false -- R-035: a player's serve toss echoes its press time too, but it is not a contact
	end
	if payload.toucher ~= localUserId then
		return true
	end
	local i = table.find(played.times, requestTime)
	if i then
		table.remove(played.times, i)
		return false
	end
	return true -- our touch that wasn't predicted (no local prediction ran): play it now
end

-- R-146: one sound per physical event. The hitter's predicted path and the server's answer are the same path (shared
-- builder, error 0; the answer's t0 differs by the clamp's skew), so both reach the net / the floor at the same point a
-- few ms apart. `last` is the last such event that played.
export type Event = { at: number, pos: Vector3 }
export type EventMemo = { last: Event? }

-- True when `last` exists and (at, pos) is within maxDt s and maxDist studs of it (the same event drawn twice).
function FeedbackMath.sameEvent(
	last: Event?,
	at: number,
	pos: Vector3,
	maxDt: number,
	maxDist: number
): boolean
	if last == nil then
		return false
	end
	return math.abs(at - last.at) <= maxDt and (pos - last.pos).Magnitude <= maxDist
end

-- Should the event at (at, pos) play? False when it repeats memo.last (Feedback.SameEventTime / SameEventDistance).
-- A played event becomes memo.last; a repeat leaves it as is.
function FeedbackMath.playOnce(memo: EventMemo, at: number, pos: Vector3): boolean
	local f = Config.Feedback
	if FeedbackMath.sameEvent(memo.last, at, pos, f.SameEventTime, f.SameEventDistance) then
		return false
	end
	memo.last = { at = at, pos = pos }
	return true
end

-- T-188 part 1 (GAMEFEEL_IMPACT_VFX §3 / §4): the touch impact's tier, pure. Rows: Config.Feedback.Impact.
--
--     local t = FeedbackMath.impactTier("Spike", 128, "perfect", true, 0)   -- own perfect spike: 5.5 studs, 8 sparks, white
--     local r = FeedbackMath.impactTier("Spike", 128, nil, false, 30)       -- a remote viewer: speed tier, x Remote.Scale, no white
--
-- - `kind`: the touch kind (Spike / Feint / Block / Serve / JumpServe / Set / Receive / Dig / Dive; pass
--   FeedbackMath.impactKind(kind, serve) so a jump serve reads JumpServe); unknown kinds -> nil. Serve = the floater:
--   always the float row (GAMEFEEL_IMPACT_VFX §3: no grade); JumpServe = a jump serve: the Serve perfect / good / late rows.
-- - `speed`: the public ball speed, studs/s (outgoing for Spike / Serve / Set / Feint, incoming for Receive / Dig / Dive).
-- - `grade`: the toucher's T-165 timing grade ("perfect" / "good" / "early" / "late"; early counts as late), read only
--   when `isLocal` (R5: a remote viewer never sees the grade, its tier comes from the speed). One public qualifier is
--   read for every viewer: Block "stuff" / "soft" (no qualifier = soft).
-- - `isLocal`: the local player made the touch (flash, white core and full size are its own); `dist`: camera to the
--   contact, studs (R4 cull / minimum size, remote only); `teammate`: a remote toucher on our team (alpha x Teammate; size x its Remote.Scale, T-251).
export type ImpactTier = {
	kind: string, -- the row table used (Feint -> Set, Dig -> Receive)
	tier: string, -- the row's name ("perfect" / "good" / "late" / "stuff" / "soft" / "float" / "hard")
	visible: boolean, -- false = culled (R4)
	holdFrames: number, -- T-188 part C: the toucher's body hold this viewer sees, frames at 60 fps (holdFrames)
	spikerHold: number, -- T-188 part C: a Block's spiker hold seen by a viewer who is not the spiker (blockHolds with "remote"; the spiker's own screen calls blockHolds(outcome, _, "own")); 0 for other kinds
	size: number, -- studs
	sparks: number,
	life: number, -- s
	alpha: number, -- x the layers' opacity
	white: boolean, -- the full-white hot core
	flashFill: number, -- own Highlight fill (1 when there is no flash)
	flashFrames: number, -- 0 = no flash
	bothHold: boolean,
	palette: string, -- a Config.Feedback.Impact.Palette key
	-- T-251: the layers this row draws for this viewer (Config.Feedback.Impact.Rows; a remote viewer reads the row's
	-- Remote sub-row over it)
	burst: boolean, -- the needle burst
	ring: boolean, -- the thin ring (across v_out)
	netRing: boolean, -- the ring lies in the net plane instead
	floor: boolean, -- the floor ring
	band: boolean, -- the burst squashed into a band
	-- T-251 slice 2 / T-256 item 2: the touch-only layers' counts (Config.Anim.Fx.Layers.Touch; 0 = not drawn)
	glints: number, -- the set's fingertip glints
	puffs: number, -- the receive's sideways puffs
	dust: number, -- the dive's floor puffs
	linger: number, -- the forward sparks that outlive the burst
	ink: number, -- T-258 item 3: the ink flecks (own spike perfect, public stuff); A-279: the spike's 7 tongues
	inkFleck: number, -- A-279: the spike perfect's 9 small flecks (N13 "+ 9 flecks"; a Same row: every viewer)
	scale: number, -- this viewer's size factor on the row (1 own; the Remote Scale, after the MinPixels floor)
	-- T-270: the row's Same (every viewer sees the own view: N13 spike perfect); the views draw its own-only layers
	-- (the white core) for everyone
	same: boolean,
}

-- Which row table and which palette a touch kind uses. Feint: the set's soft rows in the spike's colours (an attack
-- touch, Q-141). Dig / Dive: the receive palette.
local IMPACT_ROWS = {
	Spike = "Spike",
	Feint = "Set",
	Block = "Block",
	Serve = "Serve",
	JumpServe = "Serve", -- R-222: the jump serve's graded rows (GRADED keys on the rows name)
	Set = "Set",
	Receive = "Receive",
	Dig = "Receive",
	Dive = "Dive",
}
local IMPACT_PALETTE = {
	Spike = "Spike",
	Feint = "Spike",
	Block = "Block",
	Serve = "Serve",
	JumpServe = "Serve",
	Set = "Set",
	Receive = "Receive",
	Dig = "Receive",
	Dive = "Receive",
}
local GRADED = { Spike = true, Serve = true, Set = true, Receive = true }

-- R-222: the impact kind of a touch: a jump serve (a "Spike" payload with serve = true, TouchMath.tossTouchReason:
-- a JumpToss is hit only by a Spike / Feint) is "JumpServe"; every other touch keeps its kind (a "Serve" is the floater).
function FeedbackMath.impactKind(kind: string, serve: boolean?): string
	if kind == "Spike" and serve == true then
		return "JumpServe"
	end
	return kind
end

-- T-188 part A: does this touch kind have impact rows (FeedbackMath.impactTier is not nil for it)? The views draw
-- every such touch from ContactFeedback.Impact; any other kind (a toss) keeps the puff.
function FeedbackMath.impactKnown(kind: string): boolean
	return IMPACT_ROWS[kind] ~= nil
end

-- The row name for a speed in a kind's row table (Top / Mid / bottom).
local function speedTier(rows: string, speed: number): string
	local s = (Config.Feedback.Impact.Speed :: any)[rows]
	if rows == "Dive" then
		return if speed >= s.Top then "hard" else "soft"
	end
	if speed >= s.Top then
		return "perfect"
	elseif speed >= s.Mid then
		return "good"
	end
	return "late"
end

function FeedbackMath.impactTier(
	kind: string,
	speed: number,
	grade: string?,
	isLocal: boolean,
	dist: number,
	teammate: boolean?
): ImpactTier?
	local rowsName = IMPACT_ROWS[kind]
	if rowsName == nil then
		return nil
	end
	local imp = Config.Feedback.Impact
	local v = if speed == speed then math.max(speed, 0) else 0
	local tier: string
	if rowsName == "Block" then
		tier = if grade == "stuff" then "stuff" else "soft"
	elseif kind == "Serve" then
		tier = "float" -- R-222: the floater has no grade; every viewer sees the float row
	elseif
		isLocal
		and GRADED[rowsName]
		and (grade == "perfect" or grade == "good" or grade == "late" or grade == "early")
	then
		tier = if grade == "early" then "late" else grade :: string
	else
		tier = speedTier(rowsName, v)
	end
	local row = ((imp.Rows :: any)[rowsName] :: any)[tier]
	-- T-251: every other player sees the row's Remote sub-row (its fields over the row's; Scale x Size); a row without
	-- one keeps T-188's Remote / Teammate scale. T-270: a Same row (N13 spike perfect, "others = same") is drawn for
	-- every viewer as for the toucher: no Remote, scale / alpha 1, the white core; the toucher's own body flash and the
	-- holds stay per viewer.
	local same = row.Same == true
	local rem = if isLocal or same then nil else row.Remote
	local function field(name: string): any
		if rem ~= nil and rem[name] ~= nil then
			return rem[name]
		end
		return row[name]
	end
	-- T-251 slice 2: a layer count (a non-number / missing = 0)
	local function count(name: string): number
		local n = field(name)
		return if type(n) == "number" and n == n then math.max(math.floor(n), 0) else 0
	end
	local teamScale = if isLocal or same then 1 elseif teammate then imp.Teammate else imp.Remote
	local scale = if rem ~= nil and rem.Scale ~= nil then rem.Scale else teamScale
	local size = row.Size * scale
	local d = if dist == dist then math.max(dist, 0) else 0
	if not isLocal then
		-- R4: keep MinPixels on the reference screen (pixels = size / (2 d tan(fov / 2)) x ScreenHeight), but never
		-- grow past the toucher's own size (R3: remote <= local)
		local fov = math.rad(Config.Settings.Defaults.FieldOfView) -- the reference camera (the default setting)
		local floor = imp.MinPixels * 2 * d * math.tan(fov / 2) / imp.ScreenHeight
		size = math.min(row.Size, math.max(size, floor))
	end
	local flash = isLocal and (row.FlashFrames or 0) > 0
	-- T-188 part C: the holds by power x grade (the rows' HoldFrames were part 1's flat proposal); a block's by outcome
	local viewer: Viewer = if isLocal then "own" elseif teammate then "teammate" else "remote"
	local hold, spikerHold
	if rowsName == "Block" then
		hold, spikerHold = FeedbackMath.blockHolds(tier, viewer, "remote")
	else
		hold, spikerHold = FeedbackMath.holdFrames(kind, tier, v, viewer), 0
	end
	return {
		kind = rowsName,
		tier = tier,
		visible = isLocal or d <= imp.CullDistance,
		holdFrames = hold,
		spikerHold = spikerHold,
		size = size,
		sparks = if isLocal
				or same
				or (rem ~= nil and rem.Sparks ~= nil)
			then field("Sparks")
			else math.floor(row.Sparks * imp.RemoteSparks),
		life = field("Life"),
		alpha = row.Alpha * teamScale,
		white = (isLocal or same) and row.White == true,
		flashFill = if flash then row.FlashFill else 1,
		flashFrames = if flash then row.FlashFrames else 0,
		bothHold = row.BothHold == true,
		palette = IMPACT_PALETTE[kind],
		burst = field("Burst") == true,
		ring = field("Ring") == true,
		netRing = field("NetRing") == true,
		floor = field("Floor") == true,
		band = field("Band") == true,
		glints = if kind == "Feint" then 0 else count("Glints"), -- PER_ACTION: a feint on the set rows draws nothing
		puffs = count("Puffs"),
		dust = count("Dust"),
		linger = count("Linger"),
		ink = count("Ink"),
		inkFleck = count("InkFleck"), -- A-279
		scale = if row.Size > 0 then size / row.Size else scale,
		same = same,
	}
end

local ROLES = { "Core", "Inner", "Mid", "Outer" }

-- T-188: a spike layer's Color keys ({ t, r, g, b }, Config.Anim.Fx.Layers.Spike) recoloured for a palette: each key
-- that is one of the spike palette's colours takes the same role's colour in `palette` (a Palette key); with `white`
-- false the hot core takes the inner colour instead (only spike perfect / block stuff go full white). Keys of any other
-- colour, extra fields (a 5th transparency value) and the times are kept. Unknown palette -> the spike's. New tables.
function FeedbackMath.impactColors(keys: { { number } }, palette: string, white: boolean): { { number } }
	local pal = Config.Feedback.Impact.Palette :: any
	local from = pal.Spike
	local to = pal[palette] or from
	local out = {}
	for i, key in keys do
		local copy = table.clone(key)
		for _, role in ROLES do
			local c = from[role]
			if key[2] == c[1] and key[3] == c[2] and key[4] == c[3] then
				local n = to[if role == "Core" and not white then "Inner" else role]
				copy[2], copy[3], copy[4] = n[1], n[2], n[3]
				break
			end
		end
		out[i] = copy
	end
	return out
end

-- T-188 part C (GAMEFEEL_CASE_STUDIES §3; Config.Feedback.Impact.Hold): who is watching a touch. "own" = the toucher's own
-- screen, "teammate" = a player on the toucher's side, "remote" = an opponent, "spectator" = a viewer on no side (holds
-- at the remote scale; sees the public perfect marker like a teammate).
-- (A plain string: Luau widens the literals through the callers' locals.)
export type Viewer = string -- "own" | "teammate" | "remote" | "spectator"
export type BlockOutcome = "stuff" | "soft" | "joust"

local function finiteOr(x: number?, default: number): number
	if x == nil or x ~= x or x == math.huge or x == -math.huge then
		return default
	end
	return x
end

-- The spike's power 0..1 from its outgoing speed (studs/s): 0 at Spike.MinSpeed, 1 at Spike.MaxSpeed. NaN -> 0.
function FeedbackMath.spikePower(speed: number): number
	local lo, hi = Config.Spike.MinSpeed, Config.Spike.MaxSpeed
	return math.clamp((finiteOr(speed, lo) - lo) / (hi - lo), 0, 1)
end

-- Who the local viewer is for a touch by `toucher`: "own" when it is `localId`; else by court side (public: the toucher's
-- touch point `touchSide` vs our own root's `mySide`, Court.sideOf): the same side = "teammate", the other = "remote",
-- no side of our own (no character / spectating) = "spectator".
function FeedbackMath.viewerOf(toucher: number?, localId: number, touchSide: string?, mySide: string?): Viewer
	if toucher ~= nil and toucher == localId then
		return "own"
	elseif mySide == nil then
		return "spectator"
	end
	return if touchSide == mySide then "teammate" else "remote"
end

-- The viewer's factor on a hold (own 1, teammate Hold.Teammate, remote Hold.Remote).
local function viewerScale(viewer: Viewer): number
	return if viewer == "own"
		then 1
		elseif viewer == "teammate" then Tune.get("Feedback.Impact.Hold.Teammate")
		else Tune.get("Feedback.Impact.Hold.Remote")
end

-- T-188 part C: the toucher's body hold, frames at 60 fps (the animator turns them into seconds), before the viewer's
-- factor is applied by holdFrames. `tier` = impactTier's row name (perfect / good / late, early counts as late; a remote
-- viewer's tier comes from the public speed). `speed` = the outgoing speed for Spike, the incoming one for Receive / Dig /
-- Dive. Block -> its soft blocker hold (blockHolds has the outcomes); unknown kinds -> 0.
local function baseHold(kind: string, tier: string, speed: number): number
	local imp = Config.Feedback.Impact
	local gradeName = if tier == "early" then "late" else tier
	local g = if (imp.Hold.Grade :: any)[gradeName] ~= nil
		then Tune.get(`Feedback.Impact.Hold.Grade.{gradeName}`)
		else nil
	local cap = Tune.get("Feedback.Impact.Hold.Cap")
	if kind == "Spike" then
		local p = FeedbackMath.spikePower(speed)
		local base, gain = Tune.get("Feedback.Impact.Hold.Base"), Tune.get("Feedback.Impact.Hold.PowerGain")
		return math.min(math.floor((base + gain * p) * (g or 1) + 1e-9), cap)
	elseif kind == "Set" or kind == "Feint" then
		return if tier == "perfect" then Tune.get("Feedback.Impact.Hold.SetPerfect") else 0
	elseif kind == "Receive" or kind == "Dig" or kind == "Dive" then
		local inc = Config.Feedback.Tiers.Incoming
		local s, hard = inc.SoftSpeed, inc.HardSpeed
		local v = finiteOr(speed, 0)
		local u = math.clamp((v - s) / math.max(hard - s, 1e-6), 0, 1)
		local w = u * u * (3 - 2 * u) -- ReceiveRecoil.weight's smoothstep (the recoil and the hold grow together)
		return math.min(math.floor(Tune.get("Feedback.Impact.Hold.Receive") * w * (g or 1) + 1e-9), cap)
	elseif kind == "Block" then
		return Tune.get("Feedback.Impact.Hold.Block.soft.Blocker")
	elseif kind == "Serve" or kind == "JumpServe" then
		local row = ((imp.Rows :: any).Serve :: any)[tier]
		return if row then math.min(row.HoldFrames, cap) else 0
	end
	return 0
end

-- T-188 part C: the frames `viewer` sees the toucher's body hold for a touch: baseHold x the viewer's factor, rounded
-- down (a 3-frame hold is 1 frame remotely, 2 for a teammate), never negative, never above Hold.Cap (baseHold).
function FeedbackMath.holdFrames(kind: string, tier: string, speed: number, viewer: Viewer): number
	local f = baseHold(kind, tier, speed) * viewerScale(viewer)
	return math.max(math.floor(f + 1e-9), 0) -- baseHold caps; every factor is <= 1
end

-- T-188 part C: a block's two holds for `viewer` (blocker frames, spiker frames): stuff 3 / 5 (the spiker longer), soft
-- 2 / 0, joust 4 / 4, each x the viewer's factor for that body (`blockerViewer` / `spikerViewer`: a body's own screen
-- sees it whole). Unknown outcome -> soft.
function FeedbackMath.blockHolds(
	outcome: string,
	blockerViewer: Viewer,
	spikerViewer: Viewer
): (number, number)
	local name = if (Config.Feedback.Impact.Hold.Block :: any)[outcome] ~= nil then outcome else "soft"
	local blocker = Tune.get(`Feedback.Impact.Hold.Block.{name}.Blocker`)
	local spiker = Tune.get(`Feedback.Impact.Hold.Block.{name}.Spiker`)
	return math.floor(blocker * viewerScale(blockerViewer) + 1e-9),
		math.floor(spiker * viewerScale(spikerViewer) + 1e-9)
end

-- T-188 part C: is a block a stuff (the ball sent down onto the hitter's side) or a soft touch? `vOut` = the ball's new
-- velocity, `blockerLook` = the blocker's facing (toward the net and the hitter). `joust` = both hands met it at once
-- (no source yet: BlockResolve has no joust outcome; the caller passes nil). Pure, public (every viewer agrees).
function FeedbackMath.blockOutcome(vOut: Vector3, blockerLook: Vector3, joust: boolean?): BlockOutcome
	if joust then
		return "joust"
	end
	local flat = Vector3.new(vOut.X, 0, vOut.Z)
	local look = Vector3.new(blockerLook.X, 0, blockerLook.Z)
	if vOut.Y < 0 and flat:Dot(look) > 0 then
		return "stuff"
	end
	return "soft"
end

-- A-268 (Q-211): the grade a touch's Impact is published with. A Block's row is its public outcome, never a timing
-- grade: "stuff" when `stuffed` (blockOutcome on the drawn ball), else "soft", for every viewer (own / teammate /
-- opponent; the stuff is public). Any other kind keeps `grade` unchanged (own graded press / echo, nil for others).
function FeedbackMath.blockGrade(kind: string, grade: string?, stuffed: boolean): string?
	if kind == "Block" then
		return if stuffed then "stuff" else "soft"
	end
	return grade
end

-- T-188 part C: anti-mash. A graded press at `at` less than Impact.MashWindow s after the previous graded press
-- (`lastAt`, nil = none) shows at most "good": a "perfect" becomes "good", anything else is kept. Feedback only.
function FeedbackMath.mashGrade(grade: string?, at: number, lastAt: number?): string?
	if
		grade == "perfect"
		and lastAt ~= nil
		and at - lastAt < Tune.get("Feedback.Impact.MashWindow")
		and at >= lastAt
	then
		return "good"
	end
	return grade
end

-- T-203 item 3 (A-192): the server's anti-mash for the PUBLIC perfect bit only. `book` = each player's last graded
-- touch time (server GameClock, the touch's own t), kept by BallService. Returns `grade` capped by mashGrade against
-- `id`'s previous graded touch and records `t` as the new last one. nil `id` (a launch) or nil `grade` (a bot, an
-- ungraded kind) neither caps nor records. The toucher's own grade and every gameplay rule never read this.
export type MashBook = { [number]: number }
function FeedbackMath.publicMash(book: MashBook, id: number?, grade: string?, t: number): string?
	if id == nil or grade == nil then
		return grade
	end
	local capped = FeedbackMath.mashGrade(grade, t, book[id])
	book[id] = t
	return capped
end

-- T-203 item 3: a player who left starts clean if they rejoin (BallService on PlayerRemoving).
function FeedbackMath.forgetMash(book: MashBook, id: number)
	book[id] = nil
end

-- T-188 part C: the server's echo `grade` of a press that anti-mash capped (`mashed`) is capped the same way.
function FeedbackMath.mashEcho(grade: string?, mashed: boolean): string?
	return if mashed and grade == "perfect" then "good" else grade
end

-- T-188 part C: the two-layer confirmation. "predict" = our input frame: the neutral thump + burst, nothing graded.
-- "echo" = the server's echo of our touch `echoDelay` s after the press: the grade colour and the callout, plus the
-- perfect layer (sparkle) unless the echo came later than Impact.EchoLate (a late sparkle reads as a second touch).
export type Layers = { thump: boolean, burst: boolean, grade: boolean, callout: boolean, sparkle: boolean }
function FeedbackMath.confirmLayers(stage: "predict" | "echo", echoDelay: number?): Layers
	if stage == "predict" then
		return { thump = true, burst = true, grade = false, callout = false, sparkle = false }
	end
	local d = finiteOr(echoDelay, math.huge)
	return {
		thump = false,
		burst = false,
		grade = true,
		callout = true,
		sparkle = d <= Tune.get("Feedback.Impact.EchoLate"),
	}
end

-- T-188 part A: an own touch with no prediction (a practice launch, a server-resolved block) plays whole on its echo:
-- the input frame's burst and the graded layers at once (the echo is its first frame, so the sparkle is in time).
function FeedbackMath.wholeLayers(): Layers
	return { thump = true, burst = true, grade = true, callout = true, sparkle = true }
end

-- T-262: a touch on the practice ball (local only: no server, no echo) is published on ContactFeedback.Impact exactly as
-- our own match touch is: the input frame's "predict" stage (neutral layers, no grade), then the graded "echo" stage at
-- once (echo delay 0: the sparkle is in time). `grade` = the grade the same press earns in a match (ActionController's
-- predictGrade, the server's TouchMath.gradeTouch rule, anti-mash capped; nil for an ungraded kind); `serve` = the
-- touch is the serve's contact (RallyAudio.isServeTouch on the practice toss): a spike off it shows the jump-serve rows.
export type Stage = { stage: "predict" | "echo", kind: string, grade: string?, layers: Layers }
function FeedbackMath.practiceStages(kind: string, grade: string?, serve: boolean?): { Stage }
	local impact = FeedbackMath.impactKind(kind, serve)
	return {
		{ stage = "predict", kind = impact, grade = nil, layers = FeedbackMath.confirmLayers("predict") },
		{ stage = "echo", kind = impact, grade = grade, layers = FeedbackMath.confirmLayers("echo", 0) },
	}
end

-- T-188 part C: the public perfect marker. After a PERFECT touch of an Impact.Marker kind (a dig or a set), the toucher's
-- teammates and spectators (`viewer` "teammate" / "spectator") see one tiny
-- silent sparkle at Impact.MarkerScale; the toucher (its own perfect layer is richer) and opponents see none. Returns
-- the sparkle's scale or nil. The grade text stays private (TouchCallout); this is shown after contact only.
function FeedbackMath.publicMarker(kind: string, grade: string?, viewer: Viewer): number?
	local imp = Config.Feedback.Impact
	if
		grade ~= "perfect"
		or (imp.Marker :: any)[kind] ~= true
		or (viewer ~= "teammate" and viewer ~= "spectator")
	then
		return nil
	end
	return imp.MarkerScale
end

return FeedbackMath
