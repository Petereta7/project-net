--!strict
-- T-147 step 2 (Bot.Ape phase standard): attacks on the second touch ("apes") vs attacks off our own Set, by the quality
-- of the pass / dig before them, from MatchLog events. Each accepted non-serve Spike is one of
--   ape   the touch before it is our team's FIRST touch of the possession (not a Set, not a Block): the touch before
--         that is the other team's, or our own Block, or none
--   set   the touch before it is our own Set
--   other anything else (an overpass / a dig straight over, a third-touch spike off a non-Set)
-- The pass quality is Drills.passQuality of that first touch (apes) or of the touch before the Set (set attacks, when
-- it is the team's first touch); the outcome is MatchRecord.attackOutcome, the rule summarise / KillTable count.
local Drills = require("./Drills")
local MatchRecord = require("./MatchRecord")

local ApeTable = {}

-- pass quality bins (lower bounds), Drills.passQuality 0..1
ApeTable.BINS = { 0, 0.5, 0.75, 0.9 }

export type Row = {
	attacks: number,
	kills: number,
	digs: number,
	blockTouches: number,
	stuffs: number,
	errors: number,
	power: number,
	contactY: number,
	netDist: number, -- sum of |contact X| (studs from the net plane at X = 0)
}

export type Table = {
	-- [kind][bin] with kind "ape" / "set" and bin 1..#BINS, plus [kind][0] = every bin, and "other"[0]
	rows: { [string]: { [number]: Row } },
	apeAfterServe: number, -- apes whose first touch took the serve
	apeAfterDig: number, -- apes whose first touch took an attack / any other ball
	attacks: number,
}

local function newRow(): Row
	return {
		attacks = 0,
		kills = 0,
		digs = 0,
		blockTouches = 0,
		stuffs = 0,
		errors = 0,
		power = 0,
		contactY = 0,
		netDist = 0,
	}
end

function ApeTable.new(): Table
	local rows = {}
	for _, kind in { "ape", "set", "other" } do
		rows[kind] = {}
		for b = 0, #ApeTable.BINS do
			rows[kind][b] = newRow()
		end
	end
	return { rows = rows, apeAfterServe = 0, apeAfterDig = 0, attacks = 0 }
end

function ApeTable.bin(q: number): number
	local b = 1
	for i, lo in ApeTable.BINS do
		if q >= lo then
			b = i
		end
	end
	return b
end

local function add(r: Row, tch: any, out: MatchRecord.AttackOutcome)
	r.attacks += 1
	r.kills += if out.kill then 1 else 0
	r.digs += if out.dug then 1 else 0
	r.blockTouches += if out.blockTouch then 1 else 0
	r.stuffs += if out.stuff then 1 else 0
	r.errors += if out.error then 1 else 0
	r.power += tonumber(tch.power) or 0
	if type(tch.contact) == "table" then
		r.contactY += tonumber(tch.contact[2]) or 0
		r.netDist += math.abs(tonumber(tch.contact[1]) or 0)
	end
end

-- Is touches[j] its team's first touch of the possession (and a real first touch: not a Set / Block)?
local function firstTouch(touches: { any }, j: number): boolean
	local tch = touches[j]
	if tch == nil or tch.kind == "Set" or tch.kind == "Block" or tch.serve then
		return false
	end
	local before = touches[j - 1]
	return before == nil or before.team ~= tch.team or before.kind == "Block"
end

local function quality(tch: any): number?
	if type(tch.contact) ~= "table" or type(tch.v0) ~= "table" then
		return nil
	end
	return Drills.passQuality(Drills.vec(tch.contact), Drills.vec(tch.v0), tch.kind, tch.team)
end

-- The class of the attack at touches[i] ("ape" / "set" / "other") and the pass quality behind it (nil for "other").
function ApeTable.classify(touches: { any }, i: number): (string, number?)
	local tch = touches[i]
	local prev = touches[i - 1]
	if prev == nil or prev.team ~= tch.team then
		return "other", nil
	end
	if prev.kind == "Set" then
		local pass = touches[i - 2]
		if pass and pass.team == tch.team and firstTouch(touches, i - 2) then
			return "set", quality(pass)
		end
		return "set", nil
	end
	if firstTouch(touches, i - 1) then
		return "ape", quality(prev)
	end
	return "other", nil
end

-- Adds one match's decoded events to `t`.
function ApeTable.addEvents(t: Table, events: { any })
	local touches: { any }? = nil
	for _, e in events do
		if e.ev == "rally" then
			touches = {}
		elseif e.ev == "touch" and e.accepted and touches then
			table.insert(touches, e)
		elseif e.ev == "point" and touches then
			for i, tch in touches do
				if tch.kind == "Spike" and not tch.serve then
					local kind, q = ApeTable.classify(touches, i)
					local out = MatchRecord.attackOutcome(touches, i, e.team)
					t.attacks += 1
					add(t.rows[kind][0], tch, out)
					if q and kind ~= "other" then
						add(t.rows[kind][ApeTable.bin(q)], tch, out)
					end
					if kind == "ape" then
						local first = touches[i - 2]
						if first and first.serve then
							t.apeAfterServe += 1
						else
							t.apeAfterDig += 1
						end
					end
				end
			end
			touches = nil
		end
	end
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%5.1f", 100 * a / b) else "    -"
end

-- Text lines: per class, every bin then the class total; % columns are of the row's attacks (share = of all attacks).
function ApeTable.report(t: Table): { string }
	local lines = {
		string.format(
			"%-16s %7s %6s %6s %6s %6s %6s %6s %6s %6s %6s",
			"class x pass q",
			"attacks",
			"share",
			"kill",
			"dig",
			"block",
			"stuff",
			"error",
			"power",
			"hit y",
			"net d"
		),
	}
	local function line(name: string, r: Row)
		local n = math.max(r.attacks, 1)
		table.insert(
			lines,
			string.format(
				"%-16s %7d %6s %6s %6s %6s %6s %6s %6.1f %6.2f %6.2f",
				name,
				r.attacks,
				pct(r.attacks, t.attacks),
				pct(r.kills, r.attacks),
				pct(r.digs, r.attacks),
				pct(r.blockTouches, r.attacks),
				pct(r.stuffs, r.attacks),
				pct(r.errors, r.attacks),
				r.power / n,
				r.contactY / n,
				r.netDist / n
			)
		)
	end
	for _, kind in { "ape", "set" } do
		for b, lo in ApeTable.BINS do
			local hi = ApeTable.BINS[b + 1]
			line(
				if hi
					then string.format("%s q%.2f-%.2f", kind, lo, hi)
					else string.format("%s q>=%.2f", kind, lo),
				t.rows[kind][b]
			)
		end
		line(`{kind} all`, t.rows[kind][0])
	end
	line("other", t.rows.other[0])
	table.insert(
		lines,
		string.format(
			"apes after a serve receive %d, after a dig / other ball %d",
			t.apeAfterServe,
			t.apeAfterDig
		)
	)
	return lines
end

return ApeTable
