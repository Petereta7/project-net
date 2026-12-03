--!strict
-- A-155 step 2 (R-184 item 2, Bot.ChargedPeak): the cause table. Every charged-peak block pick ("cpeak", logged in
-- `blockplan.cpeak` as { id, value, unc }) in a flag-1 log, paired with the same set in the flag-0 log of the same seed
-- x phase (same rally index, frame, blocking team and read hitter: the two runs are identical up to that set).
--   * gain = value - unc (unc = that bot's best option that is not a cpeak; < Bot.MinBlockValue = a no-block made a
--     block, else an upgrade of an existing block into a longer hang);
--   * flag 1: the picked bot touched the ball on the block, the blocking team dug (a non-Block touch after the spike),
--     the blocking team won the rally;
--   * flag 0 (paired): the same bot touched it (any kind) after that set and whether it was a dig, anyone blocked, the
--     blocking team won the rally.
-- Logging only; nothing here feeds back into a match.
local CpeakTable = {}

export type Pick = {
	key: string, -- rally index | frame | team | read hitter
	id: number,
	team: string,
	value: number,
	unc: number,
	touched: boolean, -- flag 1: this bot's accepted Block touch before the point
	dug: boolean, -- flag 1: the blocking team played a non-Block touch after the attack's spike
	won: boolean?, -- flag 1: the blocking team won the rally (nil = the log ended first)
	-- flag 0, the same set (nil = no paired set found)
	paired: boolean,
	dig0: boolean?, -- this bot played a non-Block touch after the set
	block0: boolean?, -- anyone on the team touched it on the block
	won0: boolean?,
}

type Open = { team: string, spiked: boolean, picks: { Pick } }

local function keyOf(rally: number, e: any): string
	return `{rally}|{e.frame}|{e.team}|{e.readHitter}`
end

-- Walks one log's events: per blockplan (with `want(e)` true), the touches until the next blockplan of that team or the
-- point. Calls `onSet(key, e)` -> its record table (or nil), `onTouch(rec, touch, spiked)`, `onPoint(rec, point)`.
local function walk(
	events: { any },
	want: (any) -> boolean,
	onSet: (string, any) -> any?,
	onTouch: (any, any, boolean) -> (),
	onPoint: (any, any) -> ()
)
	local rally = 0
	local open: { { rec: any, team: string, spiked: boolean } } = {}
	for _, e in events do
		if e.ev == "rally" then
			rally += 1
			open = {}
		elseif e.ev == "blockplan" and e.team and want(e) then
			local rec = onSet(keyOf(rally, e), e)
			if rec ~= nil then
				table.insert(open, { rec = rec, team = e.team, spiked = false })
			end
		elseif e.ev == "touch" and e.accepted then
			for _, o in open do
				if e.kind == "Spike" and e.team ~= o.team then
					o.spiked = true
				end
				onTouch(o.rec, e, o.spiked)
			end
		elseif e.ev == "point" then
			for _, o in open do
				onPoint(o.rec, e)
			end
			open = {}
		end
	end
end

-- The cpeak picks of one flag-1 log.
function CpeakTable.picks(events: { any }): { Pick }
	local out: { Pick } = {}
	walk(events, function(e)
		return e.cpeak ~= nil
	end, function(key, e)
		local rec = {}
		for _, c in e.cpeak do
			local p: Pick = {
				key = key,
				id = c.id,
				team = e.team,
				value = c.value,
				unc = c.unc,
				touched = false,
				dug = false,
				won = nil,
				paired = false,
			}
			table.insert(out, p)
			table.insert(rec, p)
		end
		return rec
	end, function(rec, t, spiked)
		for _, p in rec do
			if t.kind == "Block" and t.who == p.id then
				p.touched = true
			end
			if spiked and t.team == p.team and t.kind ~= "Block" then
				p.dug = true
			end
		end
	end, function(rec, pt)
		for _, p in rec do
			if p.won == nil then
				p.won = pt.team == p.team
			end
		end
	end)
	return out
end

-- Fills each pick's flag-0 columns from the flag-0 log of the same seed x phase.
function CpeakTable.pair(picks: { Pick }, events0: { any })
	local byKey: { [string]: { Pick } } = {}
	for _, p in picks do
		byKey[p.key] = byKey[p.key] or {}
		table.insert(byKey[p.key], p)
	end
	walk(events0, function()
		return true
	end, function(key)
		local ps = byKey[key]
		if ps then
			for _, p in ps do
				p.paired = true
				p.dig0 = false
				p.block0 = false
			end
		end
		return ps
	end, function(ps, t)
		for _, p in ps do
			if t.team == p.team and t.kind == "Block" then
				p.block0 = true
			elseif t.who == p.id then
				p.dig0 = true
			end
		end
	end, function(ps, pt)
		for _, p in ps do
			if p.won0 == nil then
				p.won0 = pt.team == p.team
			end
		end
	end)
end

local function pct(a: number, n: number): string
	return if n > 0 then string.format("%5.1f %%", 100 * a / n) else "    -  "
end

-- The table: rows by class (unc < minV = "no-block -> block", else "upgrade"), all + paired-only columns.
function CpeakTable.report(picks: { Pick }, minV: number): { string }
	local lines = {
		"class                 |    n | gain  | touched | dug(1) | won(1) | paired | dig0 bot | block0 | won0  | won1-won0",
		"----------------------|------|-------|---------|--------|--------|--------|----------|--------|-------|----------",
	}
	local classes = {
		{
			"no-block -> block",
			function(p: Pick): boolean
				return p.unc < minV
			end,
		},
		{
			"upgrade",
			function(p: Pick): boolean
				return p.unc >= minV
			end,
		},
		{
			"all",
			function(): boolean
				return true
			end,
		},
	}
	for _, c in classes do
		local name, f = c[1] :: string, c[2] :: (Pick) -> boolean
		local n, gain, touched, dug, won, ended, pn, dig0, block0, won0, won1p =
			0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		for _, p in picks do
			if not f(p) then
				continue
			end
			n += 1
			gain += p.value - p.unc
			touched += if p.touched then 1 else 0
			dug += if p.dug then 1 else 0
			if p.won ~= nil then
				ended += 1
				won += if p.won then 1 else 0
			end
			if p.paired and p.won ~= nil and p.won0 ~= nil then
				pn += 1
				dig0 += if p.dig0 then 1 else 0
				block0 += if p.block0 then 1 else 0
				won0 += if p.won0 then 1 else 0
				won1p += if p.won then 1 else 0
			end
		end
		table.insert(
			lines,
			string.format(
				"%-21s | %4d | %.3f | %s | %s | %s | %6d | %s  | %s | %s | %+5.1f pt",
				name,
				n,
				if n > 0 then gain / n else 0,
				pct(touched, n),
				pct(dug, n),
				pct(won, ended),
				pn,
				pct(dig0, pn),
				pct(block0, pn),
				pct(won0, pn),
				if pn > 0 then 100 * (won1p - won0) / pn else 0
			)
		)
	end
	return lines
end

return CpeakTable
