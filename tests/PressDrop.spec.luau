--!strict
-- R-159: InputGate.dropReason (which gate dropped a press) and the once-per-change "[NET] press dropped" log.

local fs = require("@lune/fs")

local InputGate = require("../src/shared/InputGate")
local expect = require("./expect")

local function state(over: { [string]: any }): InputGate.DropState
	local s: { [string]: any } = {
		locked = false,
		source = "real",
		isPress = true,
		gameProcessed = false,
		typing = false,
		pointer = false,
		coreMenuOpen = false,
		menuOwners = nil,
		frozen = false,
	}
	for k, v in over do
		s[k] = v
	end
	return (s :: any) :: InputGate.DropState
end

-- The documented order, one gate each (the state that turns it on).
local GATES: { { reason: string, on: { [string]: any } } } = {
	{ reason = "locked", on = { locked = true } },
	{ reason = "typing", on = { typing = true } },
	{ reason = "coreMenu", on = { coreMenuOpen = true } },
	{ reason = "gui", on = { pointer = true, gameProcessed = true } },
	{ reason = "menu:Owner", on = { menuOwners = { "Owner" } } },
	{ reason = "frozen", on = { frozen = true } },
}

type Log = { note: (string, string?, boolean?) -> string?, forget: (string) -> () }

-- The once-per-change script; returns the printed lines.
local function runScript(log: Log): { string }
	local out: { string } = {}
	local function press(action: string, reason: string?, core: boolean?)
		local line = log.note(action, reason, core)
		if line then
			table.insert(out, line)
		end
	end
	press("Jump", "menu:Owner") -- 1
	press("Jump", "menu:Owner")
	press("Jump", "menu:Owner")
	press("Dive", "menu:Owner") -- 2 (another action)
	press("Jump", nil) -- the menu closed: Space jumps
	press("Jump", "menu:Owner") -- 3 (opened again)
	press("Jump", "coreMenu", true) -- 4 (reason changed)
	press("Jump", "frozen") -- 5
	press("Jump", "frozen")
	log.forget("frozen") -- unfreeze
	press("Jump", "frozen") -- 6 (the next freeze)
	return out
end

local WANT = {
	"[NET] press dropped: Jump by menu:Owner",
	"[NET] press dropped: Dive by menu:Owner",
	"[NET] press dropped: Jump by menu:Owner",
	"[NET] press dropped: Jump by coreMenu (coreMenu=true)",
	"[NET] press dropped: Jump by frozen",
	"[NET] press dropped: Jump by frozen",
}

local function scriptMatches(log: Log): boolean
	local got = runScript(log)
	return table.concat(got, "\n") == table.concat(WANT, "\n")
end

-- Mutation: print every dropped press.
local function printEveryPress(): Log
	return {
		note = function(action: string, reason: string?, _core: boolean?): string?
			return if reason then `[NET] press dropped: {action} by {reason}` else nil
		end,
		forget = function(_reason: string) end,
	}
end

local function stripComments(src: string): string
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

return function(test)
	test("R-159 dropReason: each gate alone, real and injected", function()
		expect.equal(InputGate.dropReason(state({})), nil, "nothing on -> nil")
		for _, g in GATES do
			expect.equal(InputGate.dropReason(state(g.on)), g.reason, `real {g.reason}`)
			local inj = table.clone(g.on) :: { [string]: any }
			inj.source = "inject"
			-- the menus and the freeze drop injected presses too (InputController applies them to every press)
			local injWant = if g.reason == "menu:Owner" or g.reason == "frozen" then g.reason else nil
			expect.equal(InputGate.dropReason(state(inj)), injWant, `inject {g.reason}`)
			-- releases: only the lock drops one
			local rel = table.clone(g.on) :: { [string]: any }
			rel.isPress = false
			expect.equal(
				InputGate.dropReason(state(rel)),
				if g.reason == "locked" then "locked" else nil,
				`release {g.reason}`
			)
		end
		-- gameProcessed alone (a key) and pointer alone pass
		expect.equal(InputGate.dropReason(state({ gameProcessed = true })), nil, "key gp passes")
		expect.equal(InputGate.dropReason(state({ pointer = true })), nil, "world click passes")
		expect.equal(InputGate.dropReason(state({ menuOwners = {} })), nil, "empty owner list passes")
		expect.equal(
			InputGate.dropReason(state({ menuOwners = { "Tune", "Owner" } })),
			"menu:Owner,Tune",
			"owners sorted"
		)
	end)

	test("R-159 dropReason: two gates at once -> the first in the documented order", function()
		local n = 0
		for i = 1, #GATES do
			for j = i + 1, #GATES do
				local both: { [string]: any } = {}
				for k, v in GATES[i].on do
					both[k] = v
				end
				for k, v in GATES[j].on do
					both[k] = v
				end
				expect.equal(
					InputGate.dropReason(state(both)),
					GATES[i].reason,
					`{GATES[i].reason} + {GATES[j].reason}`
				)
				n += 1
			end
		end
		expect.equal(n, 15, "pairs")
	end)

	test("R-159 passes == (dropReason == nil) over the first-stage gates", function()
		for _, locked in { false, true } do
			for _, source in { "real", "inject" } do
				for _, isPress in { false, true } do
					for _, gp in { false, true } do
						for _, typing in { false, true } do
							for _, pointer in { false, true } do
								for _, core in { false, true } do
									local s = state({
										locked = locked,
										source = source,
										isPress = isPress,
										gameProcessed = gp,
										typing = typing,
										pointer = pointer,
										coreMenuOpen = core,
									})
									expect.equal(
										InputGate.passes(
											locked,
											source :: InputGate.Source,
											isPress,
											gp,
											typing,
											pointer,
											core
										),
										InputGate.dropReason(s) == nil,
										`{locked} {source} {isPress} {gp} {typing} {pointer} {core}`
									)
								end
							end
						end
					end
				end
			end
		end
	end)

	test("R-159 drop log: one line per (action, reason) change; frozen once per freeze; mutation", function()
		local got = runScript(InputGate.newDropLog())
		expect.equal(table.concat(got, "\n"), table.concat(WANT, "\n"))
		expect.equal(scriptMatches(printEveryPress()), false, "mutation (print every press) caught")
	end)

	test(
		"R-159 InputController wiring: every gate drop is noted, frozen forgotten at the unfreeze",
		function()
			local src = stripComments(fs.readFile("src/client/Controllers/InputController.luau"))
			-- setHeld decides the menus + freeze with the pure helper (no second copy of the rule)
			expect.truthy(
				string.find(src, "InputGate.actionDropReason(true, blockers, frozen)", 1, true),
				"setHeld helper"
			)
			expect.truthy(string.find(src, "noteDrop(action, reason)", 1, true), "setHeld notes")
			-- the first-stage drops in InputBegan
			expect.truthy(
				string.find(src, 'noteDropped(input, if inputLocked then "locked" else "typing")', 1, true)
			)
			expect.truthy(string.find(src, "noteDropped(input, reason, coreMenu)", 1, true))
			expect.truthy(string.find(src, 'dropLog.forget("frozen")', 1, true), "unfreeze forgets frozen")
			-- the only print of a drop line goes through the log
			local _, prints = string.gsub(src, "press dropped", "")
			expect.equal(prints, 0, "no hand-written drop line in the controller")
			-- injected / forced presses never print
			expect.truthy(
				string.find(
					src,
					"not forced and (binding :: any) ~= DEBUG_BINDING and (binding :: any) ~= MENU_BINDING",
					1,
					true
				),
				"real-only"
			)
		end
	)
end
