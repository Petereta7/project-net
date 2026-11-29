--!strict
-- A-075 b / A-077 item 2: where pin attacks cross the net against the nearest blocker's box (T-090 part 9d's
-- diagnosis, from MatchLogs). For every non-serve Spike whose contact is a pin contact (|Z| >= Bot.SealPinZ) and whose
-- `attack` event (AttackProbe) names a nearest blocker: the spike's path (the touch's contact + v0, BallSim's Spike
-- feel) crosses the net plane X = 0 at some Z; against that blocker's box centre at contact (box Z +- Block.Width / 2):
--   * inside     the crossing is inside the box's Z span;
--   * outside    past the box edge on the pin side (the outside hand: "past the outside hand");
--   * cross      past the box edge on the court's middle side.
-- Each row: attacks, kills (the attacking team won the point and nobody touched the ball after the spike).
-- Usage: lune run tools/line_cross <dir-or-log> [more...]   (a directory reads every *.jsonl under it, one level deep)
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local MatchRecord = require("../tests/MatchRecord")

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
	else
		table.insert(paths, path)
	end
end
for _, arg in process.args do
	add(arg)
end
if #paths == 0 then
	print("usage: lune run tools/line_cross <dir-or-log> [more...]")
	process.exit(2)
end

local pinZ = Config.Bot.SealPinZ
local half = Tune.get("Block.Width") / 2
local g, k = BallSim.feelFor("Spike")

local function v3(a: any): Vector3?
	if type(a) == "table" and #a == 3 then
		return Vector3.new(a[1], a[2], a[3])
	end
	return nil
end

type Row = { n: number, kills: number }
local rows: { [string]: Row } = {}
local order = { "inside", "outside", "cross", "no blocker / no crossing" }
for _, key in order do
	rows[key] = { n = 0, kills = 0 }
end
local pins = 0

for _, path in paths do
	local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
	local pending: { { key: string, team: string } } = {} -- this rally's classified attacks, waiting for the point
	local lastSpike: any = nil
	local openAttack: { key: string, team: string }? = nil -- the latest attack, until another touch
	for _, e in events do
		local ev = e.ev
		if ev == "rally" then
			pending, lastSpike, openAttack = {}, nil, nil
		elseif ev == "touch" and e.accepted then
			openAttack = nil
			lastSpike = if e.kind == "Spike" and not e.serve then e else nil
		elseif ev == "attack" and lastSpike and lastSpike.frame == e.frame and lastSpike.who == e.hitter then
			local contact, v0 = v3(lastSpike.contact), v3(lastSpike.v0)
			if contact and v0 and math.abs(contact.Z) >= pinZ then
				pins += 1
				local key = "no blocker / no crossing"
				local box = v3(e.box)
				local traj = Trajectory.new(contact, v0, 0, nil, g, k)
				local tx = Trajectory.planeCrossTime(traj, "X", 0, 2)
				if box and tx then
					local z = Trajectory.positionAt(traj, tx).Z
					local s = if contact.Z >= 0 then 1 else -1 -- the pin's side
					if math.abs(z - box.Z) <= half then
						key = "inside"
					elseif (z - box.Z) * s > 0 then
						key = "outside"
					else
						key = "cross"
					end
				end
				local a = { key = key, team = lastSpike.team }
				table.insert(pending, a)
				openAttack = a
				rows[key].n += 1
			end
		elseif ev == "point" then
			if openAttack and e.team == openAttack.team then
				rows[openAttack.key].kills += 1
			end
			pending, lastSpike, openAttack = {}, nil, nil
		end
	end
end

local function pct(n: number, d: number): string
	return if d > 0 then string.format("%.1f %%", 100 * n / d) else "-"
end
print(
	string.format("%d logs, %d pin attacks (|contact Z| >= %g), box half width %g", #paths, pins, pinZ, half)
)
for _, key in order do
	local r = rows[key]
	print(
		string.format(
			"  %-26s %5d (%s of pin attacks)  kills %d (%s)",
			key,
			r.n,
			pct(r.n, pins),
			r.kills,
			pct(r.kills, r.n)
		)
	)
end
