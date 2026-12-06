--!strict
-- CollisionGroups (T-128): the physics collision groups and which pairs collide. Server-only use (register + tag), but
-- the table is pure so a spec can read it.
--
--   Characters      every character part but the root: players, bots, practice dummies (set at spawn / respawn /
--                   avatar load and on parts added later, e.g. accessories). Collides with Default (the floor), never
--                   with another character (T-128 item 6, human 8:12 PM: "turn collision off for players, whenever u
--                   dive u crash into another player"), and not with the net wall: the animated torso / head / arms
--                   may reach over the net (item 3), and a dive pose swinging them deep into the thin wall made physics
--                   push the body out on the far side (Studio, T-128).
--   CharacterRoots  the HumanoidRootPart (not animated, upright, 2 x 2 x 1): the one part the net wall stops. Floor yes,
--                   other characters no.
--   NetWall         the invisible wall in the net plane (CourtService). Collides with CharacterRoots only: the ball,
--                   replay rigs, visuals and every raycast (RaycastParams default to "Default") pass through it.
-- Touches, blocks and hitboxes are our own math (TouchMath / BlockResolve), not physics: none of this changes them.

local CollisionGroups = {}

CollisionGroups.CHARACTERS = "Characters"
CollisionGroups.CHARACTER_ROOTS = "CharacterRoots"
CollisionGroups.NET_WALL = "NetWall"
CollisionGroups.DEFAULT = "Default"
-- T-219: the group the aim camera's obstacle ray takes (RaycastParams.CollisionGroup). Equal to CHARACTERS, so the ray
-- passes through every part in "Characters", "CharacterRoots" and "NetWall" exactly like a character body does
-- (players, bots, practice dummies, any future character, with no list to keep), and still stops at Default: the
-- floor, the court, the stands. Not a registered group of its own.
CollisionGroups.CAMERA_RAY = CollisionGroups.CHARACTERS

-- Every group this module registers (Default always exists).
CollisionGroups.GROUPS =
	{ CollisionGroups.CHARACTERS, CollisionGroups.CHARACTER_ROOTS, CollisionGroups.NET_WALL }

-- The collidable pairs it sets explicitly (both orders mean the same pair).
CollisionGroups.PAIRS = {
	{ a = "Characters", b = "Characters", collide = false },
	{ a = "Characters", b = "CharacterRoots", collide = false },
	{ a = "CharacterRoots", b = "CharacterRoots", collide = false },
	{ a = "CharacterRoots", b = "NetWall", collide = true },
	{ a = "Characters", b = "NetWall", collide = false },
	{ a = "Characters", b = "Default", collide = true },
	{ a = "CharacterRoots", b = "Default", collide = true },
	{ a = "NetWall", b = "Default", collide = false },
	{ a = "NetWall", b = "NetWall", collide = false },
}

-- The group a character's part goes in: the root -> CharacterRoots, everything else -> Characters.
function CollisionGroups.groupOf(partName: string): string
	return if partName == "HumanoidRootPart"
		then CollisionGroups.CHARACTER_ROOTS
		else CollisionGroups.CHARACTERS
end

-- Whether groups `a` and `b` collide under this table (Default <-> Default: true, Roblox's default).
function CollisionGroups.collides(a: string, b: string): boolean
	for _, p in CollisionGroups.PAIRS do
		if (p.a == a and p.b == b) or (p.a == b and p.b == a) then
			return p.collide
		end
	end
	return true
end

type Physics = {
	IsCollisionGroupRegistered: (any, string) -> boolean,
	RegisterCollisionGroup: (any, string) -> (),
	CollisionGroupSetCollidable: (any, string, string, boolean) -> (),
}

-- Registers the groups and sets every pair (idempotent: CollisionService and CourtService both call it, whichever
-- Init runs first).
function CollisionGroups.ensure(physics: Physics)
	for _, name in CollisionGroups.GROUPS do
		if not physics:IsCollisionGroupRegistered(name) then
			physics:RegisterCollisionGroup(name)
		end
	end
	for _, p in CollisionGroups.PAIRS do
		physics:CollisionGroupSetCollidable(p.a, p.b, p.collide)
	end
end

return CollisionGroups
