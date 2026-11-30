--!strict
-- T-114 part 2, scenario (a): live parity. A bots-only Bots6 session on Roblox's servers (tests/engine/Parity, the
-- server's own MatchLog through RecorderService) against MatchSim on the same seed and settings (tools/engine_post).
-- The live session is driven by Heartbeat, so it can't replay the sim event for event; what must agree is how the
-- rallies go. Pure: events in, rows + a verdict out (tests/EngineParity.spec).
--
-- Per completed rally (a `rally` event followed by a `point`; an unfinished last rally is dropped), from the accepted
-- touches: touches, the non-serve touches by kind, attacks (non-serve Spikes), blocks right after an attack, the
-- serving team, the winner, reachable misses (MissTracker `miss` with reachable), an ace (only the serve touched,
-- the serving team won), rule faults. A rule fault (Rules: FourTouches / DoubleTouch / ServeTouch) is logged two ways:
-- the sim as `accepted = false, reason = <fault>`, the game as `accepted = true, fault = <fault>` (the ball plays on);
-- both count as a fault, neither as a touch. Any other `accepted = false` is a TouchService rejection.
--
-- Each metric is a ratio of per-rally sums R = sum(y) / sum(x) (x = 1 for a per-rally rate). Its variance is the
-- rally-clustered delta-method one, var(R) = sum((y - R x)^2) / (n (n - 1) mean(x)^2), because touches in one rally
-- are not independent. The live side's variance is floored at the sim's own spread scaled to the live rally count
-- (var_sim x n_sim / n_live): a live count of 0 (no aces in 20 rallies) then still has the null's variance, not 0.
-- A metric passes when |z| = |R_live - R_sim| / sqrt(var_live + var_sim) <= Z. Gates on top: at least MIN_RALLIES
-- live rallies, the same config hash (the caller checks), and no rejected live touch except the BENIGN reasons.

local EngineParity = {}

EngineParity.Z = 3.0 -- ~ p 0.003 two-sided per metric; 12 metrics -> ~3 % false FAIL on an equal game
EngineParity.MIN_RALLIES = 10
-- A late Block request after the server already resolved that blocker's block is labelled already_blocked (R-080):
-- the bots' own virtual latency makes those in a normal rally, so they are reported, not a failure.
EngineParity.BENIGN = { already_blocked = true } :: { [string]: boolean }
EngineParity.RULE_FAULTS =
	{ FourTouches = true, DoubleTouch = true, ServeTouch = true } :: { [string]: boolean }

export type Rally = {
	serving: string,
	winner: string,
	touches: number,
	nonServe: number,
	kinds: { [string]: number },
	attacks: number,
	blocksAfterAttack: number,
	misses: number,
	faults: number,
	ace: boolean,
}

export type Metric = {
	name: string,
	y: (Rally) -> number,
	x: (Rally) -> number,
}

local function kindShare(kind: string): Metric
	return {
		name = `share{kind}`,
		y = function(r: Rally): number
			return r.kinds[kind] or 0
		end,
		x = function(r: Rally): number
			return r.nonServe
		end,
	}
end

local function one(_r: Rally): number
	return 1
end

EngineParity.METRICS = {
	{
		name = "touchesPerRally",
		y = function(r: Rally): number
			return r.touches
		end,
		x = one,
	},
	{
		name = "sideOut",
		y = function(r: Rally): number
			return if r.winner ~= r.serving then 1 else 0
		end,
		x = one,
	},
	{
		name = "ace",
		y = function(r: Rally): number
			return if r.ace then 1 else 0
		end,
		x = one,
	},
	{
		name = "attacksPerRally",
		y = function(r: Rally): number
			return r.attacks
		end,
		x = one,
	},
	{
		name = "blockPerAttack",
		y = function(r: Rally): number
			return r.blocksAfterAttack
		end,
		x = function(r: Rally): number
			return r.attacks
		end,
	},
	{
		name = "faultPerRally",
		y = function(r: Rally): number
			return r.faults
		end,
		x = one,
	},
	{
		name = "reachableMissPerRally",
		y = function(r: Rally): number
			return r.misses
		end,
		x = one,
	},
	kindShare("Receive"),
	kindShare("Set"),
	kindShare("Spike"),
	kindShare("Block"),
	kindShare("Dive"),
} :: { Metric }

export type Rejection = { kind: string?, reason: string?, team: string? }

-- The completed rallies of one decoded log (events in order), and its rejected touches.
function EngineParity.rallies(events: { any }): ({ Rally }, { Rejection })
	local out: { Rally } = {}
	local rejected: { Rejection } = {}
	local cur: any = nil
	local last: any = nil -- the previous accepted touch in this rally
	for _, e in events do
		local ev = e.ev
		if ev == "header" then
			-- R-107: a new log (the next part of a merged live run) starts; the open rally of the one before is dropped
			cur, last = nil, nil
		elseif ev == "rally" then
			cur = {
				serving = e.serving,
				touches = 0,
				nonServe = 0,
				kinds = {},
				attacks = 0,
				blocksAfterAttack = 0,
				misses = 0,
				faults = 0,
				onlyServe = true,
			}
			last = nil
		elseif ev == "touch" then
			local ruleFault = (e.accepted == false and EngineParity.RULE_FAULTS[e.reason or ""])
				or (e.accepted ~= false and e.fault ~= nil)
			if ruleFault then
				if cur then
					cur.faults += 1
					cur.onlyServe = false
				end
			elseif e.accepted == false then
				table.insert(rejected, { kind = e.kind, reason = e.reason, team = e.team })
			elseif cur then
				cur.touches += 1
				if e.serve then
					-- the serve itself (a floater Serve or a jump serve's Spike)
				else
					cur.onlyServe = false
					cur.nonServe += 1
					cur.kinds[e.kind] = (cur.kinds[e.kind] or 0) + 1
					if e.kind == "Spike" then
						cur.attacks += 1
					elseif
						e.kind == "Block"
						and last
						and last.kind == "Spike"
						and not last.serve
						and last.team ~= e.team
					then
						cur.blocksAfterAttack += 1
					end
				end
				last = e
			end
		elseif ev == "miss" then
			if cur and e.reachable then
				cur.misses += 1
			end
		elseif ev == "point" then
			if cur then
				cur.winner = e.team
				cur.ace = cur.onlyServe and cur.touches > 0 and e.team == cur.serving
				cur.onlyServe = nil
				table.insert(out, cur :: Rally)
			end
			cur, last = nil, nil
		end
	end
	return out, rejected
end

-- R-107: the live parity scenario runs as several short tasks; their decoded logs become one event list here, one
-- after the other. Nothing is cut: a log's unfinished last rally is dropped by rallies() itself (the next log's
-- `header` resets it), while its rejected
-- touches still count for the gate. So rallies(merge({a, b})) = rallies(a) followed by rallies(b), same rejections.
function EngineParity.merge(logs: { { any } }): { any }
	local out: { any } = {}
	for _, events in logs do
		for _, e in events do
			table.insert(out, e)
		end
	end
	return out
end

export type Ratio = { r: number?, var: number, n: number, sumX: number }

-- R = sum(y) / sum(x) over the rallies, its clustered variance, the rally count and sum(x). r = nil when sum(x) = 0.
function EngineParity.ratio(rallies: { Rally }, m: Metric): Ratio
	local n = #rallies
	local sy, sx = 0, 0
	for _, r in rallies do
		sy += m.y(r)
		sx += m.x(r)
	end
	if sx == 0 then
		return { r = nil, var = 0, n = n, sumX = 0 }
	end
	local R = sy / sx
	local ss = 0
	for _, r in rallies do
		local d = m.y(r) - R * m.x(r)
		ss += d * d
	end
	local mx = sx / n
	local var = if n > 1 then ss / (n * (n - 1) * mx * mx) else 0
	return { r = R, var = var, n = n, sumX = sx }
end

export type Row = {
	name: string,
	live: number?,
	sim: number?,
	z: number?,
	ok: boolean,
	note: string?,
}

-- One metric's row. live / sim = their ratios.
function EngineParity.row(name: string, live: Ratio, sim: Ratio, z: number?): Row
	local Z = z or EngineParity.Z
	if live.r == nil or sim.r == nil then
		-- nothing to compare (no attacks live, say): reported, not a failure; a missing kind on both sides is equal
		return { name = name, live = live.r, sim = sim.r, z = nil, ok = true, note = "n/a" }
	end
	local floor = if live.n > 0 then sim.var * sim.n / live.n else 0
	local vl = math.max(live.var, floor)
	local v = vl + sim.var
	local d = (live.r :: number) - (sim.r :: number)
	local zz = if v > 0 then d / math.sqrt(v) elseif d == 0 then 0 else math.huge
	return { name = name, live = live.r, sim = sim.r, z = zz, ok = math.abs(zz) <= Z }
end

export type Result = {
	ok: boolean,
	summary: string,
	rows: { Row },
	liveRallies: number,
	simRallies: number,
	rejected: { [string]: number },
	benign: { [string]: number },
	gates: { string },
}

-- `live` = the live session's decoded events; `sims` = one decoded event list per sim match (all pooled);
-- `configOk` = the caller's config hash check.
function EngineParity.compare(live: { any }, sims: { { any } }, configOk: boolean, z: number?): Result
	local lr, rej = EngineParity.rallies(live)
	local sr: { Rally } = {}
	for _, events in sims do
		local rs = EngineParity.rallies(events)
		for _, r in rs do
			table.insert(sr, r)
		end
	end
	local rows: { Row } = {}
	local failed: { string } = {}
	for _, m in EngineParity.METRICS do
		local row = EngineParity.row(m.name, EngineParity.ratio(lr, m), EngineParity.ratio(sr, m), z)
		table.insert(rows, row)
		if not row.ok then
			table.insert(failed, row.name)
		end
	end
	local rejected: { [string]: number } = {}
	local benign: { [string]: number } = {}
	local hard = 0
	for _, x in rej do
		local key = `{x.kind or "?"}:{x.reason or "?"}`
		if x.reason and EngineParity.BENIGN[x.reason] then
			benign[key] = (benign[key] or 0) + 1
		else
			rejected[key] = (rejected[key] or 0) + 1
			hard += 1
		end
	end
	local gates: { string } = {}
	if not configOk then
		table.insert(gates, "config hash differs (live vs sim)")
	end
	if #lr < EngineParity.MIN_RALLIES then
		table.insert(gates, `{#lr} live rallies < {EngineParity.MIN_RALLIES}`)
	end
	if hard > 0 then
		table.insert(gates, `{hard} rejected live touch(es)`)
	end
	if #sr == 0 then
		table.insert(gates, "no sim rallies")
	end
	local ok = #gates == 0 and #failed == 0
	local parts = { `{#lr} live vs {#sr} sim rallies` }
	if #failed > 0 then
		table.insert(parts, `off: {table.concat(failed, ", ")}`)
	end
	for _, g in gates do
		table.insert(parts, g)
	end
	return {
		ok = ok,
		summary = `parity {if ok then "PASS" else "FAIL"}: {table.concat(parts, "; ")}`,
		rows = rows,
		liveRallies = #lr,
		simRallies = #sr,
		rejected = rejected,
		benign = benign,
		gates = gates,
	}
end

-- The sim side of a live header (a RecorderService header: fps 0 = Heartbeat): MatchSim at 60 fps (the live
-- Heartbeat rate), Stillpoint never (the scenario sets it never live), the header's seed + k for sim match k (k = 0
-- is the live seed itself), its team size, practice flag and difficulty.
EngineParity.SIM_MATCHES = 3
EngineParity.SIM_RALLIES = 60

function EngineParity.simOptions(header: any, k: number): { [string]: any }
	assert(type(header) == "table" and header.ev == "header", "EngineParity.simOptions: a header event")
	assert(
		type(header.seed) == "number" and type(header.teamSize) == "number",
		"EngineParity.simOptions: seed / teamSize"
	)
	return {
		fps = 60,
		teamSize = header.teamSize,
		seed = header.seed + k,
		practice = header.practice == true,
		difficulty = header.difficulty,
		stillpointChance = 0,
		mapBlockSafety = header.mapBlockSafety,
	}
end

local function fmt(x: number?): string
	return if x == nil then "-" else string.format("%.3f", x)
end

-- The table the post step prints.
function EngineParity.report(res: Result): { string }
	local out = { "metric                    live     sim      z      ok" }
	for _, r in res.rows do
		table.insert(
			out,
			string.format(
				"%-25s %-8s %-8s %-6s %s%s",
				r.name,
				fmt(r.live),
				fmt(r.sim),
				if r.z == nil then "-" else string.format("%.2f", r.z),
				if r.ok then "yes" else "NO",
				if r.note then ` ({r.note})` else ""
			)
		)
	end
	for key, n in res.rejected do
		table.insert(out, `rejected {key}: {n}`)
	end
	for key, n in res.benign do
		table.insert(out, `benign {key}: {n} (R-080 label, reported only)`)
	end
	table.insert(out, res.summary)
	return out
end

return EngineParity
