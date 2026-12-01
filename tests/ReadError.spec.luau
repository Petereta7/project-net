--!strict
-- R-077 item 1 (tests/ReadError): the read's error model. The pairing (the defending team's last read of the set for
-- that hitter, dropped on a Set / Pass / Dig touch, kept across Block / Spike), the real charge (the hitter's own last
-- jump; grounded = "ground"), the signed error / distance, the 0 / 0.5 / 1 buckets and the summary's quantiles and
-- inside-spread share (edge inclusive), plus mutation rows: each broken variant fails the same checks.

local ReadError = require("./ReadError")
local expect = require("./expect")

local function touch(kind: string): any
	return { ev = "touch", accepted = true, kind = kind }
end

local function read(team: string, hitter: number?, tc: number, contact: { number }?, kind: string?): any
	return {
		ev = "blockplan",
		team = team,
		readTc = tc,
		readContact = contact,
		readKind = kind,
		readHitter = hitter,
	}
end

local function jump(bot: number, charge: number): any
	return { ev = "decision", action = "jump", bot = bot, params = { charge = charge } }
end

local function attack(
	team: string,
	hitter: number,
	t: number,
	contact: { number },
	running: boolean,
	air: boolean
): any
	return {
		ev = "attack",
		team = team,
		hitter = hitter,
		t = t,
		contact = contact,
		running = running,
		airborne = air,
	}
end

type Feed = (p: ReadError.Pairer, e: any) -> (ReadError.Read?, ReadError.Record?)

-- Run `events` through `feed`; the records of the paired attacks in order (a non-paired attack = false).
local function run(feed: Feed, events: { any }): { any }
	local p = ReadError.pairer()
	local out: { any } = {}
	for _, e in events do
		local _, rec = feed(p, e)
		if e.ev == "attack" then
			table.insert(out, rec or false)
		end
	end
	return out
end

-- The scenario every pairing check uses: team B reads team A's hitters 2 and 3.
local SCENE: { any } = {
	-- possession 1: two reads for hitter 2 (the last wins), one for hitter 3, team A's own read (ignored)
	read("B", 2, 4.0, { 0, 16, 10 }, "stand"),
	read("B", 3, 9.0, { 0, 16, 0 }, "run"),
	read("A", 2, 1.0, { 0, 0, 0 }, "run"),
	read("B", 2, 4.1, { 3, 16, 10 }, "stand"),
	jump(5, 1), -- another bot's jump
	jump(2, 0.1),
	touch("Block"), -- a block touch keeps the reads
	attack("A", 2, 4.0, { 0, 16, 10 }, false, true), -- err +0.1, dist 3, charge 0.1 -> "0"
	touch("Spike"),
	-- possession 2: a Set drops every read; hitter 2's attack has no read
	touch("Set"),
	read("B", 3, 7.0, nil, "stand"),
	attack("A", 2, 7.0, { 0, 16, 0 }, false, true),
	-- hitter 3 attacks grounded and running: read 7.0, real 7.05, no contact in the read
	attack("A", 3, 7.05, { 0, 16, 0 }, true, false),
}

-- Every check on SCENE's records; returns nil or the first failure.
local function checks(recs: { any }): string?
	if #recs ~= 3 then
		return "3 attacks"
	end
	local a, b, c = recs[1], recs[2], recs[3]
	if not a then
		return "attack 1 paired"
	end
	if math.abs(a.err - 0.1) > 1e-9 then
		return `attack 1 err {a.err} (the last read for hitter 2, signed read - real)`
	end
	if a.dist == nil or math.abs(a.dist - 3) > 1e-9 then
		return "attack 1 dist 3"
	end
	if a.charge ~= 0.1 or a.bucket ~= "0" then
		return `attack 1 charge {a.charge} (the hitter's own jump)`
	end
	if a.real ~= "stand" or a.readKind ~= "stand" then
		return "attack 1 kinds"
	end
	if b ~= false then
		return "attack 2 has no read (the Set dropped them)"
	end
	if not c or math.abs(c.err + 0.05) > 1e-9 or c.dist ~= nil or c.real ~= "run" or c.bucket ~= "ground" then
		return "attack 3: err -0.05, no dist, run, ground"
	end
	return nil
end

-- The summary checks: |err| == spread is inside (edge inclusive).
local function summaryChecks(rows: { ReadError.Row }): string?
	local all = rows[1]
	if all.label ~= "all" or all.n ~= 4 then
		return "all n 4"
	end
	if all.inside == nil or math.abs(all.inside - 0.75) > 1e-9 then
		return `inside {all.inside} (3 of 4: the edge is inside)`
	end
	return nil
end

local function rec(err: number, real: string, bucket: string, dist: number?): ReadError.Record
	return { err = err, dist = dist, real = real, readKind = real, bucket = bucket, hitter = 1 }
end

local SUMMARY: { ReadError.Record } = {
	rec(0, "stand", "0.5", 1),
	rec(1 / 30, "stand", "0.5", 2), -- exactly the spread: inside
	rec(-1 / 60, "stand", "0", 4),
	rec(0.15, "run", "1", nil),
}

return function(test)
	test("chargeBucket: 0 / 0.5 / 1 cut at 0.25 / 0.75 (lower edge inclusive), nil = ground", function()
		expect.equal(ReadError.chargeBucket(nil), "ground")
		expect.equal(ReadError.chargeBucket(0), "0")
		expect.equal(ReadError.chargeBucket(0.2499), "0")
		expect.equal(ReadError.chargeBucket(0.25), "0.5")
		expect.equal(ReadError.chargeBucket(0.6458), "0.5")
		expect.equal(ReadError.chargeBucket(0.7499), "0.5")
		expect.equal(ReadError.chargeBucket(0.75), "1")
		expect.equal(ReadError.chargeBucket(1), "1")
	end)

	test(
		"pairing: last defending read for the hitter, Set drops, Block / Spike keep, own jump charge",
		function()
			expect.equal(checks(run(ReadError.feed, SCENE)), nil)
		end
	)

	test("a read with no hitter pairs with any hitter of the other team", function()
		local recs = run(ReadError.feed, {
			read("B", nil, 2.0, { 0, 16, 0 }, "stand"),
			attack("A", 4, 2.0, { 0, 16, 0 }, false, true),
			attack("B", 104, 2.0, { 0, 16, 0 }, false, true), -- team B's own read: no pair
		})
		expect.truthy(recs[1] ~= false and recs[1].err == 0)
		expect.equal(recs[1].bucket, "ground", "airborne but no jump seen") -- charge nil
		expect.equal(recs[2], false)
	end)

	test("quantile: nearest rank (ceil(p n)), nil on empty", function()
		expect.equal(ReadError.quantile({}, 0.5), nil)
		expect.equal(ReadError.quantile({ 3, 1, 2 }, 0.5), 2)
		expect.equal(ReadError.quantile({ 4, 1, 3, 2 }, 0.5), 2)
		expect.equal(ReadError.quantile({ 4, 1, 3, 2 }, 0.9), 4)
		expect.equal(ReadError.quantile({ 5 }, 0.9), 5)
	end)

	test("summary: all + kind x bucket rows in order, signed stats, inside share, distances", function()
		local rows = ReadError.summary(SUMMARY, 1 / 30)
		expect.equal(#rows, 1 + #ReadError.KINDS * #ReadError.BUCKETS)
		expect.equal(summaryChecks(rows), nil)
		local all = rows[1]
		expect.near(all.mean :: number, (0 + 1 / 30 - 1 / 60 + 0.15) / 4)
		expect.near(all.p50 :: number, 0) -- sorted -1/60, 0, 1/30, 0.15 -> rank 2
		expect.near(all.p90 :: number, 0.15)
		expect.near(all.absP90 :: number, 0.15)
		expect.near(all.distP50 :: number, 2)
		expect.near(all.distP90 :: number, 4)
		expect.equal(rows[2].label, "stand charge 0")
		expect.equal(rows[2].n, 1)
		expect.near(rows[2].p50 :: number, -1 / 60)
		expect.equal(rows[3].label, "stand charge 0.5")
		expect.equal(rows[3].n, 2)
		expect.near(rows[3].inside :: number, 1)
		expect.equal(rows[8].label, "run charge 1")
		expect.equal(rows[8].n, 1)
		expect.equal(rows[8].inside, 0)
		expect.equal(rows[8].distP50, nil)
		expect.equal(rows[9].label, "run charge ground")
		expect.equal(rows[9].n, 0)
		expect.equal(rows[9].p50, nil)
		expect.equal(rows[9].inside, nil)
		local line = ReadError.format(rows[3])
		expect.truthy(string.find(line, "stand charge 0.5", 1, true) ~= nil, line)
		expect.truthy(string.find(line, "inside +-spread 100 %", 1, true) ~= nil, line)
		expect.truthy(string.find(ReadError.format(rows[9]), "p50   n/a", 1, true) ~= nil)
	end)

	test("mutation: each broken pairer fails the pairing checks", function()
		-- (a) reads kept across a Set (attack 2 pairs with a stale read)
		local keepAcrossSet: Feed = function(p, e)
			if e.ev == "touch" then
				return nil, nil
			end
			return ReadError.feed(p, e)
		end
		expect.truthy(checks(run(keepAcrossSet, SCENE)) ~= nil, "keep across Set")
		-- (b) the first read instead of the last
		local firstRead: Feed = function(p, e)
			if e.ev == "blockplan" then
				local list = p.reads[e.team]
				if list and #list > 0 then
					for _, r in list do
						if r.hitter == e.readHitter then
							return nil, nil -- drop later reads of the same hitter
						end
					end
				end
			end
			return ReadError.feed(p, e)
		end
		expect.truthy(checks(run(firstRead, SCENE)) ~= nil, "first read")
		-- (c) the last jump of any bot as the hitter's charge
		local anyJump: Feed = function(p, e)
			local read, r = ReadError.feed(p, e)
			if e.ev == "decision" and e.action == "jump" then
				p.jumps[-1] = e.params.charge
			end
			if r and e.airborne then
				r.charge = p.jumps[-1]
				r.bucket = ReadError.chargeBucket(r.charge)
			end
			return read, r
		end
		-- SCENE's last jump before attack 1 is the hitter's own; reorder so another bot jumps after it
		local scene2 = table.clone(SCENE)
		scene2[5], scene2[6] = scene2[6], scene2[5]
		expect.equal(checks(run(ReadError.feed, scene2)), nil, "the real pairer: own jump wins in any order")
		expect.truthy(checks(run(anyJump, scene2)) ~= nil, "any bot's jump")
		-- (d) unsigned error (|read - real|)
		local unsigned: Feed = function(p, e)
			local read, r = ReadError.feed(p, e)
			if r then
				r.err = math.abs(r.err)
			end
			return read, r
		end
		expect.truthy(checks(run(unsigned, SCENE)) ~= nil, "unsigned")
	end)

	test("mutation: a strict spread edge (|err| < spread) fails the summary check", function()
		local function strictRow(recs: { ReadError.Record }, spread: number): ReadError.Row
			local row = ReadError.row("all", recs, spread)
			local inside = 0
			for _, r in recs do
				if math.abs(r.err) < spread then
					inside += 1
				end
			end
			row.inside = inside / #recs
			return row
		end
		local rows = ReadError.summary(SUMMARY, 1 / 30)
		rows[1] = strictRow(SUMMARY, 1 / 30)
		expect.truthy(summaryChecks(rows) ~= nil)
	end)
end
