# homebrew_view.gd – záložka „Homebrew“ pro DM (kap. 7.1, M11): editor vlastních monster, zbraní, zbrojí,
# předmětů, kouzel a podtříd (ve v1 text + ruční zdroje). Formulář nad JSON formátem z kap. 4; vše jde upravit
# i přímo jako JSON. Nová položka od nuly nebo jako kopie ze SRD. Živá kontrola stejnými pravidly jako na serveru
# (Homebrew.validate); uložení dm.homebrew_save, smazání dm.homebrew_delete (použitou položku server odmítne).
class_name HomebrewView
extends HBoxContainer

signal send(t: String, p: Dictionary)

const ABILITIES := [["str", "Síla"], ["dex", "Obratnost"], ["con", "Odolnost"], ["int", "Inteligence"], ["wis", "Moudrost"], ["cha", "Charisma"]]
const SIZES := [["tiny", "drobná"], ["small", "malá"], ["medium", "střední"], ["large", "velká"], ["huge", "obrovská"], ["gargantuan", "gigantická"]]
const SHAPES := [["cone", "kužel"], ["sphere", "koule"], ["cube", "krychle"], ["line", "čára"], ["emanation", "kolem sesílajícího"]]
const CASTING := [["action", "akce"], ["bonus", "bonusová akce"], ["reaction", "reakce"], ["minute", "1 minuta"], ["hour", "1 hodina"]]

var cs: ClientState
var db: ContentDB
var kind := "monsters"
var sel := ""                  # id vybrané položky; "_new" = nová, neuložená
var obj: Dictionary = {}       # pracovní kopie
var dirty := false
var json_mode := false
var left: VBoxContainer
var right: VBoxContainer
var _err_label: Label
var _save_btn: Button
var _json_edit: TextEdit
var _list_stale := false
var _form_stale := false


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)


func _ready() -> void:
	var ls := ScrollContainer.new()
	ls.custom_minimum_size = Vector2(290, 0)
	ls.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ls.add_child(left)
	add_child(ls)
	var rs := ScrollContainer.new()
	rs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	rs.add_child(right)
	add_child(rs)
	refresh()
	_build_form()


func _process(_d: float) -> void:
	if _form_stale and UITheme.can_rebuild_now(right):
		_form_stale = false
		_build_form()


func hb() -> Dictionary:
	return cs.campaign.get("homebrew", {}).get(kind, {})


func refresh() -> void:
	if left == null:
		return
	_refresh_list()
	# Uložená verze se změnila (např. normalizace po uložení) a nic se neupravuje → načíst ji do formuláře.
	if sel != "" and sel != "_new" and not dirty:
		var srv: Dictionary = hb().get(sel, {})
		if srv.is_empty():
			sel = ""
			obj = {}
			_form_stale = true
		elif _canon(srv) != _canon(obj):
			obj = srv.duplicate(true)
			_form_stale = true
	elif sel != "" and sel != "_new" and dirty and hb().has(sel) and _canon(Homebrew.normalize(kind, obj)) == _canon(hb()[sel]):
		dirty = false     # uložené
		_update_status()


func _refresh_list() -> void:
	UITheme.clear(left)
	left.add_child(UITheme.label("HOMEBREW", 13, UISkin.ACCENT))
	var kf := HFlowContainer.new()
	for k in Homebrew.KINDS:
		var n: int = cs.campaign.get("homebrew", {}).get(k, {}).size()
		var b := UITheme.button("%s%s" % [Homebrew.KINDS[k], (" (%d)" % n) if n > 0 else ""], func(): _switch_kind(k))
		if k == kind:
			b.add_theme_color_override("font_color", UISkin.ACCENT)
		kf.add_child(b)
	left.add_child(kf)
	left.add_child(HSeparator.new())
	var items: Array = hb().values()
	items.sort_custom(func(a, b): return str(a.get("name", "")) < str(b.get("name", "")))
	if items.is_empty():
		left.add_child(UITheme.label("Zatím nic. Vytvoř novou položku nebo zkopíruj něco ze SRD a uprav.", 13, UISkin.TEXT_DIM))
	for it in items:
		var b2 := Button.new()
		b2.text = str(it.get("name", "")) + _list_suffix(it)
		b2.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b2.clip_text = true
		if str(it.get("id", "")) == sel:
			b2.add_theme_color_override("font_color", UISkin.ACCENT)
		b2.pressed.connect(func(): _select(str(it["id"])))
		left.add_child(b2)
	left.add_child(HSeparator.new())
	left.add_child(UITheme.button("+ Nová položka", func(): _new_blank()))
	if kind != "subclasses":
		var ob := OptionButton.new()
		ob.add_item("+ Kopie ze SRD…")
		ob.set_item_metadata(0, "")
		for d in ContentDB.load_default().all(kind):
			ob.add_item(str(d.get("name", d.get("id", ""))) + _list_suffix(d))
			ob.set_item_metadata(ob.item_count - 1, str(d["id"]))
		ob.item_selected.connect(func(i):
			var sid := str(ob.get_item_metadata(i))
			if sid != "":
				_copy_srd(sid))
		left.add_child(ob)


func _list_suffix(it: Dictionary) -> String:
	match kind:
		"monsters":
			return "  (CR %s)" % str(it.get("cr", "?"))
		"spells":
			return "  (%s)" % ("cantrip" if int(it.get("level", 0)) == 0 else "%d. kruh" % int(it.get("level", 0)))
		"subclasses":
			return "  (%s)" % str(db.klass(str(it.get("class", ""))).get("name", it.get("class", "")))
	return ""


func _switch_kind(k: String) -> void:
	if dirty and not _confirm_discard(func(): _switch_kind(k)):
		return
	kind = k
	sel = ""
	obj = {}
	dirty = false
	json_mode = false
	_refresh_list()
	_build_form()


func _select(id: String) -> void:
	if id == sel:
		return
	if dirty and not _confirm_discard(func(): _select(id)):
		return
	sel = id
	obj = hb().get(id, {}).duplicate(true)
	dirty = false
	_refresh_list()
	_build_form()


func _new_blank() -> void:
	if dirty and not _confirm_discard(func(): _new_blank()):
		return
	sel = "_new"
	obj = blank(kind)
	dirty = true
	_refresh_list()
	_build_form()


func _copy_srd(sid: String) -> void:
	if dirty and not _confirm_discard(func(): _copy_srd(sid)):
		_refresh_list()
		return
	var o: Dictionary = ContentDB.load_default().get_def(kind, sid).duplicate(true)
	o.erase("id")
	o.erase("source")
	o["name"] = str(o.get("name", "")) + " (upraveno)"
	sel = "_new"
	obj = o
	dirty = true
	_refresh_list()
	_build_form()


func _confirm_discard(then: Callable) -> bool:
	# Neuložené změny: zeptat se; po potvrzení (zahodí změny) se akce zopakuje.
	var d := ConfirmationDialog.new()
	d.title = "Neuložené změny"
	d.dialog_text = "Položka má neuložené změny. Zahodit je?"
	d.ok_button_text = "Zahodit"
	d.cancel_button_text = "Zpět"
	d.confirmed.connect(func():
		dirty = false
		then.call())
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered()
	return false


static func blank(k: String) -> Dictionary:
	match k:
		"monsters":
			return {"name": "Nové monstrum", "size": "medium", "type": "monstrosity", "ac": 12, "hp": {"avg": 11, "dice": "2d8+2"},
				"speed": {"walk": 30}, "abilities": {"str": 12, "dex": 12, "con": 12, "int": 6, "wis": 10, "cha": 6}, "cr": "1/2",
				"skills": {}, "senses": {"darkvision": 0}, "languages": "", "traits": [],
				"actions": [{"name": "Úder", "kind": "melee_weapon", "to_hit": 3, "reach_ft": 5, "damage": [{"dice": "1d6+1", "type": "bludgeoning"}]}]}
		"weapons":
			return {"name": "Nová zbraň", "category": "simple", "kind": "melee", "damage": {"dice": "1d6", "type": "slashing"},
				"properties": [], "weight": 2, "cost_gp": 5}
		"armor":
			return {"name": "Nová zbroj", "category": "light", "ac_base": 11, "dex_cap": null, "weight": 10, "cost_gp": 10}
		"gear":
			return {"name": "Nový předmět", "desc": "", "weight": 1, "cost_gp": 1}
		"spells":
			return {"name": "Nové kouzlo", "level": 1, "school": "evocation", "classes": ["wizard"], "casting_time": "action",
				"range_ft": 60, "components": ["V", "S"], "concentration": false, "duration": "instant",
				"target": {"mode": "creature", "count": 1, "range_ft": 60, "allow": "any"},
				"effects": [{"type": "attack", "attack": "ranged_spell", "on_hit": [{"type": "damage", "dice": "2d8", "damage_type": "fire"}]}],
				"desc": ""}
		"subclasses":
			return {"name": "Nová podtřída", "class": "fighter", "description": "",
				"features": [{"level": 3, "name": "", "text": ""}], "resources": []}
	return {"name": ""}


# --- Formulář ---------------------------------------------------------------------------------

func _build_form() -> void:
	if right == null:
		return
	UITheme.clear(right)
	_json_edit = null
	if sel == "":
		right.add_child(UITheme.title("Homebrew – " + str(Homebrew.KINDS[kind]), 22))
		var t := UITheme.label("Vlastní obsah kampaně (ukládá se do kampaně, ne do SRD dat). Vyber položku vlevo, vytvoř novou, nebo zkopíruj něco ze SRD a uprav to. Hráči vidí homebrew předměty, zbraně, zbroje, kouzla a podtřídy (na kartě postavy); monstra vidí jen DM.", 14, UISkin.TEXT_DIM)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		right.add_child(t)
		return
	var head := HBoxContainer.new()
	head.add_child(UITheme.expand(UITheme.title(str(obj.get("name", "")) if str(obj.get("name", "")) != "" else "(bez názvu)", 22)))
	_save_btn = UITheme.button("Uložit", func(): _save())
	head.add_child(_save_btn)
	head.add_child(UITheme.button("Formulář" if json_mode else "JSON", func():
		if json_mode and _json_edit != null and not _apply_json():
			return
		json_mode = not json_mode
		_build_form()))
	if sel != "_new":
		head.add_child(UITheme.button("Smazat", func(): _delete()))
	if dirty:
		head.add_child(UITheme.button("Zahodit změny", func():
			dirty = false
			if sel == "_new":
				sel = ""
				obj = {}
			else:
				obj = hb().get(sel, {}).duplicate(true)
			_refresh_list()
			_build_form()))
	right.add_child(head)
	_err_label = UITheme.label("", 13, UISkin.DANGER)
	_err_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_err_label)
	if json_mode:
		_json_edit = TextEdit.new()
		_json_edit.text = JSON.stringify(obj, "  ")
		_json_edit.custom_minimum_size = Vector2(0, 560)
		_json_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_json_edit.text_changed.connect(func():
			dirty = true
			_update_status())
		right.add_child(_json_edit)
		right.add_child(UITheme.label("Formát jako SRD data (kap. 4). Id doplní server (hb_…).", 12, UISkin.TEXT_DIM))
	else:
		match kind:
			"monsters":
				_form_monster()
			"weapons":
				_form_weapon()
			"armor":
				_form_armor()
			"gear":
				_form_gear()
			"spells":
				_form_spell()
			"subclasses":
				_form_subclass()
	_update_status()


func _update_status() -> void:
	if _err_label == null or not is_instance_valid(_err_label):
		return
	var o := obj
	if json_mode and _json_edit != null:
		var parsed = JSON.parse_string(_json_edit.text)
		if not (parsed is Dictionary):
			_err_label.text = "Neplatný JSON."
			_save_btn.disabled = true
			return
		o = parsed
	var probe := o.duplicate(true)
	if not str(probe.get("id", "")).begins_with("hb_"):
		probe["id"] = "hb_x"
	var errs := Homebrew.validate(kind, Homebrew.normalize(kind, probe), db)
	_err_label.text = "\n".join(errs)
	_save_btn.disabled = errs.size() > 0
	_save_btn.text = "Uložit *" if dirty else "Uloženo"
	if dirty and errs.is_empty():
		_save_btn.add_theme_color_override("font_color", UISkin.ACCENT)
	else:
		_save_btn.remove_theme_color_override("font_color")


func _apply_json() -> bool:
	var parsed = JSON.parse_string(_json_edit.text)
	if not (parsed is Dictionary):
		_err_label.text = "Neplatný JSON – oprav ho, nebo zahoď změny."
		return false
	if obj.has("id"):
		parsed["id"] = obj["id"]
	obj = parsed
	return true


func _save() -> void:
	if json_mode and not _apply_json():
		return
	if sel == "_new" or str(obj.get("id", "")) == "":
		obj["id"] = Homebrew.new_id(kind, str(obj.get("name", "")), hb())
		sel = str(obj["id"])
	send.emit("dm.homebrew_save", {"kind": kind, "obj": obj})
	_update_status()


func _delete() -> void:
	var d := ConfirmationDialog.new()
	d.title = "Smazat"
	d.dialog_text = "Smazat „%s“? (Použitou položku server nesmaže.)" % str(obj.get("name", ""))
	d.ok_button_text = "Smazat"
	d.cancel_button_text = "Zpět"
	var id := sel
	d.confirmed.connect(func(): send.emit("dm.homebrew_delete", {"kind": kind, "id": id}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered()


# --- Pole formuláře ---------------------------------------------------------------------------

func _getp(path: String, def = null):
	# Cesta „a.b.0.c“ – čísla jsou indexy v polích.
	var cur = obj
	for k in path.split("."):
		if cur is Dictionary and cur.has(k):
			cur = cur[k]
		elif cur is Array and k.is_valid_int() and int(k) < cur.size():
			cur = cur[int(k)]
		else:
			return def
	return cur


func _setp(path: String, v) -> void:
	# Nastaví hodnotu na cestě (chybějící slovníky / prvky polí doplní); null = smazat.
	var parts := path.split(".")
	var cur = obj
	for i in parts.size() - 1:
		var k: String = parts[i]
		var idx_next: bool = parts[i + 1].is_valid_int()
		if cur is Dictionary:
			if not (cur.get(k) is Dictionary or cur.get(k) is Array):
				cur[k] = [] if idx_next else {}
			cur = cur[k]
		elif cur is Array:
			while cur.size() <= int(k):
				cur.append([] if idx_next else {})
			cur = cur[int(k)]
	var last: String = parts[-1]
	if cur is Dictionary:
		if v == null:
			cur.erase(last)
		else:
			cur[last] = v
	elif cur is Array:
		if v == null:
			if int(last) < cur.size():
				cur.remove_at(int(last))
		else:
			while cur.size() <= int(last):
				cur.append(null)
			cur[int(last)] = v
	_changed()


static func _canon(x) -> String:
	# Porovnatelný zápis (po průchodu sítí jsou čísla float a pořadí klíčů může být jiné).
	return JSON.stringify(JSON.parse_string(JSON.stringify(x)), "", true)


func _changed() -> void:
	dirty = true
	_update_status()


func _row(parent: Control, label: String, c: Control) -> Control:
	var h := HBoxContainer.new()
	var l := UITheme.label(label, 14, UISkin.TEXT_DIM)
	l.custom_minimum_size = Vector2(150, 0)
	h.add_child(l)
	h.add_child(c)
	parent.add_child(h)
	return c


func _text(parent: Control, label: String, path: String, ph: String = "") -> LineEdit:
	var e := UITheme.line_edit(ph)
	e.text = str(_getp(path, ""))
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t): _setp(path, t))
	_row(parent, label, e)
	return e


func _dice(parent: Control, label: String, path: String, ph: String = "např. 2d6+3", optional: bool = false) -> LineEdit:
	var e := UITheme.line_edit(ph)
	e.text = str(_getp(path, ""))
	e.custom_minimum_size = Vector2(150, 0)
	var check := func(t: String):
		e.add_theme_color_override("font_color", UISkin.TEXT if Dice.is_valid(t) or (optional and t == "") else UISkin.DANGER)
	check.call(e.text)
	e.text_changed.connect(func(t):
		check.call(t)
		_setp(path, null if optional and t.strip_edges() == "" else t.strip_edges()))
	_row(parent, label, e)
	return e


func _int(parent: Control, label: String, path: String, mn: int, mx: int, step: float = 1) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = float(_getp(path, mn))
	s.value_changed.connect(func(v): _setp(path, v if step < 1 else int(v)))
	_row(parent, label, s)
	return s


func _enum(parent: Control, label: String, path: String, opts: Array, def = "") -> OptionButton:
	var ob := OptionButton.new()
	var cur := str(_getp(path, def))
	for o in opts:
		ob.add_item(str(o[1]))
		ob.set_item_metadata(ob.item_count - 1, o[0])
		if str(o[0]) == cur:
			ob.select(ob.item_count - 1)
	if ob.selected < 0 and ob.item_count > 0:
		ob.select(0)
	ob.item_selected.connect(func(i): _setp(path, ob.get_item_metadata(i)))
	_row(parent, label, ob)
	return ob


func _bool(parent: Control, label: String, path: String) -> CheckBox:
	var cb := CheckBox.new()
	cb.text = label
	cb.button_pressed = bool(_getp(path, false))
	cb.toggled.connect(func(v): _setp(path, v))
	cb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(cb)
	return cb


func _multi(parent: Control, label: String, path: String, opts: Array) -> void:
	var flow := HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cur: Array = _getp(path, [])
	for o in opts:
		var cb := CheckBox.new()
		cb.text = str(o[1])
		cb.button_pressed = cur.has(o[0])
		cb.toggled.connect(func(on):
			var arr: Array = (_getp(path, []) as Array).duplicate()
			if on and not arr.has(o[0]):
				arr.append(o[0])
			elif not on:
				arr.erase(o[0])
			_setp(path, arr))
		flow.add_child(cb)
	_row(parent, label, flow)


func _area(parent: Control, label: String, path: String, ph: String = "", h: int = 80) -> TextEdit:
	var t := TextEdit.new()
	t.text = str(_getp(path, ""))
	t.placeholder_text = ph
	t.custom_minimum_size = Vector2(0, h)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	t.text_changed.connect(func(): _setp(path, t.text))
	_row(parent, label, t)
	return t


func _section(title: String) -> VBoxContainer:
	right.add_child(UITheme.label(title, 13, UISkin.ACCENT))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	right.add_child(UITheme.panel(v, 8))
	return v


static func _pairs(arr: Array) -> Array:
	return arr.map(func(x): return [x, x])


static func damage_opts() -> Array:
	var names := {"acid": "kyselina", "bludgeoning": "drtivé", "cold": "chlad", "fire": "oheň", "force": "silové",
		"lightning": "blesk", "necrotic": "nekrotické", "piercing": "bodné", "poison": "jed", "psychic": "psychické",
		"radiant": "zářivé", "slashing": "sečné", "thunder": "hrom"}
	return ContentValidator.DAMAGE_TYPES.map(func(d): return [d, names.get(d, d)])


# --- Monstrum ---------------------------------------------------------------------------------

func _form_monster() -> void:
	var b := _section("ZÁKLAD")
	_text(b, "Název", "name")
	# Portrét na žetonu: některý z existujících (vlastní monstrum si může půjčit třeba vlka), jinak iniciály.
	var pv := PortraitView.make(str(_getp("portrait", "")), 48, UISkin.ENEMY, str(_getp("name", "?")))
	var pick := UITheme.button("Vybrat…", func():
		PortraitPicker.open(self, PortraitPicker.all_groups(), str(_getp("portrait", "")), db, func(id):
			_setp("portrait", id)
			pv.set_portrait(id), true), "Portrét na žetonu monstra")
	_row(b, "Portrét", UITheme.hbox([pv, pick]))
	_enum(b, "Velikost", "size", SIZES, "medium")
	_text(b, "Typ", "type", "např. beast, undead, fiend (goblinoid)")
	var crb := _enum(b, "Nebezpečnost (CR)", "cr", _pairs(Ability.CR_LIST), "1")
	var xp := UITheme.label("", 13, UISkin.TEXT_DIM)
	b.add_child(xp)
	var upd := func(): xp.text = "XP %d · zdatnostní bonus +%d (z CR)" % [Ability.xp_for_cr(str(_getp("cr", "1"))), Ability.pb_for_cr(str(_getp("cr", "1")))]
	upd.call()
	crb.item_selected.connect(func(_i): upd.call())
	_int(b, "AC", "ac", 1, 30)
	_int(b, "HP (průměr)", "hp.avg", 1, 1000)
	_dice(b, "HP (kostky)", "hp.dice", "např. 4d8+4", true)
	_int(b, "Rychlost (chůze)", "speed.walk", 0, 120, 5)
	_int(b, "Létání", "speed.fly", 0, 120, 5)
	_int(b, "Plavání", "speed.swim", 0, 120, 5)
	var a := _section("VLASTNOSTI")
	var g := GridContainer.new()
	g.columns = 6
	for ab in ABILITIES:
		var v := VBoxContainer.new()
		v.add_child(UITheme.label(ab[1], 12, UISkin.TEXT_DIM))
		var s := SpinBox.new()
		s.min_value = 1
		s.max_value = 30
		s.value = int(_getp("abilities." + ab[0], 10))
		s.value_changed.connect(func(val): _setp("abilities." + ab[0], int(val)))
		v.add_child(s)
		g.add_child(v)
	a.add_child(g)
	_bonus_field(a, "Záchrany", "saves", Ability.ABILITIES, "např. dex +4, wis +2")
	_bonus_field(a, "Dovednosti", "skills", Ability.SKILLS.keys(), "např. perception +3, stealth +6")
	_int(a, "Vidění ve tmě (ft)", "senses.darkvision", 0, 300, 10)
	_text(a, "Jazyky", "languages")
	var r := _section("ODOLNOSTI")
	_multi(r, "Odolnost", "resistances", damage_opts())
	_multi(r, "Imunita", "immunities", damage_opts())
	_multi(r, "Zranitelnost", "vulnerabilities", damage_opts())
	_multi(r, "Imunita na stavy", "condition_immunities", _pairs(Conditions.ALL))
	_list_editor("SCHOPNOSTI A ZVLÁŠTNÍ AKCE (TEXT – ŘEŠÍ DM)", "traits", func(box: VBoxContainer, i: int):
		_text(box, "Název", "traits.%d.name" % i)
		_area(box, "Popis", "traits.%d.text" % i, "", 60), {"name": "", "text": ""}, "+ Schopnost")
	_list_editor("ÚTOKY (AKCE)", "actions", func(box: VBoxContainer, i: int):
		var p := "actions.%d." % i
		_text(box, "Název", p + "name")
		_enum(box, "Druh", p + "kind", [["melee_weapon", "útok zblízka"], ["ranged_weapon", "útok na dálku"]], "melee_weapon")
		_int(box, "Bonus k zásahu", p + "to_hit", -5, 20)
		_int(box, "Dosah (ft)", p + "reach_ft", 5, 30, 5)
		_range(box, p + "range")
		_dice(box, "Zranění", p + "damage.0.dice")
		_enum(box, "Typ zranění", p + "damage.0.type", damage_opts(), "slashing")
		_dice(box, "Zranění navíc", p + "damage.1.dice", "nepovinné, např. 1d6", true)
		_enum(box, "Typ (navíc)", p + "damage.1.type", damage_opts(), "fire")
		var extra = _getp(p + "on_hit")
		if extra is Array and extra.size() > 0:
			box.add_child(UITheme.label("+ efekty při zásahu (upravit v JSON)", 12, UISkin.TEXT_DIM)),
		{"name": "Útok", "kind": "melee_weapon", "to_hit": 3, "reach_ft": 5, "damage": [{"dice": "1d6", "type": "slashing"}]}, "+ Útok")
	right.add_child(UITheme.label("Bonusové akce a reakce jde doplnit v JSON (formát jako SRD monstra).", 12, UISkin.TEXT_DIM))


func _range(parent: Control, path: String) -> void:
	var h := HBoxContainer.new()
	var cur = _getp(path, [])
	var a := SpinBox.new()
	var b := SpinBox.new()
	for s in [a, b]:
		s.min_value = 0
		s.max_value = 1000
		s.step = 5
	a.value = int(cur[0]) if cur is Array and cur.size() == 2 else 0
	b.value = int(cur[1]) if cur is Array and cur.size() == 2 else 0
	var upd := func(_v):
		_setp(path, [int(a.value), int(maxf(a.value, b.value))] if a.value > 0 else null)
	a.value_changed.connect(upd)
	b.value_changed.connect(upd)
	h.add_child(a)
	h.add_child(UITheme.label("/", 14))
	h.add_child(b)
	h.add_child(UITheme.label("ft (0 = jen zblízka)", 12, UISkin.TEXT_DIM))
	_row(parent, "Dostřel", h)


static func _bonus_text(d: Dictionary) -> String:
	var out: Array = []
	for k in d:
		out.append("%s %+d" % [k, int(d[k])])
	return ", ".join(out)


func _bonus_field(parent: Control, label: String, path: String, keys: Array, ph: String) -> void:
	# Text „dex +4, wis +2“ ↔ {dex: 4, wis: 2}. Neznámé klíče se zvýrazní.
	var e := UITheme.line_edit(ph)
	e.text = _bonus_text(_getp(path, {}))
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row(parent, label, e)
	e.text_changed.connect(func(t: String):
		var d := {}
		var ok := true
		for part in t.split(",", false):
			var bits := part.strip_edges().split(" ", false)
			if bits.size() == 2 and keys.has(bits[0].to_lower()) and bits[1].replace("+", "").is_valid_int():
				d[bits[0].to_lower()] = int(bits[1].replace("+", ""))
			else:
				ok = false
		e.add_theme_color_override("font_color", UISkin.TEXT if ok else UISkin.DANGER)
		_setp(path, d))


func _list_editor(title: String, path: String, build: Callable, blank_item: Dictionary, add_text: String) -> void:
	var box := _section(title)
	var arr: Array = _getp(path, [])
	for i in arr.size():
		var it := VBoxContainer.new()
		build.call(it, i)
		var rm := UITheme.button("Odebrat", func():
			var a2: Array = (_getp(path, []) as Array).duplicate(true)
			a2.remove_at(i)
			_setp(path, a2)
			_form_stale = true)
		rm.size_flags_horizontal = Control.SIZE_SHRINK_END
		it.add_child(rm)
		box.add_child(UITheme.panel(it, 6))
	var add := UITheme.button(add_text, func():
		var a3: Array = (_getp(path, []) as Array).duplicate(true)
		a3.append(blank_item.duplicate(true))
		_setp(path, a3)
		_form_stale = true)
	add.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(add)


# --- Zbraň, zbroj, předmět --------------------------------------------------------------------

func _form_weapon() -> void:
	var b := _section("ZBRAŇ")
	_text(b, "Název", "name")
	_enum(b, "Kategorie", "category", [["simple", "jednoduchá"], ["martial", "válečná"]])
	_enum(b, "Druh", "kind", [["melee", "na blízko"], ["ranged", "na dálku"]])
	_dice(b, "Zranění", "damage.dice", "např. 1d8")
	_enum(b, "Typ zranění", "damage.type", damage_opts(), "slashing")
	_multi(b, "Vlastnosti", "properties", [["ammunition", "munice"], ["finesse", "finesa"], ["heavy", "těžká"], ["light", "lehká"],
		["loading", "nabíjení"], ["reach", "dosah"], ["thrown", "vrhací"], ["two_handed", "obouruční"], ["versatile", "univerzální"]])
	_dice(b, "Obouručně (univerzální)", "versatile_dice", "např. 1d10", true)
	_range(b, "range")
	var ms: Array = [["", "žádná"]]
	ms.append_array(_pairs(ContentValidator.MASTERIES))
	_enum(b, "Mastery", "mastery", ms, "")
	_int(b, "Váha (lb)", "weight", 0, 100, 0.5)
	_int(b, "Cena (gp)", "cost_gp", 0, 100000, 0.1)


func _form_armor() -> void:
	var b := _section("ZBROJ")
	_text(b, "Název", "name")
	_enum(b, "Kategorie", "category", [["light", "lehká"], ["medium", "střední"], ["heavy", "těžká"], ["shield", "štít"]])
	_int(b, "AC (základ)", "ac_base", 0, 25)
	var cap := SpinBox.new()
	cap.min_value = -1
	cap.max_value = 10
	cap.value = -1 if _getp("dex_cap") == null else int(_getp("dex_cap"))
	cap.value_changed.connect(func(v): _setp("dex_cap", null if v < 0 else int(v)))
	_row(b, "Max. bonus Obr. (-1 = bez)", cap)
	_int(b, "Požadovaná Síla", "str_req", 0, 20)
	_bool(b, "Nevýhoda na Stealth", "stealth_disadvantage")
	_int(b, "Váha (lb)", "weight", 0, 100, 0.5)
	_int(b, "Cena (gp)", "cost_gp", 0, 100000, 0.1)


func _form_gear() -> void:
	var b := _section("PŘEDMĚT")
	_text(b, "Název", "name")
	_area(b, "Popis", "desc", "co předmět dělá (účinky řeší DM)", 120)
	_int(b, "Váha (lb)", "weight", 0, 1000, 0.5)
	_int(b, "Cena (gp)", "cost_gp", 0, 100000, 0.1)


# --- Kouzlo -----------------------------------------------------------------------------------

func _form_spell() -> void:
	var b := _section("KOUZLO")
	_text(b, "Název", "name")
	_int(b, "Kruh (0 = cantrip)", "level", 0, 9)
	_enum(b, "Škola", "school", _pairs(Homebrew.SCHOOLS), "evocation")
	var cls: Array = []
	for c in db.all("classes"):
		if c.get("spellcasting") is Dictionary:
			cls.append([str(c["id"]), str(c.get("name", c["id"]))])
	_multi(b, "Povolání", "classes", cls)
	_enum(b, "Sesílání", "casting_time", CASTING, "action")
	_int(b, "Dosah (ft)", "range_ft", 0, 1000, 5)
	_multi(b, "Složky", "components", [["V", "V"], ["S", "S"], ["M", "M"]])
	_bool(b, "Koncentrace", "concentration")
	_text(b, "Trvání", "duration", "instant, 1 minute…")
	_area(b, "Popis", "desc", "co kouzlo dělá (zobrazí se hráčům)", 70)
	var t := _section("CÍL")
	var mode := _enum(t, "Cílení", "target.mode", [["creature", "tvorové"], ["area", "oblast"], ["self", "sesílající"]], "creature")
	mode.item_selected.connect(func(_i): _form_stale = true)
	match str(_getp("target.mode", "creature")):
		"creature":
			_int(t, "Počet cílů", "target.count", 1, 10)
			_int(t, "Dosah cíle (ft)", "target.range_ft", 0, 1000, 5)
			_enum(t, "Koho", "target.allow", [["any", "kohokoli"], ["enemy", "nepřátele"], ["ally", "spojence"]], "any")
		"area":
			_enum(t, "Tvar", "target.shape", SHAPES, "sphere")
			_int(t, "Velikost (ft)", "target.size_ft", 5, 120, 5)
			_enum(t, "Počátek", "target.origin", [["point", "bod v dosahu"], ["self", "sesílající"]], "point")
	var e := _section("ÚČINEK")
	var eff: Array = _getp("effects", [])
	var simple := _simple_effect(eff)
	if simple.is_empty() and eff.size() > 0:
		var l := UITheme.label("Účinek je složitější, než umí formulář – uprav ho v JSON (tlačítko nahoře).", 13, UISkin.ACCENT2)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		e.add_child(l)
	else:
		_effect_form(e, simple)
	_dice(e, "Za vyšší slot", "upcast.dice_per_level", "nepovinné, např. 1d6", true)


static func _simple_effect(eff: Array) -> Dictionary:
	# Rozpozná jednoduché tvary účinku: útok kouzlem, záchrana (zranění a/nebo stav), léčení.
	if eff.size() != 1 or not (eff[0] is Dictionary):
		return {} if eff.size() > 0 else {"kind": "attack", "attack": "ranged_spell", "dice": "1d10", "dtype": "fire"}
	var e: Dictionary = eff[0]
	match str(e.get("type", "")):
		"attack":
			var oh: Array = e.get("on_hit", [])
			if oh.size() == 1 and str(oh[0].get("type", "")) == "damage":
				return {"kind": "attack", "attack": str(e.get("attack", "ranged_spell")), "dice": str(oh[0].get("dice", "")),
					"dtype": str(oh[0].get("damage_type", "fire"))}
		"save":
			var of: Array = e.get("on_fail", [])
			var os: Array = e.get("on_success", [])
			var out := {"kind": "save", "ability": str(e.get("ability", "dex")), "dice": "", "dtype": "fire", "half": false, "condition": ""}
			for x in of:
				match str(x.get("type", "")):
					"damage":
						out["dice"] = str(x.get("dice", ""))
						out["dtype"] = str(x.get("damage_type", "fire"))
					"add_condition":
						out["condition"] = str(x.get("condition", ""))
					_:
						return {}
			for y in os:
				if str(y.get("type", "")) == "damage" and float(y.get("multiplier", 1)) == 0.5:
					out["half"] = true
				else:
					return {}
			return out
		"heal":
			return {"kind": "heal", "dice": str(e.get("dice", "")), "add_mod": bool(e.get("add_mod", false))}
	return {}


func _effect_form(box: VBoxContainer, st: Dictionary) -> void:
	# Malý formulář nad stavem účinku; každá změna přestaví obj.effects.
	var state := st.duplicate()
	var build := func():
		var effs: Array = []
		match str(state["kind"]):
			"attack":
				effs = [{"type": "attack", "attack": state.get("attack", "ranged_spell"),
					"on_hit": [{"type": "damage", "dice": state.get("dice", "1d10"), "damage_type": state.get("dtype", "fire")}]}]
			"save":
				var fail: Array = []
				var succ: Array = []
				if str(state.get("dice", "")) != "":
					fail.append({"type": "damage", "dice": state["dice"], "damage_type": state.get("dtype", "fire")})
					if bool(state.get("half", false)):
						succ.append({"type": "damage", "dice": state["dice"], "damage_type": state.get("dtype", "fire"), "multiplier": 0.5})
				if str(state.get("condition", "")) != "":
					var cnd := {"type": "add_condition", "condition": state["condition"]}
					if bool(_getp("concentration", false)):
						cnd["ends"] = {"type": "concentration"}
					fail.append(cnd)
				effs = [{"type": "save", "ability": state.get("ability", "dex"), "on_fail": fail, "on_success": succ}]
			"heal":
				effs = [{"type": "heal", "dice": state.get("dice", "1d8"), "add_mod": bool(state.get("add_mod", false))}]
		_setp("effects", effs)
	var kb := OptionButton.new()
	for o in [["attack", "útok kouzlem"], ["save", "záchranný hod"], ["heal", "léčení"]]:
		kb.add_item(o[1])
		kb.set_item_metadata(kb.item_count - 1, o[0])
		if o[0] == str(state.get("kind", "attack")):
			kb.select(kb.item_count - 1)
	kb.item_selected.connect(func(i):
		state["kind"] = kb.get_item_metadata(i)
		if state["kind"] == "save" and not state.has("ability"):
			state["ability"] = "dex"
		if str(state.get("dice", "")) == "":
			state["dice"] = "2d6"
		build.call()
		_form_stale = true)
	_row(box, "Druh", kb)
	var dice := UITheme.line_edit("např. 2d6")
	dice.text = str(state.get("dice", ""))
	dice.custom_minimum_size = Vector2(150, 0)
	dice.text_changed.connect(func(t):
		state["dice"] = t.strip_edges()
		dice.add_theme_color_override("font_color", UISkin.TEXT if Dice.is_valid(t) or (t == "" and state["kind"] == "save") else UISkin.DANGER)
		build.call())
	_row(box, "Kostky" if state["kind"] != "save" else "Zranění (nepovinné)", dice)
	if state["kind"] == "attack":
		var ab := OptionButton.new()
		for o in [["ranged_spell", "na dálku"], ["melee_spell", "na blízko"]]:
			ab.add_item(o[1])
			ab.set_item_metadata(ab.item_count - 1, o[0])
			if o[0] == str(state.get("attack", "ranged_spell")):
				ab.select(ab.item_count - 1)
		ab.item_selected.connect(func(i):
			state["attack"] = ab.get_item_metadata(i)
			build.call())
		_row(box, "Útok", ab)
	if state["kind"] != "heal":
		var tb := OptionButton.new()
		for o in damage_opts():
			tb.add_item(o[1])
			tb.set_item_metadata(tb.item_count - 1, o[0])
			if o[0] == str(state.get("dtype", "fire")):
				tb.select(tb.item_count - 1)
		tb.item_selected.connect(func(i):
			state["dtype"] = tb.get_item_metadata(i)
			build.call())
		_row(box, "Typ zranění", tb)
	if state["kind"] == "save":
		var sb := OptionButton.new()
		for o in ABILITIES:
			sb.add_item(o[1])
			sb.set_item_metadata(sb.item_count - 1, o[0])
			if o[0] == str(state.get("ability", "dex")):
				sb.select(sb.item_count - 1)
		sb.item_selected.connect(func(i):
			state["ability"] = sb.get_item_metadata(i)
			build.call())
		_row(box, "Záchrana", sb)
		var half := CheckBox.new()
		half.text = "Při úspěchu poloviční zranění"
		half.button_pressed = bool(state.get("half", false))
		half.toggled.connect(func(v):
			state["half"] = v
			build.call())
		box.add_child(half)
		var cb := OptionButton.new()
		cb.add_item("– žádný stav –")
		cb.set_item_metadata(0, "")
		for c in Conditions.ALL:
			cb.add_item(str(c))
			cb.set_item_metadata(cb.item_count - 1, c)
			if c == str(state.get("condition", "")):
				cb.select(cb.item_count - 1)
		cb.item_selected.connect(func(i):
			state["condition"] = cb.get_item_metadata(i)
			build.call())
		_row(box, "Stav při neúspěchu", cb)
	if state["kind"] == "heal":
		var am := CheckBox.new()
		am.text = "+ modifikátor sesílací vlastnosti"
		am.button_pressed = bool(state.get("add_mod", false))
		am.toggled.connect(func(v):
			state["add_mod"] = v
			build.call())
		box.add_child(am)
	if (_getp("effects", []) as Array).is_empty():
		build.call()


# --- Podtřída ---------------------------------------------------------------------------------

func _form_subclass() -> void:
	var b := _section("PODTŘÍDA")
	_text(b, "Název", "name")
	var cls: Array = []
	for c in db.all("classes"):
		cls.append([str(c["id"]), str(c.get("name", c["id"]))])
	_enum(b, "Povolání", "class", cls, "fighter")
	_area(b, "Popis", "description", "o čem podtřída je", 70)
	var l := UITheme.label("Ve v1 jsou schopnosti podtřídy jen text (hráč i DM je vidí na kartě, řeší je ručně) a zdroje jsou ruční počitadla na kartě postavy. Postava si podtřídu vybere při postupu na úroveň 3.", 12, UISkin.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_child(l)
	_list_editor("SCHOPNOSTI", "features", func(box: VBoxContainer, i: int):
		_int(box, "Úroveň", "features.%d.level" % i, 1, 20)
		_text(box, "Název", "features.%d.name" % i)
		_area(box, "Popis", "features.%d.text" % i, "", 70), {"level": 3, "name": "", "text": ""}, "+ Schopnost")
	_list_editor("ZDROJE (RUČNÍ POČITADLA)", "resources", func(box: VBoxContainer, i: int):
		var p := "resources.%d." % i
		_text(box, "Název", p + "name", "např. Body hradby")
		var pbc := CheckBox.new()
		pbc.text = "Počet = zdatnostní bonus"
		pbc.button_pressed = str(_getp(p + "max", 1)) == "pb"
		var sp := SpinBox.new()
		sp.min_value = 1
		sp.max_value = 20
		sp.value = 1 if str(_getp(p + "max", 1)) == "pb" else int(_getp(p + "max", 1))
		sp.editable = not pbc.button_pressed
		sp.value_changed.connect(func(v): _setp(p + "max", int(v)))
		pbc.toggled.connect(func(on):
			sp.editable = not on
			_setp(p + "max", "pb" if on else int(sp.value)))
		_row(box, "Počet", UITheme.hbox([sp, pbc]))
		_enum(box, "Obnova", p + "recharge", [["long", "dlouhý odpočinek"], ["short", "krátký i dlouhý odpočinek"]], "long"),
		{"name": "", "max": 1, "recharge": "long"}, "+ Zdroj")
