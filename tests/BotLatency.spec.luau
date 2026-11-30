--!strict
-- R-044 / T-082: the bot virtual-latency queue (BotLatency) and the contested-touch order it gives.

local BotLatency = require("../src/shared/BotLatency")
local Config = require("../src/shared/Config")
local expect = require("./expect")

-- Steps 60 Hz frames from `from` to `to`, draining `q`; returns { { payload, deliveredAt } } in delivery order.
local function run<T>(q: BotLatency.Queue<T>, from: number, to: number): { { payload: T, at: number } }
	local out = {}
	local t = from
	while t <= to + 1e-9 do
		for _, p in BotLatency.drain(q, t) do
			table.insert(out, { payload = p, at = t })
		end
		t += 1 / 60
	end
	return out
end

-- The first request to arrive wins the ball (TouchService's `stale` rule). Each side's request travels its own one-way
-- delay; the human's through the network, the bot's through BotLatency (or, without R-044, no queue at all).
local function contest(humanT: number, humanOneWay: number, botT: number, botLatency: number?): string
	local q = BotLatency.new()
	BotLatency.queue(q, humanT, humanOneWay, "human") -- the network, modelled by the same queue
	local botQ = BotLatency.new()
	if botLatency then
		BotLatency.queue(botQ, botT, botLatency, "bot")
	end
	local t = math.min(humanT, botT)
	while t < 5 do
		if not botLatency and t >= botT then
			return "bot" -- judged the instant it decides
		end
		for _, who in BotLatency.drain(botQ, t) do
			return who
		end
		for _, who in BotLatency.drain(q, t) do
			return who
		end
		t += 1 / 240
	end
	return "none"
end

-- R-057: BotService's frame order for a team-A bot with a ball task, decided at frame `decideFrame`, while the human's
-- bump stance (claiming that ball) is first seen at frame `stanceFrame`. Each 60 Hz frame: yieldToHuman (stance seen
-- -> the task is cleared and the queued touches dropped), then stepBody (the bot decides its touch at decideFrame if it
-- still holds the task; a stance message is queued with it), then deliver (drain). Returns "not sent" | "dropped" |
-- "delivered" for the touch, and whether the stance message (not a touch) was delivered.
local function yieldRun(decideFrame: number, stanceFrame: number, latency: number): (string, boolean)
	local q = BotLatency.new()
	local hasTask, sent, dropped, delivered, stanceOut = true, false, false, false, false
	for frame = 0, decideFrame + 30 do
		local t = frame / 60
		if frame >= stanceFrame and hasTask then
			hasTask = false
			if BotLatency.dropWhere(q, function(m: any): boolean
				return m.kind == "touch"
			end) > 0 then
				dropped = true
			end
		end
		if frame == decideFrame and hasTask then
			BotLatency.queue(q, t, latency, { kind = "action" } :: any)
			BotLatency.queue(q, t, latency, { kind = "touch" } :: any)
			sent = true
		end
		for _, m: any in BotLatency.drain(q, t) do
			if m.kind == "touch" then
				delivered = true
			else
				stanceOut = true
			end
		end
	end
	local touch = if not sent
		then "not sent"
		elseif delivered then "delivered"
		elseif dropped then "dropped"
		else "?"
	return touch, stanceOut
end

return function(test)
	test("R-057: dropWhere drops matching items only, keeps order and lastDue", function()
		local q = BotLatency.new()
		BotLatency.queue(q, 1.00, 0.06, "touch1")
		BotLatency.queue(q, 1.01, 0.06, "move")
		BotLatency.queue(q, 1.02, 0.06, "touch2")
		local lastDue = q.lastDue
		expect.equal(
			BotLatency.dropWhere(q, function(p: string): boolean
				return string.sub(p, 1, 5) == "touch"
			end),
			2
		)
		expect.equal(BotLatency.pending(q), 1)
		expect.equal(q.lastDue, lastDue)
		expect.equal(
			BotLatency.dropWhere(q, function(): boolean
				return false
			end),
			0
		)
		local out = BotLatency.drain(q, 2)
		expect.equal(#out, 1)
		expect.equal(out[1], "move")
	end)

	test(
		"R-057: a bot's touch vs the human's bump stance, -3 .. +3 frames around decide and delivery",
		function()
			local lat = Config.Bot.HumanLimitValues.VirtualLatency -- T-116: the on-file 0.06 s = 3.6 frames: decided at frame 60, drained at frame 64
			local D = 60
			local deliverFrame = D + math.ceil(lat * 60 - 1e-9)
			expect.equal(deliverFrame, 64)
			-- around the decision: a stance seen at or before the decide frame clears the task first (no touch at all);
			-- after it, the touch is still in flight and is dropped
			local rows: { { any } } = {
				{ D - 3, "not sent" },
				{ D - 2, "not sent" },
				{ D - 1, "not sent" },
				{ D, "not sent" }, -- yieldToHuman runs before stepBody in the same frame
				{ D + 1, "dropped" },
				{ D + 2, "dropped" },
				{ D + 3, "dropped" },
				-- around the delivery: dropped until the frame that delivers it (yield runs before deliver), then delivered
				{ deliverFrame - 3, "dropped" },
				{ deliverFrame - 1, "dropped" },
				{ deliverFrame, "dropped" },
				{ deliverFrame + 1, "delivered" },
				{ deliverFrame + 2, "delivered" },
				{ deliverFrame + 3, "delivered" },
			}
			for _, r in rows do
				local touch, stanceOut = yieldRun(D, r[1], lat)
				expect.equal(touch, r[2], `stance at frame {r[1]} (decide {D})`)
				if touch ~= "not sent" then
					expect.truthy(
						stanceOut,
						`stance at frame {r[1]}: the non-touch message is still delivered`
					)
				end
			end
		end
	)

	test(
		"T-116: default latency is 0 (limits off); the on-file value is 0.06 s one way (a 120 ms round trip)",
		function()
			expect.near(Config.Bot.VirtualLatency, 0, 1e-9)
			expect.near(Config.Bot.HumanLimitValues.VirtualLatency, 0.06, 1e-9)
		end
	)

	test("each item is delivered at decision + latency, never early", function()
		local q = BotLatency.new()
		local rows = {
			{ at = 1.00, lat = 0.06 },
			{ at = 1.01, lat = 0.06 },
			{ at = 1.30, lat = 0.06 },
			{ at = 1.31, lat = 0.00 },
		}
		for i, r in rows do
			BotLatency.queue(q, r.at, r.lat, i)
		end
		local got = run(q, 0.9, 2)
		expect.equal(#got, 4)
		for i, g in got do
			expect.equal(g.payload, i, "in order")
			local due =
				math.max(rows[i].at + rows[i].lat, if i > 1 then rows[i - 1].at + rows[i - 1].lat else 0)
			expect.truthy(g.at >= due - 1e-9, `item {i} at {g.at} before due {due}`)
			expect.truthy(g.at < due + 1 / 60 + 1e-9, `item {i} at {g.at} more than a frame after {due}`)
		end
		expect.equal(BotLatency.pending(q), 0)
	end)

	test("a lowered latency never reorders: the later decision waits for the earlier one", function()
		local q = BotLatency.new()
		local d1 = BotLatency.queue(q, 1.0, 0.2, "a")
		local d2 = BotLatency.queue(q, 1.05, 0.0, "b")
		expect.near(d1, 1.2, 1e-9)
		expect.near(d2, 1.2, 1e-9, "raised to the previous due time")
		expect.equal(#BotLatency.drain(q, 1.19), 0)
		local out = BotLatency.drain(q, 1.2)
		expect.equal(out[1], "a")
		expect.equal(out[2], "b")
	end)

	test("drain keeps later items queued; clear drops them", function()
		local q = BotLatency.new()
		for i = 1, 5 do
			BotLatency.queue(q, i, 0.5, i)
		end
		local out = BotLatency.drain(q, 3.6)
		expect.equal(#out, 3)
		expect.equal(BotLatency.pending(q), 2)
		expect.equal(BotLatency.drain(q, 4.5)[1], 4)
		BotLatency.clear(q)
		expect.equal(BotLatency.pending(q), 0)
		expect.near(BotLatency.queue(q, 0, 0.1, 9), 0.1, 1e-9, "clear resets the order floor")
	end)

	test("negative latency is clamped to 0", function()
		local q = BotLatency.new()
		expect.near(BotLatency.queue(q, 2, -1, 1), 2, 1e-9)
	end)

	test("contest: a human with 0.12 s RTT touching 0.05 s before a bot", function()
		local humanT, botT = 1.00, 1.05
		expect.equal(contest(humanT, 0.06, botT, nil), "bot", "without R-044 the zero-latency bot wins")
		expect.equal(
			contest(humanT, 0.06, botT, Config.Bot.HumanLimitValues.VirtualLatency),
			"human",
			"with R-044 the earlier touch wins"
		)
		-- Equal ping: arrival order = touch order both ways.
		expect.equal(contest(1.05, 0.06, 1.00, Config.Bot.HumanLimitValues.VirtualLatency), "bot")
	end)
end
