--!strict
-- T-139 suspects 6 / 7 (server per-frame churn, behaviour-neutral):
--   6. BotService.deliver / deliverReal check BotLatency.due first: a frame with nothing due builds no drain tables,
--      closures or sort; a bot with nothing due gets the frozen BotLatency.NONE. deliverPass returns at once on empty input.
--   7. BotService.sendAction's change detection compares fields (BotLatency.actionChanged), not a key string per frame.
-- Every row compares the new path against the old one over recorded / seeded sequences: same deliveries, same order,
-- same sends.

local BotLatency = require("../src/shared/BotLatency")
local fs = require("@lune/fs")
local expect = require("./expect")

-- Seeded LCG with Random's two methods (Lune has no Random).
type Rng = { NextNumber: (Rng) -> number, NextInteger: (Rng, number, number) -> number, s: number }
local function newRng(seed: number): Rng
	local r = { s = seed * 7919 + 1 } :: any
	function r.NextNumber(self: Rng): number
		self.s = (self.s * 1103515245 + 12345) % 2147483648
		return self.s / 2147483648
	end
	function r.NextInteger(self: Rng, lo: number, hi: number): number
		return lo + math.floor(self:NextNumber() * (hi - lo + 1))
	end
	return r
end

type Msg = { body: number, id: number, touchT: number? }

local function touchAt(m: Msg): number?
	return m.touchT
end

-- One seeded multi-bot run: bots queue messages (some touches) with changing latency; every 60 Hz frame is delivered
-- through deliverPass either the old way (drain every queue) or the new way (due-gated). Returns the delivery log.
local function runPass(seed: number, gated: boolean, frames: number): string
	local rng = newRng(seed)
	local queues: { BotLatency.Queue<Msg> } = {}
	for i = 1, 4 do
		queues[i] = BotLatency.new()
	end
	local log: { string } = {}
	local id = 0
	for f = 0, frames do
		local g = f / 60
		for i = 1, 4 do
			if rng:NextNumber() < 0.15 then
				id += 1
				local touch = rng:NextNumber() < 0.4
				-- latency from a few fixed values, incl. 0 (due on the decision frame) and a lowered one (order rule)
				local lat = ({ 0, 1 / 60, 0.05, 0.1, 0.0833 })[rng:NextInteger(1, 5)]
				local decided = g - rng:NextInteger(0, 2) / 60
				BotLatency.queue(
					queues[i],
					decided,
					lat,
					{ body = i, id = id, touchT = if touch then decided else nil }
				)
			end
		end
		local drained: { { Msg } } = {}
		if gated then
			local anyDue = false
			for _, q in queues do
				if BotLatency.due(q, g) then
					anyDue = true
					break
				end
			end
			if not anyDue then
				continue
			end
			for i, q in queues do
				drained[i] = if BotLatency.due(q, g) then BotLatency.drain(q, g) else BotLatency.NONE
			end
		else
			for i, q in queues do
				drained[i] = BotLatency.drain(q, g)
			end
		end
		local dropped = BotLatency.deliverPass(drained, touchAt, function(i: number, m: Msg): boolean
			table.insert(log, `{f}:{i}:{m.id}`)
			return m.touchT ~= nil and m.id % 2 == 1 -- an odd-id touch replaces the ball
		end, function(m: Msg): boolean
			return m.id % 3 == 0 -- every third touch was aimed at the ball being replaced
		end)
		for _, d in dropped do
			table.insert(log, `{f}:drop:{d.body}:{d.msg.id}`)
		end
	end
	for i, q in queues do
		table.insert(log, `left{i}:{BotLatency.pending(q)}`)
	end
	return table.concat(log, " ")
end

-- The old sendAction decision, verbatim (string key, "" before the first send).
local function oldDecide(
	last: { key: string },
	sprinting: boolean,
	stance: boolean,
	blocking: boolean,
	pose: string,
	charge: number,
	extra: boolean
): boolean
	local key = `{sprinting}|{stance}|{blocking}|{pose}|{math.floor(charge * 10)}`
	if key == last.key and not extra then
		return false
	end
	last.key = key
	return true
end

local function newDecide(
	last: BotLatency.ActionKey,
	sprinting: boolean,
	stance: boolean,
	blocking: boolean,
	pose: string,
	charge: number,
	extra: boolean
): boolean
	-- same expression as BotService.sendAction
	if not BotLatency.actionChanged(last, sprinting, stance, blocking, pose, charge) and not extra then
		return false
	end
	return true
end

local function strip(src: string): string
	return (string.gsub(string.gsub(src, "%-%-[^\n]*", ""), "%s+", " "))
end

return function(test)
	test("T-139 s6: due(q, now) is true exactly when drain(q, now) would return something", function()
		local rng = newRng(139)
		local q: BotLatency.Queue<number> = BotLatency.new()
		local shadow: BotLatency.Queue<number> = BotLatency.new()
		local checked, dueCount = 0, 0
		for f = 0, 1200 do
			local t = f / 60
			if rng:NextNumber() < 0.3 then
				local lat = rng:NextInteger(0, 8) / 60
				BotLatency.queue(q, t, lat, f)
				BotLatency.queue(shadow, t, lat, f)
			end
			-- probe exactly at frame times and between them (due == now is due: drain uses `due > now` to stop)
			for _, probe in { t, t + 1 / 120 } do
				local due = BotLatency.due(q, probe)
				local copy: BotLatency.Queue<number> =
					{ items = table.clone(shadow.items), lastDue = shadow.lastDue }
				expect.equal(due, #BotLatency.drain(copy, probe) > 0, `frame {f} probe {probe}`)
				checked += 1
				if due then
					dueCount += 1
				end
			end
			BotLatency.drain(q, t)
			BotLatency.drain(shadow, t)
		end
		expect.truthy(
			dueCount > 100 and dueCount < checked - 100,
			`both outcomes covered ({dueCount} / {checked})`
		)
		local empty: BotLatency.Queue<number> = BotLatency.new()
		expect.equal(BotLatency.due(empty, math.huge), false, "empty queue never due")
		BotLatency.queue(empty, 1, 0.1, 1)
		expect.equal(BotLatency.due(empty, 1.1), true, "due at exactly decidedAt + latency")
		expect.equal(BotLatency.due(empty, 1.1 - 1e-9), false, "not a hair before")
	end)

	test(
		"T-139 s6: gated delivery = old delivery (same messages, frames, order, drops) over 8 seeds",
		function()
			local drops = 0
			for seed = 1, 8 do
				local old = runPass(seed, false, 1800)
				local new = runPass(seed, true, 1800)
				expect.equal(new, old, `seed {seed}`)
				expect.truthy(#old > 2000, `seed {seed} delivered enough ({#old} chars)`)
				for _ in string.gmatch(old, ":drop:") do
					drops += 1
				end
			end
			expect.truthy(drops > 10, `contested drops covered ({drops})`)
		end
	)

	test("T-139 s6: deliverPass on empty input calls nothing; NONE is frozen and empty", function()
		local calls = 0
		local function count(): any
			calls += 1
			return true
		end
		local out = BotLatency.deliverPass({ BotLatency.NONE, {}, BotLatency.NONE }, count, count, count)
		expect.equal(#out, 0)
		expect.equal(calls, 0, "no callback on an empty pass")
		expect.equal(#BotLatency.NONE, 0)
		expect.truthy(
			table.isfrozen(BotLatency.NONE),
			"frozen: a write would throw, not leak into the next frame"
		)
		local fine = BotLatency.deliverPass({ BotLatency.NONE, { 7 } }, function()
			return nil
		end, function(i: number, m: number): boolean
			calls += 1
			expect.equal(i, 2)
			expect.equal(m, 7)
			return false
		end, count)
		expect.equal(#fine, 0)
		expect.equal(calls, 1, "a NONE next to a real drain is read only")
	end)

	test(
		"T-139 s7: actionChanged = the old key-string decision over seeded sequences, incl. -0 / NaN / extra",
		function()
			local poses = { "None", "Dive", "Block", "SpikeCharge", "JumpCharge", "Stance", "SetReady" }
			local charges = { 0, -0, 0.05, 0.099999, 0.1, 0.15, 0.5, 0.95, 1, 0 / 0 }
			local sends = 0
			for seed = 1, 20 do
				local rng = newRng(seed)
				local oldLast = { key = "" }
				local newLast = BotLatency.newActionKey()
				local s = { false, false, false, "None", 0 :: number }
				for f = 1, 600 do
					-- a state that mostly holds (as in play), changing one field at a time
					local r = rng:NextNumber()
					if r < 0.05 then
						s[1] = not s[1]
					elseif r < 0.1 then
						s[2] = not s[2]
					elseif r < 0.15 then
						s[3] = not s[3]
					elseif r < 0.2 then
						s[4] = poses[rng:NextInteger(1, #poses)]
					elseif r < 0.35 then
						s[5] = if rng:NextNumber() < 0.5
							then charges[rng:NextInteger(1, #charges)]
							else rng:NextNumber()
					end
					local extra = rng:NextNumber() < 0.03
					local a = oldDecide(
						oldLast,
						s[1] :: boolean,
						s[2] :: boolean,
						s[3] :: boolean,
						s[4] :: string,
						s[5] :: number,
						extra
					)
					local b = newDecide(
						newLast,
						s[1] :: boolean,
						s[2] :: boolean,
						s[3] :: boolean,
						s[4] :: string,
						s[5] :: number,
						extra
					)
					expect.equal(b, a, `seed {seed} frame {f}`)
					if a then
						sends += 1
					end
				end
			end
			expect.truthy(sends > 1000 and sends < 20 * 600 - 1000, `both outcomes covered ({sends})`)
			-- the edges, one by one
			local blank = BotLatency.newActionKey()
			expect.equal(
				BotLatency.actionChanged(blank, false, false, false, "", 0),
				true,
				'first call sends even when it equals the blank record (old: "" never equals a key)'
			)
			local k = BotLatency.newActionKey()
			expect.equal(
				BotLatency.actionChanged(k, false, false, false, "None", 0),
				true,
				"first call always sends"
			)
			expect.equal(BotLatency.actionChanged(k, false, false, false, "None", 0.09), false, "same tenth")
			expect.equal(BotLatency.actionChanged(k, false, false, false, "None", 0.1), true, "next tenth")
			expect.equal(
				BotLatency.actionChanged(k, false, false, false, "None", -0),
				true,
				'"-0" ~= "1" (and ~= "0")'
			)
			expect.equal(
				BotLatency.actionChanged(k, false, false, false, "None", 0),
				true,
				'"0" ~= "-0" as before'
			)
			expect.equal(BotLatency.actionChanged(k, false, false, false, "None", 0 / 0), true, "to NaN")
			expect.equal(
				BotLatency.actionChanged(k, false, false, false, "None", 0 / 0),
				false,
				'"nan" == "nan" as before'
			)
		end
	)

	test("T-139 s6 / s7: BotService wiring (source)", function()
		local src = fs.readFile("src/server/Services/BotService.luau")
		local deliver =
			strip(assert(src:match("\nlocal function deliver%(g: number%)(.-)\nend\n"), "deliver()"))
		local early = string.find(deliver, "if not anyDue then return end", 1, true)
		local build = string.find(deliver, "local drained", 1, true)
		expect.truthy(
			early ~= nil and build ~= nil and early < build,
			"returns before any drain table when none due"
		)
		expect.truthy(
			string.find(
				deliver,
				"if BotLatency.due(b.out, g) then BotLatency.drain(b.out, g) else BotLatency.NONE",
				1,
				true
			),
			"not-due bots get NONE"
		)
		local real = strip(assert(src:match("\nlocal function deliverReal%(%)(.-)\nend\n"), "deliverReal()"))
		local skip = string.find(real, "if not BotLatency.due(b.realOut, real) then continue end", 1, true)
		local drain = string.find(real, "BotLatency.drain(b.realOut, real)", 1, true)
		expect.truthy(
			skip ~= nil and drain ~= nil and skip < drain,
			"deliverReal skips a bot with nothing due"
		)
		local send = strip(assert(src:match("\nlocal function sendAction%(.-\nend\n"), "sendAction()"))
		expect.equal(string.find(send, "|", 1, true), nil, "no key string")
		expect.truthy(
			string.find(
				send,
				"if not BotLatency.actionChanged(b.lastAction, sprinting, b.stance, blocking, pose, poseCharge) and not extra then return end",
				1,
				true
			),
			"field compare, always records (called before `and not extra`)"
		)
	end)
end
