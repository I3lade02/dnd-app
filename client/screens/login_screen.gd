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


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(440, 0)
	box.add_theme_constant_override("separation", 10)
	center.add_child(UITheme.panel(box, 24))
	var t := UITheme.title("Tabletop", 40)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var sub := UITheme.label("Herní stůl pro DM a hráče – kompatibilní s 5e (SRD 5.2.1)", 14, UISkin.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	box.add_child(UITheme.spacer(6))
	if not OS.has_feature("web"):
		box.add_child(UITheme.label("Server", 13, UISkin.TEXT_DIM))
		_url = UITheme.line_edit("ws://127.0.0.1:9080")
		_url.text = server_url
		_url.text_submitted.connect(func(u): change_server.emit(u.strip_edges()))
		box.add_child(UITheme.hbox([UITheme.expand(_url), UITheme.button("Připojit", func(): change_server.emit(_url.text.strip_edges()))]))
	box.add_child(UITheme.label("Jméno", 13, UISkin.TEXT_DIM))
	_user = UITheme.line_edit("uživatelské jméno")
	box.add_child(_user)
	box.add_child(UITheme.label("Heslo", 13, UISkin.TEXT_DIM))
	_pass = UITheme.line_edit("heslo (min. 8 znaků)", true)
	_pass.text_submitted.connect(func(_t): _do_login())
	box.add_child(_pass)
	_remember = CheckBox.new()
	_remember.text = "Zůstat přihlášen (30 dní)"
	_remember.button_pressed = true
	box.add_child(_remember)
	var row := UITheme.hbox([UITheme.button("Přihlásit", _do_login), UITheme.button("Registrovat", func():
		register.emit(_user.text.strip_edges(), _pass.text, _remember.button_pressed))])
	box.add_child(row)
	_status = UITheme.label("", 14, UISkin.TEXT_DIM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)
	_dev_box = VBoxContainer.new()
	_dev_box.visible = false
	_dev_box.add_child(HSeparator.new())
	_dev_box.add_child(UITheme.label("Vývojový server (--dev): rychlé přihlášení bez hesla", 13, UISkin.ACCENT))
	var drow := HBoxContainer.new()
	for u in ["dm", "hrac1", "hrac2", "hrac3"]:
		drow.add_child(UITheme.button(u, func(): dev_login.emit(u)))
	_dev_box.add_child(drow)
	box.add_child(_dev_box)
	box.add_child(UITheme.button("O aplikaci a licence", _show_credits))
	if not OS.has_feature("web"):
		box.add_child(HSeparator.new())
		box.add_child(UITheme.button("Hrát lokálně bez serveru (hot-seat, demo)", func(): play_local.emit(),
			"Spustí server uvnitř aplikace; DM ovládá všechny postavy na jednom počítači."))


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

Aplikace není nijak spojena s vydavatelem SRD ani jím schválena. Grafika je kreslená kódem; žádné cizí obrázky, písma ani zvuky. Vytvořeno v enginu Godot (MIT licence, godotengine.org)."""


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
