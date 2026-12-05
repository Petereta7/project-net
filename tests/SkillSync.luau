--!strict
-- T-191: the coders' Claude Code sessions load the Architect's skills from `.claude/skills/<name>/`; the source of
-- truth is `docs/skills/<name>/` (Architect-owned). This module compares each copy with its source byte for byte
-- (pure; the file IO comes in through Deps). tools/skill_sync runs it as a check_all step and in CI, and
-- `--fix` re-copies. Python caches (`__pycache__/`, `*.pyc`, docs/skills/.gitignore) are never compared.
local SkillSync = {}

SkillSync.SOURCE = "docs/skills"
SkillSync.COPY = ".claude/skills"
SkillSync.SKILLS = { "vfx-flipbook", "game-sfx", "master-prompt" } -- T-197: master-prompt (delegation briefs; never changes a task's scope)

-- relative path ("scripts/make_sheet.py", always "/") -> file bytes
export type Tree = { [string]: string }

export type Deps = {
	isDir: (path: string) -> boolean,
	isFile: (path: string) -> boolean,
	readDir: (path: string) -> { string },
	readFile: (path: string) -> string,
}

function SkillSync.ignored(rel: string): boolean
	for _, part in string.split(rel, "/") do
		if part == "__pycache__" then
			return true
		end
	end
	return string.sub(rel, -4) == ".pyc"
end

-- every file under root (nil when root is not a directory), ignored paths left out
function SkillSync.readTree(deps: Deps, root: string): Tree?
	if not deps.isDir(root) then
		return nil
	end
	local tree: Tree = {}
	local function walk(dir: string, prefix: string)
		local names = deps.readDir(dir)
		table.sort(names)
		for _, name in names do
			local rel = if prefix == "" then name else `{prefix}/{name}`
			local full = `{dir}/{name}`
			if SkillSync.ignored(rel) then
				continue
			end
			if deps.isDir(full) then
				walk(full, rel)
			elseif deps.isFile(full) then
				tree[rel] = deps.readFile(full)
			end
		end
	end
	walk(root, "")
	return tree
end

local function sortedKeys(t: Tree): { string }
	local keys = {}
	for k in t do
		table.insert(keys, k)
	end
	table.sort(keys)
	return keys
end

-- one problem line per difference, sorted; {} = the copy matches. A nil tree = that directory is missing.
function SkillSync.compare(name: string, source: Tree?, copy: Tree?): { string }
	if source == nil then
		return { `{name}: source {SkillSync.SOURCE}/{name}/ is missing` }
	end
	if copy == nil then
		return { `{name}: copy {SkillSync.COPY}/{name}/ is missing` }
	end
	local src = source :: Tree
	local cp = copy :: Tree
	local out = {}
	for _, rel in sortedKeys(src) do
		local c = cp[rel]
		if c == nil then
			table.insert(out, `{name}: {rel} missing from the copy`)
		elseif c ~= src[rel] then
			table.insert(out, `{name}: {rel} differs ({#src[rel]} bytes in the source, {#c} in the copy)`)
		end
	end
	for _, rel in sortedKeys(cp) do
		if src[rel] == nil then
			table.insert(out, `{name}: {rel} is only in the copy`)
		end
	end
	return out
end

-- the whole check: (report lines, ok)
function SkillSync.check(deps: Deps, skills: { string }?): ({ string }, boolean)
	local names = skills or SkillSync.SKILLS
	local problems = {}
	local files = 0
	for _, name in names do
		local source = SkillSync.readTree(deps, `{SkillSync.SOURCE}/{name}`)
		local copy = SkillSync.readTree(deps, `{SkillSync.COPY}/{name}`)
		if source then
			for _ in source do
				files += 1
			end
		end
		for _, p in SkillSync.compare(name, source, copy) do
			table.insert(problems, p)
		end
	end
	if #problems == 0 then
		return {
			`[skill_sync] ok: {#names} skills, {files} files in {SkillSync.COPY} match {SkillSync.SOURCE}`,
		},
			true
	end
	local lines =
		{ `[skill_sync] FAIL: {#problems} difference(s) between {SkillSync.COPY} and {SkillSync.SOURCE}` }
	for _, p in problems do
		table.insert(lines, `[skill_sync]   {p}`)
	end
	table.insert(
		lines,
		"[skill_sync] fix: lune run tools/skill_sync --fix (docs/skills is the source; never edit the copy)"
	)
	return lines, false
end

return SkillSync
