# login_screen.gd – přihlášení / registrace, adresa serveru (desktop), rychlé vývojové přihlášení (jen když server
# běží v --dev) a lokální hra bez serveru (hot-seat, jen desktop).
class_name LoginScreen
extends Control

signal login(username: String, password: String, remember: bool)
signal register(username: String, password: String, remember: bool)
signal dev_login(username: String)
signal change_server(url: String)
signal play_local

var server_url := ""
var _status: Label
var _dev_box: VBoxContainer
var _user: LineEdit
var _pass: LineEdit
var _remember: CheckBox
var _url: LineEdit


const HERO_CAST := ["pc_elf_wizard_f", "pc_dwarf_fighter_m", "m_goblin_warrior", "pc_human_cleric_f", "pc_halfling_rogue_m",
	"pc_orc_fighter_f"]
var _hero: Control


func _ready() -> void:
	# Vlevo „stůl“ s vějířem postav, vpravo přihlášení. Na úzkém okně jen formulář (a menší vějíř nad ním).
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var wood := TextureRect.new()
	wood.texture = UISkin.tile_texture("wood")
	wood.stretch_mode = TextureRect.STRETCH_TILE
	wood.modulate = Color(1, 1, 1, 0.05)
	wood.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wood.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wood)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", 0)
	add_child(row)
	_hero = VBoxContainer.new()
	_hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero.size_flags_stretch_ratio = 1.25
	_hero.alignment = BoxContainer.ALIGNMENT_CENTER
	_hero.add_theme_constant_override("separation", 26)
	row.add_child(_hero)
	var fan := CastFan.make(HERO_CAST)
	fan.custom_minimum_size = Vector2(0, 300)
	_hero.add_child(fan)
	var name_l := UITheme.title("Tabletop", UITheme.SIZE_DISPLAY)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hero.add_child(name_l)
	var tag := UITheme.para("Herní stůl pro DM a jeho družinu: postavy, mapy, souboje a příběh kampaně na jednom místě. Podle pravidel 5e (SRD 5.2.1).",
		UITheme.SIZE_BODY + 1, UISkin.TEXT_DIM)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hero.add_child(UITheme.margin(MaxWidth.wrap(tag, 520, true), 48, 0))
	# Formulář
	var side := PanelContainer.new()
	side.theme_type_variation = "Drawer"
	side.custom_minimum_size = Vector2(440, 0)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.size_flags_stretch_ratio = 0.75
	row.add_child(side)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(sc)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(360, 0)
	box.add_theme_constant_override("separation", 12)
	center.add_child(UITheme.margin(box, 24, 32))
	box.add_child(UITheme.title("Přihlášení", UITheme.SIZE_H1))
	box.add_child(UITheme.para("Přihlas se ke svému účtu na serveru skupiny.", UITheme.SIZE_BODY))
	box.add_child(UITheme.spacer(4))
	box.add_child(_field_label("Jméno"))
	_user = UITheme.line_edit("uživatelské jméno")
	box.add_child(_user)
	box.add_child(_field_label("Heslo"))
	_pass = UITheme.line_edit("aspoň 8 znaků", true)
	_pass.text_submitted.connect(func(_t): _do_login())
	box.add_child(_pass)
	_remember = CheckBox.new()
	_remember.text = "Zůstat přihlášen 30 dní"
	_remember.button_pressed = true
	box.add_child(_remember)
	var go := UITheme.primary("Přihlásit se", _do_login)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(go)
	var reg := UITheme.button("Vytvořit účet", func():
		register.emit(_user.text.strip_edges(), _pass.text, _remember.button_pressed), "Založí nový účet s tímto jménem a heslem")
	reg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(reg)
	_status = UITheme.para("", UITheme.SIZE_SMALL)
	box.add_child(_status)
	_dev_box = VBoxContainer.new()
	_dev_box.visible = false
	_dev_box.add_child(HSeparator.new())
	_dev_box.add_child(UITheme.para("Vývojový server: přihlášení bez hesla", UITheme.SIZE_SMALL, UISkin.ACCENT))
	var drow := HFlowContainer.new()
	for u in ["dm", "hrac1", "hrac2", "hrac3"]:
		drow.add_child(UITheme.button(u, func(): dev_login.emit(u)))
	_dev_box.add_child(drow)
	box.add_child(_dev_box)
	if not OS.has_feature("web"):
		box.add_child(HSeparator.new())
		box.add_child(UITheme.subhead("Hrát bez serveru"))
		box.add_child(UITheme.para("Server poběží v této aplikaci. Ty jsi DM a ovládáš všechny postavy na jednom počítači.", UITheme.SIZE_SMALL))
		var loc := UITheme.button("Hrát na tomto počítači", func(): play_local.emit())
		loc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(loc)
		box.add_child(HSeparator.new())
		box.add_child(_field_label("Adresa serveru"))
		_url = UITheme.line_edit("ws://127.0.0.1:9080")
		_url.text = server_url
		_url.text_submitted.connect(func(u): change_server.emit(u.strip_edges()))
		box.add_child(UITheme.hbox([UITheme.expand(_url), UITheme.button("Připojit", func(): change_server.emit(_url.text.strip_edges()))]))
	var about := UITheme.ghost("O aplikaci a licence", _show_credits)
	about.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(about)
	resized.connect(_layout)
	_layout.call_deferred()


func _layout() -> void:
	_hero.visible = size.x >= 1000.0


func _field_label(t: String) -> Label:
	return UITheme.label(t, UITheme.SIZE_SMALL, UISkin.TEXT_DIM)


func _do_login() -> void:
	login.emit(_user.text.strip_edges(), _pass.text, _remember.button_pressed)


func set_status(text: String, err: bool = false) -> void:
	if _status:
		_status.text = text
		_status.add_theme_color_override("font_color", UISkin.DANGER if err else UISkin.TEXT_DIM)


func set_dev(dev: bool) -> void:
	if _dev_box:
		_dev_box.visible = dev


const CREDITS := """Tabletop %s – herní stůl pro DM a hráče, kompatibilní s 5e (pravidla 2024).

This work includes material from the System Reference Document 5.2.1 ("SRD 5.2.1") by Wizards of the Coast LLC, available at https://www.dndbeyond.com/srd. The SRD 5.2.1 is licensed under the Creative Commons Attribution 4.0 International License, available at https://creativecommons.org/licenses/by/4.0/legalcode.

Aplikace není nijak spojena s vydavatelem SRD ani jím schválena. Textury map a portréty byly pro tento projekt vygenerovány nástrojem Meshy, ostatní grafika je kreslená kódem; žádná cizí písma ani zvuky. Vytvořeno v enginu Godot (MIT licence, godotengine.org)."""


func _show_credits() -> void:
	var d := AcceptDialog.new()
	d.title = "O aplikaci"
	d.ok_button_text = "Zavřít"
	var l := Label.new()
	l.text = CREDITS % Protocol.APP_VERSION
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(560, 0)
	d.add_child(l)
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered()
