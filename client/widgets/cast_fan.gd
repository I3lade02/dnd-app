# cast_fan.gd – vějíř portrétových karet (úvodní obrazovka). Karty se při otevření jednou rozevřou;
# s vypnutými animacemi stojí rovnou na místě.
class_name CastFan
extends Control

var ids: Array = []
var _cards: Array = []
var _t := 1.0               # 0 = složené, 1 = rozevřené


static func make(portrait_ids: Array) -> CastFan:
	var f := CastFan.new()
	f.ids = portrait_ids.filter(func(i): return UISkin.portrait_texture(str(i)) != null)
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return f


func _ready() -> void:
	for id in ids:
		var c := PortraitView.make_card(str(id), 160, 200)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.framed = true
		add_child(c)
		_cards.append(c)
	resized.connect(_layout)
	if Juice.inst != null and Juice.inst.anim_speed > 0.0:
		_t = 0.0
		var tw := create_tween()
		tw.tween_method(_set_t, 0.0, 1.0, 0.9 / Juice.inst.anim_speed).set_trans(Tween.TRANS_BACK) \
			.set_ease(Tween.EASE_OUT).set_delay(0.15)
	_layout()


func _set_t(v: float) -> void:
	_t = v
	_layout()


func _layout() -> void:
	var n := _cards.size()
	if n == 0 or size.x <= 0:
		return
	var w := clampf(size.x / (n * 0.62 + 1.4), 80.0, 190.0)
	var h := w * 1.26
	var step := w * 0.62
	var total := step * (n - 1) + w
	var x0 := (size.x - total) / 2.0
	var mid := (n - 1) / 2.0
	for i in n:
		var c: PortraitView = _cards[i]
		var k := (i - mid) / maxf(1.0, mid)          # -1 … 1
		c.size = Vector2(w, h)
		c.custom_minimum_size = Vector2(w, h)
		c.pivot_offset = Vector2(w / 2.0, h)
		var fx := x0 + i * step
		var cx := (size.x - w) / 2.0
		c.position = Vector2(lerpf(cx, fx, _t), (size.y - h) / 2.0 + absf(k) * h * 0.08 * _t)
		c.rotation = deg_to_rad(k * 9.0 * _t)
		c.z_index = int(n - absf(i - mid) * 2)
