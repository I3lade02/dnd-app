# door_menu.gd – nabídka DM nad ikonou dveří (průzkum i souboj): otevřít / zavřít, zamknout / odemknout,
# odhalit tajné dveře (z tajných se stanou běžné). Vrací parametry pro příkaz `dm.door`.
class_name DoorMenu
extends RefCounted


static func options(wd: Dictionary) -> Array:
	# [[popisek, {state?, kind?}], …]
	var st := str(wd.get("state", "closed"))
	var out: Array = []
	match st:
		"open":
			out.append(["Zavřít", {"state": "closed"}])
			out.append(["Zavřít a zamknout", {"state": "locked"}])
		"locked":
			out.append(["Odemknout", {"state": "closed"}])
			out.append(["Odemknout a otevřít", {"state": "open"}])
		_:
			out.append(["Otevřít", {"state": "open"}])
			out.append(["Zamknout", {"state": "locked"}])
	if str(wd.get("kind", "")) == "secret_door":
		out.append(["Odhalit tajné dveře hráčům", {"kind": "door"}])
	return out


static func open(owner: Control, wd: Dictionary, on_pick: Callable) -> void:
	var opts := options(wd)
	var m := PopupMenu.new()
	var title := "Tajné dveře" if str(wd.get("kind", "")) == "secret_door" else "Dveře"
	var st_name := str({"open": "otevřené", "closed": "zavřené", "locked": "zamčené"}.get(str(wd.get("state", "closed")), ""))
	m.add_separator("%s (%s)" % [title, st_name])
	for i in opts.size():
		m.add_item(str(opts[i][0]), i)
	m.id_pressed.connect(func(id):
		on_pick.call(opts[id][1])
		m.queue_free())
	m.popup_hide.connect(func(): m.queue_free.call_deferred() if is_instance_valid(m) else null)
	owner.add_child(m)
	m.popup(Rect2i(owner.get_global_mouse_position(), Vector2i(10, 10)))


static func view_toggles(grid: GridView, is_dm: bool, allow_player_view: bool = true) -> Array:
	# Přepínače zobrazení mapy: mřížka (každý pro sebe), DM navíc zdi barevně a pohled hráčů.
	var out: Array = []
	out.append(UITheme.chip("Mřížka", grid.show_grid, func(v):
		grid.show_grid = v
		grid.queue_redraw(), "Zobrazit mřížku (jen u tebe)"))
	if is_dm:
		out.append(UITheme.chip("Zdi", grid.show_walls, func(v):
			grid.show_walls = v
			grid.queue_redraw(), "Zdi, dveře, okna a terén barevně (hráči je nevidí)"))
	if is_dm and allow_player_view:
		out.append(UITheme.chip("Pohled hráčů", grid.player_view, func(v):
			grid.player_view = v
			grid.queue_redraw(), "Mlha přesně tak, jak ji vidí hráči"))
	return out
