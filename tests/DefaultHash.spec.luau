--!strict
-- T-160 item 1 (O2, docs/handbook/03): the stale-hash gate (tests/DefaultHash; IO tools/DefaultHashIO, CLI
-- tools/default_hash, printed by tools/check_all). Warnings only.
local fs = require("@lune/fs")
local DefaultHash = require("./DefaultHash")
local SimSweep = require("./SimSweep")
local expect = require("./expect")

local K1 = string.rep("a", 64)
local K4 = string.rep("b", 64)
local OTHER = string.rep("c", 64)

local function rec(): DefaultHash.Record
	return {
		hash = "177f502c",
		sha = "e6fbedf8",
		phases = 1,
		key = K1,
		files = {
			["f src/shared/Config.luau"] = "h1",
			["f src/shared/BotBrain.luau"] = "h2",
			["f tools/match_record.luau"] = "h3",
			["t src/shared/data"] = "h4",
		},
	}
end

local function now(
	keys: { [number]: string },
	files: { [string]: string }?,
	found: DefaultHash.Found?
): DefaultHash.Now
	return { keys = keys, files = files or rec().files, off = nil, found = found }
end

return function(test)
	test("T-160 O2: the default sweep is sim_sweep --matches 60 --seed0 8500 --length set", function()
		local o, err = SimSweep.parseArgs(DefaultHash.ARGS)
		expect.truthy(o, err)
		local opts = o :: SimSweep.Options
		expect.equal(opts.matches, 60)
		expect.equal(opts.seed0, 8500)
		expect.equal(opts.length, "set")
		expect.equal(opts.params, nil)
		expect.equal(#opts.extra, 1) -- only the default crn=, which sim_sweep always passes on
		expect.truthy(string.match(opts.extra[1], "^crn="), opts.extra[1])
		expect.equal(DefaultHash.PHASES[1], 4, "the phase-standard baseline first")
	end)

	test("T-160 O2: the record round-trips; malformed records say why", function()
		local r = rec()
		local back, why = DefaultHash.decode(DefaultHash.encode(r))
		expect.truthy(back, why)
		local b = back :: DefaultHash.Record
		expect.equal(b.hash, r.hash)
		expect.equal(b.sha, r.sha)
		expect.equal(b.phases, 1)
		expect.equal(b.key, K1)
		expect.equal(b.files["t src/shared/data"], "h4")
		expect.equal(#DefaultHash.changedFiles(r.files, b.files), 0)
		local crlf = string.gsub(DefaultHash.encode(r), "\n", "\r\n")
		expect.truthy(DefaultHash.decode(crlf), "CRLF record")
		local bad = {
			{ "sha x\nphases 1\nkey " .. K1, "hash" },
			{ "hash 177f502c\nsha x\nphases 1", "key" },
			{ "hash 177f502c\nsha x\nkey " .. K1, "phases" },
			{ "hash 177f502c\nsha x\nphases 1\nkey " .. K1 .. "\nwhat is this", "bad line" },
			{ "hash nothex!\nsha x\nphases 1\nkey " .. K1, "hash" },
		}
		for _, row in bad do
			local ok, w = DefaultHash.decode(row[1])
			expect.equal(ok, nil, row[1])
			expect.truthy(w and string.find(w, row[2], 1, true), `{row[1]}: {w}`)
		end
	end)

	test(
		"T-160 O2: filesOf keeps the manifest's file / tree lines; changedFiles names changed / new / gone",
		function()
			local m = DefaultHash.filesOf({
				"simcache-1",
				"seeds 8500-8559",
				"p0 run tools/match_record dir=<DIR>",
				"f src/shared/Config.luau h1",
				"t src/shared/data h4",
			})
			expect.equal(m["f src/shared/Config.luau"], "h1")
			expect.equal(m["t src/shared/data"], "h4")
			local n = 0
			for _ in m do
				n += 1
			end
			expect.equal(n, 2)
			local after = table.clone(rec().files)
			after["f src/shared/Config.luau"] = "h1x"
			after["f src/shared/New.luau"] = "h9"
			after["f tools/match_record.luau"] = nil
			after["t src/shared/data"] = "h4x"
			expect.equal(
				table.concat(DefaultHash.changedFiles(rec().files, after), ", "),
				"src/shared/Config.luau, src/shared/New.luau (new), src/shared/data/, tools/match_record.luau (gone)"
			)
		end
	)

	test("T-160 O2: the verdict: same / refresh / moved / unknown / no record / no key", function()
		-- same inputs as recorded: no warning, no sim needed
		local v = DefaultHash.verdict(rec(), nil, now({ [4] = K4, [1] = K1 }))
		-- Mutation (T-160, seen): compare now.keys[4] (not keys[rec.phases]) and this row reads "unknown" + warns.
		expect.equal(v.state, "same")
		expect.equal(v.warn, false)
		expect.equal(
			v.lines[1],
			"[check_all] default hash: 177f502c -> 177f502c (sim inputs unchanged since e6fbedf8)"
		)

		local changed = table.clone(rec().files)
		changed["f src/shared/Config.luau"] = "h1x"
		-- inputs changed, a cached sweep of this tree has the same hash: a note, no warning
		v = DefaultHash.verdict(
			rec(),
			nil,
			now({ [4] = OTHER, [1] = OTHER }, changed, { hash = "177f502c", phases = 4, dir = "D:/sweeps/x" })
		)
		expect.equal(v.state, "refresh")
		expect.equal(v.warn, false)
		expect.truthy(
			string.find(
				v.lines[1],
				"177f502c -> 177f502c (sim inputs changed: src/shared/Config.luau;",
				1,
				true
			),
			v.lines[1]
		)

		-- a cached sweep of this tree has another hash: loud warning
		v = DefaultHash.verdict(
			rec(),
			nil,
			now({ [4] = OTHER, [1] = OTHER }, changed, { hash = "9d1e0f00", phases = 1, dir = "D:/sweeps/y" })
		)
		expect.equal(v.state, "moved")
		expect.equal(v.warn, true)
		expect.truthy(
			string.find(
				v.lines[1],
				"[check_all] WARN default hash: 177f502c -> 9d1e0f00  !!! THE DEFAULT HASH MOVED",
				1,
				true
			),
			v.lines[1]
		)
		expect.truthy(string.find(v.lines[2], "rule O2", 1, true), v.lines[2])

		-- changed and unmeasured: warning with the files named
		v = DefaultHash.verdict(rec(), nil, now({ [4] = OTHER, [1] = OTHER }, changed, nil))
		expect.equal(v.state, "unknown")
		expect.equal(v.warn, true)
		expect.truthy(string.find(v.lines[1], "177f502c -> ?", 1, true), v.lines[1])
		expect.truthy(string.find(v.lines[1], "unmeasured: src/shared/Config.luau", 1, true), v.lines[1])
		expect.truthy(string.find(v.lines[2], "tools/default_hash", 1, true), v.lines[2])

		-- more than MAX_FILES changed: the rest counted
		local many = table.clone(rec().files)
		for i = 1, 8 do
			many[`f src/shared/M{i}.luau`] = "x"
		end
		v = DefaultHash.verdict(rec(), nil, now({ [1] = OTHER }, many, nil))
		expect.truthy(string.find(v.lines[1], "+ 2 more", 1, true), v.lines[1])

		-- no record / no key: a note, no warning
		v = DefaultHash.verdict(nil, "tools/default_hash.txt missing", now({ [1] = K1 }))
		expect.equal(v.state, "norecord")
		expect.equal(v.warn, false)
		local off = now({})
		off.off = "dynamic require in the sim's closure: x"
		v = DefaultHash.verdict(rec(), nil, off)
		expect.equal(v.state, "off")
		expect.equal(v.warn, false)
		expect.truthy(string.find(v.lines[1], "-> ? (no sim input key: dynamic require", 1, true), v.lines[1])
	end)

	test("T-160 O2: the committed record decodes and names a 60 x set default run", function()
		local r, why = DefaultHash.decode(fs.readFile(DefaultHash.RECORD))
		expect.truthy(r, why)
		local rr = r :: DefaultHash.Record
		expect.equal(#rr.hash, 8)
		expect.truthy(
			rr.files["f tools/match_record.luau"] and rr.files["f src/shared/Config.luau"],
			"manifest"
		)
	end)
end
