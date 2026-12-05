--!strict
-- T-075: tests/RigFK stands the normalized T062 rig (every player since T-062) by default. Its rest pose against the
-- Studio numbers of T-062 (HipHeight 2.000, root Y 2.999, foot bottoms -0.0002) and the leg BodyAnimator reads.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local expect = require("./expect")

local function headTop(rig: any): number
	return rig.Head.cf.Position.Y + rig.Head.size.Y / 2
end

local function soles(rig: any): (number, number)
	local l, r = rig.LeftFoot, rig.RightFoot
	return l.cf.Position.Y - l.size.Y / 2, r.cf.Position.Y - r.size.Y / 2
end

return function(test)
	test("the default rig is T062: HipHeight 2.0, root Y 3.0, the same rig as an explicit T062", function()
		expect.equal(RigFK.DEFAULT, "T062")
		expect.equal(RigFK.HIP_HEIGHT, 2)
		expect.near(RigFK.rootCFrame().Position.Y, 3, 1e-6, "root = HipHeight + half the 2-stud root part")
		local pose = PoseMath.footPlant(PoseMath.expand(Config.Anim.Poses.Ready))
		local byDefault = RigFK.fk(pose)
		local explicit = RigFK.fk(pose, nil, "T062")
		for name, part in explicit do
			expect.vecNear(byDefault[name].cf.Position, part.cf.Position, 1e-6, name)
			expect.vecNear(byDefault[name].size, part.size, 1e-6, `{name} size`)
		end
		-- the classic rig is still there for BlockLeanClient's two-rig row, and differs
		expect.near(RigFK.rootCFrame("Classic").Position.Y, 3.15, 1e-6, "classic root")
	end)

	-- T-195 (R-023 fix 2, owed): every grounded hold as BodyAnimator writes it (PoseMath.footPlant) stands with both soles
	-- at 0.00 +- 0.03. Idle is pinned in IdleBreath.spec. Today (d2794940): Stance L +0.012 / R -0.097, Ready +0.066 / +0.066,
	-- BlockReady -0.113 / -0.113, SetReady -0.124 / -0.078. Drop `pending` in the commit that refits the holds.
	test(
		"R-023 fix 2: grounded holds (Stance, Ready, BlockReady, SetReady) have both soles at 0.00 +- 0.03",
		function()
			for _, name in { "Stance", "Ready", "BlockReady", "SetReady" } do
				local l, r = soles(RigFK.fk(PoseMath.footPlant(PoseMath.expand(Config.Anim.Poses[name]))))
				expect.near(l, 0, 0.03, `{name} left sole`)
				expect.near(r, 0, 0.03, `{name} right sole`)
			end
		end,
		{ pending = "R-023 fix 2" }
	)

	test("T062 rest pose: soles on the floor, head top 5.187 (Head part top - floor)", function()
		local rig = RigFK.fk({})
		local l, r = soles(rig)
		expect.near(l, 0, 1e-3, "left sole")
		expect.near(r, 0, 1e-3, "right sole")
		-- Studio (T-062) read 5.089 with BodyAnimator's standing pose on; the rest pose stands 0.098 taller (Q-093)
		expect.near(headTop(rig), 5.187, 0.01, "rest-pose head top")
		expect.truthy(headTop(rig) - Config.Court.CharacterHeight <= 0.1, "posed height within 0.1 of rest")
		-- the pre-T-062 classic rig stood 5.328 (heights x 1.05, head x 0.95)
		expect.near(headTop(RigFK.fk({}, nil, "Classic")), 5.328, 0.01, "classic head top")
	end)

	test("T062 leg = the attachments BodyAnimator reads (T-062 Studio: thigh 0.8219, shin 0.9262)", function()
		local leg = RigFK.leg()
		expect.near(leg.hipHalf, 0.5, 1e-6, "hip half width")
		expect.near(leg.thigh, 0.8219, 2e-4, "thigh")
		expect.near(leg.shin, 0.9262, 3e-4, "shin (right 0.9264, left 0.9262)")
		local classic = RigFK.leg("Classic")
		expect.near(classic.thigh, 0.8628, 2e-4, "classic thigh")
		expect.near(classic.shin, 0.9726, 2e-4, "classic shin")
		-- the hanging leg reaches from the hip joint to the ankle: hip Y - thigh - shin = ankle Y
		local _, joints = RigFK.fk({})
		expect.near(joints.RightHip.Y - leg.thigh - leg.shin, joints.RightAnkle.Y, 1e-6, "chain")
	end)
end
