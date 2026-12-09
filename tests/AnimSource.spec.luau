--!strict
-- T-087 spec 1: AnimSource — the inputs BodyAnimator's remote-character path reads, the ReplaySource that supplies them
-- from a recorded ReplayTrack, and the rule that BodyAnimator reads nothing else outside its LiveSource blocks.

local fs = require("@lune/fs")
local AnimSource = require("../src/shared/AnimSource")
local BlockReveal = require("../src/shared/BlockReveal")
local ReplayTrack = require("../src/shared/ReplayTrack")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local DT = 1 / 60
local BODY_ANIMATOR = "src/client/Controllers/BodyAnimator.luau"

local ACTORS: { ReplayTrack.Actor } = {
	{ key = "p77", name = "Human", team = "A", isBot = false, rigTemplate = "p77" },
	{ key = "bot3", name = "Bot 3", team = "B", isBot = true, rigTemplate = "bot3" },
}

-- 120 frames from gameT 10. Actor 1 runs +X at 6 studs/s, airborne on frames 40..60, absent on 90..95; actor 2 stands.
-- Frames 70..80 are a freeze (gameT stands still from frame 70 on, resumes on 81).
local function record(events: { ReplayTrack.Event }): ReplayTrack.Track
	local w =
		ReplayTrack.writer({ roundId = 4, mode = "Bots", scoreBefore = { A = 0, B = 0 }, actors = ACTORS })
	local g = 10
	for k = 1, 120 do
		if k > 1 and not (k > 70 and k <= 80) then
			g += DT
		end
		local x = -20 + (g - 10) * 6
		local samples: { [number]: ReplayTrack.Sample? } = {
			[2] = { cf = CFrame.new(5, 3, 1) },
		}
		if not (k >= 90 and k <= 95) then
			samples[1] = { cf = CFrame.new(x, 3, 0), airborne = k >= 40 and k <= 60 }
		end
		w:frame(5 + (k - 1) * DT, g, samples, nil)
		for _, e in events do
			if e.k == k then
				w:event(e)
			end
		end
	end
	return ReplayTrack.read(w:finish())
end

-- Source text with the `-- AnimSource:live-begin` … `-- AnimSource:live-end` blocks removed, then comments / strings.
local function outsideLive(src: string): string
	local out = string.gsub(src, "%-%- AnimSource:live%-begin.-%-%- AnimSource:live%-end", "")
	out = string.gsub(out, "%-%-%[(=*)%[.-%]%1%]", "")
	out = string.gsub(out, "%-%-[^\n]*", "")
	out = string.gsub(out, '"[^"\n]*"', '""')
	return out
end

return function(test)
	test("the interface: inputs and the attribute list match the AttrName type", function()
		expect.equal(
			table.concat(AnimSource.INPUTS, ","),
			"getAttribute,rootCFrame,velocity,airborne,now,hipHeight,launchVy,trajectory"
		)
		local src = fs.readFile("src/shared/AnimSource.luau")
		-- the union up to its blank line (stylua wraps it over several lines once it is long)
		local union = string.match(src, "export type AttrName =(.-)\n%s*\n") :: string
		local names = {}
		for n in string.gmatch(union, '"(%w+)"') do
			table.insert(names, n)
		end
		expect.equal(table.concat(names, ","), table.concat(AnimSource.ATTRIBUTES, ","))
		expect.equal(
			table.concat(AnimSource.ATTRIBUTES, ","),
			"NetPose,NetPoseCharge,NetServeHold,NetBlockLean,NetDiveAt,NetJumpPress"
		)
	end)

	test("BodyAnimator reads only the source outside its LiveSource blocks", function()
		local raw = fs.readFile(BODY_ANIMATOR)
		local _, begins = string.gsub(raw, "AnimSource:live%-begin", "")
		local _, ends = string.gsub(raw, "AnimSource:live%-end", "")
		expect.equal(begins, ends, "live blocks balanced")
		expect.truthy(begins >= 2, "the LiveSource and live hooks are marked")
		local src = outsideLive(raw)
		-- every read ReplaySource can't supply: the live rig, its replicated state, the live clocks / observers
		for _, banned in
			{
				"st%.root",
				"st%.humanoid",
				":GetAttribute%(",
				"BotLocomotion%.",
				"GameClock%.localNow",
				"FloorMaterial",
				"AssemblyLinearVelocity",
				"GetState%(",
			}
		do
			expect.equal(
				select(2, string.gsub(src, banned, "")),
				0,
				`BodyAnimator reads {banned} outside the live blocks`
			)
		end
		-- the local player's controllers only behind isLocal (a replay rig is never local): on the line itself or in the
		-- `if … isLocal …` up to 3 lines above it
		local lines: { string } = {}
		for line in string.gmatch(src, "[^\n]+") do
			table.insert(lines, line)
		end
		local guarded = 0
		for i, line in lines do
			if string.find(line, "CharacterController:") or string.find(line, "ActionController:") then
				local near = table.concat(lines, "\n", math.max(1, i - 3), i)
				expect.truthy(string.find(near, "isLocal") ~= nil, `local-only read without isLocal: {line}`)
				guarded += 1
			end
		end
		expect.equal(
			guarded,
			10,
			"GetNetPose, GetSpikeChargeStart, GetStandingHipHeight, GetStaminaFraction, GetBlockLean (T-109), GetDiveStart (R-173), "
				.. "GetArmedReceiveLeft + GetHitboxMult (T-202 part 2c), WasLastJumpRunning + GetLastJumpSpeedBonus (T-253 part B)"
		)
		-- the mutation check: the lint does see a read that bypasses the source
		local mutated = outsideLive(raw .. "\nlocal _x = st.root.CFrame\n")
		expect.equal(select(2, string.gsub(mutated, "st%.root", "")), 1)
	end)

	test("ReplaySource: attributes as of the frame, root, airborne, now, hipHeight, seek clamps", function()
		local track = record({
			{ k = 1, kind = "attr", actor = 1, name = "NetPose", value = "Stance", data = "character" },
			{ k = 1, kind = "attr", actor = 1, name = "NetPoseCharge", value = 0, data = "character" },
			{ k = 30, kind = "attr", actor = 1, name = "NetPose", value = "SpikeCharge", data = "character" },
			{ k = 30, kind = "attr", actor = 1, name = "NetPoseCharge", value = 0.25, data = "character" },
			{ k = 45, kind = "attr", actor = 1, name = "NetPoseCharge", value = 0.75, data = "character" },
			{ k = 61, kind = "attr", actor = 1, name = "NetPose", value = nil, data = "character" },
			{ k = 20, kind = "attr", actor = 2, name = "NetServeHold", value = true, data = "holder" },
			{ k = 25, kind = "attr", actor = 2, name = "NetDiveAt", value = 3, data = "holder" }, -- R-173: an input
			{ k = 26, kind = "attr", actor = 2, name = "NetBlocking", value = true, data = "holder" }, -- not an input
		})
		local index = AnimSource.index(track)
		local s = AnimSource.replay(index, 1, 2.1)
		expect.equal(s.kind, "replay")
		expect.equal(s:getAttribute("NetPose"), "Stance")
		for _, row in
			{
				{ 1, "Stance", 0 },
				{ 29, "Stance", 0 },
				{ 30, "SpikeCharge", 0.25 },
				{ 44, "SpikeCharge", 0.25 },
				{ 45, "SpikeCharge", 0.75 },
				{ 60, "SpikeCharge", 0.75 },
				{ 61, nil, 0.75 },
				{ 120, nil, 0.75 },
			}
		do
			s:seek(row[1] :: number)
			expect.equal(s:getAttribute("NetPose"), row[2], `NetPose @ {row[1]}`)
			expect.equal(s:getAttribute("NetPoseCharge"), row[3], `charge @ {row[1]}`)
		end
		local bot = AnimSource.replay(index, 2, 1.9)
		bot:seek(19)
		expect.equal(bot:getAttribute("NetServeHold"), nil)
		bot:seek(20)
		expect.equal(bot:getAttribute("NetServeHold"), true)
		expect.equal(index.attrs[2].NetBlocking, nil, "only AnimSource.ATTRIBUTES are indexed")
		bot:seek(24)
		expect.equal(bot:getAttribute("NetDiveAt"), nil)
		bot:seek(25)
		expect.equal(bot:getAttribute("NetDiveAt"), 3, "R-173: the holder's dive stamp replays")
		expect.equal(bot:hipHeight(), 1.9)
		-- root / airborne / now
		s:seek(39)
		expect.equal(s:airborne(), false)
		s:seek(40)
		expect.equal(s:airborne(), true)
		expect.near(s:now(), 10 + 39 * DT, 1e-9)
		expect.vecNear(s:rootCFrame().Position, Vector3.new(-20 + 39 * DT * 6, 3, 0), 0.006)
		s:seek(92) -- absent
		expect.equal(s:airborne(), false)
		expect.vecNear(s:velocity(), Vector3.zero, 0)
		s:seek(-5)
		expect.equal(s.k, 1)
		s:seek(10 ^ 6)
		expect.equal(s.k, 120)
	end)

	test("ReplaySource velocity: finite difference over gameT, across a freeze, zero after a gap", function()
		local track = record({})
		local s = AnimSource.replay(AnimSource.index(track), 1, 2)
		for _, k in { 2, 10, 50, 70 } do
			s:seek(k)
			expect.near(s:velocity().X, 6, 0.6, `vx @ {k}`) -- 1/200-stud quantisation over one frame
		end
		s:seek(1)
		expect.vecNear(s:velocity(), Vector3.zero, 0, "first frame")
		-- inside the freeze gameT stands still: skip back to the last frame that moved time (≤ 8 back)
		s:seek(75)
		expect.near(
			s:velocity().X,
			6,
			0.6,
			"5 frames into the freeze: the motion up to the last frame that moved time"
		)
		s:seek(81)
		expect.near(s:velocity().X, 6, 0.6, "first frame after the freeze")
		s:seek(96) -- back after the 90..95 gap: no previous sample
		expect.vecNear(s:velocity(), Vector3.zero, 0)
		local still = AnimSource.replay(AnimSource.index(track), 2, 2)
		still:seek(50)
		expect.vecNear(still:velocity(), Vector3.zero, 1e-9)
	end)

	test("touches: recorded trajectory payloads rebuilt for the animator; toucher -> actor", function()
		local spike = {
			p0 = Vector3.new(1, 10, 2),
			v0 = Vector3.new(-40, -10, 3),
			t0 = 10.5,
			gravity = 120,
			drag = 0,
			kind = "Spike",
			toucher = -3,
			requestTime = 10.49,
		}
		local block = {
			p0 = Vector3.new(0, 10, 2),
			v0 = Vector3.new(5, 2, 0),
			t0 = 10.6,
			gravity = 120,
			drag = 0,
			kind = "Block",
			toucher = 77,
			serverResolved = true,
			spike = spike,
		}
		local set = {
			p0 = Vector3.new(0, 6, 0),
			v0 = Vector3.new(-3, 20, 0),
			t0 = 10.2,
			gravity = 120,
			drag = 0,
			kind = "Set",
			toucher = -3,
			requestTime = 10.19,
		}
		-- R-201: a receive recorded after the ball was cleared: no incoming path
		local after = table.clone(set)
		after.kind, after.t0 = "Receive", 10.8
		local track = record({
			{ k = 12, kind = "trajectory", data = ReplayTrack.encodeData(set) },
			{ k = 37, kind = "trajectory", data = ReplayTrack.encodeData(block) },
			{ k = 37, kind = "trajectory", data = "" }, -- a cleared ball: not a touch
			{ k = 45, kind = "trajectory", data = ReplayTrack.encodeData(after) },
			{ k = 50, kind = "trajectory", data = "{broken" },
		})
		local index = AnimSource.index(track)
		expect.equal(index.actorOf[77], 1)
		expect.equal(index.actorOf[-3], 2)
		expect.equal(#index.touchesAt[12], 1)
		expect.equal(#index.touchesAt[37], 1)
		expect.equal(index.touchesAt[50], nil)
		local s = index.touchesAt[12][1]
		expect.equal(s.kind, "Set")
		expect.equal(s.toucher, -3)
		expect.near(s.requestTime :: number, 10.19, 1e-12)
		expect.vecNear(s.v0, Vector3.new(-3, 20, 0), 1e-12)
		local b = index.touchesAt[37][1]
		expect.equal(b.serverResolved, true)
		-- R-201: each touch's incoming speed is the previous recorded path's |velocityAt| at its t0 (the server's number):
		-- the set (the first path) has none; the block's is the set path at 10.6; the receive after a cleared ball has none
		expect.equal(s.incoming, nil, "the first path has no incoming path")
		expect.near(s.t0 :: number, 10.2, 1e-12)
		local setPath = Trajectory.new(set.p0, set.v0, set.t0, nil, set.gravity, set.drag)
		expect.near(
			b.incoming :: number,
			Trajectory.velocityAt(setPath, 10.6).Magnitude,
			1e-9,
			"the block's incoming"
		)
		expect.equal(index.touchesAt[45][1].incoming, nil, "after a cleared ball")
		local revealed = BlockReveal.spikeFromPayload(b.spike)
		expect.truthy(revealed ~= nil, "the recorded spike passes BlockReveal")
		expect.equal((revealed :: any).toucher, -3)
		expect.equal(AnimSource.touchPayload(nil), nil)
		expect.equal(AnimSource.touchPayload(ReplayTrack.encodeData({ kind = "Set" })), nil, "no v0")
		expect.equal(AnimSource.userIdOfKey("p12"), 12)
		expect.equal(AnimSource.userIdOfKey("p-1"), -1)
		expect.equal(AnimSource.userIdOfKey("bot5"), -5)
		expect.equal(AnimSource.userIdOfKey("x"), nil)
	end)

	test(
		"prerollStart: the first frame within the window, freezes counted in game time, deterministic",
		function()
			local track = record({})
			expect.equal(AnimSource.prerollStart(track, 1, 2), 1)
			expect.equal(AnimSource.prerollStart(track, 60, 0.51), 30) -- 30 frames = 0.5 s back
			-- frame 100: 0.5 s of game time back spans the 10 frozen frames (70..80 share one gameT)
			expect.equal(AnimSource.prerollStart(track, 100, 0.51), 60)
			expect.equal(AnimSource.prerollStart(track, 100, 0.5), AnimSource.prerollStart(track, 100, 0.5))
			expect.equal(AnimSource.prerollStart(track, 999, 1), 1)
		end
	)
end
