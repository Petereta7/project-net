--!strict
-- R-141: the feint's blocker clearance (TouchService.blockerTops -> TouchMath.feintBlockerTops) used to gate each human
-- blocker on PlayerStateService:IsBlocking, the flag when the request *arrives*, while the root / airborne came from
-- the rewound sample at the contact time t. Fix: the held flag is read at t through stampedFlag (HistoryStamp.stampFlag),
-- the same read BlockResolve's heldAt uses.
-- Model: a human blocker's client-stamped block reports (the RootReport flags) and the server's own flag, which turns
-- true / false one one-way latency after each change (the ActionState). The feint contact is at T, the request arrives
-- at T + 0.15. Rows: held 0.05 s after T -> not in tops; held at T, released before the arrival -> in tops; a bot (the
-- server's exact flag) unchanged; filters. Mutation (the flag at the arrival) -> the first two rows go red. Source rows:
-- blockerTops reads stampedFlag(other, t, "blockHeld", ...) and no IsBlocking.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local HistoryStamp = require("../src/shared/HistoryStamp")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local T = 10.0 -- the feint contact (server game time)
local ARRIVAL = T + 0.15 -- the TouchRequest arrives
local LATENCY = 0.05 -- one way: an ActionState change reaches the server this much later
local TOL = Config.Net.MaxRewind
local HITTER_SIDE = -1 -- the hitter's court (X < 0)

-- A blocker on side +1, airborne, at the net, facing the hitter.
local ROOT = CFrame.lookAt(Vector3.new(1, 6, 0), Vector3.new(-1, 6, 0))

-- The block is held over [on, off) on the client's clock (reports stamped with that time).
type Timeline = { on: number, off: number }

local function reportedAt(tl: Timeline, t: number): boolean
	return t >= tl.on and t < tl.off
end

-- The server's own flag (PlayerStateService's IsBlocking / the history's blockHeld): each change lands LATENCY late.
local function serverAt(tl: Timeline, t: number): boolean
	return t >= tl.on + LATENCY and t < tl.off + LATENCY
end

-- stampedFlag's human path at t (TouchService: RootReportService:FlagsAt + serverFlagWithin over +-tolerance).
local function stampedAt(tl: Timeline, t: number): boolean
	return HistoryStamp.stampFlag(reportedAt(tl, t), serverAt(tl, t), function()
		-- the server flag true at any sample within [t - tol, t + tol] (sampled every 1/60 s)
		local s = t - TOL
		while s <= t + TOL + 1e-9 do
			if serverAt(tl, s) then
				return true
			end
			s += 1 / 60
		end
		return false
	end)
end

type Read = "t" | "arrival"

local function candidate(heldAtT: boolean): TouchMath.FeintBlocker
	return { root = ROOT, airborne = true, heldAtT = heldAtT, hitbox = 1, lean = 0 }
end

-- The fixed read ("t") or the old one ("arrival" = IsBlocking when the request arrives): the mutation.
local function humanTops(tl: Timeline, read: Read): { number }
	local held = if read == "t" then stampedAt(tl, T) else serverAt(tl, ARRIVAL)
	return TouchMath.feintBlockerTops({ candidate(held) }, HITTER_SIDE)
end

local ROWS: { { name: string, tl: Timeline, want: number } } = {
	{ name = "held 0.05 s after the contact", tl = { on = T + 0.05, off = math.huge }, want = 0 },
	{
		name = "held at the contact, released before the arrival",
		tl = { on = T - 0.3, off = T + 0.05 },
		want = 1,
	},
	{ name = "held throughout", tl = { on = T - 0.3, off = math.huge }, want = 1 },
	{ name = "never held", tl = { on = math.huge, off = math.huge }, want = 0 },
}

local function blockerTopsSource(): string
	local src = fs.readFile("src/server/Services/TouchService.luau")
	local a = string.find(src, "local function blockerTops", 1, true)
	assert(a, "blockerTops not found")
	local b = string.find(src, "\nend\n", a, true)
	assert(b, "blockerTops end not found")
	return string.sub(src, a, b)
end

return function(test)
	for _, row in ROWS do
		test(`R-141 feint tops read the held flag at t: {row.name}`, function()
			local tops = humanTops(row.tl, "t")
			expect.equal(#tops, row.want, row.name)
			if row.want == 1 then
				expect.near(tops[1], TouchMath.blockTopY(ROOT, 1, 0), 1e-9, "the box top at t")
			end
		end)
	end

	test("R-141 mutation: the flag at the arrival turns the first two rows red", function()
		local red = 0
		for i = 1, 2 do
			local row = ROWS[i]
			if #humanTops(row.tl, "arrival") ~= row.want then
				red += 1
			end
		end
		expect.equal(red, 2, "both timing rows disagree under the arrival read")
		-- and the two reads agree when nothing changes between t and the arrival
		for i = 3, 4 do
			expect.equal(#humanTops(ROWS[i].tl, "arrival"), ROWS[i].want, ROWS[i].name)
		end
	end)

	test("R-141 bot blocker unchanged: the server's exact flag at t", function()
		-- stampedFlag's bot path returns the sample's blockHeld at t
		expect.equal(#TouchMath.feintBlockerTops({ candidate(true) }, HITTER_SIDE), 1, "bot held at t")
		expect.equal(#TouchMath.feintBlockerTops({ candidate(false) }, HITTER_SIDE), 0, "bot not held at t")
	end)

	test("R-141 feintBlockerTops filters: airborne, net range, side, sample", function()
		local function tops(c: TouchMath.FeintBlocker): number
			return #TouchMath.feintBlockerTops({ c }, HITTER_SIDE)
		end
		expect.equal(
			tops({ root = ROOT, airborne = false, heldAtT = true, hitbox = 1, lean = 0 }),
			0,
			"grounded"
		)
		local far = CFrame.new(Config.Block.MaxNetDistance + 1, 6, 0)
		expect.equal(
			tops({ root = far, airborne = true, heldAtT = true, hitbox = 1, lean = 0 }),
			0,
			"out of range"
		)
		local own = CFrame.lookAt(Vector3.new(-1, 6, 0), Vector3.new(1, 6, 0))
		expect.equal(
			tops({ root = own, airborne = true, heldAtT = true, hitbox = 1, lean = 0 }),
			0,
			"hitter's side"
		)
		expect.equal(
			tops({ root = nil, airborne = true, heldAtT = true, hitbox = 1, lean = 0 }),
			0,
			"no sample"
		)
		local big = TouchMath.feintBlockerTops(
			{ { root = ROOT, airborne = true, heldAtT = true, hitbox = 1.5, lean = 0 } },
			HITTER_SIDE
		)
		expect.near(big[1], TouchMath.blockTopY(ROOT, 1.5, 0), 1e-9, "Zone hitbox passed through")
		local leaned = TouchMath.feintBlockerTops(
			{ { root = ROOT, airborne = true, heldAtT = true, hitbox = 1, lean = 1 } },
			HITTER_SIDE
		)
		expect.near(leaned[1], TouchMath.blockTopY(ROOT, 1, 1), 1e-9, "lean passed through (R-087)")
	end)

	test("R-141 source: blockerTops reads stampedFlag at t, never IsBlocking", function()
		local body = blockerTopsSource()
		expect.truthy(
			string.find(body, 'stampedFlag(other, t, "blockHeld", s.blockHeld)', 1, true),
			"held flag stamped at t"
		)
		expect.equal(string.find(body, "IsBlocking", 1, true), nil, "no arrival-time flag")
		expect.truthy(
			string.find(body, "TouchMath.feintBlockerTops(", 1, true),
			"goes through the pure helper"
		)
	end)
end
