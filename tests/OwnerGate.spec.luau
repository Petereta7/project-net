--!strict
-- T-118 part C: OwnerGate (who is the owner, GDD §2b), ChatGate (typing), InputGate's typing input, Tune.canEdit's owner.
local ChatGate = require("../src/shared/ChatGate")
local InputGate = require("../src/shared/InputGate")
local OwnerGate = require("../src/shared/OwnerGate")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local ME, FRIEND, GROUP = 101, 202, 9000

return function(test)
	test("T-118 OwnerGate: user game = the creator only", function()
		expect.equal(OwnerGate.isOwner(ME, "User", ME, nil, false, nil), true, "creator")
		expect.equal(OwnerGate.isOwner(FRIEND, "User", ME, nil, false, nil), false, "friend")
		-- a group rank means nothing in a user game, and a Studio owner id is ignored outside Studio
		expect.equal(
			OwnerGate.isOwner(FRIEND, "User", ME, 255, false, FRIEND),
			false,
			"rank / studio id ignored"
		)
	end)

	test("T-118 OwnerGate: group game = rank 255 (254 no, unread no)", function()
		expect.equal(OwnerGate.isOwner(ME, "Group", GROUP, 255, false, nil), true, "rank 255")
		expect.equal(OwnerGate.isOwner(ME, "Group", GROUP, 254, false, nil), false, "rank 254")
		expect.equal(OwnerGate.isOwner(ME, "Group", GROUP, 0, false, nil), false, "guest")
		expect.equal(
			OwnerGate.isOwner(ME, "Group", GROUP, nil, false, nil),
			false,
			"rank not read yet / failed"
		)
		expect.equal(
			OwnerGate.isOwner(GROUP, "Group", GROUP, nil, false, nil),
			false,
			"the group id is not a user"
		)
	end)

	test("T-118 OwnerGate: unpublished (CreatorId 0) outside Studio = nobody", function()
		for _, kind: OwnerGate.CreatorType in { "User", "Group" } do
			for _, uid in { 0, ME, FRIEND } do
				expect.equal(OwnerGate.isOwner(uid, kind, 0, 255, false, ME), false, `{kind} {uid}`)
			end
		end
	end)

	test("T-118 OwnerGate: Studio = the first player, then the next earliest; the override wins", function()
		local order = { FRIEND, ME }
		local owner = OwnerGate.studioOwner(order, nil)
		expect.equal(owner, FRIEND, "first to join")
		expect.equal(
			OwnerGate.isOwner(FRIEND, "User", ME, nil, true, owner),
			true,
			"first player owns in Studio"
		)
		expect.equal(
			OwnerGate.isOwner(ME, "User", ME, nil, true, owner),
			false,
			"the creator is not special in Studio"
		)
		table.remove(order, 1) -- FRIEND leaves
		owner = OwnerGate.studioOwner(order, nil)
		expect.equal(OwnerGate.isOwner(ME, "User", ME, nil, true, owner), true, "next earliest")
		expect.equal(OwnerGate.studioOwner({}, nil), nil, "empty server")
		expect.equal(OwnerGate.isOwner(ME, "User", 0, nil, true, nil), false, "nobody when empty")
		expect.equal(OwnerGate.isOwner(0, "User", 0, nil, true, 0), false, "0 is never an owner")
		-- the SetOwner override (unpublished Studio place too)
		owner = OwnerGate.studioOwner({ ME, FRIEND }, FRIEND)
		expect.equal(owner, FRIEND, "override")
		expect.equal(OwnerGate.isOwner(FRIEND, "User", 0, nil, true, owner), true, "override owns")
		expect.equal(OwnerGate.isOwner(ME, "User", 0, nil, true, owner), false, "first player loses it")
		expect.equal(OwnerGate.studioOwner({ ME, FRIEND }, 0), ME, "override 0 = cleared")
	end)

	test("T-118 OwnerGate: creatorTypeOf", function()
		expect.equal(OwnerGate.creatorTypeOf(true), "Group")
		expect.equal(OwnerGate.creatorTypeOf(false), "User")
	end)

	test("T-118 ChatGate: typing = any TextBox or the chat bar", function()
		expect.equal(ChatGate.typing(false, false), false)
		expect.equal(ChatGate.typing(true, false), true, "TextBox")
		expect.equal(ChatGate.typing(false, true), true, "chat bar (GetFocusedTextBox can't see it)")
		expect.equal(ChatGate.typing(true, true), true)
	end)

	test(
		"T-118 InputGate: a real press while typing is dropped, its release passes, injected always passes",
		function()
			for _, chatBar in { false, true } do
				local typing = ChatGate.typing(false, chatBar)
				expect.equal(
					InputGate.passes(false, "real", true, false, typing),
					not chatBar,
					`press, chat bar {chatBar}`
				)
				expect.equal(InputGate.passes(false, "real", false, false, typing), true, "release")
				expect.equal(InputGate.passes(false, "inject", true, false, typing), true, "inject")
			end
		end
	)

	test("T-118 Tune.canEdit: the server's owner bit folds in; clients' 3-argument call unchanged", function()
		-- 3 arguments (clients): as before
		expect.equal(Tune.canEdit(true, false, false), true)
		expect.equal(Tune.canEdit(false, true, true), true)
		-- the server passes isOwner: a non-owner never edits, Studio or not
		expect.equal(Tune.canEdit(true, false, false, false), false, "Studio, not the owner")
		expect.equal(Tune.canEdit(true, false, false, true), true, "Studio owner")
		expect.equal(Tune.canEdit(false, true, true, false), false, "live creator but not the owner")
		expect.equal(Tune.canEdit(false, true, true, true), true, "live owner, AllowLiveTuning on")
		expect.equal(Tune.canEdit(false, false, true, true), false, "live owner, AllowLiveTuning off")
	end)
end
