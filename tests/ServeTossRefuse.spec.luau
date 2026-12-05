--!strict
-- R-139: the local serve toss one-shot (ServeToss / JumpServeToss) starts when the toss is sent. ServeService can refuse
-- the toss silently; NetServeHold then stays true and the ball stays on the palm, while the body used to throw the toss
-- arm through the whole clip. PoseMath.tossRefusedExit ends the one-shot once it is past its release key +
-- Anim.ServeTossRefuseGrace with the hold attribute still true (or at once on a refusal message), and BodyAnimator blends
-- back to ServeHold from st.output.
-- Rows: helper table; frame rows at 30 / 60 / 144 fps for both toss shots: accepted (the attribute goes false before
-- the grace) -> plays to the end; refused -> plays at grace - 1 frame, ends at grace + 1 frame, and the first ending
-- frame is the first past release + grace; a refusal reason -> ends on its frame. Mutation (no exit) -> the refused
-- rows red. Source row: BodyAnimator calls the helper for the local toss and blends from st.output.
-- R-199: the grace is PoseMath.tossRefuseGrace(base, margin, rtt) = max(base, rtt + margin). Rows: an accepted toss at
-- RTT 0.5 s (the hold clears one round trip after the send) plays on; a lost refusal at RTT 0.5 still ends on the first
-- frame past release + grace (<= grace + 1 frame); the 0.3 s floor at RTT 0. Mutation (the fixed base grace) -> the
-- RTT 0.5 accepted toss is cut.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local PoseMath = require("../src/shared/PoseMath")
local expect = require("./expect")

type ExitFn = (
	elapsed: number,
	releaseAt: number,
	grace: number,
	stillHolding: boolean,
	refused: boolean?
) -> boolean

local GRACE = Config.Anim.ServeTossRefuseGrace
local SHOTS = { "ServeToss", "JumpServeToss" }

local function releaseAt(shot: string): number
	local def = (Config.Anim.OneShots :: any)[shot]
	-- untuned: the tuned Duration equals the sheet Duration
	return PoseMath.shotOffset((Config.Anim.ServeTossRelease :: any)[shot], def.Duration, def.Duration)
end

-- Steps one local toss frame by frame (elapsed = n / fps from the send). `holdOffAt` = when NetServeHold turns false
-- on the client (nil = never: refused), `reasonAt` = when a refusal message arrives (nil = none). Returns the frame
-- index the shot ended on (nil = it played to its last key) and the shot's own length in frames.
local function run(
	fps: number,
	shot: string,
	exit: ExitFn,
	holdOffAt: number?,
	reasonAt: number?,
	grace: number?
): (number?, number)
	local def = (Config.Anim.OneShots :: any)[shot]
	local rel = releaseAt(shot)
	local frames = math.ceil(def.Duration * fps)
	for n = 1, frames do
		local t = n / fps
		local holding = holdOffAt == nil or t < holdOffAt
		local refused = reasonAt ~= nil and t >= reasonAt
		if exit(t, rel, grace or GRACE, holding, refused) then
			return n, frames
		end
	end
	return nil, frames
end

local function noExit(_e: number, _r: number, _g: number, _h: boolean, _x: boolean?): boolean
	return false
end

return function(test)
	test("tossRefusedExit table", function()
		local f = PoseMath.tossRefusedExit
		expect.equal(GRACE, 0.3, "Anim.ServeTossRefuseGrace = 0.3 s (one round trip at 150 ms each way)")
		expect.equal(f(0.2, 0.1, 0.3, true), false, "still holding inside the grace -> plays")
		expect.equal(f(0.4, 0.1, 0.3, true), false, "exactly release + grace -> plays")
		expect.equal(f(0.41, 0.1, 0.3, true), true, "still holding past release + grace -> ends")
		expect.equal(f(1.3, 0.1, 0.3, false), false, "accepted (hold attribute false) -> never ends early")
		expect.equal(f(0.0, 0.1, 0.3, true, true), true, "a refusal reason -> ends at once")
		expect.equal(f(0.05, 0.1, 0.3, false, true), true, "a refusal reason wins over the attribute")
		expect.equal(f(0.5, 0.1, 0.3, true, false), true, "no reason, past the grace -> ends")
	end)

	test("frame rows at 30 / 60 / 144 fps, both toss shots", function()
		for _, shot in SHOTS do
			local rel = releaseAt(shot)
			for _, fps in { 30, 60, 144 } do
				local tag = `{shot} fps={fps}`
				local frame = 1 / fps
				-- accepted: the attribute goes false one frame before the grace ends -> the clip plays to its end
				local ended, frames = run(fps, shot, PoseMath.tossRefusedExit, rel + GRACE - frame)
				expect.equal(ended, nil, `{tag}: accepted at grace - 1 frame -> plays all {frames} frames`)
				-- accepted at a normal round trip (0.2 s)
				ended = run(fps, shot, PoseMath.tossRefusedExit, 0.2)
				expect.equal(ended, nil, `{tag}: accepted at 0.2 s -> plays`)
				-- refused: the first ending frame is the first one past release + grace
				ended = run(fps, shot, PoseMath.tossRefusedExit, nil)
				local first = 1 -- the first frame strictly past release + grace (an on-the-line frame still plays)
				while first / fps <= rel + GRACE do
					first += 1
				end
				expect.equal(ended, first, `{tag}: refused -> ends on the first frame past release + grace`)
				expect.truthy(
					(first - 1) / fps <= rel + GRACE + 1e-9,
					`{tag}: grace - 1 frame still plays ({(first - 1) / fps})`
				)
				expect.truthy((first + 1) / fps > rel + GRACE, `{tag}: grace + 1 frame has ended`)
				-- a refusal reason at 0.155 s ends on that frame
				ended = run(fps, shot, PoseMath.tossRefusedExit, nil, 0.155)
				expect.equal(ended, math.ceil(0.155 * fps), `{tag}: refusal reason -> ends at once`)
				print(
					`  R-139 {tag}: refused toss ends at frame {first} ({string.format("%.3f", first / fps)} s)`
				)
			end
		end
	end)

	test("the refused toss ends before the clip would (the exit actually cuts the pose)", function()
		for _, shot in SHOTS do
			local def = (Config.Anim.OneShots :: any)[shot]
			expect.truthy(releaseAt(shot) + GRACE < def.Duration, `{shot}: release + grace < Duration`)
		end
	end)

	test("mutation: no exit -> a refused toss plays the whole clip at every fps", function()
		for _, shot in SHOTS do
			for _, fps in { 30, 60, 144 } do
				local ended = run(fps, shot, noExit, nil)
				expect.equal(ended, nil, `{shot} fps={fps}: the mutation never ends the toss`)
				expect.truthy(
					ended ~= run(fps, shot, PoseMath.tossRefusedExit, nil),
					`{shot} fps={fps}: the refused row tells the mutation apart`
				)
			end
		end
	end)

	test("R-199 tossRefuseGrace: max(base, rtt + margin), the 0.3 s floor at RTT 0", function()
		local g = PoseMath.tossRefuseGrace
		local M = Config.Anim.ServeTossRefuseMargin
		expect.equal(M, 0.15, "Anim.ServeTossRefuseMargin = 0.15 s")
		expect.equal(g(GRACE, M, 0), GRACE, "RTT 0 -> the 0.3 s floor")
		expect.equal(g(GRACE, M, nil), GRACE, "no estimate -> the floor")
		expect.equal(g(GRACE, M, -1), GRACE, "a negative estimate -> the floor")
		expect.equal(g(GRACE, M, 0 / 0), GRACE, "NaN -> the floor")
		expect.equal(g(GRACE, M, 0.15), GRACE, "RTT 0.15 -> still the floor (0.15 + 0.15 = 0.3)")
		expect.near(g(GRACE, M, 0.5), 0.65, 1e-9, "RTT 0.5 -> 0.65")
	end)

	test(
		"R-199 frame rows at RTT 0.5 (30 / 60 / 144 fps): accepted plays, lost refusal ends by grace + 1 frame",
		function()
			local M = Config.Anim.ServeTossRefuseMargin
			local rtt = 0.5
			local g = PoseMath.tossRefuseGrace(GRACE, M, rtt)
			for _, shot in SHOTS do
				local def = (Config.Anim.OneShots :: any)[shot]
				local rel = releaseAt(shot)
				for _, fps in { 30, 60, 144 } do
					local tag = `{shot} fps={fps} rtt={rtt}`
					local frame = 1 / fps
					-- accepted: NetServeHold clears one round trip (+ a frame) after the send
					local ended = run(fps, shot, PoseMath.tossRefusedExit, rtt + frame, nil, g)
					expect.equal(ended, nil, `{tag}: accepted toss is not cut`)
					-- mutation: the fixed base grace cuts that accepted toss
					local cut = run(fps, shot, PoseMath.tossRefusedExit, rtt + frame, nil, GRACE)
					expect.truthy(cut ~= nil, `{tag}: mutation (fixed 0.3 grace) cuts the accepted toss`)
					-- lost refusal (no attribute change, no message): ends on the first frame past release + grace, or the
					-- clip has already ended (JumpServeToss is 0.45 s long, shorter than release + 0.65)
					ended = run(fps, shot, PoseMath.tossRefusedExit, nil, nil, g)
					if rel + g < def.Duration then
						expect.truthy(ended ~= nil, `{tag}: lost refusal ends`)
						local te = (ended :: number) / fps
						expect.truthy(
							te > rel + g and te <= rel + g + frame + 1e-9,
							`{tag}: ends by grace + 1 frame ({te})`
						)
					else
						expect.equal(ended, nil, `{tag}: the clip ends first ({def.Duration} s)`)
					end
				end
			end
		end
	)

	test("source: BodyAnimator ends the local toss through the helper and blends from st.output", function()
		local s = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		for _, line in
			{
				'if isLocal and tossShot and (tossShot.name == "ServeToss" or tossShot.name == "JumpServeToss") then',
				"PoseMath.tossRefusedExit(",
				'Tune.get("Anim.ServeTossRefuseGrace")',
				"PoseMath.tossRefuseGrace(",
				'Tune.get("Anim.ServeTossRefuseMargin")',
				"ownRoundTrip()",
				"Players.LocalPlayer:GetNetworkPing()",
				"st.source:getAttribute(SERVE_HOLD_ATTRIBUTE) == true",
				"st.holdFrom = st.output",
			}
		do
			expect.truthy(string.find(s, line, 1, true) ~= nil, `BodyAnimator: {line}`)
		end
	end)
end
