--!strict
-- T-262: a touch on the practice ball is published on ContactFeedback.Impact exactly as our own match touch is
-- (FeedbackMath.practiceStages: the predict stage, then the graded echo stage at once), with the grade the same press
-- earns in a match, and no puff / no SpikeFx:Impact once it is published.
--
--  1. per kind (Spike / JumpServe / Feint / Receive / Set / Serve / Dive / Block; a back set is a Set) and grade: the practice
--     stages resolve to the same Impact (stage, kind, tier, layers, marker) as the match's own predict publish
--     (ContactFeedback:Predicted) and its echo publish (onTrajectory, echo in time) of the same grade at the same speed
--  2. the echo stage carries the grade (a slow perfect spike / set / receive shows the perfect row, not its speed row;
--     mutant "wrong grade source" = the echo without the grade, caught here)
--  3. wiring pins: BallRenderer:PracticeTouch -> ContactFeedback:PracticeTouch (no ContactFeedback:Touch), which plays
--     with `viewed` (touchNow's early return: no puff / no SpikeFx:Impact) and publishes every stage as "own";
--     ActionController hands it reportRequest's capped grade of the same clientTime

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local FeedbackMath = require("../src/shared/FeedbackMath")
local expect = require("./expect")

-- One resolved Impact as ContactFeedback's publish builds it for the own viewer (marker: an own viewer never gets one).
local function resolve(
	stage: string,
	kind: string,
	speed: number,
	grade: string?,
	layers: FeedbackMath.Layers
)
	local tier = FeedbackMath.impactTier(kind, speed, grade, true, 0, false)
	return {
		stage = stage,
		kind = kind,
		tier = tier,
		layers = layers,
		marker = FeedbackMath.publicMarker(kind, grade, "own"),
	}
end

-- The match's own touch of `kind` (`serve` = off our toss) with echo grade `grade`: Predicted's publish, then the
-- in-time echo's (onTrajectory's requestTime branch: mashEcho of an un-mashed press, confirmLayers "echo").
local function matchImpacts(kind: string, speed: number, grade: string?, serve: boolean)
	local impact = FeedbackMath.impactKind(kind, serve)
	return {
		resolve("predict", impact, speed, nil, FeedbackMath.confirmLayers("predict")),
		resolve(
			"echo",
			impact,
			speed,
			FeedbackMath.mashEcho(grade, false),
			FeedbackMath.confirmLayers("echo", Config.Feedback.Impact.EchoLate)
		),
	}
end

local function practiceImpacts(kind: string, speed: number, grade: string?, serve: boolean)
	local out = {}
	for _, s in FeedbackMath.practiceStages(kind, grade, serve) do
		table.insert(out, resolve(s.stage, s.kind, speed, s.grade, s.layers))
	end
	return out
end

local function same(a: any, b: any, label: string)
	if type(a) == "table" and type(b) == "table" then
		for k, v in a do
			same(v, b[k], `{label}.{k}`)
		end
		for k, v in b do
			same(a[k], v, `{label}.{k}`)
		end
	else
		expect.equal(a, b, label)
	end
end

local GRADED = { "perfect", "good", "late", "early" }
local CASES = {
	{ kind = "Spike", serve = false, grades = GRADED },
	{ kind = "Spike", serve = true, grades = GRADED }, -- the jump serve off the practice toss
	{ kind = "Feint", serve = false, grades = GRADED },
	{ kind = "Receive", serve = false, grades = GRADED },
	{ kind = "Set", serve = false, grades = GRADED },
	{ kind = "Serve", serve = true, grades = {} },
	{ kind = "Dive", serve = false, grades = {} },
	{ kind = "Block", serve = false, grades = {} },
}

return function(test)
	test(
		"T-262 1: practice stages = the match's own predict + in-time echo, per kind / grade / speed",
		function()
			for _, c in CASES do
				local grades: { string | false } = { false }
				for _, g in c.grades do
					table.insert(grades, g)
				end
				for _, speed in { 20, 60, 120, 190 } do
					for _, g in grades do
						local grade = if g == false then nil else g :: string
						local label = `{c.kind} serve={c.serve} {grade or "nil"} @ {speed}`
						local p = practiceImpacts(c.kind, speed, grade, c.serve)
						local m = matchImpacts(c.kind, speed, grade, c.serve)
						expect.equal(#p, 2, label .. " two stages")
						same(p, m, label)
						expect.truthy(p[1].tier ~= nil and p[2].tier ~= nil, label .. " has impact rows")
					end
				end
			end
			-- the jump serve reads the Serve rows, a plain spike the Spike rows
			expect.equal(practiceImpacts("Spike", 120, nil, true)[2].kind, "JumpServe", "jump serve kind")
			expect.equal(practiceImpacts("Spike", 120, nil, false)[2].kind, "Spike", "spike kind")
			-- the echo is in time: the perfect layer (sparkle) plays
			local s = FeedbackMath.practiceStages("Set", "perfect", false)
			expect.equal(s[1].layers.sparkle, false, "predict: no sparkle")
			expect.equal(s[1].layers.thump, true, "predict: thump")
			expect.equal(s[2].layers.sparkle, true, "echo: sparkle in time")
			expect.equal(s[2].layers.grade, true, "echo: graded layer")
			expect.equal(s[1].grade, nil, "predict: no grade")
		end
	)

	test("T-262 2: the echo stage shows the press's grade (mutant: wrong grade source)", function()
		for _, kind in { "Spike", "Set", "Receive" } do
			local slow = 20
			local graded = practiceImpacts(kind, slow, "perfect", false)[2].tier :: any
			local ungraded = practiceImpacts(kind, slow, nil, false)[2].tier :: any
			expect.equal(graded.tier, "perfect", `{kind}: a perfect press shows the perfect row`)
			expect.truthy(ungraded.tier ~= "perfect", `{kind}: no grade = the speed row`)
			expect.equal(
				practiceImpacts(kind, slow, "early", false)[2].tier.tier,
				"late",
				`{kind}: early -> late row`
			)
		end
	end)

	test("T-262 3: practice wiring publishes like a match touch, no puff, the match grade", function()
		local cf = fs.readFile("src/client/Controllers/ContactFeedback.luau"):gsub("\r", "")
		local br = fs.readFile("src/client/Controllers/BallRenderer.luau"):gsub("\r", "")
		local ac = fs.readFile("src/client/Controllers/ActionController.luau"):gsub("\r", "")
		local function body(src: string, header: string): string
			local a = string.find(src, header, 1, true)
			expect.truthy(a ~= nil, `found {header}`)
			local b = string.find(src, "\nend\n", a :: number, true)
			return string.sub(src, a :: number, b :: number)
		end
		-- ContactFeedback:PracticeTouch: plays as a viewed touch (no puff / SpikeFx:Impact) and publishes each stage
		local pt = body(cf, "function ContactFeedback:PracticeTouch(")
		expect.truthy(
			string.find(pt, "touchLive(kind, pos, vOut, true, incoming, nil, stuff, serve, true)", 1, true)
				~= nil,
			"practice touch plays viewed (own, no puff)"
		)
		expect.truthy(
			string.find(pt, "for _, s in FeedbackMath.practiceStages(kind, grade, serve) do", 1, true) ~= nil,
			"every practice stage"
		)
		expect.truthy(
			string.find(
				pt,
				'publish(\n\t\t\ts.stage,\n\t\t\timpact or s.kind,\n\t\t\tpos,\n\t\t\tvOut,\n\t\t\tFeedbackMath.blockGrade(kind, s.grade, stuff),\n\t\t\t"own",\n\t\t\ts.layers,\n\t\t\tnil,\n\t\t\tpath\n\t\t)', -- T-271 item 2: + the drawn path
				1,
				true
			) ~= nil,
			"published as our own touch (T-269: FxStage's Dig may name the impact kind; A-268: a block's stuff / soft)"
		)
		expect.truthy(
			string.find(pt, "RallyAudio.isServeTouch(kind, nil, prevKind)", 1, true) ~= nil,
			"serve from the practice path's previous kind"
		)
		-- touchNow: a viewed touch whose kind SpikeFx draws plays no puff and no SpikeFx:Impact
		local tn = body(cf, "local function touchNow(")
		local early = string.find(
			tn,
			"if viewed == true and not muted and SpikeFx:Draws(kind) then\n\t\treturn",
			1,
			true
		)
		local impact = string.find(tn, "SpikeFx:Impact(", 1, true)
		local puff = string.find(tn, "playPuff(", 1, true)
		expect.truthy(early ~= nil and impact ~= nil and puff ~= nil, "touchNow's three paths")
		expect.truthy(
			(early :: number) < (impact :: number) and (early :: number) < (puff :: number),
			"view first"
		)
		-- BallRenderer:PracticeTouch hands over the grade, the previous kind and the incoming speed
		local bpt = body(br, "function BallRenderer:PracticeTouch(")
		expect.truthy(
			string.find(bpt, "ContactFeedback:PracticeTouch(", 1, true) ~= nil,
			"renderer -> PracticeTouch"
		)
		expect.truthy(string.find(bpt, "\t\tgrade,\n", 1, true) ~= nil, "renderer passes the grade")
		expect.truthy(
			string.find(bpt, "if before then before.kind else nil", 1, true) ~= nil,
			"previous kind"
		)
		expect.equal(string.find(br, "ContactFeedback:Touch(", 1, true), nil, "no unpublished practice touch")
		-- ActionController: the practice grade = reportRequest's capped grade of the same clientTime
		expect.truthy(
			string.find(ac, "lastReport = { clientTime = clientTime, grade = capped }", 1, true) ~= nil,
			"reportRequest records the capped grade"
		)
		local pr = body(ac, "local function predictTouch(")
		expect.truthy(
			string.find(
				pr,
				"if report and report.clientTime == clientTime then report.grade else nil",
				1,
				true
			) ~= nil,
			"practice touch takes the same press's grade"
		)
	end)
end
