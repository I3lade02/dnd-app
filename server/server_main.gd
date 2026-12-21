# server_main.gd – vstup headless serveru: TCPServer + WebSocketPeer, předává zprávy do ServerCore.
# Argumenty: --port=9080, --data-dir=<cesta> (výchozí user://server_data), --dev (demo data, účty bez hesel).
extends Node

const BUFFER_BYTES := 8 * 1024 * 1024

var args: Dictionary = {}
var core: ServerCore
var tcp := TCPServer.new()
var peers: Dictionary = {}   # id -> {ws: WebSocketPeer, open: bool, ip}
var _next_id := 1
var _tick_acc := 0.0


func _ready() -> void:
	var port := int(args.get("port", Protocol.DEFAULT_PORT))
	var data_dir := str(args.get("data-dir", "user://server_data"))
	if data_dir.begins_with("~"):
		data_dir = OS.get_environment("HOME") + data_dir.substr(1)
	if data_dir.begins_with("user://"):
		data_dir = ProjectSettings.globalize_path(data_dir)
	var dev := args.has("dev")
	if dev:
		print("[server] POZOR: režim --dev (účty bez hesel). Nepoužívej v produkci!")
	core = ServerCore.new(data_dir, dev, _send)
	core.can_send = _can_send
	var err := tcp.listen(port, str(args.get("bind", "*")))
	if err != OK:
		push_error("[server] nelze poslouchat na portu %d (chyba %d)" % [port, err])
		print("[server] CHYBA: port %d je obsazený nebo nedostupný" % port)
		get_tree().quit(2)
		return
	print("[server] Tabletop server běží: ws://0.0.0.0:%d  data: %s" % [port, data_dir])


func _send(conn_id: int, text: String) -> void:
	var p: Dictionary = peers.get(conn_id, {})
	if p.is_empty():
		return
	var ws: WebSocketPeer = p["ws"]
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(text)


func _can_send(conn_id: int) -> bool:
	# Stahování assetů čeká, dokud odchozí buffer spojení neklesne pod čtvrtinu (BUFFER_BYTES = 8 MiB).
	var p: Dictionary = peers.get(conn_id, {})
	if p.is_empty():
		return false
	var ws: WebSocketPeer = p["ws"]
	return ws.get_ready_state() == WebSocketPeer.STATE_OPEN and ws.get_current_outbound_buffered_amount() < BUFFER_BYTES / 4


func _process(delta: float) -> void:
	while tcp.is_connection_available():
		var conn := tcp.take_connection()
		var ws := WebSocketPeer.new()
		ws.inbound_buffer_size = BUFFER_BYTES
		ws.outbound_buffer_size = BUFFER_BYTES
		ws.max_queued_packets = 8192
		if ws.accept_stream(conn) != OK:
			continue
		var id := _next_id
		_next_id += 1
		peers[id] = {"ws": ws, "open": false, "ip": conn.get_connected_host()}
	var closed: Array = []
	for id in peers:
		var p: Dictionary = peers[id]
		var ws: WebSocketPeer = p["ws"]
		ws.poll()
		var st := ws.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN:
			if not p["open"]:
				p["open"] = true
				core.connect_client(id, p["ip"])
			while ws.get_available_packet_count() > 0:
				var pkt := ws.get_packet()
				if pkt.size() > Protocol.MAX_MESSAGE_BYTES:
					continue
				core.handle_text(id, pkt.get_string_from_utf8())
		elif st == WebSocketPeer.STATE_CLOSED:
			closed.append(id)
	for id in closed:
		if peers[id]["open"]:
			core.disconnect_client(id)
		peers.erase(id)
	core.pump_downloads()
	_tick_acc += delta
	if _tick_acc >= 0.25:
		_tick_acc = 0.0
		core.tick()


func _exit_tree() -> void:
	tcp.stop()
