# net_client.gd – WebSocket klient: připojení, požadavky s id a callbacky, automatický reconnect
# (po výpadku: auth.resume s tokenem + campaign.open s last_seq). Používá ho klient i testovací boti.
# Volající musí pravidelně volat poll() (klient v _process).
class_name NetClient
extends RefCounted

signal connected
signal disconnected
signal message(t: String, p: Dictionary, id: String)

const BUFFER_BYTES := 8 * 1024 * 1024

var url: String = ""
var ws: WebSocketPeer = null
var status: String = "idle"          # idle | connecting | open | closed
var token: String = ""
var user: Dictionary = {}
var campaign_id: String = ""
var campaign_view := ""
var last_seq: int = 0
var auto_reconnect: bool = true
var reconnects: int = 0
var _callbacks: Dictionary = {}
var _counter: int = 0
var _retry_at: float = 0.0
var _was_open: bool = false
var _queue: Array = []               # zprávy odeslané během připojování


func connect_to(server_url: String) -> void:
	url = server_url
	_open()


func _open() -> void:
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = BUFFER_BYTES
	ws.outbound_buffer_size = BUFFER_BYTES
	ws.max_queued_packets = 8192
	var err := ws.connect_to_url(url)
	status = "connecting" if err == OK else "closed"
	if err != OK:
		_schedule_retry()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _schedule_retry() -> void:
	_retry_at = _now() + minf(5.0, 0.5 + reconnects * 0.5)


func close() -> void:
	auto_reconnect = false
	if ws != null:
		ws.close()
	status = "closed"


func drop_connection() -> void:
	# Simulace výpadku (testy): zavře spojení, reconnect proběhne automaticky.
	if ws != null:
		ws.close()


func is_open() -> bool:
	return status == "open"


func poll() -> void:
	if ws == null:
		return
	if status == "closed":
		if auto_reconnect and url != "" and _now() >= _retry_at:
			reconnects += 1
			_open()
		return
	ws.poll()
	var st := ws.get_ready_state()
	match st:
		WebSocketPeer.STATE_OPEN:
			if status != "open":
				status = "open"
				_on_open()
			while ws.get_available_packet_count() > 0:
				var txt := ws.get_packet().get_string_from_utf8()
				var msg := Protocol.parse(txt)
				if not msg.is_empty():
					_on_message(msg)
		WebSocketPeer.STATE_CLOSED:
			var was := status == "open"
			status = "closed"
			if was:
				disconnected.emit()
			_schedule_retry()


func _on_open() -> void:
	var resumed := _was_open and token != ""
	_was_open = true
	connected.emit()
	if resumed:
		# Obnova po výpadku: přihlášení tokenem a znovuotevření kampaně od last_seq.
		var rid := _next_id()
		_callbacks[rid] = func(t, p):
			if t == Protocol.AUTH_OK and campaign_id != "":
				request(Protocol.CAMPAIGN_OPEN, {"campaign_id": campaign_id, "last_seq": last_seq, "view": campaign_view})
		ws.send_text(Protocol.make(Protocol.AUTH_RESUME, {"token": token}, rid))
	for q in _queue:
		ws.send_text(q)
	_queue.clear()


func _next_id() -> String:
	_counter += 1
	return "r%d" % _counter


func request(t: String, p: Dictionary = {}, cb: Callable = Callable()) -> String:
	var rid := _next_id()
	if cb.is_valid():
		_callbacks[rid] = cb
	if t == Protocol.CAMPAIGN_OPEN:
		campaign_id = str(p.get("campaign_id", ""))
		campaign_view = str(p.get("view", ""))
		last_seq = int(p.get("last_seq", 0))
	elif t == Protocol.CAMPAIGN_CLOSE or t == Protocol.AUTH_LOGOUT:
		campaign_id = ""
		campaign_view = ""
		last_seq = 0
	var text := Protocol.make(t, p, rid)
	if status == "open":
		ws.send_text(text)
	else:
		_queue.append(text)
	return rid


func _on_message(msg: Dictionary) -> void:
	var t: String = msg["t"]
	var p: Dictionary = msg["p"]
	var rid: String = msg.get("id", "")
	if t == Protocol.AUTH_OK:
		token = str(p.get("token", token))
		user = p.get("user", {})
	_track_seq(t, p)
	message.emit(t, p, rid)
	if rid != "" and _callbacks.has(rid):
		var cb: Callable = _callbacks[rid]
		_callbacks.erase(rid)
		cb.call(t, p)


func _track_seq(t: String, p: Dictionary) -> void:
	if t == Protocol.CAMPAIGN_SNAPSHOT or t == Protocol.STATE_PATCH:
		last_seq = maxi(last_seq, int(p.get("seq", 0)))
	elif t == Protocol.EVENTS:
		for e in p.get("events", []):
			last_seq = maxi(last_seq, int(e.get("seq", 0)))
