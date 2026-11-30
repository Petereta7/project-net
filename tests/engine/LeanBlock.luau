--!strict
-- T-114 part 2, scenario (b) "leanblock": the server-resolved leaned block at injected lag (R-087), on the live server
-- with a bot blocker. The tries, geometry and verdict are tests/engine/LeanPlan (pure, rows in tests/LeanPlan.spec);
-- this module only drives them through the NetDebug bridges (so it can be dry-run in Studio Play too) and reads each
-- try's MatchLog events from the game's own recorder.
-- args: tries (per row, default 3).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Boot = require(script.Parent:WaitForChild("Boot"))
local LeanPlan = require(script.Parent:WaitForChild("LeanPlan"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local BallSim = require(Shared:WaitForChild("BallSim")) :: any
local BotBrain = require(Shared:WaitForChild("BotBrain")) :: any
local GameClock = require(Shared:WaitForChild("GameClock")) :: any
local MatchLog = require(Shared:WaitForChild("MatchLog")) :: any

local function say(k: string, v: any)
	print(`[ENGINE] leanblock {k} = {tostring(v)}`)
end

local function waitUntil(t: number, cap: number)
	local deadline = os.clock() + cap
	while GameClock.now() < t and os.clock() < deadline do
		RunService.Heartbeat:Wait()
	end
end

local function find(list: { any }, id: number): any
	for _, x in list do
		if x.id == id then
			return x
		end
	end
	return nil
end

return function(args: { [string]: any }): { [string]: any }
	local n = if type(args.tries) == "number" then math.clamp(math.floor(args.tries), 1, 5) else 3
	local boot = Boot.services()
	local bot = Boot.bridge("BotDebug")
	local tune = Boot.bridge("TuneDebug")
	local rec = Boot.bridge("RecorderDump")
	local launch = Boot.bridge("BallDebugLaunch")

	bot:Invoke("mode", "Off")
	rec:Invoke("clear")
	bot:Invoke("stillpoint", "never")
	bot:Invoke("mode", "Bots1", nil, true)
	bot:Invoke("autoserve", false)
	task.wait(1)
	local hitter, blocker = nil :: number?, nil :: number?
	for _, x in bot:Invoke("list") do
		if x.pos.X > 0 then
			hitter = x.id
		else
			blocker = x.id
		end
	end
	assert(hitter and blocker, "leanblock: Bots1 spectate needs one bot a side")
	bot:Invoke("passive", hitter, true)
	bot:Invoke("passive", blocker, true)
	local latencyBefore = tune:Invoke("Bot.VirtualLatency")
	say("bots", `hitter {hitter}, blocker {blocker}; Bot.VirtualLatency was {latencyBefore}`)

	local g, k = BallSim.feelFor("Serve")
	local function apex(vy: number): number
		return BallSim.apexDuration(vy, g, k)
	end
	local tries = LeanPlan.tries(n)
	local outcomes: { LeanPlan.Outcome } = {}
	local compact: { any } = {}
	local ok, err = pcall(function()
		for i, t in tries do
			local s = LeanPlan.setup(t, BotBrain.STANDING_Y, apex)
			tune:Invoke("Bot.VirtualLatency", t.lag)
			bot:Invoke("place", hitter, s.hitterAt, -Vector3.xAxis)
			bot:Invoke("place", blocker, s.blockerAt, s.blockerFacing)
			bot:Invoke("aimat", hitter, s.aimAt)
			task.wait(0.4)
			local n0 = rec:Invoke("count")
			local t0 = GameClock.now()
			launch:Invoke(s.ballFrom, s.ballV, nil, "Serve")
			local contact = t0 + s.contactAfter
			bot:Invoke("jump", hitter, t0 + s.hitterJumpAfter, { charge = 1 })
			bot:Invoke("jump", blocker, t0 + s.blockerJumpAfter, { charge = 0, block = true })
			-- the glide starts on the blocker's take-off frame (the brain's glide is decided at take-off too)
			local glided: boolean? = nil
			if t.side ~= 0 then
				local deadline = os.clock() + 1.5
				while os.clock() < deadline do
					local me = find(bot:Invoke("list"), blocker)
					if me and me.airborne then
						glided = bot:Invoke("glide", blocker, t.side)
						break
					end
					RunService.Heartbeat:Wait()
				end
			end
			waitUntil(contact, 2)
			-- the spike request is built from the hitter's root now (BotService.requestFor), so it goes at the contact;
			-- it reaches the server t.lag later (BotLatency), which is the injected lag
			bot:Invoke("touch", hitter, "Spike", contact)
			local me = find(bot:Invoke("list"), blocker)
			waitUntil(contact + LeanPlan.SETTLE, LeanPlan.SETTLE + 2)
			local all = MatchLog.split(rec:Invoke("dump"))
			local events: { any } = {}
			for j = n0 + 1, #all do
				local line = all[j]
				local ev = string.match(line, '"ev":"([%w_]+)"')
				if ev == "touch" or ev == "land" then
					table.insert(events, MatchLog.decode(line))
				end
			end
			local o = LeanPlan.outcome(events, hitter :: number, blocker :: number)
			o.leanAtContact = if me then me.lean or 0 else nil
			o.blockerZ = if me then me.pos.Z else nil
			outcomes[i] = o
			local pass, why = LeanPlan.tryOk(t, o)
			table.insert(compact, {
				row = t.name,
				pass = pass,
				why = why,
				glided = glided,
				lean = o.leanAtContact,
				blockerZ = o.blockerZ,
				landSide = o.landSide,
				rejected = o.rejected,
			})
			say(
				`try {i}`,
				string.format(
					"%s: %s (lean %s, blocker z %s, land side %s)",
					t.name,
					why,
					tostring(o.leanAtContact),
					if o.blockerZ then string.format("%.2f", o.blockerZ) else "?",
					tostring(o.landSide)
				)
			)
		end
	end)
	tune:Invoke("Bot.VirtualLatency", nil, true)
	bot:Invoke("passive", hitter, false)
	bot:Invoke("passive", blocker, false)
	bot:Invoke("autoserve", true)
	bot:Invoke("mode", "Off")
	bot:Invoke("stillpoint", "auto")
	if not ok then
		error(err, 0)
	end
	local all, rows, summary = LeanPlan.verdict(tries, outcomes)
	return {
		ok = all,
		summary = summary,
		data = { rows = rows, tries = compact, booted = boot.booted, latencyBefore = latencyBefore },
	}
end
