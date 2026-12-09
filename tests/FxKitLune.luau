--!strict
-- T-271 (A-283): loads the game's FxKit (src/client/Fx/FxKit.luau, the reference byte for byte) under Lune for the
-- specs. The kit has no require; it reads the Roblox globals Instance, workspace, game, Random and the datatypes. This
-- helper hands it @lune/roblox's (real Instances: property reads / writes, attributes, Parent), a fresh DataModel per
-- load (so each row has its own Workspace and kit), and a seeded Random stand-in (Lune's roblox library has none:
-- NextNumber / NextInteger from an LCG; Studio's Random gives other numbers from the same seed, README §7 item 7).
-- The chunk runs with its own environment table (no fenv calls; only this test chunk loses the fast builtins).
-- Lune instances have no signals: the kit's GetAttributeChangedSignal is pcall'd and it re-reads the attribute at
-- every play (README §7 item 5), so rows set the attribute and then play / call kit.deterministic().

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox") :: any

local FxKitLune = {}

FxKitLune.PATH = "src/client/Fx/FxKit.luau"
FxKitLune.REFERENCE = "docs/art/vfx/fxkit/FxKit.luau"

local Random = {}
Random.__index = Random

function Random.new(seed: number?): any
	return setmetatable({ s = math.floor(seed or 0) % 2147483648 }, Random)
end

function Random:NextNumber(lo: number?, hi: number?): number
	self.s = (self.s * 1103515245 + 12345) % 2147483648
	local u = self.s / 2147483648
	if lo ~= nil and hi ~= nil then
		return lo + (hi - lo) * u
	end
	return u
end

function Random:NextInteger(lo: number, hi: number): number
	return lo + math.floor(self:NextNumber() * (hi - lo + 1))
end

export type Loaded = {
	FxKit: any,
	game: any,
	workspace: any,
	roblox: any,
}

-- A fresh copy of the kit module on a fresh DataModel.
function FxKitLune.load(): Loaded
	local dm = roblox.Instance.new("DataModel")
	local ws = dm:GetService("Workspace")
	local env: { [string]: any } = { game = dm, workspace = ws, Random = Random }
	for k, v in roblox do
		env[k] = v
	end
	local chunk = luau.load(fs.readFile(FxKitLune.PATH), { debugName = FxKitLune.PATH, environment = env })
	return { FxKit = chunk(), game = dm, workspace = ws, roblox = roblox }
end

return FxKitLune
