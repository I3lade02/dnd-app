# ambush_gen.gd – setkání na cestě jako hotový souboj: malá mapa okolí (MapGen, obrázek kreslí MapPainter), nepřátelé uprostřed, družina na stezce.
class_name AmbushGen
extends RefCounted


static func make(event: Dictionary, size: int, seed_value: int, db: ContentDB) -> Dictionary:
	# event = setkání z Travel.encounter_check. Vrací {gen, map, encounter} (map bez obrázku).
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_value
	var gen := MapGen.make("forest", "small", seed_value, {"ambient": "dark" if bool(event.get("night", false)) else "bright"})
	MapGen.dress_all(gen, rnd)
	var ids: Array = event["monsters"]
	var sizes: Array = ids.map(func(m): return Creature.size_cells({"size": str(db.monster(m).get("size", "medium"))}))
	# Nejprostornější mýtina, na kterou se všichni vejdou
	var rooms: Array = gen["rooms"].duplicate()
	rooms.sort_custom(func(a, b): return a["cells"].size() > b["cells"].size())
	var room: Dictionary = rooms[0]
	var at := MapGen.spots(gen, int(room["id"]), sizes, rnd)
	for r in rooms:
		var try := MapGen.spots(gen, int(r["id"]), sizes, rnd)
		if not try.has(null):
			room = r
			at = try
			break
	var uid := "t%d_%d" % [int(Time.get_unix_time_from_system()), seed_value % 1000]
	var where := str(Travel.terrain(str(event.get("terrain", "p")))["name"])
	var map: Dictionary = gen["map"].duplicate(true)
	map["id"] = "map_" + uid
	map["name"] = "Na cestě (%s%s)" % [where, ", noc" if bool(event.get("night", false)) else ""]
	if bool(event.get("night", false)):
		map["light"]["ambient"] = "dark"
	var mons: Array = []
	var seen := {}
	for i in ids.size():
		if at[i] == null:
			continue
		seen[ids[i]] = int(seen.get(ids[i], 0)) + 1
		var nm := str(db.monster(ids[i]).get("name", ids[i]))
		mons.append({"monster_id": ids[i], "cell": [at[i].x, at[i].y], "name": "%s %d" % [nm, seen[ids[i]]] if ids.count(ids[i]) > 1 else nm, "hidden": false})
	var cells := MapGen.approach(gen, int(room["id"]), maxi(4, size + 2)).map(func(c): return [c.x, c.y])
	return {"gen": gen, "map": map, "encounter": {"id": "enc_" + uid, "name": "Setkání na cestě", "map_id": map["id"], "monsters": mons, "party_cells": cells,
		"notes": "Potkali se na %d stop." % int(event.get("dist_ft", 60))}}
