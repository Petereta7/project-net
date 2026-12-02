--!strict
-- A-141 (Q-096): the block-out cause table. Reads MatchLog files (each argument is one arm: a directory reads every
-- *.jsonl under it). For every accepted non-serve Spike whose next accepted touch is the other team's Block (the
-- first block touch of that attack):
--   * outcome     what happened next: `out` (no more touches, the ball lands Out: a block-out, the hitter's point),
--                 `stuff` (lands In on the hitter's side), `own` (lands In on the blocker's side), `played` (another
--                 touch follows; split by the team), `other` (net / fault / rally end without a land);
--   * wipe        wipe (off the top band, carries on) or reflect: the `blockaudit` line (match_record blockaudit=1) or,
--                 in a log without it, the block's launch (a wipe leaves upward, a reflect Block.DownAngle down);
--   * where out   past which line the block-out lands (the blocker's end line / a sideline on the blocker's side /
--                 the hitter's side) and how far past it (studs);
--   * unblocked   where the spike would have landed with no block (the `attack` line's landing): In or Out;
--   * geometry    (blockaudit logs) the contact against the box: top margin = upright half height - the contact's
--                 height in the box (< WipeBandHeight = in the wipe band, < 0 = over the top, inside the ball radius),
--                 side margin = half width - |box X| (< 0 = only the ball radius / tolerance reached it), and `old ball`:
--                 does the spike path (rebuilt from the Spike line) touch the same box at the same root with the
--                 pre-T-141 radius (Ball.Diameter 1.5) over [touch - 0.2 s, touch + 0.2 s]? no = a touch only the
--                 bigger ball makes;
--   * hitter      running or standing take-off (the attack line), contact height;
--   * aim         the hitter's aim commit before it (decision aim_commit): committed or not, and how many of its top
--                 cells the commit's block check called covered (all covered = attackAim fell back to spikeAim).
-- Per arm: attacks, block touches, block-outs per 100 attacks and the rows above. Usage:
--   lune run tools/block_out <arm-dir-or-log> [more arms...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local MatchLog = require("../src/shared/MatchLog")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")

local OLD_RADIUS = 0.75 -- Ball.Diameter 1.5 before T-141
local APEX_SLACK = 0.05 -- s: a touch this close to the blocker's apex counts as at the apex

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

local function vec(v: any): Vector3
	return if type(v) == "table" then Vector3.new(v[1], v[2], v[3]) else v
end

type Row = {
	outcome: string,
	wipe: boolean,
	audited: boolean,
	topMargin: number?,
	sideMargin: number?,
	oldBallTouch: boolean?,
	outPast: string?,
	outBy: number?,
	unblockedIn: boolean?,
	running: boolean,
	contactY: number,
	committed: boolean,
	topN: number,
	topCovered: number,
	pick: string?, -- the Stillpoint pick's map colour (red = open, blue = covered), nil = not a pick
	lean: boolean,
	jump: string?, -- the blocker's jump at the touch (blockaudit `air`): charge class + rising / at the apex / falling
}

-- Which line a landing `p` is past, seen from the blocker's side (`bx` = the blocker court's X sign), and by how far.
local function pastLine(p: Vector3, bx: number): (string, number)
	local hl, hw = Court.halfLength(), Court.halfWidth()
	local overEnd = math.abs(p.X) - hl
	local overSide = math.abs(p.Z) - hw
	local onBlocker = p.X * bx > 0
	local by = math.max(overEnd, overSide, 0)
	if not onBlocker then
		return "hitter side", by
	end
	if overEnd >= overSide then
		return "blocker end line", by
	end
	return "blocker sideline", by
end

-- Would the spike path have touched the block box at `root` (lean `lean`) with the old ball radius? A bot's block fires
-- on its own hit test (MatchSim detect / BotBrain.blockFire: tolerance 0, inflation = the ball radius), so the old
-- ball's test is the same sweep with the inflation shifted by OLD_RADIUS - the current radius.
local function oldBallTouches(spike: any, audit: any, tBlock: number): boolean
	local g, k = BallSim.feelFor("Spike")
	local traj = Trajectory.new(vec(spike.contact), vec(spike.v0), spike.t, nil, g, k)
	local rootP = vec(audit.root)
	local side = if rootP.X < 0 then -1 else 1
	local root = CFrame.lookAt(rootP, rootP + Vector3.new(-side, 0, 0))
	local tol = OLD_RADIUS - Config.Ball.Diameter / 2
	local step = 1 / 240
	local a = math.max(spike.t, tBlock - 0.2)
	local prev = Trajectory.positionAt(traj, a)
	local t = a
	while t < tBlock + 0.2 do
		t += step
		local p = Trajectory.positionAt(traj, t)
		if TouchMath.blockSweepFraction(prev, p, root, 1, tol, audit.lean) then
			return true
		end
		prev = p
	end
	return false
end

local function readArm(path: string): ({ Row }, number, number, number)
	local files = {}
	collect(path, files)
	local rows: { Row } = {}
	local attacks, rallies, outPoints = 0, 0, 0
	for _, file in files do
		local lastCommit: { [number]: any } = {}
		local lastAttack: any = nil -- { spike, probe, commit }
		local open: any = nil -- the row being filled after a block touch
		local pendingBlock: any = nil -- the block touch waiting for its blockaudit line
		local function close(outcome: string)
			if open then
				open.row.outcome = outcome
				table.insert(rows, open.row)
				open = nil
			end
		end
		for line in string.gmatch(fs.readFile(file), "[^\n]+") do
			local e = MatchLog.decode(line)
			local ev = e.ev
			if ev == "decision" and e.action == "aim_commit" then
				lastCommit[e.bot] = e.params
			elseif ev == "touch" and e.accepted then
				pendingBlock = nil
				if open then
					close(
						if e.team == open.blockTeam
							then "played (blocker's team)"
							else "played (hitter's team)"
					)
				end
				if e.kind == "Spike" and not e.serve then
					attacks += 1
					lastAttack = { spike = e, commit = lastCommit[e.who] }
					lastCommit[e.who] = nil
				elseif e.kind == "Block" and lastAttack and lastAttack.spike.team ~= e.team then
					local la = lastAttack
					lastAttack = nil
					local probe = la.probe or {}
					local commit = la.commit
					local covered, n = 0, 0
					if commit and commit.top then
						for _, c in commit.top do
							n += 1
							if c.covered then
								covered += 1
							end
						end
					end
					local unblocked: boolean? = nil
					if probe.landing then
						unblocked = Court.isIn(vec(probe.landing))
					end
					open = {
						blockTeam = e.team,
						bx = if vec(la.spike.contact).X < 0 then 1 else -1, -- the blocker's court: across from the hitter's contact (a block contact can be over the net)
						row = {
							outcome = "?",
							wipe = vec(e.v0).Y > 0,
							audited = false,
							unblockedIn = unblocked,
							running = probe.running == true,
							contactY = vec(la.spike.contact).Y,
							committed = commit ~= nil,
							topN = n,
							topCovered = covered,
							pick = if la.spike.pickBlue == nil
								then nil
								elseif la.spike.pickBlue then "blue"
								else "red",
							lean = e.lean ~= nil and e.lean ~= 0,
						},
					}
					pendingBlock = { touch = e, spike = la.spike }
				else
					lastAttack = nil
				end
			elseif ev == "attack" and lastAttack and lastAttack.spike.who == e.hitter then
				lastAttack.probe = e
			elseif ev == "blockaudit" and open and pendingBlock and pendingBlock.touch.who == e.who then
				local row = open.row
				row.audited = true
				row.wipe = e.wipe == true
				row.topMargin = e.upHalfY - e.upY
				row.sideMargin = vec(e.half).X - math.abs(vec(e.box).X)
				row.oldBallTouch = oldBallTouches(pendingBlock.spike, e, pendingBlock.touch.t)
				local air = e.air
				if air then
					local full = BotBrain.launchVy(1, false)
					local none = BotBrain.launchVy(0, false)
					local charge = if air.vy0 >= full - 1e-3
						then "full charge"
						elseif air.vy0 <= none + 1e-3 then "uncharged"
						else "part charge"
					local d = air.tau - air.apex
					local phase = if math.abs(d) <= APEX_SLACK
						then "at the apex"
						elseif d < 0 then "rising"
						else "falling"
					row.jump = `{charge}, {phase}`
				end
				pendingBlock = nil
			elseif ev == "land" then
				if open then
					local p = vec(e.pos)
					if e.result == "Out" then
						local past, by = pastLine(p, open.bx)
						open.row.outPast, open.row.outBy = past, by
						close("out")
					elseif p.X * open.bx > 0 then
						close("own")
					else
						close("stuff")
					end
				end
				lastAttack = nil
			elseif ev == "point" then
				rallies += 1
				if e.reason == "Out" then
					outPoints += 1
				end
				close("other")
				lastAttack = nil
			elseif ev == "rally" then
				close("other")
				lastAttack = nil
			end
		end
		close("other")
	end
	return rows, attacks, rallies, outPoints
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%5.1f %%", 100 * a / b) else "    -  "
end

local function median(xs: { number }, q: number): number?
	if #xs == 0 then
		return nil
	end
	local s = table.clone(xs)
	table.sort(s)
	return s[math.clamp(math.ceil(q * #s), 1, #s)]
end

local function count(rows: { Row }, f: (Row) -> boolean): number
	local n = 0
	for _, r in rows do
		if f(r) then
			n += 1
		end
	end
	return n
end

local function isOut(r: Row): boolean
	return r.outcome == "out"
end

local function split(title: string, rows: { Row }, keys: { string }, keyOf: (Row) -> string)
	print(`  {title}`)
	print("    group                          | blocks | share  | -> out | out share of all block-outs")
	local outs = count(rows, isOut)
	for _, key in keys do
		local n = count(rows, function(r)
			return keyOf(r) == key
		end)
		local o = count(rows, function(r)
			return keyOf(r) == key and isOut(r)
		end)
		if n > 0 then
			print(
				string.format(
					"    %-30s | %6d | %s | %s | %s",
					key,
					n,
					pct(n, #rows),
					pct(o, n),
					pct(o, outs)
				)
			)
		end
	end
end

local args = process.args
if #args == 0 then
	print("usage: lune run tools/block_out <arm-dir-or-log> [more arms...]")
	process.exit(2)
end
local band = Config.Spike.WipeBandHeight
for _, arm in args do
	local rows, attacks, rallies, outPoints = readArm(arm)
	local outs = count(rows, isOut)
	print(`== {arm}`)
	print(
		string.format(
			"  attacks %d, first block touches %d (%s of attacks), block-outs %d (%s of attacks, %s of block touches); rallies %d, Out points %d (%s of rallies)",
			attacks,
			#rows,
			pct(#rows, attacks),
			outs,
			pct(outs, attacks),
			pct(outs, #rows),
			rallies,
			outPoints,
			pct(outPoints, rallies)
		)
	)
	split(
		"outcome after the block touch",
		rows,
		{ "out", "stuff", "own", "played (blocker's team)", "played (hitter's team)", "other" },
		function(r)
			return r.outcome
		end
	)
	split("wipe vs reflect", rows, { "wipe", "reflect" }, function(r)
		return if r.wipe then "wipe" else "reflect"
	end)
	split("unblocked landing (the spike with no block)", rows, { "In", "Out", "no attack line" }, function(r)
		return if r.unblockedIn == nil then "no attack line" elseif r.unblockedIn then "In" else "Out"
	end)
	split("hitter take-off", rows, { "running", "standing" }, function(r)
		return if r.running then "running" else "standing"
	end)
	split("blocker lean held", rows, { "lean", "upright" }, function(r)
		return if r.lean then "lean" else "upright"
	end)
	split("aim commit's block check", rows, {
		"Stillpoint pick (red)",
		"Stillpoint pick (blue)",
		"no commit",
		"some top cell open",
		"all top cells covered",
	}, function(r)
		return if r.pick
			then `Stillpoint pick ({r.pick})`
			elseif not r.committed then "no commit"
			elseif r.topN > 0 and r.topCovered >= r.topN then "all top cells covered"
			else "some top cell open"
	end)
	local audited = count(rows, function(r)
		return r.audited
	end)
	if audited > 0 then
		split(
			`contact height in the box (blockaudit, {audited} touches; band = top {band} stud)`,
			rows,
			{ "over the top (radius only)", "wipe band", "below the band" },
			function(r)
				if not r.audited then
					return "-"
				end
				local m = r.topMargin :: number
				return if m < 0
					then "over the top (radius only)"
					elseif m < band then "wipe band"
					else "below the band"
			end
		)
		split(
			"contact sideways in the box",
			rows,
			{ "inside the width", "past the edge (radius only)" },
			function(r)
				if not r.audited then
					return "-"
				end
				return if (r.sideMargin :: number) >= 0
					then "inside the width"
					else "past the edge (radius only)"
			end
		)
		split(
			`old ball (radius {OLD_RADIUS}) on the same path / root`,
			rows,
			{ "touches too", "misses (bigger ball only)" },
			function(r)
				if not r.audited then
					return "-"
				end
				return if r.oldBallTouch then "touches too" else "misses (bigger ball only)"
			end
		)
		split("wipe x old ball", rows, {
			"wipe, old ball touches",
			"wipe, bigger ball only",
			"reflect, old ball touches",
			"reflect, bigger ball only",
		}, function(r)
			if not r.audited then
				return "-"
			end
			return (if r.wipe then "wipe, " else "reflect, ")
				.. (if r.oldBallTouch then "old ball touches" else "bigger ball only")
		end)
	end
	if audited > 0 then
		local keys = {}
		for _, c in { "full charge", "part charge", "uncharged" } do
			for _, ph in { "rising", "at the apex", "falling" } do
				table.insert(keys, `{c}, {ph}`)
			end
		end
		split(`the blocker's jump at the touch (apex = +- {APEX_SLACK} s)`, rows, keys, function(r)
			return r.jump or "-"
		end)
		split("over the top / wipe band only: the blocker's jump", rows, keys, function(r)
			return if r.audited and (r.topMargin :: number) < band then r.jump or "-" else "-"
		end)
	end
	local ys, ysOut = {}, {}
	for _, r in rows do
		table.insert(ys, r.contactY)
		if isOut(r) then
			table.insert(ysOut, r.contactY)
		end
	end
	print(
		string.format(
			"  spike contact y median: blocked %.2f, block-outs %.2f",
			median(ys, 0.5) or 0 / 0,
			median(ysOut, 0.5) or 0 / 0
		)
	)
	split(
		"where the block-out lands",
		rows,
		{ "blocker end line", "blocker sideline", "hitter side" },
		function(r)
			return r.outPast or "-"
		end
	)
	local by = {}
	for _, r in rows do
		if r.outBy then
			table.insert(by, r.outBy)
		end
	end
	print(
		string.format(
			"  distance past the line (block-outs): median %.1f, p90 %.1f studs",
			median(by, 0.5) or 0 / 0,
			median(by, 0.9) or 0 / 0
		)
	)
end
