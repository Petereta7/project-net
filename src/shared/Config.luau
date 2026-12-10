--!strict
-- All gameplay tunables (GDD "TUNE" values) live here and nowhere else.
-- Units: studs, seconds, stamina points, multipliers. Each value cites its GDD / ARCHITECTURE source.
-- The whole table is deep-frozen; tests that need different values inject them (see T-004).

local function deepFreeze<T>(value: T): T
	local t = value :: any
	for _, child in t do
		if type(child) == "table" and not table.isfrozen(child) then
			deepFreeze(child)
		end
	end
	table.freeze(t)
	return value
end

local Config = {
	Debug = {
		ShowHitboxes = true, -- T-022, client draws every touch hitbox of every character (human: on all the time for now)
		ShowTouchReadout = true, -- T-029, practice/debug touch readout (shown only while Practice.Enabled too)
		ReadoutLines = 5, -- T-029, lines kept in the readout (newest on top)
		ReadoutLateWindow = 0.5, -- T-029, s: a whiff within this long after the ball left the hitbox reads "late <ms>"
		AllowLiveTuning = true, -- T-031 / T-126: true = the owner (Config.Owner.UserId) may use Tuning and the Hitbox editor in a live server (this server only)
		RecordMatches = true, -- T-084 spec 3 / R-055, Studio only: RecorderService keeps a MatchLog of every Bots-mode match (NetDebug.RecorderDump)
		PerfProbe = false, -- T-139: true = per-frame handlers get MicroProfiler labels (Ctrl+F6) in a live server / client too (Studio always has them)
	},

	-- R-183: live tuning requests (TuneService / shared TuneSync; tool settings, not gameplay). The server answers every
	-- TuneRequest; the client queues, paces and re-sends so none is lost.
	TuneSync = {
		ServerRate = 20, -- TuneRequests per player per 1 s window TuneService applies; past it the answer is "refused: rate"
		ClientRate = 15, -- TuneRequests the client sends in any 1 s (under ServerRate: arrival jitter can bunch them)
		RetryDelay = 0.3, -- s the client waits after a "rate" refusal before it re-sends
		AckTimeout = 3, -- s with no answer before the client re-sends a request
	},

	-- T-086 / GDD 3.14: round replays. The server records every Heartbeat of a practice / Bots round (ReplayTrack) and keeps
	-- them for this session; only the viewer sees a replay.
	Replay = {
		Enabled = true, -- T-086, ReplayService records rounds in practice / Bots modes
		MaxRoundSeconds = 120, -- T-086 TUNE, s of real time: a longer round is cut off there and flagged truncated
		TailSeconds = 1.5, -- T-086 TUNE, s: recording runs on this long after the point
		MaxRounds = 50, -- T-086, rounds kept in server memory (oldest evicted first)
		MaxBytes = 16 * 1024 * 1024, -- T-086, total bytes of stored rounds (oldest evicted first)
		SendBytesPerSecond = 48000, -- T-086 TUNE, ReplayFetch pacing per player
		ChunkBytes = 16384, -- T-086, bytes per ReplayFetch chunk
		RequestsPerSecond = 2, -- T-086, ReplayList / ReplayFetch / ReplayState requests per player per second
		Speeds = { 0.25, 0.5, 1, 2 }, -- T-086, playback speeds (ReplayClock.setSpeed snaps to these)
		-- T-087 replay client (cosmetic / UI, real time; not gameplay, so not in TuneList)
		FetchTimeout = 6, -- s without a chunk (or a list answer) -> the download is dropped, toast "replay expired"
		BufferSeconds = 2, -- T-087, s of the round downloaded before playback starts at frame 1 (the rest keeps arriving)
		StepRepeatHz = 10, -- held , / . steps per second (the first one on the press)
		AnimPreroll = 2, -- s of game time re-animated before a seeked frame (> the longest one-shot, 1.4 s)
		AnimCheckpointEvery = 15, -- T-087 step 3 (A-063): frames between replay animation checkpoints (a seek steps <= 14)
		AnimWarmBudget = 0.004, -- T-087 step 3: s of real time per render frame spent filling checkpoints in the background
		FreeCamSpeed = 40, -- studs/s, base fly speed (the scroll wheel scales it)
		FreeCamFastMul = 3, -- x speed while Shift is held
		FreeCamSlowMul = 0.25, -- x speed while Ctrl is held
		FreeCamWheelStep = 1.25, -- x base speed per wheel notch
		FreeCamMinSpeed = 5, -- studs/s
		FreeCamMaxSpeed = 200, -- studs/s
		FreeCamMargin = 40, -- studs past the court lines on X / Z the camera may go
		FreeCamMinHeight = 1, -- studs above the floor
		FreeCamMaxHeight = 80, -- studs above the floor
		FreeCamStartHeight = 25, -- studs above the floor at the start
		FreeCamStartBack = 12, -- studs behind the serving team's baseline at the start
		FreeCamDegreesPerPixel = 0.25, -- mouse look rate
	},

	-- T-120 part C: live match recording (every match on the published game) to DataStore NetMatchRecordings v1,
	-- read back by tools/live_fetch + tools/live_report. Tooling, not gameplay: not in TuneList.
	Recording = {
		Live = true, -- T-120, RecorderService records in live servers too (Studio keeps the NetDebug dump unchanged)
		TrackHz = 10, -- T-120, position-track samples per second (every player + bot root, facing, state, the ball)
		TrackBlockSamples = 100, -- T-120, samples per `track` line (one line stays far under ChunkBytes)
		FlushSeconds = 60, -- T-120, s of real time between chunk writes (plus match end and BindToClose)
		ChunkBytes = 1000000, -- T-120, bytes of MatchLog text per DataStore chunk at most
		ValueLimitBytes = 4194304, -- T-120, the DataStore value limit (4 MB)
		ValueMargin = 2, -- T-120, x: a stored (JSON-encoded) chunk stays under ValueLimitBytes / ValueMargin
		KeepDays = 7, -- T-120, days of recordings kept; the server-start sweep removes older day keys
		SweepLookbackDays = 30, -- T-120, days before the kept window the sweep looks at (one sweep per server start)
		CloseBudgetSeconds = 25, -- T-120, s BindToClose may spend flushing (Roblox allows 30)
		MaxPendingChunks = 32, -- T-120, chunks queued for writing at most; the oldest is dropped (logged) past it
		RetryMinSeconds = 1, -- T-120, s: first backoff after a failed write (doubles per try)
		RetryMaxSeconds = 60, -- T-120, s: backoff cap
		MaxWriteAttempts = 6, -- T-120, tries per chunk before it is dropped (logged)
		IndexMaxEntries = 2000, -- T-120, matches kept in one day's index (the oldest drop out of the index past it)
		-- R-123: a day cap on what all servers together write (stored = JSON-string bytes of the chunk texts, per UTC day).
		-- Data store storage is per experience and shared with SettingsService (create.roblox.com "Error codes and
		-- limits", updated 2026-11-24: "Total latest version storage limit = 500 MB + 1 MB x lifetime user count",
		-- compressed size). KeepDays x MaxBytesPerDay = 112 MB <= 25 % of the 500 MB base (our count is uncompressed, so
		-- it overestimates). Over the cap a match keeps its events and stops writing track lines; at
		-- EventsStopFactor x the cap it stops writing chunks. A Bug! mark still gets MarkTrackSeconds of track each side.
		MaxBytesPerDay = 16000000,
		EventsStopFactor = 1.25, -- R-123, x MaxBytesPerDay: past it even the events stop (index writes go on)
		MarkTrackSeconds = 10, -- R-123, s of track kept before and written after a Bug! mark, over the cap too
		-- T-139 part 2: one `perf` line per PerfSeconds of real time in a recorded match (server Heartbeat step p50 / p99 /
		-- max ms + every player's last client report: frames, spike frames > PerfSpikeMs, worst frame ms, memory MB).
		PerfSeconds = 60, -- T-139, s of real time per perf line; each client reports once per PerfSeconds too
		PerfSpikeMs = 50, -- T-139, ms: a client frame longer than this is a spike frame
		PerfMinGapSeconds = 30, -- T-139, s: the server takes at most one client perf report per player per this
		PerfMaxSamples = 20000, -- T-139, server step samples per line at most (~5.5 min at 60 Hz; max / n count on past it)
		PerfMaxFrames = 60000, -- T-139, frames per client report at most (1000 fps for a minute); more = dropped
		PerfMaxFrameMs = 600000, -- T-139, ms: a client worst frame above this (10 min) = dropped
		PerfMaxMemoryMb = 65536, -- T-139, MB: a client memory figure above this = dropped
	},

	Ball = {
		Gravity = 80, -- GDD 3.1, studs/s^2 pulling along -Y
		Drag = 0.2, -- T-155 TUNE (GDD 3.1b one ball), 1/s: the one linear air drag every touch flies with (x TimeScale); BallFeel.<kind>.Drag overrides it only for Spike / Serve (and the Toss, not a touch)
		NetDamping = 0.3, -- T-006 TUNE, X velocity is reflected and multiplied by this on a net hit
		TapeDamping = 0.55, -- T-014 TUNE, ball grazing the tape: horizontal velocity and max(vy, 0) multiplied by this
		Diameter = 1.875, -- T-141 human: 25 % bigger (was 1.5). T-006 / T-010, studs; floor contact, antenna / tape clearance and every touch hit test (+ radius) use radius = Diameter / 2. Config only (not TuneList): client parts are sized once at creation and ~25 modules read it directly
		TouchRefDiameter = 1.5, -- T-141 / A-140: the ball size the Set box (R-007) and Spike sphere (T-019) were tuned at. They test the ball centre, so they grow by (Diameter - this) / 2 (TouchMath.touchGrowth), like every other touch's radius term. Not in TuneList
		TimeScale = 0.85, -- T-155 (BALL_PHYSICS 5: the tap-set clip's 0.95 s round trip; was 0.7, T-140 human 30 % slower; 1 before that): same paths, every flight 1 / 0.85 as long. BallSim.feelFor gravity x s^2 / drag x s, Config ball flight times / s (BallSim.flightTime), ball speeds x s (BallSim.ballSpeed); characters never scaled
		ShowLandingMarker = true, -- T-006, client shows the predicted landing point (testing aid)
		ShowShadow = true, -- T-030, client draws a dark disc on the floor under the ball (height cue)
		ShadowScaleLow = 1.2, -- T-030 TUNE, shadow diameter / ball diameter with the ball on the floor
		ShadowScaleHigh = 6, -- T-154 TUNE (was 0.6), shadow diameter / ball diameter at ShadowFadeHeight and above: a high ball casts a large, faint circle (~11 studs) that shrinks to a small dark spot at contact
		ShadowTransparencyLow = 0.35, -- T-030 TUNE, shadow transparency with the ball on the floor
		ShadowTransparencyHigh = 0.8, -- T-030 TUNE, shadow transparency at ShadowFadeHeight and above
		ShadowFadeHeight = 30, -- T-030 TUNE, studs of ball height (above floor contact) where the shadow stops growing / fading (T-154)
		ReconcileTime = 0.1, -- T-017 TUNE, s: drawn ball blends from the local prediction to the server's path (smoothstep)
		PredictionTimeout = 1, -- T-017, s: no server answer to a predicted touch by then -> blend back to the server's path
		ResolvedBlockBlend = 0.3, -- R-062 TUNE (netcode, not in TuneList like ReconcileTime), s: a server-resolved block's drawn ball catches up from where it was drawn onto the block path (BlockReveal)
		-- R-072 follow-up (A-064) TUNE (netcode render, not in TuneList, like ResolvedBlockBlend): after another actor's
		-- touch the ball is drawn up to the touch's lateness behind real time (BallTimebase), so it turns at the drawn
		-- contact instead of catching up. The delay is at most RemoteDrawCatchUp x the time before the ball could be within
		-- RemoteDrawNear studs of the local root (closing at Movement.SprintSpeed), so it is 0 for every touchable ball
		-- (RemoteDrawNear covers every hitbox reach: BallTimebase.spec checks it).
		RemoteDrawDelayMax = 0.25, -- s, = Net.MaxRewind: the most a remote touch is drawn behind
		RemoteDrawNear = 18, -- studs
		RemoteDrawCatchUp = 0.5, -- s of delay removed per s of approach: the drawn clock runs at <= 1.5x while it catches up
		-- R-164 (A-122) TUNE: an R-072 catch-up's sideways part (off the new path's direction) is gone after this many
		-- drawn frames (linear); the along part keeps ReconcileTime. Drawn position only, never the drawn clock.
		SideCatchupFrames = 2, -- frames (0 = gone on the first frame)
		RemoteDrawSlowDown = 0.15, -- s of delay regained per s out of reach (toward the last remote lateness): >= 0.85x; 0 = never
		BounceRestitution = 0.55, -- T-020 TUNE, dead ball (cosmetic): rebound vy = -vy x this at each floor contact
		BounceFriction = 0.82, -- T-020 TUNE, dead ball: horizontal velocity x this at each floor contact
		BounceStopSpeed = 2, -- T-020 TUNE, studs/s: a rebound slower than this switches the dead ball to rolling
		RollDeceleration = 12, -- T-020 TUNE, studs/s^2: rolling dead ball slows by this until it stops
	},

	-- GDD 3.1b one ball (T-155; was per-touch GravityScale / Drag, T-016): every touch flies with Ball.Gravity and
	-- Ball.Drag. Spin (TUNE) = extra downward pull while that path lasts, a fraction of Ball.Gravity (topspin; 0 = none):
	-- gravity = Ball.Gravity x (1 + Spin) (BallSim.feelFor). Serve 0.05 / Block 0.35 / Feint 0.15 = the old GravityScale
	-- - 1; the Spike's Spin -0.0409 / Drag 0.2398 are fitted (T-226, below). Drag (1/s) here is an optional override of
	-- Ball.Drag, kept only on Spike and Serve (and the Toss).
	BallFeel = {
		Default = { Spin = 0 },
		Serve = { Spin = 0.05, Drag = 0.20 },
		Receive = { Spin = 0 }, -- was GravityScale 0.95, Drag 0.22
		Set = { Spin = 0 }, -- was GravityScale 0.82, Drag 0.12
		-- T-226 (human 9:02 / 9:22 / 9:33 AM PST Dec 6): fitted (tests/SpikeBallFit, tools/spike_ball_fit) with
		-- Spike.MaxSpeed to his two timed full spikes from a full jump's apex hand (y 19.0) on our baseline: level -> 4
		-- studs behind their baseline (126 studs) in 0.83 s; straight up -> back on the floor in 5.24 s. The Spin is a
		-- little NEGATIVE (gravity x 0.959: slightly lighter than the plain ball) and allowed (TuneList Spike.Spin >= -0.5);
		-- with Spin held at 0 the 5.24 s timing misses by 0.29 s. Was Spin 0.45, Drag 0.65.
		Spike = { Spin = -0.0409, Drag = 0.2398 },
		Feint = { Spin = 0.15 }, -- drag was 0.30
		Block = { Spin = 0.35 }, -- drag was 0.35
		Dive = { Spin = 0 }, -- was GravityScale 0.90, Drag 0.20
		Toss = { Spin = 0, Drag = 0 }, -- T-048: the serve toss (a trajectory kind, never a touch): a plain parabola, as before
	},

	Movement = {
		WalkSpeed = 16, -- GDD 3.2, studs/s
		SprintSpeed = 24.4, -- T-065 human: SPIKED baseline to baseline in 5 s sprinting, round(Court.Length / 5, 0.1) (was 24); GDD 3.2, studs/s
		BumpStanceSpeedMultiplier = 1, -- T-247 human 10:05 PM Dec 7, was 0.6: bump stance doesn't slow you (walk or sprint as usual); key kept for a re-tune. GDD 3.2
	},

	Stamina = {
		Max = 100, -- GDD 3.2
		SprintCostPerSecond = 12.3, -- T-069 human: SPIKED video, sprint drains 100 in 8.16 s / refills in 16.4 s after ~0.3 s (was 12); GDD 3.2
		JumpCost = 8, -- GDD 3.2 / 3.3, base cost
		JumpChargeCost = 4, -- GDD 3.3, extra stamina x charge (0..1)
		JumpBaseCost = 9, -- T-253 B amendment (SPIKED): a jump costs this + its charge bonus (0..6 studs), a cancel nothing (Stamina.jumpSpend; wired next slice)
		JumpShortBonusCap = 1, -- T-253 B amendment (SPIKED): short of the cost, stamina -> 0 and the charge bonus is capped at this (studs)
		SpikeCost = 10, -- GDD 3.2
		BlockCost = 6, -- GDD 3.2
		DiveCost = 15, -- GDD 3.2
		SetCost = 4, -- GDD 3.2
		ReceiveCost = 3, -- GDD 3.2
		RegenPerSecond = 7.015, -- T-222 human 8:34 AM Dec 6: +15 %, was 6.1 / 30 (empty -> full in ~14.3 s after the delay, was 16.4). T-069 human: SPIKED video, sprint drains 100 in 8.16 s / refills in 16.4 s after ~0.3 s (was 10); GDD 3.2
		RegenDelay = 0.3, -- T-069 human: SPIKED video, sprint drains 100 in 8.16 s / refills in 16.4 s after ~0.3 s (was 1); GDD 3.2, seconds without spending before regen starts
		RechargePerSecond = 60, -- T-253 part C (SPIKED client dump: +1 a 60 fps frame, 0 -> 100 in 1.667 s), was 34.5 (T-222: 30 x 1.15). GDD 3.2, while holding Recharge (rooted)
		ExhaustedPowerMultiplier = 0.7, -- GDD 3.2, power of actions at 0 stamina
	},

	Jump = {
		ChargeTime = 0.33, -- T-246 human 10:02 PM Dec 7 (measured), was 0.5; GDD 3.3, seconds for charge 0 -> 1
		-- T-057 human: no player-height scaling anywhere (movement speeds don't depend on body height either).
		-- T-061 human: SPIKED 7 ft. Standing jumps use Min/MaxHeight, running jumps (sprinting at take-off, see
		-- RunSpeedThreshold) use RunMin/RunMaxHeight; the charge lerps Min -> Max within each.
		MinHeight = 7, -- T-064 human: SPIKED 1-frame tap, standing 7 / sprinting 9; GDD 3.3, studs (standing tap apex)
		MaxHeight = 13.000000000000039, -- T-061 human: SPIKED 7 ft, full charge, not running, exact (was 14.8); GDD 3.3, studs (standing full apex)
		RunMinHeight = 9, -- T-064 human: SPIKED 1-frame tap, standing 7 / sprinting 9; studs (running tap apex)
		RunMaxHeight = 14.8, -- T-061 human: SPIKED 7 ft, full charge, running, exact; studs (running full apex)
		RunSpeedThreshold = 20, -- T-061 TUNE, studs/s: horizontal root speed at take-off >= this is a running jump (between Walk 16 and Sprint 24)
		-- T-241 human 2:10 + 9:48 + 9:56 AM Dec 7 (trimmed video, exact): a standing full jump is in the air 1.000 s, a
		-- running full one 1.100 s. One shared float can't give both (whole-jump float: air = 2 sqrt(2 apex / (g (1 - c))),
		-- so running / standing is locked at sqrt(14.8 / 13) = 1.067), so the running jump has its own cut. FloatTime 1.12
		-- keeps every jump (taps and full, both kinds) inside the window for its whole flight, so each cut is solved in
		-- closed form: 1 - c = 8 apex / (g air^2). Taps: standing 0.734 s, running 0.858 s. (T-235's least-squares shared
		-- float was FloatTime 1.085 / cut 0.487: 1.017 / 1.085 s.)
		FloatTime = 1.12, -- T-241 human (was 1.085 T-235 fit, 0.49 T-047). T-038 TUNE, s: how long the float lasts at the top of a jump (window = FloatTime · g · (1 − cut) / 2)
		FloatGravityCut = 0.469929, -- T-241 human: standing jumps, standing full 1.000 s (was 0.487 T-235 shared fit, 0.5). T-036 TUNE, fraction of gravity cancelled in the float window; 0 = no float
		PhysicsStep = 0.004166666666666667, -- 1 / 240; A-264 (Studio readout 7:3x PM Dec 8, Coder A: live full jumps 0.105 under the target = v·h/2 of Roblox's semi-implicit 240 Hz stepping), s: the physics step the client's launch correction compensates (JumpMath.stepApexBoost); 0 = off (continuous path)
		RunFloatGravityCut = 0.501268, -- T-241 human: running jumps (JumpMath.isRunning at take-off), running full 1.100 s. Same meaning as FloatGravityCut, for a running jump's whole flight
		-- T-253 part B (SPIKED client dump, docs/research/SPIKED_CLIENT_DUMP.md §1.1 / §7; pure helpers in JumpMath, wired
		-- in the next slice): the bar drains after full and a hold that reaches empty cancels the jump; height = MinHeight +
		-- the charge bonus (MeterBonus x c below FullZone, MaxHeight - MinHeight from FullZone up) + the press speed /
		-- RunBonusDivisor; the float cut is interpolated by that speed bonus (FloatGravityCut at 0, RunFloatGravityCut at
		-- RunMaxHeight - MaxHeight = 1.8, continued past it).
		DrainTime = 0.25, -- T-253 B (SPIKED MaxCharge 10 / (40 x drain 1)), s from full to empty: c(t) = -1 + sqrt(4 - 3 t / D)
		FullHold = 0, -- T-253 B (the dump shows none), s held at full before the drain starts
		MeterBonus = 6.666666666666667, -- T-253 B amendment (SPIKED: meter 10 / 1.5), studs of charge bonus at c = 1 before the full-zone snap
		FullZone = 0.825, -- T-253 B amendment (SPIKED: bonus >= 5.5 snaps to 6; 5.5 / MeterBonus), charge from which the bonus is MaxHeight - MinHeight
		RunBonusDivisor = 15, -- T-253 B (SPIKED), studs/s per stud: + horizontal root speed at the Space press / this
		ChargeSlowPerFrame = 0.06, -- T-253 B (SPIKED), the move speed cap x (1 - this)^(60 t) while charging (frame-rate free)
		Lockout = 1, -- T-253 B (SPIKED), s from a real jump's release before a new press counts (a cancelled hold unlocks at once)
		MaxRootHeight = 5, -- T-255 C (SPIKED), studs: no jump with the root this high or more above the floor top (Y 0; standing root ~3); InputLogic.jumpBlocked
	},

	Receive = {
		ChargeTime = 0.45, -- T-263 human 7:2x PM Dec 8: full receive charge in 0.45 s (was 0.57 T-234, 0.35 before); GDD 3.4, seconds for charge 0 -> 1
		MaxAngularErrorDegrees = 22, -- GDD 3.4 / T-016 (was 35), error at charge 0 (scaled by 1 - charge)
		ShortDistance = 18.3, -- T-227 human (9:33 AM Dec 6): full power looking straight down from our baseline lands on our back middle (0.3 x halfLength = 18.3; tools/receive_fit) (was 16.3); T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 12); T-040 human: court 1.5x (was 8); GDD 3.4 / T-015, studs, pass distance with the camera pitched fully up or down
		LongDistance = 83.333, -- T-227 human (9:21 AM Dec 6): full power, level, from our baseline lands 2 behind their 10-ft line (4 / 3 x halfLength + 2 = 83.333; tools/receive_fit) (was 52.9); T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 39); T-040 human: court 1.5x (was 26); GDD 3.4 / T-015, studs, pass distance with a level camera
		ArcHeightSteep = 41.666579, -- T-244 re-fit (contact y 3.95 on the new box, was 42.167484). T-242 fit (human 9:56 AM Dec 7: "The arc depends on power and where u aim"), studs: the full apex looking straight down (or up); TouchMath.receiveArc lerps ArcHeight -> this by |pitch| / 90; (D) straight down, full, standing: our back middle in 2.450 s (exact; tools/receive_fit)
		ArcHeight = 38.55815, -- T-244 re-fit (the box centre 0.95 up moves the fit contact to y 3.95; was 39.057315). T-242 fit (was 40.598): the full apex at a level look, (L) 2.360 s exact (tools/receive_fit). T-227 human: one apex for both timed full receives (level 2.36 s, straight down 2.45 s; fitted to the mean 2.405 s from a standing contact y 3; tools/receive_fit) (was 16); GDD 3.4 / T-032 human feel note: +33 % (was 12); studs, apex above the contact point
		DistanceAtZeroCharge = 0.4, -- GDD 3.4 / T-033 TUNE, fraction of the pass distance at charge 0 (1 at full charge)
		ArcAtZeroCharge = 0.4, -- T-153 human ("power dictates distance and height") TUNE: fraction of ArcHeight at charge 0 (1 at full charge); apex above the contact = ArcHeight x lerp(this, 1, charge) x touch power
		MinApex = 2, -- T-153, studs: the receive apex never goes below this above the contact (a 0-charge / exhausted pass still clears the passer's head)
		-- T-021 / R-006 receive hitbox: thin oriented slab centred on the body, front edge low, back edge high; T-037
		-- human: doubled in every dimension (~9 studs across, ~4.4 tall once tilted). See TouchMath.receiveBox.
		BoxForward = 0.55, -- T-244 human 9:58 PM Dec 7 (was 0). R-006 TUNE, studs, box centre = root part + horizontal facing x this ...
		BoxUp = 0.95, -- T-244 human 9:58 PM Dec 7 (was 0). R-006 TUNE, studs, ... + up x this
		BoxSide = 0, -- T-111 TUNE, studs, ... + the horizontal facing's right x this
		BoxSize = { -- R-006 TUNE, studs, before the Zone hitbox multiplier
			Width = 9.2, -- T-037 human: x2 (was 4.6); sideways (box local X)
			Thickness = 3.9, -- T-244 human 9:58 PM Dec 7 (was 1.6; T-037 x2 of 0.8); perpendicular to the length axis (box local Y)
			Length = 6, -- T-037 human: x2 (was 3); along the tilted forward axis (box local Z)
		},
		BoxTiltFromFlat = 30, -- T-021 TUNE, degrees the length axis is tilted from horizontal
		BoxTiltFrontUp = false, -- R-006, false = front edge lower than the back edge (human feel test)
		Shape = 0, -- T-111 part 1b TUNE (discrete): hit shape, 0 = Box (the BoxSize box), 1 = Sphere (Radius around the box centre; TouchMath.hitShape)
		Radius = 4.6, -- T-111 part 1b TUNE, studs before the Zone multiplier: the Sphere's radius (used only when Shape = 1; default = half the box's largest side)
		BufferTime = 0.85, -- T-249 human 10:05 PM Dec 7, was 0.5. GDD 3.4 / T-033: hitbox stays live this long after release; LMB released before
		-- the ball is in the box arms the receive this long. T-249: receive, set and spike all use 0.85 s
		LateGrace = 0.08, -- T-133 human (players only, bots get none): a receive release up to this long after the ball left the box still receives (server: the rewound path in [t - this, t] touches the box)
	},

	Set = {
		-- R-007 set hitbox: yaw-only box covering the character from the waist (root part height) to just above the
		-- head. See TouchMath.setBox.
		BoxForward = 0, -- R-007 TUNE, studs, box centre = root part + horizontal facing x this ...
		BoxUp = 2.3, -- T-225 human 8:55 AM Dec 6 (hitbox editor), was 1.6. R-007 TUNE, studs, ... + up x this (half the height: the bottom sits at the waist)
		BoxSide = 0, -- T-111 TUNE, studs, ... + the horizontal facing's right x this
		BoxSize = { -- R-007 TUNE, studs, before the Zone hitbox multiplier
			Width = 4.6, -- sideways (box local X)
			Height = 4.9, -- T-225 human 8:55 AM Dec 6 (hitbox editor), was 3.2; vertical (box local Y)
			Depth = 4.4, -- T-225 human 8:55 AM Dec 6 (hitbox editor), was 3; along the facing (box local Z)
		},
		Shape = 0, -- T-111 part 1b TUNE (discrete): hit shape, 0 = Box (the BoxSize box), 1 = Sphere (Radius around the box centre; TouchMath.hitShape)
		Radius = 2.45, -- T-225: half the new Height 4.9 (was 2.3). T-111 part 1b TUNE, studs before the Zone multiplier: the Sphere's radius (used only when Shape = 1; default = half the box's largest side)
		BufferTime = 0.85, -- T-249 human 10:05 PM Dec 7, was 0.5 (T-179; 0.1 T-021): F / R pressed before the ball is in the set hitbox stays armed this long (the receive window)
		TravelTime = 1.1, -- GDD 3.5, seconds; T-096: only the legacy set (a request without `setCharge`: bots, old clients)
		ShortDistance = 12.2, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 9); T-040 human: court 1.5x (was 6); T-018 TUNE, studs, set distance with the camera pitched fully up or down
		LongDistance = 36.6, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 27); T-040 human: court 1.5x (was 18); T-018 TUNE, studs, set distance with a level camera
		TargetAboveNet = 4, -- T-018 TUNE, studs, the set target is this far above the net top (a hittable point)
		-- T-096 part 1b (GDD 3.5, human 8:12 PM): a Set request with `setCharge` leaves along the full camera look (R mirrors
		-- the horizontal part) at lerp(MinSpeed, MaxSpeed, charge) x power (TouchMath.buildSet). No apex / pitch tables.
		ChargeTime = 0.45, -- T-263 human 7:2x PM Dec 8 (was 0.57 T-234, 0.35 before); T-096: s, hold F / R this long for a full set charge (0 -> 1)
		MinSpeed = 33.4, -- T-155 TUNE (was 20, T-096 part 1b), studs/s at charge 0 (a tap): straight up rises 6.6 studs = 1.3 x CharacterHeight above contact and is back at the hands in 0.96 s at TimeScale 0.85 (the tap-set clip; one-ball feel g 80, drag 0.2; tools/ball_fit)
		MaxSpeed = 93.973245, -- T-242 refit (tools/set_fit, 9:35 PM Dec 7), was 92.846065 (the straight-up knot): the full speed at a TopLook (80°) look and above, (C) a standing set at the max look up lands 26.0 studs forward in 2.610 s (exact). T-242 fit, was 94.936 (T-225 least squares with (B)). T-225 fit, was 63.5. T-155 TUNE (was 56: human 2:05 PM Nov 30, Q-066 (c) 51 -> 56), studs/s at charge 1: on the one-ball feel (g 80, drag 0.2) a 45° look still lands ~43.7 studs away at the contact height (43.6 at 56 on the old Set feel) and the outside pin is reachable at High (62.4 of 63.5)
		-- T-225 (human 9:13 / 9:17 / 9:27 AM Dec 6, GDD 3.5): the set rises a little above the look. T-242: launch pitch =
		-- look + lift, full speed piecewise linear in the look with knots level (Lift, MaxSpeedLevel), LiftFade (LiftMid,
		-- MaxSpeedMid), TopLook (LiftTop, MaxSpeed) and straight up (0, MaxSpeed) (TouchMath.setLaunchPitch / setFullSpeed).
		-- Fitted by tools/set_fit, ONE launch for every contact (human 9:35 PM Dec 7: "i dont think jump affects the sets"):
		-- (D) his standing level set across the court, (B) his 45° jump set from our baseline (contact = the full standing
		-- jump's root apex + BoxUp), (C) his standing set at the max look up.
		Lift = 28.060863, -- T-242 refit, degrees (was 21.5459, T-225 (A)): (D) a standing level look lands 61.0 studs (Court.Width) away in 1.167 s (exact)
		LiftFade = 45, -- T-225 human ("a full power 45 degree set ... back middle"), degrees: the middle knot's look (T-242; was: no lift at / above it)
		MaxSpeedLevel = 76.827841, -- T-242 refit, studs/s at charge 1 for a level look (was 86.2445, T-225 (A)): (D) exact
		-- T-242 (exact human timings, Dec 7): a knot at the LiftFade look, so (B) and (C) are each exact (one MaxSpeed could
		-- only least-square them: (B) +0.10 s, (C) +0.053 s). TouchMath.setLaunchPitch / setFullSpeed; tools/set_fit.
		LiftMid = -3.071328, -- T-242 fit, degrees added to a LiftFade (45°) look (negative = flatter): (B) x 42.70 in 2.070 s (exact)
		MaxSpeedMid = 93.973505, -- T-242 fit, studs/s at charge 1 for a LiftFade (45°) look: (B) exact
		TopLook = 80, -- T-242 refit, degrees: the top knot's look = Camera.MaxPitch (the steepest look a player can make; tests/SetLift checks they match)
		LiftTop = 1.116862, -- T-242 refit, degrees added to a TopLook look (fading to 0 straight up): (C) 26.0 forward in 2.610 s (exact)
		-- T-096 part 1b (tempo = timing, human 8:20 PM): set release -> planned attack contact. Only the bots
		-- (TouchMath.setLaunchFor, part 3) and the tests use these; a player's set is never snapped to a tempo.
		TempoQuick = 0.45, -- T-096 TUNE, s
		TempoMedium = 0.8, -- T-096 TUNE, s
		TempoHigh = 1.05, -- T-096 TUNE, s (A-108 (a): 1.3 -> 1.05; re-measured at MaxSpeed 56: the outside pin is reachable only in 0.82..1.21 s, 54.5 of 56 at 1.05)
	},

	Spike = {
		ChargeTime = 0.45, -- T-263 human 7:2x PM Dec 8: full spike charge in 0.45 s (was 0.57 T-234, 0.4 before); GDD 3.6, seconds for charge 0 -> 1
		HitboxRadius = 5, -- GDD 3.6, sphere around raised hand
		HandUp = 3, -- T-019 TUNE, studs, hitbox centre = root part + up x this ...
		HandForward = 1, -- T-019 TUNE, studs, ... + horizontal facing x this (the raised hitting hand)
		HandSide = 0, -- T-111 TUNE, studs, ... + the horizontal facing's right x this
		Shape = 1, -- T-111 part 1b TUNE (discrete): hit shape, 1 = Sphere (HitboxRadius around the hand; the default), 0 = Box (BoxSize around the same centre, yaw-only)
		BoxSize = { -- T-111 part 1b TUNE, studs before the Zone multiplier: the Box used only when Shape = 0 (default = a cube of the sphere's diameter)
			Width = 10, -- sideways (box local X)
			Height = 10, -- vertical (box local Y)
			Depth = 10, -- along the facing (box local Z)
		},
		BufferTime = 0.85, -- T-249 human 10:05 PM Dec 7, was 0.5 (T-179; 0.1 T-021): LMB released before the ball is in the spike hitbox stays armed this long (the receive window)
		TakeoffGrace = 0.15, -- T-052, s: a charge started at take-off (LMB held from the ground) isn't cancelled by the floor this early
		MinSpeed = 60, -- GDD 3.6, studs/s at charge 0
		MaxSpeed = 194.13, -- T-226 human fit (with BallFeel.Spike; tests/SpikeBallFit), studs/s at charge 1 (was 140, GDD 3.6)
		WipeBandHeight = 1, -- GDD 3.6, top band of blocker hitbox, studs
	},

	Feint = {
		Speed = 22, -- GDD 3.6, studs/s
		BlockerClearance = 1.5, -- GDD 3.6, studs apex clears highest opposing blocker's hands
		NetClearance = 3, -- GDD 3.6, studs above net top when no blocker
		MaxLandingDistanceFromNet = 12.2, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 9); T-040 human: court 1.5x (was 6); GDD 3.6, studs; T-019 lands exactly this far from the net along the camera yaw
		MinAcrossNet = 0.25, -- T-019, horizontal aim must point at least this much (unit X) across the net, else straight across
		MaxFlightTime = 3, -- T-019, s: longest flight searched for one that clears the net
		FallbackFlightTime = 1, -- T-019, s: flight used if none up to MaxFlightTime clears
	},

	Block = {
		-- T-023 block hitbox: yaw-only box above the head (hands raised), see TouchMath.blockBox.
		Width = 5.8, -- T-127 human Hitbox Editor export (was 4.6; GDD 3.7 said 4), studs, sideways (box local X)
		Height = 6.8, -- T-127 human Hitbox Editor export (was 3, GDD 3.7), studs (box local Y)
		Depth = 1.2, -- T-023 TUNE, studs, along the facing (box local Z)
		BoxUp = 0.2, -- T-127 human Hitbox Editor export (was 3.2; box spans root -3.2 .. +3.6), studs, box centre = root part + up x this ...
		BoxForward = 0.6, -- T-023 TUNE, studs, ... + horizontal facing x this
		BoxSide = 0, -- T-111 TUNE, studs, ... + the box's right x this (rolled with a lean, T-109)
		Shape = 0, -- T-111 part 1b TUNE (discrete): hit shape, 0 = Box (the BoxSize box), 1 = Sphere (Radius around the box centre; TouchMath.hitShape); a lean rolls the Box, a Sphere has no orientation (its centre still follows the rolled offsets)
		Radius = 2.3, -- T-111 part 1b TUNE, studs before the Zone multiplier: the Sphere's radius (used only when Shape = 1; default = half the box's largest side)
		ReflectSpeedMultiplier = 0.6, -- GDD 3.7, x incoming speed
		MaxNetDistance = 4, -- GDD 3.7, studs from net plane (root part X)
		DownAngle = 30, -- T-023 TUNE, degrees below horizontal the blocked ball leaves at
		LeanAngle = 25, -- T-109 TUNE (GDD 3.7, human 9:10 PM Nov 28), degrees: the lean's unit (a lean of 1 = this roll) and the bots' instant full side (BotService / BotDriver, B's: they move to AirLeanAngle with their own hash move)
		AirLeanAngle = 30, -- T-255 part C item 3 (SPIKED client dump), degrees: the most a player's air lean rolls toward a held A / D while block is held (T-259; TouchMath.airLeanTrack; the block box rolls with the body; a full lean = 30 / LeanAngle = 1.2). Was LeanAngle 25, blockers only, instant (T-109)
		LeanRate = 600, -- T-255 part C item 3, degrees / s the air lean rolls while A only / D only is held (0 -> AirLeanAngle 30 in 0.05 s); a release keeps the roll
		LeanFallDecay = 0.95, -- T-255 part C item 3, while falling the roll's cap = AirLeanAngle x this ^ (60 x seconds falling) (frame-rate free), so the body is square by landing
		WipeCarry = 0.8, -- T-023 TUNE, wipe: horizontal velocity = incoming horizontal x this
		WipeLift = 0.25, -- T-023 TUNE, wipe: vy = +|incoming speed| x this
		WipeOutMargin = 4, -- R-252 TUNE (GDD 3.6: a wipe lands out), studs: a wipe's horizontal speed is scaled so it lands at least this far past the end line / sideline it heads for (TouchMath.wipeOut); the same 4 a full spike lands behind the line
	},

	Dive = {
		Distance = 21, -- T-129 human: 50 % farther (was 14, GDD 3.8), studs; Duration kept, so the lunge is faster
		Duration = 0.35, -- GDD 3.8, seconds
		Recovery = 0.8, -- GDD 3.8, seconds on floor
		VaultWindow = 0.15, -- GDD 3.9, Sprint+Jump window after dive end, seconds
		Lockout = 2, -- T-253 part C (SPIKED client dump: 1 s of motion + 1 s), s from the last dive's start before a new dive; a press inside does nothing, the server refuses one (reason "lockout"). Never shorter than Duration + Recovery (DiveMath.lockedOut)
		LandBuffer = 0.1, -- T-024, s: Q pressed this long before landing dives on touchdown
		PressCarry = 0.1, -- R-032 TUNE, s: a Set / BackSet pressed this long before the recovery ends starts on the dive-end frame
		-- T-024 dive hitbox: yaw-only box hugging the floor along the dive direction, see TouchMath.diveBox.
		BoxForward = 1.5, -- T-024 TUNE, studs, box centre = root part + horizontal facing x this ...
		BoxDown = 1.5, -- T-024 TUNE (spec BoxUp -1.5; Config numbers are non-negative), studs, ... - up x this
		BoxSide = 0, -- T-111 TUNE, studs, ... + the horizontal facing's right x this
		BoxSize = { -- T-024 TUNE, studs, before the Zone hitbox multiplier
			Width = 3.5, -- sideways (box local X)
			Height = 2, -- vertical (box local Y)
			Length = 5, -- along the dive direction (box local Z)
		},
		Shape = 0, -- T-111 part 1b TUNE (discrete): hit shape, 0 = Box (the BoxSize box), 1 = Sphere (Radius around the box centre; TouchMath.hitShape)
		Radius = 2.5, -- T-111 part 1b TUNE, studs before the Zone multiplier: the Sphere's radius (used only when Shape = 1; default = half the box's largest side)
		HitWindowAfter = 0.2, -- T-024 TUNE, s: the dive box stays active this long into the recovery
		PlayerExtraWindow = 0.1, -- T-133 human (players only, bots get none), s: a player's dive box stays live this long after HitWindowAfter
		PopTargetX = 20.3, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 15); T-040 human: court 1.5x (was 10); T-024 TUNE, studs from the net on the diver's own side (mid-court) the pop lands
		PopApexY = 22, -- T-024 TUNE (GDD 3.8 note), absolute apex height of the dive pop
	},

	-- T-048 serve (GDD 3.10). No spin / no curve (human, GDD 3.1b). Side A serves from x = -(halfLength + BaselineGap).
	Serve = {
		Clock = 8, -- GDD 3.10, seconds
		BaselineGap = 4.1, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 3); T-048, studs: the serve spot is this far behind the baseline
		HoldUp = 1.5, -- T-048, studs: held ball / toss start = root + up x HoldUp ...
		HoldForward = 1, -- T-048, studs: ... + horizontal facing x HoldForward
		FloaterTossHeight = 4, -- T-048 TUNE, studs: floater toss apex above the toss start
		JumpTossApexY = 18, -- T-049 TUNE, studs: world Y of the jump-serve toss apex (RMB while holding)
		JumpTossForward = 8, -- T-049 TUNE, studs: the jump toss apex is this far ahead along the server's facing
		HandUp = 2, -- T-080 TUNE (fit to the ServePunch right hand on the T062 rig, was 5 above the hand's reach); T-048, studs: floater hit sphere centre = root + up x HandUp ...
		HandForward = 1.3, -- T-080 TUNE (was 1); T-048, studs: ... + horizontal facing x HandForward ...
		HandRight = 1.7, -- T-080 TUNE, studs: ... + horizontal right x HandRight (+ = the hitting side). The floater toss is aimed to fall through this centre
		HitRadius = 1.5, -- T-048 TUNE, studs: floater hit sphere radius (x the Zone hitbox multiplier)
		BufferTime = 0.1, -- T-048 TUNE, s: LMB pressed before the toss is in the hit sphere stays armed this long
		FireAboveCentre = 0.25, -- A-045.1 TUNE, studs: an armed floater hit fires once the falling ball is in the sphere and at most this far above its centre (the hand's height)
		TossFacingTrust = 60, -- R-043 TUNE, degrees: a toss request's root is trusted if its flat facing is within this of the server's rewound sample
		TossEchoTimeout = 0.5, -- R-127, s: after a toss is sent the client treats the ball as gone until NetServeHold clears or this passes (a silently refused toss gives the hold back); >= 2 x Net.MaxRewind, = ServeService's toss rate limit
		TossLandBuffer = 0.12, -- R-033 TUNE, s: a toss pressed this long before touchdown fires on the touchdown frame
		TossGroundSlack = 0.5, -- R-033 TUNE, studs: a toss counts as grounded if a floor is within hip + half + this below the root
		TakeoffSlack = 0.15, -- R-245 TUNE, studs: the server history's jump-serve take-off is where the root rises past the standing root height + this (TouchMath.carryTakeoffX)
		TakeoffTrust = 1.0, -- R-245 TUNE, studs: the player's reported take-off X (RootReport stream) is used only within this of the server history's
		FootFaultPredictMargin = 0.05, -- A-280 TUNE (was 0.3, R-245), studs: the client predicts a jump-serve foot fault only when its last grounded X is more than this inside the line; both sides read the same X now (R-245: report X = the client's last grounded frame within 0.005), so 0.05 keeps 10x that agreement
		ShortDepth = 8.1, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 6); T-048 TUNE, studs past the net with the camera pitched fully up or down
		LongDepth = 52.9, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 39); T-048 TUNE, studs past the net with a level camera
		MaxYawDegrees = 30, -- T-048 TUNE, degrees the serve may aim away from straight across (outer bound; R-026 SideMargin clamps the target)
		SideMargin = 1.5, -- R-026 TUNE, studs: a serve target's |Z| is clamped to Court.halfWidth() − this (keeps it in, inside the antennas)
		NetClearance = 2, -- T-048 TUNE, studs above the net top where the serve crosses the net plane
		FloaterFlightTime = 1.0, -- T-048 TUNE, s: shortest floater flight (longer if needed to clear the net)
		MaxFlightTime = 3, -- T-048, s: longest flight searched for one that clears the net (solver limit)
	},

	Zone = {
		PointsPerTouch = 1, -- GDD 3.11
		MaxPoints = 100, -- GDD 3.11
		Duration = 20, -- GDD 3.11, seconds
		PowerMultiplier = 1.15, -- GDD 3.11
		HitboxMultiplier = 1.15, -- GDD 3.11
		StaminaCostMultiplier = 0.7, -- GDD 3.11 (-30%)
	},

	Techniques = {
		Cooldowns = {
			HandBreaker = 80, -- GDD 3.12, seconds
			IronWall = 100, -- GDD 3.12
			LightningTempo = 50, -- GDD 3.12
			FreezeFrame = 60, -- GDD 3.12
			SpinCurve = 70, -- GDD 3.12
			SkyfallServe = 30, -- GDD 3.12
			Cushion = 55, -- GDD 3.12
			RoyalServe = 120, -- GDD 3.12
			AutoSave = 40, -- GDD 3.12
			Hex = 120, -- GDD 3.12
			RallyCry = 90, -- GDD 3.12
			Stillpoint = 90, -- T-067 GDD 3.12b (the live value is Stillpoint.Cooldown below)
		},
		StillpointEnabled = true, -- T-067: Stillpoint on Technique slot 1 (key 1) for everyone until loadouts exist
		Stillpoint = {
			Cooldown = 90, -- T-067 TUNE GDD 3.12b, s (game time; a freeze doesn't count)
			PracticeCooldown = 3, -- T-067 TUNE, s: the cooldown while any practice mode is on (repeat testing)
			FreezeTime = 2, -- T-067 TUNE GDD 3.12b, s of real time the world stays frozen without a pick
			RequestInterval = 0.2, -- T-067, s: activation requests closer than this per player are dropped (rate limit)
			AnchorVelocityWindow = 1 / 30, -- R-038 / R-150, s: the hitter's held velocity = reported root motion over this window backward from the press
			DiveReportSettle = 0.1, -- R-251 TUNE, s (game time): a diver whose newest report is stamped before diveAt + this (R-152's ~0.09 s root fall + a frame) is held on the dive's own path (TechniqueMath.diveHold); netcode, not in TuneList (as AnchorVelocityWindow)
			BodyBlendTime = 0.1, -- R-038 TUNE, s (real time): other clients blend each held character into its frozen place over this
			-- T-068 part 2: coverage map + pick.
			CellSize = 1, -- T-068 TUNE, studs: coverage map cell size over the opponent's half
			MapCellsPerFrame = 900, -- T-068: the client computes the map over a few frames, this many cells per frame (~10 ms)
			MapBlockSafety = 0.05, -- R-050 TUNE, studs: the map grows every *block* box by this (one-sided: a near graze reads blue, never a false red); the real block and the pick check are unchanged
			PathSegments = 8, -- T-068, the spike path is swept against the boxes in this many straight pieces (a spike barely curves)
			NetClearance = 0, -- T-068 TUNE, studs above the tape band (net top + ball radius) a targeted spike must cross at
			MaxFlightTime = 3, -- T-068, s: buildSpikeTo searches flight times up to this
			MapHeight = 62, -- T-068 TUNE, studs: the map camera's height above the floor (the opponent half fills the screen height)
			MapTween = 0.25, -- T-068 TUNE, s: camera tween into / out of the map view (real time)
			MapGray = 0.7, -- T-068 TUNE (0.85 read washed out in the Studio capture): the hitter's ColorCorrection saturation is -this (gray, but blue / red still read; others -1)
			TileTransparency = 0.4, -- T-068 TUNE: coverage tiles 0.6 opacity
			PickInterval = 0.1, -- T-068, s: pick requests closer than this per player are dropped (rate limit)
			-- T-068 practice dummies (key 4 while practice is enabled): 1 blocker at the net (anchored in the air, its block
			-- box over the net top) + 5 receivers standing on side B, all facing the net (-X).
			DummyBlockerX = 1.5, -- T-068 TUNE, studs: blocker root X (within Block.MaxNetDistance)
			DummyBlockerRootY = 9, -- T-068 TUNE, studs: blocker root height (T-127 box: 5.8..12.6, top 2.2 over the 10.4 net top; was 10.7..13.7)
			DummyReceiverPairs = { -- T-068 TUNE, studs: receiver roots at (X, +Z) and (X, -Z) on side B ...
				{ X = 16, Z = 17 },
				{ X = 34, Z = 10 },
			},
			DummyBackReceiverX = 50, -- T-068 TUNE, studs: ... plus one at (this, 0)
		},
		HexPowerMultiplier = 0.8, -- GDD 3.12 (-20% power)
		HexHitboxMultiplier = 0.8, -- GDD 3.12 (-20% hitbox)
		HexDuration = 60, -- GDD 3.12, seconds
		RallyCryZoneBonus = 10, -- GDD 3.12, Zone points if already in Zone
		WideGuardHitboxMultiplier = 1.2, -- GDD 3.12 (+20%)
		CommonPassiveMinBonus = 0.01, -- GDD 3.12 (+1%)
		CommonPassiveMaxBonus = 0.05, -- GDD 3.12 (+5%)
		RollOdds = {
			Common = 0.94, -- GDD 3.12
			Rare = 0.04, -- GDD 3.12
			Legendary = 0.015, -- GDD 3.12
			Unique = 0.005, -- GDD 3.12
		},
	},

	Rules = {
		MaxTouches = 3, -- GDD 3.13, per side, block excluded
		PointsToWinSet = 25, -- GDD 3.13; T-131: sets 1-2
		DecidingSetPoints = 15, -- T-131 (human 8:05 PM Nov 30): the deciding set (set 3) is played to 15
		WinBy = 2, -- GDD 3.13; T-131: every set, the deciding one too
		SetsToWin = 2, -- T-131: a match is the first team to 2 sets (best of 3); replaces GDD 3.13's casual / ranked split
		SetBreak = 5, -- T-131, seconds: the pause after a set (banner "Set n — Team k", the side swap) before the next serve
		NetTouchFault = true, -- GDD 3.13, player net touch during play is a fault
		PointScoredDuration = 2, -- ARCHITECTURE 4, seconds
		MatchEndDuration = 10, -- ARCHITECTURE 4, seconds
	},

	-- T-132 (human 8:05 PM Nov 30, image "AUTOS"): auto positions. Before every serve each player and bot stands on its
	-- rotation spot 1-6 (back row 1 / 6 / 5 right to left, front row 2 / 3 / 4; mirrored on the other side by the
	-- side-relative frame). The serving team's spot 1 is the server behind the baseline. Spots are fractions of the
	-- court half: x = of Court.halfLength from the net, r = of Court.halfWidth to the team's right when it faces the net.
	Match = {
		AutoPositions = true, -- T-132: false = no auto positions (the rally start as before)
		FadeTime = 0.25, -- T-132 slice 2 TUNE, s: the moved player's screen fades in from black this long after the auto-position move (client only; the server move is instant)
		Spots = { -- T-132 TUNE, by court position (shared/AutoPositions)
			[1] = { x = 0.7, r = 0.6 },
			[2] = { x = 0.25, r = 0.6 },
			[3] = { x = 0.25, r = 0 },
			[4] = { x = 0.25, r = -0.6 },
			[5] = { x = 0.7, r = -0.6 },
			[6] = { x = 0.7, r = 0 },
		},
	},

	-- T-122 part 1 (GDD 2b): the owner is always this Roblox account, by its fixed UserId (usernames can change, ids
	-- can't), in Studio and live. No creator / group-rank / first-player fallback. Identity, not gameplay: not in TuneList.
	-- UserId resolved 2026-11-30 from users.roblox.com/v1/usernames/users ("Peter3ta" -> 4668090481). Not a secret.
	Owner = {
		Username = "Peter3ta",
		UserId = 4668090481,
	},

	-- T-118 (GDD 2b): players / spectators. A spectator is parked beside the court at the R-082 off-court spawn spot
	-- (Court.SpawnOffCourt), the k-th one ParkSpacing further along X (alternating sides of the spot), so two never
	-- stand inside each other. UX, not gameplay.
	Roles = {
		ParkSpacing = 3, -- T-118, studs between two parked spectators along X
		CommandInterval = 0.2, -- T-118, seconds: an OwnerCommand closer than this to the sender's last one is dropped
		MarkInterval = 2, -- T-120 part A, seconds: one Bug! mark per sender per this long (a closer one is dropped)
		MenuAnswerTimeout = 2, -- T-122, real seconds: an owner-window click whose attribute has not changed by then toasts "Refused — the server kept …" (UI feedback, not gameplay: not in TuneList)
	},

	-- Practice ball machine (T-013, ROADMAP Tier 1 practice mode). Side A = -X, the machine stands on side B (+X).
	-- Positions are distances from the net plane (X = 0) so every value stays non-negative.
	-- T-134 (human 8:05 PM Nov 30): the B self-toss. Press PracticeBall (B) when no rally is live -> a practice ball in the
	-- hand (the serve hold pose); hold LMB to charge, release to toss it straight up from the hand, then play it like any
	-- ball. It is the owner's own (drawn and played only on the owner's client: it never counts, never scores, nobody else
	-- or a bot can touch it) and goes away LandLinger after it lands, on a second B, a respawn or when a rally starts.
	SelfToss = {
		ChargeTime = 0.8, -- T-134 TUNE, s: LMB held this long = a full-height toss
		MinHeight = 8, -- T-134 TUNE, studs: the toss apex above the hand at charge 0 (a tap)
		MaxHeight = 22, -- T-134 TUNE, studs: the toss apex above the hand at full charge
		LandLinger = 1, -- T-134 TUNE, s: the landed practice ball stays on the floor this long, then goes
		PressCooldown = 0.2, -- T-134, s: a B press this soon after the last one is ignored (rate limit; key repeat / mashing)
	},

	-- T-136 part 1: the C call wheel (SetCallRules) and the teammate marker. Screen sizes in pixels.
	SetCall = {
		WheelRadius = 90, -- T-136, px: the wheel's outer radius on screen
		WheelDeadZone = 22, -- T-136, px: a release closer than this to the centre = no call
		WheelMaxDrag = 140, -- T-136, px: the virtual cursor stops this far out (quick to come back to the centre)
		MinInterval = 0.25, -- T-136, s: the server refuses a call this soon after the caller's last request ("rate")
		MarkerHeight = 9, -- T-136, studs: the teammate marker floats this high above the floor at the called spot
		-- T-230: the bot setter's planned point (the marker) is re-sent on a re-aim when it moved more than MarkerResendDist
		-- studs, at most every MarkerResendInterval s (real time; the last one always goes out); a point further than
		-- MarkerPointLimit studs from the court centre on any axis is junk (the client drops it). Network cadence, not
		-- gameplay (no TuneList entry, like MinInterval).
		MarkerResendDist = 0.05,
		MarkerResendInterval = 0.1,
		MarkerPointLimit = 500,
		-- T-223 (human 8:40 AM PST Dec 6): a set to a HUMAN hitter goes this far off the net (every tempo, called or chosen;
		-- bot hitters keep Formations.*NetDistance). D = the spike hand's distance off the net plane with the root flush against
		-- the NetWall facing the net (Court.netClear() 0.6 - Spike.HandForward 1 = -0.4: the hand is over the plane), floored at
		-- Ball.Diameter / 2 + 0.3 (the ball clear of the plane): 1.2375. Row "T-223 D: the spike hand against the NetWall" (tests/
		-- HumanSet.spec) recomputes it. The before-the-point guard (T-238, BotBrain.humanSet) steps it out by 0.5 up to the old depth.
		HumanNetDistance = 1.2375,
	},

	-- T-135: the owner's Ball Physics editor (a tool, not gameplay): where the demo player stands and touches the ball in
	-- each mode (side A, hitting toward +X), and the simple sliders' multiplier range. The ball physics itself stays in
	-- BallFeel / Spike / Set / Receive; the editor only changes those through Tune.
	BallPhysicsEditor = {
		SpikeContact = { X = -4, Y = 19, Z = 0 }, -- T-135, studs: a full running-jump spike hand near the net (Q-072: 19.0)
		SetContact = { X = -8, Y = 7.5, Z = 0 }, -- T-135, studs: a standing set at the setter's hands
		ReceiveContact = { X = -45, Y = 3, Z = 0 }, -- T-135, studs: a back-row forearm receive
		DefaultPitch = { Spike = -12, Set = 55, Receive = 45 }, -- T-135, degrees: the demo look's pitch per mode
		DefaultCharge = 1, -- T-135: the demo's charge (0..1)
		SliderMin = 0.25, -- T-135: a simple slider never goes below this x the Config default
		SliderMax = 3, -- T-135: ... nor above this x the Config default (TuneList ranges cut it further)
		PathSamples = 40, -- T-135: points on the drawn predicted path
		-- T-135 slice 2 (the window; tool settings, not gameplay):
		RootOffset = { -- studs: the stand-in's root = contact - facing x Back - up x Down (the posed hands near the ball)
			Spike = { Back = 0.8, Down = 4.2 },
			Set = { Back = 0.6, Down = 4.4 },
			Receive = { Back = 1.4, Down = 0.2 },
		},
		HoldTime = 0.7, -- s the demo ball waits at the contact before each loop's touch
		LingerTime = 0.8, -- s the demo ball rests at its landing before the loop restarts
		IncomingFrom = { X = 40, Y = 10, Z = 0 }, -- studs: the Receive demo's served ball starts here (side B) ...
		IncomingTime = 1.1, -- s ... and reaches the receive contact this long later
		YawRange = 60, -- degrees: the aim's yaw slider goes -this..+this
		PitchDown = 75, -- degrees: the aim's pitch slider goes from -this ...
		PitchUp = 80, -- degrees: ... to +this
		BaselineBack = 4, -- studs behind side A's baseline for the "Baseline" view
		CameraHeight = 12, -- studs: the "Baseline" view's eye height
		BehindBack = 16, -- studs behind the contact for the "Behind" view
		BehindRise = 5, -- studs above the contact for the "Behind" view
		SideOut = 16, -- studs outside the -Z sideline for the "Side" view
		CameraSpeed = 24, -- studs/s free-camera base speed (wheel / Shift change it)
		Flush = 0.2, -- s between a slider drag's TuneRequest batches (TuneSync paces and re-sends them, R-183)
		-- T-143 (drag the path; tool settings, not gameplay):
		SolveSamples = 32, -- multipliers scanned across a slider's range before a drag's bisection
		SolveIterations = 48, -- bisection halvings of a drag's solve (range / 2^48: far below 0.1 stud)
		SolveTolerance = 0.01, -- studs: a solve further than this from its target is "out of reach" (a jump, e.g. the net)
		SecantIterations = 10, -- T-143 slice 2: secant steps from the current value before the full scan
		SecantStep = 0.01, -- ... its first step, as a share of the range
		PeakPitchMin = 5, -- degrees: a Spike / Set peak drag tries launch pitches from this ...
		PeakPitchMax = 85, -- degrees: ... to this (a peak needs an upward launch)
		-- T-143 slice 2 (the handles in the 3D view; tool settings, not gameplay):
		HandleSize = 1.4, -- studs: a drawn handle's diameter
		HandlePick = 1.2, -- studs: a mouse ray this close to a handle's centre picks it
		BallHandleRadius = 5, -- studs: the ball handle's lever: a drag moves a tip this far out along the aim (1 stud ~ 11 deg)
		TimeMark = { Spike = 0.2, Set = 0.6, Receive = 0.6 }, -- s after the touch: where the time handle sits on the line (a spike flies ~0.4 s) ...
		TimeMarkMax = 0.8, -- ... but never later than this fraction of the flight
		TimeLineSamples = 400, -- points on the line a time-handle drag follows (dense: an arc seen edge-on folds)
		PeakHideGap = 1.5, -- studs: no peak handle while the peak is this close to the contact (a shot leaving level / down)
		DragSolveEvery = 0.1, -- s between a handle drag's solves while the mouse moves (and one more on release)
		UndoDepth = 20, -- Ctrl+Z remembers this many drags
		-- T-146 (the simple panel's look height; tool settings, not gameplay):
		LookPresets = { Down = -30, Straight = 0, Up = 30 }, -- degrees: the Down / Straight / Up buttons set the demo look's pitch
		CompareLooks = { -30, 0, 30 }, -- degrees: "Show other looks" draws the same shot at these pitches beside the main line
	},

	Practice = {
		Enabled = true, -- T-013, dev/practice mode (turn off once matches exist)
		Interval = 4, -- T-013 TUNE, seconds from the previous ball landing to the next launch
		StartDelay = 1, -- T-013, seconds from choosing a mode to the first launch
		MachineNetDistance = 48.8, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 36); T-040 human: court 1.5x (was 24); T-013, machine launch point X on side B
		MachineHeight = 9, -- T-013, machine launch point Y
		MachineZRange = 20.3, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 15); T-040 human: court 1.5x (was 10); T-013, launch Z is random in +-this
		ReceiveFlightTime = 1.2, -- T-013 TUNE, seconds, serve-like ball
		ReceiveSpread = 4, -- T-013, studs; lands within this of the player
		ReceiveMinNetDistance = 12.2, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 9); T-040 human: court 1.5x (was 6); T-013, studs; target never closer to the net (so the ball clears it)
		SetFlightTime = 1.6, -- T-013 TUNE, seconds, soft high ball
		SetLeadDistance = 2, -- T-013, studs in front of the player (net-side)
		SetMinNetDistance = 5, -- T-060: the 10.4 net (was 3; at 3 the machine set hits it, worst -1.38; 5 clears by 2.73); T-040: court 1.5x (was 2); T-013, studs; target never closer to the net
		SpikeReachFraction = 0.6, -- T-013, apex = net top + Jump.RunMaxHeight x this + SpikeApexAboveReach (T-061: approach spike)
		SpikeApexAboveReach = 3, -- T-013, studs
		SpikeApexNetDistance = 3, -- T-013, studs from the net on side A
		SpikeSetterNetDistance = 16.3, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 12); T-040 human: court 1.5x (was 8); T-013, the set comes from a setter spot this far from the net on side A
		SpikeSetterHeight = 4, -- T-013, studs
		BlockSpikerNetDistance = 2, -- T-013, the attack is hit this far from the net on side B
		BlockSpikerHeight = 18.8, -- T-057: +3.6 with the SPIKED jump (was 15.2; T-051 11 -> 15.2); T-013, studs (GDD: spike from y ~ 11)
		BlockSpeed = 50, -- T-013 TUNE, studs/s along the straight line to the target
		BlockMinNetDistance = 16.3, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 12); T-040 human: court 1.5x (was 8); T-013, studs; target never closer to the net (so the ball clears it)
	},

	-- T-082 practice bots (server-driven characters, BotService). R-044: everything a bot sends goes through a server
	-- queue with this one-way delay, so a bot is judged exactly like a human with that ping (no zero-latency advantage).
	Bot = {
		-- T-116 perfect bots (human 10:12 AM PST Nov 29): the human-like limits are off by default and kept on file.
		-- shared/BotLimits is their one reader: HumanLimits 0 = each live TUNE below (default = the perfect value),
		-- HumanLimits 1 = HumanLimitValues (the play before T-116, bit for bit). The player side is untouched.
		-- FLAG B made:T-116 decide:T-116 rule:none state:RELEASE
		HumanLimits = 0, -- T-116 TUNE switch: 0 = perfect bots (limits off), 1 = the old human-like limits from HumanLimitValues
		HumanLimitValues = {
			Reaction = 0.12, -- s, the old constant reaction in BotBrain
			VirtualLatency = 0.06, -- s one way (a 120 ms round trip), R-044
			GlideNoise = 0.5, -- studs, T-104 part 2
			PracticeDifficulty = 0.6, -- A-047
		},
		Reaction = 0, -- T-116 TUNE (BotLimits), s before a bot starts moving for a new ball at max difficulty; 0 = the first frame it sees after the event (was a constant 0.12 in BotBrain)
		VirtualLatency = 0, -- R-044 TUNE (BotLimits), s one way; T-116: 0 = no added latency (bot requests arrive with no rewind; was 0.06)
		ServeDelay = 1.5, -- T-082 TUNE, s from a bot getting the serve ball to its serve task starting
		-- T-102: the serve -> pass tracker (shared/BotServe; the metrics replay reads it). T-171.6 (A-173): the serve with intent
		-- (Bot.ServeIntent, its scoring gains and aim error) is deleted.
		ServePassScale = 12, -- T-102 TUNE, studs: pass quality = 1 - flat distance from the setter target / this
		ServeMemory = 6, -- T-102: recent serve zones kept per serving team
		-- T-097 part 1 (shared/TeamIntent): the team's intent board (an ordered auction per team tick).
		CallDelay = 0.1, -- T-097 TUNE, s: a teammate's CHANGE of plan reaches the others this much later (a voice call is not instant; the first call of an attack is heard in the same pass)
		IntentSwitchGain = 0.05, -- T-097 TUNE, odds mass: a bot keeps its plan unless the best option covers this much more (no dithering)
		-- FLAG C made:T-097 decide:A-159 rule:A-159 state:KILLED
		IntentBoard = 0, -- T-097 part 2 TUNE: 1 = the defence (read spots + the take-off commit) comes from the TeamIntent auction on the lane read (0 = T-090's fixed spot order + nearest-owner commit; off until measured)
		BlockStopShare = 0.48, -- A-103 (b) / A-113 / A-114 / A-133 TUNE (board 1 only): a block claim on the intent board takes this share of a lane's odds mass (the rest stays open for a digger behind the block). P(block touch | the real spike crosses the net inside a claimed block box's span), tools/block_share on board 1 keep 0 share 1, 60 x 4: 0.417 on 14bb3d7 (2719 / 6519); re-measured at 84a7df2 (T-127's block box) 5544 / 9003 = 61.6 % [60.5, 62.6] (> 0.03 move, A-113's rule); over-the-top balls are in the denominator (A-104); A-133 re-measure on 6e8d3d97 (board 1, 60 x set x 4, seeds 8500-8559) 2850 / 5975 = 47.7 % [46.5, 49.0] (moved > 0.03 -> 0.48)
		BlockStopShare2 = 0.48, -- A-114 TUNE (board 1 only): the share two blocks on one lane stop together (a second block takes p x (BlockStopShare2 - BlockStopShare); a third nothing; clamped to [BlockStopShare, 1]; = BlockStopShare = the second adds nothing, 38accc9's claims). tools/block_share, crossing inside two claimed spans: share-1 board-1 logs at 84a7df2 23 / 26 (n < 200: blocks never stack at share 1); the arm that stacks (s2 0.856 = A-114's independent-stop fallback) 121 / 185 = 65.4 % [58.4, 72.3] vs one span 63.1 % there: the second block adds ~0, and stacking at 0.856 cost dig -1.2 / kill +1.5 (60 x 4). So s2 = s1 until more data (Q-083). A-133 on 6e8d3d97: two spans n 42 (34 stopped) < 200 -> s2 = s1 0.48 (A-128)
		-- FLAG C made:A-159 decide:A-159 rule:A-159 state:KILLED
		BoardCover = 1, -- A-159 TUNE (board 1 only): 1 = with our block up the intent board posts a block-cover claim ("cover": stand at Read.TipDepth behind the block's centre, the tip spot T-090's board 0 fills) whose value is CoverClaimMass plus the read cells within reach of that spot; one bot takes it in the same auction (0 = no cover claim, the board before A-159)
		CoverClaimMass = 0.23, -- A-159 TUNE (board 1 only), odds mass: the board's value of covering our own block (the balls our block deflects down on our side) on the read's scale (the read = where a ball that gets past the block lands, sum 1). Board 0 on 177f502c (60 x set x 4 phase 0, a156base p0): soft blocks 1176 of 6274 attacks = 0.187; per unit of the read that passes = 0.187 / (1 - 0.187) = 0.23
		-- FLAG C made:A-159 decide:A-159 rule:A-159 state:KILLED
		BoardPreDiveOwner = 1, -- A-159 TUNE (board 1 only): 1 = at the take-off commit a board claimer pre-dives only when it is its cell's earliest-arriving member (board 0's owner rule; anyone else runs toward the cell's receive point); 0 = every claimer pre-dives (the board before A-159)
		Seed = 82, -- T-082, BotBrain RNG seed for each spawn
		HumanClaimRadius = 6, -- A-047, studs: a teammate bot leaves the ball when the human holds the bump stance this close to its contact spot
		PracticeDifficulty = 1, -- A-047 TUNE (BotLimits): 0..1, the OPPOSING bots' difficulty in practice (teammates always play at 1); T-116 (human 10:14 AM): 1 (was 0.6)
		Difficulty = 1, -- T-082 / T-083 TUNE: 0..1; 1 = max (no added error: no timing / aim noise, no added reaction; Stillpoint pick = the max-margin open cell)
		StillpointThinkMin = 0.4, -- T-082 TUNE, s real time from a bot's freeze to its pick going out (random in min..max)
		StillpointThinkMax = 1.2, -- T-082 TUNE, s (must stay < Techniques.Stillpoint.FreezeTime - Bot.VirtualLatency, either HumanLimits value)
		StillpointMapBudget = 0.004, -- R-182, s of server CPU per frame for a bot's Stillpoint map (MapPace; raised only as far as the think deadline needs). Server cost only, no gameplay change: not a TUNE
		StillpointPickReserve = 0.16, -- R-182: the pick's scoring (botPick, max difficulty) reserved in MapPace up front as this share of the map's cells, until the map is done and the exact open count is known. MapPace prices a unit at the drawn cells' rate (~0.12 ms in Lune), so: tools/stillpoint_bench scene pick 72 ms / 0.12 ms / 3721 cells = 0.16. Server cost only: not a TUNE
		StillpointMapFrame = 1 / 60, -- R-182, s: the server frame MapPace counts the frames left to the think deadline in
		StillpointPickTie = 0.05, -- T-083 TUNE, s: at max difficulty the Stillpoint pick is drawn (seeded) among the open cells within this of the best intercept margin
		StillpointRedChance = 0.7, -- T-082 TUNE: below max difficulty, a random open cell this often, else a covered one
		-- T-083 team AI. Difficulty 1 = max: no added reaction delay, no timing / aim noise (never bigger hitboxes or
		-- extra speed: bots go through the same checks as a player). Lower values scale T-081's noise back in.
		ExtraReaction = 0.15, -- T-083 TUNE, s of reaction delay added at difficulty 0 (x (1 - Difficulty))
		CallTie = 0.05, -- T-083 TUNE, s: two intercept costs this close are a tie -> role priority decides
		HandOff = 0.05, -- T-083 (outside review), s: an owner hands the ball off only if late by more than this
		DivePenalty = 0.25, -- T-083 (outside review), s added to a dive's intercept cost
		EmptySprintPenalty = 0.1, -- T-083 (outside review), s added when the run empties the bot's stamina
		HitterReady = 0.6, -- T-083 (outside review), s a hitter needs at its approach spot before the set arrives
		PassQualityRadius = 6, -- T-083 (outside review), studs: a pass landing farther from the setter target forbids the quick
		PinInset = 3, -- T-083 TUNE, studs: pin hitters' net point at Z = +-(Court.halfWidth - this)
		-- T-083 set choice: base value of each option; each blocker that can close on the hitter in time costs BlockerCost.
		SetValue = { outside = 1.0, opposite = 1.0, middle = 1.2, pipe = 0.8 }, -- T-083 TUNE
		-- T-096 part 3 (human 8:20 PM: "sets are based on tempo"): 1 = a 6v6 bot set picks (hitter, tempo) together and
		-- puts the ball through the hitter's contact point at the tempo's flight time (Set.Tempo*) with the player's own
		-- look x charge set (TouchMath.setLaunchFor -> buildSet with setCharge); a tempo that can't reach falls back to the
		-- next slower one or another hitter (BotTeam.tempoOrder). 0 = the legacy fixed-travel set (off until measured).
		-- FLAG B made:T-096 decide:A-166 rule:A-130 state:KILLED
		SetByTempo = 0, -- T-096 part 3 TUNE
		-- T-096 part 3 setter-call rule (SetByTempo 1): a hitter's attack planned on the called set before the touch is kept
		-- on the real set while the real ball at its contact time is within this many studs of the planned one.
		CallKeep = 1, -- T-096 part 3 TUNE, studs
		-- the called hitter's earliest contact: this many s before the called point's time (set contact + tempo flight)
		CallEarly = 0.1, -- T-096 part 3 TUNE, s
		-- T-096 part 3 step 3 (A-108 (b) / A-109, SetByTempo 1): a pin (outside / opposite) whose full-spike hand a tempo
		-- can't reach over the pin point slides its contact point along the net toward the setter in 0.5-stud steps, up to
		-- this many studs, to the first point that tempo reaches at the full hand (BotBrain.pinSlideTarget); never a
		-- shorter set at the same point.
		PinSlideMax = 8, -- T-096 part 3 TUNE, studs
		-- T-137 (human 10:0x PM Nov 30: "the bots should learn how to jump set"): 1 = a bot setter also plans a jump set
		-- (a standing jump timed so the Set contact is at its apex, the player's own jump / charge / stamina rules) and takes
		-- it when it scores better than the standing set (BotBrain.jumpSetPick): a higher, earlier contact that keeps
		-- the set choice's value (or the called tempo), drifts no more than JumpSetDriftSlack further off the setter
		-- target, leaves JumpSetReserve stamina, and needs no more than JumpSetMaxMove of travel on a pass within
		-- JumpSetMaxPassOff of the setter target. 0 = standing sets only. On by default since the Architect's 11:22 PM
		-- Nov 30 decision (60 x 4: at least as good as 0 on every rate, 0 invariant failures; the human asked for it).
		-- FLAG B made:T-137 decide:T-137 rule:none state:FLIPPED
		JumpSet = 1, -- T-137 TUNE (0 / 1)
		JumpSetMaxPassOff = 6, -- T-137 TUNE, studs: the standing contact this far from the setter target or more = no jump set
		JumpSetMaxMove = 8, -- T-137 TUNE, studs: the setter's flat travel to the jump spot
		JumpSetReserve = 30, -- T-137 TUNE, stamina left after the jump (+ charge) and the set
		JumpSetDriftSlack = 2, -- T-137 TUNE, studs: a jump contact may be this much further off the setter target
		BlockerCost = 0.6, -- T-083 TUNE
		OutOfSystemBonus = 0.5, -- T-083 TUNE, high outside set value bonus after a bad pass
		-- T-147 (human 6:07 PM Dec 1: "aping is spiking on second touch rather than waiting for a set"): on touch 2 a
		-- bot may attack the pass now (BotBrain.apeChoice: the touch-3 attack planner on the pass, any bot - the game has
		-- no back-row rule). Its value = ApeValue x the plan's spike quality - BlockerCost x the blockers who can close on
		-- its contact in time (the set's own terms, BotBrain.blockersFor) and needs an open cell; it is taken when it beats
		-- the best set's value minus ApeTouchDiscount (the extra touch gives the defence one more read) by ApeMargin.
		-- FLAG B made:T-147 decide:A-169 rule:T-158 state:KILLED
		Ape = 0, -- T-147 TUNE (0 / 1)
		ApeValue = 1.0, -- T-147 TUNE, value of a full-quality ape with no blocker (a pin set's SetValue)
		ApeTouchDiscount = 0.3, -- T-147 TUNE, the best set's value is discounted by this for its extra touch
		ApeMargin = 0.2, -- T-147 TUNE, the ape must beat the discounted set by this
		-- A-148 TUNE, studs: an ape's contact is at most this far from the net on our side (and at a height a spike can
		-- reach: BotBrain.lowestSpikeContactY). Was 6 on when the window opened (T-147 step 1): live passes land ~5.5 off
		-- the net, so the window opened with the ball near the floor and live bots never aped (Q-103).
		ApeNetDist = 12,
		-- A-150 step 3 (A-152): an ape is only planned where at most this many blockers can close on its contact in time
		-- (BotBrain.blockersFor). The A-150 calibration: apes charged 0 blockers kill 56.5 % (above the set's 54.1 % off a
		-- good pass), charged 1+ kill 33-40 %; the blocker term over-charges both sides, so the value alone picks weak apes.
		-- 3 (the whole front row) = no cap.
		ApeMaxBlockers = 0,
		-- T-158 step 2: 1 = a set option's and an ape's value is the predicted kill share (AttackValue): a set =
		-- KillBase[option] (KillBaseBad[option] after a bad pass) x BlockKeep[b], an ape = ApeKill x quality x
		-- BlockKeep[b] (b = blockers who can close, 3+ = b3); ApeTouchDiscount / ApeMargin are then kill-share points.
		-- 0 = the T-083 value (SetValue - BlockerCost x blockers, + OutOfSystemBonus; ApeValue x quality - ...).
		-- KILLED (kept), T-158 step 3 (Dec 4): the on-policy refit passes its calibration check but doesn't pay vs
		-- 177f502c (60 x set x 4: side-out +0.3 [-0.8, 1.4], kill -0.1 [-1.0, 0.9], dig +2.2 [1.2, 3.2]) and sends 93 % of
		-- good passes to the middle. Revisit: a refit binned by the predicted attacker (BotBrain.predictAttacker, A-180).
		-- FLAG C made:T-158 decide:T-158 rule:A-150 state:KILLED
		AttackCal = 0, -- T-158 TUNE (0 / 1)
		-- The on-policy refit (A-176, step 2b; tests/AttackCalib.fit, `lune run tools/attack_calib --fit
		-- .cache/sweeps/t158onpol .cache/sweeps/t158ape`): least squares weighted by n on the set cells with n >= 50 of a
		-- Bot.AttackCal 1 sweep with the step 2 fit (177f502c tree, seeds 8500-8559 x set x 4 phases) and the ape cells
		-- (Bot.Ape 1 + ApeMaxBlockers 3, seeds 8500-8519 x 4; apes are off by default). At flag 1 no good-pass outside
		-- cell reaches n 50, so outside keeps the step 2 (flag 0, a156base) number. Good-pass BlockKeep stays ~flat
		-- because of the earliest-contact swap (A-178); binning by the predicted attacker (A-180) is the revisit.
		KillBase = { outside = 0.373, opposite = 0.405, middle = 0.601, pipe = 0.179 }, -- T-158 TUNE, kill share
		KillBaseBad = { outside = 0.406, opposite = 0.339, pipe = 0.415 }, -- T-158 TUNE (the middle stays forbidden)
		BlockKeep = { b0 = 1, b1 = 1, b2 = 1, b3 = 0.84 }, -- T-158 TUNE, kill kept per blocker count (non-increasing)
		ApeKill = 0.514, -- T-158 TUNE, kill share of a full-quality ape with no blocker
		StillpointMargin = 0.25, -- T-083 TUNE, s: use Stillpoint (if ready) when the best open cell's margin is below this
		TargetCell = 4, -- T-083 TUNE, studs: attack / serve target grid over the opponent's court
		TargetInset = 1.5, -- T-083 TUNE, studs: targets stay this far inside the lines
		MaxBlockers = 2, -- T-083 TUNE, blockers committed on one attack (6v6)
		BlockWindow = 1 / 30, -- T-090 part 7, s: the block covers the read contact time +- this (one planAttack step)
		BlockWindowStep = 1 / 30, -- T-090 part 7, s: sample spacing of that window (the band comes from its ends)
		BlockReadDepths = { 12, 20, 30, 59 }, -- T-090 part 7, studs into our court: the block's read spikes from each contact (59 = deep)
		-- T-090 part 9 (A-056): a blocker on the ground re-reads the visible attack and moves its spot along the net
		-- (BotDriver.blockReaim) until its jump charge starts; each re-read reaches its feet a reaction + VirtualLatency later.
		-- OFF (0) by default: measured worse in all four R-066 phases (side-out +2..+12, dig -0.6..-4.7; Q-029). The
		-- pre-take-off re-read can only move its contact time, and that drifts later; a post-take-off re-read never
		-- reaches a blocker before its standing charge. 0.05 = the measured "on" arm.
		BlockReaimEvery = 0, -- T-090 part 9 TUNE, s between re-reads at difficulty 1 (0 = no re-read: the spot from the set's plan)
		BlockReaimSlow = 3, -- T-090 part 9, x: the interval grows by this x (1 - Difficulty) (difficulty 0 re-reads 4x less often)
		BlockReaimMin = 0.25, -- T-090 part 9, studs: a re-read that moves the spot less than this leaves it
		-- T-148 step 2 (human 6:14 PM Dec 1: early middle hits and apes beat the block): the threat read. 1 = (a) when an
		-- attacker takes off under the live ball (BotBrain.attackTakeoff, seen from its visible take-off) the defending team
		-- re-plans its block on that hitter's arc (BotBrain.takeoffRead): a grounded blocker is re-timed to peak at the read
		-- crossing (BotBrain.retimeBlock), and with no block task anywhere the block is assigned on the read
		-- (BotBrain.takeoffBlock); (b) that take-off read also runs on an opponent's Receive / Dig with a touch left
		-- (apes), for a hitter facing the net (ThreatFacingCos).
		-- FLAG B made:T-148 decide:A-146 rule:A-146 state:FLIPPED
		ThreatRead = 1, -- T-148 TUNE (0 / 1); default 1 since A-146 (Architect 9:18 PM PST Dec 1: dig +7.3, block-outs 34 -> 15 % of rallies)
		ThreatFacingCos = 0.7, -- T-148: an airborne opponent under a pass / dig is a threat only facing within ~45 deg of the net
		ThreatRetimeMin = 0.05, -- T-148, s: a take-off re-read moves a blocker's jump only when its peak is off the crossing by more
		-- A-151 (Q-106, human: early middle hits get through "almost every time"): the commit block on the quick. 1 = at the
		-- set contact, when the visible set heads to a contact a front-row opponent's approach can reach QuickCommitLead
		-- before the set read's contact (or with no read), the front-row blocker that can put the highest box on that
		-- contact's crossing starts its jump charge at the set; the take-off read re-times its take-off on the hitter's
		-- visible take-off with the held charge (BotBrain.quickCommit). A fake quick pulls it: the pin faces one fewer.
		-- FLAG B made:A-151 decide:A-169 rule:A-160 state:KILLED
		QuickCommit = 0, -- A-151 TUNE (0 / 1)
		-- A-160 (Q-115): QuickCommit and ChargedPeak use different tests on purpose. QuickCommit commits a blocker
		-- at the *set*, so a wrong guess costs the pin a blocker: it needs visible intent (A-156; no charging hitter
		-- at the set in the default game, 0 commits in 25 548 set contacts, so it stays 0). ChargedPeak only changes
		-- how an already-late blocker jumps, at the take-off read, from visible positions (reachability), and
		-- measured free (dig -0.6 n.s.), so it keeps the reach test. QuickCharging stays 0: at 1 it also gates
		-- ChargedPeak's quick-threat branch and removes every cpeak pick. Both move to one BotBrain.quickIntent only
		-- once A-151b gives a visible pre-take-off cue (re-measure; cpeak's scene block stays the acceptance row).
		-- R-184 (the one ball's faster set): a blocker too late for the read's charge start still charges as high as fits
		-- from its arrival, peaking at the crossing (BotBrain.chargedPeak), instead of only an uncharged box. 0 = the
		-- pre-R-184 options (plan / uncharged peak / late). A-155 step 3: 1 = narrowed (BotBrain.blockOptionsFor): only on
		-- a quick (the read's contact <= halfway between the Quick and Medium flights, or A-151's visible threat) and only
		-- for a bot with no other option worth MinBlockValue (a no-block becomes a block; a block is never stretched).
		-- FLAG B made:R-184 decide:A-155 rule:A-155 state:FLIPPED
		ChargedPeak = 1, -- R-184 / A-155 TUNE (0 / 1); narrowed 1 vs 6e8d3d97: dig -0.6 [-1.3, 0.1], side-out / kill same (the unnarrowed rule cost dig -1.3, Q-110)
		-- A-171 (Q-123): KILLED (kept); revisit with Q-123's consumer 2 fix (digger cover of the short sharp cross at flag 1).
		-- FLAG B made:A-153 decide:A-171 rule:A-171 state:KILLED
		TakeoffJumpRead = 0, -- A-153(b) TUNE (0 / 1): the take-off read meets the hitter on its seen jump (BotBrain.predictContact); 1 vs 177f502c: side-out +6.6, dig -6.9 (Q-116)
		-- A-164 step 3 (Q-119): a block timing (BotBrain.bestBlockOption's plan / peak / cpeak / late, the take-off read's
		-- BotBrain.retimeBlock) whose box top at the read crossing leaves the ball in the top Spike.WipeBandHeight (a wipe,
		-- out off the hands 97 % at TakeoffJumpRead 1) is swapped for the chargeable take-off / charge whose box holds the
		-- whole ball below the band, centred nearest the crossing (BotBrain.wipeAwareJump: peaking on it, or rising through it when the charge needs the time).
		-- A-171 (a): "clean" also tops the read window's highest crossing in the box span (BlockPlan.hi: the open lane a
		-- part-charged box meets in its band or under the ball), full charge included; none fits = no block (the option
		-- is dropped, the take-off read sends the blocker to base: the no-block fall-back). 0 = the old timings.
		-- A-171 (Q-123): KILLED (kept); neutral alone, worse with DirectionRead. A-171 (a) (the top check above) + DirectionRead
		-- vs 177f502c: side-out -2.4, kill +4.8, dig -2.5 (CIs exclude 0): doesn't pay, the block-read line is parked.
		-- FLAG B made:A-164 decide:A-171 rule:A-171 state:KILLED
		BlockWipeAware = 0, -- A-164 step 3 TUNE (0 / 1): A-164 step 4 vs 177f502c: neutral alone (kill +0.7), with DirectionRead dig -4.9, kill +6.6
		-- R-192: the touch-3 plan on our own set gives the attack to the set plan's hitter when it has an attack plan on
		-- the set (BotBrain.pickAttacker; the setter's task carries it as setFor), else the earliest contact. 0 = always the
		-- earliest contact: at 177f502c another bot than the planned hitter took 46.7 % of set attacks, 78 % of middle
		-- sets (an outside running in from the pin met the quick ~0.03 s first, tools/swap_cause).
		-- R-192 phase standard (flag 1 vs 177f502c, 60 x set x 4): swap 44.7 -> 1.2 %, but side-out -9.9, first-ball -9.7,
		-- kill -4.3, dig -1.5 (CIs exclude 0): the planned middle meets the 3 blockers charged for it (middle/b3/good kill
		-- 52.1 -> 36.9 %, block touch 18.0 -> 36.6 %); the outside running in beats them. Doesn't pay: stays 0. KILLED (kept)
		-- by R-192's rule; revisit with Q-130 item 2 (a set plan that predicts the attacker).
		-- FLAG B made:R-192 decide:R-192 rule:R-192 state:KILLED
		PlannedHitter = 0, -- R-192 TUNE (0 / 1)
		-- A-178 (Q-130 item 2): the set choice (chooseSet) predicts the touch-3 attacker of each option's planned set path:
		-- the earliest contact (BotBrain.pickAttacker) over our grounded teammates' attack plans on that path
		-- (BotBrain.predictAttacker), and counts that bot's blockers at its own contact point and time. No attacker = the
		-- option is not ready; another bot than the planned hitter = ready (it makes the set). 0 = the planned hitter's
		-- point and the set's arrival (T-083).
		-- A-178 phase standard (flag 1 vs 177f502c, early stop at 50 x set x 4): side-out -0.1 [-0.8, 0.6], kill +0.1
		-- [-0.5, 0.7], dig +0.1 [-0.5, 0.6]: all SAME within margin. Neutral: the swap's blockers are the planned hitter's.
		-- A-180 (Q-131): neutral -> KILLED (kept); stays 0.
		-- FLAG B made:A-178 decide:A-180 rule:A-178 state:KILLED
		SetPredictsHitter = 0, -- A-178 TUNE (0 / 1)
		-- T-233 (Q-171 / A-222): the set choice (chooseSet) counts an option's blockers over the time from the SET's contact
		-- to the hitter's (the opponents read the set when it is made, plus their reaction), not from now (the pass). On
		-- the T-225 / T-227 pass (≈ 2.2 s to the set) the count from now gives every option the whole front row (3), so the
		-- middle's SetValue 1.2 always beats the pins' 1.0: 0 of 118 first-ball attacks from a pin (old pass: pins 2,
		-- middle 3). 0 = from now (before T-233).
		-- T-233 phase standard (flag 1 both teams vs c266769b, 60 x set x 4 phases, seeds 8500-8559): the pins come back
		-- (seeds 8500-8509: 118 of 118 first-ball spikes from a pin, was 0) but first-ball side-out 73.9 -> 49.2 (-24.7
		-- [-26.1, -23.3]), side-out -18.0 [-19.3, -16.7], kill -20.9 [-22.0, -19.8], dig +12.8 [11.7, 13.9]: today's
		-- middle set, met first by an outside running in (the R-192 swap), kills 72 % of first balls, a pin set 51 %.
		-- A-222's rule (pins return AND first-ball side-out doesn't fall) fails -> KILLED (kept), Q-173.
		-- FLAG B made:T-233 decide:T-233 rule:A-222 state:KILLED
		BlockersFromSet = 0, -- T-233 TUNE (0 / 1)
		-- A-165 (Q-120): the block read's spike direction from visible state (BotBrain.directionCells): a hitter facing off
		-- its net normal by more than DirectionFacingDeg (a human with shift lock faces its aim) is read along its facing;
		-- else the read's window aims at the DirectionTop most open cells as the defence sees them (BotBrain.topTargets on
		-- its own visible defenders; never the hitter's aim draw / commit / rng). 0 = straight spikes (the old window).
		-- A-171 (Q-123): KILLED (kept); revisit with Q-123's consumer 1 fix (block height on the open lane, A-171 (a)).
		-- FLAG B made:A-165 decide:A-171 rule:A-171 state:KILLED
		DirectionRead = 0, -- A-165 TUNE (0 / 1): A-164 step 4 vs 177f502c: dig -2.5, kill +4.8, side-out -1.9 (over-the-top block-outs 5.9 -> 13.4 %)
		DirectionFacingDeg = 5, -- A-165 TUNE, deg: a hitter's facing further off the net normal than this is read as its aim
		DirectionTop = 3, -- A-165: the read's open cells (of BotBrain.topTargets) at DirectionRead 1
		QuickCommitLead = 0.15, -- A-151 TUNE, s: the quick's contact must come at least this much before the set read's
		-- FLAG B made:A-151 decide:A-160 rule:A-160 state:KILLED
		QuickCharging = 0, -- A-151 TUNE (0 / 1): 1 = only an opponent visibly charging a jump at the set is a quick threat; 0 = any front-row opponent. Stays 0 (A-160: 1 also turns off every ChargedPeak quick pick)
		QuickNetDist = 9, -- A-151 TUNE, studs: the quick's hitting root at most this far from the net
		-- T-090 part 9c (human 8:05 PM): a block that can't be perfect still goes up. Each front-row bot scores the block
		-- spots it can reach by take-off (the read's ideal spot + every BlockSpotStep along the net; the plan's charge, an
		-- uncharged jump at the crossing, or a late uncharged jump still rising) by the share of the hitter's lanes
		-- (BotBrain.blockLanes) its box takes away, and goes up at the best one worth >= MinBlockValue (greedy by marginal
		-- share, up to MaxBlockers).
		PartialBlock = 2, -- T-090 part 9c TUNE: 2 = the search only when part 7 puts nobody up (default: measured best); 1 = the search always (measured worse: side-out +10, 242 wipe-outs); 0 = part 7 only, all or nothing
		MinBlockValue = 0.1, -- T-090 part 9c TUNE, 0..1: the least share of the hitter's lanes a block must take away
		BlockSpotStep = 0.5, -- T-090 part 9c, studs: spacing of the candidate block spots along the net
		BlockWipeShare = 1, -- T-090 part 9c TUNE, x: a lane only the box's wipe band (or its top) meets counts +share x this; 1 (default) = like a real block (the hitter avoids it too); 0 (neutral) measured worse
		-- T-090 part 9d (A-070): the line seal (Bot.SealLine, KILLED by Q-035) was deleted in T-171.5; the pin test stays
		-- for the line tools (tools/line_cross, tools/line_defence).
		SealPinZ = 10, -- T-090 part 9d, studs: a read contact this far from the court's centre line (|Z|) is a pin attack (a third of the half width)
		-- T-104 (human 8:30 AM Nov 28): bots take running jumps like players. Part 0 measured the player's flight on the stock
		-- Humanoid: the take-off speed is kept until the move input is released (it acts one frame later), then steers to 0
		-- at a constant rate (JumpMath.carry). A running hitter releases at take-off: ~2.5 studs of carry, running apex kept.
		AirAccel = 144, -- T-104 part 0 measured, studs/s^2: the Humanoid's air control (2.4 studs/s per 60 Hz frame on the velocity)
		AirInputDelay = 1 / 60, -- T-104 part 0 measured, s: a released move input acts one frame later
		-- FLAG B made:T-104 decide:T-104 rule:none state:FLIPPED
		RunAttack = 1, -- T-104 part 1 TUNE: 1 = a hitter plans a running take-off too and picks the better one; 0 = standing only (the old play)
		RunTie = 0.25, -- T-104 part 1 TUNE, studs: the running plan wins unless its contact is more than this below the standing one
		RunSpeedTie = 0.05, -- A-077 item 1 TUNE (0..0.6; 0.6 > the widest gap 1 - MinSpeed / MaxSpeed = 0.57, so the gate never binds = the T-104 part 1 choice): the running plan wins only when its spike quality (spike speed at contact / Spike.MaxSpeed, charge held from take-off) is at most this below the standing one's (and Bot.RunTie holds)
		-- FLAG B made:A-077 decide:A-077 rule:A-077 state:FLIPPED
		RunRetryFull = 1, -- A-077 item 1 TUNE (default 1, measured: 60 x set b91d744b vs 956c1ba0 at 0, side-out 60.2 vs 60.1, running 10.1 vs 9.5 %): 1 = a running plan that loses on spike quality is searched again with a full spike charge (its later contact) before standing wins
		-- FLAG B made:T-234 decide:A-233 rule:A-108 state:BUILT
		DescentSpike = 0, -- T-234 / A-233 TUNE switch: 1 = a full-charge attack scan (the RunRetryFull retry, and a standing one) may meet the ball after its jump's apex, in the float (BotBrain.contactTau: the falling-branch time >= Spike.ChargeTime, or that time when the hand is within APEX_REACH below the ball), and a hitter whose plan is not a full spike waits for the full charge when that contact is at most Bot.RunTie lower (the human's spike: charge from take-off, full after Spike.ChargeTime 0.45 s since T-263 (was 0.57), past every apex); 0 = contacts on the rising branch or at the apex only (before T-234)
		-- R-063 fix 1: receive by the box, not the root. The planner samples the ball's path through the receive box's height
		-- band and plans the nearest root that puts the ball in the box (BotBrain.receiveRoot / receiveIntercept).
		-- FLAG B made:R-063 decide:A-085 rule:A-085 state:FLIPPED
		ReceiveIntercept = 1, -- R-063 fix 1 TUNE switch: 1 = the earliest makeable in-box sample (box-aware); 0 = the root on the ball's descent through standing height + 0.2 (the old exact point)
		-- FLAG B made:R-104 decide:R-104 rule:none state:FLIPPED
		TapeRead = 1, -- R-104 TUNE switch: 1 = a ball that will graze the tape on its way to us is read along its arc past the tape (BotBrain.readEnd), so a defender moves to it before the deflection and the tape replan refines it; 0 = the read stops at the tape (nobody plans until the tape)
		ReceiveBoxMargin = 0.4, -- R-063 fix 1 TUNE, studs: the planned ball centre stays this far inside the receive box's half-extents (+ the ball radius)
		-- FLAG B made:A-088 decide:A-088 rule:A-088 state:FLIPPED
		AttackGridRandom = 1, -- A-088 item 2 TUNE switch: 1 = each attack plan draws its planAttack tc-grid offset uniformly in [0, BotBrain.ATTACK_STEP) from the plan stream (BotBrain.attackGridOffset; added to the sim's gridPhase, wrapped to one step), so a contact isn't tied to one frame phase; 0 = no draw (the grid starts at the gridPhase only, the old hash)
		ReceiveFrontBias = 1.0, -- R-101 TUNE, studs (0..2): the planned ball sits this far in front of the root along the facing when the box allows it (a passer steps so the ball comes down in front, onto the low platform); the planner falls back to the nearest root for a sample the biased one can't make in time. 0 = the nearest root (R-063 fix 1)
		-- FLAG B made:R-108 decide:R-108 rule:none state:FLIPPED
		BlockCoverWindow = 1, -- R-108 TUNE switch: 1 = on a ball off the block, a bot with no receive and no diveTask dive tries BotBrain.windowDive (the shortest lunge that meets the ball anywhere in its low window), so the attackers cover their own stuffed rebound; 0 = diveTask only (the old hash)
		-- FLAG B made:R-110 decide:R-110 rule:none state:FLIPPED
		AttackCoverWindow = 1, -- R-110 TUNE switch: 1 = on an attack ball (Spike / Feint), a bot with no receive and no diveTask dive tries BotBrain.windowDive too (R-108's shortest lunge anywhere in the low window): diveTask aims one dive (70 % of the lunge at the descent through 1.6), which on a fast spike would start before now, so a defender the read sent elsewhere (a T-090 commit) got no task at the spike's replan although a shorter lunge meets the ball; 0 = diveTask only on attacks (the old hash)
		ReceiveFrontWait = 0.15, -- A-091 TUNE, s (0..0.3): with ReceiveFrontBias > 0, how long past the earliest makeable sample (ball behind the root) a receive may wait for one with the ball in front; none in time → the earliest. 0 = take the earliest makeable sample (as before R-101)
		-- FLAG B made:T-260 decide:A-262 rule:none state:BUILT
		ReceiveAtSweet = 0, -- T-260 (A-262) TUNE: 1 = a bot presses its receive when the ball is nearest the platform's sweet point (Bot.ReceiveSweet) inside the same box window (BotBrain.receivePressT: from the intercept's box entry to the last in-box sample - one INTERCEPT_STEP, the root and facing unchanged), the press inside the box so the touch is at the press; 0 = the press 0.05 s before the box entry, buffered, so the touch is at the entry (the box's top face on a tilted box)
		ReceiveSweet = { fwd = 1.811, up = -0.294 }, -- T-260, studs in the root frame (root at STANDING_Y): the receive platform's forearm-mid (ArmReach.platformPoint, Anim.ReceiveContact.Proximal) on the ReceiveContact pose, T062 rig, feet planted: the ReceiveContact row of `lune run tools/receive_sweet` (A confirms it against A-249's live forearm numbers)
		ReceiveSweetBand = 1.0, -- T-260 (A-266) TUNE, studs: with ReceiveAtSweet 1, a sweet candidate is an intercept sample whose ball centre is within this of the sweet height (STANDING_Y + ReceiveSweet.up); 1.0 = A-249's surface-gap bar. The earliest makeable candidate's root puts the ball over the sweet point (BotBrain.receiveIntercept)
		-- A-187 one-team arm (teamparams search team vs default, side-swapped, 60 x set x 4, tools/team_split): mode 1 dig +4.4
		-- [3.7, 5.0], its receiving side-out +7.9 [6.8, 8.9], point share 53.0 %, sets 77.5 %; mode 2 no better (+6.4 vs +5.9
		-- point pts, CIs overlap). Flipped to 1 by A-187's rule.
		-- FLAG B made:R-063 decide:A-187 rule:A-187 state:FLIPPED
		DiveSearch = 1, -- R-063 fix 3 TUNE switch (discrete): 0 = diveTask's one dive (70 % of the lunge at the descent through 1.6, straight at the ball) + the R-108 / R-110 window dive (the old hash); 1 = BotBrain.diveSearch replaces them where a bot has no receive (the dig call and the lane pre-dive): 16 compass directions + the exact bearing x every lunge frame x ball samples in the dive box's band, the cheapest start (arrival + DivePenalty); 2 = 1, and a bot with a receive also bids its cheapest dive (the cheaper of the two is its bid)
		-- R-069 fix 5 phase standard (flag 1 vs a9923504, 60 x set x 4): side-out +0.2 [-1.0, 1.4], kill -0.1, dig +0.1, all
		-- SAME; flipped to 1 by A-188 (balance-neutral, and a re-planned ball keeps its owner instead of flickering between bots).
		-- FLAG B made:R-069 decide:A-188 rule:R-069 state:FLIPPED
		CallPrevOwner = 1, -- R-069 fix 5 TUNE switch: 1 = both team-plan ball calls (touch 1 / dig and the out-of-system touch 2) pass the ball's owner before this plan (BotBrain.prevOwnerOf: the bidder whose previous task played the ball) as BotTeam.call's prevOwner, so a re-plan on a new path keeps the owner unless it is late by more than Bot.HandOff (T-083's hysteresis, dead before: no caller passed it); 0 = no prevOwner (the old hash)
		-- R-069 fix 3 one-team arm (A-187's rule; teamparams match team vs default, side-swapped, 60 x set x 4): dig -9.6
		-- [-10.3, -8.9], its receiving side-out -15.8 [-16.9, -14.7], point share 44.2 %, sets 5.8 %; 868 of its dig passes get
		-- no touch 2 (default 1). Fails the rule: stays 0.
		-- A-194 mode 2 (same arm): dig +1.2 [0.6, 1.9], receiving side-out +2.5 [1.5, 3.6], point share 51.0 % (+2.0 [1.2, 2.8]),
		-- sets 57.3 %; pre-dives 4.9 / set (default 14.1); dig passes with no touch 2 0 (default 1). Meets the rule, but 5 of 960
		-- sets aborted on Stillpoint pick invariants (4 blue block picks missing the block box by 0.1-0.25, 1 red pick touching
		-- it; 0 in the last three arms on these seeds): not flipped until Q-150 is answered.
		-- A-201 re-run on top of T-209 + T-218 (same arm): dig +1.3 [0.6, 2.0], receiving side-out +2.9 [1.8, 4.0], point
		-- share 51.2 % (+2.3 [1.5, 3.2]), sets 62.1 % (298 / 480); pre-dives 4.8 / set (default 14.1); dig passes with no
		-- touch 2: 2 (default 0); 0 invariant fails in 960 sets. Meets the rule: FLIPPED to 2 (A-194 / A-201).
		-- FLAG B made:R-069 decide:A-194 rule:A-187 state:FLIPPED
		CommitMatch = 2, -- R-069 fix 3 TUNE switch (board 0 only, Bot.IntentBoard 0): 1 = at the hitter's take-off commitDefence matches the read cells (p >= CommitMinP) to the non-blockers with BotBrain.matchCells: a pair only where the member makes the cell (a run by its receive time - 0.1, or a pre-dive), the most read mass covered, then the earliest latest arrival; a cell nobody makes stays unfilled and its nearest member is free for the next cell; 2 (A-194 variant (b)) = the same match over run pairs only (no pre-dive inside it), then each cell it left unfilled (read order) goes to its nearest member if still free, which runs or pre-dives as at 0; 0 = each cell's nearest member takes it if still free, reachable or not (a cell whose nearest member is taken is dropped: the old hash)
		-- R-069 fix 4 one-team arm (A-187's rule; teamparams hold team vs default, side-swapped, 60 x set x 4): dig +0.2
		-- [-0.5, 0.9], its receiving side-out +0.7 [-0.5, 1.8], first-ball +1.2 [0.0, 2.3], point share 50.3 %, sets 52.7 %:
		-- neutral (no clear dig rise). FLIPPED to 1 by A-199 (as A-188: nothing measured drops, and it fixes a visible
		-- behaviour: cover committed at the hitter's take-off no longer walks off before the dig).
		-- Phase standard at 1 vs a1ba1027 (mirror, 60 x set x 4, --early-stop default): side-out SAME +0.0 [-1.4, 1.4],
		-- kill SAME +0.6 [-0.8, 1.9], dig SAME -0.2 [-1.9, 1.4]; first-ball +1.0 [-0.2, 2.1]; 0 invariant fails; hash 5afd20dc.
		-- FLAG B made:R-069 decide:A-199 rule:A-187 state:FLIPPED
		CoverHold = 1, -- R-069 fix 4 TUNE switch: 1 = at a ball landing on our side for touch 1 (the dig plan), a 6v6 member the plan leaves on its transition spot whose task before the plan was a take-off commit run (defence "commit" / "tip") keeps that run (BotBrain.holdCover); transition comes with the touch-2 plan after the dig; a pre-dive is never held; 0 = every non-owner / non-backup goes to its transition spot at the dig plan (the old hash)
		-- A-202 decision arm (mode 2 = press + plan-time backup dive + runtime owner-miss trigger; teamparams Reflex-2 team vs
		-- default, side-swapped, seeds 8500-8559, 60 x set x 4, on a68069eb): dig +0.2 [-0.4, 0.8], receiving side-out -0.0
		-- [-1.0, 1.0], first-ball -0.0 [-1.2, 1.2], kill +0.1 [-0.5, 0.8], point share 50.0 % (-0.0 [-0.8, 0.8]), sets 50.0 %;
		-- 0 invariant fails, 0 rejected touches; ~8 runtime dives / set. Dig doesn't rise: KILLED per A-202 (whole flag).
		-- FLAG B made:R-069 decide:A-202 rule:A-202 state:KILLED
		Reflex = 0, -- R-069 fix 2 TUNE switch: 2 = 1 + A-062's backup dive, planned and at runtime (A-202): a backup with no press dives by R-063's dive search, starting no earlier than its decision time (owner press + 2 x VirtualLatency + 1 frame; BotBrain.backupDive; never behind a human owner), and when the team's bot owner hasn't touched the live ball by its planned contact + 2 x VirtualLatency + one frame (BotDriver.rescueAt), the backup, else the free body nearest the ball, dives from where it stands (one per team per ball; a planned backup dive / press is that play); 1 = the reflex press (BotDriver.reflex): each frame, when no teammate holds a ball task (BotBrain.REFLEX_CLAIMS), a live press or a dive (nor, in the game, a human in bump stance within Bot.HumanClaimRadius), a free bot on the ground whose receive box the live ball enters within Bot.ReflexHorizon (from its reaction after the ball was sent) stops, takes the bump stance and presses Receive for it (the earliest entry on the team, then the lower id); 0 = only planned presses (the old hash)
		ReflexHorizon = 0.6, -- R-069 fix 2 TUNE, s: how far ahead a free bot looks for the ball entering its receive box (> STANCE_LEAD 0.45, so the stance is on before the touch)
		-- FLAG B made:T-104 decide:T-104 rule:none state:FLIPPED
		ReadRun = 1, -- T-104 part 1 (R-077 item 3) TUNE: 1 = the reader also models a running take-off from where the hitter can run in; 0 = standing only
		-- FLAG B made:R-093 decide:R-093 rule:none state:FLIPPED
		ReadRunGate = 1, -- R-093 TUNE: 1 = the reader picks the running or the standing contact with the hitter's own gate (BotBrain.runBeatsStandQ, Bot.RunSpeedTie / RunTie / RunRetryFull); 0 = the earliest of the two (T-104 part 1)
		-- FLAG B made:R-117 decide:R-117 rule:none state:FLIPPED
		RunUpEndsAtTakeoff = 1, -- R-117 TUNE switch: 1 = a task's run-up (running + runFrom) only drives the body while its take-off is still ahead (task.jumpAt set); a hitter that lands still holding its spent attack task (the next ball was planned while it was in the air, and a busy body keeps its task for a base) walks back toward the plan's goal instead of sprinting into the net and standing pinned there until the next ball; 0 = the run-up applies whenever runFrom has passed (before)
		-- FLAG B made:R-109 decide:R-109 rule:none state:FLIPPED
		RunKindVisible = 1, -- R-109 TUNE switch: 1 = the hitter picks run / stand on the canonical tc grid (offset 0: BotBrain.attackKind, a function of what the defence can see) and plans that kind at its own grid offset, and the reader (BotBrain.readContact) reads that same kind; 0 = the kind is decided at the hitter's own (hidden) grid offset and the reader uses the R-093 gate on its own scan
		-- T-104 part 2 (GDD 3.7): the block glide + lean. A blocker in the air chooses stay square / glide + lean left /
		-- right by how its box covers the read crossing (BotDriver.glideSide), at take-off and on its in-air re-reads
		-- (every GlideReadEvery x the re-read's level slow-down, a reaction + VirtualLatency late, +- GlideNoise studs).
		-- FLAG B made:T-104 decide:T-104 rule:none state:FLIPPED
		BlockGlide = 1, -- T-104 part 2 TUNE: 1 (default, measured: stuffs +5.2, block touch +7.0 points at 60 x set) = blockers glide + lean in the air; 0 = square, no air steering (the old play)
		GlideKeep = 0.75, -- T-104 part 2 TUNE, studs: stay square while the square box's margin on the read crossing is at least this
		GlideGain = 0.25, -- T-104 part 2 TUNE, studs: a side is held only if its margin beats square's by more than this
		GlideReadEvery = 0.05, -- T-104 part 2 TUNE, s: a blocker's in-air re-read interval at difficulty 1
		GlideNoise = 0, -- T-104 part 2 TUNE (BotLimits), studs: the in-air read's crossing error along the net at difficulty 1 (x (2 - Difficulty)); T-116: 0 (was 0.5)
		-- R-075 (A-059): the defence reads the hitter from visible state only (BotBrain.readContact): a standing jump of
		-- ReadCharge met at its apex, the first time the set is at most ReadBand above that hand; its contact-time window
		-- is +- (ReadSpreadFloor + ReadSpreadTc x (1 - Difficulty)).
		ReadCharge = 0.5, -- R-075, 0..1: the jump charge the reader assumes with ReadTiming 0
		-- FLAG B made:A-254 decide:A-254 rule:none state:FLIPPED
		ReadTiming = 1, -- A-254 (T-253 part B slice 4) TUNE: 1 = the reader takes the charge from the hitter's visible timing: at each read step the most charge of the planner's {1, 0.5, 0} whose press still fits between now + the reaction and that take-off (T-253 heights: the full zone, the sprint press bonus on a running read); 0 = ReadCharge for every read (before)
		-- FLAG B made:T-253 decide:T-253 rule:none state:FLIPPED
		ChargeSlowRun = 1, -- T-253 part B slice 5 TUNE: 1 = a running bot slows while it holds its jump charge, as a player does (the sprint x JumpMath.chargeSlow from the press: the run-up starts max(RUNUP, the charge's fill) before the take-off, covers less ground and takes off slower, so the carry is shorter); 0 = sprints through the charge at full speed (before)
		ReadBand = 0.6, -- R-075, studs: the set may be this far above the assumed hand at the read's contact
		ReadSpreadTc = 0.1, -- R-075 TUNE, s: read window half-width added at difficulty 0 (x (1 - Difficulty))
		ReadSpreadFloor = 1 / 30, -- R-075, s: read window half-width at max difficulty
		-- T-090 team defence (read / shift / pre-dive / cover). Temperatures are in seconds of BotTeam.pathMargin.
		ReadTemperature = 0.08, -- T-090 TUNE, s: softmax temperature of the defence's lane read (BotTeam.laneOdds)
		AimTemperature = 0.08, -- T-090 TUNE, s: the attacker draws among its open cells with p ~ exp(margin / this) (-> 0 = argmax)
		AimCommit = 0.15, -- A-054 TUNE, s: a hitter (attack, not serve) commits its aim this long before the planned contact, from what it sees then
		AimCommitPerLevel = 0.1, -- A-054 TUNE, s: ... plus this x (1 - Difficulty): lower difficulty commits earlier
		-- T-173 (A-165 option 2, A-179): an attacking bot's body turns from its task facing toward its committed aim
		-- (BotBrain.aimTurnFacing, through BotDriver's attack-facing writes, on the ground and in the air): the yaw to the
		-- aim clamped to +-AimTurnMaxDeg, reached at AimTurnRate deg/s from the commit. A readability cue for human blockers
		-- (bar: no harm). 0 = the task's facing, bit for bit.
		-- T-173 phase standard (flag 1 vs 177f502c, 60 x set x 4): MaxDeg 30 dig -1.8 [-2.6, -1.0] DIFFERS (side-out +0.8,
		-- kill +0.6 SAME); the narrowing round at MaxDeg 15: side-out +0.2 [-0.7, 1.1], kill +0.4 [-0.4, 1.2], dig -0.5
		-- [-1.2, 0.3], all SAME; whiff 1.76 -> 1.91 %. Passes the rule -> flipped to 1 (at 15) after lane A's Studio rows
		-- passed (7b80781: lag 0 turns 0.07-0.20 s before contact, lag 0.1 no snap; the 2-client row is the human's).
		-- FLAG B made:T-173 decide:T-173 rule:T-173 state:FLIPPED
		AimTurn = 1, -- T-173 TUNE (0 / 1)
		AimTurnMaxDeg = 15, -- T-173 TUNE, deg: the largest turn toward the aim (30 measured: dig DIFFERS)
		AimTurnRate = 300, -- T-173 TUNE, deg/s: the turn speed from the commit (30 deg in 0.1 s)
		AimTop = 12, -- T-090 TUNE: the attacker draws among this many most open cells (covered ones rejected; T-083 scanned 12)
		ReadCell = 8, -- T-090 TUNE, studs: the defence's lane-read grid (BotTeam.laneOdds; the attack aims on TargetCell)
		ReadNoise = 0.1, -- T-090 TUNE, s: lane-score noise at difficulty 0 (x (1 - Difficulty)); 0 at max difficulty
		PreDiveMinP = 0.05, -- T-090 TUNE: a defender pre-dives only on a lane read at least this likely
		-- T-231 one-team arm (A-187 rule, 60 x set x 4 phases, seeds 8500-8559, side-swapped, on bd6b6fd5): every log
		-- bit-identical between the halves, so the flag team = the default team: dig 26.5 vs 26.5, receiving side-out
		-- 80.5 vs 80.5, every paired difference +0.0 [+0.0, +0.0]; 0 invariant fails, 0 rejected touches. A probe over
		-- 459 real preDive calls (seeds 8500-8503 x 40 rallies): 455 the same dive at 0 and 1, 4 no dive at either, 0 gained
		-- (at CommitMatch 2 the pre-dive is asked only for cells the run-match left unfilled; none was a lane whose search
		-- from now ends under the floor). Rule passes (no drop); flipped as the correct sampling; default hash unchanged.
		-- FLAG B made:T-231 decide:T-231 rule:A-187 state:FLIPPED
		PreDiveFromContact = 1, -- T-231 TUNE switch (Q-167 / A-218): 1 = the lane pre-dive's dive search (Bot.DiveSearch >= 1) samples the lane path only from its contact (traj.t0; the T-204 audits' sampling), so a slow / deep lane launched upward gets its dive; 0 = it samples from now (the take-off), reading the spike extrapolated backward before the hit, whose first sample can be under the floor and end the scan with no dive (before T-231)
		CommitMinP = 0.05, -- T-090 TUNE: at the hitter's take-off a defender commits only toward a lane read at least this likely
		-- R-074: a backup helper only when it is worth it: the owner's slack (deadline - arrival) under BackupSlack, a set
		-- whose contact is over BackupOffTarget from the setter target (or out of system), or a human owner.
		BackupSlack = 0.15, -- R-074 TUNE, s
		BackupOffTarget = 8, -- R-074 TUNE, studs (flat) from BotTeam.setterTarget to the set contact
		BackupSide = 3, -- T-090 TUNE, studs: the backup stands this far beside the ball's path (inside the 9.2 receive box)
		Read = { -- T-090 TUNE, studs from the net (x) of the read-defence spots; ShadowGap = studs outside the block's shadow
			LineDepth = 32,
			CrossDepth = 20,
			TipDepth = 6, -- tip / short + block cover (GDD-free: T-090 asks 6-10 for the tip, 4-6 for the cover; 6 is both)
			DeepDepth = 48,
			MidDepth = 28,
			ShadowGap = 2,
		},
		-- T-083 base spots, side-relative: x = studs from the net, r = studs to the team's right (facing the net).
		-- Defence by court position 1..6 (1 right-back, 2 right-front, 3 middle-front, 4 left-front, 5 left-back,
		-- 6 middle-back); Receive = the W's five spots; Approach by role; Cover offsets from the attacker (dr = studs
		-- right of it).
		Formations = {
			-- T-083 TUNE, serve receive: a five-passer W filled by the non-setters (the setter waits at SetterTarget; a
			-- per-position W left the setter's back-row spot empty and the seam serve aced it 1 in 3).
			Receive = {
				{ x = 20, r = -18 },
				{ x = 30, r = 0 },
				{ x = 20, r = 18 },
				{ x = 46, r = -16 },
				{ x = 46, r = 16 },
			},
			Defence = { -- T-083 TUNE, perimeter: front row at the net, back row deep and wide
				[1] = { x = 42, r = 22 },
				[2] = { x = 4, r = 20 },
				[3] = { x = 3, r = 0 },
				[4] = { x = 4, r = -20 },
				[5] = { x = 42, r = -22 },
				[6] = { x = 52, r = 0 },
			},
			Approach = { -- T-083 TUNE, transition: hitters wait here for the set
				outside = { x = 12, r = -24 },
				opposite = { x = 12, r = 24 },
				middle = { x = 10, r = 0 },
				pipe = { x = 20, r = -4 },
			},
			Cover = { -- T-083 TUNE, cup around our attacker's net point
				{ x = 9, dr = -6 },
				{ x = 9, dr = 6 },
				{ x = 18, dr = 0 },
				{ x = 32, dr = -14 },
				{ x = 32, dr = 14 },
			},
			SetterTarget = { x = 6, r = 4 }, -- T-083 TUNE, where passes go and the setter waits
			PinNetDistance = 7, -- T-083 TUNE, studs: outside / opposite set point off the net (4 sent 1 set in 10 over the antenna)
			MiddleNetDistance = 4, -- T-083 TUNE, studs: middle quick set point off the net
		},
	},

	Net = {
		MaxRewind = 0.25, -- ARCHITECTURE 3, max lag-compensation rewind, seconds. R-073 fix 4 (A-064): also the RootReport freshness (HistoryStamp limits.fresh; was RootReportFresh 0.2, under the 0.217 s report age at 0.2 s lag)
		HitTolerance = 1.0, -- ARCHITECTURE 3 / T-015, extra studs the server allows on touch range checks (latency)
		HistorySeconds = 1, -- ARCHITECTURE 3 / T-015, seconds of character root CFrames the server keeps
		HitSweepTime = 1 / 60, -- T-021/R-006, s: the server sweeps the ball path over [t - this, t + this] for touch hit tests
		LateGraceStep = 1 / 240, -- T-133, s: the server's scan step back through [t - Receive.LateGrace, t] for a late receive (< 2 x HitSweepTime: the sweeps overlap)
		RootTrustDistance = 14, -- T-057: 14 for the SPIKED jump (was 12; A-035 8 -> 12). T-019 TUNE, studs: a spiker's reported root may be this far from every server history sample
		AirborneHeightMargin = 0.5, -- T-019 TUNE, studs: a reported root this far above standing height counts as airborne
		LandingGrace = 0.25, -- T-268 T3 (PUBLISHED_ONLY_AUDIT, B 9 Dec): = MaxRewind, so a dig rewound to just before the landing still lands at a 0.25 s one-way delay (was 0.15 R-003 TUNE: a last-instant dig above ~0.15 s was no_ball). Seconds the server waits after a planned landing before the rally ends
		-- R-064 (A-055): the client's own root stream, Net.RootReport { clientTime, root } (HistoryStamp).
		RootReportRate = 60, -- R-064 (2:40 PM human: matches the server's 60 Hz Heartbeat), reports / s the client sends at most (plus take-off / touchdown edges)
		RootReportRateMargin = 1.25, -- R-064, the server accepts up to RootReportRate x this per 1 s window (the edges, jitter)
		RootReportFutureSlack = 0.05, -- R-064, s: clientTime up to this far ahead of the server's now is clamped to now (clock sync noise); further is dropped
		RootReportSlack = 0.5, -- R-064 TUNE, studs added to each plausibility bound (collision pushes)
		RootReportSpeedMargin = 1.25, -- R-064 TUNE, x the fastest move (sprint / dive lunge sideways, the highest jump's take-off speed vertically)
		RootReportMaxFails = 6, -- R-064, trust / plausibility failures in a row before the player falls back to the server root (0.1 s at 60 Hz)
		PlacementGrace = 0.6, -- R-175, s: after a server placement, reports from the old spot are dropped uncounted (pre_placement) until the client's first accepted report or this long (A's R-172 row: 14-24 stale reports at 60 Hz, lag 0 / 0.1 = up to 0.4 s)
		RootReportMaxAge = 0.5, -- R-068 #3, s: the oldest a report may ever be (a high-lag player's per-player bound, HistoryStamp.maxAge, never exceeds this)
		RootReportDelayMargin = 0.05, -- R-068 #3, s: a player's report age bound = its one-way delay estimate + this (jitter), never under MaxRewind
		RootReportDelayGain = 0.1, -- R-068 #3: EWMA weight of each report's age in the delay estimate (~16 reports, 0.27 s at 60 Hz, to follow a 0.05 -> 0.3 s jump past MaxRewind)
		UnreliableMaxBytes = 900, -- R-067, bytes: our cap, kept 100 under Roblox's UnreliableRemoteEvent limit (1,000 bytes since Mar 2025; an oversized message is silently dropped, no error); NetNames.payloadBytes must stay under it (T-159)
		HeatMapCell = 10, -- T-099 part 2, studs: the in-game team heat map's cell (HeatMapService's book; tools/heatmap takes its own cell argument)
		HeatMapRequestInterval = 0.5, -- T-099 part 2, s: a player's HeatMap requests closer together than this are dropped
		HeatMapTeamPoll = 0.25, -- R-112, s: how often HeatMapService re-reads every player's team (NetHeatMapTeam attribute + the no-team answer when it goes away)
		OwnRetouchGuard = 0.15, -- R-086 TUNE, s: a Receive / Set / Spike / Feint / Dive by the live ball's own last toucher less than this after that touch is a double press, refused own_touch (no fault); later = a real re-touch (DoubleTouch)
		MaxRootStep = 6, -- R-051 TUNE, studs: a root move larger than this inside one frame / one server sweep is a teleport, and the body-relative sweep (TouchMath.bodySegment) ignores it (jump launch at 30 fps ~ 2.4, sprint 0.8)
	},

	-- T-025 HUD layout (all TUNE, our own plain look). Sizes / offsets in pixels; colours are 0..255 RGB.
	HUD = {
		Smoothing = 12, -- T-025, 1/s: shown stamina eases toward the server value at this rate
		GhostTime = 0.4, -- T-025, s: white segment showing stamina just spent
		ToastDuration = 1.2, -- T-039, s a centred toast ("Shift lock on") stays up
		BottomOffset = 24, -- T-025, px from the screen bottom to the stamina bar
		StaminaWidth = 320, -- T-025, px
		StaminaHeight = 14, -- T-025, px
		ChargeWidth = 200, -- T-025, px
		ChargeHeight = 10, -- T-025, px
		ChargeGap = 8, -- T-025, px between the stamina bar top and the charge bar bottom
		-- T-254: receive / set / spike (feint) / toss each get their own bar at the cursor (the crosshair in shift-lock),
		-- shown only while that charge is above 0 (no linger); the jump bar stays the fixed bar above (Charge* above).
		CursorBarWidth = 90, -- T-254, px
		CursorBarHeight = 8, -- T-254, px
		CursorBarOffset = 26, -- T-254, px from the cursor up to the bar's bottom edge (centred on the cursor in x)
		ChargeEmptyColour = { R = 0, G = 255, B = 0 }, -- T-254, cursor bar fill at charge 0 (lerp to ChargeFilledColour)
		ChargeFilledColour = { R = 255, G = 0, B = 0 }, -- T-254, cursor bar fill at full charge
		ChargeTweenTime = 0.05, -- T-254, s: a cursor bar's fill size change tweens over this (Quad InOut)
		ZoneWidth = 90, -- T-025, px
		ZoneHeight = 14, -- T-025, px
		ZoneGap = 16, -- T-025, px between the zone bar's right edge and the stamina bar's left edge
		LabelWidth = 40, -- T-025, px, numeric / text labels next to the bars
		StaminaColour = { R = 90, G = 205, B = 110 }, -- T-025
		StaminaLowColour = { R = 225, G = 60, B = 60 }, -- T-025, stamina < Stamina.SpikeCost
		GhostColour = { R = 255, G = 255, B = 255 }, -- T-025
		ChargeColour = { R = 240, G = 200, B = 70 }, -- T-025
		ZoneColour = { R = 120, G = 140, B = 255 }, -- T-025
		ZoneActiveColour = { R = 190, G = 110, B = 255 }, -- T-025, while the Zone runs (bar = time left)
		BackColour = { R = 25, G = 25, B = 30 }, -- T-025, bar background
		BackTransparency = 0.35, -- T-025
		WeakFlashTime = 0.3, -- T-027, s: stamina bar flashes red after a touch weakened by exhaustion
		WeakFlashColour = { R = 200, G = 20, B = 20 }, -- T-027, stamina bar background during that flash
		ChargeFullColour = { R = 255, G = 245, B = 190 }, -- T-027, charge fill at full charge (brighter)
		ChargeFullStroke = 2, -- T-027, px white outline on the charge bar at full charge
		OverlayTextSize = 11, -- T-027, px "RECHARGING" text inside the stamina bar
		ZoneStatusWidth = 160, -- T-027, px "T — ZONE READY" label above the Zone bar
		ZoneStatusHeight = 16, -- T-027, px
		ScoreTop = 8, -- T-131 slice 2a, px: the scoreboard line (top centre) below the top bar
		ScoreWidth = 420, -- T-131 slice 2a, px
		ScoreHeight = 22, -- T-131 slice 2a, px (text size = height - 4)
		BannerHeight = 34, -- T-131 slice 2a, px: the "Set 1 — Team 1" banner under the scoreboard
		BannerGap = 4, -- R-174, px between the scoreboard line and the banner
		PracticeTop = 72, -- R-174, px: the practice line, below the banner (ScoreTop + ScoreHeight + BannerGap + BannerHeight + 4)
		PracticeWidth = 560, -- T-027, px
		PracticeHeight = 24, -- T-027, px
		SpectatorTop = 100, -- R-174, px: the spectator hint, below the practice line (PracticeTop + PracticeHeight + 4)
		SpectatorWidth = 460, -- T-110, px
		SpectatorHeight = 28, -- T-110, px
		-- T-221: the bottom-left "Hitboxes: On / Off" button (HitboxButtonController; HUDMath.hitboxButtonRect). It flips the
		-- same ClientSettings HitboxVisuals the M menu row does. px at UIScale 1 (the HUD ScreenGuis carry no UIScale).
		HitboxButton = {
			Width = 110, -- T-221, px
			Height = 28, -- T-221, px (text size = height - 14)
			Margin = 12, -- T-221, px from the screen's left and bottom edges (and above whatever it is lifted over)
		},
		ZoneReadyColour = { R = 255, G = 230, B = 120 }, -- T-027, "ZONE READY" text
		-- T-187 item 7: failure / timing feedback in matches (TouchCallout + TouchCalloutController): one short line under
		-- the screen centre (whiff EARLY / LATE 40 ms, a reject's reason, the timing grade), newest replaces the last.
		CalloutLife = 0.8, -- T-187 item 7, s a callout stays up (pop, hold, fade; TouchCallout.look)
		LowPulseRate = 2, -- T-187 item 7, Hz: the stamina fill pulses red while stamina < Stamina.SpikeCost (TouchCallout.lowPulse; 0 = steady)
		LowPulseColour = { R = 120, G = 10, B = 10 }, -- T-187 item 7, the stamina fill at the pulse's dark end (from StaminaLowColour)
		Callout = {
			PopTime = 0.08, -- T-187 item 7, s the text scales from PopScale to 1 (ease-out)
			PopScale = 1.35, -- T-187 item 7, text scale on the show frame
			FadeTime = 0.25, -- T-187 item 7, s: the last part of CalloutLife fades out
			-- T-187 Studio row (Coder A, Dec 5): at 0.56 the ball clipped the text top on a set and a spike (ball measured
			-- at 48-55 % of the screen height through the callout's life), so it sits below the toast line (0.62) now.
			Y = 0.72, -- T-187 item 7, fraction of the screen height (was 0.56; TouchCallout.spec row 9 pins the clearances)
			Width = 360, -- T-187 item 7, px
			Height = 34, -- T-187 item 7, px (text size = height - 6)
			Colours = {
				Whiff = { R = 255, G = 220, B = 60 }, -- T-187 item 7, whiff EARLY / LATE
				Rejected = { R = 255, G = 80, B = 80 }, -- T-187 item 7, a rejected touch's reason
				Perfect = { R = 120, G = 255, B = 170 }, -- T-187 item 7 / T-165, grade PERFECT
				Good = { R = 255, G = 255, B = 255 }, -- T-187 item 7 / T-165, grade GOOD
				Off = { R = 255, G = 180, B = 90 }, -- T-187 item 7 / T-165, grade EARLY / LATE (accepted but off-centre)
			},
		},
		-- T-201 receive timing ring (client-only, cosmetic; shared/ReceiveRing). A thin ring around the incoming ball, only on
		-- the local player's screen and only for a ball from the other half that crosses their own receive box's PERFECT zone
		-- (TouchCallout.predictGrade = the server's grade rule). It shrinks from StartSize to EndSize over Lead s and is
		-- exactly EndSize at the perfect moment (Aim into the perfect window), then fades over Fade s. Sizes are the ring's
		-- outer diameter in studs; the centre stays clear (EndSize > Ball.Diameter, ReceiveRing.spec pins it).
		ReceiveRing = {
			Lead = 0.6, -- T-201, s before the perfect moment the ring appears at StartSize
			Fade = 0.1, -- T-201, s after the perfect moment it fades out at EndSize
			Aim = 0.5, -- T-201, where in the perfect window the ring closes (0 = its first perfect instant, 0.5 = its middle)
			StartSize = 7, -- T-201, studs (outer diameter at Lead s out)
			EndSize = 2.6, -- T-201, studs (outer diameter at the perfect moment; the 1.875-stud ball fits inside)
			Stroke = 2, -- T-201, px ring line thickness (thin)
			Transparency = 0.15, -- T-201, the ring's line at full strength
			ScanStep = 1 / 120, -- T-201, s between the perfect-window samples (edges then bisected to EdgeTolerance)
			EdgeTolerance = 1e-4, -- T-201, s
			MaxWindow = 0.6, -- T-201, s: the longest perfect window scanned (looks back MaxWindow + Fade, so a ring already closing keeps its target)
			Colour = { R = 255, G = 154, B = 60 }, -- T-201, T-188's receive orange (Fx Receive Mid #FF9A3C)
		},
	},

	-- T-028 aim camera (all TUNE). Mouse-locked over-the-shoulder camera; angles in degrees, distances in studs.
	Camera = {
		Distance = 12, -- T-028 TUNE, studs from the focus to the camera (start zoom)
		MinZoom = 6, -- T-028 TUNE, studs, closest mouse-wheel zoom
		MaxZoom = 400, -- T-039 human: zoom out freely (was 20), studs, farthest mouse-wheel zoom
		ZoomFactor = 1.15, -- T-039 TUNE, each wheel notch multiplies (out) / divides (in) the distance by this (was ZoomStep 2)
		MinZoomStep = 1, -- T-039, studs: a wheel notch always moves the camera at least this far
		FocusHeight = 2, -- T-028 TUNE, studs: focus = root position + (0, this, 0)
		ShoulderRight = 1.75, -- T-255 part C (was 1.5, T-028), studs the camera sits right of the focus (over the shoulder)
		MaxPitch = 80, -- T-028 TUNE, degrees up / down
		YawDegreesPerPixel = 0.36, -- T-028 TUNE, Roblox default camera rate (0.002 pi rad / px)
		PitchDegreesPerPixel = 0.27, -- T-028 TUNE, Roblox default camera rate (0.0015 pi rad / px)
		MinDistance = 1, -- T-028 TUNE, studs: a camera pulled in by an obstacle never gets closer than this
		CollisionPadding = 0.5, -- T-028 TUNE, studs the pulled-in camera stays in front of the obstacle
		LockMouse = true, -- T-028 TUNE, mouse locked to the centre and drives the camera (false: free cursor, no turning)
		FaceCamera = true, -- T-028 TUNE, character yaw follows the camera (like shift lock); false: Roblox AutoRotate
		CrosshairSize = 6, -- T-028, px, square crosshair dot
		CrosshairStroke = 1, -- T-028, px dark outline
		CrosshairColour = { R = 255, G = 255, B = 255 }, -- T-028
		CrosshairStrokeColour = { R = 20, G = 20, B = 25 }, -- T-028
		-- T-162 camera kick (local player only, cosmetic): on our own spike contact the aim camera turns by a rotation (no
		-- translation) of Kick.*Deg x the spike charge, easing to 0 over Kick.Decay s (CameraMath.kick: (1 - age / Decay)^2).
		-- Research (ANIMATION_AND_FEEL idea 7): <= 1-1.5 deg at full strength in a third-person 3D game. Player setting
		-- "CameraKick" (default on) turns it off. HUMAN FEEL on the amplitudes.
		Kick = {
			PitchDeg = 1.2, -- T-162 TUNE, degrees the view tips down at charge 1 (the spike hits down)
			RollDeg = 0.5, -- T-162 TUNE, degrees of roll at charge 1 (toward the hitting arm)
			Decay = 0.12, -- T-162 TUNE, s from full kick to none
		},
		-- T-255 part C: sprint FOV. The FieldOfView setting is the walking FOV (default 80); sprinting draws setting -
		-- SprintFovDrop, and every change of walk <-> sprint tweens over FovTween s with Back out (Roblox's EasingStyle.Back,
		-- overshoot BackOvershoot). A change of the setting itself applies at once. The aim ray uses this drawn base FOV
		-- (never the T-189 punch on top).
		SprintFovDrop = 10, -- T-255 part C, degrees
		FovTween = 0.5, -- T-255 part C, s
		BackOvershoot = 1.70158, -- T-255 part C, the Back easing's s (Roblox / Penner default)
		-- T-255 part C: walk bob (cosmetic, local): while moving the camera's focus offset (in the camera's yaw frame: x
		-- right, y up) eases toward (Amp cos(Rate t), Amp |sin(Rate t)|, 0) by Ease of the gap per 60 fps frame; stopped, it
		-- shrinks x StopKeep per 60 fps frame (both frame-rate free: 1 - (1 - Ease)^(60 dt), StopKeep^(60 dt)). x the
		-- Screen effects setting (0 % = off). Translation only: the aim direction never changes.
		Bob = {
			Amp = 0.25, -- T-255 part C, studs
			Rate = 5, -- T-255 part C, rad/s
			Ease = 0.25, -- T-255 part C, share of the gap closed per 60 fps frame while moving
			StopKeep = 0.75, -- T-255 part C, share kept per 60 fps frame when stopped
		},
	},

	-- T-043: contact feedback (client-only, cosmetic): a thump + a small white puff on every accepted touch, a thump on
	-- floor bounces and net / tape hits. Volumes 0..1 before the player's SoundVolume setting; sizes in studs.
	Feedback = {
		Kinds = {
			Receive = { Volume = 0.6, Pitch = 1.0 }, -- T-043
			Set = { Volume = 0.5, Pitch = 1.15 }, -- T-043
			Spike = { Volume = 0.9, Pitch = 0.85 }, -- T-043
			Feint = { Volume = 0.4, Pitch = 1.2 }, -- T-043
			Block = { Volume = 0.8, Pitch = 0.9 }, -- T-043
			Dive = { Volume = 0.6, Pitch = 1.0 }, -- T-043
			Serve = { Volume = 0.7, Pitch = 1.06 }, -- T-187 item 1: the float serve was silent (no entry); a clean pop ~+1 semitone (GAMEFEEL_CAMERA_AUDIO_HAPTICS §3)
		},
		Bounce = {
			MinSpeed = 4, -- T-043, studs/s vertical impact speed at or below which a floor bounce is silent
			FullSpeed = 20, -- T-043, studs/s at which a floor bounce reaches MaxVolume
			MaxVolume = 0.7, -- T-043, cap
			Pitch = 1.0, -- T-043
		},
		RechargeBreathSoundId = "", -- T-055, optional breath sound played once per Recharge breath ("" = none; HUMAN.md)
		RechargeBreathVolume = 0.25, -- T-055, quiet
		NetVolume = 0.5, -- T-043, net / tape hit thump
		NetPitch = 0.75, -- T-043
		SameEventTime = 0.05, -- R-146, s: a net / tape / floor hit this close in time (and SameEventDistance in space) to the last one played is the same hit drawn again (prediction -> answer)
		SameEventDistance = 1, -- R-146, studs
		RollOffMinDistance = 10, -- T-043, studs, full volume inside this
		RollOffMaxDistance = 150, -- T-043, studs, silent beyond this
		SoundPool = 6, -- T-043, pooled Sounds (each on its own Attachment)
		PuffPool = 6, -- T-043, pooled puff spheres
		PuffStartSize = 0.8, -- T-043, studs diameter
		PuffEndSize = 3.0, -- T-043
		PuffStartTransparency = 0.7, -- T-043, fades to 1
		PuffTime = 0.18, -- T-043, s (Quad Out)
		SpikePuffScale = 1.3, -- T-043, spike puff sizes x this
		PressTickScale = 0.3, -- T-187 item 4: the press tick (an armed release: PressAck) = the kind's thump volume x this (quieter than the thump; FeedbackMath.pressTick)
		PressTickPitch = 1.8, -- T-187 item 4: x the kind's thump pitch: a short high tick, not a second thump
		-- T-187 item 7: failure / timing sounds (built-in client assets, like the thump; x the SoundVolume setting).
		Callout = {
			SwishSoundId = "rbxasset://sounds/action_jump.mp3", -- T-187 item 7, a whiff (the arm through air)
			SwishVolume = 0.35, -- T-187 item 7
			SwishPitch = 1.6, -- T-187 item 7, a short high whoosh
			FizzleSoundId = "rbxasset://sounds/volume_slider.ogg", -- T-187 item 7, a rejected touch
			FizzleVolume = 0.5, -- T-187 item 7
			FizzlePitch = 0.55, -- T-187 item 7, a low blip (reads as "no")
			GradeSoundId = "rbxasset://sounds/volume_slider.ogg", -- T-187 item 7 / T-165, the timing grade blip
			GradeVolume = 0.3, -- T-187 item 7, under the thump
			GradePitch = { perfect = 1.6, good = 1.25, early = 0.9, late = 0.9 }, -- T-187 item 7 / T-165, x 1 (TouchCallout.gradePitch)
		},
		PuffBehindGap = 0.1, -- T-187 item 2, studs: the puff's centre sits behind the ball (along -v_out) by ball radius + the puff's end radius + this, so the grown puff never covers the ball (FeedbackMath.puffCentre)
		ParticlesOn = true, -- T-043, a few soft smoke particles with the puff
		ParticleCount = 5, -- T-043, Emit(n) once per touch
		ParticleStartTransparency = 0.6, -- T-043, fades to 1
		ParticleStartSize = 0.4, -- T-043, studs, grows to ParticleEndSize
		ParticleEndSize = 1.6, -- T-043
		ParticleLifeTime = 0.25, -- T-043, s
		ParticleSpeedMin = 2, -- T-043, studs/s
		ParticleSpeedMax = 4, -- T-043
		ParticleSpread = 180, -- T-043, degrees
		DedupeMemory = 8, -- T-043, the hitter's predicted request times remembered to skip their server echo
		-- T-165 part 1: the timing grade of a pressed touch (Receive / Set / Spike / Feint), sent to the toucher only with
		-- the server's echo (TouchMath.timingGrade). Distances are the ball's distance from the hitbox centre at the
		-- contact instant in units of the hitbox's reach (0 = centre, 1 = its surface + ball inflate + Net.HitTolerance).
		-- T-203: a Receive is measured from the platform sweet spot (TouchMath.receiveSweetSpot = RootOffset.Receive),
		-- in the same units, so PERFECT is where the ball meets the forearms.
		-- Early = still outside the box at the press or far out and still coming in; late = far out and leaving.
		Grade = {
			PerfectCentre = 0.35, -- T-165, <= this from the centre = perfect (feel: the human tunes it)
			GoodCentre = 0.75, -- T-165, <= this = good; farther = early / late by the ball's direction
		},
		-- T-189 part 0: the touch thump's tiers (FeedbackMath.touchSound with a power; GAMEFEEL_CAMERA_AUDIO_HAPTICS §3).
		-- Client-only, cosmetic: every number is a starting proposal for the HUMAN's ear. Without a power the thump keeps
		-- the flat Kinds values above. Pitch shifts are in semitones (st): pitch = Kinds.Pitch x 2^(st / 12).
		Tiers = {
			SpreadSemitones = 0.5, -- T-189, +- st of random pitch on every play (the caller's jitter -1..1 x this; never more)
			HeavyPower = 0.7, -- T-189, outgoing power p (|v0| / the kind's max speed) from which a Power kind gets heavier
			-- Kinds whose thump grows with the outgoing power: Soft volume for p < HeavyPower, rising linearly to Heavy at
			-- p = 1; the pitch moves from 0 st at HeavyPower to HeavySemitones at p = 1 (negative = lower = weightier).
			Power = {
				Spike = { Soft = 0.6, Heavy = 1.0, HeavySemitones = -2 }, -- T-189, §3 "crack + pop; volume 0.6" -> "volume to 1.0, -2 st at p = 1"
			},
			-- Kinds whose thump grows with the incoming ball speed (a dig): flat below SoftSpeed, the full low thud
			-- (HardSemitones, + HardGainDb) from HardSpeed on, linear in between.
			Incoming = {
				Kinds = { Receive = true, Dive = true }, -- T-189, §3 receive / dig / dive
				SoftSpeed = 50, -- T-189, studs/s: "Receive, soft (incoming < 50)"
				HardSpeed = 90, -- T-189, studs/s: "Dig, hard (>= 90, a spike)"
				HardSemitones = -3, -- T-189, §3 "low thud (-3 st, +3 dB)"
				HardGainDb = 3, -- T-189
			},
			-- st added per timing grade (T-165 grades), per kind. §3: "perfect +2 st and cleaner" on the set.
			Grade = {
				Set = { perfect = 2 }, -- T-189
			},
		},
		-- T-188 part 1 (GAMEFEEL_IMPACT_VFX §3 / §4; human 7:20 AM PST Dec 5: every touch gets its own colour). The
		-- touch impact's tier rows, read by FeedbackMath.impactTier. Client-only, cosmetic: starting proposals for the
		-- HUMAN's eye; the sim hash never reads them. Per row: HoldFrames (the body hit-stop frames at 60 fps), Size,
		-- Sparks (streak sparks), Life (s), Alpha (x the layers' opacity), White (the full-white hot core, own screen
		-- only), FlashFill / FlashFrames (own Highlight; FlashFrames 0 = no flash), BothHold (the hitter holds too: a stuff).
		-- T-251 (docs/art/vfx/pass3/PER_ACTION.md): each row names the layers it draws and nothing else plays: Burst (the
		-- needle burst: only the spike, the jump serve, the stuff, and the floater's 0.9-stud pop), Ring (the thin ring
		-- across v_out: the receive's platform plane; NetRing = in the net plane instead), Floor (the floor ring), Band
		-- (the burst squashed into a band). T-251 slice 2 counts (Config.Anim.Fx.Layers.Touch, own absolute studs and
		-- lifetimes, x the Remote Scale): Glints (the set's fingertip glints), Puffs (the receive's sideways puffs), Dust
		-- (the dive's floor puffs), Linger (T-256 item 2: the forward sparks that outlive the burst). A feint draws nothing.
		-- T-256 part C item 1: Size = absolute peak studs of the row's main layer (the burst, else the ring) at charge 1,
		-- distance 0, BurstScale 1; Life = that layer's lifetime, s. Remote = what every other player (teammate or
		-- opponent) sees: its fields replace the row's (Scale x Size; Sparks; Life; a layer flag false = not drawn).
		Impact = {
			Rows = {
				Spike = {
					-- T-258 item 2 (motion_v2 spike_perfect): the star 13 v2 (its own white core: no core quad) + 4 fanned
					-- sparks (+ the own-view ink, next slice); no ring, no floor ring, no lingering sparks
					-- T-270 part C slice 2 (docs/art/vfx/spike_v2/handoff/spec.md, the human's N13 keeper): the star's
					-- N13 peak, the white-hot core back (SpikeStar13 OwnCore false), 16 ink tongues; Same = every other
					-- viewer sees this row exactly as the hitter does (interview "others = same", header rule Dec 8: no
					-- Remote sub-row, no x0.55, no alpha x Remote, the core and the ink too). The hitter's own body flash
					-- (FlashFill / FlashFrames) stays the hitter's.
					perfect = {
						HoldFrames = 4,
						Size = 12.65, -- T-270: N13 ImpactBurst peak (was 6.0, T-258 v2)
						Sparks = 4, -- T-258 (was 5 + Linger 3, T-256 item 2); N13's sparks land in T-270 slice 3
						Ink = 7, -- A-279: N13's "7 big tongues" (spec.md layer 13; was 16 = the export's merged row, T-270)
						InkFleck = 9, -- A-279: N13's "+ 9 flecks" (A-281: N13.luau's own fleck look, Sheets.Look.Spike.InkFleck)
						Life = 0.22, -- T-251 (was 0.25)
						Alpha = 1,
						White = true,
						FlashFill = 0.5,
						FlashFrames = 2,
						Burst = true,
						Same = true, -- T-270 (was Remote { Scale 0.55, Life 0.18, Ink 0 }, T-251 / T-258)
					}, -- T-188, §3 "Spike perfect"; T-251 "+ the thin ring and the floor ring" (dropped by T-258 v2)
					good = {
						HoldFrames = 3,
						Size = 4.1, -- T-256 (5.5 x the old good / perfect, 3 / 4)
						Sparks = 4, -- T-258: the v2 spike's 4 fanned sparks (was 5 + Linger 3, T-256 item 2; perfect >= good)
						Life = 0.22,
						Alpha = 1,
						FlashFill = 0.7,
						FlashFrames = 1,
						Burst = true,
						Remote = { Scale = 0.55, Life = 0.18, Linger = 0 }, -- T-251 (sparks 5 -> 2); never lingering
					}, -- T-188, §3 "Spike good"; T-251 "needles + sparks, no ring"
					late = {
						HoldFrames = 2,
						Size = 3.3, -- T-251 "the needles at x 0.6"
						Sparks = 0,
						Life = 0.18,
						Alpha = 0.5,
						Burst = true,
						Remote = { Scale = 0.55, Life = 0.18 },
					}, -- T-188, §3 "Spike late"; T-251 "no sparks, no ring"
				},
				Block = {
					stuff = {
						HoldFrames = 3,
						Size = 3.5, -- T-251 "the band 3.5 x 1.2"
						Sparks = 4, -- T-256 item 2: PER_ACTION "4-6 streaks"; 4 + Linger 3 + core / band / ring = 10 (was 6)
						Linger = 3, -- T-256 item 2
						Ink = 2, -- T-258 item 3 (motion_v2 stuff_block "ink"): public, others x the Remote Scale
						Life = 0.2,
						Alpha = 1,
						White = true,
						FlashFill = 0.6,
						FlashFrames = 2,
						BothHold = true,
						Burst = true,
						Band = true,
						Ring = true,
						NetRing = true, -- T-251: the ring in the net plane
						Remote = { Scale = 0.6, Sparks = 3, Linger = 0 }, -- T-251 "the same at x 0.6: decisive for both teams" (3 sparks kept)
					}, -- T-188, §3 "Block stuff" (the ball goes down on the hitter's side)
					soft = {
						HoldFrames = 2,
						Size = 1.5, -- T-251 "a small band 1.5 x 0.6, 0.12 s": the thin ring in the net plane
						Sparks = 0,
						Life = 0.12,
						Alpha = 1,
						Ring = true,
						NetRing = true, -- T-251: the ring in the net plane
						Remote = { Scale = 1.0 }, -- T-258 item 6 / A-261: others x 1.0 (R3: equal is <=; was 0.7, T-251)
					}, -- T-188, §3 "Block soft"
				},
				Serve = {
					perfect = {
						HoldFrames = 3,
						Size = 4.4, -- T-251 "spike class at x 0.8 (needles ~4.4 studs), no floor ring"
						Sparks = 4, -- T-256 item 2: 4 + Linger 3 + core / burst / ring = 10 (was 5)
						Linger = 3, -- T-256 item 2
						Life = 0.2,
						Alpha = 1,
						White = true, -- T-251 "white: own only" (spike class)
						FlashFill = 0.7,
						FlashFrames = 1,
						Burst = true,
						Ring = true,
						Remote = { Scale = 0.55, Life = 0.18, Ring = false, Linger = 0 }, -- T-251 "x 0.55"
					}, -- T-188, §3 "Jump serve perfect"
					good = {
						HoldFrames = 2,
						Size = 3.3, -- T-251 (4.4 x 3 / 4, as the spike's good)
						Sparks = 3,
						Linger = 3, -- T-256 item 2
						Life = 0.2,
						Alpha = 1,
						Burst = true,
						Remote = { Scale = 0.55, Life = 0.18, Linger = 0 },
					}, -- T-188, §3 "Jump serve good"
					late = {
						HoldFrames = 2,
						Size = 2.6, -- T-251 (4.4 x 0.6, as the spike's late)
						Sparks = 0,
						Life = 0.18,
						Alpha = 1,
						Burst = true,
						Remote = { Scale = 0.55, Life = 0.18 },
					}, -- T-188, §3 "Jump serve late"
					float = {
						HoldFrames = 1,
						Size = 0.9, -- T-251 "a small sharp pop at the hand: 0.9 studs, 0.1 s"
						Sparks = 0,
						Life = 0.1,
						Alpha = 1,
						Burst = true,
						Remote = { Scale = 0.6, Burst = false }, -- T-258 item 6: the pop is own view only
					}, -- T-188, §3 "Float serve"; T-251: no ring
				},
				-- T-251: a set draws no burst and no ring; perfect = 2 glints (slice 2), the ribbon comes in slice 3: Size =
				-- the ribbon's width, Life its life.
				Set = {
					perfect = {
						HoldFrames = 1,
						Size = 0.35,
						Sparks = 0,
						Glints = 2, -- T-251 slice 2: "2 tiny glints at the fingertips" (own only)
						Life = 0.25,
						Alpha = 1,
						Remote = { Scale = 0.6, Glints = 0 },
					}, -- T-188, §3 "Set perfect"; T-251 (was a 1.8 burst + ring + 4 sparkles)
					good = {
						HoldFrames = 1,
						Size = 0.3,
						Sparks = 0,
						Life = 0.2,
						Alpha = 1,
						Remote = { Scale = 0.6 },
					}, -- T-251
					late = {
						HoldFrames = 0,
						Size = 0.25,
						Sparks = 0,
						Life = 0.2,
						Alpha = 1,
						Remote = { Scale = 0.6 },
					}, -- T-251 (nothing)
				},
				-- T-251: the thin ring in the platform's plane only (no star, no sparks); Architect ruling (1): the visible
				-- ring 2.4-3.2 studs [TUNE in Studio]. Others: the ring x 0.6, 0.14 s.
				-- T-258 item 4 (motion_v2 receive, newer): the painted swirl 1.6 -> 2.4 studs over 0.24 s own; others x0.6,
				-- 0.22 s. Good / late keep the old ladder (3.2 : 2.8 : 2.4) [TUNE in Studio].
				Receive = {
					perfect = {
						HoldFrames = 1,
						Size = 2.4, -- T-258 item 4 (was 3.2)
						Sparks = 0,
						Puffs = 2, -- T-251 slice 2: "2 sideways puffs off the forearms"
						Life = 0.24, -- T-258 item 4 (was 0.16)
						Alpha = 1,
						Ring = true,
						Remote = { Scale = 0.6, Life = 0.22, Puffs = 0 },
					}, -- T-188, §3 "Receive perfect"
					good = {
						HoldFrames = 0,
						Size = 2.1, -- T-258 item 4 (was 2.8)
						Sparks = 0,
						Puffs = 2, -- T-251 slice 2
						Life = 0.24, -- T-258 item 4 (was 0.16)
						Alpha = 1,
						Ring = true,
						Remote = { Scale = 0.6, Life = 0.22, Puffs = 0 },
					}, -- T-188, §3 "Receive good"
					late = {
						HoldFrames = 0,
						Size = 1.8, -- T-258 item 4 (was 2.4)
						Sparks = 0,
						Life = 0.24, -- T-258 item 4 (was 0.16)
						Alpha = 0.5, -- T-251 "late: the ring only, alpha 0.5"
						Ring = true,
						Remote = { Scale = 0.6, Life = 0.22 },
					}, -- T-188, §3 "Receive late"
				},
				-- T-251: the ring as for its incoming speed + the floor dust (Dust = puffs; no floor ring any more)
				Dive = {
					hard = {
						HoldFrames = 2,
						Size = 3.2,
						Sparks = 0,
						Life = 0.16,
						Alpha = 1,
						Ring = true,
						Dust = 4, -- T-251 slice 2: "3-5 puffs" on the floor
						Remote = { Scale = 0.6, Life = 0.14, Dust = 3 }, -- "the ring + 3 dust puffs"
					}, -- T-188, §3 "Dive" (hard |v_in|)
					soft = {
						HoldFrames = 1,
						Size = 2.8,
						Sparks = 0,
						Life = 0.16,
						Alpha = 1,
						Ring = true,
						Dust = 4, -- T-251 slice 2: "3-5 puffs" on the floor
						Remote = { Scale = 0.6, Life = 0.14, Dust = 3 }, -- "the ring + 3 dust puffs"
					}, -- T-188, §3 "Dive" (soft)
				},
			},
			-- T-188: the public-speed tier (R5: every remote viewer, and any touch with no grade), studs/s: speed >= Top ->
			-- the kind's top row, >= Mid -> its middle row, else its bottom row. The speed is the ball's OUTGOING speed for
			-- Spike / Serve / Set / Feint, its INCOMING speed for Receive / Dive (a dig is graded by what it stopped).
			-- Block has no speed tier (stuff / soft is public from the ball's direction: the caller passes it).
			Speed = {
				-- T-226 rescale (R-221), same charge share; was 115 / 90: real speeds (x Ball.TimeScale 0.85), so Top =
				-- (60 + 0.941 x (194.13 - 60)) x 0.85 (charge 0.941) and Mid = charge 0.574 (a full spike is 165.0 real)
				Spike = { Top = 158.3, Mid = 116.4 },
				-- jump serve (a Spike payload with serve = true, FeedbackMath.impactKind; the floater is always the float
				-- row); R-222 rescale to the T-226 spike, same charge share 0.647 / 0.353; was 95 / 75
				Serve = { Top = 124.8, Mid = 91.2 },
				-- R-222: real speed (x TimeScale); T-188's charge shares 0.72 / 0.39 on the level set
				-- ((33.4 + c x (Set.MaxSpeedLevel - 33.4)) x 0.85); T-242 refit (level 76.827841): was 60.6 / 45.7 on
				-- T-225's 86.2445; was 55 / 45 (Config units: Top was unreachable)
				Set = { Top = 54.9, Mid = 42.6 },
				Receive = { Top = 90, Mid = 50 }, -- T-188, incoming (the T-189 thump's SoftSpeed / HardSpeed)
				Dive = { Top = 90, Mid = 90 }, -- T-188, incoming: >= 90 = hard, else soft (two rows)
			},
			-- T-188, §4 R3 / R4: another player's effect is smaller (x Remote, a teammate's x Teammate on size and alpha),
			-- never white, half the sparks (rounded down), no flash; culled past CullDistance studs; a remote burst keeps
			-- at least MinPixels on a ScreenHeight-pixel screen at Camera.FieldOfView.
			Remote = 0.6, -- T-188, §4 R3
			Teammate = 0.8, -- T-188, §4 R3
			RemoteSparks = 0.5, -- T-188, §4 R3 "half the sparks"
			CullDistance = 90, -- T-188, §4 R4, studs
			MinPixels = 24, -- T-188, §4 R4
			ScreenHeight = 1080, -- T-188, §4 R4 (the reference screen)
			-- T-188 (human 7:20 AM PST Dec 5): each touch's colours, hot core -> inner -> mid -> outer ({ r, g, b }); every
			-- layer cools as it ages, like the spike. The uploaded pass-2 sheets are luminance-only, so the colour comes
			-- from the layers' ColorSequence: FeedbackMath.impactColors swaps the spike's palette for the kind's. Set is
			-- mint, never gold (gold reads as the yellow ball).
			Palette = {
				Spike = {
					Core = { 255, 255, 255 },
					Inner = { 255, 224, 244 },
					Mid = { 255, 95, 200 },
					Outer = { 155, 77, 255 },
				}, -- T-194 (unchanged)
				Block = {
					Core = { 255, 255, 255 },
					Inner = { 216, 248, 255 },
					Mid = { 63, 208, 255 },
					Outer = { 30, 107, 255 },
				}, -- T-188 #D8F8FF #3FD0FF #1E6BFF
				Receive = {
					Core = { 255, 255, 255 },
					Inner = { 255, 230, 204 },
					Mid = { 255, 154, 60 },
					Outer = { 210, 69, 42 },
				}, -- T-188 receive / dig / dive #FFE6CC #FF9A3C #D2452A
				Set = {
					Core = { 255, 255, 255 },
					Inner = { 221, 255, 240 },
					Mid = { 63, 224, 160 },
					Outer = { 18, 156, 106 },
				}, -- T-188 mint #DDFFF0 #3FE0A0 #129C6A
				Serve = {
					Core = { 255, 255, 255 },
					Inner = { 242, 246, 255 },
					Mid = { 185, 200, 255 },
					Outer = { 116, 135, 200 },
				}, -- T-188 #F2F6FF #B9C8FF #7487C8
			},
			-- T-188 part C (GAMEFEEL_CASE_STUDIES §3; FeedbackMath.holdFrames / blockHolds): the body hit-stop by power x
			-- grade, at 60 fps, body only (never the ball or the sim). Spike: floor((Base + PowerGain x p) x g), capped at
			-- Cap, p = the spike's power 0..1 (its speed over Spike.MinSpeed..MaxSpeed), g = Grade[tier]. Set: SetPerfect
			-- frames on a perfect set, else 0. Receive / Dig / Dive (digger only, T-198): floor(Receive x w x g), w = the
			-- incoming weight (ReceiveRecoil.weight over Tiers.Incoming: 0 at a soft ball, 1 at a hard one). Serve: its
			-- row's HoldFrames. Another player's hold x Remote, a teammate's x Teammate (Smash's player-count factor),
			-- rounded down. Block: per outcome, the blocker's and the spiker's frames (the human's pick: the spiker longer).
			Hold = {
				Base = 2, -- T-188 part C, §3 "floor((2 + 3p) x g)"
				PowerGain = 3, -- T-188 part C
				Cap = 6, -- T-188 part C, frames
				Grade = { perfect = 1.5, good = 1, late = 0.7 }, -- T-188 part C, g (early counts as late)
				SetPerfect = 1, -- T-188 part C, "Set: 0-1 (perfect only)"
				Receive = 2, -- T-188 part C / T-198, frames at incoming weight 1 and g 1 ("1-2 frames on a hard dig")
				Remote = 0.5, -- T-188 part C, x an opponent's / spectated player's hold
				Teammate = 0.75, -- T-188 part C, x a teammate's hold
				Block = {
					stuff = { Blocker = 3, Spiker = 5 }, -- T-188 part C (human pick: both freeze, the spiker longer)
					soft = { Blocker = 2, Spiker = 0 }, -- T-188 part C, "soft block touch: blocker 1-2, spiker 0"
					joust = { Blocker = 4, Spiker = 4 }, -- T-188 part C, simultaneous hands: both 4
				},
			},
			-- T-188 part C: the two-layer confirmation (FeedbackMath.confirmLayers): the neutral thump + burst on the
			-- input frame; the grade colour, callout and perfect layer on the server echo, without the sparkle when the
			-- echo comes more than EchoLate s after the press.
			EchoLate = 0.15, -- T-188 part C, s
			-- T-188 part C: anti-mash (FeedbackMath.mashGrade): a graded press less than MashWindow s after the previous
			-- graded press shows at most "good" (feedback only; the server's ball never reads a grade).
			MashWindow = 0.25, -- T-188 part C, s (> Net.OwnRetouchGuard 0.15: a double press the server refuses is also capped)
			-- T-188 part C: the public perfect marker (FeedbackMath.publicMarker): after a PERFECT touch of a Marker kind,
			-- teammates and spectators see one tiny silent sparkle at MarkerScale (the remote scale); opponents see nothing
			-- and the grade text stays private. After contact only, so it reveals nothing early.
			Marker = { Receive = true, Dig = true, Dive = true, Set = true }, -- T-188 part C ("a PERFECT dig or set")
			MarkerScale = 0.6, -- T-188 part C, x the toucher's own size (= Remote)
			-- T-188 part A slice 2 (GAMEFEEL_IMPACT_VFX §3, case-study §3-4): the per-touch shapes on the pooled layers.
			-- Burst rows: the sparks fly in the Sparks layer's forward cone around v_out (T-250 pass 3). Band rows (block):
			-- the burst squashed into a band (BandSquash), the sparks radial in the net plane. NetRing rows: the thin
			-- ring in the net plane at the hands; next to a burst (the stuff) it lives BandLife s. T-251: the receive's
			-- flat burst (FlatSquash) and the stuff ring's BandScale are gone (no receive burst; sizes are the row's studs).
			Shapes = {
				BandSquash = -1.5, -- T-188 part A slice 2 (ParticleEmitter.Squash, -3..3)
				BandLife = 0.15, -- T-188 part A slice 2, s ("0.15 s, stuff only")
			},
		},
	},

	-- T-189 part 0: camera feel (client-only, render only; GAMEFEEL_CAMERA_AUDIO_HAPTICS §3 / §4). Trauma 0..1 adds up
	-- (capped at 1) and decays linearly; the shake is a rotation of trauma^2 x the caps (CameraMath.shake), never a
	-- translation, and never moves the aim (CameraMath.shaken / aimFrame). Every number is a HUMAN eye proposal; the
	-- caps are §4's hard comfort caps (no setting goes above them). T-189 proper wires the triggers and the slider.
	CameraFeel = {
		Shake = {
			PitchDeg = 1.5, -- T-189, §4 cap: degrees of pitch at trauma 1
			YawDeg = 1.5, -- T-189, §4 cap
			RollDeg = 0.8, -- T-189, §4 cap
			Frequency = 17, -- T-189, Hz of the noise (§4: 15-20 Hz)
			Decay = 3, -- T-189, trauma lost per s (§4: >= 3/s, so a full shake is gone in <= 0.35 s)
		},
		-- Trauma each action adds (the local player's own touch unless noted; §3 table).
		Trauma = {
			Receive = 0.1, -- T-189, soft receive (incoming < Feedback.Tiers.Incoming.SoftSpeed)
			Dig = 0.3, -- T-189, hard receive / dig (incoming >= HardSpeed); linear in between
			Dive = 0.15, -- T-189, on the floor hit
			BlockTouch = 0.15, -- T-189, a soft block touch
			BlockStuff = 0.35, -- T-189, a stuff block (the ball goes back down)
			SpikeSoft = 0.15, -- T-189, a spike below Feedback.Tiers.HeavyPower
			SpikeBase = 0.2, -- T-189, a heavy spike: SpikeBase + SpikePerPower x p
			SpikePerPower = 0.25, -- T-189
			JumpServeScale = 0.8, -- T-189, a jump serve = the spike row x this
			KillNear = 0.2, -- T-189, a kill landing within KillNearDistance of you (either team)
			KillNearDistance = 8, -- T-189, studs
			PassBy = 0.1, -- T-189, an opponent's spike passing within PassByDistance of you
			PassByDistance = 6, -- T-189, studs
		},
		-- FOV punch on a heavy spike: + PerPowerDeg x p on top of the player's FOV setting (capped at MaxDeg), up over
		-- Rise s, back over Fall s (§3 "FOV +2°·p (40 ms out, 180 ms back)"; §4 cap <= 3° and <= 0.25 s).
		Fov = {
			MinPower = 0.7, -- T-189, below this power no punch
			PerPowerDeg = 2, -- T-189
			MaxDeg = 3, -- T-189, §4 cap
			Rise = 0.04, -- T-189, s
			Fall = 0.18, -- T-189, s
		},
		-- T-189 part C: directional kicks on your own touch (CameraMath.pushKick): the view pitches up / back toward
		-- your own court (the ball pushed you), rotation only, (1 - age / Decay)^2, x the Screen effects setting.
		Push = {
			StuffDeg = 0.8, -- T-189, own stuff block (§ case studies: "0.8° pitch pushed back")
			DigDeg = 0.5, -- T-189 / T-198, own hard receive / dig at weight 1 (<= 0.5°), x the ReceiveRecoil weight
			Decay = 0.15, -- T-189, s from full to none
		},
	},

	-- T-189 part C: game audio (client-only, cosmetic). SoundGroups under SoundService; every bank's Ids are
	-- placeholders ("") until Coder A uploads docs/art/sfx (T-189 part A): a bank with no id plays nothing, and the
	-- contact's main layer falls back to the built-in thump (ContactFeedback). Volumes are the README's starting
	-- points, for the HUMAN's ear. SfxMath has the rules.
	Audio = {
		-- Base SoundGroup volume, x the player's slider (EffectsVolume / CrowdVolume / UIVolume). Crowd and UI also
		-- take the master SoundVolume at the group; Effects sounds take it per sound (FeedbackMath.touchSound's master).
		Groups = {
			Effects = 1, -- T-189
			Crowd = 0.25, -- T-189, README "Crowd group Vol 0.25"
			UI = 0.5, -- T-189, README "UI group Vol 0.5"
		},
		-- Crowd ducking under a heavy spike (power >= Feedback.Tiers.HeavyPower) or a stuff block (Rocket League's mix:
		-- the ball is never made louder). Full Db for Hold s, then back to 0 dB linearly over Release s.
		Duck = {
			Db = -5, -- T-189, §: -4 to -6 dB
			Hold = 0.15, -- T-189, s
			Release = 0.08, -- T-189, s (Hold + Release = 0.23 s: §: 150-250 ms)
		},
		Pool = 3, -- T-189, Sounds per take (a take can overlap itself this many times)
		NoRepeat = true, -- T-189, never the same take twice in a row (SfxMath.pick)
		-- Banks: Ids = the takes (one per docs/art/sfx variant, "" until uploaded), Group, Volume (the layer's own
		-- volume; the main contact layer takes FeedbackMath.touchSound's instead), Positional (false = 2D).
		Banks = {
			ReceiveSoft = { Ids = { "", "", "" }, Group = "Effects", Volume = 0.45 }, -- receive/receive_soft_v01-03
			ReceiveFirm = { Ids = { "", "", "" }, Group = "Effects", Volume = 0.6 }, -- receive/receive_firm_v01-03
			ReceiveHard = { Ids = { "", "", "" }, Group = "Effects", Volume = 0.8 }, -- receive/receive_hard_v01-03
			Dig = { Ids = { "", "", "", "" }, Group = "Effects", Volume = 0.75 }, -- dig/dig_v01-04 (Dive touches)
			Set = { Ids = { "", "", "", "" }, Group = "Effects", Volume = 0.45 }, -- set/set_clean_v01-04 (Set, Feint)
			SpikeLight = { Ids = { "", "", "", "" }, Group = "Effects", Volume = 0.6 }, -- spike/spike_light_v01-04
			SpikeHeavy = { Ids = { "", "", "", "" }, Group = "Effects", Volume = 1 }, -- spike/spike_heavy_v01-04
			SpikeSub = { Ids = { "", "" }, Group = "Effects", Volume = 0.5, Positional = false }, -- spike/spike_sub (own, p >= HeavyPower)
			SpikeSweetener = { Ids = { "", "" }, Group = "Effects", Volume = 0.35 }, -- spike/spike_sweetener (all, p >= HeavyPower)
			BlockTouch = { Ids = { "", "", "", "" }, Group = "Effects", Volume = 0.6 }, -- block/block_touch_v01-04
			BlockStuff = { Ids = { "", "", "", "" }, Group = "Effects", Volume = 0.85 }, -- block/block_stuff_v01-04
			NetRattle = { Ids = { "", "", "" }, Group = "Effects", Volume = 0.5 }, -- net/net_rattle_v01-03
			ServeFloat = { Ids = { "", "", "", "" }, Group = "Effects", Volume = 0.7 }, -- serve/serve_float_v01-04
			Bounce = { Ids = { "", "", "", "" }, Group = "Effects", Volume = 0.7 }, -- bounce/bounce_v01-04
			CrowdRoar = { Ids = { "", "" }, Group = "Crowd", Volume = 0.5, Positional = false }, -- crowd/crowd_roar_v01-02
			-- T-199: the crowd that builds over a rally and the near-miss cues (RallyAudio). Loop = one looped Sound, not a pool.
			CrowdBed = { Ids = { "" }, Group = "Crowd", Volume = 1, Positional = false, Loop = true }, -- crowd/crowd_bed (12 s loop)
			CrowdSwell = { Ids = { "", "" }, Group = "Crowd", Volume = 0.5, Positional = false }, -- crowd/crowd_swell_v01-02
			CrowdOhh = { Ids = { "", "" }, Group = "Crowd", Volume = 0.5, Positional = false }, -- crowd/crowd_ohh (not made yet)
			TapePing = { Ids = { "", "" }, Group = "Effects", Volume = 0.5 }, -- net/tape_ping (not made yet; tape + antenna)
			LetCord = { Ids = { "", "" }, Group = "Effects", Volume = 0.6 }, -- net/let_cord (not made yet; a serve on the tape)
		},
		-- Extra layers: SpikeSweetener volume Low at HeavyPower -> High at p = 1 (README 0.35 -> 0.65); a stuff block
		-- also plays NetRattle x StuffRattle and CrowdRoar x StuffRoar.
		SweetenerHigh = 0.65, -- T-189
		StuffRattle = 0.4, -- T-189, README "net_rattle 0.4"
		StuffRoar = 0.5, -- T-189, README "crowd_roar 0.5"
		-- T-199: rally intensity (RallyAudio.touch): 0 at the serve, min(touches / FullTouches, 1) x (SpeedFloor + (1 -
		-- SpeedFloor) x min(average outgoing speed / FullSpeed, 1)), never lower within a rally, capped at 1. Cosmetic only.
		Rally = {
			FullTouches = 8, -- T-199, touches after the serve to full intensity (the 8th touch sounds bigger than the 1st)
			FullSpeed = 70, -- T-199, studs/s average outgoing speed for the full speed factor
			SpeedFloor = 0.6, -- T-199, the speed factor of a rally of slow touches
			SizeGrowth = 0.15, -- T-199, feedback size (touch volume, puff, Impact.scale) x (1 + this x intensity); cap 0.15
			BedLow = 0.6, -- T-199, the crowd bed's gain at intensity 0 (1 at full)
			BedTime = 1.5, -- T-199, s for the bed's gain to move 0 -> 1 (no jump at a new rally)
			SwellAt = 0.75, -- T-199, intensity that starts the crowd swell (once per rally)
		},
		-- T-199: near-miss cues (RallyAudio.landing / antennaHit / pingPitch).
		NearMiss = {
			JustOut = 1, -- T-199, studs outside the line that still get the crowd "ohh"
			PingSlow = 20, -- T-199, studs/s at or below which the ping is PingLow
			PingFast = 100, -- T-199, studs/s at or above which the ping is PingHigh
			PingLow = 0.8, -- T-199, ping PlaybackSpeed (Rocket League's crossbar ping: pitch follows speed)
			PingHigh = 1.3, -- T-199
		},
	},

	-- T-189 part C: the global flash limiter (WCAG 2.3.1 / XAG 118): at most MaxPerSecond flash starts in any 1 s
	-- window and impact flashes at least MinGap s apart, across every effect (FlashGate). "Reduce flashing" uses the
	-- Reduced* values. The Hit flashes toggle (FlashEffects) off = none at all.
	FlashLimit = {
		MaxPerSecond = 3, -- T-189, §: <= 3 flash starts / s
		MinGap = 0.34, -- T-189, s between impact frames
		ReducedMaxPerSecond = 1, -- T-189, with Reduce flashing on
		ReducedMinGap = 1, -- T-189, s, with Reduce flashing on
		ReducedIntensity = 0.5, -- A-193, x each flash's peak (brightness / opacity) with Reduce flashing on
	},

	-- T-039: per-player client settings (ClientSettings); T-041 adds saving + the settings menu.
	Settings = {
		Defaults = {
			ShiftLock = true, -- T-039 human: Left Ctrl toggles; on = mouse-locked aim camera, off = free cursor + RMB-drag
			-- T-042 Camera tab
			MouseSensitivity = 1, -- T-042, multiplies Camera.YawDegreesPerPixel / PitchDegreesPerPixel
			InvertY = false, -- T-042, mouse up looks down
			FieldOfView = 80, -- T-255 part C (was 70, T-042), degrees: the walking FOV (sprint = this - Camera.SprintFovDrop)
			StartZoom = 12, -- T-042, studs, camera distance on start (= Camera.Distance; the wheel zooms from here)
			-- T-042 Graphics tab (client-local)
			Shadows = true, -- T-042, Lighting.GlobalShadows
			PostEffects = true, -- T-042, subtle Bloom + ColorCorrection (Config.UI.Graphics)
			BallShadow = true, -- T-042, = Ball.ShowShadow (set below)
			LandingMarker = true, -- T-042, = Ball.ShowLandingMarker (set below)
			HitboxVisuals = true, -- T-042, = Debug.ShowHitboxes (set below)
			TouchReadout = true, -- T-042, = Debug.ShowTouchReadout (set below; shown only in practice)
			FpsCounter = false, -- T-042, small top-left FPS label
			ContactEffect = true, -- T-043, white air puff on every touch
			ImpactEffects = true, -- T-194, the spike's wind-up, layered impact and trail (off = none of them; other touches keep the puff)
			FlashEffects = true, -- T-194, the bright white core flashes of the spike / Stillpoint (photosensitivity; no full-screen flashes either way)
			TouchCallouts = true, -- T-187 item 7, whiff EARLY / LATE, reject reason, timing grade + their sounds (matches and practice)
			SoundVolume = 0.8, -- T-043, 0..1, multiplies every contact / bounce / net thump
			ScreenEffects = 100, -- T-189 part C, %: scales every camera kick, shake and FOV punch (replaces T-162's CameraKick on/off; a saved CameraKick false loads as 0)
			ReduceFlashing = false, -- T-189 part C, the stricter flash limit (Config.FlashLimit.Reduced*)
			ReduceMotion = false, -- T-271 FxKitHost's viewer reads it (a Look's fallback); no menu row until T-257
			EffectsVolume = 1, -- T-189 part C, 0..1, the Effects SoundGroup (every contact / bounce / net sound)
			CrowdVolume = 1, -- T-189 part C, 0..1, the Crowd SoundGroup
			UIVolume = 1, -- T-189 part C, 0..1, the UI SoundGroup
			ReceiveRing = true, -- T-201, the receive timing ring on your own incoming ball (human pick: ON by default)
			HeatMapBetweenRallies = false, -- T-099 part 2: show the team heat map after each point we concede (hidden at the next serve); never forced on
		},
		-- T-041: numeric settings -> { min = , max = , step = } clamp range (SettingsSchema.sanitize); step is the slider's.
		Ranges = {
			MouseSensitivity = { min = 0.2, max = 3, step = 0.05 }, -- T-042
			FieldOfView = { min = 50, max = 110, step = 1 }, -- T-042, degrees
			StartZoom = { min = 6, max = 60, step = 1 }, -- T-042, studs
			SoundVolume = { min = 0, max = 1, step = 0.05 }, -- T-043
			ScreenEffects = { min = 0, max = 100, step = 5 }, -- T-189 part C, %
			EffectsVolume = { min = 0, max = 1, step = 0.05 }, -- T-189 part C
			CrowdVolume = { min = 0, max = 1, step = 0.05 }, -- T-189 part C
			UIVolume = { min = 0, max = 1, step = 0.05 }, -- T-189 part C
		},
		MaxPayloadBytes = 4096, -- T-041, JSON-encoded SettingsSave payloads above this are refused
		MaxBindingsPerAction = 2, -- T-041, extra input names in a saved action binding are dropped
		SaveDebounce = 2, -- T-041, s: the client sends SettingsSave this long after the last settings change
		WriteInterval = 6, -- T-041, s: at most one DataStore write per player per this long (the latest is written later)
		SaveRequestsPerSecond = 4, -- T-041, SettingsSave requests per player per second beyond this are dropped
		LoadRetries = 2, -- T-041, extra GetAsync attempts after a failure on join
		RetryDelay = 1, -- T-041, s between GetAsync attempts / while waiting for DataStore budget
		CloseWaitTime = 20, -- T-041, s BindToClose waits at most for the last writes
		LeftWriteRetries = 2, -- R-113, failed writes retried (each WriteInterval s later) for a player who has left, then dropped
	},

	-- T-041 settings menu look (our own style). Sizes in px at 1080p (UIScale = clamp(viewport height / 1080, min, max)),
	-- colours 0..255 RGB, times in s.
	UI = {
		TypingReleaseGrace = 0.05, -- T-122 owner rows: s after a TextBox / the chat bar loses focus that a key still counts as typed (Esc / Enter release the focus before InputBegan fires; UX, not gameplay)
		Settings = {
			Width = 680, -- T-041
			Height = 460, -- T-041
			SidebarWidth = 170, -- T-041
			RowHeight = 40, -- T-041
			RowGap = 6, -- T-041
			ScaleMin = 0.7, -- T-041
			ScaleMax = 1.3, -- T-041
			ReferenceHeight = 1080, -- T-041, px viewport height at which UIScale = 1
			OpenScale = 0.96, -- T-041, UIScale factor the panel opens from
			TweenTime = 0.18, -- T-041, open / close (Quad Out)
			HoverTime = 0.1, -- T-041, row hover tween
			KnobTime = 0.12, -- T-041, toggle knob slide
			PulseTime = 0.5, -- T-041, "Press a key..." pulse half period
			CornerRadius = 14, -- T-041, panel
			SmallCorner = 8, -- T-041, rows / buttons / keycaps
			BackColour = { R = 16, G = 18, B = 24 }, -- T-041 dark glass
			BackTransparency = 0.08, -- T-041
			StrokeColour = { R = 255, G = 255, B = 255 }, -- T-041
			StrokeTransparency = 0.88, -- T-041
			StrokeThickness = 1, -- T-041, px
			AccentColour = { R = 62, G = 224, B = 197 }, -- T-041
			TextColour = { R = 235, G = 238, B = 245 }, -- T-041
			SecondaryColour = { R = 150, G = 156, B = 170 }, -- T-041
			RowTransparency = 0.94, -- T-041, row background (white) transparency
			RowHoverTransparency = 0.88, -- T-041, row background on hover
			KeycapColour = { R = 34, G = 38, B = 48 }, -- T-041
			ToggleWidth = 40, -- T-041, pill toggle
			ToggleHeight = 22, -- T-041
			KnobInset = 3, -- T-041, px between the knob and the pill edge
			OffColour = { R = 70, G = 75, B = 88 }, -- T-041, toggle track when off
			GearSize = 36, -- T-041, gear button (top-right, below the Roblox top bar)
			GearMargin = 10, -- T-041, px from the right edge / below the top bar inset
			TitleSize = 22, -- T-041, text sizes
			HeadingSize = 17, -- T-041
			BodySize = 15, -- T-041
			SmallSize = 13, -- T-041
			SliderWidth = 170, -- T-042, px slider track + value label area
			SliderTrackHeight = 4, -- T-042, px
			SliderKnob = 14, -- T-042, px knob diameter
			ValueWidth = 44, -- T-042, px value label right of the track
		},
		-- T-042 Graphics tab: the post effects the client adds to Lighting (subtle; off = Enabled false).
		Graphics = {
			BloomIntensity = 0.35, -- T-042
			BloomSize = 24, -- T-042
			BloomThreshold = 0.95, -- T-042
			Brightness = 0.02, -- T-042, ColorCorrection
			Contrast = 0.06, -- T-042, ColorCorrection
			Saturation = 0.08, -- T-042, ColorCorrection
			FpsInterval = 0.5, -- T-042, s between FPS label updates (2 / s)
			FpsTextSize = 13, -- T-042, px
		},
		-- T-099 part 2 client: the team heat-map panel (HeatMapController / HeatMapView). Px at 1080p (the Settings UIScale
		-- rule), colours 0..255 RGB. One hue, light -> dark blue by count / the heaviest cell's count (T-099 part 1's ramp).
		HeatMap = {
			CellSize = 46, -- T-099, px per grid cell
			Margin = 12, -- T-099, px panel padding
			HeaderHeight = 44, -- T-099, px: title + scope line above the grid
			NetHeight = 6, -- T-099, px: the net band drawn above row 1
			InfoHeight = 150, -- T-099, px: the breakdown box under the grid
			RightOffset = 24, -- T-099, px from the screen's right edge
			TopOffset = 150, -- T-099, px from the top (below the touch readout's top-right corner)
			LightColour = { R = 222, G = 235, B = 247 }, -- T-099, a cell with 1 point when the heaviest has many
			DarkColour = { R = 8, G = 48, B = 107 }, -- T-099, the heaviest cell
			EmptyColour = { R = 40, G = 44, B = 54 }, -- T-099, a cell nobody scored in
			NetColour = { R = 235, G = 238, B = 245 }, -- T-099
			DarkTextAbove = 0.55, -- T-099, ramp share above which a cell's count is drawn in light text
			TopCells = 5, -- T-099, the panel's "top cells" list (as tools/heatmap's top 5)
		},
	},

	-- T-044 procedural body animations (BodyAnimator / PoseMath). Poses are docs/ANIMATION_RESEARCH.md §10 sheet values in
	-- the sheet convention (PoseMath header): degrees per joint, pair names for both sides, a side's own name
	-- overrides. Omitted joints = 0. Timings (seconds) are in TuneList (standing rule T-038).
	Anim = {
		BlendIn = 0.12, -- T-044, s a hold pose (stance, set, dip, ...) takes to blend in
		BlendOut = 0.15, -- T-044, s a hold pose takes to blend out (back to Roblox's walk / idle)
		-- T-187 item 8 (GAMEFEEL_RESPONSIVENESS §3.6): the holds the local player starts with a press blend in faster
		-- (same QuadOut ease-out); blend-outs and other bodies' holds keep BlendIn / BlendOut. PoseMath.holdBlend.
		PlayerHoldBlendIn = 0.07, -- s
		PlayerHolds = { Stance = true, SetReady = true, Block = true, JumpCharge = true },
		-- R-209 item 3: the longest offset (studs) a joint other than Root may slide by (TUNE; PoseMath.clampJoint clamps the offset's
		-- length, direction kept). Room for RIG_SHOULDERS N2 (forward 0.35, in 0.13, up 0.08 = 0.38) and N4 (in 0.30); today's
		-- limb / Waist offsets are the breath shrug (<= 0.08). Root (hip height, the dive's drop) has no bound.
		JointOffsetMax = 0.5,
		-- T-187 item 5 (§3.2): our spike's swing jumps ahead when its touch is sent, so the hitting hand meets the ball this
		-- long after the send: the thump, the camera kick and the hit-stop line up. HitStop.contactShift. Half a frame, not
		-- the research's 1/60: the send lands mid-frame, the next step comes a little under 1/60 s later, and a full-frame
		-- lead then reached the ball a frame late (Studio 2026-12-05: 1/60 -> 2 frames in 5 of 6; 1/120 -> the next frame).
		SpikeContactLead = 0.00833, -- s (1/120: a plain number for TuneApply)
		-- T-187 item 4 (§3.1): the press acknowledgement's "commit" micro-pose. On a receive / set / spike release (fired
		-- or armed), the kind's pose below is added to the hold (degrees / studs, sheet convention) at PressAck.weight:
		-- full on the press frame, eased out over Time (~3 frames at 60 fps, 2 at 30). Receive: the platform locks and the
		-- knees sink; Set: the hands load; Spike / Feint: the hitting arm pulls a little further back into the cock.
		PressAck = {
			Time = 0.05, -- s
			Poses = {
				Receive = {
					Root = { offset = Vector3.new(0, -0.08, 0) },
					Shoulders = { pitch = -4 },
					Elbows = { pitch = -6 },
					Hips = { pitch = 5 },
					Knees = { pitch = -7 },
				},
				Set = {
					Elbows = { pitch = 8 },
					Wrists = { pitch = -10 },
					Hips = { pitch = 3 },
					Knees = { pitch = -4 },
				},
				-- the cock's own directions (SpikeCocked): trunk further away (yaw < 0), arm drawn back (pitch < 0), elbow folded
				Spike = { Waist = { yaw = -4 }, RightShoulder = { pitch = -6 }, RightElbow = { pitch = 8 } },
				Feint = { Waist = { yaw = -2 }, RightShoulder = { pitch = -4 }, RightElbow = { pitch = 5 } },
			},
		},
		SpikeCockBlend = 0.13, -- §10.5, s the spike cocking pose takes to blend in (Wedaman: prep 0.13-0.14 s)
		-- T-071 TUNE: the spike's post-contact tuck, as a weight on the SpikeScrunch key's offset from SpikeAction
		-- (0 = no scrunch, 1 = the fitted pose, up to 1.5; the §8 clamp caps the hips at 130 / knees at -145). At 0 the
		-- scrunch keys are dropped (PoseMath.activeKeys): SpikeAction goes straight to SpikeFollow.
		-- T-076: 1.0 -> 0, the human reference is a real spike; raise for the SPIKED-style tuck.
		-- T-078 human: SPIKED tuck back on (T-076 had set 0).
		SpikeScrunch = 1,
		-- R-034 TUNE: a spike started in the air has its post-contact keys squeezed (PoseMath.fitKeysToAir) so the unfold
		-- (SpikeFollow) lands this many seconds before touchdown (>= the largest leg delay, ankles 0.04) ...
		SpikeLandMargin = 0.04,
		-- ... but never faster than this fraction of the authored timing (shorter air: the scrunch dial fades to 0 instead).
		SpikeFitMinScale = 0.45,
		-- T-268 B3 TUNE, s: a touchdown that comes before the airborne swing reached its unfold key (SpikeFollow: a late
		-- remote swing, an over-predicted landing) holds the landing one-shot until the unfold, at most this long
		-- (PoseMath.landingWait). 0 = the old cut at touchdown.
		SpikeLandWaitMax = 0.12,
		-- R-228 TUNE, deg/s: the most a leg joint turns on the spike's way out of the tuck (the human's 12 deg a 60 fps frame
		-- = 720, less the flight drift / toe flatten on top). PoseMath.paceUnfold ends the tuck hold early (then lowers the
		-- dial) so the unfold fits before touchdown at this rate. Was ~1900 on a tap (the squeezed QuadOut unfold).
		SpikeUnfoldRate = 690,
		-- A-239 (Q-186) TUNE: over the last ToeClearTime s before the predicted touchdown every flight frame's ankles turn
		-- linearly to the level-foot pitch (PoseMath.toeClear), so the pointed toes never reach through the floor (FlightFall's
		-- toes hang ~0.25 below the standing sole; level feet land 0.08-0.09 above it). 0.08, not A-239's ~0.05: a tap spike's
		-- legs are still unfolding then, so the level target itself moves (-29 -> +10 deg) and 0.05 turned the ankle 818 deg/s
		-- (0.06: 720, 0.07: 653, 0.08: 610; tests/SpikeFit A-239 sweep, worst of 30 / 60 / 144 fps).
		ToeClearTime = 0.08,
		-- R-233 (Studio, 9 plain jumps): the Humanoid's grounded flag (FloorMaterial ~= Air) flips while the root is still
		-- 1.07-1.10 studs above its take-off height (BodyAnimator's own read; 1.08-1.20 at Gravity 30), about a frame before
		-- the root is back at that height. The flatten above counts its ToeClearTime down to that flip, one frame early
		-- (JumpMath.flagLandIn), so it is whole on the last airborne frame. Was: down to the take-off height, so the
		-- grounded frame's foot plant turned the last ~50 % of the flatten in one frame (679-1666 deg/s live).
		ToeClearLift = 1.1,
		-- A-250 (Q-195) TUNE: a landing shot (Landing / SpikeLanding / BlockLanding, LegsToRun) under a run start hands Root
		-- and the legs to the locomotion (PoseMath.handLegs) once the root's ground speed reaches Speed (studs/s), over Time
		-- (s) but never faster than Rate (deg/s) on the widest leg gap (PoseMath.landRunStep; 690 = 720 less a margin for
		-- the poses' own motion, tests/LandRun worst 688): the trunk / arms keep the settle. Was: the crouched legs stayed
		-- under the running root until the shot's @hold key, so both planted feet skated ~0.45-0.5 s under SpikeLanding,
		-- ~0.2 s under Landing (Studio, T-184 part A slice 2); offline SpikeLanding at h 13: 9.4 -> 0.9 studs.
		LandRun = { Speed = 4, Time = 0.12, Rate = 690 },
		-- A-251 (Q-196) TUNE: an airborne hold whose knees fold past Knee (deg; a SpikeCharge still held when a tap's air runs
		-- out: knees -107) hands its legs (Hips / Knees / Ankles) to the plain flight pose before the touchdown: it starts once
		-- the grounded flag is due within ToeClearTime + its own time at Rate (deg/s, the widest leg gap) + Lead (s), so the
		-- flatten then works on a normal leg (PoseMath.heldLandStep / heldLandLegs). Root and the upper body keep the charge.
		-- Was: the flatten turned the folded legs' ankles ~90 deg in the last 3-4 airborne frames (1600-2250 deg/s live).
		HeldLand = { Knee = -90, Rate = 600, Lead = 0.02 },
		-- T-077 human TUNE: hitting-arm travel x1/speed, start times unchanged; 1 = the T-076 timing (Spike.FastJoints).
		-- T-078 human: SPIKED whip, 1.5 -> 2.5, and the arm's delays scale too (OneShots.Spike.FastJointsScaleDelays).
		SpikeArmSpeed = 2.5,
		-- T-078 TUNE: the SpikeCharge wind-up builds through the whole charge instead of arriving at SpikeCockBlend and
		-- holding: SpikeWindupFirst of the way to SpikeCocked by SpikeCockBlend, then linearly to all of it at SpikeWindupTime
		-- (s after the charge started; PoseMath.spikeWindup). Animation only: the charge power and timing are unchanged.
		SpikeWindupFirst = 0.65,
		-- T-184 (ANIM_ATTACK §3 SpikeCocked) TUNE: the hitting arm's own SpikeWindupFirst (PoseMath.SpikeHittingArm): 0.9 of the
		-- way to the cock by SpikeCockBlend (0.13 s), so the bow shows on a quick spike; the trunk and neck keep the 0.65 -> 1
		-- build over SpikeWindupTime (the human's T-078 ask). = SpikeWindupFirst gives the T-078 pose. Animation only.
		SpikeWindupFirstArm = 0.9,
		SpikeWindupTime = 0.5,
		LandMinAir = 0.2, -- T-044, s airborne before a touchdown plays the landing absorb (no dip on small steps)
		-- T-181 part 2 (MOTION_WEIGHT_BALANCE §3.2) TUNE: the Landing / BlockLanding key scaled by the impact (PoseMath.landScale):
		-- clamp(|vy| / RefVy x (SpikeMul after a spike), Min, Max), vy = the last airborne frame's (studs/s). The Root dip, trunk
		-- and arms scale; the legs are re-solved so the soles stay on the floor (PoseMath.landingKey). Root dip = 0.5 x scale:
		-- a hop 0.2, a full block jump ~0.5, a full spike 0.65. Client pose only.
		LandScale = { RefVy = 73, Min = 0.4, Max = 1.3, SpikeMul = 1.25 },
		-- T-198 (human 8:35 AM PST Dec 5) TUNE by eye: the receive recoil (shared/ReceiveRecoil). Weight = smoothstep of the
		-- incoming ball speed over Feedback.Tiers.Incoming SoftSpeed .. HardSpeed (50 .. 90 studs/s: a soft ball adds nothing, a
		-- spike is full). On the Receive shot clock: 0 at the contact key, full at +Peak, gone at +Recover (ReceiveEnd 0.28).
		-- The platform swings back (Shoulders pitch -) and folds up (Elbows +), the trunk rocks back (Waist +), the Root goes
		-- back and down; added before the foot pin, so planted feet stay and the legs absorb. Shoulders 0 .. Knees 0 = off.
		-- Peak 0.07 (not 0.06) keeps the recoil's own step under 12 deg a frame at 60 fps. Client pose only.
		ReceiveRecoil = {
			Peak = 0.07,
			Recover = 0.23,
			Shoulders = 30,
			Elbows = 15,
			Trunk = 10,
			RootBack = 0.2,
			RootDown = 0.1,
			Knees = 12,
			-- T-198 part 2 (human 8:55 AM PST Dec 5: "build both and show me and I'll pick") TUNE by eye: a cosmetic slide of up
			-- to SlideBack studs on a full spike (weight 1) only; the Root and the pinned feet move back together, rising with
			-- the recoil and handed back with the foot pin over "@hold". 0 = planted (the default until he picks; 0.3 = the other).
			SlideBack = 0,
		},
		-- T-202 (human 10:40 AM PST Dec 5: "your arms should meet the ball in your hitbox rather than just reflecting off";
		-- pick "lean to make up the distance, kind of like a lunge"; RECEIVE_CONTACT.md §4.2) TUNE: the receive-contact layer
		-- (shared/ReceiveContact). The contact is predicted on the drawn path (closest approach to the platform sweet spot
		-- Forward ahead / Up above the root, or the box-skin entry for buffered presses and bots), smoothed by a critically
		-- damped spring; the needed reach goes to the lunge zone pose, then the hips, the spine lean, a small foot slide and
		-- last a draw-only ball cheat. The platform IK aims the forearms (Proximal up from the wrists), on from tc - IkLead,
		-- full by tc - IkFull, held to tc + one frame, out over IkRelease. Client presentation only: the hash doesn't move.
		ReceiveContact = {
			Forward = 1.4, -- = BallPhysicsEditor.RootOffset.Receive.Back
			Up = 0.2, -- = BallPhysicsEditor.RootOffset.Receive.Down
			Horizon = 1.2,
			ScanStep = 1 / 60,
			PredictRadius = 7,
			HalfLife = 0.04,
			MaxSpeed = 40,
			Repick = 1.5,
			Inertia = 0.15,
			ZoneLead = 0.6,
			LungeReach = 2.5,
			HipShift = 1.0,
			HipSpeed = 12,
			-- A-255 (b): the leg-rate fallback's re-plant pulls the Root back onto the planted feet by <= ReplantShare x the
			-- frame's hip room (the layer re-solves without it next frame, so a whole pull-back pops back on top of the
			-- next step: row 68d's hips 1.03 x HipSpeed at 1; 0.5 keeps the hips and the skate (72c) inside their bars)
			ReplantShare = 0.5,
			SpineHeight = 1.6,
			MaxLean = 15,
			LeanLead = 0.4,
			SlideMax = 0.4, -- human pick (10:40 AM): the feet may slide on the widest balls
			LowY = -1.2,
			WaistY = 0.2,
			HighY = 1.8,
			IkLead = 0.3,
			IkFull = 0.1,
			IkRelease = 0.2,
			Rate = 360, -- 6 deg a 60-fps frame
			LastRate = 720, -- 12 deg a 60-fps frame
			LastWindow = 0.1,
			FrameCap = 12, -- deg a 60-fps frame = 720 deg/s (A-229: a rate, the same at every fps)
			Proximal = 0.25,
			DigSpeed = 70,
			DigBias = 7,
			CheatMax = 0.5,
			CheatLead = 0.05, -- R-206 TUNE: s the cheat eases in over before tc (= 3 frames at 60 fps)
			SideTime = 0.05, -- R-206 TUNE: s after the touch the sideways cheat is gone in (= 3 frames at 60 fps)
			AlongDecay = 0.85, -- per 60-fps frame (decay applies AlongDecay ^ (s x 60))
			-- T-202 item 7: a body asks the drawn ball for its platform gap (the draw-only cheat) from this reach weight up
			NudgeWeight = 0.5,
			-- T-202 part 2c item 6 TUNE: our armed receive's shot starts so its contact key lands at the predicted contact; the
			-- touch keeps that shot when it fires within PrestartKeep s of the contact it was timed to (else it restarts it)
			PrestartKeep = 0.1,
			-- T-202 part 2d (A-207) TUNE: when the raw contact time moves by more than TcJump s between frames (our press arming:
			-- closest approach -> the earlier box entry; an entry re-pick), the IK / body envelopes read a tc eased to the new
			-- one over min(TcEase, new tc - now) s, so arming doesn't pop the weights and the contact frame stays at full weight
			TcEase = 0.067,
			TcJump = 0.01,
			-- A-253 (3) TUNE: the ease grows with the switch: min(TcEaseGain x |the tc's move|, TcEaseMax) s, never under
			-- TcEase (a slab-sized switch, <= 0.019 s, keeps TcEase); the cap new tc - now still holds. A-255 (b): on (was 0 =
			-- the fixed TcEase): 3.5 / 0.25 holds row 55 on the T-244 box (worst 1.43 x); the Rigid 0 let-go leaks it exposed
			-- (ReceiveRigidRows 68d / 72b) are fixed in the body layer (row 72c)
			TcEaseGain = 3.5,
			TcEaseMax = 0.25,
			-- T-202 part 2a: the platform layer drives ArmReach's Receive mode: the forearm point (not the hands) is solved onto
			-- the ball's surface along the platform normal, weighted by the IK envelope and the reach gate (1 within the whole
			-- budget, 0 by PredictRadius). 0 = T-161's hands-on-the-ball reach (the "before" of the human's pair).
			-- FLAG A made:T-202 decide:T-202 rule:none state:RELEASE
			On = 1, -- T-202 TUNE (discrete)
			PassRise = 3, -- T-202 TUNE: before the touch the pass is nominal: up 3 : 1 forward along the facing (~72 deg)
			Passes = 5, -- T-202: forearm-point solve passes (each takes up the last one's platform-point miss; stops under 0.01). On the
			-- 585-point Stance grid the 192 points the arms reach miss > 0.15 after 2 passes: 49, 3: 4, 4: 1, 5: 0 (most stop at 2-3)
			-- R-205 TUNE: the reach budget per axis in the root's frame (receive-contact/animation_techniques.md §4 "Numbers for
			-- our hitbox"). Sideways: LungeReach, HipShift, the lean (SpineHeight x sin MaxLean), ArmSide, SlideMax, CheatMax.
			-- Fore / aft: StepReach (step-in / sit-back), ForeHips, ForeLean, ArmFore, ForeCheat. Up / down: VertReach (the
			-- low / high zone), VertHips (knee + hip drop), VertLean, ArmVert (platform pitch), VertCheat. The cheat vector is
			-- capped at CheatMax (vertical first) whatever the axes ask.
			ArmSide = 0.3,
			StepReach = 1.0,
			ForeHips = 0.8,
			ForeLean = 0.4,
			ArmFore = 0.5,
			ForeCheat = 0.3,
			VertReach = 1.0,
			VertHips = 0.8,
			VertLean = 0.3,
			ArmVert = 0.5,
			VertCheat = 0.3,
			-- T-202 part 2b TUNE (the body layer, ReceiveContact.body): the Root (hips) moves by LungeHip x the zone share +
			-- the hip share, down only, at most DropMax; the near foot steps straight out sideways StepOut x the hips' sideways shift (T-205) (lifted StepLift
			-- mid-step); the far foot stays planted unless the far leg would spread wider than LegFlat (hip to ankle, flat),
			-- then it slides (at most SlideMax with the budget's slide) and past that the shift gives way. The zone keys add
			-- the trunk: side zones roll the inside shoulder down (Waist roll; the Root stays level so legIK keeps both feet; T-205:
			-- no yaw, the chest stays on the root's look), low folds
			-- forward, high sits up. Authored for Left / Centre; Right = PoseMath.mirror(Left). After the touch the layer lets
			-- go over BodyRelease s. Client pose only: the hitbox and the hash don't move.
			LungeHip = 0.6,
			DropMax = 0.7,
			StepOut = 1.3,
			StepLift = 0.2,
			LegFlat = 1.3,
			BodyRelease = 0.35,
			FarAbduct = 45, -- deg: a planted leg's hip stays >= its flat spread x cot(this) above its ankle (the drop gives way)
			StepFlat = 1.0, -- studs: the near foot lands at most this far (flat) from its hip (§8 hip abduction 50 deg)
			LegReach = 0.95, -- legs reach at most this x (thigh + shin) under the layer (a bent knee: no knee snap near straight)
			-- T-208 items 3 + 4 TUNE (SIDE_RECEIVE.md §4.4 + the 8:15 PM addendum, human pick "Body goes to ball"): the feet by
			-- the contact's sideways distance d from the sweet spot and the time to it. |d| <= NoStep: no step (platform tilt +
			-- a small hip shift); less than ShuffleTime s to contact: one lateral step (the lunge); <= OneStep: the lunge, or one
			-- step-close pair with OneStepClose 1 (A-216 item 2, built at 0: Q-176); else a step-shuffle that moves the drawn
			-- body min(|d| - NoStep, Travel) studs off the root: step-close pairs (A-212: the
			-- ball-side foot out until a foot is StepFlat from its hip, the far foot closes, never narrower than the hips),
			-- each step ShuffleStep s (shorter when the time is short), the feet planted between steps and still from StepStop
			-- s before contact; it steps back mirrored (the far foot leads home) after the hold. HipBack / HipUp: the hips' room
			-- behind / above the stance for the rigid platform (ArmReach.hipsForRigidPlatform; down = DropMax, fore = ForeHips).
			NoStep = 1.0,
			OneStep = 3.0,
			-- FLAG A made:A-216 decide:A-243 rule:none state:FLIPPED
			OneStepClose = 1, -- A-216 item 2 (discrete, Rigid only): 1 = one step-close pair on a one-step ball; 0 = the lunge (Q-176). Flipped with Rigid (A-243)
			ShuffleTime = 0.6,
			Travel = 3.0, -- human pick (8:15 PM Dec 5): the travel cap S is 3.0 (was 1.5)
			ShuffleStep = 0.15,
			StepStop = 0.1,
			HipBack = 0.6,
			HipUp = 0,
			CatchUp = 0.35, -- T-208 part A step 2 (the 8:15 PM addendum): the step back's steps fit in this many s (HipSpeed wins)
			-- T-208 part A step 1: the receive layer's arms as one rigid platform (ArmReach.rigidReceive: the hips take
			-- what the joined shape can't reach inside HipShift / HipBack / ForeHips / DropMax / HipUp, net of the body
			-- layer's own shift, at most HipSpeed studs/s; the ankles stay; one shared shoulder step aims it) instead of
			-- solvePlatform's per-hand aims. 0 = today's per-hand solve. Flipped after the T-208 re-shoot (the human's
			-- with / without). Part A step 2: with Rigid on, the footwork above drives the feet too (frame latches the plan,
			-- the budget is what's left after the travel, ReceiveContact.footLayer draws it before the body layer).
			-- FLAG A made:T-208 decide:A-243 rule:none state:FLIPPED
			Rigid = 1, -- T-208 (discrete); flipped 1 with OneStepClose 1 + TiltSide 12 (A-243, the human's pick 5:55 PM Dec 7)
			-- T-208 item 2 (part A step 2; SIDE_RECEIVE.md §1 item 4, "tilt, no twist"): with Rigid on, the trunk tilts
			-- through the Waist roll so the platform's face turns toward the pass: the ball-side shoulder up, the far one
			-- down, by the platform normal's sideways lean (ReceiveContact.tilt), at most TiltMax deg, chest yaw 0. It
			-- replaces the side zone keys' Waist roll below (which drops the ball-side shoulder: + roll = left shoulder
			-- down, by FK) and the reach lean (ArmReach.lean): the reach comes from the feet and hips, the tilt only aims.
			TiltMax = 20, -- deg [assumption: no measured frontal-plane data, SIDE_RECEIVE.md §6]
			-- A-214 item 1: the visible technique cue on top of the normal's term (which is ~1 deg on our build): the Waist
			-- rolls the ball-side shoulder up by TiltSide x the side share (ReceiveContact.tiltRoll), all of it gated by s =
			-- smoothstep of a phase that rises over TiltIn once both feet are planted (level while stepping) and falls
			-- over TiltIn at the touch / a lifted foot. Total <= TiltMax. Rigid only.
			TiltSide = 12, -- deg [assumption: no measured frontal-plane data, SIDE_RECEIVE.md §6; ~0.4 stud on the shoulder line]
			TiltIn = 0.15, -- s [assumption: technique.md §2 item 5, T-208 item 6 "angle set by tc - 0.15"]
			-- A-214 item 2 lever 2: the pelvis rolls the near hip down by PelvisRoll x s x the side share (the Waist carries
			-- the shoulder line back, so item 1's tilt still shows; legs re-pinned). 0 = off (row 62's table: STATUS A-214).
			PelvisRoll = 0, -- deg [I: OUT_OF_REACH.md / out-of-reach/report.md §5.1, up to 12]
			-- A-217 item 1 (REAL TECHNIQUE FIRST: straight, locked arms on the platform, SIDE_RECEIVE.md §1 item 2): with
			-- Rigid on, both elbows move together (one shared value: the joined shape stays whole) from the hold's bend
			-- toward ElbowSet over tc - ElbowFrom ... tc - ElbowBy (ReceiveContact.elbowSet), each frame <= stepLimit.
			ElbowSet = 0, -- deg elbow bend at contact (A-206 row 2: >= 170 deg straight)
			ElbowFrom = 0.6, -- s before tc the elbows start straightening
			ElbowBy = 0.15, -- s before tc they are set (T-208 item 6: "angle set by tc - 0.15")
			-- A-217 item 3 (b): the rigid hips' final Root offset (the shift + the legs' re-pin drop) moves at most HipStep
			-- studs/s (0.1 stud a 60 fps frame, class F), replacing HipSpeed for the rigid hips and their let-go.
			HipStep = 6,
			-- A-219 (the human's guard, T-214: never a joint snapping more than 12 deg a frame, in seconds, class F): no leg
			-- joint (hip, knee, ankle; its whole turn) of the receive body layer or the rigid hips turns faster than LegRate
			-- deg/s (12 a 60-fps frame, 24 at 30, 5 at 144). ReceiveContact.body holds its weight / hip shift back by
			-- bisection, ArmReach.rigidReceive its Root move; the stepping leg's own cap reads it too (was FrameCap a frame).
			LegRate = 720,
			ZoneKeys = {
				-- T-205 (human 4:15 PM Dec 5): the trunk stays square to the root's look (the camera with ShiftLock): no Waist
				-- yaw, no near-hip turn-out; the side reach is the sideways lean (Waist roll, inside shoulder down), the wide
				-- stance and the arms. The near foot steps straight out sideways (ReceiveContact.body).
				-- T-208 item 2: + Waist roll drops the LEFT shoulder (FK), so these drop the ball-side shoulder; with
				-- Rigid on, zoneDelta leaves their Waist roll out and ReceiveContact.tilt sets it (ball-side up).
				LowLeft = {
					Root = { pitch = -6 },
					Waist = { pitch = -8, roll = 30 },
				},
				WaistLeft = { Waist = { roll = 30 } },
				HighLeft = { Waist = { pitch = 6, roll = 18 } },
				LowCentre = { Root = { pitch = -8 }, Waist = { pitch = -8 } },
				WaistCentre = {},
				HighCentre = { Root = { pitch = 8 }, Waist = { pitch = 6 } },
			},
		},
		-- T-213 part C (human pick "Hands overhead", 8:15 PM PST Dec 5; OVERHEAD_HIGH.md, overhead-high/report.md §6) TUNE:
		-- high receives use the hands (shared/HighReceive, pure; wired by T-213 part A). h = ball centre above the root at
		-- the touch: hands from HandsY (soft) / HardHandsY (incoming >= ReceiveContact.DigSpeed), left again only below the
		-- threshold - Hysteresis. Soft -> overhead pass (hands apart), hard -> overhead dig (hands joined in a cup). A
		-- switch blends over Blend s and starts only while tc - now >= Blend + ReceiveContact.LastWindow, so it is never
		-- half-way at contact. The drawn body steps back (BackMax x (1 - f), f = ball ahead of the root; up to BackBehind
		-- for a ball behind the root) and further until the ball centre is HeadClear from the head centre (cap
		-- ClearMax). Client presentation only: the real ball, box and touch time never change (hash unchanged).
		HighReceive = {
			-- T-213 part A: 1 = BodyAnimator draws the hands layer (HighReceive.frame) over the receive layer; 0 = off (the
			-- forearm platform on every ball, the with / without capture)
			On = 1,
			HandsY = 1.0,
			HardHandsY = 0.6,
			Hysteresis = 0.1,
			Blend = 0.22, -- s: Stance -> OverheadDig is a 98 deg step (elbows); x 1.5 (smoothstep peak) / 0.22 = 668 deg/s < 720 (12 deg a 60-fps frame)
			BackMax = 0.6,
			BackBehind = 1.4,
			HeadClear = 1.85, -- the report's contact band is 1.55-1.9 from the head centre; 1.55 folds the elbows past 130 (FK row)
			ClearMax = 1.5,
			SideMax = 0.75, -- studs the hips slide toward a side ball (report §6.2 "hips <= 0.75 ... get behind it")
			-- R-215 (report (c) "Sideways, two hands overhead"): the trunk tilts toward a side ball through the Waist roll,
			-- 0 while |x| <= TiltFrom, linear to TiltMax deg at |x| >= TiltFull (HighReceive.sideTilt)
			TiltMax = 20,
			TiltFrom = 1.0,
			TiltFull = 1.5,
			-- A-210 (Q-159): a very high ball draws the Root up toward standing (the legs extend into it):
			-- clamp((h - RiseFrom) / RiseSpan, 0, 1) x RiseMax studs, before bodyShift (HighReceive.rise)
			RiseFrom = 2.3,
			RiseSpan = 0.3,
			RiseMax = 0.45,
			-- hand targets round the ball (ArmReach.targets offsets): pass hands 1.7 apart (the Set's are 2.0), dig touching
			PassOffsets = { Side = 0.85, Down = 0.35, Back = 0.5 },
			DigOffsets = { Side = 0.57, Down = 0.75, Back = 0.55 },
			PassPush = 0.35, -- studs the hands extend along the pass's launch direction over PushTime
			DigPush = 0.25, -- studs the dig's arms straighten up
			PushTime = 0.06,
			-- T-213 part A: the body's move (bodyShift + rest) is drawn as a step, on the blend weight k: the lead foot (the ball's
			-- side) over k 0..StepSplit, the trail foot over k (1 - StepSplit)..1, lifted StepLift studs x sin, scaled by its
			-- travel / StepFull (HighReceive.stepFeet)
			-- T-213 part A: the hands only for a contact within ReachSide studs sideways of the root (R-215's reached cells, |x| <=
			-- 2.0); further out (T-206's "Outside" receives, |x| ~5) the forearm platform keeps it: its lunge reaches further
			ReachSide = 2.0,
			FootSpeed = 10, -- T-213 part A: studs/s a stepping foot's peak (a drop step; the hips' HipStep is 6)
			LetGo = 0.4, -- T-213 part A: s at least for the hands' weight 1 -> 0 (the step back: ~0.24 s a foot)
			StepSplit = 0.5, -- one foot at a time (an overlap lifts both: a hop)
			StepLift = 0.2,
			StepFull = 0.4,
		},
		-- T-181 part 3 (MOTION_WEIGHT_BALANCE §3.3) TUNE: a grounded one-shot with PinFeet (Receive, Set, BackSet, Serve) started
		-- from a planted hold keeps each ankle where it was at the shot's start (PoseMath.feetPin / pinFeet, legIK per leg), so the
		-- keys' Root offsets shift the weight over still feet instead of sliding both along; the pin eases out over the last
		-- ("@hold") segment. Planted feet cap the rise: a leg reaches at most Reach x (thigh + shin) (0.99 = ~17 deg of knee
		-- bend), and the Root drops for the rest (receive / set contact ~0.17-0.19 stud lower than the keys). Client pose only.
		-- T-268 B1 (PUBLISHED_ONLY_AUDIT): MaxDrop (studs) caps the Root drop a grounded one-shot's pin may add (pinFeet); the
		-- deepest legit drop is 0.322 (BackSet from Stance; Set 0.285, Receive 0.260, tests/ReceiveShotFloor row 2), and a pin
		-- taken from shifted ankles dropped 1.4+ (the hips into the floor). Client pose only.
		FootPin = { Reach = 0.99, MaxDrop = 0.5 },
		ReadyMaxSpeed = 8, -- T-044, studs/s: the ready stance fades out linearly between 0 and this ground speed
		-- T-186 part C (ANIM_DEFENSE_ATHLETIC §2; set_block.md §6.2 rows 1 / 4 / 8; client pose only, BlockMotion, wiring part A):
		-- BlockReadyArmFloor: inside Block.MaxNetDistance the BlockReady arms keep at least this weight at any ground speed,
		-- so a blocker sliding along the net keeps the "will block" hands up (BlockMotion.readyHold). 0 = off (T-044).
		-- BlockOver: the arms go "over" only above the tape: weight = smoothstep of (the Block hold's wrist height - the net
		-- top) from Lo to Hi studs, between BlockTakeoff's bent way-point and the full Block hold (BlockMotion.overWeight);
		-- it withdraws the arms on the way down by itself (set_block.md "Reach: when", in place of a vy-only BlockFall). Rate:
		-- the drawn weight moves at most Rate / s (BlockMotion.stepOver): the root crosses the 0.8-stud band in ~2 frames
		-- at take-off speed and the arms travel 40 deg, so an unlimited key moves them ~3400 deg/s. A-230: the guard is a
		-- rate, 720 deg/s (12 deg a 60 fps frame): 17 / s = ~690 deg/s, the fastest whole rate under it at 30 / 60 / 144
		-- (18 = 725; was 6 = 240 deg/s for 8 deg a 30 fps frame). Floor 0.7, not T-186's 0.6: on T-210's BlockReady arms (S(100, -5, -20)) 0.6
		-- leaves the hands 0.26 below the shoulders over a still arm; 0.7 = 0.11 above (tests/BlockPass row 1).
		BlockReadyArmFloor = 0.7,
		BlockOver = { Lo = 0.3, Hi = 1.1, Rate = 17 },
		ApproachSpeed = 12, -- §10.4, studs/s: moving at least this fast when the jump charge starts = approach variant
		HeelPlantTime = 0.06, -- §10.4, s the approach's last-step heel plant (ankles +25) lasts at the start of the dip
		HeelPlantAnkle = 25, -- §10.4, degrees of ankle dorsiflexion during the heel plant
		-- T-211 part A (attack_serve.md S1 b / c) TUNE: the approach charge is a timed step-close. The run's last right step
		-- is down at the charge start; the left leg is still in the air (Lift added onto the dip + Approach) and comes down
		-- linearly over PlantTime s onto Approach's plant (S3: 0.95-1.05 ahead). Linear, not eased: the knee's 70 deg over
		-- 0.12 s is 583 deg/s, under the 720 deg/s guard at 30 / 60 / 144 (an eased bump peaks 1.5x = 875). The charge
		-- length stays the player's: after PlantTime the pose is the plant hold. On = 0: the frozen dip (before T-211).
		ApproachStep = {
			On = 1,
			PlantTime = 0.12, -- s, [F19] / Colvin plant set-up 0.09-0.10 + the planting step's swing
			-- s, the right ankle's heel plant (+HeelPlantAnkle for HeelPlantTime) eases to the level foot over this, so the
			-- toes come down at <= 720 deg/s (it snapped in one frame before T-211). R-229: 0.05 -> 0.07: the plant now pivots
			-- on the heel (the leg re-solved as the foot turns), so the ankle's level pitch moves with the turn: 0.05 sampled
			-- at 30 fps was 866 deg/s, 0.06 719, 0.07 616 (tests/ApproachStep row 2)
			HeelRelease = 0.07,
			-- added at weight 1 at the charge start. The audit's +35 / -70 was fitted on the pre-part-C Approach (LeftHip 25,
			-- no LeftKnee); on today's plant (LeftHip 0, LeftKnee +28) it lifts the sole 0.27. +60 / -95 gives the audit's
			-- own in-air leg back (hip 85, knee -90 at dip 0.25): left sole +0.59, 0.89 ahead. Knee 95 / 0.12 s = 792 deg/s
			-- against the dip's -135 deg/s on the same knee = 657 net (tests/ApproachStep row 3).
			Lift = { LeftHip = { pitch = 60 }, LeftKnee = { pitch = -95 } },
			-- T-211 part A (Q-189): the switch from Roblox's run (T-215) into the approach charge took ~2 frames whatever
			-- the run's phase (live: LeftHip 2307-2502 deg/s with the left foot trailing, its toe 0.17-0.20 under the floor).
			-- From the charge start every leg joint turns at most CatchUpRate deg/s from what was drawn last frame (the
			-- Animator's run included) until it has caught up with the charge pose and the hold blend is done; meanwhile the
			-- Root (the dip's drop) rises so every sole stays >= min(the rest sole, the charge pose's own sole) - SwingClear:
			-- the hips come down only as fast as the legs fold (straight legs under a dropped Root put a toe 0.3 under the
			-- floor). Client pose only.
			CatchUpRate = 720, -- deg/s, the human's Dec 5 guard (12 a frame at 60)
			-- studs. A-247 (Q-192): also the grounded JumpCharge hold's floor: FloorGuard raises the Root (no joint
			-- change) so each sole is >= the rest sole - SwingClear (the Dip's Root drop sank both 0.09 under live)
			SwingClear = 0.02,
		},
		DipMinScale = 0.25, -- §10.4, the jump dip at charge 0 is this fraction of the full dip ("from a 25 % crouch")
		LookWeight = 0.6, -- §11 rule 5, 0..1 how far the head turns from the pose's neck toward the ball
		LookRate = 10, -- T-044, 1/s exponential approach of the head look (higher = snappier)
		NetSendInterval = 0.1, -- T-044, s between pose updates sent to the server (<= 10 Hz)
		NetChargeStep = 0.1, -- T-044, a replicated pose charge is sent rounded to this step
		-- T-055 §6 Recharge breathing (PoseMath.breathCurve / breathPose): heavy, fast, out-of-breath. One breath = 1 / Rate s,
		-- inhale (eased) for the first Inhale fraction, then a sharper exhale ("huff"). At the inhale peak the trunk lifts
		-- WaistLift degrees, the head NeckLift, the shoulders shrug Shrug studs, the body rises RootBob studs, and the arms
		-- take ShoulderComp / ElbowComp degrees (fitted in Studio) so the palms stay on the thighs.
		Breath = {
			Rate = 0.7, -- T-055, Hz (~40 breaths/min after a hard sprint); T-186 §6: the rate at zero stamina
			FullRate = 0.45, -- T-186 §6 TUNE, Hz at full stamina: the breath slows from Rate to this as stamina fills (PoseMath.rechargeBreathRate), a "nearly full" tell
			Inhale = 0.4, -- T-055, fraction of a breath spent inhaling
			WaistLift = 5.5, -- T-055 4.5; T-186 §6 5.5 (+20 %, reads from far), degrees of Waist pitch at the inhale peak (rounds back on the exhale)
			NeckLift = 2, -- T-055, degrees of Neck pitch following the trunk
			Shrug = 0.1, -- T-055 0.08; T-186 §6 0.10 (+20 %), studs both shoulders rise at the inhale peak
			RootBob = 0.03, -- T-055, studs the body rises at the inhale peak
			ShoulderComp = -1, -- T-055 (tools/recharge_fit) 1; T-186 §6 refit -1 (tests/AthleticPass row 4), degrees of shoulder pitch at the inhale peak (keeps the palms planted)
			ElbowComp = -13, -- T-055 / T-075 (-13.5 -> -14 on T062; T-186 §6 refit -13; fit: the elbow straightens as the trunk lifts), degrees of elbow pitch at the inhale peak (keeps the palms planted)
		},
		OwnBlockDedupe = 0.5, -- R-061 / R-199 TUNE, s: a server-resolved block plays our BlockPress unless one started this recently (0.5: the echo arrives one one-way latency after our press; two real blocks by one player can't be 0.5 s apart)
		OwnSpikeDedupe = 1, -- R-062 TUNE, s: a server-resolved block's payload plays our own Spike / Feint swing unless one started this recently (it played from our request)
		BotVelocitySmooth = 0.08, -- T-088 TUNE, s: time constant of a bot's observed velocity (PoseMath.observedVelocity; its root is anchored)
		BotRenderDelay = 1 / 30, -- T-091 TUNE, s: clients draw bot roots this far behind the newest replicated sample (BotInterp; ~one 30 Hz replication interval)
		IdleMaxSpeed = 0.5, -- T-059 TUNE, studs/s: standing slower than this with no other hold = the Idle hold (our breathing replaces Roblox's idle)
		-- T-059 idle breathing (PoseMath.idleBreathLayer), the human's 9:25 PM FINAL SPEC (copy of a SPIKED idle clip from
		-- behind; overrides the 7:30 PM dip values and the 9:15 PM chest-only revision): 0.75 Hz, the head and shoulders rise
		-- ~0.2 stud with the feet planted. T-172 (human pick (c) of A-158, 6:13 PM Dec 3): the rise comes from the legs
		-- (LegRise: the knees / hips / ankles give at the exhale bottom and straighten to the standing Idle at the inhale peak,
		-- feet held by leg IK), not the Waist (WaistRise 0: a Waist offset opens the R15 waist seam as tall as itself); the
		-- arms flare out and back, trailing the chest by 0.24 s at full stamina (ArmLag 0.18 of a breath). Full on the Idle hold (the legs-apart
		-- Poses.Idle), half on the Ready / Stance / BlockReady / SetReady holds. Rate follows the stamina fraction (TiredRate
		-- when empty, Rate when full); the phase is advanced, never recomputed, and starts per character.
		IdleBreath = {
			Rate = 0.75, -- T-059 TUNE, Hz at full stamina (clip: head-up peaks every 1.33 s)
			TiredRate = 1.1, -- T-059 TUNE, Hz at zero stamina
			Inhale = 0.4, -- T-059 TUNE, fraction of a breath spent inhaling (rising)
			WaistLift = 2, -- T-059 TUNE, degrees of chest lift (puff) at the inhale peak
			WaistRise = 0, -- T-059 TUNE (T-172: 0, the rise is LegRise; any Waist rise opens the R15 waist seam as tall as itself), studs the upper body rises at the Waist at the inhale peak
			NeckLift = -1, -- T-059 TUNE, degrees of neck pitch at the inhale peak (keeps the head level)
			Shrug = 0, -- T-059 TUNE (A-158: 0, the shoulders ride the Waist rise with the head), studs both shoulders rise at the inhale peak
			LegRise = 0.1, -- T-172 TUNE (was T-059's RootDip, the same mechanism; T-192: 0.1, the human's pick of 11:50 PM Dec 4, was the clip's 0.2), studs the legs lift the body from the exhale bottom to the inhale peak (standing Idle height at the peak), feet planted by leg IK. The head top rises about as much (0.2 took ~55 deg of knee at the bottom on the T062 leg)
			ArmFlare = 12, -- T-059 TUNE (A-158), degrees of shoulder roll outward at the arm peak (clip: hand span +13 % of the height, ~0.65 stud)
			ArmLag = 0.18, -- T-059 TUNE, share of a breath the arm flare peaks after the upper body's rise peak (the arms trail the chest): 0.24 s at Rate 0.75
		},
		-- T-162 hit-stop (shared/HitStop; ANIMATION_AND_FEEL idea 2, Sakurai / Lethal League): on a spike or block contact
		-- the hitter's drawn body holds the contact pose for HitStopFrames / HitStop.FrameRate s, then the one-shot resumes
		-- from that point (its clock loses the hold, so nothing pops or skips). Cosmetic, every client, every hitter: the
		-- ball, the sim, the server, the hitboxes and the other bodies keep running. The hold starts when the hitting hand
		-- reaches the contact key (HitStop.contactAt: the Spike's fast arm at ~0.081 s, BlockPress's press key at 0.06 s);
		-- our own spike holds only once its touch is really sent (a buffered / whiffed swing doesn't). A touchdown during the
		-- hold ends it at once. 0 = off.
		HitStopFrames = 3, -- T-162 TUNE (human feel; research 2-4), frames at HitStop.FrameRate
		HitStop = {
			FrameRate = 60, -- T-162, the frame rate HitStopFrames counts at (the hold is in seconds, any fps)
			-- T-162, the one-shots that hold (Feint: a soft tip, no); T-210 part A: BlockRecoil, the touch over the held press
			-- T-186 part C slice 2 (§3): Dive, on a real dig touch only (part A arms it on the dive hold; the dive's own
			-- contact is HitStop.diveContactAt = DivePhases.Contact, carried in the shot's def as ContactAt)
			Shots = { Spike = true, BlockPress = true, BlockRecoil = true, Dive = true },
			-- T-210 part A: these hold on the touch frame itself (shot clock 0: the pressed block as it meets the ball), not
			-- on their keys[2] (the give / the slab tipping back come after the hold)
			AtTouch = { BlockRecoil = true, BlockSoft = true },
			-- R-227: after an AtTouch hold the drawn body catches up to the live pose (the press, the reach weight and the
			-- root moved on under the hold) at most this fast, every joint (HitStop.limitJoint; the human's 12 deg a 60-fps
			-- frame, A-229), instead of in one frame (Studio 4d6d5e2: the shoulder stepped 23 deg = 1322 deg/s)
			ReleaseRate = 720, -- R-227, deg/s
		},
		-- T-161 hands meet the ball (shared/ArmReach): for the last Reach.Lead s before a predicted contact (the drawn ball's
		-- closest pass within Reach.PredictRadius of the shoulders, while a SetReady / Stance / Block / SpikeCharge hold waits
		-- for it) the reaching arm(s) blend toward the ball by our own arm IK, then let go over Reach.Release s after the touch.
		-- Cosmetic, client pose only (hitboxes and the sim hash unchanged). T-192: on (the human's pick `arm-reach`, 11:50 PM
		-- Dec 4, after the T-161 / A-172 captures), with Reach.Lean 10.
		-- FLAG A made:T-161 decide:T-192 rule:none state:FLIPPED
		ArmReach = 1, -- T-161 TUNE (discrete): 1 = the arm-reach layer on
		-- T-210 part A: the set's pre-contact drive (shared/SetDrive, Poses.SetContact; on ArmReach's predicted contact, so
		-- off with ArmReach 0 too). 0 = the set starts from the full SetReady crouch on the touch (the with / without captures).
		SetDrive = 1, -- T-210 TUNE (discrete)
		-- T-210 part A: the block's drawn body (shared/BlockMotion, T-186 part C's helpers): the Block hold's arms go from
		-- BlockTakeoff's bent way-point to the hold by the hold's wrist height above the tape (BlockOver), the BlockPress
		-- layer comes in over the last Reach.Lead s before ArmReach's predicted block contact and stays after the touch,
		-- and the touch plays BlockRecoil (a stuff) / BlockSoft over it, its hit-stop on the touch frame (HitStop.AtTouch).
		-- 0 = today's Block hold + the BlockPress one-shot on the touch (the with / without captures).
		BlockDrive = 1, -- T-210 TUNE (discrete)
		Reach = {
			Lead = 0.1, -- T-161 TUNE, s before the predicted contact the reach starts (research: 80-120 ms)
			Release = 0.15, -- T-161 TUNE, s after the touch (or after the ball passes untouched) the arms let go
			Soft = 0.995, -- T-161, share of the straight-arm length a hand may reach (the elbow never locks or bends back)
			PredictRadius = 5, -- T-161, studs: the ball must pass this close to the shoulders' midpoint to count as a contact (= Spike.HitboxRadius)
			PredictSteps = 8, -- T-161, samples of the ball's path over Lead
			-- A-172 (Q-124): the pre-reach keys on the ball's first predicted entry into a sphere round each reaching shoulder,
			-- radius Soft x the straight arm (~1.60 on T062) + the ball's radius + Slack, else on the closest pass above.
			-- Live (T-161 captures) the touch fires 2-5.5 studs from the nearer shoulder. tests/ArmReach row 9 runs that table:
			-- Slack 1.5 (A-172's first guess) leaves a spike touch at 4.8 studs at weight 0.93; 2.0 gives >= 0.97 on every row.
			Slack = 2, -- A-172 TUNE, studs
			-- A-172 part 2: the Waist tips up to this many degrees toward the ball, weighted like the arm (0 = off; T-192: 10,
			-- the human's pick with arm-reach). Cosmetic: the ball and the hitbox never move.
			Lean = 10, -- A-172 TUNE, degrees (max 10)
			-- studs around the ball centre per contact: Side = each hand out along the torso's right, Down = below the ball,
			-- Back = toward the body. First guesses at Ball.Diameter 1.875 on the T062 rig, whose 2-stud torso keeps the sheet
			-- hands 2.4 (Receive) to 4.1 (Set) studs apart and §8 (shoulder roll >= -40) can't bring them to the midline;
			-- fitted from the Studio captures.
			Offsets = {
				Set = { Side = 1.0, Down = 0.3, Back = 0.5 }, -- both hands on the ball's sides, a little behind-under it
				Receive = { Side = 0.9, Down = 1.0, Back = 0 }, -- the hands just past the platform under the ball
				Spike = { Side = 0, Down = 0.2, Back = 0.8 }, -- the hitting hand behind the ball
				Block = { Side = 1.0, Down = 0, Back = 0.8 }, -- both hands on the ball's line
			},
		},
		-- T-076 §7 / §8 flight (human: "after the animation was done the body just froze"): the airborne hold is the
		-- velocity-driven blend PoseMath.flightPose of FlightRise / Airborne (the apex hang) / FlightFall, linear in the root's
		-- vertical speed (full Rise at +FullVy, full Fall at -FullVy); every one-shot ends into it. On top of everything in the
		-- air (holds and one-shots) runs PoseMath.flightDrift: two-axis joints circle Amp degrees at Rate Hz, elbows / knees
		-- flex HingeRate deg/s up to HingeMax. The layer settles in / out over Blend s at take-off / touchdown.
		Flight = {
			FullVy = 55, -- T-235: was 73 (the running full launch is now 54.58, whole jump floated). T-076 TUNE, studs/s: >= the launch speed of the highest (running full, 14.8) jump, so the rise blend never clamps
			Amp = 1.5, -- T-076 TUNE, degrees of the circling drift (spec: +-1-2)
			Rate = 1, -- T-076 TUNE, Hz of the circling drift (1.5 deg at 1 Hz = 9.4 deg/s)
			HingeRate = 8, -- T-076 TUNE, deg/s the elbows / knees flex over the flight
			HingeMax = 10, -- T-076 TUNE, degrees: most the elbows / knees flex that way
			Blend = 0.12, -- T-076 TUNE, s the drift layer takes to settle in / out
		},
		-- T-168 run cycle (shared/RunCycle; docs/research/RUN_CYCLE_CLIP.md, the human's clip): a pose-to-pose run of two
		-- mirrored steps. Step A = right leg forward, left arm forward; step B = PoseMath.mirror of it. Each step opens with
		-- a quick transition (SnapShare of the step) from the last step's End key to its Start key, then holds, drifting
		-- linearly from Start to End so no joint stands still. Stepped 0 = a smooth comparison (SmoothShare, smoothstep).
		-- One step lasts StepTime at Movement.SprintSpeed; the rate follows ground speed, clamped to MinRate..MaxRate.
		-- Keys are joint degrees in the PoseMath sheet convention, fitted from the clip's image angles (±10°, camera low
		-- front-left 3/4; refit in Studio, T-168.S1): the trunk leans on Root (its pivot is level with the hips, so the
		-- lean doesn't move them), Front / Back = the leg or arm forward / behind in this step; limbs straight (elbows and
		-- knees 0, the R6 look). T-180: the hips follow Bob's curve; no sole goes below Lift (RunCycle.drop is the floor).
		-- Clip gap: the back leg trails 75-80° behind vertical (35-40° hip extension at a 40° lean); §8 stops the hip at
		-- -30, so the run alone may extend the hip to HipExtendMin (Architect ruling 3:39 PM PST Dec 3: run-only, down to
		-- -40, Config; §8's global -30 stays). T-168.S1 Studio fit: BackHip Start -37; R-191 pass 2: -31 at a -50 lean (81°).
		-- T-180 part 4 (pick run-lean, "follow the clip": Start.Lean -42): the back thigh can't trail flat at -40, so the run's
		-- floor goes to -45 (T-180 allows it for the run only; RunCycle.HIP_EXTEND_FLOOR).
		-- T-168.2: BodyAnimator plays the run cycle as the "Run" hold (full weight over Roblox's Animate run, players and
		-- bots) while grounded at an Animate "Run" speed (LocomotionMath); the §10.8 sprint lean gives way to its own lean.
		-- T-180: on (human pick `run-on-2`, 9:05 AM PST Dec 5, after part 5's lowered front arm): the sim never reads it, so
		-- the default hash is unchanged.
		-- T-215 (human 11:45 PM PST Dec 5: "turn off our run animation this shit sucks we will come up with our own
		-- later"): off again, Roblox's Animate run plays. The code (RunCycle, the Run keys, the smear) stays for his new
		-- run; client pose only, the sim never reads it, so the default hash is unchanged.
		-- FLAG A made:T-168.2 decide:T-215 rule:none state:KILLED
		RunCycle = 0, -- T-168.2 TUNE (discrete): 1 = our run cycle, 0 = Roblox's Animate run
		Run = {
			-- FLAG A made:T-168 decide:T-168 rule:none state:RELEASE
			Stepped = 1, -- T-168 TUNE (discrete): 1 = hold + snap like the clip, 0 = smooth blend
			StepTime = 0.267, -- T-168 TUNE, s per step at Movement.SprintSpeed (clip: 16 frames at 30 fps = 0.533 s per cycle)
			MinRate = 0.5, -- T-168 TUNE, slowest cycle rate (x the sprint rate)
			MaxRate = 1.25, -- T-168 TUNE, fastest cycle rate (x the sprint rate)
			SnapShare = 0.125, -- T-168 TUNE, share of a step the snap into it takes (clip: 1 frame of 8)
			SmoothShare = 0.5, -- T-168 TUNE, share of a step the transition takes when Stepped is 0
			Lift = 0, -- T-168 TUNE, studs the lowest foot skims above the floor
			HipExtendMin = -45, -- T-168.S1 TUNE, degrees: the run's own hip limit (§8 hip pitch -30; -45 .. -30; T-180 part 4: -40 -> -45)
			-- R-191 fit pass 2 (Studio, the clip's camera: near side, ~78° off the running line, above the shoulder,
			-- looking down): a deeper lean (-50) spreads the legs wider in the world inside §8 (the review's "Root
			-- pitch before past -40"), the head sits ahead and low, and the back arm swings in behind the back
			-- (BackArmCross) so it reads foreshortened like the clip's instead of a forward block.
			-- T-180 run pass 3 (MOTION_POSE_DESIGN §4 + MOTION_ROOT_FEET_SPACING §4 + MOTION_STAGING_CAMERA §7, the human's
			-- "a lot less exaggerated": limbs further out, tilted further down): more lean and a C-curled chest with the head
			-- on the line of action, a wider leg spread, the back arm out instead of crossed in, sideways splay (hips,
			-- front arm, trunk roll toward the front leg) because sideways is what reads from behind, a pointed back foot
			-- and a heel-first front foot. Pairs the spec keeps level (BackShoulder -45 / -45, BackAnkle -50 / -50,
			-- HipSplay 15, FrontArmOut 30, RootRoll 4) drift +-1..2.5 around it so no keyed joint stands still (rule 4).
			Bob = 0.2, -- T-180 TUNE, studs the hips fall through a hold (0.15-0.35; 0.35 = less front-foot float, the human's call)
			BobEase = 2, -- T-180 TUNE, the fall's exponent (2 = ease-in, ballistic)
			SwingTuck = 140, -- T-180 TUNE, degrees the knees bend at mid-snap (research: 90; pass 3 fitted 130; part 3's lower hips need 140, §8 knee max 145)
			SwingLift = 100, -- T-180 TUNE, degrees the incoming thigh overshoots at mid-snap (a high knee; 0 = the hips hop)
			RateExp = 0.5, -- T-180 TUNE, rate = (speed / SprintSpeed) ^ RateExp (1 = a fixed stride; 0.5 shortens it below sprint)
			Start = { -- T-168 TUNE, step A's key at the start of its hold (clip f1 / f9); T-180 pass 3 values
				Lean = -42, -- Root pitch: part 4 (pick run-lean, follow the clip): -55 -> -42, the clip's f9 trunk ~40°
				Waist = -6, -- the chest curls over: a C-shaped line of action
				Neck = 14, -- the head rides the line of action instead of perching on top
				FrontHip = 87, -- front leg ~45° forward in the world (part 3: 92 -> 100; part 4: -> 87, the same world angle at -42)
				BackHip = -43, -- part 4: -38 -> -43, the back thigh ~80° behind vertical, inside HipExtendMin -45
				FrontShoulder = 72, -- part 3: 148 -> 122, part 4: -> 114, part 5 (pick run-on, "lower the front arm"): -> 72, the upper arm hangs ~64° below level so the elbow sits at chest height, well below the chin
				BackShoulder = -60, -- part 3: -44 -> -60, the back arm reaches further behind (a wider silhouette)
				BackArmCross = 20, -- out, not in (R-191's -30): the arm clears the back and shows its full length
				FrontAnkle = -20, -- stop levelling exactly: a heel-first front foot, less "boot"
				BackAnkle = -49, -- a pointed foot extends the trailing leg's line (§8 floor -60)
				Wrists = 0,
				FrontArmOut = 10, -- T-180: front shoulder roll out (part 5: 25 -> 10, the floor the pick keeps, so the splay still reads from behind)
				HipSplay = 14, -- T-180: both hips roll out
				RootRoll = 3, -- T-180: the trunk rolls toward the front (stance) leg
				FrontElbow = 60, -- T-180 part 5: the front elbow bends, so the forearm comes up to the chest and a little across it
				FrontArmIn = 0, -- T-180 part 5: the front shoulder turns in (internal rotation), swinging the bent forearm across the chest; any more hides the face from the clip camera
			},
			End = { -- T-168 TUNE, step A's key at the end of its hold (clip f6 / f13); T-180 pass 3 values
				Lean = -36, -- the trunk rises as the hips sink (MOTION_WEIGHT_BALANCE §3.6), as in the clip (part 3: -42; part 4: -36)
				Waist = -8,
				Neck = 12,
				FrontHip = 118, -- the front leg reaches on to ~82° forward (part 3: 124; part 4: 118 at the -36 lean)
				BackHip = -45,
				FrontShoulder = 54, -- part 5: 112 -> 54 (Studio: 62 gave 34 / 29 head rays at f9 / f13, 54 gives 34 / 31)
				BackShoulder = -62,
				BackArmCross = 22,
				FrontAnkle = -45, -- heel-first, still not levelled flat
				BackAnkle = -51,
				Wrists = 4,
				FrontArmOut = 12, -- part 5: 30 -> 12
				HipSplay = 16,
				RootRoll = 5,
				FrontElbow = 64,
				FrontArmIn = 3,
			},
		},
		-- T-182 acceleration lean and drag (shared/AccelLean; MOTION_WEIGHT_BALANCE §3 items 4-5): a second-order filter on
		-- the root's ground acceleration adds Root pitch (forward on a start, back on a stop) and roll into turns, knees on
		-- a stop, the arms' drag (shoulders, wrists x 2) and a Neck that takes the lean back so the head stays steady.
		-- Visual only (no gameplay / hash effect). No flag (the ledger is at its cap): Max = 0 turns it off. Wiring: part A.
		AccelLean = {
			PerAccel = 0.12, -- T-182 TUNE, deg of Root pitch per stud/s^2 of forward acceleration
			Max = 12, -- T-182 TUNE, deg: the lean / bank clamp; 0 = the layer is off
			Bank = 0.08, -- T-182 TUNE, deg of Root roll per stud/s^2 of sideways (into the turn) acceleration
			Freq = 3, -- T-182 TUNE, Hz: the filter's natural frequency
			Damp = 0.5, -- T-182 TUNE: the filter's damping ratio (< 1: one overshoot, settled within 0.4 s)
			StopKnees = -10, -- T-182 TUNE, deg added to both knees at a full stop lean (knee - = bend)
			Drag = 0.06, -- T-182 TUNE, deg of shoulder pitch per stud/s^2 (the arms trail a start); wrists twice that
			DragMax = 15, -- T-182 TUNE, deg: the shoulders' drag clamp (wrists 2 x)
			HeadHold = 1, -- T-182 TUNE, 0..1: the share of the added Root pitch / roll the Neck takes back
			MaxDt = 0.25, -- T-182, s: a longer frame (hitch, freeze, respawn) restarts the filter at rest
			SnapSpeed = 80, -- T-182, studs/s: a bigger one-frame velocity change (teleport, velocity write) restarts it
		}, -- T-185 part C (GAMEFEEL_CASE_STUDIES §3.4, the Hi-Fi Rush beat interpolation): snap the set's hands to the touch.
		-- A one-shot that starts `untilTouch` s before the touch plays its approach (to the contact key) at
		-- keyT / untilTouch, clamped to MinRate..MaxRate, so a slightly early or late start still draws the contact pose on
		-- the touch (the grade says it was off); after the key it runs at 1. Pure: shared/ContactSnap; wiring with T-210
		-- part A's pre-contact drive (lane A). MinRate = MaxRate = 1 turns it off.
		ContactSnap = {
			MinRate = 0.75, -- T-185 TUNE: the slowest approach (an early start, the shot stretched to wait for the touch)
			MaxRate = 1.33, -- T-185 TUNE: the fastest approach (a late start, the shot squeezed onto the touch)
		},

		-- T-168.3 run smear (shared/RunSmear; RUN_CYCLE_CLIP.md "Smear VFX"): while the run cycle plays (the Run hold),
		-- white brush strokes drawn as curved Beams, pooled per character (built once, no per-frame Instance): on each
		-- step switch arcs around the hips / legs + one behind each foot, for Show s; StreakLead s before it, one arc
		-- trailing the back leg. Every live character (players + bots); replay rigs don't smear. The parts stand-in for
		-- T-170's flipbook sheets. RunSmear 0 = off until the Studio captures (T-168.S1).
		-- FLAG A made:T-168.3 decide:T-168.S1 rule:none state:BUILT
		RunSmear = 0, -- T-168.3 TUNE (discrete): 1 = draw the run smear
		Smear = {
			Show = 0.0333, -- T-168.3 TUNE, s the switch smear shows after each step switch (clip: 1 frame at 30 fps)
			StreakLead = 0.0333, -- T-168.3 TUNE, s before the switch the trailing-leg streak shows (clip: 1 frame)
			Pad = 10, -- T-168.3 TUNE, degrees the hip arcs reach past the front / back leg
			MinSpan = 60, -- T-168.3 TUNE, degrees: the shortest hip arc (legs close together still smear)
			-- T-168.3: hip arcs, Radius x that leg's hip -> foot length, around the front or back leg's hip
			HipArcs = {
				{ Radius = 1.0, Front = true },
				{ Radius = 0.7, Front = true },
				{ Radius = 0.85, Front = false },
			},
			FootRadius = 0.6, -- T-168.3 TUNE, studs: the arc behind each foot
			FootFrom = 80, -- T-168.3 TUNE, degrees behind straight down: the foot arc starts behind, just below the foot centre (above the floor)
			FootTo = 170, -- T-168.3 TUNE, degrees behind straight down: ... and curls up behind the foot
			StreakSpan = 35, -- T-168.3 TUNE, degrees the trailing-leg streak reaches behind that leg
			WidthHead = 0.35, -- T-168.3 TUNE, studs: stroke width at its head (foot arcs x 0.6)
			WidthTail = 0.04, -- T-168.3 TUNE, studs: stroke width at its tail (it also fades out along its length)
		},
		-- T-169.1 anime style (shared/PoseStepper; human 2:52 PM PST Dec 3): the drawn pose is sampled on a fixed step
		-- clock (held poses, "on twos" at 30 fps ~ 15 Hz); between steps the held pose eases HoldDrift of the way toward the
		-- live pose (by the end of the step), so a hold never freezes; a contact (set / receive / spike / block / serve)
		-- snaps to the live pose and re-phases the clock there. Cosmetic: ball, camera, root and hitboxes stay smooth.
		-- Not wired yet (T-169.3 puts it behind Anim.Style.Anime 0).
		Style = {
			StepRate = 15, -- T-169.1 TUNE, steps per second (12-20; 0 = off, the live pose every frame)
			HoldDrift = 0.15, -- T-169.1 TUNE, share of the way the held pose eases to the live pose by the end of a step
		},
		-- T-053 shuffle steps (§10.1 / §10.2): a leg layer added to the grounded holds (Stance, Ready, BlockReady,
		-- SetReady) while the character moves (PoseMath.shuffle). One cycle = a left + right step pair.
		-- R-020: the planted foot is locked to its floor point by leg IK (PoseMath.shuffleFeetStep / legIK) instead of a
		-- fixed hip sine; the stance share of the cycle sets how far a planted foot travels under the body.
		Shuffle = {
			CycleLength = 4, -- studs of travel per cycle (~2.4 cycles/s at stance speed 9.6)
			StanceFraction = 0.3, -- R-020 TUNE (tools/shuffle_fit): share of the cycle each foot is planted moving forward / back (1.2 studs of travel; 0.36 overreaches: slide 0.13)
			SideStanceFraction = 0.15, -- R-020 TUNE (tools/shuffle_fit): the same moving sideways (0.6 studs; both feet also step out so they never close past 0.8 x the width; 0.17 slides 0.17 on the diagonal)
			KneeLift = 20, -- degrees of extra knee bend at mid-swing (~0.3 stud foot lift)
			RootBob = 0.06, -- studs the body drops at each foot strike (2x the cycle frequency)
			FadeSpeed = 3, -- studs/s: the layer's weight is speed / this, capped at 1
			SettleTime = 0.15, -- s the legs take to settle back into the hold after a stop
		},
		-- T-106 §10.7c pancake dive timeline (PoseMath.diveKeys), s from the dive start: the seven measured keys of the
		-- human's reference clip (read -> chest-land 1.54 s mapped onto 0 -> Land; Contact = the hit window), then a slow
		-- drift to DiveSlideEnd at the recovery start; the recovery takes the last RecoverTime of Dive.Duration +
		-- Dive.Recovery with the hands under the shoulders at +HandsUnder and the push-up (knees under) at +Push.
		DiveHipHeightScale = 0.6, -- T-024 (moved from CharacterController by T-045): Humanoid.HipHeight x this while diving
		-- T-186 part C slice 2 (ANIM_DEFENSE_ATHLETIC §3 retime, visual only: Dive.Duration 0.35 / Recovery 0.8 unchanged):
		-- the contact is held as a moving hold (ContactHold: DiveContactHold 0.05 s after Contact, the reach +3 deg) so it
		-- spans >= 2 drawn frames at 30 fps; Land / Slide / KickPeak move 0.01-0.02 later to make room; the get-up is 12
		-- frames at 30 fps (was 9): 3 to lift the chest (HandsUnder 0.10), 4 to push (Push 0.24), 5 to Ready (RecoverTime
		-- 0.4); the drift from KickPeak to the recovery start is 9 frames (was 12). Was 0.17 / 0.21 / - / 0.32 / 0.39 / 0.45,
		-- 0.3 / 0.08 / 0.18.
		DivePhases = {
			Lunge = 0.1,
			PushOff = 0.16,
			KickRise = 0.2,
			Contact = 0.25,
			ContactHold = 0.3, -- T-186: the moving hold's key (s from the dive start, as the others)
			Land = 0.34,
			Slide = 0.4,
			KickPeak = 0.47,
			RecoverTime = 0.4,
			HandsUnder = 0.1,
			Push = 0.24,
		},
		-- T-066 §9: the dive is sampled as one smooth spline through its keys (PoseMath.sampleSpline); each joint runs this
		-- many s behind the shot's clock (ramped in / out, capped at a third of the first / last segment), so the chest
		-- leads, the arms follow and the hands come last. Root 0: the hips stay on the legs' clock (R-021).
		DiveLags = {
			Root = 0,
			Waist = 0.008,
			Neck = 0.016,
			Shoulders = 0.008,
			Elbows = 0.012,
			Wrists = 0.016,
		},

		Poses = {
			-- §10.1 ready / defensive stance (ball in play, standing).
			-- T-212 part C (technique-audit/stance_movement.md §1, fault 2): lower and arms in. Root Y -0.15 -> -0.26, Hips
			-- (30, 24) -> (34, 25), Knees -40 -> -50; Shoulders (45, 10, 10) -> (30, 5, -10), Elbows 60 -> 50 ("arms held at waist",
			-- "elbows in"). FK (T062, footPlant): knee 140 -> 130 deg, soles +0.07 -> +0.01, head 4.33 -> 4.22, COM 76 -> 80 %,
			-- feet 2.19 -> 2.13; hands Y 2.88 -> 2.33 (above the knees at 1.07), 3.63 -> 2.97 apart, 1.54 ahead.
			Ready = {
				Root = { pitch = -8, offset = Vector3.new(0, -0.26, -0.05) },
				Waist = { pitch = -12 },
				Neck = { pitch = 15 },
				Shoulders = { pitch = 30, roll = 5, yaw = -10 },
				Elbows = { pitch = 50 },
				Wrists = { pitch = 10 },
				Hips = { pitch = 34, roll = 25, yaw = 3 }, -- T-046 pass 4 (R-017): yaw 12 -> 3, the roll turns the foot out ~9 (toe-out sheet 12). Pass 2: sheet roll 14 put the foot centres 1.6 apart (shoulder joints 2.0); "slightly wider than shoulders"
				Knees = { pitch = -50 },
				Ankles = { pitch = 18 },
			},
			-- §10.2 forearm pass: stance (hold), contact (0.12), end of follow-through (0.30).
			Stance = {
				Root = { pitch = -14, offset = Vector3.new(0, -0.4, 0) }, -- T-181 (MOTION_WEIGHT_BALANCE §3.7): -10 -> -14, weight onto the balls of the feet (COM 46 -> 55 % heel-to-toe)
				Waist = { pitch = -18 },
				Neck = { pitch = 20 },
				Shoulders = { pitch = 53, roll = -30, yaw = -20 }, -- T-198 (T-185's receive items, ANIM_BALL_CONTROL §3): (53, -10, 12) -> closed platform, hands 2.53 -> 1.14 apart
				Elbows = { pitch = 12 }, -- T-198: 21 -> 12 (straight arms on the platform)
				Wrists = { pitch = -20 },
				LeftHip = { pitch = 62, roll = 24, yaw = -5 }, -- T-046 pass 2: roll 14 -> 24 (stance width), same in ReceiveContact / ReceiveEnd. Pass 4 (R-017): yaw 10 -> -5 / -3 takes the roll's out-turn back (toe-out sheet 10)
				RightHip = { pitch = 50, roll = 24, yaw = -3 },
				LeftKnee = { pitch = -48 },
				RightKnee = { pitch = -42 },
				Ankles = { pitch = 5 },
			},
			-- Added x receive charge on top of Stance (§10.2 "elbows +21 -10 x c", §1 "arms drop 10° x charge").
			StanceCharge = {
				Shoulders = { pitch = -15 }, -- T-198 (ANIM_BALL_CONTROL §3): -10 -> -15, the platform drops ~0.6 stud at full charge
				Elbows = { pitch = -10 },
			},
			-- T-198 (ANIM_BALL_CONTROL §3): contact +35 % (Root rise 0.20 -> 0.27, weight forward), the closed platform at 66 (not 71)
			-- keeps the forearms in the receive slab once the body rises; platform 39 deg below horizontal.
			ReceiveContact = {
				Root = { pitch = -10, offset = Vector3.new(0, -0.13, -0.2) },
				Waist = { pitch = -12 },
				Neck = { pitch = 12 },
				Shoulders = { pitch = 66, roll = -30, yaw = -20 },
				Elbows = { pitch = 0 },
				Wrists = { pitch = -20 },
				LeftHip = { pitch = 40, roll = 24, yaw = -2 },
				RightHip = { pitch = 30, roll = 24, yaw = -1 },
				LeftKnee = { pitch = -28 },
				RightKnee = { pitch = -26 },
				Ankles = { pitch = -5 },
			},
			ReceiveEnd = {
				-- T-183 part C (§7): offset (0, -0.08, -0.15) -> (0, 0, -0.2), an up-and-forward push after the contact
				-- (pelvis 0.13 above ReceiveContact's, level with it instead of 0.06 behind; tests/StagingKeys). Not the
				-- research's (0, 0.05, -0.3): with PinFeet the lift over-drops the Root (Balance T-181 row, 0.28 > 0.25) and
				-- z <= -0.25 puts ReceiveHard's COM past the toes (Balance margin -0.09 .. -0.11).
				Root = { pitch = -8, offset = Vector3.new(0, 0, -0.2) },
				Waist = { pitch = -12 },
				Neck = { pitch = 10 },
				Shoulders = { pitch = 100, roll = -20, yaw = -10 }, -- T-198 (ANIM_BALL_CONTROL §3): the platform opens a little after contact (-30 clips the head)
				Elbows = { pitch = 5 },
				Wrists = { pitch = -15 },
				LeftHip = { pitch = 32, roll = 24, yaw = -2 },
				RightHip = { pitch = 22, roll = 24, yaw = -1 },
				LeftKnee = { pitch = -21 },
				RightKnee = { pitch = -18 },
				Ankles = { pitch = -15 },
			},
			-- T-213 part C (overhead-high/report.md §6.3): high receives with the hands, zone keys over the Stance. The trunk
			-- leans back (Root + Waist 8 deg back in total vs the Stance's 32 forward), the hips drop to 1.4, eyes up (Neck 30).
			-- Arms are the start keys before T-213 part A's hand solve (HighReceive.offsets): the pass has the hands apart above
			-- the forehead with the elbows out, the dig a firm cup in front of the face. Thighs keep the Stance's world angle
			-- (hip pitch - 18 for the Root's +18) plus the knee bend for the lower hips. Values: tests/HighReceive.spec FK rows.
			OverheadPass = {
				Root = { pitch = 4, offset = Vector3.new(0, -0.6, 0) },
				Waist = { pitch = 4 },
				Neck = { pitch = 30 },
				Shoulders = { pitch = 100, roll = 30, yaw = -30 },
				Elbows = { pitch = 95 },
				Wrists = { pitch = -30 },
				LeftHip = { pitch = 54, roll = 24, yaw = -5 },
				RightHip = { pitch = 42, roll = 24, yaw = -3 },
				LeftKnee = { pitch = -66 },
				RightKnee = { pitch = -60 },
				Ankles = { pitch = 5 },
			},
			-- the push (tc -> tc + PushTime): the legs rise to hips 1.6, the arms extend to elbows ~15 along the launch
			OverheadPassPush = {
				Root = { pitch = 4, offset = Vector3.new(0, -0.4, 0) },
				Waist = { pitch = 4 },
				Neck = { pitch = 30 },
				Shoulders = { pitch = 140, roll = 20, yaw = -20 },
				Elbows = { pitch = 15 },
				Wrists = { pitch = 10 },
				LeftHip = { pitch = 44, roll = 24, yaw = -5 },
				RightHip = { pitch = 32, roll = 24, yaw = -3 },
				LeftKnee = { pitch = -48 },
				RightKnee = { pitch = -42 },
				Ankles = { pitch = 5 },
			},
			OverheadDig = {
				Root = { pitch = 4, offset = Vector3.new(0, -0.6, 0) },
				Waist = { pitch = 4 },
				Neck = { pitch = 30 },
				Shoulders = { pitch = 80, roll = 0, yaw = -40 },
				Elbows = { pitch = 110 },
				Wrists = { pitch = -30 },
				LeftHip = { pitch = 54, roll = 24, yaw = -5 },
				RightHip = { pitch = 42, roll = 24, yaw = -3 },
				LeftKnee = { pitch = -66 },
				RightKnee = { pitch = -60 },
				Ankles = { pitch = 5 },
			},
			-- the dig after the touch: the legs push up (hips 1.7), the trunk rocks back to 16 deg, the arms straighten
			-- up, wrists held (no wrist motion)
			OverheadDigEnd = {
				Root = { pitch = 8, offset = Vector3.new(0, -0.3, 0) },
				Waist = { pitch = 8 },
				Neck = { pitch = 30 },
				Shoulders = { pitch = 95, roll = 0, yaw = -40 },
				Elbows = { pitch = 75 },
				Wrists = { pitch = -30 },
				LeftHip = { pitch = 40, roll = 24, yaw = -5 },
				RightHip = { pitch = 28, roll = 24, yaw = -3 },
				LeftKnee = { pitch = -38 },
				RightKnee = { pitch = -32 },
				Ankles = { pitch = 5 },
			},
			-- §10.3 overhead pass: under the ball (hold while F / R is armed), extend (0.12), follow-through (0.30).
			-- T-210 (technique-audit/set_block.md §2 / §8, FK rows in tests/SetBlockKeys.spec): the window. The hands come
			-- in front of the face, a ball's width apart, elbows wide (was S(170, 35, 20) E110: hands 3.80 apart, 0.68 below and
			-- 0.52 behind the head centre, a "goalpost"). FK: 2.24 apart, 0.57 above and 0.72 ahead of the head centre, elbows
			-- 125 deg. Legs shallower (knees 125 / 120 -> 138 / 135 deg, the measured high set); Root Y -0.35 -> -0.27 keeps
			-- today's sole level (repo FK, not the report's -0.18 estimate).
			SetReady = {
				Root = { pitch = -5, offset = Vector3.new(0, -0.27, 0) },
				Neck = { pitch = 15 },
				Shoulders = { pitch = 130, roll = 20, yaw = -60 },
				Elbows = { pitch = 55 },
				Wrists = { pitch = 0, roll = 35 }, -- the slab tips back (pitch -30 tipped it 16 deg forward on these shoulders)
				LeftHip = { pitch = 26, roll = 15, yaw = 4 }, -- T-056: roll 15 keeps the feet apart (1.73 with T-210's legs; >= 1.4)
				RightHip = { pitch = 34, roll = 15, yaw = 4 },
				LeftKnee = { pitch = -42 },
				RightKnee = { pitch = -45 },
				Ankles = { pitch = 12 },
			},
			-- T-210 (§4): the set hold in the air (part A picks it while airborne): SetReady's arms, the body straight, the
			-- legs hanging bent back (heels behind the hips), not a seated crouch. Feet 1.62 apart (T-056's >= 1.4).
			SetReadyAir = {
				Neck = { pitch = 15 },
				Shoulders = { pitch = 130, roll = 20, yaw = -60 },
				Elbows = { pitch = 55 },
				Wrists = { pitch = 0, roll = 35 },
				Hips = { pitch = 0, roll = 11 },
				Knees = { pitch = -35 },
				Ankles = { pitch = -25 },
			},
			-- T-210 part A (set_block.md §2 row 3 / §8): the set at first touch, already rising. The pre-contact drive
			-- (shared/SetDrive) blends SetReady toward it over the last Anim.Reach.Lead before ArmReach's predicted contact.
			-- FK: hands 2.33 apart, 0.73 above and 0.53 ahead of the head centre, elbows 140 deg. Knees -16 / -18 (164 / 162
			-- deg) = 81 / 82 % of SetReady -> SetExtend's extension (the task's ~80 %; the audit's -20 / -22 is 69 / 70 %);
			-- Ankles 8, Root Y -0.16 and roll 0.75 keep SetReady's soles (within 0.011) and, with the drive's re-pin onto the
			-- hold's own ankles (SetReady's right foot sits 0.02 higher), both knees at 80 / 81 % (tests/SetDrive rows 1 / 4).
			SetContact = {
				Root = { pitch = -3, roll = 0.75, offset = Vector3.new(0, -0.16, 0) },
				Neck = { pitch = 15 },
				Shoulders = { pitch = 138, roll = 12, yaw = -55 },
				Elbows = { pitch = 40 },
				Wrists = { pitch = 0, roll = 35 },
				LeftHip = { pitch = 10, roll = 12.5, yaw = 4 }, -- the audit's 12 / 16, roll 15: fitted so each ankle stays on
				RightHip = { pitch = 17, roll = 12.5, yaw = 4 }, -- SetReady's (<= 0.03; roll 15 threw the straighter legs 0.08 wider)
				LeftKnee = { pitch = -16 },
				RightKnee = { pitch = -18 },
				Ankles = { pitch = 8 },
			},
			SetExtend = {
				Neck = { pitch = 15 },
				-- T-210: the release keeps the window and goes forward (was S(180, 20, 20) E15: 4.13 apart, the arm line behind
				-- vertical). FK: 2.39 apart, 0.19 above the head top, forearms 22 deg forward; open hands, no flick.
				Shoulders = { pitch = 145, roll = 5, yaw = -50 },
				Elbows = { pitch = 20 },
				Wrists = { pitch = 0, roll = 15 },
				LeftHip = { pitch = 10, roll = 12, yaw = 7 }, -- T-056: roll 10 -> 12, feet 1.7 apart in a jump set; yaw 8 -> 7 (toe-out)
				RightHip = { pitch = 12, roll = 12, yaw = 7 },
				LeftKnee = { pitch = -10 },
				RightKnee = { pitch = -12 },
				Ankles = { pitch = -15 },
			},
			SetFollow = {
				Root = { offset = Vector3.new(0, 0, -0.1) },
				Neck = { pitch = 10 },
				-- T-210: arms extended toward the target, still a window (was S(170, 25, 20): 4.28 apart). FK: 2.28 apart,
				-- forearms 33 deg forward.
				Shoulders = { pitch = 145, roll = 0, yaw = -60 },
				Elbows = { pitch = 5 },
				Wrists = { pitch = 0 },
				Hips = { pitch = 5, roll = 11.5, yaw = 8 }, -- T-056: roll 10 -> 11.5, feet 1.7 apart
				-- T-076: the knees keep SetExtend's -10 / -12 (were -5): a 5-degree re-straighten against the air knee flex
				-- (Anim.Flight.HingeRate) stalled the knees for 2 frames in a jump set.
				LeftKnee = { pitch = -10 },
				RightKnee = { pitch = -12 },
				Ankles = { pitch = 0 },
			},
			BackSetExtend = {
				-- T-046: Waist 20 arched the trunk to -25 (target -15); arm 172 / roll 25 measured 150 (target 170 needs
				-- roll <= 10): arm straight up in the world (165 vs the arched trunk), roll 17.5 splits the gap (162.5 / 17.5); elbows 150.
				Root = { pitch = 5, offset = Vector3.new(0, 0, 0.15) },
				-- T-183 part C (MOTION_STAGING_CAMERA §7): Waist 10 -> 15, Neck 25 -> 35: the head tips behind the shoulder
				-- line, read from the front and the back (head 0.15 -> 0.24 behind the upper arms' mid; tests/StagingKeys).
				Waist = { pitch = 15 },
				Neck = { pitch = 35 },
				-- T-210: hands over the back of the head, a window (was S(165, 17.5, 20) E30: 4.09 apart, in front of the
				-- head centre). FK: 2.20 apart, 0.29 behind the head centre, elbows 155 deg.
				Shoulders = { pitch = 170, roll = -5, yaw = -30 },
				Elbows = { pitch = 25 },
				Wrists = { pitch = 15 },
				Hips = { pitch = 5, roll = 12, yaw = 7 }, -- T-056: roll 10 -> 12, feet 1.7 apart; yaw 8 -> 7 (toe-out)
				Knees = { pitch = -10 },
				Ankles = { pitch = -15 },
			},
			-- T-185 part C (ANIM_BALL_CONTROL §3, "dead holds"): BackSet held BackSetExtend from 0.06 to 0.30 (a freeze). The
			-- follow-through keeps pushing up and back through the ball: arms 5 further over, elbows 25 -> 15 (on T-210's window).
			BackSetFollow = {
				Root = { pitch = 5, offset = Vector3.new(0, 0, 0.15) },
				Waist = { pitch = 15 },
				Neck = { pitch = 35 },
				Shoulders = { pitch = 175, roll = -5, yaw = -30 },
				Elbows = { pitch = 15 },
				Wrists = { pitch = 15 },
				Hips = { pitch = 5, roll = 12, yaw = 7 },
				Knees = { pitch = -10 },
				Ankles = { pitch = -15 },
			},
			-- §10.4 jump: full dip (scaled DipMinScale..1 by charge), take-off, airborne neutral, landing absorb.
			Dip = {
				Root = { pitch = -18, offset = Vector3.new(0, -0.83, 0) }, -- T-181 §3.7: pitch -10 -> -18 (COM 20 -> 42 %, was heel-heavy); offset -0.93 -> -0.83 keeps the soles at -0.09 (the pitch alone sank them to -0.19)
				Waist = { pitch = -20 }, -- T-181: -15 -> -20
				Neck = { pitch = 25 },
				Shoulders = { pitch = -65, roll = 20 },
				Elbows = { pitch = 10 },
				-- T-056: roll / yaw kept at every dip depth (PoseMath.dipPose). With the thighs level the roll turns the knees and toes out
				-- 1:1 (Ready's 24 = toe-out 24), so roll 12 (toe-out 12) and yaw -10 tilts the shins out: feet 1.7 apart, knees 1.36
				Hips = { pitch = 100, roll = 13, yaw = -10 }, -- T-075: roll 12 -> 13 on the T062 leg (approach dip feet 1.48 -> 1.5+)
				Knees = { pitch = -90 },
				Ankles = { pitch = 15 },
			},
			-- Added on top of the dip when the charge started at approach speed (§10.4 approach variant).
			Approach = {
				-- T-181 §3.7: pitch +6 hands back most of the standing Dip's new -18 lean (this adds onto the scaled Dip), so the
				-- approach plant stays a braking plant behind the body: heel-to-toe COM 24.5 / 26.6 / 34.0 % at dip depth min / mid / full
				Root = { pitch = 6, yaw = -20 },
				-- T-211 part C (attack_serve.md S3): hips 25 / 5 -> 0 / 0 and the left knee opened 28 put the floating left
				-- sole (+0.27 / +0.28 / +0.33 at dip depth 0.25 / 0.625 / 1) on the floor (-0.02 / -0.01 / +0.02); knees 118 / 90
				-- at full depth (measured 116-121 / 90-96, [F19]); left foot 0.95-1.05 ahead; COM 29.8 / 29.2 / 34.3 % (braking).
				-- T-181 §3.7 had both hips +10 (15 -> 25, -5 -> 5). At depth 0.25 the knee's +5.5 clamps to straight (§8 0).
				LeftHip = { pitch = 0 },
				RightHip = { pitch = 0 },
				LeftKnee = { pitch = 28 },
				Shoulders = { roll = 10 },
			},
			Takeoff = {
				Waist = { pitch = 5 },
				Neck = { pitch = 25 },
				-- T-046: 160 measured 162 in the world (§6 target ~150), so 148 / roll 10. T-184 (ANIM_ATTACK §3 Takeoff, the
				-- impact pass; attack_serve S5 "keep the V modest"): 160 / roll 20, a V from behind (hands 1.77 -> 2.02 out each,
				-- 0.58 over the head centre), was an "I"; ApproachTakeoff inherits it.
				Shoulders = { pitch = 160, roll = 20 },
				Elbows = { pitch = 10 },
				Hips = { pitch = 5, roll = 9 }, -- T-056: feet 1.55 apart (was 1.0, the legs snapped together at take-off)
				Knees = { pitch = -5 },
				Ankles = { pitch = -45 }, -- T-184: -35 -> -45, the line extends through the toes (§8 -60)
			},
			Airborne = {
				Neck = { pitch = 15 },
				Shoulders = { pitch = 40 },
				Elbows = { pitch = 20 },
				Hips = { pitch = 10, roll = 10 }, -- T-056: feet 1.6 apart in the air
				Knees = { pitch = -20 },
				Ankles = { pitch = -25 },
			},
			-- T-076 §7 flight blend ends (Airborne above is the apex hang between them). Neck, arms and legs differ between the
			-- three so they keep moving as vy changes, rise -> hang -> fall monotonically except the shoulders (arms finish the
			-- take-off swing high, drop at the apex, come forward / out for balance in the fall). Root, Waist (upright) and the
			-- wrists are left to the flight drift alone (a slow blend on the drift's axes could cancel it into a still frame).
			FlightRise = { -- rising: body long, legs extended down, toes pointed, arms high from the take-off swing
				Neck = { pitch = 22 },
				Shoulders = { pitch = 110, roll = 12 },
				Elbows = { pitch = 10 },
				Hips = { pitch = 2, roll = 9 }, -- T-056 spacing (feet >= 1.4)
				Knees = { pitch = -6 },
				Ankles = { pitch = -35 },
			},
			FlightFall = { -- falling: legs reach down, knees start to bend, arms forward / out for balance, trunk upright, chin level
				Neck = { pitch = 5 },
				-- T-184 (ANIM_ATTACK §3 Airborne / FlightFall): the legs reach down for the floor (knees 144 -> 158 deg in the
				-- key; real touchdown 160-167) so the landing's absorb reads against them; Knees -36 -> -22, Ankles -12 -> -20,
				-- Shoulders roll 25 -> 35 (the balance splay reads from behind).
				-- T-184: Hips 22 -> 18 (spec 15: the feint's landing hip stepped 12.03 deg at 60 fps, over T-214)
				Shoulders = { pitch = 60, roll = 35 },
				Elbows = { pitch = 30 },
				Hips = { pitch = 18, roll = 17 }, -- T-212 part C (stance_movement §8.1): roll 11 -> 17, feet 1.60 -> 1.92 at touchdown
				Knees = { pitch = -22 },
				Ankles = { pitch = -20 },
			},
			Landing = { -- T-046: Waist -20 measured trunk 30 (A-028 fit item, target 15); shoulders keep the arms at 30 world
				Root = { pitch = -10, offset = Vector3.new(0, -0.5, 0) },
				Waist = { pitch = -5 },
				Neck = { pitch = 10 },
				Shoulders = { pitch = 45, roll = 20 }, -- T-184 (ANIM_ATTACK §3 Landing): roll 20, the balance arms read from behind
				Elbows = { pitch = 30 },
				Hips = { pitch = 70, roll = 24 }, -- T-056: roll 12 -> 12.5 (feet 1.61, was 1.59); T-075: 13 on the T062 leg (1.586 -> 1.6+); T-181 §3.1: pitch 55 -> 70, roll 13 -> 17 (the deeper thigh pulled the feet in to 1.48; 17 gives 1.62). T-212 part C (stance_movement §8.1, the human's 10:00 PM Dec 5 pick c): roll 17 -> 24, shoulder width (feet 1.86, soles -0.01)
				Knees = { pitch = -75 }, -- T-181 §3.1: -55 -> -75, the legs fold as far as Root -0.5 drops (soles -0.22 -> -0.04)
				Ankles = { pitch = 20 },
			},
			-- §10.1 split step (additive): a small unweighting, then a wider, loaded drop. T-212 part C (stance_movement §3):
			-- the hop +0.15 / knees +15 -> +0.08 / +8 (sources disagree on a hop; every one accepts a small one that is down by
			-- contact); the drop -0.1 / -10 -> -0.12 / -8 + Hips (6, roll 8), so it lands wider than the base and adds no sink
			-- (FK over Ready: feet 2.13 -> 2.36, soles 0.00; over Stance: 2.29 -> 2.56, soles -0.04 / -0.12 on a base of
			-- -0.03 / -0.12; it was 2.21 and -0.12 / -0.20).
			SplitUp = {
				Root = { offset = Vector3.new(0, 0.08, 0) },
				Knees = { pitch = 8 },
			},
			SplitDown = {
				Root = { offset = Vector3.new(0, -0.12, 0) },
				Hips = { pitch = 6, roll = 8 },
				Knees = { pitch = -8 },
			},
			-- Part-2 poses (T-045 refines them with phases and chains; here they replace the old placeholders).
			SpikeCocked = { -- §10.5 cocked, blended in x charge from Airborne
				-- T-078: the build's extra depth at 100 %: pelvis -8 more (-30 -> -38), so the shoulders -55 -> -63; trunk tilted
				-- 8 toward the non-hitting side (roll -8) and 6 more arch (15 -> 21); the neck +8 keeps the eyes where they were.
				Root = { pitch = 5, yaw = -38 }, -- T-058: pelvis turned away, right hip back (was yaw -10)
				-- T-211 part C (attack_serve.md S6): roll -8 -> -4 (T-184's planned -12 dropped the hitting shoulder further)
				Waist = { pitch = 21, yaw = -25, roll = -4 },
				Neck = { pitch = 25, yaw = 63 }, -- T-058: eyes stay on the ball after the pelvis + trunk turn (was yaw 25)
				-- R-018 §3 "bow": out to the side (roll), drawn back (pitch < 0), external rotation stands the forearm up behind
				-- the elbow. Was pitch 150 / roll 20 / yaw 120 / elbow 100 (forward-up flexion folded the forearm over the head).
				-- T-211 part C (attack_serve.md S6, "don't drop your elbow"): roll 110 -> 140 lifts the elbow from 0.20 below
				-- the hitting shoulder to 0.22 above it, the wrist 0.86 above it, the hand at head-centre height: bow-and-arrow
				-- low ([GT22]); the upper arm 33 deg above horizontal. Was 110 (R-018).
				RightShoulder = { pitch = -20, roll = 140, yaw = 115 },
				RightElbow = { pitch = 80 },
				RightWrist = { pitch = -40 },
				-- T-076 (real slow-mo spike): the left arm straight up, reaching for the ball (was 155 / elbow 15)
				-- T-078: 168 / 10 -> 161 / 20: the trunk's extra arch (+6) and roll (-8) leaned the arm 12 off vertical; back to
				-- 0.1 off (was 4.5; tools/spike_fit "left arm").
				LeftShoulder = { pitch = 161, roll = 20 },
				-- T-078: 5 -> 15 (its pre-T-076 value): the wind-up now runs from the take-off pose (elbow ~10) over 0.45 s,
				-- and at 5 it closed at 5 deg/s against the flight drift's +8 deg/s flex, so the elbow stood still (rule 4).
				LeftElbow = { pitch = 15 },
				-- T-076: both heels kicked up behind, small stagger (spec L 15 / -100 left the left heel 0.56 behind the hip, gate
				-- 0.6: the pelvis turn + roll swing it sideways; L 5 / -95 = 0.61, tools/spike_fit). T-058 split was L 30 / -55,
				-- R -20 / -105. Roll 35 / yaw -10 (T-058) keep the feet apart with the pelvis turned (tools/spike_fit).
				-- T-075 (T062 rig, 5 % shorter legs): Hips 5 -> 0, Knees -95 / -110 -> -90 / -107 bring the heels back to
				-- 0.610 / 0.649 behind the hips (were 0.582 / 0.600 on T062; a knee past 90 folds the heel forward).
				-- T-078: the pelvis' extra -8 swung the left heel to 0.510 and the feet to 1.575 apart; the left thigh turns back
				-- with it (yaw -10 -> 0), trails 10 (pitch 0 -> -10) and the knee opens 10 (-90 -> -80): heels 0.638 / 0.609,
				-- feet 1.682 apart (T-056 target 1.7 +- 0.1) at build 0.65 and 1 (tools/spike_fit).
				LeftHip = { pitch = -10, roll = 35, yaw = 0 },
				RightHip = { pitch = 0, roll = 35, yaw = -10 },
				-- T-183 part C (§7): LeftKnee -80 -> -65, the legs show below the trunk (left foot 0.81 -> 1.02 below the
				-- pelvis). Not the research's -55: past -65 the left heel comes forward of T-076's 0.6 behind the hip (the
				-- human's SPIKED-style tuck; -55: 0.55); -65 keeps 0.610 (tests/StagingKeys, SpikeTwist). Q-174.
				LeftKnee = { pitch = -65 },
				RightKnee = { pitch = -107 },
				Ankles = { pitch = -30 },
			},
			SpikeAction = { -- §10.5 action (contact ~0.10)
				-- T-211 part C (attack_serve.md S9, the contact reach): the right shoulder lifts over the left (Waist roll +20:
				-- shoulder line -0.09 -> +0.65, the see-saw from the cock's -0.57), the arm 162 -> 138 deg to the trunk ([R10]
				-- 130 +- 8), the hand 0.05 below -> 0.36 above the head top and 0.44 ahead of the shoulder; the shoulders 9 deg
				-- past parallel (were 25). Was Root -5 / yaw 15 (T-058), Waist yaw 10, RightShoulder 170 / roll 15 (T-076).
				Root = { pitch = -8, yaw = 5 },
				Waist = { pitch = -3, yaw = 0, roll = 20 }, -- T-076: trunk straight at contact (was -10)
				Neck = { pitch = 15 },
				RightShoulder = { pitch = 155, roll = 35, yaw = -20 },
				RightElbow = { pitch = 10 },
				RightWrist = { pitch = 40 },
				-- T-076: pulled down to the side (was 30 / elbow 60). T-184 with attack_serve S10's correction (fold, not
				-- T-184's roll 25 out): the off arm pulls in and the hand lowers to the front of the chest ([VC-X], [MAT2]):
				-- was 15 / elbow 45 (hand beside the hip, hidden from the side).
				LeftShoulder = { pitch = 25, roll = 5, yaw = -40 },
				LeftElbow = { pitch = 95 }, -- bends as it absorbs, so the support hand stays over the floor while the body sinks
				-- T-076: legs swung down straight under the body, toes pointed (T-058 was L 20 / -25, R 45 / -40). T-056:
				-- roll 12 / yaw -9 keep the feet apart.
				LeftHip = { pitch = 5, roll = 12, yaw = -9 },
				RightHip = { pitch = 5, roll = 12, yaw = -9 },
				Knees = { pitch = -10 },
				Ankles = { pitch = -30 },
			},
			-- T-071 (human + SPIKED clip): the tuck after contact - thighs to the chest, knees folded, trunk curled over them,
			-- hitting arm whipped down across the body to the left hip, left arm tucked in. Spec guess hips 105 / knees -120 /
			-- Root -15 / Waist -40 left the feet 0.83 below the hips (gate -0.5, tools/spike_fit on the T062 rig): hips 128 and
			-- knees -145 (§8 max) fold the legs up, and the forward tip moves from the Root (it swings the thighs down) to the
			-- Waist. Pelvis yaw 15 (T-058). Hips roll 16 / yaw -25 (SpikeAction's 12 / -9 left the folded feet 0.04 into each
			-- other, PoseMetrics.legOverlap): 1.42 between the feet, a 0.04 gap.
			-- T-078: knees -145 -> -135 and pelvis pitch -5 -> +5. At -145 (the §8 limit) the clamp ate the flight drift's knee
			-- flex (up to -10, Anim.Flight.HingeMax), so with the tuck back on the knees froze through the hold (rule 4). At -135
			-- the drift draws them on toward ~-145; the pelvis tilted 10 back lifts the feet so the T-071 tuck gates still pass
			-- (feet >= -0.5 at the hips, trunk 39 >= 35; tests/SpikeScrunch).
			SpikeScrunch = {
				Root = { pitch = 5, yaw = 15 },
				Waist = { pitch = -45, yaw = 10 },
				Neck = { pitch = 25 },
				RightShoulder = { pitch = 20, roll = -20 },
				RightElbow = { pitch = 60 },
				RightWrist = { pitch = 30 },
				LeftShoulder = { pitch = 40 },
				LeftElbow = { pitch = 110 },
				Hips = { pitch = 128, roll = 16, yaw = -25 },
				Knees = { pitch = -135 },
				Ankles = { pitch = -30 },
			},
			-- T-078: the end of the SPIKED tuck's 0.2 s hold (contact + 0.27): the tuck with the knees 15 less bent, so they
			-- keep opening through the hold instead of freezing (rule 4: the drift flexes them the other way at 8 deg/s); the
			-- tuck gates still pass at this end. Then SpikeFollow opens them on down.
			SpikeTuckHold = {
				Root = { pitch = 5, yaw = 15 },
				Waist = { pitch = -45, yaw = 10 },
				Neck = { pitch = 25 },
				RightShoulder = { pitch = 28, roll = -20 }, -- T-184 (ANIM_ATTACK §3): 20 -> 28, the arm keeps settling (rule 4)
				RightElbow = { pitch = 60 },
				RightWrist = { pitch = 30 },
				LeftShoulder = { pitch = 40 },
				LeftElbow = { pitch = 110 },
				Hips = { pitch = 128, roll = 16, yaw = -25 },
				Knees = { pitch = -120 },
				Ankles = { pitch = -30 },
			},
			SpikeFollow = { -- §10.5 follow-through; T-071: the unfold key at 0.50, after the scrunch
				Root = { yaw = 15 }, -- T-058: as SpikeAction (was 10)
				Waist = { pitch = -15, yaw = 20 }, -- T-076: mild pike (was -30). T-046: trunk yaw target 20 (rotated through)
				Neck = { pitch = 5 },
				-- T-076: arm on forward-down toward the opposite hip (was 70). T-046: 40 measured 18 world.
				RightShoulder = { pitch = 40, roll = -15, yaw = -30 },
				RightElbow = { pitch = 10 },
				RightWrist = { pitch = 30 },
				LeftShoulder = { pitch = 20 },
				LeftElbow = { pitch = 70 },
				-- T-056: feet 1.7 apart; yaw -9 as SpikeAction. T-058: knees nearly level for the two-foot landing (were both
				-- 30 / -20). The pelvis' +15 turn already carries the right knee 0.26 ahead, so the left thigh sits 5 higher
				-- (spec guess L 25 / R 35 measured the right knee 0.46 ahead; this is 0.28). T-071: both 5 lower (35 / 30 ->
				-- 30 / 25, same 5 gap) so the unfold reads hips <= 30. T-076: legs straight in the pike (knees -20 / -25 -> -10).
				LeftHip = { pitch = 28, roll = 10, yaw = -9 },
				RightHip = { pitch = 23, roll = 10, yaw = -9 },
				Knees = { pitch = -10 },
				Ankles = { pitch = -20 },
			},
			-- §10.5 feint. T-211 part C (attack_serve.md F3, [VC-T]: the arm extends toward the ball, the fingers push): the
			-- hand in front of the hitting shoulder (0.05 -> 0.32 ahead) and 0.34 above the head top (was 0.13), the right
			-- shoulder lifted (Waist roll +10: line +0.35), elbow soft 15, the wrist behind the ball (-10) at contact, then
			-- FeintPush. Was RightShoulder 178 / roll 5 (T-046), elbow 5, wrist +30 (a block-like locked arm over the shoulder).
			Feint = {
				Waist = { pitch = -5, roll = 10 },
				Neck = { pitch = 15 },
				RightShoulder = { pitch = 165, roll = 10 },
				RightElbow = { pitch = 15 },
				RightWrist = { pitch = -10 },
				LeftShoulder = { pitch = 40 },
				LeftElbow = { pitch = 20 },
				Hips = { pitch = 10, roll = 11.5 }, -- T-056: feet 1.7 apart
				Knees = { pitch = -20 },
				Ankles = { pitch = -25 },
			},
			-- T-211 part C (F3): the push after the tip, the wrist +15 by 0.18 (the fingers follow the ball)
			FeintPush = {
				Waist = { pitch = -5, roll = 10 },
				Neck = { pitch = 15 },
				RightShoulder = { pitch = 165, roll = 10 },
				RightElbow = { pitch = 15 },
				RightWrist = { pitch = 15 },
				LeftShoulder = { pitch = 40 },
				LeftElbow = { pitch = 20 },
				Hips = { pitch = 10, roll = 11.5 }, -- T-056: feet 1.7 apart
				Knees = { pitch = -20 },
				Ankles = { pitch = -25 },
			},
			-- §10.6 peak / hold in the air. T-210 (set_block.md §6.2): over, not up, and no hole. Roll 8 -> -10 closes the hands
			-- (3.38 -> 2.37 apart, clear gap 2.38 -> 1.37 < the ball's 1.875); with T-186's pike (Root -9, Hips +12, Knees -12,
			-- Wrists 20) the forearms go 20 -> 30 deg forward and the hands 0.68 -> 1.17 ahead of the root (T-183's roll 18 is dropped).
			Block = {
				Root = { pitch = -9 },
				Waist = { pitch = -5 },
				Neck = { pitch = 10 },
				Shoulders = { pitch = 159, roll = -10, yaw = -10 }, -- Q-157: 155 (34 deg) puts the hands 0.08 past the block box's front face
				Elbows = { pitch = 5 },
				Wrists = { pitch = 20 },
				Hips = { pitch = 12, roll = 11 }, -- T-056: feet 1.7 apart at the peak (was 1.0)
				Knees = { pitch = -12 },
				Ankles = { pitch = -30 },
			},
			-- §10.6 block: ready at the net (grounded hold near the net), take-off variant, contact press (additive), landing
			-- with the arms tucked in front.
			BlockReady = {
				Root = { pitch = -8, offset = Vector3.new(0, -0.125, 0) }, -- T-181 §3.7: -5 -> -8 (COM 50 -> 61 %). R-023 fix 2: Y -0.25 -> -0.125, soles -0.123 -> 0.00 (they stood in the floor)
				Waist = { pitch = -5 },
				Neck = { pitch = 15 },
				-- T-210: hands at face height, a ball's width apart, forearms up (was S(75, 10, 0): 3.26 apart). FK: 2.21 apart,
				-- 0.13 above and 0.82 ahead of the head centre.
				Shoulders = { pitch = 100, roll = -5, yaw = -20 },
				Elbows = { pitch = 90 },
				Wrists = { pitch = -30 },
				Hips = { pitch = 35, roll = 8, yaw = 0 },
				Knees = { pitch = -40 },
				Ankles = { pitch = 15 },
			},
			-- T-186 part C (set_block.md §6.2 row 3, the bent way-point): the arms go up and over on one path close to the body
			-- (was S(150, 5, 0) E10 Waist 5: the hands went up and back to 0.40 ahead of the root, then forward). FK: hands 2.42
			-- apart (audit 2.26), elbows 135 deg, 0.80 ahead of the root (tests/BlockPass row 4); BlockMotion.overWeight
			-- blends from here to the Block hold.
			BlockTakeoff = {
				Waist = { pitch = 0 },
				Neck = { pitch = 25 },
				-- roll -2 / yaw -20, not the audit's -8 / -15: a charged block hands the upper body to the Block hold at RMB
				-- (UpperBodyYieldsTo, blended from the previous hold), and roll <= -5 turns that hand-over into a 60 fps
				-- out-and-back on the shoulder roll (tests/AngleSpikes); yaw -20 keeps the hands ~2.4 apart.
				Shoulders = { pitch = 120, roll = -2, yaw = -20 },
				Elbows = { pitch = 45 },
				Hips = { pitch = 5, roll = 9 }, -- T-056: as Takeoff
				Knees = { pitch = -5 },
				Ankles = { pitch = -35 },
			},
			-- T-186 part C (set_block.md §6.2 row 5, T-210 item 3): the press, the core with it (was Shoulders -10 / Wrists +10).
			-- Part A layers it before the touch (BlockMotion.pressWeight over Anim.Reach.Lead) and keeps it after; until then the
			-- BlockPress one-shot plays it on the touch as before. FK: arm line 47 deg forward, hands 1.56 ahead of the root.
			BlockPress = {
				Waist = { pitch = -4 },
				Shoulders = { pitch = -12 },
				Wrists = { pitch = 12 },
			},
			BlockRecoil = { -- T-186 part C: the ball's push on the pressed hands = -0.25 x BlockPress (a row pins it)
				Waist = { pitch = 1 },
				Shoulders = { pitch = 3 },
				Wrists = { pitch = -3 },
			},
			BlockSoft = { -- T-186 part C (set_block.md §6.2 row 6): a soft block's slab tips back under the ball (line ~27 deg)
				Shoulders = { pitch = 8 },
				Wrists = { pitch = -25 },
			},
			-- T-186 part C (ANIM_DEFENSE_ATHLETIC §2 "Lean"): the A / D lean's star, for a lean to the body's right (+X);
			-- BlockMotion.leanReach mirrors it. The leading arm opens 10, the trailing leg 10. The whole-body 25 deg roll (the
			-- hitbox, GDD 3.7) is unchanged.
			BlockLeanReach = {
				RightShoulder = { roll = 10 },
				LeftHip = { roll = 10 },
			},
			BlockLanding = {
				Root = { pitch = -10, offset = Vector3.new(0, -0.5, 0) },
				Waist = { pitch = -5 }, -- T-046: -20 measured trunk 30 (target 15)
				Neck = { pitch = 10 },
				Shoulders = { pitch = 75 }, -- T-046: 60 measured 30 world (target 60, tucked in front)
				Elbows = { pitch = 80 }, -- T-046: 100 measured included 80 (target 100)
				Hips = { pitch = 70, roll = 24 }, -- T-056: as Landing (T-181: 70 / roll 17; T-212 part C: roll 24)
				Knees = { pitch = -75 }, -- T-181: as Landing
				Ankles = { pitch = 20 },
			},
			-- T-106 §10.7c pancake dive (the human's reference clip), written for the default right reach: reach arm and kick
			-- leg = Right (the ball's side), support arm and step leg = Left. A ball on the left of the dive line plays
			-- PoseMath.mirror of these (PoseMath.diveReachLeft). Timeline: PoseMath.diveKeys with Anim.DivePhases, sampled as a
			-- spline (PoseMath.sampleSpline, Anim.DiveLags). One-hand pancake: the reach hand lands flat ahead of the head and
			-- stays on the floor; the support arm comes down and plants by the chest; the kick leg rises behind (scorpion) and
			-- stays up through the slide. Chin up, mild arch, no frozen joint (§10.7b). Angles: tests/DiveAngles (world
			-- segments, ±12 of §10.7c); pitches and Root Y fitted with lune run tools/dive_pancake_fit (lowest part on
			-- the floor), then Root Y nudged a few hundredths so no frame of the spline dips below -0.05 (lune run tools/dive_fit).
			-- A-068: the kick hip may extend to PoseMath.DIVE_KICK_HIP_EXT_MAX (-55, not §8's -30) from KickRise to the recovery start.
			DiveLunge = { -- long lunge on the step leg, both arms swing forward
				Root = { pitch = -73, roll = 3, offset = Vector3.new(0, 0.01, 0) },
				Waist = { pitch = 4, roll = 3, yaw = 4 },
				Neck = { pitch = 46, yaw = -4 },
				LeftShoulder = { pitch = 115, roll = 18 },
				RightShoulder = { pitch = 122.5, roll = 4 },
				LeftElbow = { pitch = 21.5 },
				RightElbow = { pitch = 14 },
				LeftWrist = { pitch = 5 },
				RightWrist = { pitch = 0 },
				LeftHip = { pitch = 88 },
				RightHip = { pitch = 54 },
				LeftKnee = { pitch = -45 },
				RightKnee = { pitch = -30 },
				LeftAnkle = { pitch = 20 },
				RightAnkle = { pitch = 15 },
			},
			DivePushOff = { -- push off the step leg, both arms overhead, trunk just past horizontal
				Root = { pitch = -102.5, roll = 2, offset = Vector3.new(0, 0.078, 0) },
				Waist = { pitch = 6, roll = 2, yaw = 2 },
				Neck = { pitch = 45, yaw = -2 },
				LeftShoulder = { pitch = 122, roll = 16 },
				RightShoulder = { pitch = 148.5, roll = 3 },
				LeftElbow = { pitch = 21.5 },
				RightElbow = { pitch = 6 },
				LeftWrist = { pitch = 10 },
				RightWrist = { pitch = -5 },
				LeftHip = { pitch = 92.5 },
				RightHip = { pitch = 19.5 },
				LeftKnee = { pitch = -30 },
				RightKnee = { pitch = -18 },
				LeftAnkle = { pitch = -20 },
				RightAnkle = { pitch = -40 },
			},
			DiveKickRise = { -- the kick leg passes the trunk line, still straight; the reach hand nears the floor
				Root = { pitch = -106, roll = 1, offset = Vector3.new(0, 0, 0) },
				Waist = { pitch = 8, roll = 1 },
				Neck = { pitch = 48 },
				LeftShoulder = { pitch = 106, roll = 22 },
				RightShoulder = { pitch = 160, roll = 2 },
				LeftElbow = { pitch = 40.5 },
				RightElbow = { pitch = 10.5 },
				LeftWrist = { pitch = 15 },
				RightWrist = { pitch = -10 },
				LeftHip = { pitch = 61 },
				RightHip = { pitch = -8 },
				LeftKnee = { pitch = -8 },
				RightKnee = { pitch = -6 }, -- T-186 part C slice 2 (§3): -14 -> -6, "still straight" (it folds at Land)
				LeftAnkle = { pitch = -35 },
				RightAnkle = { pitch = -40 },
			},
			DiveContact = { -- the pancake: reach hand flat on the floor ahead of the head, under the ball
				Root = { pitch = -115.5, offset = Vector3.new(0, 0.04, 0) },
				Waist = { pitch = 10, yaw = -1 },
				Neck = { pitch = 50, yaw = 2 },
				LeftShoulder = { pitch = 70, roll = 45 },
				-- T-186 part C slice 2: §3's 161 -> 175 is held back (Q-190): at 175 the reach hand sits 0.47 above the floor
				-- (R-021 / T-106 row: <= 0.15 from Contact on), and every refit that lowers the body to put it back takes the
				-- support hand under the floor (tools/dive_pancake_fit + dive_fit). The moving hold carries the reach on +3.
				RightShoulder = { pitch = 161, roll = 2 },
				LeftElbow = { pitch = 80 },
				RightElbow = { pitch = 2 },
				LeftWrist = { pitch = 20 },
				RightWrist = { pitch = 1 },
				LeftHip = { pitch = 49.5 },
				-- T-183 part C (§7): -14.5 -> -25, the kick rises above the body line from behind (inside §8's plain -30, so
				-- A-068's exception isn't needed; right foot 1.53 -> 1.70 above the pelvis; tests/StagingKeys).
				RightHip = { pitch = -25 },
				LeftKnee = { pitch = -8 },
				RightKnee = { pitch = -10 }, -- T-186 part C slice 2 (§3): -22 -> -10, the kick leg straight at the contact
				LeftAnkle = { pitch = -40 },
				RightAnkle = { pitch = -40 },
			},
			-- T-186 part C slice 2 (§3, DivePhases.ContactHold 0.05 s after Contact): the contact held as a moving hold. The
			-- reach goes on 3 deg (161 -> 164) as the body sinks onto it (Root Y 0.04 -> -0.03, the reach hand stays on
			-- the floor); the support arm keeps its even pace down to DiveLand; every other joint drifts ~15 % of the way
			-- toward DiveLand, so no joint stands still while the pancake reads for >= 2 frames at 30 fps.
			DiveContactHold = {
				Root = { pitch = -115.8, roll = -0.15, offset = Vector3.new(0, -0.03, 0) },
				Waist = { pitch = 10.9, roll = -0.15, yaw = -1.3 },
				Neck = { pitch = 51, yaw = 2.6 },
				LeftShoulder = { pitch = 45, roll = 45 }, -- the support arm's even pace to DiveLand (70 -> 12.5 over 0.09 s)
				RightShoulder = { pitch = 164, roll = 1.85 },
				LeftElbow = { pitch = 95 }, -- bends as it absorbs, so the support hand stays over the floor while the body sinks
				RightElbow = { pitch = 2.3 },
				LeftWrist = { pitch = 21.5 },
				RightWrist = { pitch = -3 },
				LeftHip = { pitch = 45.45 },
				RightHip = { pitch = -24.75 },
				LeftKnee = { pitch = -9.05 },
				RightKnee = { pitch = -13 },
				LeftAnkle = { pitch = -42 }, -- the toes point on through the hold (DiveContact / DiveLand -40: no still ankle)
				RightAnkle = { pitch = -42 },
			},
			DiveLand = { -- the chest touches; the support hand absorbs by the chest
				Root = { pitch = -117.5, roll = -1, offset = Vector3.new(0, -0.18, 0) }, -- T-186 part C slice 2: -0.16 (the reach hand stays down after the hold)
				Waist = { pitch = 16, roll = -1, yaw = -2 },
				Neck = { pitch = 52, yaw = 4 },
				LeftShoulder = { pitch = 12.5, roll = 45 },
				RightShoulder = { pitch = 163, roll = 1 },
				LeftElbow = { pitch = 78 },
				RightElbow = { pitch = 4 },
				LeftWrist = { pitch = 30 },
				RightWrist = { pitch = -4 },
				LeftHip = { pitch = 22.5 },
				RightHip = { pitch = -23.5 },
				LeftKnee = { pitch = -15 },
				RightKnee = { pitch = -30 },
				LeftAnkle = { pitch = -40 },
				RightAnkle = { pitch = -40 },
			},
			DiveSlide = { -- hips down, the step heel lifts, the kick leg keeps rising
				Root = { pitch = -119.5, roll = 1, offset = Vector3.new(0, -1.035, 0) },
				Waist = { pitch = 38, roll = 1, yaw = -1 },
				Neck = { pitch = 53, yaw = 2 },
				LeftShoulder = { pitch = -8.5, roll = 50 },
				RightShoulder = { pitch = 160 },
				LeftElbow = { pitch = 29 },
				RightElbow = { pitch = 6 },
				LeftWrist = { pitch = 20 },
				RightWrist = { pitch = -21 },
				LeftHip = { pitch = 29.5 },
				RightHip = { pitch = -36 },
				LeftKnee = { pitch = -35 },
				RightKnee = { pitch = -18 },
				LeftAnkle = { pitch = -35 },
				RightAnkle = { pitch = -40 },
			},
			DiveKickPeak = { -- the scorpion peak; drifts slowly to DiveSlideEnd
				Root = { pitch = -116.5, roll = -1, offset = Vector3.new(0, -1.29, 0) },
				Waist = { pitch = 34, roll = -1, yaw = 1 },
				Neck = { pitch = 52, yaw = -2 },
				LeftShoulder = { pitch = -7, roll = 40 },
				RightShoulder = { pitch = 165, roll = -1 },
				LeftElbow = { pitch = 10.5 },
				RightElbow = { pitch = 8 },
				LeftWrist = { pitch = 10 },
				RightWrist = { pitch = -53 },
				LeftHip = { pitch = 26.5 },
				RightHip = { pitch = -52.5 },
				LeftKnee = { pitch = -65 },
				RightKnee = { pitch = -10 },
				LeftAnkle = { pitch = -30 },
				RightAnkle = { pitch = -40 },
			},
			DiveSlideEnd = { -- recovery start: the drift from the kick peak (every joint still moving), legs coming down
				Root = { pitch = -106, roll = 1, offset = Vector3.new(0, -1.35, 0) },
				Waist = { pitch = 28, roll = 1, yaw = -1 },
				Neck = { pitch = 48, yaw = -6 },
				LeftShoulder = { pitch = -35, roll = 12 },
				RightShoulder = { pitch = 148, roll = 1 },
				LeftElbow = { pitch = 50 },
				RightElbow = { pitch = 20 },
				LeftWrist = { pitch = -20 },
				RightWrist = { pitch = -25 },
				LeftHip = { pitch = 22 },
				RightHip = { pitch = -26 },
				LeftKnee = { pitch = -50 },
				RightKnee = { pitch = -18 },
				LeftAnkle = { pitch = -30 },
				RightAnkle = { pitch = -35 },
			},
			DiveHandsUnder = { -- recovery: hands under the shoulders, elbows bent, chest up
				Root = { pitch = -88, offset = Vector3.new(0, -1, 0) }, -- T-066 pass 2: -1.0 (was -1.1)
				Waist = { pitch = 10 },
				Neck = { pitch = 45, yaw = -2 },
				Shoulders = { pitch = 115, roll = 2 }, -- T-066 fit (tools/dive_fit): hands on the floor under the shoulders
				-- T-106: the support arm stays beside the chest (push-up start, elbow back) as it comes from along the body
				LeftShoulder = { pitch = -10, roll = 6 },
				Elbows = { pitch = 55 },
				LeftElbow = { pitch = 70 },
				Wrists = { pitch = 0 },
				Hips = { pitch = 0 },
				Knees = { pitch = -5 }, -- T-054: legs stay flat until the push brings the knees under (was -45)
				Ankles = { pitch = -30 }, -- T-054: as DiveSlide (was -40)
			},
			DivePush = { -- recovery: push-up, knees under the hips. R-021: Root Y 0 (sheet 'Y -> 0'; at -0.6 the feet sank 0.40 on the way in)
				Root = { pitch = -40, offset = Vector3.new(0, 0.02, 0) }, -- T-186 part C slice 2: 0 -> 0.02 (the right toe at -0.056 mid get-up on the retimed recovery)
				Waist = { pitch = 0 },
				Neck = { pitch = 20 },
				Shoulders = { pitch = 60 },
				Elbows = { pitch = 10 },
				Wrists = { pitch = -50 },
				Hips = { pitch = 100 },
				Knees = { pitch = -120 },
				Ankles = { pitch = 10 }, -- R-024: +10 (R-021 had 0; sheet +18 swept the toes 0.16 through the floor). Offline lowest foot +0.035 over the recovery (0: +0.051)
			},
			Recharge = { -- §6 / §10.8 hands on the knees, head hanging. T-055 refit with tools/recharge_fit (R15 FK + PoseMetrics):
				-- every rechargeFails check passes at 12 points of a breath; palms on the front of the thighs 0.11-0.25 above the knee, centred across them
				Root = { pitch = -20, offset = Vector3.new(0, -0.135, 0) }, -- T-055: -20 (was -15); T-075: Y -0.17 -> -0.135 = feet on the T062 floor
				-- T-186 §6 refit (WaistLift 5.5 lifts the trunk 5.5 at the inhale peak: at trunk 50 the peak read 44.5 < 45):
				-- Waist -30 -> -31, Shoulders 28 / -34 -> 27 / -36, Elbows 21 -> 23, comps 1 / -14 -> -1 / -13; over 25 breath
				-- points trunk 45.5-51, face 59.5-67, elbow 157-170, palms 0.118-0.311 above the knee, gap -0.042..-0.035
				Waist = { pitch = -31 }, -- T-055: trunk 50 with the -20 Root (§6 45-55); T-186: 51 at the exhale bottom
				Neck = { pitch = -16 }, -- T-055: face 60 below horizontal (§6 50-70; was +25 = head up); T-186 §6: -10 -> -16, face 67
				Shoulders = { pitch = 27, roll = -36 }, -- T-055: arms onto the thighs (was 85); T-075 T062 refit 26 / -31 -> 28 / -34; T-186 27 / -36
				Elbows = { pitch = 23 }, -- T-055 / T-075 (24 -> 21 on T062; T-186 23): 159 included, nearly straight (§6 155-175; was 30); straightens on the inhale
				Hips = { pitch = 50, roll = 10 }, -- T-075: roll 15 -> 10 on T062. T-055: roll spreads the knees under the hands (the arms hang 0.5 outside the shoulders)
				Knees = { pitch = -25 }, -- T-055: knee 155 included (§6 145-160; was -30)
				Ankles = { pitch = 10 },
			},
			-- T-059 final spec ("the legs should never be locked together - spread them apart like how a normal person would
			-- stand"): the Idle hold's base pose. Straight legs rolled out 9.5 (foot centres 1.58 apart on the T062 leg, target
			-- 1.6 +- 0.1), no hip yaw (the roll turns no toe out on a straight leg: toe-out 0), soles levelled by footPlant; the
			-- Root drops the 0.024 the rolled legs lift the feet, so the soles stay at 0.00 (tests/IdleBreath).
			Idle = {
				Root = { offset = Vector3.new(0, -0.024, 0) },
				Hips = { roll = 9.5 },
			},
			-- T-186 §6: the RechargeDrop one-shot's key (0.12 s into the 0.2 s entry): Recharge 0.06 lower (the overshoot),
			-- the legs re-solved by PoseMath.legIK so the ankles stay where Recharge puts them (soles on the floor), and the
			-- elbows give (23 -> 64, shoulders 27 / -36 -> 7 / -34) so the palms ride the thighs instead of sinking into them
			-- (gap -0.030, above the knee 0.061; the closest fit that also passes PoseGuard: roll -41 put the upper arm 0.21
			-- into the chest; the window's floor is -0.05). Fitted on T062 (tests/AthleticPass row 5).
			RechargeDrop = {
				Root = { pitch = -20, offset = Vector3.new(0, -0.195, 0) },
				Waist = { pitch = -31 },
				Neck = { pitch = -16 },
				Shoulders = { pitch = 7, roll = -34 },
				Elbows = { pitch = 64 },
				Hips = { pitch = 57.98, roll = 10.76 },
				Knees = { pitch = -38.6 },
				Ankles = { pitch = 10 },
			},
			Sprint = { -- §10.8 sprint lean, added on top of Roblox's run x the settled PoseMath.sprintWeight
				-- T-186 §5: the lean starts at the Root (rule 5), +20 % with the head level: Root -4 / Waist -8 / Neck +10
				-- (was Waist -10 / Neck 8, all at the waist). Weight settled over Anim.BlendIn (PoseMath.sprintLeanWeight).
				Root = { pitch = -4 },
				Waist = { pitch = -8 },
				Neck = { pitch = 10 },
			},
			-- T-070 serve (tools/serve_fit, R15 FK). Left foot ahead in every serve pose; the left hand carries / tosses.
			ServeHold = { -- holding the serve ball: ball on the left palm at chest height (Anim.ServeCarry), slight lean
				Root = { offset = Vector3.new(0, -0.06, 0) },
				Waist = { pitch = -6 },
				Neck = { pitch = 5 },
				-- forearm forward, elbow ~90, hand bent back flat under the ball (yaw -40 brings the forearm in front of the body)
				LeftShoulder = { pitch = 5, roll = -5, yaw = -40 },
				LeftElbow = { pitch = 80 },
				LeftWrist = { pitch = -80 },
				RightShoulder = { pitch = 5, roll = 5 }, -- relaxed at the side
				RightElbow = { pitch = 15 },
				LeftHip = { pitch = 18, roll = 8 },
				RightHip = { pitch = -8, roll = 8 },
				LeftKnee = { pitch = -12 },
				RightKnee = { pitch = -6 },
			},
			ServeTossRelease = { -- floater toss release: the left hand pushes the ball up at the toss start (Serve.HoldUp / HoldForward)
				Root = { offset = Vector3.new(0, -0.07, 0) },
				Waist = { pitch = -3 },
				Neck = { pitch = 20 },
				-- across to the centre line, in front of the face (the toss starts in front of the hitting shoulder's side)
				LeftShoulder = { pitch = 35, roll = -40, yaw = -40 },
				LeftElbow = { pitch = 50 },
				LeftWrist = { pitch = 80 },
				RightShoulder = { pitch = 20, roll = 45 }, -- the draw begins
				RightElbow = { pitch = 60 },
				LeftHip = { pitch = 18, roll = 8 },
				RightHip = { pitch = -8, roll = 8 },
				LeftKnee = { pitch = -12 },
				RightKnee = { pitch = -10 },
			},
			ServeTossUp = { -- floater toss, ball in the air: left arm straight up, smaller §3 bow, weight on the back (right) foot
				Root = { yaw = -15, offset = Vector3.new(0, -0.1, 0.1) }, -- pelvis -15
				Waist = { pitch = 5, yaw = -15 }, -- shoulders -30
				Neck = { pitch = 30, yaw = 30 },
				LeftShoulder = { pitch = 165, roll = -5 },
				LeftElbow = { pitch = 5 },
				RightShoulder = { pitch = 0, roll = 120, yaw = 40 }, -- elbow high (0.67 above the shoulder), hand beside the head
				RightElbow = { pitch = 115 },
				LeftHip = { pitch = 18, roll = 8 },
				RightHip = { pitch = -4, roll = 8 },
				LeftKnee = { pitch = -6 },
				RightKnee = { pitch = -22 },
			}, -- T-185 part C (ANIM_BALL_CONTROL §3, "dead holds"): ServeToss held ServeTossUp from 0.3 to 1.2 (a freeze while the
			-- ball rises). The bow keeps tightening instead: ServeTossUp with the hitting elbow 10 higher and the shoulders 5
			-- further back.
			ServeDraw = {
				Root = { yaw = -15, offset = Vector3.new(0, -0.1, 0.1) },
				Waist = { pitch = 5, yaw = -20 },
				Neck = { pitch = 30, yaw = 30 },
				LeftShoulder = { pitch = 165, roll = -5 },
				LeftElbow = { pitch = 5 },
				RightShoulder = { pitch = 0, roll = 130, yaw = 40 },
				RightElbow = { pitch = 115 },
				LeftHip = { pitch = 18, roll = 8 },
				RightHip = { pitch = -4, roll = 8 },
				LeftKnee = { pitch = -6 },
				RightKnee = { pitch = -22 },
			},

			ServePunch = { -- floater contact: step onto the left foot, pelvis +10 / shoulders +15, flat-wrist punch (no snap)
				-- T-185 part C (ANIM_BALL_CONTROL §3): Root Z -0.12 -> -0.16 (the weight transfer +33 %), the off arm's roll
				-- 10 -> 25 (it splays clear of the body from our camera); same two in ServeStop, which holds this body.
				Root = { yaw = 10, offset = Vector3.new(0, -0.09, -0.16) },
				Waist = { pitch = -8, yaw = 5 },
				Neck = { pitch = 25 },
				RightShoulder = { pitch = 165, roll = 15 },
				RightElbow = { pitch = 5 },
				RightWrist = { pitch = 0 },
				LeftShoulder = { pitch = 60, roll = 25 },
				LeftElbow = { pitch = 70 },
				LeftHip = { pitch = 24, roll = 8 },
				RightHip = { pitch = -12, roll = 8 },
				LeftKnee = { pitch = -22 },
				RightKnee = { pitch = -8 },
			},
			-- T-211 part C (attack_serve.md V7, [VI-S] / [STONE]: "the hand stays high, palm open toward the target"): the
			-- punch with the arm left long, 1.45 ahead of the shoulder at 4.38 high, held 0.10-0.30. Replaces ServeFollow
			-- (RightShoulder 50 / yaw -60, elbow 100: the arm folded to the chest in 0.15 s).
			ServeStop = {
				Root = { yaw = 10, offset = Vector3.new(0, -0.09, -0.16) }, -- T-185 part C: as ServePunch
				Waist = { pitch = -8, yaw = 5 },
				Neck = { pitch = 25 },
				RightShoulder = { pitch = 120, roll = 10, yaw = 0 },
				RightElbow = { pitch = 15 },
				RightWrist = { pitch = -10 },
				LeftShoulder = { pitch = 60, roll = 25 },
				LeftElbow = { pitch = 70 },
				LeftHip = { pitch = 24, roll = 8 },
				RightHip = { pitch = -12, roll = 8 },
				LeftKnee = { pitch = -22 },
				RightKnee = { pitch = -8 },
			},
			-- jump-serve toss release: both hands under the ball at the toss start. T-184 (ANIM_ATTACK §3 jump serve, attack_serve
			-- J2 (c) "crouch then rise"): a small antic, Root -0.06 -> -0.14, knees L -12 -> -40 / R -6 -> -22 (the left hip
			-- is flexed 18, so it folds more for level soles: -0.02 / +0.01); JumpTossUp rises 0.06 out of it. The knee step
			-- from ServeHold stays <= 12 deg a 60 fps frame. The 0.08 release key (remote sync) is unchanged.
			JumpTossRelease = {
				Root = { offset = Vector3.new(0, -0.14, 0) },
				Waist = { pitch = -3 },
				Neck = { pitch = 20 },
				Shoulders = { pitch = 35, roll = -40, yaw = -40 },
				Elbows = { pitch = 50 },
				Wrists = { pitch = 80 },
				LeftHip = { pitch = 18, roll = 8 },
				RightHip = { pitch = -8, roll = 8 },
				LeftKnee = { pitch = -40 },
				RightKnee = { pitch = -22 },
			},
			-- jump-serve toss follow-through. T-211 part C (attack_serve.md J2, [GMS] "step, toss"): the toss ends on the
			-- first step of the run, the right foot ahead (0.88), the weight onto it; the right arm follows the ball up (150),
			-- the left drops. Was both arms 150 / roll 5, elbows 10, left foot ahead (a standing two-hand chest push).
			JumpTossUp = {
				Root = { offset = Vector3.new(0, -0.08, -0.15) },
				Waist = { pitch = 8 }, -- T-184: 3 -> 8, the trunk follows the ball up out of the crouch
				Neck = { pitch = 30 },
				RightShoulder = { pitch = 150, roll = 5 },
				RightElbow = { pitch = 10 },
				LeftShoulder = { pitch = 40 },
				LeftElbow = { pitch = 20 },
				LeftHip = { pitch = -10, roll = 8 },
				RightHip = { pitch = 24, roll = 8 },
				LeftKnee = { pitch = -12 },
				RightKnee = { pitch = -20 },
			},
		},

		-- One-shots: keys at seconds (the sheet's t). "@from" = the pose shown when the one-shot started, "@hold" = the
		-- live hold pose underneath (hands back smoothly), "@zero" = no change (additive one-shots). Duration = the last
		-- key's t; tuning it scales every key. Delays = §9 per-joint (or pair) start offsets. FootPlant false = the
		-- keys' ankle values win (toe-off); Cocking = the §8 shoulder external-rotation exception applies.
		OneShots = {
			Receive = {
				Duration = 0.5,
				Easing = "QuadOut",
				FootPlant = false,
				PinFeet = true, -- T-181 part 3: the soles stay where the shot started (Anim.FootPin)
				-- T-198 (T-185's receive timing, ANIM_BALL_CONTROL §4): the shot starts on the touch, so the contact key lands at
				-- 0.05 (was 0.12, 3.6 frames after the ball had gone) and holds to 0.10; the ReceiveRecoil layer peaks after it.
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.05, pose = "ReceiveContact", Easing = "Linear" }, -- T-198: a linear snap (16 deg a frame at 60 fps, not QuadOut 26)
					{ t = 0.1, pose = "ReceiveContact" },
					{ t = 0.28, pose = "ReceiveEnd" },
					{ t = 0.5, pose = "@hold" },
				},
				Delays = { Shoulders = 0.01, Elbows = 0.01, Wrists = 0.01 }, -- legs lead by 1/3 frame, the platform follows
				Ends = { Shoulders = 0.05, Elbows = 0.05, Wrists = 0.05 }, -- T-198: the platform is at contact at 0.05
			},
			Set = {
				Duration = 0.55,
				Easing = "QuadOut",
				FootPlant = false,
				PinFeet = true, -- T-181 part 3: the soles stay where the shot started (Anim.FootPin)
				-- T-185 part C (ANIM_BALL_CONTROL §4): the extension lands 0.06 after the touch (was 0.12, 0.12 s after the
				-- ball had left): two drawn in-betweens at 30 fps (a "command", not a hit), then the follow-through drifts.
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.06, pose = "SetExtend", Easing = "Linear" }, -- as T-198's receive: QuadOut stepped the pinned legs 25.7 deg a 60 fps frame
					{ t = 0.2, pose = "SetFollow" }, -- T-210 part A (set_block.md §2 row 5 / §8): the follow-through at 0.20 (was 0.30)
					{ t = 0.55, pose = "@hold" },
				},
				-- knees first, then elbows, wrists last; every joint at the extension by 0.06 (was 0.02 / 0.02 / 0.05, 0.12)
				Delays = { Shoulders = 0.01, Elbows = 0.01, Wrists = 0.025 },
				Ends = { Shoulders = 0.06, Elbows = 0.06, Wrists = 0.06 },
			},
			BackSet = {
				Duration = 0.55,
				Easing = "QuadOut",
				FootPlant = false,
				PinFeet = true, -- T-181 part 3: the soles stay where the shot started (Anim.FootPin)
				-- T-185 part C: the extension at 0.06 as Set; the dead 0.12-0.30 hold drifts on into BackSetFollow (§3).
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.06, pose = "BackSetExtend", Easing = "Linear" },
					{ t = 0.2, pose = "BackSetFollow" }, -- T-210 part A (set_block.md §3 / §8): 0.20 (was 0.30)
					{ t = 0.55, pose = "@hold" },
				},
				Delays = { Shoulders = 0.01, Elbows = 0.01, Wrists = 0.025 },
				Ends = { Shoulders = 0.06, Elbows = 0.06, Wrists = 0.06 }, -- T-046: as Set
			},
			Takeoff = {
				-- T-184 (ANIM_ATTACK §2, "hold to 0.18 s (2 drawings)"): that was a hold from the 0.10 arrival; A-221's Ends
				-- moved the whole stretch's arrival to 0.15, so the hold key goes 0.15 -> 0.22 (>= 2 frames at 30 fps at any
				-- frame phase) and Duration 0.35 -> 0.40 keeps the release to the flight hold at 0.18 s (was 0.20).
				Duration = 0.4,
				Easing = "QuadOut",
				FootPlant = false,
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.1, pose = "Takeoff", Easing = "Linear" }, -- A-221: legs <= 720 deg/s (T-214's 12 deg a frame)
					{ t = 0.22, pose = "Takeoff" },
					{ t = 0.4, pose = "@hold" },
				},
				-- T-212 part C (stance_movement §7: knee 174 / hip 172 deg at toe-off; the launch is instant, so the drawn legs
				-- catch up fast), held to T-214's guard by A-221 (legs <= 720 deg/s = 12 deg a 60 fps frame): the first segment
				-- is Linear, and from the full dip (hip ~94 deg, knee 85, ankle 50 of travel) hips / hip height run 0-0.14,
				-- knees 0.01-0.14, ankles 0.02-0.145 (T-212's 0.04 / 0.05 / 0.06 under QuadOut stepped 62 deg in one 60 fps
				-- frame; before T-212: hips 0-0.10, knees 0.03-0.13, ankles 0.06-0.15); the arms keep 0-0.15 (still rising).
				-- The Root's offset (hip height) rides the legs' clock (RootOffset, R-021); its rotation keeps the shot's 0.10, so
				-- the approach take-off holds its pelvis turn (Root yaw -20) as long as before (tests/SpikeTwist).
				Delays = { Knees = 0.01, Ankles = 0.02, RootOffset = 0 }, -- hips (and arms) 0, knees 0.01, ankles last
				Ends = {
					Hips = 0.14,
					RootOffset = 0.14,
					Knees = 0.14,
					Ankles = 0.145,
					Shoulders = 0.15,
					Elbows = 0.15,
				},
				-- R-019: a spike charge / block running during the take-off owns Waist, Neck and the arms at once (the shot
				-- keeps Root and the legs).
				UpperBodyYieldsTo = { SpikeCharge = true, Block = true },
			},
			-- T-212 part C (stance_movement §8.2: contact to peak knee flexion 197 +- 33 ms on two legs): the key 0.08 -> 0.12,
			-- knees end 0.11 -> 0.16, hips / Root / Waist 0.13 -> 0.19 (the low point), Duration 0.35 -> 0.41 so the rise keeps
			-- its 0.22 s. Same in BlockLanding. A spike's landing plays SpikeLanding below once part A wires PoseMath.landingShotFor.
			Landing = {
				Duration = 0.41,
				Easing = "QuadOut",
				FootPlant = true,
				LegsToRun = true, -- A-250: Root and the legs hand over to a run start (Anim.LandRun)
				Keys = {
					{ t = 0, pose = "@from" },
					-- R-232: Linear (as R-226's BlockLanding): QuadOut's first segment starts at twice the mean rate, so the
					-- knees turned 763 deg/s out of a full spike's touchdown (h 14.8, A-246's leftover in). Same 0.12 key and
					-- Ends, so the low point stays 0.19 (T-212 part C).
					{ t = 0.12, pose = "Landing", Easing = "Linear" },
					{ t = 0.41, pose = "@hold", Easing = "QuadInOut" }, -- T-181 part 2: the rise out of the crouch takes effort
				},
				Delays = { Knees = 0.03, Hips = 0.05, Root = 0.05, Waist = 0.05 }, -- reverse chain: ankles first
				-- T-046 pass 2: the tail squeezed so nothing is cut off at the @hold key
				Ends = { Knees = 0.16, Hips = 0.19, Root = 0.19, Waist = 0.19 },
			},
			-- T-184 + the human's pick `spike-landing` "Slow sink (SPIKED-like)" (T-192): the landing after a jump that spiked
			-- (PoseMath.landingShotFor) sinks into the same Landing key (LandScale-scaled, SpikeMul) linearly over ~0.4 s
			-- (SPIKED ~12 frames at 30 fps; the real low point is ~0.1 s), the same reverse chain (ankles 0.40, knees 0.43,
			-- hips / Root / Waist 0.45), then rises out with Landing's QuadInOut over 0.27 s. Client pose only.
			SpikeLanding = {
				Duration = 0.72,
				Easing = "QuadOut",
				FootPlant = true,
				LegsToRun = true, -- A-250: Root and the legs hand over to a run start (Anim.LandRun)
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.4, pose = "Landing", Easing = "Linear" },
					{ t = 0.72, pose = "@hold", Easing = "QuadInOut" },
				},
				Delays = { Knees = 0.03, Hips = 0.05, Root = 0.05, Waist = 0.05 },
				Ends = { Knees = 0.43, Hips = 0.45, Root = 0.45, Waist = 0.45 },
			},
			BlockTakeoff = { -- §10.6 take-off from the block ready: arms swing up close to the body
				Duration = 0.35,
				Easing = "QuadOut",
				FootPlant = false,
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.1, pose = "BlockTakeoff", Easing = "Linear" }, -- A-221: as Takeoff
					{ t = 0.15, pose = "BlockTakeoff" },
					{ t = 0.35, pose = "@hold" },
				},
				Delays = { Knees = 0.01, Ankles = 0.02, RootOffset = 0 },
				-- A-221: Linear, legs <= 720 deg/s from BlockReady (hip 30 deg, knee 35, ankle 50 of travel): hips / hip
				-- height 0-0.06, knees 0.01-0.07, ankles 0.02-0.10 (T-212's 0.04 / 0.05 / 0.06 stepped 28 deg in a frame).
				Ends = {
					Hips = 0.06,
					RootOffset = 0.06,
					Knees = 0.07,
					Ankles = 0.1,
					Shoulders = 0.15,
					Elbows = 0.15,
					Root = 0.15, -- T-186 part C: the trunk straightens with the arms (by 0.1 it pulled the hands to 0.75 ahead)
				}, -- T-046: as Takeoff (T-212 part C)
				UpperBodyYieldsTo = { SpikeCharge = true, Block = true }, -- R-019: as Takeoff
			},
			BlockLanding = { -- §10.6 landing after a block: arms tucked in front
				Duration = 0.41,
				Easing = "QuadOut",
				FootPlant = true,
				LegsToRun = true, -- A-250: Root and the legs hand over to a run start (Anim.LandRun)
				Keys = {
					{ t = 0, pose = "@from" },
					-- R-226: Linear, legs <= 720 deg/s from the Block hold (legs straight, toes pointed) at every LandScale:
					-- QuadOut's first segment starts at twice the mean rate (ankles 787 deg/s at scale 0.88, hips / knees
					-- ~1000 at Max 1.3); Linear's worst is 539 at 1.3. The low point (hips / Root / Waist Ends) stays 0.19.
					{ t = 0.12, pose = "BlockLanding", Easing = "Linear" },
					{ t = 0.41, pose = "@hold", Easing = "QuadInOut" }, -- T-181 part 2: the rise out of the crouch takes effort
				},
				Delays = { Knees = 0.03, Hips = 0.05, Root = 0.05, Waist = 0.05 },
				Ends = { Knees = 0.16, Hips = 0.19, Root = 0.19, Waist = 0.19 }, -- T-046 pass 2: as Landing (T-212 part C)
			},
			BlockPress = { -- §10.6 contact press, additive on top of the block hold (0.06 s and back)
				Duration = 0.16,
				Easing = "QuadOut",
				Additive = true,
				Keys = {
					{ t = 0, pose = "@zero" },
					{ t = 0.06, pose = "BlockPress" },
					{ t = 0.16, pose = "@zero" },
				},
			},
			-- T-186 part C (set_block.md §6.2 row 5 (b)): on the touch, over the held press (part A), the hands give by
			-- -0.25 x the press at 0.05 and are pressed again by 0.12 (BlockMotion.contactShot picks it or BlockSoft).
			BlockRecoil = {
				Duration = 0.12,
				Easing = "QuadOut",
				Additive = true,
				Keys = {
					{ t = 0, pose = "@zero" },
					{ t = 0.05, pose = "BlockRecoil" },
					{ t = 0.12, pose = "@zero", Easing = "QuadInOut" },
				},
			},
			-- T-186 part C (set_block.md §6.2 row 6): played instead of the recoil on a soft block, the audit's 0.05 in /
			-- 0.15 out. A-230: the guard is a rate (720 deg/s): 25 deg of wrist in 0.05 s Linear = 500 deg/s, so the audit's
			-- 0.05 is back (was 0.08 for 12 deg a 30 fps frame). The in-key stays Linear: QuadInOut's peak is ~1000 deg/s.
			BlockSoft = {
				Duration = 0.2,
				Easing = "QuadInOut",
				Additive = true,
				Keys = {
					{ t = 0, pose = "@zero" },
					{ t = 0.05, pose = "BlockSoft", Easing = "Linear" },
					{ t = 0.2, pose = "@zero" },
				},
			},
			-- T-212 part C (stance_movement §3): additive on Ready / Stance, fired on the opponent's spike or serve contact
			-- (SplitStepCue; BodyAnimator wiring is part A). 0.12 -> 0.20 s (tennis returners: ~0.14 s in the air, landing
			-- 0.10-0.20 s after the server's impact): up 0.04 -> 0.07, down 0.08 -> 0.13.
			-- T-186 §6 (ANIM_DEFENSE_ATHLETIC §6 / §7 "-> Recharge"): the entry into the Recharge hold, replacing the plain
			-- 0.12 s blend: the body drops onto the hands 0.06 below the hold (RechargeDrop at 0.13, about the old blend time) and
			-- settles back up by 0.2 s (both segments Linear: <= 720 deg/s). Pure data; BodyAnimator plays it on the Recharge edge in part A.
			RechargeDrop = {
				Duration = 0.2,
				Easing = "QuadOut",
				FootPlant = true,
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.13, pose = "RechargeDrop", Easing = "Linear" }, -- <= 720 deg/s from Idle (QuadOut front-loaded the hip to 27.7 deg a 30 fps frame; at 0.12 the elbow read 24.5)
					{ t = 0.2, pose = "@hold", Easing = "Linear" }, -- the elbows unbend 41 deg in 0.07 s: QuadInOut peaked at 15.7 deg a 60 fps frame, Linear 9.8
				},
			},
			SplitStep = {
				Duration = 0.2,
				Easing = "QuadInOut",
				Additive = true,
				Keys = {
					{ t = 0, pose = "@zero" },
					{ t = 0.07, pose = "SplitUp" },
					{ t = 0.13, pose = "SplitDown" },
					{ t = 0.2, pose = "@zero" },
				},
			},
			-- T-212 part A (audit §3: "keep the press cue only as the drop (no hop)"): our own bump press (entering
			-- Stance) drops the weight only; the hop + drop (SplitStep) plays on the opponent's Spike / Serve contact
			-- (shared/SplitStepCue). Down by 0.08, back by 0.20.
			SplitDrop = {
				Duration = 0.2,
				Easing = "QuadInOut",
				Additive = true,
				Keys = {
					{ t = 0, pose = "@zero" },
					{ t = 0.08, pose = "SplitDown" },
					{ t = 0.2, pose = "@zero" },
				},
			},
			Spike = {
				-- T-071: contact 0.10 -> scrunch peak 0.25, held to 0.35 -> unfolded (SpikeFollow) by 0.50 -> the airborne hold
				-- at 0.60 (was 0.5 with SpikeFollow at 0.30). A touchdown starts the Landing one-shot over this as before.
				-- T-078 human (SPIKED clip): tucked 2 frames after contact (0.25 -> 0.17 = contact + 0.07), held to contact + 0.27
				-- (0.35 -> 0.37); SpikeFollow 0.50 and @hold 0.60 unchanged.
				Duration = 0.6,
				Easing = "QuadOut", -- fast start on every segment: the legs fling into the tuck right after contact
				Cocking = true,
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.1, pose = "SpikeAction" },
					{ t = 0.17, pose = "SpikeScrunch" },
					-- R-228: Linear out of the tuck (QuadOut's start is 2x the mean rate): the legs <= Anim.SpikeUnfoldRate
					{ t = 0.37, pose = "SpikeTuckHold", Easing = "Linear" },
					{ t = 0.5, pose = "SpikeFollow", Easing = "Linear" },
					-- A-246: Linear into the flight hold too (QuadOut's start drew the arms' settle at 1400-1700 deg/s)
					{ t = 0.6, pose = "@hold", Easing = "Linear" },
				},
				-- T-071 dial: the SpikeScrunch key is SpikeAction + (SpikeScrunch - SpikeAction) x Tune "Anim.SpikeScrunch".
				-- T-078: the tuck hold's end key scales the same way (dial 0 drops both).
				Exaggerate = {
					SpikeScrunch = { from = "SpikeAction", tune = "Anim.SpikeScrunch" },
					SpikeTuckHold = { from = "SpikeAction", tune = "Anim.SpikeScrunch" },
				},
				-- R-034: in the air, the keys after the Contact key are fitted so the Unfold key lands before touchdown.
				-- R-228: Tuck / Hold name the tuck peak and the hold's end for PoseMath.paceUnfold.
				-- A-246: After / Settle: the settle SpikeFollow -> "@hold" (the flight hold, one of Settle's poses) is paced too:
				-- the @hold key moves later when its turn needs more than the authored 0.1 s.
				FitToAir = {
					Contact = "SpikeAction",
					Unfold = "SpikeFollow",
					Tuck = "SpikeScrunch",
					Hold = "SpikeTuckHold",
					After = "@hold",
					Settle = { "FlightRise", "Airborne", "FlightFall" },
				},
				-- §9: pelvis + non-hitting arm at 0, trunk +0.022 (T-058: the pelvis' yaw speed peaks 0.02+ s before the trunk's), shoulder +0.03,
				-- elbow +0.06, wrist +0.09. T-071 whip: ankles +0.04 behind the hips. T-076: legs first - the knees and hips
				-- open from release (no delay) and reach contact at 0.06 (Ends), before the pelvis (0.10).
				Delays = {
					Waist = 0.022,
					RightShoulder = 0.03,
					RightElbow = 0.06,
					RightWrist = 0.09,
					Ankles = 0.04,
				},
				-- T-046: §10.5 action windows R shoulder 0.03-0.12, R elbow 0.06-0.12, R wrist 0.09-0.14. T-058: the trunk
				-- still reaches the contact key at 0.10 (Root / Waist window 0-0.10). T-071: ankles 0.14. T-076: hips and knees
				-- 0.06 (were knees 0.12): the legs swing down straight before the pelvis / arm.
				Ends = {
					Waist = 0.1,
					RightShoulder = 0.12,
					RightElbow = 0.12,
					RightWrist = 0.14,
					Hips = 0.06,
					Knees = 0.06,
					Ankles = 0.14,
				},
				-- R-018: the hitting shoulder rotates along the shortest arc (slerp), also in the SpikeCharge cocking blend;
				-- the straight Euler path dropped the elbow below the shoulder mid-whip.
				Slerp = { RightShoulder = true },
				-- T-077: the hitting arm travels x (Tune) faster, same start (PoseMath.jointTimeFast): joint -> speed dial.
				FastJoints = {
					RightShoulder = "Anim.SpikeArmSpeed",
					RightElbow = "Anim.SpikeArmSpeed",
					RightWrist = "Anim.SpikeArmSpeed",
				},
				-- T-078 human: SPIKED whip, delays scale too (T-077 kept them): a fast joint's delay is delay / speed, and a
				-- distal joint whose end ties (or comes before) the one above it in the chain waits for the next frame.
				FastJointsScaleDelays = true,
				-- A-246 (Q-191): the arm's x speed clock stops at the tuck key: after SpikeScrunch the fast joints run on the
				-- shot's own clock, so their unfold out of the tuck hold is paced with the body (PoseMath.paceUnfold).
				FastUntil = "SpikeScrunch",
			},
			-- T-211 part C (attack_serve.md F2): the contact key 0.20 -> 0.10 (the ball has left by <= 0.1 s, the hand
			-- trailed it), the push key at 0.18, Duration 0.4 -> 0.35; Cocking + the shoulder slerp as the spike (the first
			-- frame popped 15 deg). No elbow-lead key: on a tip the hand leads ([VC-T]).
			Feint = {
				Duration = 0.35,
				Easing = "QuadOut",
				Cocking = true,
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.1, pose = "Feint" },
					{ t = 0.18, pose = "FeintPush" },
					{ t = 0.35, pose = "@hold" },
				},
				Delays = { RightWrist = 0.05 },
				-- T-046 pass 2: the wrist lands at contact, not after (T-211: 0.20 -> 0.10). T-211: the neck and legs keep
				-- their old 0.2 s swing (from the cock's Neck yaw 63 / right knee -107 a 0.1 s key steps 19 / 27 deg a frame).
				Ends = { RightWrist = 0.1, Neck = 0.2, Hips = 0.2, Knees = 0.2 },
				Slerp = { RightShoulder = true },
			},
			-- T-070 floater toss (LMB while holding): release at 0.1 (Anim.ServeTossRelease = that key), then the arm follows
			-- the ball up and the hitting arm draws back; held until the hit (the Serve one-shot takes over) or 1.2 s.
			ServeToss = {
				Duration = 1.4,
				Easing = "QuadOut",
				FootPlant = true,
				Cocking = true,
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.1, pose = "ServeTossRelease" },
					{ t = 0.3, pose = "ServeTossUp" },
					{ t = 1.2, pose = "ServeDraw", Easing = "Linear" }, -- T-185 part C: a moving hold at a steady drift (was ServeTossUp, a freeze)
					{ t = 1.4, pose = "@hold" },
				},
				-- the trunk turn starts as the ball leaves the hand. T-211 part C (attack_serve.md V2, [KES2] "get the contact
				-- hand back before serving"): the right arm's draw from 0 (was 0.05) to 0.12 (was 0.3), back as the ball leaves.
				Delays = { Root = 0.1, Waist = 0.1, RightShoulder = 0, RightElbow = 0 },
				Ends = { Root = 0.3, Waist = 0.3, RightShoulder = 0.12, RightElbow = 0.12 },
				Slerp = { RightShoulder = true },
			},
			-- T-070 floater hit (our Serve contact / a remote "Serve" broadcast): §9 chain pelvis 0, trunk, right shoulder,
			-- elbow / wrist, all at the contact key. A-044: the contact key is 0.033 (2 frames at 60 fps, snap-then-settle) so
			-- the hand meets the ball within 2 frames of the hit (was 0.1, 0.08 s after the ball left); ServeFollow (T-211: ServeStop) / @hold
			-- moved by the same -0.067 (follow-through length unchanged) and the chain delays scaled x 1/3 so every joint
			-- still lands on the contact key in the same order. The punch, then the arm held long toward the target (T-211: was a short punch that stopped in front of the chest).
			Serve = {
				Duration = 0.533,
				Easing = "QuadOut",
				FootPlant = true,
				PinFeet = true, -- T-181 part 3
				Cocking = true,
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.033, pose = "ServePunch" },
					-- T-211 part C (V7): the hand stays high and long toward the target 0.10-0.30, then the hold (was
					-- ServeFollow at 0.183, the arm folded to the chest)
					{ t = 0.1, pose = "ServeStop" },
					{ t = 0.3, pose = "ServeStop" },
					{ t = 0.533, pose = "@hold" },
				},
				Delays = { Waist = 0.007, RightShoulder = 0.01, RightElbow = 0.017, RightWrist = 0.017 },
				Ends = { Waist = 0.033, RightShoulder = 0.033, RightElbow = 0.033, RightWrist = 0.033 },
				Slerp = { RightShoulder = true },
			},
			-- T-070 jump-serve toss (RMB while holding): both hands release at 0.08, arms up ~150, then the approach / take-off
			-- and the T-058 spike as for any jump.
			JumpServeToss = {
				Duration = 0.45,
				Easing = "QuadOut",
				FootPlant = true,
				Keys = {
					{ t = 0, pose = "@from" },
					{ t = 0.08, pose = "JumpTossRelease" },
					{ t = 0.2, pose = "JumpTossUp" },
					{ t = 0.45, pose = "@hold" },
				},
			},
		},
		-- T-070: the key (s, before Duration tuning) at which each serve toss one-shot releases the ball. A remote player's
		-- toss one-shot starts this far in, since their toss broadcast arrives when the ball has already left the hand.
		ServeTossRelease = { ServeToss = 0.1, JumpServeToss = 0.08 },
		-- R-139 TUNE, s: a local serve toss one-shot still held (NetServeHold true) this long past its release key was refused
		-- by the server: it ends and blends back to ServeHold. One round trip at 150 ms each way.
		ServeTossRefuseGrace = 0.3,
		-- R-199 TUNE, s: the grace is max(ServeTossRefuseGrace, rtt + this) (PoseMath.tossRefuseGrace), so a high-ping
		-- accepted toss is not cut before its NetServeHold clear arrives.
		ServeTossRefuseMargin = 0.15,
		-- T-070: where the held serve ball is drawn (cosmetic), in the root's space (studs; Back < 0 = in front). On the left palm of the
		-- ServeHold pose (tools/serve_fit: the ball rests on the hand).
		ServeCarry = { Right = -0.79, Up = 0.67, Back = -1.06 },
		-- T-194 Spike + Stillpoint VFX pass 2 (docs/art/vfx/SPIKE_STILLPOINT_VFX.md; every layer's numbers from
		-- docs/art/vfx/pass2/recipe.json, its source of truth). Cosmetic, client only: no sim input reads any of it. The
		-- pure rules are in shared/FxMath (timings, per-viewer sizes, the aligned-viewer ZOffset, quality / setting gates,
		-- the particle budget); the pooled emitters come in T-194's next parts.
		Fx = {
			-- T-194: uploaded Image asset ids ("rbxassetid://..."; "" = not uploaded: the views keep today's puff). Uploaded
			-- 2026-12-05 (part 4) as Image by the universe owner; sha256 of each file in STATUS-A.
			Textures = {
				ImpactBurst = "rbxassetid://92833641345997", -- pass2/impact_burst_4x4.png (Grid4x4)
				ShockRing = "rbxassetid://94097090479603", -- pass2/shock_ring_4x4.png (Grid4x4)
				StillpointLines = "rbxassetid://123083788277367", -- pass2/stillpoint_lines_4x4.png (Grid4x4)
				CoreFlash = "rbxassetid://122477505128980", -- pass2/core_flash.png
				SparkStreak = "rbxassetid://103169340192981", -- pass2/spark_streak.png
				RunSmear = "rbxassetid://93787865984192", -- run_smear_2x2_v3.png (T-170 replaces the old sheet)
				-- T-250 pass 3 sheets ("" = not uploaded: FxMath.textureKey draws the pass-2 sheet named in
				-- TextureFallback with the pass-3 curves, so a spike is never blank)
				-- Uploaded 2026-12-08 by lane A (4c123a2, STATUS-A T-256 part A item 1); ShockThin was still in moderation
				-- ("Reviewing") at read-back: if it is rejected, set it back to "" (the pass-2 ring plays meanwhile)
				ImpactNeedle = "rbxassetid://128515099519472", -- pass3/impact_needle_4x4.png (Grid4x4)
				ShockThin = "rbxassetid://97569373137612", -- pass3/shock_thin_4x4.png (Grid4x4)
				Puff = "rbxassetid://118840307083805", -- pass3/puff_2x2.png (Grid2x2; T-251 slice 2's puffs / dust)
				-- T-256 part C item 3: the pass-5 painted sheets (docs/art/vfx/pass5/README.md). One line each: a
				-- re-painted sheet changes only its id ("" = the touch draws the layer's own sheet, FxMath.touchSheet).
				-- Which touch draws which: Sheets.Touch below. T-258 part C slice 1: the v2 sheets (*_v2.png, the three
				-- reviews' conversion fixes), uploaded 2026-12-08 by lane A (d0424d2, STATUS-A T-258 part A: Active +
				-- Approved, read-back matches, PreloadAsync Success x9); the v1 ids (e37bbd9) stay valid in STATUS-A.
				SpikeStar13 = "rbxassetid://117998474222616", -- pass5/spike_star_aimed_13_net_4x4_v2.png
				SpikeStar12 = "rbxassetid://94185412313594", -- pass5/spike_star_aimed_12_net_4x4_v2.png
				-- T-258 part C slice 2: the human's re-paints (A 9dc8ed7, STATUS-A "T-258 part A re-paints": Active +
				-- Approved, read-back matches, PreloadAsync Success x5) replace the same-stem v2 ids (v2: band
				-- 88388868236358, glints 117815909845860, ink 139235495218666, trail 90372193801039); ReceiveSwirl is new
				BlockBand = "rbxassetid://91268942405481", -- pass5/block_band_net_2x2_v3.png (laid out 1, 3, 2, 4: OneShot)
				ThumpRing = "rbxassetid://121410017822738", -- pass5/thump_ring_net_2x2_v2.png
				DiveDust = "rbxassetid://137247563748247", -- pass5/dive_dust_net_4x4_v2.png
				ServePop = "rbxassetid://98194073424408", -- pass5/serve_pop_net_2x2_v2.png
				SetGlints = "rbxassetid://96612830487160", -- pass5/set_glints_net_2x2_v3.png
				InkFlecks = "rbxassetid://115084560047562", -- pass5/ink_flecks_net_2x2_v3.png (own spike perfect / public stuff)
				BallTrail = "rbxassetid://133813451287636", -- pass5/ball_trail_net_strip_v3.png (1024 x 256, the spike trail)
				ReceiveSwirl = "rbxassetid://111344159668345", -- pass5/receive_swirl_net_4x4_v2.png (the receive ring)
			},
			-- T-256 part C item 3: the pass-5 sheets per touch. Layout = each sheet's flipbook ("Grid4x4" | "Grid2x2" |
			-- "None"), Mode ("OneShot" | "Random") and, where the drawing has a fixed direction, Rotation ({ min, max }
			-- deg, replacing the layer's). Touch[row table][row name][layer name] = the Textures key that layer draws on
			-- that touch (every viewer: a sheet tells nothing the burst doesn't); a layer not named, or a sheet not
			-- uploaded, draws the layer's own sheet. A touch drawing a pass-5 sheet drops its shape's squash (the
			-- painted band is the band). Trail = the spike / jump serve trail's Texture (TrailMode a Enum.TextureMode).
			-- T-258 part C: Mode "Random" = one static cell per particle (FlipbookStartRandom, FlipbookFramerate 0);
			-- OwnCore = the painted star carries its own white core and halo, so its touch drops the ImpactCore quad.
			-- Look[row table][layer name] (pass5/motion_v2.json) = the layer fields that touch replaces (FxMath.touchLook;
			-- Remote = replaced again for every other viewer).
			Sheets = {
				Layout = {
					-- T-270: N13 draws the white-hot core over star 13 (was OwnCore true, T-258 slice 1)
					SpikeStar13 = { Flipbook = "Grid4x4", Mode = "OneShot", OwnCore = false }, -- aimed: +x = ball out (the burst's VOut)
					SpikeStar12 = { Flipbook = "Grid4x4", Mode = "OneShot", OwnCore = true },
					-- T-258 item 6: v2 is laid out in play order (painting cells 1, 3, 2, 4): OneShot (was Random)
					BlockBand = { Flipbook = "Grid2x2", Mode = "OneShot", Rotation = { 0, 0 } }, -- along the net
					ThumpRing = { Flipbook = "Grid2x2", Mode = "OneShot" }, -- one drawing x 4
					DiveDust = { Flipbook = "Grid4x4", Mode = "OneShot" },
					ServePop = { Flipbook = "Grid2x2", Mode = "OneShot" },
					SetGlints = { Flipbook = "Grid2x2", Mode = "Random" },
					-- T-258 part C slice 2: the painted 16-frame swirl (item 4) and the ink v3 (four different splats, item 3)
					ReceiveSwirl = { Flipbook = "Grid4x4", Mode = "OneShot" },
					InkFlecks = { Flipbook = "Grid2x2", Mode = "Random" },
				},
				Touch = {
					Spike = {
						-- T-258 item 3; T-270: every viewer (a Same row); A-279: the flecks draw the same sheet (budget unchanged)
						perfect = { ImpactBurst = "SpikeStar13", Ink = "InkFlecks", InkFleck = "InkFlecks" },
						good = { ImpactBurst = "SpikeStar13" },
						late = { ImpactBurst = "SpikeStar13" },
					},
					-- the stuff: the fuller star 12 + the band in the net plane (its NetRing); the soft block: the band
					Block = {
						stuff = { ImpactBurst = "SpikeStar12", ShockRing = "BlockBand", Ink = "InkFlecks" }, -- T-258 item 3: public ink
						soft = { ShockRing = "BlockBand" },
					},
					Serve = {
						perfect = { ImpactBurst = "SpikeStar12" },
						good = { ImpactBurst = "SpikeStar12" },
						late = { ImpactBurst = "SpikeStar12" },
						float = { ImpactBurst = "ServePop" },
					},
					Set = { perfect = { Glint = "SetGlints" } },
					-- T-258 item 4: the receive draws the painted swirl (was the thump ring, which stays the dive's)
					Receive = {
						perfect = { ShockRing = "ReceiveSwirl" },
						good = { ShockRing = "ReceiveSwirl" },
						late = { ShockRing = "ReceiveSwirl" },
					},
					Dive = {
						hard = { ShockRing = "ThumpRing", Dust = "DiveDust" },
						soft = { ShockRing = "ThumpRing", Dust = "DiveDust" },
					},
				},
				Trail = "BallTrail",
				TrailMode = "Stretch", -- TUNE in Studio (which way the strip runs: README "still to do")
				Look = {
					-- T-258 item 2 (R1, motion_v2 spike_perfect / spike_remote): the own-view star never covers the ball:
					-- one ball width (1.9 studs) back along -v_out, ZOffset -2.5 (no aligned -8: the ball stays in front),
					-- Rotation v_out - 8 deg +- 6 (the art is aimed +6 ccw: 2..14 clockwise), grows 4.8 -> 5.5 -> 6.0;
					-- the sparks fan 18-40 deg off the ball's line from the same point. Others: 1.0 back, ZOffset -2.
					-- T-270 part C slice 2 (spike_v2/handoff/spec.md layers 1 / 3 / 13, the human's N13; replaces T-258's
					-- v2 star 1.9 back): every viewer the same (no Remote). ImpactCore = the white-hot core f0-f3, 2.76
					-- studs, ZOffset 0.3 for every camera (Aligned false: the ball is "dont_care"). ImpactBurst = star 13
					-- x2, 2.7 studs AHEAD along v_out (BackOut with a negative Offset; centred on the contact it covered
					-- 35-42 % of the own screen), v_out's screen angle +-14 counter-clockwise, Radial: a random 0..360
					-- when the hit comes at / away from the camera (FxMath.burstRotation, Fx.HeadOnAcross). Ink = 7 (A-279; + 9 InkFleck)
					-- dark tongues thrown BACK against the ball (Back: emitted along -v_out, a 0..60 deg cone), each
					-- turned to -v_out's screen angle +-60 and spinning +-90 deg/s, radial head-on.
					Spike = {
						ImpactCore = {
							Aligned = false,
							Lifetime = 0.05,
							Size = { { 0, 2.76 }, { 1, 2.76 } },
							Color = { { 0, 255, 255, 255 }, { 1, 255, 224, 244 } },
							ZOffset = 0.3,
							LightEmission = 1,
						},
						ImpactBurst = {
							Offset = -2.7, -- BackOut: negative = ahead of the contact along v_out
							ZOffset = 0.2,
							Aligned = false,
							Count = 2,
							Lifetime = 0.22,
							Rotation = { -14, 14 },
							Radial = true,
							Orientation = "FacingCamera",
							Size = { { 0, 8.62 }, { 0.15, 10.35 }, { 1, 12.65 } },
							Color = {
								{ 0, 255, 255, 255 },
								{ 0.11, 255, 60, 175 },
								{ 0.6, 155, 77, 255 },
								{ 1, 80, 36, 150 },
							},
							Transparency = { { 0, 0 }, { 0.55, 0 }, { 0.82, 0.45 }, { 1, 1 } },
							LightEmission = 0.15,
						},
						Sparks = {
							Offset = 1.9,
							ZOffset = -2.5,
							Aligned = false,
							SpreadDeg = { 18, 40 },
							Speed = { 32, 64 },
							Drag = 10,
							LifetimeRange = { 0.12, 0.22 },
							Size = { { 0, 0.9 }, { 1, 0.3 } },
							Squash = { { 0, 1 }, { 1, 1 } },
							LightEmission = 0,
						}, -- T-270: no Remote (was Offset 1.0 / ZOffset -2 for others); N13's sparks: slice 3
						Ink = {
							Offset = 0,
							Back = true,
							SpreadDeg = { 0, 60 },
							Speed = { 9, 16 },
							Drag = 4,
							Lifetime = 0.36, -- A-281: N13.luau's tongues 0.26-0.36 (was the merged row's 0.24-0.4)
							LifetimeRange = { 0.26, 0.36 },
							Rotation = { -60, 60 },
							AxisSign = -1,
							Radial = true,
							RotSpeed = { -90, 90 },
							Size = { { 0, 4.02 }, { 0.15, 6.9 }, { 1, 2.88 } },
							Color = { { 0, 31, 11, 24 }, { 1, 31, 11, 24 } },
							Transparency = { { 0, 0 }, { 0.45, 0.1 }, { 1, 1 } },
							ZOffset = -0.8,
							LightEmission = 0,
						},
						-- A-281: N13.luau section 7's `flecks` emitter exactly (A-279's third-size guess replaced): thrown BACK
						-- along -v_out in a 0..100 deg cone at 14-26 x 1.15 studs/s, falling at 16 studs/s^2, 1.8 -> 0.6 x 1.15
						-- studs, a random world spin 0..360 (no v_out screen frame, no head-on radial, no RotSpeed)
						InkFleck = {
							Offset = 0,
							Back = true,
							SpreadDeg = { 0, 100 },
							Speed = { 16.1, 29.9 },
							Drag = 4,
							Acceleration = { 0, -16, 0 },
							Lifetime = 0.4,
							LifetimeRange = { 0.24, 0.4 },
							Rotation = { 0, 360 },
							RotationFrame = "World",
							Radial = false,
							RotSpeed = { 0, 0 },
							Size = { { 0, 2.07 }, { 1, 0.69 } },
							Color = { { 0, 31, 11, 24 }, { 1, 31, 11, 24 } },
							Transparency = { { 0, 0.05 }, { 0.7, 0.2 }, { 1, 1 } },
							ZOffset = -0.4,
							LightEmission = 0,
						},
					},
					-- T-258 item 6 (motion_v2 dive): the dive dust lives 0.3 s, upright on screen
					Dive = {
						Dust = { Lifetime = 0.3, Orientation = "FacingCameraWorldUp" },
					},
					-- T-258 item 4 (motion_v2 receive / receive_remote): the painted swirl flat in the platform plane (across
					-- v_out), 0.2 stud back, drifting out at 5 studs/s (Drag 8). One fixed Rotation per emit: the quad never
					-- spins (the arcs spiral inside the flipbook); 90 turns the art's heavy side toward the outgoing ball in
					-- VelocityPerpendicular's in-plane frame (motion_v2 "rotation") [TUNE in Studio: lane A's strip]. Receive
					-- orange, never white (none of these is a spike palette colour, so FeedbackMath.impactColors keeps them);
					-- the art erodes itself, so alpha only at the end. Others: the row's Remote (x0.6, 0.22 s) and alpha x0.6.
					Receive = {
						ShockRing = {
							Offset = 0.2,
							ZOffset = -0.5,
							Aligned = false,
							Speed = { 5, 5 },
							Drag = 8,
							Rotation = { 90, 90 },
							Size = { { 0, 1.6 }, { 0.3, 2.2 }, { 1, 2.4 } },
							Color = { { 0, 255, 179, 107 }, { 0.3, 255, 154, 60 }, { 1, 210, 69, 42 } },
							Transparency = { { 0, 0 }, { 0.6, 0 }, { 1, 0.6 } },
						},
					},
					-- T-258 item 5: the jump take-off swirl (Fx.Takeoff): the v2 ring flat on the floor under the feet, 1.0 -> 1.6
					-- studs in absolute studs (not Scaled / Comp / Fades), the whole ring spinning at RotSpeed 90-150 deg/s
					-- (the human: the whole-ring spin "would be better for a jumping animation"), a neutral dust tint (the dive
					-- dust's: never a palette colour, so it is never recoloured), 0.25 s. Others: x0.6 (0.6 -> 0.96 studs).
					Takeoff = {
						FloorRing = {
							Offset = 0.05,
							Lifetime = 0.25,
							Fades = false,
							Scaled = false,
							RotSpeed = { 90, 150 },
							Rotation = { 0, 360 },
							Size = { { 0, 1.0 }, { 1, 1.6 } },
							Color = { { 0, 214, 198, 168 }, { 1, 176, 160, 132 } },
							Transparency = { { 0, 0.2 }, { 0.6, 0.4 }, { 1, 1 } },
							Remote = { Size = { { 0, 0.6 }, { 1, 0.96 } } },
						},
					},
					-- T-258 item 3 (motion_v2 stuff_block "ink"): the stuff's public ink, 0.6 back, block blue #1E6BFF
					Block = {
						Ink = {
							Offset = 0.6,
							ZOffset = -1.5,
							Speed = { 4, 8 },
							SpreadDeg = { 10, 40 },
							Size = { { 0, 1.3 }, { 1, 0.8 } },
							Color = { { 0, 30, 107, 255 }, { 1, 30, 107, 255 } },
						},
					},
				},
			},
			-- T-250: a pass-3 sheet not uploaded yet plays this uploaded pass-2 sheet (FxMath.textureKey)
			TextureFallback = { ImpactNeedle = "ImpactBurst", ShockThin = "ShockRing", Puff = "CoreFlash" }, -- T-251 slice 2: Puff
			-- T-250: ParticleEmitter.Rotation's screen sense: +1 = counter-clockwise, -1 = clockwise (FxMath.burstRotation
			-- turns the counter-clockwise screen angle of v_out into Rotation with this). Lane A verifies in Studio: frame 1's
			-- long needle (+x of the cell) must lie along the ball's screen direction; flip it here if it points the mirror way.
			-- A-270: measured T-265 A 6d71294e: probe at 0 / +-90 / 180, positive = counter-clockwise on screen (was -1).
			RotationSense = 1,
			-- T-270 (N13 rule 2.11, the prototype's HEADON): a Radial layer goes random 0..360 when v_out lies less than
			-- this much across the screen (|(d . right, d . up)|, d = v_out's unit: 1 side-on, 0 straight at / away from
			-- the camera), where an aimed sprite has no direction (FxMath.screenAcross / burstRotation).
			HeadOnAcross = 0.35,
			-- T-194 per-viewer distance compensation: sizes x clamp(|camera - effect| / Ref, 1, Max) (FxMath.distanceComp)
			DistanceComp = { Ref = 12, Max = 1.4 }, -- T-250 pass 3 TUNE (was 2.0, T-194; the human: "a little too big")
			-- T-194: a viewer whose camera looks within AlignedAngle of the ball's outgoing direction (own shoulder camera,
			-- teammates behind, overhead) gets the layers' aligned variant: ZOffset AlignedZOffset + the faster fade.
			AlignedAngle = 65, -- T-194 TUNE, degrees
			AlignedZOffset = -8, -- T-194 TUNE (try -3 if a blocker / the net hides it, Studio check (b))
			LowQuality = 3, -- T-194: at UserGameSettings.SavedQualityLevel <= this only the LowQuality layers play (core + burst)
			-- T-258 part C item 7 (pass5/README.md "Budget"): at SavedQualityLevel <= Quality a touch draws at most Max flipbook
			-- sheets; over it, the ink goes first (the stuff block's star 12 + band + ink -> 2). SpikeFxModel.sheetBudget.
			SheetBudget = { Max = 2, Quality = 5 }, -- T-258 TUNE (Quality: the low-end phone's level)
			-- T-258 part C slice 3 (item 5): the jump take-off swirl, at the feet on every take-off edge (BodyAnimator's
			-- startTakeoff, own + others), drawn as Layer (the recipe's flat floor ring) through Sheets.Look.Takeoff on its
			-- own Pool of rigs (SpikeFxModel.takeoffView), so a jump never takes a touch's impact rig.
			-- Sheet = the v2 ring it draws once uploaded (a Sheets.Layout key; else the layer's own sheet).
			Takeoff = { Layer = "FloorRing", Sheet = "ThumpRing", Pool = 6 }, -- T-258 (Pool: 6 players in the air at once)
			AutoQuality = 10, -- T-194 part 2: the quality used when SavedQualityLevel is Automatic (0): the full recipe (budget <= 15)
			Spike = {
				BurstScale = 1, -- T-194 TUNE (0.8-1.3): every impact layer's size x this (the wind-up keeps its own)
				Life = 0.22, -- T-250 pass 3 TUNE, s (was 0.3, T-194): the burst's lifetime; the other Fades layers scale with it
				ChargeWriteRate = 10, -- T-194, Hz: the own client rewrites the wind-up size from the charge at most this often
				MaxAlive = 15, -- T-194 budget: particles alive per spike at any moment (pooled, :Emit only)
				Pool = 3, -- T-194 part 2: impact rigs made in Init (a 4th overlapping spike takes the oldest rig's place)
				WindupPool = 12, -- T-194 part 2: wind-up rigs made in Init (one per charging hitter; more charging at once = no wind-up)
				-- T-196 (human pick spike-impact-scale, 7:10 AM PST Dec 5): every impact layer's size x lerp(Min, Max, the
				-- contact charge), for every viewer (after contact: the ball speed already shows the power, R5). The charge is
				-- read back from the spike's launch speed (FxMath.contactCharge); the wind-up keeps its own rule.
				ChargeScale = { Min = 0.8, Max = 1.15 }, -- T-196 TUNE
			},
			Stillpoint = {
				GrayTween = 0.15, -- T-194 TUNE, s: the freeze grade tweens in (and back out on the release) over this (was a snap)
				RippleScale = 1, -- T-194 TUNE: sp_ripple / sp_floor sizes x this (9.5 / 14 studs at 1)
				PickLife = 0.25, -- T-194 TUNE, s: the small ice floor ripple on the picked cell
				PickSize = 6, -- T-194 TUNE, studs: that ripple's final size
				-- T-196 (human pick stillpoint-release-burst): when the ball leaves the freeze toward the picked cell, the
				-- spike's burst + shock ring play at the ball, sizes x this (spike colours, the pooled SpikeFx rigs)
				ReleaseBurstScale = 0.6, -- T-196 TUNE
			},
			-- R-253 (flash safety): a ball-riding ribbon (the spike trail; T-270's beam ribbon) fades by the camera's distance to
			-- its nearest drawn segment (FxMath.trailNearFade): hidden within Near studs, full past Near + Span (N13.luau's
			-- head-glow numbers); the faded transparency is rebuilt only when the factor moves by more than Step.
			NearFade = { Near = 3, Span = 6, Step = 0.02 }, -- R-253 TUNE (Near, Span)
			-- T-271 (FxKit = docs/art/vfx/fxkit/FxKit.luau byte for byte, A-283; the game's opts: src/client/Fx/FxKitHost):
			-- Studio test use only. true (or, in Studio, Workspace attribute NetFxDeterministic = true) collapses every
			-- random range of an FxKit play to its midpoint (README §3: kit.rand / kit.range / kit.spread, emitter Lifetime /
			-- Speed / Rotation / RotSpeed / FlipbookFramerate, SpreadAngle 0, FlipbookStartRandom off, envelopes 0) and sets
			-- Workspace NetFxDeterministicAck = true, so the skill's parity diff knows the game honours it. Never true in a build.
			Deterministic = false,
			Kit = {
				MaxLife = 3, -- T-271, s: the latest e FxStage `step` / `snapshot` may pin (a Look ends at its own N.Done)
				Prewarm = 2, -- T-271 item 2: Looks/Spike sets built at Init (README §5: two overlapping spikes make nothing)
				-- A-283: a Look's texture key (`Tex = "star"` in its N) -> uploaded content id; "" or missing = not
				-- uploaded (the kit skips that layer and lists it in the snapshot's missingTextures). T-271 item 2: the
				-- keys of Looks/Spike (README §5), each the sheet the handoff's spec.md names for that layer.
				Textures = {
					star = "rbxassetid://117998474222616", -- the aimed star = Textures.SpikeStar13 (spec.md layer 3)
					ink = "rbxassetid://115084560047562", -- ink tongues + flecks = Textures.InkFlecks (spec.md layer 13)
					beamstrip2 = "rbxassetid://83157539761817", -- Ribbon v2 P2 body, spike_beam_strip (STATUS-A T-270)
					stroke = "rbxassetid://81568498982668", -- the sweep strokes, receive_stroke (T-267, STATUS-A)
					-- the 6 library-derived sheets: "" until lane A uploads them (the human approves the folder; T-270)
					backstar = "", -- impact_stars_net_2x2 (BackStar)
					streaks = "", -- wind_streaks_up_net_2x2 (CoolStreaks)
					rings = "", -- shock_rings_net_2x2 (ThornRing)
					floor = "", -- shockwave_net_4x4 (FloorRing)
					dots = "", -- dots_net_2x2 (Droplets, GlowPuffs, Glints)
					sparks = "", -- spark_streaks_net_4x4 (Sparks)
				},
			},
			-- T-271: each Look's numbers (src/client/Fx/Looks/<Name>.luau reads Config.Anim.Fx.Looks.<Name>, assigned
			-- to Look.N at Init by SpikeFx). The Look file and this block come from the skill's export (docs/art/vfx/fxkit/),
			-- verbatim: tests/FxKitSpike.spec checks sha256(canonical(Spike)) = the README's N sha256. Change a look in
			-- look-dev and copy the new handoff; never hand-edit a value here (it would break the 1:1 row).
			Looks = {
				-- T-271 item 2: docs/art/vfx/fxkit/looks/Spike.luau's N block (N:BEGIN .. N:END), verbatim
				Spike = {
					Seed = 7, -- N13:677
					Done = 0.95, -- N13:1286 s: the play ends, every instance returns to the pool
					Scale = 1.15, -- N13:655 x every size marked "x Scale"
					RotSign = 1, -- N13:829 +1: Rotation is counter-clockwise on screen
					HeadOn = 0.35, -- N13:869 below this share of d across the screen, aimed sprites go radial
					Fwd = 1.8, -- N13:872 the burst blooms forward along the path, off the hitter's lens
					AxisGuard = 0.1, -- N13:855, 1098 a cross product shorter than this picks the other reference axis
					Palette = { -- N13:701-708
						White = { 255, 255, 255 },
						Pale = { 255, 224, 244 },
						Pink = { 255, 95, 200 },
						Hot = { 255, 60, 175 },
						Violet = { 155, 77, 255 },
						Deep = { 80, 36, 150 },
						Ink = { 31, 11, 24 },
						Cool = { 150, 205, 255 },
					},
					Ramp = { -- N13:709
						{ At = 0, Color = "White" },
						{ At = 0.08, Color = "Pale" },
						{ At = 0.25, Color = "Pink" },
						{ At = 0.7, Color = "Violet" },
						{ At = 1, Color = "Deep" },
					},
					Curves = {
						OutPow = 3, -- N13:686 the out-cubic
						LifeKeys = 7, -- N13:723-724 lifeColors: keypoints 0..7
						BodyWhite = 0.025, -- N13:732 s a body stays white
						BodyK1 = { 0.02, 0.3 }, -- N13:732
						BodyViolet = { 0.6, 0.5 }, -- N13:736 min(0.6, k1 + 0.5)
						ColSteps = 40, -- N13:740-746 the colour table's steps
						AlphaSteps = 20, -- N13:749-756 the alpha tables' steps
						Round = 0.5, -- N13:746, 756 round to the nearest step
						Tip = { 0.65, 0.85 }, -- N13:751 TIP: at 0.65 the alpha is x 0.85
						Mid = { 0.2, 0.8 }, -- N13:753 MID: clear at both ends, full between
					},
					Beam = { MinWidth = 0.002, MinLength = 0.01, MinRadius = 0.01, MinArc = 0.01 }, -- N13:788, 801, 816
					Star = { -- N13:875-894
						Tex = "star",
						Life = 0.22,
						At = 1.5, -- x Fwd studs along d
						Size = { { 0, 7.5 }, { 0.15, 9 }, { 1, 11 } }, -- x Scale
						Transparency = { { 0, 0 }, { 0.55, 0 }, { 0.82, 0.45 }, { 1, 1 } },
						LightEmission = 0.15,
						Brightness = 1,
						ZOffset = 0.2,
						RotHeadOn = { 0, 360 },
						RotSpread = 14,
						Beat = 0,
						Count = 2,
					},
					Back = { -- N13:895-911
						Tex = "backstar",
						At = 3.5,
						Life = 0.2,
						Size = { { 0, 6 }, { 0.25, 12 }, { 1, 13 } },
						Transparency = { { 0, 0.62 }, { 0.35, 0.66 }, { 0.75, 0.92 }, { 1, 1 } },
						LightEmission = 0.1,
						ZOffset = -0.5,
						RotHeadOn = { 0, 360 },
						RotOffset = 25,
						Beat = 0.017,
						Count = 1,
					},
					Spears = { -- N13:912-920 (made), 1336-1354 (every frame)
						Count = 6,
						ConeDeg = { 7, 22 },
						Len = { 10, 18 }, -- x Scale
						Width = { 0.3, 0.5 }, -- x Scale
						Life = { 0.18, 0.3 },
						LightEmission = 0.3,
						ZOffset = 0.1,
						InkLightEmission = 0,
						InkZOffset = -0.1,
						TipBase = 0.9,
						TipSnap = 0.1,
						SnapTime = 0.033,
						TipTravel = 0.6,
						TravelTau = 0.09,
						RootMul = 1.1,
						RootDelay = 0.05,
						RootTau = 0.06,
						RootCap = 0.97,
						WidthPow = 1.2,
						ColorSpan = 0.3,
						Fade = { 0.6, 0.4 },
						HotUntil = 0.034,
						HotBrightness = 2.5,
						Brightness = 1,
						InkTip = 0.95,
						InkWidth = 1.9,
						InkAlpha = 0.5,
					},
					Ribbon = { -- N13:922-973 (made), 1356-1373 (every frame); the block: N13:1-647
						Tex = "beamstrip2",
						Segments = 6,
						Length = 0.3, -- N13:656
						HeadGap = 1.9,
						MaxLag = 0.03,
						LeadTime = 0.045,
						LeadOver = 0.10,
						ErodeTime = 0.12,
						CoolTime = 0.12,
						CoolFloor = 0.35,
						TextureSpeed = 0.6,
						Width = 3.1, -- x Scale
						WidthNoArt = 1.4,
						Profile = { { 0, 0.45 }, { 0.1667, 1 }, { 0.5, 0.7 }, { 1, 0.05 } },
						Fade = { { 0, 0.85 }, { 0.1667, 1 }, { 0.6, 0.75 }, { 1, 0 } },
						ZOffset = 0,
						BeamSegments = 6,
						CoolWidth = 0.6,
						TexturedLayers = 2, -- N13:955, 967, 1365 the first two layers wear the strip
						CoreWidthNoArt = 0.2,
						Layers = {
							{
								Name = "Backing",
								Width = 1.35,
								Alpha = 0.6,
								Color = { { 0, 31, 11, 24 }, { 1, 19, 9, 31 } },
								LightEmission = 0,
								ZOffset = -0.2,
								Hot = false,
							},
							{
								Name = "Body",
								Width = 1,
								Alpha = 1,
								Color = {
									{ 0, 255, 255, 255 },
									{ 0.1, 255, 224, 244 },
									{ 0.35, 255, 95, 200 },
									{ 1, 155, 77, 255 },
								},
								LightEmission = 0.55,
								ZOffset = 0,
								Hot = false,
							},
							{
								Name = "Solid",
								Width = 0.26,
								Alpha = 0.9,
								Color = {
									{ 0, 255, 255, 255 },
									{ 0.08, 255, 224, 244 },
									{ 0.3, 255, 95, 200 },
									{ 1, 155, 77, 255 },
								},
								LightEmission = 0.6,
								ZOffset = 0.05,
								Hot = false,
							},
							{
								Name = "Core",
								Width = 0.07,
								Alpha = 1,
								Color = { { 0, 255, 255, 255 }, { 1, 255, 224, 244 } },
								LightEmission = 1,
								ZOffset = 0.1,
								Hot = true,
							},
						},
						Class = { Width = 1, Alpha = 1 }, -- N13:950 one viewer class: everyone sees the same ribbon
						TileMul = { 1 }, -- N13:964 one tile per segment
						SpeedMul = { 1 }, -- N13:965
						Release = 0.45, -- N13:973
						WriteScale = 1, -- N13:1363
						Eps = 1e-4, -- N13:93
						FrameUp = 0.9, -- N13:350
						TextureLength = 1, -- N13:517 until the first frame writes the tile
						LightInfluence = 0, -- N13:522
						Brightness = 1, -- N13:523
					},
					Head = { -- N13:974-984 (made), 1374-1391 (every frame)
						End = 0.3,
						Size = 2.9, -- x Scale
						FadeFrom = 0.12,
						NearStart = 3, -- studs from the camera: fully faded
						NearSpan = 6, -- full again 6 studs further
						Alpha = 0.6,
						InTime = 0.02,
						PuffFrom = 0.015,
						PuffMinCam = 10, -- no puffs within 10 studs of the camera
						PuffCount = 2,
					},
					Puffs = { -- N13:985-1007
						Tex = "dots",
						Speed = 0,
						Life = { 0.12, 0.22 },
						Size = { { 0, 1.7 }, { 1, 0.3 } }, -- x Scale
						Transparency = { { 0, 0.1 }, { 0.6, 0.35 }, { 1, 1 } },
						LightEmission = 0.5,
						Rot = { 0, 360 },
						ZOffset = 0.1,
					},
					Streaks = { -- N13:1010-1030
						Tex = "streaks",
						PathT = 0.03,
						Life = { 0.16, 0.26 },
						Speed = { 0.45, 0.7 }, -- x the ball's speed
						Spread = { 7, 7 },
						Drag = 6,
						Size = { { 0, 1.3 }, { 1, 0.6 } }, -- x Scale
						Squash = { { 0, 1.6 }, { 1, 1 } },
						Transparency = { { 0, 0.15 }, { 0.5, 0.3 }, { 1, 1 } },
						LightEmission = 0.4,
						ZOffset = 0.05,
						Beat = 0.017,
						Count = 3,
					},
					Thorn = { -- N13:1032-1068 (made), 1411-1432 (the shock cones, every frame)
						Tex = "rings",
						Lines = 12,
						LineJitter = 0.12,
						LineLightEmission = 0.3,
						LineZOffset = 0.02,
						Speed = 2,
						Drag = 10,
						SizeMid = { 0.35, 0.9 }, -- at 0.35 of the life the ring is 0.9 of its end size
						FadeFrom = 0.55,
						LightEmission = 0.2,
						Rot = { 0, 360 },
						RotSpeed = { -60, 60 },
						Count = 1,
						Rings = { -- T s, At x Fwd studs along d, S0 -> S1 studs across (x Scale), Life s, Alpha, ZOffset
							{
								T = 0.017,
								At = 3,
								S0 = 4.8,
								S1 = 11.2,
								Life = 0.26,
								Alpha = 1,
								ZOffset = 0.05,
							},
							{ T = 0.033, At = 5, S0 = 5.6, S1 = 15, Life = 0.3, Alpha = 0.8, ZOffset = 0 },
						},
						ConeEnd = { 0.1, 0.65 }, -- N13:1420 the last 0.1 of the size over the last 0.65 of the life
						ConeRadius = { 0.5, 0.9 }, -- N13:1421
						ConeFade = { 0.5, 0.5 }, -- N13:1422
						ConeColor = { 0.25, 0.7 }, -- N13:1423
						ConeWidth = 0.24, -- x Scale
						ConeWidthPow = 1.2,
						ConeBack = 1.2, -- x Scale studs behind the ring
						ConeFwd = 2.2, -- x Scale studs ahead of it
						ConeInner = 0.4,
						ConeTail = 0.5,
					},
					Floor = { -- N13:1069-1085
						Tex = "floor",
						Back = 2, -- studs behind the contact along d (flat)
						Y = 0.15,
						Life = 0.3,
						Speed = 0.5,
						Size = { { 0, 5 }, { 1, 13 } }, -- x Scale
						Transparency = { { 0, 0 }, { 0.7, 0.1 }, { 1, 1 } },
						LightEmission = 0.1,
						Beat = 0.017,
						Count = 1,
					},
					Crown = { -- N13:1086-1091 (made), 1393-1409 (every frame)
						Count = 16,
						AngleJitter = 0.1,
						Height = { 0.7, 1.2 },
						LightEmission = 0.3,
						ZOffset = 0.02,
						T0 = 0.017,
						Life = 0.3,
						Radius = { 0.5, 5, 8, 0.82 }, -- 0.5 x (5 + 8 x) x Scale x 0.82
						HeightMul = 2.6, -- x Scale
						HeightPow = 1.1,
						Rise = 0.12,
						Lean = 0.35,
						Width = 0.34, -- x Scale
						TipWidth = 0.02,
						Color = { 0.25, 0.7 },
						Fade = { 0.5, 0.5 },
					},
					Sonic = { -- N13:1092-1124 (made), 1434-1468 (every frame)
						Gap = 0.22, -- the share of segments left out
						StartJitter = 0.12,
						EndJitter = { 0.08, 0.3 },
						LightEmission = 0.3,
						ZOffset = 0.05,
						Segments = 6,
						Die = { 0.45, 0.85 },
						Thorns = 9,
						ThornLen = { 0.6, 1.4 }, -- x Scale
						TangentDt = 0.007,
						Rings = { -- T s (also the path time it sits at), R0 -> R1 studs radius (x Scale), Width (x Scale), Life, N
							{ T = 0.033, R0 = 1.8, R1 = 4.6, Width = 0.42, Life = 0.24, N = 10 },
							{ T = 0.067, R0 = 1.4, R1 = 3.6, Width = 0.36, Life = 0.22, N = 9 },
							{ T = 0.1, R0 = 1.1, R1 = 2.8, Width = 0.3, Life = 0.2, N = 8 },
						},
						GrowTau = 0.06,
						WidthPow = 1.4,
						Color = { 0.25, 0.7 },
						Shrink = 0.25,
						TailWidth = 0.4,
						Alpha = 1,
						ThornOut = 0.15,
						ThornGrow = { 0.4, 0.9 },
						ThornRake = 1.6,
						ThornWidth = 0.9,
					},
					Sweep = { -- N13:1126-1155 (made), 1470-1496 (every frame)
						Tex = "stroke",
						LightEmission = 0.25,
						ZOffset = 0.02,
						Segments = 10,
						InkLightEmission = 0,
						InkZOffset = -0.15,
						TextureLength = 1,
						Pitch = 4.2, -- x Scale studs forward per turn
						SpanDeg = 165,
						Grow = 0.06,
						Strokes = { -- T s; centre c + d x (At[1] + At[2] x Fwd) x Scale; R, Width x Scale; Turn deg; Life; Phase rad
							{
								T = 0.017,
								At = { 1.5, 2.5 },
								R = 4.6,
								Width = 3.4,
								TurnDeg = 300,
								Life = 0.3,
								Phase = 0,
							},
							{
								T = 0.05,
								At = { 3, 3 },
								R = 3.6,
								Width = 2.4,
								TurnDeg = -260,
								Life = 0.26,
								Phase = 2.2,
							},
						},
						HeadPow = 2.2,
						SpanFade = { 0.55, 0.45 },
						WidthLoss = 0.6,
						TailWidth = 0.35,
						Color = { 0.25, 0.65 },
						Fade = { 0.6, 0.4 },
						InkRadius = 1.02,
						InkWidth = 1.5,
						InkAlpha = 0.4,
					},
					Drops = { -- N13:1157-1180
						Tex = "dots",
						At = 1.5,
						Life = { 0.22, 0.38 },
						Speed = { 10, 20 }, -- x Scale
						Spread = { 80, 80 },
						Drag = 5,
						Acceleration = { 0, -12, 0 },
						Size = { { 0, 0.9 }, { 1, 0.1 } }, -- the first x Scale, the last as written
						Transparency = { { 0, 0 }, { 0.7, 0.2 }, { 1, 1 } },
						LightEmission = 0.3,
						Beats = { { 0.05, 5 }, { 0.1, 4 } }, -- { s, count }
					},
					Ink = { -- N13:1182-1218
						Tex = "ink",
						Beat = 0,
						Tongues = {
							Life = { 0.26, 0.36 },
							Speed = { 9, 16 }, -- as written (not x Scale)
							Spread = { 60, 60 },
							Drag = 4,
							Size = { { 0, 3.5 }, { 0.15, 6 }, { 1, 2.5 } }, -- x Scale
							Transparency = { { 0, 0 }, { 0.45, 0.1 }, { 1, 1 } },
							RotSpeed = { -90, 90 },
							LightEmission = 0,
							ZOffset = -0.8,
							RotSpread = 60,
							Count = 7,
						},
						Flecks = {
							Life = { 0.24, 0.4 },
							Speed = { 14, 26 }, -- x Scale
							Spread = { 100, 100 },
							Drag = 4,
							Acceleration = { 0, -16, 0 },
							Size = { { 0, 1.8 }, { 1, 0.6 } }, -- x Scale
							Transparency = { { 0, 0.05 }, { 0.7, 0.2 }, { 1, 1 } },
							LightEmission = 0,
							ZOffset = -0.4,
							Rot = { 0, 360 },
							Count = 9,
						},
					},
					Sparks = { -- N13:1220-1241
						Tex = "sparks",
						Life = { 0.2, 0.5 },
						Speed = { 32, 72 }, -- x Scale
						Spread = { 35, 35 },
						Drag = 6,
						Acceleration = { 0, -15, 0 },
						Size = { { 0, 2.2 }, { 1, 0.4 } }, -- the first x Scale, the last as written
						Squash = { { 0, 1.5 }, { 1, 0.5 } },
						Transparency = { { 0, 0 }, { 0.7, 0.1 }, { 1, 1 } },
						ColorLife = { 0.5, 0.5 }, -- lifeColors(life, span)
						LightEmission = 0.5,
						ZOffset = 0.3,
						Beat = 0,
						Count = 10,
					},
					Glints = { -- N13:1242-1268
						Tex = "dots",
						Life = { 0.2, 0.45 },
						Speed = { 30, 70 }, -- x Scale
						Spread = { 35, 35 },
						Drag = 6,
						Acceleration = { 0, -15, 0 },
						Size = { { 0, 0.9 }, { 1, 0.15 } }, -- the first x Scale, the last as written
						Transparency = { { 0, 0 }, { 0.7, 0.15 }, { 1, 1 } },
						ColorLife = { 0.45, 0.5, 0.1 }, -- lifeColors(life, span, start)
						LightEmission = 0.6,
						ZOffset = 0.3,
						Beats = { { 0, 8 }, { 0.017, 4 } },
					},
					Core = { -- N13:1270-1278 (made), 1298-1307 (every frame)
						InitSize = 0.1,
						Time = 0.05,
						Size = 2.4, -- x Scale
						SizeCurve = { 0.55, 0.45 },
						AlphaPow = 0.5,
					},
					Cross = { -- N13:1279-1282 (made), 1309-1334 (every frame)
						Arms = 4,
						HotLightEmission = 1,
						HotZOffset = 0.4,
						InkLightEmission = 0,
						InkZOffset = 0.15,
						AxisMin = 0.35,
						Grow = 0.05,
						Die = { 0.1, 0.1 },
						PulseSpan = { 0.03, 0.07 },
						Pulse = 1.6,
						LenF = { 5, 13 }, -- x Scale
						LenP = { 3, 7 }, -- x Scale
						LenPGrow = 0.035,
						LenPDie = { 0.07, 0.09 },
						Width = 0.42, -- x Scale
						ColorSpan = 0.3,
						BackArm = 0.55,
						SideBack = 0.8,
						Radial = 0.75,
						HotAlpha = 1,
						HotUntil = 0.034,
						HotBrightness = 3,
						Brightness = 1.5,
						InkLen = 0.9,
						InkWidth = 2.4,
						InkAlpha = 0.45,
					},
				},
			},
			Trail = {
				Width = 0.9, -- T-194 TUNE, studs at the ball (-> 0 at the tail); the ball is 1.875
				Life = 0.15, -- T-194 TUNE, s: Trail.Lifetime
				Window = 0.6, -- T-194, s after a spike the trail may show
				MinSpeed = 25, -- T-194 TUNE, studs/s: the drawn ball must be at least this fast (speed-gated)
				LightEmission = 0, -- T-258 item 6: alpha-blended, like the v2 strip (was 0.5, T-194)
				-- T-194: pink -> violet -> clear ({ t, r, g, b, transparency })
				Color = { { 0, 255, 95, 200, 0.2 }, { 0.5, 155, 77, 255, 0.55 }, { 1, 155, 77, 255, 1 } },
				-- T-188 part A slice 2 (case-study §3-4 "power after contact"): a spike whose launch speed shows charge >=
				-- Power (FxMath.contactCharge: public, after contact, R5) draws a heavier trail (Width / Life x these) plus a
				-- crackle: spark streaks off the ball at CrackleRate /s while the trail is on (spike colours, never yellow).
				Heavy = {
					Power = 0.85, -- T-188 part A slice 2 TUNE ("p >= 0.85")
					Width = 1.5, -- T-188 part A slice 2 TUNE, x Trail.Width
					Life = 1.33, -- T-188 part A slice 2 TUNE, x Trail.Life (0.15 -> 0.2 s, R7 <= 0.3)
					CrackleRate = 30, -- T-188 part A slice 2 TUNE, /s (x CrackleLife 0.1 = ~3 alive)
					CrackleLife = 0.1, -- T-188 part A slice 2, s
					CrackleSize = 0.5, -- T-188 part A slice 2, studs (-> 0)
					CrackleSpeed = 8, -- T-188 part A slice 2, studs/s off the ball, any direction
				},
			},
			-- T-194 layers (recipe.json, in its order). Fields: Texture (a Textures key), Flipbook ("Grid4x4" | "None"),
			-- Orientation (ParticleOrientation name), Anchor ("Hand" | "Contact" | "Floor" (below the contact) | "Torso" |
			-- "TorsoFloor"), Along ("None" | "BackOut" (-v_out) | "Up") by Offset studs, EmitAt (s from contact /
			-- activation; < 0 = the wind-up), Rate (> 0 = a rate emitter from EmitAt until contact, cleared there),
			-- Lifetime, Count, Size / Transparency ({ t, value } on the particle's life), Color ({ t, r, g, b }),
			-- TransparencyAligned (the aligned variant), LightEmission, ZOffset, Rotation ({ min, max } deg), Speed
			-- ({ min, max }), SpreadDeg ({ min, max } off the direction: a hollow cone of fanned attachments), Drag,
			-- ChargeSize ({ own at charge 0, own at 1 }) + RemoteSize (every other viewer: fixed, R5 no power leak),
			-- Comp (distance compensation), Aligned (has the aligned variant), OwnOnly (own screen only), Flash (behind
			-- the Flash effects toggle), LowQuality (kept at low quality), Fades (lifetime scales with Spike.Life),
			-- Scaled (size x BurstScale / RippleScale), Locked (LockedToPart). T-250 pass 3: RotationFrame ("VOut": Rotation =
			-- the screen angle of v_out for this viewer + the Rotation range as jitter) with AxisSign (+1 along / -1 behind the
			-- ball), Squash ({ t, value }: ParticleEmitter.Squash), LifetimeRange ({ min, max }: each particle's lifetime).
			Layers = {
				-- (cast: the layers have different optional fields; FxMath.Layer is the type)
				Spike = {
					{
						Name = "ChargeLines",
						Texture = "StillpointLines",
						Flipbook = "Grid4x4",
						Orientation = "FacingCamera",
						Anchor = "Hand",
						Along = "None",
						Offset = 0,
						EmitAt = -0.4,
						Rate = 10,
						Lifetime = 0.27,
						Count = 1,
						Locked = true,
						Size = { { 0, 1.0 }, { 1, 0.85 } },
						ChargeSize = { 1.4, 2.8 },
						RemoteSize = 2.1,
						Color = { { 0, 255, 224, 244 }, { 0.45, 255, 95, 200 }, { 1, 155, 77, 255 } },
						Transparency = { { 0, 0.5 }, { 0.15, 0.05 }, { 0.75, 0.15 }, { 1, 1 } },
						LightEmission = 0.6,
						ZOffset = -1,
						Rotation = { 0, 360 },
					},
					{
						Name = "ChargeCore",
						Texture = "CoreFlash",
						Flipbook = "None",
						Orientation = "FacingCamera",
						Anchor = "Hand",
						Along = "None",
						Offset = 0,
						EmitAt = -0.4,
						Lifetime = 0.4,
						Count = 1,
						Locked = true,
						Size = { { 0, 1.0 }, { 1, 1.0 } },
						ChargeSize = { 0.4, 0.9 },
						RemoteSize = 0.65,
						Color = { { 0, 255, 224, 244 }, { 1, 255, 255, 255 } },
						Transparency = { { 0, 0.5 }, { 1, 0.05 } },
						LightEmission = 1,
						ZOffset = 0.3,
						Rotation = { 0, 0 },
					},
					{
						Name = "ImpactCore",
						Texture = "CoreFlash",
						Flipbook = "None",
						Orientation = "FacingCamera",
						Anchor = "Contact",
						Along = "BackOut",
						Offset = 0.3, -- T-250 pass 3 (was 0.9)
						EmitAt = 0,
						Lifetime = 0.04, -- T-250 pass 3 (was 0.05)
						Count = 1,
						Comp = true,
						Aligned = true,
						OwnOnly = true,
						Flash = true,
						LowQuality = true,
						Scaled = true,
						Size = { { 0, 2.8 }, { 1, 2.4 } }, -- T-250 pass 3: at peak from frame 0
						Color = { { 0, 255, 255, 255 }, { 1, 255, 224, 244 } },
						Transparency = { { 0, 0 }, { 0.5, 0.15 }, { 1, 1 } },
						LightEmission = 1,
						ZOffset = -1,
						Rotation = { 0, 0 },
					},
					{
						Name = "ImpactBurst",
						Texture = "ImpactNeedle", -- T-250 pass 3 needles (falls back to ImpactBurst until uploaded)
						Flipbook = "Grid4x4",
						Orientation = "FacingCamera",
						Anchor = "Contact",
						Along = "BackOut",
						Offset = 0.3, -- T-250 pass 3 (was 0.9)
						EmitAt = 0, -- T-250 pass 3: on the contact frame (was 0.03); the ball draws over it (ZOffset < 0)
						Lifetime = 0.22, -- T-250 pass 3 (was 0.3)
						Count = 1,
						Comp = true,
						Aligned = true,
						LowQuality = true,
						Fades = true,
						Scaled = true,
						Size = { { 0, 5.2 }, { 0.12, 5.5 }, { 1, 3.9 } }, -- T-250 pass 3: 95 % at once, peak by 12 %, shrinks
						Color = {
							{ 0, 255, 224, 244 },
							{ 0.12, 255, 95, 200 },
							{ 0.5, 155, 77, 255 },
							{ 1, 155, 77, 255 },
						},
						Transparency = { { 0, 0 }, { 0.55, 0 }, { 1, 0.35 } },
						TransparencyAligned = { { 0, 0 }, { 0.4, 0 }, { 1, 0.5 } },
						LightEmission = 0, -- T-256 part C item 3: bodies alpha-blended (recipe pass 3: 0.4)
						ZOffset = -1,
						Rotation = { -12, 12 }, -- T-250: jitter around the aimed angle (was 0..360, random)
						RotationFrame = "VOut", -- T-250: Rotation = the screen angle of v_out for this viewer (FxMath.burstRotation)
						AxisSign = 1, -- T-250: +1 the long needles point where the ball goes, -1 they trail behind it
					},
					{
						Name = "ShockRing",
						Texture = "ShockThin", -- T-250 pass 3 hairline ring (falls back to ShockRing until uploaded)
						Flipbook = "Grid4x4",
						Orientation = "VelocityPerpendicular",
						Anchor = "Contact",
						Along = "BackOut",
						Offset = 0.3, -- T-250 pass 3 (was 0.6)
						EmitAt = 0.016, -- T-250 pass 3: one frame after the burst (was 0.03)
						Lifetime = 0.2, -- T-250 pass 3 (was 0.27)
						Count = 1,
						Speed = { 0.01, 0.01 },
						Comp = true,
						Aligned = true,
						Fades = true,
						Scaled = true,
						Size = { { 0, 0.7 }, { 0.3, 4.6 }, { 1, 5.4 } }, -- T-250 pass 3 (was 7.8 at the end)
						Color = { { 0, 255, 224, 244 }, { 0.25, 255, 95, 200 }, { 1, 155, 77, 255 } },
						Transparency = { { 0, 0 }, { 0.3, 0 }, { 0.6, 0.3 }, { 1, 0.8 } },
						TransparencyAligned = { { 0, 0 }, { 0.25, 0 }, { 0.5, 0.4 }, { 1, 0.9 } },
						LightEmission = 0, -- T-256 part C item 3: bodies alpha-blended (recipe pass 3: 0.5)
						ZOffset = -1,
						Rotation = { 0, 360 },
					},
					{
						Name = "Sparks",
						Texture = "SparkStreak",
						Flipbook = "None",
						Orientation = "VelocityParallel",
						Anchor = "Contact",
						Along = "BackOut",
						Offset = 0.3,
						EmitAt = 0,
						Lifetime = 0.18, -- T-250 pass 3 (was 0.2): nominal; each spark draws LifetimeRange
						LifetimeRange = { 0.1, 0.22 }, -- T-250 pass 3: mixed lifetimes (ParticleEmitter.Lifetime min / max)
						Count = 5,
						Speed = { 32, 72 }, -- T-250 pass 3 (was 28-42)
						SpreadDeg = { 8, 35 }, -- T-250 pass 3: a forward cone around v_out (was a sideways 55-85)
						Drag = 0.07, -- T-250 pass 3 (was 0.1): they shoot out and stop
						Comp = true,
						Aligned = true,
						Fades = true,
						Scaled = true,
						Size = { { 0, 0.35 }, { 1, 0.08 } }, -- T-250 pass 3: needles, not 1.6-stud squares
						Squash = { { 0, 3 }, { 1, 3 } }, -- T-250 pass 3: ParticleEmitter.Squash (> 0 thinner + taller; sign: A in Studio)
						Color = { { 0, 255, 255, 255 }, { 0.3, 255, 95, 200 }, { 1, 155, 77, 255 } },
						Transparency = { { 0, 0 }, { 0.6, 0.2 }, { 1, 1 } },
						LightEmission = 0.8,
						ZOffset = -1,
						Rotation = { 0, 0 },
					},
					{
						Name = "FloorRing",
						Texture = "ShockThin", -- T-250 pass 3 (falls back to ShockRing until uploaded)
						Flipbook = "Grid4x4",
						Orientation = "VelocityPerpendicular",
						Anchor = "Floor",
						Along = "Up",
						Offset = 0.05,
						EmitAt = 0.016, -- T-250 pass 3 (was 0.03)
						Lifetime = 0.22, -- T-250 pass 3 (was 0.3)
						Count = 1,
						Speed = { 0.01, 0.01 },
						Fades = true,
						Scaled = true,
						Size = { { 0, 0.9 }, { 0.3, 5.0 }, { 1, 6.0 } }, -- T-250 pass 3 (was 7.8 at the end)
						Color = { { 0, 255, 95, 200 }, { 1, 155, 77, 255 } },
						Transparency = { { 0, 0.35 }, { 1, 1 } },
						LightEmission = 0, -- T-256 part C item 3: bodies alpha-blended (recipe pass 3: 0.3)
						ZOffset = 0, -- A-269 (Studio A/B Q-212): floor-flat; < 0 draws it under the floor (was -1)
						Rotation = { 0, 360 },
					},
				} :: { any },
				Stillpoint = {
					{
						Name = "SpCore",
						Texture = "CoreFlash",
						Flipbook = "None",
						Orientation = "FacingCamera",
						Anchor = "Torso",
						Along = "None",
						Offset = 0,
						EmitAt = 0,
						Lifetime = 0.05,
						Count = 1,
						Flash = true,
						LowQuality = true,
						Size = { { 0, 2.0 }, { 0.4, 3.0 }, { 1, 2.6 } },
						Color = { { 0, 255, 255, 255 }, { 1, 207, 244, 255 } },
						Transparency = { { 0, 0 }, { 0.5, 0.2 }, { 1, 1 } },
						LightEmission = 1,
						ZOffset = -1,
						Rotation = { 0, 0 },
					},
					{
						Name = "SpRipple",
						Texture = "ShockRing",
						Flipbook = "Grid4x4",
						Orientation = "FacingCamera",
						Anchor = "Torso",
						Along = "None",
						Offset = 0,
						EmitAt = 0,
						Lifetime = 0.27,
						Count = 1,
						LowQuality = true,
						Scaled = true,
						Size = { { 0, 3.0 }, { 0.3, 8.0 }, { 1, 9.5 } },
						Color = {
							{ 0, 255, 255, 255 },
							{ 0.15, 207, 244, 255 },
							{ 0.5, 111, 168, 255 },
							{ 1, 111, 168, 255 },
						},
						Transparency = { { 0, 0 }, { 0.55, 0.1 }, { 0.72, 0.5 }, { 1, 0.8 } },
						LightEmission = 0.5,
						ZOffset = -1,
						Rotation = { 0, 360 },
					},
					{
						Name = "SpFloor",
						Texture = "ShockRing",
						Flipbook = "Grid4x4",
						Orientation = "VelocityPerpendicular",
						Anchor = "TorsoFloor",
						Along = "Up",
						Offset = 0.05,
						EmitAt = 0,
						Lifetime = 0.27,
						Count = 1,
						Speed = { 0.01, 0.01 },
						Scaled = true,
						Size = { { 0, 5.0 }, { 0.4, 12.0 }, { 1, 14.0 } },
						Color = { { 0, 207, 244, 255 }, { 1, 111, 168, 255 } },
						Transparency = { { 0, 0.2 }, { 1, 0.8 } },
						LightEmission = 0.4,
						ZOffset = 0, -- A-269 (Studio A/B Q-212): floor-flat; < 0 draws it under the floor (was -1)
						Rotation = { 0, 360 },
					},
					{
						Name = "SpLines",
						Texture = "StillpointLines",
						Flipbook = "Grid4x4",
						Orientation = "FacingCamera",
						Anchor = "Torso",
						Along = "None",
						Offset = 0,
						EmitAt = 0,
						Lifetime = 0.27,
						Count = 1,
						Size = { { 0, 9.5 }, { 1, 9.5 } },
						Color = { { 0, 255, 255, 255 }, { 0.3, 207, 244, 255 }, { 1, 111, 168, 255 } },
						Transparency = { { 0, 0.1 }, { 0.7, 0.1 }, { 1, 0.6 } },
						LightEmission = 0.5,
						ZOffset = -1,
						Rotation = { 0, 360 },
					},
				} :: { any },
				-- T-251 slice 2 + T-256 item 2: the touch-only layers (not in the recipe; FxMath.plan("Touch")), on the same
				-- pooled impact rigs. A touch plays each only where its row names a count (Glints / Puffs / Dust / Linger,
				-- SpikeFxModel.touchView); sizes and lifetimes are each layer's own absolute studs / s (x the Remote Scale
				-- and the rally scale), never the burst's. LightEmission > 0 only on the glints / sparks (T-256 item 3).
				-- Colours in the spike palette are recoloured per touch (FeedbackMath.impactColors); the dust's beige is kept.
				Touch = {
					{
						Name = "Glint", -- the set's fingertip glints (PER_ACTION: 0.3 studs, 0.12 s, set mint)
						Texture = "CoreFlash",
						Flipbook = "None",
						Orientation = "FacingCamera",
						Anchor = "Contact",
						Along = "None",
						Offset = 0,
						EmitAt = 0,
						Lifetime = 0.12,
						Count = 2,
						Speed = { 2, 3 },
						SpreadDeg = { 55, 70 }, -- off v_out: the two glints sit apart, one per hand
						Drag = 6,
						Comp = true,
						Size = { { 0, 0.3 }, { 1, 0.15 } },
						Color = { { 0, 255, 255, 255 }, { 1, 255, 224, 244 } },
						Transparency = { { 0, 0 }, { 0.5, 0.1 }, { 1, 1 } },
						LightEmission = 0.6,
						ZOffset = -1,
						Rotation = { 0, 0 },
					},
					{
						Name = "Puff", -- the receive's sideways puffs off the forearms (PER_ACTION: 0.8 studs, alpha 0.6)
						Texture = "Puff",
						Flipbook = "Grid2x2",
						Orientation = "FacingCamera",
						Anchor = "Contact",
						Along = "None",
						Offset = 0,
						EmitAt = 0,
						Lifetime = 0.2,
						Count = 2,
						Speed = { 3, 5 },
						SpreadDeg = { 80, 90 }, -- sideways off v_out (the platform's plane)
						Drag = 6,
						Comp = true,
						Size = { { 0, 0.5 }, { 0.4, 0.8 }, { 1, 0.8 } },
						Color = { { 0, 255, 224, 244 }, { 1, 255, 95, 200 } },
						Transparency = { { 0, 0.4 }, { 0.5, 0.5 }, { 1, 1 } },
						LightEmission = 0, -- T-256 item 3: a body
						ZOffset = -1,
						Rotation = { 0, 360 },
					},
					{
						Name = "Dust", -- the dive's floor dust (PER_ACTION: 3-5 puffs, 1-1.5 studs, 0.35 s, neutral beige, low)
						Texture = "Puff",
						Flipbook = "Grid2x2",
						Orientation = "FacingCamera",
						Anchor = "Floor",
						Along = "Up",
						Offset = 0.3,
						EmitAt = 0,
						Lifetime = 0.35, -- Architect ruling (2): the one exception to <= 0.3 s
						Count = 4,
						Speed = { 3, 6 },
						SpreadDeg = { 72, 84 }, -- off straight up: out along the floor
						Drag = 5,
						Size = { { 0, 1.0 }, { 1, 1.5 } },
						Color = { { 0, 214, 198, 168 }, { 1, 176, 160, 132 } },
						Transparency = { { 0, 0.35 }, { 0.6, 0.55 }, { 1, 1 } },
						LightEmission = 0, -- T-256 item 3: a body
						ZOffset = -1,
						Rotation = { 0, 360 },
					},
					{
						Name = "Linger", -- T-256 item 2: forward sparks that outlive the burst (spike / jump serve / stuff)
						Texture = "SparkStreak",
						Flipbook = "None",
						Orientation = "VelocityParallel",
						Anchor = "Contact",
						Along = "BackOut",
						Offset = 0.3,
						EmitAt = 0.016, -- a frame after the burst
						Lifetime = 0.3,
						LifetimeRange = { 0.2, 0.4 }, -- T-256 item 2: 0.2-0.4 s (0.3 +- 30 %)
						Count = 3,
						Speed = { 14, 26 }, -- slower than the sparks: they trail the burst
						SpreadDeg = { 5, 25 }, -- forward, around v_out
						Drag = 3, -- they slow
						Comp = true,
						Size = { { 0, 0.25 }, { 1, 0.06 } },
						Squash = { { 0, 3 }, { 1, 3 } }, -- needles, like the sparks
						Color = { { 0, 255, 255, 255 }, { 0.3, 255, 95, 200 }, { 1, 155, 77, 255 } },
						Transparency = { { 0, 0 }, { 0.6, 0.25 }, { 1, 1 } },
						LightEmission = 0.8,
						ZOffset = -1,
						Rotation = { 0, 0 },
					},
					{
						-- T-258 item 3 (motion_v2 spike_perfect "ink"): dark ink flecks behind the burst, spike perfect (own
						-- only) and the stuff (public, Sheets.Look.Block); one static random splat each (InkFlecks Random),
						-- turned to v_out +- 20; alpha-blended (a body). The 2nd Size value (0.3 / 0.2 envelope) is dropped:
						-- every particle draws the same curve. Dropped first by the sheet budget (SpikeFxModel.sheetBudget).
						Name = "Ink",
						Texture = "Puff", -- the layer's own sheet until InkFlecks is mapped (Sheets.Touch)
						Flipbook = "Grid2x2",
						Orientation = "FacingCamera",
						Anchor = "Contact",
						Along = "BackOut",
						Offset = 1.9,
						EmitAt = 0,
						Lifetime = 0.25,
						LifetimeRange = { 0.18, 0.25 },
						Count = 3,
						Speed = { 5, 10 },
						SpreadDeg = { 20, 50 }, -- off v_out
						Drag = 8,
						Comp = true,
						Size = { { 0, 1.4 }, { 1, 0.9 } },
						Color = { { 0, 255, 95, 200 }, { 1, 255, 95, 200 } }, -- #FF5FC8 (the spike Mid: recoloured per palette)
						Transparency = { { 0, 0 }, { 0.6, 0 }, { 1, 1 } },
						LightEmission = 0,
						ZOffset = -3,
						Rotation = { -20, 20 },
						RotationFrame = "VOut",
						RotSpeed = { -90, 90 }, -- R-238 item 2 (motion_v2 "ink"): the flecks spin
					},
					{
						-- A-279 (spec.md layer 13 "7 big tongues + 9 flecks"): the flecks, the same base fields as Ink (their look:
						-- Sheets.Look.Spike.InkFleck); spike perfect only (Rows InkFleck), dropped with the ink by the sheet budget
						Name = "InkFleck",
						Texture = "Puff", -- the layer's own sheet until InkFlecks is mapped (Sheets.Touch)
						Flipbook = "Grid2x2",
						Orientation = "FacingCamera",
						Anchor = "Contact",
						Along = "BackOut",
						Offset = 1.9,
						EmitAt = 0,
						Lifetime = 0.25,
						LifetimeRange = { 0.18, 0.25 },
						Count = 3,
						Speed = { 5, 10 },
						SpreadDeg = { 20, 50 }, -- off v_out
						Drag = 8,
						Comp = true,
						Size = { { 0, 1.4 }, { 1, 0.9 } },
						Color = { { 0, 255, 95, 200 }, { 1, 255, 95, 200 } }, -- #FF5FC8 (the spike Mid: recoloured per palette)
						Transparency = { { 0, 0 }, { 0.6, 0 }, { 1, 1 } },
						LightEmission = 0,
						ZOffset = -3,
						Rotation = { -20, 20 },
						RotationFrame = "VOut",
						RotSpeed = { -90, 90 }, -- R-238 item 2 (motion_v2 "ink"): the flecks spin
					},
				} :: { any },
			},
		},
	},

	Court = {
		Length = 122, -- T-063 human: SPIKED court ≈ 12 × the character height, Length = 2 × Width (was 90); T-040 human: court 1.5x (was 60); T-002, studs along X (both halves)
		Width = 61, -- T-063 human: SPIKED court ≈ 12 × the character height, round(12 × 5.089) (was 45); T-040 human: court 1.5x (was 30); T-002, studs along Z
		NetHeight = 10.4, -- T-060 human: SPIKED net ≈ 2.04 × / mesh ≈ 1.01 × the character height (was 7.5 / 3); T-002, studs, top of net
		NetThickness = 0.3, -- T-002, studs
		OutMargin = 30.5, -- T-063 human: SPIKED court ≈ 12 × the character height, ×61/45 (was 22.5); T-040 human: court 1.5x (was 15); T-002, studs beyond lines before ball is out of play
		LineWidth = 0.3, -- T-005, studs, boundary lines painted inside the court edge (lines count as in)
		FloorThickness = 1, -- T-005, studs, floor parts; top surface at Y = 0
		NetDepth = 5.1, -- T-060 human: SPIKED net ≈ 2.04 × / mesh ≈ 1.01 × the character height (was 7.5 / 3); T-005, studs, vertical extent of the net mesh below NetHeight
		CharacterHeight = 5.089, -- T-060, studs: the T-062 normalized R15 standing height (Head top − floor, accessories excluded), measured in Studio
		NetBandHeight = 0.3, -- T-005, studs, net-top band
		NetOverhang = 1, -- T-005, studs the net extends past each sideline
		AntennaHeight = 2.5, -- T-005, studs an antenna rises above the net top
		AntennaThickness = 0.2, -- T-005, studs
		-- T-128 human: "add a hitbox for the net so players cant go through it". An invisible character-only wall in the
		-- net plane (X = 0), court width + NetOverhang each side, from the floor to net top + Jump.RunMaxHeight + TopMargin.
		-- Only a character's root (collision group "CharacterRoots", CollisionGroups) hits it; the posed body, the ball,
		-- replay rigs and visuals never do.
		NetWall = {
			Thickness = 0.2, -- T-128, studs along X (thin: the root's own depth keeps the body off the net)
			TopMargin = 4, -- T-128, studs above net top + Jump.RunMaxHeight (well above the highest jump apex)
			-- T-128: the closest a body's root gets to the net plane: wall half-thickness + the R15 body's half-depth facing
			-- the net (root / torso 1 stud deep). Bots (BotDriver, the planner, MatchSim) are clamped to it, a player's body
			-- is stopped there by physics.
			BodyClear = 0.6,
		},
		-- R-082 human: spawn / respawn off court beside the antenna, not mid-court (UX, not gameplay). The root stands at
		-- (X, floor, -(halfWidth + SideGap)), level, facing the court centre.
		SpawnOffCourt = {
			X = 0, -- R-082, studs along X (0 = the net line, beside the -Z antenna)
			SideGap = 4, -- R-082, studs outside the -Z sideline
		},
	},

	-- T-062 human: same body size for everyone. The server sets these HumanoidDescription scales on every spawn
	-- (the Roblox defaults); clothing / colours / accessories / faces stay the player's own.
	Avatar = {
		Scales = {
			HeightScale = 1, -- T-062 human: same body size for everyone
			WidthScale = 1, -- T-062 human: same body size for everyone
			DepthScale = 1, -- T-062 human: same body size for everyone
			HeadScale = 1, -- T-062 human: same body size for everyone
			ProportionScale = 0, -- T-062 human: same body size for everyone
			BodyTypeScale = 0, -- T-062 human: same body size for everyone
		},
		AppearanceWait = 10, -- T-062, seconds to wait for the avatar to finish loading before normalizing anyway
	},
}

-- T-058: the approach jump's take-off keeps the approach's pelvis turn (Approach Root yaw -20), so a spike cocking goes
-- -20 -> -30 instead of back through 0 (PoseMath.takeoffShot picks it for every approach jump). Same timing as Takeoff;
-- hip roll 9 -> 14: the turned pelvis narrows the feet across the body (worst take-off frame 1.41, T-056 floor 1.4).
do
	local poses, shots = Config.Anim.Poses :: any, Config.Anim.OneShots :: any
	local pose = table.clone(poses.Takeoff)
	pose.Root = { yaw = poses.Approach.Root.yaw }
	pose.Hips = { pitch = poses.Takeoff.Hips.pitch, roll = 14 }
	poses.ApproachTakeoff = pose
	local shot = table.clone(shots.Takeoff)
	local keys: { { t: number, pose: string, Easing: string? } } = table.clone(shots.Takeoff.Keys)
	for i, key in keys do
		if key.pose == "Takeoff" then
			keys[i] = { t = key.t, pose = "ApproachTakeoff", Easing = key.Easing } -- A-221: keeps the Linear
		end
	end
	shot.Keys = keys
	shots.ApproachTakeoff = shot
end

-- T-042: settings defaults that mirror other Config switches (one source of truth).
Config.Settings.Defaults.StartZoom = Config.Camera.Distance
Config.Settings.Defaults.BallShadow = Config.Ball.ShowShadow
Config.Settings.Defaults.LandingMarker = Config.Ball.ShowLandingMarker
Config.Settings.Defaults.HitboxVisuals = Config.Debug.ShowHitboxes
Config.Settings.Defaults.TouchReadout = Config.Debug.ShowTouchReadout

return deepFreeze(Config)
