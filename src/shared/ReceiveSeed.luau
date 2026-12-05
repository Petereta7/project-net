--!strict
-- ReceiveSeed (T-193, human pick `receive-seed`, GAMEFEEL_RESPONSIVENESS §3.4): the receive's yaw error for a human
-- player, drawn from a seed both sides know, so the hitting client predicts the same error the server applies and the
-- receive no longer swerves ~0.1 s after contact.
--
-- The server (PlayerStateService) keeps one seed per player per rally and a count of that player's accepted receives in
-- the rally; both ride in the owner's Net.PlayerState payload (only the owning client gets it). A receive draws
-- `ReceiveSeed.errorDeg(seed, count, maxError)`; the server then bumps the count (and re-sends). A new rally re-seeds
-- every player whose seed was used (`ReceiveSeed.newSeed`). Bots and the offline sim keep their own RNG path (no draw
-- here), so the sim hash does not move.
--
-- The draw: u = mix(mix(seed) + (count + 1) x GOLDEN) / 2^32 in [0, 1), error = (2u - 1) x maxError: uniform on
-- [-maxError, maxError), the same distribution as the old `(Random:NextNumber() x 2 - 1) x maxError`. `mix` is the
-- lowbias32 integer hash (32-bit multiply done exactly in 16-bit halves), so client and server get the same bits.
-- Risk accepted by the human: a modified client could read its next error early; it is bounded and it can't change it.

local ReceiveSeed = {}

local TWO32 = 4294967296
local GOLDEN = 0x9E3779B9
ReceiveSeed.MAX_SEED = 2147483646 -- seeds are integers in [0, MAX_SEED]

-- (a x b) mod 2^32 for integers a, b in [0, 2^32), exact in doubles (each partial product < 2^48).
local function mul32(a: number, b: number): number
	local lo = a * bit32.band(b, 0xFFFF)
	local hi = (a * bit32.rshift(b, 16)) % 65536
	return (lo + hi * 65536) % TWO32
end

-- lowbias32 (Chris Wellons' hash-prospector): a 32-bit integer -> a well-mixed 32-bit integer.
function ReceiveSeed.mix(x: number): number
	x = bit32.bxor(x, bit32.rshift(x, 16))
	x = mul32(x, 0x7FEB352D)
	x = bit32.bxor(x, bit32.rshift(x, 15))
	x = mul32(x, 0x846CA68B)
	x = bit32.bxor(x, bit32.rshift(x, 16))
	return x
end

-- A payload seed / count the client can use: a finite integer in range. Anything else -> nil (the client then predicts
-- error 0, the old behaviour).
function ReceiveSeed.validSeed(seed: unknown): number?
	if type(seed) ~= "number" or seed ~= seed or seed % 1 ~= 0 or seed < 0 or seed > ReceiveSeed.MAX_SEED then
		return nil
	end
	return seed
end

function ReceiveSeed.validCount(count: unknown): number?
	if type(count) ~= "number" or count ~= count or count % 1 ~= 0 or count < 0 or count > 1e6 then
		return nil
	end
	return count
end

-- Uniform u in [0, 1) for (seed, count).
function ReceiveSeed.unit(seed: number, count: number): number
	local h = ReceiveSeed.mix((ReceiveSeed.mix(seed % TWO32) + mul32((count + 1) % TWO32, GOLDEN)) % TWO32)
	return h / TWO32
end

-- The receive's yaw error (degrees) for the player's `count`-th accepted receive of the rally (0-based), in
-- [-maxError, maxError).
function ReceiveSeed.errorDeg(seed: number, count: number, maxError: number): number
	return (ReceiveSeed.unit(seed, count) * 2 - 1) * maxError
end

-- A fresh seed from `nextInteger(lo, hi)` (the server passes its Random; tests pass a stub).
function ReceiveSeed.newSeed(nextInteger: (number, number) -> number): number
	return nextInteger(0, ReceiveSeed.MAX_SEED)
end

-- The server's per-player state: this rally's seed and the accepted receives drawn from it.
export type State = { seed: number, count: number }

function ReceiveSeed.new(nextInteger: (number, number) -> number): State
	return { seed = ReceiveSeed.newSeed(nextInteger), count = 0 }
end

-- The server's draw for an accepted receive: the error the client predicted from (seed, count), then the count moves on.
function ReceiveSeed.draw(state: State, maxError: number): number
	local errorDeg = ReceiveSeed.errorDeg(state.seed, state.count, maxError)
	state.count += 1
	return errorDeg
end

-- A new rally: a seed that drew a receive is replaced (count back to 0); an unused one is kept, so a re-seed can never
-- race a receive whose client still holds the old seed (e.g. a serve's tape bounce just before the first receive).
-- Returns whether it changed.
function ReceiveSeed.newRally(state: State, nextInteger: (number, number) -> number): boolean
	if state.count == 0 then
		return false
	end
	state.seed = ReceiveSeed.newSeed(nextInteger)
	state.count = 0
	return true
end

-- What the client predicts from the last PlayerState fields (untrusted): the same draw, or 0 without a valid seed.
function ReceiveSeed.predict(seed: unknown, count: unknown, maxError: number): number
	local s, c = ReceiveSeed.validSeed(seed), ReceiveSeed.validCount(count)
	if s == nil or c == nil then
		return 0
	end
	return ReceiveSeed.errorDeg(s, c, maxError)
end

return ReceiveSeed
