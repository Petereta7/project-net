--!strict
-- TuneList (T-031): the allowlist of Config values the live tuning menu may override (see shared/Tune). Pure data.
--
-- Each entry: { path = Config path ("Spike.MaxSpeed"), min, max, step (one -/+ click in the menu), group (menu
-- section), label (row text) }. Ranges are [default x 0.25, default x 3] unless the T-031 spec names them (BallFeel);
-- steps are a round number near default / 20. TuneList.spec checks every path is a Config number inside its range.
-- Order = menu order (groups in the T-031 order).
--
-- Pairs: `low` must stay <= `high`. Tune.set clamps a value pushed past its partner to the partner's value.
--
-- STANDING RULE (T-038): every new gameplay timing (seconds, or a per-second rate) a task adds goes into this list in
-- the same task, and its readers call Tune.get at use time.
-- Deliberately NOT listed (T-038): Net.* (lag-compensation / anti-cheat limits: MaxRewind, LandingGrace, HitSweepTime),
-- Ball.ReconcileTime / PredictionTimeout (netcode), Feint.MaxFlightTime / FallbackFlightTime (solver limits),
-- Dive.VaultWindow, Serve.Clock / BaselineGap / Hold* / MaxFlightTime (T-048; Hand* listed since T-080), Match.* (except Match.FadeTime, T-132), Techniques.* except the Stillpoint timings (T-067), Debug.*. Stamina.Max stays unlisted too
-- (Tune.spec's "unlisted path" case relies on it).

local Config = require("./Config")

export type Entry = {
	path: string,
	min: number,
	max: number,
	step: number,
	group: string,
	label: string,
}

export type Pair = { low: string, high: string }

-- Config value at a dotted path (nil if missing or not a number).
local function defaultOf(path: string): number?
	local node: any = Config
	for part in string.gmatch(path, "[^%.]+") do
		if type(node) ~= "table" then
			return nil
		end
		node = node[part]
	end
	return if type(node) == "number" then node else nil
end

local TuneList = {}

-- T-155: does Config give this touch kind its own drag override (else it flies with Ball.Drag)?
local function hasDragOverride(kind: string): boolean
	return defaultOf(`BallFeel.{kind}.Drag`) ~= nil
end

local entries: { Entry } = {}

local function add(group: string, path: string, step: number, min: number?, max: number?, label: string?)
	local default = defaultOf(path)
	assert(default ~= nil, `TuneList: {path} is not a number in Config`)
	-- "BallFeel.Spike.Drag" -> "Spike.Drag"; "Spike.MaxSpeed" -> "MaxSpeed"
	local shortLabel = string.match(path, "^[^%.]+%.(.+)$") or path
	table.insert(entries, {
		path = path,
		min = min or default * 0.25,
		max = max or default * 3,
		step = step,
		group = group,
		label = label or shortLabel,
	})
end

add("Arc (BallFeel)", "Ball.TimeScale", 0.05, 0.3, 1.5, "Ball time scale") -- T-140 / T-155: 0.85 = 15 % slower, same paths
add("Arc (BallFeel)", "Ball.Drag", 0.01, 0, 2, "Ball air drag") -- T-155: the one drag (GDD 3.1b)
-- T-155 (GDD 3.1b one ball): per-touch Spin (extra downward pull, a fraction of Ball.Gravity; 0 = none) for every
-- kind; a per-touch Drag override only where Config has one (Spike, Serve).
for _, kind in { "Serve", "Receive", "Set", "Spike", "Feint", "Block", "Dive" } do
	-- T-226: the Spike's fitted Spin is slightly negative (gravity x (1 + Spin) stays > 0 down to -0.5)
	local spinMin = if kind == "Spike" then -0.5 else 0
	add("Arc (BallFeel)", `BallFeel.{kind}.Spin`, 0.05, spinMin, 2, `{kind}.Spin (dive)`)
	if hasDragOverride(kind) then
		add("Arc (BallFeel)", `BallFeel.{kind}.Drag`, 0.01, 0, 2)
	end
end

add("Receive", "Receive.LongDistance", 1)
add("Receive", "Receive.ShortDistance", 0.5)
add("Receive", "Receive.ArcHeight", 0.5, 4, 70) -- T-227: explicit (the default x 0.25 / x 3 of 40.598 would drop the low passes the editor draws; the editor's line holds 0.05 stud of the RK4 flight to 70: 80 gives 0.054, x 3 = 122 gives 0.08)
add("Receive", "Receive.ArcHeightSteep", 0.5, 4, 70) -- T-242: the full apex looking straight down / up (same range as ArcHeight)
add("Receive", "Receive.DistanceAtZeroCharge", 0.05, 0, 1) -- T-033
add("Receive", "Receive.ArcAtZeroCharge", 0.05, 0, 1) -- T-153
add("Receive", "Receive.ChargeTime", 0.02)
add("Receive", "Receive.MaxAngularErrorDegrees", 1)
add("Receive", "Receive.BufferTime", 0.01)
add("Receive", "Receive.LateGrace", 0.01, 0, 0.25) -- T-133 (players only)

add("Set", "Set.TravelTime", 0.05)
add("Set", "Set.LongDistance", 1)
add("Set", "Set.ShortDistance", 0.25)
add("Set", "Set.TargetAboveNet", 0.2)
add("Set", "Set.BufferTime", 0.005)
add("Set", "Set.ChargeTime", 0.02) -- T-096
add("Set", "Set.MinSpeed", 0.5, 2, 60) -- T-096 part 1b
add("Set", "Set.MaxSpeed", 1, 10, 130) -- T-096 part 1b; T-225; T-242 (the look >= TopLook full speed)
add("Set", "Set.MaxSpeedLevel", 1, 10, 130) -- T-225: the level look's full speed
add("Set", "Set.Lift", 0.5, 0, 40) -- T-225, degrees above a level look
add("Set", "Set.LiftFade", 1, 41, 90) -- T-225, degrees: the middle knot's look (T-242)
add("Set", "Set.LiftMid", 0.25, -20, 20) -- T-242, degrees added to a LiftFade look
add("Set", "Set.MaxSpeedMid", 1, 10, 130) -- T-242: the LiftFade look's full speed
add("Set", "Set.TopLook", 1, 45, 90) -- T-242 refit, degrees: the top knot's look (Camera.MaxPitch)
add("Set", "Set.LiftTop", 0.25, -20, 9) -- T-242 refit, degrees added to a TopLook look
add("Set", "Set.TempoQuick", 0.02, 0.15, 1.5) -- T-096 part 1b (bots + tests only)
add("Set", "Set.TempoMedium", 0.02, 0.3, 2.5) -- T-096 part 1b
add("Set", "Set.TempoHigh", 0.02, 0.5, 3) -- T-096 part 1b; 1.05 since A-108 (a)
add("Set", "SetCall.HumanNetDistance", 0.05, 1.2375, 7, "Human hitter set: off the net") -- T-223 (floor = Ball.Diameter / 2 + 0.3)

add("Spike", "Spike.MinSpeed", 3)
add("Spike", "Spike.MaxSpeed", 5)
add("Spike", "Spike.ChargeTime", 0.02)
add("Spike", "Spike.BufferTime", 0.005)
add("Spike", "Spike.TakeoffGrace", 0.01, nil, nil, "Take-off grace (s)") -- T-052

add("Feint", "Feint.Speed", 1)
add("Feint", "Feint.MaxLandingDistanceFromNet", 0.25)

add("Block", "Block.ReflectSpeedMultiplier", 0.03)
add("Block", "Block.DownAngle", 1)
add("Block", "Block.LeanAngle", 1, 0, 45, "Lean angle (deg)") -- T-109 (the lean unit; the bots' instant side)
add("Block", "Block.AirLeanAngle", 1, 0, 45, "Air lean angle (deg)") -- T-255 part C item 3; T-259: only while block is held in the air
add("Block", "Block.LeanRate", 50, 0, 2000, "Air lean rate (deg/s)") -- T-255 part C item 3
add("Block", "Block.LeanFallDecay", 0.01, 0.5, 1, "Air lean fall decay (per frame)") -- T-255 part C item 3

add("Dive", "Dive.Distance", 0.5)
add("Dive", "Dive.PopApexY", 1)
add("Dive", "Dive.PopTargetX", 0.5)
add("Dive", "Dive.Duration", 0.05) -- T-038
add("Dive", "Dive.Recovery", 0.05) -- T-038
add("Dive", "Dive.LandBuffer", 0.01) -- T-038
add("Dive", "Dive.PressCarry", 0.01) -- R-032
add("Dive", "Dive.HitWindowAfter", 0.01) -- T-038
add("Dive", "Dive.PlayerExtraWindow", 0.01, 0, 0.3) -- T-133 (players only)
add("Dive", "Dive.Lockout", 0.05, 0, 5, "Dive lockout (s)") -- T-253 part C

-- T-111 (human 10:10 PM Nov 28): every hitbox's size and centre offset, for the hitbox editor (part 2) and
-- tools/tune_apply. Sizes are full extents before the Zone multiplier (> 0); offsets are studs from the root part along
-- the horizontal facing (Forward), up (Up; Dive's BoxDown is down) and the facing's right (Side), within +-10. Step 0.05
-- everywhere (HitboxEdit snaps to it). TouchMath's box functions read every one through Tune.get.
TuneList.HITBOX_STEP = 0.05
TuneList.HITBOX_SIZE_MIN = 0.05
TuneList.HITBOX_SIZE_MAX = 40
TuneList.HITBOX_OFFSET_MAX = 10
local function hitboxSize(path: string, label: string)
	add("Hitboxes", path, TuneList.HITBOX_STEP, TuneList.HITBOX_SIZE_MIN, TuneList.HITBOX_SIZE_MAX, label)
end
local function hitboxOffset(path: string, label: string)
	add(
		"Hitboxes",
		path,
		TuneList.HITBOX_STEP,
		-TuneList.HITBOX_OFFSET_MAX,
		TuneList.HITBOX_OFFSET_MAX,
		label
	)
end
hitboxSize("Receive.BoxSize.Width", "Receive width (studs)") -- T-037
hitboxSize("Receive.BoxSize.Thickness", "Receive thickness (studs)") -- T-037
hitboxSize("Receive.BoxSize.Length", "Receive length (studs)") -- T-037
hitboxOffset("Receive.BoxForward", "Receive forward (studs)")
hitboxOffset("Receive.BoxUp", "Receive up (studs)")
hitboxOffset("Receive.BoxSide", "Receive side (studs)")
add("Hitboxes", "Receive.BoxTiltFromFlat", TuneList.HITBOX_STEP, 0, 90, "Receive tilt (deg)")
hitboxSize("Set.BoxSize.Width", "Set width (studs)")
hitboxSize("Set.BoxSize.Height", "Set height (studs)")
hitboxSize("Set.BoxSize.Depth", "Set depth (studs)")
hitboxOffset("Set.BoxForward", "Set forward (studs)")
hitboxOffset("Set.BoxUp", "Set up (studs)")
hitboxOffset("Set.BoxSide", "Set side (studs)")
hitboxSize("Block.Width", "Block width (studs)")
hitboxSize("Block.Height", "Block height (studs)")
hitboxSize("Block.Depth", "Block depth (studs)")
hitboxOffset("Block.BoxForward", "Block forward (studs)")
hitboxOffset("Block.BoxUp", "Block up (studs)")
hitboxOffset("Block.BoxSide", "Block side (studs)")
hitboxSize("Dive.BoxSize.Width", "Dive width (studs)")
hitboxSize("Dive.BoxSize.Height", "Dive height (studs)")
hitboxSize("Dive.BoxSize.Length", "Dive length (studs)")
hitboxOffset("Dive.BoxForward", "Dive forward (studs)")
hitboxOffset("Dive.BoxDown", "Dive down (studs)")
hitboxOffset("Dive.BoxSide", "Dive side (studs)")
add(
	"Hitboxes",
	"Spike.HitboxRadius",
	TuneList.HITBOX_STEP,
	TuneList.HITBOX_SIZE_MIN,
	20,
	"Spike radius (studs)"
)
hitboxOffset("Spike.HandForward", "Spike forward (studs)")
hitboxOffset("Spike.HandUp", "Spike up (studs)")
hitboxOffset("Spike.HandSide", "Spike side (studs)")
-- T-111 part 1b (human 10:14 PM Nov 28: "also add whether to choose sphere or square (i can reshape into rectangle)"):
-- each hitbox's shape (discrete: 0 = Box, 1 = Sphere; TouchMath.hitShape), the Sphere radius of the four boxes and the
-- Box size of the spike. A Box keeps independent width / height / depth; a Sphere has the one radius. The centre
-- offsets above apply to both shapes.
TuneList.HITBOX_RADIUS_MAX = 20
for _, name in { "Receive", "Set", "Block", "Dive", "Spike" } do
	add("Hitboxes", `{name}.Shape`, 1, 0, 1, `{name} shape (0 box, 1 sphere)`)
end
for _, name in { "Receive", "Set", "Block", "Dive" } do
	add(
		"Hitboxes",
		`{name}.Radius`,
		TuneList.HITBOX_STEP,
		TuneList.HITBOX_SIZE_MIN,
		TuneList.HITBOX_RADIUS_MAX,
		`{name} sphere radius (studs)`
	)
end
hitboxSize("Spike.BoxSize.Width", "Spike box width (studs)")
hitboxSize("Spike.BoxSize.Height", "Spike box height (studs)")
hitboxSize("Spike.BoxSize.Depth", "Spike box depth (studs)")

-- T-048 serve.
add("Serve", "BallFeel.Toss.Spin", 0.05, 0, 2, "Toss.Spin (dive)")
add("Serve", "BallFeel.Toss.Drag", 0.01, 0, 2)
add("Serve", "Serve.FloaterTossHeight", 0.25)
add("Serve", "Serve.JumpTossApexY", 0.25) -- T-049
add("Serve", "Serve.JumpTossForward", 0.25) -- T-049
add("Serve", "Serve.HitRadius", 0.1)
add("Serve", "Serve.HandUp", 0.1) -- T-080
add("Serve", "Serve.HandForward", 0.05) -- T-080
add("Serve", "Serve.HandRight", 0.1) -- T-080
add("Serve", "Serve.BufferTime", 0.005)
add("Serve", "Serve.FireAboveCentre", 0.05) -- A-045.1
add("Serve", "Serve.TossFacingTrust", 5) -- R-043
-- R-156: R-127 read this through Tune.get without listing it, so Tune.get threw on every frame and every press.
-- Floor = 2 x Net.MaxRewind and ServeService's TOSS_MIN_INTERVAL (0.5 s), so a tuned value never undercuts the rate limit.
add("Serve", "Serve.TossEchoTimeout", 0.05, 0.5, 1.5)
add("Serve", "Serve.TossGroundSlack", 0.05) -- R-033
add("Serve", "Serve.TakeoffSlack", 0.01, 0.02, 0.5) -- R-245
add("Serve", "Serve.TakeoffTrust", 0.1, 0.25, 3) -- R-245
add("Serve", "Serve.FootFaultPredictMargin", 0.05, 0, 1) -- R-245
add("Serve", "Serve.TossLandBuffer", 0.01, nil, nil, "Toss land buffer (s)") -- R-033 Fix 1
add("Serve", "Serve.ShortDepth", 0.5)
add("Serve", "Serve.LongDepth", 1)
add("Serve", "Serve.MaxYawDegrees", 1)
add("Serve", "Serve.SideMargin", 0.1) -- R-026
add("Serve", "Serve.NetClearance", 0.1)
add("Serve", "Serve.FloaterFlightTime", 0.05)

add("Jump", "Jump.MinHeight", 0.1)
add("Jump", "Jump.MaxHeight", 0.25)
add("Jump", "Jump.RunMinHeight", 0.1) -- T-061
add("Jump", "Jump.RunMaxHeight", 0.25) -- T-061
add("Jump", "Jump.RunSpeedThreshold", 0.5) -- T-061
add("Jump", "Jump.ChargeTime", 0.025)
add("Jump", "Jump.DrainTime", 0.01, 0.05, 1, "Jump drain (s)") -- T-253 part B: full -> empty (cancel) while held
add("Jump", "Jump.Lockout", 0.05, 0, 3, "Jump lockout (s)") -- T-253 part B: from a real jump's release
add("Jump", "Jump.ChargeSlowPerFrame", 0.01, 0, 0.3, "Charge slowdown / frame") -- T-253 part B: the cap x (1 - this)^(60 t)
add("Jump", "Jump.RunBonusDivisor", 1, 5, 45, "Run bonus divisor") -- T-253 part B: + press speed / this (studs)
add("Jump", "Jump.FloatTime", 0.01, 0, 1.5, "Float time (s)") -- T-038 (T-235: max 1.0 -> 1.5; T-241 default 1.12) (replaces T-036's FloatSpeedWindow)
add("Jump", "Jump.PhysicsStep", 0.0001, 0, 0.02, "Launch physics step (s)") -- A-264: Studio readout 7:3x PM Dec 8 (live apex 0.105 short = v·h/2 at h 1/240); 0 = off
add("Jump", "Jump.FloatGravityCut", 0.05, 0, 0.9, "Float strength") -- T-036 (T-241: standing jumps)
add("Jump", "Jump.RunFloatGravityCut", 0.05, 0, 0.9, "Running float strength") -- T-241: running jumps' own cut

add("Movement", "Movement.WalkSpeed", 1)
add("Movement", "Movement.SprintSpeed", 1)

-- T-038: the remaining gameplay timings.
add("Stamina", "Stamina.RegenDelay", 0.05)
add("Stamina", "Stamina.RegenPerSecond", 0.5) -- T-069 / T-222: default 7.015 (step ~ default / 14)
add("Stamina", "Stamina.RechargePerSecond", 1)
add("Stamina", "Stamina.SprintCostPerSecond", 0.5) -- T-069: default 12.3

add("Practice balls", "Practice.Interval", 0.25)
add("Practice balls", "SelfToss.ChargeTime", 0.05) -- T-134
add("Practice balls", "SelfToss.MinHeight", 0.5, 1, 30) -- T-134
add("Practice balls", "SelfToss.MaxHeight", 1, 2, 40) -- T-134
add("Practice balls", "SelfToss.LandLinger", 0.1, 0, 3) -- T-134
add("Practice balls", "Practice.StartDelay", 0.1)
add("Practice balls", "Practice.ReceiveFlightTime", 0.05)
add("Practice balls", "Practice.SetFlightTime", 0.05)

add("Zone", "Zone.Duration", 1)

add("Match", "Rules.SetBreak", 0.5, 1, 15, "Set break (s)") -- T-131: the pause after a set before the next serve
add("Match", "Rules.MatchEndDuration", 1, 2, 30, "Match end pause (s)") -- T-131 slice 2a: the pause after the match before the next one
add("Match", "Match.FadeTime", 0.05, 0, 1, "Auto-position fade (s)") -- T-132 slice 2 (A-121): 0 = no fade

-- R-164 (A-122): client draw only (another actor's corner spike adopted late: the sideways kink's length in frames).
add("Ball (client draw)", "Ball.SideCatchupFrames", 1, 0, 6, "Remote catch-up: sideways frames")
-- T-154: the floor shadow (client draw only). Low = ball on the floor, High = at ShadowFadeHeight and above; the
-- Ball Physics editor lists this group under Advanced in every mode (BallPhysicsEdit.SHADOW_GROUP).
add("Ball shadow (all touches)", "Ball.ShadowScaleLow", 0.1, 0.2, 4, "Shadow size on the floor (x ball)")
add("Ball shadow (all touches)", "Ball.ShadowScaleHigh", 0.25, 0.2, 12, "Shadow size high up (x ball)")
add("Ball shadow (all touches)", "Ball.ShadowTransparencyLow", 0.05, 0, 1, "Shadow fade on the floor")
add("Ball shadow (all touches)", "Ball.ShadowTransparencyHigh", 0.05, 0, 1, "Shadow fade high up")
add("Ball shadow (all touches)", "Ball.ShadowFadeHeight", 1, 2, 90, "Shadow full-size height (studs)")

add("HUD", "HUD.GhostTime", 0.05)
add("HUD", "HUD.WeakFlashTime", 0.05)
add("HUD", "HUD.ChargeTweenTime", 0.01, 0, 0.3, "Cursor charge bar size tween (s, 0 = off)") -- T-254
add("HUD", "HUD.CalloutLife", 0.05, 0.2, 3, "Whiff / reject / grade callout life (s)") -- T-187
add("HUD", "HUD.LowPulseRate", 0.25, 0, 6, "Low-stamina bar pulse (Hz, 0 = steady)") -- T-187
-- T-165 part 1: the touch timing grade's bands (feedback only; the human tunes the feel).
add("HUD", "Feedback.Grade.PerfectCentre", 0.05, 0.05, 1, "Grade perfect band (x hitbox reach)")
add("HUD", "Feedback.Grade.GoodCentre", 0.05, 0.1, 1.5, "Grade good band (x hitbox reach)")

-- R-082: the off-court spawn spot (UX, not gameplay; CourtService moves the SpawnLocation on Tune.Changed).
add("Spawn (UX)", "Court.SpawnOffCourt.X", 1, -61, 61, "Spawn spot X (studs, 0 = net line)")
add("Spawn (UX)", "Court.SpawnOffCourt.SideGap", 0.5, 2.5, 15, "Spawn gap outside the sideline (studs)")

-- T-044 animation timings (Anim.NetSendInterval is replication, like Net.*, and stays unlisted).
add("Animation", "Anim.BlendIn", 0.01)
add("Animation", "Anim.BlendOut", 0.01)
add("Animation", "Anim.SpikeCockBlend", 0.01)
add("Animation", "Anim.PlayerHoldBlendIn", 0.01, 0, 0.3, "Own hold blend-in (s)") -- T-187
add("Animation", "Anim.SpikeContactLead", 0.005, 0, 0.1, "Spike: hand meets ball after send (s)") -- T-187
add("Animation", "Anim.PressAck.Time", 0.01, 0, 0.2, "Press ack micro-pose (s, 0 = off)") -- T-187
add("Animation", "Anim.SpikeScrunch", 0.05, 0, 1.5, "Spike scrunch") -- T-071
add("Animation", "Anim.SpikeLandMargin", 0.01, 0, 0.2, "Spike fit: margin before landing (s)") -- R-034
add("Animation", "Anim.SpikeFitMinScale", 0.05, 0.1, 1, "Spike fit: min time scale") -- R-034
add("Animation", "Anim.SpikeLandWaitMax", 0.01, 0, 0.3, "Spike: landing waits for unfold (s)") -- T-268 B3
add("Animation", "Anim.SpikeUnfoldRate", 10, 200, 2000, "Spike unfold: leg rate cap (deg/s)") -- R-228
add("Animation", "Anim.ToeClearTime", 0.01, 0, 0.2, "Touchdown: ankles level over (s, 0 = off)") -- A-239
add("Animation", "Anim.ToeClearLift", 0.05, 0, 2, "Touchdown: grounded flag height (studs)") -- R-233
add("Animation", "Anim.LandRun.Speed", 0.5, 0, 30, "Landing: run start hands legs over at (studs/s)") -- A-250
add("Animation", "Anim.LandRun.Time", 0.01, 0.02, 0.5, "Landing: legs handover time (s)") -- A-250
add("Animation", "Anim.LandRun.Rate", 10, 60, 720, "Landing: legs handover max rate (deg/s)") -- A-250
add("Animation", "Anim.HeldLand.Knee", 5, -150, 0, "Held charge at touchdown: knees past (deg)") -- A-251
add("Animation", "Anim.HeldLand.Rate", 10, 60, 720, "Held charge at touchdown: legs blend rate (deg/s)") -- A-251
add(
	"Animation",
	"Anim.HeldLand.Lead",
	0.01,
	0,
	0.2,
	"Held charge at touchdown: blend done before flatten (s)"
) -- A-251
add("Animation", "Anim.SpikeArmSpeed", 0.1, 1, 3.5, "Spike arm speed") -- T-077, T-078 max 3.5
add("Animation", "Anim.SpikeWindupFirst", 0.05, 0, 1, "Spike wind-up at cock blend") -- T-078
add("Animation", "Anim.SpikeWindupFirstArm", 0.05, 0, 1, "Spike arm wind-up at cock blend") -- T-184
add("Animation", "Anim.SpikeWindupTime", 0.01, 0.15, 1.5, "Spike wind-up full (s)") -- T-078
add("Animation", "Anim.LandMinAir", 0.01)
add("Animation", "Anim.LandScale.RefVy", 1, 20, 150, "Landing scale: ref impact (studs/s)") -- T-181
add("Animation", "Anim.LandScale.Min", 0.05, 0, 1, "Landing scale: min") -- T-181
add("Animation", "Anim.LandScale.Max", 0.05, 1, 2, "Landing scale: max") -- T-181
add("Animation", "Anim.LandScale.SpikeMul", 0.05, 1, 2, "Landing scale: spike x") -- T-181
add("Animation", "Anim.FootPin.Reach", 0.01, 0.8, 1, "Foot pin: max leg reach") -- T-181
add("Animation", "Anim.FootPin.MaxDrop", 0.05, 0, 1.5, "Foot pin: max hip drop") -- T-268 B1
add("Animation", "Anim.ReceiveRecoil.Peak", 0.01, 0.02, 0.2, "Receive recoil: peak after contact (s)") -- T-198
add("Animation", "Anim.ReceiveRecoil.Recover", 0.01, 0.05, 0.4, "Receive recoil: gone after contact (s)") -- T-198
add("Animation", "Anim.ReceiveRecoil.Shoulders", 1, 0, 60, "Receive recoil: platform back (deg)") -- T-198
add("Animation", "Anim.ReceiveRecoil.Elbows", 1, 0, 45, "Receive recoil: forearms fold (deg)") -- T-198
add("Animation", "Anim.ReceiveRecoil.Trunk", 1, 0, 30, "Receive recoil: trunk back (deg)") -- T-198
add("Animation", "Anim.ReceiveRecoil.RootBack", 0.01, 0, 0.5, "Receive recoil: root back (studs)") -- T-198
add("Animation", "Anim.ReceiveRecoil.RootDown", 0.01, 0, 0.3, "Receive recoil: root dip (studs)") -- T-198
add("Animation", "Anim.ReceiveRecoil.Knees", 1, 0, 30, "Receive recoil: knee bend (deg)") -- T-198
add("Animation", "Anim.ReceiveRecoil.SlideBack", 0.05, 0, 0.5, "Receive recoil: slide (studs)") -- T-198 pt 2
add("Animation", "Anim.ReceiveContact.LungeReach", 0.1, 0, 3, "Receive contact: lunge reach (studs)") -- T-202
add("Animation", "Anim.ReceiveContact.HipShift", 0.05, 0, 1.5, "Receive contact: hip shift (studs)") -- T-202
add("Animation", "Anim.ReceiveContact.MaxLean", 1, 0, 25, "Receive contact: spine lean (deg)") -- T-202
add("Animation", "Anim.ReceiveContact.SlideMax", 0.05, 0, 0.6, "Receive contact: foot slide (studs)") -- T-202
add("Animation", "Anim.ReceiveContact.CheatMax", 0.05, 0, 0.8, "Receive contact: ball cheat (studs)") -- T-202
add("Animation", "Anim.ReceiveContact.CheatLead", 0.005, 0, 0.15, "Receive contact: cheat ease-in (s)") -- R-206
add("Animation", "Anim.ReceiveContact.SideTime", 0.005, 0, 0.15, "Receive contact: side cheat out (s)") -- R-206
add("Animation", "Anim.ReceiveContact.HalfLife", 0.005, 0.01, 0.15, "Receive contact: spring half-life (s)") -- T-202
add("Animation", "Anim.ReceiveContact.IkLead", 0.01, 0.1, 0.6, "Receive contact: IK lead (s)") -- T-202
add("Animation", "Anim.ReceiveContact.IkFull", 0.01, 0, 0.3, "Receive contact: IK full before (s)") -- T-202
add("Animation", "Anim.ReceiveContact.IkRelease", 0.01, 0.05, 0.5, "Receive contact: IK release (s)") -- T-202
add("Animation", "Anim.ReceiveContact.DigBias", 1, 0, 15, "Receive contact: dig normal up (deg)") -- T-202
add("Animation", "Anim.ReceiveContact.On", 1, 0, 1, "Receive contact: forearm platform (1 = on)") -- T-202
add("Animation", "Anim.ReceiveContact.LungeHip", 0.05, 0, 1, "Receive contact: lunge share on the hips") -- T-202 2b
add("Animation", "Anim.ReceiveContact.DropMax", 0.05, 0, 1.4, "Receive contact: hip drop max (studs)") -- T-202 2b
add("Animation", "Anim.ReceiveContact.StepOut", 0.05, 1, 2, "Receive contact: near foot step x shift") -- T-202 2b
add("Animation", "Anim.ReceiveContact.LegFlat", 0.05, 1, 1.8, "Receive contact: far leg spread (studs)") -- T-202 2b
add("Animation", "Anim.ReceiveContact.BodyRelease", 0.01, 0.05, 0.8, "Receive contact: body release (s)") -- T-202 2b
add("Animation", "Anim.ReceiveContact.StepReach", 0.05, 0, 2, "Receive contact: step-in / sit-back (studs)") -- R-205
add("Animation", "Anim.ReceiveContact.PassRise", 0.25, 0, 8, "Receive contact: nominal pass rise (up : 1)") -- T-202
add("Animation", "Anim.ReceiveContact.Travel", 0.1, 0, 5, "Receive contact: shuffle travel cap (studs)") -- T-208
add("Animation", "Anim.ReceiveContact.Rigid", 1, 0, 1, "Receive contact: rigid platform (1 = on)") -- T-208 part A
add(
	"Animation",
	"Anim.ReceiveContact.OneStepClose",
	1,
	0,
	1,
	"Receive contact: one-step balls step-close (1 = on)"
) -- A-216 item 2
add("Animation", "Anim.ReceiveContact.TiltMax", 1, 0, 40, "Receive contact: platform tilt max (deg)") -- T-208 item 2
add("Animation", "Anim.ReceiveContact.TiltSide", 1, 0, 25, "Receive contact: ball-side-up tilt (deg)") -- A-214
add("Animation", "Anim.ReceiveContact.TiltIn", 0.01, 0, 0.5, "Receive contact: tilt ease in / out (s)") -- A-214
add(
	"Animation",
	"Anim.ReceiveContact.PelvisRoll",
	1,
	0,
	20,
	"Receive contact: pelvis roll, near hip down (deg)"
) -- A-214
add(
	"Animation",
	"Anim.ReceiveContact.ElbowSet",
	1,
	0,
	20,
	"Receive contact: rigid elbow bend at contact (deg)"
) -- A-217
add(
	"Animation",
	"Anim.ReceiveContact.ElbowFrom",
	0.01,
	0,
	1.2,
	"Receive contact: elbows start straightening (s before tc)"
) -- A-217
add("Animation", "Anim.ReceiveContact.ElbowBy", 0.01, 0, 0.6, "Receive contact: elbows set by (s before tc)") -- A-217
add(
	"Animation",
	"Anim.ReceiveContact.HipStep",
	0.5,
	0,
	24,
	"Receive contact: rigid hips' Root move cap (studs/s)"
) -- A-217
add(
	"Animation",
	"Anim.ReceiveContact.LegRate",
	30,
	120,
	1440,
	"Receive contact: leg joints' turn cap (deg/s)"
) -- A-219
add("Animation", "Anim.ReceiveContact.TcEase", 0.01, 0, 0.2, "Receive contact: tc switch ease (s)") -- T-202 2d
add("Animation", "Anim.ReceiveContact.TcJump", 0.005, 0, 0.1, "Receive contact: tc switch threshold (s)") -- T-202 2d
add(
	"Animation",
	"Anim.ReceiveContact.TcEaseGain",
	0.5,
	0,
	10,
	"Receive contact: tc switch ease per s of switch"
) -- A-253
add("Animation", "Anim.ReceiveContact.TcEaseMax", 0.01, 0, 0.5, "Receive contact: tc switch ease cap (s)") -- A-253
add(
	"Animation",
	"Anim.ReceiveContact.ReplantShare",
	0.05,
	0,
	1,
	"Receive contact: fallback re-plant share of hip room"
) -- A-255
add(
	"Animation",
	"Anim.ReceiveContact.ShuffleTime",
	0.01,
	0.2,
	1.2,
	"Receive contact: shuffle needs (s to contact)"
) -- T-208
add("Animation", "Anim.ReceiveContact.ShuffleStep", 0.01, 0.05, 0.4, "Receive contact: shuffle step time (s)") -- T-208
add(
	"Animation",
	"Anim.ReceiveContact.StepStop",
	0.01,
	0,
	0.3,
	"Receive contact: feet still before contact (s)"
) -- T-208
add("Animation", "Anim.ReceiveContact.CatchUp", 0.01, 0.1, 1.0, "Receive contact: step back time (s)") -- T-208 part A
add("Animation", "Anim.HeelPlantTime", 0.01)
add("Animation", "Anim.ApproachStep.On", 1, 0, 1, "Approach charge: step-close (1 = on)") -- T-211 part A
add("Animation", "Anim.ApproachStep.PlantTime", 0.01, 0, 0.3, "Approach charge: left foot down at (s)") -- T-211 part A
add("Animation", "Anim.ApproachStep.HeelRelease", 0.01, 0, 0.2, "Approach charge: heel plant release (s)") -- T-211 part A
add("Animation", "Anim.ApproachStep.CatchUpRate", 30, 120, 2880, "Approach charge: run catch-up (deg/s)") -- T-211 part A
add(
	"Animation",
	"Anim.ApproachStep.SwingClear",
	0.01,
	0,
	0.2,
	"Charge: sole clearance under the floor (studs)"
) -- T-211 part A, A-247
add("Animation", "Anim.ServeTossRefuseGrace", 0.05, 0.1, 1, "Refused toss: grace (s)") -- R-139
add("Animation", "Anim.ServeTossRefuseMargin", 0.05, 0, 1, "Refused toss: margin over the round trip (s)") -- R-199
add("Animation", "Anim.LookRate", 0.5)
add("Animation", "Anim.Shuffle.SettleTime", 0.01, nil, nil, "Shuffle settle (s)") -- T-053
add("Animation", "Anim.Shuffle.CycleLength", 0.2, nil, nil, "Shuffle cycle (studs)")
add("Animation", "Anim.Shuffle.FadeSpeed", 0.2, nil, nil, "Shuffle fade speed")
add("Animation", "Anim.Shuffle.StanceFraction", 0.01, 0.15, 0.5, "Shuffle stance share") -- R-020
add("Animation", "Anim.Shuffle.KneeLift", 1, nil, nil, "Shuffle knee lift")
add("Animation", "Anim.Shuffle.SideStanceFraction", 0.01, 0.15, 0.5, "Shuffle side stance share") -- R-020
add("Animation", "Anim.Shuffle.RootBob", 0.01, nil, nil, "Shuffle bob")
add("Animation", "Anim.Breath.Rate", 0.05, 0.2, 2, "Breath rate (Hz)") -- T-055
add("Animation", "Anim.Breath.Inhale", 0.05, 0.1, 0.9, "Breath inhale share")
add("Animation", "Anim.Breath.WaistLift", 0.5, 0, 15, "Breath trunk lift")
add("Animation", "Anim.Breath.NeckLift", 0.5, 0, 10, "Breath head lift")
add("Animation", "Anim.Breath.Shrug", 0.01, 0, 0.3, "Breath shrug")
add("Animation", "Anim.Breath.RootBob", 0.01, 0, 0.15, "Breath bob")
add("Animation", "Anim.Breath.ShoulderComp", 0.5, -20, 20, "Breath shoulder comp")
add("Animation", "Anim.Breath.ElbowComp", 0.5, -20, 20, "Breath elbow comp")
add("Animation", "Anim.Breath.FullRate", 0.05, 0.2, 2, "Breath rate at full stamina (Hz)") -- T-186 §6
add("Animation", "Anim.JointOffsetMax", 0.05, 0, 1, "Joint offset max (studs)") -- R-209 item 3
add("Animation", "Anim.HighReceive.On", 1, 0, 1, "High receive: hands layer on (1) / off (0)") -- T-213 part A
add("Animation", "Anim.HighReceive.HandsY", 0.05, 0, 2, "High receive: hands from (studs above root)") -- T-213
add("Animation", "Anim.HighReceive.HardHandsY", 0.05, 0, 2, "High receive: hard ball hands from (studs)") -- T-213
add("Animation", "Anim.HighReceive.Hysteresis", 0.01, 0, 0.3, "High receive: switch hysteresis (studs)") -- T-213
add("Animation", "Anim.HighReceive.Blend", 0.01, 0.1, 0.4, "High receive: switch blend (s)") -- T-213
add("Animation", "Anim.HighReceive.BackMax", 0.05, 0, 1, "High receive: step back max (studs)") -- T-213
add("Animation", "Anim.HighReceive.BackBehind", 0.05, 0, 2, "High receive: step back, ball behind (studs)") -- T-213
add("Animation", "Anim.HighReceive.HeadClear", 0.05, 1, 2.5, "High receive: ball from head centre (studs)") -- T-213
add("Animation", "Anim.HighReceive.ClearMax", 0.05, 0, 2.5, "High receive: step back cap (studs)") -- T-213
add("Animation", "Anim.HighReceive.SideMax", 0.05, 0, 1.5, "High receive: hips toward a side ball (studs)") -- T-213
add("Animation", "Anim.HighReceive.TiltMax", 1, 0, 40, "High receive: trunk tilt to a side ball (deg)") -- R-215
add("Animation", "Anim.HighReceive.TiltFrom", 0.05, 0, 2.5, "High receive: trunk tilt from |x| (studs)") -- R-215
add("Animation", "Anim.HighReceive.TiltFull", 0.05, 0, 3, "High receive: trunk tilt full at |x| (studs)") -- R-215
add("Animation", "Anim.HighReceive.RiseFrom", 0.05, 1, 3.5, "High receive: rise from h (studs above root)") -- A-210
add("Animation", "Anim.HighReceive.RiseSpan", 0.05, 0.05, 1, "High receive: rise full over (studs of h)") -- A-210
add("Animation", "Anim.HighReceive.RiseMax", 0.05, 0, 1, "High receive: rise max (studs)") -- A-210
add("Animation", "Anim.HighReceive.PassPush", 0.05, 0, 1, "High receive: pass push (studs)") -- T-213
add("Animation", "Anim.HighReceive.DigPush", 0.05, 0, 1, "High receive: dig push (studs)") -- T-213
add("Animation", "Anim.HighReceive.PushTime", 0.01, 0.02, 0.2, "High receive: push time (s)") -- T-213
add("Animation", "Anim.HighReceive.ReachSide", 0.05, 0, 5, "High receive: hands within |x| (studs)") -- T-213 part A
add("Animation", "Anim.HighReceive.LetGo", 0.05, 0.1, 1, "High receive: hands let-go (s)") -- T-213 part A
add("Animation", "Anim.HighReceive.FootSpeed", 0.5, 2, 20, "High receive: stepping foot peak speed (studs/s)") -- T-213 part A
add("Animation", "Anim.HighReceive.StepSplit", 0.05, 0.5, 1, "High receive: step phase per foot (k)") -- T-213 part A
add("Animation", "Anim.HighReceive.StepLift", 0.02, 0, 0.6, "High receive: step lift (studs)") -- T-213 part A
add("Animation", "Anim.HighReceive.StepFull", 0.05, 0.05, 1.5, "High receive: full lift from travel (studs)") -- T-213 part A
add("Animation", "Anim.OwnBlockDedupe", 0.05, 0, 1, "Own resolved-block dedupe (s)") -- R-061
add("Animation", "Anim.OwnSpikeDedupe", 0.05, 0, 2, "Own resolved-spike dedupe (s)") -- R-062
add("Animation", "Anim.BotVelocitySmooth", 0.01, 0.01, 0.5, "Bot velocity smoothing (s)") -- T-088
add("Animation", "Anim.BotRenderDelay", 0.005, 0, 0.2, "Bot render delay (s)") -- T-091
add("Animation", "Anim.IdleMaxSpeed", 0.1, 0, 4, "Idle max speed") -- T-059
add("Animation", "Anim.IdleBreath.Rate", 0.01, 0.1, 2, "Idle breath rate (Hz)")
add("Animation", "Anim.IdleBreath.TiredRate", 0.01, 0.1, 3, "Idle breath tired rate (Hz)")
add("Animation", "Anim.IdleBreath.Inhale", 0.05, 0.1, 0.9, "Idle breath inhale share")
add("Animation", "Anim.IdleBreath.WaistLift", 0.5, -10, 10, "Idle breath chest lift")
add("Animation", "Anim.IdleBreath.WaistRise", 0.01, 0, 0.5, "Idle breath upper-body rise")
add("Animation", "Anim.IdleBreath.NeckLift", 0.5, -10, 10, "Idle breath head lift")
add("Animation", "Anim.IdleBreath.Shrug", 0.01, 0, 0.3, "Idle breath shrug")
add("Animation", "Anim.IdleBreath.LegRise", 0.01, 0, 0.6, "Idle breath rise from the legs")
add("Animation", "Anim.IdleBreath.ArmFlare", 0.5, 0, 30, "Idle breath arm flare")
add("Animation", "Anim.Flight.FullVy", 1, 20, 150, "Flight blend full speed") -- T-076
add("Animation", "Anim.Flight.Amp", 0.1, 0, 5, "Flight drift (deg)") -- T-076
add("Animation", "Anim.Flight.Rate", 0.05, 0.2, 3, "Flight drift rate (Hz)") -- T-076
add("Animation", "Anim.Flight.HingeRate", 0.5, 0, 40, "Flight knee / elbow flex (deg/s)") -- T-076
add("Animation", "Anim.Flight.HingeMax", 0.5, 0, 30, "Flight knee / elbow flex max") -- T-076
add("Animation", "Anim.Flight.Blend", 0.01, 0.01, 0.5, "Flight drift blend (s)") -- T-076
add("Animation", "Anim.IdleBreath.ArmLag", 0.01, 0, 0.5, "Idle breath arm lag (cycles)")
add("Animation", "Anim.ArmReach", 1, 0, 1, "Hands reach the ball (1 = on)") -- T-161
add("Animation", "Anim.SetDrive", 1, 0, 1, "Set pre-contact drive (1 = on)") -- T-210 part A
add("Animation", "Anim.BlockDrive", 1, 0, 1, "Block press before the touch (1 = on)") -- T-210 part A
add("Animation", "Anim.Reach.Lead", 0.01, 0.02, 0.3, "Hand reach lead (s)") -- T-161
add("Animation", "Anim.Reach.Release", 0.01, 0.02, 0.5, "Hand reach release (s)") -- T-161
add("Animation", "Anim.Reach.Slack", 0.1, 0, 4, "Hand reach sphere slack (studs)") -- A-172
add("Animation", "Anim.Reach.Lean", 1, 0, 10, "Lean toward the ball (deg)") -- A-172
add("Animation", "Anim.HitStopFrames", 1, 0, 8, "Hit-stop frames (0 = off)") -- T-162
add("Animation", "Feedback.Impact.Hold.Base", 0.5, 0, 6, "Spike hold base (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.PowerGain", 0.5, 0, 6, "Spike hold per power (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Cap", 1, 0, 10, "Hold cap (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Grade.perfect", 0.05, 0, 3, "Hold x perfect") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Grade.good", 0.05, 0, 3, "Hold x good") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Grade.late", 0.05, 0, 3, "Hold x late") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.SetPerfect", 1, 0, 4, "Perfect set hold (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Receive", 0.5, 0, 6, "Hard receive hold (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Teammate", 0.05, 0, 1, "Hold x teammate viewer") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Remote", 0.05, 0, 1, "Hold x remote viewer") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Block.stuff.Blocker", 1, 0, 8, "Stuff hold: blocker (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Block.stuff.Spiker", 1, 0, 8, "Stuff hold: spiker (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Block.soft.Blocker", 1, 0, 8, "Soft block hold: blocker (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Block.soft.Spiker", 1, 0, 8, "Soft block hold: spiker (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Block.joust.Blocker", 1, 0, 8, "Joust hold: blocker (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.Hold.Block.joust.Spiker", 1, 0, 8, "Joust hold: spiker (frames)") -- T-188 part C
add("Animation", "Feedback.Impact.EchoLate", 0.01, 0, 0.5, "Perfect sparkle echo limit (s)") -- T-188 part C
add("Animation", "Feedback.Impact.MashWindow", 0.01, 0, 1, "Anti-mash window (s)") -- T-188 part C
add("Animation", "Audio.Duck.Hold", 0.01, 0, 0.5, "Crowd duck hold (s)") -- T-189 part C
add("Animation", "Audio.Duck.Release", 0.01, 0, 0.5, "Crowd duck release (s)") -- T-189 part C
add("Animation", "Audio.Rally.BedTime", 0.1, 0, 5, "Crowd bed rise time (s)") -- T-199
add("Animation", "FlashLimit.MinGap", 0.01, 0.34, 2, "Flash min gap (s)") -- T-189 part C (never below the WCAG 0.34)
add("Animation", "FlashLimit.ReducedMinGap", 0.05, 0.34, 3, "Reduced flash min gap (s)") -- T-189 part C
add("Animation", "FlashLimit.ReducedIntensity", 0.05, 0, 1, "Reduced flash peak (x)") -- A-193
add("Animation", "CameraFeel.Push.Decay", 0.01, 0.04, 0.45, "Push kick decay (s)") -- T-189 part C
add("Animation", "Camera.FovTween", 0.05, 0, 2, "Sprint FOV tween (s)") -- T-255 part C
add("Animation", "Camera.Bob.Rate", 0.5, 0, 15, "Walk bob rate (rad/s)") -- T-255 part C
add("Animation", "Anim.RunCycle", 1, 0, 1, "Run cycle (1 = ours, 0 = Roblox run)") -- T-168.2
add("Animation", "Anim.Run.Stepped", 1, 0, 1, "Run stepped (1 = hold + snap)") -- T-168
add("Animation", "Anim.Run.StepTime", 0.005, 0.1, 0.6, "Run step time (s)") -- T-168
add("Animation", "Anim.Run.MinRate", 0.05, 0.1, 1, "Run slowest rate") -- T-168
add("Animation", "Anim.Run.MaxRate", 0.05, 1, 3, "Run fastest rate") -- T-168
add("Animation", "Anim.Run.SnapShare", 0.005, 0.01, 0.5, "Run snap share") -- T-168
add("Animation", "Anim.Run.SmoothShare", 0.05, 0.05, 0.95, "Run smooth share") -- T-168
add("Animation", "Anim.Run.Lift", 0.01, -0.3, 0.5, "Run foot skim (studs)") -- T-168
add("Animation", "Anim.Run.HipExtendMin", 1, -45, -30, "Run hip extension limit (deg)") -- T-168.S1; T-180 part 4: -45
add("Animation", "Anim.Run.Bob", 0.01, 0, 0.6, "Run hip fall per hold (studs)") -- T-180
add("Animation", "Anim.Run.BobEase", 0.1, 0.5, 4, "Run hip fall ease (exponent)") -- T-180
add("Animation", "Anim.Run.SwingTuck", 1, 0, 140, "Run snap knee tuck (deg)") -- T-180
add("Animation", "Anim.Run.SwingLift", 1, 0, 120, "Run snap high knee (deg)") -- T-180
add("Animation", "Anim.Run.RateExp", 0.05, 0.3, 1, "Run rate exponent") -- T-180
add("Animation", "Anim.RunSmear", 1, 0, 1, "Run smear (1 = on)") -- T-168.3
add("Animation", "Anim.Style.StepRate", 1, 0, 20, "Anime step rate (Hz, 0 = off)") -- T-169.1
add("Animation", "Anim.Style.HoldDrift", 0.01, 0, 1, "Anime hold drift") -- T-169.1
add("Animation", "Anim.Smear.Show", 0.005, 0, 0.2, "Run smear show (s)") -- T-168.3
add("Animation", "Anim.Smear.StreakLead", 0.005, 0, 0.2, "Run smear streak lead (s)") -- T-168.3
add("Animation", "Anim.Smear.Pad", 1, 0, 45, "Run smear hip arc pad (deg)") -- T-168.3
add("Animation", "Anim.Smear.MinSpan", 1, 10, 180, "Run smear shortest arc (deg)") -- T-168.3
add("Animation", "Anim.Smear.FootRadius", 0.05, 0.1, 2, "Run smear foot arc (studs)") -- T-168.3
add("Animation", "Anim.Smear.FootFrom", 1, 0, 180, "Run smear foot arc from (deg behind)") -- T-168.3
add("Animation", "Anim.Smear.FootTo", 1, 0, 180, "Run smear foot arc to (deg behind)") -- T-168.3
add("Animation", "Anim.Smear.StreakSpan", 1, 5, 90, "Run smear streak span (deg)") -- T-168.3
add("Animation", "Anim.Smear.WidthHead", 0.01, 0.01, 1, "Run smear width head (studs)") -- T-168.3
add("Animation", "Anim.Smear.WidthTail", 0.01, 0, 1, "Run smear width tail (studs)") -- T-168.3
add("Animation", "Anim.AccelLean.PerAccel", 0.01, 0, 0.36, "Accel lean per accel (deg per stud/s2)") -- T-182
add("Animation", "Anim.AccelLean.Max", 1, 0, 36, "Accel lean max (deg, 0 = off)") -- T-182
add("Animation", "Anim.AccelLean.Bank", 0.01, 0, 0.24, "Accel lean bank (deg per stud/s2)") -- T-182
add("Animation", "Anim.ContactSnap.MinRate", 0.05, 0.5, 1, "Contact snap: slowest approach (x)") -- T-185
add("Animation", "Anim.ContactSnap.MaxRate", 0.05, 1, 2, "Contact snap: fastest approach (x)") -- T-185
add("Animation", "Anim.AccelLean.Freq", 0.1, 0.75, 9, "Accel lean filter freq (Hz)") -- T-182
add("Animation", "Anim.AccelLean.Damp", 0.05, 0.1, 0.95, "Accel lean filter damping") -- T-182
add("Animation", "Anim.AccelLean.StopKnees", 1, -30, 0, "Accel lean stop knees (deg)") -- T-182
add("Animation", "Anim.AccelLean.Drag", 0.01, 0, 0.18, "Accel drag shoulders (deg per stud/s2)") -- T-182
add("Animation", "Anim.AccelLean.DragMax", 1, 0, 45, "Accel drag max (deg)") -- T-182
add("Animation", "Anim.AccelLean.HeadHold", 0.05, 0, 1, "Accel lean head hold (share)") -- T-182
add("Animation", "Anim.AccelLean.MaxDt", 0.01, 0.0625, 0.75, "Accel lean max frame (s)") -- T-182
add("Animation", "Anim.AccelLean.SnapSpeed", 1, 20, 240, "Accel lean snap speed (studs/s)") -- T-182
add("Animation", "Anim.BlockReadyArmFloor", 0.05, 0, 1, "Block ready arms floor at the net") -- T-186
add("Animation", "Anim.BlockOver.Lo", 0.05, -1, 2, "Block arms over: start (studs above tape)") -- T-186
add("Animation", "Anim.BlockOver.Hi", 0.05, 0, 3, "Block arms over: full (studs above tape)") -- T-186
add("Animation", "Anim.BlockOver.Rate", 0.5, 1, 17, "Block arms over: max rate (1/s)") -- T-186; A-230: 17 = the 720 deg/s guard
add("Animation", "Anim.Fx.Spike.BurstScale", 0.05, 0.5, 2, "Spike VFX size") -- T-194
add("Animation", "Anim.Fx.Spike.Life", 0.01, 0.1, 0.32, "Spike VFX fade (s)") -- T-194
add("Animation", "Anim.Fx.Spike.ChargeScale.Min", 0.05, 0.3, 1.5, "Spike VFX size at charge 0") -- T-196
add("Animation", "Anim.Fx.Spike.ChargeScale.Max", 0.05, 0.5, 2, "Spike VFX size at charge 1") -- T-196
add("Animation", "Anim.Fx.DistanceComp.Max", 0.1, 1, 3, "VFX far enlarge max") -- T-194
add("Animation", "Anim.Fx.AlignedAngle", 5, 0, 90, "VFX aligned-viewer angle (deg)") -- T-194
add("Animation", "Anim.Fx.Stillpoint.GrayTween", 0.01, 0, 0.5, "Stillpoint grey tween (s, 0 = snap)") -- T-194
add("Animation", "Anim.Fx.Stillpoint.RippleScale", 0.05, 0.5, 2, "Stillpoint ripple size") -- T-194
add("Animation", "Anim.Fx.Stillpoint.PickLife", 0.01, 0.1, 0.5, "Stillpoint pick ripple life (s)") -- T-194 part 3
add("Animation", "Anim.Fx.Stillpoint.PickSize", 0.5, 2, 14, "Stillpoint pick ripple size (studs)") -- T-194 part 3
add("Animation", "Anim.Fx.Stillpoint.ReleaseBurstScale", 0.05, 0.2, 1.5, "Stillpoint release burst size") -- T-196
add("Animation", "Anim.Fx.Trail.Width", 0.05, 0.1, 1.8, "Spike trail width (studs)") -- T-194
add("Animation", "Anim.Fx.Trail.Life", 0.01, 0.03, 0.4, "Spike trail life (s)") -- T-194
add("Animation", "Anim.Fx.Trail.Window", 0.05, 0.1, 1.5, "Spike trail window (s)") -- T-194
add("Animation", "Anim.Fx.Trail.MinSpeed", 1, 5, 75, "Spike trail min speed (studs/s)") -- T-194
add("Animation", "Anim.Fx.NearFade.Near", 0.5, 0, 12, "Ribbon near-camera hide (studs)") -- R-253
add("Animation", "Anim.Fx.NearFade.Span", 0.5, 0, 24, "Ribbon near-camera fade span (studs)") -- R-253
add("Animation", "Anim.Fx.Trail.Heavy.Power", 0.01, 0.5, 1.01, "Heavy spike trail from charge") -- T-188 part A slice 2
add("Animation", "Anim.Fx.Trail.Heavy.Width", 0.05, 1, 3, "Heavy spike trail width x") -- T-188 part A slice 2
add("Animation", "Anim.Fx.Trail.Heavy.Life", 0.05, 1, 2, "Heavy spike trail life x") -- T-188 part A slice 2
add("Animation", "Anim.Fx.Trail.Heavy.CrackleRate", 1, 0, 60, "Heavy spike crackle (/s)") -- T-188 part A slice 2
for _, which in { "Start", "End" } do
	for _, field in
		{
			"Lean",
			"Waist",
			"Neck",
			"FrontHip",
			"BackHip",
			"FrontShoulder",
			"BackShoulder",
			"BackArmCross",
			"FrontAnkle",
			"BackAnkle",
			"Wrists",
			"FrontArmOut", -- T-180
			"HipSplay", -- T-180
			"RootRoll", -- T-180
			"FrontElbow", -- T-180 part 5
			"FrontArmIn", -- T-180 part 5
		}
	do
		add("Animation", `Anim.Run.{which}.{field}`, 1, -180, 180, `Run {which} {field}`) -- T-168
	end
end
for _, name in
	{
		"Receive",
		"Set",
		"BackSet",
		"Takeoff",
		"ApproachTakeoff",
		"Landing",
		"SpikeLanding", -- T-184 part A (wired at the landing edge)
		"SplitStep",
		"SplitDrop", -- T-212 part A
		"Spike",
		"Feint",
		"BlockTakeoff",
		"BlockLanding",
		"BlockPress",
		"BlockRecoil", -- T-210 part A
		"BlockSoft", -- T-210 part A
		"RechargeDrop", -- T-186 part C slice 3 (§6)
		"ServeToss", -- T-070
		"Serve",
		"JumpServeToss",
	}
do
	add("Animation", `Anim.OneShots.{name}.Duration`, 0.01, nil, nil, `{name} anim (s)`)
end

-- T-067: Stillpoint (GDD 3.12b)
add("Techniques", "Techniques.Stillpoint.Cooldown", 5, 1, 270, "Stillpoint cooldown (s)")
add("Techniques", "Techniques.Stillpoint.PracticeCooldown", 0.5, 0.5, 30, "Stillpoint practice cooldown (s)")
add("Techniques", "Techniques.Stillpoint.FreezeTime", 0.1, 0.5, 6, "Stillpoint freeze (s)")
add("Techniques", "Techniques.Stillpoint.MapTween", 0.05, 0.05, 0.75, "Stillpoint map camera tween (s)") -- T-068
add("Techniques", "Techniques.Stillpoint.CellSize", 0.5, 0.5, 3, "Stillpoint map cell (studs)") -- T-068
add("Techniques", "Techniques.Stillpoint.MapBlockSafety", 0.01, 0, 0.5, "Stillpoint map block margin (studs)") -- R-050
add("Bots", "Bot.HumanLimits", 1, 0, 1, "Bot human-like limits (1 = old values on file)") -- T-116
add("Bots", "Bot.Reaction", 0.01, 0, 0.3, "Bot reaction at max (s; limits off)") -- T-116
add("Bots", "Bot.VirtualLatency", 0.01, 0, 0.25, "Bot one-way latency (s; limits off)") -- R-044
add("Bots", "Bot.ServeDelay", 0.1, 0.3, 5, "Bot serve delay (s)") -- T-082
add("Bots", "Bot.StillpointThinkMin", 0.1, 0, 1.5, "Bot Stillpoint think min (s)") -- T-082
add("Bots", "Bot.StillpointThinkMax", 0.1, 0, 1.8, "Bot Stillpoint think max (s)") -- T-082
add("Bots", "Bot.StillpointPickTie", 0.01, 0, 0.5, "Bot Stillpoint pick tie window (s)") -- T-083
add("Bots", "Bot.Difficulty", 0.05, 0, 1, "Sim bot difficulty (MatchSim / tools)") -- T-083; R-057: in game levelOf decides
add("Bots", "Bot.PracticeDifficulty", 0.05, 0, 1, "Opponent bots' difficulty (practice)") -- A-047
add("Bots", "Bot.ReadTemperature", 0.01, 0, 0.5, "Bot defence read temperature (s)") -- T-090
add("Bots", "Bot.AimTemperature", 0.01, 0, 0.5, "Bot attack aim temperature (s)") -- T-090
add("Bots", "Bot.AimCommit", 0.01, 0, 0.5, "Bot aim commit before contact (s)") -- A-054
add("Bots", "Bot.AimCommitPerLevel", 0.01, 0, 0.3, "Bot aim commit extra at difficulty 0 (s)") -- A-054
add("Bots", "Bot.AimTurn", 1, 0, 1, "Bot hitter turns toward its committed aim (1 = on)") -- T-173
add("Bots", "Bot.AimTurnMaxDeg", 1, 0, 60, "Bot hitter aim turn max (deg)") -- T-173
add("Bots", "Bot.AimTurnRate", 10, 0, 1440, "Bot hitter aim turn rate (deg/s)") -- T-173
add("Bots", "Bot.ReadNoise", 0.01, 0, 0.5, "Bot read noise at difficulty 0 (s)") -- T-090
add("Bots", "Bot.ReadSpreadTc", 0.01, 0, 0.5, "Bot read tc spread at difficulty 0 (s)") -- R-075
add("Bots", "Bot.BlockReaimEvery", 0.01, 0, 0.5, "Bot block re-read interval (s; 0 = off)") -- T-090 part 9
add("Bots", "Bot.ThreatRead", 1, 0, 1, "Bot block threat read: chargers + take-off re-plan + apes (1 = on)") -- T-148
add("Bots", "Bot.ThreatRetimeMin", 0.01, 0, 0.3, "Bot block take-off retime threshold (s)") -- T-148
add("Bots", "Bot.QuickCommit", 1, 0, 1, "Bot commit block on an early quick (1 = on)") -- A-151
add("Bots", "Bot.ChargedPeak", 1, 0, 1, "Bot block on a quick: charge as high as fits after arrival (1 = on)") -- R-184 / A-155
add(
	"Bots",
	"Bot.TakeoffJumpRead",
	1,
	0,
	1,
	"Bot read of an airborne hitter: contact on its seen jump (1 = on)"
) -- A-153(b)
add("Bots", "Bot.BlockWipeAware", 1, 0, 1, "Bot block: keep the ball below the box's wipe band (1 = on)") -- A-164 step 3
add(
	"Bots",
	"Bot.PlannedHitter",
	1,
	0,
	1,
	"Bot attack: the set plan's hitter takes the set when it can reach (1 = on)"
) -- R-192
add(
	"Bots",
	"Bot.SetPredictsHitter",
	1,
	0,
	1,
	"Bot set choice: value each set by the bot that will really hit it (1 = on)"
) -- A-178
add(
	"Bots",
	"Bot.BlockersFromSet",
	1,
	0,
	1,
	"Bot set choice: count blockers from the set's contact, not the pass (1 = on)"
) -- T-233
add(
	"Bots",
	"Bot.DirectionRead",
	1,
	0,
	1,
	"Bot block read: aim at the open cells / the hitter's facing (1 = on)"
) -- A-165
add(
	"Bots",
	"Bot.DirectionFacingDeg",
	1,
	0,
	45,
	"Bot block read: facing off the net by more than this is the aim (deg)"
) -- A-165
add("Bots", "Bot.QuickCommitLead", 0.01, 0, 1, "Bot quick commit: contact this early vs the set read (s)") -- A-151
add("Bots", "Bot.QuickCharging", 1, 0, 1, "Bot quick commit: only a charging hitter counts (1 = on)") -- A-151
add("Bots", "Bot.QuickNetDist", 0.5, 1, 20, "Bot quick commit: hitting root max off the net (studs)") -- A-151
add("Bots", "Bot.PartialBlock", 1, 0, 2, "Bot partial blocks (1 search, 2 fallback)") -- T-090 part 9c
add("Bots", "Bot.AirAccel", 8) -- T-104 part 0 (measured Humanoid air control)
add("Bots", "Bot.AirInputDelay", 1 / 240, 0, 0.1) -- T-104 part 0
add("Bots", "Bot.RunAttack", 1, 0, 1, "Bot running attacks (0 off)") -- T-104 part 1
add("Bots", "Bot.RunTie", 0.05, 0, 2) -- T-104 part 1
add("Bots", "Bot.ReceiveIntercept", 1, 0, 1, "Bot receive by the box (0 = old exact point)") -- R-063 fix 1
add("Bots", "Bot.TapeRead", 1, 0, 1, "Bot reads a tape ball past the tape (0 off)") -- R-104
add("Bots", "Bot.ReceiveBoxMargin", 0.05, 0, 2, "Bot receive box margin (studs)") -- R-063 fix 1
add("Bots", "Bot.AttackGridRandom", 1, 0, 1, "Bot attack plan: random tc-grid offset (0 off)") -- A-088 item 2
add("Bots", "Bot.ReceiveFrontBias", 0.05, 0, 2, "Bot receive: ball in front of the root (studs; 0 = nearest)") -- R-101
add("Bots", "Bot.BlockCoverWindow", 1, 0, 1, "Bot cover: dive window on a block rebound (0 off)") -- R-108
add("Bots", "Bot.AttackCoverWindow", 1, 0, 1, "Bot defence: dive window on a spike / feint (0 off)") -- R-110
add("Bots", "Bot.ReceiveFrontWait", 0.01, 0, 0.3, "Bot receive: front-sample wait (s; 0 = earliest)") -- A-091
add(
	"Bots",
	"Bot.ReceiveAtSweet",
	1,
	0,
	1,
	"Bot receive: press at the platform's sweet point (0 = at the box entry)"
) -- T-260
add("Bots", "Bot.ReceiveSweetBand", 0.1, 0, 3, "Bot receive: sweet height band (studs)") -- A-266
add("Bots", "Bot.DiveSearch", 1, 0, 2, "Bot dive search (0 off, 1 = no-receive dives, 2 = + vs receive)") -- R-063 fix 3
add("Bots", "Bot.CallPrevOwner", 1, 0, 1, "Bot ball call keeps the previous owner (0 off, 1 on)") -- R-069 fix 5
add(
	"Bots",
	"Bot.CommitMatch",
	1,
	0,
	2,
	"Bot take-off commit matches cells to defenders (0 off, 1 on, 2 runs only + leftover)"
) -- R-069 fix 3, A-194
add("Bots", "Bot.CoverHold", 1, 0, 1, "Bot committed cover holds through the dig (0 off, 1 on)") -- R-069 fix 4
add("Bots", "Bot.Reflex", 1, 0, 2, "Bot reflex press on an uncalled ball (0 off, 1 on, 2 + backup dive)") -- R-069 fix 2
add("Bots", "Bot.ReflexHorizon", 0.05, 0.2, 1.2, "Bot reflex look-ahead (s)") -- R-069 fix 2
add("Bots", "Bot.ReadRun", 1, 0, 1, "Bot reads running hitters (0 off)") -- T-104 part 1
add("Bots", "Bot.ReadRunGate", 1, 0, 1, "Bot read uses the hitter's run / stand gate (0 off)") -- R-093
add("Bots", "Bot.ReadTiming", 1, 0, 1, "Bot read: charge from the hitter's visible timing (0 = ReadCharge)") -- A-254
add("Bots", "Bot.ChargeSlowRun", 1, 0, 1, "Bot run-up: slow while charging (0 = sprint through)") -- T-253 part B slice 5
add("Bots", "Bot.RunKindVisible", 1, 0, 1, "Bot run / stand picked on the visible canonical grid (0 off)") -- R-109
add("Bots", "Bot.RunUpEndsAtTakeoff", 1, 0, 1, "Bot run-up ends at its take-off (0 = runs on after landing)") -- R-117
add("Bots", "Bot.RunSpeedTie", 0.01, 0, 0.6, "Bot running attack: spike quality tie") -- A-077 item 1
add("Bots", "Bot.RunRetryFull", 1, 0, 1, "Bot running attack: retry with a full spike (0 off)") -- A-077 item 1
add("Bots", "Bot.DescentSpike", 1, 0, 1, "Bot full spike: meet the ball in the float after the apex (1 = on)") -- T-234 / A-233
add("Bots", "Bot.BlockGlide", 1, 0, 1, "Bot block glide + lean (0 off)") -- T-104 part 2
add("Bots", "Bot.GlideKeep", 0.05, -2, 3, "Bot glide: square while margin >= (studs)") -- T-104 part 2
add("Bots", "Bot.GlideGain", 0.05, 0, 2, "Bot glide: side must beat square by (studs)") -- T-104 part 2
add("Bots", "Bot.GlideReadEvery", 0.01, 0.01, 0.5, "Bot glide in-air re-read interval (s)") -- T-104 part 2
add("Bots", "Bot.GlideNoise", 0.05, 0, 3, "Bot glide in-air read error (studs)") -- T-104 part 2
add("Bots", "Bot.MinBlockValue", 0.01, 0, 1, "Bot least lane share a block takes") -- T-090 part 9c
add("Bots", "Bot.CallDelay", 0.01, 0, 0.3, "Bot call delay: teammate plan change heard after (s)") -- T-097 part 1
add("Bots", "Bot.IntentSwitchGain", 0.01, 0, 0.3, "Bot intent switch: least extra odds mass") -- T-097 part 1
add("Bots", "Bot.IntentBoard", 1, 0, 1, "Bot defence from the intent board (1 = on)") -- T-097 part 2
add("Bots", "Bot.BlockStopShare", 0.01, 0, 1, "Bot intent board: block claim's share of a lane") -- A-103 (b)
add("Bots", "Bot.BlockStopShare2", 0.01, 0, 1, "Bot intent board: two blocks' share of a lane") -- A-114
add("Bots", "Bot.BoardCover", 1, 0, 1, "Bot intent board: block-cover claim (1 = on)") -- A-159
add("Bots", "Bot.CoverClaimMass", 0.01, 0, 1, "Bot intent board: block-cover claim value") -- A-159
add("Bots", "Bot.BoardPreDiveOwner", 1, 0, 1, "Bot intent board: pre-dive by the cell's owner only (1 = on)") -- A-159
add("Bots", "Bot.SetByTempo", 1, 0, 1, "Bot sets by tempo (1 = on)") -- T-096 part 3
add("Bots", "Bot.CallKeep", 0.1, 0, 4, "Bot called attack kept on the real set within (studs)") -- T-096 part 3
add("Bots", "Bot.CallEarly", 0.05, 0, 1, "Bot called attack's earliest contact before the tempo time (s)") -- T-096 part 3
add("Bots", "Bot.PinSlideMax", 0.5, 0, 16, "Bot tempo set: pin point slide toward the setter, max (studs)") -- T-096 part 3 step 3 (A-109)
add("Bots", "Bot.JumpSet", 1, 0, 1, "Bot setter jump sets when better (1 = on)") -- T-137
add("Bots", "Bot.Ape", 1, 0, 1, "Bots attack touch 2 when it pays (1 = on)") -- T-147
add("Bots", "Bot.ApeValue", 0.05, 0, 2, "Bot ape value at full quality, no blocker") -- T-147
add("Bots", "Bot.ApeTouchDiscount", 0.05, 0, 1, "Bot set value discount for its extra touch") -- T-147
add("Bots", "Bot.ApeMargin", 0.05, 0, 1, "Bot ape must beat the discounted set by") -- T-147
add("Bots", "Bot.ApeNetDist", 0.5, 0, 20, "Bot ape: contact at most this far from the net (studs)") -- T-147 / A-148
add("Bots", "Bot.ApeMaxBlockers", 1, 0, 3, "Bot ape: at most this many blockers can close (3 = no cap)") -- A-150 step 3
add("Bots", "Bot.AttackCal", 1, 0, 1, "Bot set / ape value = fitted kill share (1 = on)") -- T-158
for _, o in { "outside", "opposite", "middle", "pipe" } do
	add("Bots", `Bot.KillBase.{o}`, 0.01, 0, 1, `Bot calibrated kill share: {o} set, good pass`) -- T-158
end
for _, o in { "outside", "opposite", "pipe" } do
	add("Bots", `Bot.KillBaseBad.{o}`, 0.01, 0, 1, `Bot calibrated kill share: {o} set, bad pass`) -- T-158
end
for b = 0, 3 do
	add(
		"Bots",
		`Bot.BlockKeep.b{b}`,
		0.01,
		0,
		1,
		`Bot calibrated kill kept with {b}{if b == 3 then "+" else ""} blockers`
	) -- T-158
end
add("Bots", "Bot.ApeKill", 0.01, 0, 1, "Bot calibrated kill share of a full ape, no blocker") -- T-158
add("Bots", "Bot.JumpSetMaxPassOff", 0.5, 0, 30, "Bot jump set: pass off the setter target under (studs)") -- T-137
add("Bots", "Bot.JumpSetMaxMove", 0.5, 0, 30, "Bot jump set: setter travel to the jump spot under (studs)") -- T-137
add("Bots", "Bot.JumpSetReserve", 1, 0, 100, "Bot jump set: stamina left after jump + set") -- T-137
add("Bots", "Bot.JumpSetDriftSlack", 0.25, 0, 10, "Bot jump set: extra drift off the setter target (studs)") -- T-137
add("Bots", "Bot.BlockWipeShare", 0.1, 0, 1, "Bot block wipe-band lane share (x)") -- T-090 part 9c
add("Bots", "Bot.PreDiveMinP", 0.05, 0, 1, "Bot pre-dive min read probability") -- T-090
add("Bots", "Bot.PreDiveFromContact", 1, 0, 1, "Bot pre-dive: search the lane from its contact (1 = on)") -- T-231 (flipped)
add("Bots", "Bot.BackupSlack", 0.01, 0, 1, "Bot backup when owner slack under (s)") -- R-074
add("Bots", "Bot.BackupOffTarget", 0.5, 0, 40, "Bot backup when set this far off target (studs)") -- R-074
add("Bots", "Bot.ServePassScale", 0.5, 1, 40) -- T-102
add("Replay", "Replay.MaxRoundSeconds", 5, 10, 600, "Replay max round (s)") -- T-086
add("Replay", "Replay.TailSeconds", 0.1, 0, 5, "Replay tail after the point (s)") -- T-086
add("Replay", "Replay.SendBytesPerSecond", 2000, 8000, 200000, "Replay send rate (B/s)") -- T-086

TuneList.Entries = table.freeze(entries)

TuneList.Groups = table.freeze({
	"Arc (BallFeel)",
	"Receive",
	"Set",
	"Spike",
	"Feint",
	"Block",
	"Dive",
	"Hitboxes", -- T-111
	"Serve",
	"Jump",
	"Movement",
	"Stamina",
	"Practice balls",
	"Match", -- T-131
	"Zone",
	"HUD",
	"Ball (client draw)", -- R-164
	"Ball shadow (all touches)", -- T-154
	"Spawn (UX)", -- R-082
	"Animation",
	"Techniques",
	"Bots",
	"Replay",
})

TuneList.Pairs = table.freeze({
	{ low = "Spike.MinSpeed", high = "Spike.MaxSpeed" },
	{ low = "Receive.ShortDistance", high = "Receive.LongDistance" },
	{ low = "Set.ShortDistance", high = "Set.LongDistance" },
	{ low = "Set.MinSpeed", high = "Set.MaxSpeed" }, -- T-096 part 1b
	{ low = "Set.MinSpeed", high = "Set.MaxSpeedLevel" }, -- T-225
	{ low = "Set.MinSpeed", high = "Set.MaxSpeedMid" }, -- T-242
	{ low = "Jump.MinHeight", high = "Jump.MaxHeight" },
	{ low = "Jump.RunMinHeight", high = "Jump.RunMaxHeight" }, -- T-061
	{ low = "Serve.ShortDepth", high = "Serve.LongDepth" }, -- T-048
	{ low = "SelfToss.MinHeight", high = "SelfToss.MaxHeight" }, -- T-134
	{ low = "Feedback.Grade.PerfectCentre", high = "Feedback.Grade.GoodCentre" }, -- T-165
} :: { Pair })

TuneList.defaultOf = defaultOf

return TuneList
