--!strict
-- R-182 (Coder C): what a bot Stillpoint map costs the server per frame, measured offline (real Lune timings).
-- Usage: lune run tools/stillpoint_bench [old | <think s>=Bot.StillpointThinkMin]
-- One map per process (repeated maps in one Lune process pile up garbage and the collector lands in a map frame,
-- which says more about Lune's GC than about the map): loop it in the shell for a spread.
-- Builds the map BotService:OnFreeze builds (StillpointMath.coverage over the opponent half at
-- Techniques.Stillpoint.CellSize, then StillpointMath.botPick) for a 6-defender scene (3 blockers at the net, 3
-- receivers; contact = tests/StillpointMap.spec's), under two schedules:
--   old    Techniques.Stillpoint.MapCellsPerFrame cells a frame, the first chunk in the accept frame (before R-182)
--   paced  MapPace at think = Bot.StillpointThinkMin / Max (R-182): nothing in the accept frame, the CPU clock is real,
--          the real clock moves one Bot.StillpointMapFrame per yield
-- Prints per schedule: the accept frame's map ms, the worst map frame, frame count and (paced) when the map was done vs
-- the pick time. Read-only: no gameplay value changes.
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local Config = require("../src/shared/Config")
local MapPace = require("../src/shared/MapPace")
local StillpointMath = require("../src/shared/StillpointMath")
local Tune = require("../src/shared/Tune")

local side = -1 -- the hitter's court is X < 0; the map covers X > 0
local contact = Vector3.new(-3, 13, 0) -- tests/StillpointMap.spec CONTACT
local function defender(x: number, z: number, block: boolean): StillpointMath.Defender
	local pos = Vector3.new(x, 3, z)
	return {
		root = CFrame.lookAt(pos, pos + Vector3.new(-1, 0, 0)),
		block = block,
		receive = not block,
		hitboxMult = 1,
	}
end
local defs = {
	defender(2, -6, true),
	defender(2, 0, true),
	defender(2, 6, true),
	defender(18, -10, false),
	defender(22, 0, false),
	defender(18, 10, false),
}
local cellSize = Tune.get("Techniques.Stillpoint.CellSize")
local frame = Config.Bot.StillpointMapFrame

type Result = {
	accept: number,
	worst: number,
	frames: number,
	done: number,
	cells: number,
	open: number?,
	worstAt: number?,
}

local function pick(cells: { StillpointMath.Cell })
	StillpointMath.botPick(cells, defs, 1, function(): number
		return 0.5
	end, Config.Bot.StillpointRedChance)
end

local function old(): Result
	local marks: { number } = {}
	local t0 = os.clock()
	local cells = StillpointMath.coverage(
		contact,
		side,
		1,
		defs,
		cellSize,
		Config.Techniques.Stillpoint.MapCellsPerFrame,
		function()
			table.insert(marks, os.clock())
		end
	)
	pick(cells)
	table.insert(marks, os.clock())
	local worst, prev = 0, t0
	for _, m in marks do
		worst = math.max(worst, m - prev)
		prev = m
	end
	return {
		accept = marks[1] - t0,
		worst = worst,
		frames = #marks,
		done = #marks * frame,
		cells = #cells,
		open = nil,
	}
end

local function paced(think: number): Result
	local real = frame -- the accept frame: no map work
	local mapCells = #StillpointMath.cellCentres(side, cellSize)
	local p = MapPace.new(
		math.ceil(mapCells * (1 + Config.Bot.StillpointPickReserve)),
		Config.Bot.StillpointMapBudget,
		frame,
		think - frame
	)
	local worst, worstAt = 0, 0
	local f0 = os.clock()
	MapPace.resume(p, f0, real)
	local function yield()
		local c = os.clock()
		if MapPace.tick(p, c) then
			if c - f0 > worst then
				worst, worstAt = c - f0, p.frames
			end
			real += frame
			f0 = os.clock()
			MapPace.resume(p, f0, real)
		end
	end
	local cells = StillpointMath.coverage(contact, side, 1, defs, cellSize, 1, yield)
	local open = 0
	for _, c in cells do
		if not c.covered then
			open += 1
		end
	end
	MapPace.phase(p, open, os.clock())
	StillpointMath.botPick(cells, defs, 1, function(): number
		return 0.5
	end, Config.Bot.StillpointRedChance, yield)
	if os.clock() - f0 > worst then
		worst, worstAt = os.clock() - f0, p.frames
	end
	return {
		accept = 0,
		worst = worst,
		worstAt = worstAt,
		frames = p.frames,
		done = real,
		cells = #cells,
		open = open,
	}
end

local arg = process.args[1]
local r = if arg == "old" then old() else paced(tonumber(arg) or Config.Bot.StillpointThinkMin)
print(
	string.format(
		"stillpoint_bench %s: %d drawn cells of %d | accept frame %.2f ms | worst map frame %.2f ms (frame %s) | %d frames | done %.3f s%s",
		if arg == "old"
			then "old (900 a frame)"
			else string.format("paced, think %.2f s", tonumber(arg) or Config.Bot.StillpointThinkMin),
		r.cells,
		#StillpointMath.cellCentres(side, cellSize),
		r.accept * 1000,
		r.worst * 1000,
		if r.worstAt then tostring(r.worstAt) else "-",
		r.frames,
		r.done,
		if arg == "old"
			then ""
			else string.format(" (pick at %.3f s)", tonumber(arg) or Config.Bot.StillpointThinkMin)
	)
)
