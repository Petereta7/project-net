--!strict
-- T-097 part 2: the intent board's acceptance metrics from MatchLog files (a directory reads every *.jsonl under it,
-- one level of worker folders too). Every defence commit (the `read` event, BotBrain.commitDefence's audit) carries:
--   * coverage  the share of the read's lane-odds mass the defence covers (BotBrain.defenceCoverage);
--   * overlap   the share of the covered mass covered by two or more defenders;
--   * blockers  our block at the commit (0 / 1 / 2 / 3);
--   * board     whether the commit came from the intent board (Bot.IntentBoard 1) or T-090's nearest-owner loop.
-- Prints, per arm (board / no board): commits, mean coverage, mean overlap, the share of commits with any overlap, and
-- blockers per attack. Dig / kill / block % are in the sweep's own report.txt (match_stats).
-- Logs from before T-097 part 2 have no coverage; those reads are counted as "no audit".
-- A-107 retasks (dithering, measured): per attack (an accepted Set touch to the next touch, the contact) and per bot of
-- the other team, how many times its target spot (a `decision` event's task goal) moves > 1 stud from the goal it had
-- (its last goal before the set). Per arm (the header's Bot.IntentBoard / Bot.IntentKeep): attack x bot count, mean
-- and max retasks, and how many moved more than twice (the plan points now: the set and the take-off).
-- Usage: lune run tools/intent_table <dir-or-log> [more...]
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")

local paths: { string } = {}
local function add(path: string)
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				add(full)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(paths, full)
			end
		end
	elseif fs.isFile(path) then
		table.insert(paths, path)
	else
		print(`not found: {path}`)
		process.exit(2)
	end
end
if #process.args == 0 then
	print("usage: lune run tools/intent_table <dir-or-log> [more...]")
	process.exit(2)
end
for _, a in process.args do
	add(a)
end

type Arm = { n: number, cov: number, over: number, anyOver: number, blockers: { [number]: number } }
local arms: { [string]: Arm } = {}
local noAudit = 0

for _, path in paths do
	for line in string.gmatch(fs.readFile(path), "[^\n]+") do
		local e = if string.find(line, '"ev":"read"', 1, true) then MatchLog.decode(line) :: any else {}
		if e.ev == "read" then
			if type(e.coverage) ~= "number" then
				noAudit += 1
			else
				local key = if e.board then "board" else "no board"
				local arm = arms[key]
				if not arm then
					arm = { n = 0, cov = 0, over = 0, anyOver = 0, blockers = {} }
					arms[key] = arm
				end
				arm.n += 1
				arm.cov += e.coverage
				arm.over += e.overlap or 0
				if (e.overlap or 0) > 0 then
					arm.anyOver += 1
				end
				local k = math.min(e.blockers or 0, 3)
				arm.blockers[k] = (arm.blockers[k] or 0) + 1
			end
		end
	end
end

-- A-107 retasks (dithering, measured), see the header comment.
type Retask = { n: number, sum: number, max: number, over2: number }
local retasks: { [string]: Retask } = {}
local RETASK_MOVE = 1 -- studs

local function vec(v: any): Vector3?
	if typeof(v) == "Vector3" then
		return v
	elseif type(v) == "table" and type(v[1]) == "number" then
		return Vector3.new(v[1], v[2], v[3])
	end
	return nil
end

local function countRetasks(lines: { any })
	local header = lines[1]
	if not header or header.ev ~= "header" or type(header.teams) ~= "table" then
		return
	end
	local tune = header.tune or {}
	local board = (tune["Bot.IntentBoard"] or 0) >= 0.5
	local keep = (tune["Bot.IntentKeep"] or 0) >= 0.5
	local key = if not board then "board 0" elseif keep then "board 1 keep 1" else "board 1 keep 0"
	local teamOf: { [number]: string } = {}
	for team, list in header.teams do
		for _, b in list do
			teamOf[b.id] = team
		end
	end
	local goal: { [number]: Vector3 } = {}
	local window: { defending: string, moves: { [number]: number } }? = nil
	local function close()
		local w = window
		if w then
			local arm = retasks[key]
			if not arm then
				arm = { n = 0, sum = 0, max = 0, over2 = 0 }
				retasks[key] = arm
			end
			for id, team in teamOf do
				if team == w.defending then
					local m = w.moves[id] or 0
					arm.n += 1
					arm.sum += m
					arm.max = math.max(arm.max, m)
					if m > 2 then
						arm.over2 += 1
					end
				end
			end
		end
		window = nil
	end
	for _, e in lines do
		if e.ev == "touch" then
			close()
			if e.kind == "Set" and e.accepted ~= false and (e.team == "A" or e.team == "B") then
				window = { defending = if e.team == "A" then "B" else "A", moves = {} }
			end
		elseif e.ev == "rally" or e.ev == "point" then
			close()
		elseif e.ev == "decision" and type(e.params) == "table" then
			local g = vec(e.params.goal)
			local id = e.bot
			if g and type(id) == "number" then
				local was = goal[id]
				local w = window
				if w and teamOf[id] == w.defending and was and (g - was).Magnitude > RETASK_MOVE then
					w.moves[id] = (w.moves[id] or 0) + 1
				end
				goal[id] = g
			end
		end
	end
	close()
end

for _, path in paths do
	local lines: { any } = {}
	for line in string.gmatch(fs.readFile(path), "[^\n]+") do
		-- decode only what countRetasks reads (the logs are mostly snaps and presses)
		if
			string.find(line, '"ev":"header"', 1, true)
			or string.find(line, '"ev":"touch"', 1, true)
			or string.find(line, '"ev":"rally"', 1, true)
			or string.find(line, '"ev":"point"', 1, true)
			or (string.find(line, '"ev":"decision"', 1, true) and string.find(line, '"goal":', 1, true))
		then
			table.insert(lines, MatchLog.decode(line))
		end
	end
	countRetasks(lines)
end

print(`logs {#paths}  reads with no audit (old logs / no lanes) {noAudit}`)
for _, key in { "no board", "board" } do
	local arm = arms[key]
	if arm then
		local split: { string } = {}
		for k = 0, 3 do
			table.insert(split, string.format("%d: %.1f %%", k, 100 * (arm.blockers[k] or 0) / arm.n))
		end
		print(
			string.format(
				"%-8s commits %d  coverage %.3f  overlap %.3f  commits with overlap %.1f %%  blockers %s",
				key,
				arm.n,
				arm.cov / arm.n,
				arm.over / arm.n,
				100 * arm.anyOver / arm.n,
				table.concat(split, "  ")
			)
		)
	end
end
for _, key in { "board 0", "board 1 keep 0", "board 1 keep 1" } do
	local r = retasks[key]
	if r and r.n > 0 then
		print(
			string.format(
				"retasks %-15s attack x bot %d  mean %.3f  max %d  more than 2: %d (%.2f %%)",
				key,
				r.n,
				r.sum / r.n,
				r.max,
				r.over2,
				100 * r.over2 / r.n
			)
		)
	end
end
