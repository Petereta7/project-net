--!strict
-- A-151 (Q-106, Bot.QuickCommit): the commit block on the quick. The scenes are tests/ThreatScenes' (60 fps, seed 14800),
-- on the T-155 ball (2d036c6d):
--   * flag 0 (the default): no blocker in any scene holds a commit block (defence "quick");
--   * flag 1, mid0.3 / 0.5 / 0.7 Medium and mid0.9 Quick: the committed blocker starts its charge at the set (<= 0.05 s
--     after it; BotDriver's Task.chargeAt), is in the air at the contact, and its box top at the spike's net crossing is
--     above the ball. Mutation (BotBrain._noQuickCommitForTests: the threat is found, nobody commits) -> no commit.
--     (No scene gains a block touch on this ball: the misses are along the net, A-151 report / Q-108.)
--   * the trade-off (decoy0.3 Medium: A's middle stands on the set's early path and never attacks, the pin hitter
--     hits): the middle blocker commits, jumps before the pin hitter takes off, and the pin's block touch (flag 0) is lost;
--   * the threat's gates: Bot.QuickCommitLead past the set read's contact (the quick's set read is at 0.93 s) and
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

return function(test)
	-- T-253 B slice 4 (A-254): scenes found on the threat read before A-254 (tests/ReadPre254: Bot.ReadTiming 0, every
	-- read at Bot.ReadCharge). T-253 B report slice 5: no live scene, so the pin stays. Scan (Dec 8, 825e222e, no pin,
	-- seed 14800, ThreatScenes.decoy(F, tempo), F 0.15-0.85 step 0.05, Bot.DiveSearch 1 and 0): Medium: flag 0 never
	-- block-touches the pin (Receive by 101 at every F, both dive paths), so there is no block touch for a commit to lose
	-- (flag 1 even gains one, Block by 102, at F 0.65-0.85); Quick: the pin hitter never spikes. As T-234's scan found.
	test = require("./ReadPre254")(test, {
		"A-151: the trade-off: a decoy pulls the commit and the pin's block touch is lost",
	})
	-- T-234: scenes found on the charge times before T-234 (0.4 / 0.35 s); tests/ChargePre234; no live scene (T-234 re-pin pass scan below)
	test = require("./ChargePre234")(test, {
		"A-151: the trade-off: a decoy pulls the commit and the pin's block touch is lost",
	})
	-- T-235: the decoy scene's trade-off was found on the jump float before T-235 (tests/JumpPre235); on today's float the
	-- flag 1 also block-touches the pin (Block by 102), so the trade-off has no case there
	test = require("./JumpPre235")(test, {
		"A-151: the trade-off: a decoy pulls the commit and the pin's block touch is lost",
	})
	-- T-234 re-pin pass: no live scene for the trade-off, so the pins stay. Scan (Dec 7, today's Config, seed 14800,
	-- ThreatScenes.decoy(F, tempo), F 0.15-0.85 step 0.05, Bot.DiveSearch 1 and 0): Medium: flag 0 never block-touches
	-- the pin (landed / ended at every F, both dive paths), so there is no block touch for a commit to lose (flag 1 even
	-- gains one, Block by 102, at F 0.25 / 0.3 / 0.4, and 0.15 on the old dive path); Quick: the pin hitter never spikes.
	test("A-151: flag 0 (default) commits nobody in any scene", function()
		expect.equal(Config.Bot.QuickCommit, 0, "default off")
		for _, sc in ThreatScenes.list do
			local r = run(sc.name, {})
			assert(committed(r) == nil, `{sc.name}: no commit block at flag 0`)
		end
	end)

	test(
		"A-151: early middle hits: the committed block is charged from the set and above the ball",
		function()
			for _, name in { "mid0.3Medium", "mid0.5Medium", "mid0.7Medium", "mid0.9Quick" } do
				local r = run(name, ON)
				local b = committed(r)
				assert(b and b.apexIn, `{name}: a committed blocker in the air at the contact`)
				assert(b.chargeFrom and b.chargeFrom <= 0.05, `{name}: charge from the set ({b.chargeFrom})`)
				assert(
					b.crossTop and b.crossTop >= r.crossY,
					`{name}: box top {b.crossTop} >= ball {r.crossY}`
				)
				BotBrain._noQuickCommitForTests = true
				local ok, m = pcall(run, name, ON)
				BotBrain._noQuickCommitForTests = false
				assert(ok, m)
				assert(committed(m) == nil, `{name}: mutation -> no commit`)
			end
		end
	)

	test("A-151: the trade-off: a decoy pulls the commit and the pin's block touch is lost", function()
		-- A-187: the scene as written, on the old dive path (Bot.DiveSearch 0); at the default (search on), flag 1
		-- still gets a block touch on the pin (Block by 102), so the trade-off has no case there
		local off = run("decoy0.3Medium", { ["Bot.DiveSearch"] = 0 })
		assert(blockTouch(off), `flag 0: the pin is block-touched ({off.after})`)
		local on = run("decoy0.3Medium", { ["Bot.QuickCommit"] = 1, ["Bot.DiveSearch"] = 0 })
		local b = committed(on)
		assert(b and b.tookOff and on.hitterTakeoff, "decoy0.3: a committed blocker took off")
		assert(
			b.tookOff < on.hitterTakeoff,
			`decoy0.3: it jumped at the decoy ({b.tookOff}) before the pin ({on.hitterTakeoff})`
		)
		assert(not blockTouch(on), `flag 1: no block touch on the pin ({on.after})`)
	end)

	test("A-151: the threat's gates (lead past the read, net distance)", function()
		assert(committed(run("quick", ON)), "the quick commits by default")
		local lead = run("quick", { ["Bot.QuickCommit"] = 1, ["Bot.QuickCommitLead"] = 1 })
		assert(committed(lead) == nil, "a lead past the read's contact (0.93 s): no commit")
		local near = run("mid0.9Quick", { ["Bot.QuickCommit"] = 1, ["Bot.QuickNetDist"] = 1 })
		assert(committed(near) == nil, "no root within 1 stud of the net: no commit")
	end)
end
