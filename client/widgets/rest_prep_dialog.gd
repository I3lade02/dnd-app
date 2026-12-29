# rest_prep_dialog.gd – změna přípravy po dlouhém odpočinku: připravená kouzla, cantrip kouzelníka, Weapon Mastery,
# krajina druida. Co a kolik jde vyměnit, říká CharacterBuilder.rest_changes. Odešle char.prepare.
class_name RestPrepDialog
extends RefCounted

var db: ContentDB
var ch: Dictionary
var changes := {}
var body: VBoxContainer
var dlg: ConfirmationDialog
var err_l: Label


static func open(parent: Node, content: ContentDB, character: Dictionary, send: Callable) -> void:
	var me := RestPrepDialog.new()
	me.db = content
	me.ch = character
	for k in CharacterBuilder.rest_changes(character, content):
		me.changes[k] = CharacterBuilder.rest_value(character, k)
	var d := ConfirmationDialog.new()
	me.dlg = d
	d.title = "Memorize Spell: vyměň jedno kouzlo" if bool(character.get("rest_short", false)) else "Příprava po dlouhém odpočinku"
	d.ok_button_text = "Uložit"
	d.cancel_button_text = "Zrušit"
	me.body = VBoxContainer.new()
	me.body.add_theme_constant_override("separation", 8)
	me.body.custom_minimum_size = Vector2(UITheme.fit(730).x - 90, 0)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(UITheme.fit(730).x - 40, UITheme.fit(690, 440).y)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.add_child(me.body)
	me.err_l = UITheme.label("", 13, UISkin.DANGER)
	me.err_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	me.err_l.custom_minimum_size = Vector2(UITheme.fit(730).x - 90, 0)
	d.add_child(UITheme.vbox([sc, me.err_l]))
	d.set_meta("model", me)   # drží instanci naživu po dobu dialogu
	d.confirmed.connect(func(): send.call(Protocol.CHAR_PREPARE, {"char_id": str(character.get("id", "")), "changes": me.changes}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	parent.add_child(d)
	me.rebuild()
	d.popup_centered(Vector2i(int(UITheme.fit(730).x), 0))


func candidate() -> Dictionary:
	return CharacterBuilder.with_rest_changes(ch, changes, db)


func rebuild() -> void:
	UITheme.clear(body)
	var lim := CharacterBuilder.rest_changes(ch, db)
	for key in lim:
		var n: int = changes[key].size()
		var need := _need(key)
		body.add_child(UITheme.label("%s: %d z %d%s" % [str(CharacterBuilder.REST_NAMES.get(key, key)), n, need,
			"" if int(lim[key]) >= need else " – vyměnit můžeš %d" % int(lim[key])], 15, UISkin.ACCENT))
		body.add_child(PickGrid.make(_options(key), changes[key], need, rebuild, 3))
	var errs := CharacterBuilder.rest_change_errors(ch, candidate(), db)
	err_l.text = "\n".join(errs)
	dlg.get_ok_button().disabled = errs.size() > 0


func _need(key: String) -> int:
	# Kolik položek má být vybráno (podle pravidel, ne podle toho, co měla stará postava).
	var cls := db.klass(str(ch.get("class", "")))
	match key:
		"weapon_masteries":
			return CharacterBuilder.mastery_need(cls, CharacterBuilder.level_of(ch))
		"cantrips":
			return CharacterBuilder.cantrip_need(ch, db)
		"prepared":
			return mini(int(cls["spellcasting"].get("prepared", {}).get(str(CharacterBuilder.level_of(ch)), 0)), _options(key).size())
	for p in CharacterBuilder.pick_defs(ch, db):
		if "pick:" + str(p["key"]) == key:
			return int(p["need"])
	return changes[key].size()


func _options(key: String) -> Array:
	var cls := db.klass(str(ch.get("class", "")))
	var lvl := CharacterBuilder.level_of(ch)
	if key == "weapon_masteries":
		return db.all("weapons").filter(func(w): return str(w.get("mastery", "")) != "" and CharacterBuilder.weapon_proficient(cls, w, ch)) \
			.map(func(w): return {"id": w["id"], "name": "%s (%s)" % [str(w.get("name", "")), str(w["mastery"])], "desc": ""})
	if key.begins_with("pick:"):
		for p in CharacterBuilder.pick_defs(ch, db):
			if "pick:" + str(p["key"]) == key:
				return CharacterBuilder.pick_options(ch, db, p)
		return []
	var list := str(cls["spellcasting"].get("list", ""))
	var ids: Array = []
	if key == "cantrips":
		ids = db.spells_for_class(list, 0).map(func(s): return str(s["id"]))
	elif str(ch.get("class", "")) == "wizard":
		ids = ch.get("spellbook", []).duplicate()
	else:
		for L in range(1, CharacterBuilder.max_spell_level(cls, lvl) + 1):
			ids.append_array(db.spells_for_class(list, L).map(func(s): return str(s["id"])))
	var always := CharacterBuilder.always_prepared(candidate(), db)
	return PickGrid.spell_options(db, ids.filter(func(s): return not always.has(s) or changes[key].has(s)))
