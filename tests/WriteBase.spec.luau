--!strict
-- R-024: PoseMath.transformBase - the base a joint's pose blends over (BodyAnimator writeJoints).

local PoseMath = require("../src/shared/PoseMath")
local expect = require("./expect")

local EPS = 1e-3

-- One BodyAnimator joint over a blend-out (QuadOut, 0.15 s at 60 fps) from pose `p` to weight 0, with the Animator
-- writing `anim` before us every frame (or never when `anim` is nil). Returns the worst jump between two frames
-- (radians of the joint's Y axis + studs) and the modes seen.
-- `old` = the pre-R-024 rule (no Animator memory).
local function blendOut(p: CFrame, anim: CFrame?, old: boolean?): (number, { [string]: number })
	local transform = CFrame.identity
	local written: CFrame? = nil
	local animBase: CFrame? = nil
	local modes: { [string]: number } = {}
	local last: CFrame? = nil
	local worst = 0
	local frames = 0.15 * 60
	for f = 0, frames + 3 do
		if anim then
			transform = anim -- the Animator writes before PreSimulation
		end
		local k = math.clamp(f / frames, 0, 1)
		local w = 1 - (1 - (1 - k) * (1 - k)) -- 1 - QuadOut(k)
		local mode, base, keep = PoseMath.transformBase(transform, written, animBase, EPS)
		animBase = if old then nil else keep
		modes[mode] = (modes[mode] or 0) + 1
		if w <= 0 then
			if written then
				if mode == "identity" then
					transform = CFrame.identity
				end
				written = nil
			end
			animBase = nil
		else
			transform = base:Lerp(p, w)
			written = transform
		end
		if last then
			local jump = (transform.YVector - last.YVector).Magnitude
				+ (transform.Position - last.Position).Magnitude
			worst = math.max(worst, jump)
		end
		last = transform
	end
	return worst, modes
end

return function(test)
	test("transformBase: Animator wrote / kept / identity", function()
		local a = CFrame.Angles(0.3, 0, 0)
		local mine = CFrame.Angles(0.5, 0, 0)
		local mode, base, keep = PoseMath.transformBase(a, mine, nil, EPS)
		expect.equal(mode, "animator")
		expect.truthy(PoseMath.cframeNear(base, a, 1e-9))
		expect.truthy(keep ~= nil and PoseMath.cframeNear(keep, a, 1e-9))
		-- our write equals the Animator's last value and nothing changed: keep blending over the Animator's value
		mode, base, keep = PoseMath.transformBase(a, a * CFrame.Angles(2e-4, 0, 0), a, EPS)
		expect.equal(mode, "kept")
		expect.truthy(PoseMath.cframeNear(base, a, 1e-9))
		-- nothing wrote since us and our value isn't the Animator's: identity, stale Animator value dropped
		mode, base, keep = PoseMath.transformBase(mine, mine, a, EPS)
		expect.equal(mode, "identity")
		expect.truthy(PoseMath.cframeNear(base, CFrame.identity, 1e-9))
		expect.equal(keep, nil)
		-- first write: whatever is there is the base
		mode = PoseMath.transformBase(mine, nil, nil, EPS)
		expect.equal(mode, "animator")
	end)

	test("blend-out onto the Animator's pose never drops to identity (the post-dive leg pop)", function()
		-- the misfire needs our output within 1e-3 of the Animator's on the last fading frame (w 0.0123 at 60 fps), i.e.
		-- a joint whose hold value is within ~4.6 deg of the idle's: here 2 deg apart, 12 deg away from identity.
		local knee = CFrame.Angles(math.rad(-14), 0, 0)
		local idle = CFrame.Angles(math.rad(-12), 0, 0)
		local worst, modes = blendOut(knee, idle)
		expect.equal(modes.identity, nil)
		expect.truthy(worst < math.rad(1)) -- only the 2 deg blend itself
		-- far apart (44 deg) never converges inside 1e-3: no identity either way
		local far = CFrame.Angles(math.rad(-50), 0, 0)
		local _, farModes = blendOut(far, CFrame.Angles(math.rad(-6), 0, 0))
		expect.equal(farModes.identity, nil)
		-- the old rule reproduces the pop: an identity frame and a jump of the whole idle angle
		local oldWorst, oldModes = blendOut(knee, idle, true)
		expect.truthy((oldModes.identity or 0) > 0)
		expect.truthy(oldWorst > math.rad(10))
	end)

	test("no Animator: the blend-out still ends on identity without feedback", function()
		local worst, modes = blendOut(CFrame.Angles(math.rad(-50), 0, 0), nil)
		expect.equal(modes.kept, nil)
		expect.truthy((modes.identity or 0) > 0)
		expect.truthy(worst < math.rad(12))
	end)
end
