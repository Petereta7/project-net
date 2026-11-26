--!strict
-- Avatar (T-062): normalized body scales from Config.

local Avatar = require("../src/shared/Avatar")
local Config = require("../src/shared/Config")
local expect = require("./expect")

return function(test)
	test("T-062: target scales are the Roblox defaults from Config.Avatar", function()
		local t = Avatar.targetScales()
		expect.equal(t.HeightScale, 1, "HeightScale")
		expect.equal(t.WidthScale, 1, "WidthScale")
		expect.equal(t.DepthScale, 1, "DepthScale")
		expect.equal(t.HeadScale, 1, "HeadScale")
		expect.equal(t.ProportionScale, 0, "ProportionScale")
		expect.equal(t.BodyTypeScale, 0, "BodyTypeScale")
		local count = 0
		for name, value in t do
			count += 1
			expect.equal(value, (Config.Avatar.Scales :: any)[name], name)
		end
		expect.equal(count, 6, "exactly six scales")
	end)

	test("T-062: differs spots any off-default scale and ignores float noise", function()
		local target = Avatar.targetScales()
		expect.equal(Avatar.differs(Avatar.targetScales(), target), false, "defaults")
		local human = Avatar.targetScales()
		human.HeightScale = 1.05
		human.HeadScale = 0.95
		expect.truthy(Avatar.differs(human, target), "X-006 avatar 1.05 / 0.95")
		local noisy = Avatar.targetScales()
		noisy.WidthScale = 1 + 1e-6
		expect.equal(Avatar.differs(noisy, target), false, "float32 noise")
		local missing = Avatar.targetScales()
		missing.BodyTypeScale = nil :: any
		expect.truthy(Avatar.differs(missing, target), "missing value")
	end)
end
