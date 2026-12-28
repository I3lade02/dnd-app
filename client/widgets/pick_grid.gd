# pick_grid.gd – mřížka zaškrtávacích voleb „vyber N“ (kouzla, dovednosti, invokace…). Popis volby je v tooltipu;
# po dosažení počtu se zbytek zamkne. Používá ji tvorba postavy i postup na úroveň.
class_name PickGrid
extends RefCounted


static func make(options: Array, selected: Array, max_n: int, on_change: Callable, cols: int = 3) -> Control:
	# options: [{id, name, desc}], selected: pole id (mění se přímo), on_change: zavolá se po každé změně
	var g := GridContainer.new()
	g.columns = clampi(int(UITheme.screen_size().x / 260.0), 1, cols)      # telefon: jeden sloupec
	g.add_theme_constant_override("h_separation", 14)
	for o in options:
		var id := str(o["id"])
		var cb := CheckBox.new()
		cb.text = str(o.get("name", id))
		cb.tooltip_text = str(o.get("desc", ""))
		cb.add_theme_font_size_override("font_size", 14)
		cb.button_pressed = selected.has(id)
		cb.disabled = not selected.has(id) and selected.size() >= max_n
		cb.toggled.connect(func(v):
			if v and not selected.has(id):
				selected.append(id)
			elif not v:
				selected.erase(id)
			on_change.call())
		g.add_child(cb)
	return g


static func spell_options(db: ContentDB, ids: Array) -> Array:
	# Kouzla jako volby: jméno s kruhem, popis v tooltipu; „·“ = kouzlo, které appka nepočítá sama (řeší DM).
	var out: Array = []
	for sid in ids:
		var s := db.spell(str(sid))
		var lvl := int(s.get("level", 0))
		var tags := ""
		if bool(s.get("concentration", false)):
			tags += " (koncentrace)"
		if bool(s.get("ritual", false)):
			tags += " (rituál)"
		out.append({"id": str(sid), "name": str(s.get("name", sid)) + (" %d" % lvl if lvl > 0 else "") + (" ·" if bool(s.get("utility", false)) else ""),
			"desc": "%s – %s%s\n%s%s" % [str(s.get("name", sid)), "cantrip" if lvl == 0 else "%d. kruh" % lvl, tags, _wrap(str(s.get("desc", ""))),
				"\n(Účinek řeší DM.)" if bool(s.get("utility", false)) else ""]})
	return out


static func skill_options(ids: Array) -> Array:
	return ids.map(func(s): return {"id": s, "name": str(Ability.SKILL_NAMES.get(s, s)), "desc": ""})


static func _wrap(t: String, width: int = 70) -> String:
	var out := ""
	var line := 0
	for w in t.split(" "):
		if line + w.length() > width:
			out += "\n"
			line = 0
		out += w + " "
		line += w.length() + 1
	return out.strip_edges()
