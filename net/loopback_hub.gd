# loopback_hub.gd – směrování zpráv ze ServerCore k loopback klientům ve stejném procesu (hot-seat).
class_name LoopbackHub
extends RefCounted

static var _clients: Dictionary = {}  # conn_id -> LoopbackClient (weakref)


static func register(core: ServerCore, conn_id: int, client) -> void:
	_clients[conn_id] = weakref(client)
	if not core.sender.is_valid():
		core.sender = LoopbackHub.route


static func unregister(_core: ServerCore, conn_id: int) -> void:
	_clients.erase(conn_id)


static func route(conn_id: int, text: String) -> void:
	var w = _clients.get(conn_id)
	if w == null:
		return
	var c = w.get_ref()
	if c != null:
		c.deliver(text)
