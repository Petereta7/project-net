--!strict
-- T-268 K5 (docs/research/PUBLISHED_ONLY_AUDIT.md K5): a player who is not on the running match's roster yet (a Player
-- who joined mid-rally; the rally-start hand-off adds him) touches nothing: every touch-like request is refused
-- "not_on_roster" by the shared TouchMath.preReason, and the blocker lists skip him, so a held block can't count
-- through the server-resolved path. Bots are never off the roster; with no match running nobody is.

local fs = require("@lune/fs")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local TOUCH_SERVICE = "src/server/Services/TouchService.luau"
local BOT_SERVICE = "src/server/Services/BotService.luau"

local function stripComments(src: string): string
	src = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

local function body(src: string, header: string): string?
	local s = string.find(src, header, 1, true)
	if not s then
		return nil
	end
	local e = string.find(src, "\nend\n", s, true)
	return string.sub(src, s, e or #src)
end

local function find(text: string, needle: string): number?
	return (string.find(text, needle, 1, true))
end

return function(test)
	test("offRoster: only a real player with no team while a match runs", function()
		for _, matchOn in { false, true } do
			for _, isPlayer in { false, true } do
				for _, team in { "A", "B", false } do
					local t: string? = if team then team else nil
					local want = matchOn and isPlayer and t == nil
					expect.equal(
						TouchMath.offRoster(matchOn, isPlayer, t),
						want,
						`{matchOn} {isPlayer} {team}`
					)
				end
			end
		end
	end)

	-- The audit's case: practice / Dummies / bots off (no match) keeps touching; a joiner mid-rally is refused before
	-- any ball check, whatever else holds, and the next rally (on the roster) is judged as usual.
	test("preReason: not_on_roster first, then the old reasons unchanged", function()
		local base: TouchMath.PreFacts = { inReplay = false, frozen = false, insideFreeze = false }
		expect.equal(TouchMath.preReason(base), nil, "nil offRoster = on")
		local joiner: TouchMath.PreFacts = {
			offRoster = TouchMath.offRoster(true, true, nil),
			inReplay = true,
			frozen = true,
			insideFreeze = false,
		}
		expect.equal(
			TouchMath.preReason(joiner),
			"not_on_roster",
			"joiner mid-rally, before in_replay / frozen"
		)
		local practice: TouchMath.PreFacts = {
			offRoster = TouchMath.offRoster(false, true, nil),
			inReplay = false,
			frozen = false,
			insideFreeze = false,
		}
		expect.equal(TouchMath.preReason(practice), nil, "no match: no roster")
		local handedOff: TouchMath.PreFacts = {
			offRoster = TouchMath.offRoster(true, true, "A"),
			inReplay = false,
			frozen = false,
			insideFreeze = false,
		}
		expect.equal(TouchMath.preReason(handedOff), nil, "on the roster after the hand-off")
		local bot: TouchMath.PreFacts = {
			offRoster = TouchMath.offRoster(true, false, nil),
			inReplay = false,
			frozen = false,
			insideFreeze = false,
		}
		expect.equal(TouchMath.preReason(bot), nil, "a bot")
	end)

	test("TouchService wiring: preReason, blockerTops and historyBlockers ask the roster hook", function()
		local src = stripComments(fs.readFile(TOUCH_SERVICE))
		local helper = body(src, "local function offRosterActor(") :: string
		expect.truthy(helper ~= nil, "offRosterActor exists")
		expect.truthy(find(helper, "Actors.asPlayer(actor)") ~= nil, "players only")
		expect.truthy(find(helper, "offRoster(asPlayer)") ~= nil, "asks the hook")
		local pre = body(src, "local function preReason(") :: string
		expect.truthy(find(pre, "offRoster = offRosterActor(player)") ~= nil, "preReason passes the fact")
		for _, header in { "local function blockerTops(", "local function historyBlockers(" } do
			local b = body(src, header)
			expect.truthy(
				b ~= nil and find(b, "not offRosterActor(other)") ~= nil,
				header .. " skips off-roster"
			)
		end
		local setter = body(src, "function TouchService:SetRosterCheck(") :: string
		expect.truthy(
			setter ~= nil and find(setter, "offRoster = fn") ~= nil,
			"SetRosterCheck stores the hook"
		)
		-- default: nobody is off the roster (no BotService match)
		local def = string.match(
			src,
			"local offRoster: %(Player%) %-> boolean = function%(_player: Player%): boolean%s*return (%a+)"
		)
		expect.equal(def, "false", "default hook")
	end)

	test("BotService wiring: the hook is state.matchOn and TeamOfPlayer", function()
		local src = stripComments(fs.readFile(BOT_SERVICE))
		local at = find(src, "TouchService:SetRosterCheck(function(player: Player): boolean")
		expect.truthy(at ~= nil, "BotService sets the hook")
		local seg = string.sub(src, at :: number, (at :: number) + 200)
		expect.truthy(
			find(seg, "TouchMath.offRoster(state.matchOn, true, BotService:TeamOfPlayer(player))") ~= nil,
			"matchOn + TeamOfPlayer"
		)
		local team = body(src, "function BotService:TeamOfPlayer(") :: string
		expect.truthy(find(team, "humanEntry(player)") ~= nil, "TeamOfPlayer = the roster (humans)")
	end)
end
