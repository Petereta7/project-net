--!strict
-- T-118 part C lint (like ClockLint), over src/** with comments stripped:
--   server: every OnServerEvent handler of an owner remote (OWNER_REMOTES) has `if not OwnerService:IsOwner(` in its
--           body. The handler is the inline function( ... end) or the named local function in the same file.
--   client: every UserInputService.InputBegan handler and every ContextActionService bind under src/client asks the
--           input gate: InputGate.passes( or ChatFocus.typing( in the handler body (CAS: in the file).
-- PENDING_PART_A lists the client files T-118 part A still has to gate (its item 3). A listed file that already passes
-- fails the row too, so the list only shrinks. Mutation rows: drop the gate in one handler of each kind -> flagged.
local fs = require("@lune/fs")
local expect = require("./expect")

local OWNER_REMOTES = {
	"PracticeCommand",
	"PracticeDummies",
	"TuneRequest",
	"HeatMap",
	"ReplayList",
	"ReplayFetch",
	"OwnerCommand",
}

-- Client files part A gates in its item 3 (each has its own key listener). Remove the entry when the file is gated.
local PENDING_PART_A: { [string]: boolean } = {
	["client/Controllers/StillpointController.luau"] = true,
}

-- CAS binds that fire no game action (file -> reason).
local CAS_EXEMPT: { [string]: string } = {
	["client/Controllers/InputController.luau"] = "the controls sink: swallows the default movement keys while controls are blocked, fires nothing",
}

local function stripComments(src: string): string
	src = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
	src = string.gsub(src, "%-%-[^\n]*", "")
	src = string.gsub(src, '"[^"\n]*"', '""')
	src = string.gsub(src, "'[^'\n]*'", "''")
	return (string.gsub(src, "`[^`\n]*`", "``"))
end

local function luauFiles(dir: string, out: { string }?): { string }
	local list = out or {}
	for _, entry in fs.readDir(dir) do
		local path = dir .. "/" .. entry
		if fs.isDir(path) then
			luauFiles(path, list)
		elseif string.sub(entry, -5) == ".luau" then
			table.insert(list, path)
		end
	end
	table.sort(list)
	return list
end

local function lines(src: string): { string }
	local out = {}
	for line in string.gmatch(src .. "\n", "([^\n]*)\n") do
		table.insert(out, line)
	end
	return out
end

local function indentOf(line: string): string
	return string.match(line, "^(%s*)") :: string
end

-- From line i, the lines up to the first later line `<same indent><closer>` (inclusive); a one-liner is the line itself.
local function blockFrom(ls: { string }, i: number, closer: string): string
	if string.find(ls[i], "function%(") and string.find(ls[i], "end%)%s*$") then
		return ls[i]
	end
	local close = "^" .. indentOf(ls[i]) .. closer
	local parts = { ls[i] }
	for j = i + 1, #ls do
		table.insert(parts, ls[j])
		if string.find(ls[j], close) then
			break
		end
	end
	return table.concat(parts, "\n")
end

-- The handler body for a `:Connect(...)` on line i: the inline function, or the named local function in this file.
local function handlerBody(ls: { string }, i: number): string?
	local line = ls[i]
	if string.find(line, ":Connect%(%s*function%(") then
		return blockFrom(ls, i, "end%)")
	end
	local name = string.match(line, ":Connect%(%s*([%w_]+)%s*%)")
	if not name then
		return nil
	end
	for k, l in ls do
		if string.find(l, "^%s*local%s+function%s+" .. name .. "%(") then
			return blockFrom(ls, k, "end%s*$")
		end
	end
	return nil
end

type Hit = { remote: string, line: number, gated: boolean }

local SERVER_GATE = "if not OwnerService:IsOwner%("

-- The body has the gate, or (an R-091 wrapper `function(player, payload) onX(player, payload) end`) a local function it
-- calls with `player` first does.
local function gatedBody(ls: { string }, body: string): boolean
	if string.find(body, SERVER_GATE) then
		return true
	end
	for name in string.gmatch(body, "([%w_]+)%(player[,%)]") do
		for k, l in ls do
			if string.find(l, "^%s*local%s+function%s+" .. name .. "%(") then
				if string.find(blockFrom(ls, k, "end%s*$"), SERVER_GATE) then
					return true
				end
			end
		end
	end
	return false
end

-- Server: every OnServerEvent:Connect on an owner remote in this (comment-stripped) source.
local function serverHandlers(src: string): { Hit }
	local ls = lines(src)
	local vars: { [string]: string } = {}
	for _, l in ls do
		local v, remote = string.match(l, "([%w_]+)%s*=%s*Net%.([%w_]+)%(%)%s*$")
		if v and remote then
			vars[v] = remote
		end
	end
	local hits: { Hit } = {}
	for i, l in ls do
		if string.find(l, "%.OnServerEvent:Connect%(") then
			local remote = string.match(l, "Net%.([%w_]+)%(%)%.OnServerEvent")
			if not remote then
				local v = string.match(l, "([%w_]+)%.OnServerEvent")
				remote = if v then vars[v] else nil
			end
			if remote and table.find(OWNER_REMOTES, remote) then
				local body = handlerBody(ls, i)
				local gated = body ~= nil and gatedBody(ls, body)
				table.insert(hits, { remote = remote, line = i, gated = gated })
			end
		end
	end
	return hits
end

-- R-159: InputGate.dropReason is the same gate with a reason (passes = dropReason == nil)
local GATE_CALLS = { "InputGate%.passes%(", "InputGate%.dropReason%(", "ChatFocus%.typing%(" }

local function hasGate(text: string): boolean
	for _, p in GATE_CALLS do
		if string.find(text, p) then
			return true
		end
	end
	return false
end

-- The body asks the gate, or a local function it hands `input` to does (ReplayController: the handler -> onKey).
local function clientGated(ls: { string }, body: string): boolean
	if hasGate(body) then
		return true
	end
	for name in string.gmatch(body, "([%w_]+)%(input[,%)]") do
		for k, l in ls do
			if
				string.find(l, "^%s*local%s+function%s+" .. name .. "%(")
				and hasGate(blockFrom(ls, k, "end%s*$"))
			then
				return true
			end
		end
	end
	return false
end

-- Client: every UserInputService.InputBegan handler and every CAS bind; gated = the body (CAS: the file) asks the gate.
local function clientListeners(rel: string, src: string): { Hit }
	local ls = lines(src)
	local hits: { Hit } = {}
	for i, l in ls do
		if string.find(l, "UserInputService%.InputBegan:Connect%(") then
			local body = handlerBody(ls, i)
			table.insert(
				hits,
				{ remote = "InputBegan", line = i, gated = body ~= nil and clientGated(ls, body) }
			)
		elseif string.find(l, "ContextActionService:BindAction") then
			table.insert(hits, { remote = "CAS", line = i, gated = CAS_EXEMPT[rel] ~= nil or hasGate(src) })
		end
	end
	return hits
end

local function read(rel: string): string
	return stripComments(fs.readFile("src/" .. rel))
end

-- Each mutated file's first `if not OwnerService:IsOwner(player) then` is the one in that remote's handler (ReplayService:
-- ReplayList's comes before ReplayFetch's; TuneService's canEdit fold is not an `if not` line).
local function dropServerGate(src: string): string
	local cut, n = string.gsub(src, "if not OwnerService:IsOwner%(player%) then", "if false then", 1)
	assert(n == 1, "gate found")
	return cut
end

-- T-126: live tuning access. Problems in one (comment-stripped) src file `rel` (path under src/):
--   * a Tune.set / Tune.reset / Tune.resetAll call outside src/server (a client only applySnapshots what the server sends);
--   * a place-creator path (PlaceOwner / isCreator / CreatorId): the owner is Config.Owner.UserId only;
--   * a Tune.canEdit call whose owner bit doesn't come from the owner rule (server: OwnerService:IsOwner, client:
--     OwnerMenuModel.isOwner over Workspace NetOwnerUserId).
local function tuneAccessProblems(rel: string, src: string): { string }
	local out = {}
	if rel == "shared/Tune.luau" then
		return out
	end
	local server = string.sub(rel, 1, 7) == "server/"
	for i, l in lines(src) do
		if
			not server
			and (
				string.find(l, "Tune%.set%(")
				or string.find(l, "Tune%.reset%(")
				or string.find(l, "Tune%.resetAll%(")
			)
		then
			table.insert(out, `{rel}:{i} sets a Tune value outside the server`)
		end
		if string.find(l, "PlaceOwner") or string.find(l, "isCreator") or string.find(l, "CreatorId") then
			table.insert(out, `{rel}:{i} place-creator access path`)
		end
	end
	if string.find(src, "Tune%.canEdit%(") then
		local ownerRule = if server then "OwnerService:IsOwner%(" else "OwnerMenuModel%.isOwner%("
		if not string.find(src, ownerRule) then
			table.insert(out, `{rel} calls Tune.canEdit without the owner rule`)
		end
	end
	return out
end

return function(test)
	test("T-118 lint: every server handler of an owner remote calls OwnerService:IsOwner", function()
		local found: { [string]: number } = {}
		local bad = {}
		for _, path in luauFiles("src/server") do
			local rel = string.sub(path, 5)
			for _, h in serverHandlers(stripComments(fs.readFile(path))) do
				found[h.remote] = (found[h.remote] or 0) + 1
				if not h.gated then
					table.insert(bad, `{rel}:{h.line} {h.remote}`)
				end
			end
		end
		expect.equal(table.concat(bad, ", "), "", "owner remote handlers without the IsOwner gate")
		-- every owner remote in NetNames must be found (a renamed pattern must not pass silently); OwnerCommand once B
		-- adds it
		local names = fs.readFile("src/shared/NetNames.luau")
		for _, remote in OWNER_REMOTES do
			if string.find(names, '"' .. remote .. '"', 1, true) then
				expect.truthy((found[remote] or 0) >= 1, `no server handler found for {remote}`)
			end
		end
	end)

	test(
		"T-118 lint: every client InputBegan / CAS bind asks InputGate / ChatFocus (part A's pending list shrinks)",
		function()
			local bad = {}
			for _, path in luauFiles("src/client") do
				local rel = string.sub(path, 5)
				local ungated = 0
				for _, h in clientListeners(rel, stripComments(fs.readFile(path))) do
					if not h.gated then
						ungated += 1
						if not PENDING_PART_A[rel] then
							table.insert(bad, `{rel}:{h.line} {h.remote}`)
						end
					end
				end
				if PENDING_PART_A[rel] and ungated == 0 then
					table.insert(bad, `{rel} is gated now: remove it from PENDING_PART_A`)
				end
			end
			expect.equal(table.concat(bad, ", "), "", "client key listeners without the input gate")
		end
	)

	test(
		"T-118 lint mutation: drop the IsOwner gate in a named and an inline server handler -> flagged",
		function()
			for _, row in
				{
					{ "server/Services/BotService.luau", "PracticeDummies" },
					{ "server/Services/ReplayService.luau", "ReplayList" },
					{ "server/Services/TuneService.luau", "TuneRequest" },
					{ "server/Services/RoleService.luau", "OwnerCommand" }, -- R-091 wrapper -> onCommand
				}
			do
				local src = read(row[1])
				local real = serverHandlers(src)
				local n = 0
				for _, h in real do
					if h.remote == row[2] then
						expect.equal(h.gated, true, `{row[2]} gated in the real source`)
						n += 1
					end
				end
				expect.equal(n, 1, `{row[2]}: one handler`)
				local flagged = false
				for _, h in serverHandlers(dropServerGate(src)) do
					if h.remote == row[2] and not h.gated then
						flagged = true
					end
				end
				expect.equal(flagged, true, `{row[2]}: a dropped gate is flagged`)
			end
			local fresh = serverHandlers(
				"Net.TuneRequest().OnServerEvent:Connect(function(player, p)\n\tapply(p)\nend)\n"
			)
			expect.equal(#fresh, 1, "new handler found")
			expect.equal(fresh[1].gated, false, "new ungated inline handler flagged")
		end
	)

	test("T-118 lint mutation: drop the input gate in a client listener -> flagged", function()
		local rel = "client/Controllers/InputController.luau"
		local src = read(rel)
		local began = 0
		for _, h in clientListeners(rel, src) do
			if h.remote == "InputBegan" then
				expect.equal(h.gated, true, "InputController InputBegan gated")
				began += 1
			end
		end
		expect.equal(began, 1, "InputController has one InputBegan")
		-- R-135: InputBegan has two press gates (lock / typing before the key capture, pointer / Esc menu after it): drop both.
		-- R-159: the second one is InputGate.dropReason (it names the gate for the "press dropped" line).
		local cut, cuts = string.gsub(
			src,
			'if not InputGate%.passes%(inputLocked, "", true, gameProcessed, typing[^)]*%) then',
			"if false then",
			1
		)
		expect.equal(cuts, 1, "the lock / typing gate cut")
		local cuts2
		cut, cuts2 = string.gsub(cut, "local reason = InputGate%.dropReason%(", "local reason = nil and (", 1)
		expect.equal(cuts2, 1, "the pointer / Esc-menu gate cut")
		cut = string.gsub(cut, "local typing = ChatFocus%.typing%(%)", "local typing = false", 1)
		expect.truthy(cut ~= src, "mutation applied")
		local flagged = false
		for _, h in clientListeners(rel, cut) do
			if h.remote == "InputBegan" and not h.gated then
				flagged = true
			end
		end
		expect.equal(flagged, true, "a dropped InputGate is flagged")
		local cas = clientListeners("client/X.luau", 'ContextActionService:BindAction("", f, false, k)\n')
		expect.equal(cas[1].gated, false, "ungated CAS bind flagged")
		local named = clientListeners(
			"client/X.luau",
			"local function onKey(i)\n\tif not InputGate.passes(a, b, true, c, ChatFocus.typing()) then\n\t\treturn\n\tend\nend\nUserInputService.InputBegan:Connect(onKey)\n"
		)
		expect.equal(named[1].gated, true, "named handler followed")
		local bare = clientListeners(
			"client/X.luau",
			"UserInputService.InputBegan:Connect(function(i)\n\tgo(i)\nend)\n"
		)
		expect.equal(bare[1].gated, false, "ungated inline InputBegan flagged")
	end)

	test(
		"T-126 lint: only the server sets Tune values; no place-creator path; every canEdit uses the owner rule",
		function()
			local bad = {}
			local canEditFiles = 0
			for _, path in luauFiles("src") do
				local rel = string.sub(path, 5)
				local src = stripComments(fs.readFile(path))
				if rel ~= "shared/Tune.luau" and string.find(src, "Tune%.canEdit%(") then
					canEditFiles += 1
				end
				for _, p in tuneAccessProblems(rel, src) do
					table.insert(bad, p)
				end
			end
			expect.equal(table.concat(bad, ", "), "", "live tuning access problems")
			expect.equal(
				canEditFiles,
				4,
				"TuneService + TuneMenuController + HitboxEditorController + BallPhysicsController (T-135) ask Tune.canEdit"
			)
		end
	)

	test(
		"T-126 lint mutation: a client Tune.set, a creator path, a canEdit without the owner rule -> flagged",
		function()
			local rel = "client/Controllers/TuneMenuController.luau"
			local src = read(rel)
			expect.equal(#tuneAccessProblems(rel, src), 0, "real file clean")
			expect.equal(
				#tuneAccessProblems(rel, src .. "\nTune.set(path, 1)\n"),
				1,
				"client Tune.set flagged"
			)
			expect.equal(
				#tuneAccessProblems(rel, src .. "\nlocal c = PlaceOwner.isCreator(p)\n"),
				1,
				"creator path flagged"
			)
			local noOwner, n = string.gsub(src, "OwnerMenuModel%.isOwner%(", "always(")
			expect.truthy(n >= 1, "mutation applied")
			expect.equal(#tuneAccessProblems(rel, noOwner), 1, "canEdit without the owner rule flagged")
			local server = "server/Services/TuneService.luau"
			local ssrc = read(server)
			expect.equal(#tuneAccessProblems(server, ssrc), 0, "server may set values")
			local cut = string.gsub(ssrc, "OwnerService:IsOwner%(", "IsAnyone(")
			expect.truthy(#tuneAccessProblems(server, cut) >= 1, "server canEdit without IsOwner flagged")
		end
	)
end
