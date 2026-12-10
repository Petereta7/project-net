--!strict
-- T-271 item 4 (Coder C): the Look / Config schema the skill's exporter validates a handoff against (tests/FxSchema).
--
-- Usage (repo root):
--   lune run tools/fx_schema                 write tools/fx_schema.json from the game's files (kit, Looks, Config)
--   lune run tools/fx_schema --check         exit 1 when tools/fx_schema.json is not what the files give now
--   lune run tools/fx_schema --stdout        print the schema instead of writing it
--   lune run tools/fx_schema --validate <look.luau> [<look.config.luau>]
--                                            check a handoff's Look (and its Config block) against the schema and
--                                            play it on the game's kit under Lune; exit 1 on any error
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local fs = require("@lune/fs")
local process = require("@lune/process")
local Config = require("../src/shared/Config")
local FxKitOpts = require("../src/shared/FxKitOpts")
local FxSchema = require("../tests/FxSchema")

local function usage(code: number)
	print(
		"usage: lune run tools/fx_schema [--check | --stdout | --validate <look.luau> [<look.config.luau>]]"
	)
	process.exit(code)
end

local args = process.args
local mode = args[1]

if mode == nil or mode == "--check" or mode == "--stdout" then
	if #args > 1 then
		usage(2)
	end
	local text = FxSchema.encode(FxSchema.build())
	if mode == "--stdout" then
		print(text)
	elseif mode == "--check" then
		local have = if fs.isFile(FxSchema.OUT) then (fs.readFile(FxSchema.OUT):gsub("\r", "")) else ""
		if have ~= text then
			print(`fx_schema: {FxSchema.OUT} is stale; run lune run tools/fx_schema and commit it`)
			process.exit(1)
		end
		print(`fx_schema: {FxSchema.OUT} current`)
	else
		fs.writeFile(FxSchema.OUT, text)
		print(`fx_schema: wrote {FxSchema.OUT}`)
	end
elseif mode == "--validate" then
	local lookPath, configPath = args[2], args[3]
	if lookPath == nil or #args > 3 then
		usage(2)
	end
	local text = fs.readFile(lookPath)
	local configN: any = nil
	if configPath then
		local name = string.match(text, 'Look%.name%s*=%s*"([^"]+)"')
		if name == nil then
			print(`fx_schema: {lookPath} sets no Look.name, so its Config block can't be named`)
			process.exit(1)
		end
		local got, why = FxSchema.loadConfig(fs.readFile(configPath), name :: string)
		if got == nil then
			print(`fx_schema: {configPath} {why}`)
			process.exit(1)
		end
		configN = got
	end
	local schema = FxSchema.build()
	local textures = FxKitOpts.textures((Config.Anim :: any).Fx.Kit.Textures)
	local report = FxSchema.validate(text, textures, configN, schema.config.hostFallbacks)
	for _, w in report.warnings do
		print(`WARN  {w}`)
	end
	for _, e in report.errors do
		print(`ERROR {e}`)
	end
	if #report.errors > 0 then
		print(`fx_schema: {lookPath}: FAIL ({#report.errors} error(s))`)
		process.exit(1)
	end
	print(`fx_schema: {lookPath} ({report.look}): PASS ({#report.warnings} warning(s))`)
else
	usage(2)
end
