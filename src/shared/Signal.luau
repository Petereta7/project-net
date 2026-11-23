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
		for _, handler in table.clone(handlers) do
			if handler.connection.Connected then
				handler.fn(...)
			end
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
