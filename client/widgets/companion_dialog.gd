# companion_dialog.gd – „Přivolat společníka“: familiár, oř nebo (jen DM) libovolný spojenec. Seznam s hledáním, jméno,
# původ ducha. Odešle char.companion {op: add}.
class_name CompanionDialog
extends RefCounted

const FORM_CS := {"celestial": "Celestial", "fey": "Fey", "fiend": "Fiend"}

var db: ContentDB
var ch: Dictionary
var opts: Array = []          # [{kind, monster_id, name}]
var shown: Array = []
var kind := ""
var list: ItemList
var info: Label
var form: OptionButton
var dlg: ConfirmationDialog


static func open(parent: Node, content: ContentDB, character: Dictionary, dm: bool, send: Callable) -> void:
	var me := CompanionDialog.new()
	me.db = content
	me.ch = character
	me.opts = Companions.options(character, content)
	if dm:
		for m in content.all("monsters"):
			me.opts.append({"kind": "ally", "monster_id": str(m["id"]), "name": str(m.get("name", m["id"]))})
	var kinds: Array = []
	for o in me.opts:
		if not kinds.has(o["kind"]):
			kinds.append(o["kind"])
	if kinds.is_empty():
		return
	var d := ConfirmationDialog.new()
	me.dlg = d
	d.title = "Přivolat společníka"
	d.ok_button_text = "Přivolat"
	d.cancel_button_text = "Zrušit"
	var row := HFlowContainer.new()
	var chips: Array = []
	var search := UITheme.line_edit("hledat…")
	for k in kinds:
		var b := UITheme.chip(str(Companions.KIND_NAMES[k]), k == kinds[0])
		b.pressed.connect(func():
			for i in chips.size():
				chips[i].button_pressed = kinds[i] == k
			me.kind = k
			me.fill(search.text))
		chips.append(b)
		row.add_child(b)
	me.kind = kinds[0]
	me.list = ItemList.new()
	me.list.custom_minimum_size = UITheme.fit(480, 260)
	me.list.item_selected.connect(func(_i): me.describe())
	me.info = UITheme.label("", 13, UISkin.TEXT_DIM)
	me.info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	me.info.custom_minimum_size = Vector2(UITheme.fit(480).x, 54)
	me.form = OptionButton.new()
	for f in ["fey", "celestial", "fiend"]:
		me.form.add_item("Původ: %s" % FORM_CS[f])
		me.form.set_item_metadata(me.form.item_count - 1, f)
	var nm := UITheme.line_edit("jméno (nepovinné)")
	nm.max_length = 40
	search.text_changed.connect(func(t): me.fill(t))
	d.add_child(UITheme.vbox([row, search, me.list, me.info, me.form, nm]))
	d.set_meta("model", me)
	d.confirmed.connect(func():
		var o := me.picked()
		if not o.is_empty():
			send.call(Protocol.CHAR_COMPANION, {"char_id": str(character.get("id", "")), "op": "add", "kind": o["kind"], "monster_id": o["monster_id"],
				"name": nm.text, "form": str(me.form.get_selected_metadata())})
		d.queue_free())
	d.canceled.connect(d.queue_free)
	parent.add_child(d)
	me.fill("")
	d.popup_centered(Vector2i(int(UITheme.fit(520).x), 0))


func fill(filter: String) -> void:
	list.clear()
	shown = opts.filter(func(o): return o["kind"] == kind and (filter == "" or str(o["name"]).to_lower().contains(filter.to_lower())))
	for o in shown:
		var m := db.monster(o["monster_id"])
		list.add_item("%s   (CR %s)" % [str(o["name"]), str(m.get("cr", "0"))] if kind != "steed" else str(o["name"]))
	form.visible = kind != "ally"
	if shown.size() > 0:
		list.select(0)
	describe()


func picked() -> Dictionary:
	var s := list.get_selected_items()
	return shown[s[0]] if s.size() > 0 and s[0] < shown.size() else {}


func describe() -> void:
	var o := picked()
	dlg.get_ok_button().disabled = o.is_empty()
	if o.is_empty():
		info.text = ""
		return
	var c := Companions.make(ch, {"id": "x", "kind": kind, "monster_id": o["monster_id"], "name": o["name"], "form": str(form.get_selected_metadata())}, db)
	info.text = summary(c)
	match kind:
		"familiar":
			info.text += "\nFind Familiar: hodina (nebo akce s Wild Companion) a kadidlo za 10 zl – odečti si je sám. Starého familiára nahradí."
		"steed":
			info.text += "\nFind Steed: slot 2. kruhu, nebo jednou za dlouhý odpočinek zdarma. Starého oře nahradí."


static func summary(c: Dictionary) -> String:
	var atk: Array = c.get("attacks", []).map(func(a): return "%s %s" % [str(a.get("name", "")), Ability.fmt_mod(int(a.get("to_hit", 0)))])
	return "HP %d, AC %d, rychlost %d ft%s" % [int(c.get("hp_max", 0)), int(c.get("ac", 10)), int(c.get("speed", 30)),
		", " + ", ".join(atk) if atk.size() > 0 else ", neútočí"]
