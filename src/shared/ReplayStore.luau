--!strict
-- T-086 spec 3: ReplayStore — the pure core of ReplayService (no Instance / `game` access, so Lune tests drive it with
-- fake players). It holds:
--   * the stored rounds: the last `maxRounds`, total ≤ `maxBytes`, oldest evicted first; a round that is being sent
--     is never evicted until its transfer ends (eviction runs again then);
--   * rig-template reference counts: a template is freed when no stored round uses it (`add` / `pump` / `cancel`
--     return the freed names; the service destroys them unless the live round still uses them);
--   * ReplayFetch transfers: one in flight per player, chunks in byte order (= frame order, so a client can start
--     playing once enough is buffered), paced at `sendBytesPerSecond` (a byte budget that refills over time; the
--     first chunk goes at once);
--   * the per-player request limiter shared by ReplayList / ReplayFetch / ReplayState (a token bucket of
--     `requestsPerSecond` tokens refilled at `requestsPerSecond` per second);
--   * the payload validators for those remotes.
-- Keys are opaque (`any`): the service uses the Player, tests use strings.

local ReplayTrack = require("./ReplayTrack")

local ReplayStore = {}

ReplayStore.ATTRIBUTE = "NetInReplay" -- on the Player while their replay menu is open (TouchService / ServeService)

export type Limits = {
	maxRounds: number,
	maxBytes: number,
	chunkBytes: number,
	sendBytesPerSecond: number,
	requestsPerSecond: number,
}

export type Round = {
	roundId: number,
	header: ReplayTrack.Header,
	data: buffer,
	bytes: number,
	templates: { string },
	sending: number, -- transfers in flight for this round
}

export type Send = { key: any, roundId: number, index: number, count: number, data: buffer }

type Transfer = { round: Round, chunks: { ReplayTrack.Chunk }, next: number, credit: number }
type Bucket = { tokens: number, at: number }

export type Store = {
	limits: Limits,
	rounds: { Round }, -- oldest first
	totalBytes: number,
	refs: { [string]: number },
	transfers: { [any]: Transfer },
	buckets: { [any]: Bucket },
	add: (
		self: Store,
		header: ReplayTrack.Header,
		data: buffer,
		templates: { string }
	) -> ({ number }, { string }),
	get: (self: Store, roundId: number) -> Round?,
	list: (self: Store) -> { ReplayTrack.Header },
	allow: (self: Store, key: any, now: number) -> boolean,
	fetch: (self: Store, key: any, roundId: number) -> string?,
	pump: (self: Store, dt: number) -> ({ Send }, { number }, { string }),
	cancel: (self: Store, key: any) -> ({ number }, { string }),
	forget: (self: Store, key: any) -> ({ number }, { string }),
	busy: (self: Store, key: any) -> boolean,
	usesTemplate: (self: Store, name: string) -> boolean,
}

-- Payload validators ------------------------------------------------------------------------------------------------

local function isRoundId(v: unknown): boolean
	return type(v) == "number" and v == v and v >= 0 and v <= 4294967295 and v == math.floor(v :: number)
end

-- ReplayFetch {roundId}: the round id, or nil (ignored). Whether it exists is the store's call (`fetch`).
function ReplayStore.validFetch(payload: unknown): number?
	if type(payload) ~= "table" then
		return nil
	end
	local id = (payload :: { [any]: unknown }).roundId
	return if isRoundId(id) then id :: number else nil
end

-- ReplayState {open}: the boolean, or nil (ignored).
function ReplayStore.validState(payload: unknown): boolean?
	if type(payload) ~= "table" then
		return nil
	end
	local open = (payload :: { [any]: unknown }).open
	return if type(open) == "boolean" then open else nil
end

-- BotService's serve hold: true while every player (at least one) has the replay menu open (`flags[i]` = player i's
-- NetInReplay). The rally in play runs on; only the next serve waits.
function ReplayStore.holdServe(flags: { boolean }): boolean
	if #flags == 0 then
		return false
	end
	for _, f in flags do
		if not f then
			return false
		end
	end
	return true
end

-- Store ------------------------------------------------------------------------------------------------------------

local function release(self: Store, round: Round, freed: { string })
	for _, name in round.templates do
		local n = (self.refs[name] or 0) - 1
		if n <= 0 then
			self.refs[name] = nil
			table.insert(freed, name)
		else
			self.refs[name] = n
		end
	end
end

-- Evicts the oldest rounds that are not being sent until both caps hold. The newest round is never evicted (it was
-- just stored), so with a round pinned by a transfer the store can sit over a cap until that transfer ends.
local function evict(self: Store): ({ number }, { string })
	local evicted: { number } = {}
	local freed: { string } = {}
	local i = 1
	while
		(#self.rounds > self.limits.maxRounds or self.totalBytes > self.limits.maxBytes)
		and i <= #self.rounds - 1
	do
		local r = self.rounds[i]
		if r.sending > 0 then
			i += 1
		else
			table.remove(self.rounds, i)
			self.totalBytes -= r.bytes
			table.insert(evicted, r.roundId)
			release(self, r, freed)
		end
	end
	return evicted, freed
end

local function endTransfer(self: Store, key: any): ({ number }, { string })
	local t = self.transfers[key]
	if not t then
		return {}, {}
	end
	self.transfers[key] = nil
	t.round.sending -= 1
	return evict(self)
end

function ReplayStore.new(limits: Limits): Store
	assert(limits.chunkBytes >= 1 and limits.sendBytesPerSecond > 0, "ReplayStore.new: limits")
	local s = {
		limits = limits,
		rounds = {},
		totalBytes = 0,
		refs = {},
		transfers = {},
		buckets = {},
	} :: any

	-- Stores a finished round; returns (evicted round ids, freed template names). A round id already stored is
	-- replaced (its old copy is released first).
	function s.add(
		self: Store,
		header: ReplayTrack.Header,
		data: buffer,
		templates: { string }
	): ({ number }, { string })
		local freedBefore: { string } = {}
		for i, r in self.rounds do
			if r.roundId == header.roundId and r.sending == 0 then
				table.remove(self.rounds, i)
				self.totalBytes -= r.bytes
				release(self, r, freedBefore)
				break
			end
		end
		local unique: { string } = {}
		for _, name in templates do
			if not table.find(unique, name) then
				table.insert(unique, name)
			end
		end
		for _, name in unique do
			self.refs[name] = (self.refs[name] or 0) + 1
		end
		local round: Round = {
			roundId = header.roundId,
			header = header,
			data = data,
			bytes = buffer.len(data),
			templates = unique,
			sending = 0,
		}
		table.insert(self.rounds, round)
		self.totalBytes += round.bytes
		local evicted, freed = evict(self)
		for _, name in freedBefore do
			if not self.refs[name] then
				table.insert(freed, name)
			end
		end
		return evicted, freed
	end

	function s.get(self: Store, roundId: number): Round?
		for _, r in self.rounds do
			if r.roundId == roundId then
				return r
			end
		end
		return nil
	end

	-- Headers of every stored round, oldest first (what ReplayList sends).
	function s.list(self: Store): { ReplayTrack.Header }
		local out: { ReplayTrack.Header } = {}
		for _, r in self.rounds do
			table.insert(out, r.header)
		end
		return out
	end

	-- One request from `key` at real time `now`: false = over the rate, ignore it.
	function s.allow(self: Store, key: any, now: number): boolean
		local rate = self.limits.requestsPerSecond
		local b = self.buckets[key]
		if not b then
			b = { tokens = rate, at = now }
			self.buckets[key] = b
		end
		local elapsed = now - b.at
		if elapsed ~= elapsed or elapsed < 0 then
			elapsed = 0
		end
		b.tokens = math.min(rate, b.tokens + elapsed * rate)
		b.at = now
		if b.tokens >= 1 then
			b.tokens -= 1
			return true
		end
		return false
	end

	-- Starts sending round `roundId` to `key`. Returns nil (started) or the refusal: "unknown" | "busy".
	function s.fetch(self: Store, key: any, roundId: number): string?
		if self.transfers[key] then
			return "busy"
		end
		local r = self:get(roundId)
		if not r then
			return "unknown"
		end
		r.sending += 1
		self.transfers[key] = {
			round = r,
			chunks = ReplayTrack.split(r.data, self.limits.chunkBytes),
			next = 1,
			credit = self.limits.chunkBytes, -- the first chunk goes at once
		}
		return nil
	end

	-- Advances every transfer by `dt` real seconds. Returns (chunks to send now, evicted ids, freed templates).
	function s.pump(self: Store, dt: number): ({ Send }, { number }, { string })
		local out: { Send } = {}
		local finished: { any } = {}
		local step = if dt == dt and dt > 0 then dt else 0
		for key, t in self.transfers do
			-- (credit is capped at two chunks, so a long hitch never bursts the whole round at once, but one frame's
			-- overshoot isn't lost either: the average rate stays sendBytesPerSecond)
			t.credit = math.min(2 * self.limits.chunkBytes, t.credit + step * self.limits.sendBytesPerSecond)
			while t.next <= #t.chunks do
				local c = t.chunks[t.next]
				local size = buffer.len(c.data)
				if t.credit < size then
					break
				end
				t.credit -= size
				t.next += 1
				table.insert(out, {
					key = key,
					roundId = t.round.roundId,
					index = c.index,
					count = c.count,
					data = c.data,
				})
			end
			if t.next > #t.chunks then
				table.insert(finished, key)
			end
		end
		local evicted: { number } = {}
		local freed: { string } = {}
		for _, key in finished do
			local e, f = endTransfer(self, key)
			table.move(e, 1, #e, #evicted + 1, evicted)
			table.move(f, 1, #f, #freed + 1, freed)
		end
		return out, evicted, freed
	end

	-- Stops `key`'s transfer (closed the menu / left). Returns (evicted ids, freed templates).
	function s.cancel(self: Store, key: any): ({ number }, { string })
		return endTransfer(self, key)
	end

	-- `key` left: cancel its transfer and drop its limiter.
	function s.forget(self: Store, key: any): ({ number }, { string })
		self.buckets[key] = nil
		return endTransfer(self, key)
	end

	function s.busy(self: Store, key: any): boolean
		return self.transfers[key] ~= nil
	end

	function s.usesTemplate(self: Store, name: string): boolean
		return self.refs[name] ~= nil
	end

	return s :: Store
end

return ReplayStore
