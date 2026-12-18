# server_main.gd – vstup headless serveru (placeholder pro M0, plná verze v M4).
extends Node

var args: Dictionary = {}


func _ready() -> void:
	print("[server] start, args=", args)
