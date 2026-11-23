--!strict
-- InputController: raw input -> Actions (remappable, see shared/Actions).
-- Placeholder (T-002): Init/Start are no-ops until the owning task fills them in.

local InputController = {}

function InputController:Init() end

function InputController:Start() end

return InputController
