--!strict
-- T-084: replay MatchLog files and check every event (decisions, touches, landings, points, snaps) matches.
-- Usage: lune run tools/match_replay <log.jsonl> [more logs...]   (exit 1 on any mismatch)
--        lune run tools/match_replay <log.jsonl> --stop <frame>   (T-094: replay up to that frame, check every event
--        before it, then print that rally's sim log and every bot's root / task there)
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

local paths = {}
local stopFrame: number? = nil
local i = 1
while i <= #process.args do
	local arg = process.args[i]
	if arg == "--stop" then
		stopFrame = tonumber(process.args[i + 1])
		assert(stopFrame, "--stop needs a frame number")
		i += 2
	else
		table.insert(paths, arg)
		i += 1
	end
end

local bad = 0
for _, path in paths do
	local t0 = os.clock()
	local r = MatchRecord.replay(MatchLog.split(fs.readFile(path)), stopFrame)
	if r.ok and r.stopped and r.sim then
		local sim = r.sim :: any
		print(
			string.format(
				"%s  STOP at frame %d: %d events matched  (%.1f s)",
				path,
				sim.frame,
				r.events,
				os.clock() - t0
			)
		)
		print(string.format("rally %d, game t %.3f; this rally's log:", sim.rallyNo, sim.game))
		for _, line in sim.log do
			print("  " .. line)
		end
		local ball = sim.ball
		if ball then
			print(string.format("ball: %s v%d by %s", ball.kind, ball.version, tostring(ball.toucher)))
		end
		for _, b in sim.bots do
			local task = b.task
			print(
				string.format(
					"  bot %d %s %-8s at (%.1f, %.1f, %.1f) task %s%s",
					b.id,
					b.team,
					b.role,
					b.pos.X,
					b.pos.Y,
					b.pos.Z,
					if task then task.kind else "-",
					if task and task.defence then " / " .. task.defence else ""
				)
			)
		end
	elseif r.ok then
		print(string.format("%s  OK  %d events, 0 mismatches  (%.1f s)", path, r.events, os.clock() - t0))
	else
		bad += 1
		print(`{path}  FAIL ({r.reason}) at line {r.line}`)
		print(`  expected: {string.sub(r.expected or "-", 1, 400)}`)
		print(`  got:      {string.sub(r.got or "-", 1, 400)}`)
	end
end
if bad > 0 then
	process.exit(1)
end
