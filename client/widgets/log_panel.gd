# log_panel.gd – log událostí s filtrem (vše / hody / zranění / DM / chat) a řádkem pro chat.
class_name LogPanel
extends VBoxContainer

signal chat_send(text: String)

var cs: ClientState
var filter := "all"
var text: RichTextLabel
var _chat: LineEdit
var _filters: HFlowContainer


func _init() -> void:
	add_theme_constant_override("separation", 10)
	_filters = HFlowContainer.new()
	_filters.add_theme_constant_override("h_separation", 6)
	add_child(_filters)
	for f in [["all", "Vše"], ["rolls", "Hody"], ["damage", "Zranění"], ["dm", "DM"], ["chat", "Chat"]]:
		var b := UITheme.chip(f[1], f[0] == "all")
		b.add_theme_font_size_override("font_size", UITheme.SIZE_CAPTION)
		b.pressed.connect(_set_filter.bind(f[0]))
		_filters.add_child(b)
	text = RichTextLabel.new()
	text.bbcode_enabled = true
	text.scroll_following = true
	text.selection_enabled = true
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("normal_font_size", UITheme.SIZE_SMALL)
	text.add_theme_font_size_override("bold_font_size", UITheme.SIZE_SMALL)
	add_child(text)
	_chat = LineEdit.new()
	_chat.placeholder_text = "Napiš zprávu a stiskni Enter"
	_chat.text_submitted.connect(func(t):
		if t.strip_edges() != "":
			chat_send.emit(t.strip_edges())
		_chat.text = "")
	add_child(_chat)


func _set_filter(f: String) -> void:
	filter = f
	for b in _filters.get_children():
		(b as Button).button_pressed = false
	rebuild()
	for i in _filters.get_child_count():
		var key: String = ["all", "rolls", "damage", "dm", "chat"][i]
		(_filters.get_child(i) as Button).button_pressed = key == f


func rebuild() -> void:
	if cs == null:
		return
	text.clear()
	for e in cs.log:
		_add_line(e)


func add_events(evs: Array) -> void:
	for e in evs:
		_add_line(e)


func _add_line(e: Dictionary) -> void:
	if filter != "all" and EventFormat.category(e) != filter:
		return
	# Řádek se naformátuje jednou (při příchodu) a uloží: jména tvorů z dřívějších soubojů už ve stavu nejsou.
	if not e.has("_fmt"):
		e["_fmt"] = EventFormat.format(e, cs)
	var line := str(e["_fmt"])
	if line == "":
		return
	text.append_text(line + "\n")
