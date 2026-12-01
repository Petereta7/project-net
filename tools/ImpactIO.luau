--!strict
-- T-123 part 2: the IO half of tests/TestImpact (git + file reads), shared by tools/check_all and tools/test_impact.
-- Paths are relative to the current directory, which must be the repo root.
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local TestImpact = require("../tests/TestImpact")

local ImpactIO = {}

local function git(args: { string }): string?
	local ok, res = pcall(process.exec, "git", args)
	if not ok or not res.ok then
		return nil
	end
	return res.stdout
end

local function nulList(out: string): { string }
	local list = {}
	for _, p in string.split(out, "\0") do
		if p ~= "" then
			table.insert(list, p)
		end
	end
	return list
end

-- Changed paths since `git merge-base HEAD origin/main` (committed, staged, unstaged and deleted) + untracked files,
-- and the base. nil + why when git can't say (the caller runs the full suite).
function ImpactIO.changed(): ({ string }?, string)
	local base = git({ "merge-base", "HEAD", "origin/main" })
	if base == nil then
		return nil, "no merge-base with origin/main"
	end
	base = (string.gsub(base, "%s+", ""))
	local diff = git({ "diff", "--name-only", "-z", "--no-renames", base })
	local untracked = git({ "ls-files", "-z", "--others", "--exclude-standard" })
	if diff == nil or untracked == nil then
		return nil, "git diff / ls-files failed"
	end
	local list = nulList(diff)
	for _, p in nulList(untracked) do
		table.insert(list, p)
	end
	return list, string.sub(base, 1, 9)
end

-- The graph of the working tree (tracked + untracked, not ignored).
function ImpactIO.graph(): TestImpact.Graph?
	local all = git({ "ls-files", "-z", "--cached", "--others", "--exclude-standard" })
	if all == nil then
		return nil
	end
	local paths: { string } = {}
	local sources: { [string]: string } = {}
	for _, p in nulList(all) do
		if fs.isFile(p) then
			table.insert(paths, p)
			local top = string.match(p, "^([^/]+)/")
			if (top == "src" or top == "tests" or top == "tools") and string.sub(p, -5) == ".luau" then
				sources[p] = fs.readFile(p)
			end
		end
	end
	local mounts: { [string]: string } = {}
	local ok, project = pcall(function()
		return serde.decode("json", fs.readFile("default.project.json"))
	end)
	if ok then
		mounts = TestImpact.mounts(project)
	end
	return TestImpact.graph(sources, paths, mounts)
end

-- The selection for the working tree, or a full selection with the reason git / the graph failed; and the graph
-- (nil when git ls-files failed).
function ImpactIO.selectWithGraph(): (TestImpact.Selection, TestImpact.Graph?)
	local function fallback(reason: string): TestImpact.Selection
		return {
			full = true,
			reason = reason,
			total = 0,
			specs = {},
			why = {},
			lines = {},
			changed = {},
		}
	end
	local g = ImpactIO.graph()
	if g == nil then
		return fallback("git ls-files failed"), nil
	end
	local changed, baseOrWhy = ImpactIO.changed()
	if changed == nil then
		local s = TestImpact.select(g, {})
		s.full, s.reason, s.lines = true, baseOrWhy, {}
		return s, g
	end
	return TestImpact.select(g, changed), g
end

function ImpactIO.select(): TestImpact.Selection
	return (ImpactIO.selectWithGraph())
end

return ImpactIO
