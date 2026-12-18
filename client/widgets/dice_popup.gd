# dice_popup.gd – kostky uprostřed obrazovky (kap. 10, M12): každá kostka má svůj tvar (d4 trojúhelník, d6 čtverec,
# d8 kosočtverec, d10 „drak“, d12 pětiúhelník, d20 šestiúhelník s trojúhelníkem). Kostky přiletí s odskoky a rotací,
# čísla se rychle střídají, pak dopadnou (pružné doskočení, stín, zvuk). Přirozená 20 zlatě, přirozená 1 červeně;
# u výhody/nevýhody jsou vidět obě d20 (nepoužitá ztlumená a přeškrtnutá). Hody zranění/léčení jako řada menších
# kostek. Pod tím výsledek („+5 = 17 proti AC 15 » ZÁSAH“).
class_name DicePopup
extends Control

var _dice: Array = []        # [{sides, value, shown}]
var _kept := -1              # index použité kostky (d20), -1 = všechny (součet)
var _t := 0.0
var _roll_time := 0.6
var _hold_time := 0.9
var _active := false
var _text := ""
var _title := ""
var _tint := Color(0.2, 0.22, 0.3)
var _small := false
var _landed_fx := false
var _tick := 0.0
var _panel := StyleBoxFlat.new()


func _ready() -> void:
	visible = false
	_panel.set_corner_radius_all(18)
	_panel.set_border_width_all(2)
	_panel.shadow_size = 12
	_panel.shadow_offset = Vector2(0, 5)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func show_roll(title: String, sides: int, results: Array, kept: int, text: String) -> void:
	# Hod d20 (útok, záchrana, ověření): results = všechny kostky (výhoda 2), kept = použitá hodnota.
	_dice = []
	var vals: Array = results if results.size() > 0 else [kept]
	for v in vals:
		_dice.append({"sides": sides, "value": int(v), "shown": randi_range(1, sides)})
	_kept = maxi(0, vals.find(kept)) if vals.size() > 1 else 0
	if kept < 0:
		_dice = [{"sides": sides, "value": -1, "shown": randi_range(1, sides)}]
	_tint = Color(0.2, 0.22, 0.3)
	_small = false
	_start(title, text, 0.6, 1.0)


func show_multi(title: String, sides_list: Array, results: Array, text: String, tint: Color) -> void:
	# Hod více kostek (zranění, léčení): všechny se sčítají.
	_dice = []
	for i in results.size():
		var s := int(sides_list[i] if i < sides_list.size() else (sides_list[-1] if sides_list.size() > 0 else 6))
		_dice.append({"sides": s, "value": int(results[i]), "shown": randi_range(1, maxi(1, s))})
	_kept = -1
	_tint = tint
	_small = true
	_start(title, text, 0.4, 0.75)


func _start(title: String, text: String, roll: float, hold: float) -> void:
	_title = title
	_text = text
	_t = 0.0
	_tick = 0.0
	_roll_time = roll
	_hold_time = hold
	_landed_fx = false
	_active = true
	visible = true
	Juice.play("dice", randf_range(0.95, 1.08), -2.0 if _small else 0.0)
	queue_redraw()


func duration() -> float:
	return _roll_time + _hold_time


func is_busy() -> bool:
	return _active


func cancel() -> void:
	_active = false
	visible = false
	_dice.clear()


func _process(delta: float) -> void:
	if not _active:
		return
	delta *= Juice.speed()
	_t += delta
	_tick -= delta
	if _t < _roll_time:
		if _tick <= 0.0:
			_tick = 0.045
			for d in _dice:
				d["shown"] = randi_range(1, maxi(1, int(d["sides"])))
	else:
		for d in _dice:
			d["shown"] = d["value"]
		if not _landed_fx:
			_landed_fx = true
			Juice.play("land", randf_range(0.9, 1.1), -3.0 if _small else 0.0)
			if not _small and _is_nat(20):
				Juice.play("crit", 1.0, -4.0)
			elif not _small and _is_nat(1):
				Juice.play("nat1", 1.0, -3.0)
	if _t > _roll_time + _hold_time:
		cancel()
	queue_redraw()


func _is_nat(n: int) -> bool:
	if _dice.is_empty() or _kept < 0:
		return false
	var d: Dictionary = _dice[_kept]
	return int(d["sides"]) == 20 and int(d["value"]) == n


static func die_points(sides: int, c: Vector2, r: float, rot: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match sides:
		4:
			for i in 3:
				var a := rot - PI / 2.0 + TAU * i / 3.0
				pts.append(c + Vector2(cos(a), sin(a)) * r * 1.1)
		6:
			for i in 4:
				var a2 := rot + PI / 4.0 + TAU * i / 4.0
				pts.append(c + Vector2(cos(a2), sin(a2)) * r)
		8:
			for v in [Vector2(0, -1.15), Vector2(0.85, 0), Vector2(0, 1.15), Vector2(-0.85, 0)]:
				pts.append(c + (v * r).rotated(rot))
		10, 100:
			for v2 in [Vector2(0, -1.1), Vector2(0.9, -0.05), Vector2(0, 1.0), Vector2(-0.9, -0.05)]:
				pts.append(c + (v2 * r).rotated(rot))
		12:
			for i in 5:
				var a3 := rot - PI / 2.0 + TAU * i / 5.0
				pts.append(c + Vector2(cos(a3), sin(a3)) * r)
		_:
			for i in 6:
				var a4 := rot + PI / 6.0 + TAU * i / 6.0
				pts.append(c + Vector2(cos(a4), sin(a4)) * r)
	return pts


func _draw_die(d: Dictionary, c: Vector2, r: float, rot: float, alpha: float, dim: bool, base: Color, edge: Color) -> void:
	var sides := int(d["sides"])
	var pts := die_points(sides, c, r, rot)
	# Stín
	draw_set_transform(c + Vector2(4, r * 1.05), 0, Vector2(1.0, 0.28))
	draw_circle(Vector2.ZERO, r * 0.9, Color(0, 0, 0, 0.35 * alpha))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	var col := base
	col.a *= alpha * (0.45 if dim else 1.0)
	var ed := edge
	ed.a *= alpha * (0.5 if dim else 1.0)
	draw_colored_polygon(pts, col)
	# Odlesk (o kousek menší a výš posazený světlejší tvar)
	var hl := PackedVector2Array()
	for p in pts:
		hl.append(c + (p - c) * 0.82 + Vector2(0, -r * 0.08))
	draw_colored_polygon(hl, Color(1, 1, 1, 0.06 * alpha))
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, ed, 3.0, true)
	var inner := Color(ed, ed.a * 0.45)
	match sides:
		20:
			var tri := PackedVector2Array()
			for i in 3:
				var a := rot - PI / 2.0 + TAU * i / 3.0
				tri.append(c + Vector2(cos(a), sin(a)) * r * 0.62)
			for i in 3:
				draw_line(tri[i], tri[(i + 1) % 3], inner, 2.0, true)
				var tip := (i * 2 + 4) % 6
				var left := pts[(tip + 5) % 6]
				var right := pts[(tip + 1) % 6]
				draw_colored_polygon(PackedVector2Array([left, pts[tip], right, tri[i]]), Color(1, 1, 1, 0.09 * alpha))
				draw_line(tri[i], left, inner, 1.5, true)
				draw_line(tri[i], right, inner, 1.5, true)
		8:
			draw_line(pts[1], pts[3], inner, 1.5, true)
		10, 100:
			var mid := c + Vector2(0, r * 0.25).rotated(rot)
			draw_line(pts[0], mid, inner, 1.5, true)
			draw_line(pts[1], mid, inner, 1.5, true)
			draw_line(pts[3], mid, inner, 1.5, true)
		12:
			var pent := PackedVector2Array()
			for p2 in pts:
				pent.append(c + (p2 - c) * 0.55)
			pent.append(pent[0])
			draw_polyline(pent, inner, 1.5, true)
	var font := ThemeDB.fallback_font
	var vs := str(d["shown"]) if int(d["value"]) >= 0 or _t < _roll_time else "?"
	var fs := int(r * (0.62 if vs.length() < 3 else 0.48))
	var tw := font.get_string_size(vs, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var tp := c + Vector2(-tw / 2, fs * 0.36 + (r * 0.12 if sides == 4 else 0.0))
	draw_string_outline(font, tp, vs, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, alpha * (0.5 if dim else 1.0)))
	draw_string(font, tp, vs, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, alpha * (0.5 if dim else 1.0)))
	if dim and _t >= _roll_time:
		draw_line(c + Vector2(-r * 0.8, r * 0.5), c + Vector2(r * 0.8, -r * 0.5), Color(1, 0.4, 0.35, alpha * 0.8), 3.0)


func _draw() -> void:
	if not _active or _dice.is_empty():
		return
	var landed := _t >= _roll_time
	var k_out := clampf((_t - _roll_time - _hold_time + 0.25) / 0.25, 0.0, 1.0)
	var alpha := 1.0 - k_out
	var nat20 := landed and _is_nat(20)
	var nat1 := landed and _is_nat(1)
	var n := _dice.size()
	var r := (78.0 if n == 1 else 62.0) if not _small else (40.0 if n <= 6 else 30.0)
	var per_row := n if not _small else mini(n, 8)
	var rows := int(ceil(float(n) / per_row))
	var gap := r * 2.5
	var center := size / 2.0 - Vector2(0, (rows - 1) * gap / 2.0 + 8.0)
	var font := ThemeDB.fallback_font
	var fs := 22 if _small else 25
	var tw := font.get_string_size(_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	var sw := font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var bw := minf(size.x - 24, maxf(440, maxf(per_row * gap + 52.0, maxf(sw, tw) + 60)))
	var ty := (rows - 1) * gap + r + (51 if _small else 66)
	var box := Rect2(center - Vector2(bw / 2.0, r + 68), Vector2(bw, ty + r + 94))
	var trim := UISkin.ACCENT if nat20 else (UISkin.DANGER if nat1 else _tint.lightened(0.4))
	_panel.bg_color = Color(UISkin.BG.lerp(_tint, 0.22), 0.95 * alpha)
	_panel.border_color = Color(trim, 0.85 * alpha)
	_panel.shadow_color = Color(0, 0, 0, 0.4 * alpha)
	draw_style_box(_panel, box)
	if nat20:
		var origin := center + Vector2((_kept - (n - 1) / 2.0) * gap, 0)
		for i in 12:
			var a := TAU * i / 12.0 + _t * 2.0
			var rr := r + 6.0
			draw_line(origin + Vector2(cos(a), sin(a)) * rr, origin + Vector2(cos(a), sin(a)) * (rr + 15 + 7 * sin(_t * 9 + i)), Color(1, 0.85, 0.3, alpha * 0.8), 3.0)
	var base := _tint
	var edge := Color(0.85, 0.85, 0.9)
	if nat20:
		base = Color(0.55, 0.42, 0.1)
		edge = Color(1.0, 0.85, 0.35)
	elif nat1:
		base = Color(0.5, 0.1, 0.1)
		edge = Color(1.0, 0.4, 0.35)
	base.a = 0.96
	for i in n:
		var row := i / per_row
		var col_i := i % per_row
		var in_row := mini(per_row, n - row * per_row)
		var slot := center + Vector2((col_i - (in_row - 1) / 2.0) * gap, row * gap)
		# Přílet: z levé strany po oblouku s odskoky, rotace se zpomaluje; po dopadu pružné doskočení.
		var delay := minf(0.05, 0.16 / maxi(1, n - 1)) * i
		var k := clampf((_t - delay) / maxf(0.01, _roll_time - delay), 0.0, 1.0)
		var pos := slot
		var rot := 0.0
		var sc := 1.0
		if k < 1.0:
			var e := 1.0 - pow(1.0 - k, 3.0)
			pos = slot + Vector2(lerpf(-320.0, 0.0, e), -absf(sin(k * PI * 2.5)) * 90.0 * (1.0 - k))
			rot = (1.0 - e) * (9.0 + i * 0.7)
			sc = lerpf(0.85, 1.16, k) + 0.1 * sin(k * 30.0) * (1.0 - k)
		else:
			var lt := _t - _roll_time
			sc = 1.0 + 0.16 * exp(-lt * 9.0) * cos(lt * 30.0)
		var dim := _kept >= 0 and n > 1 and i != _kept and landed
		var b2 := base
		var e2 := edge
		if dim:
			b2 = _tint
			e2 = Color(0.85, 0.85, 0.9)
		_draw_die(_dice[i], pos, r * sc * (0.8 if dim else 1.0), rot, alpha, dim, b2, e2)
	var title_pos := Vector2(box.position.x + 18, center.y - r - 35)
	draw_string(font, title_pos, _title, HORIZONTAL_ALIGNMENT_CENTER, bw - 36, 20, Color(UISkin.TEXT, alpha))
	if landed and _text != "":
		var txc := Color(1, 1, 1, alpha)
		if _text.contains(tr("VEDLE")) or _text.contains(tr("neúspěch")):
			txc = Color(1.0, 0.55, 0.5, alpha)
		elif _text.contains(tr("ZÁSAH")) or _text.contains(tr("úspěch")):
			txc = Color(0.55, 1.0, 0.55, alpha)
		if nat20 or _text.contains(tr("KRITICKÝ ZÁSAH!")):
			txc = Color(1, 0.85, 0.3, alpha)
		var result_pos := Vector2(box.position.x + 18, center.y + ty)
		draw_string(font, result_pos, _text, HORIZONTAL_ALIGNMENT_CENTER, bw - 36, fs, txc)
