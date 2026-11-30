--!strict
-- R-127: the serve toss echo latch. NetServeHold turns false only when the server takes the ball, one round trip after
-- the toss press. Inside that round trip a ground LMB press must not send a second toss: after a floater toss it arms
-- the hit (TryServe, A-042.2), after a jump toss it is the normal ground LMB that charges at take-off (T-052). A toss
-- the server refused silently gives the hold back after Serve.TossEchoTimeout.
-- Rows at 30 / 60 / 144 fps and lag 0 / 0.1 s (the hold ends 2 x lag after the toss frame), presses at +1..+3 frames
-- and at +0.15 s. Mutation: InputLogic.holdsServe reading env.holdingServe directly -> the lag 0.1 rows fail.
-- R-132: the echo can arrive 1..3 frames or 0.2 s before the toss is drawn; a press in that gap still arms the hit.

local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local Sim = require("./InputSim")
local expect = require("./expect")

local FPS = { 30, 60, 144 }
local LAGS = { 0, 0.1 }
local T = 10 -- the toss press frame

-- The world after a toss pressed on frame T at `lag`: holding through T + 2 x lag (the echo), then our toss is drawn,
-- reaching the hand 0.6 s after it is drawn.
local function world(lag: number)
	local echo = T + 1 + math.round(2 * lag * Sim.FPS)
	local hitAt = echo + math.round(0.6 * Sim.FPS)
	return {
		hold = { from = 0, to = echo },
		toss = { from = echo, to = hitAt + Sim.frames60(20) },
		serveAt = { from = hitAt, to = hitAt + 2 },
		frames = hitAt + Sim.frames60(40),
		hitAt = hitAt,
	}
end

-- second-press offsets after the toss frame: +1..+3 frames and +0.15 s
local function offsets(): { number }
	return { 1, 2, 3, math.round(0.15 * Sim.FPS) }
end

local function floaterRun(lag: number, k: number): Sim.Result
	local w = world(lag)
	return Sim.run({
		frames = w.frames,
		holdingServe = w.hold,
		ownToss = w.toss,
		serveAt = w.serveAt,
		inputs = {
			{ frame = T, action = "PrimaryHit", down = true },
			{ frame = T, action = "PrimaryHit", down = false },
			{ frame = T + k, action = "PrimaryHit", down = true },
			{ frame = T + k + 1, action = "PrimaryHit", down = false },
		},
	})
end

-- RMB jump toss (a tap), LMB down at T + k held through the take-off; Jump charged from T + k + 1 for 0.3 s.
local function jumpRun(lag: number, k: number): Sim.Result
	local w = world(lag)
	local jumpDown = T + k + 1
	local jumpUp = jumpDown + math.round(0.3 * Sim.FPS)
	return Sim.run({
		frames = jumpUp + Sim.frames60(30),
		holdingServe = w.hold,
		inputs = {
			{ frame = T, action = "BumpStance", down = true },
			{ frame = T + k, action = "PrimaryHit", down = true },
			{ frame = T + k, action = "BumpStance", down = false },
			{ frame = jumpDown, action = "Jump", down = true },
			{ frame = jumpUp, action = "Jump", down = false },
		},
	})
end

local function forEachCell(fn: (fps: number, lag: number, k: number) -> ())
	for _, fps in FPS do
		Sim.setFps(fps)
		for _, lag in LAGS do
			for _, k in offsets() do
				fn(fps, lag, k)
			end
		end
	end
	Sim.setFps(60)
end

-- Mutation: the pre-R-127 hold (the attribute only).
local function withDirectHold(fn: () -> ())
	local real = InputLogic.holdsServe
	local mod = InputLogic :: any
	mod.holdsServe = function(_s: InputLogic.State, env: InputLogic.Env): boolean
		return env.holdingServe
	end
	local ok, err = pcall(fn)
	mod.holdsServe = real
	if not ok then
		error(err, 0)
	end
end

-- R-132 mutation: the pre-R-132 kind, cleared on the echo with the hold latch.
local function withKindClearedOnEcho(fn: () -> ())
	local real = InputLogic.floaterPending
	local mod = InputLogic :: any
	mod.floaterPending = function(s: InputLogic.State, env: InputLogic.Env): boolean
		return s.floaterSentAt ~= nil and InputLogic.tossLatched(s, env)
	end
	local ok, err = pcall(fn)
	mod.floaterPending = real
	if not ok then
		error(err, 0)
	end
end

-- R-132: the echo (attribute false) arrives `gap` frames before our toss is drawn (class K: TakeBall's attribute and
-- SetTrajectory's remote on different frames). The second press lands at `press` frames into the gap (0 = the echo
-- frame). gap 0 = the R-127 world (drawn on the echo frame); gap < 0 = the toss drawn -gap frames before the echo
-- (but never before T + 1).
local function gapRun(lag: number, gap: number, press: number): (Sim.Result, number)
	local echo = T + 1 + math.round(2 * lag * Sim.FPS)
	local drawn = math.max(T + 1, echo + gap) -- never before the toss press is sent
	local hitAt = drawn + math.round(0.6 * Sim.FPS)
	local at = if gap > 0 then echo + press else drawn + press
	return Sim.run({
		frames = hitAt + Sim.frames60(40),
		holdingServe = { from = 0, to = echo },
		ownToss = { from = drawn, to = hitAt + Sim.frames60(20) },
		serveAt = { from = hitAt, to = hitAt + 2 },
		inputs = {
			{ frame = T, action = "PrimaryHit", down = true },
			{ frame = T, action = "PrimaryHit", down = false },
			{ frame = at, action = "PrimaryHit", down = true },
			{ frame = at + 1, action = "PrimaryHit", down = false },
		},
	}),
		hitAt
end

-- gaps: 1, 2, 3 frames and 0.2 s
local function gaps(): { number }
	return { 1, 2, 3, math.round(0.2 * Sim.FPS) }
end

local function forEachGap(fn: (cell: string, lag: number, gap: number, press: number) -> ())
	for _, fps in FPS do
		Sim.setFps(fps)
		for _, lag in LAGS do
			for _, gap in gaps() do
				local presses = { 0, gap - 1 }
				if gap > 2 then
					table.insert(presses, gap // 2)
				end
				for _, press in presses do
					fn(`fps={fps} lag={lag} gap={gap}f press=+{press}f`, lag, gap, press)
				end
			end
		end
	end
	Sim.setFps(60)
end

local function floaterOk(r: Sim.Result, hitAt: number): boolean
	return #Sim.frames(r, "TossFloater") == 1
		and #Sim.frames(r, "TryServe") == 1
		and table.concat(Sim.frames(r, "ServeFire"), ",") == tostring(hitAt)
		and #Sim.framesAny(r, { "ServeWhiff", "ServeDrop" }) == 0
end

local function jumpOk(r: Sim.Result): boolean
	return #Sim.frames(r, "TossJump") == 1
		and #Sim.frames(r, "TossFloater") == 0
		and #Sim.frames(r, "SpikeFromTakeoff") == 1
end

return function(test)
	test("R-127 config: TossEchoTimeout >= 2 x Net.MaxRewind and = the server's toss rate limit", function()
		expect.truthy(Config.Serve.TossEchoTimeout >= 2 * Config.Net.MaxRewind)
		expect.equal(Config.Serve.TossEchoTimeout, 0.5)
	end)

	test("R-127 (a): a second floater press inside the echo latch arms the hit, no second toss", function()
		forEachCell(function(fps, lag, k)
			local w = world(lag)
			local r = floaterRun(lag, k)
			local cell = `fps={fps} lag={lag} +{k}f`
			expect.equal(#Sim.frames(r, "TossFloater"), 1, cell .. ": one toss")
			expect.equal(#Sim.frames(r, "TryServe"), 1, cell .. ": the press arms TryServe")
			expect.equal(
				table.concat(Sim.frames(r, "ServeFire"), ","),
				tostring(w.hitAt),
				cell .. ": fires at the hand"
			)
			expect.equal(#Sim.framesAny(r, { "ServeWhiff", "ServeDrop" }), 0, cell .. ": no whiff / drop")
		end)
	end)

	test(
		"R-127 (b): LMB down inside the jump toss's latch, held to take-off -> spike charge, no floater",
		function()
			forEachCell(function(fps, lag, k)
				local r = jumpRun(lag, k)
				local cell = `fps={fps} lag={lag} +{k}f`
				expect.equal(#Sim.frames(r, "TossJump"), 1, cell .. ": one jump toss")
				expect.equal(#Sim.frames(r, "TossFloater"), 0, cell .. ": no floater toss")
				expect.equal(#Sim.frames(r, "SpikeFromTakeoff"), 1, cell .. ": charges at take-off")
			end)
		end
	)

	test("R-127 (c): a silently refused toss gives the hold back at +TossEchoTimeout, not before", function()
		for _, fps in FPS do
			Sim.setFps(fps)
			local edge = math.round(Config.Serve.TossEchoTimeout * fps)
			for _, k in { 1, math.round(0.25 * fps), edge - 1, edge + 1 } do
				local r = Sim.run({
					frames = T + 2 * edge + Sim.frames60(30),
					holdingServe = { from = 0, to = T + 2 * edge + Sim.frames60(30) }, -- never cleared
					inputs = {
						{ frame = T, action = "PrimaryHit", down = true },
						{ frame = T, action = "PrimaryHit", down = false },
						{ frame = T + k, action = "PrimaryHit", down = true },
						{ frame = T + k + 1, action = "PrimaryHit", down = false },
					},
				})
				local tosses = Sim.frames(r, "TossFloater")
				local cell = `fps={fps} +{k}f`
				if k < edge then
					expect.equal(#tosses, 1, cell .. ": still latched, no second toss")
					expect.equal(#Sim.frames(r, "TryServe"), 1, cell .. ": the press arms the hit")
					expect.equal(#Sim.frames(r, "ServeWhiff"), 1, cell .. ": no toss ever came -> whiff")
				else
					expect.equal(table.concat(tosses, ","), `{T},{T + k}`, cell .. ": a new toss goes out")
				end
			end
			-- the RMB jump toss is latched the same way
			local r = Sim.run({
				frames = T + edge + 20,
				holdingServe = { from = 0, to = T + edge + 20 },
				inputs = {
					{ frame = T, action = "BumpStance", down = true },
					{ frame = T + 1, action = "BumpStance", down = false },
					{ frame = T + 3, action = "BumpStance", down = true },
					{ frame = T + 4, action = "BumpStance", down = false },
					{ frame = T + edge + 1, action = "BumpStance", down = true },
				},
			})
			expect.equal(table.concat(Sim.frames(r, "TossJump"), ","), `{T},{T + edge + 1}`, `fps={fps} jump`)
		end
		Sim.setFps(60)
	end)

	test(
		"R-127: the latch clears on the echo, on the timeout and on reset; air presses inside it are spikes",
		function()
			local env: InputLogic.Env = {
				now = 1,
				airborne = false,
				holdingServe = true,
				ownTossLive = false,
				diving = false,
				primaryDown = true,
				bumpDown = false,
				grace = 0.15,
				tossLandBuffer = 0.12,
			}
			local s = InputLogic.new()
			expect.equal(InputLogic.onInput(s, "PrimaryHit", true, env)[1], "TossFloater")
			expect.equal(s.tossSentAt, 1)
			expect.equal(InputLogic.holdsServe(s, env), false)
			env.now = 1.1
			env.holdingServe = false -- the echo
			InputLogic.step(s, env)
			expect.equal(s.tossSentAt, nil)
			expect.equal(s.floaterSentAt, 1) -- R-132: the floater kind survives the echo
			env.ownTossLive = true -- our toss is drawn
			InputLogic.step(s, env)
			expect.equal(s.floaterSentAt, nil)
			env.ownTossLive = false
			-- timeout
			env.holdingServe = true
			env.now = 2
			InputLogic.onInput(s, "PrimaryHit", true, env)
			env.now = 2 + Config.Serve.TossEchoTimeout + 0.01
			expect.equal(InputLogic.holdsServe(s, env), true)
			InputLogic.step(s, env)
			expect.equal(s.tossSentAt, nil)
			-- reset
			env.now = 3
			InputLogic.onInput(s, "PrimaryHit", true, env)
			InputLogic.reset(s)
			expect.equal(s.tossSentAt, nil)
			expect.equal(s.floaterSentAt, nil)
			-- an air LMB inside the latch is a spike press, not a pending toss
			env.now = 4
			InputLogic.onInput(s, "BumpStance", true, env)
			env.now = 4.05
			env.airborne = true
			local fx = InputLogic.onInput(s, "PrimaryHit", true, env)
			expect.equal(fx[1], "SpikeStart")
			expect.equal(s.pendingToss, nil)
		end
	)

	test("R-132: a floater press between the echo and the drawn toss arms the hit, no second toss", function()
		forEachGap(function(cell, lag, gap, press)
			local r, hitAt = gapRun(lag, gap, press)
			expect.equal(#Sim.frames(r, "TossFloater"), 1, cell .. ": one toss")
			expect.equal(#Sim.frames(r, "TryServe"), 1, cell .. ": the press arms TryServe")
			expect.equal(
				table.concat(Sim.frames(r, "ServeFire"), ","),
				tostring(hitAt),
				cell .. ": fires at the hand"
			)
			expect.equal(#Sim.framesAny(r, { "ServeWhiff", "ServeDrop" }), 0, cell .. ": no whiff / drop")
			expect.equal(#Sim.frames(r, "SpikeFromTakeoff"), 0, cell .. ": no spike charge")
		end)
	end)

	local function forEachReverse(fn: (cell: string, r: Sim.Result, hitAt: number) -> ())
		for _, fps in FPS do
			Sim.setFps(fps)
			for _, lag in LAGS do
				for _, early in { 0, 1, 3 } do
					for _, press in { 0, 1 } do
						local r, hitAt = gapRun(lag, -early, press)
						fn(`fps={fps} lag={lag} drawn {early}f before the echo, press +{press}f`, r, hitAt)
					end
				end
			end
		end
		Sim.setFps(60)
	end

	test("R-132: the reverse order (toss drawn first, then the echo) is unchanged", function()
		forEachReverse(function(cell, r, hitAt)
			expect.truthy(floaterOk(r, hitAt), cell)
		end)
	end)

	test("R-132: the kind ends on the drawn toss and on the timeout", function()
		local env: InputLogic.Env = {
			now = 1,
			airborne = false,
			holdingServe = true,
			ownTossLive = false,
			diving = false,
			primaryDown = false,
			bumpDown = false,
			grace = 0.15,
			tossLandBuffer = 0.12,
		}
		local s = InputLogic.new()
		InputLogic.onInput(s, "PrimaryHit", true, env)
		env.holdingServe = false -- echo, toss not drawn
		env.now = 1 + Config.Serve.TossEchoTimeout - 0.01
		expect.equal(InputLogic.floaterPending(s, env), true)
		env.now = 1 + Config.Serve.TossEchoTimeout + 0.01
		expect.equal(InputLogic.floaterPending(s, env), false)
		InputLogic.step(s, env)
		expect.equal(s.floaterSentAt, nil)
		-- a jump toss replaces a pending floater
		env.holdingServe, env.now = true, 3
		InputLogic.onInput(s, "PrimaryHit", true, env)
		InputLogic.onInput(s, "PrimaryHit", false, env)
		expect.truthy(s.floaterSentAt ~= nil)
		env.now = 4
		InputLogic.onInput(s, "BumpStance", true, env)
		expect.equal(s.floaterSentAt, nil)
	end)

	test("R-132 mutation: the kind cleared on the echo -> the gap rows fail", function()
		withKindClearedOnEcho(function()
			forEachGap(function(cell, lag, gap, press)
				local r, hitAt = gapRun(lag, gap, press)
				expect.equal(floaterOk(r, hitAt), false, cell .. " fails")
			end)
			-- the R-127 rows (drawn on the echo frame) and the reverse order give the same result under the old kind:
			-- only the gap changed
			forEachReverse(function(cell, r, hitAt)
				expect.truthy(floaterOk(r, hitAt), cell .. " (old kind)")
			end)
			forEachCell(function(fps, lag, k)
				expect.truthy(
					floaterOk(floaterRun(lag, k), world(lag).hitAt),
					`fps={fps} lag={lag} +{k}f (a)`
				)
			end)
		end)
	end)

	test("R-127: serveAwait table", function()
		local E = 0.5
		expect.equal(InputLogic.serveAwait(false, true, 1, 0.9, E), "live")
		expect.equal(InputLogic.serveAwait(true, true, 1, 0.9, E), "drawn")
		expect.equal(InputLogic.serveAwait(false, false, 1, 0.9, E), "drop")
		expect.equal(InputLogic.serveAwait(true, false, 1, 0.9, E), "wait")
		expect.equal(InputLogic.serveAwait(true, false, 1.39, 0.9, E), "wait")
		expect.equal(InputLogic.serveAwait(true, false, 1.41, 0.9, E), "whiff")
		expect.equal(InputLogic.serveAwait(true, false, 1.41, 0.9, nil), "whiff") -- Config default
	end)

	test("R-127 mutation: holdsServe = the attribute -> every lag 0.1 row of (a) and (b) fails", function()
		withDirectHold(function()
			forEachCell(function(fps, lag, k)
				if lag == 0 then
					return
				end
				local cell = `fps={fps} lag={lag} +{k}f`
				expect.equal(floaterOk(floaterRun(lag, k), world(lag).hitAt), false, cell .. " (a) fails")
				expect.equal(jumpOk(jumpRun(lag, k)), false, cell .. " (b) fails")
			end)
		end)
		-- and the real hold passes the same cells
		forEachCell(function(fps, lag, k)
			expect.truthy(floaterOk(floaterRun(lag, k), world(lag).hitAt), `fps={fps} lag={lag} +{k}f (a)`)
			expect.truthy(jumpOk(jumpRun(lag, k)), `fps={fps} lag={lag} +{k}f (b)`)
		end)
	end)
end
