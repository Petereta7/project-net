--!strict
-- R-117: twitch / stuck events (src/shared/StuckDetect) over headless matches (tests/MatchSim + tests/StuckSim).
-- Usage: lune run tools/stuck_detect [--matches 60] [--seed0 8500] [--length set|<rallies>] [--workers 10]
--                                   [--roles <spec>] [--show 20] [--set <Path=value,...>]
--   --set <list>    TuneList overrides for every match (Tune.set, checked), e.g. "Bot.RunUpEndsAtTakeoff=0" (R-125's
--                   control arm: the pre-R-117 run-up).
--   --roles <spec>  humans on team A going Player -> Spectator -> Player mid-match (tests/RoleSwitch): "humans=2,every=4"
--                   (each human toggles its role every 4 rallies, mid-rally) or "<rally>:<human>:<Spectator|Player>[@<frac>],..."
--                   e.g. "3:1:Spectator@0.5,6:1:Player,4:2:Spectator@0.9" (frac = when in the rally's first 4 s).
--   --worker <seed0> <count>  (internal) run those matches and print one JSON line per match.
-- Defaults are the phase standard's: 6v6, 60 fps, difficulty 1, no practice cooldown.
local roblox = require("@lune/roblox") :: any
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchSim = require("../tests/MatchSim")
local RoleSwitch = require("../tests/RoleSwitch")
local StuckDetect = require("../src/shared/StuckDetect")
local StuckSim = require("../tests/StuckSim")
local Tune = require("../src/shared/Tune")

local SET_CAP = 400

local args = process.args
local opt: { [string]: string } = {}
local i = 1
local worker: { number }? = nil
while i <= #args do
	local a = args[i]
	if a == "--worker" then
		worker = { tonumber(args[i + 1]) :: number, tonumber(args[i + 2]) :: number }
		i += 3
	elseif string.sub(a, 1, 2) == "--" and args[i + 1] then
		opt[string.sub(a, 3)] = args[i + 1]
		i += 2
	else
		print(`stuck_detect: unknown argument {a}`)
		process.exit(2)
	end
end
local length: number | string = if opt.length == nil or opt.length == "set"
	then "set"
	else tonumber(opt.length) :: number
local roles = if opt.roles then RoleSwitch.parse(opt.roles) else nil
if opt.roles and not roles then
	print(`stuck_detect: bad --roles {opt.roles}`)
	process.exit(2)
end

local overrides: { { path: string, value: number } } = {}
for item in string.gmatch(opt.set or "", "[^,]+") do
	local path, v = string.match(item, "^%s*([%w%.]+)%s*=%s*([^%s]+)%s*$")
	local value = if v then tonumber(v) else nil
	if not path or value == nil or not Tune.isListed(path) then
		print(`stuck_detect: bad --set item {item} (Path=value of a TuneList entry)`)
		process.exit(2)
	end
	table.insert(overrides, { path = path :: string, value = value :: number })
end

local function runOne(seed: number): { [string]: any }
	Tune.resetAll()
	for _, o in overrides do
		Tune.set(o.path, o.value)
	end
	local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = seed, practice = false, difficulty = 1 })
	local d = StuckDetect.new()
	if roles then
		RoleSwitch.attach(sim, roles)
	end
	StuckSim.attach(sim, d)
	local ok, err = pcall(function()
		if length == "set" then
			while sim.sets.A + sim.sets.B == 0 and sim.rallyNo < SET_CAP do
				MatchSim.rally(sim)
			end
		else
			for _ = 1, length :: number do
				MatchSim.rally(sim)
			end
		end
	end)
	local evs = {}
	for _, e in d.events do
		table.insert(evs, {
			id = e.id,
			kind = e.kind,
			at = e.at,
			dur = e.untilT - e.from,
			net = e.net,
			reversals = e.reversals,
			path = e.path,
			goalDist = e.goalDist,
			pos = { e.pos.X, e.pos.Z },
			goal = { e.goal.X, e.goal.Z },
			info = e.info,
		})
	end
	return {
		seed = seed,
		rallies = sim.rallyNo,
		ok = ok,
		err = if ok then nil else string.sub(tostring(err), 1, 400),
		events = evs,
		roleCounts = if roles then (sim :: any).roleCounts else nil,
	}
end

if worker then
	for s = worker[1], worker[1] + worker[2] - 1 do
		print(serde.encode("json", runOne(s)))
	end
	process.exit(0)
end

local matches = tonumber(opt.matches) or 60
local seed0 = tonumber(opt.seed0) or 8500
local workers = math.min(tonumber(opt.workers) or 10, matches)
local show = tonumber(opt.show) or 20
local t0 = os.clock()
local results: { { [string]: any } } = {}
local failures: { string } = {}
local pending = workers
local per = math.ceil(matches / workers)
for w = 1, workers do
	local from = seed0 + (w - 1) * per
	local count = math.min(per, seed0 + matches - from)
	if count <= 0 then
		pending -= 1
		continue
	end
	task.spawn(function()
		local a = { "run", "tools/stuck_detect", "--worker", tostring(from), tostring(count) }
		if opt.length then
			table.insert(a, "--length")
			table.insert(a, opt.length)
		end
		if opt.roles then
			table.insert(a, "--roles")
			table.insert(a, opt.roles)
		end
		if opt.set then
			table.insert(a, "--set")
			table.insert(a, opt.set)
		end
		local r = process.exec("lune", a)
		if not r.ok then
			table.insert(failures, `worker {w} exit {r.code}: {string.sub(r.stderr, 1, 400)}`)
		end
		for line in string.gmatch(r.stdout, "[^\n]+") do
			local ok, decoded = pcall(serde.decode, "json" :: any, line)
			if ok and type(decoded) == "table" then
				table.insert(results, decoded :: any)
			end
		end
		pending -= 1
	end)
end
while pending > 0 do
	task.wait(0.2)
end
table.sort(results, function(a, b)
	return a.seed < b.seed
end)

local counts = { twitch = 0, turnaround = 0, stuck = 0 }
local byTask: { [string]: number } = {}
local rallies, invariant = 0, 0
local roleTotals: { [string]: number } = {}
local all = {}
for _, r in results do
	rallies += r.rallies
	for k, v in r.roleCounts or {} do
		roleTotals[k] = (roleTotals[k] or 0) + v
	end
	if not r.ok then
		invariant += 1
		print(`seed {r.seed}: {r.err}`)
	end
	for _, e in r.events do
		counts[e.kind] += 1
		local k = `{e.kind}/{if e.info then e.info.task else "?"}`
		byTask[k] = (byTask[k] or 0) + 1
		e.seed = r.seed
		table.insert(all, e)
	end
end
print(
	string.format(
		"stuck_detect: %d matches (seeds %d-%d, %s%s), %d rallies, %d invariant fails, %.0f s",
		#results,
		seed0,
		seed0 + matches - 1,
		tostring(length),
		(if opt.roles then `, roles {opt.roles}` else "") .. (if opt.set then `, set {opt.set}` else ""),
		rallies,
		invariant,
		os.clock() - t0
	)
)
print(
	`  twitch {counts.twitch}  stuck {counts.stuck}  (turnaround {counts.turnaround}: one out-and-back run, normal play)`
)
if opt.roles then
	print(
		`  role sets: spectate {roleTotals.spectate or 0}, play {roleTotals.play or 0}; hand-offs at rally start: leave {roleTotals.leave or 0}, join {roleTotals.join or 0}`
	)
end
local keys = {}
for k in byTask do
	table.insert(keys, k)
end
table.sort(keys)
for _, k in keys do
	print(`    {k}: {byTask[k]}`)
end
local shown = 0
for _, e in all do
	if e.kind == "turnaround" and not opt.turnarounds then
		continue
	end
	shown += 1
	if shown > show then
		print("  ... more")
		break
	end
	print(
		string.format(
			"  seed %d rally %s bot %d %s t=%.2f dur %.2f s net %.2f path %.2f rev %d goal %.1f away (%s) pos (%.1f, %.1f) goal (%.1f, %.1f)",
			e.seed,
			tostring(e.info and e.info.rally),
			e.id,
			e.kind,
			e.at,
			e.dur,
			e.net,
			e.path,
			e.reversals,
			e.goalDist,
			tostring(e.info and e.info.task),
			e.pos[1],
			e.pos[2],
			e.goal[1],
			e.goal[2]
		)
	)
end
for _, f in failures do
	print(`  FAILED {f}`)
end
if #failures > 0 or #results < matches then
	process.exit(1)
end
