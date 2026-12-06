--!strict
-- T-206 (Coder C; R-205 item 2): real-contact coverage of the receive layer from match_record logs.
-- Usage: lune run tools/receive_coverage <dir-or-log> [more...] [fps=60]
-- Record the logs first (A-195's measure: 6v6, seeds 1-3, 20 rallies each):
--     lune run tools/match_record .cache/t206 3 1 20 60 1 6
-- Each log is replayed (MatchRecord.record with the header's options; every replayed line must equal the log's, as
-- tools/match_replay checks), and at every accepted Receive / Dive touch line the toucher's root (MatchSim bot pos +
-- facing) and the incoming path (the sim's ball before the touch replaces it) are read. The log line itself gives the
-- contact and time. tests/ReceiveCoverage drives the receive layer on each (row 27's drive) and prints the table.
-- A malformed touch line is counted (notes) and skipped; a log that doesn't replay (config / version / mismatch) is
-- reported and skipped, the tool exits 1 at the end.
-- T-207: the replay also keeps every bot's last FRAMES sim frames (MatchSim's onStep: prevPos / pos / facing / Zone
-- hitbox), so each touch gets its box entry by detect's own sweep (ReceiveCoverage.entryOf) and its class; then the
-- layer is driven with the contact time none / entry / oracle and with Q-146's options (ReceiveCoverage.report207).
-- `t206` as an argument prints only T-206's table (the T-207 drives are ~14 per contact).
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local Config = require("../src/shared/Config") :: any
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local MatchSim = require("../tests/MatchSim")
local ReceiveCoverage = require("../tests/ReceiveCoverage")
local Trajectory = require("../src/shared/Trajectory")
local Zone = require("../src/shared/Zone")

local fps = 60
local only206 = false
local FRAMES = 240 -- 4 s of body history per bot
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
for _, arg in process.args do
	local f = string.match(arg, "^fps=(%d+)$")
	if f then
		fps = tonumber(f) :: number
	elseif arg == "t206" then
		only206 = true
	else
		add(arg)
	end
end
if #paths == 0 then
	print("usage: lune run tools/receive_coverage <dir-or-log> [more...] [fps=60] [t206]")
	process.exit(2)
end

type Captured = {
	touch: ReceiveCoverage.Touch,
	root: CFrame,
	traj: Trajectory.Trajectory,
	incoming: string,
	entry: number?,
	entryWhy: string?,
	earliest: number,
}

local notes: { [string]: number } = {}
local function note(k: string)
	notes[k] = (notes[k] or 0) + 1
end
local failed = false
local captured: { Captured } = {}
local hash = MatchLog.configHash(Config)

for _, path in paths do
	local lines = MatchLog.split(fs.readFile(path))
	local okH, header = pcall(MatchLog.decode, lines[1] or "")
	if not okH or type(header) ~= "table" or header.ev ~= "header" then
		print(`{path}: no header, skipped`)
		failed = true
		continue
	end
	if header.version ~= MatchLog.VERSION or header.configHash ~= hash then
		print(
			`{path}: recorded on config {header.configHash} v{header.version}, this tree {hash}: re-record it`
		)
		failed = true
		continue
	end
	local sim: MatchSim.Sim? = nil
	local mismatch: number? = nil
	local STOP = "receive_coverage: mismatch"
	local ok, err = pcall(function()
		local rings: { [number]: { ReceiveCoverage.BodyFrame } } = {}
		local lastG = 0
		local function frameOf(b: any, g: number): ReceiveCoverage.BodyFrame
			return {
				gPrev = lastG,
				g = g,
				prevPos = b.prevPos,
				pos = b.pos,
				facing = b.facing,
				mult = Zone.multipliers(b.zone, g).hitbox,
			}
		end
		MatchRecord.record(MatchRecord.optionsOf(header), header.length, header.sha, function(s)
			sim = s
			lastG = s.game
			s.onRallyStart = function(r: MatchSim.Sim)
				lastG = r.game
			end
			s.onStep = function(r: MatchSim.Sim)
				if r.game <= lastG then
					return -- a freeze frame: game time and the bodies stand still
				end
				for _, b in r.bots do
					local ring = rings[b.id]
					if not ring then
						ring = {}
						rings[b.id] = ring
					end
					table.insert(ring, frameOf(b, r.game))
					if #ring > FRAMES then
						table.remove(ring, 1)
					end
				end
				lastG = r.game
			end
		end, function(line: string, index: number)
			local logged = lines[index + 1]
			if not MatchRecord.sameLine(logged, line) then
				mismatch = index + 1
				error(STOP, 0)
			end
			if not string.find(line, '"ev":"touch"', 1, true) then
				return
			end
			local touch, why = ReceiveCoverage.touchOf(logged)
			if not touch then
				if why ~= "skip" then
					note(`malformed_{why}`)
				end
				return
			end
			local s = sim :: MatchSim.Sim
			local bot: any = nil
			for _, b in s.bots do
				if b.id == touch.who then
					bot = b
				end
			end
			local ball = s.ball
			if bot == nil or ball == nil then
				note("no_bot_or_ball")
				return
			end
			local root = ReceiveCoverage.rootOf(bot.pos, bot.facing)
			if root == nil then
				note("malformed_root")
				return
			end
			local incoming = if ball.serve then "serve" else string.lower(tostring(ball.kind))
			local frames = table.clone(rings[bot.id] or {})
			table.insert(frames, frameOf(bot, s.game))
			local earliest = math.max(ball.traj.t0, ball.visibleAt or ball.traj.t0)
			local entry, why = ReceiveCoverage.entryOf(ball.traj, frames, touch.kind, touch.t, earliest)
			table.insert(captured, {
				touch = touch,
				root = root,
				traj = ball.traj,
				incoming = incoming,
				entry = entry,
				entryWhy = why,
				earliest = earliest,
			})
		end)
	end)
	if not ok then
		if mismatch then
			print(`{path}: replay diverges at line {mismatch}: skipped`)
		else
			print(`{path}: replay error {err}: skipped`)
		end
		failed = true
		continue
	end
end

local rows: { ReceiveCoverage.Row } = {}
local items: { ReceiveCoverage.Item } = {}
for _, c in captured do
	local tAt, off = ReceiveCoverage.touchTime(c.traj, c.touch.contact, c.touch.t)
	if off > 0.05 then
		note("contact_off_path") -- the touch's contact isn't on the incoming path (a server-resolved ball)
		continue
	end
	local m = ReceiveCoverage.measure(c.traj, c.root, tAt, fps)
	table.insert(rows, { label = "", kind = c.touch.kind, incoming = c.incoming, m = m })
	if only206 then
		continue
	end
	if c.entryWhy then
		note(`entry_{c.entryWhy}`)
	end
	local entry = c.entry
	if entry == nil then
		continue
	end
	local function drive(entryT: number?, p: any): ReceiveCoverage.Measure
		return ReceiveCoverage.measure(c.traj, c.root, tAt, fps, { align = true, entryT = entryT, p = p })
	end
	local opts = {}
	for _, o in ReceiveCoverage.OPTIONS do
		local p = ReceiveCoverage.withParams(o.over)
		opts[o.name] = { today = drive(nil, p), oracle = drive(tAt, p) }
	end
	table.insert(items, {
		kind = c.touch.kind,
		incoming = c.incoming,
		class = ReceiveCoverage.classify(entry, c.touch.t, ReceiveCoverage.TOL),
		t = c.touch.t,
		entry = entry,
		today = m,
		src = { none = drive(nil, nil), entry = drive(entry, nil), oracle = drive(tAt, nil) },
		opts = opts,
		d = ReceiveCoverage.localOf(c.root, m.ball),
		height = m.ball.Y - c.root.Position.Y,
	})
end

print(`{#paths} logs, {#rows} receive / dive contacts @ {fps} fps`)
for _, line in ReceiveCoverage.report(rows, notes) do
	print(line)
end
if not only206 then
	print("")
	for _, line in ReceiveCoverage.report207(items, nil) do
		print(line)
	end
end
if failed then
	process.exit(1)
end
