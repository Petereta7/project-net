--!strict
-- R-143: a bot holding the serve showed an empty palm. BallRenderer.renderHeldBalls looped Players only, while
-- ServeService:GiveBall sets NetServeHold on the bot's rig in Workspace.NetBots. Fix: the holder list goes through the
-- pure HeldBalls.holders over the Players' characters and the NetBots rigs. Rows: player holder, bot holder, bot
-- without the attribute, rig without a root; source rows (renderHeldBalls reads NetBots through HeldBalls.holders) with
-- a mutation (Players only) that the source check catches.
-- R-146: a predicted touch into the net thumped twice, one round trip apart: once when the prediction reached the net,
-- again when the server's answer (the same path, t0 a few ms later) was drawn past its netTime. Same for a dead ball
-- rebuilt for an answer whose path had already landed. Fix: FeedbackMath.playOnce / sameEvent (Feedback.SameEventTime
-- 0.05 s, SameEventDistance 1 stud). Rows: helper table; the prediction -> answer model row (one thump; mutation: no
-- dedupe -> two); tape 0.2 s after a net hit -> two thumps; dead-ball landing repeat; source rows + mutation.

local fs = require("@lune/fs")

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local DeadBall = require("../src/shared/DeadBall")
local FeedbackMath = require("../src/shared/FeedbackMath")
local HeldBalls = require("../src/shared/HeldBalls")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local G = 80

type FakeChar = { name: string, root: string?, hold: boolean? }

local function rootOf(c: FakeChar): string?
	return c.root
end

local function isHolding(c: FakeChar): boolean
	return c.hold == true
end

local function holderNames(chars: { FakeChar }): string
	local names = {}
	for _, h in HeldBalls.holders(chars, rootOf, isHolding) do
		table.insert(names, `{h.character.name}@{h.root}`)
	end
	return table.concat(names, ",")
end

local function source(): string
	return fs.readFile("src/client/Controllers/BallRenderer.luau")
end

local function between(src: string, startMarker: string, endMarker: string): string
	local a = string.find(src, startMarker, 1, true)
	assert(a, `{startMarker} not found`)
	local b = string.find(src, endMarker, a, true)
	assert(b, `{endMarker} not found after {startMarker}`)
	return string.sub(src, a, b)
end

-- R-143 source check: the candidates include the NetBots rigs and renderHeldBalls goes through HeldBalls.holders.
local function heldSourceOk(src: string): (boolean, string)
	local cands = between(src, "local function holdCandidates", "\nend\n")
	if not string.find(cands, "Players:GetPlayers()", 1, true) then
		return false, "no Players loop"
	end
	if not string.find(cands, 'FindFirstChild("NetBots")', 1, true) then
		return false, "no NetBots rigs"
	end
	local render = between(src, "local function renderHeldBalls", "\nend\n")
	-- R-035: the holder test is isHolding minus our own held ball while our predicted toss overrides it
	if not string.find(render, "HeldBalls.holders(holdCandidates(), holdRoot, drawsHeld)", 1, true) then
		return false, "renderHeldBalls skips HeldBalls.holders"
	end
	if
		not string.find(
			render,
			"return isHolding(character) and not (ownTossOverride and character == own)",
			1,
			true
		)
	then
		return false, "drawsHeld is not isHolding minus the own-toss override"
	end
	if string.find(render, "Players:GetPlayers()", 1, true) then
		return false, "renderHeldBalls loops Players itself"
	end
	return true, ""
end

-- R-146 source check: every NetHit in advance and the dead ball's Bounce sit behind the dedupe.
local function thumpSourceOk(src: string): (boolean, string)
	local adv = between(src, "local function advance(", "\nend\n")
	local _, hits = string.gsub(adv, "ContactFeedback:NetHit", "")
	local _, guarded =
		string.gsub(adv, "if audible and FeedbackMath%.playOnce%(netThump, %a+Time, t%.p0%) then", "")
	if hits ~= 3 or guarded ~= 3 then -- net, tape and (T-199) the antenna ping
		return false, `advance: {hits} NetHit, {guarded} behind playOnce`
	end
	local render = between(src, "local function render()", "\nend\n")
	if
		not string.find(
			render,
			"deadLandingRepeat = not FeedbackMath.playOnce(landingThump, landTime",
			1,
			true
		)
	then
		return false, "new DeadBall does not check the landing"
	end
	if not string.find(render, "if d.impacts > impacts and not repeatOnly then", 1, true) then
		return false, "Bounce not gated by repeatOnly"
	end
	return true, ""
end

-- Model of BallRenderer's drawn net hits: each drawn track, once advanced past its netTime, plays through playOnce.
local function netThumps(tracks: { Trajectory.Trajectory }): number
	local memo: FeedbackMath.EventMemo = { last = nil }
	local n = 0
	for _, traj in tracks do
		local plan = BallSim.plan(traj)
		local netTime = plan.netTime
		assert(netTime, "path must hit the net")
		local hit = BallSim.netBounce(traj, netTime)
		if FeedbackMath.playOnce(memo, netTime, hit.p0) then
			n += 1
		end
	end
	return n
end

-- A spike-like path from 6 studs out into the net (BallSim.spec acceptance 2 shape), contact at t0.
local function intoNet(t0: number): Trajectory.Trajectory
	return Trajectory.new(Vector3.new(-6, 6, 0), Vector3.new(30, 6, 0), t0, nil, G)
end

-- Model of the dead ball's first contacts: the prediction's dead ball lands, then the answer's new dead ball is built
-- (the gate in render()). Returns the number of Bounce sounds over both dead balls' first contacts.
local function landingBounces(trajs: { Trajectory.Trajectory }, upTo: number): number
	local memo: FeedbackMath.EventMemo = { last = nil }
	local n = 0
	for _, traj in trajs do
		local plan = BallSim.plan(traj)
		local d = DeadBall.new(plan.landPos, Trajectory.velocityAt(traj, plan.landTime), plan.landTime)
		local repeatLanding = not FeedbackMath.playOnce(memo, plan.landTime, plan.landPos)
		local before = d.impacts
		DeadBall.advanceTo(d, upTo)
		local repeatOnly = repeatLanding and before == 0 and d.impacts == 1
		if d.impacts > before and not repeatOnly then
			n += 1
		end
	end
	return n
end

return function(test)
	-- R-143 -----------------------------------------------------------------------------------------------------------
	test(
		"R-143 holders: a player holder, a bot holder, a bot without the attribute, a rig without a root",
		function()
			local chars: { FakeChar } = {
				{ name = "player", root = "p.hrp", hold = true },
				{ name = "bot", root = "b.hrp", hold = true },
				{ name = "botIdle", root = "i.hrp" },
				{ name = "botFalse", root = "f.hrp", hold = false },
				{ name = "noRoot", hold = true },
			}
			expect.equal(holderNames(chars), "player@p.hrp,bot@b.hrp", "holders")
			expect.equal(holderNames({}), "", "nobody")
		end
	)

	test(
		"R-143 source: renderHeldBalls draws NetBots rigs through HeldBalls.holders; Players only -> caught",
		function()
			local src = source()
			local ok, why = heldSourceOk(src)
			expect.truthy(ok, `source: {why}`)
			-- mutation: the bots' rigs dropped from the candidates (the pre-fix Players-only loop)
			local mutated =
				string.gsub(src, 'local bots = Workspace:FindFirstChild%("NetBots"%)', "local bots = nil", 1)
			expect.truthy(mutated ~= src, "mutation applied")
			local mutOk = heldSourceOk(mutated)
			expect.equal(mutOk, false, "mutation (Players only) caught")
		end
	)

	-- R-146 -----------------------------------------------------------------------------------------------------------
	test("R-146 sameEvent table", function()
		local p = Vector3.new(0, 4, 2)
		local last = { at = 10, pos = p }
		local T, D = 0.05, 1
		expect.equal(FeedbackMath.sameEvent(nil, 10, p, T, D), false, "nil last")
		expect.equal(FeedbackMath.sameEvent(last, 10, p, T, D), true, "same time / pos")
		expect.equal(FeedbackMath.sameEvent(last, 10.04, p, T, D), true, "dt 0.04")
		expect.equal(FeedbackMath.sameEvent(last, 10.06, p, T, D), false, "dt 0.06")
		expect.equal(FeedbackMath.sameEvent(last, 9.94, p, T, D), false, "dt -0.06")
		expect.equal(FeedbackMath.sameEvent(last, 10, p + Vector3.new(0, 0, 1.5), T, D), false, "dist 1.5")
		expect.equal(FeedbackMath.sameEvent(last, 10, p + Vector3.new(0, 1, 0), T, D), true, "dist 1 (edge)")
		expect.equal(Config.Feedback.SameEventTime, 0.05, "Config SameEventTime")
		expect.equal(Config.Feedback.SameEventDistance, 1, "Config SameEventDistance")
	end)

	test("R-146 playOnce: a played event becomes last; a repeat leaves it", function()
		local memo: FeedbackMath.EventMemo = { last = nil }
		local p = Vector3.new(0, 3, 0)
		expect.equal(FeedbackMath.playOnce(memo, 10, p), true, "first plays")
		expect.equal(FeedbackMath.playOnce(memo, 10.03, p), false, "repeat 30 ms later")
		expect.equal((memo.last :: FeedbackMath.Event).at, 10, "last kept at the played one")
		expect.equal(FeedbackMath.playOnce(memo, 10.07, p), true, "70 ms after the played one -> plays")
	end)

	test(
		"R-146 model: prediction at 10.000 into the net, answer t0 10.004 -> one thump; no dedupe -> two",
		function()
			local pred, answer = intoNet(10.000), intoNet(10.004)
			local pp, ap = BallSim.plan(pred), BallSim.plan(answer)
			local pt, at = pp.netTime :: number, ap.netTime :: number
			expect.near(at - pt, 0.004, 1e-9, "netTimes 4 ms apart")
			local ph, ah = BallSim.netBounce(pred, pt).p0, BallSim.netBounce(answer, at).p0
			expect.near((ph - ah).Magnitude, 0, 1e-9, "same hit point")
			expect.equal(netThumps({ pred, answer }), 1, "one thump")
			-- mutation: no dedupe
			local real = FeedbackMath.sameEvent
			FeedbackMath.sameEvent = function(): boolean
				return false
			end
			local mutated = netThumps({ pred, answer })
			FeedbackMath.sameEvent = real
			expect.equal(mutated, 2, "mutation (no dedupe) -> two thumps (the bug)")
		end
	)

	test("R-146 a later touch into the net (0.2 s) and a tape hit after a net hit still thump", function()
		expect.equal(netThumps({ intoNet(10), intoNet(10.2) }), 2, "two touches 0.2 s apart -> two thumps")
		local memo: FeedbackMath.EventMemo = { last = nil }
		local netHit = Vector3.new(0, 3.5, 0)
		local tapeHit = Vector3.new(0, Config.Court.NetHeight, 0)
		expect.equal(FeedbackMath.playOnce(memo, 10, netHit), true, "net")
		expect.equal(FeedbackMath.playOnce(memo, 10.2, tapeHit), true, "tape 0.2 s later")
		expect.equal(
			FeedbackMath.playOnce(memo, 10.02, netHit + Vector3.new(0, 0, 2)),
			true,
			"2 studs away, 20 ms"
		)
	end)

	test(
		"R-146 dead ball: the answer's new dead ball does not replay the landing; a later rally's does",
		function()
			local function lob(t0: number): Trajectory.Trajectory
				return Trajectory.new(Vector3.new(-20, 8, 0), Vector3.new(-5, 10, 0), t0, nil, G)
			end
			local pred, answer = lob(10.000), lob(10.004)
			local land = BallSim.plan(answer).landTime
			local upTo = land + 0.01 -- just the first contact
			expect.equal(landingBounces({ pred, answer }, upTo), 1, "one landing thump")
			expect.equal(
				landingBounces({ lob(10), lob(15) }, BallSim.plan(lob(15)).landTime + 0.01),
				2,
				"two rallies"
			)
			-- the repeat suppresses only the first contact: later bounces of the new dead ball still play
			local later = BallSim.plan(answer).landTime + 2
			expect.equal(
				landingBounces({ pred, answer }, later),
				2,
				"a frame with later bounces plays (the latest)"
			)
			local real = FeedbackMath.sameEvent
			FeedbackMath.sameEvent = function(): boolean
				return false
			end
			local mutated = landingBounces({ pred, answer }, upTo)
			FeedbackMath.sameEvent = real
			expect.equal(mutated, 2, "mutation (no dedupe) -> landing played twice")
		end
	)

	test(
		"R-146 source: advance's NetHits and the new dead ball's landing go through playOnce; mutation caught",
		function()
			local src = source()
			local ok, why = thumpSourceOk(src)
			expect.truthy(ok, `source: {why}`)
			local mutated = string.gsub(
				src,
				"if audible and FeedbackMath%.playOnce%(netThump, netTime, t%.p0%) then",
				"if audible then",
				1
			)
			expect.truthy(mutated ~= src, "mutation applied")
			expect.equal((thumpSourceOk(mutated)), false, "mutation (net thump without dedupe) caught")
		end
	)
end
