--!strict
-- R-116: BodyAnimator's live state bookkeeping (src/shared/AnimStateBook). A dead character keeps its one state until it
-- leaves the world (no per-frame rebuild, no per-frame NetAvatarReady connection); a respawn makes exactly one new state
-- and drops the old one once, disconnecting its hook. Mutation row: the old order (seen after the alive check) rebuilds
-- the dead state every frame. Source rows: BodyAnimator's step goes through the book and dropState disconnects.

local fs = require("@lune/fs")

local AnimStateBook = require("../src/shared/AnimStateBook")
local expect = require("./expect")

type Char = { name: string, health: number }
type St = { char: Char, connected: boolean, id: number }

local function harness()
	local h = {
		states = {} :: { [Char]: St },
		creates = 0,
		drops = 0,
		stepped = {} :: { Char },
	}
	function h.make(c: Char): St?
		h.creates += 1
		return { char = c, connected = true, id = h.creates }
	end
	function h.alive(_c: Char, st: St): boolean
		return st.char.health > 0
	end
	function h.drop(st: St)
		h.drops += 1
		st.connected = false
	end
	function h.frame(present: { Char }, sweep: typeof(AnimStateBook.sweep)?)
		h.stepped = (sweep or AnimStateBook.sweep)(h.states, present, h.make, h.alive, h.drop)
	end
	return h
end

-- The pre-R-116 BodyAnimator order (seen only after the alive check), for the mutation row.
local function oldSweep<K, S>(
	states: { [K]: S },
	keys: { K },
	make: (K) -> S?,
	alive: (K, S) -> boolean,
	drop: (S) -> ()
): { K }
	local seen: { [K]: boolean } = {}
	local live: { K } = {}
	for _, key in keys do
		local st = states[key]
		if st == nil then
			st = make(key)
			if st == nil then
				continue
			end
			states[key] = st
		end
		if not alive(key, st :: S) then
			continue
		end
		seen[key] = true
		table.insert(live, key)
	end
	for key, st in states do
		if not seen[key] then
			states[key] = nil
			drop(st)
		end
	end
	return live
end

local function deathAndRespawn(sweep: typeof(AnimStateBook.sweep)?)
	local h = harness()
	local me: Char = { name = "me", health = 100 }
	local other: Char = { name = "other", health = 100 }
	h.frame({ me, other }, sweep)
	local createsAlive = h.creates
	local first = h.states[me]
	me.health = 0
	for _ = 1, 60 do
		h.frame({ me, other }, sweep)
	end
	local deadCreates = h.creates - createsAlive
	local deadDrops = h.drops
	local stepsWhileDead = #h.stepped
	-- respawn: Player.Character moves to a new model
	local reborn: Char = { name = "me2", health = 100 }
	local before = h.creates
	h.frame({ reborn, other }, sweep)
	return {
		h = h,
		createsAlive = createsAlive,
		first = first,
		deadCreates = deadCreates,
		deadDrops = deadDrops,
		stepsWhileDead = stepsWhileDead,
		respawnCreates = h.creates - before,
		me = me,
		reborn = reborn,
		other = other,
	}
end

return function(test)
	test("a dead character keeps its one state for 60 frames: 0 creates, 0 drops, not stepped", function()
		local r = deathAndRespawn()
		expect.equal(r.createsAlive, 2)
		expect.equal(r.deadCreates, 0)
		expect.equal(r.deadDrops, 0)
		expect.equal(r.stepsWhileDead, 1) -- only the other player is stepped
		expect.equal(r.first.connected, false) -- dropped at the respawn
	end)

	test(
		"respawn: exactly 1 new state, the old one dropped once and disconnected; the other player's state kept",
		function()
			local r = deathAndRespawn()
			expect.equal(r.respawnCreates, 1)
			expect.equal(r.h.drops, 1)
			expect.equal(r.h.states[r.me], nil)
			expect.truthy(r.h.states[r.reborn] ~= nil and r.h.states[r.reborn].connected)
			expect.equal(r.h.states[r.other].id, 2)
			expect.equal(#r.h.stepped, 2)
			expect.equal(r.h.stepped[1], r.reborn)
			expect.equal(r.h.stepped[2], r.other)
		end
	)

	test("mutation: seen after the alive check (pre-R-116) rebuilds the dead state every frame", function()
		local r = deathAndRespawn(oldSweep)
		expect.equal(r.deadCreates, 59) -- dropped on each of the 60 dead frames, rebuilt on frames 2..60
		expect.equal(r.deadDrops, 60)
	end)

	test("no rig yet = no state, tried again next frame; a character that leaves is dropped once", function()
		local h = harness()
		local c: Char = { name = "c", health = 100 }
		local ready = false
		local make = h.make
		h.make = function(k: Char): St?
			if not ready then
				return nil
			end
			return make(k)
		end
		h.frame({ c })
		expect.equal(#h.stepped, 0)
		expect.equal(h.states[c], nil)
		ready = true
		h.frame({ c })
		expect.equal(#h.stepped, 1)
		expect.equal(h.creates, 1)
		h.frame({})
		h.frame({})
		expect.equal(h.drops, 1)
		expect.equal(h.states[c], nil)
	end)

	test(
		"BodyAnimator wiring: step sweeps through AnimStateBook with dropState; dropState disconnects readyConn",
		function()
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			expect.truthy(
				string.find(
					src,
					"AnimStateBook.sweep(states, present, makeState, animated, dropState)",
					1,
					true
				) ~= nil,
				"step uses the book"
			)
			local drop = string.match(src, "local function dropState%(st: CharState%)(.-)\nend\n")
			expect.truthy(
				drop ~= nil and string.find(drop, "st.readyConn:Disconnect()", 1, true) ~= nil,
				"dropState disconnects"
			)
			expect.truthy(
				string.find(
					src,
					"st.readyConn = character:GetAttributeChangedSignal(Avatar.ReadyAttribute):Connect(",
					1,
					true
				) ~= nil,
				"the ready hook is kept on the state"
			)
			expect.equal(string.find(src, "local seen: { [Model]: boolean }", 1, true), nil)
		end
	)
end
