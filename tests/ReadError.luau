--!strict
-- R-077 item 1: the defence read's error model (T-100's read-quality metric). For each attack in a MatchLog, the LAST
-- read of the set by the defending team for that hitter (`blockplan` readTc / readContact / readKind / readHitter; the
-- set's reads are dropped on any accepted touch that is neither a Block nor a Spike) is paired with the hitter's real
-- contact (the `attack` event's t / contact / running / airborne). The hitter's real charge is the charge of its last
-- `jump` decision (an airborne attack only; a grounded one is "ground"). R-106's tools/read_error pairs the same way:
-- it uses this module.
--   * a Record: read tc - real tc (signed, s), the read contact's distance to the real one, the real take-off kind
--     (run / stand), the read's kind and the real charge bucket;
--   * ReadError.summary: per (real kind x charge bucket) and overall, the signed error's median / mean / p90, |error|
--     p90, the share inside +- the read's spread (BotBrain.readSpread at the log's difficulty) and the contact distance
--     median / p90.
local ReadError = {}

ReadError.KINDS = { "stand", "run" }
ReadError.BUCKETS = { "0", "0.5", "1", "ground" }
ReadError.EPS = 1e-6

export type Read = { tc: number, contact: Vector3?, kind: string?, hitter: number? }

export type Record = {
	err: number, -- read tc - real contact tc (s): + = the read is late
	dist: number?, -- |read contact - real contact| (studs); nil when either is missing
	real: string, -- the hitter's real take-off: "run" or "stand"
	readKind: string?, -- the read's take-off kind
	charge: number?, -- the hitter's real jump charge (nil = grounded attack / no jump seen)
	bucket: string, -- ReadError.chargeBucket(charge)
	hitter: number,
}

export type Pairer = {
	reads: { [string]: { Read } },
	jumps: { [number]: number }, -- bot -> charge of its last jump decision
}

export type Row = {
	label: string,
	n: number,
	p50: number?,
	mean: number?,
	p90: number?,
	absP90: number?,
	inside: number?, -- share of |err| <= spread
	distP50: number?,
	distP90: number?,
}

local function v3(a: any): Vector3?
	return if type(a) == "table" and #a == 3 then Vector3.new(a[1], a[2], a[3]) else nil
end

-- The real charge's bucket: R-077's 0 / 0.5 / 1 (charge < 0.25 / < 0.75 / else); nil = "ground".
function ReadError.chargeBucket(charge: number?): string
	if charge == nil then
		return "ground"
	elseif charge < 0.25 then
		return "0"
	elseif charge < 0.75 then
		return "0.5"
	end
	return "1"
end

function ReadError.pairer(): Pairer
	return { reads = {}, jumps = {} }
end

-- Feed one decoded log event. On an `attack` paired with a read, returns (that read, its record); otherwise nil.
-- `touch` / `blockplan` / `decision` events only update the pairer.
function ReadError.feed(p: Pairer, e: any): (Read?, Record?)
	local ev = e.ev
	if ev == "decision" and e.action == "jump" and e.bot and e.params then
		p.jumps[e.bot] = e.params.charge
	elseif ev == "touch" and e.accepted then
		if e.kind ~= "Block" and e.kind ~= "Spike" then
			p.reads = {}
		end
	elseif ev == "blockplan" and e.readTc and e.team then
		local list = p.reads[e.team] or {}
		p.reads[e.team] = list
		table.insert(
			list,
			{ tc = e.readTc, contact = v3(e.readContact), kind = e.readKind, hitter = e.readHitter }
		)
	elseif ev == "attack" then
		local last: Read? = nil
		for team, list in p.reads do
			if team ~= e.team then
				for _, r in list do
					if r.hitter == nil or r.hitter == e.hitter then
						last = r
					end
				end
			end
		end
		if not last then
			return nil, nil
		end
		local read = last :: Read
		local rc = v3(e.contact)
		local charge = if e.airborne then p.jumps[e.hitter] else nil
		return read,
			{
				err = read.tc - e.t,
				dist = if read.contact and rc then (read.contact - rc).Magnitude else nil,
				real = if e.running then "run" else "stand",
				readKind = read.kind,
				charge = charge,
				bucket = ReadError.chargeBucket(charge),
				hitter = e.hitter,
			}
	end
	return nil, nil
end

-- Nearest-rank quantile (tools/read_error's q): the ceil(p n)-th smallest.
function ReadError.quantile(list: { number }, p: number): number?
	if #list == 0 then
		return nil
	end
	local s = table.clone(list)
	table.sort(s)
	return s[math.clamp(math.ceil(p * #s), 1, #s)]
end

function ReadError.row(label: string, recs: { Record }, spread: number): Row
	local errs, abs, dists = {}, {}, {}
	local sum, inside = 0, 0
	for _, r in recs do
		table.insert(errs, r.err)
		table.insert(abs, math.abs(r.err))
		sum += r.err
		if math.abs(r.err) <= spread + ReadError.EPS then
			inside += 1
		end
		if r.dist then
			table.insert(dists, r.dist)
		end
	end
	local n = #recs
	return {
		label = label,
		n = n,
		p50 = ReadError.quantile(errs, 0.5),
		mean = if n > 0 then sum / n else nil,
		p90 = ReadError.quantile(errs, 0.9),
		absP90 = ReadError.quantile(abs, 0.9),
		inside = if n > 0 then inside / n else nil,
		distP50 = ReadError.quantile(dists, 0.5),
		distP90 = ReadError.quantile(dists, 0.9),
	}
end

-- The table: "all", then each real kind x charge bucket in KINDS x BUCKETS order (empty cells kept, n 0).
function ReadError.summary(recs: { Record }, spread: number): { Row }
	local rows = { ReadError.row("all", recs, spread) }
	for _, kind in ReadError.KINDS do
		for _, bucket in ReadError.BUCKETS do
			local sel = {}
			for _, r in recs do
				if r.real == kind and r.bucket == bucket then
					table.insert(sel, r)
				end
			end
			table.insert(rows, ReadError.row(`{kind} charge {bucket}`, sel, spread))
		end
	end
	return rows
end

function ReadError.format(row: Row): string
	local function ms(v: number?): string
		return if v then string.format("%+.0f", v * 1000) else "n/a"
	end
	local function absMs(v: number?): string
		return if v then string.format("%.0f", v * 1000) else "n/a"
	end
	local function st(v: number?): string
		return if v then string.format("%.2f", v) else "n/a"
	end
	return string.format(
		"  %-19s n %4d  err ms p50 %5s  mean %5s  p90 %5s  |err| p90 %4s  inside +-spread %5s  dist p50 %5s  p90 %5s studs",
		row.label,
		row.n,
		ms(row.p50),
		ms(row.mean),
		ms(row.p90),
		absMs(row.absP90),
		if row.inside then string.format("%.0f %%", 100 * row.inside) else "n/a",
		st(row.distP50),
		st(row.distP90)
	)
end

return ReadError
