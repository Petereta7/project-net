--!strict
-- R-067: which remotes are unreliable (only RootReport), the RootReport payload's size under the unreliable limit,
-- and Net.luau's getters agree with NetNames (read from the source, since Net needs Roblox services).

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
end
