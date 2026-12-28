# character_creator.gd – tvorba postavy 1. úrovně (pravidla 2024): druh, povolání, původ, vlastnosti (standardní
# sada / point buy / hod 4d6 na serveru), bonus z původu, dovednosti, volby povolání, kouzla. Vpravo živý náhled
# (CharacterBuilder.derive) a seznam chyb (CharacterBuilder.validate). Hotovou postavu odešle DM ke schválení.
class_name CharacterCreator
extends Control

signal submit(choices: Dictionary)
signal request_rolls
signal cancel

var cs: ClientState
var db: ContentDB
var ch: Dictionary = {}
var _opts: VBoxContainer
var _summary: VBoxContainer
var _name: LineEdit
var _desc: TextEdit
var _color: ColorPickerButton
var _portrait_view: PortraitView
var _portrait_manual := false            # hráč si portrét vybral sám – změna rasy/povolání ho nepřepíše
var _gender := "m" if randf() < 0.5 else "f"
var _bonus_mode := "21"


func setup(state: ClientState, content: ContentDB) -> void:
	cs = state
	db = content
	ch = {"name": "", "species": "human", "class": "fighter", "background": "soldier", "level": 1,
		"ability_method": "standard_array", "base_abilities": {"str": 15, "dex": 13, "con": 14, "int": 8, "wis": 12, "cha": 10},
		"background_bonus": {}, "skills": [], "size": "medium"}
	_build()
	cs.changed.connect(_on_state)
	_reset_dependent()
	_rebuild()


func _on_state() -> void:
	if str(ch.get("ability_method", "")) == "roll" and cs.ability_rolls.has("totals"):
		var t: Array = cs.ability_rolls["totals"]
		if t != ch.get("rolled", []):
			ch["rolled"] = t.duplicate()
			var sorted := t.duplicate()
			sorted.sort()
			sorted.reverse()
			var i := 0
			for ab in ["str", "dex", "con", "int", "wis", "cha"]:
				ch["base_abilities"][ab] = int(sorted[i])
				i += 1
			_rebuild()


var _root_box: BoxContainer
var _right_sc: ScrollContainer


func _layout() -> void:
	# Úzká obrazovka: souhrn a tlačítko pro odeslání pod formulářem místo vedle něj.
	var compact := size.x < 1000.0
	_root_box.vertical = compact
	_right_sc.custom_minimum_size = Vector2(0, size.y * 0.3) if compact else Vector2(430, 0)


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := BoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	_root_box = root
	var left_sc := ScrollContainer.new()
	left_sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_sc.size_flags_stretch_ratio = 1.6
	left_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(UITheme.margin(left_sc, 28, 20))
	left_sc.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_sc.get_parent().size_flags_stretch_ratio = 1.6
	left_sc.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	left_sc.add_child(left)
	var head := HBoxContainer.new()
	head.add_child(UITheme.ghost("‹ Zpět", func(): cancel.emit()))
	head.add_child(UITheme.title("Nová postava", UITheme.SIZE_H1))
	left.add_child(head)
	# Trvalá pole (nepřestavují se, aby se neztrácel fokus při psaní)
	_name = UITheme.line_edit("jméno postavy")
	_name.text_changed.connect(func(t):
		ch["name"] = t
		_rebuild_summary())
	left.add_child(UITheme.hbox([UITheme.label("Jméno", 15), UITheme.expand(_name), UITheme.button("Náhodné", _random_name)]))
	_desc = TextEdit.new()
	_desc.placeholder_text = "Krátký popis, vzhled, povaha…"
	_desc.custom_minimum_size = Vector2(0, 70)
	_desc.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_desc.text_changed.connect(func(): ch["description"] = _desc.text)
	left.add_child(_desc)
	_color = ColorPickerButton.new()
	_color.color = UISkin.PARTY_COLORS[randi() % UISkin.PARTY_COLORS.size()]
	_color.custom_minimum_size = Vector2(60, 30)
	_color.color_changed.connect(func(c): ch["token_color"] = "#" + c.to_html(false))
	ch["token_color"] = "#" + _color.color.to_html(false)
	_portrait_view = PortraitView.make("", 64, _color.color)
	_color.color_changed.connect(func(c):
		_portrait_view.ring = c
		_portrait_view.queue_redraw())
	var pick_b := UITheme.button("Vybrat portrét…", func():
		PortraitPicker.open(self, PortraitPicker.pc_groups(str(ch["species"]), str(ch["class"])), str(ch.get("portrait", "")), db,
			func(id):
				ch["portrait"] = id
				_portrait_manual = true
				_portrait_view.set_portrait(id)), "Portrét na žetonu a kartě postavy")
	# Na telefonu se řádek zalomí, jinak by roztáhl celou obrazovku za pravý okraj
	var look := HFlowContainer.new()
	look.add_theme_constant_override("h_separation", 10)
	look.add_theme_constant_override("v_separation", 6)
	for c in [UITheme.label("Barva žetonu", 15), _color, UITheme.label("Portrét", 15), _portrait_view, pick_b]:
		look.add_child(c)
	left.add_child(look)
	_opts = VBoxContainer.new()
	_opts.add_theme_constant_override("separation", 8)
	left.add_child(_opts)
	var right_sc := ScrollContainer.new()
	right_sc.custom_minimum_size = Vector2(430, 0)
	_right_sc = right_sc
	resized.connect(_layout)
	_layout.call_deferred()
	right_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(UITheme.bar(right_sc, "Drawer"))
	_summary = VBoxContainer.new()
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_sc.add_child(_summary)


func _random_name() -> void:
	var n := NpcGen.first_name()
	if n == "":
		return
	_name.text = n
	ch["name"] = _name.text
	_rebuild_summary()


# --- Volby ----------------------------------------------------------------------------------

func _auto_portrait() -> void:
	# Dokud si hráč portrét nevybral sám, sleduje rasu a povolání.
	if _portrait_manual or _portrait_view == null:
		return
	var pcls := CharacterBuilder.portrait_class(str(ch["class"]))
	var id := "pc_%s_%s_%s" % [str(ch["species"]), pcls, _gender]
	if not PortraitList.IDS.has(id):
		id = "pc_%s_%s_%s" % [str(ch["species"]), pcls, "f" if _gender == "m" else "m"]
	ch["portrait"] = id if PortraitList.IDS.has(id) else ""
	_portrait_view.set_portrait(str(ch["portrait"]))


func _reset_dependent() -> void:
	# Po změně druhu/povolání/původu: vynulovat volby, které na nich závisí, a nabídnout rozumné výchozí.
	_auto_portrait()
	var cls := db.klass(str(ch["class"]))
	var bg := db.background(str(ch["background"]))
	for k in ["skills", "expertise", "weapon_masteries", "cantrips", "prepared", "spellbook", "mi_cantrips", "skilled_skills"]:
		ch[k] = []
	for k in ["fighting_style", "divine_order", "mi_spell", "extra_skill", "keen_senses", "origin_feat", "lineage"]:
		ch.erase(k)
	ch["picks"] = {}
	var dl := str(db.species_def(str(ch["species"])).get("default_lineage", ""))
	if dl != "":
		ch["lineage"] = dl
	if str(ch["species"]) != "human":
		ch["size"] = str(db.species_def(str(ch["species"])).get("size", "medium"))
	# Bonus z původu: +2 do první, +1 do druhé vlastnosti
	var al: Array = bg.get("abilities", [])
	_bonus_mode = "21"
	ch["background_bonus"] = {}
	if al.size() >= 2:
		var prim: Array = cls.get("primary", [])
		var first: String = al[0]
		for a in al:
			if prim.has(a):
				first = a
				break
		var second: String = al[1] if al[0] == first else al[0]
		if al.has("con") and first != "con":
			second = "con"
		ch["background_bonus"] = {first: 2, second: 1}


func _rebuild() -> void:
	UITheme.clear(_opts)
	var cls := db.klass(str(ch["class"]))
	var sp := db.species_def(str(ch["species"]))
	var bg := db.background(str(ch["background"]))
	# Druh / povolání / původ
	_section("Druh, povolání, původ")
	_opts.add_child(_select("Druh", db.all("species"), str(ch["species"]), func(v):
		ch["species"] = v
		_reset_dependent()
		_rebuild()))
	if str(sp.get("desc", "")) != "":
		_opts.add_child(_dim(str(sp["desc"])))
	if sp.has("lineages"):
		var lin: Array = []
		for k in sp["lineages"]:
			lin.append({"id": k, "name": sp["lineages"][k].get("name", k)})
		_opts.add_child(_select("Linie", lin, str(ch.get("lineage", "")), func(v):
			ch["lineage"] = v
			_rebuild()))
	if sp.get("size_options", []).size() > 1:
		var sz: Array = []
		for s in sp["size_options"]:
			sz.append({"id": s, "name": {"medium": "střední", "small": "malá"}.get(s, s)})
		_opts.add_child(_select("Velikost", sz, str(ch.get("size", "medium")), func(v):
			ch["size"] = v
			_rebuild()))
	_opts.add_child(_select("Povolání", db.all("classes"), str(ch["class"]), func(v):
		ch["class"] = v
		_reset_dependent()
		_rebuild()))
	if str(cls.get("desc", "")) != "":
		_opts.add_child(_dim(str(cls["desc"])))
	_opts.add_child(_select("Původ", db.all("backgrounds"), str(ch["background"]), func(v):
		ch["background"] = v
		_reset_dependent()
		_rebuild()))
	_opts.add_child(_dim("Původ dává: dovednosti %s, feat %s, vlastnosti %s." % [_skill_list(bg.get("skills", [])),
		str(db.feat(str(bg.get("feat", ""))).get("name", "")), ", ".join(bg.get("abilities", []).map(func(a): return Ability.ABILITY_NAMES[a]))]))
	# Vlastnosti
	_section("Vlastnosti")
	var methods := [{"id": "standard_array", "name": "Standardní sada (15,14,13,12,10,8)"}, {"id": "point_buy", "name": "Point buy (27 bodů)"},
		{"id": "roll", "name": "Hod 4d6 (hází server)"}]
	_opts.add_child(_select("Metoda", methods, str(ch["ability_method"]), func(v):
		ch["ability_method"] = v
		if v == "standard_array":
			ch["base_abilities"] = {"str": 15, "dex": 13, "con": 14, "int": 8, "wis": 12, "cha": 10}
		elif v == "point_buy":
			ch["base_abilities"] = {"str": 8, "dex": 8, "con": 8, "int": 8, "wis": 8, "cha": 8}
		elif v == "roll":
			request_rolls.emit()
		_rebuild()))
	_abilities_editor()
	# Bonus z původu
	var al: Array = bg.get("abilities", [])
	var bm := [{"id": "21", "name": "+2 a +1"}, {"id": "111", "name": "+1 / +1 / +1"}]
	_opts.add_child(_select("Bonus z původu", bm, _bonus_mode, func(v):
		_bonus_mode = v
		if v == "111":
			var bb := {}
			for a in al:
				bb[a] = 1
			ch["background_bonus"] = bb
		else:
			_reset_bonus_21(al)
		_rebuild()))
	if _bonus_mode == "21":
		var opts2: Array = []
		for a in al:
			opts2.append({"id": a, "name": Ability.ABILITY_NAMES[a]})
		var cur2 := ""
		var cur1 := ""
		for a in ch["background_bonus"]:
			if int(ch["background_bonus"][a]) == 2:
				cur2 = a
			else:
				cur1 = a
		var bonus_row: Container = HBoxContainer.new() if UITheme.screen_size().x >= 700.0 else VBoxContainer.new()
		bonus_row.add_child(_select("+2", opts2, cur2, func(v):
			var other := cur1 if cur1 != v else ""
			if other == "":
				for a in al:
					if a != v:
						other = a
						break
			ch["background_bonus"] = {v: 2, other: 1}
			_rebuild()))
		bonus_row.add_child(_select("+1", opts2, cur1, func(v):
			var two := cur2 if cur2 != v else ""
			if two == "":
				for a in al:
					if a != v:
						two = a
						break
			ch["background_bonus"] = {two: 2, v: 1}
			_rebuild()))
		_opts.add_child(bonus_row)
	# Dovednosti
	_section("Dovednosti")
	var sc: Dictionary = cls.get("skill_choices", {})
	_opts.add_child(_dim("Povolání: vyber %d. (Dovednosti z původu už máš: %s)" % [int(sc.get("count", 0)), _skill_list(bg.get("skills", []))]))
	var avail: Array = CharacterBuilder.skill_list(cls).filter(func(s): return not bg.get("skills", []).has(s))
	_opts.add_child(_multi(avail, ch["skills"], int(sc.get("count", 0)), func(s): return Ability.SKILL_NAMES.get(s, s)))
	if str(ch["species"]) == "human":
		var all_sk: Array = Ability.SKILLS.keys().filter(func(s): return not _has_prof_except(s, "extra_skill"))
		_opts.add_child(_select("Human – dovednost navíc", _skill_opts(all_sk), str(ch.get("extra_skill", "")), func(v):
			ch["extra_skill"] = v
			_rebuild()))
	if str(ch["species"]) == "elf":
		_opts.add_child(_select("Elf – Keen Senses", _skill_opts(sp.get("keen_senses", [])), str(ch.get("keen_senses", "")), func(v):
			ch["keen_senses"] = v
			_rebuild()))
	var exp_n := CharacterBuilder.expertise_need(cls, 1)
	if exp_n > 0:
		_opts.add_child(_dim("Expertise: vyber %d ovládané dovednosti (dvojnásobný bonus zdatnosti)." % exp_n))
		var prof := CharacterBuilder.proficient_skills(ch, db)
		_opts.add_child(_multi(prof, ch["expertise"], exp_n, func(s): return Ability.SKILL_NAMES.get(s, s)))
	# Featy a volby povolání
	if str(ch["species"]) == "human":
		_section("Human – origin feat")
		var feats: Array = db.all("feats").filter(func(f): return str(f.get("category", "")) == "origin" and (f["id"] != bg.get("feat", "") or f["id"] == "skilled"))
		_opts.add_child(_select("Feat", feats, str(ch.get("origin_feat", "")), func(v):
			ch["origin_feat"] = v
			ch["skilled_skills"] = []
			if not str(v).begins_with("magic_initiate") and not str(bg.get("feat", "")).begins_with("magic_initiate"):
				ch["mi_cantrips"] = []
				ch.erase("mi_spell")
			_rebuild()))
	if CharacterBuilder.all_feats(ch, db).has("skilled"):
		_opts.add_child(_dim("Skilled: vyber 3 dovednosti navíc."))
		var free_sk: Array = Ability.SKILLS.keys().filter(func(s): return not _has_prof_except(s, "skilled_skills"))
		_opts.add_child(_multi(free_sk, ch["skilled_skills"], 3, func(s): return Ability.SKILL_NAMES.get(s, s)))
	var fso := CharacterBuilder.fighting_style_options(cls, 1)
	if fso.size() > 0:
		_section("Fighting Style")
		var fs: Array = []
		for f in fso:
			fs.append(db.feat(f))
		_opts.add_child(_select("Styl", fs, str(ch.get("fighting_style", "")), func(v):
			ch["fighting_style"] = v
			_rebuild()))
		var fd := db.feat(str(ch.get("fighting_style", "")))
		if not fd.is_empty():
			_opts.add_child(_dim(str(fd.get("desc", ""))))
	if str(ch["class"]) == "cleric":
		_section("Divine Order")
		var dor := [{"id": "protector", "name": "Protector (zbroj těžká, válečné zbraně)"}, {"id": "thaumaturge", "name": "Thaumaturge (cantrip navíc, +Wis k Arcana/Religion)"}]
		_opts.add_child(_select("Řád", dor, str(ch.get("divine_order", "")), func(v):
			ch["divine_order"] = v
			ch["cantrips"] = []
			_rebuild()))
	# Volby povolání z dat (Primal Order, invokace…)
	for p in CharacterBuilder.pick_defs(ch, db):
		var key := str(p["key"])
		if not ch["picks"].has(key):
			ch["picks"][key] = []
		_section(str(p["title"]))
		_opts.add_child(_dim("Vyber %d.%s" % [int(p["need"]), " " + str(p["desc"]) if str(p.get("desc", "")) != "" else ""]))
		var popts := CharacterBuilder.pick_options(ch, db, p)
		if str(p.get("from", "")).contains(":"):
			popts = PickGrid.spell_options(db, popts.map(func(o): return o["id"]))
		_opts.add_child(PickGrid.make(popts, ch["picks"][key], int(p["need"]), func():
			var act := CharacterBuilder.pick_defs(ch, db).map(func(p2): return str(p2["key"]))
			for k in ch["picks"].keys():
				if not act.has(k):
					ch["picks"].erase(k)
			_rebuild(), 3))
		for o in popts:
			if ch["picks"][key].has(o["id"]) and not str(p.get("from", "")).contains(":") and str(o.get("desc", "")) != "":
				_opts.add_child(_dim("%s: %s" % [str(o["name"]), str(o["desc"])]))
	var wm_n := CharacterBuilder.mastery_need(cls, 1)
	if wm_n > 0:
		_section("Weapon Mastery (%d)" % wm_n)
		var ws: Array = []
		for w in db.all("weapons"):
			if str(w.get("mastery", "")) != "" and CharacterBuilder.weapon_proficient(cls, w, ch):
				ws.append(w["id"])
		_opts.add_child(_multi(ws, ch["weapon_masteries"], wm_n, func(w):
			var wd := db.weapon(w)
			return "%s (%s)" % [str(wd.get("name", w)), str(wd.get("mastery", ""))], 3))
	# Kouzla
	var sc2 = cls.get("spellcasting")
	if sc2 is Dictionary:
		var list: String = sc2.get("list", "")
		_section("Kouzla (%s)" % str(cls.get("name", "")))
		var need_c := CharacterBuilder.cantrip_need(ch, db)
		if need_c > 0:
			_opts.add_child(_dim("Cantripy: vyber %d. (Popis kouzla se ukáže po najetí myší; „·“ = účinek řeší DM.)" % need_c))
			_opts.add_child(_spell_grid(_ids(db.spells_for_class(list, 0)), ch["cantrips"], need_c))
		var pool := _ids(db.spells_for_class(list, 1))
		if str(ch["class"]) == "wizard":
			var nb := mini(int(sc2.get("spellbook", 6)), pool.size())
			_opts.add_child(_dim("Kniha kouzel: vyber %d kouzel 1. kruhu." % nb))
			_opts.add_child(_spell_grid(pool, ch["spellbook"], nb))
			pool = ch["spellbook"].duplicate()
			ch["prepared"] = ch["prepared"].filter(func(s): return pool.has(s))
		var np := mini(int(sc2.get("prepared", {}).get("1", 0)), pool.size())
		_opts.add_child(_dim("Připravená kouzla: vyber %d." % np))
		var always := CharacterBuilder.always_prepared(ch, db)
		if always.size() > 0:
			_opts.add_child(_dim("Vždy připravená (nepočítají se): " + ", ".join(always.map(func(s): return _spell_name(s)))))
		_opts.add_child(_spell_grid(pool.filter(func(s): return not always.has(s) or ch["prepared"].has(s)), ch["prepared"], np))
	var mi := CharacterBuilder.magic_initiate_def(ch, db)
	if not mi.is_empty():
		var list2: String = mi.get("list", "")
		_section("Magic Initiate (%s)" % list2)
		_opts.add_child(_dim("2 cantripy a 1 kouzlo 1. kruhu (jednou za dlouhý odpočinek zdarma)."))
		_opts.add_child(_spell_grid(_ids(db.spells_for_class(list2, 0)), ch["mi_cantrips"], 2))
		var l1: Array = []
		for s in db.spells_for_class(list2, 1):
			l1.append(s)
		_opts.add_child(_select("Kouzlo 1. kruhu", l1, str(ch.get("mi_spell", "")), func(v):
			ch["mi_spell"] = v
			_rebuild()))
	_rebuild_summary()


func _reset_bonus_21(al: Array) -> void:
	if al.size() >= 2:
		ch["background_bonus"] = {al[0]: 2, al[1]: 1}


func _has_prof_except(skill: String, key: String) -> bool:
	var tmp := ch.duplicate(true)
	tmp.erase(key)
	if key == "skilled_skills":
		tmp["skilled_skills"] = []
	return CharacterBuilder.proficient_skills(tmp, db).has(skill)


func _abilities_editor() -> void:
	var g := GridContainer.new()
	g.columns = 6
	var method := str(ch["ability_method"])
	var base: Dictionary = ch["base_abilities"]
	var bb: Dictionary = ch.get("background_bonus", {})
	for ab in Ability.ABILITIES:
		var v := VBoxContainer.new()
		v.add_child(UITheme.label(Ability.ABILITY_NAMES[ab], 13, UISkin.TEXT_DIM))
		var val := int(base.get(ab, 10))
		if method == "point_buy":
			var sp := SpinBox.new()
			sp.min_value = 8
			sp.max_value = 15
			sp.value = val
			sp.value_changed.connect(func(x):
				ch["base_abilities"][ab] = int(x)
				_rebuild())
			v.add_child(sp)
		else:
			var pool: Array = CharacterBuilder.STANDARD_ARRAY.duplicate() if method == "standard_array" else ch.get("rolled", []).duplicate()
			var ob := OptionButton.new()
			for x in pool:
				ob.add_item(str(x))
				ob.set_item_metadata(ob.item_count - 1, int(x))
				if int(x) == val:
					ob.select(ob.item_count - 1)
			ob.item_selected.connect(func(i): _swap_ability(ab, int(ob.get_item_metadata(i))))
			v.add_child(ob)
		var fin := val + int(bb.get(ab, 0))
		v.add_child(UITheme.label("= %d (%s)" % [fin, Ability.fmt_mod(Ability.mod(fin))], 15, UISkin.ACCENT if bb.has(ab) else UISkin.TEXT))
		g.add_child(v)
	_opts.add_child(g)
	if method == "point_buy":
		var cost := CharacterBuilder.point_buy_cost(base)
		_opts.add_child(UITheme.label("Utraceno %d / 27 bodů" % cost, 14, UISkin.DANGER if cost > 27 else UISkin.TEXT_DIM))
	elif method == "roll":
		var rolls_info := "Hody: %s" % str(ch.get("rolled", [])) if ch.has("rolled") else "Čeká se na hody serveru…"
		_opts.add_child(UITheme.hbox([UITheme.label(rolls_info, 14, UISkin.TEXT_DIM), UITheme.button("Hodit znovu", func(): request_rolls.emit(), "Server hodí nových 6× 4d6 (nejnižší kostka se škrtá)")]))
		_opts.add_child(_dim("Hodnoty přiřaď výběrem – vyměňují se mezi vlastnostmi."))
	else:
		_opts.add_child(_dim("Výběrem hodnoty se prohodí s vlastností, která ji měla."))


func _swap_ability(ab: String, new_val: int) -> void:
	var base: Dictionary = ch["base_abilities"]
	var old := int(base[ab])
	for other in Ability.ABILITIES:
		if other != ab and int(base[other]) == new_val:
			base[other] = old
			break
	base[ab] = new_val
	_rebuild()


# --- Pomocné prvky ----------------------------------------------------------------------------

func _section(t: String) -> void:
	_opts.add_child(UITheme.spacer(4))
	_opts.add_child(UITheme.section_title(t))


func _dim(t: String) -> Label:
	var l := UITheme.label(t, 13, UISkin.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _select(label: String, items: Array, current: String, cb: Callable) -> Control:
	var ob := OptionButton.new()
	ob.add_item("— vyber —")
	ob.set_item_metadata(0, "")
	for it in items:
		ob.add_item(str(it.get("name", it.get("id", ""))))
		ob.set_item_metadata(ob.item_count - 1, str(it.get("id", "")))
		if str(it.get("id", "")) == current:
			ob.select(ob.item_count - 1)
	ob.item_selected.connect(func(i):
		var v: String = ob.get_item_metadata(i)
		if v != "":
			cb.call(v))
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	var l := UITheme.label(label, 15)
	l.custom_minimum_size = Vector2(150 if UITheme.screen_size().x >= 700.0 else 110, 0)
	# Dlouhá položka nesmí roztáhnout řádek přes okraj
	ob.clip_text = true
	ob.fit_to_longest_item = false
	row.add_child(l)
	row.add_child(ob)
	return row


func _multi(options: Array, selected: Array, max_n: int, name_fn: Callable, cols: int = 3) -> Control:
	var g := GridContainer.new()
	g.columns = cols
	for o in options:
		var cb := CheckBox.new()
		cb.text = str(name_fn.call(o))
		cb.button_pressed = selected.has(o)
		cb.disabled = not selected.has(o) and selected.size() >= max_n
		cb.toggled.connect(func(v):
			if v and not selected.has(o):
				selected.append(o)
			elif not v:
				selected.erase(o)
			_rebuild())
		g.add_child(cb)
	return g


func _spell_grid(ids: Array, selected: Array, max_n: int) -> Control:
	return PickGrid.make(PickGrid.spell_options(db, ids), selected, max_n, _rebuild, 3)


func _ids(spells: Array) -> Array:
	return spells.map(func(s): return s["id"])


func _spell_name(sid) -> String:
	var s := db.spell(str(sid))
	return str(s.get("name", sid))


func _skill_opts(list: Array) -> Array:
	var out: Array = []
	for s in list:
		out.append({"id": s, "name": Ability.SKILL_NAMES.get(s, s)})
	return out


func _skill_list(list: Array) -> String:
	return ", ".join(list.map(func(s): return Ability.SKILL_NAMES.get(s, s)))


# --- Shrnutí -------------------------------------------------------------------------------

func _rebuild_summary() -> void:
	UITheme.clear(_summary)
	var errs := CharacterBuilder.validate(ch, db)
	_summary.add_child(UITheme.title(str(ch.get("name", "")) if str(ch.get("name", "")) != "" else "Bezejmenná postava", 22))
	var preview := ch.duplicate(true)
	var d := {}
	if not db.klass(str(ch["class"])).is_empty():
		var b := CharacterBuilder.build(preview, db)
		if b["ok"]:
			d = CharacterBuilder.derive(b["character"], db)
	if not d.is_empty():
		_summary.add_child(UITheme.label("HP %d   AC %d   Rychlost %d ft   Iniciativa %s   PB +%d" % [int(d["hp_max"]), int(d["ac"]), int(d["speed"]),
			Ability.fmt_mod(int(d["initiative"])), int(d["pb"])], 15))
		var ab := ""
		for a in Ability.ABILITIES:
			ab += "%s %d (%s)   " % [a.to_upper(), int(d["abilities"][a]), Ability.fmt_mod(int(d["mods"][a]))]
		_summary.add_child(_dim(ab))
		var at: Array = []
		for a in d["attacks"]:
			at.append("%s %s" % [str(a.get("name", "")), Ability.fmt_mod(int(a.get("to_hit", 0)))])
		_summary.add_child(_dim("Útoky: " + ", ".join(at)))
		if not d["spellcasting"].is_empty():
			_summary.add_child(_dim("Kouzla: DC %d, útok %s – %s" % [int(d["spellcasting"]["dc"]), Ability.fmt_mod(int(d["spellcasting"]["attack"])),
				", ".join(d["spells"].map(func(s): return _spell_name(s)))]))
		var sk: Array = []
		for s in d["skill_prof"]:
			sk.append("%s %s" % [Ability.SKILL_NAMES.get(s, s), Ability.fmt_mod(int(d["skills"][s]))])
		_summary.add_child(_dim("Dovednosti: " + ", ".join(sk)))
		_summary.add_child(_dim("Vlastnosti a featy: " + ", ".join(d["features"].map(func(f): return FeatureInfo.name_of(str(f))))))
	_summary.add_child(UITheme.spacer(8))
	if errs.is_empty():
		_summary.add_child(UITheme.label("Postava je v pořádku.", 15, UISkin.OK))
	else:
		_summary.add_child(UITheme.label("Ještě chybí:", 15, UISkin.DANGER))
		for e in errs:
			_summary.add_child(_dim("• " + str(e)))
	_summary.add_child(UITheme.spacer(8))
	var send_b := UITheme.primary("Vytvořit postavu" if cs.is_dm() else "Odeslat DM ke schválení", func(): submit.emit(ch.duplicate(true)))
	send_b.disabled = not errs.is_empty()
	send_b.custom_minimum_size = Vector2(0, 42)
	_summary.add_child(send_b)
