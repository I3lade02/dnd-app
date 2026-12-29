# adventure_view.gd – sekce Výpravy (jen DM): uložené výpravy, jejich scénář po místnostech, začátek průzkumu, texty k přečtení hráčům a úklid.
class_name AdventureView
extends VBoxContainer

signal send(t: String, p: Dictionary)
signal new_adventure
signal edit_map(map_id: String)
signal open_fights
signal confirm(text: String, cb: Callable)
signal give_reward(loot: Dictionary)

const STATUS := {"ready": "Připravená", "running": "Hraje se", "done": "Dohraná"}

var cs: ClientState
var db: ContentDB
var open_id := ""
var _key := ""


func _init() -> void:
	add_theme_constant_override("separation", 12)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func refresh() -> void:
	var advs: Dictionary = cs.campaign.get("adventures", {})
	var key := "%s|%s|%s|%s" % [open_id, hash(advs), str(cs.explore.get("map_id", "")), cs.in_combat()]
	if key == _key:
		return
	_key = key
	UITheme.clear(self)
	if open_id != "" and advs.has(open_id):
		_detail(advs[open_id])
		return
	open_id = ""
	add_child(UITheme.page_header("Výpravy", "Hotové dobrodružství na jeden večer: mapa, souboje, zápletka a odměna. Vše si před hrou upravíš.",
		[UITheme.primary("Nová výprava", func(): new_adventure.emit())]))
	if advs.is_empty():
		add_child(UITheme.empty_state("Zatím tu žádná výprava není. Vyber, kdo přijde hrát, a appka jednu poskládá.", "Nová výprava", func(): new_adventure.emit()))
	var list: Array = advs.values()
	list.sort_custom(func(a, b): return [STATUS.keys().find(str(a["status"])) % 2, str(a["id"])] > [STATUS.keys().find(str(b["status"])) % 2, str(b["id"])])
	for a in list:
		var v := UITheme.vbox([_heading(a), UITheme.para(str(a["hook"]), UITheme.SIZE_SMALL)], 6)
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		row.add_child(UITheme.button("Scénář", func():
			open_id = str(a["id"])
			refresh()))
		_play_buttons(row, a)
		v.add_child(row)
		var p := PanelContainer.new()
		p.theme_type_variation = "Row"
		p.add_child(v)
		add_child(p)


func _heading(a: Dictionary) -> Control:
	var h := HFlowContainer.new()
	h.add_theme_constant_override("h_separation", 8)
	h.add_child(UITheme.title(str(a["title"]), UITheme.SIZE_H3))
	h.add_child(UITheme.badge(STATUS.get(str(a["status"]), ""), {"running": UISkin.OK, "ready": UISkin.ACCENT}.get(str(a["status"]), UISkin.TEXT_DIM)))
	for t in [a["theme_name"], a["kind_name"], "úroveň %d" % AdventureGen.avg_level(a.get("levels", []))]:
		h.add_child(UITheme.badge(str(t)))
	return h


func _play_buttons(row: Control, a: Dictionary) -> void:
	var mid := str(a["map_id"])
	var cur := str(cs.explore.get("map_id", ""))
	if cs.campaign.get("maps", {}).has(mid) and str(a["status"]) != "done":
		var go := UITheme.primary("Začít průzkum" if str(a["status"]) == "ready" else "Pokračovat v průzkumu", func():
			send.emit("dm.set_adventure", {"adventure_id": a["id"], "status": "running"})
			send.emit("dm.explore_start", {"map_id": mid}), "Otevře mapu hráčům, postavy se objeví u vchodu")
		go.disabled = cur != "" or cs.in_combat()
		row.add_child(go)
	if str(a["status"]) == "running":
		row.add_child(UITheme.button("Dohráno", func(): send.emit("dm.set_adventure", {"adventure_id": a["id"], "status": "done"})))
	row.add_child(UITheme.ghost("Smazat", func():
		confirm.emit("Smazat výpravu „%s“ i s mapou a souboji? Záznamy wiki, které už hráči znají, zůstanou." % str(a["title"]), func():
			open_id = ""
			send.emit("dm.delete_adventure", {"adventure_id": a["id"]}))))


func _detail(a: Dictionary) -> void:
	add_child(UITheme.hbox([UITheme.ghost("‹ Výpravy", func():
		open_id = ""
		refresh())]))
	add_child(_heading(a))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	_play_buttons(row, a)
	row.add_child(UITheme.button("Upravit mapu", func(): edit_map.emit(str(a["map_id"]))))
	row.add_child(UITheme.button("Souboje", func(): open_fights.emit(), "Připravené souboje výpravy jsou v sekci Souboje. V průzkumu je spustíš rovnou z mapy."))
	add_child(row)
	_text("Úvod", str(a["hook"]), str(a["title"]))
	_text("Úkol", str(a["goal"]))
	var npc: Dictionary = a.get("npc", {})
	if str(npc.get("name", "")) != "":
		_text("Zadavatel", "%s, %s" % [npc["name"], NpcGen.describe(npc)])
	_text("Zvrat", str(a["twist"]))
	_text("Hlavní nepřítel", str(a["boss_text"]))
	_text("Odměna", AdventureGen.reward_text(a, db))
	var rw: Dictionary = a.get("reward", {})
	if int(rw.get("gold", 0)) > 0 or (rw.get("items", []) as Array).size() > 0:
		var gb := UITheme.button("Připravit k rozdání" if not bool(rw.get("given", false)) else "Připravit k rozdání znovu", func():
			var nr := rw.duplicate(true)
			nr["given"] = true
			send.emit("dm.set_adventure", {"adventure_id": a["id"], "adventure": {"reward": nr}})
			give_reward.emit({"title": "Odměna: %s" % str(a["title"]), "cp": int(rw.get("gold", 0)) * 100, "items": rw.get("items", []).duplicate(true)}),
			"Udělá z odměny kořist, kterou si hráči rozeberou")
		gb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		add_child(gb)
	add_child(UITheme.section_title("Místnosti"))
	for r in a.get("rooms", []):
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		v.add_child(UITheme.hbox([UITheme.expand(UITheme.title("%d. %s" % [int(r["n"]), str(r["name"])], UITheme.SIZE_H3)),
			UITheme.ghost("Poslat hráčům", _handout.bind(str(r["name"]), str(r["read_aloud"])), "Text k přečtení se objeví všem hráčům")]))
		v.add_child(UITheme.para(str(r["read_aloud"]), UITheme.SIZE_BODY, UISkin.TEXT))
		if str(r["dm_note"]) != "":
			v.add_child(UITheme.para(str(r["dm_note"]), UITheme.SIZE_SMALL))
		var p := PanelContainer.new()
		p.theme_type_variation = "Row"
		p.add_child(v)
		add_child(p)


func _text(title: String, text: String, handout_title: String = "") -> void:
	var head := UITheme.hbox([UITheme.expand(UITheme.label(title, UITheme.SIZE_SMALL, UISkin.TEXT_DIM))])
	if handout_title != "":
		head.add_child(UITheme.ghost("Poslat hráčům", _handout.bind(handout_title, text)))
	add_child(UITheme.vbox([head, UITheme.para(text, UITheme.SIZE_BODY, UISkin.TEXT)], 2))


func _handout(title: String, text: String) -> void:
	send.emit("dm.send_handout", {"title": title, "text": text, "kind": "read_aloud"})
