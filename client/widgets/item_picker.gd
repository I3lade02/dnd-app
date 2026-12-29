# item_picker.gd – výběr předmětu z obsahu (zbraně, zbroje, vybavení, svitky) s hledáním, kouzelnou úpravou a popisem.
# Pole s textem je pravda: DM do něj může napsat i vlastní věc.
class_name ItemPicker
extends VBoxContainer

signal picked(item: String)

var db: ContentDB
var text: LineEdit
var _pick: OptionButton
var _magic: OptionButton
var _tip: Label
var _all: Array = []      # [popisek, id]


static func make(content: ContentDB, extra: Array = []) -> ItemPicker:
	var p := ItemPicker.new()
	p.db = content
	p._build(extra)
	return p


func item() -> String:
	return text.text.strip_edges()


func _build(extra: Array) -> void:
	add_theme_constant_override("separation", 6)
	_all.append_array(extra)
	for kind in [["weapons", "zbraň"], ["armor", "zbroj"], ["gear", "předmět"]]:
		for it in db.all(kind[0]):
			var rar := str(Items.RARITY.get(str(it.get("rarity", "")), ""))
			_all.append(["%s (%s%s%s)" % [str(it.get("name", it["id"])), rar + " " if rar != "" else "", kind[1], ", homebrew" if bool(it.get("homebrew", false)) else ""], str(it["id"])])
	for sp in db.all("spells"):
		if Items.scroll_ok(sp) and int(sp["level"]) <= CharacterBuilder.MAX_SPELL_CIRCLE:
			_all.append(["Svitek: %s (%d. kruh)" % [str(sp["name"]), int(sp["level"])], "scroll:" + str(sp["id"])])
	var find := UITheme.line_edit("hledat v obsahu")
	find.clear_button_enabled = true
	_pick = OptionButton.new()
	_pick.clip_text = true
	_pick.fit_to_longest_item = false
	_magic = OptionButton.new()
	text = UITheme.line_edit("předmět (id z obsahu, nebo vlastní text)")
	_tip = UITheme.para("", UITheme.SIZE_CAPTION)
	_tip.custom_minimum_size = Vector2(280, 0)
	for c in [find, _pick, _magic, text, _tip]:
		add_child(c)
	find.text_changed.connect(func(q):
		_fill(q)
		if q != "" and _pick.item_count > 1:
			_pick.select(1)
			_changed())
	_pick.item_selected.connect(func(_i): _changed())
	_magic.item_selected.connect(func(_i): _apply())
	_fill("")
	_fill_magic()


func _fill(q: String) -> void:
	_pick.clear()
	_pick.add_item("– vybrat z obsahu –")
	_pick.set_item_metadata(0, "")
	for x in _all:
		if q == "" or str(x[0]).containsn(q) or str(x[1]).containsn(q):
			_pick.add_item(str(x[0]))
			_pick.set_item_metadata(_pick.item_count - 1, str(x[1]))


func _changed() -> void:
	_fill_magic()
	_apply()


func _fill_magic() -> void:
	# Kouzelná úprava zbraně nebo zbroje („+1“, Flame Tongue, mithral…) podle vybraného základu.
	var base_id := str(_pick.get_item_metadata(_pick.selected))
	_magic.clear()
	_magic.add_item("obyčejný")
	_magic.set_item_metadata(0, "")
	for pair in [["weapons", Items.WEAPON_MODS], ["armor", Items.ARMOR_MODS]]:
		var b := db.get_def(pair[0], base_id)
		for k in pair[1]:
			if not b.is_empty() and Items.variant_fits(b, k, pair[0]):
				_magic.add_item(str(pair[1][k]["name"]) % str(b.get("name", base_id)))
				_magic.set_item_metadata(_magic.item_count - 1, "+" + str(k))
	_magic.visible = _magic.item_count > 1


func _apply() -> void:
	var id0 := str(_pick.get_item_metadata(_pick.selected))
	if id0 == "":
		return
	text.text = id0 + (str(_magic.get_item_metadata(_magic.selected)) if _magic.selected >= 0 else "")
	var v := Shop.value(db, text.text)
	_tip.text = Items.describe(db, text.text) + ("\nCena %s" % Money.text(v) if v > 0 else "")
	picked.emit(text.text)
