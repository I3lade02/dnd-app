# level_up_dialog.gd – dialog postupu na další úroveň: co postava získá (HP, schopnosti, zdroje, sloty) a nové
# volby (kniha kouzel, připravená kouzla, Scholar) s živou kontrolou pravidel. Odešle char.level_up.
class_name LevelUpDialog
extends RefCounted


static func open(parent: Node, db: ContentDB, ch: Dictionary, send: Callable) -> void:
	var lvl := CharacterBuilder.level_of(ch)
	var nl := lvl + 1
	var cls := db.klass(str(ch.get("class", "")))
	var cand: Dictionary = ch.duplicate(true)
	cand["level"] = nl
	var d_old := CharacterBuilder.derive(ch, db)
	var d_new := CharacterBuilder.derive(cand, db)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.custom_minimum_size = Vector2(520, 0)
	v.add_child(UITheme.title("%s: úroveň %d" % [str(ch.get("name", "")), nl], 22))
	var gain := int(d_new["hp_max"]) - int(d_old["hp_max"])
	v.add_child(UITheme.label("Maximum HP +%d (průměr kostky životů + Con)   ·   zdatnostní bonus %+d" % [gain, int(d_new["pb"])], 15, UISkin.OK))
	for f in FeatureInfo.features_at(db, str(ch.get("class", "")), nl):
		var fs := str(f)
		var line: String
		if fs.begins_with("subclass:"):
			line = "Podtřída: " + fs.substr(9)
		else:
			line = "%s – %s" % [FeatureInfo.name_of(fs), FeatureInfo.desc_of(fs)]
		var l := UITheme.label("• " + line, 14)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	var sl_txt := ""
	for k in d_new["slots"]:
		var old_m := int(d_old["slots"].get(k, {}).get("max", 0))
		var new_m := int(d_new["slots"][k]["max"])
		if new_m != old_m:
			sl_txt += "%s. kruh: %d » %d   " % [k, old_m, new_m]
	if sl_txt != "":
		v.add_child(UITheme.label("Sloty kouzel: " + sl_txt, 14, Color(0.8, 0.65, 1.0)))
	var changes := {}
	var err_l := UITheme.label("", 13, UISkin.DANGER)
	err_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var d := ConfirmationDialog.new()
	var revalidate := func():
		var c2: Dictionary = cand.duplicate(true)
		c2.merge(changes, true)
		var errs := CharacterBuilder.validate(c2, db)
		err_l.text = "\n".join(errs)
		d.get_ok_button().disabled = errs.size() > 0
	# Scholar (Wizard 2)
	if str(ch.get("class", "")) == "wizard" and nl == 2:
		var prof: Array = d_old["skill_prof"]
		var ob := OptionButton.new()
		ob.add_item("– vyber –")
		ob.set_item_metadata(0, "")
		for s in CharacterBuilder.SCHOLAR_SKILLS:
			if prof.has(s) and not ch.get("expertise", []).has(s):
				ob.add_item(str(Ability.SKILL_NAMES.get(s, s)))
				ob.set_item_metadata(ob.item_count - 1, s)
		ob.item_selected.connect(func(i):
			changes["scholar"] = str(ob.get_item_metadata(i))
			revalidate.call())
		v.add_child(UITheme.hbox([UITheme.label("Scholar (expertise):", 14), ob]))
	# Kouzla
	var sc = cls.get("spellcasting")
	if sc is Dictionary:
		var list := str(sc.get("list", ""))
		var maxl := CharacterBuilder.max_spell_level(cls, nl)
		var pool: Array = []
		for L in range(1, maxl + 1):
			for s in db.spells_for_class(list, L):
				pool.append(str(s["id"]))
		var book: Array = ch.get("spellbook", []).duplicate()
		var prep: Array = ch.get("prepared", []).duplicate()
		changes["prepared"] = prep
		var prep_box := VBoxContainer.new()
		var need_p := int(sc.get("prepared", {}).get(str(nl), 0))
		var rebuild_prep := func(): pass
		if str(ch.get("class", "")) == "wizard":
			changes["spellbook"] = book
			var need_b := mini(CharacterBuilder.spellbook_size(cls, nl), pool.size())
			var add_n := need_b - book.size()
			if add_n > 0:
				v.add_child(UITheme.label("Kniha kouzel: přidej %d kouzla%s" % [add_n, " (Evoker: 2 evokační zdarma)" if nl == 3 else ""], 15, UISkin.ACCENT))
				var flow := HFlowContainer.new()
				for sid in pool:
					if book.has(sid):
						continue
					var cb := CheckBox.new()
					var spd := db.spell(sid)
					cb.text = "%s (%d)" % [str(spd.get("name", sid)), int(spd.get("level", 1))]
					cb.tooltip_text = str(spd.get("desc", ""))
					cb.toggled.connect(func(on):
						if on and not book.has(sid):
							book.append(sid)
						elif not on:
							book.erase(sid)
							prep.erase(sid)
						rebuild_prep.call()
						revalidate.call())
					flow.add_child(cb)
				v.add_child(flow)
		v.add_child(UITheme.label("Připravená kouzla: %d" % need_p, 15, UISkin.ACCENT))
		var always: Array = []
		if d_new["features"].has("disciple_of_life"):
			for L in CharacterBuilder.LIFE_DOMAIN_SPELLS:
				if nl >= int(L):
					always.append_array(CharacterBuilder.LIFE_DOMAIN_SPELLS[L])
		if always.size() > 0:
			var al := UITheme.label("Vždy připravená (Life Domain, nepočítají se): " + ", ".join(always.map(func(x): return str(db.spell(x).get("name", x)))), 13, UISkin.TEXT_DIM)
			al.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(al)
		v.add_child(prep_box)
		rebuild_prep = func():
			UITheme.clear(prep_box)
			var flow2 := HFlowContainer.new()
			var src: Array = book if str(ch.get("class", "")) == "wizard" else pool
			for sid2 in src:
				if always.has(sid2) and not prep.has(sid2):
					continue
				var cb2 := CheckBox.new()
				var spd2 := db.spell(str(sid2))
				cb2.text = "%s (%d)" % [str(spd2.get("name", sid2)), int(spd2.get("level", 1))]
				cb2.tooltip_text = str(spd2.get("desc", ""))
				cb2.button_pressed = prep.has(sid2)
				cb2.toggled.connect(func(on):
					if on and not prep.has(sid2):
						prep.append(sid2)
					elif not on:
						prep.erase(sid2)
					revalidate.call())
				flow2.add_child(cb2)
			prep_box.add_child(flow2)
		rebuild_prep.call()
	v.add_child(err_l)
	var sc2 := ScrollContainer.new()
	sc2.custom_minimum_size = Vector2(560, 420)
	sc2.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc2.add_child(v)
	d.title = "Postup na úroveň"
	d.ok_button_text = "Postoupit"
	d.cancel_button_text = "Zrušit"
	d.add_child(sc2)
	d.confirmed.connect(func(): send.call(Protocol.CHAR_LEVEL_UP, {"char_id": str(ch.get("id", "")), "changes": changes}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	parent.add_child(d)
	revalidate.call()
	d.popup_centered(Vector2i(600, 0))
