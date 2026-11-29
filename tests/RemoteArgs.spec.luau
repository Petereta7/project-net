--!strict
-- R-091 (class C remote arguments): `OnServerEvent` passes the player and **every** argument the client sent. A handler
-- with a parameter after the payload (ServeService's `waitStart`, the ground re-check time) can be filled by a client
-- with `FireServer(payload, x)`. Lint over every src/**/*.luau (comments and strings stripped): each
-- `OnServerEvent:Connect(...)` handler, named or inline, takes at most (player, payload) and no `...`.
-- ServeService needs the Roblox engine, so it can't be loaded here; the remote path is this lint, and the rows below
-- feed the checker the pre-fix ServeService shape (the mutation) and the fixed one.
local fs = require("@lune/fs")
local expect = require("./expect")

local MAX_PARAMS = 2 -- player, payload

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
	return list
end

-- The top-level comma-separated items of a parameter list (types may hold commas inside {} / () / <>).
local function params(list: string): { string }
	local out, depth, cur = {}, 0, ""
	for i = 1, #list do
		local c = string.sub(list, i, i)
		if c == "(" or c == "{" or c == "<" then
			depth += 1
		elseif c == ")" or c == "}" or c == ">" then
			depth -= 1
		end
		if c == "," and depth == 0 then
			table.insert(out, cur)
			cur = ""
		else
			cur ..= c
		end
	end
	if string.match(cur, "%S") then
		table.insert(out, cur)
	end
	return out
end

-- The text between the "(" at `open` and its matching ")".
local function balanced(src: string, open: number): string?
	local depth = 0
	for i = open, #src do
		local c = string.sub(src, i, i)
		if c == "(" then
			depth += 1
		elseif c == ")" then
			depth -= 1
			if depth == 0 then
				return string.sub(src, open + 1, i - 1)
			end
		end
	end
	return nil
end

local function tooMany(list: string): string?
	local ps = params(list)
	for _, p in ps do
		if string.match(p, "^%s*%.%.%.") then
			return "takes ..."
		end
	end
	if #ps > MAX_PARAMS then
		return `takes {#ps} parameters ({list})`
	end
	return nil
end

-- Every problem in one file's (comment-stripped) source: "handler: reason".
local function check(src: string): ({ string }, number)
	local problems, handlers = {}, 0
	local pos = 1
	while true do
		local s, e = string.find(src, "OnServerEvent:Connect%(%s*", pos)
		if not s then
			break
		end
		handlers += 1
		pos = e + 1
		local name = string.match(src, "^([%a_][%w_]*)%s*%)", e + 1)
		if name == "function" then
			name = nil
		end
		if name then
			local fs_, fe = string.find(src, "function%s+" .. name .. "%s*%(")
			if not fs_ then
				-- `local onX = function(...)` or a field: find the assignment's parameter list
				fs_, fe = string.find(src, name .. "%s*=%s*function%s*%(")
			end
			local list = if fe then balanced(src, fe) else nil
			if not list then
				table.insert(problems, `{name}: handler definition not found`)
			else
				local why = tooMany(list)
				if why then
					table.insert(problems, `{name}: {why}`)
				end
			end
		else
			local fopen = string.match(src, "^function%s*()%(", e + 1)
			if not fopen then
				table.insert(problems, `handler at {e}: neither a named function nor an inline function`)
			else
				local list = balanced(src, fopen :: number)
				local why = if list then tooMany(list) else "unbalanced parameter list"
				if why then
					table.insert(problems, `inline handler at {e}: {why}`)
				end
			end
		end
	end
	return problems, handlers
end

-- The pre-fix ServeService shape (R-091) and the fixed one.
local PRE_FIX = [[
local function onToss(player: Actor, payload: unknown, waitStart: number?)
end
function ServeService:Start()
	Net.ServeToss().OnServerEvent:Connect(onToss)
end
]]
local FIXED = [[
local function onToss(player: Actor, payload: unknown, waitStart: number?)
end
function ServeService:Start()
	Net.ServeToss().OnServerEvent:Connect(function(player: Player, payload: unknown)
		onToss(player, payload)
	end)
end
]]

return function(test)
	test("R-091 mutation: the pre-fix ServeToss hookup (named handler with waitStart) is flagged", function()
		local problems, n = check(PRE_FIX)
		expect.equal(n, 1)
		expect.equal(#problems, 1)
		expect.truthy(string.find(problems[1], "onToss: takes 3 parameters", 1, true), problems[1])
	end)

	test("R-091: the 2-argument wrapper passes; varargs / 3-parameter inline handlers are flagged", function()
		local problems, n = check(FIXED)
		expect.equal(n, 1)
		expect.equal(#problems, 0, table.concat(problems, "; "))
		local va = check("x.OnServerEvent:Connect(function(player, ...)\nend)")
		expect.equal(#va, 1)
		expect.truthy(string.find(va[1], "takes ...", 1, true), va[1])
		local three =
			check("x.OnServerEvent:Connect(function(p: Player, a: { b: number, c: number }, z)\nend)")
		expect.equal(#three, 1, "a comma inside a table type is not a parameter")
		local two = check("x.OnServerEvent:Connect(function(p: Player, a: { b: number, c: number })\nend)")
		expect.equal(#two, 0, table.concat(two, "; "))
		local missing = check("x.OnServerEvent:Connect(nowhere)")
		expect.equal(#missing, 1)
	end)

	test("R-091 lint: every OnServerEvent handler in src takes at most (player, payload)", function()
		local problems, total = {}, 0
		for _, path in luauFiles("src") do
			local found, n = check(stripComments(fs.readFile(path)))
			total += n
			for _, p in found do
				table.insert(problems, `{path}: {p}`)
			end
		end
		expect.truthy(total >= 14, `found only {total} OnServerEvent handlers (the scan broke?)`)
		expect.equal(#problems, 0, table.concat(problems, "\n"))
	end)
end
