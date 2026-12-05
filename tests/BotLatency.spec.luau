--!strict
-- R-044 / T-082: the bot virtual-latency queue (BotLatency) and the contested-touch order it gives.

local BotLatency = require("../src/shared/BotLatency")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local fs = require("@lune/fs")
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
	-- R-114: one frame's delivery pass. The server model judges touches with the real TouchService window
	-- (TouchMath.touchWindowReason) and, like BallService, an accepted touch starts a new ball at its clientTime,
	-- issued at the real clock when it's processed (Workspace:GetServerTimeNow moves on inside the frame).
	type M = { who: string, kind: string, t: number?, ball: number }
	local function server(t0: number, issuedAt: number)
		return {
			t0 = t0,
			issuedAt = issuedAt,
			landTime = 99,
			ball = 1,
			clock = 0,
			rejects = {},
			accepted = {},
			log = {},
		}
	end
	local function judge(srv, m: M): boolean
		table.insert(srv.log, m.who .. ":" .. m.kind)
		if m.t == nil then
			return false
		end
		local reason = TouchMath.touchWindowReason(m.t :: number, srv.t0, srv.landTime, srv.issuedAt)
		if reason then
			table.insert(srv.rejects, m.kind .. ":" .. reason)
			return false
		end
		table.insert(srv.accepted, m.who)
		srv.t0, srv.issuedAt, srv.ball = m.t :: number, srv.clock, srv.ball + 1
		return true
	end
	local function touchAt(m: M): number?
		return m.t
	end
	local function newPass(srv, drained: { { M } })
		return BotLatency.deliverPass(drained, touchAt, function(_, m)
			return judge(srv, m)
		end, function(m)
			return m.ball ~= srv.ball
		end)
	end

	-- The live case: a 0.1 s frame under load (gPrev 1.00, g 1.10) on a spike issued at 0.98. Bot 1 (earlier in the
	-- bodies list) finds its Receive at 1.07; bot 2 (its teammate at the net) its Block at 1.03. Both are due this frame
	-- (VirtualLatency 0), processed at real time 1.112.
	local function liveFrame(): { { M } }
		return {
			{
				{ who = "r", kind = "action", t = nil, ball = 1 },
				{ who = "r", kind = "Receive", t = 1.07, ball = 1 },
			},
			{ { who = "b", kind = "Block", t = 1.03, ball = 1 } },
		}
	end

	test(
		"R-114: the live frame: body order gave Receive:stale; the pass gives the earlier Block, 0 rejections",
		function()
			local old = server(0.95, 0.98)
			old.clock = 1.112
			for _, msgs in liveFrame() do -- the old deliver(): body by body, every message judged
				for _, m in msgs do
					judge(old, m)
				end
			end
			expect.equal(
				table.concat(old.rejects, ","),
				"Block:stale",
				"old order: the later Receive won, the Block was stale"
			)
			expect.equal(table.concat(old.accepted, ","), "r")

			-- And the reverse list order (the case run 46357628695 logged): the Block first, then the Receive is stale.
			local rev = server(0.95, 0.98)
			rev.clock = 1.112
			local f = liveFrame()
			for _, msgs in { f[2], f[1] } do
				for _, m in msgs do
					judge(rev, m)
				end
			end
			expect.equal(
				table.concat(rev.rejects, ","),
				"Receive:stale",
				"old order, other list order: Receive:stale"
			)

			for _, order in { { 1, 2 }, { 2, 1 } } do
				local srv = server(0.95, 0.98)
				srv.clock = 1.112
				local fr = liveFrame()
				local dropped = newPass(srv, { fr[order[1]], fr[order[2]] })
				expect.equal(#srv.rejects, 0, "no rejection in either list order")
				expect.equal(
					table.concat(srv.accepted, ","),
					"b",
					"the earliest clientTime (the Block at 1.03) wins"
				)
				expect.equal(#dropped, 1)
				expect.equal(
					dropped[1].msg.kind,
					"Receive",
					"the Receive on the blocked ball is dropped, not judged"
				)
			end
		end
	)

	test("R-114: each bot's own order is kept (messages before its touch first, after it last)", function()
		local srv = server(0, 0)
		srv.clock = 2
		newPass(srv, {
			{
				{ who = "a", kind = "stance", t = nil, ball = 1 },
				{ who = "a", kind = "Receive", t = 1.5, ball = 1 },
				{ who = "a", kind = "air", t = nil, ball = 1 },
			},
			{
				{ who = "b", kind = "stance", t = nil, ball = 1 },
				{ who = "b", kind = "Set", t = 1.2, ball = 1 },
			},
		})
		expect.equal(
			table.concat(srv.log, " "),
			"a:stance b:stance b:Set a:air",
			"a's Receive dropped, its air edge kept"
		)
	end)

	test(
		"R-114: ties go by body index; a rejected earlier touch doesn't cost the later one the ball",
		function()
			local srv = server(0, 0)
			srv.clock = 2
			newPass(srv, {
				{ { who = "x", kind = "Receive", t = 1.4, ball = 1 } },
				{ { who = "y", kind = "Receive", t = 1.4, ball = 1 } },
			})
			expect.equal(table.concat(srv.accepted, ","), "x", "equal clientTime: the lower body index")

			local srv2 = server(1.45, 1.45) -- x's touch is before this ball started: rejected for its own reason
			srv2.clock = 2
			local dropped = newPass(srv2, {
				{ { who = "y", kind = "Receive", t = 1.6, ball = 1 } },
				{ { who = "x", kind = "Receive", t = 1.4, ball = 1 } },
			})
			expect.equal(table.concat(srv2.rejects, ","), "Receive:stale", "x judged first and refused")
			expect.equal(table.concat(srv2.accepted, ","), "y", "y still judged and wins")
			expect.equal(#dropped, 0)
		end
	)

	test(
		"R-114: only touches aimed at the replaced ball are dropped; nothing is dropped before a touch is accepted",
		function()
			local srv = server(0, 0)
			srv.clock = 2
			srv.ball = 2 -- the bots' ball 2 is live
			local dropped = newPass(srv, {
				{ { who = "a", kind = "Receive", t = 1.1, ball = 2 } },
				{ { who = "b", kind = "Receive", t = 1.2, ball = 3 } }, -- aimed at the ball a's touch makes (ids match)
				{ { who = "c", kind = "Receive", t = 1.3, ball = 2 } },
			})
			expect.equal(
				table.concat(srv.log, " "),
				"a:Receive b:Receive",
				"b judged (its ball is live), c dropped"
			)
			expect.equal(#dropped, 1)
			expect.equal(dropped[1].body, 3)
			local none = BotLatency.deliverPass({ {}, {} }, touchAt, function()
				return true
			end, function()
				return true
			end)
			expect.equal(#none, 0, "empty lists")
		end
	)

	test(
		"R-114: BotService delivers through deliverPass and stamps each touch with its trajectory",
		function()
			local src = fs.readFile("src/server/Services/BotService.luau")
			local deliver = assert(src:match("\nlocal function deliver%(g: number%)(.-)\nend\n"), "deliver()")
			expect.truthy(deliver:find("BotLatency.deliverPass(", 1, true), "deliver() uses deliverPass")
			expect.equal(
				deliver:find("HandleRequest", 1, true),
				nil,
				"no direct judge in the pass (deliverOne does it)"
			)
			expect.truthy(deliver:find("msg.traj ~= live", 1, true), "drop test = aimed at a replaced ball")
			expect.truthy(
				src:find('{ kind = "touch", payload = requestFor(b, kind, te, traj), traj = traj }', 1, true),
				"detectAll's touch keeps its trajectory"
			)
			expect.truthy(
				src:find('{ kind = "technique", payload = payload, traj = traj }', 1, true),
				"the Stillpoint request too"
			)
			local one = assert(src:match("\nlocal function deliverOne%(.-\nend\n"), "deliverOne()")
			expect.truthy(one:find('return result == "ok"', 1, true), "an accepted touch replaced the ball")
			expect.truthy(one:find('return result == "accepted"', 1, true), "an accepted Stillpoint too")
		end
	)

	-- STANDBY mutation rows (Coder B, Dec 4): a 63-mutant sweep over src/shared/BotLatency.luau vs every spec that
	-- requires it (this one, BotLimits, BotStillpoint, ServerChurn) left 9 survivors; the rows below kill 4.
	-- Equivalent (noted, no row): deliverPass's `if not anyMsg` early return (perf only: an empty pass judges and
	-- drops nothing either way); `k = #msgs + 1` -> `#msgs` (any k >= #msgs leaves no tail); newActionKey's
	-- `bin = 0` -> `-1` (`set = false` forces the first change anyway); sameBin without `a ~= 0 or` (1 / a == 1 / b
	-- for any equal non-zero a, b); drain's `break` -> `continue` (due times only rise along the queue: queue raises
	-- each to lastDue and dropWhere keeps the order, so nothing after the first not-due item is due).
	local function recorder(log: { string }, accept: { [string]: boolean }?)
		return function(_: number, m: M): boolean
			table.insert(log, m.who .. ":" .. m.kind)
			return accept ~= nil and accept[m.kind] == true
		end
	end

	test("mutation: a new or cleared queue has no order floor (a due time below 0 stays)", function()
		local q = BotLatency.new()
		expect.near(BotLatency.queue(q, -1, 0.5, 1), -0.5, 1e-12, "new: due = decidedAt + latency")
		expect.equal(BotLatency.drain(q, -0.5)[1], 1)
		BotLatency.queue(q, 3, 0, 2)
		BotLatency.clear(q)
		expect.near(BotLatency.queue(q, -2, 0.1, 3), -1.9, 1e-12, "cleared: the old due time 3 is no floor")
	end)

	test(
		"mutation: a touch aimed at a dead ball is judged, not dropped, until a touch in the pass replaces it",
		function()
			local log = {}
			local dropped = BotLatency.deliverPass(
				{
					{ { who = "a", kind = "Receive", t = 1.1, ball = 1 } },
					{ { who = "b", kind = "Set", t = 1.2, ball = 1 } },
					{ { who = "c", kind = "Spike", t = 1.3, ball = 1 } },
				},
				touchAt,
				recorder(log, { Set = true }),
				function()
					return true -- every touch here is aimed at a ball that is no longer live
				end
			)
			expect.equal(
				table.concat(log, " "),
				"a:Receive b:Set",
				"a judged (nothing replaced yet), b replaces, c dropped"
			)
			expect.equal(#dropped, 1)
			expect.equal(dropped[1].body, 3)
		end
	)

	test("mutation: every message after a bot's touch is delivered once, in its own order", function()
		local log = {}
		BotLatency.deliverPass(
			{
				{
					{ who = "a", kind = "stance", t = nil, ball = 1 },
					{ who = "a", kind = "Receive", t = 1.0, ball = 1 },
					{ who = "a", kind = "air", t = nil, ball = 1 },
					{ who = "a", kind = "land", t = nil, ball = 1 },
				},
			},
			touchAt,
			recorder(log),
			function()
				return false
			end
		)
		expect.equal(table.concat(log, " "), "a:stance a:Receive a:air a:land")
	end)
end
