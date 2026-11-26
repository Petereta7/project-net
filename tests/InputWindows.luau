--!strict
-- T-072 input-window matrix: every input x state transition, the input placed at −3 … +3 frames from the transition
-- (tests/InputSim). Each cell is judged:
--   "ok"     the expected action happened, once, within one frame of max(input, transition)
--   "design" a documented rule decides it (e.g. landing cancels a spike charge, the dive locks presses) — not a gap
--   "q"      an open question for the Architect (Q-014), not fixed here
--   "fail"   dropped input, double action, wrong action, or late > 1 frame
-- tests/InputWindows.spec.luau fails on any "fail"; `lune run tools/input_windows` prints the matrix.

local Sim = require("./InputSim")

local Windows = {}

Windows.T = 30 -- the transition frame in every scenario
Windows.OFFSETS = { -3, -2, -1, 0, 1, 2, 3 }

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

Windows.cases = {
	{
		id = "lmb_x_release",
		input = "PrimaryHit press",
		transition = "Space release (OnTakeoff -> FloorMaterial Air)",
		scenario = function(o)
			return {
				frames = 80,
				inputs = {
					press(0, "Jump"),
					release(T, "Jump"),
					press(T + o, "PrimaryHit"),
					release(T + 25, "PrimaryHit"),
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
				or onceAt(Sim.frames(r, "SpikeRelease"), T + 25, "swing")
		end,
	},
	{
		id = "lmb_x_release_rmb",
		input = "PrimaryHit press (RMB held)",
		transition = "Space release",
		scenario = function(o)
			return {
				frames = 80,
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
				-- T-052: on the floor in the stance the press is a receive; the take-off doesn't turn it into a spike.
				return none(Sim.framesAny(r, SPIKE_STARTS), "spike")
					or onceAt(Sim.frames(r, "ReceiveStart"), T + o, "receive charge")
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
				frames = 80,
				inputs = {
					press(0, "Jump"),
					press(5, "PrimaryHit"),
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
				frames = 80,
				airborneUntil = T,
				inputs = { press(T + o, "PrimaryHit"), press(T + 5, "Jump"), release(T + 15, "Jump") },
			}
		end,
		judge = function(o, r)
			if o < 0 then
				local v = onceAt(Sim.frames(r, "SpikeCancel"), T, "landing cancel")
				if v.status ~= "ok" then
					return v
				end
			end
			return onceAt(Sim.frames(r, "SpikeFromTakeoff"), T + 15, "spike at the next take-off")
		end,
	},
	{
		id = "lmb_x_landed_rmb",
		input = "PrimaryHit press (RMB held)",
		transition = "Landed",
		scenario = function(o)
			return {
				frames = 60,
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
				frames = 60,
				airborneUntil = T,
				inputs = { press(5, "PrimaryHit"), release(T + o, "PrimaryHit") },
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
				frames = 60,
				airborneUntil = 59,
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
			return { frames = 60, inputs = { press(T, "BumpStance"), press(T + o, "PrimaryHit") } }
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
				frames = 60,
				inputs = {
					press(5, "BumpStance"),
					press(10, "PrimaryHit"),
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
				frames = 70,
				airborneUntil = T,
				inputs = { press(T + o, "Jump"), release(T + 20, "Jump") },
			}
		end,
		judge = function(o, r)
			local v = onceAt(Sim.frames(r, "JumpCharge"), math.max(T, T + o), "jump charge")
			if v.status ~= "ok" then
				return v
			end
			return onceAt(r.jumps, T + 20, "jump")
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
				frames = 70,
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
			return { frames = 60, airborneUntil = T, inputs = { press(T + o, "Dive") } }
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
			return { frames = 80, inputs = { press(0, "Jump"), release(T, "Jump"), press(T + o, "Dive") } }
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
				frames = e + 40,
				inputs = { press(0, "Dive"), press(e + o, "Jump"), release(e + 20, "Jump") },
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
				frames = e + 40,
				inputs = {
					press(0, "Dive"),
					press(e + o, "BumpStance"),
					press(e + 5, "Jump"),
					release(e + 12, "Jump"),
				},
			}
		end,
		judge = function(_o, r)
			local e = Sim.DIVE_FRAMES
			if #r.jumps ~= 1 then
				return fail("no jump")
			end
			return if r.blockHeldAt[e + 20] then ok() else fail("block intent dropped")
		end,
	},
	{
		id = "lmb_x_diveend",
		input = "PrimaryHit press (RMB held)",
		transition = "dive end",
		scenario = function(o)
			local e = Sim.DIVE_FRAMES
			return {
				frames = e + 30,
				inputs = { press(0, "Dive"), press(e - 10, "BumpStance"), press(e + o, "PrimaryHit") },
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
			return { frames = e + 20, inputs = { press(0, "Dive"), press(e + o, "SetForward") } }
		end,
		judge = function(o, r)
			local e = Sim.DIVE_FRAMES
			if o < 0 then
				return if #Sim.frames(r, "Set") == 0
					then design("presses are locked during the dive (T-024)")
					else fail("set during the dive")
			end
			return onceAt(Sim.frames(r, "Set"), e + o, "set")
		end,
	},
	{
		id = "space_x_rechargeup",
		input = "Jump press (held)",
		transition = "Recharge release",
		scenario = function(o)
			return {
				frames = 70,
				inputs = {
					press(0, "Recharge"),
					press(T + o, "Jump"),
					release(T, "Recharge"),
					release(T + 20, "Jump"),
				},
			}
		end,
		judge = function(o, r)
			local v = onceAt(Sim.frames(r, "JumpCharge"), math.max(T, T + o), "jump charge")
			if v.status ~= "ok" then
				return v
			end
			return onceAt(r.jumps, T + 20, "jump")
		end,
	},
	{
		id = "lmb_x_servehold",
		input = "PrimaryHit press",
		transition = "serve ball given (NetServeHold)",
		scenario = function(o)
			return {
				frames = 60,
				holdingServe = { from = T, to = 60 },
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
				frames = 60,
				holdingServe = { from = 0, to = T },
				ownToss = { from = T, to = 60 },
				inputs = { press(2, "PrimaryHit"), release(4, "PrimaryHit"), press(T + o, "PrimaryHit") },
			}
		end,
		judge = function(o, r)
			local tosses = Sim.frames(r, "TossFloater")
			if o < 0 then
				if #tosses == 2 then
					return {
						status = "q",
						note = "2nd press before the toss arrives re-sends the toss (Q-014)",
					}
				end
				return fail("tosses " .. #tosses)
			end
			return onceAt(Sim.frames(r, "TryServe"), T + o, "serve hit press")
		end,
	},
} :: { Case }

export type Cell = { offset: number, status: string, note: string? }
export type Row = { case: Case, cells: { Cell } }

function Windows.evaluate(): { Row }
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
