--!strict
-- CourtService: builds the court from code at startup (T-005). Geometry comes from Config.Court via the
-- pure Court module; colours/materials below are placeholders (art pass later).
--
-- Workspace.Court
--   Floor       visible court surface (top at Y = 0)
--   OutFloor    visible grey run-off floor covering the out zone (court + OutMargin on every side)
--
-- Init also removes the place's default Workspace.Baseplate (R-001): its top is coplanar with the court floor
-- (z-fighting) and the court provides its own floor. R-010: every SpawnLocation is kept (players still spawn on it)
-- but made non-collidable, non-queryable and invisible, and sunk so its top is flush with the floor (Y = 0); the place's
-- default one is a 12x1x12 slab under the net that players otherwise stand on, 1 stud above the court. R-082: every
-- SpawnLocation is moved off court beside the -Z antenna (Config.Court.SpawnOffCourt), facing the court centre.
--   Lines       baseline/sideline/centre-line parts, painted inside the court edge
--   Net         net mesh (CanCollide false: the ball never physically hits it, BallService handles the net; players are
--               stopped by NetWall below)
--   NetBand     band along the top of the net
--   AntennaPos / AntennaNeg   antennas at Z = +/- Width/2
--   NetWall     T-128: invisible, anchored, CanCollide, CanTouch false, collision group "NetWall" (collides with
--               the characters' roots only, CollisionGroups "CharacterRoots"): no player walks, dives or jumps through to
--               the other side; the posed body (arms over a block), the ball, replay rigs and raycasts pass through it.
--               Box from Court.netWall(). Pressing against it is not a fault.

local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local CollisionGroups = require(ReplicatedStorage.Shared.CollisionGroups)
local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local Tune = require(ReplicatedStorage.Shared.Tune)

-- Placeholder look (not gameplay values).
local FLOOR_COLOR = Color3.fromRGB(214, 160, 96)
local OUT_FLOOR_COLOR = Color3.fromRGB(120, 120, 125)
local OUT_FLOOR_DROP = 0.05 -- studs the out floor's top sits below the court floor (avoids z-fighting)
local LINE_COLOR = Color3.fromRGB(245, 245, 245)
local NET_COLOR = Color3.fromRGB(30, 30, 30)
local NET_TRANSPARENCY = 0.6
local BAND_COLOR = Color3.fromRGB(245, 245, 245)
local ANTENNA_COLOR = Color3.fromRGB(220, 40, 40)

local CourtService = {}

local function makePart(parent: Instance, name: string, size: Vector3, position: Vector3, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = Enum.Material.SmoothPlastic
	part.Size = size
	part.Position = position
	part.Color = color
	part.Parent = parent
	return part
end

local function buildFloors(folder: Folder)
	local c = Config.Court
	local thickness = c.FloorThickness
	local y = -thickness / 2

	local floor = makePart(
		folder,
		"Floor",
		Vector3.new(c.Length, thickness, c.Width),
		Vector3.new(0, y, 0),
		FLOOR_COLOR
	)
	floor.CanCollide = true
	floor.CanQuery = true
	floor.Material = Enum.Material.WoodPlanks

	-- Slightly below the court floor so the two never z-fight.
	local outSize = Vector3.new(c.Length + 2 * c.OutMargin, thickness, c.Width + 2 * c.OutMargin)
	local outFloor =
		makePart(folder, "OutFloor", outSize, Vector3.new(0, y - OUT_FLOOR_DROP, 0), OUT_FLOOR_COLOR)
	outFloor.CanCollide = true
	outFloor.CanQuery = true
end

local function buildLines(folder: Folder)
	local c = Config.Court
	local lines = Instance.new("Folder")
	lines.Name = "Lines"
	lines.Parent = folder

	local w = c.LineWidth
	local hl, hw = Court.halfLength(), Court.halfWidth()
	-- Lines sit on top of the floor; thickness equals width/10 so they read as paint.
	local h = w / 10
	local y = h / 2

	-- Baselines (along Z) at X = +/- (hl - w/2): outer edge on the boundary, line counts as in.
	for _, sx in { -1, 1 } do
		local name = if sx < 0 then "BaselineA" else "BaselineB"
		makePart(lines, name, Vector3.new(w, h, c.Width), Vector3.new(sx * (hl - w / 2), y, 0), LINE_COLOR)
	end
	-- Sidelines (along X) at Z = +/- (hw - w/2).
	for _, sz in { -1, 1 } do
		local name = if sz < 0 then "SidelineNeg" else "SidelinePos"
		makePart(lines, name, Vector3.new(c.Length, h, w), Vector3.new(0, y, sz * (hw - w / 2)), LINE_COLOR)
	end
	-- Centre line under the net.
	makePart(lines, "CentreLine", Vector3.new(w, h, c.Width), Vector3.new(0, y, 0), LINE_COLOR)
end

local function buildNet(folder: Folder)
	local c = Config.Court
	local top = Court.netTopY()
	local netWidth = c.Width + 2 * c.NetOverhang

	local net = makePart(
		folder,
		"Net",
		Vector3.new(c.NetThickness, c.NetDepth, netWidth),
		Vector3.new(0, top - c.NetDepth / 2, 0),
		NET_COLOR
	)
	net.Material = Enum.Material.Fabric
	net.Transparency = NET_TRANSPARENCY

	makePart(
		folder,
		"NetBand",
		Vector3.new(c.NetThickness, c.NetBandHeight, netWidth),
		Vector3.new(0, top - c.NetBandHeight / 2, 0),
		BAND_COLOR
	)

	-- Antennas: from the bottom of the net up to AntennaHeight above the net top, standing on each sideline.
	local antennaBottom = top - c.NetDepth
	local antennaLength = c.NetDepth + c.AntennaHeight
	for _, sz in { -1, 1 } do
		local antenna = makePart(
			folder,
			if sz < 0 then "AntennaNeg" else "AntennaPos",
			Vector3.new(c.AntennaThickness, antennaLength, c.AntennaThickness),
			Vector3.new(0, antennaBottom + antennaLength / 2, sz * Court.halfWidth()),
			ANTENNA_COLOR
		)
		antenna.Shape = Enum.PartType.Cylinder
		-- Cylinders extend along their local X; rotate so the antenna stands upright.
		antenna.Size = Vector3.new(antennaLength, c.AntennaThickness, c.AntennaThickness)
		antenna.CFrame = CFrame.new(antenna.Position) * CFrame.Angles(0, 0, math.pi / 2)
	end
end

-- T-128: the character-only net wall (see the header).
local function buildNetWall(folder: Folder)
	CollisionGroups.ensure(PhysicsService :: any)
	local centre, size = Court.netWall()
	local wall = makePart(folder, "NetWall", size, centre, NET_COLOR)
	wall.Transparency = 1
	wall.CanCollide = true
	wall.CanTouch = false
	wall.CollisionGroup = CollisionGroups.NET_WALL
end

-- R-010: neutralise place SpawnLocations (see header). R-082: and move them off court beside the -Z antenna, facing
-- the court centre (Court.offCourtSpawn), so a player who is not part of a test never stands in the middle of play.
-- Each spawn shrinks to SPAWN_SIZE: Roblox may place a character anywhere on its top, and a 12-stud slab centred
-- 4 studs outside the sideline would reach back into the court. Re-run on Tune.Changed (the spot is in TuneList).
local SPAWN_SIZE = Vector3.new(2, 1, 2) -- studs (placement only; the spawn is invisible and non-collidable)
local lastSpawnSpot: Vector3? = nil -- logged only when the spot changes (Tune.Changed fires for every tuned value)

local function placeSpawns()
	local floor =
		Court.offCourtSpawn(Tune.get("Court.SpawnOffCourt.X"), Tune.get("Court.SpawnOffCourt.SideGap"))
	local look = Court.lookToCentre(floor)
	local found = false
	for _, d in Workspace:GetDescendants() do
		if d:IsA("SpawnLocation") then
			found = true
			d.CanCollide = false
			d.CanQuery = false
			d.Transparency = 1
			local decal = d:FindFirstChildOfClass("Decal")
			if decal then
				decal:Destroy()
			end
			d.Size = SPAWN_SIZE
			local centre = floor - Vector3.new(0, SPAWN_SIZE.Y / 2, 0) -- top flush with the floor
			d.CFrame = CFrame.lookAt(centre, centre + look)
		end
	end
	if not found then
		-- No place spawn: Roblox would drop the character near the origin, mid-court. Make one.
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "NetSpawn"
		spawn.Anchored = true
		spawn.Neutral = true
		spawn.Duration = 0 -- no force field
		spawn.Parent = Workspace
		placeSpawns()
		return
	end
	if floor ~= lastSpawnSpot then
		lastSpawnSpot = floor
		print(string.format("[NET] Spawn off court at (%.1f, %.1f), facing the centre", floor.X, floor.Z))
	end
end

function CourtService:Init()
	placeSpawns()
	Tune.Changed:Connect(placeSpawns)
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
		print("[NET] Removed place Baseplate; court provides its own floor")
	end
	local existing = Workspace:FindFirstChild("Court")
	if existing then
		existing:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Court"
	buildFloors(folder)
	buildLines(folder)
	buildNet(folder)
	buildNetWall(folder)
	folder.Parent = Workspace
end

function CourtService:Start() end

return CourtService
