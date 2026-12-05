--!strict
-- T-125: coder-loop iteration metrics (tests/IterLog): claude JSON parse, LOOP_RESULT from `.result`, the jsonl
-- record with missing fields, and the per lane per day report.

local IterLog = require("./IterLog")
local expect = require("./expect")

local OK_JSON = '{"type":"result","subtype":"success","is_error":false,"duration_ms":125000,"duration_api_ms":90000,'
	.. '"num_turns":42,"result":"Done T-125.\\n\\nLOOP_RESULT: WORKED","session_id":"x","total_cost_usd":1.25,'
	.. '"usage":{"input_tokens":100,"cache_creation_input_tokens":2000,"cache_read_input_tokens":300000,"output_tokens":5000}}'

local MAX_TURNS_JSON =
	'{"type":"result","subtype":"error_max_turns","is_error":true,"duration_ms":600000,"num_turns":251}'

return function(test)
	test("parseOutput: plain JSON, JSON after stderr lines, a --verbose array, raw text = nil", function()
		local p = IterLog.parseOutput(OK_JSON)
		expect.truthy(p, "plain")
		expect.equal((p :: any).num_turns, 42)
		local mixed = "warning: something on stderr\n" .. OK_JSON .. "\n"
		expect.equal((IterLog.parseOutput(mixed) :: any).num_turns, 42, "stderr before")
		local arr = '[{"type":"system","subtype":"init"},' .. OK_JSON .. "]"
		expect.equal((IterLog.parseOutput(arr) :: any).num_turns, 42, "array: last result element")
		local bom = "\u{FEFF}" .. OK_JSON
		expect.equal((IterLog.parseOutput(bom) :: any).num_turns, 42, "UTF-8 BOM (PowerShell 5)")
		expect.equal(
			IterLog.resultText(bom, IterLog.parseOutput(bom)),
			"Done T-125.\n\nLOOP_RESULT: WORKED",
			"BOM"
		)
		expect.equal(IterLog.parseOutput("I did it.\nLOOP_RESULT: IDLE"), nil, "text mode output")
		expect.equal(IterLog.parseOutput(""), nil, "empty")
		expect.equal(IterLog.parseOutput(nil), nil, "nil")
		expect.equal(IterLog.parseOutput('{"type":"result", broken'), nil, "truncated JSON")
		expect.equal(IterLog.parseOutput('{"foo":1}'), nil, "JSON that isn't a claude result")
	end)

	test(
		"resultText + loopResult: from .result, raw fallback, error subtype keeps the 'max turns' check alive",
		function()
			local p = IterLog.parseOutput(OK_JSON)
			local t = IterLog.resultText(OK_JSON, p)
			expect.equal(t, "Done T-125.\n\nLOOP_RESULT: WORKED")
			expect.equal(IterLog.loopResult(t), "WORKED")
			local raw = "x\nLOOP_RESULT: IDLE\nmore\nLOOP_RESULT: STOP\n"
			expect.equal(IterLog.resultText(raw, nil), raw, "raw passes through")
			expect.equal(IterLog.loopResult(raw), "STOP", "the last one wins (same as the old regex)")
			expect.equal(IterLog.loopResult("Usage limit reached"), "", "none")
			local mt = IterLog.resultText(MAX_TURNS_JSON, IterLog.parseOutput(MAX_TURNS_JSON))
			expect.equal(mt, "(claude: error_max_turns)")
			expect.truthy(string.find(mt, "max[ _]turns"), "the loops match max[ _]turns")
			expect.equal(IterLog.loopResult(mt), "")
			-- a result whose text only mentions the token mid-sentence still parses the token like before
			expect.equal(IterLog.loopResult("LOOP_RESULT: worked"), "", "lower case is not a result")
		end
	)

	test(
		"record: every field from claude JSON; missing fields left out; wall time when claude gives none",
		function()
			local r = IterLog.record({
				lane = "A",
				start = 1000,
				finish = 1130,
				headBefore = "abc1234",
				headAfter = "def5678",
				output = OK_JSON,
			})
			expect.equal(r.lane, "A")
			expect.equal(r.duration_ms, 125000, "claude's duration wins")
			expect.equal(r.wall_ms, 130000)
			expect.equal(r.num_turns, 42)
			expect.equal(r.cache_read_tokens, 300000)
			expect.equal(r.cache_creation_tokens, 2000)
			expect.equal(r.output_tokens, 5000)
			expect.equal(r.cost_usd, 1.25)
			expect.equal(r.loop_result, "WORKED")
			expect.equal(r.json, true)
			expect.equal(r.head_before, "abc1234")
			expect.equal(r.head_after, "def5678")
			expect.equal(r.subtype, "success")
			expect.equal(r.is_error, false)

			local raw =
				IterLog.record({ lane = "B", start = 10, finish = 70, output = "Usage limit reached" })
			expect.equal(raw.duration_ms, 60000, "wall time")
			expect.equal(raw.num_turns, nil)
			expect.equal(raw.cost_usd, nil)
			expect.equal(raw.loop_result, "NONE")
			expect.equal(raw.json, false)
			expect.equal(raw.head_before, nil, "missing head")

			local weird = IterLog.record({
				lane = "C",
				output = '{"type":"result","num_turns":"many","usage":"none","duration_ms":null,"result":"LOOP_RESULT: IDLE"}',
			})
			expect.equal(weird.num_turns, nil, "a non-number is left out")
			expect.equal(weird.duration_ms, nil, "no claude duration and no wall time")
			expect.equal(weird.loop_result, "IDLE")
			-- the record round-trips through one jsonl line
			local back = IterLog.parseLines(IterLog.encode(r) .. "\n")
			expect.equal(#back, 1)
			expect.equal(back[1].num_turns, 42)
			expect.equal(string.find(IterLog.encode(r), "\n"), nil, "one line")
		end
	)

	test(
		"summarize: per lane per PST day, medians, WORKED / IDLE / other, cost; broken lines skipped",
		function()
			local day1 = 1764460800 + 20 * 3600 -- 2025-11-30 20:00 UTC = 12:00 PST
			local lines = table.concat({
				IterLog.encode({
					lane = "A",
					start = day1,
					duration_ms = 60000,
					num_turns = 10,
					loop_result = "WORKED",
					cost_usd = 1,
				}),
				IterLog.encode({
					lane = "A",
					start = day1 + 60,
					duration_ms = 180000,
					num_turns = 30,
					loop_result = "WORKED",
					cost_usd = 2,
				}),
				IterLog.encode({
					lane = "A",
					start = day1 + 120,
					duration_ms = 600000,
					num_turns = 20,
					loop_result = "IDLE",
				}),
				"{half a line",
				"",
				IterLog.encode({ lane = "B", start = day1, duration_ms = 120000, loop_result = "NONE" }),
				-- 2025-12-01 07:00 UTC = 2025-11-30 23:00 PST: same PST day, next UTC day
				IterLog.encode({
					lane = "B",
					start = day1 + 11 * 3600,
					duration_ms = 240000,
					loop_result = "WORKED",
				}),
				-- 2025-12-01 09:00 UTC = 01:00 PST: the next PST day
				IterLog.encode({
					lane = "B",
					start = day1 + 13 * 3600,
					duration_ms = 60000,
					loop_result = "IDLE",
				}),
			}, "\n")
			local recs = IterLog.parseLines(lines)
			expect.equal(#recs, 6, "broken + blank lines skipped")
			local rows = IterLog.summarize(recs)
			expect.equal(#rows, 3)
			expect.equal(rows[1].day, "2025-11-30")
			expect.equal(rows[1].lane, "A")
			expect.equal(rows[1].iterations, 3)
			expect.near(rows[1].medianMin :: number, 3)
			expect.equal(rows[1].medianTurns, 20)
			expect.equal(rows[1].worked, 2)
			expect.equal(rows[1].idle, 1)
			expect.equal(rows[1].costUsd, 3)
			expect.equal(rows[2].lane, "B")
			expect.equal(rows[2].day, "2025-11-30")
			expect.equal(rows[2].iterations, 2)
			expect.near(rows[2].medianMin :: number, 3, 1e-9, "even count: mean of the middle two")
			expect.equal(rows[2].medianTurns, nil, "no turns logged")
			expect.equal(rows[2].other, 1)
			expect.equal(rows[2].costUsd, nil)
			expect.equal(rows[3].day, "2025-12-01")
			local utc = IterLog.summarize(recs, 0)
			expect.equal(#utc, 3)
			expect.equal(utc[2].iterations, 1, "UTC days move B's 23:00 PST iteration to the next day")
			expect.equal(utc[3].iterations, 2)

			local text = IterLog.formatReport(rows)
			expect.truthy(
				string.find(text, "| 2025-11-30 | A | 3 | 3.0 | 20 | 2 | 1 | 0 | 3.00 |", 1, true),
				text
			)
			expect.truthy(
				string.find(text, "| 2025-11-30 | B | 2 | 3.0 | - | 1 | 0 | 1 | - |", 1, true),
				text
			)
			expect.truthy(string.find(IterLog.formatReport({}), "no iterations", 1, true))
		end
	)

	test(
		"T-174 U0: window keeps [since, until) and drops a duplicate record; laneTotals sums tokens, share, per unit, IDLE, errors",
		function()
			local t0 = 1764460800
			local function rec(
				lane: string,
				start: number,
				result: string,
				i: number?,
				o: number?,
				cr: number?,
				cw: number?,
				err: boolean?
			)
				return {
					lane = lane,
					start = start,
					head_before = `h{start}`,
					loop_result = result,
					input_tokens = i,
					output_tokens = o,
					cache_read_tokens = cr,
					cache_creation_tokens = cw,
					is_error = err,
					cost_usd = if i then 1 else nil,
				}
			end
			local recs = {
				rec("A", t0 - 1, "WORKED", 1, 1, 1, 1), -- before the window
				rec("A", t0, "WORKED", 10, 100, 800, 90), -- 1000 tokens, on the lower bound: kept
				rec("A", t0, "WORKED", 10, 100, 800, 90), -- the same iteration from a second logs/ folder
				rec("A", t0 + 10, "IDLE", 5, 15, 170, 10), -- 200 tokens
				rec("A", t0 + 20, "NONE", nil, nil, nil, nil, true), -- usage-limit error, no usage
				rec("B", t0 + 30, "WORKED", 1, 2, 3, 4), -- 10 tokens
				rec("B", t0 + 100, "WORKED", 1, 1, 1, 1), -- on the upper bound: dropped
			}
			local w = IterLog.window(recs, t0, t0 + 100)
			expect.equal(#w, 4, "lower bound kept, upper bound and duplicate dropped")
			expect.equal(#IterLog.window(recs, nil, nil), 6, "open bounds keep all but the duplicate")
			local rows = IterLog.laneTotals(w)
			expect.equal(#rows, 2)
			local a, b = rows[1], rows[2]
			expect.equal(a.lane, "A")
			expect.equal(a.iterations, 3)
			expect.equal(a.worked, 1)
			expect.equal(a.idle, 1)
			expect.equal(a.other, 1)
			expect.equal(a.errors, 1)
			expect.equal(a.withUsage, 2)
			expect.equal(a.input, 15)
			expect.equal(a.output, 115)
			expect.equal(a.cacheRead, 970)
			expect.equal(a.cacheWrite, 100)
			expect.equal(a.total, 1200)
			expect.near(a.cacheReadShare :: number, 970 / 1200)
			expect.equal(a.perWorked, 1200, "every token (IDLE included) over the WORKED count")
			expect.equal(a.idleTokens, 200)
			expect.equal(a.costUsd, 2)
			expect.equal(b.total, 10)
			expect.equal(b.perWorked, 10)
			expect.equal(b.costUsd, 1)
			local u = IterLog.laneTotals(w, { A = 4 })
			expect.equal(u[1].perWorked, 300, "--units overrides the divisor")
			expect.equal(u[2].perWorked, 10, "other lanes keep WORKED")
			local none = IterLog.laneTotals({ rec("C", t0, "IDLE", 1, 1, 1, 1) })
			expect.equal(none[1].perWorked, nil, "no unit: no per-unit figure")
			local noUsage = IterLog.laneTotals({ rec("C", t0, "WORKED") })
			expect.equal(
				noUsage[1].perWorked,
				nil,
				"no usage logged (pre-JSON loop): no per-unit figure, not 0"
			)
			local text = IterLog.formatLaneTotals(rows)
			expect.truthy(
				string.find(
					text,
					"| A | 3 | 1 | 1 | 1 | 1 | 15 | 115 | 970 | 100 | 0.00 | 80.8 % | 0.00 | 0.00 | 2.00 |",
					1,
					true
				),
				text
			)
			expect.truthy(string.find(IterLog.formatLaneTotals({}), "no iterations", 1, true))
		end
	)
end
