--!strict
-- T-145: the Studio sync stamp. Rojo syncs src/shared/SyncStamp.luau (git-ignored) to ReplicatedStorage.Shared.SyncStamp;
-- Studio is in sync when that module's Source carries the stamp this file has (tests/RojoHeal).
--   lune run tools/sync_stamp                    write a new stamp `<HEAD sha>-<UTC time>` (in place, no rename: R-028)
--   lune run tools/sync_stamp --show             print the file's stamp, write nothing
--   lune run tools/sync_stamp --check <source>   compare Studio's Source text with the file: prints synced / stale /
--                                                missing / no_file; exit 0 only on synced
--   lune run tools/sync_stamp --deep             R-197: write a new stamp, then a manifest of every synced script (Rojo
--                                                instance path -> byte length + FNV-1a hash, from default.project.json's
--                                                $path roots) to tmp/sync_manifest.json and the Studio check snippet to
--                                                tmp/sync_deep_check.luau; prints the snippet. Run it in Studio (Command
--                                                Bar / MCP execute_luau, Edit): `SYNC OK n/n` or SYNC FAIL + stale /
--                                                missing / extra lines. Wait for Rojo to sync the new stamp first.
-- Coder A runs it at the start of every Studio session (tools/rojo_reconnect.md), then reads Shared.SyncStamp.Source
-- through Studio MCP (Edit) and passes it to --check.
local fs = require("@lune/fs")
local process = require("@lune/process")
local RojoHeal = require("../tests/RojoHeal")

local function readFile(path: string): string?
	local ok, content = pcall(fs.readFile, path)
	return if ok then content else nil
end

local serde = require("@lune/serde")
local stdio = require("@lune/stdio")

local args = process.args
local deep = args[1] == "--deep"
if args[1] == "--show" then
	print(RojoHeal.stampFromSource(readFile(RojoHeal.STAMP_PATH)) or "(no stamp file)")
	process.exit(0)
elseif args[1] == "--check" then
	local verdict = RojoHeal.compare(readFile(RojoHeal.STAMP_PATH), args[2])
	print(verdict)
	process.exit(if verdict == "synced" then 0 else 1)
elseif args[1] ~= nil and not deep then
	print("usage: lune run tools/sync_stamp [--show | --check <studio source> | --deep]")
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
if not deep then
	print(stamp)
	process.exit(0)
end

-- R-197: every file under every synced root (the stamp file included: it was just written)
local roots = RojoHeal.syncRoots(serde.decode("json", fs.readFile("default.project.json")))
local files = RojoHeal.collectFiles(fs, roots)
local manifest = RojoHeal.buildManifest(roots, files)
local snippet = RojoHeal.deepSnippet(roots, manifest, stamp)
pcall(fs.writeDir, "tmp")
fs.writeFile(
	"tmp/sync_manifest.json",
	serde.encode("json", { stamp = stamp, roots = roots, scripts = manifest }, true)
)
fs.writeFile("tmp/sync_deep_check.luau", snippet)
print(snippet)
stdio.ewrite(
	`stamp {stamp}; {#manifest} scripts in tmp/sync_manifest.json; snippet in tmp/sync_deep_check.luau\n`
)
