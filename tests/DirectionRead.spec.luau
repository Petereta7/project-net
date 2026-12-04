--!strict
-- A-165 (Q-120, Bot.DirectionRead): the block read's spike direction from visible state only.
--   * flag 0 (the default): BotBrain.directionCells is nil and the take-off read's window is the straight one
--     (BotBrain.blockWindow without cells); the sim's `--same` check is the match-level proof.
--   * option 3: a hitter facing the net is read toward the DirectionTop most open cells as the defence sees them
--     (BotBrain.topTargets on its own visible defenders): with the defence crowded on +Z the cells and the window's
--     crossing (BotBrain.blockPlanWindow) move to -Z, off the straight crossing.
--   * option 1: a hitter facing more than Bot.DirectionFacingDeg off its net normal is read along its facing (one
--     cell per Bot.BlockReadDepths depth on that line); within the margin the open-cell read stands.
--   * visible state only: the cells and the take-off read's window are the same whatever the hitter's hidden
--     choices are (w.prev tasks with aim / contact / commit, w.rng), and VisibleStateGuard.check passes at flag 1.
--   * the ThreatScenes quick (A-153(b)'s row, its touch owed to A-151b): at TakeoffJumpRead 1 + DirectionRead 1 the
--     read crossing is within the block's half span of the real crossing (5.5 studs off with the straight read).
--   * mutation: BotBrain._directionStraightForTests (directionCells nil) puts the window back on the straight crossing.

local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local ThreatScenes = require("./ThreatScenes")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local VisibleStateGuard = require("./VisibleStateGuard")
local expect = require("./expect")

local HITTER_X = -3 -- team A's hitter (side -1) 3 studs off the net, facing +X; team B defends +X

local function view(id: number, team: string, pos: Vector3, facing: Vector3, airborne: boolean?): any
	return {
		id = id,
		team = team,
		side = BotBrain.sideSign(team),
		pos = pos,
		facing = facing,
		airborne = airborne == true,
		busy = false,
		stamina = 1,
		role = "def",
		slot = id,
	}
end

-- the hitter in the air (just off the floor on a full running jump) facing `facing`; a level ball along +Z through
-- its hand column at its apex, so predictContact meets it on the seen jump
local function world(facing: Vector3): (any, any)
	local vy = BotBrain.launchVy(1, true)
	local ta = BotBrain.apexTime(vy)
	local y = BotBrain.STANDING_Y + 0.05
	local hit = view(11, "A", Vector3.new(HITTER_X, y, 0), facing, true)
	hit.vy = vy
	hit.role = "outside"
	local hand = y + Tune.get("Spike.HandUp") + BotBrain.rise(vy, ta)
	local hx = HITTER_X + Tune.get("Spike.HandForward")
	local speed = 12
	local traj = Trajectory.new(Vector3.new(hx, hand, -speed * ta), Vector3.new(0, 0, speed), 0, nil, 1e-6)
	-- team B crowded on +Z: -Z is open
	local bots = { hit }
	for i, p in
		{ Vector3.new(6, 0, 6), Vector3.new(12, 0, 10), Vector3.new(20, 0, 8), Vector3.new(28, 0, 12) }
	do
		table.insert(bots, view(100 + i, "B", Vector3.new(p.X, BotBrain.STANDING_Y, p.Z), -Vector3.xAxis))
	end
	local w: any = {
		now = 0,
		dt = 1 / 60,
		rally = { possession = "A", touches = 2 },
		kind = "Set",
		plan = { landTime = 3 },
		bots = bots,
		traj = traj,
		toucher = nil,
		oneVsOne = false,
		rng = BotBrain.rng(1),
		difficulty = 1,
	}
	return w, hit
end

local function crossZ(window: { any }): number
	local bp = BotBrain.blockPlanWindow(window, BotBrain.sideSign("B"))
	assert(bp, "a block plan on the window")
	return bp.cross.Z
end

local function read(w: any, hit: any): any
	local pa = BotBrain.takeoffRead(w, "B", hit, 0)
	assert(pa and #pa.window > 0, "a take-off read with a window")
	return pa
end

local function on(fn: () -> ()): () -> ()
	return function()
		Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 1, ["Bot.DirectionRead"] = 1 }, fn)
	end
end

local function rotated(deg: number): Vector3
	local r = math.rad(deg)
	return Vector3.new(math.cos(r), 0, math.sin(r))
end

-- the straight window of a read (blockWindow without cells, the flag-0 window)
local function straight(w: any, pa: any): { any }
	return BotBrain.blockWindow(
		w.traj,
		pa.tc,
		pa.speedPower,
		pa.hitter.side,
		w.now,
		BotBrain.planEnd(w.plan),
		pa.spread
	)
end

return function(test)
	test("A-165: flag 0 (the default) keeps the straight window", function()
		Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 1 }, function()
			expect.equal(Tune.get("Bot.DirectionRead"), 0, "default 0")
			local w, hit = world(Vector3.xAxis)
			local pa = read(w, hit)
			expect.equal(
				BotBrain.directionCells(w, "B", hit, pa.contact, pa.speedPower, pa.tc),
				nil,
				"no cells"
			)
			local s = straight(w, pa)
			expect.equal(#pa.window, #s, "same window size")
			expect.near(crossZ(pa.window), crossZ(s), 1e-9, "the straight crossing")
		end)
	end)

	test(
		"A-165 option 3: a hitter facing the net is read toward the defence's own most open cells",
		on(function()
			local w, hit = world(Vector3.xAxis)
			local pa = read(w, hit)
			local cells = BotBrain.directionCells(w, "B", hit, pa.contact, pa.speedPower, pa.tc)
			assert(cells, "cells")
			expect.equal(#cells, Config.Bot.DirectionTop, "DirectionTop cells")
			local defenders = BotBrain.defenders(w.bots, "B", BotBrain.reaction(1))
			local top = BotBrain.topTargets(
				pa.contact,
				pa.speedPower,
				hit.side,
				defenders,
				Config.Bot.DirectionTop,
				pa.tc
			)
			for i, c in cells do
				expect.truthy(c == top[i].cell, `cell {i} = topTargets' cell`)
				expect.truthy(c.Z < pa.contact.Z, `cell {i} on the open -Z side ({c.Z})`)
				expect.truthy(c.X > 0, "on the defence's court")
			end
			local zs, z0 = crossZ(pa.window), crossZ(straight(w, pa))
			expect.truthy(
				zs < z0 - 0.5,
				`the window's crossing moves to the open side ({zs} vs straight {z0})`
			)
		end)
	)

	test(
		"A-165 option 1: a hitter facing off the net normal is read along its facing",
		on(function()
			local deg = Tune.get("Bot.DirectionFacingDeg")
			local w, hit = world(rotated(deg + 10))
			local pa = read(w, hit)
			local cells = BotBrain.directionCells(w, "B", hit, pa.contact, pa.speedPower, pa.tc)
			assert(cells, "cells")
			expect.equal(#cells, #Config.Bot.BlockReadDepths, "one cell per read depth")
			local slope = math.tan(math.rad(deg + 10))
			local hw = Court.halfWidth() - 2
			for i, c in cells do
				expect.near(c.X, Config.Bot.BlockReadDepths[i], 1e-9, `depth {i}`)
				local want = math.clamp(pa.contact.Z + slope * (c.X - pa.contact.X), -hw, hw)
				expect.near(c.Z, want, 1e-6, `on the facing line at depth {i}, in the court`)
			end
			-- facing +Z, against the crowded side: the window follows the body, not the open cells
			local zs, z0 = crossZ(pa.window), crossZ(straight(w, pa))
			expect.truthy(zs > z0 + 0.5, `the crossing follows the facing ({zs} vs straight {z0})`)
			-- within the margin the open-cell read stands
			local w2, hit2 = world(rotated(deg * 0.5))
			local pa2 = read(w2, hit2)
			local c2 = BotBrain.directionCells(w2, "B", hit2, pa2.contact, pa2.speedPower, pa2.tc)
			assert(c2, "cells")
			expect.equal(#c2, Config.Bot.DirectionTop, "the open-cell read inside the margin")
		end)
	)

	test(
		"A-165: visible state only - the read is the same whatever the hitter's hidden choices are",
		on(function()
			local w, hit = world(Vector3.xAxis)
			local pa = read(w, hit)
			local cells =
				BotBrain.directionCells(w, "B", hit, pa.contact, pa.speedPower, pa.tc) :: { Vector3 }
			local z = crossZ(pa.window)
			for k, hidden in
				{
					{ aim = Vector3.new(20, 0, 25), contactAt = 0.3, aimCommitted = true },
					{ aim = Vector3.new(40, 0, -25), contactAt = 0.1, aimCommitted = false },
				}
			do
				local w2, hit2 = world(Vector3.xAxis)
				w2.rng = BotBrain.rng(1000 + k)
				w2.prev = {
					[hit2.id] = {
						kind = "attack",
						goal = hit2.pos,
						goalAt = 0,
						facing = hit2.facing,
						aim = hidden.aim,
						contactAt = hidden.contactAt,
						aimCommitted = hidden.aimCommitted,
					},
				}
				local pa2 = read(w2, hit2)
				local c2 =
					BotBrain.directionCells(w2, "B", hit2, pa2.contact, pa2.speedPower, pa2.tc) :: { Vector3 }
				expect.equal(#c2, #cells, `hidden {k}: same cell count`)
				for i, c in c2 do
					expect.truthy(c == cells[i], `hidden {k}: cell {i}`)
				end
				expect.equal(#pa2.window, #pa.window, `hidden {k}: same window`)
				expect.near(crossZ(pa2.window), z, 1e-12, `hidden {k}: same crossing`)
			end
			expect.equal(VisibleStateGuard.check(), nil)
		end)
	)

	test(
		"A-165: the ThreatScenes quick's read crossing is within the half span of the real one",
		on(function()
			local r: any = nil
			Tune.withOverrides({ ["Bot.ThreatRead"] = 1 }, function()
				for _, sc in ThreatScenes.list do
					if sc.name == "quick" then
						r = ThreatScenes.run(sc.build, 60, 14800)
					end
				end
			end)
			assert(r and r.crossZ and r.readCrossZ, "the quick scene spiked and was read")
			expect.truthy(
				math.abs(r.crossZ - r.readCrossZ) <= BotBrain.blockHalfSpan(),
				`read {r.readCrossZ} vs real {r.crossZ}`
			)
		end)
	)

	test(
		"A-165 mutation: _directionStraightForTests puts the window back on the straight crossing",
		on(function()
			local prev = BotBrain._directionStraightForTests
			BotBrain._directionStraightForTests = true
			local ok, zs, z0 = pcall(function(): (number, number)
				local w, hit = world(Vector3.xAxis)
				local pa = read(w, hit)
				return crossZ(pa.window), crossZ(straight(w, pa))
			end)
			BotBrain._directionStraightForTests = prev
			assert(ok, zs)
			expect.near(zs, z0, 1e-9, "the straight crossing again")
			expect.equal(zs < z0 - 0.5, false, "option 3's shift (its row's condition) is gone")
		end)
	)
end
