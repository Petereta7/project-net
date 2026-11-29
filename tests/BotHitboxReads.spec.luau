--!strict
-- T-111 part 1c: the bot planner's reach code reads every hitbox size / offset through Tune (the "Hitboxes" group), so
-- an edited hitbox moves the bots' plans with it: block top / half span / double-block spacing, the block's side offset
-- (spots are box centres; the root stands at blockRoot), the dive's height gate and reach, the spike hand column incl.
-- Spike.HandSide. At the defaults every reader is today's Config number. A source row keeps direct Config box reads out of
-- the bot files.

local fs = require("@lune/fs")

local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local BOT_FILES = {
	"src/shared/BotBrain.luau",
	"src/shared/BotTeam.luau",
	"src/shared/BotDriver.luau",
	"src/shared/BotServe.luau",
	"src/server/Services/BotService.luau",
}

return function(test: (string, () -> ()) -> ())
	test("defaults: every bot reader is today's Config number", function()
		local c = 0.6
		local vy = BotBrain.launchVy(c, false)
		local rise = BotBrain.rise(vy, BotBrain.apexTime(vy))
		expect.equal(
			BotBrain.blockTop(c),
			BotBrain.STANDING_Y + Config.Block.BoxUp + Config.Block.Height / 2 + rise,
			"blockTop"
		)
		expect.equal(BotBrain.blockHalfSpan(), Config.Block.Width / 2 + Config.Ball.Diameter / 2, "half span")
		expect.equal(BotTeam.diveY(), Config.Dive.BoxSize.Height + 0.5, "diveY")
		local spot = Vector3.new(1.5, BotBrain.STANDING_Y, 4)
		for _, side in { -1, 1 } do
			expect.equal(BotBrain.blockRoot(spot, side), spot, `blockRoot side {side} at BoxSide 0`)
		end
	end)

	test("block readers follow Block.Height / BoxUp / Width", function()
		local c = 0.4
		local top0, at0 = BotBrain.blockTop(c), BotBrain.blockTopAt(c, 0.2) :: number
		Tune.withOverrides({ ["Block.Height"] = Config.Block.Height + 1 }, function()
			expect.near(BotBrain.blockTop(c) - top0, 0.5, 1e-9, "top +H/2")
			expect.near((BotBrain.blockTopAt(c, 0.2) :: number) - at0, 0.5, 1e-9, "topAt +H/2")
		end)
		Tune.withOverrides({ ["Block.BoxUp"] = Config.Block.BoxUp + 0.75 }, function()
			expect.near(BotBrain.blockTop(c) - top0, 0.75, 1e-9, "top +up")
		end)
		local half0 = BotBrain.blockHalfSpan()
		local spot = Vector3.new(1.5, BotBrain.STANDING_Y, 6)
		local gap0 = math.abs(BotBrain.blockSpots(spot, true)[2].Z - spot.Z)
		Tune.withOverrides({ ["Block.Width"] = Config.Block.Width + 2 }, function()
			expect.near(BotBrain.blockHalfSpan() - half0, 1, 1e-9, "half span +W/2")
			expect.near(
				math.abs(BotBrain.blockSpots(spot, true)[2].Z - spot.Z) - gap0,
				2,
				1e-9,
				"double-block gap +W"
			)
		end)
	end)

	test("blockRoot puts the shifted box's centre on the spot (both sides, both signs)", function()
		local spot = Vector3.new(0, BotBrain.STANDING_Y, -3)
		for _, side in { -1, 1 } do
			for _, s in { -1.5, 2 } do
				Tune.withOverrides({ ["Block.BoxSide"] = s }, function()
					local root = BotBrain.blockRoot(spot, side)
					expect.near(math.abs(root.Z - spot.Z), math.abs(s), 1e-9, "shift = |BoxSide|")
					expect.equal(root.X, spot.X, "X unchanged")
					local facing = BotBrain.netFacing(side)
					local box = TouchMath.blockBox(CFrame.lookAt(root, root + facing), 1)
					expect.near(box.Position.Z, spot.Z, 1e-6, `side {side} BoxSide {s}: box centre Z = spot`)
				end)
			end
		end
	end)

	test("dive readers follow Dive.BoxSize.Height / BoxForward / Length", function()
		local y0, r0 = BotTeam.diveY(), BotTeam.diveReach()
		Tune.withOverrides({ ["Dive.BoxSize.Height"] = Config.Dive.BoxSize.Height + 1 }, function()
			expect.near(BotTeam.diveY() - y0, 1, 1e-9, "diveY +H")
		end)
		Tune.withOverrides({
			["Dive.BoxForward"] = Config.Dive.BoxForward + 0.5,
			["Dive.BoxSize.Length"] = Config.Dive.BoxSize.Length + 1,
		}, function()
			expect.near(BotTeam.diveReach() - r0, 1, 1e-9, "diveReach +fwd +L/2")
		end)
	end)

	test("predictContact's hand column follows Spike.HandSide / HandForward / HitboxRadius", function()
		local hitter = { pos = Vector3.new(0, BotBrain.STANDING_Y, 0), facing = Vector3.xAxis } :: any
		-- A ball dropping straight down 8 studs to the hitter's right (+Z for facing +X), level with the hand forward.
		local at = Vector3.new(Config.Spike.HandForward, 14, 8)
		local traj = Trajectory.new(at, Vector3.zero, 0, nil, 60)
		local t = BotBrain.predictContact(traj, hitter, 0, 0.3)
		expect.equal(t, nil, "8 studs right > radius + 1: no contact at HandSide 0")
		Tune.withOverrides({ ["Spike.HandSide"] = 8 }, function()
			local t2, p2 = BotBrain.predictContact(traj, hitter, 0, 0.3)
			expect.truthy(t2 ~= nil and p2 ~= nil, "HandSide 8: the hand column meets it")
		end)
		Tune.withOverrides({ ["Spike.HitboxRadius"] = 7.5 }, function()
			expect.truthy(BotBrain.predictContact(traj, hitter, 0, 0.3) ~= nil, "radius 7.5 + 1 > 8: contact")
		end)
		Tune.withOverrides({ ["Spike.HandForward"] = Config.Spike.HandForward + 7 }, function()
			-- the column moves 7 forward: |(-7, 8)| > 6 still none; the ball 7 forward and 0 side is found
			local ahead =
				Trajectory.new(Vector3.new(Config.Spike.HandForward + 7, 14, 0), Vector3.zero, 0, nil, 60)
			expect.truthy(BotBrain.predictContact(ahead, hitter, 0, 0.3) ~= nil, "HandForward follows")
		end)
	end)

	test("no bot file reads a hitbox size / offset straight from Config", function()
		local pat = "Config%.(%a+)%.([%a%.]+)"
		local boxKeys = {
			Receive = { "BoxSize", "BoxForward", "BoxUp", "BoxSide", "BoxTiltFromFlat" },
			Set = { "BoxSize", "BoxForward", "BoxUp", "BoxSide" },
			Block = { "Width", "Height", "Depth", "BoxForward", "BoxUp", "BoxSide" },
			Dive = { "BoxSize", "BoxForward", "BoxDown", "BoxSide" },
			Spike = { "HitboxRadius", "HandForward", "HandUp", "HandSide" },
		}
		local bad = {}
		for _, f in BOT_FILES do
			local n = 0
			for line in (fs.readFile(f) .. "\n"):gmatch("([^\n]*)\n") do
				n += 1
				for group, key in line:gmatch(pat) do
					local keys = boxKeys[group]
					if keys then
						local head = key:match("^(%a+)")
						for _, k in keys do
							if head == k then
								table.insert(bad, `{f}:{n} Config.{group}.{key}`)
							end
						end
					end
				end
			end
		end
		expect.equal(#bad, 0, "direct Config box reads: " .. table.concat(bad, "; "))
	end)
end
