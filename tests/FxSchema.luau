--!strict
-- T-271 item 4 (Coder C): the Look / Config schema the skill's exporter validates a handoff against, built from the
-- game's own files so it can never disagree with them:
--   * kit:    src/client/Fx/FxKit.luau (the reference byte for byte): its sha256, FxKit.CLASSES with each property's
--             value form (read from a fresh @lune/roblox instance: "number", "Vector3", "Enum.NormalId", ...; enum
--             properties list their item names), FxKit.ALIASES, the deterministic contract's property sets, the tag
--             that mutes a layer (`flash`), the instance kinds, the snapshot / props formats (README §2-§4).
--   * look:   what a Look module must be (README §1): name / N / build / fallback, the N:BEGIN / N:END markers, N's
--             value kinds (numbers, booleans, strings, tables; no empty table; Seed / Done numbers), the texture key
--             field `Tex`, the fallback reasons the kit knows, the calls a Look may not make (net_lint's list).
--   * config: where the game keeps the numbers and ids (Config.Anim.Fx.Looks.<Name>, Config.Anim.Fx.Kit.Textures,
--             Config.Anim.Fx.Deterministic) and the canonical text the 1:1 hash is taken over (FxKitOpts.canonical).
--   * looks:  every registered Look (src/client/Fx/Looks/*.luau): file sha256, N canonical sha256, value count,
--             fallback, texture keys (keys only: the upload state lives in Config and changes without a handoff),
--             and N's shape (each field's kind; arrays as array<kind>).
-- tools/fx_schema writes it to tools/fx_schema.json (tests/FxSchema.spec keeps the committed file current) and
-- validates a handoff (`--validate <look.luau> [<config.luau>]`): FxSchema.validate below, which also plays the Look
-- on the game's kit under Lune (every property it sets must be in CLASSES; it must end by N.Done).

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")
local FxKitOpts = require("../src/shared/FxKitOpts")
local FxKitLune = require("./FxKitLune")

local FxSchema = {}

FxSchema.FORMAT = "net-fx-schema/1"
FxSchema.OUT = "tools/fx_schema.json"
FxSchema.LOOKS_DIR = "src/client/Fx/Looks"
FxSchema.KIT = "src/client/Fx/FxKit.luau"
FxSchema.N_BEGIN = "-- N:BEGIN"
FxSchema.N_END = "-- N:END"
FxSchema.TEX_FIELD = "Tex"
FxSchema.FALLBACK_WHEN = { "LowQuality", "ReduceMotion" } -- the kit's two fallback reasons (README §2 item 5)
-- README §1: a Look never makes instances, never reads a clock, never hooks RunService and never draws randomness
-- outside the kit (the skill's net_lint.py refuses it). Matched outside comments and strings.
FxSchema.FORBIDDEN = {
	{ token = "Instance.new", why = "instances come from kit.emitter / beam / part / light / attachment" },
	{ token = "os.clock", why = "time is update(e) / ctx.clock()" },
	{ token = "os.time", why = "time is update(e) / ctx.clock()" },
	{ token = "tick(", why = "time is update(e) / ctx.clock()" },
	{ token = "RunService", why = "the kit steps every play" },
	{ token = ":Connect(", why = "the kit steps every play" },
	{ token = "math.random", why = "randomness is kit.rand / randInt / range / spread" },
	{ token = "Random.new", why = "randomness is kit.rand / randInt / range / spread" },
	{ token = "require(", why = "a Look is handed its kit; the same file runs in the lab" },
	{ token = "task.", why = "beats are kit.onBeat; the kit's clock is the only clock" },
	{ token = "game:", why = "a Look reads only ctx / kit / Look.N" },
	{ token = "workspace", why = "a Look reads only ctx / kit / Look.N" },
}

-- ======================================================================================== sorted JSON (stable text)

local function encodeNumber(x: number): string
	if x == math.floor(x) and math.abs(x) < 1e15 then
		return string.format("%d", x)
	end
	return string.format("%.10g", x)
end

local function encode(v: any, indent: string): string
	local t = type(v)
	if t == "number" then
		return encodeNumber(v)
	elseif t == "boolean" then
		return if v then "true" else "false"
	elseif t == "string" then
		return serde.encode("json", v)
	elseif v == nil then
		return "null"
	end
	local inner = indent .. "  "
	local parts = {}
	if #v > 0 then
		local flat = true
		for _, x in ipairs(v) do
			if type(x) == "table" then
				flat = false
			end
		end
		for i, x in ipairs(v) do
			parts[i] = encode(x, inner)
		end
		if flat then
			return "[" .. table.concat(parts, ", ") .. "]"
		end
		return "[\n" .. inner .. table.concat(parts, ",\n" .. inner) .. "\n" .. indent .. "]"
	end
	local keys = {}
	for k in pairs(v) do
		table.insert(keys, k)
	end
	if #keys == 0 then
		return "{}"
	end
	table.sort(keys)
	local flat = true
	for i, k in ipairs(keys) do
		parts[i] = serde.encode("json", k) .. ": " .. encode(v[k], inner)
		if type(v[k]) == "table" then
			flat = false
		end
	end
	local line = "{ " .. table.concat(parts, ", ") .. " }"
	if flat and #line <= 100 then
		return line
	end
	return "{\n" .. inner .. table.concat(parts, ",\n" .. inner) .. "\n" .. indent .. "}"
end

-- Sorted keys, 2-space indent, arrays of scalars on one line, LF endings, a final newline: the same text every run.
function FxSchema.encode(v: any): string
	return encode(v, "") .. "\n"
end

-- ============================================================================================== value forms + N kinds

-- The form a Look writes for a property, from the engine default's datatype ("Enum.<EnumType>" for an enum).
function FxSchema.form(v: any): string
	local t = typeof(v)
	if t == "EnumItem" then
		return tostring((v :: any).EnumType) -- "Enum.NormalId"
	end
	return t
end

local function scalarKind(v: any): string
	local t = type(v)
	if t == "table" then
		return "table"
	end
	return t
end

-- N's shape: a field's kind ("number" / "boolean" / "string"), a record's fields, or "array<kind>" for a list
-- (the elements' kinds merged; "array<mixed>" when they differ). Lengths are not part of the shape.
function FxSchema.shape(v: any): any
	if type(v) ~= "table" then
		return scalarKind(v)
	end
	if #v > 0 then
		local kind: string? = nil
		for _, x in ipairs(v) do
			local s = FxSchema.shape(x)
			local k = if type(s) == "string" then s else "record"
			if kind == nil then
				kind = k
			elseif kind ~= k then
				kind = "mixed"
			end
		end
		return `array<{kind}>`
	end
	local out = {}
	for k, x in pairs(v) do
		out[k] = FxSchema.shape(x)
	end
	return out
end

local function countValues(v: any): number
	if type(v) ~= "table" then
		return 1
	end
	local n = 0
	for _, x in pairs(v) do
		n += countValues(x)
	end
	return n
end
FxSchema.countValues = countValues

-- Every problem with N's values (README §1: values only; FxKitOpts.canonical: no empty table, string keys or a list).
function FxSchema.checkN(N: any): { string }
	local errs = {}
	local function walk(v: any, path: string)
		local t = type(v)
		if t == "number" then
			if v ~= v or v == math.huge or v == -math.huge then
				table.insert(errs, `{path}: not a finite number`)
			end
			return
		elseif t == "boolean" or t == "string" then
			return
		elseif t ~= "table" then
			table.insert(errs, `{path}: a {t} (N holds numbers, booleans, strings and tables only)`)
			return
		end
		if next(v) == nil then
			table.insert(errs, `{path}: an empty table (the canonical hash has no form for it)`)
			return
		end
		local n = #v
		for k, x in pairs(v) do
			if n > 0 then
				if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
					table.insert(errs, `{path}: mixes a list and named fields`)
					return
				end
				walk(x, `{path}[{k}]`)
			elseif type(k) ~= "string" then
				table.insert(errs, `{path}: a {type(k)} key (named fields only)`)
			else
				walk(x, `{path}.{k}`)
			end
		end
	end
	walk(N, "N")
	if type(N) == "table" then
		for _, k in { "Seed", "Done" } do
			if type(N[k]) ~= "number" then
				table.insert(errs, `N.{k}: missing (a number)`)
			end
		end
	end
	return errs
end

function FxSchema.texKeys(v: any, out: { [string]: boolean }?): { [string]: boolean }
	local acc = out or {}
	if type(v) == "table" then
		for k, x in pairs(v) do
			if k == FxSchema.TEX_FIELD and type(x) == "string" then
				acc[x] = true
			else
				FxSchema.texKeys(x, acc)
			end
		end
	end
	return acc
end

local function sortedKeys(set: { [string]: any }): { string }
	local list = {}
	for k in pairs(set) do
		table.insert(list, k)
	end
	table.sort(list)
	return list
end

-- ======================================================================================================= Look source

local function normalize(text: string): string
	return (text:gsub("\r", ""))
end

-- The N block's text (between the markers), or nil + why.
function FxSchema.nBlock(text: string): (string?, string?)
	local src = normalize(text)
	local a = string.find(src, FxSchema.N_BEGIN, 1, true)
	local b = string.find(src, FxSchema.N_END, 1, true)
	if a == nil or b == nil or b < a then
		return nil, `no {FxSchema.N_BEGIN} .. {FxSchema.N_END} block`
	end
	local lineEnd = string.find(src, "\n", a, true) or a
	return string.sub(src, lineEnd + 1, b - 1), nil
end

-- N from its block alone, in an empty environment: any call or global read fails (values only, README §1).
function FxSchema.loadN(text: string): (any, string?)
	local block, why = FxSchema.nBlock(text)
	if block == nil then
		return nil, why
	end
	if not string.match(block, "^%s*local N%s*=") then
		return nil, "the N block does not start with `local N =`"
	end
	local ok, chunkOrErr = pcall(
		luau.load,
		block .. "\nreturn N\n",
		{ debugName = "N", environment = {}, injectGlobals = false }
	)
	if not ok then
		return nil, `the N block does not compile: {chunkOrErr}`
	end
	local ok2, N = pcall(chunkOrErr :: any)
	if not ok2 then
		return nil, `the N block is not values only: {N}`
	end
	return N, nil
end

-- A handoff's look/<Name>.config.luau (`Config.Anim.Fx.Looks.<Name> = { ... }`), evaluated with nothing else in
-- scope: the assigned table, or nil + why.
function FxSchema.loadConfig(text: string, name: string): (any, string?)
	local cfg = { Anim = { Fx = { Looks = {} } } }
	local ok, chunk = pcall(
		luau.load,
		normalize(text),
		{ debugName = "config", environment = { Config = cfg }, injectGlobals = false }
	)
	if not ok then
		return nil, `does not compile: {chunk}`
	end
	local ok2, e = pcall(chunk :: any)
	if not ok2 then
		return nil, `is not values only: {e}`
	end
	local got = (cfg.Anim.Fx.Looks :: any)[name]
	if type(got) ~= "table" then
		return nil, `assigns no Config.Anim.Fx.Looks.{name}`
	end
	return got, nil
end

-- The source with comments and string contents blanked (lengths kept), for the forbidden-call scan.
function FxSchema.code(text: string): string
	local src = normalize(text)
	local out = {}
	local i, n = 1, #src
	while i <= n do
		local c = string.sub(src, i, i)
		local two = string.sub(src, i, i + 1)
		if two == "--" then
			local long = string.match(src, "^%-%-%[(=*)%[", i)
			local stop: number
			if long then
				local _, e = string.find(src, "]" .. long .. "]", i, true)
				stop = e or n
			else
				stop = (string.find(src, "\n", i, true) or n + 1) - 1
			end
			table.insert(out, (string.gsub(string.sub(src, i, stop), "[^\n]", " ")))
			i = stop + 1
		elseif c == '"' or c == "'" or c == "`" then
			local j = i + 1
			while j <= n do
				local d = string.sub(src, j, j)
				if d == "\\" then
					j += 2
				elseif d == c or d == "\n" then
					break
				else
					j += 1
				end
			end
			table.insert(out, c .. string.rep(" ", math.max(0, math.min(j, n) - i - 1)) .. c)
			i = j + 1
		else
			table.insert(out, c)
			i += 1
		end
	end
	return table.concat(out)
end

function FxSchema.forbidden(text: string): { string }
	local code = FxSchema.code(text)
	local errs = {}
	for _, f in FxSchema.FORBIDDEN do
		local at = string.find(code, f.token, 1, true)
		if at then
			local line = select(2, string.gsub(string.sub(code, 1, at), "\n", "")) + 1
			table.insert(errs, `line {line}: {f.token} ({f.why})`)
		end
	end
	return errs
end

-- The Look file as a module on a kit's Lune environment (no require in it; Roblox datatypes from @lune/roblox).
function FxSchema.loadLook(L: any, text: string, name: string): (any, string?)
	local env: { [string]: any } = { game = L.game, workspace = L.workspace }
	for k, v in L.roblox do
		env[k] = v
	end
	local ok, chunk = pcall(luau.load, text, { debugName = name, environment = env })
	if not ok then
		return nil, `does not compile: {chunk}`
	end
	local ok2, look = pcall(chunk :: any)
	if not ok2 then
		return nil, `errors when required: {look}`
	end
	return look, nil
end

-- ============================================================================================================ build

local function kitSchema(): any
	local L = FxKitLune.load()
	local roblox = L.roblox
	local classes = {}
	for class, list in L.FxKit.CLASSES do
		local inst = roblox.Instance.new(class)
		local props = {}
		for _, prop in list do
			local entry: { [string]: any } = { name = prop }
			local ok, v = pcall(function()
				return inst[prop]
			end)
			if ok then
				entry.form = FxSchema.form(v)
				if typeof(v) == "EnumItem" then
					local items = {}
					for _, item in (v :: any).EnumType:GetEnumItems() do
						table.insert(items, item.Name)
					end
					table.sort(items)
					entry.items = items
				end
			else
				entry.form = "unreadable"
			end
			table.insert(props, entry)
		end
		classes[class] = props -- the kit's own order (Part: Shape before Size)
	end
	local aliases = {}
	for class, set in L.FxKit.ALIASES do
		aliases[class] = sortedKeys(set)
	end
	return {
		file = FxSchema.KIT,
		sha256 = serde.hash("sha256", fs.readFile(FxSchema.KIT)),
		classes = classes,
		aliases = aliases,
		kinds = {
			emitter = "ParticleEmitter",
			beam = "Beam",
			part = "Part",
			light = { "PointLight", "SpotLight", "SurfaceLight" },
			attachment = "Attachment",
		},
		tags = { flash = "acquired but not drawn when the viewer's flash is off or the FlashGate refuses" },
		deterministic = {
			attribute = "NetFxDeterministic",
			ack = "NetFxDeterministicAck",
			rangeToMidpoint = { "FlipbookFramerate", "Lifetime", "RotSpeed", "Rotation", "Speed" },
			envelopeToZero = { "Size", "Squash", "Transparency" },
			spreadToZero = "SpreadAngle",
			startRandomOff = "FlipbookStartRandom",
		},
		valueForms = {
			number = "number",
			boolean = "boolean",
			string = "string",
			EnumItem = '"Enum.<EnumType>.<Item>"',
			Vector3 = "[x, y, z]",
			Vector2 = "[x, y]",
			Color3 = "[r, g, b] (0..255)",
			CFrame = "12 numbers",
			NumberRange = '{"min", "max"}',
			NumberSequence = "[[time, value, envelope], ...]",
			ColorSequence = "[[time, r, g, b], ...]",
		},
		snapshotFormat = "net-fxkit-props/1",
		propsFormat = "net-props/1",
	}
end

local function lookEntry(path: string): any
	local bytes = fs.readFile(path)
	local L = FxKitLune.load()
	local look, why = FxSchema.loadLook(L, normalize(bytes), path)
	assert(look ~= nil, `{path}: {why}`)
	local N = look.N
	local textures = sortedKeys(FxSchema.texKeys(N))
	return {
		file = path,
		sha256 = serde.hash("sha256", bytes),
		nSha256 = serde.hash("sha256", FxKitOpts.canonical(N)),
		values = countValues(N),
		fallback = look.fallback,
		textures = textures,
		n = FxSchema.shape(N),
		config = `Config.Anim.Fx.Looks.{look.name}`,
	}
end

-- The whole schema (a Lua table; FxSchema.encode gives the committed text).
function FxSchema.build(): any
	local looks = {}
	local fallbacks: { [string]: boolean } = {}
	for _, entry in fs.readDir(FxSchema.LOOKS_DIR) do
		local name = string.match(entry, "^(.+)%.luau$")
		if name then
			local e = lookEntry(`{FxSchema.LOOKS_DIR}/{entry}`)
			looks[name] = e
			if type(e.fallback) == "table" and type(e.fallback.name) == "string" then
				fallbacks[e.fallback.name] = true
			end
		end
	end
	return {
		format = FxSchema.FORMAT,
		readme = "docs/art/vfx/fxkit/README.md",
		kit = kitSchema(),
		look = {
			dir = FxSchema.LOOKS_DIR,
			fields = { name = "string", N = "table", build = "function", fallback = "table?" },
			fallback = { fields = { name = "string", when = "array<string>" }, when = FxSchema.FALLBACK_WHEN },
			n = {
				markers = { FxSchema.N_BEGIN, FxSchema.N_END },
				first = "local N =",
				required = { Seed = "number", Done = "number" },
				kinds = { "boolean", "number", "string", "table" },
				emptyTable = false,
				textureField = FxSchema.TEX_FIELD,
			},
			forbidden = (function()
				local list = {}
				for _, f in FxSchema.FORBIDDEN do
					table.insert(list, f.token)
				end
				return list
			end)(),
		},
		config = {
			looks = "Config.Anim.Fx.Looks.<Name>",
			textures = "Config.Anim.Fx.Kit.Textures",
			deterministic = "Config.Anim.Fx.Deterministic",
			canonical = "FxKitOpts.canonical (README §5: numbers %.10g, sorted keys, lists in order)",
			hostFallbacks = sortedKeys(fallbacks),
		},
		looks = looks,
	}
end

-- ========================================================================================================= validate

export type Report = { errors: { string }, warnings: { string }, look: string? }

-- A handoff's Look against the schema: N values only and complete, no forbidden call, a known fallback, every
-- texture key mapped in `textures` (Config.Anim.Fx.Kit.Textures; "" = owed upload is a warning), and the Look played
-- on the game's kit under Lune (every property it sets is in CLASSES, it ends by N.Done, nothing is made after
-- prewarm). `configN` (the handoff's look/<Name>.config.luau, evaluated) must equal the file's N canonically.
function FxSchema.validate(
	text: string,
	textures: { [string]: string },
	configN: any?,
	hostFallbacks: { string }
): Report
	local report: Report = { errors = {}, warnings = {}, look = nil }
	local function err(s: string)
		table.insert(report.errors, s)
	end
	local src = normalize(text)

	local N, why = FxSchema.loadN(src)
	if N == nil then
		err(`N: {why}`)
	else
		for _, e in FxSchema.checkN(N) do
			err(e)
		end
	end
	for _, e in FxSchema.forbidden(src) do
		err(`forbidden: {e}`)
	end

	local L = FxKitLune.load()
	local look, lwhy = FxSchema.loadLook(L, src, "look")
	if look == nil then
		err(`Look: {lwhy}`)
		return report
	end
	if type(look) ~= "table" then
		err("Look: the module does not return a table")
		return report
	end
	report.look = if type(look.name) == "string" then look.name else nil
	if type(look.name) ~= "string" or look.name == "" then
		err("Look.name: missing (a string)")
	end
	if type(look.build) ~= "function" then
		err("Look.build: missing (a function)")
	end
	if type(look.N) ~= "table" then
		err("Look.N: missing (the N table)")
	elseif N ~= nil and FxKitOpts.canonical(look.N) ~= FxKitOpts.canonical(N) then
		err("Look.N is not the N block")
	end
	local fb = look.fallback
	if fb ~= nil then
		if type(fb) ~= "table" or type(fb.name) ~= "string" then
			err("Look.fallback: needs a name")
		else
			if not table.find(hostFallbacks, fb.name) then
				table.insert(
					report.warnings,
					`Look.fallback "{fb.name}": no host fallback of that name yet (the game must add it)`
				)
			end
			if fb.when ~= nil then
				if type(fb.when) ~= "table" then
					err("Look.fallback.when: a list")
				else
					for _, w in fb.when do
						if not table.find(FxSchema.FALLBACK_WHEN, w) then
							err(
								`Look.fallback.when: "{w}" (the kit knows {table.concat(
									FxSchema.FALLBACK_WHEN,
									", "
								)})`
							)
						end
					end
				end
			end
		end
	end
	if configN ~= nil and N ~= nil and FxKitOpts.canonical(configN) ~= FxKitOpts.canonical(N) then
		err("config: the config block is not the Look's N (canonical text differs)")
	end
	if N ~= nil then
		for _, key in sortedKeys(FxSchema.texKeys(N)) do
			local id = textures[key]
			if id == nil then
				err(`texture "{key}": no Config.Anim.Fx.Kit.Textures entry`)
			elseif id == "" then
				table.insert(report.warnings, `texture "{key}": not uploaded yet (the layer is skipped)`)
			end
		end
	end
	if #report.errors > 0 or type(look.build) ~= "function" then
		return report
	end

	-- Play it on the game's kit: a hard spike through a side camera at 60 fps, deterministic.
	local now = 100
	local ok, perr = pcall(function()
		-- every layer builds: an owed upload ("") plays on a stand-in id, so its bag is checked against CLASSES too
		local playTex: { [string]: string } = {}
		for key, id in textures do
			playTex[key] = if id == "" then "rbxassetid://0" else id
		end
		local kit = L.FxKit.new({
			textures = playTex,
			deterministic = true,
			now = function(): number
				return now
			end,
			camera = function(): CFrame
				return L.roblox.CFrame.new(-20, 8, 2)
			end,
			emit = function(_em: any, _n: number) end,
		})
		kit.prewarm(look, 1)
		local warm = kit.stats().created
		local contact = L.roblox.Vector3.new(-4, 11, 2)
		local velocity = L.roblox.Vector3.new(70, -30, 8)
		local id, res = kit.play(look, { contact = contact, velocity = velocity, own = true })
		if id == nil then
			error(`kit.play: {res}`)
		end
		local done = if type(look.N.Done) == "number" then look.N.Done else 1
		local frames = 0
		while kit.stats().live > 0 do
			frames += 1
			now += 1 / 60
			kit.step()
			if frames > math.ceil(done * 60) + 2 then
				error(`still live after {frames} frames (N.Done {done})`)
			end
		end
		if kit.stats().created ~= warm then
			error(`made {kit.stats().created - warm} instance(s) after prewarm`)
		end
		local snap = serde.decode("json", kit.snapshot())
		for class, list in snap.skipped or {} do
			table.insert(report.warnings, `kit skipped {class}: {table.concat(list, ", ")}`)
		end
	end)
	if not ok then
		err(`play: {perr}`)
	end
	return report
end

return FxSchema
