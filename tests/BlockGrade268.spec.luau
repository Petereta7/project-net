--!strict
-- A-268 (Q-211): the stuff block reaches its row. FeedbackMath.impactTier picks a Block's row only by grade == "stuff",
-- and before A-268 no ContactFeedback publish passed it (own got the timing grade, others nil), so every block drew
-- `soft` for every viewer. Every publish call site now passes FeedbackMath.blockGrade(kind, grade, stuffed).
--
--  1. blockGrade: a Block is "stuff" / "soft" by `stuffed` alone (a timing grade never leaks in); any other kind passes
--     its grade unchanged (nil stays nil)
--  2. through publish's tier call (pinned in 4): a stuff block reaches tier `stuff` for own / teammate / opponent
--     ("remote") / spectator, a soft one `soft`; a non-block keeps its grade (own perfect spike: perfect; others: speed)
--  3. class K (prediction vs echo): predict judged soft, echo judged stuff -> the stuff's graded layers (Ink, Sparks) draw
--     once, on the echo; the predict stage draws none of them (it keeps the confirm layers only)
--  4. wiring pins: every publish call in ContactFeedback passes FeedbackMath.blockGrade (5 sites: predict, the practice
--     stages, the FxStage remote stage, the unpredicted echo / remote, the predicted touch's echo, which judges `stuffed`
--     on the payload); publish hands that grade to impactTier with the viewer's own / teammate flags
--
-- Mutants (run by hand, A-268 STATUS-C): blockGrade returning `grade` again -> rows 1 / 2 fail; the predicted echo
-- passing `grade` -> row 4 fails; touchView gating Ink on the burst layer -> row 3 fails.

local fs = require("@lune/fs")
local FeedbackMath = require("../src/shared/FeedbackMath")
local FxMath = require("../src/shared/FxMath")
local SpikeFxModel = require("../src/shared/SpikeFxModel")
local expect = require("./expect")

local SPEED = 40
local DIST = 20

-- ContactFeedback's publish: impactTier(kind, speed, grade, viewer == "own", dist, viewer == "teammate") (pinned in 4).
local function published(
	kind: string,
	grade: string?,
	stuffed: boolean,
	viewer: string
): FeedbackMath.ImpactTier
	local g = FeedbackMath.blockGrade(kind, grade, stuffed)
	local t = FeedbackMath.impactTier(kind, SPEED, g, viewer == "own", DIST, viewer == "teammate")
	assert(t ~= nil, `{kind} has impact rows`)
	return t
end

local OWN: FxMath.Viewer = { own = true, impact = true, flash = true, quality = 10 }

local function count(view: SpikeFxModel.TouchView?, name: string): number
	local n = 0
	if view then
		for _, e in view.plan do
			if e.layer.Name == name then
				n += 1
			end
		end
	end
	return n
end

local function body(src: string, header: string): string
	local a = string.find(src, header, 1, true)
	assert(a ~= nil, header)
	local b = string.find(src, "\nend\n", a :: number, true)
	return string.sub(src, a :: number, b :: number)
end

return function(test)
	test(
		"1. blockGrade: a Block is stuff / soft by the outcome alone; other kinds keep their grade",
		function()
			expect.equal(FeedbackMath.blockGrade("Block", nil, true), "stuff", "stuff")
			expect.equal(FeedbackMath.blockGrade("Block", nil, false), "soft", "soft")
			expect.equal(
				FeedbackMath.blockGrade("Block", "perfect", true),
				"stuff",
				"a timing grade never leaks into a block"
			)
			expect.equal(
				FeedbackMath.blockGrade("Block", "perfect", false),
				"soft",
				"a perfect press, a soft block"
			)
			expect.equal(
				FeedbackMath.blockGrade("Spike", "perfect", true),
				"perfect",
				"non-block: grade unchanged"
			)
			expect.equal(FeedbackMath.blockGrade("Set", "good", false), "good", "non-block: grade unchanged")
			expect.equal(FeedbackMath.blockGrade("Receive", nil, false), nil, "non-block: nil stays nil")
		end
	)

	test("2. through publish: stuff for every viewer, soft a soft block, other kinds unchanged", function()
		for _, viewer in { "own", "teammate", "remote", "spectator" } do
			local grade = if viewer == "own" then "perfect" else nil -- own passes its timing grade, others nil
			expect.equal(published("Block", grade, true, viewer).tier, "stuff", `stuff block, {viewer}`)
			expect.equal(published("Block", grade, false, viewer).tier, "soft", `soft block, {viewer}`)
		end
		local stuff, soft = published("Block", nil, true, "own"), published("Block", nil, false, "own")
		expect.truthy(stuff.ink > 0 and soft.ink == 0, "the stuff row carries the ink, the soft row none")
		expect.equal(published("Spike", "perfect", false, "own").tier, "perfect", "own perfect spike")
		expect.equal(published("Set", "good", false, "own").tier, "good", "own good set")
		local fast =
			FeedbackMath.impactTier("Spike", SPEED, nil, false, DIST, false) :: FeedbackMath.ImpactTier
		expect.equal(
			published("Spike", nil, false, "remote").tier,
			fast.tier,
			"another's spike: its speed row"
		)
	end)

	test(
		"3. class K: predict soft + echo stuff -> the stuff's graded layers draw once, on the echo",
		function()
			local predict = SpikeFxModel.touchView(
				"predict",
				published("Block", nil, false, "own"),
				FeedbackMath.confirmLayers("predict"),
				nil,
				1,
				nil,
				OWN
			)
			local echo = SpikeFxModel.touchView(
				"echo",
				published("Block", "good", true, "own"),
				FeedbackMath.confirmLayers("echo", 0),
				nil,
				1,
				nil,
				OWN
			)
			expect.equal(count(predict, "Ink"), 0, "predict: no ink")
			expect.equal(count(predict, "Sparks"), 0, "predict: no sparks")
			expect.equal(count(echo, "Ink"), 1, "echo: the ink once")
			expect.truthy(count(echo, "Sparks") == 1, "echo: the stuff's sparks once")
			-- the reverse disagreement (predict stuff, echo soft): the echo's graded layers are the soft row's (no ink)
			local softEcho = SpikeFxModel.touchView(
				"echo",
				published("Block", "good", false, "own"),
				FeedbackMath.confirmLayers("echo", 0),
				nil,
				1,
				nil,
				OWN
			)
			expect.equal(count(softEcho, "Ink"), 0, "echo soft wins: no ink")
		end
	)

	test(
		"4. wiring: every ContactFeedback publish passes blockGrade; publish hands it to impactTier",
		function()
			local src = fs.readFile("src/client/Controllers/ContactFeedback.luau"):gsub("\r", "")
			local calls, graded = 0, 0
			local at = 1
			while true do
				local a = string.find(src, "publish(", at, true)
				if a == nil then
					break
				end
				at = (a :: number) + 1
				local before = string.sub(src, math.max((a :: number) - 9, 1), (a :: number) - 1)
				if before ~= "function " then
					calls += 1
					-- the call's argument list: to its balanced closing paren
					local depth, i = 0, a :: number
					repeat
						local c = string.sub(src, i, i)
						if c == "(" then
							depth += 1
						elseif c == ")" then
							depth -= 1
						end
						i += 1
					until depth == 0 and c == ")"
					if string.find(string.sub(src, a :: number, i), "FeedbackMath.blockGrade(", 1, true) then
						graded += 1
					end
				end
			end
			expect.equal(calls, 5, "five publish call sites")
			expect.equal(graded, calls, "every publish passes blockGrade")
			local pub = body(src, "local function publish(")
			expect.truthy(
				string.find(
					pub,
					'FeedbackMath.impactTier(\n\t\tkind,\n\t\tspeed,\n\t\tgrade,\n\t\tviewer == "own",\n\t\tcameraDistance(pos),\n\t\tviewer == "teammate"\n\t)',
					1,
					true
				) ~= nil,
				"publish: impactTier(kind, speed, grade, own, dist, teammate)"
			)
			local echo = body(src, "local function onTrajectory(")
			local e = string.find(echo, "FeedbackMath.mashEcho(payload.grade", 1, true) :: number
			local tail = string.sub(echo, e)
			expect.truthy(
				string.find(
					tail,
					"local stuff = stuffed(payload.kind, payload.toucher, payload.p0, payload.v0)",
					1,
					true
				) ~= nil,
				"the predicted echo judges the stuff on its payload"
			)
			expect.truthy(
				string.find(tail, "FeedbackMath.blockGrade(payload.kind, grade, stuff)", 1, true) ~= nil,
				"the predicted echo publishes blockGrade"
			)
		end
	)
end
