--!strict
-- A-136 (Q-091 / R-176): `--!native` on the server bot hot path only. Roblox compiles a script to native code only when it
-- opts in, and the server's native-code memory budget is per place, so the directive goes on exactly the NATIVE list below
-- (not a blanket src/). Native code runs on the server (on clients only on Android); behaviour is identical to the
-- interpreter (A-136 evidence: interpreter vs native --same IDENTICAL over 32 sets).
--
-- A file's directive block = its leading comment / blank lines, up to the first line of code (Luau reads hot comments only
-- before the first token). The rows check that block, not line 1, so a header comment or a reformat can't break them.
local fs = require("@lune/fs")
local expect = require("./expect")

local NATIVE: { string } = {
	"src/shared/BotBrain.luau",
	"src/shared/BotTeam.luau",
	"src/shared/BotDriver.luau",
	"src/shared/TouchMath.luau",
	"src/shared/BallSim.luau",
	"src/shared/Trajectory.luau",
}

-- The `--!name` directives in the source's leading block (a block comment `--[[ ]]` there ends the scan: none of ours has one).
local function directives(src: string): { [string]: boolean }
	local out = {}
	for line in string.gmatch(src .. "\n", "([^\n]*)\n") do
		local trimmed = string.match(line, "^%s*(.-)%s*$") or ""
		if trimmed == "" then
			continue
		end
		local name = string.match(trimmed, "^%-%-!(%w+)$")
		if name then
			out[name] = true
		elseif string.sub(trimmed, 1, 2) == "--" and string.sub(trimmed, 1, 4) ~= "--[[" then
			continue
		else
			break
		end
	end
	return out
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

-- Every file under src/ whose directive block carries --!native, sorted.
local function nativeFiles(files: { string }): { string }
	local out = {}
	for _, path in files do
		if directives(fs.readFile(path)).native then
			table.insert(out, path)
		end
	end
	table.sort(out)
	return out
end

return function(test)
	test("A-136: the directive-block reader finds --!native where Luau reads it, and nowhere else", function()
		local rows: { { any } } = {
			{ "--!strict\n--!native\nlocal x = 1\n", true, "line 2 after --!strict" },
			{ "--!native\n--!strict\nlocal x = 1\n", true, "line 1 (order doesn't matter)" },
			{
				"--!strict\n-- header comment\n\n--!native\nlocal x = 1\n",
				true,
				"after a header comment and a blank line",
			},
			{ "  --!native  \r\nreturn {}\n", true, "spaces / CRLF around it" },
			{
				"--!strict\nlocal x = 1\n--!native\n",
				false,
				"after the first line of code (Luau ignores it)",
			},
			{ "--!strict\nlocal native = 1 --!native\n", false, "a trailing comment on a code line" },
			{ "--!strict\n-- --!native in prose\nreturn {}\n", false, "inside a prose comment" },
			{ "--!strict\n--!nativex\nreturn {}\n", false, "another directive name" },
			{ "--!strict\nreturn {}\n", false, "absent" },
		}
		for _, row in rows do
			expect.equal(directives(row[1]).native == true, row[2], row[3])
		end
		expect.truthy(directives("--!strict\n--!native\n").strict, "--!strict is read from the same block")
	end)

	test("A-136: exactly the NATIVE list carries --!native in src/ (server bot hot path only)", function()
		local expected = table.clone(NATIVE)
		table.sort(expected)
		for _, path in expected do
			expect.truthy(fs.isFile(path), `{path} is on the NATIVE list but doesn't exist`)
			expect.truthy(directives(fs.readFile(path)).strict, `{path} keeps --!strict`)
		end
		local found = nativeFiles(luauFiles("src"))
		expect.equal(table.concat(found, ", "), table.concat(expected, ", "), "the --!native files")
	end)

	test(
		"A-136 mutation: dropping the directive from a listed file, or adding it elsewhere, changes the list",
		function()
			local files = luauFiles("src")
			local base = table.concat(nativeFiles(files), ", ")
			-- Same scan over in-memory sources: one listed file without it, one unlisted file with it.
			local function scan(edit: (path: string, src: string) -> string): string
				local out = {}
				for _, path in files do
					if directives(edit(path, fs.readFile(path))).native then
						table.insert(out, path)
					end
				end
				table.sort(out)
				return table.concat(out, ", ")
			end
			local dropped = scan(function(path, src)
				if path == "src/shared/BotBrain.luau" then
					return (string.gsub(src, "%-%-!native[^\n]*\n", "", 1))
				end
				return src
			end)
			expect.truthy(dropped ~= base, "removing BotBrain's --!native is seen")
			local added = scan(function(path, src)
				if path == "src/shared/Config.luau" then
					return "--!native\n" .. src
				end
				return src
			end)
			expect.truthy(added ~= base, "a --!native on Config is seen")
		end
	)
end
