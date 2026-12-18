# dice_popup.gd – kostka uprostřed obrazovky: nakreslený d20 (šestiúhelník s vnitřním trojúhelníkem),
# 0,6 s rychle střídá čísla, pak dopadne. Přirozená 20 zlatě, přirozená 1 červeně, pod tím výsledek
# („+5 = 17 proti AC 15 → ZÁSAH“).
class_name DicePopup
extends Control

var _value := 20
var _sides := 20
var _final := 20
var _t := 0.0
var _roll_time := 0.6
var _hold_time := 0.9
var _active := false
var _text := ""
var _title := ""
var _extra: Array = []       # další kostky (výhoda/nevýhoda): [hodnota]
var _kept := -1
var _speed := 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func show_roll(title: String, sides: int, results: Array, kept: int, text: String, speed: float = 1.0) -> void:
	_title = title
	_sides = sides
	_final = kept
	_kept = kept
	_extra = results.duplicate()
	_text = text
	_t = 0.0
	_speed = maxf(0.25, speed)
	_roll_time = 0.6 / _speed
	_hold_time = 1.0 / _speed
	_active = true
	visible = true
	queue_redraw()


func duration() -> float:
	return _roll_time + _hold_time


func is_busy() -> bool:
	return _active


func _process(delta: float) -> void:
	if not _active:
		return
	_t += delta
	if _t < _roll_time:
		_value = randi_range(1, _sides)
	else:
		_value = _final
	if _t > _roll_time + _hold_time:
		_active = false
		visible = false
	queue_redraw()


func _draw() -> void:
	if not _active:
		return
	var center := size / 2.0 + Vector2(0, -60)
	var landed := _t >= _roll_time
	var k := clampf((_t - _roll_time - _hold_time + 0.25) / 0.25, 0.0, 1.0)
	var alpha := 1.0 - k
	var bounce := 1.0
	if landed:
		var lt := _t - _roll_time
		bounce = 1.0 + 0.18 * exp(-lt * 9.0) * cos(lt * 30.0)
	else:
		bounce = 0.9 + 0.08 * sin(_t * 50.0)
	var r := 78.0 * bounce
	var col := Color(0.2, 0.22, 0.3, 0.96 * alpha)
	var edge := Color(0.85, 0.85, 0.9, alpha)
	var nat20 := landed and _sides == 20 and _final == 20
	var nat1 := landed and _sides == 20 and _final == 1
	if nat20:
		col = Color(0.55, 0.42, 0.1, 0.97 * alpha)
		edge = Color(1.0, 0.85, 0.35, alpha)
		for i in 10:
			var a := TAU * i / 10.0 + _t * 2.0
			draw_line(center + Vector2(cos(a), sin(a)) * (r + 10), center + Vector2(cos(a), sin(a)) * (r + 30 + 8 * sin(_t * 9 + i)), Color(1, 0.85, 0.3, alpha * 0.8), 3.0)
	elif nat1:
		col = Color(0.5, 0.1, 0.1, 0.97 * alpha)
		edge = Color(1.0, 0.4, 0.35, alpha)
	# Pozadí za kostkou
	draw_rect(Rect2(center + Vector2(-260, -120), Vector2(520, 290)), Color(0, 0, 0, 0.35 * alpha))
	var rot := 0.0 if landed else _t * 12.0
	var hexpts := PackedVector2Array()
	for i in 6:
		var a := rot + PI / 6.0 + TAU * i / 6.0
		hexpts.append(center + Vector2(cos(a), sin(a)) * r)
	draw_colored_polygon(hexpts, col)
	hexpts.append(hexpts[0])
	draw_polyline(hexpts, edge, 3.0, true)
	if _sides == 20:
		var tri := PackedVector2Array()
		for i in 3:
			var a2 := rot - PI / 2.0 + TAU * i / 3.0
			tri.append(center + Vector2(cos(a2), sin(a2)) * r * 0.62)
		tri.append(tri[0])
		draw_polyline(tri, Color(edge, alpha * 0.6), 2.0, true)
		for i in 3:
			draw_line(tri[i], hexpts[(i * 2 + 5) % 6], Color(edge, alpha * 0.35), 1.5)
	var font := ThemeDB.fallback_font
	var vs := str(_value) if _value >= 0 else "?"
	var fs := 52
	var tw := font.get_string_size(vs, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string_outline(font, center + Vector2(-tw / 2, 18), vs, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, alpha))
	draw_string(font, center + Vector2(-tw / 2, 18), vs, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, alpha))
	# Titulek
	var tt := _title
	var tsw := font.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	draw_string(font, center + Vector2(-tsw / 2, -r - 14), tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0.95, 0.9, 0.8, alpha))
	# Druhá kostka u výhody/nevýhody
	if landed and _extra.size() > 1:
		var others: Array = []
		for v in _extra:
			others.append(str(v))
		var os := "hody: " + " / ".join(others)
		var osw := font.get_string_size(os, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string(font, center + Vector2(-osw / 2, r + 22), os, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.8, 0.8, 0.8, alpha))
	if landed and _text != "":
		var txc := Color(1, 1, 1, alpha)
		if _text.contains("ZÁSAH") or _text.contains("úspěch") or _text.contains("ÚSPĚCH"):
			txc = Color(0.55, 1.0, 0.55, alpha)
		if _text.contains("VEDLE") or _text.contains("neúspěch") or _text.contains("NEÚSPĚCH"):
			txc = Color(1.0, 0.55, 0.5, alpha)
		if nat20:
			txc = Color(1, 0.85, 0.3, alpha)
		var fs2 := 26
		var sw := font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
		draw_string_outline(font, center + Vector2(-sw / 2, r + 58), _text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, 5, Color(0, 0, 0, alpha))
		draw_string(font, center + Vector2(-sw / 2, r + 58), _text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, txc)
