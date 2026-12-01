--!strict
-- R-106 step 1: how far the defenders' contact read (BotBrain.readContact, logged in `blockplan` as readTc / readContact
-- / readKind) is from the hitter's real contact (the `attack` event's t / contact / running), per MatchLog arm (one
-- directory per arm, e.g. Bot.AttackGridRandom 1 vs 0). The LAST read of the set by the defending team for that hitter
-- is paired with the attack (as tools/read_kind). Per arm it prints:
--   * |tc error| (ms) p50 / p95 / max, all and by real kind, and split by "kind matched" vs "kind missed";
--   * |contact error| (studs) p50 / p95 / max;
--   * the sub-frame part: the real contact's distance from the 1/60 frame grid (0 in MatchSim: touches resolve on
--     frames), the planned tc's (attack `plannedTc`, the hitter's plan) and real contact - planned tc;
--   * the outcomes the read feeds: block touch share, and the attack's outcome per |tc error| band;
--   * R-106 addendum: reachable `committed_elsewhere` misses of a spike, split by the blamed defender's task at the
--     contact (its last non-move `decision`: action / defence role), how long before the contact it was committed, the
--     paired read's |tc error| band, and `detail` ("moved" = a later order replaced the covering task);
--   * cover misses: reachable `not_assigned` misses of a ball off the block on the ATTACKING team's side (the block
--     rebound), per blocked attack, with the rebound's flight time (block touch -> miss) and the audit slack.
--   * R-077 item 1 (tests/ReadError, which also does the pairing above): the SIGNED read tc - real tc (median / mean /
--     p90), |error| p90, the share inside +- the read's spread (BotBrain.readSpread at the logs' header difficulty) and
--     the read-to-real contact distance, per real take-off (run / stand) x the hitter's real charge (0 / 0.5 / 1 /
--     grounded). T-100's read-quality metric.
-- Usage: lune run tools/read_error <arm dir> [more arm dirs...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")
local BotBrain = require("../src/shared/BotBrain")
local ReadError = require("../tests/ReadError")

if #process.args == 0 then
	print("usage: lune run tools/read_error <arm dir> [more arm dirs...]")
	process.exit(2)
end

local FRAME = 1 / 60

local function logs(dir: string, out: { string })
	local names = fs.readDir(dir)
	table.sort(names)
	for _, name in names do
		local full = dir .. "/" .. name
		if fs.isDir(full) then
			logs(full, out)
		elseif string.sub(name, -6) == ".jsonl" then
			table.insert(out, full)
		end
	end
end

local function q(list: { number }, p: number): number?
	if #list == 0 then
		return nil
	end
	local s = table.clone(list)
	table.sort(s)
	return s[math.clamp(math.ceil(p * #s), 1, #s)]
end

local function row(label: string, list: { number }, scale: number, unit: string): string
	local function f(v: number?): string
		return if v then string.format("%.1f", v * scale) else "n/a"
	end
	return string.format(
		"  %-34s n %4d  p50 %6s  p95 %6s  max %6s %s",
		label,
		#list,
		f(q(list, 0.5)),
		f(q(list, 0.95)),
		f(q(list, 1)),
		unit
	)
end

for _, dir in process.args do
	local paths = {}
	logs(dir, paths)
	local tcAll, tcRun, tcStand, tcMatch, tcMiss, contactErr, subFrame = {}, {}, {}, {}, {}, {}, {}
	local plannedSub, realVsPlan = {}, {}
	local c: { [string]: number } = {}
	local function inc(k: string)
		c[k] = (c[k] or 0) + 1
	end
	local rebound, slack = {}, {}
	local recs: { ReadError.Record } = {}
	local difficulties: { [number]: boolean } = {}
	local ceKind, ceLead, ceBand, ceCell = {}, {}, {}, {}
	for _, path in paths do
		local pairer = ReadError.pairer()
		local lastAttack: any = nil
		local lastBlockT: number? = nil
		local pending: any = nil -- the paired attack waiting for its outcome (block touch or not)
		local lastDec: { [number]: { label: string, t: number } } = {} -- bot -> its last non-move decision
		local atAttack: { [number]: { label: string, lead: number } } = {} -- bot -> that decision at the last attack
		local attackBand = "noread"
		for line in string.gmatch(fs.readFile(path), "[^\n]+") do
			local e = MatchLog.decode(line) :: any
			local ev = e.ev
			local last, rec = ReadError.feed(pairer, e)
			if ev == "header" then
				difficulties[e.difficulty or 1] = true
			elseif ev == "decision" and e.bot and e.action ~= "move" then
				local d = e.params and e.params.defence
				lastDec[e.bot] = { label = if d then `{e.action}/{d}` else e.action, t = e.t }
			elseif ev == "touch" and e.accepted then
				if pending then
					inc(if e.kind == "Block" then `block_{pending}` else `noblock_{pending}`)
					pending = nil
				end
				if e.kind == "Block" then
					lastBlockT = e.t
					if lastAttack then
						inc("blocked")
					end
				end
			elseif ev == "point" or ev == "rally" then
				if pending then
					inc(`noblock_{pending}`)
					pending = nil
				end
			elseif ev == "attack" then
				inc("attacks")
				lastAttack = e
				lastBlockT = nil
				attackBand = "noread"
				atAttack = {}
				for id, d in lastDec do
					atAttack[id] = { label = d.label, lead = e.t - d.t }
				end
				local sub = e.t % FRAME
				table.insert(subFrame, math.min(sub, FRAME - sub))
				if e.plannedTc then
					local ps = e.plannedTc % FRAME
					table.insert(plannedSub, math.min(ps, FRAME - ps))
					table.insert(realVsPlan, e.t - e.plannedTc)
				end
				if last and rec then
					inc("paired")
					table.insert(recs, rec)
					local real = rec.real
					local err = math.abs(rec.err)
					table.insert(tcAll, err)
					table.insert(if real == "run" then tcRun else tcStand, err)
					table.insert(if last.kind == real then tcMatch else tcMiss, err)
					if rec.dist then
						table.insert(contactErr, rec.dist)
					end
					pending = if err <= 0.5 * FRAME + 1e-6
						then "tc<=8ms"
						elseif err <= 1.5 * FRAME + 1e-6 then "tc<=25ms"
						else "tc>25ms"
					inc(`band_{pending}`)
					attackBand = pending
				end
			elseif
				ev == "miss"
				and e.kind == "Spike"
				and e.reachable
				and e.reason == "committed_elsewhere"
			then
				inc("ce")
				local tk = e.bot and atAttack[e.bot]
				local label = if tk then tk.label else "none"
				local lead = if tk then tk.lead else -1
				local bin = if lead < 0
					then "?"
					elseif lead < 0.15 then "<0.15s"
					elseif lead < 0.3 then "0.15-0.3s"
					elseif lead < 0.6 then "0.3-0.6s"
					else ">=0.6s"
				ceKind[label] = (ceKind[label] or 0) + 1
				ceLead[bin] = (ceLead[bin] or 0) + 1
				ceBand[attackBand] = (ceBand[attackBand] or 0) + 1
				ceCell[`{label} {bin}`] = (ceCell[`{label} {bin}`] or 0) + 1
				if e.detail then
					inc(`ce_{e.detail}`)
				end
			elseif
				ev == "miss"
				and e.kind == "Block"
				and e.reachable
				and e.reason == "not_assigned"
				and lastAttack
				and e.team == lastAttack.team
			then
				inc("coverMiss")
				if lastBlockT then
					table.insert(rebound, e.t - lastBlockT)
				end
				table.insert(slack, e.slack or 0)
			end
		end
	end
	print(`== {dir}  ({#paths} logs, {c.attacks or 0} attacks, {c.paired or 0} paired with a read)`)
	print(row("|tc error| all", tcAll, 1000, "ms"))
	print(row("|tc error| real run", tcRun, 1000, "ms"))
	print(row("|tc error| real stand", tcStand, 1000, "ms"))
	print(row("|tc error| read kind right", tcMatch, 1000, "ms"))
	print(row("|tc error| read kind wrong", tcMiss, 1000, "ms"))
	print(row("|contact error|", contactErr, 1, "studs"))
	print(row("real contact off the 1/60 grid", subFrame, 1000, "ms"))
	print(row("planned tc off the 1/60 grid", plannedSub, 1000, "ms"))
	print(row("real contact - planned tc", realVsPlan, 1000, "ms"))
	for _, band in { "tc<=8ms", "tc<=25ms", "tc>25ms" } do
		local n = c[`band_{band}`] or 0
		local b = c[`block_{band}`] or 0
		print(
			string.format("  block touch | %-9s %4d / %4d = %5.1f %%", band, b, n, 100 * b / math.max(n, 1))
		)
	end
	local blocked = c.blocked or 0
	print(
		string.format(
			"  cover misses (not_assigned, own side, off the block) %d / %d blocked attacks = %.1f %%",
			c.coverMiss or 0,
			blocked,
			100 * (c.coverMiss or 0) / math.max(blocked, 1)
		)
	)
	print(row("  rebound flight (block -> miss)", rebound, 1000, "ms"))
	print(row("  audit slack", slack, 1000, "ms"))
	local function list(t: { [string]: number }): string
		local ks = {}
		for k in t do
			table.insert(ks, k)
		end
		table.sort(ks, function(a, b)
			return t[a] > t[b] or (t[a] == t[b] and a < b)
		end)
		local out = {}
		for _, k in ks do
			table.insert(out, `{k} {t[k]}`)
		end
		return table.concat(out, ", ")
	end
	print(`  committed_elsewhere (spike, reachable) {c.ce or 0}  (detail moved {c.ce_moved or 0})`)
	print(`    task at contact: {list(ceKind)}`)
	print(`    committed before contact: {list(ceLead)}`)
	print(`    read |tc error| band: {list(ceBand)}`)
	print(`    task x lead (top): {list(ceCell)}`)
	-- R-077 item 1: one spread per arm (the logs' difficulty); mixed difficulties get no inside share.
	local ds = {}
	for d in difficulties do
		table.insert(ds, d)
	end
	local spread = if #ds == 1 then BotBrain.readSpread(ds[1]) else -1
	print(
		if #ds == 1
			then `  R-077 read error (read tc - real tc; difficulty {ds[1]}, spread +-{string.format(
				"%.1f",
				spread * 1000
			)} ms):`
			else `  R-077 read error (mixed difficulties: no inside share):`
	)
	for _, r in ReadError.summary(recs, spread) do
		if #ds ~= 1 then
			r.inside = nil
		end
		print(ReadError.format(r))
	end
end
