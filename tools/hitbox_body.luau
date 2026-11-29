--!strict
-- T-080 offline check (lune run tools/hitbox_body): every touch's contact pose on the T062 rig (tests/RigFK) against its
-- hitbox from TouchMath, root upright at (0, 3, 0) facing -Z. Prints each body part centre in the hitbox's space and
-- the serve hand vs TouchMath.serveHand. Not part of the game build; tests/HitboxBody.spec.luau guards the same numbers.

local roblox = require("@lune/roblox") :: any
local globals = getfenv()
for _, name in { "Vector3", "CFrame", "Color3", "Enum", "NumberRange", "Vector2" } do
	globals[name] = roblox[name]
end

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local TouchMath = require("../src/shared/TouchMath")
local RigFK = require("../tests/RigFK")

local ROOT = CFrame.new(0, 3, 0)

local function rig(poseName: string, cocking: boolean?)
	local pose = PoseMath.footPlant(PoseMath.expand(Config.Anim.Poses[poseName]))
	local r = RigFK.fk(pose, cocking, "T062")
	return r
end

local function fmt(v: Vector3): string
	return string.format("(%+.2f, %+.2f, %+.2f)", v.X, v.Y, v.Z)
end

local function boxReport(label: string, poseName: string, box: CFrame, size: Vector3, parts: { string })
	local r = rig(poseName)
	print(`{label} [{poseName}] box size {fmt(size)}`)
	for _, p in parts do
		local l = box:PointToObjectSpace(r[p].cf.Position)
		local margin =
			math.min(size.X / 2 - math.abs(l.X), size.Y / 2 - math.abs(l.Y), size.Z / 2 - math.abs(l.Z))
		print(string.format("  %-14s local %s  margin %+.2f", p, fmt(l), margin))
	end
end

local ARMS = { "RightHand", "LeftHand", "RightLowerArm", "LeftLowerArm" }
local rb, rs = TouchMath.receiveBox(ROOT, 1)
boxReport("Receive", "ReceiveContact", rb, rs, ARMS)
local sb, ss = TouchMath.setBox(ROOT, 1)
boxReport("Set", "SetExtend", sb, ss, ARMS)
local bb, bs = TouchMath.blockBox(ROOT, 1)
boxReport("Block", "Block", bb, bs, ARMS)
local db, ds = TouchMath.diveBox(ROOT, 1)
boxReport("Dive", "DiveContact", db, ds, ARMS) -- T-106: the reach (right) hand is the one that must be inside

local sc, sr = TouchMath.spikeHand(ROOT, 1)
local sp = rig("SpikeAction", true)
print(
	`Spike sphere {fmt(sc - ROOT.Position)} r {sr}: R hand {fmt(sp.RightHand.cf.Position - ROOT.Position)} dist {string.format(
		"%.2f",
		(sp.RightHand.cf.Position - sc).Magnitude
	)}`
)
local vc, vr = TouchMath.serveHand(ROOT, 1)
local sv = rig("ServePunch", true)
print(
	`Serve sphere {fmt(vc - ROOT.Position)} r {vr}: R hand {fmt(sv.RightHand.cf.Position - ROOT.Position)} dist {string.format(
		"%.2f",
		(sv.RightHand.cf.Position - vc).Magnitude
	)}`
)
