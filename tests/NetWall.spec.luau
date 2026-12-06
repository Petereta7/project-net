--!strict
-- T-128: the character-only net wall + no character-character collision.
--   * geometry from Config (Court.netWall): in the net plane, floor to above the highest jump apex, court width +
--     overhang each side, thin; the off-court spawn is outside it;
--   * the collision-group table: only CharacterRoots (the HumanoidRootPart) <-> NetWall (the posed body may reach over;
--     a dive pose swung deep into the thin wall pushed the body through it in Studio), no character <-> character
--     (item 6), characters <-> Default (floor) yes, NetWall <-> Default no (the ball, replay rigs, visuals, raycasts);
--     ensure() is idempotent;
--   * the player's dive lunge (an unlimited-force LinearVelocity) is cut at the wall: Court.lungeTowardWall;
--   * the source wiring: CourtService's wall (invisible, CanTouch false, the NetWall group), players / bots / dummies
--     tagged, nothing reads a wall touch (pressing against it is not a fault, GDD 3.13);
--   * bots obey it: BotDriver pins every root at the wall's body clear on run, running-jump carry, glide and dive
--     toward the net at 30 / 60 / 144 fps; the planner's NET_CLEAR is the same bound.
-- Mutation: a CollisionGroups table with Characters <-> Characters true is caught by the table row (checked here on a
-- copy).

local fs = require("@lune/fs")

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local CollisionGroups = require("../src/shared/CollisionGroups")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Body = BotDriver.Body
type Task = BotBrain.Task

local STAND = BotBrain.STANDING_Y
local SIDE = 1

local function newBody(pos: Vector3): Body
	return {
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BotBrain.netFacing(SIDE),
		side = SIDE,
		air = nil,
		lastAir = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = false,
		stance = false,
		dive = nil,
		press = nil,
		task = nil,
		passive = false,
	}
end

local function adapter(): BotDriver.Adapter
	return {
		staminaValue = function(): number
			return 100
		end,
		stamina = function(_dt: number, _g: number, _s: boolean) end,
		jumpCharge = function(charge: number, _g: number): number
			return charge
		end,
		diveAllowed = function(_g: number): boolean
			return true
		end,
		takeoff = function(_g: number, _info: BotDriver.Takeoff) end,
		landed = function(_air: BotDriver.Air, _held: boolean, _g: number) end,
		grounded = function(_g: number) end,
		dove = function(_g: number, _predive: boolean) end,
		toss = function(task: Task, _g: number)
			task.tossAt = nil
		end,
		pressAllowed = function(_task: Task, _kind: string, _g: number): boolean
			return true
		end,
		pressed = function(_kind: string, _g: number) end,
		pressExpired = function(_kind: string) end,
		finish = function(_g: number) end,
	}
end

local function stripComments(src: string): string
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

local function src(rel: string): string
	return stripComments(fs.readFile("src/" .. rel))
end

local function luauFiles(dir: string, out: { string })
	for _, entry in fs.readDir(dir) do
		local path = dir .. "/" .. entry
		if fs.isDir(path) then
			luauFiles(path, out)
		elseif string.sub(entry, -5) == ".luau" then
			table.insert(out, path)
		end
	end
end

-- Run body `b` for `seconds` at `fps` (frame phase `phase`); returns the smallest X * side seen and the last root.
local function run(b: Body, fps: number, phase: number, seconds: number): (number, Vector3)
	local a = adapter()
	local g, f = phase, 0
	local least = math.huge
	while g < phase + seconds do
		f += 1
		local gNext = phase + f / fps
		BotDriver.stepBody(b, a, g, gNext)
		g = gNext
		least = math.min(least, b.pos.X * b.side)
	end
	return least, b.pos
end

local GRIDS = {
	{ fps = 30, phase = 0 },
	{ fps = 30, phase = 1 / 90 },
	{ fps = 60, phase = 0 },
	{ fps = 60, phase = 1 / 240 },
	{ fps = 144, phase = 0 },
}

return function(test)
	test(
		"T-128: wall geometry from Config: net plane, floor to above the highest apex, full width + overhang",
		function()
			local c = Config.Court
			local centre, size = Court.netWall()
			expect.equal(centre.X, 0, "in the net plane")
			expect.equal(centre.Z, 0, "centred on the court")
			expect.near(
				centre.Y - size.Y / 2,
				Court.FLOOR_Y,
				1e-4,
				"bottom on the floor (nobody walks under)"
			)
			local top = centre.Y + size.Y / 2
			expect.near(top, Court.netWallTopY(), 1e-4, "top (float32)")
			expect.near(
				top,
				c.NetHeight + Config.Jump.RunMaxHeight + c.NetWall.TopMargin,
				1e-4,
				"net top + run apex + margin"
			)
			-- the highest body point: a standing body (head top CharacterHeight) raised by the running jump's full apex
			local highest = c.CharacterHeight + Config.Jump.RunMaxHeight
			expect.truthy(top >= highest + 4, `top {top} well above the highest head {highest}`)
			expect.truthy(
				Config.Jump.RunMaxHeight >= Config.Jump.MaxHeight,
				"the running apex is the highest jump"
			)
			expect.near(size.Z, c.Width + 2 * c.NetOverhang, 1e-4, "court width + overhang each side")
			expect.near(size.X, c.NetWall.Thickness, 1e-6, "thickness (float32)")
			expect.truthy(c.NetWall.Thickness > 0 and c.NetWall.Thickness <= 0.5, "thin")
			-- the body clear: half the wall + the R15 root / torso half-depth (1 stud deep) facing the net
			expect.truthy(
				Court.netClear() >= c.NetWall.Thickness / 2 + 0.5 - 1e-9,
				"a body's root can't be closer"
			)
			-- the off-court spawn (R-082) stands outside the wall's ends (a 2-stud-wide root never overlaps it)
			local spawn = Court.offCourtSpawn(c.SpawnOffCourt.X, c.SpawnOffCourt.SideGap)
			expect.truthy(
				math.abs(spawn.Z) - 1 > size.Z / 2,
				`spawn {spawn} clear of the wall's end {size.Z / 2}`
			)
		end
	)

	test(
		"T-128: one bound for bots: driver NET_MARGIN = planner NET_CLEAR = the wall's body clear",
		function()
			expect.equal(BotDriver.NET_MARGIN, Court.netClear(), "driver")
			expect.equal(BotBrain.NET_CLEAR, Court.netClear(), "planner")
			expect.equal(Court.clampOwnSide(0.1, 1), Court.netClear(), "+X side clamped")
			expect.equal(Court.clampOwnSide(-0.1, 1), Court.netClear(), "across clamped back")
			expect.equal(Court.clampOwnSide(0.1, -1), -Court.netClear(), "-X side clamped")
			expect.equal(Court.clampOwnSide(5, 1), 5, "away from the net: unchanged")
			expect.equal(Court.clampOwnSide(-5, -1), -5, "away from the net: unchanged (-X)")
		end
	)

	test(
		"T-128: collision groups: only the root hits the wall; characters hit the floor, never each other",
		function()
			local C, R, W, D =
				CollisionGroups.CHARACTERS,
				CollisionGroups.CHARACTER_ROOTS,
				CollisionGroups.NET_WALL,
				CollisionGroups.DEFAULT
			expect.equal(CollisionGroups.collides(R, W), true, "root <-> wall")
			expect.equal(CollisionGroups.collides(W, R), true, "wall <-> root (either order)")
			expect.equal(
				CollisionGroups.collides(C, W),
				false,
				"posed torso / head / arms reach over (item 3; dive tunnelling)"
			)
			expect.equal(CollisionGroups.collides(C, C), false, "item 6: character <-> character")
			expect.equal(CollisionGroups.collides(C, R), false, "item 6: a body <-> another's root")
			expect.equal(CollisionGroups.collides(R, R), false, "item 6: root <-> root")
			expect.equal(CollisionGroups.collides(C, D), true, "character <-> floor (Default)")
			expect.equal(CollisionGroups.collides(R, D), true, "root <-> floor (Default)")
			expect.equal(
				CollisionGroups.collides(W, D),
				false,
				"wall <-> ball / replay rig / visual / raycast (Default)"
			)
			expect.equal(CollisionGroups.collides(D, D), true, "Default <-> Default unchanged")
			expect.equal(CollisionGroups.groupOf("HumanoidRootPart"), R, "the root")
			for _, name in { "UpperTorso", "LowerTorso", "Head", "LeftHand", "Handle" } do
				expect.equal(CollisionGroups.groupOf(name), C, name)
			end
			-- mutation: the same lookup over a table with character <-> character on is caught
			local saved = CollisionGroups.PAIRS
			CollisionGroups.PAIRS = table.clone(saved)
			CollisionGroups.PAIRS[1] = { a = C, b = C, collide = true }
			local mutated = CollisionGroups.collides(C, C)
			CollisionGroups.PAIRS = saved
			expect.equal(mutated, true, "mutation: the row would see the bump")
		end
	)

	test(
		"T-219: the camera ray takes the character group: through every character and the net wall, stops at Default",
		function()
			local K = CollisionGroups.CAMERA_RAY
			expect.equal(
				K,
				CollisionGroups.CHARACTERS,
				"the ray is a character body (a group already registered)"
			)
			expect.equal(
				CollisionGroups.collides(K, CollisionGroups.CHARACTERS),
				false,
				"bots / dummies / players"
			)
			expect.equal(CollisionGroups.collides(K, CollisionGroups.CHARACTER_ROOTS), false, "their roots")
			expect.equal(
				CollisionGroups.collides(K, CollisionGroups.NET_WALL),
				false,
				"the invisible net wall"
			)
			expect.equal(
				CollisionGroups.collides(K, CollisionGroups.DEFAULT),
				true,
				"floor / court / stands still pull the camera in"
			)
			-- mutation (T-219): CAMERA_RAY = "Default" would hit every character again
			expect.equal(
				CollisionGroups.collides(CollisionGroups.DEFAULT, CollisionGroups.CHARACTERS),
				true,
				"mutation: a Default ray sees the bots"
			)
		end
	)

	test("T-219: CameraController's obstacle ray uses CollisionGroups.CAMERA_RAY", function()
		local cam = src("client/Controllers/CameraController.luau")
		expect.truthy(
			string.find(cam, "rayParams.CollisionGroup = CollisionGroups.CAMERA_RAY", 1, true) ~= nil,
			"rayParams.CollisionGroup set to CAMERA_RAY"
		)
		expect.truthy(
			string.find(cam, "Workspace:Raycast(focus, desired - focus, rayParams)", 1, true) ~= nil,
			"the obstacle ray reads those params"
		)
		local params = 0
		for _ in string.gmatch(cam, "RaycastParams%.new%(") do
			params += 1
		end
		expect.equal(params, 1, "one ray params object (no second ray without the group)")
	end)

	test("T-128: ensure registers the three groups once and sets every pair (idempotent)", function()
		local registered: { [string]: boolean } = {}
		local registers, sets = 0, {}
		local physics = {
			IsCollisionGroupRegistered = function(_self: any, name: string): boolean
				return name == "Default" or registered[name] == true
			end,
			RegisterCollisionGroup = function(_self: any, name: string)
				registers += 1
				registered[name] = true
			end,
			CollisionGroupSetCollidable = function(_self: any, a: string, b: string, on: boolean)
				sets[a .. "|" .. b] = on
			end,
		}
		CollisionGroups.ensure(physics)
		CollisionGroups.ensure(physics)
		expect.equal(registers, 3, "Characters + CharacterRoots + NetWall, once")
		expect.truthy(
			registered.Characters and registered.CharacterRoots and registered.NetWall,
			"all registered"
		)
		expect.equal(sets["Characters|Characters"], false, "no character-character collision")
		expect.equal(sets["CharacterRoots|NetWall"], true, "the wall stops roots")
		expect.equal(sets["Characters|NetWall"], false, "and nothing else of the body")
		expect.equal(sets["NetWall|Default"], false, "the wall ignores Default")
	end)

	test("T-128: a dive lunge toward the net covers at most the root's gap to the wall each frame", function()
		local dt = 1 / 60
		-- far: unchanged
		local vx, vz = Court.lungeTowardWall(-40, 3, 1, 5, dt)
		expect.equal(vx, -40, "far: full lunge")
		expect.equal(vz, 3, "along the net unchanged")
		-- near: cut to gap / dt, so the frame ends at the wall
		vx = Court.lungeTowardWall(-40, 0, 1, 0.2, dt)
		expect.near(vx, -0.2 / dt, 1e-9, "near: cut")
		vx = Court.lungeTowardWall(40, 0, -1, 0.2, dt)
		expect.near(vx, 0.2 / dt, 1e-9, "near on -X: cut")
		-- touching / past: stopped; away from the net: unchanged
		expect.equal((Court.lungeTowardWall(-40, 0, 1, -0.1, dt)), 0, "touching: no push into the wall")
		expect.equal((Court.lungeTowardWall(40, 0, 1, 0, dt)), 40, "away from the net: unchanged")
		expect.equal((Court.lungeTowardWall(-40, 0, 0, 0, dt)), -40, "no side: unchanged")
		-- the root's nearest corner: facing the net (depth 1 along X) and side-on (width 2 along X)
		local size = Vector3.new(2, 2, 1)
		local facing = CFrame.lookAt(Vector3.new(3, 3, 0), Vector3.new(2, 3, 0))
		expect.near(Court.nearestRootX(facing, size, 1), 2.5, 1e-5, "facing the net: half-depth 0.5")
		local sideOn = CFrame.lookAt(Vector3.new(3, 3, 0), Vector3.new(3, 3, 1))
		expect.near(Court.nearestRootX(sideOn, size, 1), 2, 1e-5, "side-on: half-width 1")
		expect.near(Court.nearestRootX(CFrame.new(-3, 3, 0), size, -1), -2, 1e-5, "-X side")
		-- the gap less the half wall and the skin: a root facing the net stops at |X| = BodyClear (the bots' bound)
		local stopX = Config.Court.NetWall.Thickness / 2 + Court.WALL_SKIN + 0.5
		expect.near(Court.wallGap(stopX - 0.5, 1), 0, 1e-9, "zero gap at the stop")
		expect.near(stopX, Court.netClear(), 0.06, "the player's stop ~ the bots' clear")
		-- simulated: 40 studs/s from X 6 at 60 fps never ends a frame past the stop
		local x = 6
		for _ = 1, 60 do
			local cf = CFrame.lookAt(Vector3.new(x, 3, 0), Vector3.new(x - 1, 3, 0))
			local v = Court.lungeTowardWall(-40, 0, 1, Court.wallGap(Court.nearestRootX(cf, size, 1), 1), dt)
			x += v * dt
			expect.truthy(x >= stopX - 1e-5, `lunge at {x}`)
		end
		expect.near(x, stopX, 1e-4, "ends at the stop")
	end)

	test(
		"T-128: source wiring: the wall part, every character tagged, no wall touch read anywhere",
		function()
			local court = src("server/Services/CourtService.luau")
			local wallFn = string.match(court, "local function buildNetWall.-\nend")
			expect.truthy(wallFn ~= nil, "CourtService builds the wall")
			local w = wallFn :: string
			expect.truthy(string.find(w, "Court.netWall()", 1, true) ~= nil, "box from Court.netWall")
			expect.truthy(string.find(w, "wall.Transparency = 1", 1, true) ~= nil, "invisible")
			expect.truthy(string.find(w, "wall.CanCollide = true", 1, true) ~= nil, "solid")
			expect.truthy(string.find(w, "wall.CanTouch = false", 1, true) ~= nil, "no Touched events")
			expect.truthy(string.find(w, "CollisionGroups.NET_WALL", 1, true) ~= nil, "in the NetWall group")
			expect.truthy(string.find(court, "buildNetWall(folder)", 1, true) ~= nil, "built at Init")
			local coll = src("server/Services/CollisionService.luau")
			expect.truthy(
				string.find(coll, "CharacterAdded:Connect", 1, true) ~= nil,
				"players: every spawn / respawn"
			)
			expect.truthy(string.find(coll, "DescendantAdded:Connect", 1, true) ~= nil, "parts added later")
			expect.truthy(
				string.find(coll, "CollisionGroups.groupOf(d.Name)", 1, true) ~= nil,
				"root / body groups"
			)
			local cc = src("client/Controllers/CharacterController.luau")
			expect.truthy(
				string.find(cc, "Court.lungeTowardWall(", 1, true) ~= nil,
				"the dive lunge is cut at the wall"
			)
			local _, uses = string.gsub(cc, "lungeVelocity%(root, DiveMath.lungeStepSpeed", "") -- R-190: the per-frame drive
			expect.equal(uses, 2, "dive start + every lunge frame go through it")
			for _, rel in { "server/Services/BotService.luau", "server/Services/DummyService.luau" } do
				expect.truthy(
					string.find(src(rel), "CollisionService.tagModel(rig)", 1, true) ~= nil,
					rel .. " tags its rigs"
				)
			end
			-- pressing against the wall is not a fault: only the court builder and the group table name it, no Touched
			local files = {}
			luauFiles("src", files)
			for _, path in files do
				local text = stripComments(fs.readFile(path))
				if string.find(text, "NetWall", 1, true) then
					local ok = string.find(path, "CourtService", 1, true)
						or string.find(path, "CollisionGroups", 1, true)
						or string.find(path, "Config.luau", 1, true)
						or string.find(path, "Court.luau", 1, true)
					expect.truthy(ok ~= nil, `{path} names the wall (only the builder / tables may)`)
					expect.equal(string.find(text, "Touched", 1, true), nil, `{path}: no wall touch handler`)
				end
			end
		end
	)

	test(
		"T-128: bots: run, running-jump carry, glide and dive toward the net stop at the wall (30 / 60 / 144 fps)",
		function()
			local clear = Court.netClear()
			local towards = Vector3.new(-1, 0, 0)
			for _, grid in GRIDS do
				local tag = `{grid.fps} fps + {grid.phase}`
				-- run: a goal across the net
				local b = newBody(Vector3.new(4, STAND, 0))
				b.task = { kind = "base", goal = Vector3.new(-6, STAND, 0), goalAt = 0.5, facing = towards }
				local least, last = run(b, grid.fps, grid.phase, 1.5)
				expect.truthy(least >= clear - 1e-6, `run {tag}: {least}`)
				expect.near(last.X, clear, 1e-5, `run {tag}: pinned at the wall`)
				-- running jump with the input held all flight toward the net (a debug velocity + jump)
				b = newBody(Vector3.new(3, STAND, 0))
				b.debugVel = { v = towards * Tune.get("Movement.SprintSpeed"), untilT = grid.phase + 0.2 }
				b.debugJump = { at = grid.phase + 0.15, charge = 1, block = false, running = true }
				least = run(b, grid.fps, grid.phase, 2)
				expect.truthy(least >= clear - 1e-6, `jump carry {tag}: {least}`)
				-- an arc whose carry would cross: airRoot itself stays on the take-off side
				local air = {
					start = Vector3.new(1, STAND, 0),
					hvel = towards * 20,
					vy0 = 30,
					landAt = 1,
					hold = nil,
					accel = nil,
					steer = nil,
				}
				for tau = 0, 1, 0.05 do
					expect.truthy(BotDriver.airRoot(air, tau).X >= clear - 1e-6, `airRoot {tag} at {tau}`)
				end
				-- block glide along the net from the wall: never past it
				b = newBody(Vector3.new(clear, STAND, 0))
				b.debugJump = { at = grid.phase + 0.05, charge = 1, block = true, running = false }
				local a = adapter()
				local g, f = grid.phase, 0
				while g < grid.phase + 1.5 do
					f += 1
					local gNext = grid.phase + f / grid.fps
					BotDriver.stepBody(b, a, g, gNext)
					g = gNext
					local air2 = b.air
					if air2 and not air2.steer then
						BotDriver.steerAir(air2, g, 1, b.facing)
					end
					expect.truthy(b.pos.X >= clear - 1e-6, `glide {tag}: {b.pos}`)
				end
				-- dive straight at the net
				b = newBody(Vector3.new(2, STAND, 0))
				b.task = {
					kind = "predive",
					goal = Vector3.new(2, STAND, 0),
					goalAt = 0,
					facing = towards,
					diveAt = grid.phase + 0.05,
					diveDir = towards,
				}
				least = run(b, grid.fps, grid.phase, 1.5)
				expect.truthy(least >= clear - 1e-6, `dive {tag}: {least}`)
			end
		end
	)
end
