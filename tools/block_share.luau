--!strict
-- A-103 (b) / A-107: the block's real stop share, measured before `Bot.BlockStopShare` exists. Reads MatchLog files
-- (each argument is one arm: a directory reads every *.jsonl under it, worker and phase folders too).
-- For every accepted Spike (not a serve, not a Feint) with its `attack` probe:
--   * claimed   the defending team's bodies whose task at the hitter's contact is "block" (the board's / assignBlock's
--               block claims), each one's box Z span around its root at contact (TouchMath.hitShape "Block", facing
--               the net, Zone off) grown by the ball radius (the hit test's reach);
--   * inside    the real path's net-plane crossing Z (probe.netZ) is inside one claimed span;
--   * under     ... and the crossing height is at most the highest claimed box top + the ball radius at contact
--               (informational: A-104 counts the over-the-top balls in the share, not on top of it);
--   * wall      the same test against the ACTIVE wall at the crossing (probe.wallNet: the boxes really up then);
--   * stopped   the next accepted touch is the defending team's Block.
--   * spans     how many claimed spans hold the crossing (A-114: s_k = P(stopped | inside k spans), k = 1 / 2 / 3+, with a
--               95 % bootstrap CI that resamples whole logs (sets), 2000 draws, fixed seed).
-- BlockStopShare = stopped / inside (claimed). Also prints, per arm, A-103's confound check: kill % (kill + tool) of
-- the spikes with 1 vs 2+ blockers up at contact (probe.jumpers), split by the spike's speed third (v0 magnitude; the
-- cut points from all arms pooled).
-- Usage: lune run tools/block_share <arm-dir-or-log> [more arms...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local TouchMath = require("../src/shared/TouchMath")

local R = Config.Ball.Diameter / 2

local function collect(path: string, out: { string })
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				collect(full, out)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(out, full)
			end
		end
	elseif fs.isFile(path) then
		table.insert(out, path)
	else
		print(`not found: {path}`)
		process.exit(2)
	end
end
if #process.args == 0 then
	print("usage: lune run tools/block_share <arm-dir-or-log> [more arms...]")
	process.exit(2)
end

local function vec(v: any): Vector3
	return if type(v) == "table" then Vector3.new(v[1], v[2], v[3]) else v
end

-- The block box's Z half-extent (+ the ball radius) and top for a root facing the net from `side`'s court.
local function claimSpan(root: Vector3): (number, number, number)
	local side = if root.X < 0 then -1 else 1
	local facing = Vector3.new(-side, 0, 0)
	local shape = TouchMath.hitShape("Block", CFrame.lookAt(root, root + facing), 1) :: any
	local hz, cz, top
	if shape.sphere then
		hz, cz, top = shape.radius, shape.centre.Z, shape.centre.Y + shape.radius
	else
		local cf, size = shape.cframe, shape.size
		hz = math.abs(cf.RightVector.Z) * size.X / 2
			+ math.abs(cf.UpVector.Z) * size.Y / 2
			+ math.abs(cf.LookVector.Z) * size.Z / 2
		cz = cf.Position.Z
		top = TouchMath.shapeTopY(shape)
	end
	return cz - hz - R, cz + hz + R, top
end

type Row = {
	claimed: number,
	inside: boolean,
	spans: number,
	file: number,
	under: boolean,
	wallIn: boolean,
	stopped: boolean,
	jumpers: number,
	speed: number,
	outcome: string, -- kill / tool / stuff / blockPlayed / dug / error
}

local function finish(seq: { any }, point: any, rows: { Row }, file: number)
	local touches: { any } = {}
	for _, x in seq do
		if x.ev == "touch" then
			table.insert(touches, x)
		end
	end
	for i, atk in touches do
		if atk.kind ~= "Spike" or atk.serve then
			continue
		end
		local probe = nil
		local seen = false
		for _, x in seq do
			if x == atk then
				seen = true
			elseif x.ev == "attack" and x.hitter == atk.who and (x.frame == atk.frame or seen) then
				probe = x
				break
			end
		end
		if not probe or probe.netZ == nil then
			continue
		end
		local nx = touches[i + 1]
		local won = point ~= nil and point.team == atk.team
		local outcome: string
		if not nx then
			outcome = if won then "kill" else "error"
		elseif nx.kind == "Block" and nx.team ~= atk.team then
			local more = false
			for j = i + 2, #touches do
				if touches[j].kind ~= "Block" then
					more = true
				end
			end
			outcome = if more then "blockPlayed" elseif won then "tool" else "stuff"
		else
			outcome = "dug"
		end
		local roots: { [number]: Vector3 } = {}
		for _, d in probe.defenders or {} do
			roots[d.id] = vec(d.pos)
		end
		local nz, ny = probe.netZ :: number, probe.netY :: number
		local claimed, inside, spans, top = 0, false, 0, -math.huge
		for _, m in probe.defMotion or {} do
			local root = roots[m.id]
			if m.task == "block" and root then
				claimed += 1
				local z0, z1, t = claimSpan(root)
				top = math.max(top, t)
				if nz >= z0 and nz <= z1 then
					inside = true
					spans += 1
				end
			end
		end
		local w = probe.wallNet
		table.insert(rows, {
			claimed = claimed,
			inside = inside,
			spans = spans,
			file = file,
			under = inside and ny <= top + R,
			wallIn = w ~= nil and nz >= w.zmin - R and nz <= w.zmax + R,
			stopped = nx ~= nil and nx.kind == "Block" and nx.team ~= atk.team,
			jumpers = probe.jumpers or 0,
			speed = vec(atk.v0).Magnitude,
			outcome = outcome,
		})
	end
end

local arms: { { name: string, rows: { Row }, files: number } } = {}
for _, arg in process.args do
	local files: { string } = {}
	collect(arg, files)
	local rows: { Row } = {}
	for fileIndex, path in files do
		local seq: { any } = {}
		local point: any = nil
		local live = false
		local function flush()
			if live then
				finish(seq, point, rows, fileIndex)
			end
			seq, point, live = {}, nil, false
		end
		for line in string.gmatch(fs.readFile(path), "[^\n]+") do
			local isTouch = string.find(line, '"ev":"touch"', 1, true) ~= nil
			local isAttack = string.find(line, '"ev":"attack"', 1, true) ~= nil
			local isRally = string.find(line, '"ev":"rally"', 1, true) ~= nil
			local isPoint = string.find(line, '"ev":"point"', 1, true) ~= nil
			if isTouch or isAttack or isRally or isPoint then
				local e = MatchLog.decode(line) :: any
				if e.ev == "rally" then
					flush()
					live = true
				elseif e.ev == "touch" and e.accepted then
					table.insert(seq, e)
				elseif e.ev == "attack" then
					table.insert(seq, e)
				elseif e.ev == "point" and live and not point then
					point = e
				end
			end
		end
		flush()
	end
	table.insert(arms, { name = arg, rows = rows, files = #files })
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%.1f", 100 * a / b) else "-"
end
local function isKill(r: Row): boolean
	return r.outcome == "kill" or r.outcome == "tool"
end

-- The speed thirds, pooled over every arm.
local speeds: { number } = {}
for _, arm in arms do
	for _, r in arm.rows do
		table.insert(speeds, r.speed)
	end
end
table.sort(speeds)
local cut1 = speeds[math.max(1, math.floor(#speeds / 3))] or 0
local cut2 = speeds[math.max(1, math.floor(2 * #speeds / 3))] or 0
local function third(s: number): number
	return if s <= cut1 then 1 elseif s <= cut2 then 2 else 3
end

print("A-103 (b): the block's stop share on the real spike path (accepted non-serve Spikes with a probe)")
print(
	"| arm | spikes | with a claim | path inside a claimed span | stopped (Block next) | **share** | under the top too: n / share | over the top: n / share | inside the active wall at the crossing: n / share | stopped outside any claimed span |"
)
print("|---|---|---|---|---|---|---|---|---|---|")
for _, arm in arms do
	local n, withClaim, inside, stop, under, stopU, over, stopO, wall, stopW, stopOut =
		0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	for _, r in arm.rows do
		n += 1
		withClaim += if r.claimed > 0 then 1 else 0
		if r.inside then
			inside += 1
			stop += if r.stopped then 1 else 0
			if r.under then
				under += 1
				stopU += if r.stopped then 1 else 0
			else
				over += 1
				stopO += if r.stopped then 1 else 0
			end
		elseif r.stopped then
			stopOut += 1
		end
		if r.wallIn then
			wall += 1
			stopW += if r.stopped then 1 else 0
		end
	end
	print(
		`| {arm.name} ({arm.files} logs) | {n} | {withClaim} | {inside} | {stop} | **{pct(stop, inside)} %** | {under} / {pct(
			stopU,
			under
		)} % | {over} / {pct(stopO, over)} % | {wall} / {pct(stopW, wall)} % | {stopOut} |`
	)
end

-- A-114: the stop share by how many claimed spans hold the crossing, with a bootstrap CI over whole logs.
local function bootCI(arm: { rows: { Row }, files: number }, want: (Row) -> boolean): (number, number)
	local perFile: { { n: number, s: number } } = {}
	for f = 1, arm.files do
		perFile[f] = { n = 0, s = 0 }
	end
	for _, r in arm.rows do
		if want(r) then
			local c = perFile[r.file]
			c.n += 1
			c.s += if r.stopped then 1 else 0
		end
	end
	math.randomseed(114)
	local draws: { number } = {}
	for _ = 1, 2000 do
		local n, s = 0, 0
		for _ = 1, arm.files do
			local c = perFile[math.random(1, arm.files)]
			n += c.n
			s += c.s
		end
		if n > 0 then
			table.insert(draws, s / n)
		end
	end
	table.sort(draws)
	if #draws == 0 then
		return 0 / 0, 0 / 0
	end
	return draws[math.max(1, math.floor(0.025 * #draws + 0.5))],
		draws[math.max(1, math.floor(0.975 * #draws + 0.5))]
end
print("")
print(
	"A-114: stop share s_k by the number of claimed spans holding the crossing (95 % CI: bootstrap over logs)"
)
print("| arm | spans | n | stopped | share | 95 % CI |")
print("|---|---|---|---|---|---|")
for _, arm in arms do
	for _, k in { 1, 2, 3, -1, -2 } do
		local function want(r: Row): boolean
			if k == -1 then
				return r.spans >= 1
			elseif k == -2 then
				return r.spans >= 2
			elseif k == 3 then
				return r.spans >= 3
			end
			return r.spans == k
		end
		local n, st = 0, 0
		for _, r in arm.rows do
			if want(r) then
				n += 1
				st += if r.stopped then 1 else 0
			end
		end
		local lo, hi = bootCI(arm, want)
		local label = if k == -1 then ">= 1" elseif k == -2 then ">= 2" elseif k == 3 then "3+" else tostring(k)
		print(
			`| {arm.name} | {label} | {n} | {st} | {pct(st, n)} % | {string.format("%.1f", 100 * lo)} – {string.format(
				"%.1f",
				100 * hi
			)} % |`
		)
	end
end

print("")
print(
	string.format(
		"A-103 confound: kill %% (kill + tool) with 1 vs 2+ blockers up at contact, by speed third (v0 cut points %.1f / %.1f)",
		cut1,
		cut2
	)
)
print("| arm | third | 1 blocker: n / kill % | 2+ blockers: n / kill % | gap (2+ - 1) |")
print("|---|---|---|---|---|")
for _, arm in arms do
	for k = 0, 3 do
		local n1, k1, n2, k2 = 0, 0, 0, 0
		for _, r in arm.rows do
			if k == 0 or third(r.speed) == k then
				if r.jumpers == 1 then
					n1 += 1
					k1 += if isKill(r) then 1 else 0
				elseif r.jumpers >= 2 then
					n2 += 1
					k2 += if isKill(r) then 1 else 0
				end
			end
		end
		local gap = if n1 > 0 and n2 > 0 then string.format("%+.1f", 100 * (k2 / n2 - k1 / n1)) else "-"
		local label = if k == 0 then "all" else ({ "slow", "mid", "fast" })[k]
		print(`| {arm.name} | {label} | {n1} / {pct(k1, n1)} | {n2} / {pct(k2, n2)} | {gap} |`)
	end
end
