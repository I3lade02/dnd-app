# touch_nav.gd – dotykové ovládání mapy: jeden prst posouvá, dva prsty přibližují a posouvají, krátké klepnutí = klik.
# Widget mu v _gui_input předá každou událost; true = vyřízeno, dál se nezpracovává (platí i pro myš, kterou Godot
# z dotyku dopočítává – ta by jinak klikla hned při položení prstu).
class_name TouchNav
extends RefCounted

const TAP_SLOP := 12.0               # o kolik smí prst ujet, aby to pořád bylo klepnutí

var enabled := true
var used := false                    # poslední vstup byl dotyk (obrazovky pak ukážou tlačítka místo „pravého kliku“)
var on_tap: Callable                 # (pozice)
var on_pan: Callable                 # (posun)
var on_zoom: Callable                # (střed, násobek)

var _fingers: Dictionary = {}        # index prstu -> pozice
var _start := Vector2.ZERO
var _moved := false                  # posun nebo druhý prst: už to není klepnutí


func reset() -> void:
	# Ztráta fokusu, skrytí: zvednutí prstu už nemusí přijít.
	_fingers.clear()
	_moved = false


func busy() -> bool:
	return not _fingers.is_empty()


func handle(ev: InputEvent) -> bool:
	if not enabled:
		return false
	if ev is InputEventScreenTouch:
		var t := ev as InputEventScreenTouch
		used = true
		if t.pressed:
			if _fingers.is_empty():
				_start = t.position
				_moved = false
			else:
				_moved = true
			_fingers[t.index] = t.position
		else:
			var tap := _fingers.size() == 1 and _fingers.has(t.index) and not _moved and not t.canceled
			_fingers.erase(t.index)
			if tap:
				on_tap.call(t.position)
		return true
	if ev is InputEventScreenDrag:
		_drag(ev as InputEventScreenDrag)
		return true
	if ev is InputEventMouse:
		if ev.device == InputEvent.DEVICE_ID_EMULATION:
			return true
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			used = false
	return false


func _drag(d: InputEventScreenDrag) -> void:
	if not _fingers.has(d.index):
		return
	var before := _fingers.duplicate()
	_fingers[d.index] = d.position
	if _fingers.size() == 1:
		if not _moved and d.position.distance_to(_start) < TAP_SLOP:
			_fingers[d.index] = before[d.index]      # nic se neztratí: posun naskočí, až prst ujede dál
			return
		_moved = true
		on_pan.call(d.position - before[d.index])
		return
	var ids := _fingers.keys()
	var a0: Vector2 = before[ids[0]]
	var b0: Vector2 = before[ids[1]]
	var a1: Vector2 = _fingers[ids[0]]
	var b1: Vector2 = _fingers[ids[1]]
	var mid := (a1 + b1) / 2.0
	on_pan.call(mid - (a0 + b0) / 2.0)
	if a0.distance_to(b0) > 10.0 and a1.distance_to(b1) > 10.0:
		on_zoom.call(mid, a1.distance_to(b1) / a0.distance_to(b0))
