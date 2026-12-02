--!strict
-- R-183: no live-tuning request is lost. shared/TuneSync (the client's queue) against server/TuneAnswer (TuneService's
-- rule) over a simulated network: latency with jitter, the server's fixed 20 / s window, answers on the same remote.
--   * 30 requests in 1 s -> every one applied within 2 s, the server ends with exactly the last values; the server
--     refused some for rate on the way (so the re-send path is what saved them).
--   * the old client (no queue, no re-send: send at once, ignore answers) loses values in the same burst (the bug
--     R-183 reports, reproduced offline).
--   * reset after mode switches + drags: Reset mode resets exactly the changed paths plus the in-flight ones, the drag
--     queue loses those paths, and the server ends at defaults.
--   * merge / order / supersede rules, TuneAnswer's answers (applied / clamped / refused for each reason), pendingOf.
-- Mutations (run by hand, R-183 STATUS-A): no re-queue on a rate refusal, ClientRate over ServerRate, Reset mode from
-- isChanged only.

local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local BallPhysicsEditorModel = require("../src/shared/BallPhysicsEditorModel")
local Config = require("../src/shared/Config")
local Tune = require("../src/shared/Tune")
local TuneAnswer = require("../src/server/TuneAnswer")
local TuneList = require("../src/shared/TuneList")
local TuneSync = require("../src/shared/TuneSync")
local expect = require("./expect")

local C = Config.TuneSync
local DT = 1 / 60

-- `n` listed paths outside every pair, each with a value inside its range that differs from the default.
local function freePaths(n: number): { { path: string, value: number } }
	local paired: { [string]: boolean } = {}
	for _, p in TuneList.Pairs do
		paired[p.low] = true
		paired[p.high] = true
	end
	local out = {}
	for _, e in TuneList.Entries do
		if not paired[e.path] then
			local d = Tune.default(e.path) :: number
			local v = math.clamp(d + e.step, e.min, e.max)
			if v == d then
				v = math.clamp(d - e.step, e.min, e.max)
			end
			if v ~= d then
				table.insert(out, { path = e.path, value = v })
				if #out == n then
					break
				end
			end
		end
	end
	assert(#out == n, "not enough free paths")
	return out
end

-- A deterministic one-way latency: 50 ms + up to 100 ms jitter.
local function latencyFn(seed: number): () -> number
	local x = seed
	return function()
		x = (x * 1103515245 + 12345) % 2147483648
		return 0.05 + 0.1 * (x / 2147483648)
	end
end

type Msg = { at: number, payload: any }

-- The network + server. `client(now, send)` runs each frame; answers go to `onAck(ack, now)`.
type Sim = {
	run: (seconds: number, frame: (now: number, send: (any) -> ()) -> (), onAck: (any, number) -> ()) -> (),
	refusedRate: number,
	applied: number,
}

local function newSim(seed: number): Sim
	local lat = latencyFn(seed)
	local windows = {}
	local sim = { refusedRate = 0, applied = 0 } :: any
	function sim.run(seconds: number, frame, onAck)
		local up: { Msg } = {}
		local down: { Msg } = {}
		local now = 0
		local function send(p: any)
			table.insert(up, { at = now + lat(), payload = p })
		end
		while now <= seconds do
			frame(now, send)
			-- deliver client -> server in arrival order (reliable + ordered: a message never overtakes an earlier one)
			local last = -math.huge
			for _, m in up do
				m.at = math.max(m.at, last)
				last = m.at
			end
			while #up > 0 and up[1].at <= now do
				local m = table.remove(up, 1) :: Msg
				local ok, first = TuneAnswer.allowRate(windows, "owner", m.at, C.ServerRate)
				local ack = TuneAnswer.handle(m.payload, {
					name = "Owner",
					isOwner = true,
					canEdit = true,
					rateOk = ok,
					firstRateRefusal = first,
					limit = C.ServerRate,
					tune = Tune :: any,
				})
				if ack then
					if ack.result == "refused" and ack.reason == "rate" then
						sim.refusedRate += 1
					elseif ack.result ~= "refused" then
						sim.applied += 1
					end
					table.insert(down, { at = m.at + lat(), payload = ack })
				end
			end
			local lastDown = -math.huge
			for _, m in down do
				m.at = math.max(m.at, lastDown)
				lastDown = m.at
			end
			while #down > 0 and down[1].at <= now do
				local m = table.remove(down, 1) :: Msg
				onAck(m.payload, now)
			end
			now += DT
		end
	end
	return sim :: Sim
end

-- Puts `reqs` evenly over the first second (frame by frame), then pumps until `seconds`. Returns the time the last
-- request was answered (nil: never) and the state.
local function burst(reqs: { any }, seconds: number, seed: number): (number?, TuneSync.State, Sim)
	local s = TuneSync.new()
	local sim = newSim(seed)
	local nextReq = 1
	local doneAt: number? = nil
	sim.run(seconds, function(now, send)
		while nextReq <= #reqs and now >= (nextReq - 1) / #reqs do
			TuneSync.put(s, reqs[nextReq])
			nextReq += 1
		end
		TuneSync.pump(s, now, send)
		if nextReq > #reqs and not TuneSync.busy(s) and doneAt == nil then
			doneAt = now
		end
	end, function(ack, now)
		TuneSync.ack(s, ack, now)
	end)
	return doneAt, s, sim
end

return function(test)
	test("R-183: config — the client stays under the server's window, retry / timeout sane", function()
		expect.truthy(C.ClientRate >= 1 and C.ClientRate < C.ServerRate, "ClientRate < ServerRate")
		expect.truthy(C.RetryDelay > 0 and C.RetryDelay < 1, "RetryDelay")
		expect.truthy(C.AckTimeout >= 1, "AckTimeout")
	end)

	test("R-183: 30 requests in 1 s -> all applied within 2 s, none lost", function()
		for seed = 1, 8 do
			Tune.resetAll()
			local paths = freePaths(30)
			local reqs = {}
			for _, p in paths do
				table.insert(reqs, { path = p.path, value = p.value })
			end
			local doneAt, s, sim = burst(reqs, 4, seed)
			expect.truthy(
				doneAt ~= nil and doneAt <= 2,
				`seed {seed}: everything answered by 2 s (got {doneAt})`
			)
			for _, p in paths do
				expect.equal(Tune.get(p.path), p.value, `seed {seed}: {p.path} has its last value`)
			end
			expect.equal(s.lastRefusal, nil, `seed {seed}: no refusal other than rate`)
			expect.truthy(sim.applied >= 30, `seed {seed}: applied {sim.applied}`)
		end
		Tune.resetAll()
	end)

	test(
		"R-183: a server window already used by a drag -> rate refusals happen and every one is re-sent",
		function()
			Tune.resetAll()
			local s = TuneSync.new()
			local sim = newSim(3)
			local paths = freePaths(24)
			sim.run(4, function(now, send)
				if now == 0 then
					-- the old flush path: 18 drag values sent straight to the server outside TuneSync, then 24 resets/values
					for i = 1, 18 do
						send({ path = paths[i].path, value = paths[i].value })
					end
					for _, p in paths do
						TuneSync.put(s, { path = p.path, value = p.value })
					end
				end
				TuneSync.pump(s, now, send)
			end, function(ack, now)
				TuneSync.ack(s, ack, now)
			end)
			expect.truthy(sim.refusedRate > 0, `the server refused for rate ({sim.refusedRate})`)
			expect.truthy(s.retries > 0, "re-sent")
			expect.truthy(not TuneSync.busy(s), "all answered")
			for _, p in paths do
				expect.equal(Tune.get(p.path), p.value, p.path)
			end
			Tune.resetAll()
		end
	)

	test("R-183: the old client (send at once, ignore the answers) loses values in the same burst", function()
		Tune.resetAll()
		local paths = freePaths(30)
		local sim = newSim(1)
		local sent = 0
		sim.run(3, function(now, send)
			while sent < #paths and now >= sent / (#paths * 2) do -- 30 in half a second
				sent += 1
				send({ path = paths[sent].path, value = paths[sent].value, seq = sent })
			end
		end, function() end)
		local lost = 0
		for _, p in paths do
			if Tune.get(p.path) ~= p.value then
				lost += 1
			end
		end
		expect.truthy(lost > 0 and sim.refusedRate == lost, `lost {lost}, refused {sim.refusedRate}`)
		Tune.resetAll()
	end)

	test(
		"R-183: put merges per path in first-seen order; a reset replaces a value; reset all clears the queue",
		function()
			local s = TuneSync.new()
			TuneSync.put(s, { path = "a", value = 1 })
			TuneSync.put(s, { path = "b", value = 2 })
			TuneSync.put(s, { path = "a", value = 3 })
			expect.equal(#s.queue, 2)
			expect.equal(s.queue[1].req.path, "a")
			expect.equal(s.queue[1].req.value, 3)
			TuneSync.put(s, { reset = "b" })
			expect.equal(#s.queue, 2)
			expect.equal(s.queue[2].req.reset, "b")
			expect.equal(s.queue[2].req.value, nil)
			expect.equal(select(1, TuneSync.pendingOf(s, "b")), "reset")
			local kind, v = TuneSync.pendingOf(s, "a")
			expect.equal(kind, "value")
			expect.equal(v, 3)
			TuneSync.put(s, { reset = "all" })
			expect.equal(#s.queue, 1)
			expect.equal(select(1, TuneSync.pendingOf(s, "zzz")), "reset")
			TuneSync.put(s, { path = "a", value = 9 })
			expect.equal(select(2, TuneSync.pendingOf(s, "a")), 9, "a value after reset all wins")
		end
	)

	test(
		"R-183: pump paces at ClientRate / 1 s, seqs count up; answers clear in-flight; pendingOf follows",
		function()
			local s = TuneSync.new()
			for i = 1, C.ClientRate + 5 do
				TuneSync.put(s, { path = `p{i}`, value = i })
			end
			local got = {}
			local function send(p)
				table.insert(got, p)
			end
			expect.equal(TuneSync.pump(s, 0, send), C.ClientRate)
			expect.equal(TuneSync.pump(s, 0.5, send), 0, "window full")
			expect.near(TuneSync.nextPumpIn(s, 0.5) :: number, 0.5, 1e-9)
			expect.equal(TuneSync.pump(s, 1, send), 5)
			expect.equal(TuneSync.nextPumpIn(s, 1), nil, "queue empty")
			for i, p in got do
				expect.equal(p.seq, i)
			end
			expect.equal(select(2, TuneSync.pendingOf(s, "p1")), 1, "in flight reads its value")
			TuneSync.ack(s, { seq = 1, result = "applied", path = "p1", value = 1 }, 1)
			expect.equal(TuneSync.pendingOf(s, "p1"), nil, "answered: read the echo")
			TuneSync.ack(s, { seq = 1, result = "applied" }, 1) -- a duplicate: ignored
			TuneSync.ack(s, "junk", 1)
			TuneSync.ack(s, { seq = "x" }, 1)
			expect.truthy(TuneSync.busy(s))
		end
	)

	test(
		"R-183: a rate refusal re-queues at its old place and holds RetryDelay; a newer request supersedes it",
		function()
			local s = TuneSync.new()
			TuneSync.put(s, { path = "a", value = 1 })
			TuneSync.put(s, { path = "b", value = 2 })
			TuneSync.put(s, { path = "c", value = 3 })
			local got = {}
			TuneSync.pump(s, 0, function(p)
				table.insert(got, p)
			end)
			TuneSync.put(s, { path = "d", value = 4 })
			TuneSync.put(s, { path = "b", value = 20 }) -- newer b queued
			TuneSync.ack(s, { seq = 1, result = "refused", reason = "rate" }, 0.1) -- a
			TuneSync.ack(s, { seq = 2, result = "refused", reason = "rate" }, 0.1) -- b: superseded by the queued 20
			expect.equal(s.queue[1].req.path, "a", "a back at the front")
			expect.equal(#s.queue, 3, "a, d, b=20")
			expect.equal(s.queue[3].req.value, 20)
			expect.equal(TuneSync.pump(s, 0.2, function() end), 0, "holding RetryDelay")
			expect.truthy(TuneSync.pump(s, 0.1 + C.RetryDelay, function() end) > 0, "sends after the hold")
			-- an in-flight newer request also supersedes: c (seq 3) refused while a newer c is already in flight
			local s2 = TuneSync.new()
			TuneSync.put(s2, { path = "c", value = 1 })
			TuneSync.pump(s2, 0, function() end)
			TuneSync.put(s2, { path = "c", value = 2 })
			TuneSync.pump(s2, 0, function() end)
			TuneSync.ack(s2, { seq = 1, result = "refused", reason = "rate" }, 0.05)
			expect.equal(#s2.queue, 0, "the old c is not re-sent after the newer one")
			expect.equal(select(2, TuneSync.pendingOf(s2, "c")), 2)
			-- other refusals: dropped, kept for the readout
			local s3 = TuneSync.new()
			TuneSync.put(s3, { path = "q", value = 1 })
			TuneSync.pump(s3, 0, function() end)
			TuneSync.ack(s3, { seq = 1, result = "refused", reason = "range" }, 0.1)
			expect.equal(s3.lastRefusal, "q: range")
			expect.truthy(not TuneSync.busy(s3))
			expect.equal(BallPhysicsEditorModel.syncNote(false, s3.lastRefusal), "\nrefused: q: range")
			expect.equal(BallPhysicsEditorModel.syncNote(true, nil), "\nsyncing...")
			expect.equal(BallPhysicsEditorModel.syncNote(false, nil), "")
		end
	)

	test("R-183: no answer within AckTimeout -> re-sent", function()
		local s = TuneSync.new()
		TuneSync.put(s, { path = "a", value = 1 })
		local n = 0
		local function send()
			n += 1
		end
		TuneSync.pump(s, 0, send)
		TuneSync.pump(s, C.AckTimeout - 0.01, send)
		expect.equal(n, 1)
		TuneSync.pump(s, C.AckTimeout, send)
		expect.equal(n, 2, "re-sent after the timeout")
		TuneSync.ack(s, { seq = 1, result = "applied" }, C.AckTimeout + 0.1) -- the late first answer: ignored
		expect.truthy(TuneSync.busy(s), "seq 2 still open")
		TuneSync.ack(s, { seq = 2, result = "applied" }, C.AckTimeout + 0.1)
		expect.truthy(not TuneSync.busy(s))
	end)

	test(
		"R-183: TuneAnswer — every request answered: applied / clamped / refused (owner, disabled, rate, payload, range)",
		function()
			Tune.resetAll()
			local function ctx(over: { [string]: any }?): any
				local c: any = {
					name = "O",
					isOwner = true,
					canEdit = true,
					rateOk = true,
					firstRateRefusal = false,
					limit = 20,
					tune = Tune,
				}
				for k, v in over or {} do
					c[k] = v
				end
				return c
			end
			local e = freePaths(1)[1]
			local entry: any = nil
			for _, en in TuneList.Entries do
				if en.path == e.path then
					entry = en
				end
			end
			local ack = TuneAnswer.handle({ path = e.path, value = e.value, seq = 1 }, ctx()) :: any
			expect.equal(ack.result, "applied")
			expect.equal(ack.seq, 1)
			expect.equal(ack.value, e.value)
			ack = TuneAnswer.handle({ path = e.path, value = entry.max * 10, seq = 2 }, ctx()) :: any
			expect.equal(ack.result, "clamped")
			expect.equal(ack.value, entry.max)
			ack = TuneAnswer.handle({ reset = e.path, seq = 3 }, ctx()) :: any
			expect.equal(ack.result, "applied")
			expect.equal(Tune.get(e.path), Tune.default(e.path))
			local cases = {
				{
					ctx = { isOwner = false },
					payload = { path = e.path, value = 1, seq = 4 },
					reason = "owner",
				},
				{
					ctx = { canEdit = false },
					payload = { path = e.path, value = 1, seq = 4 },
					reason = "disabled",
				},
				{
					ctx = { rateOk = false },
					payload = { path = e.path, value = 1, seq = 4 },
					reason = "rate",
				},
				{ ctx = {}, payload = { path = "Stamina.Max", value = 1, seq = 4 }, reason = "range" },
				{ ctx = {}, payload = { path = e.path, value = 0 / 0, seq = 4 }, reason = "range" },
				{ ctx = {}, payload = { path = e.path, value = math.huge, seq = 4 }, reason = "range" },
				{ ctx = {}, payload = { path = e.path, value = "1", seq = 4 }, reason = "range" },
				{ ctx = {}, payload = { reset = "nope", seq = 4 }, reason = "range" },
				{ ctx = {}, payload = { reset = 5, seq = 4 }, reason = "range" },
			}
			for i, row in cases do
				local a = TuneAnswer.handle(row.payload, ctx(row.ctx)) :: any
				expect.equal(a.result, "refused", `row {i}`)
				expect.equal(a.reason, row.reason, `row {i}`)
				expect.equal(a.seq, 4, `row {i}`)
			end
			expect.equal(Tune.get(e.path), Tune.default(e.path), "no refused request changed anything")
			-- no / bad seq: still decided the same way, just no answer to send
			for _, bad in { nil :: any, 0, -1, 1.5, 0 / 0, "1", 2 ^ 40 } do
				local a = TuneAnswer.handle({ path = e.path, value = e.value, seq = bad }, ctx())
				expect.equal(a, nil, `seq {tostring(bad)}: no answer`)
			end
			expect.equal(Tune.get(e.path), e.value, "applied without a seq")
			local a, line = TuneAnswer.handle("junk", ctx())
			expect.equal(a, nil)
			expect.truthy(line ~= nil, "a refusal is logged")
			-- rate log only for the first refusal of a window
			local _, l1 = TuneAnswer.handle({ seq = 1 }, ctx({ rateOk = false, firstRateRefusal = true }))
			local _, l2 = TuneAnswer.handle({ seq = 1 }, ctx({ rateOk = false, firstRateRefusal = false }))
			expect.truthy(l1 ~= nil and l2 == nil)
			Tune.resetAll()
		end
	)

	test(
		"R-183: allowRate — fixed 1 s window from the first request; first refusal flagged once",
		function()
			local w = {}
			for i = 1, 20 do
				local ok = TuneAnswer.allowRate(w, "p", 0.01 * i, 20)
				expect.truthy(ok, `#{i}`)
			end
			local ok, first = TuneAnswer.allowRate(w, "p", 0.5, 20)
			expect.truthy(not ok and first)
			ok, first = TuneAnswer.allowRate(w, "p", 0.6, 20)
			expect.truthy(not ok and not first)
			ok = TuneAnswer.allowRate(w, "p", 1.01, 20)
			expect.truthy(ok, "new window")
			expect.truthy((TuneAnswer.allowRate(w, "q", 0.6, 20)), "per player")
		end
	)

	test(
		"R-183: Reset mode after mode switches + drags resets exactly the changed + in-flight paths",
		function()
			Tune.resetAll()
			-- Spike changed on the server (echo), Set: one value still in flight, Receive: one in the drag queue
			local spike = BallPhysicsEdit.resetPaths("Spike")
			local set = BallPhysicsEdit.resetPaths("Set")
			local s = TuneSync.new()
			local echoChanged: { [string]: boolean } = { [spike[1]] = true }
			TuneSync.put(s, { path = set[1], value = 1 })
			TuneSync.pump(s, 0, function() end)
			local pending = { { path = spike[2], value = 1 }, { path = set[2], value = 1 } }
			local function inFlight(p: string): boolean
				for _, r in pending do
					if r.path == p then
						return true
					end
				end
				return TuneSync.pendingOf(s, p) ~= nil
			end
			local function isChanged(p: string): boolean
				return echoChanged[p] == true
			end
			-- the human switches to Set, then back to Spike, resets Spike
			local reqs = BallPhysicsEditorModel.resetRequests(spike, isChanged, inFlight)
			expect.equal(#reqs, 2, "Spike: the echoed change + the queued drag value")
			expect.equal(reqs[1].reset, spike[1])
			expect.equal(reqs[2].reset, spike[2])
			local left = BallPhysicsEditorModel.dropPaths(pending, spike)
			expect.equal(#left, 1, "the Set drag value stays queued")
			expect.equal(left[1].path, set[2])
			-- Set's reset: the in-flight value (the echo doesn't show it yet) and its queued drag value
			pending = left
			reqs = BallPhysicsEditorModel.resetRequests(set, isChanged, inFlight)
			expect.equal(#reqs, 2)
			expect.equal(#BallPhysicsEditorModel.resetRequests(set, function()
				return false
			end, function()
				return false
			end), 0, "nothing changed -> no request")
			-- end to end: drags then reset in the same second through the simulated server -> every path at its default
			local sim = newSim(5)
			local s2 = TuneSync.new()
			local recv = BallPhysicsEdit.resetPaths("Receive")
			sim.run(3, function(now, send)
				if now == 0 then
					for _, p in recv do
						local e: any = nil
						for _, en in TuneList.Entries do
							if en.path == p then
								e = en
							end
						end
						local d = Tune.default(p) :: number
						TuneSync.put(s2, { path = p, value = math.clamp(d + e.step, e.min, e.max) })
					end
					TuneSync.pump(s2, now, send)
					for _, r in
						BallPhysicsEditorModel.resetRequests(recv, function(p)
							return Tune.get(p) ~= Tune.default(p)
						end, function(p)
							return TuneSync.pendingOf(s2, p) ~= nil
						end)
					do
						TuneSync.put(s2, r)
					end
				end
				TuneSync.pump(s2, now, send)
			end, function(ack, now)
				TuneSync.ack(s2, ack, now)
			end)
			expect.truthy(not TuneSync.busy(s2), "all answered")
			for _, p in recv do
				expect.equal(Tune.get(p), Tune.default(p), `{p} back at its default`)
			end
			Tune.resetAll()
		end
	)
end
