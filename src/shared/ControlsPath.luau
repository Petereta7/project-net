--!strict
-- ControlsPath (R-167): which call turns the character's movement controls off while an owner blocks them
-- (InputController:BlockControls: the T-107 input lock, menus, the Owner windows, spectate, replay). Pure, so the
-- spec table runs the same rule InputController.applyControls does.
--
-- This is the second layer. The first is the ContextActionService sink, which InputController always binds.
--   "old"     PlayerScripts.PlayerModule:GetControls():Disable() / :Enable() (the classic PlayerModule).
--   "context" StarterPlayer.PlayerModule.InputContexts.CharacterContext.Enabled = false / true (the PlayerModule on the
--             Input Action System). Studio probe (R-167, 2026-12-01, sink unbound): W + Space held 1.5 s -> root moved
--             0.00 studs, no jump; Enabled back on -> W walks 24.6 studs.
--   "none"    neither was found: only the sink holds the character, so InputController warns once.
-- The new ControlModule's :Disable() (the DevForum guide's path) isn't a choice here: from the harness VM it didn't
-- stop movement (24.5 studs), and it can't be probed on the game's own module instance without shipping it untested.
-- The order is old first, so an engine that still has GetControls keeps the T-107 behaviour.

local ControlsPath = {}

export type Path = "old" | "context" | "none"

export type Found = {
	old: boolean, -- PlayerScripts.PlayerModule (a ModuleScript) exists
	context: boolean, -- StarterPlayer.PlayerModule.InputContexts.CharacterContext (an InputContext) exists
}

export type Pick = {
	path: Path,
	warn: boolean, -- true when no disable path exists (warn once: "relying on the input sink")
}

ControlsPath.WARNING = "[NET] controls: no disable path; relying on the input sink (R-167)"

function ControlsPath.pick(found: Found): Pick
	if found.old then
		return { path = "old", warn = false }
	end
	if found.context then
		return { path = "context", warn = false }
	end
	return { path = "none", warn = true }
end

-- The context's Enabled value to restore when the last owner lets go: only a context this module turned off is turned
-- back on (one some other script turned off stays off). `ownedOff` = we set it false and haven't restored it yet.
function ControlsPath.contextEnabled(
	blocked: boolean,
	current: boolean,
	ownedOff: boolean
): (boolean, boolean)
	if blocked then
		if current then
			return false, true -- turn it off and own that
		end
		return false, ownedOff -- already off: keep whatever ownership we had
	end
	if ownedOff then
		return true, false -- ours: restore
	end
	return current, false -- not ours: leave it
end

return ControlsPath
