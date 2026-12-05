--!strict
-- T-191: checks that each skill copy in .claude/skills/<name>/ matches its source docs/skills/<name>/ byte for byte
-- (tests/SkillSync). A check_all step and a CI step; exit 1 on any difference.
--
-- Usage (repo root): lune run tools/skill_sync [--fix]
--   --fix  replace each copy with its source (files only in the copy are deleted), then check again.
local fs = require("@lune/fs")
local process = require("@lune/process")
local SkillSync = require("../tests/SkillSync")

local deps: SkillSync.Deps = {
	isDir = fs.isDir,
	isFile = fs.isFile,
	readDir = fs.readDir,
	readFile = fs.readFile,
}

local fix = false
for _, a in process.args do
	if a == "--fix" then
		fix = true
	else
		print(`skill_sync: unknown argument {a}`)
		print("usage: lune run tools/skill_sync [--fix]")
		process.exit(2)
	end
end

if fix then
	for _, name in SkillSync.SKILLS do
		local source = SkillSync.readTree(deps, `{SkillSync.SOURCE}/{name}`)
		if source == nil then
			print(`skill_sync: source {SkillSync.SOURCE}/{name}/ is missing; nothing to copy`)
			process.exit(1)
		end
		local dest = `{SkillSync.COPY}/{name}`
		if fs.isDir(dest) then
			fs.removeDir(dest)
		end
		for rel, bytes in source :: SkillSync.Tree do
			local parts = string.split(rel, "/")
			local dir = dest
			for i = 1, #parts - 1 do
				dir = `{dir}/{parts[i]}`
			end
			fs.writeDir(dir)
			fs.writeFile(`{dest}/{rel}`, bytes)
		end
		print(`skill_sync: copied {SkillSync.SOURCE}/{name}/ -> {dest}/`)
	end
end

local lines, ok = SkillSync.check(deps)
print(table.concat(lines, "\n"))
process.exit(if ok then 0 else 1)
