--!strict
-- T-268 T5: a receive pressed right after a landing is judged on the player's own reported airborne flag at the press
-- (TouchMath.receiveGroundedAt) when the server's history sample at t still has the character in the air (its copy
-- trails the client's touchdown by the uplink + interpolation). Today's server-sample check runs first, unchanged, so
-- the rule is never stricter than today: no report (nil) or an airborne report is today's result exactly.
-- Synthetic client streams: a jump (the lowest game jump under g 196.2) from frame 0, touchdown on the first frame at
-- or after the flight time, RootReports at most 60 Hz plus the take-off / touchdown edges (RootReportController's
-- rule), sampled at 30 / 60 / 144 fps and 3 frame phases. The press flag is read with HistoryStamp.flagsAt at t, as
-- TouchService.receiveGrounded does through RootReportService:FlagsAt.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local HistoryStamp = require("../src/shared/HistoryStamp")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local G = 196.2
local VY = math.sqrt(2 * G * Config.Jump.MinHeight)
local FLIGHT = 2 * VY / G
local STAND_Y = TouchMath.standingRootY(2, 1)
local FPS = { 30, 60, 144 }
local PHASES = { 0, 1 / 3, 2 / 3 }
local UPLINKS = { 0.05, 0.1, 0.2 }
local INTERP = 0.1 -- the server's interpolation buffer on a client-owned character (R-245: ~0.23 s total at 0.1 up)
local L = HistoryStamp.limits(G)

local function frameT(k: number, fps: number, phase: number): number
	return (k + phase) / fps
end

local function rootY(t: number, launch: number): number
	local dt = t - launch
	if dt < 0 then
		return STAND_Y
	end
	return math.max(STAND_Y, STAND_Y + VY * dt - 0.5 * G * dt * dt)
end

-- The report stream from frame -40 to `lastFrame`: a jump launched on frame 0, grounded again from `landT`.
local function stream(fps: number, phase: number, lastFrame: number, landT: number)
	local s = HistoryStamp.new()
	local launch = frameT(0, fps, phase)
	local lastT, lastAir = -math.huge, nil :: boolean?
	for k = -40, lastFrame do
		local t = frameT(k, fps, phase)
		local air = k >= 0 and t < landT
		local y = if air then rootY(t, launch) else STAND_Y
		if t - lastT >= 1 / 60 - 1e-9 or air ~= lastAir then
			table.insert(s.reports, { time = t, cframe = CFrame.new(0, y, 10), airborne = air })
			lastT, lastAir = t, air
		end
	end
	return s
end

-- The jump's touchdown frame and time at `fps` / `phase`.
local function touchdown(fps: number, phase: number): (number, number)
	local landFrame = math.ceil(FLIGHT * fps - phase)
	return landFrame, frameT(landFrame, fps, phase)
end

-- The server's own sample at game time t: grounded once its copy (uplink + interpolation behind) has landed.
local function serverGroundedAt(t: number, landT: number, up: number): boolean
	return t - up - INTERP >= landT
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
	test("T5 receive 0 / 1 / 3 / 6 frames after touchdown x uplink x fps x phase -> grounded", function()
		local rows, todayRefused, byPress = 0, 0, 0
		for _, fps in FPS do
			for _, phase in PHASES do
				local landFrame, landT = touchdown(fps, phase)
				for _, k in { 0, 1, 3, 6 } do
					for _, up in UPLINKS do
						local t = frameT(landFrame + k, fps, phase)
						-- every report up to the receipt is in the history
						local s = stream(fps, phase, landFrame + k + math.ceil((up + 0.1) * fps), landT)
						local airborne = HistoryStamp.flagsAt(s, t, L)
						local serverGrounded = serverGroundedAt(t, landT, up)
						local label =
							string.format("fps %d phase %.2f +%d frames uplink %.2f", fps, phase, k, up)
						expect.equal(airborne, false, label .. ": the report at t says ground")
						local ok, how = TouchMath.receiveGroundedAt(airborne, serverGrounded)
						expect.equal(ok, true, label .. ": grounded")
						expect.equal(how, if serverGrounded then "server" else "press", label .. ": how")
						if not serverGrounded then
							todayRefused += 1
						end
						if how == "press" then
							byPress += 1
						end
						rows += 1
					end
				end
			end
		end
		expect.equal(rows, 108, "row count")
		-- The server-sample-only check (today, the mutant) refuses these: they are the bug (every 0-frame row at least).
		print(`[T5] server-only refuses {todayRefused} of {rows}`)
		expect.truthy(todayRefused >= 27, `server-only refuses {todayRefused} of {rows}`)
		expect.equal(byPress, todayRefused, "every row today refuses is rescued by the press")
	end)

	test(
		"T5 airborne at the press (mid-jump, 1 / 2 frames before touchdown) -> not_grounded as today",
		function()
			for _, fps in FPS do
				for _, phase in PHASES do
					local landFrame, landT = touchdown(fps, phase)
					for _, t in
						{
							frameT(0, fps, phase) + FLIGHT / 2,
							frameT(landFrame - 1, fps, phase),
							frameT(landFrame - 2, fps, phase),
						}
					do
						for _, up in UPLINKS do
							local s = stream(fps, phase, landFrame + math.ceil((up + 0.1) * fps), landT)
							local airborne = HistoryStamp.flagsAt(s, t, L)
							local label =
								string.format("fps %d phase %.2f t %.3f uplink %.2f", fps, phase, t, up)
							expect.equal(airborne, true, label .. ": the report at t says air")
							local ok, how =
								TouchMath.receiveGroundedAt(airborne, serverGroundedAt(t, landT, up))
							expect.equal(ok, false, label .. ": refused")
							expect.equal(how, nil, label .. ": no how")
						end
					end
				end
			end
		end
	)

	test("T5 no report (nil) or an airborne report -> today's server sample exactly", function()
		for _, serverGrounded in { true, false } do
			for _, press: boolean? in { nil, true, false } do
				local ok, how = TouchMath.receiveGroundedAt(press, serverGrounded)
				local label = `server {serverGrounded} press {press}`
				if serverGrounded then
					expect.equal(ok, true, label)
					expect.equal(how, "server", label .. ": today's how first")
				elseif press == false then
					expect.equal(ok, true, label)
					expect.equal(how, "press", label)
				else
					expect.equal(ok, false, label .. ": as today")
					expect.equal(how, nil, label)
				end
			end
		end
		-- a stale stream (past the newest report by more than limits.fresh) gives nil -> today's result
		local s = stream(60, 0, 60, 0.3)
		local newest = s.reports[#s.reports].time
		local airborne = HistoryStamp.flagsAt(s, newest + L.fresh + 0.01, L)
		expect.equal(airborne, nil, "stale -> nil")
		expect.equal(TouchMath.receiveGroundedAt(airborne, false), false, "stale + server air -> refused")
	end)

	test(
		"T5 wiring: receive() judges receiveGrounded at t before the stance check; bots read the sample only",
		function()
			local path = "src/server/Services/TouchService.luau"
			local rg =
				functionBody(path, "local function receiveGrounded(player: Actor, t: number, sample: Sample)")
			expect.truthy(
				has(rg, "if not sample.grounded and not Actors.isBot(player) then"),
				"humans only, and only when the sample fails"
			)
			expect.truthy(has(rg, "RootReportService:FlagsAt(player, t)"), "the reported flag at the press t")
			expect.truthy(
				has(rg, "return TouchMath.receiveGroundedAt(pressAirborne, sample.grounded)"),
				"the helper's arguments"
			)
			expect.truthy(not has(rg, "now()"), "never the receipt time")
			local rc = functionBody(
				path,
				"local function receive(player: Actor, request: Request, t: number): string"
			)
			local call = assert(string.find(rc, "receiveGrounded(player, t, sample)", 1, true))
			local rej = assert(string.find(rc, 'reject(player, request, "not_grounded")', 1, true))
			local stance = assert(string.find(rc, "PlayerStateService:IsInBumpStance(player)", 1, true))
			expect.truthy(call < rej and rej < stance, "the ground check, its reject, then the stance check")
			expect.truthy(not has(rc, "if not sample.grounded then"), "the old sample-only check is gone")
			expect.truthy(has(rc, "[NET] Receive grounded=press"), "the press log for A's rows")
		end
	)
end
