--!strict
-- T-145: the Studio sync stamp. Rojo syncs src/shared/SyncStamp.luau (git-ignored) to ReplicatedStorage.Shared.SyncStamp;
-- Studio is in sync when that module's Source carries the stamp this file has (tests/RojoHeal).
--   lune run tools/sync_stamp                    write a new stamp `<HEAD sha>-<UTC time>` (in place, no rename: R-028)
--   lune run tools/sync_stamp --show             print the file's stamp, write nothing
--   lune run tools/sync_stamp --check <source>   compare Studio's Source text with the file: prints synced / stale /
--                                                missing / no_file; exit 0 only on synced
-- Coder A runs it at the start of every Studio session (tools/rojo_reconnect.md), then reads Shared.SyncStamp.Source
-- through Studio MCP (Edit) and passes it to --check.
local fs = require("@lune/fs")
local process = require("@lune/process")
local RojoHeal = require("../tests/RojoHeal")

local function readFile(path: string): string?
	local ok, content = pcall(fs.readFile, path)
	return if ok then content else nil
end

local args = process.args
if args[1] == "--show" then
	print(RojoHeal.stampFromSource(readFile(RojoHeal.STAMP_PATH)) or "(no stamp file)")
	process.exit(0)
elseif args[1] == "--check" then
	local verdict = RojoHeal.compare(readFile(RojoHeal.STAMP_PATH), args[2])
	print(verdict)
	process.exit(if verdict == "synced" then 0 else 1)
elseif args[1] ~= nil then
	print("usage: lune run tools/sync_stamp [--show | --check <studio source>]")
	process.exit(2)
end

local res = process.exec("git", { "rev-parse", "HEAD" })
if not res.ok then
	print("git rev-parse HEAD failed: " .. res.stderr)
	process.exit(1)
end
local sha = string.gsub(res.stdout, "%s+", "")
local stamp = RojoHeal.makeStamp(sha, os.date("!%Y%m%dT%H%M%SZ") :: string)
fs.writeFile(RojoHeal.STAMP_PATH, RojoHeal.stampSource(stamp))
print(stamp)
