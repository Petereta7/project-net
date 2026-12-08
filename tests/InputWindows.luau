--!strict
-- T-072 input-window matrix: every input x state transition, the input placed at −3 … +3 frames from the transition
-- (tests/InputSim). Each cell is judged:
--   "ok"     the expected action happened, once, within one frame of max(input, transition)
--   "design" a documented rule decides it (e.g. landing cancels a spike charge, the dive locks presses) — not a gap
--   "q"      an open question for the Architect (Q-014), not fixed here
--   "fail"   dropped input, double action, wrong action, or late > 1 frame
-- tests/InputWindows.spec.luau fails on any "fail"; `lune run tools/input_windows` prints the matrix.

local Config = require("../src/shared/Config")
local Sim = require("./InputSim")
local Zone = require("../src/shared/Zone")

local Windows = {}

Windows.T = 30 -- the transition frame in every scenario (30 frames at 60 fps; Sim.frames60(30) at other rates)
Windows.OFFSETS = { -3, -2, -1, 0, 1, 2, 3 }
Windows.RATES = { 30, 60, 144 } -- T-079 class F

-- T-079: every duration in a scenario is written in 60 fps frames and goes through D (whole frames at Sim.FPS);
-- the offset `o` is raw frames at every rate.
local D = Sim.frames60
local T = Windows.T
local SPIKE_STARTS = { "SpikeStart", "SpikeStartTakeoffPress", "SpikeFromTakeoff" }

export type Verdict = { status: string, note: string? }
export type Case = {
	id: string,
	input: string,
	transition: string,
	applies: ((o: number) -> boolean)?,
	scenario: (o: number) -> Sim.Scenario,
	judge: (o: number, r: Sim.Result) -> Verdict,
}

local function ok(): Verdict
	return { status = "ok" }
end
local function design(note: string): Verdict
	return { status = "design", note = note }
end
local function fail(note: string): Verdict
	return { status = "fail", note = note }
end

local function press(f: number, a: string): Sim.Input
	return { frame = f, action = a, down = true }
end
local function release(f: number, a: string): Sim.Input
	return { frame = f, action = a, down = false }
end

-- exactly one frame in `frames`, within one frame of `want`
local function onceAt(frames: { number }, want: number, what: string): Verdict
	if #frames == 0 then
		return fail(what .. " dropped")
	elseif #frames > 1 then
		return fail(string.format("%s x%d (double)", what, #frames))
	elseif frames[1] < want or frames[1] - want > 1 then
		return fail(string.format("%s at %+d frames (want %+d)", what, frames[1] - T, want - T))
	end
	return ok()
end

local function none(frames: { number }, what: string): Verdict?
	if #frames > 0 then
		return fail(string.format("unexpected %s at %+d", what, frames[1] - T))
	end
	return nil
end

-- R-037: the Zone ends at real frame T. The touch request leaves on frame `f` with clientTime = the client's game time
-- at that frame; it arrives ZONE_LATENCY later and the server judges it at t = clamp(clientTime, recv − MaxRewind,
-- recv) (TouchService) with GetZoneMultipliers(player, t). The client predicts with Zone.activeAt(zoneUntil,
-- GameClock.now()) at the same frame (zoneUntil arrived long before). Both hitbox multipliers must agree.
local ZONE_LATENCY = 0.1
local function zoneAgree(frames: { number }, what: string): Verdict
	if #frames ~= 1 then
		return fail(string.format("%s x%d", what, #frames))
	end
	local cfg = Config.Zone :: any
	local z = Zone.new(cfg)
	z.activeUntil = T * Sim.DT -- the Zone ends exactly at frame T
	local clientTime = frames[1] * Sim.DT
	local clientMult = Zone.multipliersAt(cfg, Zone.activeUntilAt(z, 0), clientTime).hitbox
	local recv = clientTime + ZONE_LATENCY
	local judged = math.clamp(clientTime, recv - Config.Net.MaxRewind, recv)
	local serverMult = Zone.multipliers(z, judged).hitbox
	if clientMult ~= serverMult then
		return fail(string.format("%s: client hitbox x%.2f, server x%.2f", what, clientMult, serverMult))
	end
	return ok()
end

Windows.cases = {
	{
		id = "lmb_x_release",
		input = "PrimaryHit press",
		transition = "Space release (OnTakeoff -> FloorMaterial Air)",
		scenario = function(o)
			return {
				frames = D(80),
				inputs = {
					press(0, "Jump"),
					release(T, "Jump"),
					press(T + o, "PrimaryHit"),
					release(T + D(25), "PrimaryHit"),
				},
			}
		end,
		judge = function(o, r)
			if #r.jumps ~= 1 then
				return fail("jumps " .. #r.jumps)
			end
			local v = onceAt(Sim.framesAny(r, SPIKE_STARTS), math.max(T, T + o), "spike charge")
			if v.status ~= "ok" then
				return v
			end
			return none(Sim.frames(r, "SpikeCancel"), "SpikeCancel")
				or onceAt(Sim.frames(r, "SpikeRelease"), T + D(25), "swing")
		end,
	},
	{
		id = "lmb_x_release_rmb",
		input = "PrimaryHit press (RMB held)",
		transition = "Space release",
		scenario = function(o)
			return {
				frames = D(80),
				inputs = {
					press(0, "BumpStance"),
					press(0, "Jump"),
					release(T, "Jump"),
					press(T + o, "PrimaryHit"),
				},
			}
		end,
		judge = function(o, r)
			if o < 0 then
				-- T-255 part C (1c, SPIKED): no stance from the Space press on, so a press while the jump charges is held
				-- from the ground (T-052): the spike charge starts at the take-off, never a receive. (Was: a receive in
				-- the stance, T-052.)
				return none(Sim.frames(r, "ReceiveStart"), "receive while the jump charges")
					or onceAt(Sim.frames(r, "SpikeFromTakeoff"), T, "spike charge at the take-off")
			end
			return none(Sim.frames(r, "ReceiveStart"), "receive in the take-off")
				or onceAt(Sim.framesAny(r, SPIKE_STARTS), T + o, "spike charge")
		end,
	},
	{
		id = "lmbup_x_air",
		input = "PrimaryHit release (held from the ground)",
		transition = "FloorMaterial -> Air",
		scenario = function(o)
			return {
				frames = D(80),
				inputs = {
					press(0, "Jump"),
					press(D(5), "PrimaryHit"),
					release(T - Sim.FLOOR_LAG, "Jump"),
					release(T + o, "PrimaryHit"),
				},
			}
		end,
		judge = function(o, r)
			local rel = T - Sim.FLOOR_LAG
			if T + o < rel then
				return none(Sim.framesAny(r, SPIKE_STARTS), "spike") or ok()
			end
			return none(Sim.frames(r, "SpikeCancel"), "SpikeCancel")
				or onceAt(Sim.frames(r, "SpikeRelease"), T + o, "swing")
		end,
	},
	{
		id = "lmb_x_landed",
		input = "PrimaryHit press (held on)",
		transition = "Landed (then a charged jump)",
		scenario = function(o)
			return {
				frames = D(80),
				airborneUntil = T,
				inputs = { press(T + o, "PrimaryHit"), press(T + D(5), "Jump"), release(T + D(15), "Jump") },
			}
		end,
		judge = function(o, r)
			if o < 0 then
				local v = onceAt(Sim.frames(r, "SpikeCancel"), T, "landing cancel")
				if v.status ~= "ok" then
					return v
				end
			end
			return onceAt(Sim.frames(r, "SpikeFromTakeoff"), T + D(15), "spike at the next take-off")
		end,
	},
	{
		id = "lmb_x_landed_rmb",
		input = "PrimaryHit press (RMB held)",
		transition = "Landed",
		scenario = function(o)
			return {
				frames = D(60),
				airborneUntil = T,
				inputs = { press(0, "BumpStance"), press(T + o, "PrimaryHit") },
			}
		end,
		judge = function(o, r)
			return onceAt(Sim.frames(r, "ReceiveStart"), math.max(T, T + o), "receive charge")
		end,
	},
	{
		id = "lmbup_x_landed",
		input = "PrimaryHit release (charging)",
		transition = "Landed",
		scenario = function(o)
			return {
				frames = D(60),
				airborneUntil = T,
				inputs = { press(D(5), "PrimaryHit"), release(T + o, "PrimaryHit") },
			}
		end,
		judge = function(o, r)
			-- +0: the release event comes before the render step that sees the floor, so it still swings (then the
			-- armed release whiffs on the floor).
			if o <= 0 then
				return onceAt(Sim.frames(r, "SpikeRelease"), T + o, "swing")
			end
			if #Sim.frames(r, "SpikeRelease") == 0 and #Sim.frames(r, "SpikeCancel") == 1 then
				return design("landing cancels the charge (GDD 3.6)")
			end
			return fail("expected the landing cancel")
		end,
	},
	{
		id = "rmb_x_spikestart",
		input = "BumpStance press",
		transition = "spike charge start (air)",
		scenario = function(o)
			return {
				frames = D(60),
				airborneUntil = D(59),
				inputs = { press(T, "PrimaryHit"), press(T + o, "BumpStance") },
			}
		end,
		judge = function(o, r)
			if o < 0 then
				if r.blockHeldAt[T] and #Sim.frames(r, "Feint") == 0 then
					return design("RMB before the charge = block (T-023); Q-014 asks")
				end
				return fail("expected block intent")
			end
			return onceAt(Sim.frames(r, "Feint"), T + o, "feint")
		end,
	},
	{
		id = "lmb_x_stance",
		input = "PrimaryHit press",
		transition = "stance enter (RMB press, floor)",
		scenario = function(o)
			return { frames = D(60), inputs = { press(T, "BumpStance"), press(T + o, "PrimaryHit") } }
		end,
		judge = function(o, r)
			return onceAt(Sim.frames(r, "ReceiveStart"), math.max(T, T + o), "receive charge")
		end,
	},
	{
		id = "lmbup_x_stanceup",
		input = "PrimaryHit release (receive charging)",
		transition = "stance exit (RMB release)",
		scenario = function(o)
			return {
				frames = D(60),
				inputs = {
					press(D(5), "BumpStance"),
					press(D(10), "PrimaryHit"),
					release(T, "BumpStance"),
					release(T + o, "PrimaryHit"),
				},
			}
		end,
		judge = function(o, r)
			if o < 0 then
				return onceAt(Sim.frames(r, "ReceiveRelease"), T + o, "receive")
			end
			if #Sim.frames(r, "ReceiveRelease") == 0 then
				return design("dropping the stance cancels the charge (T-015)")
			end
			return fail("receive after the stance ended")
		end,
	},
	{
		id = "space_x_landed",
		input = "Jump press",
		transition = "Landed",
		scenario = function(o)
			return {
				frames = D(70),
				airborneUntil = T,
				inputs = { press(T + o, "Jump"), release(T + D(20), "Jump") },
			}
		end,
		judge = function(o, r)
			local v = onceAt(Sim.frames(r, "JumpCharge"), math.max(T, T + o), "jump charge")
			if v.status ~= "ok" then
				return v
			end
			return onceAt(r.jumps, T + D(20), "jump")
		end,
	},
	{
		id = "space_x_takeoff",
		input = "Jump tap",
		transition = "own take-off frames",
		applies = function(o)
			return o >= 1
		end,
		scenario = function(o)
			return {
				frames = D(70),
				inputs = {
					press(0, "Jump"),
					release(T, "Jump"),
					press(T + o, "Jump"),
					release(T + o, "Jump"),
				},
			}
		end,
		judge = function(_o, r)
			return onceAt(r.jumps, T, "jump")
		end,
	},
	{
		id = "dive_x_landed",
		input = "Dive press",
		transition = "Landed",
		scenario = function(o)
			return { frames = D(60), airborneUntil = T, inputs = { press(T + o, "Dive") } }
		end,
		judge = function(o, r)
			return onceAt(r.dives, math.max(T, T + o), "dive")
		end,
	},
	{
		id = "dive_x_release",
		input = "Dive press",
		transition = "Space release",
		scenario = function(o)
			return { frames = D(80), inputs = { press(0, "Jump"), release(T, "Jump"), press(T + o, "Dive") } }
		end,
		judge = function(o, r)
			if o < 0 then
				return none(r.jumps, "jump") or onceAt(r.dives, T + o, "dive")
			end
			return none(r.dives, "dive while launching") or onceAt(r.jumps, T, "jump")
		end,
	},
	{
		id = "space_x_diveend",
		input = "Jump press",
		transition = "dive end",
		scenario = function(o)
			local e = Sim.DIVE_FRAMES
			return {
				frames = e + D(40),
				inputs = { press(0, "Dive"), press(e + o, "Jump"), release(e + D(20), "Jump") },
			}
		end,
		judge = function(o, r)
			local e = Sim.DIVE_FRAMES
			local frames = Sim.frames(r, "JumpCharge")
			if #frames ~= 1 or frames[1] < math.max(e, e + o) or frames[1] - math.max(e, e + o) > 1 then
				return fail("jump charge " .. #frames)
			end
			return if #r.jumps == 1 then ok() else fail("no jump")
		end,
	},
	{
		id = "rmb_x_diveend",
		input = "BumpStance press (held, then jump)",
		transition = "dive end",
		scenario = function(o)
			local e = Sim.DIVE_FRAMES
			return {
				frames = e + D(40),
				inputs = {
					press(0, "Dive"),
					press(e + o, "BumpStance"),
					press(e + D(5), "Jump"),
					release(e + D(12), "Jump"),
				},
			}
		end,
		judge = function(_o, r)
			local e = Sim.DIVE_FRAMES
			if #r.jumps ~= 1 then
				return fail("no jump")
			end
			return if r.blockHeldAt[e + D(20)] then ok() else fail("block intent dropped")
		end,
	},
	{
		id = "lmb_x_diveend",
		input = "PrimaryHit press (RMB held)",
		transition = "dive end",
		scenario = function(o)
			local e = Sim.DIVE_FRAMES
			return {
				frames = e + D(30),
				inputs = { press(0, "Dive"), press(e - D(10), "BumpStance"), press(e + o, "PrimaryHit") },
			}
		end,
		judge = function(o, r)
			local e = Sim.DIVE_FRAMES
			local frames = Sim.frames(r, "ReceiveStart")
			if #frames ~= 1 or frames[1] < math.max(e, e + o) or frames[1] - math.max(e, e + o) > 1 then
				return fail("receive charge " .. #frames)
			end
			return ok()
		end,
	},
	{
		id = "set_x_diveend",
		input = "SetForward press",
		transition = "dive end",
		scenario = function(o)
			local e = Sim.DIVE_FRAMES
			return { frames = e + D(20), inputs = { press(0, "Dive"), press(e + o, "SetForward") } }
		end,
		judge = function(o, r)
			-- R-032: a press in the last Dive.PressCarry of the recovery starts the charge on the dive-end frame (it was
			-- "design" = dropped at -3 ... -1 before)
			local e = Sim.DIVE_FRAMES
			return none(Sim.frames(r, "SetRelease"), "SetRelease")
				or onceAt(Sim.frames(r, "SetStart"), math.max(e, e + o), "set charge")
		end,
	},
	{
		-- R-032: a tap (press + release a frame later) around the dive end is one set, never lost or doubled
		id = "settap_x_diveend",
		input = "SetForward tap",
		transition = "dive end",
		scenario = function(o)
			local e = Sim.DIVE_FRAMES
			return {
				frames = e + D(20),
				inputs = { press(0, "Dive"), press(e + o, "SetForward"), release(e + o + 1, "SetForward") },
			}
		end,
		judge = function(o, r)
			local e = Sim.DIVE_FRAMES
			local v = onceAt(Sim.frames(r, "SetStart"), math.max(e, e + o), "set charge")
			if v.status ~= "ok" then
				return v
			end
			return onceAt(Sim.frames(r, "SetRelease"), math.max(e, e + o + 1), "set release")
		end,
	},
	{
		-- T-096 part 2: a set press inside the dive's hit window charges (a diving set); in the recovery it is locked.
		id = "set_x_divewindow",
		input = "SetForward press + release",
		transition = "dive hit window end",
		scenario = function(o)
			local w = Sim.DIVE_WINDOW_FRAMES
			return {
				frames = Sim.DIVE_FRAMES + D(10),
				inputs = { press(0, "Dive"), press(w + o, "SetForward"), release(w + o + 1, "SetForward") },
			}
		end,
		judge = function(o, r)
			local w = Sim.DIVE_WINDOW_FRAMES
			local starts, releases = Sim.frames(r, "SetStart"), Sim.frames(r, "SetRelease")
			local e = Sim.DIVE_FRAMES
			if o > 0 and (e - (w + o)) * Sim.DT <= Sim.PRESS_CARRY + 1e-9 then
				-- R-032: the sim's recovery is short, so at 30 fps w + 3 is already inside Dive.PressCarry of the end:
				-- the tap carries to the dive-end frame (one set there), never a set in the recovery
				local v = onceAt(starts, e, "carried set charge")
				if v.status ~= "ok" then
					return v
				end
				return onceAt(releases, e, "carried set release")
			end
			if o > 0 then
				if #starts == 0 and #releases == 0 then
					return design("presses are locked in the dive's recovery (T-024)")
				end
				return fail("set charge after the dive's hit window")
			end
			local v = onceAt(starts, w + o, "set charge")
			if v.status ~= "ok" then
				return v
			end
			return onceAt(releases, w + o + 1, "set release")
		end,
	},
	{
		id = "space_x_rechargeup",
		input = "Jump press (held)",
		transition = "Recharge release",
		scenario = function(o)
			return {
				frames = D(70),
				inputs = {
					press(0, "Recharge"),
					press(T + o, "Jump"),
					release(T, "Recharge"),
					release(T + D(20), "Jump"),
				},
			}
		end,
		judge = function(o, r)
			local v = onceAt(Sim.frames(r, "JumpCharge"), math.max(T, T + o), "jump charge")
			if v.status ~= "ok" then
				return v
			end
			return onceAt(r.jumps, T + D(20), "jump")
		end,
	},
	{
		id = "lmb_x_servehold",
		input = "PrimaryHit press",
		transition = "serve ball given (NetServeHold)",
		scenario = function(o)
			return {
				frames = D(60),
				holdingServe = { from = T, to = D(60) },
				inputs = { press(T + o, "PrimaryHit") },
			}
		end,
		judge = function(o, r)
			local tosses = Sim.frames(r, "TossFloater")
			if o < 0 then
				return if #tosses == 0
					then design("no ball yet: not a toss")
					else fail("toss before the ball")
			end
			return onceAt(tosses, T + o, "toss")
		end,
	},
	{
		id = "lmb_x_tosslive",
		input = "PrimaryHit press (2nd, the hit)",
		transition = "own toss drawn (hold cleared)",
		scenario = function(o)
			return {
				frames = D(60),
				holdingServe = { from = 0, to = T },
				ownToss = { from = T, to = D(60) },
				inputs = {
					press(D(2), "PrimaryHit"),
					release(D(4), "PrimaryHit"),
					press(T + o, "PrimaryHit"),
				},
			}
		end,
		judge = function(o, r)
			local tosses = Sim.frames(r, "TossFloater")
			if #tosses ~= 1 then -- R-127: a 2nd press before the toss's echo never re-sends the toss
				return fail("tosses " .. #tosses)
			end
			-- R-127 (A-042.2): before the echo the press arms the hit (TryServe) inside the latch, after it as before
			return onceAt(Sim.frames(r, "TryServe"), T + o, "serve hit press")
		end,
	},
	-- R-033 Fix 1: a toss press in the last air frames while holding the serve ball fires on the touchdown frame
	-- (Serve.TossLandBuffer); no spike charge or block in any cell.
	{
		id = "lmb_x_land_holding",
		input = "PrimaryHit press",
		transition = "Landed (holding the serve ball)",
		scenario = function(o)
			return {
				frames = D(60),
				airborneUntil = T,
				holdingServe = { from = 0, to = D(60) },
				inputs = { press(T + o, "PrimaryHit"), release(T + o + D(10), "PrimaryHit") },
			}
		end,
		judge = function(o, r)
			for _, e in SPIKE_STARTS do
				local v = none(Sim.frames(r, e), e)
				if v then
					return v
				end
			end
			for f, held in r.blockHeldAt do
				if held then
					return fail(string.format("block held at %+d", f - T))
				end
			end
			return onceAt(Sim.frames(r, "TossFloater"), math.max(T, T + o), "toss")
		end,
	},
	{
		id = "rmb_x_land_holding",
		input = "BumpStance press",
		transition = "Landed (holding the serve ball)",
		scenario = function(o)
			return {
				frames = D(60),
				airborneUntil = T,
				holdingServe = { from = 0, to = D(60) },
				inputs = { press(T + o, "BumpStance"), release(T + o + D(10), "BumpStance") },
			}
		end,
		judge = function(o, r)
			for _, e in SPIKE_STARTS do
				local v = none(Sim.frames(r, e), e)
				if v then
					return v
				end
			end
			for f, held in r.blockHeldAt do
				if held then
					return fail(string.format("block held at %+d", f - T))
				end
			end
			return onceAt(Sim.frames(r, "TossJump"), math.max(T, T + o), "toss")
		end,
	},
	-- T-067 Stillpoint freeze edges (standing rule 3). FZ = Sim.FREEZE_FRAMES; our accepted Technique1 at frame p
	-- freezes p + 1 … p + FZ.
	{
		id = "tech_x_spike_charge",
		input = "Technique1 press (airborne, ball in range)",
		transition = "spike-charge start (LMB press in the air)",
		scenario = function(o)
			return {
				frames = D(80) + Sim.FREEZE_FRAMES,
				airborneUntil = T + D(60),
				inputs = {
					press(T, "PrimaryHit"),
					release(T + D(20), "PrimaryHit"),
					press(T + o, "Technique1"),
				},
			}
		end,
		judge = function(o, r)
			local v = onceAt(Sim.frames(r, "TechniqueRequest"), T + o, "technique request")
			if v.status ~= "ok" then
				return v
			end
			v = onceAt(Sim.frames(r, "Freeze"), T + o, "freeze")
			if v.status ~= "ok" then
				return v
			end
			-- Exactly one of Stillpoint / spike: the swing never goes (the release is held back and the hitter is reset).
			local swing = none(Sim.framesAny(r, { "SpikeRelease", "Feint" }), "swing after the Stillpoint")
			if swing then
				return swing
			end
			if o < 0 then
				-- The LMB press falls inside the freeze: dropped by design.
				return none(Sim.framesAny(r, SPIKE_STARTS), "spike charge in the freeze")
					or onceAt(Sim.frames(r, "PressDropped"), T, "dropped press")
			end
			return onceAt(Sim.framesAny(r, SPIKE_STARTS), T, "spike charge")
		end,
	},
	{
		id = "tech_x_lmb_release",
		input = "Technique1 press (airborne, spike charging)",
		transition = "LMB release (the spike itself)",
		scenario = function(o)
			return {
				frames = D(80) + Sim.FREEZE_FRAMES,
				airborneUntil = T + D(60),
				inputs = {
					press(T - D(20), "PrimaryHit"),
					release(T, "PrimaryHit"),
					press(T + o, "Technique1"), -- listed last: at o = 0 the release is handled first
				},
			}
		end,
		judge = function(o, r)
			local v = onceAt(Sim.frames(r, "TechniqueRequest"), T + o, "technique request")
			if v.status ~= "ok" then
				return v
			end
			if o < 0 then
				-- Stillpoint first: the release lands in the freeze, is delivered after the hitter reset -> no swing.
				return none(Sim.frames(r, "SpikeRelease"), "swing after the Stillpoint")
					or onceAt(Sim.frames(r, "Freeze"), T + o, "freeze")
			end
			-- Spike first: the server refuses the Stillpoint (own_touch: the live ball is our spike).
			local swing = onceAt(Sim.frames(r, "SpikeRelease"), T, "swing")
			if swing.status ~= "ok" then
				return swing
			end
			return none(Sim.frames(r, "Freeze"), "freeze after our own spike")
				or design("spike first; Stillpoint rejected own_touch")
		end,
	},
	{
		id = "tech_x_landing",
		input = "Technique1 press (ball in range)",
		transition = "landing (FloorMaterial Air -> floor)",
		scenario = function(o)
			return {
				frames = D(80) + Sim.FREEZE_FRAMES,
				airborneUntil = T,
				inputs = { press(T + o, "Technique1") },
			}
		end,
		judge = function(o, r)
			local v = onceAt(Sim.frames(r, "TechniqueRequest"), T + o, "technique request")
			if v.status ~= "ok" then
				return v
			end
			if o < 0 then
				v = onceAt(Sim.frames(r, "Freeze"), T + o, "freeze")
				if v.status ~= "ok" then
					return v
				end
				-- Held mid-air for the freeze: the landing moves later by exactly the freeze. A press in the last airborne
				-- frame (o = -1): the freeze starts one frame after the press, when we have just landed, so we are held on
				-- the floor (the server accepted on the rewound airborne sample). R-038 starts the freeze at the press.
				if o == -1 then
					return if r.airborneAt[T]
						then fail("airborne at the freeze start?")
						else design("freeze 1 frame after the press: held on the floor (R-038)")
				end
				local land = T + Sim.FREEZE_FRAMES
				if not r.airborneAt[land - 1] or r.airborneAt[land] then
					return fail("landing not shifted by the freeze")
				end
				return ok()
			end
			return none(Sim.frames(r, "Freeze"), "freeze on the floor")
				or design("on the floor: rejected not_airborne")
		end,
	},
	{
		id = "touch_x_freeze_start",
		input = "PrimaryHit press (airborne; another player's Stillpoint)",
		transition = "freeze start",
		scenario = function(o)
			return {
				frames = D(60) + Sim.FREEZE_FRAMES,
				airborneUntil = D(300),
				freeze = { from = T, to = T + Sim.FREEZE_FRAMES },
				inputs = {
					press(T + o, "PrimaryHit"),
					release(T + o + D(10), "PrimaryHit"),
				},
			}
		end,
		judge = function(o, r)
			if o < 0 then
				-- Pressed before: the charge holds through the freeze, the held-back release swings at the unfreeze, once.
				return none(Sim.frames(r, "PressDropped"), "dropped press")
					or none(Sim.frames(r, "HitterReset"), "reset (not the hitter)")
					or (function()
						local v = onceAt(Sim.framesAny(r, SPIKE_STARTS), T + o, "spike charge")
						if v.status ~= "ok" then
							return v
						end
						return onceAt(
							Sim.frames(r, "SpikeRelease"),
							T + Sim.FREEZE_FRAMES,
							"swing at the unfreeze"
						)
					end)()
			end
			return none(Sim.framesAny(r, SPIKE_STARTS), "spike charge in the freeze")
				or none(Sim.frames(r, "SpikeRelease"), "swing")
				or design("pressed during the freeze: dropped by design")
		end,
	},
	{
		id = "touch_x_unfreeze",
		input = "PrimaryHit press (airborne; another player's Stillpoint)",
		transition = "unfreeze",
		scenario = function(o)
			return {
				frames = D(80),
				airborneUntil = D(300),
				freeze = { from = T - Sim.FREEZE_FRAMES + D(20), to = T },
				inputs = {
					press(T + o, "PrimaryHit"),
					release(T + o + D(10), "PrimaryHit"),
				},
			}
		end,
		judge = function(o, r)
			if o < 0 then
				return none(Sim.framesAny(r, SPIKE_STARTS), "spike charge in the freeze")
					or none(Sim.frames(r, "SpikeRelease"), "swing")
					or design("pressed during the freeze: dropped by design (press again)")
			end
			local v = onceAt(Sim.framesAny(r, SPIKE_STARTS), T + o, "spike charge")
			if v.status ~= "ok" then
				return v
			end
			return onceAt(Sim.frames(r, "SpikeRelease"), T + o + D(10), "swing")
		end,
	},
	-- R-037 Zone expiry edges (standing rule 3): the touch request at T + o, the Zone ending at T.
	{
		id = "receive_x_zone_end",
		input = "PrimaryHit release (receive, in stance)",
		transition = "Zone ends",
		scenario = function(o)
			return {
				frames = D(60),
				inputs = {
					press(0, "BumpStance"),
					press(T + o - D(10), "PrimaryHit"),
					release(T + o, "PrimaryHit"),
				},
			}
		end,
		judge = function(_o, r)
			return zoneAgree(Sim.frames(r, "ReceiveRelease"), "receive")
		end,
	},
	{
		id = "spike_x_zone_end",
		input = "PrimaryHit release (spike, airborne)",
		transition = "Zone ends",
		scenario = function(o)
			return {
				frames = D(60),
				airborneUntil = D(300),
				inputs = {
					press(T + o - D(10), "PrimaryHit"),
					release(T + o, "PrimaryHit"),
				},
			}
		end,
		judge = function(_o, r)
			return zoneAgree(Sim.frames(r, "SpikeRelease"), "spike")
		end,
	},
} :: { Case }

-- R-038 slice 2 (A-110 tests): T-067's Stillpoint freeze-edge rows again with the hitter's prediction on (the freeze
-- starts on the press frame, Sim `predictFreeze`). Charge start and LMB release judge the same way. The landing row
-- changes: a press in the last airborne frame (o = -1) used to freeze one frame late, on the floor; predicted, the
-- hitter is held in the air and lands exactly the freeze later, like every earlier press.
local function predicted(id: string, judge: ((o: number, r: Sim.Result) -> Verdict)?): Case
	local base: Case? = nil
	for _, c in Windows.cases do
		if c.id == id then
			base = c
		end
	end
	local b = base :: Case
	return {
		id = `{id}_predicted`,
		input = `{b.input}, predicted (R-038)`,
		transition = b.transition,
		applies = b.applies,
		scenario = function(o)
			local s = b.scenario(o)
			s.predictFreeze = true
			return s
		end,
		judge = judge or b.judge,
	}
end

local predictedRows: { Case } = {
	predicted("tech_x_spike_charge"),
	predicted("tech_x_lmb_release"),
	predicted("tech_x_landing", function(o, r)
		local v = onceAt(Sim.frames(r, "TechniqueRequest"), T + o, "technique request")
		if v.status ~= "ok" then
			return v
		end
		if o >= 0 then
			return none(Sim.frames(r, "Freeze"), "freeze on the floor")
				or design("on the floor: rejected not_airborne")
		end
		v = onceAt(Sim.frames(r, "Freeze"), T + o, "freeze")
		if v.status ~= "ok" then
			return v
		end
		if not r.frozenAt[T + o] then
			return fail("not frozen on the press frame")
		end
		if not r.airborneAt[T + o] then
			return fail("held on the floor")
		end
		local land = T + Sim.FREEZE_FRAMES
		if not r.airborneAt[land - 1] or r.airborneAt[land] then
			return fail("landing not shifted by the freeze")
		end
		return ok()
	end),
}
for _, c in predictedRows do
	table.insert(Windows.cases, c)
end

export type Cell = { offset: number, status: string, note: string? }
export type Row = { case: Case, cells: { Cell } }

-- `fps` defaults to 60. Sets the simulator's rate (left set afterwards; callers that care call Sim.setFps back).
function Windows.evaluate(fps: number?): { Row }
	Sim.setFps(fps or 60)
	T = D(30)
	Windows.T = T
	local rows = {}
	for _, c in Windows.cases do
		local cells = {}
		for _, o in Windows.OFFSETS do
			if c.applies and not c.applies(o) then
				table.insert(cells, { offset = o, status = "na" })
			else
				local v = c.judge(o, Sim.run(c.scenario(o)))
				table.insert(cells, { offset = o, status = v.status, note = v.note })
			end
		end
		table.insert(rows, { case = c, cells = cells })
	end
	return rows
end

Windows.SYMBOL = { ok = "✓", design = "d", q = "?", fail = "✗", na = "·" }

return Windows
