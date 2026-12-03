--!strict
-- T-109 part 2 (GDD 3.7 "Block glide + lean"): the client half of the block lean. Pure rows on the code the client runs
-- (TouchMath.blockLeanTrack / blockLeanRoll / blockLeanRootPre), a forward-kinematics row on the real rig (the whole
-- body rolls about the facing axis through the root; the arms don't move relative to the torso), and source rows on the
-- wiring (InputController's A / D sides, ActionController's sweep + Block payload, RootReport, BodyAnimator, visualizer).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local RigFK = require("./RigFK")
local expect = require("./expect")

local POSES = Config.Anim.Poses
local EPS = 1e-4

local function near(a: Vector3, b: Vector3, eps: number?): boolean
	return (a - b).Magnitude <= (eps or EPS)
end

local function read(path: string): string
	return fs.readFile(path)
end

-- The function body that starts at `header` (up to the next top-level `end`).
local function body(src: string, header: string): string
	local start = string.find(src, header, 1, true)
	assert(start, "missing " .. header)
	local stop = string.find(src, "\nend\n", start, true)
	return string.sub(src, start, stop or #src)
end

return function(test)
	test(
		"the body roll's up = the leaned block box's up, any yaw; facing unchanged; upright = identity",
		function()
			expect.truthy(TouchMath.blockLeanRoll(0) == CFrame.identity)
			expect.truthy(TouchMath.blockLeanRoll(nil) == CFrame.identity)
			expect.truthy(TouchMath.blockLeanRootPre(CFrame.new(0, -1, 0), 0) == nil)
			for _, yaw in { 0, 37, 90, 180, 251 } do
				local root = CFrame.new(3, 5, -2) * CFrame.Angles(0, math.rad(yaw), 0)
				for _, side in { -1, 1 } do
					local leaned = root * TouchMath.blockLeanRoll(side)
					local box = TouchMath.blockBox(root, 1, side)
					expect.truthy(
						near(leaned.UpVector, box.UpVector),
						`yaw {yaw} side {side}: body up = box up`
					)
					expect.truthy(
						near(leaned.LookVector, root.LookVector),
						"the roll keeps the facing (roll axis)"
					)
					expect.truthy(near(leaned.Position, root.Position), "pivot = the root position")
					local deg = math.deg(math.acos(math.clamp(leaned.UpVector.Y, -1, 1)))
					expect.near(deg, Config.Block.LeanAngle, 1e-3)
					-- toward the held side: D (+1) tips the top to the player's right (facing x up)
					local right = root.LookVector:Cross(Vector3.yAxis)
					expect.truthy(leaned.UpVector:Dot(right) * side > 0.4, "tilts toward the held side")
				end
			end
		end
	)

	test(
		"FK: the whole rig rolls about the facing axis through the root; arms unchanged relative to the torso",
		function()
			for _, rigName in { "Classic", "T062" } do
				local c0 = RigFK.rootC0(rigName :: any)
				local upright = RigFK.fk(POSES.Block, nil, rigName :: any)
				local hrp = upright.HumanoidRootPart.cf
				for _, side in { -1, 1 } do
					local pre = TouchMath.blockLeanRootPre(c0, side)
					local leaned = RigFK.fk(POSES.Block, nil, rigName :: any, nil, pre)
					-- the world roll about the root: hrp x roll x hrp^-1
					local world = hrp * TouchMath.blockLeanRoll(side) * hrp:Inverse()
					for name, part in upright do
						if name == "HumanoidRootPart" then
							continue -- the physics root never rolls (checked below); the body hangs from it
						end
						local want = world * part.cf
						local got = leaned[name].cf
						expect.truthy(
							near(got.Position, want.Position),
							`{rigName} {name} side {side}: position rolled`
						)
						expect.truthy(
							near(got.UpVector, want.UpVector),
							`{rigName} {name} side {side}: orientation rolled`
						)
						expect.truthy(near(got.LookVector, want.LookVector), `{rigName} {name}: look rolled`)
					end
					expect.truthy(
						near(leaned.HumanoidRootPart.cf.Position, hrp.Position),
						"the root part itself stays"
					)
					for _, arm in { "RightHand", "LeftHand", "RightUpperArm", "LeftLowerArm" } do
						local rel0 = upright.UpperTorso.cf:ToObjectSpace(upright[arm].cf)
						local rel1 = leaned.UpperTorso.cf:ToObjectSpace(leaned[arm].cf)
						expect.truthy(
							near(rel0.Position, rel1.Position),
							`{arm} relative to the torso unchanged`
						)
					end
					-- the rig faces -Z, so its right is +X: D (+1) tips the head (above the root) toward +X, A toward -X
					local dx = leaned.Head.cf.Position.X - upright.Head.cf.Position.X
					expect.truthy(
						dx * side > 0.3,
						`side {side}: the head tips toward the held side (dx {dx})`
					)
				end
			end
		end
	)

	test(
		"lean tracking at 30 / 60 / 144 fps: on from the press frame, off on the release frame, no in-between",
		function()
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				-- airborne block from frame 0; D pressed during frame 10 (seen at frame 10), released during frame 30
				local s: TouchMath.LeanState = { side = 0 }
				local prev = 100
				for frame = 1, 45 do
					local now = 100 + frame * dt
					local dHeld = frame >= 10 and frame < 30
					local next = TouchMath.blockLeanTrack(s, false, dHeld, true, prev)
					if frame == 10 then
						expect.equal(next.side, 1)
						expect.near(next.at :: number, prev, 1e-9) -- the press frame's sweep start
						-- a ball entering anywhere in the press frame (prev .. now) is judged leaned by the server
						for _, u in { 0, 0.5, 1 } do
							local ct = prev + u * (now - prev)
							local leanAt = math.min(next.at :: number, ct)
							expect.equal(TouchMath.blockLeanAtContact(next.side, leanAt, ct), 1)
						end
					elseif frame > 10 and frame < 30 then
						expect.truthy(next == s, "unchanged side returns the same state (leanAt kept)")
					end
					expect.equal(next.side, if dHeld then 1 else 0)
					if next.side == 0 then
						expect.equal(next.at, nil)
					end
					-- the drawn roll is exactly 0 or the full angle
					local up = TouchMath.blockLeanRoll(next.side).UpVector
					local deg = math.deg(math.acos(math.clamp(up.Y, -1, 1)))
					expect.truthy(
						math.abs(deg) < 1e-6 or math.abs(deg - Config.Block.LeanAngle) < 1e-3,
						`{fps} fps: {deg}`
					)
					s = next
					prev = now
				end
			end
			local s0: TouchMath.LeanState = { side = 0 }
			expect.equal(TouchMath.blockLeanTrack(s0, true, true, true, 1).side, 0) -- both held
			expect.equal(TouchMath.blockLeanTrack(s0, true, false, false, 1).side, 0) -- not blocking / grounded
			expect.equal(TouchMath.blockLeanTrack(s0, true, false, true, 1).side, -1) -- A
			local d = TouchMath.blockLeanTrack(s0, false, true, true, 1)
			expect.equal(TouchMath.blockLeanTrack(d, false, true, false, 2).side, 0) -- landing drops it at once
			local a = TouchMath.blockLeanTrack(d, true, false, true, 3) -- D -> A directly
			expect.equal(a.side, -1)
			expect.equal(a.at, 3)
		end
	)

	test("wiring: A / D sides, leaned sweep + Block payload, RootReport, body roll, visualizer", function()
		local input = read("src/client/Controllers/InputController.luau")
		for _, pair in
			{
				'%[Enum.KeyCode.A%] = "A"',
				'%[Enum.KeyCode.D%] = "D"',
				'%[Enum.KeyCode.Left%] = "A"',
				'%[Enum.KeyCode.Right%] = "D"',
			}
		do
			expect.truthy(string.find(input, pair) ~= nil, pair)
		end
		expect.truthy(string.find(input, 'SideA = "A", SideD = "D"', 1, true) ~= nil, "harness inject sides")
		-- the lean sides are released with everything else (lock, focus loss)
		expect.truthy(string.find(body(input, "local function releaseAll"), "sideHeld", 1, true) ~= nil)

		local action = read("src/client/Controllers/ActionController.luau")
		local fire = body(action, "local function fireBlock")
		expect.truthy(
			string.find(fire, "lean = blockLean.side", 1, true) ~= nil,
			"Block request sends the side"
		)
		expect.truthy(
			string.find(
				fire,
				"leanAt = if blockLean.at then math.min(blockLean.at, clientTime) else nil",
				1,
				true
			) ~= nil
		)
		expect.truthy(string.find(fire, "TouchMath.buildBlock(", 1, true) ~= nil)
		local predict = string.sub(fire, string.find(fire, "TouchMath.buildBlock(", 1, true) :: number)
		predict = string.sub(predict, 1, string.find(predict, "BallRenderer:Predict", 1, true) :: number)
		expect.truthy(string.find(predict, "lean", 1, true) == nil, "the predicted deflection takes no lean")
		local step = body(action, "local function stepBlock")
		expect.truthy(
			string.find(
				step,
				"blockSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0, blockLean.side)",
				1,
				true
			) ~= nil,
			"the client hit test uses the leaned box"
		)
		local track = body(action, "local function stepBuffers")
		expect.truthy(string.find(track, "TouchMath.blockLeanTrack(", 1, true) ~= nil)
		expect.truthy(string.find(track, "st.blockHeld and airborne()", 1, true) ~= nil)
		-- tracked before the block sweep runs in the same frame
		expect.truthy(
			(string.find(track, "blockLeanTrack", 1, true) :: number)
				< string.find(track, "stepBlock()", 1, true) :: number
		)

		local report = read("src/client/Controllers/RootReportController.luau")
		expect.truthy(string.find(report, "SetLeanSource(function(): number", 1, true) ~= nil)
		expect.truthy(string.find(report, "ActionController:GetBlockLean()", 1, true) ~= nil)

		local anim = read("src/client/Controllers/BodyAnimator.luau")
		expect.truthy(string.find(anim, "TouchMath.blockLeanRootPre(c0, side)", 1, true) ~= nil)
		-- both joint kinds: Motor6D (C0) and the normalized avatar's AnimationConstraint (Attachment0), found in Studio;
		-- T-159 item 1 moved the class switch and the writer to JointWriter (rows in JointWriter.spec)
		local writer = read("src/shared/JointWriter.luau")
		expect.truthy(string.find(anim, "JointWriter.parentFrame(joint)", 1, true) ~= nil)
		expect.truthy(string.find(writer, "return joint.C0", 1, true) ~= nil)
		expect.truthy(string.find(writer, "return if att then att.CFrame else nil", 1, true) ~= nil)
		expect.truthy(
			string.find(writer, "final = preJ * final", 1, true) ~= nil,
			"pre-multiplied (about the root)"
		)
		expect.truthy(string.find(anim, "rootPre = leanRootPre(st, leanSide)", 1, true) ~= nil)

		local vis = read("src/client/Controllers/HitboxVisualizer.luau")
		-- T-111 part 1b: the drawn Block is TouchMath.hitShape's (Box or Sphere), with the lean.
		expect.truthy(string.find(vis, "TouchMath.hitShape(", 1, true) ~= nil)
		expect.truthy(string.find(vis, 'if kind == "Block" then lean else nil', 1, true) ~= nil)
		expect.truthy(
			string.find(vis, "blockSweepHit(from, ballPos, root.CFrame, hitboxMult, 0, lean)", 1, true) ~= nil
		)
	end)
end
