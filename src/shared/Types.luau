--!strict
-- Shared type definitions, including every RemoteEvent payload (see Net.luau).

export type TeamId = "A" | "B"

-- T-048: "Toss" is a trajectory kind only (the floater serve toss); it is never sent as a touch request.
-- T-049: "JumpToss" likewise (the jump-serve toss, Toss feel); only its toucher may Spike / Feint it.
export type TouchKind =
	"Serve"
	| "Receive"
	| "Set"
	| "Spike"
	| "Feint"
	| "Block"
	| "Dive"
	| "Toss"
	| "JumpToss"

-- Lateral sinusoid added to a trajectory (floater wobble, curve techniques). GDD 3.1 / T-004.
export type Curve = {
	amplitude: Vector3,
	frequency: number,
	phase: number,
}

export type MatchStateName =
	"Lobby"
	| "TeamSelect"
	| "PreServe"
	| "Serving"
	| "Rally"
	| "PointScored"
	| "MatchEnd"

-- Remote payloads ----------------------------------------------------------------------------------

-- Server -> all clients, whenever the ball gets a new trajectory (ARCHITECTURE 3.2).
-- The remote fires with nil instead of a payload when the ball is removed (BallService:Clear).
export type BallTrajectoryPayload = {
	p0: Vector3,
	v0: Vector3,
	t0: number, -- server time (workspace:GetServerTimeNow())
	curves: { Curve }?,
	gravity: number, -- T-016, studs/s^2 of this trajectory (Config.Ball.Gravity x (1 + BallFeel Spin), T-155)
	drag: number, -- T-016, linear air drag k (0 = plain parabola)
	kind: TouchKind,
	toucher: number?, -- UserId of last toucher; nil for debug launches
	requestTime: number?, -- R-005: raw clientTime of the touch request this answers; nil for bounces/tape/drop/launches
	serve: boolean?, -- T-048: true on a serve's trajectory (and its net bounces / tape / drop); nil otherwise
	serverResolved: boolean?, -- T-089: true on a Block the server resolved on the hitter's rewound path (BlockResolve); nil otherwise
	-- R-062: on that server-resolved Block only, the accepted spike it stopped (never broadcast on its own), so clients
	-- play the hitter's swing and draw contact -> entry. Untrusted shape on the client: BlockReveal.spikeFromPayload.
	spike: ResolvedSpikePayload?,
	-- R-038 slice 5 (A-112): true on a Stillpoint freeze's own timeout / "left" drop (BallSim.dropAt at the frozen instant);
	-- nil otherwise. Clients treat anything but `true` as false (FreezePredict.isFreezeDrop).
	freezeDrop: boolean?,
	-- T-165 part 1: only on the toucher's own copy of its pressed touch's echo (Receive / Set / Spike / Feint, a jump
	-- serve's spike included): how well the press was timed (TouchMath.timingGrade). Every other client, the replay
	-- recorder and a spike the server blocked on its rewound path (R-062) get none. Feedback only.
	grade: ("early" | "good" | "perfect" | "late")?,
	-- T-188 part C: true on every client's copy when the toucher's Receive / Set was graded perfect
	-- (FeedbackMath.publicPerfect): teammates and spectators draw the tiny public marker after the contact. nil
	-- otherwise. Untrusted on the client: anything but `true` is false.
	perfect: boolean?,
	-- R-243: true on a net bounce / tape / antenna drop that replaced another path (T-268 T2: a touch from before the
	-- event may still undo it); nil otherwise. The toucher's client keeps its pending prediction over it
	-- (Reconcile.keepPrediction). Server -> client: anything but `true` is false.
	undoable: boolean?,
}

-- R-062: the spike / feint a server-resolved block stopped (fields as in BallTrajectoryPayload).
export type ResolvedSpikePayload = {
	p0: Vector3,
	v0: Vector3,
	t0: number, -- the hitter's contact time
	curves: { Curve }?,
	gravity: number,
	drag: number,
	kind: TouchKind, -- "Spike" or "Feint"
	toucher: number, -- the hitter's UserId (negative for a bot)
	requestTime: number?, -- the spike request's raw clientTime (the hitter's client recognises its own spike); nil for a Stillpoint pick
}

-- Client -> server. Every field is untrusted and must be type-checked and clamped (ARCHITECTURE 3.4).
-- T-015/T-018/T-019/T-023/T-024: kinds "Receive", "Set", "Spike", "Feint", "Block" and "Dive" are handled so far; `aim` is the camera LookVector (its pitch picks the pass distance).
export type TouchRequestPayload = {
	kind: TouchKind,
	aim: Vector3,
	charge: number, -- 0..1 (Receive / Spike charge; Set, Block and Dive send 1; Feint sends the charge it had, unused)
	clientTime: number, -- client's estimate of server time at the touch
	setBack: boolean?, -- T-018: kind "Set" only; true = back set (R), false / nil = forward set (F)
	-- T-096 part 1: kind "Set" only: the held set charge 0..1 (clamped; NaN / inf / non-number = dropped). Present = the
	-- player's set (T-096 part 1b: camera look x lerp(MinSpeed, MaxSpeed, charge), TouchMath.buildSet); nil = the legacy set (bots, old clients).
	setCharge: number?,
	-- T-109: kind "Block" only: the held lean side at the contact (-1 = A, 0 = upright, +1 = D; TouchMath.blockLeanAt)
	-- and the game time that side began (needed when non-zero). Anything but exactly -1 / 0 / 1 drops the request.
	lean: number?,
	leanAt: number?,
	-- T-019 / A-020: every touch kind: the hitter's HumanoidRootPart CFrame on its own screen when it fired. The server's
	-- copy of a client-owned character trails it (~0.23 s measured mid-jump), so the server checks this against its
	-- history (TouchMath.rootPlausible) and then uses it for the hitbox instead of the lagging rewound sample.
	root: CFrame?,
}

-- Server -> requesting client when a touch is invalid, so it can cancel FX.
-- Reasons (T-015): "unsupported_kind", "no_ball", "stale", "no_character", "not_grounded", "not_in_stance",
-- "out_of_range"; T-019: "not_airborne", "root_mismatch"; T-023: "too_far_from_net", "not_blocking", "wrong_direction",
-- "already_blocked"; T-024: "not_diving", "dive_used"; T-048: "toss", "not_toss", "airborne", "foot_fault";
-- R-086: "own_touch" (a second press on our own touch within Net.OwnRetouchGuard; no fault).
export type TouchRejectedPayload = {
	kind: TouchKind,
	clientTime: number,
	reason: string,
}

-- Server -> all clients: full snapshot so late joiners resync (ARCHITECTURE 4).
export type MatchStatePayload = {
	state: MatchStateName,
	score: { A: number, B: number },
	setsWon: { A: number, B: number },
	servingTeam: TeamId?,
	server: number?, -- UserId of serving player
	touches: number, -- touches by the side currently in possession
	timer: number?, -- seconds remaining in a timed state
}

-- Server -> owning client: authoritative player state.
export type PlayerStatePayload = {
	stamina: number,
	zonePoints: number,
	zoneActive: boolean, -- HUD (fill animation); prediction uses zoneUntil
	zoneUntil: number?, -- R-037: Zone end (game time) while active; clients judge Zone.activeAt(zoneUntil, GameClock.now())
	sprinting: boolean, -- server's view; forced false when stamina hits 0 (T-009)
	at: number?, -- R-040: game time of `stamina` (the send tick); the client predicts from here (Stamina.predict)
	lastSpendAt: number?, -- R-060: game time of the server's last spend; client regen starts RegenDelay after it
	-- T-193: this rally's receive-error seed and the owner's accepted receives so far this rally; the client predicts
	-- its receive error with ReceiveSeed.errorDeg(receiveSeed, receiveCount, max). Owner only. Untrusted shape on the
	-- client (ReceiveSeed.validSeed / validCount).
	receiveSeed: number?,
	receiveCount: number?,
}

-- Client -> server, sent only when a field changes (T-009). Untrusted: the server type-checks every field.
-- `jumpCharge` is set only on the message sent when the jump key is released (0..1, clamped by the server);
-- the server charges the jump (T-253 part B: Stamina.spendForJumpBonus of jumpCharge's bonus) when it sees the character
-- leave the ground.
-- `bumpStance` (T-015): bump stance held on the ground; TouchService requires it for a Receive.
-- `blocking` (T-023): RMB held with block intent (pressed while no spike charge was running); TouchService requires it
-- for a Block (and checks airborne + net distance itself).
-- `diveAt` (T-024): set only on the message sent when a dive starts: the client's estimate of the server time it
-- started. The server clamps it to [now - Net.MaxRewind, now], spends Stamina.DiveCost (refuses if short or still in
-- the previous dive) and opens the dive window for TouchService.
-- `diveDir` (A-025): sent with `diveAt`, the dive direction (horizontal unit vector). The server validates it
-- (DiveMath.validDirection; invalid -> the whole message is dropped) and uses it to accept dive touches whose root is
-- near the predicted lunge path.
-- `pose` / `poseCharge` (T-044): the sender's hold pose (PoseMath.NetPoses) and its charge. The server validates them
-- (PoseMath.validNetPose; an unknown pose is ignored, the charge clamped 0..1) and sets the character attributes
-- NetPose / NetPoseCharge that other clients animate from.
-- Client -> server (R-064), at most Config.Net.RootReportRate / s plus take-off / touchdown edges: the local
-- character's HumanoidRootPart CFrame at GameClock.now() (HistoryStamp validates and stores it), plus (R-073) the
-- block flags at that instant; an edge report goes out when blockHeld changes, too.
export type RootReportPayload = {
	clientTime: number,
	root: CFrame,
	airborne: boolean?, -- R-073: the Humanoid is Jumping / Freefall at clientTime (HistoryStamp.stampFlag)
	blockHeld: boolean?, -- R-073: ActionController:IsBlockHeld() at clientTime (= Net.ActionState.blocking, stamped)
	lean: number?, -- R-087 (T-109): the block lean side -1 / 0 / 1 held at clientTime (HistoryStamp.parse refuses others)
}

export type ActionStatePayload = {
	sprinting: boolean,
	recharging: boolean,
	bumpStance: boolean,
	blocking: boolean,
	jumpCharge: number?,
	-- T-253 part B: with jumpCharge, the root's flat speed at the Space press (studs/s; its running bonus). The server
	-- clamps it to the sprint and shows it to others as the character's NetJumpPress (their drawn float).
	jumpPressSpeed: number?,
	diveAt: number?,
	diveDir: Vector3?,
	pose: string?,
	poseCharge: number?,
}

-- Server -> one client (R-040): an action the client already played was refused. "Dive": `at` echoes the
-- claimed diveAt from Net.ActionState so the client cancels that dive (DiveMath.isRefusalOf), not a later one.
-- T-253 part B "Jump" (reason "lockout"): a take-off inside Jump.Lockout; `at` = the server time it was seen. The jump
-- already happened client-side, so the client only logs it.
export type ActionRejectedPayload = {
	kind: "Dive" | "Jump",
	reason: string,
	at: number,
}

-- Client -> server (T-048): toss the held serve ball. Untrusted: the server checks `kind` ("Floater" or "Jump" (T-049)),
-- that this player holds the ball, is grounded, and a rate limit. R-043: `root` = the client's own root CFrame and
-- `clientTime` = game time of the press; the toss is built from `root` if it agrees with the server's history sample at
-- that time (distance and facing, TouchMath.tossRoot), else from the sample.
export type ServeTossPayload = {
	kind: string,
	clientTime: number,
	root: CFrame,
}

-- Server -> one client (R-043): turn your character to face the flat direction `look` (practice serve spot). The client
-- owns its root, so a server PivotTo alone doesn't stick the facing.
export type FaceRequestPayload = {
	look: Vector3,
}

-- Client -> server (T-067): use the technique in `slot` (1 = Stillpoint for now). Untrusted; same `clientTime` (game
-- time) / `root` rules as a TouchRequest. The server rate-limits it and answers with TechniqueResult.
export type TechniqueRequestPayload = {
	slot: number,
	clientTime: number,
	root: CFrame?,
}

-- Server -> the requesting client (T-067): "accepted" or a rejection reason, and the cooldown left (game seconds).
-- R-041: kind = "pick" for the answer to a Net.StillpointPick (result "picked" or the rejection reason); nil = activation.
export type TechniqueResultPayload = {
	technique: string,
	kind: string?,
	result: string,
	cooldownLeft: number,
	clientTime: number?, -- R-038: the activation request's clientTime echoed (a number in the request), so the hitter's
	-- predicted freeze knows the answer is for its press
}

-- R-042: a held root at the freeze: its position and the velocity it gets back at the unfreeze.
-- R-042 / R-048: one actor (player, bot or practice dummy) as the server holds it at the freeze; the map and a bot's
-- pick build their defenders only from these (StillpointMath.defendersFromPayload).
export type FreezeDefender = {
	pos: Vector3, -- root position
	vel: Vector3, -- root velocity after the unfreeze (zero when it stands / is anchored)
	facing: Vector3?, -- R-048: flat facing (root LookVector)
	airborne: boolean?, -- R-048: airborne at the freeze (receive box off; moves along vel)
	block: boolean?, -- R-048: block box active (TouchMath.blockActive on the server)
	zoneUntil: number?, -- R-048: game time its Zone ends (0 / nil = none)
	standY: number?, -- R-048: standing root height (an airborne one lands there)
	run: boolean?, -- T-241: airborne on a running jump (its own float, Jump.RunFloatGravityCut); nil = standing
	lean: number?, -- T-104 part 2: the block lean side held at the freeze (-1 / 0 / 1; nil = upright)
	-- T-104 part 2: a bot's block glide after the freeze: the flat velocity steers toward each target from `at` s after
	-- the freeze (JumpMath.steer, Bot.AirAccel); nil = vel kept (BotDriver.glideView)
	steer: { { at: number, target: Vector3 } }?,
	-- T-092: mid-dive at the freeze: the dive's game-time start, its flat unit direction, the root at the start
	-- (StillpointMath.parseDive validates it; the map draws the dive box while DiveMath.inHitWindow holds)
	dive: { at: number, dir: Vector3, start: Vector3 }?,
}

-- Server -> all (T-067 Stillpoint). active = true at the freeze (hitter, ball position held, real server untilT);
-- active = false at the unfreeze with the reason ("timeout" | "pick" | "left" | "practice") and the frozen duration.
export type FreezePayload = {
	active: boolean,
	hitterId: number,
	contactPos: Vector3,
	untilT: number,
	side: number?, -- T-068: X sign of the hitter's court (-1 = A, +1 = B); the map covers the other half
	power: number?, -- T-068: the pick's spike power (1 x the hitter's Zone power at the freeze)
	gameT: number?, -- R-041: the held game instant (defenders' NetZoneUntil is compared with it)
	defenders: { [string]: FreezeDefender }?, -- R-042 / R-048: every other actor by tostring(UserId) (dummies "dummy:<name>")
	pressT: number?, -- R-038: the game time the hitter pressed (the accepted request's clamped clientTime)
	shift: number?, -- R-038: gameT - pressT; the live path was re-issued this much later (contactPos = the ball at pressT)
	hitterRoot: CFrame?, -- R-038 slice 3: where the server holds the human hitter (his root at pressT); nil = a bot hitter
	reason: string?,
	duration: number?,
	endReal: number?, -- R-246: the real time the freeze ended at (a stamped pick: its clamped click time)
}

-- Client -> server (T-068): the frozen hitter's Stillpoint pick, a floor point in the opponent's court (the client sends
-- the clicked cell's centre). Untrusted: the server checks sender, time, a finite in-court target and a legal path.
export type StillpointPickPayload = {
	target: Vector3,
	-- R-246: GameClock.realNow() at the click (untrusted: StillpointMath.pickStamp; missing -> unfreeze at receipt). The
	-- pick's spike broadcast echoes it as requestTime (the hitter's prediction answer).
	clientTime: number?,
}

-- Client -> server (T-068 / T-082): the practice opponents on side B, PracticeMath.Opponents ("Off" | "Dummies" | "Bots1" |
-- "Bots3" | "Bots6"). Key 4 cycles them. Untrusted: the server checks `mode` is one of them. Practice only.
export type PracticeDummiesPayload = {
	mode: string,
}

-- Client -> server (T-118, GDD 2b): the owner sets a player's role. Untrusted: RoleRules.parseCommand accepts only
-- exactly these three keys, kind "role", an integer userId and role "Player" | "Spectator"; anything else is logged
-- and dropped, and a non-owner's message is refused (`owner_only`).
-- T-120 part A: or the owner's Bug! button, exactly { kind = "mark", note? } (note <= 80 UTF-8 characters, no control
-- characters); one mark per Config.Roles.MarkInterval per sender (the server allows Net.MaxRewind of clock jitter, R-120).
-- Server -> owner: { kind = "marked", recorded, reason? }; every mark is answered, a refusal too (R-120).
export type OwnerCommandPayload =
	{
		kind: "role",
		userId: number,
		role: "Player" | "Spectator",
	}
	| {
		kind: "mark",
		note: string?,
	}
	| {
		-- T-224: the owner locks a player to a court spot 1..6 (RoleRules.SPOT_TO_REAL); "none" unlocks (RoleRules.parseCommand)
		kind: "spotlock",
		userId: number,
		spot: number | "none",
	}

export type OwnerMarkReply = {
	kind: "marked",
	recorded: boolean,
	reason: "rate_limited"?, -- R-120: set (with recorded = false) when the server refused the mark as too soon
}

-- Client -> server (T-136): call the set. Untrusted: SetCallRules.parse accepts only a table whose `tempo` is "Quick" |
-- "Medium" | "High" (else refused "malformed"); one request per Config.SetCall.MinInterval per player ("rate"); the
-- team, row and rally window come from the server's own state (SetCallRules.window), never from the payload.
export type SetCallRequestPayload = {
	tempo: string,
}

-- Server -> the caller's team only (T-136): the team's active call (nil = cleared, with why), or to the caller alone a
-- refusal (`refused` = a SetCallRules.REASON_TEXT key). `side` = the team's court side (X sign) for SetCall.target;
-- `note` = the bot setter's fall-back ("Called Quick → Medium").
export type SetCallPayload = {
	-- T-230: `point` = the bot setter's planned contact point (SetCall.Info.point), nil before it plans / on "no set"
	-- A-232: `human` = the team's setter for that ball is a human, `open` = SetCallRules.replanNow now (the disc at
	-- SetCall.target while both, when there is no `point`)
	active: {
		caller: number,
		name: string,
		tempo: string,
		side: number,
		note: string?,
		point: Vector3?,
		human: boolean?,
		open: boolean?,
	}?,
	cleared: string?,
	refused: string?,
}

-- Client -> server (T-013): choose the practice ball machine mode. Untrusted: the server checks `mode` is one of
-- PracticeMath.Modes ("Off" | "Receive" | "Set" | "Spike" | "Block" | "Serve").
export type PracticeCommandPayload = {
	mode: string,
}

-- Client -> server (T-031): change one live tuning value (`path` in TuneList, `value` a finite number) or reset one path /
-- "all". Untrusted: the server checks Tune.canEdit, every field's type and a per-player rate limit; Tune.set clamps.
-- R-183: `seq` (optional, a whole number >= 1) asks for a TuneAckPayload answer.
export type TuneRequestPayload = {
	path: string?,
	value: number?,
	reset: string?,
	seq: number?,
}

-- Server -> the requesting client, on Net.TuneRequest (R-183): the answer to the request with this `seq`. result
-- "applied" | "clamped" (value = what is stored) | "refused" (reason "owner" | "disabled" | "rate" | "payload" | "range").
-- Untrusted on the client only in shape: shared/TuneSync ignores anything that isn't an answer to its own seq.
export type TuneAckPayload = {
	seq: number,
	result: string,
	reason: string?,
	path: string?,
	value: number?,
}

-- Server -> all (T-031): every live override ({ [TuneList path]: value }); empty = all Config defaults. Clients only
-- Tune.applySnapshot it. Sent on every change and to each player on join.
export type TuneStatePayload = { [string]: number }

-- Roblox requires a module to return exactly one non-nil value; this module only exports types.
return {}
