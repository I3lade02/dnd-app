# portrait_view.gd – kulatý portrét v UI (karta postavy, přehled postav, iniciativa, výběr portrétu).
# Bez obrázku kreslí barevné kolečko s iniciálami, stejně jako token na mapě.
class_name PortraitView
extends Control

var portrait := ""
var ring := Color(0.36, 0.62, 0.92)
var fallback_name := ""
var full := false            # true = celý obrázek (karta postavy), false = výřez hlavy (jako token)
var card := false            # true = obdélník se zaoblenými rohy (karta v přehledu družiny), false = kolečko
var dim := false             # šedě (padlá postava)
var framed := false          # stín a světlý okraj (karty ve vějíři na úvodní obrazovce)


static func make(id: String, diameter: float, ring_color: Color = Color(0.36, 0.62, 0.92), name: String = "", full_image: bool = false) -> PortraitView:
	var p := PortraitView.new()
	p.portrait = id
	p.ring = ring_color
	p.fallback_name = name
	p.full = full_image
	p.custom_minimum_size = Vector2(diameter, diameter)
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	return p


func set_portrait(id: String) -> void:
	portrait = id
	queue_redraw()


static func make_card(id: String, w: float, h: float, name: String = "") -> PortraitView:
	var p := make(id, w, Color(0, 0, 0, 0), name, true)
	p.card = true
	p.custom_minimum_size = Vector2(w, h)
	return p


func _draw() -> void:
	if card:
		_draw_card()
		return
	var r := minf(size.x, size.y) / 2.0
	var c := size / 2.0
	draw_circle(c, r, ring)
	var tex := UISkin.portrait_texture(portrait)
	if tex != null:
		UISkin.draw_portrait_circle(self, tex, c, r - maxf(2.0, r * 0.08), Color.WHITE,
			Rect2(0.04, 0.0, 0.92, 0.92) if full else UISkin.PORTRAIT_TOKEN_UV)
	elif fallback_name != "":
		var font := ThemeDB.fallback_font
		var fs := int(clampf(r * 0.75, 9, 48))
		var t := UISkin.initials(fallback_name)
		var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, c + Vector2(-w / 2.0, fs * 0.35), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


func _draw_card() -> void:
	# Portrét jako obdélník se zaoblenými rohy; obrázek (čtverec) se ořízne na poměr stran karty, hlava zůstane.
	var rad := 10.0
	var pts := PackedVector2Array()
	var corners := [[Vector2(rad, rad), PI], [Vector2(size.x - rad, rad), PI * 1.5], [Vector2(size.x - rad, size.y - rad), 0.0],
		[Vector2(rad, size.y - rad), PI * 0.5]]
	for c in corners:
		for i in 7:
			var a: float = c[1] + (PI / 2.0) * i / 6.0
			pts.append(c[0] + Vector2(cos(a), sin(a)) * rad)
	var tex := UISkin.portrait_texture(portrait)
	if tex == null:
		draw_colored_polygon(pts, UISkin.PANEL_LIGHT)
		if fallback_name != "":
			var font := UITheme.heading_font()
			var fs := int(clampf(size.x * 0.28, 12, 64))
			var t := UISkin.initials(fallback_name)
			var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, size / 2.0 + Vector2(-w / 2.0, fs * 0.35), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UISkin.TEXT_DIM)
		return
	var aspect := size.x / maxf(1.0, size.y)
	var src := Rect2(0, 0, 1, 1)
	if aspect < 1.0:
		src = Rect2((1.0 - aspect) / 2.0, 0, aspect, 1)
	else:
		src = Rect2(0, 0, 1, 1.0 / aspect)
	var uvs := PackedVector2Array()
	for p in pts:
		uvs.append(src.position + Vector2(p.x / size.x, p.y / size.y) * src.size)
	var mod := Color(0.55, 0.55, 0.55) if dim else Color.WHITE
	if framed:
		var sh := PackedVector2Array()
		for p in pts:
			sh.append(p + Vector2(0, 10))
		draw_colored_polygon(sh, Color(0, 0, 0, 0.45))
	draw_colored_polygon(pts, mod, uvs, tex)
	if framed:
		var loop := pts.duplicate()
		loop.append(pts[0])
		draw_polyline(loop, Color(UISkin.PARCHMENT, 0.55), 2.0, true)
	if dim:
		draw_colored_polygon(pts, Color(0.1, 0.08, 0.07, 0.35))
