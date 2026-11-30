--!strict
-- SettingsWriter (R-113): when each player's saved settings are written. Pure: the clock, the timer, the spawner and the
-- (yielding) store write are injected, so tests/SettingsWriter.spec can drive a write that is still in flight.
--
-- Rules:
-- * At most one write per slot at a time, and at most one per `interval` s while the player is in the game: a change
--   inside the interval (or during a write) is written when the interval ends, only the latest copy.
-- * End of every write: if the slot changed again meanwhile (or the write failed), it is not dropped:
--     - the write succeeded and the player has left or the server is closing -> write again right away;
--     - otherwise -> schedule (waits the normal interval after the last write, so a failing store gets no retry storm).
--   A player who has left gets `leftRetries` failed-write retries, then the change is dropped with a warning.
--   During close a failed write is not retried (the close deadline is short and the store is failing).
-- * leave(slot): marks it left and writes a pending change now unless a write is in flight (that write's end does it).
-- * close(): marks closing and writes every dirty slot that isn't writing, left players' pending retries included;
--   in-flight writes finish and then write again if dirty. `inFlight()` counts running writes (left players' included) so BindToClose can wait for all of them.

local SettingsWriter = {}

export type Slot = {
	userId: number,
	data: { [string]: any },
	dirty: boolean,
	lastWrite: number,
	scheduled: boolean,
	writing: boolean,
	left: boolean,
	failures: number, -- failed writes since the player left
}

export type Deps = {
	now: () -> number,
	delay: (seconds: number, fn: () -> ()) -> (),
	spawn: (fn: () -> ()) -> (),
	-- writes a copy of the data (may yield); false + reason on failure (also: no request budget)
	save: (userId: number, data: { [string]: any }) -> (boolean, string?),
	warn: (message: string) -> (),
	interval: number,
	leftRetries: number,
}

export type Writer = {
	slot: (userId: number) -> Slot,
	changed: (slot: Slot) -> (),
	leave: (slot: Slot) -> (),
	close: () -> (),
	tracked: () -> number,
	inFlight: () -> number,
	closing: () -> boolean,
}

function SettingsWriter.new(deps: Deps): Writer
	local running = 0
	local isClosing = false
	local known: { [Slot]: true } = {} -- every slot that may still need a write (a left one is dropped once it's settled)

	local function settle(slot: Slot)
		if slot.left and not slot.dirty and not slot.writing and not slot.scheduled then
			known[slot] = nil
		end
	end
	local schedule: (slot: Slot) -> ()

	local function write(slot: Slot)
		slot.writing = true
		running += 1
		while true do
			slot.dirty = false
			slot.lastWrite = deps.now()
			local ok, err = deps.save(slot.userId, table.clone(slot.data))
			if not ok then
				slot.dirty = true
				deps.warn(`[NET] Settings: save failed for {slot.userId}: {err}`)
				if slot.left then
					slot.failures += 1
				end
				break
			end
			if not (slot.dirty and (slot.left or isClosing)) then
				break
			end
			-- changed during the write and nobody is left to schedule it: write the latest copy now
		end
		running -= 1
		slot.writing = false
		if slot.dirty and not isClosing then
			if slot.left and slot.failures > deps.leftRetries then
				slot.dirty = false
				deps.warn(
					`[NET] Settings: gave up saving for {slot.userId} after {slot.failures} failed writes`
				)
			else
				schedule(slot)
			end
		end
		settle(slot)
	end

	schedule = function(slot: Slot)
		if slot.scheduled or slot.writing then
			return -- a scheduled write takes the latest copy; a running write re-schedules at its end
		end
		local wait = math.max(0, slot.lastWrite + deps.interval - deps.now())
		slot.scheduled = true
		deps.delay(wait, function()
			slot.scheduled = false
			if slot.dirty and not slot.writing and not isClosing then -- close() already wrote every dirty slot
				write(slot)
			else
				settle(slot)
			end
		end)
	end

	local writer = {}

	function writer.slot(userId: number): Slot
		local slot: Slot = {
			userId = userId,
			data = {},
			dirty = false,
			lastWrite = -math.huge,
			scheduled = false,
			writing = false,
			left = false,
			failures = 0,
		}
		known[slot] = true
		return slot
	end

	-- slot.data was replaced with a changed copy
	function writer.changed(slot: Slot)
		slot.dirty = true
		if isClosing then
			if not slot.writing then
				deps.spawn(function()
					write(slot)
				end)
			end
			return
		end
		schedule(slot)
	end

	function writer.leave(slot: Slot)
		slot.left = true
		if slot.dirty and not slot.writing then
			deps.spawn(function()
				write(slot)
			end)
		end
		settle(slot)
	end

	function writer.close()
		isClosing = true
		for slot in known do
			if slot.dirty and not slot.writing then
				deps.spawn(function()
					write(slot)
				end)
			end
		end
	end

	function writer.inFlight(): number
		return running
	end

	-- slots still tracked (present players + left players with a write pending)
	function writer.tracked(): number
		local n = 0
		for _ in known do
			n += 1
		end
		return n
	end

	function writer.closing(): boolean
		return isClosing
	end

	return writer :: Writer
end

return SettingsWriter
