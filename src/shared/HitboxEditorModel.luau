--!strict
-- HitboxEditorModel (T-111 part 2a): the pure side of the hitbox editor (client: HitboxEditorController).
--
-- * Boxes: the editor's five hitboxes in panel order (Receive, Set, Block, Dive, Spike). Each lists its TuneList
--   "Hitboxes" paths as the shape row (T-111 part 1b: `<name>.Shape`, 0 = Box, 1 = Sphere), the Box's size rows
--   (box-local axis X / Y / Z = width / height / depth; the spike's are Spike.BoxSize), the Sphere's radius row (axis R:
--   `<name>.Radius`, the spike's Spike.HitboxRadius), offset rows (Forward / Up / Side; Dive's Up row is BoxDown,
--   sign -1 = down) and extra rows (the receive tilt). Which size rows a drag changes follows the live shape
--   (HitboxEdit).
--   HitboxEditorModel.spec checks that every Hitboxes entry belongs to exactly one box, so a new TUNE can't be missed.
-- * decide(open, event, ctx): the enter / exit table. Enter only on "toggle" while the player may edit (Tune.canEdit),
--   has a live character, isn't in a replay and the test input lock is off for real input; exit on "toggle",
--   "escape", "died" (character removed / humanoid died), "replay" (a replay opened) and "revoked".
-- * resetRequests(name, isChanged): one Net.TuneRequest {reset = path} per changed path of that box (per-box Reset).
-- * filterExport(lines): the Tune.exportLines lines whose path is a Hitboxes path (the footer's Export).
-- * cameraStart(root): the free camera's first view: front-right of the character, looking at its chest.
-- * poseFor(name) / apexAllowed(name) / rootRise(name, apex, heights) (part 2b): the pose a box is shown in, which
--   boxes have the "preview at jump apex" toggle, and where the anchored root sits for the preview.

local ReplayCam = require("./ReplayCam")
local Tune = require("./Tune")
local TuneList = require("./TuneList")

local HitboxEditorModel = {}

export type Row = { path: string, axis: string, sign: number? }
export type Box = {
	name: string,
	kind: string,
	shape: Row, -- T-111 part 1b: the discrete shape TUNE (axis "Shape")
	sizes: { Row }, -- the Box's X / Y / Z sizes
	radius: Row, -- the Sphere's radius (axis "R")
	offsets: { Row },
	extras: { Row },
}

local function box(name: string, sizes: { Row }, offsets: { Row }, extras: { Row }?, radiusPath: string?): Box
	return table.freeze({
		name = name,
		kind = name,
		shape = table.freeze({ path = `{name}.Shape`, axis = "Shape" }),
		sizes = table.freeze(sizes),
		radius = table.freeze({ path = radiusPath or `{name}.Radius`, axis = "R" }),
		offsets = table.freeze(offsets),
		extras = table.freeze(extras or {}),
	})
end

-- A box's row lists in panel order: shape, sizes, radius, offsets, extras.
local function lists(b: Box): { { Row } }
	return { { b.shape }, b.sizes, { b.radius }, b.offsets, b.extras }
end

local function offsets(prefix: string, upKey: string?, upSign: number?): { Row }
	return {
		{ path = `{prefix}.BoxForward`, axis = "Forward" },
		{ path = `{prefix}.{upKey or "BoxUp"}`, axis = "Up", sign = upSign },
		{ path = `{prefix}.BoxSide`, axis = "Side" },
	}
end

HitboxEditorModel.Boxes = table.freeze({
	box("Receive", {
		{ path = "Receive.BoxSize.Width", axis = "X" },
		{ path = "Receive.BoxSize.Thickness", axis = "Y" },
		{ path = "Receive.BoxSize.Length", axis = "Z" },
	}, offsets("Receive"), { { path = "Receive.BoxTiltFromFlat", axis = "Tilt" } }),
	box("Set", {
		{ path = "Set.BoxSize.Width", axis = "X" },
		{ path = "Set.BoxSize.Height", axis = "Y" },
		{ path = "Set.BoxSize.Depth", axis = "Z" },
	}, offsets("Set")),
	box("Block", {
		{ path = "Block.Width", axis = "X" },
		{ path = "Block.Height", axis = "Y" },
		{ path = "Block.Depth", axis = "Z" },
	}, offsets("Block")),
	box("Dive", {
		{ path = "Dive.BoxSize.Width", axis = "X" },
		{ path = "Dive.BoxSize.Height", axis = "Y" },
		{ path = "Dive.BoxSize.Length", axis = "Z" },
	}, offsets("Dive", "BoxDown", -1)),
	box("Spike", {
		{ path = "Spike.BoxSize.Width", axis = "X" },
		{ path = "Spike.BoxSize.Height", axis = "Y" },
		{ path = "Spike.BoxSize.Depth", axis = "Z" },
	}, {
		{ path = "Spike.HandForward", axis = "Forward" },
		{ path = "Spike.HandUp", axis = "Up" },
		{ path = "Spike.HandSide", axis = "Side" },
	}, nil, "Spike.HitboxRadius"),
} :: { Box })

local byName: { [string]: Box } = {}
local hitboxPaths: { [string]: string } = {}
for _, b in HitboxEditorModel.Boxes do
	byName[b.name] = b
	for _, list in lists(b) do
		for _, row in list do
			hitboxPaths[row.path] = b.name
		end
	end
end

function HitboxEditorModel.get(name: unknown): Box?
	return if type(name) == "string" then byName[name] else nil
end

-- Every path of a box, in panel order (shape, sizes, radius, offsets, extras).
function HitboxEditorModel.paths(name: string): { string }
	local b = byName[name]
	local out: { string } = {}
	if b then
		for _, list in lists(b) do
			for _, row in list do
				table.insert(out, row.path)
			end
		end
	end
	return out
end

-- The box a Hitboxes path belongs to (nil for any other path).
function HitboxEditorModel.boxOf(path: string): string?
	return hitboxPaths[path]
end

-- The TuneList entry of a path (label / step / range for the panel row).
function HitboxEditorModel.entry(path: string): TuneList.Entry?
	for _, e in TuneList.Entries do
		if e.path == path then
			return e
		end
	end
	return nil
end

-- T-126: shown under the Hitbox editor's and the Tuning panel's header. A change goes to every player in this server at
-- once and is not saved: a new server starts from the published Config; it stays if the owner leaves.
HitboxEditorModel.LIVE_NOTE =
	"Live change: everyone in this server, this server only (stays if you leave). Export to keep it."

export type Event = "toggle" | "escape" | "died" | "replay" | "revoked"
export type Context = {
	canEdit: boolean,
	alive: boolean,
	inReplay: boolean,
	locked: boolean,
	injected: boolean?,
}

-- "enter" | "exit" | nil (nothing happens). `injected` = the toggle came from the Studio debug bridge (the harness),
-- which works under the test input lock; a real key never toggles while the lock is on (T-107).
function HitboxEditorModel.decide(open: boolean, event: Event, ctx: Context): ("enter" | "exit")?
	if open then
		if event == "toggle" or event == "escape" then
			if ctx.locked and not ctx.injected then
				return nil
			end
			return "exit"
		end
		if event == "died" or event == "replay" or event == "revoked" then
			return "exit"
		end
		return nil
	end
	if event ~= "toggle" then
		return nil
	end
	if not ctx.canEdit or not ctx.alive or ctx.inReplay then
		return nil
	end
	if ctx.locked and not ctx.injected then
		return nil
	end
	return "enter"
end

-- Per-box Reset: a {reset = path} request for each of the box's paths that is changed (isChanged(path)).
function HitboxEditorModel.resetRequests(name: string, isChanged: (string) -> boolean): { { reset: string } }
	local out: { { reset: string } } = {}
	for _, path in HitboxEditorModel.paths(name) do
		if isChanged(path) then
			table.insert(out, { reset = path })
		end
	end
	return out
end

-- The footer's Export: only the Hitboxes lines of Tune.exportLines ("<path> = <v> -- was <d>"), order kept.
function HitboxEditorModel.filterExport(lines: { string }): { string }
	local out: { string } = {}
	for _, line in lines do
		local path = string.match(line, "^([%w%.]+) = ")
		if path and hitboxPaths[path] then
			table.insert(out, line)
		end
	end
	return out
end

-- T-111 part 2b: the pose the selected box is shown in (BodyAnimator:SetEditorPose; Config.Anim.Poses names, plus
-- "SpikeCharge" = the full cocking blend): bump stance for Receive, set hands for Set, arms up for Block, the dive
-- Contact key for Dive, the cocked arm for Spike.
HitboxEditorModel.POSES = table.freeze({
	Receive = "Stance",
	Set = "SetReady",
	Block = "Block",
	Dive = "DiveContact",
	Spike = "SpikeCharge",
} :: { [string]: string })

function HitboxEditorModel.poseFor(name: string): string?
	return HitboxEditorModel.POSES[name]
end

-- T-111 part 2b: the editor's bot warning. The bot planner still plans with each hitbox's default shape (the box
-- functions; the Spike's hand sphere) until B moves it to TouchMath.hitShape (T-111 part 1b's list), so a hitbox whose
-- `<name>.Shape` (rounded) differs from its default gets a warning; nil otherwise. Their real touches are already
-- shape-aware (BotService goes through the sweeps).
function HitboxEditorModel.botWarning(name: string, shapeValue: number): string?
	local b = HitboxEditorModel.get(name)
	if not b then
		return nil
	end
	local default = (Tune.default(b.shape.path) :: number) >= 0.5
	if (shapeValue >= 0.5) == default then
		return nil
	end
	return `bots still plan with the {if default then "Sphere" else "Box"}`
end

-- Block / Spike can be previewed at the jump apex.
function HitboxEditorModel.apexAllowed(name: string): boolean
	return name == "Block" or name == "Spike"
end

export type Heights = {
	standingHip: number, -- the Humanoid's standing HipHeight
	diveScale: number, -- Config.Anim.DiveHipHeightScale
	maxHeight: number, -- Jump.MaxHeight (standing full charge apex rise)
	runMaxHeight: number, -- Jump.RunMaxHeight (running full charge apex rise)
}

-- How far (studs, + = up) the anchored root sits from where it stood, for box `name`:
-- * Dive: down by the dive's HipHeight drop (standingHip x (1 - diveScale)), where the root really is while diving, so
--   the Contact pose (lifted by the same amount in BodyAnimator) lands on the floor and the box sits where it hits.
-- * Block / Spike with `apex`: up by the max-jump apex rise: a block is a standing jump (Jump.MaxHeight), a spike the
--   running approach (Jump.RunMaxHeight).
-- * Otherwise 0.
function HitboxEditorModel.rootRise(name: string, apex: boolean, h: Heights): number
	if name == "Dive" then
		return -h.standingHip * (1 - h.diveScale)
	end
	if apex and name == "Block" then
		return h.maxHeight
	end
	if apex and name == "Spike" then
		return h.runMaxHeight
	end
	return 0
end

-- Free camera start: CAMERA_BACK studs out along the character's facing rotated CAMERA_YAW degrees to its right, at
-- chest + CAMERA_RISE, looking at the chest (CAMERA_CHEST above the root). Clamped to ReplayCam's bounds.
HitboxEditorModel.CAMERA_BACK = 9
HitboxEditorModel.CAMERA_YAW = 35
HitboxEditorModel.CAMERA_RISE = 2.5
HitboxEditorModel.CAMERA_CHEST = 1

function HitboxEditorModel.cameraStart(root: CFrame, speed: number): ReplayCam.Cam
	local look = root.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = if flat.Magnitude > 1e-6 then flat.Unit else Vector3.new(0, 0, -1)
	local a = math.rad(HitboxEditorModel.CAMERA_YAW)
	-- rotate the facing toward its right (right = facing x up) by CAMERA_YAW
	local right = flat:Cross(Vector3.yAxis)
	local out = flat * math.cos(a) + right * math.sin(a)
	local chest = root.Position + Vector3.yAxis * HitboxEditorModel.CAMERA_CHEST
	local pos = ReplayCam.clamp(
		chest + out * HitboxEditorModel.CAMERA_BACK + Vector3.yAxis * HitboxEditorModel.CAMERA_RISE
	)
	local dir = chest - pos
	local flatLen = math.sqrt(dir.X * dir.X + dir.Z * dir.Z)
	local yaw = math.deg(math.atan2(-dir.X, -dir.Z))
	local pitch = math.deg(math.atan2(dir.Y, flatLen))
	return { pos = pos, yaw = yaw, pitch = pitch, baseSpeed = speed }
end

return HitboxEditorModel
