# level_up_dialog.gd – dialog postupu na další úroveň: co postava získá (HP, schopnosti, sloty) a nové volby
# (zvýšení vlastností, styl, mistrovství, expertise, volby povolání z dat, kouzla, podtřída – SRD nebo homebrew)
# s živou kontrolou pravidel. Odešle char.level_up.
class_name LevelUpDialog
extends RefCounted

var db: ContentDB
var ch: Dictionary
var nl := 2
var changes := {}
var body: VBoxContainer
var dlg: ConfirmationDialog
var err_l: Label


static func open(parent: Node, content: ContentDB, character: Dictionary, send: Callable) -> void:
	var me := LevelUpDialog.new()
	me.db = content
	me.ch = character
	me.nl = CharacterBuilder.level_of(character) + 1
	me._start()
	var d := ConfirmationDialog.new()
	me.dlg = d
	d.title = "Postup na úroveň"
	d.ok_button_text = "Postoupit"
	d.cancel_button_text = "Zrušit"
	me.body = VBoxContainer.new()
	me.body.add_theme_constant_override("separation", 8)
	me.body.custom_minimum_size = Vector2(UITheme.fit(730).x - 90, 0)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(UITheme.fit(730).x - 40, UITheme.fit(690, 480).y)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.add_child(me.body)
	me.err_l = UITheme.label("", 13, UISkin.DANGER)
	me.err_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	me.err_l.custom_minimum_size = Vector2(UITheme.fit(730).x - 90, 0)
	d.add_child(UITheme.vbox([sc, me.err_l]))
	d.set_meta("model", me)   # drží instanci naživu po dobu dialogu
	d.confirmed.connect(func(): send.call(Protocol.CHAR_LEVEL_UP, {"char_id": str(character.get("id", "")), "changes": me.changes}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	parent.add_child(d)
	me.rebuild()
	d.popup_centered(Vector2i(int(UITheme.fit(730).x), 0))


func _start() -> void:
	# Výchozí volby = současný stav postavy (nové se přidají).
	var cls := db.klass(str(ch.get("class", "")))
	for k in ["cantrips", "prepared", "spellbook", "expertise", "weapon_masteries"]:
		if ch.has(k):
			changes[k] = ch[k].duplicate()
	changes["picks"] = ch.get("picks", {}).duplicate(true) if ch.get("picks", {}) is Dictionary else {}
	if CharacterBuilder.asi_count(cls, nl) > 0:
		changes["asi"] = ch.get("asi", {}).duplicate()
	if cls.get("spellcasting") is Dictionary:
		for k in ["cantrips", "prepared"]:
			if not changes.has(k):
				changes[k] = []
		if str(ch.get("class", "")) == "wizard" and not changes.has("spellbook"):
			changes["spellbook"] = []


func candidate() -> Dictionary:
	return CharacterBuilder.with_level_changes(ch, changes, db)


func rebuild() -> void:
	UITheme.clear(body)
	var cls := db.klass(str(ch.get("class", "")))
	var cand := candidate()
	var d_old := CharacterBuilder.derive(ch, db)
	var d_new := CharacterBuilder.derive(cand, db)
	_line("%s: úroveň %d" % [str(ch.get("name", "")), nl], 22, UISkin.TEXT)
	_line("Maximum HP +%d (průměr kostky životů + Con)   ·   zdatnostní bonus %+d" % [int(d_new["hp_max"]) - int(d_old["hp_max"]), int(d_new["pb"])], 15, UISkin.OK)
	_features(cls, d_old, d_new)
	var sl_txt := ""
	for k in d_new["slots"]:
		var old_m := int(d_old["slots"].get(k, {}).get("max", 0))
		var new_m := int(d_new["slots"][k]["max"])
		if new_m != old_m:
			sl_txt += "%s. kruh: %d » %d   " % [k, old_m, new_m]
	if sl_txt != "":
		_line("Sloty kouzel: " + sl_txt, 14, Color(0.8, 0.65, 1.0))
	_subclass(cls)
	if CharacterBuilder.asi_count(cls, nl) > CharacterBuilder.asi_count(cls, nl - 1):
		_asi(cls)
	_class_choices(cls, cand, d_new)
	if cls.get("spellcasting") is Dictionary:
		_spells(cls, cand)
	revalidate()


func revalidate() -> void:
	var errs := CharacterBuilder.validate(candidate(), db)
	err_l.text = "\n".join(errs)
	dlg.get_ok_button().disabled = errs.size() > 0


func _line(t: String, size: int = 14, col: Color = UISkin.TEXT) -> void:
	var l := UITheme.label(t, size, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(l)


func _head(t: String) -> void:
	_line(t, 15, UISkin.ACCENT)


func _features(cls: Dictionary, d_old: Dictionary, d_new: Dictionary) -> void:
	var hsc := db.get_def("subclasses", str(changes.get("subclass", ch.get("subclass", ""))))
	for f in FeatureInfo.features_at(db, str(ch.get("class", "")), nl):
		var fs := str(f)
		if fs.begins_with("subclass:"):
			_line("• Podtřída: " + (str(hsc.get("name", "")) + " (homebrew)" if not hsc.is_empty() else fs.substr(9)))
		elif not hsc.is_empty() and CharacterBuilder.subclass_features(cls.get("subclass", {}), 20).has(fs):
			continue      # schopnosti SRD podtřídy místo homebrew se nezískají
		else:
			_line("• %s – %s" % [FeatureInfo.name_of(fs), FeatureInfo.desc_of(fs)])
	for f2 in db.species_def(str(ch.get("species", ""))).get("level_features", {}).get(str(nl), []):
		_line("• %s – %s" % [FeatureInfo.name_of(str(f2)), FeatureInfo.desc_of(str(f2))])
	if not hsc.is_empty():
		for hf in hsc.get("features", []):
			if int(hf.get("level", 3)) <= nl:
				_line("• %s – %s" % [str(hf.get("name", "")), str(hf.get("text", ""))])
		for hr in hsc.get("resources", []):
			_line("• Zdroj: %s (%s, obnova %s)" % [str(hr.get("name", "")),
				"zdatnostní bonus" if str(hr.get("max", 1)) == "pb" else str(hr.get("max", 1)),
				"krátký odpočinek" if str(hr.get("recharge", "")) == "short" else "dlouhý odpočinek"], 14, UISkin.TEXT_DIM)
	var fresh: Array = d_new["free_casts"].keys().filter(func(s): return not d_old["free_casts"].has(s))
	if fresh.size() > 0:
		_line("• Kouzlo jednou zdarma za dlouhý odpočinek: " + ", ".join(fresh.map(func(s): return str(db.spell(str(s)).get("name", s)))))


func _subclass(cls: Dictionary) -> void:
	if nl != Homebrew.SUBCLASS_LEVEL:
		return
	var subs: Array = db.all("subclasses").filter(func(x): return str(x.get("class", "")) == str(ch.get("class", "")))
	if subs.is_empty():
		return
	var items: Array = [["", "%s (SRD)" % str(cls.get("subclass", {}).get("name", ""))]]
	for sx in subs:
		items.append([str(sx["id"]), "%s (homebrew)" % str(sx.get("name", ""))])
	_option("Podtřída:", items, str(changes.get("subclass", "")), func(v): changes["subclass"] = v)


func _option(label: String, items: Array, current: String, on_pick: Callable) -> void:
	var ob := OptionButton.new()
	for it in items:
		ob.add_item(str(it[1]))
		ob.set_item_metadata(ob.item_count - 1, str(it[0]))
		if str(it[0]) == current:
			ob.select(ob.item_count - 1)
	ob.item_selected.connect(func(i):
		on_pick.call(str(ob.get_item_metadata(i)))
		rebuild())
	body.add_child(UITheme.hbox([UITheme.label(label, 14), ob]))


func _asi(cls: Dictionary) -> void:
	# Ability Score Improvement: +2 jedné vlastnosti, nebo +1 dvěma (nejvýš 20). Dřívější zvýšení zůstávají.
	var asi: Dictionary = changes["asi"]
	var had: Dictionary = ch.get("asi", {}) if ch.get("asi", {}) is Dictionary else {}
	var left := 2 * CharacterBuilder.asi_count(cls, nl)
	for a in asi:
		left -= int(asi[a])
	_head("Zvýšení vlastností: rozděl 2 body (zbývá %d)" % left)
	var row := HFlowContainer.new()
	for ab in Ability.ABILITIES:
		var base := int(ch.get("abilities", {}).get(ab, 10))
		var before := int(had.get(ab, 0))
		var add := int(asi.get(ab, 0)) - before
		var minus := UITheme.button("−", func():
			asi[ab] = before + add - 1
			if int(asi[ab]) <= 0:
				asi.erase(ab)
			rebuild())
		minus.disabled = add <= 0
		var plus := UITheme.button("+", func():
			asi[ab] = before + add + 1
			rebuild())
		plus.disabled = left <= 0 or base + add >= 20
		row.add_child(UITheme.hbox([UITheme.label("%s %d" % [str(Ability.ABILITY_NAMES[ab]), base + add], 14, UISkin.OK if add > 0 else UISkin.TEXT), minus, plus]))
	body.add_child(row)


func _class_choices(cls: Dictionary, cand: Dictionary, d_new: Dictionary) -> void:
	var fso := CharacterBuilder.fighting_style_options(cls, nl)
	if fso.size() > 0 and not fso.has(str(ch.get("fighting_style", ""))):
		var items: Array = [["", "– vyber –"]]
		for f in fso:
			items.append([f, str(db.feat(f).get("name", f))])
		_option("Fighting Style:", items, str(changes.get("fighting_style", "")), func(v): changes["fighting_style"] = v)
		if str(changes.get("fighting_style", "")) != "":
			_line(str(db.feat(str(changes["fighting_style"])).get("desc", "")), 13, UISkin.TEXT_DIM)
	var wm := CharacterBuilder.mastery_need(cls, nl)
	if wm > ch.get("weapon_masteries", []).size():
		_head("Weapon Mastery: %d zbraně" % wm)
		var ws: Array = []
		for w in db.all("weapons"):
			if str(w.get("mastery", "")) != "" and CharacterBuilder.weapon_proficient(cls, w, ch):
				ws.append({"id": w["id"], "name": "%s (%s)" % [str(w.get("name", "")), str(w["mastery"])], "desc": ""})
		body.add_child(PickGrid.make(ws, changes["weapon_masteries"], wm, rebuild, 3))
	var en := CharacterBuilder.expertise_need(cls, nl)
	if en > ch.get("expertise", []).size():
		if not changes.has("expertise"):
			changes["expertise"] = []
		_head("Expertise: %d ovládané dovednosti" % en)
		body.add_child(PickGrid.make(PickGrid.skill_options(d_new["skill_prof"]), changes["expertise"], en, rebuild, 4))
	if str(ch.get("class", "")) == "wizard" and nl == 2:
		var items2: Array = [["", "– vyber –"]]
		for s in CharacterBuilder.SCHOLAR_SKILLS:
			if d_new["skill_prof"].has(s) and not ch.get("expertise", []).has(s):
				items2.append([s, str(Ability.SKILL_NAMES.get(s, s))])
		_option("Scholar (expertise):", items2, str(changes.get("scholar", "")), func(v): changes["scholar"] = v)
	for p in CharacterBuilder.pick_defs(cand, db):
		var key := str(p["key"])
		if not changes["picks"].has(key):
			changes["picks"][key] = []
		_head("%s: vyber %d" % [str(p["title"]), int(p["need"])])
		if str(p.get("desc", "")) != "":
			_line(str(p["desc"]), 13, UISkin.TEXT_DIM)
		var opts := CharacterBuilder.pick_options(cand, db, p)
		if str(p.get("from", "")).contains(":"):
			opts = PickGrid.spell_options(db, opts.map(func(o): return o["id"]))
		body.add_child(PickGrid.make(opts, changes["picks"][key], int(p["need"]), rebuild, 3))
	# Volby, které už neplatí (např. po změně podtřídy), se neposílají.
	var active := CharacterBuilder.pick_defs(cand, db).map(func(p2): return str(p2["key"]))
	for k in changes["picks"].keys():
		if not active.has(k):
			changes["picks"].erase(k)


func _spells(cls: Dictionary, cand: Dictionary) -> void:
	var sc: Dictionary = cls["spellcasting"]
	var list := str(sc.get("list", ""))
	var ids := func(L: int) -> Array: return db.spells_for_class(list, L).map(func(s): return str(s["id"]))
	var need_c := CharacterBuilder.cantrip_need(cand, db)
	if need_c > 0 and (need_c != ch.get("cantrips", []).size() or need_c != changes["cantrips"].size()):
		_head("Cantripy: %d" % need_c)
		body.add_child(PickGrid.make(PickGrid.spell_options(db, ids.call(0)), changes["cantrips"], need_c, rebuild, 3))
	var pool := CharacterBuilder.spell_pool(cand, db)
	var always := CharacterBuilder.always_prepared(cand, db)
	if str(ch.get("class", "")) == "wizard":
		var book: Array = changes["spellbook"]
		var need_b := mini(CharacterBuilder.spellbook_size(cls, nl, CharacterBuilder.subclass_of(cand, db)) + CharacterBuilder.copied_spells(ch).size(), pool.size())
		_head("Kniha kouzel: %d (už máš %d)%s" % [need_b, ch.get("spellbook", []).size(), " – z toho 2 evokační zdarma" if nl == 3 else ""])
		var fresh: Array = pool.filter(func(s): return not ch.get("spellbook", []).has(s))
		body.add_child(PickGrid.make(PickGrid.spell_options(db, fresh), book, need_b, rebuild, 3))
		pool = pool.filter(func(s): return book.has(s))
	if always.size() > 0:
		_line("Vždy připravená (nepočítají se): " + ", ".join(always.map(func(x): return str(db.spell(str(x)).get("name", x)))), 13, UISkin.TEXT_DIM)
	var prep: Array = changes["prepared"]
	for s in prep.duplicate():
		if not pool.has(s):
			prep.erase(s)
	var need_p := mini(int(sc.get("prepared", {}).get(str(nl), 0)), pool.size())
	_head("Připravená kouzla: %d z %d" % [prep.size(), need_p])
	body.add_child(PickGrid.make(PickGrid.spell_options(db, pool.filter(func(s): return not always.has(s) or prep.has(s))), prep, need_p, rebuild, 3))
