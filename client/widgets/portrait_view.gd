# portrait_view.gd – kulatý portrét v UI (karta postavy, přehled postav, iniciativa, výběr portrétu).
# Bez obrázku kreslí barevné kolečko s iniciálami, stejně jako token na mapě.
class_name PortraitView
extends Control

var portrait := ""
var ring := Color(0.36, 0.62, 0.92)
var fallback_name := ""
var full := false            # true = celý obrázek (karta postavy), false = výřez hlavy (jako token)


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


func _draw() -> void:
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
