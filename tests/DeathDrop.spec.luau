--!strict
-- R-217 (class D exit path: death / respawn): a dead body keeps no ActionState flag for the respawn.
-- Server: PlayerStateService's Died handler clears sprint / Recharge / stance / block / the pending jump charge
-- (InputLogic.dropOnDeath), a message from a dead character acts on nothing, and the per-tick stamina step is the pure
-- Stamina.stepServer (so the death row below runs the service's own step). Client: InputLogic.deathDrop runs DropAll +
-- one all-false send per character; releaseJump refuses a dead humanoid.
-- The service itself needs Roblox, so its rows are: the pure pieces it calls, driven like `step` drives them, plus
-- source rows that the service and the controller call them where the review says.

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local Stamina = require("../src/shared/Stamina")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local SERVER = "src/server/Services/PlayerStateService.luau"
local CLIENT = "src/client/Controllers/CharacterController.luau"

local function plain(s: string): string
	return (string.gsub(s, "%p", "%%%0"))
end

local function without(src: string, piece: string): string
	return (string.gsub(src, plain(piece), ""))
end

-- One PlayerState as far as the death touches it (the service's fields, same names).
local function newState(t: number)
	return {
		stamina = Stamina.new(t, Stamina.tunedConfig()),
		sprinting = false,
		recharging = false,
		bumpStance = false,
		blocking = false,
		pendingJumpCharge = nil :: number?,
		drainPerSecond = 0,
	}
end

type State = typeof(newState(0))

-- PlayerStateService.step for one player over [t0, t0 + seconds] at 60 Hz (no Zone: mult 1).
local function run(state: State, t0: number, seconds: number): number
	local dt = 1 / 60
	local t = t0
	local sprintCost = Tune.get("Stamina.SprintCostPerSecond")
	for _ = 1, math.round(seconds / dt) do
		t += dt
		state.sprinting = Stamina.stepServer(
			state.stamina,
			state.sprinting,
			state.recharging,
			state.drainPerSecond,
			sprintCost,
			1,
			dt,
			t
		)
	end
	return t
end

-- Source checks: each piece the review asks for, in place.
local function serverOk(src: string): (boolean, string)
	local died = string.match(src, "humanoid%.Died:Once%(function%(%)(.-)end%)")
	if not died then
		return false, "no Died handler"
	end
	if not string.find(died, "stopDeadBody(character)", 1, true) then
		return false, "Died handler lost stopDeadBody"
	end
	if not string.find(died, "dropOnDeath(player, state)", 1, true) then
		return false, "Died handler doesn't clear the flags"
	end
	local drop = string.match(src, "local function dropOnDeath%(.-\nend\n")
	if not drop or not string.find(drop, "InputLogic.dropOnDeath(state)", 1, true) then
		return false, "dropOnDeath doesn't call InputLogic.dropOnDeath"
	end
	if not string.find(drop, '"NetBlocking", false', 1, true) then
		return false, "dropOnDeath doesn't clear NetBlocking"
	end
	if not string.find(src, "if acting and (isDead(player) or RoleService:Refuse(", 1, true) then
		return false, "onActionState acts on a dead character's message"
	end
	local dead = string.match(src, "local function isDead%(.-\nend\n")
	if not dead or not string.find(dead, "humanoid.Health <= 0", 1, true) then
		return false, "isDead doesn't read Health"
	end
	if not string.find(src, "state.sprinting = Stamina.stepServer(", 1, true) then
		return false, "step doesn't use Stamina.stepServer"
	end
	return true, ""
end

local function clientOk(src: string): (boolean, string)
	local branch =
		string.match(src, "if h and InputLogic%.deathDrop%(h%.Health, deathHandled%) then(.-)\n\tend\n")
	if not branch then
		return false, "update has no deathDrop branch"
	end
	for _, piece in
		{ "deathHandled = true", "CharacterController:DropAll()", "send(false, false, false, nil)" }
	do
		if not string.find(branch, piece, 1, true) then
			return false, `deathDrop branch lacks {piece}`
		end
	end
	local onChar = string.match(src, "local function onCharacter%(.-\nend\n")
	if not onChar or not string.find(onChar, "deathHandled = false", 1, true) then
		return false, "onCharacter doesn't reset deathHandled"
	end
	local release = string.match(src, "local function releaseJump%(%)(.-)\nend\n")
	if not release or not string.find(release, "h.Health <= 0", 1, true) then
		return false, "releaseJump doesn't check Health"
	end
	return true, ""
end

return function(test)
	-- Mutation (seen, restored): deathDrop with `health < 0` -> the "0, not handled" row fails; without
	-- `and not handled` -> the "0, handled" row fails.
	test("R-217: deathDrop is true once per death (Health <= 0, not handled)", function()
		expect.equal(InputLogic.deathDrop(100, false), false, "alive")
		expect.equal(InputLogic.deathDrop(0.01, false), false, "barely alive")
		expect.equal(InputLogic.deathDrop(0, false), true, "0, not handled")
		expect.equal(InputLogic.deathDrop(-5, false), true, "-5, not handled")
		expect.equal(InputLogic.deathDrop(0, true), false, "0, handled")
		expect.equal(InputLogic.deathDrop(100, true), false, "alive, handled (a stale flag drops nothing)")
	end)

	-- Mutation (seen, restored): dropOnDeath keeping `sprinting` -> this row and the death row fail.
	test("R-217: dropOnDeath clears every ActionState flag and reports a block that was on", function()
		local s = newState(0)
		s.sprinting, s.recharging, s.bumpStance, s.blocking, s.pendingJumpCharge = true, true, true, true, 0.7
		expect.equal(InputLogic.dropOnDeath(s), true, "was blocking")
		expect.equal(s.sprinting, false, "sprinting")
		expect.equal(s.recharging, false, "recharging")
		expect.equal(s.bumpStance, false, "bumpStance")
		expect.equal(s.blocking, false, "blocking")
		expect.equal(s.pendingJumpCharge, nil, "pendingJumpCharge")
		expect.equal(InputLogic.dropOnDeath(s), false, "a second call: nothing was blocking")
	end)

	test(
		"R-217: stepServer is the old step branch (drain, forced off at 0, Recharge overrides, regen)",
		function()
			local cost = Tune.get("Stamina.SprintCostPerSecond")
			local s = Stamina.new(0, Stamina.tunedConfig())
			expect.equal(
				Stamina.stepServer(s, true, false, 0, cost, 1, 1, 1),
				true,
				"sprint drains, stays on"
			)
			expect.near(s.value, Config.Stamina.Max - cost, 1e-9, "one second of sprint")
			expect.equal(s.lastSpendTime, 1, "a drain counts as spending")
			Stamina.stepServer(s, true, false, 0, cost, 2, 1, 2)
			expect.near(s.value, Config.Stamina.Max - 3 * cost, 1e-9, "x the Zone multiplier")
			s.value = 1
			expect.equal(Stamina.stepServer(s, true, false, 0, cost, 1, 1, 3), false, "forced off at 0")
			expect.equal(s.value, 0, "clamped at 0")
			local before = s.value
			expect.equal(Stamina.stepServer(s, true, true, 0, cost, 1, 0.5, 3.5), true, "Recharge: no drain")
			expect.near(
				s.value - before,
				Stamina.tunedConfig().RechargePerSecond * 0.5,
				1e-9,
				"Recharge rate"
			)
			local r = Stamina.new(0, Stamina.tunedConfig())
			r.value = 50
			Stamina.stepServer(r, false, false, 4, cost, 1, 1, 1)
			expect.near(r.value, 46, 1e-9, "the service drain alone (SetDraining)")
			local idle = Stamina.new(0, Stamina.tunedConfig())
			idle.value = 50
			local ref = Stamina.new(0, Stamina.tunedConfig())
			ref.value = 50
			Stamina.stepServer(idle, false, false, 0, cost, 1, 10, 10)
			Stamina.tick(ref, 10, 10, false)
			expect.near(idle.value, ref.value, 1e-9, "idle = Stamina.tick")
		end
	)

	-- The review's service row: sprinting, Died, 5 s (Players.RespawnTime) of `step`.
	test("R-217: a sprinting player who dies regenerates through the respawn instead of draining", function()
		local cfg = Stamina.tunedConfig()
		local function died(clear: boolean): State
			local s = newState(0)
			s.sprinting, s.blocking, s.bumpStance, s.recharging = true, true, true, false
			local t = run(s, 0, 2) -- sprinting for 2 s before the death
			if clear then
				InputLogic.dropOnDeath(s) -- the Died handler
			end
			run(s, t, 5)
			return s
		end
		-- reference: the stamina at the death, then only Stamina.tick from the death
		local ref = newState(0)
		ref.sprinting = true
		local t = run(ref, 0, 2)
		local atDeath = ref.stamina.value
		expect.truthy(atDeath < cfg.Max - 20, "the sprint drained before the death")
		local dt = 1 / 60
		for _ = 1, 300 do
			t += dt
			Stamina.tick(ref.stamina, dt, t, false)
		end
		local s = died(true)
		expect.near(s.stamina.value, ref.stamina.value, 1e-6, "regen per Stamina.tick from the death")
		expect.truthy(s.stamina.value >= atDeath, "not drained during the respawn")
		expect.equal(s.sprinting, false, "sprinting")
		expect.equal(s.blocking, false, "blocking")
		expect.equal(s.bumpStance, false, "bumpStance")
		expect.equal(s.recharging, false, "recharging")
		-- mutant: no clear -> the dead body drains at SprintCostPerSecond (the review's ~61 over 5 s)
		local m = died(false)
		expect.truthy(
			m.stamina.value < atDeath - 50,
			`no clear drains the dead body ({atDeath} -> {m.stamina.value})`
		)
	end)

	test("R-217 (source): Died clears the flags, dead messages act on nothing, step is stepServer", function()
		local src = fs.readFile(SERVER)
		local ok, why = serverOk(src)
		expect.equal(ok, true, why)
		for _, piece in
			{
				"\n\t\t\tdropOnDeath(player, state)",
				"isDead(player) or ",
				'\t\tActors.setAttribute(player, "NetBlocking", false)\n',
				"humanoid ~= nil and humanoid.Health <= 0",
			}
		do
			local cut = without(src, piece)
			expect.truthy(cut ~= src, `mutant applies: {piece}`)
			expect.equal((serverOk(cut)), false, `mutant caught: without {piece}`)
		end
	end)

	test(
		"R-217 (source): update drops + sends once per death, onCharacter re-arms, releaseJump checks Health",
		function()
			local src = fs.readFile(CLIENT)
			local ok, why = clientOk(src)
			expect.equal(ok, true, why)
			for _, piece in
				{
					"\t\tCharacterController:DropAll()\n\t\tsend(false, false, false, nil)\n",
					"\tdeathHandled = false -- R-217\n",
					" or h.Health <= 0 then -- R-217",
					"\t\tdeathHandled = true\n",
				}
			do
				local cut = without(src, piece)
				expect.truthy(cut ~= src, `mutant applies: {piece}`)
				expect.equal((clientOk(cut)), false, `mutant caught: without {piece}`)
			end
		end
	)
end
