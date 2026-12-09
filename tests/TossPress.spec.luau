--!strict
-- R-249: the serve toss's ground check judged at the PRESS first (TouchMath.serveTossGroundedAt), then today's receipt
-- check unchanged. A toss pressed on the ground and followed by a Jump within about one uplink stands (how = "press");
-- airborne at both instants is refused as today; a press just before touchdown still goes through today's receipt
-- check + retry; no press sample (no reports, a bot) is today's path exactly.
-- Synthetic client streams: standing at STAND_Y, the toss pressed on a frame, Jump k frames later (root rising as the
-- lowest game jump under g 196.2, airborne flag from the launch frame), RootReports at most 60 Hz plus the take-off
-- edge (RootReportController's rule), sampled at 30 / 60 / 144 fps and 3 frame phases. The press sample is read from
-- the stream with HistoryStamp.rootAt / flagsAt at the press time, as ServeService.groundedRoot does.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local HistoryStamp = require("../src/shared/HistoryStamp")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local G = 196.2
local VY = math.sqrt(2 * G * Config.Jump.MinHeight)
local HIP, HALF = 2, 1
local SLACK = Config.Serve.TossGroundSlack
local STAND_Y = TouchMath.standingRootY(HIP, HALF)
local FPS = { 30, 60, 144 }
local PHASES = { 0, 1 / 3, 2 / 3 }
local UPLINKS = { 0.05, 0.1, 0.2 }
local EARLY_STATE = 0.2 -- the server Humanoid state flips this long before its interpolated root rises (R-245 evidence)
local L = HistoryStamp.limits(G)

-- The real root height at time t of a jump launched at `launch` (first airborne frame already risen).
local function rootY(t: number, launch: number): number
	local dt = t - launch
	if dt < 0 then
		return STAND_Y
	end
	return math.max(STAND_Y, STAND_Y + VY * dt - 0.5 * G * dt * dt)
end

-- Frame k's time at `fps`, phase `phase`.
local function frameT(k: number, fps: number, phase: number): number
	return (k + phase) / fps
end

-- The report stream from frame -40 to `lastFrame`: a frame reports when 1/60 s has passed since the last report or
-- the airborne flag changed (the take-off / touchdown edge). `launchFrame`: the first airborne frame; `landT`: from
-- this time on the body is grounded again (nil = never in the window).
local function stream(fps: number, phase: number, launchFrame: number, lastFrame: number, landT: number?)
	local s = HistoryStamp.new()
	local launch = frameT(launchFrame, fps, phase)
	local lastT, lastAir = -math.huge, nil :: boolean?
	for k = -40, lastFrame do
		local t = frameT(k, fps, phase)
		local air = k >= launchFrame and (landT == nil or t < landT)
		local y = if air then rootY(t, launch) else STAND_Y
		if t - lastT >= 1 / 60 - 1e-9 or air ~= lastAir then
			table.insert(s.reports, { time = t, cframe = CFrame.new(-61, y, 0), airborne = air })
			lastT, lastAir = t, air
		end
	end
	return s
end

-- The press sample as groundedRoot reads it: (pressGrounded, pressGap), (nil, nil) without a report at t.
local function pressSample(s: HistoryStamp.State, t: number, receiptGrounded: boolean): (boolean?, number?)
	local root = HistoryStamp.rootAt(s, t, L)
	if root == nil then
		return nil, nil
	end
	local airborne = HistoryStamp.flagsAt(s, t, L)
	local grounded = if airborne == nil then receiptGrounded else not airborne
	local gap = root.Position.Y - Court.FLOOR_Y
	return grounded, if gap <= HIP + HALF + SLACK then gap else nil -- the ray's reach: no hit past it
end

local function rayGap(y: number): number?
	local gap = y - Court.FLOOR_Y
	return if gap <= HIP + HALF + SLACK then gap else nil
end

local function functionBody(path: string, header: string): string
	local src = fs.readFile(path)
	local a = assert(string.find(src, header, 1, true), header .. " not found")
	local b = assert(string.find(src, "\nend\n", a, true), header .. " end not found")
	return string.sub(src, a, b)
end

local function has(s: string, needle: string): boolean
	return string.find(s, needle, 1, true) ~= nil
end

return function(test: (string, () -> ()) -> ())
	test(
		"R-249 press grounded + Jump 1 / 3 / 6 frames later x uplink x fps x phase -> accepted at the press",
		function()
			local rows, receiptRefused = 0, 0
			for _, fps in FPS do
				for _, phase in PHASES do
					for _, k in { 1, 3, 6 } do
						for _, up in UPLINKS do
							local pressFrame = 0
							local tp = frameT(pressFrame, fps, phase)
							local launch = frameT(pressFrame + k, fps, phase)
							local receipt = tp + up
							-- Every report up to the receipt (worst case for the press check: the take-off edge after the
							-- press is in the history, so flagsAt's "either" rule can see it).
							local s =
								stream(fps, phase, pressFrame + k, pressFrame + math.ceil((up + 0.3) * fps))
							-- The receipt as the review saw it: the Humanoid state already Jumping (it replicates
							-- ~EARLY_STATE ahead of the interpolated root), the newest report carried to now().
							local receiptGrounded = not (launch <= receipt + EARLY_STATE)
							local receiptRoot = HistoryStamp.rootAt(s, receipt, L)
							local receiptGap =
								rayGap(if receiptRoot then receiptRoot.Position.Y else rootY(receipt, launch))
							local pg, pgap = pressSample(s, tp, receiptGrounded)
							local label = string.format(
								"fps %d phase %.2f jump +%d frames uplink %.2f",
								fps,
								phase,
								k,
								up
							)
							expect.truthy(pg ~= nil, label .. ": a report covers the press")
							local ok, how, atPress = TouchMath.serveTossGroundedAt(
								pg,
								pgap,
								receiptGrounded,
								receiptGap,
								HIP,
								HALF,
								SLACK
							)
							expect.equal(ok, true, label .. ": accepted")
							expect.equal(how, "press", label .. ": how")
							expect.equal(atPress, true, label .. ": the standing Y from the press root")
							if
								not TouchMath.serveTossGrounded(receiptGrounded, receiptGap, HIP, HALF, SLACK)
							then
								receiptRefused += 1
							end
							rows += 1
						end
					end
				end
			end
			expect.equal(rows, 81, "row count")
			-- The receipt-only check (today, the mutant) refuses a real share of these rows: they are the bug.
			expect.truthy(receiptRefused >= 27, `receipt-only refuses {receiptRefused} of {rows}`)
		end
	)

	test("R-249 airborne at the press and at receipt -> refused as today", function()
		for _, fps in FPS do
			for _, phase in PHASES do
				for _, up in UPLINKS do
					local launchFrame = 0
					local launch = frameT(launchFrame, fps, phase)
					local tp = launch + 0.15 -- mid-jump (root ~5.6 studs up)
					local s = stream(fps, phase, launchFrame, math.ceil((0.15 + up + 0.1) * fps) + 1)
					local receipt = tp + up
					local pg, pgap = pressSample(s, tp, false)
					local label = string.format("fps %d phase %.2f uplink %.2f", fps, phase, up)
					expect.equal(pg, false, label .. ": press airborne")
					local ok, how, atPress = TouchMath.serveTossGroundedAt(
						pg,
						pgap,
						false,
						rayGap(rootY(receipt, launch)),
						HIP,
						HALF,
						SLACK
					)
					expect.equal(ok, false, label .. ": refused")
					expect.equal(how, nil, label .. ": no how")
					expect.equal(atPress, false, label .. ": not the press")
				end
			end
		end
	end)

	test("R-249 pressed 2 frames before touchdown -> today's receipt check + retry still accept", function()
		local flight = 2 * VY / G -- the jump's time in the air
		for _, fps in FPS do
			for _, phase in PHASES do
				local launchFrame = 0
				local launch = frameT(launchFrame, fps, phase)
				local landFrame = math.ceil(flight * fps - phase) -- the first frame at or after the touchdown
				local landT = frameT(landFrame, fps, phase)
				local tp = frameT(landFrame - 2, fps, phase)
				local s = stream(fps, phase, launchFrame, landFrame + 10, landT)
				local label = string.format("fps %d phase %.2f", fps, phase)
				local pg, pgap = pressSample(s, tp, true)
				expect.equal(pg, false, label .. ": airborne at the press")
				-- First check (receipt just before the touchdown is seen): both fail -> the retry waits.
				local ok1 = TouchMath.serveTossGroundedAt(pg, pgap, false, nil, HIP, HALF, SLACK)
				if not ok1 then
					expect.equal(
						TouchMath.serveTossGroundRetry(tp, tp + 1 / fps, Config.Serve.TossLandBuffer),
						true,
						label .. ": the retry waits"
					)
				end
				-- The re-check after the touchdown: the receipt state grounded -> today's "state".
				local ok, how, atPress =
					TouchMath.serveTossGroundedAt(pg, pgap, true, rayGap(STAND_Y), HIP, HALF, SLACK)
				expect.equal(ok, true, label .. ": accepted by the receipt check")
				expect.equal(how, "state", label .. ": today's how")
				expect.equal(atPress, false, label .. ": the standing Y from the receipt root")
				-- and the ray alone (state still Freefall) as today
				ok, how = TouchMath.serveTossGroundedAt(pg, pgap, false, HIP + HALF + 0.3, HIP, HALF, SLACK)
				expect.equal(ok, true, label .. ": ray")
				expect.equal(how, "ray", label .. ": ray how")
			end
		end
	end)

	test("R-249 no press sample (nil) -> today's serveTossGrounded exactly", function()
		local gaps: { number | false } =
			{ false, HIP + HALF, HIP + HALF + SLACK, HIP + HALF + SLACK + 0.01, 10 }
		for _, grounded in { true, false } do
			for _, g in gaps do
				local gap: number? = if g == false then nil else g :: number
				local wantOk, wantHow = TouchMath.serveTossGrounded(grounded, gap, HIP, HALF, SLACK)
				local ok, how, atPress =
					TouchMath.serveTossGroundedAt(nil, nil, grounded, gap, HIP, HALF, SLACK)
				local label = `grounded {grounded} gap {gap}`
				expect.equal(ok, wantOk, label .. ": ok")
				expect.equal(how, wantHow, label .. ": how")
				expect.equal(atPress, false, label .. ": not the press")
				-- a failing press sample is the same as none
				ok, how, atPress = TouchMath.serveTossGroundedAt(false, nil, grounded, gap, HIP, HALF, SLACK)
				expect.equal(ok, wantOk, label .. ": failed press -> ok as today")
				expect.equal(how, wantHow, label .. ": failed press -> how as today")
				expect.equal(atPress, false, label .. ": failed press -> receipt root")
			end
		end
		-- the press passes on its state alone or its ray alone
		local ok, how = TouchMath.serveTossGroundedAt(true, nil, false, nil, HIP, HALF, SLACK)
		expect.equal(ok, true, "press state")
		expect.equal(how, "press", "press state how")
		ok, how = TouchMath.serveTossGroundedAt(false, HIP + HALF + 0.2, false, nil, HIP, HALF, SLACK)
		expect.equal(ok, true, "press ray")
		expect.equal(how, "press", "press ray how")
		ok = TouchMath.serveTossGroundedAt(false, nil, false, nil, HIP, HALF, SLACK)
		expect.equal(ok, false, "nothing passes")
	end)

	test(
		"R-249 wiring: groundedRoot judges the press at tossStart, then the receipt; onToss computes t0 first",
		function()
			local path = "src/server/Services/ServeService.luau"
			local gr = functionBody(path, "local function groundedRoot(player: Actor, t0: number)")
			local press =
				assert(string.find(gr, "if bot then nil else RootReportService:RootAt(player, t0)", 1, true))
			local flags = assert(string.find(gr, "RootReportService:FlagsAt(player, t0)", 1, true))
			expect.truthy(
				has(gr, "if airborne == nil then receiptGrounded else not airborne"),
				"nil flag -> Humanoid state"
			)
			local receipt = assert(
				string.find(gr, "if bot then nil else RootReportService:RootAt(player, now())", 1, true)
			)
			local call = assert(string.find(gr, "TouchMath.serveTossGroundedAt(", 1, true))
			expect.truthy(
				press < receipt and flags < receipt and receipt < call,
				"press read, then receipt, then the check"
			)
			expect.truthy(
				has(
					gr,
					"TouchMath.serveTossGroundedAt(pressGrounded, pressGap, receiptGrounded, gap, hip, half, slack)"
				),
				"the helper's arguments"
			)
			expect.truthy(
				has(
					gr,
					"then not bot.airborne\n\t\telse PlayerStateService:IsGroundedState(humanoid:GetState())"
				),
				"receipt state as today"
			)
			expect.truthy(
				has(gr, "TouchMath.tossStandY(pressReported.Position.Y, pressHitY, hip, half)"),
				"press standing Y from the press ray"
			)
			local on = functionBody(path, "local function onToss(")
			local t0 = assert(
				string.find(
					on,
					"local t0 = if asPlayer then TouchMath.tossStart(clientTime, t, Config.Net.MaxRewind) else t",
					1,
					true
				)
			)
			local gcall = assert(string.find(on, "groundedRoot(player, t0)", 1, true))
			local retry = assert(string.find(on, "TouchMath.serveTossGroundRetry(", 1, true))
			local build =
				assert(string.find(on, "TouchMath.buildToss(based, standY, kind :: string, t0)", 1, true))
			expect.truthy(
				t0 < gcall and gcall < retry and retry < build,
				"t0, then the check, then the retry, the toss"
			)
			local _, count = string.gsub(on, "local t0 =", "")
			expect.equal(count, 1, "one t0")
		end
	)
end
