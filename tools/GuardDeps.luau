--!strict
-- T-113: the real IO for tests/CommitGuard (git, file reads, sha256), shared by tools/check_all and
-- tools/hook_commit_guard. Paths are relative to the current directory, which must be the repo root.
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local CommitGuard = require("../tests/CommitGuard")

local deps: CommitGuard.Deps = {
	exec = function(program: string, args: { string }): (boolean, string)
		local ok, res = pcall(process.exec, program, args)
		if not ok then
			return false, tostring(res)
		end
		return res.ok, res.stdout
	end,
	readFile = function(path: string): string?
		local ok, content = pcall(fs.readFile, path)
		if ok then
			return content
		end
		return nil
	end,
	hash = function(text: string): string
		return serde.hash("sha256", text)
	end,
}

return deps
