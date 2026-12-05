--!strict
-- T-191: the .claude/skills copies of the Architect's docs/skills (tests/SkillSync, tools/skill_sync).
local SkillSync = require("./SkillSync")
local expect = require("./expect")

-- a fake file system: path -> bytes; directories are implied by the paths
local function fakeDeps(files: { [string]: string }): SkillSync.Deps
	local function children(dir: string): { [string]: boolean }
		local out = {}
		local prefix = dir .. "/"
		for path in files do
			if string.sub(path, 1, #prefix) == prefix then
				local rest = string.sub(path, #prefix + 1)
				out[string.split(rest, "/")[1]] = true
			end
		end
		return out
	end
	return {
		isFile = function(p: string): boolean
			return files[p] ~= nil
		end,
		isDir = function(p: string): boolean
			return next(children(p)) ~= nil
		end,
		readDir = function(p: string): { string }
			local names = {}
			for n in children(p) do
				table.insert(names, n)
			end
			return names
		end,
		readFile = function(p: string): string
			return assert(files[p], p)
		end,
	}
end

local SKILL = {
	["SKILL.md"] = "---\nname: x\n---\nbody\n",
	["scripts/make.py"] = "print('hi')\n",
	["references/a.md"] = "ref\n",
}

local function both(src: { [string]: string }, copy: { [string]: string }): { [string]: string }
	local files = {}
	for rel, b in src do
		files[`docs/skills/x/{rel}`] = b
	end
	for rel, b in copy do
		files[`.claude/skills/x/{rel}`] = b
	end
	return files
end

local function with(t: { [string]: string }, k: string, v: string?): { [string]: string }
	local out = table.clone(t)
	out[k] = v :: any
	return out
end

return function(test)
	test("T-191: an exact copy passes; the walk reads nested files and skips Python caches", function()
		local files = both(SKILL, SKILL)
		files["docs/skills/x/scripts/__pycache__/make.cpython-312.pyc"] = "junk"
		files[".claude/skills/x/scripts/stray.pyc"] = "junk"
		files[".claude/skills/x/__pycache__/stale.txt"] = "a cache file without the .pyc suffix"
		local deps = fakeDeps(files)
		local tree = SkillSync.readTree(deps, "docs/skills/x")
		expect.truthy(tree, "tree")
		local t = tree :: SkillSync.Tree
		expect.equal(t["scripts/make.py"], SKILL["scripts/make.py"], "nested file read")
		expect.equal(t["scripts/__pycache__/make.cpython-312.pyc"], nil, "pycache skipped")
		local lines, ok = SkillSync.check(deps, { "x" })
		expect.equal(ok, true, table.concat(lines, "\n"))
		expect.equal(
			lines[1],
			"[skill_sync] ok: 1 skills, 3 files in .claude/skills match docs/skills",
			"ok line"
		)
		-- Mutation (T-191, seen): drop the `.pyc` suffix test in ignored -> stray.pyc is "only in the copy" and this row fails.
		-- Mutation (T-191, seen): drop the `__pycache__` part test -> __pycache__/stale.txt is "only in the copy"; row fails.
	end)

	test("T-191: one changed byte, a missing file, an extra file and a missing copy each fail", function()
		local drift = SkillSync.check(
			fakeDeps(both(SKILL, with(SKILL, "SKILL.md", "---\nname: y\n---\nbody\n"))),
			{ "x" }
		)
		expect.equal(
			drift[2],
			"[skill_sync]   x: SKILL.md differs (21 bytes in the source, 21 in the copy)",
			"same-size drift"
		)
		-- Mutation (T-191, seen): compare sizes instead of bytes (`#c ~= #src[rel]`) -> this same-size drift passes.

		local _, okMissing =
			SkillSync.check(fakeDeps(both(SKILL, with(SKILL, "references/a.md", nil))), { "x" })
		expect.equal(okMissing, false, "a file missing from the copy fails")
		expect.equal(
			SkillSync.compare("x", SKILL, with(SKILL, "references/a.md", nil))[1],
			"x: references/a.md missing from the copy",
			"missing line"
		)
		-- Mutation (T-191, seen): skip the `c == nil` branch (treat nil as equal) -> okMissing is true.

		local extra = with(SKILL, "scripts/new.py", "x\n")
		local _, okExtra = SkillSync.check(fakeDeps(both(SKILL, extra)), { "x" })
		expect.equal(okExtra, false, "a file only in the copy fails")
		expect.equal(
			SkillSync.compare("x", SKILL, extra)[1],
			"x: scripts/new.py is only in the copy",
			"extra line"
		)
		-- Mutation (T-191, seen): drop the copy-side loop in compare -> okExtra is true.

		local lines, okNoCopy = SkillSync.check(fakeDeps(both(SKILL, {})), { "x" })
		expect.equal(okNoCopy, false, "no copy fails")
		expect.equal(lines[2], "[skill_sync]   x: copy .claude/skills/x/ is missing", "missing copy line")
		local _, okNoSource = SkillSync.check(fakeDeps(both({}, SKILL)), { "x" })
		expect.equal(okNoSource, false, "no source fails (a renamed source skill is a drift, not a pass)")
	end)

	test("T-191: the real repo copies match docs/skills (the check_all step's own check)", function()
		local fs = require("@lune/fs")
		local deps: SkillSync.Deps = {
			isDir = fs.isDir,
			isFile = fs.isFile,
			readDir = fs.readDir,
			readFile = fs.readFile,
		}
		expect.equal(#SkillSync.SKILLS, 3, "three skills (vfx-flipbook, game-sfx, master-prompt)")
		expect.truthy(table.find(SkillSync.SKILLS, "master-prompt") ~= nil, "T-197: master-prompt is synced")
		local lines, ok = SkillSync.check(deps)
		expect.equal(ok, true, table.concat(lines, "\n"))
		-- T-197: the copy has the skill's front matter, so a fresh session lists it
		local skillMd = fs.readFile(".claude/skills/master-prompt/SKILL.md")
		expect.truthy(
			string.find(skillMd, "^%-%-%-\r?\nname: master%-prompt") ~= nil,
			"master-prompt front matter"
		)
	end)

	test("T-197: a drifted master-prompt copy fails the real-repo check", function()
		local fs = require("@lune/fs")
		local copyPath = ".claude/skills/master-prompt/SKILL.md"
		local deps: SkillSync.Deps = {
			isDir = fs.isDir,
			isFile = fs.isFile,
			readDir = fs.readDir,
			readFile = function(p: string): string
				local b = fs.readFile(p)
				return if p == copyPath then b .. "drift\n" else b
			end,
		}
		local lines, ok = SkillSync.check(deps)
		expect.equal(ok, false, "a drifted master-prompt copy passes")
		local size = #fs.readFile(copyPath)
		local want =
			`[skill_sync]   master-prompt: SKILL.md differs ({size} bytes in the source, {size + 6} in the copy)`
		expect.truthy(table.find(lines, want) ~= nil, table.concat(lines, "\n"))
		-- Mutation (T-197, seen): drop "master-prompt" from SkillSync.SKILLS -> the drift isn't read and ok is true.
	end)
end
