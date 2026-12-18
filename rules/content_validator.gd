# content_validator.gd – kontrola obsahu (SRD, homebrew, demo): povinná pole, platné hodnoty a odkazy mezi
# soubory (např. background → feat, povolání → vybavení, encounter → monstrum a mapa).
class_name ContentValidator
extends RefCounted

const MASTERIES := ["cleave", "graze", "nick", "push", "sap", "slow", "topple", "vex"]
const DAMAGE_TYPES := ["acid", "bludgeoning", "cold", "fire", "force", "lightning", "necrotic", "piercing", "poison",
	"psychic", "radiant", "slashing", "thunder"]
const EFFECT_TYPES := ["teleport", "hp_max_bonus", "remove_one_of", "preserve_life",
	"attack", "save", "damage", "heal", "temp_hp", "add_condition", "remove_condition", "modifier",
	"push", "next_attack_advantage", "no_opportunity_attacks", "stabilize", "magic_missile"]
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
		_check_effects(errs, "spells/%s" % s.get("id"), s.get("effects", []))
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
		if int(m.get("xp", 0)) != Ability.xp_for_cr(str(m.get("cr", "0"))):
			errs.append("monsters/%s: XP neodpovídá CR" % m.get("id"))
	for c in db.all("classes"):
		_req(errs, "classes", c, ["id", "name", "hit_die", "saves", "skill_choices", "equipment_a", "levels"])
		for ab in c.get("saves", []):
			if not Ability.ABILITIES.has(ab):
				errs.append("classes/%s: neplatná záchrana %s" % [c.get("id"), ab])
		for sk in c.get("skill_choices", {}).get("from", []):
			if not Ability.SKILLS.has(sk):
				errs.append("classes/%s: neznámá dovednost %s" % [c.get("id"), sk])
		_check_items(errs, db, "classes/%s" % c.get("id"), c.get("equipment_a", []))
		for fs in c.get("choices", {}).get("fighting_style", []):
			if db.feat(fs).is_empty():
				errs.append("classes/%s: neznámý fighting style %s" % [c.get("id"), fs])
		var sc = c.get("spellcasting")
		if sc is Dictionary and not Ability.ABILITIES.has(sc.get("ability", "")):
			errs.append("classes/%s: neplatná sesílací vlastnost" % c.get("id"))
	for sp in db.all("species"):
		_req(errs, "species", sp, ["id", "name", "size", "speed"])
		for ln in sp.get("lineages", {}):
			for ct in sp["lineages"][ln].get("cantrips", []):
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


static func validate_demo(db: ContentDB, demo_dir: String = "res://data/demo/") -> Array:
	var errs: Array = []
	var m: Dictionary = JsonUtil.load_file(demo_dir + "map_cave1.json", {})
	errs.append_array(validate_map(m))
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
	var errs: Array = []
	_req(errs, "map", m, ["id", "name", "width", "height", "layers"])
	var w := int(m.get("width", 0))
	var h := int(m.get("height", 0))
	if w < 1 or h < 1 or w > 120 or h > 120:
		errs.append("map/%s: velikost musí být 1–120 × 1–120" % m.get("id"))
		return errs
	var layers: Dictionary = m.get("layers", {})
	for ln in ["floor", "walls"]:
		var l: Array = layers.get(ln, [])
		if l.size() != h:
			errs.append("map/%s: vrstva %s má %d řádků místo %d" % [m.get("id"), ln, l.size(), h])
		for row in l:
			if row.size() != w:
				errs.append("map/%s: řádek vrstvy %s má špatnou délku" % [m.get("id"), ln])
				break
	for o in layers.get("objects", []):
		var c: Array = o.get("cell", [])
		if c.size() != 2 or int(c[0]) < 0 or int(c[1]) < 0 or int(c[0]) >= w or int(c[1]) >= h:
			errs.append("map/%s: objekt %s mimo mapu" % [m.get("id"), o.get("id")])
	var seen := {}
	for o2 in layers.get("objects", []):
		var oid := str(o2.get("id", ""))
		if oid == "" or seen.has(oid):
			errs.append("map/%s: objekt bez id nebo duplicitní id %s" % [m.get("id"), oid])
		seen[oid] = true
	for a in m.get("areas", []):
		for c2 in a.get("cells", []):
			if not (c2 is Array) or c2.size() != 2 or int(c2[0]) < 0 or int(c2[1]) < 0 or int(c2[0]) >= w or int(c2[1]) >= h:
				errs.append("map/%s: oblast %s má pole mimo mapu" % [m.get("id"), a.get("id")])
				break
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
			errs.append("encounter/%s: %s stojí ve zdi" % [enc.get("id"), mon.get("name")])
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
	var w := int(m.get("width", 0))
	var h := int(m.get("height", 0))
	var walls: Array = m.get("layers", {}).get("walls", [])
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
			if fc.y < walls.size() and fc.x < walls[fc.y].size() and bool(walls[fc.y][fc.x]):
				errs.append("%s: stojí ve zdi." % str(mon.get("name", "")))
				break
			if used.has(fc):
				errs.append("%s: pole už je obsazené." % str(mon.get("name", "")))
				break
			used[fc] = true
	return errs


static func _check_effects(errs: Array, where: String, effects: Array) -> void:
	for e in effects:
		var t: String = e.get("type", "")
		if not EFFECT_TYPES.has(t):
			errs.append("%s: neznámý efekt %s" % [where, t])
		if t == "damage" and not DAMAGE_TYPES.has(e.get("damage_type", "")):
			errs.append("%s: neplatný typ zranění" % where)
		if t == "add_condition" and not Conditions.ALL.has(e.get("condition", "")):
			errs.append("%s: neznámý stav %s" % [where, e.get("condition")])
		for k in ["on_hit", "on_fail", "on_success"]:
			if e.has(k):
				_check_effects(errs, where, e[k])


static func _check_items(errs: Array, db: ContentDB, where: String, items: Array) -> void:
	for it in items:
		var id: String = str(it.get("item", ""))
		if db.weapon(id).is_empty() and db.armor(id).is_empty() and db.get_def("gear", id).is_empty():
			errs.append("%s: neznámý předmět %s" % [where, id])
