--!strict
-- T-118 part B (GDD 2b): the Spectator role. RoleRules (command parse, settle, hand-off, machine target, parking),
-- the exit table through tests/RoleWorld (the same rules in the services' order), the 30 / 60 / 144 fps rally-start
-- hand-off, and source rows that every touch / action / serve / technique handler asks RoleService.

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local NetNames = require("../src/shared/NetNames")
local RoleRules = require("../src/shared/RoleRules")
local RoleWorld = require("./RoleWorld")
local expect = require("./expect")

local OWNER, FRIEND, THIRD = 101, 202, 303

local function ok(w: RoleWorld.World, message: string)
	local broke = RoleWorld.check(w)
	expect.equal(broke, nil, `{message}: {broke}`)
end

local function stripComments(src: string): string
	src = src:gsub("%-%-%[(=*)%[.-%]%1%]", "")
	return (src:gsub("%-%-[^\n]*", ""))
end

local function source(path: string): string
	return stripComments(fs.readFile(path))
end

-- The body of `local function name(` up to the next top-level `end` line.
local function functionBody(src: string, name: string): string
	local start = src:find(`local function {name}%(`)
	assert(start, `no function {name}`)
	local finish = src:find("\nend\n", start, true)
	assert(finish, `no end for {name}`)
	return src:sub(start, finish)
end

return function(test)
	test("T-118: OwnerCommand is a declared reliable remote", function()
		expect.truthy(table.find(NetNames.Names, "OwnerCommand"), "declared")
		expect.equal(NetNames.isUnreliable("OwnerCommand"), false)
	end)

	test("T-118: parseCommand accepts exactly { kind = 'role', userId, role }", function()
		local c: any, why = RoleRules.parseCommand({ kind = "role", userId = 7, role = "Spectator" })
		expect.equal(why, nil)
		expect.equal(c and c.userId, 7)
		expect.equal(c and c.role, "Spectator")
		c = RoleRules.parseCommand({ kind = "role", userId = -3, role = "Player" })
		expect.equal(c and c.role, "Player")
		local cases: { { any } } = {
			{ nil, "not_table" },
			{ "role", "not_table" },
			{ 5, "not_table" },
			{ setmetatable({ kind = "role", userId = 1, role = "Player" }, {}), "metatable" },
			{ { kind = "role", userId = 1, role = "Player", extra = true }, "extra_key" },
			{ { kind = "role", userId = 1, role = "Player", [1] = 2 }, "extra_key" },
			{ { kind = "mode", userId = 1, role = "Player" }, "kind" },
			{ { userId = 1, role = "Player" }, "kind" },
			{ { kind = "role", userId = 1.5, role = "Player" }, "user_id" },
			{ { kind = "role", userId = 0 / 0, role = "Player" }, "user_id" },
			{ { kind = "role", userId = math.huge, role = "Player" }, "user_id" },
			{ { kind = "role", userId = "1", role = "Player" }, "user_id" },
			{ { kind = "role", userId = 1, role = "player" }, "role" },
			{ { kind = "role", userId = 1, role = "Owner" }, "role" },
			{ { kind = "role", userId = 1 }, "role" },
		}
		for i, case in cases do
			local cmd, reason = RoleRules.parseCommand(case[1])
			expect.equal(cmd, nil, `case {i}`)
			expect.equal(reason, case[2], `case {i}`)
		end
	end)

	test("T-120 part A: parseCommand mark payload table: exactly { kind = 'mark', note? }", function()
		local eighty = string.rep("a", 80)
		local eightyWide = string.rep("é", 80) -- 160 bytes, 80 characters
		local good: { { any } } = {
			{ { kind = "mark" }, nil },
			{ { kind = "mark", note = "" }, nil },
			{ { kind = "mark", note = "ball went through the block" }, "ball went through the block" },
			{ { kind = "mark", note = eighty }, eighty },
			{ { kind = "mark", note = eightyWide }, eightyWide },
			{ { kind = "mark", note = "bot twitch — z 3" }, "bot twitch — z 3" },
		}
		for i, case in good do
			local c: any, why = RoleRules.parseCommand(case[1])
			expect.equal(why, nil, `good {i}`)
			expect.equal(c and c.kind, "mark", `good {i}`)
			expect.equal(c and c.note, case[2], `good {i}`)
		end
		local bad: { { any } } = {
			{ { kind = "mark", note = eighty .. "a" }, "note" },
			{ { kind = "mark", note = eightyWide .. "é" }, "note" },
			{ { kind = "mark", note = "\xff\xfe" }, "note" },
			{ { kind = "mark", note = "line\nbreak" }, "note" },
			{ { kind = "mark", note = "tab\there" }, "note" },
			{ { kind = "mark", note = "nul\0" }, "note" },
			{ { kind = "mark", note = 5 }, "note" },
			{ { kind = "mark", note = { "x" } }, "note" },
			{ { kind = "mark", note = true }, "note" },
			{ { kind = "mark", userId = 1 }, "extra_key" },
			{ { kind = "mark", role = "Player" }, "extra_key" },
			{ { kind = "mark", note = "x", extra = 1 }, "extra_key" },
			{ { kind = "mark", [1] = "x" }, "extra_key" },
			{ { kind = "role", userId = 1, role = "Player", note = "x" }, "extra_key" },
			{ { kind = "Mark" }, "kind" },
			{ { kind = "marked", recorded = true }, "extra_key" },
			{ { kind = "marked" }, "kind" },
			{ { note = "x" }, "kind" },
			{ setmetatable({ kind = "mark" }, {}), "metatable" },
			{ "mark", "not_table" },
		}
		for i, case in bad do
			local cmd, reason = RoleRules.parseCommand(case[1])
			expect.equal(cmd, nil, `bad {i}`)
			expect.equal(reason, case[2], `bad {i}`)
		end
		expect.equal(RoleRules.MARK_NOTE_MAX, 80)
	end)

	test("T-120 part A: markAllowed = one mark per Roles.MarkInterval, the boundary allowed", function()
		local iv = Config.Roles.MarkInterval
		expect.equal(iv, 2)
		expect.equal(RoleRules.markAllowed(nil, 0, iv), true, "first mark")
		expect.equal(RoleRules.markAllowed(10, 10, iv), false, "same instant")
		expect.equal(RoleRules.markAllowed(10, 10 + iv - 1 / 60, iv), false, "one frame early")
		expect.equal(RoleRules.markAllowed(10, 10 + iv, iv), true, "exactly the interval")
		expect.equal(RoleRules.markAllowed(10, 10 + iv + 1 / 60, iv), true, "one frame late")
		-- a press every frame for 10 s at 60 fps: the accepted ones are 2 s apart, 5 of them
		local last: number? = nil
		local accepted = 0
		for f = 0, 599 do
			local now = f / 60
			if RoleRules.markAllowed(last, now, iv) then
				if last then
					expect.near(now - last, iv, 1e-9, "spacing")
				end
				last = now
				accepted += 1
			end
		end
		expect.equal(accepted, 5)
	end)

	test(
		"T-120 part A source: a mark is owner-gated, parsed, rate-limited, then recorded + answered",
		function()
			local body = functionBody(source("src/server/Services/RoleService.luau"), "onCommand")
			local gate = body:find("OwnerService:IsOwner(player)", 1, true)
			local parse = body:find("RoleRules.parseCommand", 1, true)
			local spacing =
				body:find("local spacing = Config.Roles.MarkInterval - Config.Net.MaxRewind", 1, true)
			local limit = body:find("RoleRules.markAllowed(lastMark[player], real, spacing)", 1, true)
			expect.truthy(spacing and limit and (spacing :: number) < (limit :: number), "R-120 spacing")
			local mark = body:find("RecorderService:Mark(player.UserId, command.note)", 1, true)
			local reply = body:find("Net.OwnerCommand():FireClient(player, reply)", 1, true)
			expect.truthy(gate and parse and limit and mark and reply, "all present")
			expect.truthy(
				(gate :: number) < (parse :: number)
					and (parse :: number) < (limit :: number)
					and (limit :: number) < (mark :: number)
					and (mark :: number) < (reply :: number),
				"in that order"
			)
			local recorder = source("src/server/Services/RecorderService.luau")
			local from = recorder:find("function RecorderService:Mark(", 1, true)
			expect.truthy(from, "RecorderService:Mark exists")
			local markFn = recorder:sub(from :: number)
			markFn = markFn:sub(1, markFn:find("\nend\n", 1, true) :: number)
			local guard = markFn:find("if not active and not liveOn() then", 1, true) -- T-120 part C: live recording counts
			local emit = markFn:find('RecorderService:Emit("mark", fields)', 1, true)
			local fire = markFn:find("RecorderService.Marked:Fire(fields)", 1, true)
			expect.truthy(guard and emit and fire, "guard, emit, fire")
			expect.truthy(
				(guard :: number) < (emit :: number) and (emit :: number) < (fire :: number),
				"not recording -> nothing written"
			)
		end
	)

	test(
		"R-120: the server's mark spacing = MarkInterval - MaxRewind; -1 frame refused, exact + 1 frame allowed",
		function()
			local iv = Config.Roles.MarkInterval
			local tol = Config.Net.MaxRewind
			local server = iv - tol
			expect.truthy(
				tol > 0 and server > Config.Roles.CommandInterval,
				"a real window that still outlasts a double press"
			)
			local f = 1 / 60
			expect.equal(
				RoleRules.markAllowed(10, 10 + server - f, server),
				false,
				"server interval - 1 frame"
			)
			expect.equal(RoleRules.markAllowed(10, 10 + server, server), true, "server interval exactly")
			expect.equal(
				RoleRules.markAllowed(10, 10 + server + f, server),
				true,
				"server interval + 1 frame"
			)
			-- the client's full-interval press arriving up to MaxRewind earlier (jitter) than its last one is still accepted
			for _, jitter in { 0, 0.05, 0.1, 0.2, tol } do
				expect.equal(
					RoleRules.markAllowed(10, 10 + iv - jitter, server),
					true,
					`client press at iv, jitter {jitter}`
				)
			end
			-- the old exact-interval server rule dropped the same press (the R-120 bug)
			expect.equal(
				RoleRules.markAllowed(10, 10 + iv - 0.05, iv),
				false,
				"old rule: 50 ms jitter lost the mark"
			)
		end
	)

	test(
		"R-120 source: every refused mark is answered rate_limited (spacing and the CommandInterval drop)",
		function()
			local svc = source("src/server/Services/RoleService.luau")
			local refuse = functionBody(svc, "refuseMark")
			expect.truthy(
				refuse:find('{ kind = "marked", recorded = false, reason = "rate_limited" }', 1, true)
					and refuse:find("Net.OwnerCommand():FireClient(player, reply)", 1, true),
				"refuseMark answers the owner"
			)
			local body = functionBody(svc, "onCommand")
			local drop = body:find("real - last < Config.Roles.CommandInterval", 1, true)
			local limit = body:find("RoleRules.markAllowed(", 1, true)
			expect.truthy(drop and limit, "both refusals present")
			local dropBlock =
				body:sub(drop :: number, body:find("lastCommand[player] = real", 1, true) :: number)
			expect.truthy(
				dropBlock:find("OwnerService:IsOwner(player)", 1, true),
				"only the owner is answered"
			)
			expect.truthy(
				dropBlock:find("refuseMark(player)", 1, true),
				"the CommandInterval drop answers a mark"
			)
			local limitBlock =
				body:sub(limit :: number, body:find("lastMark[player] = real", 1, true) :: number)
			expect.truthy(limitBlock:find("refuseMark(player)", 1, true), "the spacing refusal answers")
		end
	)

	test("T-118: roleOf defaults to Player; only 'Spectator' spectates", function()
		expect.equal(RoleRules.roleOf(nil), "Player")
		expect.equal(RoleRules.roleOf("Player"), "Player")
		expect.equal(RoleRules.roleOf("Spectator"), "Spectator")
		expect.equal(RoleRules.roleOf("spectator"), "Player")
		expect.equal(RoleRules.roleOf(true), "Player")
	end)

	test("T-118: settle table (role x holds a slot x parked)", function()
		local rows: { { any } } = {
			{ "Spectator", false, false, "park" },
			{ "Spectator", false, true, "none" },
			{ "Spectator", true, false, "none" }, -- plays its slot until the hand-off
			{ "Spectator", true, true, "none" },
			{ "Player", false, false, "none" },
			{ "Player", false, true, "unpark" },
			{ "Player", true, false, "none" },
			{ "Player", true, true, "unpark" },
		}
		for _, r in rows do
			expect.equal(RoleRules.settle(r[1], r[2], r[3]), r[4], `{r[1]} slot {r[2]} parked {r[3]}`)
		end
		expect.equal(RoleRules.spectating("Spectator", false), true)
		expect.equal(RoleRules.spectating("Spectator", true), false)
		expect.equal(RoleRules.spectating("Player", false), false)
	end)

	test("T-118: handoff drops Spectators and gone players, adds Players in join order", function()
		local people: { RoleRules.Person } = {
			{ id = 1, role = "Player" },
			{ id = 2, role = "Spectator" },
			{ id = 3, role = "Player" },
			{ id = 4, role = "Player" },
		}
		local leave, join = RoleRules.handoff({ 2, 1, 9 }, people)
		expect.equal(table.concat(leave, ","), "2,9")
		expect.equal(table.concat(join, ","), "3,4")
		leave, join = RoleRules.handoff({ 1, 3, 4 }, people)
		expect.equal(#leave + #join, 0, "nothing changes")
		expect.equal(table.concat(RoleRules.startRoster(people), ","), "1,3,4")
	end)

	test("T-118: the ball machine never targets a spectator", function()
		local people: { RoleRules.Person } = {
			{ id = 1, role = "Spectator" },
			{ id = 2, role = "Player" },
			{ id = 3, role = "Player" },
		}
		expect.equal(RoleRules.machineTarget(3, people), 3, "the chooser while it plays")
		expect.equal(RoleRules.machineTarget(1, people), 2, "a spectating chooser: the earliest Player")
		expect.equal(RoleRules.machineTarget(nil, people), 2)
		expect.equal(RoleRules.machineTarget(99, people), 2, "a chooser who left")
		expect.equal(RoleRules.machineTarget(1, { { id = 1, role = "Spectator" } }), nil, "nobody")
	end)

	test("T-118: parking spots are distinct, alternate around the spawn spot, stay off court", function()
		local seen: { [number]: boolean } = {}
		for k = 0, 11 do
			local x = RoleRules.parkOffset(k, Config.Roles.ParkSpacing)
			expect.equal(seen[x], nil, `spot {k} repeats`)
			seen[x] = true
		end
		expect.equal(RoleRules.parkOffset(0, 3), 0)
		expect.equal(RoleRules.parkOffset(1, 3), 3)
		expect.equal(RoleRules.parkOffset(2, 3), -3)
		expect.equal(RoleRules.parkOffset(3, 3), 6)
		expect.equal(RoleRules.freeParkIndex({}), 0)
		expect.equal(RoleRules.freeParkIndex({ [0] = true, [2] = true }), 1)
		expect.truthy(Config.Roles.ParkSpacing >= 2.5, "two parked characters (~2 studs wide) don't overlap")
		expect.truthy(Config.Court.SpawnOffCourt.SideGap > 0, "the spot is outside the sideline")
	end)

	-- Exit table ------------------------------------------------------------------------------------------------

	test(
		"T-118 exit: role set mid-rally plays the slot out, a mate takes it at the next rally start",
		function()
			local w = RoleWorld.new({ OWNER, FRIEND })
			RoleWorld.botsOn(w, 6)
			ok(w, "on")
			expect.equal(RoleWorld.lineup(w), "1:mate 2:101 3:202 4:mate 5:mate 6:mate")
			RoleWorld.setRole(w, OWNER, "Spectator") -- mid-rally
			ok(w, "mid-rally")
			expect.equal(RoleWorld.spectating(w, OWNER), false, "still playing its slot this rally")
			expect.truthy(RoleWorld.holdsSlot(w, OWNER))
			RoleWorld.rallyStart(w)
			ok(w, "hand-off")
			expect.equal(RoleWorld.spectating(w, OWNER), true, "parked at the hand-off")
			expect.equal(RoleWorld.lineup(w), "1:mate 2:mate 3:202 4:mate 5:mate 6:mate")
			expect.equal(RoleWorld.spectating(w, FRIEND), false)
		end
	)

	test("T-118 exit: role set between rallies / with Bots off parks at once", function()
		local w = RoleWorld.new({ OWNER, FRIEND })
		RoleWorld.setRole(w, FRIEND, "Spectator") -- Bots off (ball machine / nothing): no slot to play out
		ok(w, "off")
		expect.equal(RoleWorld.spectating(w, FRIEND), true)
		RoleWorld.botsOn(w, 3)
		ok(w, "on")
		expect.equal(RoleWorld.lineup(w), "1:mate 2:101 3:mate", "the spectator never joins")
		expect.equal(RoleWorld.spectating(w, FRIEND), true)
	end)

	test("T-118 exit: role set during a freeze / a replay waits for the rally start after it", function()
		-- No rally starts while the world is frozen (BotService step returns) or while every player is in a replay
		-- (ReplayService:HoldServe), so the hand-off is simply the next rally start after either ends.
		local w = RoleWorld.new({ OWNER, FRIEND })
		RoleWorld.botsOn(w, 6)
		RoleWorld.setRole(w, FRIEND, "Spectator") -- inside the freeze
		ok(w, "freeze")
		expect.equal(RoleWorld.spectating(w, FRIEND), false)
		RoleWorld.setRole(w, FRIEND, "Player") -- changed back before any rally start: nothing happens
		RoleWorld.setRole(w, FRIEND, "Spectator")
		RoleWorld.rallyStart(w) -- the first rally start after the freeze / replay
		ok(w, "after")
		expect.equal(RoleWorld.spectating(w, FRIEND), true)
		expect.equal(RoleWorld.lineup(w), "1:mate 2:101 3:mate 4:mate 5:mate 6:mate")
	end)

	test("T-118 exit: a parked spectator respawns parked at the same spot", function()
		local w = RoleWorld.new({ OWNER, FRIEND, THIRD })
		RoleWorld.setRole(w, FRIEND, "Spectator")
		RoleWorld.setRole(w, THIRD, "Spectator")
		local spot = w.parked[THIRD]
		RoleWorld.respawn(w, THIRD)
		ok(w, "respawn")
		expect.equal(w.parked[THIRD], spot, "same spot")
		expect.equal(w.placed[THIRD], 2, "the new character is stood there again")
		RoleWorld.respawn(w, OWNER)
		expect.equal(w.placed[OWNER], nil, "a Player's respawn is untouched")
		expect.truthy(w.parked[FRIEND] ~= w.parked[THIRD], "two spectators, two spots")
	end)

	test("T-118 exit: a spectator leaves the game; its spot frees up", function()
		local w = RoleWorld.new({ OWNER, FRIEND, THIRD })
		RoleWorld.botsOn(w, 6)
		RoleWorld.setRole(w, FRIEND, "Spectator")
		RoleWorld.rallyStart(w)
		local spot = w.parked[FRIEND]
		RoleWorld.leave(w, FRIEND)
		ok(w, "left")
		expect.equal(w.parked[FRIEND], nil)
		RoleWorld.setRole(w, THIRD, "Spectator")
		RoleWorld.rallyStart(w)
		ok(w, "next")
		expect.equal(w.parked[THIRD], spot, "the freed spot is reused")
		expect.equal(w.teamSize, 6, "Bots stays on")
	end)

	test("T-118 exit: the owner leaves; the bots keep playing for whoever is left", function()
		local w = RoleWorld.new({ OWNER, FRIEND })
		RoleWorld.botsOn(w, 6)
		RoleWorld.leave(w, OWNER)
		ok(w, "owner left")
		RoleWorld.rallyStart(w)
		ok(w, "next rally")
		expect.equal(w.teamSize, 6)
		expect.equal(
			RoleWorld.lineup(w),
			"1:mate 2:mate 3:202 4:mate 5:mate 6:mate",
			"a mate fills the owner's slot"
		)
		RoleWorld.leave(w, FRIEND)
		expect.equal(w.teamSize, 0, "the last player out turns Bots off")
	end)

	test("T-118 exit: Bots off and on keeps the roles", function()
		local w = RoleWorld.new({ OWNER, FRIEND })
		RoleWorld.botsOn(w, 3)
		RoleWorld.setRole(w, OWNER, "Spectator") -- holds a slot: not parked yet
		RoleWorld.botsOff(w)
		ok(w, "off")
		expect.equal(RoleWorld.spectating(w, OWNER), true, "no slot any more: parked at once")
		RoleWorld.botsOn(w, 3)
		ok(w, "on again")
		expect.equal(RoleWorld.lineup(w), "1:mate 2:202 3:mate")
		expect.equal(RoleWorld.spectating(w, OWNER), true)
	end)

	test("T-118 exit: every human spectating = bots-vs-bots N v N, Bots stays on", function()
		local w = RoleWorld.new({ OWNER, FRIEND })
		RoleWorld.botsOn(w, 6)
		RoleWorld.setRole(w, OWNER, "Spectator")
		RoleWorld.setRole(w, FRIEND, "Spectator")
		RoleWorld.rallyStart(w)
		ok(w, "all spectating")
		expect.equal(RoleWorld.lineup(w), "1:mate 2:mate 3:mate 4:mate 5:mate 6:mate")
		expect.equal(#w.roster, 0)
		for _ = 1, 5 do
			RoleWorld.rallyStart(w)
			ok(w, "rallies")
		end
		expect.equal(w.teamSize, 6, "never turns itself off")
		-- and the same from a fresh start with everyone spectating
		local w2 = RoleWorld.new({ OWNER })
		RoleWorld.setRole(w2, OWNER, "Spectator")
		RoleWorld.botsOn(w2, 6)
		ok(w2, "fresh")
		expect.equal(RoleWorld.lineup(w2), "1:mate 2:mate 3:mate 4:mate 5:mate 6:mate")
	end)

	test("T-118 exit: switch back to Player unparks now and joins at the next rally start", function()
		local w = RoleWorld.new({ OWNER, FRIEND })
		RoleWorld.botsOn(w, 6)
		RoleWorld.setRole(w, OWNER, "Spectator")
		RoleWorld.rallyStart(w)
		RoleWorld.setRole(w, OWNER, "Player")
		ok(w, "back")
		expect.equal(RoleWorld.spectating(w, OWNER), false, "unparked at once")
		expect.equal(RoleWorld.holdsSlot(w, OWNER), false, "no slot before the rally start")
		RoleWorld.rallyStart(w)
		ok(w, "joined")
		expect.equal(
			RoleWorld.lineup(w),
			"1:mate 2:101 3:202 4:mate 5:mate 6:mate",
			"slot 2 again (R-056 order)"
		)
		-- a new arrival starts as Player and joins the same way
		table.insert(w.people, { id = THIRD, role = "Player" })
		RoleWorld.rallyStart(w)
		ok(w, "arrival")
		expect.equal(RoleWorld.lineup(w), "1:mate 2:101 3:202 4:303 5:mate 6:mate")
	end)

	test("T-118 exit: 1v1 and more humans than slots", function()
		local w = RoleWorld.new({ OWNER, FRIEND })
		RoleWorld.botsOn(w, 1)
		ok(w, "1v1 two humans")
		RoleWorld.setRole(w, OWNER, "Spectator")
		RoleWorld.rallyStart(w)
		ok(w, "1v1 hand-off")
		-- the friend keeps its wrap-around slot 2 (R-056: humans keep their slots); a mate fills the owner's slot 1
		expect.equal(RoleWorld.lineup(w), "1:mate")
		expect.equal(RoleWorld.holdsSlot(w, FRIEND), true)
		RoleWorld.setRole(w, FRIEND, "Spectator")
		RoleWorld.rallyStart(w)
		ok(w, "1v1 all spectating")
		expect.equal(RoleWorld.lineup(w), "1:mate")
	end)

	test("T-118: a random sequence of role / rally / respawn / bots events keeps every invariant", function()
		local state = 118
		local function nextNumber(): number
			state = (state * 1103515245 + 12345) % 2147483648
			return state / 2147483648
		end
		local function nextInteger(lo: number, hi: number): number
			return lo + math.floor(nextNumber() * (hi - lo + 1))
		end
		for trial = 1, 200 do
			local w = RoleWorld.new({ 1, 2, 3 })
			local nextId = 4
			for step = 1, 40 do
				local r = nextInteger(1, 8)
				local ids = {}
				for _, p in w.people do
					table.insert(ids, p.id)
				end
				local pick = if #ids > 0 then ids[nextInteger(1, #ids)] else nil
				if r == 1 and pick then
					RoleWorld.setRole(w, pick, if nextNumber() < 0.5 then "Player" else "Spectator")
				elseif r == 2 then
					RoleWorld.rallyStart(w)
				elseif r == 3 and pick then
					RoleWorld.respawn(w, pick)
				elseif r == 4 then
					RoleWorld.botsOn(w, ({ 1, 3, 6 })[nextInteger(1, 3)])
				elseif r == 5 then
					RoleWorld.botsOff(w)
				elseif r == 6 and pick and nextNumber() < 0.3 then
					RoleWorld.leave(w, pick)
				elseif r == 7 and #w.people < 5 then
					table.insert(w.people, { id = nextId, role = "Player" })
					nextId += 1
				else
					RoleWorld.rallyStart(w)
				end
				local broke = RoleWorld.check(w)
				expect.equal(broke, nil, `trial {trial} step {step}: {broke}`)
			end
			-- after a rally start every slot is filled and nobody playing is parked
			RoleWorld.rallyStart(w)
			for slot = 1, w.teamSize do
				expect.truthy(not RoleWorld.lineup(w):find(`{slot}:%?`), `trial {trial}: slot {slot} empty`)
			end
		end
	end)

	-- 30 / 60 / 144 fps: the rally-start hand-off -----------------------------------------------------------------

	test(
		"T-118: the hand-off lands on the first frame at / after the serve time at 30, 60 and 144 fps",
		function()
			-- BotService step(): remote handlers run before Heartbeat, so a role set at time t is seen by the first frame
			-- with g >= t; the rally starts on the first frame with g >= serveAt. Same lineup at every fps.
			local serveAt = 4
			local lineups: { [number]: { [number]: string } } = {}
			for _, fps in { 30, 60, 144 } do
				lineups[fps] = {}
				for _, tSet in { 0.5, 2.0, 3.9, serveAt + 0.5 } do
					local w = RoleWorld.new({ OWNER, FRIEND })
					RoleWorld.botsOn(w, 6)
					local done, setDone = false, false
					local handoffFrame: number? = nil
					local parkedAt: number? = nil
					for frame = 0, fps * 6 do
						local g = frame / fps
						if not setDone and g >= tSet then
							setDone = true
							RoleWorld.setRole(w, OWNER, "Spectator")
						end
						if not done and g >= serveAt then
							done = true
							handoffFrame = frame
							RoleWorld.rallyStart(w)
						end
						if parkedAt == nil and RoleWorld.spectating(w, OWNER) then
							parkedAt = g
						end
						local broke = RoleWorld.check(w)
						expect.equal(broke, nil, `{fps} fps frame {frame}: {broke}`)
					end
					expect.equal(handoffFrame, math.ceil(serveAt * fps - 1e-9), `{fps} fps: hand-off frame`)
					if tSet < serveAt then
						expect.near(
							parkedAt :: number,
							(handoffFrame :: number) / fps,
							1e-9,
							`{fps} fps: parked at the hand-off`
						)
						expect.equal(RoleWorld.lineup(w), "1:mate 2:mate 3:202 4:mate 5:mate 6:mate")
					else
						-- set after this rally started: plays the rally out, still holds its slot (the next hand-off parks it)
						expect.equal(parkedAt, nil, `{fps} fps: not parked before the next rally start`)
						expect.equal(RoleWorld.lineup(w), "1:mate 2:101 3:202 4:mate 5:mate 6:mate")
					end
					lineups[fps][tSet] = RoleWorld.lineup(w)
				end
			end
			for tSet, l in lineups[60] do
				expect.equal(lineups[30][tSet], l, `30 vs 60 fps at t {tSet}`)
				expect.equal(lineups[144][tSet], l, `144 vs 60 fps at t {tSet}`)
			end
		end
	)

	test(
		"T-118: a role set in the rally-start frame counts for that hand-off (handlers run before Heartbeat)",
		function()
			for _, fps in { 30, 60, 144 } do
				local w = RoleWorld.new({ OWNER, FRIEND })
				RoleWorld.botsOn(w, 6)
				RoleWorld.setRole(w, FRIEND, "Spectator") -- the frame's remote handler
				RoleWorld.rallyStart(w) -- the same frame's step()
				expect.equal(RoleWorld.spectating(w, FRIEND), true, `{fps} fps`)
			end
		end
	)

	-- Source rows: the services ask RoleService ------------------------------------------------------------------

	test("T-118 source: every touch / action / serve / technique handler refuses a spectator", function()
		local rows: { { string } } = {
			{ "src/server/Services/TouchService.luau", "onTouchRequest", "TouchRequest" },
			{ "src/server/Services/PlayerStateService.luau", "onActionState", "ActionState" },
			{ "src/server/Services/ServeService.luau", "onToss", "ServeToss" },
			{ "src/server/Services/TechniqueService.luau", "onRequest", "TechniqueRequest" },
			{ "src/server/Services/TechniqueService.luau", "onPick", "StillpointPick" },
		}
		for _, r in rows do
			local body = functionBody(source(r[1]), r[2])
			expect.truthy(body:find(`RoleService:Refuse(`, 1, true), `{r[1]} {r[2]} calls RoleService:Refuse`)
			expect.truthy(body:find(`"{r[3]}"`, 1, true), `{r[2]} names its remote {r[3]} in the log`)
		end
		local touch = functionBody(source("src/server/Services/TouchService.luau"), "onTouchRequest")
		expect.truthy(
			touch:find('reject(player, request, "spectator")', 1, true),
			"the touch answer says spectator"
		)
	end)

	test(
		"T-118 source: OwnerCommand is owner-gated before anything else; the key-4 join path is gone",
		function()
			local role = source("src/server/Services/RoleService.luau")
			local body = functionBody(role, "onCommand")
			local gate = body:find("OwnerService:IsOwner(player)", 1, true)
			local parse = body:find("RoleRules.parseCommand", 1, true)
			local set = body:find("RoleService:SetRole", 1, true)
			expect.truthy(gate and parse and set, "gate, parse and set all present")
			expect.truthy(
				(gate :: number) < (parse :: number) and (parse :: number) < (set :: number),
				"gate first"
			)
			expect.truthy(body:find('OwnerService:Reject(player, "OwnerCommand")', 1, true), "owner_only log")
			expect.truthy(role:find("Net.OwnerCommand().OnServerEvent", 1, true), "the handler is connected")
			local bots = source("src/server/Services/BotService.luau")
			expect.equal(bots:find("joinHuman", 1, true), nil, "R-056 key 4 join removed")
			expect.truthy(bots:find("RoleRules.handoff", 1, true), "the rally start hands off by role")
			expect.truthy(
				functionBody(bots, "startRally"):find("handoffRoles()", 1, true),
				"startRally calls it"
			)
			local practice = functionBody(source("src/server/Services/PracticeService.luau"), "aimTarget")
			expect.truthy(practice:find("RoleRules.machineTarget", 1, true), "the machine picks by role")
		end
	)
end
