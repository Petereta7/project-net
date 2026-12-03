--!strict
-- T-160 item 3: optional per-clone setup. Installs the git `commit-msg` hook that runs tools/hook_claim (the M1 claim
-- check, warning only: it never blocks a commit) and records this clone's lane.
--
--   lune run tools/setup --lane C     install the hook + `git config pnet.lane C` (the lane the claim check reads)
--   lune run tools/setup              install the hook; the lane falls back to the folder name (project-net-b = B, ...)
--   lune run tools/setup --uninstall  remove the hook (only if tools/setup wrote it)
--
-- The hook goes where git looks (`git rev-parse --git-path hooks`, so core.hooksPath and worktrees are respected). A
-- commit-msg hook this script didn't write is left alone (the script says so and exits 1).
local fs = require("@lune/fs")
local process = require("@lune/process")

local MARKER = "# project-net tools/setup (T-160 M1)"
local HOOK = table.concat({
	"#!/bin/sh",
	MARKER .. ": claim check, warning only; never blocks a commit.",
	'lune run tools/hook_claim "$1" || true',
	"exit 0",
	"",
}, "\n")

local function git(args: { string }): string?
	local ok, res = pcall(process.exec, "git", args)
	if not ok or not res.ok then
		return nil
	end
	return (string.gsub(res.stdout, "%s+$", ""))
end

local lane: string? = nil
local uninstall = false
local i = 1
while i <= #process.args do
	local a = process.args[i]
	if a == "--lane" then
		lane = string.upper(process.args[i + 1] or "")
		i += 1
	elseif a == "--uninstall" then
		uninstall = true
	else
		print(`setup: unknown argument {a}`)
		process.exit(2)
	end
	i += 1
end
if lane ~= nil and lane ~= "A" and lane ~= "B" and lane ~= "C" then
	print("setup: --lane takes A, B or C")
	process.exit(2)
end

local dir = git({ "rev-parse", "--git-path", "hooks" })
if dir == nil then
	print("setup: not in a git repository (run from the repo root)")
	process.exit(2)
end
assert(dir, "git-path hooks")
local path = dir .. "/commit-msg"
local existing = if fs.isFile(path) then fs.readFile(path) else nil
local ours = existing ~= nil and string.find(existing, MARKER, 1, true) ~= nil

if uninstall then
	if ours then
		fs.removeFile(path)
		print(`setup: removed {path}`)
	elseif existing then
		print(`setup: {path} was not written by tools/setup; left alone`)
		process.exit(1)
	else
		print("setup: no commit-msg hook installed")
	end
	process.exit(0)
end

if existing and not ours then
	print(`setup: {path} exists and was not written by tools/setup; left alone (merge it by hand)`)
	process.exit(1)
end
if not fs.isDir(dir) then
	fs.writeDir(dir)
end
fs.writeFile(path, HOOK)
pcall(process.exec, "chmod", { "+x", path }) -- Git for Windows runs it through sh either way
print(`setup: commit-msg hook installed at {path} (claim check, warning only)`)
if lane then
	git({ "config", "pnet.lane", lane })
	print(`setup: git config pnet.lane {lane}`)
else
	print(`setup: lane not set; the check uses the folder name (or run with --lane A|B|C)`)
end
