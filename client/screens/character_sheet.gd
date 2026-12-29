# character_sheet.gd – karta postavy (odvozené hodnoty přes CharacterBuilder.derive): vlastnosti, záchrany,
# dovednosti, útoky, kouzla a sloty, zdroje, inventář, poznámky. Cizí postavy jen v souhrnu.
class_name CharacterSheet
extends Control

signal close
signal save_notes(char_id: String, notes: String)
signal level_up(char_id: String)
signal rest_prep(char_id: String)
signal item_op(p: Dictionary)
signal companion_op(p: Dictionary)
signal lasting_op(t: String, p: Dictionary)
signal companion_add(char_id: String)
signal camp_cast(char_id: String)
signal resource_change(char_id: String, resource: String, delta: int)
signal portrait_change(char_id: String, portrait: String)

var db: ContentDB
var dm := false            # DM smí měnit přípravu kdykoli
var party: Array = []      # ostatní postavy [{id, name}] – komu jde předat předmět
var in_combat := false     # v souboji se výbava nemění
var clock := Lasting.START   # herní čas (kolik zbývá do konce účinků)


var _scroll: ScrollContainer = null
var _narrow := false       # telefon: méně sloupců, tlačítka předmětů pod názvem


func show_character(ch: Dictionary, content: ContentDB, editable: bool, live_res: Dictionary = {}) -> void:
	# live_res: zdroje tvora postavy v probíhajícím souboji (mají přednost před kartou).
	db = content
	var keep_scroll := _scroll.scroll_vertical if _scroll != null and is_instance_valid(_scroll) else 0
	UITheme.clear(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.6)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			close.emit())
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = UITheme.fit(900, 720, 44)
	_narrow = sc.custom_minimum_size.x < 700.0
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	center.add_child(UITheme.panel(sc, 18))
	_scroll = sc
	if keep_scroll > 0:
		(func(): sc.scroll_vertical = keep_scroll).call_deferred()
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	sc.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var pv := PortraitView.make(CharacterBuilder.portrait_of(ch), 56 if _narrow else 84, UISkin.token_color(ch), str(ch.get("name", "")), true)
	if editable:
		pv.tooltip_text = "Klikni pro změnu portrétu"
		pv.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		pv.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				PortraitPicker.open(self, PortraitPicker.pc_groups(str(ch.get("species", "")), str(ch.get("class", ""))),
					str(ch.get("portrait", "")), db, func(id): portrait_change.emit(str(ch.get("id", "")), id), true))
	head.add_child(pv)
	var tl := UITheme.title(str(ch.get("name", "")), 20 if _narrow else 28)
	tl.clip_text = true
	head.add_child(UITheme.expand(tl))
	head.add_child(UITheme.button("Zavřít", func(): close.emit()))
	v.add_child(head)
	var cls := db.klass(str(ch.get("class", "")))
	var sp := db.species_def(str(ch.get("species", "")))
	var bgd := db.background(str(ch.get("background", "")))
	var subn := str(CharacterBuilder.derive(ch, db).get("subclass_name", "")) if ch.has("base_abilities") or ch.has("abilities") else ""
	v.add_child(UITheme.label("%s %s%s, původ %s, úroveň %d" % [str(sp.get("name", "")), str(cls.get("name", "")),
		(" (" + subn + ")") if subn != "" else "", str(bgd.get("name", "")), int(ch.get("level", 1))], 16, UISkin.TEXT_DIM))
	if str(ch.get("description", "")) != "":
		var dl := UITheme.label(str(ch["description"]), 14)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(dl)
	if not ch.has("base_abilities") and not ch.has("abilities"):
		v.add_child(UITheme.label("(Podrobnosti cizí postavy nevidíš.)", 14, UISkin.TEXT_DIM))
		return
	var d := CharacterBuilder.derive(ch, db)
	var hp: Dictionary = ch.get("hp", {}) if ch.get("hp") is Dictionary else {}
	v.add_child(UITheme.label("HP %d/%d%s   AC %d (%s%s)   Rychlost %d ft   Iniciativa %s   Pasivní vnímání %d   PB +%d" % [
		int(hp.get("current", d["hp_max"])), int(d["hp_max"]), (" +%d dočasné" % int(hp.get("temp", 0))) if int(hp.get("temp", 0)) > 0 else "",
		int(d["ac"]), str(d["armor_name"]), ", štít" if bool(d.get("shield", false)) else "", int(d["speed"]), Ability.fmt_mod(int(d["initiative"])),
		int(d["passive_perception"]), int(d["pb"])], 16))
	v.add_child(UITheme.label("XP %d   Kostky životů %s: %d/%d   Peníze %s%s" % [int(ch.get("xp", 0)), str(ch.get("hit_dice", {}).get("die", "")),
		int(ch.get("hit_dice", {}).get("total", 1)) - int(ch.get("hit_dice", {}).get("spent", 0)), int(ch.get("hit_dice", {}).get("total", 1)),
		Money.text(Money.total(ch)), "   Heroic Inspiration *" if bool(ch.get("heroic_inspiration", false)) else ""], 14, UISkin.TEXT_DIM))
	var lvl := CharacterBuilder.level_of(ch)
	if editable and lvl < CharacterBuilder.MAX_LEVEL:
		var nxt := Ability.xp_for_level(lvl + 1)
		if CharacterBuilder.can_level_up(ch):
			var lu := UITheme.primary("Postoupit na úroveň %d" % (lvl + 1), func(): level_up.emit(str(ch.get("id", ""))))
			v.add_child(UITheme.hbox([lu, UITheme.label("Máš dost zkušeností!", 14, UISkin.OK)]))
		else:
			v.add_child(UITheme.label("Další úroveň při %d XP (chybí %d)." % [nxt, nxt - int(ch.get("xp", 0))], 13, UISkin.TEXT_DIM))
	if editable and (dm or bool(ch.get("rest_open", false))) and not CharacterBuilder.rest_changes(ch, db).is_empty():
		var rp := UITheme.button("Změnit přípravu", func(): rest_prep.emit(str(ch.get("id", ""))), "Připravená kouzla, Weapon Mastery a podobné volby")
		v.add_child(UITheme.hbox([rp, UITheme.expand(UITheme.label("Memorize Spell: po krátkém odpočinku vyměníš jedno připravené kouzlo." if bool(ch.get("rest_short", false)) else "Po dlouhém odpočinku můžeš vyměnit přípravu." if bool(ch.get("rest_open", false))
			else "Hráč to může jednou po každém dlouhém odpočinku.", 13, UISkin.TEXT_DIM))]))
	# Vlastnosti a záchrany
	var g := GridContainer.new()
	g.columns = 3 if _narrow else 6
	for a in Ability.ABILITIES:
		var box := VBoxContainer.new()
		box.custom_minimum_size = Vector2(130 if not _narrow else (sc.custom_minimum_size.x - 70.0) / 3.0, 0)
		box.add_child(UITheme.label(Ability.ABILITY_NAMES[a], 13, UISkin.TEXT_DIM))
		box.add_child(UITheme.label("%d  (%s)" % [int(d["abilities"][a]), Ability.fmt_mod(int(d["mods"][a]))], 22))
		var save_prof: bool = cls.get("saves", []).has(a)
		box.add_child(UITheme.label("záchrana %s%s" % [Ability.fmt_mod(int(d["saves"][a])), " •" if save_prof else ""], 13, UISkin.ACCENT if save_prof else UISkin.TEXT_DIM))
		g.add_child(UITheme.panel(box, 6))
	v.add_child(g)
	# Dovednosti
	v.add_child(UITheme.subhead("Dovednosti"))
	var g2 := GridContainer.new()
	g2.columns = 2 if _narrow else 3
	var keys: Array = Ability.SKILLS.keys()
	keys.sort()
	for s in keys:
		var prof: bool = d["skill_prof"].has(s)
		var expt: bool = ch.get("expertise", []).has(s)
		g2.add_child(UITheme.label("%s %s %s" % ["••" if expt else ("•" if prof else "·"), Ability.SKILL_NAMES[s], Ability.fmt_mod(int(d["skills"][s]))], 14,
			UISkin.TEXT if prof else UISkin.TEXT_DIM))
	v.add_child(g2)
	# Útoky
	v.add_child(UITheme.subhead("Útoky"))
	for a in d["attacks"]:
		var dmg: Array = []
		for p in a.get("damage", []):
			dmg.append("%s%s %s" % [str(p.get("dice", "")), (" %s" % Ability.fmt_mod(int(p.get("bonus", 0)))) if int(p.get("bonus", 0)) != 0 else "", str(p.get("type", ""))])
		var rng := ("dosah %d ft" % int(a.get("reach", 5))) if a.get("kind", "") == "melee" else ("dostřel %s ft" % "/".join(a.get("range", []).map(func(x): return str(x))))
		v.add_child(UITheme.label("%s  %s  %s  (%s)%s" % [str(a.get("name", "")), Ability.fmt_mod(int(a.get("to_hit", 0))), ", ".join(dmg), rng,
			("  mastery: " + str(a.get("mastery", ""))) if str(a.get("mastery", "")) != "" else ""], 14))
	# Kouzla
	if not d["spellcasting"].is_empty():
		v.add_child(UITheme.subhead("Kouzla – DC %d, útok %s" % [int(d["spellcasting"]["dc"]), Ability.fmt_mod(int(d["spellcasting"]["attack"]))]))
		var sl: Array = []
		for k in d["slots"]:
			sl.append("%s. kruh %d/%d" % [k, int(d["slots"][k]["current"]), int(d["slots"][k]["max"])])
		if sl.size() > 0:
			v.add_child(UITheme.label("Sloty: " + ", ".join(sl), 14))
		if editable and not in_combat and not CampMagic.options(ch, db).is_empty():
			var cc := UITheme.button("Seslat mimo souboj…", func(): camp_cast.emit(str(ch.get("id", ""))), "Léčení, rituály a další kouzla mezi souboji; slot se odečte sám")
			cc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			v.add_child(cc)
		for s in d["spells"]:
			var spd := db.spell(str(s))
			var l := UITheme.label("%s (%s)%s – %s" % [str(spd.get("name", s)), "cantrip" if int(spd.get("level", 0)) == 0 else "%d. kruh" % int(spd.get("level", 0)),
				" [zdarma 1×]" if d["free_casts"].has(s) else "", str(spd.get("desc_cs", spd.get("desc", ""))).left(160)], 13, UISkin.TEXT_DIM)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(l)
	# Zdroje a schopnosti
	if not d["resources"].is_empty():
		# Počitadla zdrojů: vlastník / DM může zdroj ručně utratit (−) nebo vrátit (+).
		var rf := HFlowContainer.new()
		rf.add_child(UITheme.label("Zdroje:", 14))
		for k in d["resources"]:
			var r = d["resources"][k]
			if live_res.has(k) and live_res[k] is Dictionary:
				r = live_res[k]
			var rname := str(d.get("resource_info", {}).get(k, {}).get("name", FeatureInfo.name_of(str(k))))
			var cur := int(r.get("current", 0)) if r is Dictionary else int(r)
			var mx := int(r.get("max", 0)) if r is Dictionary else int(r)
			var box := HBoxContainer.new()
			box.add_child(UITheme.label("%s %d/%d" % [rname, cur, mx], 14, UISkin.TEXT if cur > 0 else UISkin.TEXT_DIM))
			if editable:
				var mb := UITheme.button("–", func(): resource_change.emit(str(ch.get("id", "")), str(k), -1), "Utratit 1")
				mb.disabled = cur <= 0
				var pb := UITheme.button("+", func(): resource_change.emit(str(ch.get("id", "")), str(k), 1), "Vrátit 1")
				pb.disabled = cur >= mx
				box.add_child(mb)
				box.add_child(pb)
			rf.add_child(UITheme.panel(box, 4))
		v.add_child(rf)
	v.add_child(UITheme.subhead("Schopnosti"))
	for hf in d.get("hb_features", []):
		var hl := UITheme.label("%s (homebrew) – %s" % [str(hf.get("name", "")), str(hf.get("text", ""))], 13, UISkin.TEXT_DIM)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(hl)
	for f in d["features"]:
		if str(f) == "subclass":
			continue
		var fl := UITheme.label("%s%s" % [FeatureInfo.name_of(str(f)), (" – " + FeatureInfo.desc_of(str(f))) if FeatureInfo.desc_of(str(f)) != "" else ""], 13, UISkin.TEXT_DIM)
		fl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(fl)
	_lasting(v, ch, editable, in_combat)
	_companions(v, ch, editable)
	# Inventář
	v.add_child(UITheme.subhead("Inventář"))
	v.add_child(UITheme.label("Naladěné předměty: %d ze %d%s" % [Items.attuned_count(ch), Items.MAX_ATTUNED,
		"   (v souboji se výbava nemění)" if editable and in_combat else ""], 13, UISkin.TEXT_DIM))
	# Nahoru to, s čím jde něco dělat (nosit, vypít, přečíst), pak zbraně a zbytek.
	var rank := func(x) -> int:
		var i := str(x.get("item", ""))
		return 0 if i.begins_with("scroll:") or not db.spell("item:" + i).is_empty() or Items.slot_of(Items.def_of(db, i)) != "" else (1 if not db.weapon(i).is_empty() else 2)
	var items: Array = ch.get("inventory", []).duplicate()
	items.sort_custom(func(x, y): return rank.call(x) < rank.call(y) if rank.call(x) != rank.call(y) else db.item_name(str(x["item"])) < db.item_name(str(y["item"])))
	for it in items:
		v.add_child(_item_row(ch, it, editable and not in_combat))
	# Poznámky
	v.add_child(UITheme.subhead("Poznámky"))
	var notes := TextEdit.new()
	notes.text = str(ch.get("notes", ""))
	notes.custom_minimum_size = Vector2(0, 100)
	notes.editable = editable
	notes.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(notes)
	if editable:
		v.add_child(UITheme.button("Uložit poznámky", func(): save_notes.emit(str(ch.get("id", "")), notes.text)))
	if _narrow:
		for l in v.get_children():
			if l is Label:
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _lasting(v: VBoxContainer, ch: Dictionary, editable: bool, in_fight: bool) -> void:
	# Kouzla, kletby a poznámky, které trvají déle než souboj.
	var arr := Lasting.list(ch)
	if arr.is_empty() and not dm:
		return
	v.add_child(UITheme.subhead("Trvající účinky"))
	if arr.is_empty():
		v.add_child(UITheme.label("Žádné.", 13, UISkin.TEXT_DIM))
	for x in arr:
		var bits: Array = [Lasting.left_text(x, clock)]
		if bool(x.get("mine", false)):
			bits.append("soustředí se")
		for c in x.get("conditions", []):
			bits.append(Conditions.label(str(c["id"])))
		var t := UITheme.vbox([UITheme.label(str(x["name"]) + ("  (kletba)" if x["kind"] == "curse" else ""), 15, UISkin.DANGER if x["kind"] == "curse" else UISkin.TEXT), UITheme.para(", ".join(bits), 13)], 0)
		if str(x.get("text", "")) != "":
			t.add_child(UITheme.para(str(x["text"]), 13))
		var row := UITheme.hbox([UITheme.expand(t)])
		if editable and not in_fight and (dm or x["kind"] == "spell"):
			var b := UITheme.button("Ukončit", func(): lasting_op.emit("dm.remove_lasting" if dm else Protocol.CHAR_LASTING, {"char_id": str(ch["id"]), "id": str(x["id"])}))
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(b)
		v.add_child(row)
	if dm and not in_fight:
		var add := UITheme.button("Přidat účinek…", func(): _add_lasting(str(ch["id"])), "Kletba, nemoc, cizí kouzlo: appka pohlídá čas a v souboji přidá stav")
		add.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		v.add_child(add)


func _add_lasting(cid: String) -> void:
	var nm := UITheme.line_edit("co postavu postihlo")
	var tx := UITheme.line_edit("co to dělá (uvidí hráč)")
	var n := SpinBox.new()
	n.min_value = 1
	n.max_value = 999
	n.value = 1
	var unit := OptionButton.new()
	for u in [["dní", 1440], ["hodin", 60], ["minut", 1], ["do dlouhého odpočinku", 0], ["dokud to někdo nezruší", -1]]:
		unit.add_item(str(u[0]))
		unit.set_item_metadata(unit.item_count - 1, u[1])
	unit.item_selected.connect(func(_i): n.visible = int(unit.get_selected_metadata()) > 0)
	var cond := OptionButton.new()
	cond.add_item("– bez stavu –")
	cond.set_item_metadata(0, "")
	for c in Conditions.ALL:
		cond.add_item(Conditions.label(c))
		cond.set_item_metadata(cond.item_count - 1, c)
	var curse := CheckBox.new()
	curse.text = "Je to kletba (zruší ji Remove Curse)"
	var d := ConfirmationDialog.new()
	d.title = "Přidat účinek"
	d.ok_button_text = "Přidat"
	d.cancel_button_text = "Zrušit"
	d.add_child(UITheme.vbox([nm, tx, UITheme.hbox([UITheme.label("Trvá"), n, unit]), UITheme.hbox([UITheme.label("V souboji"), cond]), curse]))
	d.confirmed.connect(func():
		var u := int(unit.get_selected_metadata())
		lasting_op.emit("dm.add_lasting", {"char_id": cid, "name": nm.text.strip_edges(), "text": tx.text.strip_edges(), "condition": str(cond.get_selected_metadata()), "kind": "curse" if curse.button_pressed else "note",
			"amount": Lasting.FOREVER if u < 0 else (Lasting.REST if u == 0 else int(n.value) * u)})
		d.queue_free())
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(int(UITheme.fit(440).x), 0))


func _companions(v: VBoxContainer, ch: Dictionary, editable: bool) -> void:
	# Familiár, oř a spojenci: stav a tlačítka. Bez kouzla a bez společníků se oddíl neukazuje (DM ho vidí vždy).
	var arr := Companions.list(ch)
	var can_add := editable and (dm or not Companions.options(ch, db).is_empty())
	if arr.is_empty() and not can_add:
		return
	v.add_child(UITheme.subhead("Společníci"))
	var cid := str(ch.get("id", ""))
	var change := editable and (dm or not in_combat)
	for k in arr:
		var c := Companions.make(ch, k, db)
		var state := "" if Companions.present(k) else ("  – zmizel(a)" if bool(k.get("dead", false)) else "  – pryč")
		var nm := UITheme.label("%s%s" % [str(k.get("name", "")), state], 15, UISkin.TEXT if Companions.present(k) else UISkin.TEXT_DIM)
		var sub := UITheme.label("%s, %s" % [str(Companions.KIND_NAMES.get(str(k.get("kind", "")), "")), "HP %d/%d, AC %d" % [int(c.get("hp", 0)), int(c.get("hp_max", 0)), int(c.get("ac", 0))]
			if not c.is_empty() else "neznámé monstrum"], 13, UISkin.TEXT_DIM)
		var txt := UITheme.vbox([nm, sub], 0)
		var btns := HFlowContainer.new()
		if change:
			var act := func(label: String, op: String, tip: String):
				var b := UITheme.button(label, func(): companion_op.emit({"char_id": cid, "companion_id": str(k["id"]), "op": op}), tip)
				b.add_theme_font_size_override("font_size", UITheme.SIZE_CAPTION)
				btns.add_child(b)
			if bool(k.get("dead", false)):
				act.call("Vyvolat znovu", "restore", "Kouzlo seslané znovu: vrátí se s plnými HP")
			elif bool(k.get("away", false)):
				act.call("Zavolat zpátky", "back", "Objeví se vedle tebe")
			else:
				act.call("Poslat pryč", "away", "Familiár zmizí do své kapsy, spojenec počká jinde")
			act.call("Propustit", "remove", "Smazat ze společníků")
		var pv := PortraitView.make(str(c.get("portrait", "")), 44, UISkin.token_color(ch), str(k.get("name", "")))
		pv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if _narrow:
			v.add_child(UITheme.hbox([pv, UITheme.expand(UITheme.vbox([txt, btns], 4))]))
		else:
			btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			btns.custom_minimum_size = Vector2(230, 0)
			v.add_child(UITheme.hbox([pv, UITheme.expand(txt), btns]))
	if change and can_add:
		var add := UITheme.button("Přivolat společníka…", func(): companion_add.emit(cid), "Familiár, oř z Find Steed" + (", libovolný spojenec" if dm else ""))
		add.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		v.add_child(add)


func _item_row(ch: Dictionary, it: Dictionary, can_change: bool) -> Control:
	# Řádek inventáře: název s popisem v tooltipu, stav a tlačítka podle druhu předmětu.
	var item := str(it.get("item", ""))
	var d := Items.def_of(db, item)
	var on := bool(it.get("equipped", false))
	var tuned := bool(it.get("attuned", false))
	var qty := int(it.get("qty", 1))
	var nm := UITheme.label("%s%s%s%s" % [db.item_name(item), " ×%d" % qty if qty > 1 else "", "  – nasazeno" if on and Items.slot_of(d) != "" else "", "  – naladěno" if tuned else ""], 14,
		UISkin.ACCENT if d.has("rarity") or item.begins_with("scroll:") else UISkin.TEXT)
	nm.tooltip_text = PickGrid._wrap(Items.describe(db, item))
	nm.mouse_filter = Control.MOUSE_FILTER_STOP
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if _narrow else TextServer.AUTOWRAP_OFF
	if not can_change:
		return UITheme.hbox([UITheme.expand(nm)])
	var row: Container = HFlowContainer.new() if _narrow else UITheme.hbox([UITheme.expand(nm)])
	var cid := str(ch.get("id", ""))
	var act := func(label: String, op: String, tip: String = ""):
		var b := UITheme.button(label, func(): item_op.emit({"char_id": cid, "item": item, "op": op}), tip)
		b.add_theme_font_size_override("font_size", UITheme.SIZE_CAPTION)
		row.add_child(b)
	if Items.slot_of(d) != "":
		act.call("Sundat" if on else "Nasadit", "unequip" if on else "equip")
	if Items.needs_attune(d):
		act.call("Zrušit naladění" if tuned else "Naladit", "unattune" if tuned else "attune", "Naladění bere krátký odpočinek; najednou jen %d předměty" % Items.MAX_ATTUNED)
	if not db.spell("item:" + item).is_empty() and not d["use"].has("replaces_attack") and str(d["use"].get("target", {}).get("allow", "")) != "down":
		act.call("Použít", "use")
	if item.begins_with("scroll:") and str(ch.get("class", "")) == "wizard" and Items.can_read(ch, db, item) and not ch.get("spellbook", []).has(item.substr(7)):
		act.call("Opsat do knihy", "learn", "50 zlaťáků a 2 hodiny za kruh, svitek se spotřebuje")
	var more := UITheme.button("…", func(): pass, "Předat nebo odložit")
	more.add_theme_font_size_override("font_size", UITheme.SIZE_CAPTION)
	more.pressed.connect(func():
		var m := PopupMenu.new()
		for i in party.size():
			m.add_item("Předat: %s" % str(party[i]["name"]), i)
		m.add_separator()
		m.add_item("Odložit", 1000)
		m.id_pressed.connect(func(i):
			if i == 1000:
				item_op.emit({"char_id": cid, "item": item, "op": "drop"})
			else:
				item_op.emit({"char_id": cid, "item": item, "op": "give", "to_char_id": str(party[i]["id"])}))
		m.popup_hide.connect(func(): m.queue_free.call_deferred())
		add_child(m)
		m.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i(10, 10))))
	row.add_child(more)
	return UITheme.vbox([nm, row]) if _narrow else row
