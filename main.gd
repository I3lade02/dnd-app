# main.gd – vstupní bod projektu. Podle argumentů spustí buď headless server (--server),
# nebo klienta (výchozí). Argumenty se předávají za "--", např.:
#   godot --headless --path . -- --server --port=9080 --dev
#   godot --path . -- --server-url=ws://127.0.0.1:9080 --dev-user=dm
extends Node

const ServerMain = preload("res://server/server_main.gd")
const ClientMain = preload("res://client/client_main.gd")


static func parse_args() -> Dictionary:
	# Vrátí {"server": true, "port": "9080", ...} z OS.get_cmdline_user_args() (+ OS.get_cmdline_args() pro jistotu).
	var out := {}
	var all: Array = []
	all.append_array(OS.get_cmdline_user_args())
	for a in OS.get_cmdline_args():
		if a.begins_with("--server") or a.begins_with("--port=") or a.begins_with("--data-dir=") \
				or a == "--dev" or a.begins_with("--dev-user=") or a == "--local" or a.begins_with("--view="):
			if not all.has(a):
				all.append(a)
	for a in all:
		var s := String(a)
		if not s.begins_with("--"):
			continue
		s = s.substr(2)
		var eq := s.find("=")
		if eq >= 0:
			out[s.substr(0, eq)] = s.substr(eq + 1)
		else:
			out[s] = true
	return out


func _ready() -> void:
	var args := parse_args()
	if args.has("server"):
		var server := ServerMain.new()
		server.name = "ServerMain"
		server.args = args
		add_child(server)
	else:
		var client := ClientMain.new()
		client.name = "ClientMain"
		client.args = args
		add_child(client)
