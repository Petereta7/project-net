--!strict
-- R-154: at the unfreeze, GameClock.Changed(false) has two client handlers that must act in one order:
-- FreezeController's onUnfreeze (unanchors the root, restores its velocity) and InputController's flush of the releases
-- held back during the freeze (a Jump release -> CharacterController releaseJump -> jumpCharge sent + ChangeState(Jumping)).
-- A release that lands on a still-anchored root loses the take-off but spends the charge. InputController now runs its
-- flush with task.defer (flushIfThawed), so it comes after every synchronous Changed(false) handler whatever order the
-- controllers connected in (init.client.luau starts them sorted by name).
--
-- Model: the real Signal (synchronous, connection order) + a defer queue run after the Fire, a root, and the two handlers
-- written as InputController / FreezeController do it. Rows: defer wiring x both connection orders -> jump; the old sync
-- wiring connected Input-first -> the take-off is lost (mutation: drop the defer -> red); a freeze that starts again before
-- the deferred run keeps the release for its own unfreeze; an input in the gap comes after the held-back release; the
-- predicted-freeze cancel path; source wiring.

local fs = require("@lune/fs")

local Signal = require("../src/shared/Signal")
local expect = require("./expect")

type Wiring = "defer" | "sync"
type World = {
	changed: Signal.Signal<boolean>,
	fire: (frozen: boolean) -> (),
	runDeferred: () -> (),
	release: (action: string) -> (),
	press: (action: string) -> (),
	events: { string },
	takeoffs: number,
	lost: number,
	sent: number,
	anchored: boolean,
	velocity: number,
}

local TAKEOFF = 50

local function world(wiring: Wiring, inputFirst: boolean): World
	local frozen = false
	local queue: { () -> () } = {}
	local deferredRelease: { string } = {}
	local held: { [string]: boolean } = {}
	local w: World = nil :: any
	local savedVelocity = 0

	-- CharacterController's side of InputController.Changed
	local function deliver(action: string, isDown: boolean)
		table.insert(w.events, action .. (if isDown then "+" else "-"))
		if action == "Jump" and not isDown then
			w.sent += 1 -- jumpCharge sent (stamina spent)
			if w.anchored then
				w.lost += 1 -- ChangeState(Jumping) on an anchored root: no take-off
			else
				w.takeoffs += 1
				w.velocity = TAKEOFF
			end
		end
	end

	local function flushDeferred()
		local actions = deferredRelease
		deferredRelease = {}
		for _, action in actions do
			if not held[action] then
				deliver(action, false)
			end
		end
	end
	local function flushIfThawed()
		if deferredRelease[1] ~= nil and not frozen then
			flushDeferred()
		end
	end

	local function onInputChanged(isFrozen: boolean)
		if not isFrozen then
			if wiring == "defer" then
				table.insert(queue, flushIfThawed)
			else
				flushDeferred()
			end
		end
	end
	local function onFreezeChanged(isFrozen: boolean)
		if isFrozen then
			w.anchored = true
			savedVelocity = w.velocity
			w.velocity = 0
		else
			w.anchored = false
			w.velocity = savedVelocity
		end
	end

	local changed = Signal.new() :: Signal.Signal<boolean>
	if inputFirst then
		changed:Connect(onInputChanged)
		changed:Connect(onFreezeChanged)
	else
		changed:Connect(onFreezeChanged)
		changed:Connect(onInputChanged)
	end

	w = {
		changed = changed,
		fire = function(isFrozen: boolean)
			frozen = isFrozen -- GameClock flips its state, then fires
			changed:Fire(isFrozen)
		end,
		runDeferred = function()
			local q = queue
			queue = {}
			for _, fn in q do
				fn()
			end
		end,
		release = function(action: string)
			if wiring == "defer" then
				flushIfThawed()
			end
			held[action] = nil
			if frozen then
				if not table.find(deferredRelease, action) then
					table.insert(deferredRelease, action)
				end
			else
				deliver(action, false)
			end
		end,
		press = function(action: string)
			if wiring == "defer" then
				flushIfThawed()
			end
			if frozen then
				return -- a press during a freeze is dropped
			end
			held[action] = true
			deliver(action, true)
		end,
		events = {},
		takeoffs = 0,
		lost = 0,
		sent = 0,
		anchored = false,
		velocity = 0,
	}
	return w
end

-- Jump held into a freeze, released while frozen, then the unfreeze (+ the deferred run at the end of that frame).
local function heldThroughFreeze(w: World)
	w.press("Jump")
	w.fire(true)
	w.release("Jump")
	expect.equal(w.sent, 0, "a release while frozen is held back")
	w.fire(false)
	w.runDeferred()
end

local function readSource(path: string): string
	return fs.readFile(path)
end

local function between(hay: string, startNeedle: string, endNeedle: string): string
	local i = string.find(hay, startNeedle, 1, true)
	assert(i, "missing: " .. startNeedle)
	local j = string.find(hay, endNeedle, i + #startNeedle, true)
	assert(j, "missing after " .. startNeedle .. ": " .. endNeedle)
	return string.sub(hay, i, j)
end

return function(test)
	test(
		"defer wiring: the held-back Jump release takes off after the unanchor, in both connection orders",
		function()
			for _, inputFirst in { true, false } do
				local w = world("defer", inputFirst)
				heldThroughFreeze(w)
				local tag = if inputFirst then "input first" else "freeze first"
				expect.equal(w.takeoffs, 1, tag)
				expect.equal(w.lost, 0, tag)
				expect.equal(w.sent, 1, tag)
				expect.equal(w.anchored, false, tag)
				expect.equal(w.velocity, TAKEOFF, tag)
			end
		end
	)

	test(
		"mutation (drop the defer): sync flush connected before FreezeController -> the take-off is lost",
		function()
			local w = world("sync", true)
			heldThroughFreeze(w)
			expect.equal(w.sent, 1, "the charge is still sent")
			expect.equal(
				w.lost,
				1,
				"release-then-unanchor must lose the take-off (the model would miss the bug otherwise)"
			)
			expect.equal(w.takeoffs, 0)
			-- the old wiring was right only by the name order
			local ok = world("sync", false)
			heldThroughFreeze(ok)
			expect.equal(ok.takeoffs, 1)
			expect.equal(ok.lost, 0)
		end
	)

	test(
		"a freeze that starts again before the deferred run keeps the release for its own unfreeze",
		function()
			for _, inputFirst in { true, false } do
				local w = world("defer", inputFirst)
				w.press("Jump")
				w.fire(true)
				w.release("Jump")
				w.fire(false)
				w.fire(true) -- e.g. a predicted freeze cancelled, the real one arrives in the same frame
				w.runDeferred()
				expect.equal(w.sent, 0, "nothing is delivered while frozen")
				expect.equal(w.anchored, true)
				w.fire(false)
				w.runDeferred()
				expect.equal(w.takeoffs, 1)
				expect.equal(w.lost, 0)
				expect.equal(w.sent, 1, "delivered exactly once")
			end
		end
	)

	test("an input in the gap before the deferred run comes after the held-back release", function()
		for _, inputFirst in { true, false } do
			local w = world("defer", inputFirst)
			heldThroughFreeze(w) -- warm-up: one full cycle
			w.events = {}
			w.press("Spike")
			w.fire(true)
			w.release("Spike")
			w.fire(false)
			w.press("Spike") -- arrives before the deferred flush
			w.runDeferred()
			expect.equal(
				table.concat(w.events, " "),
				"Spike+ Spike- Spike+",
				"release first, then the new press"
			)
		end
	end)

	test(
		"source wiring: InputController defers the unfreeze flush; FreezeController unanchors synchronously",
		function()
			local ic = readSource("src/client/Controllers/InputController.luau")
			local handler = between(ic, "GameClock.Changed:Connect(function(frozen: boolean)", "end)")
			expect.truthy(
				string.find(handler, "task.defer(flushIfThawed)", 1, true) ~= nil,
				"the unfreeze flush is deferred"
			)
			expect.equal(
				string.find(handler, "flushDeferred()", 1, true),
				nil,
				"no synchronous flush in the handler"
			)
			local thawed = between(ic, "local function flushIfThawed()", "\nend\n")
			expect.truthy(
				string.find(thawed, "not GameClock.isFrozen()", 1, true) ~= nil,
				"a re-freeze keeps the releases"
			)
			local setHeld = between(ic, "local function setHeld(", "\nend\n")
			local first = string.find(setHeld, "flushIfThawed()", 1, true)
			local menu = string.find(setHeld, "if menuOpen and table.find(MENU_BLOCKED, action)", 1, true) -- R-159
			expect.truthy(
				first ~= nil and menu ~= nil and first < menu,
				"setHeld flushes pending releases first"
			)

			local fc = readSource("src/client/Controllers/FreezeController.luau")
			local fh = between(fc, "GameClock.Changed:Connect(function(frozen: boolean)", "end)")
			expect.truthy(string.find(fh, "onUnfreeze()", 1, true) ~= nil)
			expect.equal(string.find(fh, "task.", 1, true), nil, "the unanchor stays synchronous")
			local unfreeze = between(fc, "local function onUnfreeze()", "\nend\n")
			expect.truthy(string.find(unfreeze, "h.root.Anchored = false", 1, true) ~= nil)

			-- the predicted-freeze cancel takes the same Changed(false) path
			local gc = readSource("src/shared/GameClock.luau")
			local cancel = between(gc, "function GameClock.cancelPrediction()", "\nend\n")
			expect.truthy(string.find(cancel, "GameClock.Changed:Fire(false)", 1, true) ~= nil)
		end
	)
end
