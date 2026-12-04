--!strict
-- A-164 step 4 / A-165 (the "watch for a loop" check; test / tool helper, not shipped): the hitters' lane mix and where
-- the kills land, per arm, from MatchLog events. For every accepted non-serve Spike touch:
--   * its free path (the touch's contact + v0 with the Spike feel, no block / defender) and where that lands: the lane
--     the hitter chose;
--   * the lane: the angle off the straight line (|dZ| / |dX| from the contact; straight < 10 deg, angled 10-25, sharp
--     > 25), the direction (`across` = toward the other half of the court's width from the contact's side, `outward`
--     = toward the contact's own sideline, `centre` = a contact within CENTRE_Z of the middle), the depth (|X| of the
--     landing / the half length: short < 0.4, mid < 0.75, deep, `out` past a line);
--   * the landing cell: 3 depths x 3 widths in the defence's own court, the width seen from the defence (Z mirrored
--     by the court's X sign, so "left" is the same third for both teams), plus `out`;
--   * the outcome (MatchRecord.attackOutcome) and, on a block touch, wipe (the block's launch leaves upward) or reflect.
-- The collapse check: the largest single cell's share and the normalised entropy of the 10 cells (1 = even, 0 = one cell).
local BallSim = require("../src/shared/BallSim")
local Court = require("../src/shared/Court")
local MatchRecord = require("./MatchRecord")
local Trajectory = require("../src/shared/Trajectory")

local LaneMix = {}

LaneMix.CENTRE_Z = 3 -- studs: a contact this close to the court's middle has no "own sideline"

export type Row = {
	angle: number, -- degrees off the straight line
	angleBin: string,
	dir: string,
	depth: string,
	cell: string,
	kill: boolean,
	dug: boolean,
	blockTouch: boolean,
	wipe: boolean?, -- on a block touch: the block's launch went up
	err: boolean,
}

local function vec(v: any): Vector3
	return if type(v) == "table" then Vector3.new(v[1], v[2], v[3]) else v
end

-- The lane of a spike from `contact` launched at `v0` (no block, no defender): its landing and the bins above.
function LaneMix.lane(contact: Vector3, v0: Vector3): (Vector3, number, string, string, string, string)
	local g, k = BallSim.feelFor("Spike")
	local traj = Trajectory.new(contact, v0, 0, nil, g, k)
	local _, land = Trajectory.landing(traj, BallSim.floorContactY())
	local dx, dz = math.abs(land.X - contact.X), land.Z - contact.Z
	local angle = math.deg(math.atan2(math.abs(dz), math.max(dx, 1e-6)))
	local angleBin = if angle < 10 then "straight" elseif angle <= 25 then "angled" else "sharp"
	local dir
	if math.abs(contact.Z) < LaneMix.CENTRE_Z then
		dir = "centre"
	elseif dz * contact.Z < 0 then
		dir = "across"
	else
		dir = "outward"
	end
	local hl, hw = Court.halfLength(), Court.halfWidth()
	local depth, cell
	if math.abs(land.X) > hl or math.abs(land.Z) > hw then
		depth, cell = "out", "out"
	else
		local f = math.abs(land.X) / hl
		depth = if f < 0.4 then "short" elseif f < 0.75 then "mid" else "deep"
		-- the width seen from the defence: mirror Z by the court's X sign so one third is the same for both teams
		local z = land.Z * (if land.X >= 0 then 1 else -1)
		local w = if z < -hw / 3 then "L" elseif z > hw / 3 then "R" else "C"
		cell = `{depth}-{w}`
	end
	return land, angle, angleBin, dir, depth, cell
end

-- Rows from one match's decoded events.
function LaneMix.rows(events: { any }): { Row }
	local out: { Row } = {}
	local touches: { any } = {}
	local function flush(winner: string?)
		for i, tch in touches do
			if tch.kind == "Spike" and not tch.serve and tch.contact and tch.v0 then
				local o = MatchRecord.attackOutcome(touches, i, winner or "")
				local _, angle, angleBin, dir, depth, cell = LaneMix.lane(vec(tch.contact), vec(tch.v0))
				local nxt = touches[i + 1]
				table.insert(out, {
					angle = angle,
					angleBin = angleBin,
					dir = dir,
					depth = depth,
					cell = cell,
					kill = o.kill,
					dug = o.dug,
					blockTouch = o.blockTouch,
					wipe = if o.blockTouch and nxt and nxt.v0 then vec(nxt.v0).Y > 0 else nil,
					err = o.error,
				})
			end
		end
		touches = {}
	end
	for _, e in events do
		if e.ev == "rally" then
			touches = {}
		elseif e.ev == "touch" and e.accepted then
			table.insert(touches, e)
		elseif e.ev == "point" then
			flush(e.team)
		end
	end
	return out
end

LaneMix.CELLS = {
	"short-L",
	"short-C",
	"short-R",
	"mid-L",
	"mid-C",
	"mid-R",
	"deep-L",
	"deep-C",
	"deep-R",
	"out",
}

-- The largest cell's share and the normalised entropy over LaneMix.CELLS (1 = even, 0 = all in one cell).
function LaneMix.collapse(rows: { Row }): (number, number)
	local n, counts = #rows, {} :: { [string]: number }
	for _, r in rows do
		counts[r.cell] = (counts[r.cell] or 0) + 1
	end
	if n == 0 then
		return 0, 0
	end
	local maxShare, h = 0, 0
	for _, c in LaneMix.CELLS do
		local p = (counts[c] or 0) / n
		maxShare = math.max(maxShare, p)
		if p > 0 then
			h -= p * math.log(p)
		end
	end
	return maxShare, h / math.log(#LaneMix.CELLS)
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%.1f", 100 * a / b) else "-"
end

-- One table: a row per bin value (share of attacks, kill / block-touch / dug % within the bin), one column group per arm.
local function binTable(
	arms: { { name: string, rows: { Row } } },
	key: string,
	values: { string }
): { string }
	local lines = {}
	local head = { key }
	for _, a in arms do
		table.insert(head, `{a.name}: share / kill / blk / dug`)
	end
	table.insert(lines, "| " .. table.concat(head, " | ") .. " |")
	table.insert(lines, "|" .. string.rep("---|", #head))
	for _, v in values do
		local cols = { v }
		for _, a in arms do
			local n, k, b, d = 0, 0, 0, 0
			for _, r in a.rows do
				if (r :: any)[key] == v then
					n += 1
					k += if r.kill then 1 else 0
					b += if r.blockTouch then 1 else 0
					d += if r.dug then 1 else 0
				end
			end
			table.insert(cols, `{pct(n, #a.rows)} / {pct(k, n)} / {pct(b, n)} / {pct(d, n)}`)
		end
		table.insert(lines, "| " .. table.concat(cols, " | ") .. " |")
	end
	return lines
end

function LaneMix.report(arms: { { name: string, rows: { Row } } }): { string }
	local lines: { string } = {}
	local function add(t: { string })
		for _, l in t do
			table.insert(lines, l)
		end
		table.insert(lines, "")
	end
	local head = {
		"arm | attacks | kill % | max cell share | entropy | block touch % | off-block kill % (wipe / reflect)",
	}
	for _, a in arms do
		local k, bt, bk, w, wk, rf, rk = 0, 0, 0, 0, 0, 0, 0
		for _, r in a.rows do
			k += if r.kill then 1 else 0
			if r.blockTouch then
				bt += 1
				bk += if r.kill then 1 else 0
				if r.wipe then
					w += 1
					wk += if r.kill then 1 else 0
				else
					rf += 1
					rk += if r.kill then 1 else 0
				end
			end
		end
		local maxShare, h = LaneMix.collapse(a.rows)
		table.insert(
			head,
			string.format(
				"%s | %d | %s | %.3f | %.3f | %s | %s (wipe %d: %s / reflect %d: %s)",
				a.name,
				#a.rows,
				pct(k, #a.rows),
				maxShare,
				h,
				pct(bt, #a.rows),
				pct(bk, bt),
				w,
				pct(wk, w),
				rf,
				pct(rk, rf)
			)
		)
	end
	add(head)
	add(binTable(arms, "angleBin", { "straight", "angled", "sharp" }))
	add(binTable(arms, "dir", { "outward", "centre", "across" }))
	add(binTable(arms, "cell", LaneMix.CELLS))
	-- where the kills land: each arm's kills by cell (share of that arm's kills), clean vs off the block
	local kh = { "kills by lane cell" }
	for _, a in arms do
		table.insert(kh, `{a.name}: clean / off block (% of its kills)`)
	end
	local kl = { "| " .. table.concat(kh, " | ") .. " |", "|" .. string.rep("---|", #kh) }
	for _, c in LaneMix.CELLS do
		local cols = { c }
		for _, a in arms do
			local kills, clean, off = 0, 0, 0
			for _, r in a.rows do
				if r.kill then
					kills += 1
					if r.cell == c then
						if r.blockTouch then
							off += 1
						else
							clean += 1
						end
					end
				end
			end
			table.insert(cols, `{pct(clean, kills)} / {pct(off, kills)}`)
		end
		table.insert(kl, "| " .. table.concat(cols, " | ") .. " |")
	end
	add(kl)
	return lines
end

return LaneMix
