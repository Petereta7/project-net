--!strict
-- R-126: the autopilot stops driving a player who no longer plays a slot. Three exits: the player's role leaves Player
-- (T-118 Spectator: it keeps its slot until the next rally start's hand-off, so the brain still plans that slot), the
-- Bots mode stops / changes, the practice mode changes. On each the server turns the autopilot off and sends `false`;
-- it never sends a task to a player whose role isn't Player; the client also stops on its own when its role isn't
-- Player (a late / lost `false`).
--
-- Harness = BotService's autopilot bookkeeping (the real Autopilot.switches / onRole / offAll / sends, in BotService's
-- order: planned() -> sendAutopilot gate; RoleChanged -> onRole; setMode / PracticeService.ModeChanged -> offAll) and
-- AutopilotController's loop (the real Autopilot.clientStop / switch / due / releases: onTask on delivery, then step),
-- joined by a delivery delay of `lag` frames (the remote and the NetRole attribute replicate with the same delay).
-- The brain replans every REPLAN frames and keeps planning the slot after the exit (the worst case: a Spectator's held
-- slot, a resized Bots mode). Rows: each exit x exit frame -3 … +3 around a reference x {30, 60, 144} fps x lag {0, 6}
-- -> exactly one `false`, 0 tasks after the exit, the client's held keys empty once the `false` (or the role) arrives,
-- 0 InputInject calls after that. Mutations: onRole / sends / clientStop without the role check -> rows fail.
-- Source rows: BotService and AutopilotController use these helpers at those points.

local fs = require("@lune/fs")

local Autopilot = require("../src/shared/Autopilot")
local BotBrain = require("../src/shared/BotBrain")
local expect = require("./expect")

local RATES = { 30, 60, 144 }
local LAGS = { 0, 6 }
local EXIT_T = 0.5 -- s: the reference exit instant (keys are held then: BumpStance from the first task on)
local SPAN = 2.5 -- s simulated
local REPLAN = 6 -- frames between two brain replans

type Exit = "role" | "bots" | "practice"
local EXITS: { Exit } = { "role", "bots", "practice" }

type Fns = {
	onRole: (s: Autopilot.Switches, id: number, role: string) -> boolean,
	sends: (s: Autopilot.Switches, id: number, role: string) -> boolean,
	clientStop: (locked: boolean, role: string, alive: boolean) -> string?,
}

local REAL: Fns = {
	onRole = Autopilot.onRole,
	sends = Autopilot.sends,
	clientStop = Autopilot.clientStop,
}

local ID = 7

-- a receive whose stance starts at once and whose press is `lead` s after the plan (always in the future)
local function receiveTask(now: number): BotBrain.Task
	local t: { [string]: any } = {
		kind = "receive",
		goal = Vector3.new(-20, 0, 0),
		goalAt = now + 0.3,
		facing = Vector3.new(1, 0, 0),
		pressAt = now + 0.6,
		charge = 1,
		stanceFrom = now,
	}
	return t :: any
end

type Result = {
	falses: number, -- `false` messages the server sent
	tasksAfter: number, -- tasks the server sent at / after the exit frame
	heldAtExit: number, -- keys the client held going into the exit frame (the row's precondition: > 0)
	heldAtEnd: number,
	injectsAfterStop: number, -- InputInject calls after the client stopped
	injectsLate: number, -- InputInject calls on frames after the exit's delivery frame (exitFrame + lag)
	stoppedFrame: number?, -- the frame the client stopped (nil = never)
	stopReason: string?,
}

type Options = {
	exit: Exit,
	exitFrame: number,
	fps: number,
	lag: number,
	fns: Fns?,
	lostFalse: boolean?, -- the server's `false` never arrives (the client must stop on its role alone)
	startSpectator: boolean?, -- the player is already a Spectator holding its slot when the autopilot is turned on
}

local function run(o: Options): Result
	local fns = o.fns or REAL
	local dt = 1 / o.fps
	local frames = math.ceil(SPAN / dt)
	-- server
	local s = Autopilot.switches()
	s.on[ID] = true -- BotDebug "autopilot", ID, true
	local serverRole = if o.startSpectator then "Spectator" else "Player"
	local queue: { { at: number, payload: any } } = {} -- server -> client, delivered at frame `at`
	local roleQueue: { { at: number, role: string } } = {}
	local r: Result = {
		falses = 0,
		tasksAfter = 0,
		heldAtExit = 0,
		heldAtEnd = 0,
		injectsAfterStop = 0,
		injectsLate = 0,
		stoppedFrame = nil,
		stopReason = nil,
	}
	local function sendFalse(f: number)
		r.falses += 1
		if not o.lostFalse then
			table.insert(queue, { at = f + o.lag, payload = false })
		end
	end
	-- client (AutopilotController)
	local clientRole = serverRole
	local current: BotBrain.Task? = nil
	local presses: { Autopilot.Press } = {}
	local cursor = Autopilot.cursor()
	local held: { [string]: boolean } = {}
	local frame = 0
	local function inject(action: string, isDown: boolean)
		if frame > o.exitFrame + o.lag then
			r.injectsLate += 1
		end
		if r.stoppedFrame ~= nil and current == nil then
			r.injectsAfterStop += 1
		end
		held[action] = if isDown then true else nil
	end
	local function stop(f: number, reason: string)
		if current == nil and next(held) == nil then
			return
		end
		for _, p in Autopilot.releases(held, f * dt) do
			inject(p.action, false)
		end
		current, presses, cursor = nil, {}, Autopilot.cursor()
		r.stoppedFrame, r.stopReason = r.stoppedFrame or f, r.stopReason or reason
	end
	local function onTask(f: number, payload: any)
		if payload == false then
			stop(f, "off")
			return
		end
		local task = payload :: BotBrain.Task
		if fns.clientStop(true, clientRole, true) then
			return -- refused
		end
		local merged = Autopilot.switch(presses, cursor, Autopilot.presses(task, Autopilot.timing()), f * dt)
		presses, cursor, current = merged, Autopilot.cursor(), task
	end

	for f = 0, frames do
		local now = f * dt
		frame = f
		if f == o.exitFrame then
			for _ in held do
				r.heldAtExit += 1
			end
		end
		-- server: the exit, then the brain's replan
		if f == o.exitFrame then
			if o.exit == "role" then
				serverRole = "Spectator" -- RoleService:SetRole -> RoleChanged (the slot stays held to the hand-off)
				table.insert(roleQueue, { at = f + o.lag, role = serverRole })
				if fns.onRole(s, ID, serverRole) then
					sendFalse(f)
				end
			else -- setMode (bots) / PracticeService.ModeChanged (practice): off for everyone
				for _ in Autopilot.offAll(s) do
					sendFalse(f)
				end
			end
		end
		if f % REPLAN == 0 and s.on[ID] and fns.sends(s, ID, serverRole) then
			if f >= o.exitFrame or o.startSpectator then
				r.tasksAfter += 1
			end
			table.insert(queue, { at = f + o.lag, payload = receiveTask(now) })
		end
		-- client: deliveries, then the frame step
		for _, m in roleQueue do
			if m.at == f then
				clientRole = m.role
			end
		end
		for _, m in queue do
			if m.at == f then
				onTask(f, m.payload)
			end
		end
		if current ~= nil then
			local why = fns.clientStop(true, clientRole, true)
			if why then
				stop(f, why)
			else
				for _, p in Autopilot.due(presses, cursor, now, true, false) do
					inject(p.action, p.isDown)
				end
			end
		end
	end
	for _ in held do
		r.heldAtEnd += 1
	end
	return r
end

local function exitFrame(fps: number, k: number): number
	return math.floor(EXIT_T * fps + 0.5) + k
end

local function src(path: string): string
	return fs.readFile(path)
end

local function has(hay: string, needle: string): boolean
	return string.find(hay, needle, 1, true) ~= nil
end

return function(test)
	for _, exit in EXITS do
		test(
			`R-126 autopilot exit ({exit}): one false, no task after, client lets go of every key, 0 injects after`,
			function()
				for _, fps in RATES do
					for _, lag in LAGS do
						for k = -3, 3 do
							local f = exitFrame(fps, k)
							local where = `{exit} fps={fps} lag={lag} k={k}`
							local r = run({ exit = exit, exitFrame = f, fps = fps, lag = lag })
							expect.truthy(r.heldAtExit > 0, `{where}: keys held at the exit (precondition)`)
							expect.equal(r.falses, 1, `{where}: false sent`)
							expect.equal(r.tasksAfter, 0, `{where}: tasks after the exit`)
							expect.equal(r.heldAtEnd, 0, `{where}: held keys at the end`)
							expect.equal(r.injectsAfterStop, 0, `{where}: InputInject calls after the stop`)
							expect.equal(
								r.injectsLate,
								0,
								`{where}: InputInject calls after the delivery frame`
							)
							expect.truthy(r.stoppedFrame ~= nil, `{where}: the client stopped`)
							local stopped = r.stoppedFrame :: number
							expect.truthy(
								stopped <= f + lag,
								`{where}: stopped by the delivery frame ({stopped})`
							)
						end
					end
				end
			end
		)
	end

	test("R-126 client: the role alone stops it on the frame it arrives (the server's false lost)", function()
		for _, fps in RATES do
			for _, lag in LAGS do
				for k = -3, 3 do
					local f = exitFrame(fps, k)
					local where = `fps={fps} lag={lag} k={k}`
					local r = run({ exit = "role", exitFrame = f, fps = fps, lag = lag, lostFalse = true })
					expect.equal(r.stoppedFrame, f + lag, `{where}: stop frame`)
					expect.equal(r.stopReason, "role Spectator", where)
					expect.equal(r.heldAtEnd, 0, where)
					expect.equal(r.injectsAfterStop, 0, where)
					expect.equal(r.injectsLate, 0, where)
				end
			end
		end
	end)

	test("R-126 a Spectator holding its slot until the hand-off gets no task and presses nothing", function()
		for _, fps in RATES do
			local r = run({ exit = "role", exitFrame = math.huge, fps = fps, lag = 0, startSpectator = true })
			expect.equal(r.tasksAfter, 0, `{fps} fps`)
			expect.equal(r.stoppedFrame, nil, `{fps} fps: never started`)
			expect.equal(r.heldAtEnd, 0, `{fps} fps`)
		end
	end)

	test("R-126 pure: onRole / sends / offAll / off / clientStop / releases", function()
		local s = Autopilot.switches()
		s.on[1], s.on[2] = true, true
		s.serve[1] = receiveTask(0)
		expect.equal(Autopilot.sends(s, 1, "Player"), true)
		expect.equal(Autopilot.sends(s, 1, "Spectator"), false)
		expect.equal(Autopilot.sends(s, 3, "Player"), false, "never turned on")
		expect.equal(Autopilot.onRole(s, 1, "Player"), false, "staying a Player keeps it")
		expect.equal(s.on[1], true)
		expect.equal(Autopilot.onRole(s, 1, "Spectator"), true)
		expect.equal(s.on[1], nil)
		expect.equal(s.serve[1], nil, "the serve task goes too")
		expect.equal(Autopilot.onRole(s, 1, "Spectator"), false, "already off: no second false")
		expect.equal(Autopilot.off(s, 2), true)
		expect.equal(Autopilot.off(s, 2), false)
		s.on[5], s.on[4] = true, true
		local ids = Autopilot.offAll(s)
		expect.equal(table.concat(ids :: { any }, ","), "4,5")
		expect.equal(next(s.on), nil)
		expect.equal(#Autopilot.offAll(s), 0)
		expect.equal(Autopilot.clientStop(true, "Player", true), nil)
		expect.equal(Autopilot.clientStop(false, "Player", true), "input lock off")
		expect.equal(Autopilot.clientStop(true, "Spectator", true), "role Spectator")
		expect.equal(Autopilot.clientStop(true, "Player", false), "no character")
		local rel = Autopilot.releases({ Sprint = true, BumpStance = true }, 2)
		expect.equal(#rel, 2)
		expect.equal(rel[1].action, "BumpStance")
		expect.equal(rel[1].isDown, false)
		expect.equal(rel[2].action, "Sprint")
	end)

	test("R-126 mutation: onRole without the role check -> the role exit sends no false", function()
		local m: Fns = table.clone(REAL)
		m.onRole = function(_s, _id, _role)
			return false
		end
		local r = run({ exit = "role", exitFrame = exitFrame(60, 0), fps = 60, lag = 0, fns = m })
		expect.equal(r.falses, 0)
	end)

	test(
		"R-126 mutation: onRole and sends without the role check -> tasks keep coming to the Spectator",
		function()
			local m: Fns = table.clone(REAL)
			m.onRole = function(_s, _id, _role)
				return false
			end
			m.sends = function(s, id, _role)
				return s.on[id] == true
			end
			local r = run({
				exit = "role",
				exitFrame = exitFrame(60, 0),
				fps = 60,
				lag = 0,
				fns = m,
				lostFalse = true,
			})
			expect.truthy(r.tasksAfter > 0, "tasks after the exit")
			local held = run({
				exit = "role",
				exitFrame = math.huge,
				fps = 60,
				lag = 0,
				fns = m,
				startSpectator = true,
			})
			expect.truthy(held.tasksAfter > 0, "a slot-holding Spectator gets tasks")
		end
	)

	test("R-126 mutation: clientStop without the role check -> a lost false leaves keys pressed", function()
		local m: Fns = table.clone(REAL)
		m.clientStop = function(locked, _role, alive)
			return Autopilot.clientStop(locked, "Player", alive)
		end
		local r =
			run({ exit = "role", exitFrame = exitFrame(60, 0), fps = 60, lag = 0, fns = m, lostFalse = true })
		expect.equal(r.stoppedFrame, nil, "never stops")
		expect.truthy(r.injectsLate > 0, "keys still played after the role arrived")
	end)

	test("R-126 source: BotService and AutopilotController use the helpers at the exits", function()
		local bot = src("src/server/Services/BotService.luau")
		expect.truthy(
			has(bot, "Autopilot.sends(switches, id, RoleService:GetRole(player))"),
			"sendAutopilot gate"
		)
		expect.truthy(has(bot, "RoleService.RoleChanged:Connect"), "RoleChanged hooked")
		expect.truthy(has(bot, "Autopilot.onRole(switches, player.UserId, role)"), "onRole on RoleChanged")
		expect.truthy(has(bot, 'autopilotOffAll("bots mode " .. newMode)'), "setMode turns it off")
		expect.truthy(
			has(bot, 'autopilotOffAll("practice mode " .. m)'),
			"PracticeService.ModeChanged turns it off"
		)
		expect.truthy(has(bot, "Autopilot.off(switches, player.UserId)"), "onLeave")
		local ap = src("src/client/Controllers/AutopilotController.luau")
		local _, n = string.gsub(ap, "Autopilot%.clientStop%(", "")
		expect.equal(n, 2, "clientStop in onTask and step")
		expect.truthy(has(ap, "Autopilot.releases(held"), "stop releases through Autopilot.releases")
		expect.truthy(has(ap, "localRole()"), "the local role is read")
	end)
end
