--!strict
-- T-139 static read: per-frame writes that are skipped when nothing changed (behaviour-neutral fixes).
--   * CameraController writes rayParams.FilterDescendantsInstances only when the excluded list changes
--     (CameraMath.sameList).
--   * HitboxVisualizer writes a hidden hitbox part's Parent only when it is not already nil.
-- T-139 suspect 10 (client steady writes):
--   * BotLocomotion.drive takes plain arguments (no weights / speeds tables per bot per frame), skips AdjustWeight only
--     when the fade has finished at that weight (LocomotionMath.weightSettled) and AdjustSpeed when the speed is equal;
--     the walk / run blend comes from LocomotionMath.blendValues (no table), equal to LocomotionMath.blend.
--   * BotLocomotion.step and FreezeController.blendBodies reuse one cleared `seen` table instead of a new one per frame.
--   * SetCallController.drawMarker writes each marker property only when it changes.
-- T-139 suspect 11 (replay playback):
--   * ReplayView.scoreTimeline decodes a track's score events once; scoreFrom answers like scoreAt with no decode.
--   * ReplayController.setLiveHidden(true) walks cached per-root lists (rebuilt only on DescendantAdded / Removing)
--     instead of GetDescendants per frame, and writes only values that differ; the score label is rewritten on change.
-- T-139 suspect 4 (hitbox drawing, on in live play while Config.Debug.ShowHitboxes is true):
--   * HitboxVisualizer.render writes a hitbox part's Size / CFrame and the ball sphere's CFrame / Visible only when the value
--     differs from the one last written (a shape change re-arms the Size write).

local fs = require("@lune/fs")
local CameraMath = require("../src/shared/CameraMath")
local LocomotionMath = require("../src/shared/LocomotionMath")
local ReplayTrack = require("../src/shared/ReplayTrack")
local ReplayView = require("../src/shared/ReplayView")
local expect = require("./expect")

local function strip(src: string): string
	return (string.gsub(string.gsub(src, "%-%-[^\n]*", ""), "%s+", " "))
end

-- Every `<x>.Parent = nil` write in the source that is not inside an `if <x>.Parent ~= nil then` guard.
local function unguardedParentNil(src: string): { string }
	local bad = {}
	local flat = strip(src)
	local from = 1
	while true do
		local s, e, target = string.find(flat, "([%w_%.]+)%.Parent = nil", from)
		if not s then
			break
		end
		local before = string.sub(flat, math.max(1, s - 80), s - 1)
		local guard = `if {target}.Parent ~= nil then `
		if string.sub(before, -#guard) ~= guard then
			table.insert(bad, target)
		end
		from = e + 1
	end
	return bad
end

-- The filter write must sit inside a `not CameraMath.sameList(` guard.
local function filterGuarded(src: string): boolean
	local flat = strip(src)
	local s = string.find(flat, "rayParams.FilterDescendantsInstances = exclude", 1, true)
	if not s then
		return false
	end
	local before = string.sub(flat, math.max(1, s - 80), s - 1)
	return string.find(before, "if not CameraMath.sameList(exclude, rayExcluded) then", 1, true) ~= nil
end

-- The body of `local function <name>(` up to the next top-level "end" line.
local function body(src: string, name: string): string
	local s = string.find(src, "local function " .. name .. "(", 1, true)
	assert(s, name)
	local e = string.find(src, "\nend\n", s, true)
	assert(e, name .. " end")
	return string.sub(src, s, e)
end

-- Every `<obj>.<prop> = ` / `<obj>:<Method>(` occurrence in `flat` that is not preceded (within 120 chars) by `guard`.
local function unguardedCalls(flat: string, needle: string, guard: string): number
	local bad, from = 0, 1
	while true do
		local s, e = string.find(flat, needle, from, true)
		if not s then
			return bad
		end
		local before = string.sub(flat, math.max(1, s - 120), s - 1)
		if not string.find(before, guard, 1, true) then
			bad += 1
		end
		from = e + 1
	end
end

-- drive's two adjust calls sit inside their guards.
local function driveGuarded(src: string): (boolean, boolean)
	local flat = strip(body(src, "drive"))
	local w = unguardedCalls(
		flat,
		"track:AdjustWeight(w, FADE)",
		"if not LocomotionMath.weightSettled(track.WeightTarget, track.WeightCurrent, w) then"
	) == 0 and string.find(flat, "track:AdjustWeight(", 1, true) ~= nil
	local sp = unguardedCalls(flat, "track:AdjustSpeed(s)", "if track.Speed ~= s then") == 0
		and string.find(flat, "track:AdjustSpeed(", 1, true) ~= nil
	return w, sp
end

-- drawMarker's property writes, each with the guard that must precede it.
local MARKER_WRITES = {
	{ "part.Transparency = 1", "if part.Transparency ~= 1 then" },
	{ "bb.Enabled = false", "if bb and bb.Enabled then" },
	{ "part.CFrame = cf", "if cf ~= markerCf then" },
	{ "part.Transparency = want", "if math.abs(part.Transparency - want) > 1e-4 then" }, -- T-230: 0.35, or 1 on "no set"
	{ "text.Text = label", "if text.Text ~= label then" },
	{ "bb.Enabled = true", "if bb and not bb.Enabled then" },
}

local function markerUnguarded(src: string): { string }
	local flat = strip(body(src, "drawMarker"))
	local bad = {}
	for _, row in MARKER_WRITES do
		if not string.find(flat, row[1], 1, true) or unguardedCalls(flat, row[1], row[2]) > 0 then
			table.insert(bad, row[1])
		end
	end
	-- no other property write in drawMarker
	local writes = 0
	for _ in string.gmatch(flat, "[%w_]+%.[%w_]+ = ") do
		writes += 1
	end
	if writes ~= #MARKER_WRITES then
		table.insert(bad, `{writes} writes`)
	end
	return bad
end

-- render's engine writes, each with the guard that must precede it (T-139 suspect 4).
local HITBOX_WRITES = {
	{ "ballSphere.CFrame = cf", "if cf ~= ballSphereCf then" },
	{ "ballSphere.Visible = true", "if not ballSphere.Visible then" },
	{ "ballSphere.Visible = false", "elseif ballSphere.Visible then" },
	{ "v.part.Shape = partType", "if v.part.Shape ~= partType then" },
	{ "v.part.Size = size", "if size ~= v.size then" },
	{ "v.part.CFrame = cframe", "if cframe ~= v.cframe then" },
}

local function hitboxUnguarded(src: string): { string }
	local flat = strip(body(src, "render"))
	local bad = {}
	for _, row in HITBOX_WRITES do
		if not string.find(flat, row[1], 1, true) or unguardedCalls(flat, row[1], row[2]) > 0 then
			table.insert(bad, row[1])
		end
	end
	-- the memo is updated with every guarded write, and a shape change re-arms the Size write
	for _, memo in { "ballSphereCf = cf", "v.size = size", "v.cframe = cframe", "v.size = nil" } do
		if not string.find(flat, memo, 1, true) then
			table.insert(bad, "missing " .. memo)
		end
	end
	-- no other Size / CFrame / Visible write in render
	local writes = 0
	for _ in string.gmatch(flat, "%.CFrame = ") do
		writes += 1
	end
	for _ in string.gmatch(flat, "%.Size = ") do
		writes += 1
	end
	for _ in string.gmatch(flat, "%.Visible = ") do
		writes += 1
	end
	if writes ~= 5 then
		table.insert(bad, `{writes} CFrame / Size / Visible writes`)
	end
	return bad
end

-- A track with only what scoreAt reads: the score before and events in stored order (k not sorted on purpose, plus
-- events scoreAt must skip: other kinds, no k, bad / partial data).
local function scoreTrack(): any
	local function ev(kind: string, k: number?, data: string): any
		return { kind = kind, k = k, data = data }
	end
	return {
		header = { scoreBefore = { A = 4, B = 7 } },
		events = {
			ev("touch", 3, ReplayTrack.encodeData({ A = 99, B = 99 })),
			ev("score", 10, ReplayTrack.encodeData({ A = 5, B = 7 })),
			ev("score", nil, ReplayTrack.encodeData({ A = 50, B = 50 })),
			ev("score", 12, ""),
			ev("score", 14, ReplayTrack.encodeData({ A = 6 })),
			ev("score", 20, ReplayTrack.encodeData({ A = 5, B = 8 })),
			ev("score", 18, ReplayTrack.encodeData({ A = 6, B = 8 })),
			ev("score", 30, ReplayTrack.encodeData({ A = 6, B = 9 })),
		},
	}
end

-- setLiveHidden's per-frame (hide) path: no GetDescendants outside hideEntry's dirty rebuild, no LTM write unguarded.
local function hideCached(src: string): (boolean, boolean, boolean)
	local hidePath = strip(body(src, "setLiveHidden"))
	local cut = string.find(hidePath, "dropHideCache(nil)", 1, true)
	local hideOnly = if cut then string.sub(hidePath, 1, cut) else hidePath
	local noWalk = string.find(hideOnly, "GetDescendants", 1, true) == nil
	local entry = strip(body(src, "hideEntry") .. body(src, "newHideEntry"))
	local dirtyWalk = string.find(entry, "if e.dirty then e.dirty = false", 1, true) ~= nil
		and string.find(entry, "DescendantAdded:Connect(mark)", 1, true) ~= nil
		and string.find(entry, "DescendantRemoving:Connect(mark)", 1, true) ~= nil
	local guarded = string.find(
		hideOnly,
		"if (d :: any).LocalTransparencyModifier ~= m then (d :: any).LocalTransparencyModifier = m end",
		1,
		true
	) ~= nil
	return noWalk, dirtyWalk, guarded
end

return function(test)
	test("sameList: same items in the same order", function()
		local a, b, c = {}, {}, {}
		expect.equal(CameraMath.sameList({}, {}), true)
		expect.equal(CameraMath.sameList({ a, b }, { a, b }), true)
		expect.equal(CameraMath.sameList({ a, b }, { b, a }), false, "order matters")
		expect.equal(CameraMath.sameList({ a, b }, { a, b, c }), false, "a new character")
		expect.equal(CameraMath.sameList({ a, b, c }, { a, b }), false, "a character left")
		expect.equal(CameraMath.sameList({ a, b }, { a, c }), false, "a respawned character (new model)")
		expect.equal(CameraMath.sameList({ a }, {}), false)
	end)

	test("CameraController writes the ray filter only when the list changed", function()
		local src = fs.readFile("src/client/Controllers/CameraController.luau")
		expect.truthy(filterGuarded(src), "guarded filter write")
		expect.truthy(
			string.find(strip(src), "rayExcluded = exclude", 1, true) ~= nil,
			"the written list is kept"
		)
		-- Mutation: the old unconditional write is caught.
		local mutated = string.gsub(src, "if not CameraMath%.sameList%(exclude, rayExcluded%) then", "do")
		expect.equal(filterGuarded(mutated), false, "mutation caught")
	end)

	test("HitboxVisualizer: every Parent = nil write on a hitbox part is guarded", function()
		local src = fs.readFile("src/client/Controllers/HitboxVisualizer.luau")
		local bad = unguardedParentNil(src)
		expect.equal(#bad, 0, `unguarded: {table.concat(bad, ", ")}`)
		-- Mutation: hideAll without its guard is caught.
		local mutated = string.gsub(
			src,
			"if v%.part%.Parent ~= nil then %-%- T%-139 static read[^\n]*\n%s*v%.part%.Parent = nil\n%s*end",
			"v.part.Parent = nil",
			1
		)
		expect.truthy(mutated ~= src, "mutation applied")
		expect.equal(#unguardedParentNil(mutated), 1, "mutation caught")
	end)
	test("HitboxVisualizer: render writes Size / CFrame / ball sphere only on change", function()
		-- the memo compares exact values: an equal CFrame / Vector3 built again compares equal, any change does not
		expect.equal(
			CFrame.new(1, 2, 3) * CFrame.Angles(0, 0.3, 0) == CFrame.new(1, 2, 3) * CFrame.Angles(0, 0.3, 0),
			true
		)
		expect.equal(CFrame.new(1, 2, 3) == CFrame.new(1, 2, 3.000001), false)
		expect.equal(Vector3.one * 2.5 == Vector3.new(2.5, 2.5, 2.5), true)
		expect.equal(Vector3.one * 2.5 ~= Vector3.new(2.5, 2.5, 2.6), true)
		local src = fs.readFile("src/client/Controllers/HitboxVisualizer.luau")
		local bad = hitboxUnguarded(src)
		expect.equal(#bad, 0, `unguarded: {table.concat(bad, ", ")}`)
		-- Mutation: the old unconditional part CFrame write is caught.
		local mutated = string.gsub(src, "if cframe ~= v%.cframe then", "do", 1)
		expect.truthy(mutated ~= src, "mutation applied")
		expect.equal(#hitboxUnguarded(mutated), 1, "mutation caught")
		-- Mutation: a shape change that does not re-arm the Size write is caught.
		local noRearm = string.gsub(src, "v%.size = nil", "", 1)
		expect.truthy(noRearm ~= src, "mutation applied")
		expect.equal(#hitboxUnguarded(noRearm), 1, "mutation caught")
	end)

	test("weightSettled: skip AdjustWeight only when the fade has finished at that weight", function()
		expect.equal(LocomotionMath.weightSettled(1, 1, 1), true, "faded in, same weight")
		expect.equal(LocomotionMath.weightSettled(0.0001, 0.0001, 0.0001), true, "tiny run weight held")
		expect.equal(LocomotionMath.weightSettled(1, 0.4, 1), false, "fade still running")
		expect.equal(LocomotionMath.weightSettled(0.6, 0.6, 0.7), false, "a new weight")
		expect.equal(LocomotionMath.weightSettled(0.7, 0.6, 0.6), false, "current = w but the target moved")
		expect.equal(LocomotionMath.weightSettled(0, 0, 1), false, "faded out, playing again")
	end)

	-- the pre-T-139 LocomotionMath.blend body, verbatim (blend now wraps blendValues, so it can't be the reference)
	local function oldBlend(speed: number, heightScale: number?): LocomotionMath.Blend
		local rs = LocomotionMath.runSpeed(speed, heightScale)
		local w, r = LocomotionMath.WALK_NORM, LocomotionMath.RUN_NORM
		local tiny = LocomotionMath.MIN_WEIGHT
		if rs <= w then
			return { walkWeight = 1, runWeight = tiny, walkSpeed = rs / w, runSpeed = rs / r }
		elseif rs < r then
			local fade = (rs - w) / (r - w)
			return { walkWeight = 1 - fade, runWeight = fade, walkSpeed = 1, runSpeed = 1 }
		end
		return { walkWeight = tiny, runWeight = 1, walkSpeed = rs / w, runSpeed = rs / r }
	end

	test("blendValues = the old blend (and blend), every speed and height scale", function()
		local n = 0
		for _, hs in { 0.5, 0.8, 1, 1.3, 2 } do
			for i = 0, 1200 do
				local speed = i * 0.05
				local b = oldBlend(speed, hs)
				local nb = LocomotionMath.blend(speed, hs)
				local ww, rw, wsp, rsp = LocomotionMath.blendValues(speed, hs)
				expect.equal(nb.walkWeight, b.walkWeight)
				expect.equal(nb.runWeight, b.runWeight)
				expect.equal(nb.walkSpeed, b.walkSpeed)
				expect.equal(nb.runSpeed, b.runSpeed)
				expect.equal(ww, b.walkWeight, `walkWeight {speed} {hs}`)
				expect.equal(rw, b.runWeight, `runWeight {speed} {hs}`)
				expect.equal(wsp, b.walkSpeed, `walkSpeed {speed} {hs}`)
				expect.equal(rsp, b.runSpeed, `runSpeed {speed} {hs}`)
				n += 1
			end
		end
		expect.equal(n, 6005)
	end)

	test(
		"BotLocomotion: drive guards both adjust calls, stepRig builds no tables, step reuses seen",
		function()
			local src = fs.readFile("src/client/Controllers/BotLocomotion.luau")
			local w, sp = driveGuarded(src)
			expect.truthy(w, "AdjustWeight guarded")
			expect.truthy(sp, "AdjustSpeed guarded")
			local rigBody = strip(body(src, "stepRig"))
			expect.equal(string.find(rigBody, "drive(rig, {", 1, true), nil, "no table argument to drive")
			expect.equal(
				string.find(rigBody, "LocomotionMath.blend(", 1, true),
				nil,
				"blendValues, not blend"
			)
			local stepBody = strip(body(src, "step"))
			expect.truthy(
				string.find(stepBody, "local seen = stepSeen table.clear(seen)", 1, true),
				"seen reused"
			)
			expect.equal(string.find(stepBody, "= {}", 1, true), nil, "no new table in step")
			-- Mutations: each unguarded call is caught.
			local m1 = string.gsub(
				src,
				"if not LocomotionMath%.weightSettled%(track%.WeightTarget, track%.WeightCurrent, w%) then",
				"do",
				1
			)
			expect.truthy(m1 ~= src, "mutation 1 applied")
			expect.equal((driveGuarded(m1)), false, "unguarded AdjustWeight caught")
			local m2 = string.gsub(src, "if track%.Speed ~= s then", "do", 1)
			expect.truthy(m2 ~= src, "mutation 2 applied")
			expect.equal(select(2, driveGuarded(m2)), false, "unguarded AdjustSpeed caught")
		end
	)

	test("FreezeController: blendBodies reuses one cleared seen table", function()
		local src = fs.readFile("src/client/Controllers/FreezeController.luau")
		local flat = strip(body(src, "blendBodies"))
		expect.truthy(string.find(flat, "local seen = bodiesSeen table.clear(seen)", 1, true), "seen reused")
		expect.equal(string.find(flat, "= {}", 1, true), nil, "no new table per frame")
	end)

	test("SetCallController: every drawMarker write is guarded", function()
		local src = fs.readFile("src/client/Controllers/SetCallController.luau")
		local bad = markerUnguarded(src)
		expect.equal(#bad, 0, `unguarded: {table.concat(bad, ", ")}`)
		-- Mutation: the old unconditional Text write is caught.
		local mutated = string.gsub(src, "if text%.Text ~= label then", "do", 1)
		expect.truthy(mutated ~= src, "mutation applied")
		expect.equal(#markerUnguarded(mutated), 1, "mutation caught")
	end)

	test("scoreFrom = scoreAt at every frame; the timeline decodes once per track", function()
		local t = scoreTrack()
		local tl = ReplayView.scoreTimeline(t)
		expect.equal(#tl, 4 * 3, "4 valid score events kept")
		for k = 0, 40 do
			local want = ReplayView.scoreAt(t, k)
			local a, b = ReplayView.scoreFrom(tl, t.header.scoreBefore, k)
			expect.equal(a, want.A, `A at {k}`)
			expect.equal(b, want.B, `B at {k}`)
		end
		-- event order wins over k order, as in scoreAt: at k 20 the k-18 event comes after the k-20 one
		local a20, b20 = ReplayView.scoreFrom(tl, t.header.scoreBefore, 20)
		expect.equal(a20, 6)
		expect.equal(b20, 8)
		-- per-frame reads decode nothing
		local real = ReplayTrack.decodeData
		local calls = 0
		(ReplayTrack :: any).decodeData = function(d: string): any
			calls += 1
			return real(d)
		end
		local ok, err = pcall(function()
			local tl2 = ReplayView.scoreTimeline(t)
			local after = calls
			for k = 0, 600 do
				ReplayView.scoreFrom(tl2, t.header.scoreBefore, k)
			end
			expect.equal(calls, after, "no decode per frame")
			expect.truthy(after > 0, "the spy sees the timeline's decodes")
		end);
		(ReplayTrack :: any).decodeData = real
		assert(ok, err)
		-- Mutation: "<" for "<=" in scoreFrom shows the new score one frame late and is caught.
		local function lateFrom(
			tl3: { number },
			before: { A: number, B: number },
			k: number
		): (number, number)
			local a, b = before.A, before.B
			for i = 1, #tl3, 3 do
				if tl3[i] < k then
					a, b = tl3[i + 1], tl3[i + 2]
				end
			end
			return a, b
		end
		local caught = false
		for k = 0, 40 do
			if (lateFrom(tl, t.header.scoreBefore, k)) ~= ReplayView.scoreAt(t, k).A then
				caught = true
			end
		end
		expect.truthy(caught, "mutation caught")
	end)

	test(
		"ReplayController: playback hides from cached lists and rewrites the score only on change",
		function()
			local src = fs.readFile("src/client/Controllers/ReplayController.luau")
			local noWalk, dirtyWalk, guarded = hideCached(src)
			expect.truthy(noWalk, "no GetDescendants on the hide path")
			expect.truthy(dirtyWalk, "lists rebuilt only when dirty, marked by DescendantAdded / Removing")
			expect.truthy(guarded, "LocalTransparencyModifier written only when it differs")
			local render = strip(body(src, "renderFrame"))
			expect.equal(string.find(render, "ReplayView.scoreAt(", 1, true), nil, "no scoreAt per frame")
			expect.truthy(
				string.find(
					render,
					"if sc.label ~= scoreLabel or sc.a ~= scoreA or sc.b ~= scoreB then sc.label, sc.a, sc.b = scoreLabel, scoreA, scoreB scoreLabel.Text =",
					1,
					true
				),
				"score label guarded"
			)
			local drop = strip(body(src, "dropHideCache"))
			expect.truthy(string.find(drop, "c:Disconnect()", 1, true), "dropped roots disconnect")
			expect.truthy(
				string.find(drop, "if not (keep and keep[root]) then", 1, true),
				"live roots keep their lists (no rebuild every frame)"
			)
			expect.truthy(
				string.find(
					strip(src),
					'local function leavePlayback() if state ~= "playing" then return end',
					1,
					true
				),
				"leave path"
			)
			-- Mutations: the old per-frame walk, a rebuild every call, an unguarded write: each caught.
			local m1 = string.gsub(
				src,
				"dropHideCache%(hideSeen%)",
				"for _, r in liveModels() do r:GetDescendants() end dropHideCache(hideSeen)",
				1
			)
			expect.truthy(m1 ~= src, "mutation 1 applied")
			expect.equal((hideCached(m1)), false, "per-frame walk caught")
			local m2 = string.gsub(src, "if e%.dirty then", "if true then", 1)
			expect.truthy(m2 ~= src, "mutation 2 applied")
			expect.equal(select(2, hideCached(m2)), false, "rebuild every call caught")
			local m3 = string.gsub(src, "if %(d :: any%)%.LocalTransparencyModifier ~= m then", "do", 1)
			expect.truthy(m3 ~= src, "mutation 3 applied")
			expect.equal(select(3, hideCached(m3)), false, "unguarded write caught")
		end
	)
end
