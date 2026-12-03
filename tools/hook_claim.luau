--!strict
-- T-160 item 3 (handbook 02 rule M1): the git `commit-msg` hook's IO (tools/setup installs a one-line sh hook that runs
-- `lune run tools/hook_claim "$1"`). Warns on stderr when a T / R / A unit commit touching src/ or tests/ has no claim
-- line in this clone's CLAIMS file. **Warning only: always exits 0**, whatever goes wrong. Logic: tests/ClaimCheck.
--
-- Manual use (repo root):  lune run tools/hook_claim <file with a commit message>
local fs = require("@lune/fs")
local process = require("@lune/process")
local stdio = require("@lune/stdio")
local ClaimCheck = require("../tests/ClaimCheck")

local function git(args: { string }): string?
	local ok, res = pcall(process.exec, "git", args)
	if not ok or not res.ok then
		return nil
	end
	return res.stdout
end

local function run()
	local msgFile = process.args[1]
	if msgFile == nil or not fs.isFile(msgFile) then
		return
	end
	local message = fs.readFile(msgFile)
	local stagedOut = git({ "diff", "--cached", "--name-only", "-z" }) or ""
	local staged: { string } = {}
	for _, p in string.split(stagedOut, "\0") do
		if p ~= "" then
			table.insert(staged, p)
		end
	end
	local top = string.gsub(git({ "rev-parse", "--show-toplevel" }) or "", "%s+$", "")
	local configured = git({ "config", "--get", "pnet.lane" })
	local lane = ClaimCheck.laneOf(configured, top)
	local text: string? = nil
	if lane then
		local file = ClaimCheck.claimsFile(lane)
		if fs.isFile(file) then
			text = fs.readFile(file)
		end
	end
	local warning = ClaimCheck.decide(message, staged, lane, text)
	if warning then
		stdio.ewrite(warning .. "\n")
	end
end

pcall(run)
process.exit(0)
