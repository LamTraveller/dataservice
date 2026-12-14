--!strict
-- Minimal signal. Each callback runs in its own thread so one error can't stop the rest.

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, callback: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
}

type ConnectionImpl = Connection & {
	_callback: (...any) -> (),
	_list: { ConnectionImpl },
}

local Signal = {}
Signal.__index = Signal

local function disconnect(self: ConnectionImpl)
	if not self.Connected then
		return
	end
	self.Connected = false
	local index = table.find(self._list, self)
	if index then
		table.remove(self._list, index)
	end
end

function Signal.new<T...>(): Signal<T...>
	local self = setmetatable({ _connections = {} :: { ConnectionImpl } }, Signal)
	return (self :: any) :: Signal<T...>
end

function Signal.Connect(self: any, callback: (...any) -> ()): Connection
	local connection: ConnectionImpl = {
		Connected = true,
		Disconnect = disconnect :: any,
		_callback = callback,
		_list = self._connections,
	}
	table.insert(self._connections, connection)
	return connection
end

function Signal.Fire(self: any, ...: any)
	-- Clone so callbacks that disconnect during Fire don't break the loop
	for _, connection in table.clone(self._connections) do
		if connection.Connected then
			task.spawn(connection._callback, ...)
		end
	end
end

function Signal.DisconnectAll(self: any)
	for _, connection in self._connections do
		connection.Connected = false
	end
	table.clear(self._connections)
end

return Signal
