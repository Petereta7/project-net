--!strict
-- A-217 (Coder A, 2026-12-06): T-206's real receive / dive contacts as a fixture for the rigid layer's rows
-- (tests/ReceiveRigidRows rows 67b / 68b), so they run without match logs on the machine.
-- Usage: lune run tools/receive_contacts <dir-or-log> [more...] [out=tests/data/ReceiveContacts.json]
-- Record the logs first (T-206 / A-195's measure: 6v6, seeds 1-3, 20 rallies each):
--     lune run tools/match_record .cache/a217rc 3 1 20 60 1 6
-- Each log is replayed (MatchRecord.record, every replayed line must equal the log's, as tools/receive_coverage); at
-- every accepted Receive / Dive touch the toucher's root (ReceiveCoverage.rootOf: MatchSim bot pos + facing) and the
-- incoming path (the sim's ball before the touch replaces it) are taken, as T-206 does. The path is moved into
-- RigidDrive's canonical frame (RigidDrive.ROOT, an upright yaw + shift: gravity and the lateral curves stay what they
-- are) and its time onto RigidDrive.T0 = the run's start, max(the ball visible, touch - LEAD). The fixture keeps the
-- path (p0, v0, t0, curves, gravity, drag), the run's span (to the touch + TAIL), the touch's and the contact's times,
-- all relative, and the world-space root (position + look) and contact the move was made from.
-- A touch whose contact isn't on the incoming path (> 0.05 stud: a server-resolved ball) is skipped and counted.
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local Config = require("../src/shared/Config") :: any
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local MatchSim = require("../tests/MatchSim")
local ReceiveCoverage = require("../tests/ReceiveCoverage")
local RigidDrive = require("../tests/RigidDrive")
local Trajectory = require("../src/shared/Trajectory")

local LEAD = 1.0 -- seconds of the incoming path before the touch the run starts at (the layer plans ~0.6 s ahead)
local TAIL = 0.6 -- seconds after the touch the run keeps going (RigidDrive's tail 0.5 + the let-go)

local out = "tests/data/ReceiveContacts.json"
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
	local o = string.match(arg, "^out=(.+)$")
	if o then
		out = o
	else
		add(arg)
	end
end
if #paths == 0 then
	print(
		"usage: lune run tools/receive_contacts <dir-or-log> [more...] [out=tests/data/ReceiveContacts.json]"
	)
	process.exit(2)
end

local function arr(v: Vector3): { number }
	return { v.X, v.Y, v.Z }
end

local hash = MatchLog.configHash(Config)
local notes: { [string]: number } = {}
local function note(k: string)
	notes[k] = (notes[k] or 0) + 1
end
local contacts = {}
local failed = false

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
	local name = string.match(path, "([^/\\]+)%.jsonl$") or path
	local sim: MatchSim.Sim? = nil
	local mismatch: number? = nil
	local ok, err = pcall(function()
		MatchRecord.record(MatchRecord.optionsOf(header), header.length, header.sha, function(s)
			sim = s
		end, function(line: string, index: number)
			local logged = lines[index + 1]
			if not MatchRecord.sameLine(logged, line) then
				mismatch = index + 1
				error("receive_contacts: mismatch", 0)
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
			local traj = ball.traj
			local tAt, off = ReceiveCoverage.touchTime(traj, touch.contact, touch.t)
			if off > 0.05 then
				note("contact_off_path")
				return
			end
			local earliest = math.max(traj.t0, ball.visibleAt or traj.t0)
			local start = math.max(earliest, touch.t - LEAD)
			-- into RigidDrive's frame: world -> the toucher's root -> RigidDrive.ROOT; time start -> T0
			local m = RigidDrive.ROOT * root:Inverse()
			local curves = {}
			for _, c in traj.curves or {} do
				table.insert(
					curves,
					{ a = arr(m:VectorToWorldSpace(c.amplitude)), f = c.frequency, ph = c.phase }
				)
			end
			table.insert(contacts, {
				label = `{name} #{index} {touch.kind} {if ball.serve
					then "serve"
					else string.lower(tostring(ball.kind))} bot {touch.who}`,
				kind = touch.kind,
				p0 = arr(m * traj.p0),
				v0 = arr(m:VectorToWorldSpace(traj.v0)),
				t0 = traj.t0 - start,
				curves = curves,
				gravity = traj.gravity,
				drag = traj.drag,
				touch = touch.t - start,
				contactT = tAt - start,
				span = touch.t - start + TAIL,
				-- the world-space toucher and contact (tests/ReceiveRigidRows row 70a re-checks the move from these)
				world = {
					root = arr(root.Position),
					look = arr(root.LookVector),
					contact = arr(touch.contact),
				},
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
	end
end

local doc = {
	note = "A-217: T-206's real receive / dive contacts in RigidDrive's frame (tools/receive_contacts); times relative to RigidDrive.T0",
	configHash = hash,
	logs = #paths,
	lead = LEAD,
	tail = TAIL,
	skipped = notes,
	contacts = contacts,
}
fs.writeFile(out, serde.encode("json", doc, true))
local nR, nD = 0, 0
for _, c in contacts do
	if c.kind == "Dive" then
		nD += 1
	else
		nR += 1
	end
end
local skips = {}
for k, v in notes do
	table.insert(skips, `{k} {v}`)
end
table.sort(skips)
print(
	`{#paths} logs -> {#contacts} contacts ({nR} Receive, {nD} Dive) -> {out}; skipped: {if #skips > 0
		then table.concat(skips, ", ")
		else "none"}`
)
if failed then
	process.exit(1)
end
