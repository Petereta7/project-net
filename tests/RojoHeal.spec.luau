--!strict
-- T-145: Rojo self-heal (tests/RojoHeal): the sync stamp (make / parse / source / compare) and the watchdog's port +
-- lock decisions over fake `netstat -ano` / `tasklist` output; plus source rows that the stamp file stays git-ignored
-- and the watchdog never stops or restarts a Rojo.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local RojoHeal = require("./RojoHeal")
local expect = require("./expect")

local SHA = "9fe73e6a1b2c3d4e5f60718293a4b5c6d7e8f901"
local UTC = "20261201T221500Z"

local NETSTAT = table.concat({
	"",
	"Active Connections",
	"",
	"  Proto  Local Address          Foreign Address        State           PID",
	"  TCP    0.0.0.0:135            0.0.0.0:0              LISTENING       1204",
	"  TCP    127.0.0.1:348720       0.0.0.0:0              LISTENING       999",
	"  TCP    127.0.0.1:51006        127.0.0.1:34872        TIME_WAIT       0",
	"  TCP    127.0.0.1:51007        127.0.0.1:34872        ESTABLISHED     4242",
	"  TCP    127.0.0.1:34872        127.0.0.1:51009        TIME_WAIT       0", -- left behind by a Rojo that just died
	"  UDP    0.0.0.0:34872          *:*                                    77",
}, "\r\n")
local LISTEN = NETSTAT
	.. "\r\n  TCP    127.0.0.1:34872        0.0.0.0:0              LISTENING       35304\r\n"

return function(test)
	test("stamp: make / parse round-trip; bad shapes rejected", function()
		local s = RojoHeal.makeStamp(SHA, UTC)
		expect.equal(s, `{SHA}-{UTC}`)
		local p = RojoHeal.parseStamp(s)
		assert(p)
		expect.equal(p.sha, SHA)
		expect.equal(p.utc, UTC)
		expect.equal(
			RojoHeal.parseStamp(`9FE73E6-{UTC}`) and RojoHeal.parseStamp(`9FE73E6-{UTC}`).sha,
			"9fe73e6",
			"upper hex"
		)
		expect.equal(RojoHeal.parseStamp(`9fe73e-{UTC}`), nil, "6-char sha")
		expect.equal(RojoHeal.parseStamp(`{SHA}a-{UTC}`), nil, "41-char sha")
		expect.equal(RojoHeal.parseStamp(`xyz1234-{UTC}`), nil, "not hex")
		expect.equal(RojoHeal.parseStamp(`{SHA}-2026-12-01`), nil, "wrong time shape")
		expect.equal(RojoHeal.parseStamp(`{SHA}-{UTC} `), nil, "trailing space")
		expect.equal(RojoHeal.parseStamp(""), nil, "empty")
		expect.equal(pcall(RojoHeal.makeStamp, "nothex!", UTC), false, "makeStamp refuses a bad sha")
	end)

	test("stampSource / stampFromSource: round-trip, one return line, junk = nil", function()
		local s = RojoHeal.makeStamp(SHA, UTC)
		local src = RojoHeal.stampSource(s)
		expect.equal(RojoHeal.stampFromSource(src), s)
		expect.equal(select(2, string.gsub(src, "\n", "")), 2, "comment + return, LF endings")
		expect.equal(
			RojoHeal.stampFromSource(string.gsub(src, "\n", "\r\n")),
			s,
			"CRLF (Studio / git autocrlf)"
		)
		expect.equal(RojoHeal.stampFromSource(nil), nil)
		expect.equal(RojoHeal.stampFromSource('return "hello"'), nil, "not a stamp")
		expect.equal(RojoHeal.stampFromSource("return {}"), nil)
	end)

	test("compare: synced only on the same stamp; stale / missing / no_file", function()
		local a = RojoHeal.stampSource(RojoHeal.makeStamp(SHA, UTC))
		local b = RojoHeal.stampSource(RojoHeal.makeStamp(SHA, "20261201T221501Z"))
		local c = RojoHeal.stampSource(RojoHeal.makeStamp("1234567", UTC))
		expect.equal(RojoHeal.compare(a, a), "synced")
		expect.equal(RojoHeal.compare(a, b), "stale", "same sha, a later stamp run")
		expect.equal(RojoHeal.compare(a, c), "stale", "other sha, same time")
		expect.equal(RojoHeal.compare(a, nil), "missing", "Studio has no SyncStamp module")
		expect.equal(RojoHeal.compare(a, "return nil"), "missing", "garbage in Studio")
		expect.equal(RojoHeal.compare(nil, a), "no_file", "sync_stamp not run yet")
	end)

	test("listenerPid: only a TCP LISTENING row on exactly the port", function()
		expect.equal(
			RojoHeal.listenerPid(NETSTAT, RojoHeal.PORT),
			nil,
			"TIME_WAIT / ESTABLISHED / UDP / 348720 don't count"
		)
		expect.equal(RojoHeal.listenerPid(LISTEN, RojoHeal.PORT), 35304)
		expect.equal(RojoHeal.listenerPid(LISTEN, 135), 1204)
		expect.equal(
			RojoHeal.listenerPid("  TCP    [::]:34872    [::]:0    LISTENING    88", 34872),
			88,
			"IPv6"
		)
		expect.equal(RojoHeal.listenerPid("", 34872), nil)
	end)

	test("lockPid / keepaliveAlive: lock text and tasklist CSV", function()
		expect.equal(RojoHeal.lockPid("4120\r\n"), 4120)
		expect.equal(RojoHeal.lockPid(nil), nil)
		expect.equal(RojoHeal.lockPid(""), nil)
		expect.equal(RojoHeal.lockPid("41 20"), nil)
		local ps = '"powershell.exe","4120","Console","1","98,204 K"\r\n'
		expect.equal(RojoHeal.keepaliveAlive(ps, 4120), true)
		expect.equal(RojoHeal.keepaliveAlive('"pwsh.exe","4120","Console","1","1 K"', 4120), true)
		expect.equal(RojoHeal.keepaliveAlive(ps, 4121), false, "other pid")
		expect.equal(
			RojoHeal.keepaliveAlive('"notepad.exe","4120","Console","1","1 K"', 4120),
			false,
			"pid reused by another program"
		)
		expect.equal(
			RojoHeal.keepaliveAlive("INFO: No tasks are running which match the specified criteria.", 4120),
			false
		)
	end)

	test("decide: a listener is kept; no listener -> wait for a live keepalive, else start", function()
		expect.equal(RojoHeal.decide(35304, false), "ok")
		expect.equal(RojoHeal.decide(35304, true), "ok")
		expect.equal(RojoHeal.decide(nil, true), "wait")
		expect.equal(RojoHeal.decide(nil, false), "start")
		-- end to end over the fake tables
		local ps = '"powershell.exe","4120","Console","1","98,204 K"'
		local function run(netstat: string, lock: string?, tasklist: string): string
			local pid = RojoHeal.lockPid(lock)
			local live = pid ~= nil and RojoHeal.keepaliveAlive(tasklist, pid)
			return RojoHeal.decide(RojoHeal.listenerPid(netstat, RojoHeal.PORT), live)
		end
		expect.equal(run(LISTEN, nil, ""), "ok")
		expect.equal(run(NETSTAT, "4120", ps), "wait")
		expect.equal(run(NETSTAT, "4120", ""), "start", "stale lock")
		expect.equal(run(NETSTAT, nil, ps), "start", "no lock")
	end)

	test("source: the stamp file is git-ignored; the watchdog never stops or restarts a Rojo", function()
		local ignore = fs.readFile(".gitignore")
		expect.truthy(
			string.find(ignore, "\n" .. RojoHeal.STAMP_PATH .. "\n", 1, true),
			".gitignore lists the stamp file"
		)
		local wd = fs.readFile("tools/rojo_watchdog.luau")
		expect.truthy(string.find(wd, "rojo-ensure.ps1", 1, true), "starts through rojo-ensure (detached)")
		for _, bad in { "Stop%-Process", "taskkill", "rojo serve", "kill" } do
			expect.equal(string.find(wd, bad), nil, `watchdog must not contain {bad}`)
		end
		-- R-179: the start path passes the constant, which is a clean path to a real file
		expect.truthy(
			string.find(wd, '"-File",%s*RojoHeal%.ENSURE_SCRIPT,'),
			"watchdog passes RojoHeal.ENSURE_SCRIPT to -File"
		)
		expect.equal(string.find(RojoHeal.ENSURE_SCRIPT, "%c"), nil, "ENSURE_SCRIPT has no control character")
		expect.truthy(fs.isFile(RojoHeal.ENSURE_SCRIPT), "ENSURE_SCRIPT exists")
		expect.truthy(string.find(wd, "res.stderr", 1, true), "a failed start prints stderr")
		local click = fs.readFile("tools/rojo_click.ps1")
		expect.truthy(
			string.find(click, "outside Studio", 1, true),
			"the click refuses points outside Studio's window"
		)
		-- T-274: two Studios on one PC; the click must pick ProjectNET's window or refuse, never "the first Studio"
		expect.truthy(
			string.find(click, "refused: no ProjectNET Studio window", 1, true),
			"refuses without ProjectNET"
		)
		expect.truthy(string.find(click, '-notmatch "vfx-compare"', 1, true), "never picks vfx-compare")
		expect.equal(string.find(click, "$procs[0]", 1, true), nil, "no fallback to the first Studio")
	end)

	test(
		"R-179: escapedPathLiterals finds backslash-escape path literals; no tools script has one",
		function()
			local bs = "\\"
			local rows: { { any } } = {
				{ `"-File", "tools{bs}rojo-ensure.ps1",`, 1, "the R-179 literal (\\r)" },
				{ `x = 'logs{bs}tests{bs}out.txt'`, 1, "single quotes, \\t" },
				{ `"tools{bs}{bs}rojo-ensure.ps1"`, 0, "escaped backslash is a real backslash" },
				{ `"tools/rojo-ensure.ps1"`, 0, "forward slashes" },
				{ `"line{bs}nbreak", "tab{bs}there"`, 0, "prose escapes, no path shape" },
				{ `"done{bs}n"`, 0, "trailing newline" },
				{ `"C:{bs}{bs}Users{bs}{bs}x"`, 0, "fully escaped Windows path" },
			}
			for _, row in rows do
				expect.equal(#RojoHeal.escapedPathLiterals(row[1]), row[2], row[3])
			end
			-- mutation: put the R-179 literal back into the watchdog's text -> caught by both rows
			local wd = fs.readFile("tools/rojo_watchdog.luau")
			local mutated = string.gsub(wd, "RojoHeal%.ENSURE_SCRIPT,", `"tools{bs}rojo-ensure.ps1",`)
			expect.equal(#RojoHeal.escapedPathLiterals(mutated), 1, "mutation caught by the scan")
			expect.equal(
				string.find(mutated, '"-File",%s*RojoHeal%.ENSURE_SCRIPT,'),
				nil,
				"mutation caught by the -File row"
			)
			-- the whole tools folder is clean
			for _, name in fs.readDir("tools") do
				if string.sub(name, -5) == ".luau" then
					local bad = RojoHeal.escapedPathLiterals(fs.readFile("tools/" .. name))
					expect.equal(#bad, 0, `tools/{name}: {table.concat(bad, " | ")}`)
				end
			end
		end
	)
	-- R-197: the deep sync check --------------------------------------------------------------------------------------

	local ROOTS = {
		{ dir = "src/shared", path = "ReplicatedStorage/Shared" },
		{ dir = "src/server", path = "ServerScriptService/Server" },
		{ dir = "src/client", path = "StarterPlayer/StarterPlayerScripts/Client" },
	}

	-- A fake Studio tree: instances with Name / Parent / Source, FindFirstChild / GetDescendants / IsA, game:GetService.
	local function fakeGame()
		local game: any = { Name = "Game", children = {} }
		local function node(parent: any, name: string, source: string?): any
			local n: any = { Name = name, Parent = parent, children = {}, Source = source }
			function n.FindFirstChild(self: any, nm: string): any
				for _, c in self.children do
					if c.Name == nm then
						return c
					end
				end
				return nil
			end
			function n.GetChildren(self: any): { any }
				return table.clone(self.children)
			end
			function n.GetDescendants(self: any): { any }
				local out = {}
				local function rec(x: any)
					for _, c in x.children do
						table.insert(out, c)
						rec(c)
					end
				end
				rec(self)
				return out
			end
			function n.IsA(self: any, cls: string): boolean
				return cls == "LuaSourceContainer" and self.Source ~= nil
			end
			table.insert(parent.children, n)
			return n
		end
		game.FindFirstChild = function(self: any, nm: string): any
			for _, c in self.children do
				if c.Name == nm then
					return c
				end
			end
			return nil
		end
		function game.GetService(self: any, nm: string): any
			local s = self:FindFirstChild(nm)
			if s == nil then
				error("no service " .. nm)
			end
			return s
		end
		-- put(path, source?): makes every missing folder on the way; source nil = a Folder
		local function put(path: string, source: string?): any
			local segs = string.split(path, "/")
			local at = game
			for i, seg in segs do
				local found = at:FindFirstChild(seg)
				if found == nil or i == #segs then
					found = found or node(at, seg, nil)
				end
				at = found
			end
			at.Source = source
			return at
		end
		for _, svc in { "ReplicatedStorage", "ServerScriptService", "StarterPlayer" } do
			node(game, svc, nil)
		end
		return game, put
	end

	local function runSnippet(snippet: string, game: any): string
		local tail = RojoHeal.DEEP_TAIL
		expect.equal(string.sub(snippet, -#tail), tail, "snippet ends with the call")
		local body = string.sub(snippet, 1, #snippet - #tail) .. "return deepCheck, M, roots\n"
		local deepCheck, M, roots = luau.load(body, { debugName = "deep_check" })()
		return deepCheck(game, M, roots)
	end

	local FILES = {
		["src/shared/FxMath.luau"] = "local FxMath = {}\nreturn FxMath\n",
		["src/shared/Config.luau"] = "return { A = 1 } -- é\n",
		["src/shared/.gitkeep"] = "",
		["src/server/init.server.luau"] = "print('server')\n",
		["src/server/Services/TouchService.luau"] = "return {}\n",
		["src/client/init.client.luau"] = "print('client')\n",
		["src/client/Controllers/Sub/init.luau"] = "return 1\n",
		["src/client/Controllers/Sub/Leaf.luau"] = "return 2\n",
	}

	local function studioFrom(files: { [string]: string }): (any, any)
		local game, put = fakeGame()
		-- Rojo's mapping, written out by hand (not through instancePath) so the rows check it
		put("ReplicatedStorage/Shared")
		put("ReplicatedStorage/Shared/FxMath", files["src/shared/FxMath.luau"])
		put("ReplicatedStorage/Shared/Config", files["src/shared/Config.luau"])
		put("ServerScriptService/Server", files["src/server/init.server.luau"])
		put("ServerScriptService/Server/Services")
		put(
			"ServerScriptService/Server/Services/TouchService",
			files["src/server/Services/TouchService.luau"]
		)
		put("StarterPlayer/StarterPlayerScripts/Client", files["src/client/init.client.luau"])
		put("StarterPlayer/StarterPlayerScripts/Client/Controllers")
		put(
			"StarterPlayer/StarterPlayerScripts/Client/Controllers/Sub",
			files["src/client/Controllers/Sub/init.luau"]
		)
		put(
			"StarterPlayer/StarterPlayerScripts/Client/Controllers/Sub/Leaf",
			files["src/client/Controllers/Sub/Leaf.luau"]
		)
		return game, put
	end

	test("R-197: syncRoots reads every $path in default.project.json", function()
		local roots = RojoHeal.syncRoots(serde.decode("json", fs.readFile("default.project.json")))
		expect.equal(#roots, 3)
		for i, r in ROOTS do
			expect.equal(roots[i].dir, r.dir)
			expect.equal(roots[i].path, r.path)
		end
		local nested = RojoHeal.syncRoots({
			tree = { ["$className"] = "DataModel", A = { ["$path"] = "x", B = { ["$path"] = "y" } } },
		})
		expect.equal(#nested, 2, "a $path inside a $path node still counts")
		expect.equal(nested[2].path, "A/B")
	end)

	test("R-197: instancePath follows Rojo's naming (init, .server, .client, non-scripts nil)", function()
		local rows: { { any } } = {
			{ "R", "FxMath.luau", "R/FxMath" },
			{ "R", "init.server.luau", "R" },
			{ "R", "init.client.luau", "R" },
			{ "R", "init.luau", "R" },
			{ "R", "A/init.luau", "R/A" },
			{ "R", "A/B/Main.server.luau", "R/A/B/Main" },
			{ "R", "Hud.client.luau", "R/Hud" },
			{ "R", ".gitkeep", nil },
			{ "R", "notes.txt", nil },
			{ "R", "A/data.json", nil },
		}
		for _, row in rows do
			expect.equal(RojoHeal.instancePath(row[1], row[2]), row[3], row[2])
		end
	end)

	test("R-197: fnv1a known vectors; CRs don't change the compared text", function()
		expect.equal(RojoHeal.fnv1a(""), 0x811c9dc5)
		expect.equal(RojoHeal.fnv1a("a"), 0xe40c292c)
		expect.equal(RojoHeal.fnv1a("foobar"), 0xbf9cf968)
		expect.equal(RojoHeal.normalize("a\r\nb\r\n"), "a\nb\n")
		expect.truthy(RojoHeal.fnv1a("return 1\n") ~= RojoHeal.fnv1a("return 2\n"), "one byte differs")
	end)

	test(
		"R-197: deep snippet says SYNC OK on a synced tree and names stale / missing / extra scripts",
		function()
			local manifest = RojoHeal.buildManifest(ROOTS, FILES)
			expect.equal(#manifest, 7, "7 scripts (the .gitkeep is not one)")
			local snippet = RojoHeal.deepSnippet(ROOTS, manifest, "abc1234-20261205T000000Z")
			expect.truthy(luau.compile(snippet), "the snippet compiles")

			local game = studioFrom(FILES)
			expect.equal(runSnippet(snippet, game), "SYNC OK 7/7")

			-- CRLF in Studio still matches
			local crlf = table.clone(FILES)
			crlf["src/shared/Config.luau"] = "return { A = 1 } -- é\r\n"
			expect.equal(runSnippet(snippet, (studioFrom(crlf))), "SYNC OK 7/7", "CRLF Source")

			-- the Dec 5 case: Studio kept an old FxMath while everything else (stamp included) was current
			local old = table.clone(FILES)
			old["src/shared/FxMath.luau"] = "local FxMath = {}\n-- T-194 copy\nreturn FxMath\n"
			local r = runSnippet(snippet, (studioFrom(old)))
			expect.truthy(string.find(r, "^SYNC FAIL 1 problem"), r)
			expect.truthy(string.find(r, "\nstale ReplicatedStorage/Shared/FxMath studio ", 1, true), r)

			-- same length, other bytes: the hash catches it
			local same = table.clone(FILES)
			same["src/server/Services/TouchService.luau"] = "return {]\n"
			local r2 = runSnippet(snippet, (studioFrom(same)))
			expect.truthy(
				string.find(r2, "stale ServerScriptService/Server/Services/TouchService", 1, true),
				r2
			)

			-- a script Rojo never created, and one Rojo left behind
			local g, put = studioFrom(FILES)
			g:FindFirstChild("StarterPlayer")
				:FindFirstChild("StarterPlayerScripts")
				:FindFirstChild("Client")
				:FindFirstChild("Controllers")
				:FindFirstChild("Sub").Source =
				nil
			put("ReplicatedStorage/Shared/Gone", "return 0\n")
			local r3 = runSnippet(snippet, g)
			expect.truthy(string.find(r3, "^SYNC FAIL 2 problem"), r3)
			expect.truthy(
				string.find(
					r3,
					"\nmissing StarterPlayer/StarterPlayerScripts/Client/Controllers/Sub",
					1,
					true
				),
				r3
			)
			expect.truthy(string.find(r3, "\nextra ReplicatedStorage/Shared/Gone", 1, true), r3)

			-- Studio's root is a script though disk has no init file (a stale leftover from an old layout)
			local g5, put5 = studioFrom(FILES)
			put5("ReplicatedStorage/Shared", "return {}\n")
			local r5 = runSnippet(snippet, g5)
			expect.truthy(string.find(r5, "\nextra ReplicatedStorage/Shared$"), r5)

			-- a whole root gone
			local g4 = studioFrom(FILES)
			g4:FindFirstChild("ServerScriptService").children = {}
			local r4 = runSnippet(snippet, g4)
			expect.truthy(string.find(r4, "missing root ServerScriptService/Server", 1, true), r4)
		end
	)

	-- R-197 part 2 (A's 9:19 AM Dec 5 finding): Studio had two Shared.FxMath siblings, the current one and a stale T-194
	-- copy. FindFirstChild returns one; Play may require the other. Every copy is compared and the count is a problem.
	-- Mutations (run by hand on tests/RojoHeal.luau, each killed here): drop the `#list > 1` duplicate line -> the
	-- identical-copies row reads SYNC OK; compare only list[1] -> the stale-second order reads only the duplicate line
	-- (no stale copy 2/2); scan only FindFirstChild's root -> the duplicate-root row
	-- misses both duplicate lines; drop the `duplicate root` line -> the duplicate-root row fails. 4 of 4 killed.
	test(
		"R-197 part 2: duplicate sibling scripts fail the deep check in both orders, every copy compared",
		function()
			local manifest = RojoHeal.buildManifest(ROOTS, FILES)
			local snippet = RojoHeal.deepSnippet(ROOTS, manifest, "abc1234-20261205T000000Z")
			local STALE = "local FxMath = {}\n-- T-194 copy\nreturn FxMath\n"
			local CUR = FILES["src/shared/FxMath.luau"]
			local function twoFx(first: string, second: string): any
				local g = studioFrom(FILES)
				local shared = g:FindFirstChild("ReplicatedStorage"):FindFirstChild("Shared")
				local fx = shared:FindFirstChild("FxMath")
				fx.Source = first
				local twin = table.clone(fx)
				twin.Source = second
				twin.children = {}
				table.insert(shared.children, twin)
				return g
			end
			for _, order in { { CUR, STALE, 2 }, { STALE, CUR, 1 } } do
				local r = runSnippet(snippet, twoFx(order[1], order[2]))
				local tag = if order[3] == 2 then "stale second" else "stale first"
				expect.truthy(string.find(r, "^SYNC FAIL 2 problem"), tag .. ": " .. r)
				expect.truthy(
					string.find(r, "\nduplicate ReplicatedStorage/Shared/FxMath x2", 1, true),
					tag .. ": " .. r
				)
				expect.truthy(
					string.find(
						r,
						`\nstale ReplicatedStorage/Shared/FxMath copy {order[3]}/2 studio `,
						1,
						true
					),
					tag .. ": " .. r
				)
				expect.equal(
					string.find(r, "\nextra ", 1, true),
					nil,
					tag .. ": a manifest path is never extra"
				)
			end
			-- two identical current copies: nothing is stale, but the duplicate alone fails
			local same = runSnippet(snippet, twoFx(CUR, CUR))
			expect.equal(
				same,
				"SYNC FAIL 1 problem(s), 7 scripts in the manifest\nduplicate ReplicatedStorage/Shared/FxMath x2"
			)
			-- a whole duplicate root folder (two ReplicatedStorage.Shared), the stale twin holding the old FxMath
			local g, put = studioFrom(FILES)
			local rs = g:FindFirstChild("ReplicatedStorage")
			local first = rs:FindFirstChild("Shared")
			rs.children = {}
			put("ReplicatedStorage/Shared")
			put("ReplicatedStorage/Shared/FxMath", STALE)
			table.insert(rs.children, 1, first)
			local r = runSnippet(snippet, g)
			expect.truthy(string.find(r, "\nduplicate root ReplicatedStorage/Shared x2", 1, true), r)
			expect.truthy(string.find(r, "\nduplicate ReplicatedStorage/Shared/FxMath x2", 1, true), r)
			expect.truthy(
				string.find(r, "\nstale ReplicatedStorage/Shared/FxMath copy 2/2 studio ", 1, true),
				r
			)
		end
	)

	test(
		"R-197: the real manifest covers every script file under every synced root (a skipped folder fails)",
		function()
			local roots = RojoHeal.syncRoots(serde.decode("json", fs.readFile("default.project.json")))
			local files: { [string]: string } = {}
			local perRoot: { [string]: number } = {}
			local function walk(dir: string, rootDir: string)
				for _, name in fs.readDir(dir) do
					local p = dir .. "/" .. name
					if fs.isDir(p) then
						walk(p, rootDir)
					else
						files[p] = fs.readFile(p)
						if string.sub(name, -5) == ".luau" then
							perRoot[rootDir] = (perRoot[rootDir] or 0) + 1
						end
					end
				end
			end
			local total = 0
			for _, r in roots do
				walk(r.dir, r.dir)
				total += perRoot[r.dir] or 0
			end
			-- the tool's own walk (RojoHeal.collectFiles) against this independent one
			local manifest = RojoHeal.buildManifest(roots, RojoHeal.collectFiles(fs, roots))
			expect.equal(#manifest, total, "one entry per .luau file")
			expect.equal(#RojoHeal.buildManifest(roots, files), total)
			for _, r in roots do
				local n = 0
				for _, e in manifest do
					if string.sub(e.path, 1, #r.path + 1) == r.path .. "/" or e.path == r.path then
						n += 1
					end
				end
				expect.truthy(n > 0, `root {r.path} has entries`)
				expect.equal(n, perRoot[r.dir], `root {r.path}`)
			end
			local seen = {}
			for _, e in manifest do
				expect.equal(seen[e.path], nil, `duplicate {e.path}`)
				seen[e.path] = true
			end
			-- the tool builds through the same helpers
			local tool = fs.readFile("tools/sync_stamp.luau")
			for _, needle in
				{
					"RojoHeal.syncRoots(",
					"RojoHeal.collectFiles(fs, roots)",
					"RojoHeal.buildManifest(",
					"RojoHeal.deepSnippet(",
					'"--deep"',
				}
			do
				expect.truthy(string.find(tool, needle, 1, true), `sync_stamp uses {needle}`)
			end
		end
	)
end
