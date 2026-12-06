--!strict
-- R-113: SettingsWriter — a save made while a write is in flight is never lost (stay / leave / close / failed write).
-- A fake store: every save() yields its coroutine until the test releases it (ok or fail), so a write stays in flight
-- for as long as a row needs. A fake clock + timer queue stand in for os.clock / task.delay.

local Config = require("../src/shared/Config")
local SettingsWriter = require("../src/shared/SettingsWriter")
local expect = require("./expect")

type Call = { userId: number, data: { [string]: any }, thread: thread, done: boolean }

local function harness(): any
	local h: any = {
		t = 0,
		timers = {} :: { { at: number, fn: () -> () } },
		calls = {} :: { Call },
		stored = {} :: { [number]: { [string]: any } }, -- what the store holds after each successful write
		warnings = {} :: { string },
	}
	local function run(fn: () -> ())
		local co = coroutine.create(fn)
		local ok, err = coroutine.resume(co)
		assert(ok, err)
	end
	local deps: SettingsWriter.Deps = {
		now = function()
			return h.t
		end,
		delay = function(seconds: number, fn: () -> ())
			table.insert(h.timers, { at = h.t + seconds, fn = fn })
		end,
		spawn = run,
		save = function(userId: number, data: { [string]: any }): (boolean, string?)
			local call: Call = { userId = userId, data = data, thread = coroutine.running(), done = false }
			table.insert(h.calls, call)
			local ok, err = coroutine.yield()
			if ok then
				h.stored[userId] = data
			end
			return ok, err
		end,
		warn = function(message: string)
			table.insert(h.warnings, message)
		end,
		interval = Config.Settings.WriteInterval,
		leftRetries = Config.Settings.LeftWriteRetries,
	}
	local writer = SettingsWriter.new(deps)
	h.writer = writer

	-- moves the clock and runs every timer that is due (in order)
	function h.advance(seconds: number)
		h.t += seconds
		while true do
			local best, index = nil, nil
			for i, timer in h.timers do
				if timer.at <= h.t and (best == nil or timer.at < best.at) then
					best, index = timer, i
				end
			end
			if not best then
				return
			end
			table.remove(h.timers, index)
			run(best.fn)
		end
	end
	-- the oldest write still in flight
	function h.open(): Call?
		for _, call in h.calls do
			if not call.done then
				return call
			end
		end
		return nil
	end
	function h.finish(ok: boolean, err: string?)
		local call = h.open()
		assert(call, "no write in flight")
		call.done = true
		local okResume, e = coroutine.resume(call.thread, ok, err)
		assert(okResume, e)
	end
	function h.change(slot: SettingsWriter.Slot, k: string, v: any)
		local data = table.clone(slot.data)
		data[k] = v
		slot.data = data
		writer.changed(slot)
		h.advance(0) -- one frame: a write with no interval left starts on the next step (task.delay(0))
	end
	return h
end

local W = Config.Settings.WriteInterval

return function(test)
	test(
		"a first change writes at once; a second inside the interval waits for it (only the latest)",
		function()
			local h = harness()
			local s = h.writer.slot(7)
			h.change(s, "A", 1)
			expect.equal(#h.calls, 1)
			h.finish(true)
			h.change(s, "B", 1)
			h.change(s, "C", 1)
			expect.equal(#h.calls, 1, "inside the interval")
			h.advance(W)
			expect.equal(#h.calls, 2)
			h.finish(true)
			expect.equal(h.stored[7].B, 1)
			expect.equal(h.stored[7].C, 1)
			expect.equal(h.writer.inFlight(), 0)
		end
	)

	test("save during a write, player stays -> written when the interval ends", function()
		local h = harness()
		local s = h.writer.slot(1)
		h.change(s, "A", 1)
		h.advance(0.1)
		h.change(s, "B", 2) -- write A still in flight
		h.finish(true)
		expect.equal(h.stored[1].B, nil, "B not stored yet")
		expect.truthy(s.dirty and s.scheduled, "B scheduled at the end of the write")
		h.advance(W - 0.2) -- t = 5.9
		expect.equal(#h.calls, 1, "waits the interval after the last write")
		h.advance(0.15) -- t = 6.05: past lastWrite (0) + WriteInterval
		expect.equal(#h.calls, 2)
		h.finish(true)
		expect.equal(h.stored[1].B, 2)
		expect.equal(s.dirty, false)
	end)

	test("save during a write, then leave -> the last write holds B", function()
		local h = harness()
		local s = h.writer.slot(2)
		h.change(s, "A", 1)
		h.advance(0.1)
		h.change(s, "B", 2)
		h.writer.leave(s) -- the write is still in flight: leave doesn't start a second one
		expect.equal(#h.calls, 1)
		h.finish(true)
		expect.equal(#h.calls, 2, "re-written right away, no interval wait")
		h.finish(true)
		expect.equal(h.stored[2].A, 1)
		expect.equal(h.stored[2].B, 2)
		expect.equal(h.writer.inFlight(), 0)
		expect.equal(h.writer.tracked(), 0, "a settled left slot is dropped")
	end)

	test("save during a write, then BindToClose -> B written before close; close waits for it", function()
		local h = harness()
		local s = h.writer.slot(3)
		local other = h.writer.slot(4)
		h.change(s, "A", 1)
		h.advance(0.1)
		h.change(s, "B", 2)
		h.change(other, "X", 1) -- other's first write starts right away too
		h.finish(true) -- s: A done -> B scheduled (interval)
		h.finish(true) -- other done
		h.change(other, "Y", 1) -- other: dirty + scheduled, not writing
		h.change(s, "C", 3) -- s already scheduled
		-- start a third case: in flight at close
		local third = h.writer.slot(5)
		h.change(third, "A", 1)
		h.change(third, "B", 2) -- during third's write
		h.writer.close()
		expect.equal(h.writer.inFlight(), 3, "s + other spawned by close, third still in flight")
		h.finish(true) -- third: first write ends -> writes B right away (closing)
		expect.equal(h.writer.inFlight(), 3)
		h.finish(true) -- s
		h.finish(true) -- other
		h.finish(true) -- third's second write
		expect.equal(h.writer.inFlight(), 0)
		expect.equal(h.stored[3].B, 2)
		expect.equal(h.stored[3].C, 3)
		expect.equal(h.stored[4].Y, 1)
		expect.equal(h.stored[5].B, 2)
	end)

	test("a failed write is retried after WriteInterval, not at once", function()
		local h = harness()
		local s = h.writer.slot(6)
		h.change(s, "A", 1)
		h.finish(false, "503")
		expect.equal(#h.warnings, 1)
		expect.truthy(s.dirty and s.scheduled)
		h.advance(W - 0.01)
		expect.equal(#h.calls, 1, "no retry storm")
		h.advance(0.01)
		expect.equal(#h.calls, 2)
		h.finish(true)
		expect.equal(h.stored[6].A, 1)
		expect.equal(s.dirty, false)
	end)

	test("two saves during one write -> exactly one extra write, the latest values", function()
		local h = harness()
		local s = h.writer.slot(8)
		h.change(s, "A", 1)
		h.change(s, "B", 1)
		h.change(s, "B", 2)
		h.finish(true)
		h.advance(W)
		expect.equal(#h.calls, 2)
		h.finish(true)
		h.advance(10 * W)
		expect.equal(#h.calls, 2, "no further write")
		expect.equal(h.stored[8].B, 2)
	end)

	test("a left player's failing store gets LeftWriteRetries retries, then the change is dropped", function()
		local h = harness()
		local s = h.writer.slot(9)
		h.change(s, "A", 1)
		h.writer.leave(s)
		for _ = 1, 1 + Config.Settings.LeftWriteRetries do
			h.finish(false, "503")
			h.advance(W)
		end
		expect.equal(#h.calls, 1 + Config.Settings.LeftWriteRetries)
		h.advance(10 * W)
		expect.equal(#h.calls, 1 + Config.Settings.LeftWriteRetries, "dropped")
		expect.equal(s.dirty, false)
		expect.equal(h.writer.tracked(), 0)
	end)

	test(
		"close also writes a left player's pending retry; a failed write during close isn't retried",
		function()
			local h = harness()
			local s = h.writer.slot(10)
			h.change(s, "A", 1)
			h.writer.leave(s)
			h.finish(false, "503") -- retry scheduled after the interval
			h.writer.close()
			expect.equal(#h.calls, 2, "written by close without waiting for the interval")
			h.finish(false, "503")
			h.advance(10 * W)
			expect.equal(#h.calls, 2)
			expect.equal(h.writer.inFlight(), 0)
		end
	)

	test("leave with nothing pending writes nothing; leave with a pending change writes it now", function()
		local h = harness()
		local idle = h.writer.slot(11)
		h.writer.leave(idle)
		expect.equal(#h.calls, 0)
		local s = h.writer.slot(12)
		h.change(s, "A", 1)
		h.finish(true)
		h.change(s, "B", 1) -- inside the interval: scheduled
		h.writer.leave(s)
		expect.equal(#h.calls, 2, "written on leave, not at the interval")
		h.finish(true)
		h.advance(W)
		expect.equal(#h.calls, 2, "the scheduled timer finds nothing to write")
		expect.equal(h.stored[12].B, 1)
		expect.equal(h.writer.tracked(), 0)
	end)

	-- R-136: a rejoin on the same server takes back the left slot that still has a write pending (no load of an older copy)
	test("rejoin during the leave write -> the same slot (B), C written after B, one slot only", function()
		local h = harness()
		local s = h.writer.slot(20)
		h.change(s, "A", 1)
		h.change(s, "B", 2) -- during the write of A
		h.writer.leave(s)
		h.finish(true) -- A lands; the leave writes B right away
		expect.equal(#h.calls, 2)
		expect.equal(h.stored[20].B, nil, "B still in flight")
		local kept = h.writer.find(20)
		expect.truthy(kept == s, "find returns the left slot still writing")
		h.writer.rejoin(s)
		expect.equal(s.data.B, 2, "the session starts from B, not the stored A")
		h.change(s, "C", 3) -- during B's write
		expect.equal(#h.calls, 2, "no second writer on the key")
		h.finish(true) -- B lands; C is scheduled (present player: interval rule)
		expect.equal(#h.calls, 2)
		expect.truthy(s.dirty and s.scheduled)
		h.advance(W)
		expect.equal(#h.calls, 3)
		h.finish(true)
		expect.equal(h.calls[2].data.B, 2)
		expect.equal(h.calls[2].data.C, nil)
		expect.equal(h.stored[20].B, 2)
		expect.equal(h.stored[20].C, 3, "C written after B")
		expect.equal(h.writer.tracked(), 1, "one slot only")
		expect.equal(h.writer.inFlight(), 0)
	end)

	test("rejoin during a left retry -> the retry count resets and the change is still written", function()
		local h = harness()
		local s = h.writer.slot(21)
		h.change(s, "A", 1)
		h.writer.leave(s)
		h.finish(false, "503")
		h.advance(W)
		h.finish(false, "503")
		expect.equal(s.failures, 2)
		expect.truthy(h.writer.find(21) == s)
		h.writer.rejoin(s)
		expect.equal(s.failures, 0)
		expect.equal(s.left, false)
		h.change(s, "C", 3)
		-- a present player's failing store is retried every interval, never dropped (more failures than LeftWriteRetries)
		for _ = 1, Config.Settings.LeftWriteRetries + 2 do
			h.advance(W)
			h.finish(false, "503")
		end
		expect.truthy(s.dirty and s.scheduled, "still pending")
		h.advance(W)
		h.finish(true)
		expect.equal(h.stored[21].A, 1)
		expect.equal(h.stored[21].C, 3)
		expect.equal(s.dirty, false)
	end)

	test(
		"rejoin after the slot settled -> find is nil (the normal load); a present slot is never found",
		function()
			local h = harness()
			local s = h.writer.slot(22)
			h.change(s, "A", 1)
			expect.equal(h.writer.find(22), nil, "present, not left")
			h.writer.leave(s)
			h.finish(true)
			expect.equal(h.writer.tracked(), 0)
			expect.equal(h.writer.find(22), nil)
			local idle = h.writer.slot(23)
			h.writer.leave(idle) -- nothing pending: settles at once
			expect.equal(h.writer.find(23), nil)
		end
	)

	-- Mutation rows (STANDBY, Coder C, Dec 5): a 63-mutant sweep over src/shared/SettingsWriter.luau, run against this spec
	-- (its only requirer besides SettingsService), left 16 survivors. The 5 rows below kill 9 (each mutant survived before
	-- the rows and fails them now). The other 7 are equivalent (no write differs):
	-- * settle without `not slot.scheduled`: a left slot that is clean and not writing but still has a timer pending; its
	--   newest copy is already stored, so dropping it early only changes tracked() (no caller in src) and a find() that
	--   would hand back a slot whose data equals the store's;
	-- * settle without `not slot.dirty`: a left slot is dirty, not writing and not scheduled only after a write failed
	--   during close (spawn runs at once, task.spawn), when no player can rejoin this server;
	-- * the end-of-write `not isClosing`: during close the scheduled retry's timer finds isClosing and writes nothing; the
	--   only other change is a left slot whose failed close write was its last retry: it warns "gave up" and goes clean;
	-- * the give-up's `slot.left`: failures only grow while left and rejoin resets them, so a present slot has 0;
	-- * schedule without math.max(0, ..): a negative task.delay runs on the next step, the same as 0;
	-- * rejoin's `known[slot] = true`: find() only returns slots already in `known`;
	-- * changed() during close without its `return`: the spawned write has started (writing), so schedule() returns; with
	--   a save that returns at once (session-only mode) the extra timer finds a clean slot.
	test(
		"mutation: save gets a copy; changing slot.data in place later doesn't touch the copy in flight",
		function()
			local h = harness()
			local s = h.writer.slot(30)
			h.change(s, "A", 1)
			local call = h.open()
			assert(call, "write A in flight")
			expect.truthy(call.data ~= s.data, "a copy, not the live table")
			s.data.A = 99
			expect.equal(call.data.A, 1)
			h.finish(true)
			expect.equal(h.stored[30].A, 1)
		end
	)

	test(
		"mutation: a present player's failed writes don't use up the retries they get after leaving",
		function()
			local h = harness()
			local s = h.writer.slot(31)
			local R = Config.Settings.LeftWriteRetries
			h.change(s, "A", 1)
			for _ = 1, R + 1 do
				h.finish(false, "503")
				h.advance(W)
			end
			h.finish(false, "503") -- R + 2 failures while present: retried every interval, never counted
			expect.equal(s.failures, 0)
			local base = #h.calls
			h.writer.leave(s)
			for _ = 1, 1 + R do
				h.finish(false, "503")
				h.advance(W)
			end
			h.advance(10 * W)
			expect.equal(#h.calls - base, 1 + R, "the leave write + R retries after leaving")
			expect.equal(s.dirty, false)
			expect.equal(h.writer.tracked(), 0)
		end
	)

	test("mutation: one timer per slot and one writer per key, even across a leave + rejoin", function()
		local h = harness()
		local s = h.writer.slot(32)
		h.change(s, "A", 1)
		h.finish(true)
		for i = 1, 5 do
			h.change(s, "B", i) -- inside the interval: one timer takes the latest copy
		end
		expect.equal(#h.timers, 1, "one pending timer, not one per change")
		h.writer.leave(s) -- writes B now; the timer is still pending
		expect.equal(#h.calls, 2)
		h.writer.rejoin(s)
		h.change(s, "C", 3) -- during B's write; already scheduled
		h.advance(W) -- the old timer fires while B is still in flight
		expect.equal(#h.calls, 2, "no second write on the key while B is in flight")
		h.finish(true) -- B lands; C is scheduled
		h.advance(W)
		expect.equal(#h.calls, 3)
		h.finish(true)
		expect.equal(h.stored[32].B, 5)
		expect.equal(h.stored[32].C, 3)
		expect.equal(h.writer.inFlight(), 0)
	end)

	test("mutation: find returns the user's own left slot when two left slots are pending", function()
		local h = harness()
		local a = h.writer.slot(33)
		local b = h.writer.slot(34)
		h.change(a, "A", 1)
		h.change(b, "B", 1)
		h.writer.leave(a)
		h.writer.leave(b)
		expect.truthy(h.writer.find(33) == a)
		expect.truthy(h.writer.find(34) == b)
		expect.equal(h.writer.find(35), nil)
	end)

	test(
		"mutation: close skips clean slots; a change during close is written now, or after the write in flight",
		function()
			local h = harness()
			local idle = h.writer.slot(36)
			local done = h.writer.slot(37)
			h.change(done, "A", 1)
			h.finish(true)
			expect.equal(h.writer.closing(), false)
			h.writer.close()
			expect.equal(h.writer.closing(), true)
			expect.equal(#h.calls, 1, "close writes no clean slot")
			h.change(done, "B", 2) -- during close: written at once, no interval
			expect.equal(#h.calls, 2)
			h.change(done, "C", 3) -- during that write: no second writer
			expect.equal(#h.calls, 2)
			h.finish(true) -- B lands; closing -> C right away
			expect.equal(#h.calls, 3)
			h.finish(true)
			expect.equal(h.stored[37].C, 3)
			expect.equal(h.stored[36], nil)
			expect.equal(idle.dirty, false)
			expect.equal(h.writer.inFlight(), 0)
		end
	)
end
