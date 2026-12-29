# reaction_dialog.gd – dialog výzvy: reakce (příležitostný útok, Shield) s odpočtem, nebo zadání výsledku
# fyzické kostky (pole pro každou kostku + „hodit digitálně“). DM vidí i výzvy hráčů a může odpovědět za ně.
class_name ReactionDialog
extends PanelContainer

signal answered(prompt_id: String, payload: Dictionary)

var prompt: Dictionary = {}
var _received_ms := 0
var _bar: ProgressBar
var _box: VBoxContainer
var _spins: Array = []


func _init() -> void:
	visible = false
	custom_minimum_size = Vector2(460, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.11, 0.1, 0.97)
	sb.border_color = UISkin.ACCENT
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	add_theme_stylebox_override("panel", sb)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 10)
	add_child(_box)


func show_prompt(p: Dictionary, names_cb: Callable, is_dm: bool) -> void:
	prompt = p
	_received_ms = Time.get_ticks_msec()
	custom_minimum_size = Vector2(minf(460.0, UITheme.screen_size().x - 16.0), 0)      # telefon: ať nepřečnívá
	UITheme.clear(_box)
	_spins.clear()
	var kind := str(p.get("kind", ""))
	var d: Dictionary = p.get("data", {})
	var mine := bool(p.get("mine", false))
	var who: String = names_cb.call(str(p.get("creature_id", "")))
	match kind:
		"opportunity_attack":
			_box.add_child(UITheme.title("Příležitostný útok", 22))
			_box.add_child(_lbl(str(d.get("text", "")) + ("" if mine else "\n(Výzva pro hráče postavy %s – můžeš odpovědět za něj.)" % who), 16))
			var row := HFlowContainer.new()
			for a in d.get("attacks", []):
				row.add_child(UITheme.button("Útočit: %s" % str(a.get("name", "")), func(): _send({"choice": "yes", "option": a.get("id", "")})))
			row.add_child(UITheme.button("Nechat utéct", func(): _send({"choice": "no"})))
			_box.add_child(row)
		"shield":
			_box.add_child(UITheme.title("Shield?", 22))
			_box.add_child(_lbl(str(d.get("text", "")) + ("" if mine else "\n(Výzva pro hráče postavy %s.)" % who), 16))
			_box.add_child(UITheme.hbox([UITheme.button("Seslat Shield (+5 AC)", func(): _send({"choice": "yes"})),
				UITheme.button("Ne", func(): _send({"choice": "no"}))]))
		"parry":
			_box.add_child(UITheme.title("Parry?", 22))
			_box.add_child(_lbl(str(d.get("text", "")), 16))
			_box.add_child(UITheme.hbox([UITheme.button("Odrazit", func(): _send({"choice": "yes"})),
				UITheme.button("Ne", func(): _send({"choice": "no"}))]))
		"physical_roll":
			_box.add_child(UITheme.title("Hoď fyzickou kostkou", 22))
			_box.add_child(_lbl("%s – %s" % [who, str(d.get("label", ""))] + ("" if mine else "\n(Čeká se na hráče; můžeš hodit digitálně.)"), 16))
			var row2 := HFlowContainer.new()
			for s in d.get("sides", []):
				var sp := SpinBox.new()
				sp.min_value = 1
				sp.max_value = int(s)
				sp.value = 1
				sp.prefix = "d%d:" % int(s)
				sp.custom_minimum_size = Vector2(110, 0)
				_spins.append(sp)
				row2.add_child(sp)
			_box.add_child(row2)
			_box.add_child(UITheme.hbox([UITheme.button("Potvrdit hod", func():
				var res: Array = []
				for sp2 in _spins:
					res.append(int(sp2.value))
				_send({"choice": "roll", "results": res})),
				UITheme.button("Hodit digitálně", func(): _send({"choice": "roll", "digital": true}))]))
		_ when d.get("options", []).size() > 0:
			# Obecná reakce s možnostmi (Uncanny Dodge, Deflect Attacks, Hellish Rebuke…)
			_box.add_child(UITheme.title(str(d.get("title", "Reakce?")), 22))
			_box.add_child(_lbl(str(d.get("text", "")) + ("" if mine else "\n(Výzva pro hráče postavy %s.)" % who), 16))
			var row3 := HFlowContainer.new()
			for o in d["options"]:
				row3.add_child(UITheme.button(str(o.get("name", o["id"])), func(): _send({"choice": str(o["id"])})))
			row3.add_child(UITheme.button("Ne", func(): _send({"choice": "no"})))
			_box.add_child(row3)
		_:
			_box.add_child(UITheme.title(str(d.get("title", "Výzva")), 22))
			_box.add_child(_lbl(str(d.get("text", kind)) + ("" if mine else "\n(Výzva pro hráče postavy %s.)" % who), 16))
			_box.add_child(UITheme.hbox([UITheme.button("Ano", func(): _send({"choice": "yes"})), UITheme.button("Ne", func(): _send({"choice": "no"}))]))
	var timeout := int(p.get("timeout", 0))
	if timeout > 0:
		_bar = ProgressBar.new()
		_bar.show_percentage = false
		_bar.custom_minimum_size = Vector2(0, 10)
		_bar.max_value = 1.0
		_box.add_child(_bar)
		_box.add_child(_lbl("Bez odpovědi = ne.", 12, UISkin.TEXT_DIM))
	else:
		_bar = null
	visible = true


func _lbl(text: String, size: int = 15, color: Color = UISkin.TEXT) -> Label:
	var l := UITheme.label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(minf(420.0, UITheme.screen_size().x - 80.0), 0)      # telefon: výzva se musí vejít
	return l


func _send(payload: Dictionary) -> void:
	var pid := str(prompt.get("prompt_id", ""))
	visible = false
	answered.emit(pid, payload)


func _process(_d: float) -> void:
	if not visible or _bar == null:
		return
	var total_ms := maxi(1, int(prompt.get("timeout", 30)) * 1000)
	var rem := int(prompt.get("remaining_ms", total_ms)) - (Time.get_ticks_msec() - _received_ms)
	_bar.value = clampf(float(rem) / float(total_ms), 0.0, 1.0)
