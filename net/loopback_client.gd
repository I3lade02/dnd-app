# loopback_client.gd – „spojení“ se serverem běžícím ve stejném procesu (hot-seat, testy). Stejné rozhraní
# jako NetClient (request, poll, signály), ale bez sítě: zprávy jdou přímo do ServerCore.
class_name LoopbackClient
extends RefCounted

signal connected
signal disconnected
signal message(t: String, p: Dictionary, id: String)

static var _next_conn := 100000

var core: ServerCore
var conn_id: int = 0
var status: String = "idle"
var token: String = ""
var user: Dictionary = {}
var campaign_id: String = ""
var last_seq: int = 0
var reconnects: int = 0
var _inbox: Array = []
var _callbacks: Dictionary = {}
var _counter: int = 0


func _init(server_core: ServerCore) -> void:
	core = server_core
	_next_conn += 1
	conn_id = _next_conn


func connect_to(_url: String = "") -> void:
	# ServerCore má jednu funkci sender; loopback klienti se registrují v mapě.
	LoopbackHub.register(core, conn_id, self)
	core.connect_client(conn_id, "local")
	status = "open"
	connected.emit()


func deliver(text: String) -> void:
	_inbox.append(text)


func is_open() -> bool:
	return status == "open"


func close() -> void:
	core.disconnect_client(conn_id)
	LoopbackHub.unregister(core, conn_id)
	status = "closed"


func request(t: String, p: Dictionary = {}, cb: Callable = Callable()) -> String:
	_counter += 1
	var rid := "l%d" % _counter
	if cb.is_valid():
		_callbacks[rid] = cb
	if t == Protocol.CAMPAIGN_OPEN:
		campaign_id = str(p.get("campaign_id", ""))
	core.handle_text(conn_id, Protocol.make(t, p, rid))
	return rid


func poll() -> void:
	if not core.downloads.is_empty():
		core.pump_downloads()
	while _inbox.size() > 0:
		var msg := Protocol.parse(_inbox.pop_front())
		if msg.is_empty():
			continue
		var t: String = msg["t"]
		var p: Dictionary = msg["p"]
		var rid: String = msg.get("id", "")
		if t == Protocol.AUTH_OK:
			token = str(p.get("token", ""))
			user = p.get("user", {})
		if t == Protocol.CAMPAIGN_SNAPSHOT or t == Protocol.STATE_PATCH:
			last_seq = maxi(last_seq, int(p.get("seq", 0)))
		message.emit(t, p, rid)
		if rid != "" and _callbacks.has(rid):
			var cb: Callable = _callbacks[rid]
			_callbacks.erase(rid)
			cb.call(t, p)
