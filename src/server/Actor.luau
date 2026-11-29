--!strict
-- Actor (T-082): who can touch the ball on the server, a Player or a BotService bot. Server-only (not a Service).
--
-- TouchService, PlayerStateService and ServeService key their per-character state by Actor and judge a bot with the
-- same functions, hitboxes, rules and builders as a player; there is no bot path inside them. The few things that only
-- exist for one kind go through the helpers here:
--   * name / UserId (bots get negative UserIds, so they never collide with a player's)
--   * character (Player.Character, or the bot's rig)
--   * attribute holder: the Player for players (NetBlocking / NetDiveAt live on the Player), the rig for bots
--   * grounded / airborne: bots are kinematic (anchored root driven by BotService), so their flags are the body
--     model's (Bot.airborne), not the Humanoid state
--   * a remote event only fires for players (`fireClient`)
-- Bots register here when they spawn (BotService) and unregister when they despawn; services listen on Added / Removing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Signal)

export type Bot = {
	IsBot: true,
	Name: string,
	UserId: number, -- negative
	Character: Model?,
	team: string, -- "A" | "B"
	airborne: boolean, -- set by BotService's body model every Heartbeat
	blockHeld: boolean?, -- T-089: the body's block jump is in the air (BotService); TouchService's history records it
	blockLean: number?, -- R-087 (T-109): the block's lean side -1 / 0 / 1 (BotService; nil = upright); TouchService's history records it
}

export type Actor = Player | Bot

local Actor = {}

Actor.BotAdded = Signal.new() :: Signal.Signal<Bot>
Actor.BotRemoving = Signal.new() :: Signal.Signal<Bot>

local bots: { Bot } = {}

function Actor.isBot(a: Actor): boolean
	return type(a) == "table"
end

function Actor.asBot(a: Actor): Bot?
	return if type(a) == "table" then a :: Bot else nil
end

function Actor.asPlayer(a: Actor): Player?
	return if type(a) == "table" then nil else a :: Player
end

function Actor.name(a: Actor): string
	return if type(a) == "table" then (a :: Bot).Name else (a :: Player).Name
end

function Actor.userId(a: Actor): number
	return if type(a) == "table" then (a :: Bot).UserId else (a :: Player).UserId
end

function Actor.character(a: Actor): Model?
	return if type(a) == "table" then (a :: Bot).Character else (a :: Player).Character
end

-- Where NetBlocking / NetDiveAt go: the Player (players), the rig (bots).
function Actor.setAttribute(a: Actor, name: string, value: any)
	local bot = Actor.asBot(a)
	if bot then
		if bot.Character then
			bot.Character:SetAttribute(name, value)
		end
	else
		(a :: Player):SetAttribute(name, value)
	end
end

function Actor.fireClient(a: Actor, remote: RemoteEvent, payload: any)
	local player = Actor.asPlayer(a)
	if player then
		remote:FireClient(player, payload)
	end
end

function Actor.addBot(bot: Bot)
	table.insert(bots, bot)
	Actor.BotAdded:Fire(bot)
end

function Actor.removeBot(bot: Bot)
	local i = table.find(bots, bot)
	if i then
		Actor.BotRemoving:Fire(bot)
		table.remove(bots, i)
	end
end

function Actor.bots(): { Bot }
	return table.clone(bots)
end

-- A player (UserId > 0) or a registered bot (UserId < 0).
function Actor.byUserId(userId: number): Actor?
	if userId < 0 then
		for _, b in bots do
			if b.UserId == userId then
				return b
			end
		end
		return nil
	end
	return Players:GetPlayerByUserId(userId)
end

-- Every character model (players and bots): ray-cast exclusions.
function Actor.characters(): { Instance }
	local out: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(out, p.Character)
		end
	end
	for _, b in bots do
		if b.Character then
			table.insert(out, b.Character)
		end
	end
	return out
end

return Actor
