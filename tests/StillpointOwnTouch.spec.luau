--!strict
-- R-142: Stillpoint (TouchService:CheckSpikeContact) refused "own_touch" whenever the live ball's last toucher was the
-- activating player, so it was refused after his own Block and on every own set in 1v1 (Bots1), though the rules
-- (GDD 3.13, Rules.applyTouch) allow both. Fix: the pure TouchMath.stillpointOwnReason(liveKind, liveToucher, userId,
-- oneVsOne); TouchService:SetOneVsOne is set by BotService (teamSize == 1), default false.
-- Rows: the helper table; parity with Rules.applyTouch (own_touch exactly when the rules fault DoubleTouch); mutations
-- (no Block exemption, oneVsOne ignored) -> red; source rows (CheckSpikeContact calls the helper with oneVsOne(),
-- the old inline check is gone; BotService sets the hook from teamSize == 1).

local fs = require("@lune/fs")

local Rules = require("../src/shared/Rules")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local ME = 101
local OTHER = 202

type Row = { name: string, kind: string?, toucher: number?, oneVsOne: boolean, want: string? }

local ROWS: { Row } = {
	{ name = "own Block", kind = "Block", toucher = ME, oneVsOne = false, want = nil },
	{ name = "own Set", kind = "Set", toucher = ME, oneVsOne = false, want = "own_touch" },
	{ name = "own Receive", kind = "Receive", toucher = ME, oneVsOne = false, want = "own_touch" },
	{ name = "own Spike", kind = "Spike", toucher = ME, oneVsOne = false, want = "own_touch" },
	{ name = "own Set in 1v1", kind = "Set", toucher = ME, oneVsOne = true, want = nil },
	{ name = "own Receive in 1v1", kind = "Receive", toucher = ME, oneVsOne = true, want = nil },
	{ name = "own Block in 1v1", kind = "Block", toucher = ME, oneVsOne = true, want = nil },
	{ name = "own JumpToss", kind = "JumpToss", toucher = ME, oneVsOne = false, want = "own_touch" },
	{ name = "own JumpToss in 1v1", kind = "JumpToss", toucher = ME, oneVsOne = true, want = "own_touch" },
	{ name = "another player's Set", kind = "Set", toucher = OTHER, oneVsOne = false, want = nil },
	{ name = "another player's Block", kind = "Block", toucher = OTHER, oneVsOne = false, want = nil },
	{ name = "no live touch", kind = nil, toucher = nil, oneVsOne = false, want = nil },
}

type Helper = (string?, number?, number, boolean) -> string?

-- Mutations of the helper (each must turn at least one row red).
local MUTANTS: { [string]: Helper } = {
	["no Block exemption"] = function(kind, toucher, userId, oneVsOne)
		if kind == "JumpToss" then
			return "own_touch"
		end
		if toucher == userId and not oneVsOne then
			return "own_touch"
		end
		return nil
	end,
	["oneVsOne ignored"] = function(kind, toucher, userId, _oneVsOne)
		if kind == "JumpToss" then
			return "own_touch"
		end
		if toucher == userId and kind ~= "Block" then
			return "own_touch"
		end
		return nil
	end,
	["old inline check"] = function(kind, toucher, userId, _oneVsOne)
		if toucher == userId or kind == "JumpToss" then
			return "own_touch"
		end
		return nil
	end,
}

local function redRows(helper: Helper): number
	local red = 0
	for _, row in ROWS do
		if helper(row.kind, row.toucher, ME, row.oneVsOne) ~= row.want then
			red += 1
		end
	end
	return red
end

-- The rally after `first` by ME (team A, possession A), then ME's spike: does the rule fault DoubleTouch?
local function rulesFault(first: string, oneVsOne: boolean): string?
	local rally = Rules.newRally("B")
	rally.serveLive = false
	rally.possession = "A"
	local ok = Rules.applyTouch(rally, OTHER, "B", "Spike", oneVsOne) -- the ball comes over from B
	assert(ok, "B's spike accepted")
	assert(Rules.applyTouch(rally, ME, "A", first :: any, oneVsOne), "first touch accepted")
	local ok2, fault = Rules.applyTouch(rally, ME, "A", "Spike", oneVsOne)
	return if ok2 then nil else fault
end

local function functionBody(path: string, header: string): string
	local src = fs.readFile(path)
	local a = string.find(src, header, 1, true)
	assert(a, header .. " not found")
	local b = string.find(src, "\nend\n", a, true)
	assert(b, header .. " end not found")
	return string.sub(src, a, b)
end

return function(test)
	for _, row in ROWS do
		test(`R-142 stillpointOwnReason: {row.name}`, function()
			expect.equal(
				TouchMath.stillpointOwnReason(row.kind, row.toucher, ME, row.oneVsOne),
				row.want,
				row.name
			)
		end)
	end

	test("R-142 parity with Rules.applyTouch: own_touch exactly when the rules fault DoubleTouch", function()
		for _, first in { "Receive", "Set", "Block" } do
			for _, oneVsOne in { false, true } do
				local fault = rulesFault(first, oneVsOne)
				local reason = TouchMath.stillpointOwnReason(first, ME, ME, oneVsOne)
				expect.equal(
					reason ~= nil,
					fault == "DoubleTouch",
					`{first} oneVsOne={oneVsOne} fault={fault}`
				)
			end
		end
	end)

	for name, mutant in MUTANTS do
		test(`R-142 mutation: {name} -> red`, function()
			expect.truthy(redRows(mutant) > 0, name .. " should fail at least one row")
		end)
	end

	test("R-142 source: CheckSpikeContact calls the helper with oneVsOne(), no inline own check", function()
		-- R-241: CheckSpikeContact's checks run in spikeContactAt (inside the view at t)
		local body = functionBody("src/server/Services/TouchService.luau", "local function spikeContactAt(")
		expect.truthy(
			string.find(
				body,
				"TouchMath.stillpointOwnReason(liveKind, liveToucher, Actors.userId(player), oneVsOne())",
				1,
				true
			),
			"helper wired"
		)
		expect.equal(
			string.find(body, 'liveToucher == Actors.userId(player) or liveKind == "JumpToss"', 1, true),
			nil,
			"old inline check removed"
		)
	end)

	test("R-142 source: SetOneVsOne defaults to false; BotService sets it from teamSize == 1", function()
		local touch = fs.readFile("src/server/Services/TouchService.luau")
		expect.truthy(
			string.find(touch, "function TouchService:SetOneVsOne(fn: () -> boolean)", 1, true),
			"setter"
		)
		expect.truthy(
			string.find(touch, "local oneVsOne: () -> boolean = function()\n\treturn false\nend", 1, true),
			"default false"
		)
		local bot = functionBody("src/server/Services/BotService.luau", "function BotService:Start")
		local a = string.find(bot, "TouchService:SetOneVsOne(function(): boolean", 1, true)
		expect.truthy(a, "BotService sets the hook at Start")
		expect.truthy(string.find(bot, "return teamSize == 1", a, true), "from teamSize == 1")
	end)
end
