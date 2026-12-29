# camp_cast_dialog.gd – „Seslat mimo souboj“: seznam kouzel, čím se zaplatí (slot, zdarma, rituál), cíle z družiny; u Lay On Hands
# kolik HP. Odešle char.cast, účinek spočítá server (rules/camp_magic.gd).
class_name CampCastDialog
extends RefCounted

var db: ContentDB
var ch: Dictionary
var party: Array = []         # [{id, name, hp}] – i sesilatel, ten první
var opts: Array = []
var list: ItemList
var way: OptionButton
var pick: OptionButton        # volba kouzla (Enhance Ability: která vlastnost…)
var who: HFlowContainer
var who_label: Label
var amount: SpinBox
var info: Label
var dlg: ConfirmationDialog
var picked: Array = []        # id cílů v pořadí výběru


static func open(parent: Node, content: ContentDB, character: Dictionary, people: Array, send: Callable) -> CampCastDialog:
	var me := CampCastDialog.new()
	me.db = content
	me.ch = character
	me.party = people
	me.opts = CampMagic.options(character, content)
	if me.opts.is_empty():
		return null
	var d := ConfirmationDialog.new()
	me.dlg = d
	d.title = "Seslat mimo souboj"
	d.ok_button_text = "Seslat"
	d.cancel_button_text = "Zrušit"
	me.list = ItemList.new()
	me.list.custom_minimum_size = Vector2(UITheme.fit(520).x - 40, UITheme.fit(480, 210).y)
	for o in me.opts:
		me.list.add_item("%s%s%s" % [str(o["name"]), "   (%d. kruh)" % int(o["level"]) if int(o["level"]) > 0 else "", "" if o["auto"] else "   ·"])
	me.list.item_selected.connect(func(_i): me.refresh(true))
	me.way = OptionButton.new()
	me.way.item_selected.connect(func(_i): me.refresh(false))
	me.pick = OptionButton.new()
	me.who_label = UITheme.label("", 14)
	me.who = HFlowContainer.new()
	me.who.custom_minimum_size = Vector2(UITheme.fit(520).x - 40, 0)
	me.amount = SpinBox.new()
	me.amount.prefix = "HP"
	me.amount.min_value = 1
	me.info = UITheme.label("", 13, UISkin.TEXT_DIM)
	me.info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	me.info.custom_minimum_size = Vector2(UITheme.fit(520).x - 40, 54)
	d.add_child(UITheme.vbox([me.list, me.info, me.way, me.pick, me.who_label, me.who, me.amount]))
	d.set_meta("model", me)
	d.confirmed.connect(func():
		send.call(Protocol.CHAR_CAST, me.message())
		d.queue_free())
	d.canceled.connect(d.queue_free)
	parent.add_child(d)
	me.list.select(0)
	me.refresh(true)
	d.popup_centered(Vector2i(int(UITheme.fit(520).x), 0))
	return me


func spell_id() -> String:
	var s := list.get_selected_items()
	return str(opts[s[0]]["id"]) if s.size() > 0 else ""


func message() -> Dictionary:
	return {"char_id": str(ch.get("id", "")), "spell_id": spell_id(), "way": str(way.get_selected_metadata()) if way.item_count > 0 else "",
		"char_ids": picked, "amount": int(amount.value), "option": str(pick.get_selected_metadata()) if pick.item_count > 0 else ""}


func max_targets() -> int:
	return 1 if spell_id() == CampMagic.LAY else CampMagic.max_targets(db.spell(spell_id()), str(way.get_selected_metadata()) if way.item_count > 0 else "")


func refresh(new_spell: bool) -> void:
	# Překreslí platbu, cíle a popis podle vybraného kouzla.
	var sid := spell_id()
	var lay := sid == CampMagic.LAY
	var sp := db.spell(sid) if not lay else {}
	var auto := lay or CampMagic.is_auto(sp)
	if new_spell:
		way.clear()
		for w in ([] if lay else CampMagic.ways(ch, db, sid)):
			way.add_item(str(w["name"]))
			way.set_item_metadata(way.item_count - 1, str(w["id"]))
		picked = []
		pick.clear()
		for o in ([] if lay or not CampMagic.is_auto(sp) else MagicAction.options(sp)):
			pick.add_item(str(o["name"]))
			pick.set_item_metadata(pick.item_count - 1, str(o["id"]))
	pick.visible = pick.item_count > 0
	way.visible = not lay
	amount.visible = lay
	var pool := int(CharacterBuilder.derive(ch, db)["resources"].get(CampMagic.LAY, {}).get("current", 0)) if lay else 0
	if lay:
		amount.max_value = maxi(1, pool)
		amount.suffix = "ze %d" % pool
		if new_spell:
			amount.value = maxi(1, pool)
	var need := auto and (lay or not CampMagic.on_self(sp))
	var n := max_targets()
	while picked.size() > n:
		picked.pop_front()
	who_label.text = ("Cíl:" if n == 1 else "Cíle (nejvýš %d):" % n) if need else ""
	who_label.visible = need
	who.visible = need
	UITheme.clear(who)
	for m in (party if need else []):
		var hp: Dictionary = m.get("hp", {}) if m.get("hp") is Dictionary else {}
		var b := UITheme.chip("%s%s" % [str(m["name"]), "  %d/%d" % [int(hp.get("current", 0)), int(hp.get("max", 0))] if not hp.is_empty() else ""], picked.has(str(m["id"])))
		b.pressed.connect(func(): _toggle(str(m["id"])))
		who.add_child(b)
	info.text = "Dotekem vyléčíš tolik HP, kolik ze zásoby uvolníš." if lay else str(sp.get("desc_cs", sp.get("desc", "")))
	var mins := 0 if lay else Lasting.minutes(sp)
	if not auto:
		info.text += "\nAppka odečte slot, účinek popíše DM."
	if mins > 0:
		info.text += "\nVydrží %s, čas hlídá appka.%s" % [Lasting.span_text(mins), " Soustředění: ukončí tvoje předchozí." if bool(sp.get("concentration", false)) else ""]
	var payable := pool > 0 if lay else way.item_count > 0
	if not payable:
		info.text += "\nNa tohle teď nemáš slot ani volné použití."
	dlg.get_ok_button().disabled = not payable or (need and picked.is_empty())


func _toggle(id: String) -> void:
	if picked.has(id):
		picked.erase(id)
	else:
		picked.append(id)
	refresh(false)
