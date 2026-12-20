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
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	# Horní lišta: název aplikace, kdo je přihlášený
	var bar := PanelContainer.new()
	bar.theme_type_variation = "Bar"
	var bh := HBoxContainer.new()
	bh.add_child(UITheme.expand(UITheme.title("Tabletop", UITheme.SIZE_H3)))
	bh.add_child(UITheme.label(username, UITheme.SIZE_SMALL, UISkin.TEXT_DIM))
	bh.add_child(UITheme.ghost("Odhlásit se", func(): logout.emit()))
	bar.add_child(UITheme.margin(bh, 12, 2))
	root.add_child(bar)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(sc)
	var center := HBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	sc.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(minf(820.0, maxf(320.0, size.x - 48.0)), 0)
	box.add_theme_constant_override("separation", 14)
	center.add_child(UITheme.margin(box, 24, 40))
	box.add_child(UITheme.page_header("Tvoje kampaně", "Otevři kampaň, založ novou, nebo se připoj kódem, který ti poslal DM."))
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 10)
	box.add_child(_list)
	_status = UITheme.para("", UITheme.SIZE_SMALL)
	box.add_child(_status)
	# Nová kampaň a připojení vedle sebe (na úzkém okně pod sebou)
	var two := HFlowContainer.new()
	two.add_theme_constant_override("h_separation", 14)
	two.add_theme_constant_override("v_separation", 14)
	box.add_child(two)
	var name_e := UITheme.line_edit("např. Prokletí Lomné")
	var create := func():
		if name_e.text.strip_edges() != "":
			create_campaign.emit(name_e.text.strip_edges())
	name_e.text_submitted.connect(func(_t): create.call())
	two.add_child(_action_card("Nová kampaň", "Budeš v ní DM: připravíš mapy, souboje a pozveš hráče.", name_e,
		UITheme.primary("Založit kampaň", create)))
	var code_e := UITheme.line_edit("kód pozvánky, 8 znaků")
	var join := func():
		if code_e.text.strip_edges() != "":
			join_campaign.emit(code_e.text.strip_edges().to_upper())
	code_e.text_submitted.connect(func(_t): join.call())
	two.add_child(_action_card("Připojit se", "Kód ti dá DM kampaně v sekci Členové a nastavení.", code_e, UITheme.button("Připojit se", join)))
	resized.connect(func(): box.custom_minimum_size.x = minf(820.0, maxf(320.0, size.x - 48.0)))
	refresh()


func _action_card(t: String, note: String, field: LineEdit, b: Button) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "Row"
	p.custom_minimum_size = Vector2(380, 0)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.add_child(UITheme.title(t, UITheme.SIZE_H3))
	v.add_child(UITheme.para(note, UITheme.SIZE_SMALL))
	v.add_child(field)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(b)
	p.add_child(v)
	return p


static func members_text(n: int) -> String:
	if n == 1:
		return "1 člen"
	if n >= 2 and n <= 4:
		return "%d členové" % n
	return "%d členů" % n


func refresh() -> void:
	if _list == null:
		return
	UITheme.clear(_list)
	if cs.campaigns.is_empty():
		_list.add_child(UITheme.empty_state("Zatím nejsi v žádné kampani. Založ vlastní, nebo se připoj kódem od DM."))
	for c in cs.campaigns:
		var is_dm := str(c.get("role", "")) == "dm"
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var info := VBoxContainer.new()
		info.add_theme_constant_override("separation", 6)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_child(UITheme.title(str(c.get("name", c.get("id", ""))), UITheme.SIZE_H2))
		var meta := HBoxContainer.new()
		meta.add_child(UITheme.badge("DM" if is_dm else "Hráč", UISkin.ACCENT if is_dm else UISkin.ACCENT2))
		meta.add_child(UITheme.label(members_text(int(c.get("members", 0))), UITheme.SIZE_SMALL, UISkin.TEXT_DIM))
		if bool(c.get("in_combat", false)):
			meta.add_child(UITheme.badge("Probíhá souboj", UISkin.DANGER))
		info.add_child(meta)
		row.add_child(info)
		var cid := str(c.get("id", ""))
		var ob := UITheme.primary("Otevřít", func(): open_campaign.emit(cid))
		ob.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(ob)
		var p := PanelContainer.new()
		p.theme_type_variation = "Row"
		p.add_child(row)
		_list.add_child(p)


func set_status(t: String, err: bool = false) -> void:
	if _status:
		_status.text = t
		_status.add_theme_color_override("font_color", UISkin.DANGER if err else UISkin.TEXT_DIM)
