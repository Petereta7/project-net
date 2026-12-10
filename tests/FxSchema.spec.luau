--!strict
-- T-271 item 4 (Coder C): tools/fx_schema, the Look / Config schema the skill's exporter validates a handoff against
-- (tests/FxSchema).
--  0. tools/fx_schema.json is what the game's files give now (a stale file fails: run `lune run tools/fx_schema`);
--     the text is stable (two builds equal); the kit's sha256 = README's FxKit sha256
--  1. kit: every class of FxKit.CLASSES with its properties in the kit's order; forms from the engine datatypes
--     (Size NumberSequence, EmissionDirection Enum.NormalId with its items, Part.CFrame CFrame, ...); the aliases; the
--     deterministic contract's sets = the README §3 table
--  2. looks.Spike: file sha256 / N sha256 = README's, 654 values, fallback SpikeRows, exactly the Look's 10 texture
--     keys = Config.Anim.Fx.Kit.Textures' keys, N's shape (records, arrays as array<kind>)
--  3. validate: the shipped Look + its Config block as a handoff config file -> no error, the 6 owed uploads warned
--  4. validate refuses a doctored Look, one fault each: a call in N, an empty table in N, N without Seed, os.clock /
--     math.random / Instance.new in code (but not in a comment or string), a property the kit doesn't carry (the
--     play on the kit), an unknown fallback reason, a texture key Config doesn't map, a config block one value off
--  5. checkN / shape / code units: a list mixed with fields, a NaN, "array<mixed>", long comments blanked with lines
--     kept
--
-- Mutants (run by hand, STATUS-C T-271 item 4, .cache/t271i4-mut.py): (m1) form() returns typeof for an enum -> 1;
-- (m2) checkN without the empty-table rule -> 4; (m3) code() keeps comments -> 4; (m4) validate without the play -> 4;
-- (m5) validate ignores the config block -> 4; (m6) build() without the textures list -> 0 / 2.

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Config = require("../src/shared/Config")
local FxKitOpts = require("../src/shared/FxKitOpts")
local FxKitLune = require("./FxKitLune")
local FxSchema = require("./FxSchema")
local expect = require("./expect")

local FX = (Config.Anim :: any).Fx
local LOOK = "src/client/Fx/Looks/Spike.luau"
-- the forbidden clock call as test data, built so the Timing.spec os.clock lint reads this spec as clock-free
local CLOCK_CALL = "os" .. ".clock()"

local function text(path: string): string
	return (fs.readFile(path):gsub("\r", ""))
end

local function readmeSha(pattern: string): string
	local want = string.match(text("docs/art/vfx/fxkit/README.md"), pattern)
	assert(want ~= nil and #want == 64, `README names {pattern}`)
	return want :: string
end

local function textures(): { [string]: string }
	return FxKitOpts.textures(FX.Kit.Textures)
end

local function sub1(s: string, old: string, new: string): string
	local a, b = string.find(s, old, 1, true)
	assert(a ~= nil, `doctor: "{old}" not found`)
	return string.sub(s, 1, a - 1) .. new .. string.sub(s, (b :: number) + 1)
end

local function hasMatch(list: { string }, needle: string): boolean
	for _, s in list do
		if string.find(s, needle, 1, true) then
			return true
		end
	end
	return false
end

-- The handoff's look/Spike.config.luau shape: the Look's own N block as one assignment.
local function configText(look: string): string
	local block = assert(FxSchema.nBlock(look))
	return (string.gsub(block, "^%s*local N%s*=", "Config.Anim.Fx.Looks.Spike =", 1))
end

return function(test: any)
	local schema = FxSchema.build()

	test("0. tools/fx_schema.json is current and stable; kit sha = README", function()
		local want = FxSchema.encode(schema)
		expect.equal(want, FxSchema.encode(FxSchema.build()), "two builds give the same text")
		expect.truthy(fs.isFile(FxSchema.OUT), `{FxSchema.OUT} committed`)
		expect.equal(text(FxSchema.OUT), want, `{FxSchema.OUT} is current (run: lune run tools/fx_schema)`)
		expect.equal(schema.format, "net-fx-schema/1")
		expect.equal(schema.kit.sha256, readmeSha("`FxKit%.luau` sha256 `(%x+)`"), "the kit is the reference")
	end)

	test("1. kit: CLASSES in order with engine forms, aliases, the deterministic sets", function()
		local L = FxKitLune.load()
		local n = 0
		for class, list in L.FxKit.CLASSES do
			n += 1
			local got = schema.kit.classes[class]
			expect.truthy(got ~= nil, `class {class}`)
			expect.equal(#got, #list, `{class}: every listed property`)
			for i, prop in list do
				expect.equal(got[i].name, prop, `{class}[{i}] in the kit's order`)
				expect.truthy(got[i].form ~= "unreadable", `{class}.{prop} readable`)
			end
		end
		local m = 0
		for _ in schema.kit.classes do
			m += 1
		end
		expect.equal(m, n, "no class the kit doesn't have")
		local function form(class: string, prop: string): any
			for _, e in schema.kit.classes[class] do
				if e.name == prop then
					return e
				end
			end
			return nil
		end
		expect.equal(form("ParticleEmitter", "Size").form, "NumberSequence")
		expect.equal(form("ParticleEmitter", "Color").form, "ColorSequence")
		expect.equal(form("ParticleEmitter", "Lifetime").form, "NumberRange")
		expect.equal(form("ParticleEmitter", "SpreadAngle").form, "Vector2")
		expect.equal(form("ParticleEmitter", "Acceleration").form, "Vector3")
		expect.equal(form("ParticleEmitter", "ZOffset").form, "number")
		expect.equal(form("ParticleEmitter", "Texture").form, "string")
		local dir = form("ParticleEmitter", "EmissionDirection")
		expect.equal(dir.form, "Enum.NormalId")
		expect.truthy(
			table.find(dir.items, "Top") ~= nil and table.find(dir.items, "Back") ~= nil,
			"NormalId items"
		)
		expect.equal(form("Part", "CFrame").form, "CFrame")
		expect.equal(form("Part", "Material").form, "Enum.Material")
		expect.equal(form("PointLight", "Color").form, "Color3")
		expect.equal(
			serde.encode("json", schema.kit.aliases.Part),
			serde.encode("json", { "Orientation", "Position" })
		)
		local det = schema.kit.deterministic
		expect.equal(
			table.concat(det.rangeToMidpoint, ","),
			"FlipbookFramerate,Lifetime,RotSpeed,Rotation,Speed",
			"README §3 ranges"
		)
		expect.equal(
			table.concat(det.envelopeToZero, ","),
			"Size,Squash,Transparency",
			"README §3 envelopes"
		)
		expect.equal(det.attribute, "NetFxDeterministic")
		expect.equal(det.ack, "NetFxDeterministicAck")
	end)

	test("2. looks.Spike: shas = README, 654 values, fallback, texture keys, N shape", function()
		local s = schema.looks.Spike
		expect.truthy(s ~= nil, "Spike registered")
		expect.equal(s.sha256, readmeSha("`looks/Spike%.luau` sha256 `(%x+)`"), "Look sha256")
		expect.equal(s.nSha256, readmeSha("N canonical\n?%s*sha256 `(%x+)`"), "N canonical sha256")
		expect.equal(s.nSha256, serde.hash("sha256", FxKitOpts.canonical(FX.Looks.Spike)), "= Config's N")
		expect.equal(s.values, 654, "README: 654 values")
		expect.equal(s.fallback.name, "SpikeRows")
		expect.equal(s.config, "Config.Anim.Fx.Looks.Spike")
		local keys = {}
		for k in FX.Kit.Textures do
			table.insert(keys, k)
		end
		table.sort(keys)
		expect.equal(table.concat(s.textures, ","), table.concat(keys, ","), "the Look's keys = Config's map")
		expect.equal(#s.textures, 10)
		expect.equal(s.n.Seed, "number")
		expect.equal(s.n.Back.Tex, "string")
		expect.equal(s.n.Back.Size, "array<array<number>>")
		expect.equal(s.n.Core.SizeCurve, "array<number>")
		expect.equal(table.concat(schema.config.hostFallbacks, ","), "SpikeRows")
	end)

	test("3. validate: the shipped Look and its Config block pass; owed uploads are warnings", function()
		local look = text(LOOK)
		local cfg = assert(FxSchema.loadConfig(configText(look), "Spike"))
		expect.equal(FxKitOpts.canonical(cfg), FxKitOpts.canonical(FX.Looks.Spike), "config file = Config")
		local r = FxSchema.validate(look, textures(), cfg, schema.config.hostFallbacks)
		expect.equal(#r.errors, 0, table.concat(r.errors, " | "))
		expect.equal(r.look, "Spike")
		local owed = 0
		for k, id in textures() do
			if id == "" then
				owed += 1
				expect.truthy(hasMatch(r.warnings, `texture "{k}"`), `{k} warned`)
			end
		end
		expect.equal(owed, 6, "the 6 library sheets")
	end)

	test("4. validate refuses one fault at a time", function()
		local look = text(LOOK)
		local cfg = assert(FxSchema.loadConfig(configText(look), "Spike"))
		local hosts = schema.config.hostFallbacks
		local cases = {
			{
				"a call in N",
				sub1(look, "Seed = 7,", "Seed = math.floor(7.5),"),
				"N: the N block is not values only",
			},
			{
				"an empty table in N",
				sub1(look, "Seed = 7,", "Seed = 7, Empty = {},"),
				"N.Empty: an empty table",
			},
			{ "N without Seed", sub1(look, "Seed = 7,", ""), "N.Seed: missing" },
			{
				"os.clock in code",
				sub1(
					look,
					"local function clamp01",
					"local _t = " .. CLOCK_CALL .. "\nlocal function clamp01"
				),
				"forbidden: line",
			},
			{
				"math.random in code",
				sub1(look, "local function clamp01", "local _r = math.random()\nlocal function clamp01"),
				"math.random",
			},
			{
				"Instance.new in code",
				sub1(
					look,
					"local function clamp01",
					'local _p = Instance.new("Part")\nlocal function clamp01'
				),
				"Instance.new",
			},
			{
				"a property the kit doesn't carry",
				sub1(look, "LightEmission = S.LightEmission,", "LightEmision = S.LightEmission,"),
				"LightEmision",
			},
			{
				"an unknown fallback reason",
				sub1(look, '"ReduceMotion", "LowQuality" }', '"ReduceMotion", "Sometimes" }'),
				'"Sometimes"',
			},
			{ "an unmapped texture key", sub1(look, 'Tex = "star"', 'Tex = "nostar"'), 'texture "nostar"' },
		}
		for _, c in cases do
			local r = FxSchema.validate(c[2], textures(), nil, hosts)
			expect.truthy(#r.errors > 0, `{c[1]}: refused`)
			expect.truthy(hasMatch(r.errors, c[3]), `{c[1]}: names it ({table.concat(r.errors, " | ")})`)
		end
		-- the same calls in a comment or a string are fine
		local quiet = sub1(
			look,
			"local function clamp01",
			"-- "
				.. CLOCK_CALL
				.. ' math.random Instance.new\nlocal _s = "RunService:Connect("\nlocal function clamp01'
		)
		local r = FxSchema.validate(quiet, textures(), nil, hosts)
		expect.equal(#r.errors, 0, `comment / string only: {table.concat(r.errors, " | ")}`)
		-- a config block one value off
		local off = table.clone(cfg)
		off.Seed = 8
		local r2 = FxSchema.validate(look, textures(), off, hosts)
		expect.truthy(
			hasMatch(r2.errors, "config: the config block is not the Look's N"),
			"config one value off"
		)
	end)

	test("5. checkN / shape / code units", function()
		expect.truthy(
			#FxSchema.checkN({ Seed = 1, Done = 1, A = { 1, 2, x = 3 } }) == 1,
			"a list mixed with fields"
		)
		expect.truthy(
			hasMatch(FxSchema.checkN({ Seed = 0 / 0, Done = 1 }), "N.Seed: not a finite number"),
			"NaN"
		)
		expect.equal(#FxSchema.checkN({ Seed = 1, Done = 1, A = { { 1, 2 }, { 3 } }, B = "x", C = true }), 0)
		expect.equal(FxSchema.shape({ 1, "a" }), "array<mixed>")
		expect.equal(FxSchema.shape({ { a = 1 } }), "array<record>")
		local src = "a --[==[ os.clock\nRunService ]==] b\n'x\\'os.clock' c"
		local code = FxSchema.code(src)
		expect.equal(#code, #src, "lengths kept")
		expect.equal(select(2, string.gsub(code, "\n", "")), 2, "lines kept")
		expect.truthy(string.find(code, "os.clock", 1, true) == nil, "comment + string blanked")
		expect.truthy(
			string.find(code, "a ", 1, true) == 1 and string.find(code, " b", 1, true) ~= nil,
			"code kept"
		)
	end)
end
