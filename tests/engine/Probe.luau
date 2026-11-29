--!strict
-- T-114 spec 0: what runs inside a Luau Execution task. Each step is measured, printed and kept even when a later
-- step fails, so the verdict (and the logs, if the task hits its deadline) says exactly what works:
--   1. RunService:IsServer / IsStudio / IsRunning, Players count (expected 0);
--   2. Heartbeat count + game time (time(), DistributedGameTime, os.clock) over 10 s of task.wait;
--   3. physics: an unanchored part dropped from y = 200, its fall after 2 s (the docs say physics doesn't run);
--   4. the game's server bootstrap (Net.createRemotes + every Service Init / Start, as src/server/init.server.luau),
--      since the place's own scripts don't start by themselves in a task;
--   5. a bots-only rally: BotDebug "mode" Bots6 spectate, 30 s, then "stats" (touches, rallies, score).
-- ok = steps 1, 2 and 4 work (the minimum the live scenarios need: a server, Heartbeat, the services). Physics is
-- reported, not required: bot bodies are anchored + kinematic and the ball is analytic (BallSim), so the game
-- itself doesn't use Roblox physics.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local function say(k: string, v: any)
	print(`[ENGINE] probe {k} = {tostring(v)}`)
end

local function step(data: { [string]: any }, name: string, fn: () -> any)
	local ok, r = pcall(fn)
	data[name] = if ok then r else { error = tostring(r) }
	if not ok then
		say(name .. ".error", r)
	end
end

local function bootstrap(): { [string]: any }
	local server = ServerScriptService:WaitForChild("Server", 5)
	assert(server, "ServerScriptService.Server is missing")
	local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net")) :: any
	Net.createRemotes()
	local folder = server:WaitForChild("Services")
	local children = folder:GetChildren()
	table.sort(children, function(a: Instance, b: Instance): boolean
		return a.Name < b.Name
	end)
	local mods: { any } = {}
	local names: { string } = {}
	for _, c in children do
		if c:IsA("ModuleScript") then
			table.insert(mods, require(c) :: any)
			table.insert(names, c.Name)
		end
	end
	for _, m in mods do
		m:Init()
	end
	for _, m in mods do
		m:Start()
	end
	say("services", #mods)
	return { count = #mods, names = names }
end

return function(_args: { [string]: any }): { [string]: any }
	local data: { [string]: any } = {}

	step(data, "runtime", function()
		local r = {
			isServer = RunService:IsServer(),
			isStudio = RunService:IsStudio(),
			isRunning = RunService:IsRunning(),
			players = #Players:GetPlayers(),
		}
		for k, v in r do
			say(tostring(k), v)
		end
		return r
	end)

	step(data, "clock", function()
		local beats = 0
		local conn = RunService.Heartbeat:Connect(function()
			beats += 1
		end)
		local t0, g0, c0 = time(), workspace.DistributedGameTime, os.clock()
		task.wait(10)
		conn:Disconnect()
		local r = {
			heartbeats = beats,
			timeAdvance = time() - t0,
			gameTimeAdvance = workspace.DistributedGameTime - g0,
			clockAdvance = os.clock() - c0,
		}
		for k, v in r do
			say(tostring(k), v)
		end
		return r
	end)

	step(data, "physics", function()
		local p = Instance.new("Part")
		p.Anchored = false
		p.Size = Vector3.new(2, 2, 2)
		p.Position = Vector3.new(0, 200, 300)
		p.Parent = workspace
		task.wait(2)
		local fell = 200 - p.Position.Y
		p:Destroy()
		say("physicsFall", fell)
		return { fall = fell, runs = fell > 1 }
	end)

	step(data, "bootstrap", bootstrap)

	step(data, "rally", function()
		local nd = ServerStorage:WaitForChild("NetDebug", 5)
		local fn = nd and nd:FindFirstChild("BotDebug")
		assert(fn and fn:IsA("BindableFunction"), "no ServerStorage.NetDebug.BotDebug")
		fn:Invoke("mode", "Bots6", nil, true)
		task.wait(30)
		local stats = fn:Invoke("stats")
		fn:Invoke("mode", "Off")
		local flat: { [string]: any } = {}
		for k, v in stats do
			flat[tostring(k)] = if type(v) == "table"
					or type(v) == "number"
					or type(v) == "string"
				then v
				else tostring(v)
		end
		say("rallyStats", game:GetService("HttpService"):JSONEncode(flat))
		return flat
	end)

	local rt, ck, bs = data.runtime, data.clock, data.bootstrap
	local okServer = type(rt) == "table" and rt.isServer == true
	local okBeat = type(ck) == "table" and type(ck.heartbeats) == "number" and ck.heartbeats > 100
	local okBoot = type(bs) == "table" and type(bs.count) == "number" and bs.count > 0
	local ok = okServer and okBeat and okBoot
	local summary = string.format(
		"server %s, heartbeats %s in 10 s, physics %s, services %s, rally %s",
		tostring(okServer),
		if type(ck) == "table" then tostring(ck.heartbeats) else "?",
		if type(data.physics) == "table" then tostring(data.physics.runs) else "?",
		if okBoot then tostring(bs.count) else "FAILED",
		if type(data.rally) == "table" and data.rally.error == nil then "ran" else "FAILED"
	)
	return { scenario = "probe", ok = ok, summary = summary, data = data }
end
