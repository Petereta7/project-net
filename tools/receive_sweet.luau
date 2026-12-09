--!strict
-- T-260 (A-262): print the receive platform's sweet point (the forearm-mid, ArmReach.platformPoint: Anim.ReceiveContact
-- .Proximal up each forearm from the wrist, midway between the arms) in the root frame for the receive poses, on the
-- T062 rig, root upright at (0, 3, 0) facing +X, feet planted (PoseMath.footPlant, as tools/hitbox_body). Config
-- Bot.ReceiveSweet = { fwd, up } is the ReceiveContact row of this readout (`lune run tools/receive_sweet`). Not in the build.

local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local ArmReach = require("../src/shared/ArmReach")

local ROOT = CFrame.lookAt(Vector3.new(0, 3, 0), Vector3.new(10, 3, 0))
local proximal = Config.Anim.ReceiveContact.Proximal

local names = {}
for k in Config.Anim.Poses do
	table.insert(names, k)
end
table.sort(names)
for _, n in names do
	local ok, pose = pcall(function()
		return PoseMath.footPlant(PoseMath.expand(Config.Anim.Poses[n]))
	end)
	if ok then
		local torso = ArmReach.torsoFrame(ROOT, pose, ArmReach.T062)
		local fp = ArmReach.platformPoint(torso, pose, ArmReach.T062, proximal)
		local l = ROOT:PointToObjectSpace(fp)
		print(string.format("%-22s fwd %6.3f  up %6.3f  side %6.3f", n, -l.Z, l.Y, l.X))
	end
end
local cur = Config.Bot.ReceiveSweet
if cur then
	print(string.format("Config Bot.ReceiveSweet  fwd %6.3f  up %6.3f", cur.fwd, cur.up))
end
