# level_up_dialog.gd – dialog postupu na další úroveň: co postava získá (HP, schopnosti, zdroje, sloty) a nové
# volby (kniha kouzel, připravená kouzla, Scholar, podtřída – SRD nebo homebrew kampaně) s živou kontrolou
# pravidel. Odešle char.level_up.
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
	var changes := {}
	var feat_box := VBoxContainer.new()
	v.add_child(feat_box)
	var show_feats := func():
		UITheme.clear(feat_box)
		var hsc := db.get_def("subclasses", str(changes.get("subclass", "")))
		for f in FeatureInfo.features_at(db, str(ch.get("class", "")), nl):
			var fs := str(f)
			var line: String
			if fs.begins_with("subclass:"):
				line = "Podtřída: " + (str(hsc.get("name", "")) + " (homebrew)" if not hsc.is_empty() else fs.substr(9))
			elif not hsc.is_empty() and (cls.get("subclass", {}).get("features", []) as Array).has(fs):
				continue      # schopnosti SRD podtřídy místo homebrew se nezískají
			else:
				line = "%s – %s" % [FeatureInfo.name_of(fs), FeatureInfo.desc_of(fs)]
			var l := UITheme.label("• " + line, 14)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			feat_box.add_child(l)
		if not hsc.is_empty():
			for hf in hsc.get("features", []):
				if int(hf.get("level", 3)) <= nl:
					var l2 := UITheme.label("• %s – %s" % [str(hf.get("name", "")), str(hf.get("text", ""))], 14)
					l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					feat_box.add_child(l2)
			for hr in hsc.get("resources", []):
				feat_box.add_child(UITheme.label("• Zdroj: %s (%s, obnova %s)" % [str(hr.get("name", "")),
					"zdatnostní bonus" if str(hr.get("max", 1)) == "pb" else str(hr.get("max", 1)),
					"krátký odpočinek" if str(hr.get("recharge", "")) == "short" else "dlouhý odpočinek"], 14, UISkin.TEXT_DIM))
	show_feats.call()
	var sl_txt := ""
	for k in d_new["slots"]:
		var old_m := int(d_old["slots"].get(k, {}).get("max", 0))
		var new_m := int(d_new["slots"][k]["max"])
		if new_m != old_m:
			sl_txt += "%s. kruh: %d » %d   " % [k, old_m, new_m]
	if sl_txt != "":
		v.add_child(UITheme.label("Sloty kouzel: " + sl_txt, 14, Color(0.8, 0.65, 1.0)))
	var err_l := UITheme.label("", 13, UISkin.DANGER)
	err_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var d := ConfirmationDialog.new()
	var revalidate := func():
		var c2: Dictionary = cand.duplicate(true)
		c2.merge(changes, true)
		var errs := CharacterBuilder.validate(c2, db)
		err_l.text = "\n".join(errs)
		d.get_ok_button().disabled = errs.size() > 0
	# Podtřída (úroveň 3): SRD, nebo homebrew podtřída téhož povolání
	if nl == Homebrew.SUBCLASS_LEVEL:
		var subs: Array = db.all("subclasses").filter(func(x): return str(x.get("class", "")) == str(ch.get("class", "")))
		if subs.size() > 0:
			var sob := OptionButton.new()
			sob.add_item("%s (SRD)" % str(cls.get("subclass", {}).get("name", "")))
			sob.set_item_metadata(0, "")
			for sx in subs:
				sob.add_item("%s (homebrew)" % str(sx.get("name", "")))
				sob.set_item_metadata(sob.item_count - 1, str(sx["id"]))
			sob.item_selected.connect(func(i):
				changes["subclass"] = str(sob.get_item_metadata(i))
				show_feats.call()
				revalidate.call())
			v.add_child(UITheme.hbox([UITheme.label("Podtřída:", 14), sob]))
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
