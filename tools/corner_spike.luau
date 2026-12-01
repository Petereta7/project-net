--!strict
-- T-135 item 6 (tester: "it's weird when u hit it far corners, it moves unnaturally"): a straight spike vs a
-- cross-court spike to the far corner at the same power (full charge, power 1), from the Ball Physics editor's spike
-- contact. Prints, per shot: the look (yaw / pitch), flight time, landing, horizontal speed at the touch / the net /
-- the landing, the descent angle at the landing, and the largest sideways distance from the launch's vertical plane.
-- Usage: lune run tools/corner_spike
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local Court = require("../src/shared/Court")
local Trajectory = require("../src/shared/Trajectory")

local contact = BallPhysicsEdit.contact("Spike")

local function horiz(v: Vector3): number
	return Vector3.new(v.X, 0, v.Z).Magnitude
end

-- pitch (deg) whose spike lands at horizontal distance `dist` along yaw `yaw` (bisection; landing distance grows with pitch
-- on the low branch)
local function pitchFor(yaw: number, dist: number): number
	local lo, hi = -60, 20
	for _ = 1, 60 do
		local m = (lo + hi) / 2
		local f = BallPhysicsEdit.flight(BallPhysicsEdit.demoShot("Spike", yaw, m, 1))
		local d = horiz(f.landPos - contact)
		if d < dist then
			lo = m
		else
			hi = m
		end
	end
	return (lo + hi) / 2
end

local function report(name: string, yaw: number, pitch: number)
	local traj = BallPhysicsEdit.demoShot("Spike", yaw, pitch, 1)
	local f = BallPhysicsEdit.flight(traj)
	local seg = f.segments[1].traj
	local netT = Trajectory.planeCrossTime(seg, "X", 0, f.landTime)
	local vLand = Trajectory.velocityAt(seg, f.landTime)
	local dir = Vector3.new(seg.v0.X, 0, seg.v0.Z).Unit
	local side = dir:Cross(Vector3.yAxis)
	local maxSide = 0
	for i = 0, 50 do
		local p = Trajectory.positionAt(seg, f.landTime * i / 50) - contact
		maxSide = math.max(maxSide, math.abs(p:Dot(side)))
	end
	print(
		string.format(
			"%-9s yaw %6.2f pitch %6.2f | T %.3f s | land (%.1f, %.1f) %s | dist %.1f | vh touch %.1f net %s land %.1f (%.0f %%) | descent %.1f deg | side dev %.4f | events %s",
			name,
			yaw,
			pitch,
			f.landTime,
			f.landPos.X,
			f.landPos.Z,
			if Court.isIn(f.landPos) then "in" else "OUT",
			horiz(f.landPos - contact),
			horiz(seg.v0),
			if netT then string.format("%.1f", horiz(Trajectory.velocityAt(seg, netT))) else "-",
			horiz(vLand),
			100 * horiz(vLand) / horiz(seg.v0),
			math.deg(math.atan2(-vLand.Y, horiz(vLand))),
			maxSide,
			table.concat(f.events, ",")
		)
	)
end

local hl, hw = Court.halfLength(), Court.halfWidth()
local deep = Vector3.new(hl - 2, 0, 0) - Vector3.new(contact.X, 0, contact.Z)
local corner = Vector3.new(hl - 2, 0, hw - 2) - Vector3.new(contact.X, 0, contact.Z)
local cornerYaw = -math.deg(math.atan2(corner.Z, corner.X)) -- rotateYaw: + turns toward -Z
print(`contact {contact}; court half length {hl}, half width {hw}`)
print("-- same look pitch, straight vs corner yaw:")
for _, pitch in { -20, -12, -6 } do
	report("straight", 0, pitch)
	report("corner", cornerYaw, pitch)
end
print("-- each aimed to land 2 studs inside the far line (deep middle vs deep corner):")
report("deep mid", 0, pitchFor(0, deep.Magnitude))
report("deep cnr", cornerYaw, pitchFor(cornerYaw, corner.Magnitude))
