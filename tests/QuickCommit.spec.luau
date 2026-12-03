--!strict
-- A-151 (Q-106, Bot.QuickCommit): the commit block on the quick. The scenes are tests/ThreatScenes' (60 fps, seed 14800):
--   * flag 0 (the default): no blocker in any scene holds a commit block (defence "quick");
--   * flag 1: in mid0.7 Medium and mid0.9 Quick (early middle hits a set read never sees: no read, or one 0.15 s+
--     later) the committed blocker starts its charge at the set (<= 0.05 s after it), its box top at the spike's net
--     crossing is above the ball, and it touches the spike (Block); at flag 0 neither scene has a block touch.
--     Mutation (BotBrain._noQuickCommitForTests: the threat is found, nobody commits) -> no block touch;
--   * flag 1, mid0.3 / mid0.5 Medium: the committed box is above the ball at the crossing (higher than flag 0's best
--     box in mid0.3) but off it along the net (the hitter's angled spike crosses 9-13 studs from the read's straight
--     one): no touch (A-151 report);
--   * the trade-off (decoy0.3 Medium: A's middle stands on the set's early path and never attacks, the pin hitter
--     hits): the middle blocker commits and is held there (charging, it can't move), and the pin attack faces one
--     fewer box on its crossing (flag 0: 1, flag 1: 0). decoy0.7 Medium: the pin-side blocker commits, and the pin's
--     take-off read re-times its held charge onto the pin (a block touch);
--   * the threat's gates: Bot.QuickCommitLead past the set read's contact (mid0.7 Medium has a read at 1.35 s) and
--     Bot.QuickNetDist 1 (no root that close) leave no commit.

local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local ThreatScenes = require("./ThreatScenes")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local SEED = 14800

local function scene(name: string): (any) -> any
	for _, sc in ThreatScenes.list do
		if sc.name == name then
			return sc.build
		end
	end
	error(`no scene {name}`)
end

local function run(name: string, params: { [string]: number }): { [string]: any }
	local out: { [string]: any }? = nil
	Tune.withOverrides(params, function()
		out = ThreatScenes.run(scene(name), 60, SEED)
	end)
	assert(out, `scene {name} built`)
	return out
end

local ON = { ["Bot.QuickCommit"] = 1 }

local function committed(r: { [string]: any }): { [string]: any }?
	for _, b in r.blockers do
		if b.quick then
			return b
		end
	end
	return nil
end

local function blockTouch(r: { [string]: any }): boolean
	return string.sub(r.after, 1, 8) == "Block by"
end

-- boxes on the spike's crossing at its crossing time (in the air there, within the box's half span + a ball)
local function onCrossing(r: { [string]: any }): number
	local n = 0
	for _, b in r.blockers do
		if b.crossGap and b.crossGap <= BotBrain.blockHalfSpan() + Config.Ball.Diameter / 2 then
			n += 1
		end
	end
	return n
end

return function(test)
	-- R-185: these four scenes / timings were found on be2d6d5b (the pre-T-155 ball); on the one ball (2d036c6d, TimeScale
	-- 0.85) the quick no longer meets the committed blocker in time (R-184 item 2). Pinned on tests/OldBall until B
	-- re-states them on the new ball inside R-184 items 2-3 / A-153's re-measure, then the pins go.
	test = require("./OldBall")(test, {
		"A-151: mid0.7 Medium / mid0.9 Quick: the committed block is charged from the set and touches",
		"A-151: mid0.3 / mid0.5 Medium: above the ball at the crossing, off it along the net",
		"A-151: the trade-off: a decoy holds the middle blocker; the pin side re-times",
		"A-151: the threat's gates (lead past the read, net distance)",
	})
	test("A-151: flag 0 (default) commits nobody in any scene", function()
		expect.equal(Config.Bot.QuickCommit, 0, "default off")
		for _, sc in ThreatScenes.list do
			local r = run(sc.name, {})
			assert(committed(r) == nil, `{sc.name}: no commit block at flag 0`)
		end
	end)

	test(
		"A-151: mid0.7 Medium / mid0.9 Quick: the committed block is charged from the set and touches",
		function()
			for _, name in { "mid0.7Medium", "mid0.9Quick" } do
				local off = run(name, {})
				assert(not blockTouch(off), `{name}: no block touch at flag 0 ({off.after})`)
				local r = run(name, ON)
				local b = committed(r)
				assert(b, `{name}: a committed blocker`)
				assert(b.chargeFrom and b.chargeFrom <= 0.05, `{name}: charge from the set ({b.chargeFrom})`)
				assert(
					b.crossTop and b.crossTop >= r.crossY,
					`{name}: box top {b.crossTop} >= ball {r.crossY}`
				)
				expect.equal(r.after, `Block by {b.id}`, `{name}: the committed blocker touches`)
				BotBrain._noQuickCommitForTests = true
				local ok, m = pcall(run, name, ON)
				BotBrain._noQuickCommitForTests = false
				assert(ok, m)
				assert(
					committed(m) == nil and not blockTouch(m),
					`{name}: mutation -> no commit, no block touch`
				)
			end
		end
	)

	test("A-151: mid0.3 / mid0.5 Medium: above the ball at the crossing, off it along the net", function()
		local best0 = -math.huge
		for _, b in run("mid0.3Medium", {}).blockers do
			if b.crossTop then
				best0 = math.max(best0, b.crossTop)
			end
		end
		for _, name in { "mid0.3Medium", "mid0.5Medium" } do
			local r = run(name, ON)
			local b = committed(r)
			assert(
				b and b.crossTop and b.apexIn,
				`{name}: the committed blocker is in the air at the contact`
			)
			assert(b.chargeFrom and b.chargeFrom <= 0.05, `{name}: charge from the set`)
			assert(b.crossTop >= r.crossY, `{name}: box top {b.crossTop} >= ball {r.crossY}`)
			assert(
				b.crossGap > BotBrain.blockHalfSpan(),
				`{name}: off the crossing along the net ({b.crossGap})`
			)
			if name == "mid0.3Medium" then
				assert(b.crossTop > best0 + 1, `mid0.3: committed top {b.crossTop} vs flag 0's best {best0}`)
			end
		end
	end)

	test("A-151: the trade-off: a decoy holds the middle blocker; the pin side re-times", function()
		local off = run("decoy0.3Medium", {})
		local on = run("decoy0.3Medium", ON)
		expect.equal(onCrossing(off), 1, "flag 0: the pin block is on the crossing")
		expect.equal(onCrossing(on), 0, "flag 1: one fewer")
		local b = committed(on)
		assert(
			b and b.crossGap and b.crossGap > Tune.get("Block.Width"),
			"decoy0.3: the committed blocker is pulled"
		)
		local r7 = run("decoy0.7Medium", ON)
		local b7 = committed(r7)
		assert(b7, "decoy0.7: a committed blocker")
		expect.equal(r7.after, `Block by {b7.id}`, "decoy0.7: its held charge re-timed onto the pin")
	end)

	test("A-151: the threat's gates (lead past the read, net distance)", function()
		assert(committed(run("mid0.7Medium", ON)), "mid0.7 Medium commits by default")
		local lead = run("mid0.7Medium", { ["Bot.QuickCommit"] = 1, ["Bot.QuickCommitLead"] = 1 })
		assert(committed(lead) == nil, "a lead past the read's contact: no commit")
		local near = run("mid0.9Quick", { ["Bot.QuickCommit"] = 1, ["Bot.QuickNetDist"] = 1 })
		assert(committed(near) == nil, "no root within 1 stud of the net: no commit")
	end)
end
