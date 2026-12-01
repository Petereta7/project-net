--!strict
-- Signal (T-009): a tiny synchronous event. Pure: no Instance / `game` access, so it loads in Lune.
--
--     local changed = Signal.new() :: Signal.Signal<string, boolean>
--     local conn = changed:Connect(function(action, isDown) ... end)
--     changed:Fire("Jump", true)
--     conn:Disconnect()
--
-- Handlers run synchronously, in connection order, on the firing thread. A handler that connects or disconnects
-- during a Fire doesn't change who receives that Fire (handlers are snapshotted first); a handler disconnected
-- earlier in the same Fire is skipped.
--
-- R-156: a handler that errors doesn't stop the others (as with Roblox's own signals). Every handler still runs; the
-- first error (with its traceback) is re-raised from Fire after the last handler, later ones are warned. Before this,
-- ActionController's InputController.Changed handler threw on every press (an unlisted Tune path) and Fire never
-- reached CharacterController / CameraController: Jump, Dive and shift lock were dead for every player.
-- R-159: a non-string error value (a table / Instance) is re-raised as the same value (no traceback appended).

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
}

type Handler = {
	fn: (...any) -> (),
	connection: Connection,
}

local Signal = {}

-- R-159: the xpcall handler. A string error gets its traceback; any other value (a table / Instance re-raised by a
-- handler) is passed through unchanged. debug.traceback reads its message as a string, so handing it a table made the
-- handler itself fail ("error in error handling") and lost the original value.
local function traceback(e: any): any
	return if type(e) == "string" then debug.traceback(e, 2) else e
end

function Signal.new<T...>(): Signal<T...>
	local handlers: { Handler } = {}

	local function remove(handler: Handler)
		local index = table.find(handlers, handler)
		if index then
			table.remove(handlers, index)
		end
		handler.connection.Connected = false
	end

	local signal = {} :: Signal<T...>

	function signal:Connect(fn: (T...) -> ()): Connection
		local handler: Handler
		local connection: Connection = {
			Connected = true,
			Disconnect = function(_conn: Connection)
				remove(handler)
			end,
		}
		handler = { fn = fn :: any, connection = connection }
		table.insert(handlers, handler)
		return connection
	end

	function signal:Once(fn: (T...) -> ()): Connection
		local connection: Connection
		connection = signal:Connect(function(...: T...)
			connection:Disconnect()
			fn(...)
		end)
		return connection
	end

	function signal:Fire(...: T...)
		local firstError: any = nil
		for _, handler in table.clone(handlers) do
			if handler.connection.Connected then
				local ok, err = xpcall(handler.fn :: (...any) -> any, traceback, ...)
				if not ok then
					if firstError == nil then
						firstError = err
					else
						warn(`Signal handler error: {err}`)
					end
				end
			end
		end
		if firstError ~= nil then
			error(firstError, 0)
		end
	end

	function signal:DisconnectAll()
		for _, handler in table.clone(handlers) do
			remove(handler)
		end
	end

	return signal
end

return Signal
