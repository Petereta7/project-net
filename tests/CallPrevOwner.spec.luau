--!strict
-- R-069 fix 5: the re-bid hysteresis is live (Bot.CallPrevOwner). BotTeam.call keeps a previous owner unless it is
-- late by more than Bot.HandOff (T-083), but no BotBrain call site passed `prevOwner`, so the hysteresis only ran in
-- BotTeam.spec. With the flag at 1 both team-plan calls (touch 1 / dig, and the out-of-system touch 2) pass
-- BotBrain.prevOwnerOf(w.prev, bids, touchNo): the bidder whose task before this plan played the ball.
--   * prevOwnerOf: flag 0 / no w.prev / nobody owned it -> nil; a receive / free / dive / predive / commit run owns it,
--     a backup or a base task doesn't; a "set" task counts only on touch 2; a non-bidder (gone from the call) is
--     never picked; two owners -> the cheaper bid, then the lower id;
--   * live through BotBrain.assign: a re-plan on a ball both bots make, where the old owner is not the cheapest
--     (beyond Bot.CallTie): flag 0 gives the ball to the cheaper bot, flag 1 keeps it with the old owner; an old owner
--     that can't make the ball any more (late by more than Bot.HandOff) hands it off even at flag 1;
--   * live on the out-of-system touch-2 call too: the bot that had the set keeps it at flag 1;
--   * the TuneList row (0 .. 1, default 0).
-- Mutations (run, reverted; 7 of 7 killed): the touch-1 call site without the prevOwner -> the live row fails; the
-- touch-2 site without it -> the touch-2 row fails; prevOwnerOf always nil -> 4 rows; ownsBall test dropped (any prev
-- task counts) -> 4 rows (the backup / base row among them); the touch-2 "set" clause on every touch -> the set row
-- fails; the cheaper-bid comparison reversed -> the two-owner row fails; the flag test dropped -> 3 rows (the flag-0
-- prevOwnerOf row + both flag-0 live rows).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local NOW = 50

local function task(kind: string, defence: string?): BotBrain.Task
	return {
		kind = kind,
		defence = defence,
		goal = Vector3.new(-20, STAND, 0),
		goalAt = NOW + 1,
		facing = Vector3.xAxis,
	}
end

local function bid(id: number, cost: number): BotTeam.Bid
	return { id = id, role = "outside", cost = cost, deadline = 2 }
end

local function on(fn: () -> ()): () -> ()
	return function()
		Tune.withOverrides({ ["Bot.CallPrevOwner"] = 1 }, fn)
	end
end

-- Side A (X < 0) receiving a high free ball from side B that comes down near (-24, 0); two bots that both make it.
-- touch2 = our own pass (touch 1 by bot 9, not in the call) with no setter on court: the out-of-system touch-2 call,
-- and the previous owner's task is a "set".
local function scene(prevOwner: number?, farX: number, touch2: boolean?): { [number]: BotBrain.Task }
	local g, k = BallSim.feelFor("Receive")
	local traj = if touch2
		then Trajectory.new(Vector3.new(-30, 6, 0), Vector3.new(6, 26, 0), NOW, nil, g, k)
		else Trajectory.new(Vector3.new(4, 14, 0), Vector3.new(-16, 22, 0), NOW, nil, g, k)
	local views: { BotBrain.BotView } = {}
	local spots = { Vector3.new(-24, STAND, 3), Vector3.new(farX, STAND, -6) }
	for i, p in spots do
		table.insert(views, {
			id = i,
			team = "A",
			side = -1,
			pos = p,
			facing = Vector3.xAxis,
			airborne = false,
			busy = false,
			stamina = 100,
			role = "outside",
			slot = i,
			position = i,
		})
	end
	local prev: { [number]: BotBrain.Task } = {}
	for i = 1, 2 do
		prev[i] = if i == prevOwner then task(if touch2 then "set" else "receive") else task("base")
	end
	local w: BotBrain.World = {
		now = NOW,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = "Receive",
		toucher = 104,
		rally = {
			possession = if touch2 then "A" else "B",
			touches = if touch2 then 1 else 2,
			lastToucher = if touch2 then 9 else 104,
			lastWasBlock = false,
			servingTeam = "B",
			serveLive = false,
		},
		bots = views,
		oneVsOne = false,
		rng = BotBrain.rng(7),
		difficulty = 1,
		prev = prev,
	}
	return BotBrain.assign(w, "A", function()
		return false
	end)
end

local function ownerOf(tasks: { [number]: BotBrain.Task }, kind: string?): number?
	local who: number? = nil
	for id, t in tasks do
		if if kind then t.kind == kind else BotBrain.ownsBall(t) then
			expect.truthy(who == nil, "one owner")
			who = id
		end
	end
	return who
end

return function(test)
	test(
		"R-069 fix 5: prevOwnerOf is nil at flag 0, with no w.prev, or when nobody owned the ball",
		function()
			local bids = { bid(1, 0.5), bid(2, 0.4) }
			expect.equal(Config.Bot.CallPrevOwner, 1, "default on (A-188 flip)")
			Tune.withOverrides({ ["Bot.CallPrevOwner"] = 0 }, function()
				expect.equal(BotBrain.prevOwnerOf({ [1] = task("receive") }, bids, 1), nil, "flag 0")
			end)
			Tune.withOverrides({ ["Bot.CallPrevOwner"] = 1 }, function()
				expect.equal(BotBrain.prevOwnerOf(nil, bids, 1), nil, "no prev")
				expect.equal(BotBrain.prevOwnerOf({}, bids, 1), nil, "no prev task")
				expect.equal(
					BotBrain.prevOwnerOf({ [1] = task("base"), [2] = task("block") }, bids, 1),
					nil,
					"none played it"
				)
			end)
		end
	)

	test(
		"R-069 fix 5: the kinds that own the ball count, a backup or base doesn't; a set only on touch 2",
		on(function()
			local bids = { bid(1, 0.5), bid(2, 0.4) }
			for _, case in { { "receive" }, { "free" }, { "dive" }, { "predive" }, { "base", "commit" } } do
				local prev = { [1] = task(case[1], case[2]), [2] = task("backup") }
				expect.equal(BotBrain.prevOwnerOf(prev, bids, 1), 1, `{case[1]} {case[2] or ""} owns`)
			end
			expect.equal(BotBrain.prevOwnerOf({ [2] = task("backup") }, bids, 1), nil, "a backup never owns")
			expect.equal(
				BotBrain.prevOwnerOf({ [2] = task("base", "line") }, bids, 1),
				nil,
				"a read spot isn't a commit"
			)
			expect.equal(BotBrain.prevOwnerOf({ [1] = task("set") }, bids, 1), nil, "a set task on touch 1")
			expect.equal(BotBrain.prevOwnerOf({ [1] = task("set") }, bids, 3), nil, "a set task on touch 3")
			expect.equal(BotBrain.prevOwnerOf({ [1] = task("set") }, bids, 2), 1, "a set task on touch 2")
		end)
	)

	test(
		"R-069 fix 5: a non-bidder is never picked; two owners -> the cheaper bid, then the lower id",
		on(function()
			expect.equal(
				BotBrain.prevOwnerOf({ [9] = task("receive") }, { bid(1, 0.5) }, 1),
				nil,
				"not in the call"
			)
			local two = { [1] = task("receive"), [2] = task("base", "commit") }
			expect.equal(BotBrain.prevOwnerOf(two, { bid(1, 0.5), bid(2, 0.4) }, 1), 2, "cheaper")
			expect.equal(
				BotBrain.prevOwnerOf(two, { bid(2, 0.4), bid(1, 0.3) }, 1),
				1,
				"cheaper, other order"
			)
			expect.equal(BotBrain.prevOwnerOf(two, { bid(2, 0.4), bid(1, 0.4) }, 1), 1, "tie -> lower id")
			expect.equal(
				BotBrain.prevOwnerOf(two, { bid(1, 0.4), bid(2, 0.4) }, 1),
				1,
				"tie -> lower id, other order"
			)
		end)
	)

	test(
		"R-069 fix 5: live in BotBrain.assign: the old owner keeps a ball it still makes (flag 1 only)",
		function()
			-- bot 2 stands farther, so bot 1 is the cheaper bid by more than Bot.CallTie
			local FAR = -30
			Tune.withOverrides({ ["Bot.CallPrevOwner"] = 0 }, function()
				expect.equal(ownerOf(scene(nil, FAR)), 1, "no previous owner: the cheaper bot")
				expect.equal(ownerOf(scene(2, FAR)), 1, "flag 0: the old owner is ignored (the old hash)")
			end)
			expect.equal(ownerOf(scene(2, FAR)), 2, "default (flag 1 since A-188): the old owner keeps it")
			Tune.withOverrides({ ["Bot.CallPrevOwner"] = 1 }, function()
				expect.equal(ownerOf(scene(2, FAR)), 2, "flag 1: the old owner keeps it")
				expect.equal(ownerOf(scene(1, FAR)), 1, "flag 1: the cheaper old owner keeps it")
				expect.equal(ownerOf(scene(nil, FAR)), 1, "flag 1, no previous owner: the cheaper bot")
			end)
		end
	)

	test(
		"R-069 fix 5: live on the out-of-system touch-2 call too (the old setter keeps the set at flag 1)",
		function()
			local FAR = -30
			Tune.withOverrides({ ["Bot.CallPrevOwner"] = 0 }, function()
				expect.equal(
					ownerOf(scene(nil, FAR, true), "set"),
					1,
					"no previous owner: the cheaper bot sets"
				)
				expect.equal(ownerOf(scene(2, FAR, true), "set"), 1, "flag 0: the old setter is ignored")
			end)
			Tune.withOverrides({ ["Bot.CallPrevOwner"] = 1 }, function()
				expect.equal(ownerOf(scene(2, FAR, true), "set"), 2, "flag 1: the old setter keeps the set")
			end)
		end
	)

	test("R-069 fix 5: an old owner that can no longer make the ball hands it off even at flag 1", function()
		Tune.withOverrides({ ["Bot.CallPrevOwner"] = 1 }, function()
			-- bot 2 deep behind its end line: no feasible bid (later than its deadline + Bot.HandOff), so bot 1 takes it
			expect.equal(ownerOf(scene(2, -75)), 1, "late old owner: handed off")
		end)
	end)

	test("R-069 fix 5: Bot.CallPrevOwner TuneList row (0 .. 1 step 1, default 1 since A-188)", function()
		local found = nil
		for _, e in TuneList.Entries do
			if e.path == "Bot.CallPrevOwner" then
				found = e
			end
		end
		expect.truthy(
			found ~= nil and found.min == 0 and found.max == 1 and found.step == 1,
			"TuneList Bot.CallPrevOwner 0 .. 1 step 1"
		)
		expect.equal(Config.Bot.CallPrevOwner, 1, "default on (A-188 flip)")
	end)
end
