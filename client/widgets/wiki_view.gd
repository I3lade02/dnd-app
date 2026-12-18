# wiki_view.gd – wiki kampaně (kap. 4.8, 7.1): seznam záznamů podle druhu s hledáním, detail s propojenými odkazy
# (klik → přejde na záznam) a zpětnými odkazy („odkazuje sem“), štítky, poznámka jen pro DM, statblok NPC.
# DM záznamy upravuje (druh, název, text, odkazy, štítky, „hráči znají“), maže; hráč vidí jen to, co postavy znají.
# Handouty jsou ve spodní části seznamu. Rozepsaný text se při změnách stavu neztratí (přestavba se odloží).
class_name WikiView
extends HBoxContainer

signal send(t: String, p: Dictionary)

const KIND_NAMES := {"npc": "NPC", "location": "Lokace", "faction": "Frakce", "quest": "Úkoly", "secret": "Tajemství",
	"item": "Předměty", "lore": "Svět a historie", "note": "Poznámky"}
const KIND_ORDER := ["quest", "npc", "location", "faction", "item", "lore", "secret", "note"]

var cs: ClientState
var db: ContentDB
var sel := ""
var query := ""
var _draft: Dictionary = {}     # rozepsaný záznam (DM) – přežije přestavbu
var _stale := false


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)


func items() -> Dictionary:
	var w = cs.campaign.get("wiki", {})
	if w is Array:
		var d := {}
		for o in w:
			d[str(o.get("id", ""))] = o
		return d
	return w


func select(id: String) -> void:
	sel = id
	_draft = {}
	refresh(true)


func refresh(force: bool = false) -> void:
	if not force:
		var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
		if f != null and (f is TextEdit or f is LineEdit) and is_ancestor_of(f) and not f.has_meta("search"):
			_stale = true
			return
	_stale = false
	UITheme.clear(self)
	var all := items()
	add_child(_list(all))
	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 6)
	add_child(detail)
	var o: Dictionary = all.get(sel, {})
	if sel == "__new" and cs.is_dm():
		o = {"id": "w_%d" % int(Time.get_unix_time_from_system()), "kind": "note", "title": "", "body": "", "links": [],
			"tags": [], "players_know": false}
	if o.is_empty():
		detail.add_child(UITheme.label("Vyber záznam vlevo." if all.size() > 0 else "Wiki je zatím prázdná.", 14, UISkin.TEXT_DIM))
		return
	if cs.is_dm():
		_editor(detail, o, all)
	else:
		_reader(detail, o, all)


func _list(all: Dictionary) -> Control:
	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(250, 0)
	var search := UITheme.line_edit("hledat…")
	search.set_meta("search", true)
	search.text = query
	search.text_changed.connect(func(t):
		query = t
		refresh(true)
		var s2 := _find_search()
		if s2 != null:
			s2.grab_focus()
			s2.caret_column = s2.text.length())
	list.add_child(search)
	var q := query.strip_edges().to_lower()
	for kind in KIND_ORDER:
		var group: Array = []
		for id in all:
			var o: Dictionary = all[id]
			if str(o.get("kind", "note")) != kind and not (kind == "note" and not KIND_NAMES.has(str(o.get("kind", "")))):
				continue
			if q != "" and not str(o.get("title", "")).to_lower().contains(q) and not str(o.get("body", "")).to_lower().contains(q) \
					and not ", ".join(o.get("tags", [])).to_lower().contains(q):
				continue
			group.append(o)
		if group.is_empty():
			continue
		group.sort_custom(func(a, b): return str(a.get("title", "")) < str(b.get("title", "")))
		list.add_child(UITheme.label(str(KIND_NAMES.get(kind, kind)).to_upper(), 12, UISkin.ACCENT))
		for o2 in group:
			var b := Button.new()
			var secret := cs.is_dm() and not bool(o2.get("players_know", false))
			b.text = ("• " if secret else "") + str(o2.get("title", o2.get("id", "")))
			b.tooltip_text = "Hráči neznají" if secret else ""
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			if str(o2.get("id", "")) == sel:
				b.add_theme_color_override("font_color", UISkin.ACCENT)
			elif secret:
				b.add_theme_color_override("font_color", UISkin.TEXT_DIM)
			b.pressed.connect(func(): select(str(o2.get("id", ""))))
			list.add_child(b)
	if cs.is_dm():
		list.add_child(UITheme.button("+ Nový záznam", func(): select("__new")))
		list.add_child(UITheme.label("• = hráči neznají", 11, UISkin.TEXT_DIM))
	# Handouty (hráč: co dostal, DM: co poslal)
	var hs: Array = cs.campaign.get("handouts", {}).values()
	hs.sort_custom(func(a, b): return int(a.get("ts", 0)) > int(b.get("ts", 0)))
	if hs.size() > 0 or cs.is_dm():
		list.add_child(HSeparator.new())
		list.add_child(UITheme.label("HANDOUTY", 12, UISkin.ACCENT))
	for h in hs:
		var hb := Button.new()
		hb.text = (str(h.get("title", "")) if str(h.get("title", "")) != "" else "(bez názvu)") + \
			((" » " + cs.member_name(str(h["to"]))) if cs.is_dm() and str(h.get("to", "")) != "" else "")
		hb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		hb.pressed.connect(func(): HandoutView.show_handout(self, h))
		list.add_child(hb)
	if cs.is_dm():
		list.add_child(UITheme.button("Poslat handout…", func(): HandoutView.open_send_dialog(self, cs, func(t, p): send.emit(t, p))))
	return list


func _find_search() -> LineEdit:
	if get_child_count() == 0:
		return null
	for c in get_child(0).get_children():
		if c is LineEdit and c.has_meta("search"):
			return c
	return null


static func backlinks(all: Dictionary, id: String) -> Array:
	var out: Array = []
	for k in all:
		if k != id and all[k].get("links", []).has(id):
			out.append(k)
	return out


func _link_row(title: String, ids: Array, all: Dictionary) -> Control:
	var flow := HFlowContainer.new()
	flow.add_child(UITheme.label(title, 13, UISkin.TEXT_DIM))
	for l in ids:
		var o: Dictionary = all.get(str(l), {})
		if o.is_empty():
			continue
		var b := UITheme.button("» " + str(o.get("title", l)), func(): select(str(l)), str(KIND_NAMES.get(str(o.get("kind", "")), "")))
		flow.add_child(b)
	return flow


func _reader(detail: VBoxContainer, o: Dictionary, all: Dictionary) -> void:
	detail.add_child(UITheme.label(str(KIND_NAMES.get(str(o.get("kind", "note")), "")).to_upper(), 12, UISkin.ACCENT))
	detail.add_child(UITheme.title(str(o.get("title", "")), 24))
	if o.get("tags", []).size() > 0:
		detail.add_child(UITheme.label("Štítky: " + ", ".join(o["tags"]), 13, UISkin.TEXT_DIM))
	var body := UITheme.label(str(o.get("body", "")), 15)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(body)
	if o.get("links", []).size() > 0:
		detail.add_child(_link_row("Souvisí:", o["links"], all))
	var bl := backlinks(all, str(o.get("id", "")))
	if bl.size() > 0:
		detail.add_child(_link_row("Zmiňuje se v:", bl, all))


func _editor(detail: VBoxContainer, o0: Dictionary, all: Dictionary) -> void:
	var oid := str(o0.get("id", ""))
	if _draft.is_empty() or str(_draft.get("id", "")) != oid:
		_draft = o0.duplicate(true)
		if not _draft.has("links"):
			_draft["links"] = []
	var o := _draft
	var top := HBoxContainer.new()
	var kind := OptionButton.new()
	for k in KIND_ORDER:
		kind.add_item(str(KIND_NAMES[k]))
		kind.set_item_metadata(kind.item_count - 1, k)
		if str(o.get("kind", "note")) == k:
			kind.select(kind.item_count - 1)
	kind.item_selected.connect(func(i): o["kind"] = kind.get_item_metadata(i))
	top.add_child(kind)
	var t := UITheme.line_edit("název")
	t.text = str(o.get("title", ""))
	t.text_changed.connect(func(x): o["title"] = x)
	top.add_child(UITheme.expand(t))
	var pk := CheckBox.new()
	pk.text = "Hráči znají"
	pk.tooltip_text = "Záznam se ukáže hráčům ve wiki a v deníku party."
	pk.button_pressed = bool(o.get("players_know", false))
	pk.toggled.connect(func(v): o["players_know"] = v)
	top.add_child(pk)
	detail.add_child(top)
	var body := TextEdit.new()
	body.text = str(o.get("body", ""))
	body.placeholder_text = "Text, který uvidí hráči (když záznam znají)…"
	body.custom_minimum_size = Vector2(0, 200)
	body.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	body.text_changed.connect(func(): o["body"] = body.text)
	body.focus_exited.connect(_on_focus_out)
	detail.add_child(body)
	var note := TextEdit.new()
	note.text = str(o.get("dm_note", ""))
	note.placeholder_text = "Poznámka jen pro DM (tajemství, motivace, co NPC ví)…"
	note.custom_minimum_size = Vector2(0, 80)
	note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	note.text_changed.connect(func(): o["dm_note"] = note.text)
	note.focus_exited.connect(_on_focus_out)
	detail.add_child(note)
	var tags := UITheme.line_edit("štítky oddělené čárkou")
	tags.text = ", ".join(o.get("tags", []))
	tags.text_changed.connect(func(x): o["tags"] = Array(x.split(",")).map(func(s): return s.strip_edges()).filter(func(s): return s != ""))
	tags.focus_exited.connect(_on_focus_out)
	detail.add_child(UITheme.hbox([UITheme.label("Štítky:", 13), UITheme.expand(tags)]))
	if str(o.get("kind", "")) == "npc":
		var sb := OptionButton.new()
		sb.add_item("– bez statbloku –")
		sb.set_item_metadata(0, "")
		for m in db.all("monsters"):
			sb.add_item(str(m.get("name", "")))
			sb.set_item_metadata(sb.item_count - 1, str(m["id"]))
			if str(m["id"]) == str(o.get("statblock_id", "")):
				sb.select(sb.item_count - 1)
		sb.item_selected.connect(func(i): o["statblock_id"] = str(sb.get_item_metadata(i)))
		detail.add_child(UITheme.hbox([UITheme.label("Statblok:", 13), sb]))
	# Odkazy: aktuální (× = odebrat) + přidání z nabídky
	var lflow := HFlowContainer.new()
	lflow.add_child(UITheme.label("Odkazy:", 13, UISkin.TEXT_DIM))
	for l in o["links"]:
		var lo: Dictionary = all.get(str(l), {})
		if lo.is_empty():
			continue
		lflow.add_child(UITheme.button("» " + str(lo.get("title", l)), func(): select(str(l))))
		lflow.add_child(UITheme.button("×", func():
			o["links"].erase(l)
			refresh(true), "Odebrat odkaz"))
	var add := OptionButton.new()
	add.add_item("+ přidat odkaz…")
	add.set_item_metadata(0, "")
	var others: Array = all.keys().filter(func(k): return k != oid and not o["links"].has(k))
	others.sort_custom(func(a, b): return str(all[a].get("title", "")) < str(all[b].get("title", "")))
	for k in others:
		add.add_item("%s (%s)" % [str(all[k].get("title", k)), str(KIND_NAMES.get(str(all[k].get("kind", "")), ""))])
		add.set_item_metadata(add.item_count - 1, k)
	add.item_selected.connect(func(i):
		var k2 := str(add.get_item_metadata(i))
		if k2 != "":
			o["links"].append(k2)
			refresh(true))
	lflow.add_child(add)
	detail.add_child(lflow)
	var bl := backlinks(all, oid)
	if bl.size() > 0:
		detail.add_child(_link_row("Odkazuje sem:", bl, all))
	var row := HBoxContainer.new()
	var save := UITheme.button("Uložit", func():
		if str(o.get("title", "")).strip_edges() == "":
			return
		sel = oid
		var out := o.duplicate(true)
		_draft = {}
		send.emit("dm.save_wiki", {"obj": out}))
	save.add_theme_color_override("font_color", UISkin.ACCENT)
	row.add_child(save)
	if all.has(oid):
		row.add_child(UITheme.button("Zahodit změny", func(): select(oid)))
		row.add_child(UITheme.button("Smazat", func():
			var d := ConfirmationDialog.new()
			d.title = "Smazat záznam"
			d.dialog_text = "Smazat „%s“? Odkazy na něj zmizí." % str(o.get("title", ""))
			d.ok_button_text = "Smazat"
			d.cancel_button_text = "Zrušit"
			d.confirmed.connect(func():
				send.emit("dm.delete_wiki", {"wiki_id": oid})
				sel = "")
			d.confirmed.connect(d.queue_free)
			d.canceled.connect(d.queue_free)
			add_child(d)
			d.popup_centered()))
		if bool(o0.get("players_know", false)):
			row.add_child(UITheme.button("Poslat jako handout", func():
				send.emit("dm.send_handout", {"title": str(o0.get("title", "")), "text": str(o0.get("body", "")), "to": "", "kind": "handout"}),
				"Pošle uložený text všem hráčům jako handout"))
	detail.add_child(row)


func _on_focus_out() -> void:
	if _stale:
		refresh.call_deferred()
