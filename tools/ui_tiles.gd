# ui_tiles.gd – snímek ukázkové mapy se všemi povrchy, zdivem i skalní stěnou, dveřmi (zavřené, otevřené,
# zamčené, svislé) a dvěma tokeny. Pro kontrolu vzhledu textur (client/theme/tiles):
#   godot --path . --resolution 1600x900 --script res://tools/ui_tiles.gd -- --out=<složka> [--zoom=1.2]
extends SceneTree

const TILES := ["stone", "tiles", "dirt", "rubble", "water", "mud", "brush", "grass", "ice", "wood"]


func _initialize() -> void:
	var out := "user://ui_tiles"
	var zoom := 0.0          # 0 = přizpůsobit oknu
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--zoom="):
			zoom = float(a.substr(7))
	DirAccess.make_dir_recursive_absolute(out)
	var m := sample_map()
	var grid := GridView.new()
	grid.map_override = m
	grid.source = {"map_id": m["id"], "grid": TacticalGrid.data_from_map(m), "creatures": {
		"pc_a": {"id": "pc_a", "name": "Thorin", "side": "party", "portrait": "pc_dwarf_fighter_m", "pos": [3, 3], "hp": 20, "hp_max": 24, "size": "medium"},
		"m_g": {"id": "m_g", "name": "Goblin 1", "side": "enemy", "portrait": "m_goblin_warrior", "pos": [14, 8], "hp": 4, "hp_max": 10, "size": "small"}}}
	root.add_child(grid)
	grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await create_timer(0.3).timeout
	grid.center_map()
	grid._centered_map = m["id"]
	if zoom > 0.0:
		var c := grid.size / 2.0
		grid.cam = c - (c - grid.cam) * zoom / grid.zoom
		grid.zoom = zoom
	grid.sync_from_state()
	await create_timer(0.4).timeout
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out.path_join("tiles_map.png"))
	print("Uloženo: ", out.path_join("tiles_map.png"))
	quit()


static func sample_map() -> Dictionary:
	# 22 × 12: dvě řady místností po pěti površích, mezi nimi zeď se dveřmi; vlevo skalní stěna, jinak zdivo.
	var w := 22
	var h := 12
	var floor_l: Array = []
	var walls_l: Array = []
	for y in h:
		var fr: Array = []
		var wr: Array = []
		for x in w:
			var wall := x == 0 or y == 0 or x == w - 1 or y == h - 1 or y == 6 or (x % 4 == 1 and x > 1 and x < w - 1 and y != 3 and y != 9)
			var t := "stone"
			if x <= 1:
				t = "rock"
				wall = true
			elif not wall:
				var col := clampi((x - 2) / 4, 0, 4)
				t = TILES[col + (5 if y > 6 else 0)]
			elif x < 6:
				t = "rock"
			fr.append(t)
			wr.append(wall)
		floor_l.append(fr)
		walls_l.append(wr)
	# Průchody mezi horní a dolní řadou místností
	var objects: Array = []
	for d in [[3, 6, "closed", false], [7, 6, "open", false], [11, 6, "closed", true], [15, 6, "open", false]]:
		walls_l[d[1]][d[0]] = false
		floor_l[d[1]][d[0]] = "stone"
		objects.append({"id": "door_%d" % d[0], "kind": "door", "cell": [d[0], d[1]], "state": d[2], "locked": d[3]})
	# Svislé dveře v příčce mezi místnostmi
	walls_l[3][17] = false
	objects.append({"id": "door_v", "kind": "door", "cell": [17, 3], "state": "closed", "locked": false})
	return {"id": "tiles_demo", "name": "Ukázka povrchů", "width": w, "height": h, "cell_ft": 5,
		"layers": {"floor": floor_l, "walls": walls_l, "objects": objects}}
