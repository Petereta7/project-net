--!strict
-- T-155 (second-opinion worry: the fixed block exit self-nets from 3-4 studs off the net): of every accepted Block touch
-- in MatchLogs, how many paths go back to the BLOCKER's own side. The path = the touch's contact + v0 with the Block
-- feel (BallSim.feelFor; `--old` = the pre-T-155 feel and TimeScale 0.7, tests/OldBall, for logs recorded before
-- T-155). The blocker's side = the side opposite the attack it blocked (the last other-team touch's contact).
--   own side   the path (net ignored) comes down on the blocker's side of the net plane (a touch the blocker's team
--              plays on: common, not a fault)
--   net        the path meets the net mesh (crosses the X = 0 plane inside the net's span below the tape + radius):
--              the self-net the review worried about; also split by contacts within 4 studs of the net plane
-- Usage: lune run tools/block_selfnet [--old] <dir-or-log> [more...]   (a directory: every *.jsonl, nested)
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BallSim = require("../src/shared/BallSim")
local Court = require("../src/shared/Court")
local MatchLog = require("../src/shared/MatchLog")
local Trajectory = require("../src/shared/Trajectory")
local OldBall = require("../tests/OldBall")

local old = false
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
	if arg == "--old" then
		old = true
	else
		add(arg)
	end
end
if #paths == 0 then
	print("usage: lune run tools/block_selfnet [--old] <dir-or-log> [more...]")
	process.exit(2)
end

local function v3(a: any): Vector3?
	if type(a) == "table" and #a == 3 then
		return Vector3.new(a[1], a[2], a[3])
	end
	return nil
end

local function run()
	local g, k = BallSim.feelFor("Block")
	local r = BallSim.radius()
	local top = Court.netTopY()
	local floorY = BallSim.floorContactY()
	local halfNet = BallSim.netHalfWidth()
	local n, own, net = 0, 0, 0
	local nearN, nearNet = 0, 0 -- contacts within 4 studs of the net plane
	for _, path in paths do
		local lastOther: { [string]: Vector3 } = {} -- team -> the other team's last touch contact
		for line in string.gmatch(fs.readFile(path), "[^\n]+") do
			local ok, e = pcall(MatchLog.decode, line)
			if not ok or type(e) ~= "table" or e.ev ~= "touch" or e.accepted ~= true then
				continue
			end
			local contact, v0 = v3(e.contact), v3(e.v0)
			if not (contact and v0) then
				continue
			end
			local team = e.team
			if e.kind == "Block" then
				local attack = lastOther[team]
				if attack then
					n += 1
					local ownSign = if Court.sideOf(attack) == "A" then 1 else -1 -- blocker = the other half
					local traj = Trajectory.new(contact, v0, 0, nil, g, k)
					local _, land = Trajectory.landing(traj, floorY)
					local isOwn = land.X * ownSign > 0
					local cross = Trajectory.planeCrossTime(traj, "X", 0)
					local hitsNet = false
					if cross then
						local p = Trajectory.positionAt(traj, cross)
						hitsNet = p.Y < top + r and p.Y > floorY and math.abs(p.Z) <= halfNet
					end
					if isOwn then
						own += 1
					end
					if hitsNet then
						net += 1
					end
					if math.abs(contact.X) <= 4 then
						nearN += 1
						if hitsNet then
							nearNet += 1
						end
					end
				end
			end
			-- this touch is the other team's last touch for the opposite team
			for _, other in { "A", "B" } do
				if other ~= team then
					lastOther[other] = contact
				end
			end
		end
	end
	local function pct(a: number, b: number): string
		return if b > 0 then string.format("%.1f %%", 100 * a / b) else "-"
	end
	print(
		string.format(
			"%d logs, %d blocks (feel g %.1f k %.3f%s)",
			#paths,
			n,
			g,
			k,
			if old then ", --old" else ""
		)
	)
	print(string.format("  path comes down on the blocker's own side: %d (%s)", own, pct(own, n)))
	print(string.format("  path meets the net mesh: %d (%s)", net, pct(net, n)))
	print(
		string.format(
			"  contacts within 4 studs of the net: %d, of them into the net mesh: %d (%s)",
			nearN,
			nearNet,
			pct(nearNet, nearN)
		)
	)
end

if old then
	OldBall.run(nil, run)
else
	run()
end
