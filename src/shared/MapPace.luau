--!strict
-- R-182 (Coder C): pacing for a bot's Stillpoint coverage map on the server (BotService:OnFreeze).
--
-- Why: the map (StillpointMath.coverage over the opponent half, ~2 800 drawn cells of ~3 700 at CellSize 1) costs
-- ~0.1 ms a cell (tools/stillpoint_bench), ~0.3-0.4 s in all. Before R-182 the bot ran it 900 cells a frame
-- (Techniques.Stillpoint.MapCellsPerFrame, the client's number), the first chunk inside the accept Heartbeat: an 9-25 ms
-- accept frame (A's Studio rows) and then ~100 ms chunks on the next frames. The ball is frozen until the pick, so the
-- work can spread: the map starts on the frame after the accept and each frame spends at most a budget of server CPU.
--
-- The budget still finishes the map by the bot's own think deadline, so the pick goes out when it did before (at
-- the freeze + think, BotService): budget = max(base, remaining cells x measured cost per cell / frames left before
-- the deadline). Frames left <= 1 (or past the deadline) -> no limit: finish now (late rather than never; the
-- freeze timeout still ends a pick that comes too late, as before).
--
-- Driver (BotService): `new` -> wait one frame -> `resume` -> StillpointMath.coverage with yieldEvery 1 and a yield that
-- calls `tick` before each cell; `tick` true -> wait a frame -> `resume`; then `phase` and StillpointMath.botPick
-- with the same yield (one tick per open cell it scores: ~0.035 ms each, ~70 ms in one frame before). Clocks are injected (cpu = os.clock,
-- real = GameClock.realNow), so tests/MapPace.spec drives it with fake ones.

local MapPace = {}

export type Pace = {
	total: number, -- units of work in all (map cells, then the pick's open cells), one tick each
	base: number, -- s of CPU per frame when the deadline isn't pressing
	frame: number, -- s of real time a frame lasts (the server's 1 / 60)
	deadline: number, -- real time the work should be done by
	calls: number, -- tick calls so far (one per unit, before it)
	done: number, -- units finished at the last yield
	frameStart: number, -- cpu clock at this frame's resume
	budget: number, -- this frame's budget (s)
	frames: number, -- frames the work ran in so far
	-- The cost estimate is per phase (a map cell ~0.12 ms, a pick cell ~0.035 ms): units and CPU since the phase began.
	phaseCalls: number, -- `calls` when the phase began
	phaseCpu: number, -- cpu clock when the phase began
	count: number, -- this phase's units finished at the last yield
	spent: number, -- CPU s spent on them
	lastCost: number, -- s per unit in this phase's last finished frame (0 = none yet)
}

-- This frame's CPU budget (s). `cost` = measured s per cell (nil before any cell finished); `timeLeft` = real s to the
-- deadline.
function MapPace.budget(
	remaining: number,
	cost: number?,
	timeLeft: number,
	frame: number,
	base: number
): number
	local framesLeft = math.floor(timeLeft / frame + 1e-9)
	if framesLeft <= 1 then
		return math.huge
	end
	if not cost then
		return base
	end
	return math.max(base, remaining * cost / framesLeft)
end

function MapPace.new(total: number, base: number, frame: number, deadline: number): Pace
	return {
		total = total,
		base = base,
		frame = frame,
		deadline = deadline,
		calls = 0,
		done = 0,
		frameStart = 0,
		budget = base,
		frames = 0,
		phaseCalls = 0,
		phaseCpu = -math.huge,
		count = 0,
		spent = 0,
		lastCost = 0,
	}
end

-- A new kind of work begins (the map is done; the pick scores `units` open cells): the total becomes the ticks so far
-- + `units` and the cost estimate starts over for the new units. BotService reserves the pick up front
-- (Bot.StillpointPickReserve x the map's cells, priced at the map's rate) so the map leaves it time.
function MapPace.phase(p: Pace, units: number, cpuNow: number)
	p.total = p.calls + units
	p.phaseCalls = p.calls
	p.phaseCpu = cpuNow
	p.count = 0
	p.spent = 0
	p.lastCost = 0
end

-- A frame starts (after a wait): sets its budget.
function MapPace.resume(p: Pace, cpuNow: number, realNow: number)
	p.frameStart = cpuNow
	p.frames += 1
	-- the slower of the phase's average and its last frame's rate: the cells by the net (no spike path) are cheap, the
	-- average alone lags behind the drawn cells' cost and leaves a burst for the last frame
	local cost = if p.count > 0 then math.max(p.spent / p.count, p.lastCost) else nil
	p.budget = MapPace.budget(p.total - p.done, cost, p.deadline - realNow, p.frame, p.base)
end

-- Before each unit: true = this frame's budget is used up (yield, then `resume`). After a yield the unit it preceded
-- runs before the next tick, so every frame makes progress.
function MapPace.tick(p: Pace, cpuNow: number): boolean
	p.calls += 1
	if cpuNow - p.frameStart < p.budget then
		return false
	end
	-- this phase's units in this frame (a frame can hold the end of the map and the start of the pick)
	local from = math.max(p.frameStart, p.phaseCpu)
	local units = p.calls - 1 - math.max(p.done, p.phaseCalls)
	if units > 0 then
		p.lastCost = (cpuNow - from) / units
		p.spent += cpuNow - from
		p.count += units
	end
	p.done = p.calls - 1
	return true
end

return MapPace
