--!strict
-- T-114 part 2 (b): tests/engine/LeanPlan, the tries / geometry / verdict of engine scenario "leanblock".

local BallSim = require("../src/shared/BallSim")
local BotDriver = require("../src/shared/BotDriver")
local MatchLog = require("../src/shared/MatchLog")
local TouchMath = require("../src/shared/TouchMath")
local LeanPlan = require("./engine/LeanPlan")
local expect = require("./expect")

local function tr(kind: string, who: number, extra: { [string]: any }?): any
	local e: { [string]: any } = { ev = "touch", kind = kind, who = who, accepted = true }
	for k, v in extra or {} do
		e[k] = v
	end
	return e
end

local H, B = -2, -1

return function(test)
	test(
		"tries: the R-087 table in order, n each; expected = the lean points at the ball (or the sanity row)",
		function()
			local t = LeanPlan.tries(2)
			expect.equal(#t, 18)
			expect.equal(t[1].name, t[2].name)
			expect.equal(t[1].lag, 0)
			expect.equal(t[1].expect, true)
			local lags: { [number]: boolean } = {}
			for i = 3, #t do
				local r = t[i]
				lags[r.lag] = true
				expect.equal(math.abs(r.z), LeanPlan.BAND_Z, r.name)
				expect.equal(r.expect, r.side ~= 0 and math.sign(r.side) == math.sign(r.z), r.name)
			end
			expect.truthy(lags[0.1] and lags[0.2], "lag 0.1 and 0.2 rows")
			expect.throws(function()
				LeanPlan.tries(0)
			end)
		end
	)

	test(
		"setup: Serve-feel apex = contact; both take-offs after the launch, the hitter 0.5 s and the blocker 0.3 s early",
		function()
			local g, k = BallSim.feelFor("Serve")
			local s = LeanPlan.setup(LeanPlan.tries(1)[2], 3, function(vy: number): number
				return BallSim.apexDuration(vy, g, k)
			end)
			expect.near(s.contactAfter, BallSim.apexDuration(47.9, g, k), 1e-12)
			expect.truthy(
				s.hitterJumpAfter >= 0 and s.blockerJumpAfter > s.hitterJumpAfter,
				"both scheduled after the launch"
			)
			expect.near(s.contactAfter - s.hitterJumpAfter, 0.5, 1e-12)
			expect.near(s.contactAfter - s.blockerJumpAfter, 0.3, 1e-12)
			expect.vecNear(s.hitterAt, Vector3.new(16, 3, 4.4), 1e-9)
			expect.vecNear(s.blockerAt, Vector3.new(-1.6, 3, 0), 1e-9)
			expect.vecNear(s.ballFrom, Vector3.new(14.5, 3.5, 4.4), 1e-9)
			expect.vecNear(s.aimAt, Vector3.new(-30, 0.75, 4.4), 1e-9)
			expect.vecNear(s.blockerFacing, Vector3.xAxis, 0)
		end
	)

	test(
		"band: |z| 4.4 is outside the upright box and inside the box leaned toward it (ball radius counted)",
		function()
			-- on the reach line 2 above the root in front of the blocker (BlockLean.spec's reach row); the leaned box rolls
			-- toward the blocker's right (+Z for +X). T-127: was the box centre's height, root + 3.2 under the old box;
			-- the 6.8-tall box is centred at root + 0.2, where a roll about the root widens the box either way (a
			-- wrong-side lean beat upright there), so the side only matters above the root: at z 4.4 the toward-lean
			-- covers the line from about 1 to 2.75 above the root, and 2 sits inside it.
			local root = Vector3.new(LeanPlan.BLOCKER.x, 7, LeanPlan.BLOCKER.z)
			local centre = TouchMath.blockBox(CFrame.lookAt(root, root + Vector3.xAxis), 1, 0).Position
			local r = BallSim.radius()
			for _, z in { LeanPlan.BAND_Z, -LeanPlan.BAND_Z } do
				local c = Vector3.new(centre.X, root.Y + 2, z)
				local up = BotDriver.boxMargin(root, Vector3.xAxis, 0, c, 1)
				local toward = BotDriver.boxMargin(root, Vector3.xAxis, math.sign(z), c, 1)
				local away = BotDriver.boxMargin(root, Vector3.xAxis, -math.sign(z), c, 1)
				expect.truthy(up + r < 0, `upright reaches z {z} ({up})`)
				expect.truthy(toward + r > 0, `leaned toward misses z {z} ({toward})`)
				expect.truthy(away < up, `wrong side is no better ({away} vs {up})`)
			end
		end
	)

	test(
		"outcome: spike, a Block by the blocker after it (server-resolved flag), first landing side, rejections",
		function()
			local o = LeanPlan.outcome({
				tr("Block", B), -- before the spike: not this try's block
				tr("Spike", H),
				tr("Block", 7), -- someone else
				{ ev = "touch", kind = "Block", who = B, accepted = false, reason = "already_blocked" },
				tr("Block", B, { serverResolved = true }),
				{ ev = "land", pos = { 16.2, 0.75, 4.4 } }, -- MatchLog.decode's array form
				{ ev = "land", pos = Vector3.new(-5, 0.75, 0) },
			}, H, B)
			expect.equal(o.spiked, true)
			expect.equal(o.blocked, true)
			expect.equal(o.serverResolved, true)
			expect.equal(o.landSide, 1)
			expect.equal(#o.rejected, 1)
			expect.equal(o.rejected[1], "Block:already_blocked")
			local none =
				LeanPlan.outcome({ tr("Spike", H), { ev = "land", pos = Vector3.new(-9, 0.75, 4.4) } }, H, B)
			expect.equal(none.blocked, false)
			expect.equal(none.landSide, -1)
		end
	)

	test(
		"tryOk + verdict: blocked rows need server-resolved, controls need no block + side -X; already_blocked tolerated",
		function()
			local rows = LeanPlan.tries(1)
			local want, control = rows[2], rows[4]
			local function o(x: { [string]: any }): LeanPlan.Outcome
				local base: { [string]: any } =
					{ blocked = false, serverResolved = false, spiked = true, rejected = {} }
				for k, v in x do
					base[k] = v
				end
				return base :: any
			end
			expect.equal(
				LeanPlan.tryOk(want, o({ blocked = true, serverResolved = true, landSide = 1 })),
				true
			)
			expect.equal(
				LeanPlan.tryOk(want, o({ blocked = true, landSide = 1 })),
				false,
				"client-requested only"
			)
			expect.equal(LeanPlan.tryOk(want, o({ landSide = -1 })), false)
			expect.equal(
				LeanPlan.tryOk(
					want,
					o({ blocked = true, serverResolved = true, rejected = { "Block:already_blocked" } })
				),
				true
			)
			expect.equal(
				LeanPlan.tryOk(
					want,
					o({ blocked = true, serverResolved = true, rejected = { "Block:stale" } })
				),
				false
			)
			expect.equal(LeanPlan.tryOk(want, o({ spiked = false })), false)
			expect.equal(LeanPlan.tryOk(control, o({ landSide = -1 })), true)
			expect.equal(
				LeanPlan.tryOk(control, o({ landSide = 1 })),
				false,
				"a control must land on the blocker's side"
			)
			expect.equal(
				LeanPlan.tryOk(control, o({ blocked = true, serverResolved = true, landSide = 1 })),
				false
			)
			-- verdict: counts per row, all-pass only when every try passes (mutation: one control blocked -> FAIL)
			local tries = { want, want, control }
			local good = {
				o({ blocked = true, serverResolved = true }),
				o({ blocked = true, serverResolved = true }),
				o({ landSide = -1 }),
			}
			local ok, res, summary = LeanPlan.verdict(tries, good)
			expect.equal(ok, true)
			expect.equal(#res, 2)
			expect.equal(res[1].passed, 2)
			expect.truthy(string.find(summary, "2/2", 1, true), summary)
			good[3] = o({ blocked = true, serverResolved = true, landSide = 1 })
			local bad, res2 = LeanPlan.verdict(tries, good)
			expect.equal(bad, false)
			expect.equal(res2[2].notes[1], "blocked on a control row")
		end
	)
end
