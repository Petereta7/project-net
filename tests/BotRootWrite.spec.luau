--!strict
-- T-139 suspect 5 (server half): BotService writes a bot's root CFrame only when its pos / facing changed since that
-- root's last write (BotRootWrite + BotService.writeRoot). Rows:
--   1. take: first write, unchanged -> skip, pos change, facing-only change, always, NaN.
--   2. A scripted frame sequence (rest, walk, turn on the spot, rest, placement to the same / another spot, swap, debug
--      place, rest) for 3 bodies: after every frame each root equals the always-write reference's, and there is no
--      write in a frame whose pos / facing are unchanged since the last write.
--   3. Source: BotService has exactly one root CFrame assignment (inside writeRoot), `finish` calls writeRoot(b, false),
--      the creation / swap / placement / debug sites call writeRoot(..., true), and every body gets a fresh memo.

local fs = require("@lune/fs")
local BotRootWrite = require("../src/shared/BotRootWrite")
local expect = require("./expect")

-- BotService.rootCF without the flatUnit / netFacing fallback (the facings below are flat and non-zero).
local function rootCF(pos: Vector3, facing: Vector3): CFrame
	return CFrame.lookAt(pos, pos + facing.Unit)
end

local function strip(src: string): string
	return (string.gsub(string.gsub(src, "%-%-[^\n]*", ""), "%s+", " "))
end

local function count(hay: string, needle: string): number
	local n, from = 0, 1
	while true do
		local s, e = string.find(hay, needle, from, true)
		if not s then
			return n
		end
		n += 1
		from = e + 1
	end
end

return function(test)
	test("T-139 suspect 5: take writes first / on change / always, skips the same pair", function()
		local m = BotRootWrite.new()
		local p, f = Vector3.new(10, 3, 4), Vector3.new(-1, 0, 0)
		expect.equal(BotRootWrite.take(m, p, f, false), true) -- first write
		expect.equal(BotRootWrite.take(m, p, f, false), false) -- at rest
		expect.equal(BotRootWrite.take(m, Vector3.new(10, 3, 4), Vector3.new(-1, 0, 0), false), false) -- equal values
		expect.equal(BotRootWrite.take(m, Vector3.new(10, 3, 4.000001), f, false), true) -- tiny move
		expect.equal(
			BotRootWrite.take(m, Vector3.new(10, 3, 4.000001), Vector3.new(-1, 0, 1e-9), false),
			true
		) -- turn only
		expect.equal(BotRootWrite.take(m, Vector3.new(10, 3, 4.000001), Vector3.new(-1, 0, 1e-9), true), true) -- always
		local nan = Vector3.new(0 / 0, 3, 0)
		expect.equal(BotRootWrite.take(m, nan, f, false), true)
		expect.equal(BotRootWrite.take(m, nan, f, false), true) -- NaN never equals itself: written as before
	end)

	test(
		"T-139 suspect 5: scripted frames - every root equals the always-write reference, no write at rest",
		function()
			type Fake = { CFrame: CFrame?, writes: number }
			type B = { pos: Vector3, facing: Vector3, root: Fake, ref: Fake, rootMemo: BotRootWrite.Memo }
			local function body(x: number, z: number, side: number): B
				return {
					pos = Vector3.new(x, 3, z),
					facing = Vector3.new(-side, 0, 0),
					root = { CFrame = nil, writes = 0 },
					ref = { CFrame = nil, writes = 0 },
					rootMemo = BotRootWrite.new(),
				}
			end
			local function write(b: B, always: boolean)
				if BotRootWrite.take(b.rootMemo, b.pos, b.facing, always) then
					b.root.CFrame = rootCF(b.pos, b.facing)
					b.root.writes += 1
				end
				b.ref.CFrame = rootCF(b.pos, b.facing) -- the old code: write every time
				b.ref.writes += 1
			end
			local bodies = { body(20, -8, 1), body(14, 0, 1), body(-20, 8, -1) }
			for _, b in bodies do
				write(b, true) -- creation
			end
			-- Each frame: a mutation of some bodies, then the per-frame finish for all; `place` marks an always write.
			type Step = { name: string, act: (number, B) -> boolean?, rest: boolean? }
			local steps: { Step } = {
				{ name = "rest", act = function() end, rest = true },
				{
					name = "walk",
					act = function(i, b)
						if i == 1 then
							b.pos += Vector3.new(-0.25, 0, 0.1)
						end
						return nil
					end,
				},
				{
					name = "turn on the spot",
					act = function(i, b)
						if i == 2 then
							b.facing = Vector3.new(-0.8, 0, 0.6)
						end
						return nil
					end,
				},
				{
					name = "jump (Y only)",
					act = function(i, b)
						if i == 3 then
							b.pos += Vector3.new(0, 1.5, 0)
						end
						return nil
					end,
				},
				{ name = "rest", act = function() end, rest = true },
				{
					name = "placement to the same spot (always)",
					act = function(i, _b)
						return i == 1
					end,
				},
				{
					name = "placement to another spot (always)",
					act = function(i, b)
						if i == 2 then
							b.pos = Vector3.new(6, 3, -6)
							b.facing = Vector3.new(-1, 0, 0)
							return true
						end
						return nil
					end,
				},
				{
					name = "swap (always, mirrored)",
					act = function(_i, b)
						b.pos = Vector3.new(-b.pos.X, b.pos.Y, -b.pos.Z)
						b.facing = Vector3.new(-b.facing.X, 0, -b.facing.Z)
						return true
					end,
				},
				{
					name = "debug place to the current pos (always)",
					act = function(i, b)
						if i == 3 then
							b.pos = Vector3.new(b.pos.X, 3, b.pos.Z)
							return true
						end
						return nil
					end,
				},
				{ name = "rest", act = function() end, rest = true },
				{ name = "rest", act = function() end, rest = true },
			}
			local restFrames = 0
			for _, step in steps do
				local before: { number } = {}
				for i, b in bodies do
					before[i] = b.root.writes
					if step.act(i, b) then
						write(b, true)
					end
					write(b, false) -- finish
					expect.equal(b.root.CFrame == b.ref.CFrame, true)
					if step.rest then
						expect.equal(b.root.writes, before[i])
						restFrames += 1
					end
				end
			end
			expect.equal(restFrames, 4 * #bodies)
			local total, ref = 0, 0
			for _, b in bodies do
				total += b.root.writes
				ref += b.ref.writes
			end
			-- old code: 1 creation + 1 finish per frame + 1 per always write; new code: only real changes + always writes
			expect.equal(total < ref, true)
		end
	)

	test(
		"T-139 suspect 5: BotService writes bot roots only through writeRoot; finish skips at rest",
		function()
			local src = strip(fs.readFile("src/server/Services/BotService.luau"))
			expect.equal(count(src, "CFrame = "), 1)
			local guarded =
				"if BotRootWrite.take(b.rootMemo, b.pos, b.facing, always) then b.root.CFrame = rootCF(b.pos, b.facing) end"
			expect.equal(count(src, guarded), 1)
			expect.equal(count(src, "finish = function(g: number) writeRoot(b, false)"), 1)
			expect.equal(count(src, "writeRoot(b, false)"), 1)
			-- creation, swap, placement, debug place
			expect.equal(count(src, "writeRoot(b, true)") + count(src, "writeRoot(body, true)"), 4)
			expect.equal(count(src, "rootMemo = BotRootWrite.new(),"), 1)
			-- nothing else in the server moves a bot root: the only other root CFrame writes are TechniqueService's
			-- anchorHitter, (T-268 B2) holdRoots and (R-251) onLateDive's re-hold (human players: state.held comes from
			-- Players:GetPlayers(), and onLateDive returns on a bot) and character PivotTo in Practice / Role / Dummy services.
			local tech = strip(fs.readFile("src/server/Services/TechniqueService.luau"))
			expect.equal(count(tech, "root.CFrame = "), 3)
			expect.equal(count(tech, "h.root.CFrame = anchor"), 1)
			expect.equal(count(tech, "root.CFrame = hold"), 2)
			expect.equal(count(tech, "h.root.CFrame = hold"), 1)
			expect.equal(
				count(tech, "if not state or player == state.hitter or Actors.isBot(player) then return end"),
				1
			)
			expect.equal(count(tech, "for _, p in Players:GetPlayers() do local root = rootOf(p)"), 1)
		end
	)
end
