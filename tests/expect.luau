--!strict
-- Tiny assertion helpers for Lune specs (T-003). Every failure raises an error with a readable message;
-- the runner catches it and reports the test as failed.

local expect = {}

local function fail(message: string?, default: string): never
	error(if message then `{message}: {default}` else default, 3)
end

local function fmt(value: any): string
	if typeof(value) == "Vector3" then
		return `({value.X}, {value.Y}, {value.Z})`
	end
	return tostring(value)
end

function expect.equal(actual: any, expected: any, message: string?)
	if actual ~= expected then
		fail(message, `expected {fmt(expected)}, got {fmt(actual)}`)
	end
end

function expect.near(actual: number, expected: number, eps: number?, message: string?)
	local tolerance = eps or 1e-6
	if type(actual) ~= "number" or math.abs(actual - expected) > tolerance then
		fail(message, `expected {fmt(expected)} ± {tolerance}, got {fmt(actual)}`)
	end
end

function expect.vecNear(actual: Vector3, expected: Vector3, eps: number?, message: string?)
	local tolerance = eps or 1e-6
	if typeof(actual) ~= "Vector3" then
		fail(message, `expected a Vector3, got {typeof(actual)}`)
	end
	local dx = math.abs(actual.X - expected.X)
	local dy = math.abs(actual.Y - expected.Y)
	local dz = math.abs(actual.Z - expected.Z)
	if dx > tolerance or dy > tolerance or dz > tolerance then
		fail(message, `expected {fmt(expected)} ± {tolerance}, got {fmt(actual)}`)
	end
end

function expect.truthy(value: any, message: string?)
	if not value then
		fail(message, `expected a truthy value, got {fmt(value)}`)
	end
end

function expect.throws(fn: () -> (), message: string?)
	local ok = pcall(fn)
	if ok then
		fail(message, "expected function to throw, but it returned normally")
	end
end

return expect
