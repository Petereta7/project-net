--!strict
-- TeamIntent (T-097 part 1): the team's intent board. Pure: no Roblox services, no bot-brain code.
--
-- Bots don't take fixed slots; they talk. Each team has one board. On every team tick (10-15 Hz, the caller's clock)
-- the team runs ONE ordered auction (`TeamIntent.pass`):
--   * the members bid in arrival order (frozen once per attack, ties by a seeded hash, then id);
--   * each bot reads the claims posted ahead of it (as it can see them, below) and posts the option with the largest
--     MARGINAL gain: the frozen lane-odds mass of the cells it can reach that nobody ahead of it covers, minus the
--     option's cost. Coverage is submodular, so greedy in this order is near-optimal, and since a bot only fills
--     around the claims ahead of it, nobody chases anybody (no oscillation, no deadlock).
--   * one board for every kind: block slots, cut / tip cover, defence cells, ball calling, backup. An `area` is a set
--     of cell indices into the attack's snapshot (a block's shadow, the cells a defender reaches, the ball itself).
--   * reachability is a hard gate: a cell counts for a bot only if `canCover(member, cell, contactAt, kind)` says so.
--     R-063's real reach is injected by the caller (part 2); this module never decides who can reach what.
--
-- What a teammate sees (`TeamIntent.seen`):
--   * the first round of an attack (the call) is seen within the same pass: no delay per round of negotiation;
--   * a CHANGE of plan (a new option key) reaches teammates `Bot.CallDelay` later (a voice call is not instant);
--     until then they see the claim before it. The bot itself always knows its own plan;
--   * a human's claim is read from visible state, so it is seen at once; bots fill around humans, never the reverse;
--   * a claim past its `untilT` is gone.
-- A block doesn't stop every ball in its shadow (A-103 b): a "block" claim takes only part of a cell's mass, and the
-- rest stays open for one non-block claim behind it (a digger behind the block). Stacked blocks (A-114): k blocks on a
-- cell stop `s_k` of it (`TeamIntent.stopShare`: s_0 = 0, s_1 = `Bot.BlockStopShare`, s_2 = `Bot.BlockStopShare2`,
-- s_k = s_2 for k >= 3), so the k-th block takes p x (s_k - s_(k-1)) (a third takes nothing) and a non-block claim
-- under k blocks takes p x (1 - s_k). A block behind a non-block claim takes nothing. Share 1 = a block takes the
-- whole cell (slice 2b's claims); BlockStopShare2 = BlockStopShare = a second block adds nothing (38accc9's claims).
-- Conflicts: a bot whose own claim can no longer take a cell (a claim ahead of it took it) yields (no hysteresis) and
-- re-picks. Only the later one in the order yields, so a conflict costs at most one CallDelay (+ one tick), never two.
-- Hysteresis: a bot keeps its plan unless the best option beats it by `Bot.IntentSwitchGain` (odds mass).
-- Locking: from the snapshot's `lockAt` (the hitter's visible commit) on, claims don't change. A new trajectory (a
-- touch or a block: a new `traj` id in `beginAttack`) re-runs the auction from a fresh snapshot.
-- No cheating across the net: a board belongs to one team (pass / seen refuse another team), and `snapshot` copies
-- only the visible fields (cell, p, contactAt, lockAt): an aim / target field never gets in.

local Tune = require("./Tune")

local TeamIntent = {}

export type Kind = "block" | "cover" | "receive" | "dive" | "backup" | "set" | "attack" | "base"

export type Cell = { cell: Vector3, p: number } -- one lane cell of the frozen read and its odds mass

export type Snapshot = {
	cells: { Cell },
	contactAt: number, -- the hitter's visible contact time (the reach gate's deadline)
	lockAt: number?, -- the hitter's visible commit: claims lock from here on
}

-- One thing a member could do. `area` = snapshot cell indices it would cover (before the reach gate).
export type Option = {
	key: string, -- stable name of the plan ("block:2", "cover:7", ...): a new key = a change of plan
	kind: Kind,
	area: { number },
	cost: number?, -- in odds mass (time, stamina, out of position for the next touch); default 0
	untilT: number?, -- the claim expires here (default: never)
	confidence: number?, -- 0..1, carried for the readers (default 1)
}

export type Claim = {
	id: number,
	kind: Kind,
	key: string,
	area: { number }, -- the cells it took: reachable, and covered by nobody ahead of it when posted
	from: number, -- the member's frozen arrival (its place in the order)
	untilT: number,
	confidence: number,
	gain: number, -- marginal odds mass minus cost when posted
	human: boolean,
}

export type Member = {
	id: number,
	team: string,
	arrival: number, -- seconds to its spot / the ball; earlier bids first
	human: boolean?,
	options: { Option }?, -- a bot's candidate plans
	claim: Option?, -- a human's plan, read from visible state (position, stance, airborne block, dive)
}

export type CanCover = (member: Member, cell: Vector3, t: number, kind: Kind) -> boolean

type Message = { claim: Claim, postedAt: number, instant: boolean }

export type Yield = { id: number, by: number, t: number, key: string }

export type Board = {
	team: string,
	traj: number?,
	snapshot: Snapshot?,
	order: { number }?, -- member ids, frozen per attack
	from: { [number]: number },
	round: number, -- passes run on this trajectory
	log: { [number]: { Message } }, -- per member, oldest first
	yields: { Yield },
}

local EPS = 1e-9

function TeamIntent.new(team: string): Board
	return {
		team = team,
		traj = nil,
		snapshot = nil,
		order = nil,
		from = {},
		round = 0,
		log = {},
		yields = {},
	}
end

-- A snapshot from any table: only the visible fields are copied (cells: cell + p; contactAt; lockAt).
function TeamIntent.snapshot(fields: { [string]: any }): Snapshot
	local cells: { Cell } = {}
	for i, c in fields.cells or {} do
		cells[i] = { cell = c.cell, p = c.p }
	end
	return { cells = cells, contactAt = fields.contactAt, lockAt = fields.lockAt }
end

-- Start (or keep) the auction for trajectory `traj`. The same id again keeps the frozen snapshot and claims (the
-- lane odds would otherwise move with our own defenders); a new id clears the board and freezes `snap`.
function TeamIntent.beginAttack(board: Board, traj: number, snap: Snapshot)
	if board.traj == traj then
		return
	end
	board.traj = traj
	board.snapshot = TeamIntent.snapshot(snap :: any)
	board.order = nil
	board.from = {}
	board.round = 0
	board.log = {}
	board.yields = {}
end

-- T-097 part 2 slice 2c: lock the claims at `t` (the hitter's visible commit, seen after the snapshot was frozen). An
-- earlier lock stays; with no snapshot yet this does nothing.
function TeamIntent.lock(board: Board, t: number)
	local snap = board.snapshot
	if snap and (snap.lockAt == nil or t < (snap.lockAt :: number)) then
		snap.lockAt = t
	end
end

-- Whether the claims are locked at `t`.
function TeamIntent.locked(board: Board, t: number): boolean
	local snap = board.snapshot
	return snap ~= nil and snap.lockAt ~= nil and t >= (snap.lockAt :: number)
end

local function checkTeam(board: Board, team: string)
	if team ~= board.team then
		error(`TeamIntent: team {team} may not read or post on team {board.team}'s board`, 3)
	end
end

local function alive(c: Claim, t: number): boolean
	return t < c.untilT
end

-- The bot's own latest claim (no delay: it knows its plan).
local function own(board: Board, id: number): Claim?
	local log = board.log[id]
	return if log and #log > 0 then log[#log].claim else nil
end

-- `other`'s claim as a teammate sees it at time `t` (nil = none, or expired).
function TeamIntent.seen(board: Board, team: string, other: number, t: number): Claim?
	checkTeam(board, team)
	local log = board.log[other]
	if not log then
		return nil
	end
	local delay = Tune.get("Bot.CallDelay")
	for i = #log, 1, -1 do
		local m = log[i]
		if m.postedAt <= t + EPS and (m.instant or m.postedAt + delay <= t + EPS) then
			return if alive(m.claim, t) then m.claim else nil
		end
	end
	return nil
end

-- Exact 32-bit multiply mod 2^32 (R-099). A plain `a * b` of two 32-bit values is up to ~2^64 and a double keeps 53 bits, so
-- the low bits would be rounded away before the `%`. Splitting b into 16-bit halves keeps every product below 2^49.
local function mul32(a: number, b: number): number
	a = bit32.band(a, 0xFFFFFFFF)
	b = bit32.band(b, 0xFFFFFFFF)
	local bHi, bLo = bit32.rshift(b, 16), bit32.band(b, 0xFFFF)
	return ((a * bHi % 4294967296) * 65536 + a * bLo) % 4294967296
end

-- murmur3's fmix32 finaliser.
local function fmix32(h: number): number
	h = bit32.band(h, 0xFFFFFFFF)
	h = bit32.bxor(h, bit32.rshift(h, 16))
	h = mul32(h, 0x85EBCA6B)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = mul32(h, 0xC2B2AE35)
	return bit32.bxor(h, bit32.rshift(h, 16))
end

-- Seeded tie-break between equal arrivals (deterministic per seed): fmix32 over (seed, id), so no id is favoured across seeds.
-- Ids (a human's UserId can exceed 2^32) are reduced to 32 bits first.
local function tieHash(seed: number, id: number): number
	local s = (mul32(seed, 40503) + 12345) % 4294967296
	return fmix32(bit32.bxor(s, mul32(id, 2654435761)))
end

-- Exposed for the spec's known-vector rows (R-099).
TeamIntent.mul32 = mul32
TeamIntent.fmix32 = fmix32
TeamIntent.tieHash = tieHash

local function freezeOrder(board: Board, members: { Member }, seed: number)
	local list = table.clone(members)
	table.sort(list, function(a, b)
		local ha, hb = a.human == true, b.human == true
		if ha ~= hb then
			return ha -- humans first: their claims are facts the bots fill around
		end
		if math.abs(a.arrival - b.arrival) > EPS then
			return a.arrival < b.arrival
		end
		local ta, tb = tieHash(seed, a.id), tieHash(seed, b.id)
		if ta ~= tb then
			return ta < tb
		end
		return a.id < b.id
	end)
	local order: { number } = {}
	for i, m in list do
		order[i] = m.id
		board.from[m.id] = m.arrival
	end
	board.order = order
end

local function sameArea(a: { number }, b: { number }): boolean
	if #a ~= #b then
		return false
	end
	for i, v in a do
		if b[i] ~= v then
			return false
		end
	end
	return true
end

local function post(board: Board, id: number, claim: Claim, t: number, firstRound: boolean)
	local log = board.log[id]
	if not log then
		log = {}
		board.log[id] = log
	end
	local last = if #log > 0 then log[#log].claim else nil
	if last and last.key == claim.key and sameArea(last.area, claim.area) and last.untilT == claim.untilT then
		return -- nothing new to say
	end
	-- The same plan (key) re-posted (its area grew / shrank) is not a change of plan: seen at once.
	local instant = firstRound or claim.human or (last ~= nil and last.key == claim.key)
	table.insert(log, { claim = claim, postedAt = t, instant = instant })
end

-- Stop shares by the number of blocks on a cell (A-114): `s[k]` for k = 0, 1, 2 (index k + 1); k >= 3 reads s_2.
export type Shares = { number }

-- The share of a cell's mass that `k` blocks stop: s_0 = 0, s_1 = Bot.BlockStopShare, s_2 = Bot.BlockStopShare2
-- (clamped to [s_1, 1]: a second block never undoes the first), s_k = s_2 for k >= 3.
function TeamIntent.shares(): Shares
	local s1 = math.clamp(Tune.get("Bot.BlockStopShare"), 0, 1)
	local s2 = math.clamp(Tune.get("Bot.BlockStopShare2"), s1, 1)
	return { 0, s1, s2 }
end

function TeamIntent.stopShare(shares: Shares, k: number): number
	return shares[math.min(k, 2) + 1]
end

-- What the claims ahead hold on each cell (A-103 b / A-114): `dug` = a non-block claim took what was left; `blocked` =
-- how many blocks took their shares. `by` = the first claim ahead on the cell (whom a conflicting bot yields to).
type Taken = { dug: { [number]: boolean }, blocked: { [number]: number }, by: { [number]: number } }

local function noneTaken(): Taken
	return { dug = {}, blocked = {}, by = {} }
end

-- The mass an option of `kind` takes of cell `i` (odds mass `p`) after `taken` (0 = nothing left for it).
local function take(taken: Taken, i: number, p: number, kind: Kind, shares: Shares): number
	if taken.dug[i] then
		return 0
	end
	local k = taken.blocked[i] or 0
	local sk = TeamIntent.stopShare(shares, k)
	if kind == "block" then
		return p * (TeamIntent.stopShare(shares, k + 1) - sk)
	end
	return p * (1 - sk)
end

-- The take rule on its own (for the rows): `blocks` blocks and (`dug`) a non-block claim ahead on a cell of mass `p`.
function TeamIntent.takeOf(blocks: number, dug: boolean, p: number, kind: Kind, shares: Shares): number
	local t: Taken = noneTaken()
	if blocks > 0 then
		t.blocked[1] = blocks
	end
	if dug then
		t.dug[1] = true
	end
	return take(t, 1, p, kind, shares)
end

-- An option's cells after the reach gate that it can still take after `taken`; and the odds mass it takes.
local function marginal(
	snap: Snapshot,
	m: Member,
	o: Option,
	taken: Taken,
	shares: Shares,
	canCover: CanCover
): ({ number }, number)
	local cells: { number } = {}
	local mass = 0
	local seenCell: { [number]: boolean } = {}
	for _, i in o.area do
		local c = snap.cells[i]
		if c and not seenCell[i] then
			local got = take(taken, i, c.p, o.kind, shares)
			if got > EPS and canCover(m, c.cell, snap.contactAt, o.kind) then
				seenCell[i] = true
				table.insert(cells, i)
				mass += got
			end
		end
	end
	table.sort(cells)
	return cells, mass
end

local function makeClaim(m: Member, o: Option, area: { number }, gain: number, from: number): Claim
	return {
		id = m.id,
		kind = o.kind,
		key = o.key,
		area = area,
		from = from,
		untilT = o.untilT or math.huge,
		confidence = o.confidence or 1,
		gain = gain,
		human = m.human == true,
	}
end

local BASE: Option = { key = "base", kind = "base", area = {} }

-- One auction pass at time `t` for `team`'s `members` (bots and humans). Returns every member's own claim.
-- `seed` breaks arrival ties (default 0).
function TeamIntent.pass(
	board: Board,
	team: string,
	members: { Member },
	t: number,
	canCover: CanCover,
	seed: number?
): { [number]: Claim }
	checkTeam(board, team)
	for _, m in members do
		if m.team ~= board.team then
			error(`TeamIntent: member {m.id} of team {m.team} on team {board.team}'s board`, 2)
		end
	end
	local snap = board.snapshot
	if snap == nil then
		error("TeamIntent.pass before beginAttack", 2)
	end
	if snap.lockAt ~= nil and t >= snap.lockAt then
		return TeamIntent.claims(board)
	end
	local byId: { [number]: Member } = {}
	for _, m in members do
		byId[m.id] = m
	end
	if board.order == nil then
		freezeOrder(board, members, seed or 0)
	else
		-- A member who joins mid-attack bids last (the order stays frozen for everyone else).
		local order = board.order :: { number }
		local known: { [number]: boolean } = {}
		for _, id in order do
			known[id] = true
		end
		for _, m in members do
			if not known[m.id] then
				table.insert(order, m.id)
				board.from[m.id] = m.arrival
			end
		end
	end
	local firstRound = board.round == 0
	board.round += 1
	local switchGain = Tune.get("Bot.IntentSwitchGain")
	local shares = TeamIntent.shares()
	local ahead: { number } = {}
	for _, id in board.order :: { number } do
		local m = byId[id]
		if m then
			local from = board.from[id]
			if m.human then
				local o = m.claim or BASE
				local area, mass = marginal(snap, m, o, noneTaken(), shares, function()
					return true -- a human covers what it covers: not ours to gate
				end)
				post(board, id, makeClaim(m, o, area, mass - (o.cost or 0), from), t, firstRound)
			else
				local taken = noneTaken()
				for _, other in ahead do
					local c = TeamIntent.seen(board, team, other, t)
					if c then
						for _, i in c.area do
							if c.kind == "block" then
								taken.blocked[i] = (taken.blocked[i] or 0) + 1
							else
								taken.dug[i] = true
							end
							taken.by[i] = taken.by[i] or other
						end
					end
				end
				local cur = own(board, id)
				if cur and not alive(cur, t) then
					cur = nil
				end
				local yieldTo: number? = nil
				if cur then
					for _, i in cur.area do
						local c = snap.cells[i]
						if c and take(taken, i, c.p, cur.kind, shares) <= EPS then
							yieldTo = taken.by[i]
							break
						end
					end
				end
				local best: Option, bestArea: { number }, bestGain = BASE, {} :: { number }, 0
				local curOpt: Option?, curArea: { number }?, curGain = nil, nil, -math.huge
				local options: { Option } = m.options or {}
				for _, o in options do
					if o.untilT ~= nil and t >= o.untilT then
						continue -- a plan that has already run out
					end
					local area, mass = marginal(snap, m, o, taken, shares, canCover)
					local gain = mass - (o.cost or 0)
					if #area > 0 and gain > bestGain + EPS then
						best, bestArea, bestGain = o, area, gain
					end
					if cur and o.key == cur.key and #area > 0 then
						curOpt, curArea, curGain = o, area, gain
					end
				end
				local pick, pickArea, pickGain = best, bestArea, bestGain
				if cur and yieldTo == nil and curOpt and curArea and curGain > 0 then
					if bestGain < curGain + switchGain then
						pick, pickArea, pickGain = curOpt, curArea, curGain -- hysteresis: not worth the switch
					end
				end
				if yieldTo ~= nil then
					table.insert(board.yields, { id = id, by = yieldTo, t = t, key = (cur :: Claim).key })
				end
				post(board, id, makeClaim(m, pick, pickArea, pickGain, from), t, firstRound)
			end
			table.insert(ahead, id)
		end
	end
	return TeamIntent.claims(board)
end

-- Every member's own latest claim (what each one is doing; teammates may still see an older one).
function TeamIntent.claims(board: Board): { [number]: Claim }
	local out: { [number]: Claim } = {}
	for id in board.log do
		local c = own(board, id)
		if c then
			out[id] = c
		end
	end
	return out
end

-- The share of the snapshot's odds mass covered by the members' own claims at `t` (the T-097 coverage metric), and
-- the share of the covered mass claimed twice (overlap; 0 once the board has settled). A cell under k blocks alone
-- counts s_k of its mass (A-103 b / A-114, the takes `pass` uses); a block and one non-block claim on a cell is no
-- overlap (the digger behind the block). Overlap: two non-block claims, or a block that adds nothing (a third, or a
-- second when s_2 = s_1).
function TeamIntent.coverage(board: Board, t: number): (number, number)
	local snap = board.snapshot
	if snap == nil then
		return 0, 0
	end
	local shares = TeamIntent.shares()
	local secondAdds = TeamIntent.stopShare(shares, 2) > TeamIntent.stopShare(shares, 1) + EPS
	local digs: { [number]: number } = {}
	local blocks: { [number]: number } = {}
	for id in board.log do
		local c = own(board, id)
		if c and alive(c, t) then
			local count = if c.kind == "block" then blocks else digs
			for _, i in c.area do
				count[i] = (count[i] or 0) + 1
			end
		end
	end
	local total, cov, over = 0, 0, 0
	for i, c in snap.cells do
		total += c.p
		local nd, nb = digs[i] or 0, blocks[i] or 0
		local got = if nd >= 1 then c.p else c.p * TeamIntent.stopShare(shares, nb)
		cov += got
		if nd >= 2 or nb >= 3 or (nb == 2 and not secondAdds) then
			over += got
		end
	end
	if total <= 0 then
		return 0, 0
	end
	return cov / total, if cov > 0 then over / cov else 0
end

return TeamIntent
