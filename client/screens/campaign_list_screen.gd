# campaign_list_screen.gd – seznam kampaní uživatele, založení nové kampaně (stane se DM) a připojení kódem pozvánky.
class_name CampaignListScreen
extends Control

signal open_campaign(cid: String)
signal create_campaign(name: String)
signal join_campaign(code: String)
signal logout

var cs: ClientState
var username := ""
var _list: VBoxContainer
var _status: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(620, 0)
	box.add_theme_constant_override("separation", 10)
	center.add_child(UITheme.panel(box, 22))
	var head := HBoxContainer.new()
	head.add_child(UITheme.expand(UITheme.title("Kampaně", 30)))
	head.add_child(UITheme.label(username, 15, UISkin.TEXT_DIM))
	head.add_child(UITheme.button("Odhlásit", func(): logout.emit()))
	box.add_child(head)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	box.add_child(_list)
	box.add_child(HSeparator.new())
	var name_e := UITheme.line_edit("název nové kampaně")
	box.add_child(UITheme.hbox([UITheme.expand(name_e), UITheme.button("Založit kampaň (budu DM)", func():
		if name_e.text.strip_edges() != "":
			create_campaign.emit(name_e.text.strip_edges()))]))
	var code_e := UITheme.line_edit("kód pozvánky (8 znaků)")
	box.add_child(UITheme.hbox([UITheme.expand(code_e), UITheme.button("Připojit se", func():
		if code_e.text.strip_edges() != "":
			join_campaign.emit(code_e.text.strip_edges().to_upper()))]))
	_status = UITheme.label("", 14, UISkin.TEXT_DIM)
	box.add_child(_status)
	refresh()


func refresh() -> void:
	if _list == null:
		return
	UITheme.clear(_list)
	if cs.campaigns.is_empty():
		_list.add_child(UITheme.label("Zatím žádná kampaň. Založ ji nebo se připoj kódem od DM.", 15, UISkin.TEXT_DIM))
	for c in cs.campaigns:
		var role := "DM" if str(c.get("role", "")) == "dm" else "hráč"
		var row := HBoxContainer.new()
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_child(UITheme.label(str(c.get("name", c.get("id", ""))), 19))
		info.add_child(UITheme.label("%s · %d členů%s" % [role, int(c.get("members", 0)), " · probíhá souboj" if bool(c.get("in_combat", false)) else ""], 13, UISkin.TEXT_DIM))
		row.add_child(info)
		var cid := str(c.get("id", ""))
		row.add_child(UITheme.button("Otevřít", func(): open_campaign.emit(cid)))
		_list.add_child(UITheme.panel(row, 8))


func set_status(t: String, err: bool = false) -> void:
	if _status:
		_status.text = t
		_status.add_theme_color_override("font_color", UISkin.DANGER if err else UISkin.TEXT_DIM)
