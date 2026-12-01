--!strict
-- A-085 step 2: why the defence doesn't dig the pin hitter's first-ball line shot. Reads MatchLog files (a directory
-- reads every *.jsonl under it, one level of worker folders too) and takes each rally's FIRST-BALL attack
-- (tools/firstball_split's rule: the receiving team's first non-serve Spike / Feint before the serving team played the
-- ball again; a Block doesn't count) whose contact is a pin contact (|Z| >= Bot.SealPinZ). Each one is classed by its
-- unblocked floor landing (the `attack` event's `landing`):
--   * line   on the hitter's side, |landing Z| >= LINE_Z (the sideline lane);
--   * cross  anything else.
-- For every class it prints the outcome split (kill / tool / stuff / block touch played / dug / error), the landing
-- depth (|X|, 6-stud bins) with its kill %, the flight time, and at the hitter's contact:
--   * the defenders' read roles (`defMotion.role`) and the flat distance from the "line" defender and from the nearest
--     defender to the landing spot, that defender's depth / Z, and whether it was still moving / airborne;
--   * the team's last `read` before the attack: did the top lane name the line (same side, |Z| >= LINE_Z)?
--   * the block (AttackProbe): jumpers, the nearest blocker's closest approach to the ball (box treated as active) and
--     whether its box was active at contact.
-- A-096: the depth bins and the defence table print for the cross too, split killed / dug / other, with the nearest
-- defender's and the read cell's distance to the landing.
-- A-102: the deep seam on the hitter's own side (depth >= 48, landing Z +12..+24 on the hitter's side): the wall at the
-- hitter's contact and when the ball crosses the net plane (AttackProbe.wall), the ball's margin over the wall top there,
-- whether the landing is inside the wall's Z shadow (the contact -> wall edges lines, extended to the landing depth), the
-- straight-line graze depth d = hb * dc / (hc - hb), and the nearest defender at contact and at landing (`attackland`).
-- A-104: next to d, the gravity depth dg (BotTeam.gravityDepth: the touch's own speed and ball feel, aimed through the
-- wall top + the ball radius at the real path's net-crossing Z; nil when no such ball exists): a shadow landing shorter
-- than dg went through the block's height, one at >= dg could have cleared it.
-- A-124 (a): the seam cause table, on logs recorded with match_record seamaudit=1 (the take-off `read` carries every
-- read-grid cell with its mass, shadow flag, receive point and reach mask, and every member's spot and claim;
-- BotBrain.auditReadCells). Per seam landing: the read cell nearest the landing, its mass, the nearest claim's distance
-- and why nobody took it: covered (a member's spot within reach of its receive point and its gate passes) / shadow (the
-- block's path test dropped it from the read) / low p (< Bot.CommitMinP: not an option) / reach gate (no member passes)
-- / lower rank (a member passes the gate but claimed another cell); plus whether a member's goal before the take-off
-- (its last decision after the set) had it within reach (the read spot moved before the take-off).
-- Usage: lune run tools/line_defence <dir-or-log> [more...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BallSim = require("../src/shared/BallSim")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")

local LINE_Z = 24 -- studs: the sideline lane (Court.halfWidth 30.5 - ~6.5), firstball_split's [24, 30) line cell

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
	print("usage: lune run tools/line_defence <dir-or-log> [more...]")
	process.exit(2)
end
for _, a in process.args do
	add(a)
end

local function vec(v: any): Vector3
	return if type(v) == "table" then Vector3.new(v[1], v[2], v[3]) else v
end
local function flat(v: any): Vector3
	local p = vec(v)
	return Vector3.new(p.X, 0, p.Z)
end

type Row = {
	class: string,
	outcome: string,
	depth: number,
	landZ: number,
	sideZ: number, -- landing Z signed so + is the hitter's side
	flight: number?,
	lineDist: number?, -- the "line" role defender's flat distance to the landing
	lineDepth: number?,
	lineZ: number?,
	lineMoving: boolean?,
	nearDist: number?,
	nearRole: string?,
	readLine: boolean?, -- the last read's top lane was the line
	readDist: number?, -- flat distance from the last read's top cell to the landing
	jumpers: number,
	closest: number?,
	active: boolean?,
	tti: number?, -- digreach: the best defender's time margin (actual)
	-- A-102 (nil on logs from before the probe fields)
	wallN: number?, -- blockers in the wall at the net crossing (else at contact)
	margin: number?, -- ball centre over the wall top at the net plane, minus the ball radius (+ = clears)
	shadow: boolean?, -- the landing is inside the wall's Z shadow at the landing depth
	graze: number?, -- d = hb * dc / (hc - hb) (math.huge when the contact is at / below the top)
	dg: number?, -- A-104: the gravity depth at the wall top (nil: no ball at this speed clears it on the flat solution)
	cWallN: number?, -- the wall at contact
	cSpan: number?,
	cTop: number?,
	nearLandDist: number?, -- the nearest defender's flat distance to the landing at the landing time
	nearLandRole: string?, -- its read role at contact
	-- A-124 (a), seamaudit logs only
	cause: string?, -- covered / shadow (dropped, mass 0) / low p / reach gate / lower rank
	cellDist: number?, -- the landing's distance to its read cell
	mass: number?, -- that cell's odds mass in the take-off read (0 = not in it)
	claimDist: number?, -- the nearest claimed spot's flat distance to the landing (nil = no claim)
	gateN: number?, -- members whose reach gate passes on that cell
	setHad: boolean?, -- a member's goal before the take-off was within reach of the cell's receive point
}
local rows: { Row } = {}

-- A-124 (a): the cause of one landing from the take-off read (seamaudit logs). cells[i] = { X, Z, p, shadowed, receive
-- X, receive Z, reach mask }; members[k] = { id, X, Z, spot X, spot Z, claimed cell, human }.
local REACH = Config.Receive.BoxSize.Width / 2 -- BotTeam.reach() at the Config default
local function causeOf(r: Row, read: any, land: Vector3, goals: { [number]: Vector3 })
	local best, L = math.huge, nil
	for _, c in read.cells do
		local d = (Vector3.new(c[1], 0, c[2]) - land).Magnitude
		if d < best then
			best, L = d, c
		end
	end
	if not L then
		return
	end
	local rp = Vector3.new(L[5], 0, L[6])
	local mask = L[7]
	local covered, gateN, claimDist, setHad = false, 0, nil :: number?, false
	for k, m in read.members do
		local gate = math.floor(mask / 2 ^ (k - 1)) % 2 == 1
		gateN += if gate then 1 else 0
		local spot = Vector3.new(m[4], 0, m[5])
		if (spot - rp).Magnitude <= REACH and (gate or m[7] == 1) then
			covered = true
		end
		if m[6] > 0 then
			local d = (spot - land).Magnitude
			claimDist = if claimDist then math.min(claimDist, d) else d
		end
		local g = goals[m[1]]
		if g and (g - rp).Magnitude <= REACH then
			setHad = true
		end
	end
	r.cellDist, r.mass, r.claimDist, r.gateN, r.setHad = best, L[3], claimDist, gateN, setHad
	r.cause = if covered
		then "covered"
		elseif
			L[4] == 1 and L[3] <= 0
		then "shadow" -- dropped from the read (A-124 b keeps it with mass on board 1)
		elseif L[3] < Config.Bot.CommitMinP then "low p"
		elseif gateN == 0 then "reach gate"
		else "lower rank"
end

-- A rally ends at the next `rally` line (or the end of the file), not at its `point`: the A-102 `attackland` snapshot
-- of a kill is written after the point.
local function finish(serving: string, seq: { any }, e: any)
	local touches: { any } = {}
	for _, x in seq do
		if x.ev == "touch" then
			table.insert(touches, x)
		end
	end
	local fb: number? = nil
	for i = 2, #touches do
		local t = touches[i]
		if t.team == serving and t.kind ~= "Block" then
			break
		end
		if t.team ~= serving and (t.kind == "Spike" or t.kind == "Feint") and not t.serve then
			fb = i
			break
		end
	end
	local atk = if fb then touches[fb] else nil
	local cz = if atk then vec(atk.contact).Z else 0
	if fb and atk and math.abs(cz) >= Config.Bot.SealPinZ then
		local team = atk.team
		local won = e.team == team
		local nx = touches[fb + 1]
		local outcome: string
		if not nx then
			outcome = if won then "kill" else "error"
		elseif nx.kind == "Block" then
			local more = false
			for j = fb + 2, #touches do
				if touches[j].kind ~= "Block" then
					more = true
				end
			end
			outcome = if more then "blockPlayed" elseif won then "tool" else "stuff"
		else
			outcome = "dug"
		end
		local probe, reach, read = nil, nil, nil
		local readAt = 0
		for i, x in seq do
			if x == atk then
				break
			end
			if x.ev == "read" and x.team ~= team then
				read, readAt = x, i
			end
		end
		-- A-124 (a): each bot's last decision goal after the attacking team's last touch before the take-off read
		local goals: { [number]: Vector3 } = {}
		if read and read.members then
			local from = 1
			for i = 1, readAt - 1 do
				local x = seq[i]
				if x.ev == "touch" and x.team == team then
					from = i
				end
			end
			for i = from, readAt - 1 do
				local x = seq[i]
				if x.ev == "decision" and type(x.params) == "table" and x.params.goal then
					goals[x.bot] = flat(x.params.goal)
				end
			end
		end
		local after = false
		local landEv = nil
		for _, x in seq do
			if x.ev == "attackland" and probe and x.hitter == atk.who and not landEv then
				landEv = x
			end
			if x == atk then
				after = true
			elseif
				x.ev == "attack"
				and x.hitter == atk.who
				and (x.frame == atk.frame or after)
				and not probe
			then
				probe = x
			elseif x.ev == "digreach" and x.who == atk.who and x.frame == atk.frame then
				reach = x
			end
		end
		if probe and probe.landing then
			local land = flat(probe.landing)
			local class = if math.sign(land.Z) == math.sign(cz) and math.abs(land.Z) >= LINE_Z
				then "line"
				else "cross"
			local r: Row = {
				class = class,
				outcome = outcome,
				depth = math.abs(land.X),
				landZ = land.Z,
				sideZ = land.Z * math.sign(cz),
				flight = if reach then reach.flight else nil,
				jumpers = probe.jumpers or 0,
				closest = probe.closest,
				active = probe.active,
				tti = if reach then reach.tti else nil,
			}
			if read and read.cell then
				local c = vec(read.cell)
				r.readLine = math.sign(c.Z) == math.sign(cz) and math.abs(c.Z) >= LINE_Z
				r.readDist = (flat(c) - land).Magnitude
			end
			local pos: { [number]: Vector3 } = {}
			for _, d in probe.defenders or {} do
				pos[d.id] = flat(d.pos)
			end
			local best = math.huge
			for _, d in probe.defMotion or {} do
				local p = pos[d.id]
				if p then
					local dist = (p - land).Magnitude
					if d.role == "line" then
						r.lineDist, r.lineDepth, r.lineZ = dist, math.abs(p.X), p.Z
						r.lineMoving = d.air or d.speed > 1
					end
					if dist < best then
						best = dist
						r.nearDist, r.nearRole = dist, d.role or d.task or "none"
					end
				end
			end
			-- A-102: the wall, the margin, the shadow, the graze depth.
			local c = vec(probe.contact or atk.contact)
			local w = probe.wallNet or probe.wall
			if probe.wall then
				r.cWallN = probe.wall.n
				r.cSpan = probe.wall.zmax - probe.wall.zmin
				r.cTop = probe.wall.top
			end
			r.wallN = if w then w.n else 0
			if w then
				if probe.netY then
					r.margin = probe.netY - w.top - Config.Ball.Diameter / 2
				end
				local k = (land.X - c.X) / (0 - c.X)
				local za = c.Z + (w.zmin - c.Z) * k
				local zb = c.Z + (w.zmax - c.Z) * k
				r.shadow = land.Z >= math.min(za, zb) and land.Z <= math.max(za, zb)
				local hc, hb, dc = c.Y, w.top, math.abs(c.X)
				r.graze = if hc > hb then hb * dc / (hc - hb) else math.huge
				if atk.v0 and probe.netZ then
					local fg, fk = BallSim.feelFor(atk.kind)
					r.dg = BotTeam.gravityDepth(
						c,
						hb + Config.Ball.Diameter / 2,
						probe.netZ,
						vec(atk.v0).Magnitude,
						fg,
						fk
					)
				end
			end
			if read and read.cells and read.members then
				causeOf(r, read, land, goals)
			end
			if landEv then
				local bestL = math.huge
				for _, d in landEv.defenders or {} do
					local dist = (flat(d.pos) - land).Magnitude
					if dist < bestL then
						bestL = dist
						r.nearLandDist = dist
						local role = "none"
						for _, m in probe.defMotion or {} do
							if m.id == d.id then
								role = m.role or m.task or "none"
							end
						end
						r.nearLandRole = role
					end
				end
			end
			table.insert(rows, r)
		end
	end
end

for _, path in paths do
	local serving: string? = nil
	local seq: { any } = {}
	local point: any = nil
	local function flush()
		if point and serving then
			finish(serving, seq, point)
		end
		point, serving = nil, nil
	end
	for line in string.gmatch(fs.readFile(path), "[^\n]+") do
		local e = MatchLog.decode(line) :: any
		local ev = e.ev
		if ev == "rally" then
			flush()
			serving = e.serving
			seq = {}
		elseif
			(ev == "touch" and e.accepted)
			or ev == "attack"
			or ev == "read"
			or ev == "digreach"
			or ev == "attackland"
			or (ev == "decision" and e.params and e.params.goal) -- A-124 (a)
		then
			table.insert(seq, e)
		elseif ev == "point" and serving and not point then
			point = e
		end
	end
	flush()
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%.1f", 100 * a / b) else "-"
end
local function median(xs: { number }): string
	if #xs == 0 then
		return "-"
	end
	table.sort(xs)
	return string.format("%.2f", xs[math.floor((#xs + 1) / 2)])
end
local function isKill(r: Row): boolean
	return r.outcome == "kill" or r.outcome == "tool"
end

print(
	`files {#paths}, first-ball pin attacks {#rows} (contact |Z| >= {Config.Bot.SealPinZ}; line = |landing Z| >= {LINE_Z} on the hitter's side)`
)
print("")
local OUT = { "kill", "tool", "stuff", "blockPlayed", "dug", "error" }
print(`| class | n | {table.concat(OUT, " % | ")} % | flight p50 | depth p50 |`)
print("|---|---|---|---|---|---|---|---|---|---|")
for _, class in { "line", "cross" } do
	local g, fl, dp = {}, {}, {}
	local c: { [string]: number } = {}
	for _, r in rows do
		if r.class == class then
			table.insert(g, r)
			c[r.outcome] = (c[r.outcome] or 0) + 1
			if r.flight then
				table.insert(fl, r.flight)
			end
			table.insert(dp, r.depth)
		end
	end
	local cells = {}
	for _, o in OUT do
		table.insert(cells, pct(c[o] or 0, #g))
	end
	print(`| {class} | {#g} | {table.concat(cells, " | ")} | {median(fl)} | {median(dp)} |`)
end
print("")
for _, class in { "line", "cross" } do
	print(
		`{class} shots by landing depth (|X|, 6-stud bins): n, (kill + tool) %, dug %, the line defender's / nearest defender's / the read cell's distance to the landing p50, flight p50`
	)
	local bins: { [number]: { Row } } = {}
	local keys = {}
	for _, r in rows do
		if r.class == class then
			local k = math.floor(r.depth / 6) * 6
			if not bins[k] then
				bins[k] = {}
				table.insert(keys, k)
			end
			table.insert(bins[k], r)
		end
	end
	table.sort(keys)
	print(
		"| depth | n | kill % | dug % | line defender dist p50 | nearest dist p50 | read cell dist p50 | flight p50 |"
	)
	print("|---|---|---|---|---|---|---|---|")
	for _, k in keys do
		local g = bins[k]
		local kills, dug, ld, nd, rd, fl = 0, 0, {}, {}, {}, {}
		for _, r in g do
			kills += if isKill(r) then 1 else 0
			dug += if r.outcome == "dug" then 1 else 0
			if r.lineDist then
				table.insert(ld, r.lineDist)
			end
			if r.nearDist then
				table.insert(nd, r.nearDist)
			end
			if r.readDist then
				table.insert(rd, r.readDist)
			end
			if r.flight then
				table.insert(fl, r.flight)
			end
		end
		print(
			`| [{k},{k + 6}) | {#g} | {pct(kills, #g)} | {pct(dug, #g)} | {median(ld)} | {median(nd)} | {median(
				rd
			)} | {median(fl)} |`
		)
	end
	print("")
end
for _, class in { "line", "cross" } do
	print(`{class} shots, killed vs dug vs the rest: the defence at the hitter's contact`)
	print(
		"| group | n | has a line defender % | its depth p50 | its |Z| p50 | its dist p50 | moving % | nearest role (top 3) | nearest dist p50 | read named the line % | read cell dist p50 | jumpers p50 | block closest p50 | box active % | tti p50 |"
	)
	print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	for _, grp in { "killed", "dug", "other", "all" } do
		local g: { Row } = {}
		for _, r in rows do
			if r.class == class then
				local kg = if isKill(r) then "killed" elseif r.outcome == "dug" then "dug" else "other"
				if grp == "all" or grp == kg then
					table.insert(g, r)
				end
			end
		end
		local has, dep, lz, ld, mov, rl, rln, jp, cl, act, actn, tt, nd, rd =
			0, {}, {}, {}, 0, 0, 0, {}, {}, 0, 0, {}, {}, {}
		local roles: { [string]: number } = {}
		for _, r in g do
			if r.lineDist then
				has += 1
				table.insert(dep, r.lineDepth :: number)
				table.insert(lz, math.abs(r.lineZ :: number))
				table.insert(ld, r.lineDist)
				mov += if r.lineMoving then 1 else 0
			end
			if r.nearRole then
				roles[r.nearRole] = (roles[r.nearRole] or 0) + 1
			end
			if r.nearDist then
				table.insert(nd, r.nearDist)
			end
			if r.readLine ~= nil then
				rln += 1
				rl += if r.readLine then 1 else 0
			end
			if r.readDist then
				table.insert(rd, r.readDist)
			end
			table.insert(jp, r.jumpers)
			if r.closest then
				table.insert(cl, r.closest)
			end
			if r.active ~= nil then
				actn += 1
				act += if r.active then 1 else 0
			end
			if r.tti then
				table.insert(tt, r.tti)
			end
		end
		local rk = {}
		for k in roles do
			table.insert(rk, k)
		end
		table.sort(rk, function(a, b)
			return roles[a] > roles[b] or (roles[a] == roles[b] and a < b)
		end)
		local top = {}
		for i = 1, math.min(3, #rk) do
			table.insert(top, `{rk[i]} {pct(roles[rk[i]], #g)}`)
		end
		print(
			`| {grp} | {#g} | {pct(has, #g)} | {median(dep)} | {median(lz)} | {median(ld)} | {pct(mov, has)} | {table.concat(
				top,
				", "
			)} | {median(nd)} | {pct(rl, rln)} | {median(rd)} | {median(jp)} | {median(cl)} | {pct(
				act,
				actn
			)} | {median(tt)} |`
		)
	end
	print("")
end
local DEEP = 48
print(
	`deep cross (depth >= {DEEP}) by landing Z (6-stud bins, + = the hitter's side): n, (kill + tool) %, the nearest defender's distance p50 + role, the line defender's distance p50, flight p50`
)
local zb: { [number]: { Row } } = {}
local zk = {}
for _, r in rows do
	if r.class == "cross" and r.depth >= DEEP then
		local k = math.floor(r.sideZ / 6) * 6
		if not zb[k] then
			zb[k] = {}
			table.insert(zk, k)
		end
		table.insert(zb[k], r)
	end
end
table.sort(zk)
print(
	"| landing Z | n | kill % | nearest dist p50 | nearest role (top 2) | line defender dist p50 | flight p50 |"
)
print("|---|---|---|---|---|---|---|")
for _, k in zk do
	local g = zb[k]
	local kills, nd, ld, fl = 0, {}, {}, {}
	local roles: { [string]: number } = {}
	for _, r in g do
		kills += if isKill(r) then 1 else 0
		if r.nearDist then
			table.insert(nd, r.nearDist)
		end
		if r.nearRole then
			roles[r.nearRole] = (roles[r.nearRole] or 0) + 1
		end
		if r.lineDist then
			table.insert(ld, r.lineDist)
		end
		if r.flight then
			table.insert(fl, r.flight)
		end
	end
	local rk = {}
	for name in roles do
		table.insert(rk, name)
	end
	table.sort(rk, function(a, b)
		return roles[a] > roles[b] or (roles[a] == roles[b] and a < b)
	end)
	local top = {}
	for i = 1, math.min(2, #rk) do
		table.insert(top, `{rk[i]} {pct(roles[rk[i]], #g)}`)
	end
	print(
		`| [{k},{k + 6}) | {#g} | {pct(kills, #g)} | {median(nd)} | {table.concat(top, ", ")} | {median(ld)} | {median(
			fl
		)} |`
	)
end

-- A-102: the deep seam on the hitter's own side.
local SEAM_DEPTH, SEAM_Z0, SEAM_Z1 = 48, 12, 24
local function pctl(xs: { number }, q: number): string
	if #xs == 0 then
		return "-"
	end
	table.sort(xs)
	local v = xs[math.clamp(math.ceil(q * #xs), 1, #xs)]
	return if v == math.huge then "inf" else string.format("%.2f", v)
end
print("")
print(
	`A-102 deep seam (depth >= {SEAM_DEPTH}, landing Z +{SEAM_Z0}..+{SEAM_Z1} on the hitter's side): the wall when the ball crosses the net plane (else at contact)`
)
local seam: { Row } = {}
for _, r in rows do
	if r.depth >= SEAM_DEPTH and r.sideZ >= SEAM_Z0 and r.sideZ < SEAM_Z1 then
		table.insert(seam, r)
	end
end
local probed = 0
for _, r in seam do
	probed += if r.wallN ~= nil then 1 else 0
end
print(`seam attacks {#seam}, with the A-102 probe fields {probed}`)
print(
	"| group | n | (kill + tool) % | dug % | margin p10 | p50 | p90 | clears % | in shadow % | depth > d % | d p50 | depth > dg % | dg p50 | depth p50 | nearest @contact p50 | nearest @landing p50 | nearest role @landing (top 2) |"
)
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
local function seamRow(name: string, g: { Row })
	local kills, dug, clears, mn, shadow, sn, beyond, bn = 0, 0, 0, 0, 0, 0, 0, 0
	local beyondG, gn = 0, 0
	local m, gd, gg, dp, nc, nl = {}, {}, {}, {}, {}, {}
	local roles: { [string]: number } = {}
	for _, r in g do
		kills += if isKill(r) then 1 else 0
		dug += if r.outcome == "dug" then 1 else 0
		if r.margin then
			table.insert(m, r.margin)
			mn += 1
			clears += if r.margin > 0 then 1 else 0
		end
		if r.shadow ~= nil then
			sn += 1
			shadow += if r.shadow then 1 else 0
		end
		if r.graze then
			bn += 1
			beyond += if r.depth > r.graze then 1 else 0
			table.insert(gd, r.graze)
		end
		if r.dg then
			gn += 1
			beyondG += if r.depth >= r.dg then 1 else 0
			table.insert(gg, r.dg)
		end
		table.insert(dp, r.depth)
		if r.nearDist then
			table.insert(nc, r.nearDist)
		end
		if r.nearLandDist then
			table.insert(nl, r.nearLandDist)
		end
		if r.nearLandRole then
			roles[r.nearLandRole] = (roles[r.nearLandRole] or 0) + 1
		end
	end
	local rk = {}
	for k in roles do
		table.insert(rk, k)
	end
	table.sort(rk, function(a, b)
		return roles[a] > roles[b] or (roles[a] == roles[b] and a < b)
	end)
	local top = {}
	for i = 1, math.min(2, #rk) do
		table.insert(top, `{rk[i]} {pct(roles[rk[i]], #g)}`)
	end
	print(
		`| {name} | {#g} | {pct(kills, #g)} | {pct(dug, #g)} | {pctl(m, 0.1)} | {pctl(m, 0.5)} | {pctl(m, 0.9)} | {pct(
			clears,
			mn
		)} | {pct(shadow, sn)} | {pct(beyond, bn)} | {pctl(gd, 0.5)} | {pct(beyondG, gn)} | {pctl(gg, 0.5)} | {pctl(
			dp,
			0.5
		)} | {pctl(nc, 0.5)} | {pctl(nl, 0.5)} | {table.concat(top, ", ")} |`
	)
end
local function filter(pred: (Row) -> boolean): { Row }
	local out = {}
	for _, r in seam do
		if pred(r) then
			table.insert(out, r)
		end
	end
	return out
end
seamRow("all", seam)
seamRow(
	"in shadow",
	filter(function(r)
		return r.shadow == true
	end)
)
seamRow(
	"outside shadow",
	filter(function(r)
		return r.shadow == false
	end)
)
seamRow(
	"no wall",
	filter(function(r)
		return r.wallN == 0
	end)
)
seamRow(
	"1-blocker wall",
	filter(function(r)
		return r.wallN == 1
	end)
)
seamRow(
	"2+-blocker wall",
	filter(function(r)
		return (r.wallN or 0) >= 2
	end)
)
seamRow(
	"in shadow, 1 blocker",
	filter(function(r)
		return r.shadow == true and r.wallN == 1
	end)
)
seamRow(
	"in shadow, 2+ blockers",
	filter(function(r)
		return r.shadow == true and (r.wallN or 0) >= 2
	end)
)
local cs, ct, cn = {}, {}, {}
for _, r in seam do
	if r.cSpan then
		table.insert(cs, r.cSpan)
		table.insert(ct, r.cTop :: number)
	end
	table.insert(cn, r.cWallN or 0)
end
print(
	`wall at the hitter's contact (seam): blockers p50 {pctl(cn, 0.5)}, Z span p50 {pctl(cs, 0.5)}, top Y p10 / p50 / p90 {pctl(
		ct,
		0.1
	)} / {pctl(ct, 0.5)} / {pctl(ct, 0.9)}`
)

-- A-124 (a): the seam cause table (seamaudit logs).
local caused = filter(function(r)
	return r.cause ~= nil
end)
print("")
print(
	`A-124 (a) seam cause table: seam landings with the take-off read audit {#caused} of {#seam}; reach radius {REACH} studs`
)
print(
	"| cause | n | (kill + tool) % | dug % | in A-102 shadow % | cell mass p50 | cell dist p50 | nearest claim p50 | gate members p50 | goal before take-off had it % |"
)
print("|---|---|---|---|---|---|---|---|---|---|")
for _, cause in { "covered", "shadow", "low p", "reach gate", "lower rank", "all" } do
	local g: { Row } = {}
	for _, r in caused do
		if cause == "all" or r.cause == cause then
			table.insert(g, r)
		end
	end
	local kills, dug, sh, sn, had = 0, 0, 0, 0, 0
	local ms, cd, cl, gn = {}, {}, {}, {}
	for _, r in g do
		kills += if isKill(r) then 1 else 0
		dug += if r.outcome == "dug" then 1 else 0
		if r.shadow ~= nil then
			sn += 1
			sh += if r.shadow then 1 else 0
		end
		table.insert(ms, r.mass :: number)
		table.insert(cd, r.cellDist :: number)
		if r.claimDist then
			table.insert(cl, r.claimDist)
		end
		table.insert(gn, r.gateN :: number)
		had += if r.setHad then 1 else 0
	end
	print(
		`| {cause} | {#g} | {pct(kills, #g)} | {pct(dug, #g)} | {pct(sh, sn)} | {pctl(ms, 0.5)} | {pctl(
			cd,
			0.5
		)} | {pctl(cl, 0.5)} | {pctl(gn, 0.5)} | {pct(had, #g)} |`
	)
end
