--!strict
-- T-087 step 3 (A-063): replay animation checkpoints. A seek = restore the nearest checkpoint + step forward, which must
-- equal continuous play from frame 1 for any seek order; plus the CharState snapshot-list lint.

local fs = require("@lune/fs")
local AnimCheckpoint = require("../src/shared/AnimCheckpoint")
local expect = require("./expect")

local BODY_ANIMATOR = "src/client/Controllers/BodyAnimator.luau"

-- A stub rig world with long, path-dependent memory (like the R-020 planted feet): each rig keeps a running sum, a
-- ring of its last 40 inputs, a nested edge table, an alias (`from` = `out`), a shared frozen pose, and a "joint"
-- held outside the state that the step reads back (like Motor6D.Transform).
local FROZEN_POSE = table.freeze({ Waist = 1 })
local FRAMES = 200
local PREROLL_FRAMES = 30

type Rig = {
	acc: number,
	ring: { number },
	edge: { n: number },
	out: { v: number },
	from: { v: number }?,
	pose: any,
}
type Snap = { rigs: { Rig }, joints: { number } }
local FIELDS = { "acc", "ring", "edge", "out", "from", "pose" }

local function world(frames: number)
	local w = { rigs = {} :: { Rig }, joints = {} :: { number }, frames = frames }
	local function fresh(): Rig
		return { acc = 0, ring = {}, edge = { n = 0 }, out = { v = 0 }, from = nil, pose = FROZEN_POSE }
	end
	function w.reset()
		for i = 1, 3 do
			w.rigs[i] = fresh()
			w.joints[i] = 0
		end
	end
	function w.step(k: number)
		for i, st in w.rigs do
			local input = math.sin(k * 0.37 + i) * 10
			st.acc = st.acc * 0.995 + input + w.joints[i] * 0.01
			table.insert(st.ring, input)
			if #st.ring > 40 then
				table.remove(st.ring, 1)
			end
			if k % 17 == i then
				st.edge.n += 1
			end
			st.out.v = st.acc + #st.ring
			st.from = if k % 5 == 0 then st.out else st.from
			w.joints[i] = w.joints[i] * 0.9 + st.out.v
		end
	end
	function w.capture(): Snap
		local snap: Snap = { rigs = {}, joints = table.clone(w.joints) }
		for i, st in w.rigs do
			snap.rigs[i] = AnimCheckpoint.capture(st :: any, FIELDS) :: any
		end
		return snap
	end
	function w.apply(snap: Snap)
		for i, st in w.rigs do
			AnimCheckpoint.apply(st :: any, snap.rigs[i] :: any, FIELDS)
		end
		w.joints = table.clone(snap.joints)
	end
	-- a fingerprint of everything the next step reads
	function w.key(): string
		local parts = {}
		for i, st in w.rigs do
			table.insert(
				parts,
				string.format(
					"%d:%.17g|%s|%d|%.17g|%s|%.17g",
					i,
					st.acc,
					table.concat(st.ring, ","),
					st.edge.n,
					st.out.v,
					if st.from == nil then "nil" elseif st.from == st.out then "alias" else "other",
					w.joints[i]
				)
			)
		end
		return table.concat(parts, ";")
	end
	w.reset()
	return w
end

local function hooksFor(w: any): AnimCheckpoint.Hooks<Snap>
	return {
		frames = w.frames,
		step = w.step,
		reset = w.reset,
		capture = w.capture,
		apply = w.apply,
		prerollStart = function(k: number): number
			return math.max(1, k - PREROLL_FRAMES)
		end,
	}
end

-- continuous play from frame 1: the reference fingerprint per frame
local function reference(frames: number): { string }
	local w = world(frames)
	local ref = {}
	for k = 1, frames do
		w.step(k)
		ref[k] = w.key()
	end
	return ref
end

local function lcg(seed: number): () -> number
	local s = seed
	return function(): number
		s = (s * 1103515245 + 12345) % 2147483648
		return s / 2147483648
	end
end

-- The CharState type's field names (`type CharState = { ... }` in the source text).
local function typeFields(src: string): { [string]: boolean }
	local body = string.match(src, "\ntype CharState = (%b{})")
	assert(body, "type CharState not found")
	local out = {}
	for line in string.gmatch(body, "[^\n]+") do
		local name = string.match(line, "^%s*([%a_][%w_]*)%s*:")
		if name then
			out[name] = true
		end
	end
	return out
end

-- The checkpoint field lists between the AnimCheckpoint:fields markers: CHECKPOINT_FIELDS + the "shared" comment.
local function listedFields(src: string): ({ [string]: boolean }, { [string]: boolean })
	local block = string.match(src, "%-%- AnimCheckpoint:fields%-begin(.-)%-%- AnimCheckpoint:fields%-end")
	assert(block, "AnimCheckpoint:fields markers not found")
	local copied, shared = {}, {}
	local list = string.match(block, "CHECKPOINT_FIELDS = (%b{})")
	assert(list, "CHECKPOINT_FIELDS not found")
	for name in string.gmatch(list, '"([%a_][%w_]*)"') do
		copied[name] = true
	end
	local sharedLine = string.match(block, "%-%- shared[^:]*:([^\n]*)")
	assert(sharedLine, "shared comment line not found")
	for name in string.gmatch(sharedLine, "[%a_][%w_]*") do
		shared[name] = true
	end
	return copied, shared
end

-- Lint result: a list of problems (empty = every field is in exactly one list, and nothing extra is listed).
local function lint(src: string): { string }
	local fields = typeFields(src)
	local copied, shared = listedFields(src)
	local problems = {}
	for name in fields do
		if copied[name] and shared[name] then
			table.insert(problems, `{name} is both copied and shared`)
		elseif not copied[name] and not shared[name] then
			table.insert(problems, `{name} is in no checkpoint list`)
		end
	end
	for name in copied do
		if not fields[name] then
			table.insert(problems, `{name} is listed but not a CharState field`)
		end
	end
	for name in shared do
		if not fields[name] then
			table.insert(problems, `shared {name} is not a CharState field`)
		end
	end
	table.sort(problems)
	return problems
end

return function(test)
	test("copy: deep for plain tables, frozen / memo tables shared, aliasing and metatables kept", function()
		local pose = { a = 1 }
		local mt = {
			__index = function()
				return 7
			end,
		}
		local inner = setmetatable({ x = 1 }, mt)
		local src =
			{ pose = pose, frozen = FROZEN_POSE, a = inner, b = inner, n = 3, v = Vector3.new(1, 2, 3) }
		local out = AnimCheckpoint.copy(src, AnimCheckpoint.sharedMemo({ pose }))
		expect.truthy(out ~= src, "a new table")
		expect.equal(out.pose, pose, "memo-seeded table shared")
		expect.equal(out.frozen, FROZEN_POSE, "frozen table shared")
		expect.truthy(out.a ~= inner, "plain table copied")
		expect.equal(out.a, out.b, "aliasing kept inside one copy")
		expect.equal(getmetatable(out.a), mt, "metatable kept")
		expect.equal(out.a.missing, 7)
		expect.equal(out.v, src.v)
		inner.x = 99
		expect.equal(out.a.x, 1, "the copy is independent of later changes")
	end)

	test(
		"capture / apply: one memo across fields (output alias), nil fields assigned, snapshot stays pristine",
		function()
			local out = { v = 1 }
			local st: { [string]: any } = { out = out, from = out, edge = { n = 2 }, gone = nil }
			local snap = AnimCheckpoint.capture(st, { "out", "from", "edge", "gone" })
			expect.equal(snap.out, snap.from, "alias kept across fields")
			st.out.v = 50
			st.edge.n = 9
			st.gone = { 1 }
			AnimCheckpoint.apply(st, snap, { "out", "from", "edge", "gone" })
			expect.equal(st.out.v, 1)
			expect.equal(st.edge.n, 2)
			expect.equal(st.gone, nil, "a nil field is restored as nil")
			expect.equal(st.out, st.from, "alias restored")
			expect.truthy(st.out ~= snap.out, "applied state does not share the snapshot's tables")
			st.out.v = 77
			expect.equal(snap.out.v, 1, "the snapshot is not modified by later steps")
		end
	)

	test("plan: forward / restore / preroll decisions (table)", function()
		local w = world(FRAMES)
		local d = AnimCheckpoint.driver(hooksFor(w), 15)
		-- nothing stored: frame 20 is inside the first pre-roll window of frame 1 -> restore from the reset state
		local p, from = AnimCheckpoint.plan(d, 20)
		expect.equal(p, "restore")
		expect.equal(from, 0)
		-- frame 120 with no checkpoints: the old pre-roll path
		p, from = AnimCheckpoint.plan(d, 120)
		expect.equal(p, "preroll")
		expect.equal(from, 90)
		AnimCheckpoint.show(d, 120)
		expect.equal(d.canonical, false)
		-- non-canonical forward inside its pre-roll window stays forward
		p = AnimCheckpoint.plan(d, 125)
		expect.equal(p, "forward")
		-- a jump back from a non-canonical frame to 10 -> restore (reset) and step
		AnimCheckpoint.show(d, 10)
		expect.equal(d.canonical, true)
		p, from = AnimCheckpoint.plan(d, 40)
		expect.equal(p, "forward")
		expect.equal(from, 10)
		AnimCheckpoint.show(d, 40) -- stores 15 and 30
		expect.equal(d.count, 2)
		-- back to 33: nearest checkpoint 30 -> restore
		p, from = AnimCheckpoint.plan(d, 33)
		expect.equal(p, "restore")
		expect.equal(from, 30)
		-- the same frame -> none
		AnimCheckpoint.show(d, 33)
		p = AnimCheckpoint.plan(d, 33)
		expect.equal(p, "none")
		-- forward from 33 to 46: checkpoint 45 not stored, 30 is nearest; stepping on (13) is cheaper than restore (16)
		p, from = AnimCheckpoint.plan(d, 46)
		expect.equal(p, "forward")
		expect.equal(from, 33)
	end)

	test(
		"plan: a long skip from a canonical frame takes the pre-roll path, not hundreds of forward steps",
		function()
			local w = world(FRAMES)
			local d = AnimCheckpoint.driver(hooksFor(w), 15)
			AnimCheckpoint.show(d, 1)
			expect.equal(d.canonical, true)
			local p, from = AnimCheckpoint.plan(d, 160)
			expect.equal(p, "preroll", "Studio: 531 forward frames = 367 ms in one render frame")
			expect.equal(from, 130)
			-- a short step on stays forward (inside the pre-roll window)
			p, from = AnimCheckpoint.plan(d, 25)
			expect.equal(p, "forward")
			expect.equal(from, 1)
			local before = d.steps
			AnimCheckpoint.show(d, 160)
			expect.equal(d.steps - before, 31, "the pre-roll cost, not 159")
		end
	)

	test(
		"after the warm-up: every seek order equals continuous play, and steps <= every - 1 frames",
		function()
			local ref = reference(FRAMES)
			for _, every in { 1, 7, 15 } do
				local w = world(FRAMES)
				local d = AnimCheckpoint.driver(hooksFor(w), every)
				expect.equal(
					AnimCheckpoint.warm(d, function()
						return true
					end),
					true
				)
				expect.equal(d.count, math.floor(FRAMES / every))
				local rnd = lcg(every * 31 + 5)
				for _ = 1, 300 do
					local k = 1 + math.floor(rnd() * FRAMES)
					local before = d.steps
					AnimCheckpoint.show(d, k)
					expect.equal(w.key(), ref[k], `every {every}, frame {k}`)
					expect.truthy(
						d.steps - before <= math.max(every - 1, 1),
						`seek cost {d.steps - before} at {k}`
					)
					expect.equal(d.canonical, true)
				end
			end
		end
	)

	test(
		"mutation check: the old pre-roll-only seek is NOT continuous play (the stub's memory is real)",
		function()
			local ref = reference(FRAMES)
			local w = world(FRAMES)
			w.reset()
			for j = 120 - PREROLL_FRAMES, 120 do
				w.step(j)
			end
			expect.truthy(w.key() ~= ref[120], "pre-roll state differs from continuous play")
			-- and restore without the joint value (a capture that misses outside state) differs too
			local d = AnimCheckpoint.driver(hooksFor(w), 15)
			AnimCheckpoint.warm(d, function()
				return true
			end)
			local snap = d.points[60] :: Snap
			snap.joints[1] += 1
			AnimCheckpoint.show(d, 61)
			expect.truthy(w.key() ~= ref[61], "a wrong joint in the checkpoint shows up")
		end
	)

	test(
		"budgeted warm-up: random seeks interleaved with partial warms; display kept; non-canonical re-shown",
		function()
			local ref = reference(FRAMES)
			local w = world(FRAMES)
			local d = AnimCheckpoint.driver(hooksFor(w), 15)
			local rnd = lcg(99)
			local calls = 0
			local exactAfterDone = 0
			while true do
				local k = 1 + math.floor(rnd() * FRAMES)
				AnimCheckpoint.show(d, k)
				if d.canonical then
					expect.equal(w.key(), ref[k], `canonical frame {k}`)
				end
				local shownKey = w.key()
				local n = 0
				local done = AnimCheckpoint.warm(d, function()
					n += 1
					return n < 6 -- 6 frames per call
				end)
				calls += 1
				-- the display is either unchanged, or (re-shown exactly) the continuous pose
				if d.canonical then
					expect.equal(w.key(), ref[d.shown :: number], "after warm: shown frame exact")
				else
					expect.equal(w.key(), shownKey, "after warm: display untouched")
				end
				if done then
					exactAfterDone += 1
					if exactAfterDone > 20 then
						break
					end
				end
				expect.truthy(calls < 500, "warm-up terminates")
			end
			expect.equal(d.count, math.floor(FRAMES / 15))
			expect.equal(d.warmDone, true)
		end
	)

	test(
		"warm-up with forward play: frames played canonically are not re-stepped, short tracks finish",
		function()
			local w = world(FRAMES)
			local d = AnimCheckpoint.driver(hooksFor(w), 15)
			for k = 1, 100 do
				AnimCheckpoint.show(d, k)
			end
			expect.equal(d.count, 6)
			local before = d.steps
			AnimCheckpoint.warm(d, function()
				return true
			end)
			-- cursor skipped 15..90 and stepped 91..195 only
			expect.equal(d.steps - before, 195 - 90)
			local tiny = AnimCheckpoint.driver(hooksFor(world(10)), 15)
			expect.equal(
				AnimCheckpoint.warm(tiny, function()
					return true
				end),
				true
			)
			expect.equal(tiny.count, 0)
			local empty = AnimCheckpoint.driver(hooksFor(world(0)), 15)
			expect.equal(empty.warmDone, true)
		end
	)

	test(
		"extend (buffered start): a track that grows while it plays keeps every checkpoint exact; seeks = continuous play",
		function()
			local ref = reference(FRAMES)
			for _, every in { 1, 7, 15 } do
				local w = world(FRAMES)
				local hooks = hooksFor(w)
				hooks.frames = 50 -- the first chunks: 50 frames in
				local d = AnimCheckpoint.driver(hooks, every)
				local rnd = lcg(every * 17 + 3)
				local avail = 50
				while true do
					-- play / seek inside what is in, with budgeted warm-ups between
					for _ = 1, 40 do
						local k = 1 + math.floor(rnd() * avail)
						AnimCheckpoint.show(d, k)
						if d.canonical then
							expect.equal(w.key(), ref[k], `every {every}, avail {avail}, frame {k}`)
						end
						local left = 3
						AnimCheckpoint.warm(d, function()
							left -= 1
							return left > 0
						end)
					end
					if avail == FRAMES then
						break
					end
					local before = d.count
					avail = math.min(FRAMES, avail + 37)
					AnimCheckpoint.extend(d, avail)
					expect.equal(d.count, before, "extend keeps the stored checkpoints")
					expect.equal(d.warmDone, false, "the warm-up resumes for the new frames")
				end
				expect.equal(
					AnimCheckpoint.warm(d, function()
						return true
					end),
					true
				)
				expect.equal(d.count, math.floor(FRAMES / every), "every grid frame of the whole track")
				for k = 1, FRAMES do
					AnimCheckpoint.show(d, k)
					expect.equal(w.key(), ref[k], `every {every}, after the download, frame {k}`)
				end
				-- no change / shrinking
				AnimCheckpoint.extend(d, FRAMES)
				expect.equal(d.warmDone, true, "same length: still warm")
				expect.equal(
					pcall(function()
						AnimCheckpoint.extend(d, FRAMES - 1)
					end),
					false,
					"a track only grows"
				)
			end
		end
	)

	test("lint: every BodyAnimator CharState field is in exactly one checkpoint list", function()
		local src = fs.readFile(BODY_ANIMATOR)
		local problems = lint(src)
		expect.equal(#problems, 0, table.concat(problems, "; "))
		-- mutation checks: a new field the list forgot, and a stale listed name, are both caught
		local added = string.gsub(src, "\ttakeoffY: number,", "\ttakeoffY: number,\n\tnewThing: number,", 1)
		expect.equal(lint(added)[1], "newThing is in no checkpoint list")
		local stale = string.gsub(src, '\t"lastSpikeAt",\n', '\t"lastSpikeAt",\n\t"oldThing",\n', 1)
		expect.equal(lint(stale)[1], "oldThing is listed but not a CharState field")
	end)
end
