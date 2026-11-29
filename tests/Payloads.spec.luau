--!strict
-- T-079 class I (malformed payloads): every remote handler's pure validator, fed nil, a wrong type, NaN, ±inf, a huge
-- number, a time in the future, a time older than MaxRewind and an extra field. Each row must give a reject or a
-- clamp, never an error (a Lua error in an OnServerEvent handler drops the event but spams the log and can leave a
-- half-updated state).
--
-- Covered here (the pure part of each handler):
--   StillpointPick   target           StillpointMath.pickTarget
--   ActionState      diveDir          DiveMath.validDirection
--   TouchRequest / TechniqueRequest / ServeToss   clientTime   TouchMath.rewindTime (after the handler's finite check)
--   TechniqueRequest slot             TechniqueMath.stillpointReason (after the handler's number / NaN check)
--   TuneRequest      path / value     Tune.isListed / Tune.set
--   SettingsSave     the whole table  SettingsSchema.sanitize
--   TouchRequest     setCharge        TouchMath.parseSetCharge (T-096 part 1)
-- Not here (the checks are inline in a service, no pure validator yet; listed in coord/coder/STATUS.md T-079):
--   TouchRequest parse (TouchService), ServeToss kind / root (ServeService), ActionState booleans / jumpCharge /
--   diveAt (PlayerStateService), TechniqueRequest slot type, PracticeCommand mode, PracticeDummies on.
local serde = require("@lune/serde")
local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local SettingsSchema = require("../src/shared/SettingsSchema")
local StillpointMath = require("../src/shared/StillpointMath")
local TechniqueMath = require("../src/shared/TechniqueMath")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local NAN = 0 / 0
local INF = math.huge
local HUGE = 1e300

type Row = { name: string, value: any }

-- the shared rows for one scalar / vector field
local function rows(vector: boolean): { Row }
	local function v(x: number): any
		return if vector then Vector3.new(x, 0, x) else x
	end
	return {
		{ name = "nil", value = nil },
		{ name = "wrong type (string)", value = "1" },
		{ name = "wrong type (table)", value = { 1, 2, 3 } },
		{ name = "wrong type (bool)", value = true },
		{ name = "wrong type (CFrame)", value = CFrame.new() },
		{ name = "NaN", value = v(NAN) },
		{ name = "+inf", value = v(INF) },
		{ name = "-inf", value = v(-INF) },
		{ name = "huge", value = v(HUGE) },
		{ name = "-huge", value = v(-HUGE) },
	}
end

local function finite(x: number): boolean
	return x == x and math.abs(x) ~= INF
end

local function finiteVector(v: any): boolean
	return typeof(v) == "Vector3" and finite(v.X) and finite(v.Y) and finite(v.Z)
end

-- calls fn, fails the test with `where` on a Lua error
local function noError<T...>(where: string, fn: () -> T...): T...
	local result = table.pack(pcall(fn))
	if not result[1] then
		error(`{where}: raised {result[2]}`, 2)
	end
	return table.unpack(result, 2, result.n)
end

return function(test)
	test("T-079 class I: StillpointPick target (pickTarget) rejects or snaps, never errors", function()
		local cell = Config.Techniques.Stillpoint.CellSize
		local list = rows(true)
		table.insert(list, { name = "far outside the court", value = Vector3.new(-40, 0, 300) })
		table.insert(list, { name = "zero vector", value = Vector3.zero })
		for _, row in list do
			for _, side in { -1, 1 } do
				-- the handler reads payload.target; an extra field in the payload changes nothing
				local payload = { target = row.value, extra = { evil = true } }
				local where = `pick {row.name} side {side}`
				local target, reason = noError(where, function()
					return StillpointMath.pickTarget(payload.target, side, cell)
				end)
				if target then
					expect.truthy(finiteVector(target), where .. ": non-finite target accepted")
				else
					expect.truthy(type(reason) == "string", where .. ": no reason")
				end
			end
		end
		-- every non-Vector3 / non-finite row is "malformed"
		for _, row in rows(true) do
			if row.name ~= "huge" and row.name ~= "-huge" then
				local _, reason = StillpointMath.pickTarget(row.value, -1, cell)
				expect.equal(reason, "malformed", row.name)
			end
		end
	end)

	test(
		"T-079 class I: ActionState diveDir (validDirection) gives nil or a finite flat unit, never errors",
		function()
			local list = rows(true)
			table.insert(list, { name = "zero vector", value = Vector3.zero })
			table.insert(list, { name = "straight up", value = Vector3.new(0, 5, 0) })
			table.insert(list, { name = "tiny", value = Vector3.new(1e-300, 0, 1e-300) })
			for _, row in list do
				local dir = noError(row.name, function()
					return DiveMath.validDirection(row.value)
				end)
				if dir then
					expect.truthy(finiteVector(dir), `{row.name}: non-finite direction {dir}`)
					expect.near(dir.Magnitude, 1, 1e-6, row.name .. ": not a unit")
					expect.near(dir.Y, 0, 1e-9, row.name .. ": not flat")
				end
			end
			for _, name in
				{ "nil", "wrong type (string)", "NaN", "+inf", "-inf", "zero vector", "straight up" }
			do
				for _, row in list do
					if row.name == name then
						expect.equal(DiveMath.validDirection(row.value), nil, name)
					end
				end
			end
		end
	)

	test("T-079 class I: clientTime (rewindTime) clamps into [now - MaxRewind, now]", function()
		local now = 1000
		local rewind = Config.Net.MaxRewind
		local cases: { { name: string, t: number, want: number } } = {
			{ name = "on time", t = now - rewind / 2, want = now - rewind / 2 },
			{ name = "future", t = now + 5, want = now },
			{ name = "older than MaxRewind", t = now - rewind - 5, want = now - rewind },
			{ name = "+inf", t = INF, want = now },
			{ name = "-inf", t = -INF, want = now - rewind },
			{ name = "huge", t = HUGE, want = now },
			{ name = "-huge", t = -HUGE, want = now - rewind },
		}
		for _, c in cases do
			local t = noError(c.name, function()
				return TouchMath.rewindTime(c.t, now)
			end)
			expect.near(t, c.want, 1e-9, c.name)
		end
		-- NaN: the handlers drop it before this (TouchService parse / CheckSpikeContact, ServeService's finite
		-- check); rewindTime itself must not raise and (R-045) returns now, never NaN.
		local tNan = noError("NaN", function()
			return TouchMath.rewindTime(NAN, now)
		end)
		expect.equal(tNan == tNan, true, "NaN clientTime -> a real number")
		expect.equal(tNan, now, "NaN clientTime -> now (no rewind)")
		-- -NaN (another NaN bit pattern) takes the same path.
		local tNegNan = TouchMath.rewindTime(-NAN, now)
		expect.equal(tNegNan, now, "-NaN clientTime -> now")
	end)

	test(
		"T-079 class I: TechniqueRequest slot (stillpointReason) rejects odd numbers as wrong_slot",
		function()
			for _, slot in { 0, 2, -1, 1.5, INF, -INF, HUGE, -HUGE } do
				local reason = noError(tostring(slot), function()
					return TechniqueMath.stillpointReason({
						enabled = true,
						slot = slot,
						cooldownLeft = 0,
						frozen = false,
						contactReason = nil,
					})
				end)
				expect.equal(reason, "wrong_slot", tostring(slot))
			end
		end
	)

	test("T-079 class I: TuneRequest (isListed / set) rejects or clamps, never errors", function()
		local path = "Jump.FloatTime"
		expect.truthy(Tune.isListed(path), "a listed path")
		for _, row in rows(false) do
			expect.equal(
				noError(`isListed {row.name}`, function()
					return Tune.isListed(row.value)
				end),
				false,
				`path {row.name}`
			)
		end
		for _, row in rows(false) do
			local ok, stored = noError(`set {row.name}`, function()
				return Tune.set(path, row.value)
			end)
			if row.name == "huge" or row.name == "-huge" then
				expect.truthy(ok and finite(stored :: number), `{row.name}: clamped`)
			else
				expect.equal(ok, false, `value {row.name}`)
			end
		end
		-- an extra field / unknown path
		expect.equal((Tune.set("Jump.FloatTime.extra", 0.5)), false, "unknown path")
		Tune.resetAll()
	end)

	test("T-079 class I: SettingsSave (sanitize) rejects or cleans, never errors", function()
		local function encode(value: any): string
			return serde.encode("json", value)
		end
		local inputs: { Row } = rows(false)
		table.insert(inputs, { name = "extra field", value = { notASetting = 1, alsoNot = { deep = true } } })
		table.insert(inputs, { name = "NaN inside", value = { Sensitivity = NAN } })
		table.insert(inputs, { name = "inf inside", value = { Sensitivity = INF } })
		table.insert(inputs, { name = "huge inside", value = { Sensitivity = HUGE } })
		table.insert(inputs, { name = "wrong type inside", value = { Sensitivity = "fast", Keybinds = 5 } })
		for _, row in inputs do
			local clean, reason = noError(row.name, function()
				return SettingsSchema.sanitize(row.value, encode)
			end)
			expect.truthy(
				clean ~= nil or type(reason) == "string",
				row.name .. ": neither clean nor a reason"
			)
			if clean then
				expect.equal(clean.notASetting, nil, row.name .. ": extra field kept")
				noError(row.name .. " encode", function()
					return encode(clean)
				end)
			end
		end
	end)

	test(
		"T-096 part 1: TouchRequest setCharge (parseSetCharge): nil = legacy, finite = clamped, else dropped",
		function()
			local expected: { [string]: { ok: boolean, charge: number? } } = {
				["nil"] = { ok = true, charge = nil },
				["wrong type (string)"] = { ok = false },
				["wrong type (table)"] = { ok = false },
				["wrong type (bool)"] = { ok = false },
				["wrong type (CFrame)"] = { ok = false },
				["NaN"] = { ok = false },
				["+inf"] = { ok = false },
				["-inf"] = { ok = false },
				["huge"] = { ok = true, charge = 1 },
				["-huge"] = { ok = true, charge = 0 },
			}
			local list = rows(false)
			table.insert(list, { name = "0", value = 0 })
			table.insert(list, { name = "0.4", value = 0.4 })
			table.insert(list, { name = "1", value = 1 })
			table.insert(list, { name = "1.7", value = 1.7 })
			table.insert(list, { name = "-0.3", value = -0.3 })
			table.insert(list, { name = "vector", value = Vector3.one })
			expected["0"] = { ok = true, charge = 0 }
			expected["0.4"] = { ok = true, charge = 0.4 }
			expected["1"] = { ok = true, charge = 1 }
			expected["1.7"] = { ok = true, charge = 1 }
			expected["-0.3"] = { ok = true, charge = 0 }
			expected["vector"] = { ok = false }
			for _, row in list do
				local ok, charge = noError(row.name, function()
					return TouchMath.parseSetCharge(row.value)
				end)
				local want = expected[row.name]
				expect.truthy(want ~= nil, row.name .. ": no expected row")
				expect.equal(ok, want.ok, row.name .. ": ok")
				expect.equal(charge, want.charge, row.name .. ": charge")
				if charge ~= nil then
					expect.truthy(
						finite(charge) and charge >= 0 and charge <= 1,
						row.name .. ": charge outside 0..1"
					)
				end
			end
		end
	)
end
