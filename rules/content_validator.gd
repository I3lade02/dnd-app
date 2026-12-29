# content_validator.gd – kontrola obsahu (SRD, homebrew, demo): povinná pole, platné hodnoty a odkazy mezi
# soubory (např. background → feat, povolání → vybavení, encounter → monstrum a mapa).
class_name ContentValidator
extends RefCounted

const MASTERIES := ["cleave", "graze", "nick", "push", "sap", "slow", "topple", "vex"]
const DAMAGE_TYPES := ["acid", "bludgeoning", "cold", "fire", "force", "lightning", "necrotic", "piercing", "poison",
	"psychic", "radiant", "slashing", "thunder"]
const ON_HIT_TYPES := ["add_condition", "save", "push", "hp_max_drain", "next_attack_advantage", "next_attack_disadvantage",
	"ignite", "drain_str", "curse", "speed_zero", "pull", "effect"]
const EFFECT_TYPES := ["hp_max_drain", "remove_curses", "form", "teleport", "hp_max_bonus", "remove_one_of", "preserve_life",
	"attack", "save", "damage", "heal", "temp_hp", "add_condition", "remove_condition", "modifier",
	"push", "next_attack_advantage", "no_opportunity_attacks", "stabilize", "magic_missile",
	"note", "dash", "burst", "heal_half", "dispel", "revive", "end_concentration", "next_attack_disadvantage",
	"summon", "polymorph", "dominate", "restore", "pull", "immune_after"]
const CASTING_TIMES := ["action", "bonus", "reaction", "minute", "hour"]


static func validate_db(db: ContentDB) -> Array:
	var errs: Array = []
	for w in db.all("weapons"):
		_req(errs, "weapons", w, ["id", "name", "category", "kind", "damage", "properties"])
		if not ["simple", "martial"].has(w.get("category", "")):
			errs.append("weapons/%s: neplatná kategorie" % w.get("id"))
		if not ["melee", "ranged"].has(w.get("kind", "")):
			errs.append("weapons/%s: kind musí být melee/ranged" % w.get("id"))
		if not DAMAGE_TYPES.has(w.get("damage", {}).get("type", "")):
			errs.append("weapons/%s: neplatný typ zranění" % w.get("id"))
		if str(w.get("mastery", "")) != "" and not MASTERIES.has(w.get("mastery", "")):
			errs.append("weapons/%s: neplatná mastery" % w.get("id"))
		var props: Array = w.get("properties", [])
		if (w.get("kind", "") == "ranged" or props.has("thrown")) and not w.has("range"):
			errs.append("weapons/%s: chybí range" % w.get("id"))
		if props.has("versatile") and str(w.get("versatile_dice", "")) == "":
			errs.append("weapons/%s: versatile bez versatile_dice" % w.get("id"))
	for a in db.all("armor"):
		_req(errs, "armor", a, ["id", "name", "category", "ac_base"])
		if not ["light", "medium", "heavy", "shield"].has(a.get("category", "")):
			errs.append("armor/%s: neplatná kategorie" % a.get("id"))
	for s in db.all("spells"):
		_req(errs, "spells", s, ["id", "name", "level", "classes", "casting_time", "target", "effects"])
		if not CASTING_TIMES.has(s.get("casting_time", "")):
			errs.append("spells/%s: neplatný casting_time" % s.get("id"))
		for dt in s.get("choose_type", []):
			if not DAMAGE_TYPES.has(dt):
				errs.append("spells/%s: neplatný typ zranění %s" % [s.get("id"), dt])
		_check_effects(errs, "spells/%s" % s.get("id"), s.get("effects", []), not s.get("choose_type", []).is_empty())
		if s.has("zone"):
			if s.get("target", {}).get("mode", "") != "area":
				errs.append("spells/%s: zone jen u oblasti" % s.get("id"))
			if not ["", "heavy", "dark"].has(str(s["zone"].get("obscure", ""))):
				errs.append("spells/%s: neplatné zone.obscure" % s.get("id"))
		var mode: String = s.get("target", {}).get("mode", "")
		if not ["self", "creature", "area", "point"].has(mode):
			errs.append("spells/%s: neplatný target.mode" % s.get("id"))
		if mode == "area" and (not s["target"].has("shape") or not s["target"].has("size_ft")):
			errs.append("spells/%s: oblast bez shape/size_ft" % s.get("id"))
	for m in db.all("monsters"):
		_req(errs, "monsters", m, ["id", "name", "size", "ac", "hp", "speed", "abilities", "cr", "xp", "actions"])
		if m.get("abilities", {}).size() != 6:
			errs.append("monsters/%s: abilities musí mít 6 hodnot" % m.get("id"))
		if not Ability.SIZES.has(m.get("size", "")):
			errs.append("monsters/%s: neplatná velikost" % m.get("id"))
		for act in m.get("actions", []):
			if act.has("to_hit") and act.get("damage", []).is_empty():
				errs.append("monsters/%s/%s: útok bez zranění" % [m.get("id"), act.get("id")])
			for d in act.get("damage", []):
				if not DAMAGE_TYPES.has(d.get("type", "")):
					errs.append("monsters/%s/%s: neplatný typ zranění" % [m.get("id"), act.get("id")])
		# CR 0 má podle SRD 10 XP, nebo 0, když tvor neumí ublížit (Seahorse).
		if int(m.get("xp", 0)) != Ability.xp_for_cr(str(m.get("cr", "0"))) and not (str(m.get("cr", "0")) == "0" and int(m.get("xp", 0)) == 0):
			errs.append("monsters/%s: XP neodpovídá CR" % m.get("id"))
		_check_monster_extras(errs, db, m)
	for c in db.all("classes"):
		_req(errs, "classes", c, ["id", "name", "hit_die", "saves", "skill_choices", "equipment_a", "levels"])
		for ab in c.get("saves", []):
			if not Ability.ABILITIES.has(ab):
				errs.append("classes/%s: neplatná záchrana %s" % [c.get("id"), ab])
		for sk in CharacterBuilder.skill_list(c):
			if not Ability.SKILLS.has(sk):
				errs.append("classes/%s: neznámá dovednost %s" % [c.get("id"), sk])
		_check_items(errs, db, "classes/%s" % c.get("id"), c.get("equipment_a", []))
		for fs in c.get("choices", {}).get("fighting_style", []):
			if db.feat(fs).is_empty():
				errs.append("classes/%s: neznámý fighting style %s" % [c.get("id"), fs])
		_check_class_picks(errs, db, "classes/%s" % c.get("id"), c)
		_check_class_picks(errs, db, "classes/%s/podtřída" % c.get("id"), c.get("subclass", {}))
		var sc = c.get("spellcasting")
		if sc is Dictionary and not Ability.ABILITIES.has(sc.get("ability", "")):
			errs.append("classes/%s: neplatná sesílací vlastnost" % c.get("id"))
	for sp in db.all("species"):
		_req(errs, "species", sp, ["id", "name", "size", "speed"])
		for ln in sp.get("lineages", {}):
			var lsp: Dictionary = sp["lineages"][ln].get("spells", {})
			for ct in sp["lineages"][ln].get("cantrips", []) + lsp.values():
				if db.spell(ct).is_empty():
					errs.append("species/%s: neznámý cantrip %s" % [sp.get("id"), ct])
	for b in db.all("backgrounds"):
		_req(errs, "backgrounds", b, ["id", "name", "abilities", "feat", "skills", "equipment_a"])
		if b.get("abilities", []).size() != 3:
			errs.append("backgrounds/%s: musí mít 3 vlastnosti" % b.get("id"))
		if db.feat(str(b.get("feat", ""))).is_empty():
			errs.append("backgrounds/%s: neznámý feat %s" % [b.get("id"), b.get("feat")])
		for sk in b.get("skills", []):
			if not Ability.SKILLS.has(sk):
				errs.append("backgrounds/%s: neznámá dovednost %s" % [b.get("id"), sk])
		_check_items(errs, db, "backgrounds/%s" % b.get("id"), b.get("equipment_a", []))
	for f in db.all("feats"):
		_req(errs, "feats", f, ["id", "name", "category"])
	return errs


static func _check_class_picks(errs: Array, db: ContentDB, who: String, c: Dictionary) -> void:
	# Volby (picks) a seznamy kouzel povolání/podtřídy: kouzla musí existovat, id voleb nesmí být dvakrát.
	var ids: Array = []
	for src in [c.get("always_spells", {}), c.get("spells", {})]:
		for L in src:
			ids.append_array(src[L])
	ids.append_array(c.get("free_casts", {}).keys())
	for p in c.get("picks", []):
		_req(errs, who, p, ["key", "level", "count", "title"])
		var seen := {}
		for o in p.get("options", []):
			_req(errs, who, o, ["id", "name"])
			if seen.has(o.get("id")):
				errs.append("%s: volba %s je dvakrát" % [who, o.get("id")])
			seen[o.get("id")] = true
			ids.append_array(o.get("at_will", []))
			for L in o.get("spells", {}):
				ids.append_array(o["spells"][L])
	for s in ids:
		if db.spell(str(s)).is_empty():
			errs.append("%s: neznámé kouzlo %s" % [who, s])


static func _check_monster_extras(errs: Array, db: ContentDB, m: Dictionary) -> void:
	# Multiattack, zvláštní akce (dech, pavučina…), kouzla a efekty při zásahu.
	var mid := str(m.get("id", ""))
	var ids: Array = m.get("actions", []).map(func(a): return str(a.get("id", "")))
	for sp in m.get("specials", []):
		var sid := str(sp.get("id", ""))
		ids.append(sid)
		_req(errs, "monsters/%s" % mid, sp, ["id", "name", "casting_time", "target", "effects"])
		if not CASTING_TIMES.has(str(sp.get("casting_time", ""))):
			errs.append("monsters/%s/%s: neplatný casting_time" % [mid, sid])
		if sp.has("recharge") and (int(sp["recharge"]) < 2 or int(sp["recharge"]) > 6):
			errs.append("monsters/%s/%s: recharge musí být 2–6" % [mid, sid])
		_check_effects(errs, "monsters/%s/%s" % [mid, sid], sp.get("effects", []))
	var ms: Dictionary = m.get("spellcasting", {})
	ids.append_array(ms.get("at_will", []))
	ids.append_array(ms.get("per_day", {}).keys())
	for k in ms.get("quick", []) + ms.get("cast_at", {}).keys():
		if not ids.has(str(k)):
			errs.append("monsters/%s: quick/cast_at odkazuje na kouzlo %s, které neumí" % [mid, k])
	for o in m.get("legendary", {}).get("options", []):
		_req(errs, "monsters/%s/legendary" % mid, o, ["id", "name", "text", "kind"])
		if str(o.get("kind", "")) == "attack" and not m.get("actions", []).any(func(x): return str(x.get("id", "")) == str(o.get("attack", ""))):
			errs.append("monsters/%s: legendární akce %s odkazuje na neznámý útok" % [mid, o.get("id")])
		if str(o.get("kind", "")) == "cast" and db.spell(str(o.get("spell", ""))).is_empty():
			errs.append("monsters/%s: legendární akce %s odkazuje na neznámé kouzlo" % [mid, o.get("id")])
	var ma: Dictionary = m.get("multiattack", {})
	if not ma.is_empty():
		if int(ma.get("count", 0)) < 2:
			errs.append("monsters/%s: multiattack.count musí být aspoň 2" % mid)
		for k in ma.get("attacks", {}):
			if not ids.has(str(k)):
				errs.append("monsters/%s: multiattack odkazuje na neznámou akci %s" % [mid, k])
	for act in m.get("actions", []):
		if act.has("recharge") and (int(act["recharge"]) < 2 or int(act["recharge"]) > 6):
			errs.append("monsters/%s/%s: recharge musí být 2–6" % [mid, act.get("id", "")])
		if act.has("charge") and act["charge"].has("then") and not ids.has(str(act["charge"]["then"])):
			errs.append("monsters/%s/%s: charge.then odkazuje na neznámý útok" % [mid, act.get("id", "")])
		if act.has("charge") and (int(act["charge"].get("ft", 0)) < 10 or not act["charge"].has("max_size")):
			errs.append("monsters/%s/%s: charge potřebuje ft a max_size" % [mid, act.get("id", "")])
		for oh in act.get("on_hit", []):
			if not ON_HIT_TYPES.has(str(oh.get("type", ""))):
				errs.append("monsters/%s/%s: neznámý efekt při zásahu %s" % [mid, act.get("id"), oh.get("type")])
			for x in [oh] + oh.get("on_fail", []):
				if str(x.get("type", "")) == "add_condition" and db.get_def("conditions", str(x.get("condition", ""))).is_empty():
					errs.append("monsters/%s/%s: neznámý stav %s" % [mid, act.get("id"), x.get("condition")])
	var sc: Dictionary = m.get("spellcasting", {})
	for s in (sc.get("at_will", []) as Array) + (sc.get("per_day", {}) as Dictionary).keys():
		if db.spell(str(s)).is_empty():
			errs.append("monsters/%s: neznámé kouzlo %s" % [mid, s])


static func validate_demo(db: ContentDB, demo_dir: String = "res://data/demo/") -> Array:
	var errs: Array = []
	var m: Dictionary = MapData.normalize(JsonUtil.load_file(demo_dir + "map_cave1.json", {}))
	errs.append_array(validate_map(m))
	var bg = m.get("background")
	if bg is Dictionary:
		var bytes := FileAccess.get_file_as_bytes(demo_dir + "map_cave1_bg.bin")
		if bytes.is_empty() or AssetStore.sha256_hex(bytes) != bg.get("asset_id"):
			errs.append("demo: obrázek jeskyně chybí nebo nesouhlasí s mapou")
		else:
			var img := AssetStore.load_image(bytes, str(bg.get("mime", "")))
			if img == null or img.get_width() != bg.get("width_px") or img.get_height() != bg.get("height_px"):
				errs.append("demo: neplatný formát nebo rozměry obrázku jeskyně")
	var g := TacticalGrid.from_data(TacticalGrid.data_from_map(m))
	for enc in JsonUtil.load_file(demo_dir + "encounters.json", []):
		errs.append_array(validate_encounter(db, enc, {m.get("id", ""): g}))
	for ch in JsonUtil.load_file(demo_dir + "premade.json", []):
		for e in CharacterBuilder.validate(ch, db):
			errs.append("premade/%s: %s" % [ch.get("id"), e])
	var camp: Dictionary = JsonUtil.load_file(demo_dir + "campaign.json", {})
	_req(errs, "campaign", camp, ["id", "name", "maps", "encounters"])
	return errs


static func validate_map(m: Dictionary) -> Array:
	# Mapa v2 (MapData): rozměr, podklad, mřížka, zdi (druh, stav dveří, souřadnice v mapě), terén, objekty, oblasti.
	var errs: Array = []
	if not MapData.is_v2(m):
		m = MapData.normalize(m)
	_req(errs, "map", m, ["id", "name", "grid", "walls"])
	var mid := str(m.get("id", ""))
	if mid == "" or mid.length() > 64:
		errs.append("map: chybí id nebo je moc dlouhé")
	var w := MapData.cols(m)
	var h := MapData.rows(m)
	if w < 1 or h < 1 or w > MapData.MAX_CELLS or h > MapData.MAX_CELLS:
		errs.append("map/%s: velikost musí být 1–%d × 1–%d políček" % [mid, MapData.MAX_CELLS, MapData.MAX_CELLS])
		return errs
	var g: Dictionary = m.get("grid", {})
	if float(g.get("cell_px", 64.0)) < 8.0 or float(g.get("cell_px", 64.0)) > 2000.0:
		errs.append("map/%s: velikost políčka v obrázku musí být 8–2000 px" % mid)
	var bg = m.get("background")
	if bg != null:
		if not (bg is Dictionary) or not AssetStore.valid_id(str(bg.get("asset_id", ""))):
			errs.append("map/%s: neplatný podklad" % mid)
	var walls: Array = m.get("walls", [])
	if walls.size() > MapData.MAX_WALLS:
		errs.append("map/%s: příliš mnoho zdí (max %d)" % [mid, MapData.MAX_WALLS])
	var ids := {}
	for wd in walls:
		if not (wd is Dictionary):
			errs.append("map/%s: zeď není objekt" % mid)
			break
		var wid := str(wd.get("id", ""))
		if wid == "" or ids.has(wid):
			errs.append("map/%s: zeď bez id nebo duplicitní id %s" % [mid, wid])
			break
		ids[wid] = true
		if not MapData.WALL_KINDS.has(str(wd.get("kind", "wall"))):
			errs.append("map/%s: neznámý druh zdi %s" % [mid, wd.get("kind")])
		if MapData.is_door(wd) and not MapData.DOOR_STATES.has(str(wd.get("state", "closed"))):
			errs.append("map/%s: neplatný stav dveří %s" % [mid, wid])
		for k in ["a", "b"]:
			var p = wd.get(k)
			if not (p is Array) or p.size() != 2 or float(p[0]) < -0.001 or float(p[1]) < -0.001 or float(p[0]) > w + 0.001 or float(p[1]) > h + 0.001:
				errs.append("map/%s: zeď %s má bod mimo mapu" % [mid, wid])
				break
	var reg: Dictionary = m.get("regions", {})
	for k in reg:
		if not MapData.REGION_KINDS.has(str(k)):
			errs.append("map/%s: neznámý terén %s" % [mid, k])
			continue
		for c in reg[k]:
			if not (c is Array) or c.size() != 2 or int(c[0]) < 0 or int(c[1]) < 0 or int(c[0]) >= w or int(c[1]) >= h:
				errs.append("map/%s: terén %s mimo mapu" % [mid, k])
				break
	var lt = m.get("light")
	if lt is Dictionary:
		if not LightMap.AMBIENT.has(str(lt.get("ambient", "bright"))):
			errs.append("map/%s: neznámé okolní světlo" % mid)
		if (lt.get("sources", []) as Array).size() > LightMap.MAX_SOURCES:
			errs.append("map/%s: příliš mnoho světel (max %d)" % [mid, LightMap.MAX_SOURCES])
	var seen := {}
	for o in m.get("objects", []):
		var c2: Array = o.get("cell", [])
		if c2.size() != 2 or int(c2[0]) < 0 or int(c2[1]) < 0 or int(c2[0]) >= w or int(c2[1]) >= h:
			errs.append("map/%s: objekt %s mimo mapu" % [mid, o.get("id")])
		var oid := str(o.get("id", ""))
		if oid == "" or seen.has(oid):
			errs.append("map/%s: objekt bez id nebo duplicitní id %s" % [mid, oid])
		seen[oid] = true
	for a2 in m.get("areas", []):
		for c3 in a2.get("cells", []):
			if not (c3 is Array) or c3.size() != 2 or int(c3[0]) < 0 or int(c3[1]) < 0 or int(c3[0]) >= w or int(c3[1]) >= h:
				errs.append("map/%s: oblast %s má pole mimo mapu" % [mid, a2.get("id")])
				break
	var vis: Dictionary = m.get("vision", {})
	if not ["dynamic", "manual"].has(str(vis.get("mode", "dynamic"))):
		errs.append("map/%s: neznámý režim vidění" % mid)
	return errs


static func validate_encounter(db: ContentDB, enc: Dictionary, grids: Dictionary) -> Array:
	var errs: Array = []
	_req(errs, "encounter", enc, ["id", "name", "map_id", "monsters"])
	var g: TacticalGrid = grids.get(enc.get("map_id", ""))
	if g == null:
		errs.append("encounter/%s: neznámá mapa %s" % [enc.get("id"), enc.get("map_id")])
	for mon in enc.get("monsters", []):
		if db.monster(str(mon.get("monster_id", ""))).is_empty():
			errs.append("encounter/%s: neznámé monstrum %s" % [enc.get("id"), mon.get("monster_id")])
		if g != null and g.is_blocked(TacticalGrid.v2i(mon.get("cell", [0, 0]))):
			errs.append("encounter/%s: %s stojí na nepřístupném poli" % [enc.get("id"), mon.get("name")])
	return errs


static func _req(errs: Array, kind: String, d: Dictionary, fields: Array) -> void:
	for f in fields:
		if not d.has(f):
			errs.append("%s/%s: chybí pole %s" % [kind, d.get("id", "?"), f])


static func check_encounter(en: Dictionary, m: Dictionary, db: ContentDB) -> Array:
	# Encounter z builderu: id, mapa, existující monstra na polích uvnitř mapy, mimo zdi, bez překryvu.
	var errs: Array = []
	if str(en.get("id", "")) == "":
		errs.append("Encounter musí mít id.")
	if str(en.get("name", "")).strip_edges() == "":
		errs.append("Encounter musí mít název.")
	if m.is_empty():
		errs.append("Vyber mapu.")
		return errs
	var w := MapData.cols(m)
	var h := MapData.rows(m)
	var tg := TacticalGrid.from_data(MapData.grid_data(m))
	var used := {}
	var ms: Array = en.get("monsters", [])
	if ms.size() > 60:
		errs.append("Nejvýš 60 monster.")
	for mon in ms:
		var md := db.monster(str(mon.get("monster_id", "")))
		if md.is_empty():
			errs.append("Neznámé monstrum %s." % str(mon.get("monster_id", "")))
			continue
		var cell: Array = mon.get("cell", [])
		if cell.size() != 2:
			errs.append("%s: chybí pole na mapě." % str(mon.get("name", md.get("name", ""))))
			continue
		var x := int(cell[0])
		var y := int(cell[1])
		if x < 0 or y < 0 or x >= w or y >= h:
			errs.append("%s: pole mimo mapu." % str(mon.get("name", "")))
			continue
		for fc in Creature.footprint({"size": str(md.get("size", "medium"))}, Vector2i(x, y)):
			if fc.x >= w or fc.y >= h:
				errs.append("%s: nevejde se na mapu." % str(mon.get("name", "")))
				break
			if tg.is_blocked(fc):
				errs.append("%s: stojí na nepřístupném poli." % str(mon.get("name", "")))
				break
			if used.has(fc):
				errs.append("%s: pole už je obsazené." % str(mon.get("name", "")))
				break
			used[fc] = true
	return errs


static func _check_effects(errs: Array, where: String, effects: Array, chosen: bool = false) -> void:
	# chosen: kouzlo má volitelný typ zranění ("chosen" doplní sesilatel)
	for e in effects:
		var t: String = e.get("type", "")
		if not EFFECT_TYPES.has(t):
			errs.append("%s: neznámý efekt %s" % [where, t])
		if t == "damage" and not DAMAGE_TYPES.has(e.get("damage_type", "")) and not (chosen and e.get("damage_type", "") == "chosen"):
			errs.append("%s: neplatný typ zranění" % where)
		if t == "add_condition" and not Conditions.ALL.has(e.get("condition", "")):
			errs.append("%s: neznámý stav %s" % [where, e.get("condition")])
		for k in ["on_hit", "on_fail", "on_success"]:
			if e.has(k):
				_check_effects(errs, where, e[k], chosen)


static func _check_items(errs: Array, db: ContentDB, where: String, items: Array) -> void:
	for it in items:
		var id: String = str(it.get("item", ""))
		if db.weapon(id).is_empty() and db.armor(id).is_empty() and db.get_def("gear", id).is_empty():
			errs.append("%s: neznámý předmět %s" % [where, id])
