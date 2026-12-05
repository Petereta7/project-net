--!strict
-- R-067: which remotes are unreliable (only RootReport), the RootReport payload's size under the unreliable limit,
-- and Net.luau's getters agree with NetNames (read from the source, since Net needs Roblox services).
-- Mutation sweep (STANDBY, Coder C): 28 hand-written mutants of src/shared/NetNames.luau (the Unreliable entry / extra
-- entries, isUnreliable, className, TAG, each payloadBytes branch and size, the table's key / value / header, the unknown
-- fallback, a dropped / doubled name, the two freezes) against every spec that requires it (NetNames, AutoPositions,
-- HeatMapFeed, Roles, SetCallRules). 18 killed before; the `mutation:` rows below kill 9 more -> 27 of 28. Equivalent (1):
-- isUnreliable as `Unreliable[name] ~= nil` (the table holds only `true`, and it is frozen).

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local NetNames = require("../src/shared/NetNames")
local expect = require("./expect")

local ACTION_REMOTES = {
	"TouchRequest",
	"ActionState",
	"ServeToss",
	"TechniqueRequest",
	"StillpointPick",
	"PracticeCommand",
	"TouchRejected",
	"ActionRejected",
	"BallTrajectory",
	"MatchState",
	"PlayerState",
	"Freeze",
}

return function(test)
	test("R-067: RootReport is unreliable", function()
		expect.equal(NetNames.isUnreliable("RootReport"), true)
		expect.equal(NetNames.className("RootReport"), "UnreliableRemoteEvent")
	end)

	test("R-067: touch / action / state remotes stay reliable", function()
		for _, name in ACTION_REMOTES do
			expect.equal(NetNames.isUnreliable(name), false)
			expect.equal(NetNames.className(name), "RemoteEvent")
		end
	end)

	test("R-067: every unreliable name is a declared remote, and only RootReport is unreliable", function()
		local declared = {}
		for _, name in NetNames.Names do
			expect.equal(declared[name], nil) -- no duplicates
			declared[name] = true
		end
		local count = 0
		for name in NetNames.Unreliable do
			expect.equal(declared[name], true)
			count += 1
		end
		expect.equal(count, 1)
	end)

	test("R-067: a RootReport payload estimates far under the unreliable limit", function()
		local payload = {
			clientTime = 123456.789,
			root = CFrame.new(Vector3.new(-12.5, 9.4, 33.1)) * CFrame.Angles(0.1, 2.3, -0.2),
		}
		local bytes = NetNames.payloadBytes(payload)
		expect.truthy(bytes > 48)
		expect.truthy(bytes * 4 < Config.Net.UnreliableMaxBytes)
	end)

	test("R-067: payloadBytes counts each part", function()
		expect.equal(NetNames.payloadBytes(1), 9)
		expect.equal(NetNames.payloadBytes(true), 2)
		expect.equal(NetNames.payloadBytes("abc"), 8)
		expect.equal(NetNames.payloadBytes(Vector3.zero), 13)
		expect.equal(NetNames.payloadBytes(CFrame.identity), 49)
		expect.equal(NetNames.payloadBytes({}), 5)
		expect.equal(NetNames.payloadBytes({ 1 }), 5 + 9 + 9)
	end)

	test("R-067: Net.luau has one getter per name, of the matching kind", function()
		local source = fs.readFile("src/shared/Net.luau")
		local getters = {}
		for fn, ret, getter, name in
			string.gmatch(source, 'function Net%.(%w+)%(%): (%w+)\n\treturn (%w+)%("(%w+)"%)')
		do
			expect.equal(fn, name)
			getters[name] = true
			if NetNames.isUnreliable(name) then
				expect.equal(ret, "UnreliableRemoteEvent")
				expect.equal(getter, "getUnreliable")
			else
				expect.equal(ret, "RemoteEvent")
				expect.equal(getter, "getRemote")
			end
		end
		for _, name in NetNames.Names do
			expect.equal(getters[name], true)
		end
	end)

	test(
		"mutation: every getter in Net.luau is a declared name (Net.createRemotes makes only the declared ones)",
		function()
			local declared = {}
			for _, name in NetNames.Names do
				declared[name] = true
			end
			local source = fs.readFile("src/shared/Net.luau")
			local count = 0
			for name in string.gmatch(source, 'function Net%.%w+%(%): %w+\n\treturn %w+%("(%w+)"%)') do
				expect.equal(declared[name], true)
				count += 1
			end
			expect.equal(count, #NetNames.Names)
		end
	)

	test("mutation: payloadBytes sizes nil, a buffer, a string key and an unknown type", function()
		expect.equal(NetNames.payloadBytes(nil), 2)
		expect.equal(NetNames.payloadBytes(buffer.create(10)), 1 + 4 + 10)
		expect.equal(NetNames.payloadBytes(buffer.create(0)), 5)
		-- a string key counts as a string (tag + length + bytes), not as a number
		expect.equal(NetNames.payloadBytes({ abc = 1 }), 5 + 8 + 9)
		expect.equal(NetNames.payloadBytes({ a = { b = true } }), 5 + 6 + (5 + 6 + 2))
		expect.equal(NetNames.payloadBytes(function() end), 64)
	end)

	test("mutation: the name list and the unreliable set are frozen", function()
		expect.equal(table.isfrozen(NetNames.Names), true)
		expect.equal(table.isfrozen(NetNames.Unreliable), true)
	end)
end
