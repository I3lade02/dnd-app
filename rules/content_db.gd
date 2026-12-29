# content_db.gd – obsah hry z JSON (SRD 5.2.1 v data/srd/ + homebrew kampaně), vyhledávání podle id
# a převod statblocku monstra na runtime tvora.
class_name ContentDB
extends RefCounted

const SRD_DIR := "res://data/srd/"
const KINDS := ["classes", "species", "backgrounds", "feats", "weapons", "armor", "spells", "monsters", "conditions", "skills", "gear"]

var tables: Dictionary = {}  # kind -> {id: def}
var _derived: Dictionary = {}  # id -> odvozená definice ("longsword+1", "item:potion_of_healing", "scroll:sleep")

static var _default: ContentDB = null


static func load_default() -> ContentDB:
	# Sdílená instance SRD obsahu (načte se jednou).
	if _default == null:
		_default = ContentDB.new()
		_default.load_dir(SRD_DIR)
	return _default


static func fresh_with_homebrew(homebrew: Dictionary) -> ContentDB:
	var db := ContentDB.new()
	var base := load_default()
	for k in base.tables:
		db.tables[k] = base.tables[k].duplicate()
	db.merge(homebrew)
	return db


func rebase(homebrew: Dictionary) -> void:
	# Obsah = SRD + daný homebrew (na místě: obrazovky si drží odkaz na tuto instanci).
	var base := load_default()
	_derived = {}
	tables = {}
	for k in base.tables:
		tables[k] = base.tables[k].duplicate()
	merge(homebrew)


func load_dir(dir: String) -> void:
	for kind in KINDS:
		var arr = JsonUtil.load_file(dir + kind + ".json", [])
		var t := {}
		if arr is Array:
			for item in arr:
				if item is Dictionary and item.has("id"):
					t[item["id"]] = item
		tables[kind] = t
	for mid in tables.get("monsters", {}):
		_register_specials(tables["monsters"][mid])


func _register_specials(m: Dictionary) -> void:
	# Zvláštní akce monstra (dech, pavučina, řev…) se řeší stejně jako kouzla: definice "<monstrum>:<akce>" s vlastním DC
	# a zdrojem místo slotu. V nabídkách kouzel se neukazují (viz all).
	for sp in m.get("specials", []):
		var s: Dictionary = sp.duplicate(true)
		s["id"] = "%s:%s" % [m["id"], sp.get("id", "")]
		s["monster_action"] = true
		s["level"] = 0
		s["classes"] = []
		if sp.has("recharge") or sp.has("uses"):
			s["resource_cost"] = str(sp.get("id", ""))
			s["resource_name"] = str(sp.get("name", ""))
		tables["spells"][s["id"]] = s


func merge(homebrew: Dictionary) -> void:
	# homebrew: {kind: [defs]} – přepíše/doplní SRD.
	_derived = {}
	for kind in homebrew:
		if not tables.has(kind):
			tables[kind] = {}
		var items = homebrew[kind]
		if items is Array:
			for item in items:
				if item is Dictionary and item.has("id"):
					var it: Dictionary = item.duplicate(true)
					it["homebrew"] = true
					tables[kind][it["id"]] = it
					if kind == "monsters":
						_register_specials(it)
		elif items is Dictionary:
			for id in items:
				var it2: Dictionary = items[id].duplicate(true)
				it2["id"] = id
				it2["homebrew"] = true
				tables[kind][id] = it2
				if kind == "monsters":
					_register_specials(it2)


func get_def(kind: String, id: String) -> Dictionary:
	return tables.get(kind, {}).get(id, {})


func all(kind: String) -> Array:
	var arr: Array = tables.get(kind, {}).values()
	if kind == "spells":
		arr = arr.filter(func(x): return not bool(x.get("monster_action", false)))
	elif kind == "monsters":
		arr = arr.filter(func(x): return not bool(x.get("summon", false)))      # přivolané bytosti (oř) jen jako společníci
	arr.sort_custom(func(a, b): return str(a.get("name", a.get("id", ""))) < str(b.get("name", b.get("id", ""))))
	return arr


func spell(id: String) -> Dictionary:
	if id.begins_with("item:") or id.begins_with("scroll:"):
		return _derive(id, func(): return Items.use_spell(self, id))
	return get_def("spells", id)


func weapon(id: String) -> Dictionary:
	return get_def("weapons", id) if not id.contains("+") else _derive(id, func(): return Items.variant(get_def("weapons", Items.base_id(id)), id, "weapons"))


func armor(id: String) -> Dictionary:
	return get_def("armor", id) if not id.contains("+") else _derive(id + "|a", func(): return Items.variant(get_def("armor", Items.base_id(id)), id, "armor"))


func _derive(key: String, make: Callable) -> Dictionary:
	# Odvozené definice se počítají jednou; do tabulek (a tedy do nabídek) se nepřidávají.
	if not _derived.has(key):
		_derived[key] = make.call()
	return _derived[key]


func monster(id: String) -> Dictionary:
	return get_def("monsters", id)


func klass(id: String) -> Dictionary:
	return get_def("classes", id)


func species_def(id: String) -> Dictionary:
	return get_def("species", id)


func background(id: String) -> Dictionary:
	return get_def("backgrounds", id)


func feat(id: String) -> Dictionary:
	return get_def("feats", id)


func item_name(id: String) -> String:
	if id.begins_with("val:"):
		return id.get_slice(":", 2)      # cennost z kořisti, viz Loot
	if id.begins_with("scroll:"):
		return "Svitek: " + str(get_def("spells", id.substr(7)).get("name", id.substr(7)))
	if id.contains("+"):
		for d0 in [weapon(id), armor(id)]:
			if not d0.is_empty():
				return str(d0["name"])
	for kind in ["weapons", "armor", "gear"]:
		var d := get_def(kind, id)
		if not d.is_empty():
			return str(d.get("name", id))
	return id.capitalize()


func spells_for_class(class_list: String, level: int) -> Array:
	var out: Array = []
	for s in all("spells"):
		if s.get("classes", []).has(class_list) and int(s.get("level", 0)) == level:
			out.append(s)
	return out


# --- Monstrum → tvor -------------------------------------------------------------

static func split_damage(expr: String) -> Dictionary:
	# "1d6+2" -> {dice: "1d6", bonus: 2}
	var p := Dice.parse(expr)
	var dice_parts: Array = []
	for t in p["terms"]:
		dice_parts.append(("-" if int(t["sign"]) < 0 else "") + "%dd%d" % [int(t["count"]), int(t["sides"])])
	return {"dice": "+".join(dice_parts).replace("+-", "-"), "bonus": int(p["mod"])}


func monster_to_creature(mid: String, cid: String, display_name: String = "", use_avg_hp: bool = true, dice: Dice = null) -> Dictionary:
	var m := monster(mid)
	if m.is_empty():
		return {}
	var c := Creature.blank(cid, display_name if display_name != "" else str(m.get("name", mid)))
	c["kind"] = "monster"
	c["side"] = "enemy"
	c["controller"] = "dm"
	c["monster_id"] = mid
	# Portrét (veřejný – monster_id hráči nedostanou): homebrew může mít vlastní, jinak podle id monstra.
	var por := str(m.get("portrait", ""))
	c["portrait"] = por if CharacterBuilder.valid_portrait(por) else "m_" + mid
	c["size"] = str(m.get("size", "medium"))
	c["creature_type"] = str(m.get("type", "humanoid")).split(" ")[0].to_lower()
	var hp := int(m.get("hp", {}).get("avg", 1))
	if not use_avg_hp and dice != null and str(m.get("hp", {}).get("dice", "")) != "":
		hp = maxi(1, dice.roll_expr(str(m["hp"]["dice"]))["total"])
	c["hp"] = hp
	c["hp_max"] = hp
	c["ac"] = int(m.get("ac", 10))
	c["abilities"] = m.get("abilities", c["abilities"]).duplicate()
	c["pb"] = int(m.get("pb", Ability.pb_for_cr(str(m.get("cr", "0")))))
	c["cr"] = str(m.get("cr", "0"))
	c["xp"] = int(m.get("xp", Ability.xp_for_cr(m.get("cr", "0"))))
	# Mřížka je rovinná: létající tvor se pohybuje svou rychlejší rychlostí.
	c["speed"] = maxi(int(m.get("speed", {}).get("walk", 30)), int(m.get("speed", {}).get("fly", 0)))
	c["initiative_bonus"] = int(m.get("initiative", Creature.amod(c, "dex")))
	var sb := {}
	for ab in Ability.ABILITIES:
		sb[ab] = Creature.amod(c, ab)
	for ab in m.get("saves", {}):
		sb[ab] = int(m["saves"][ab])
	c["save_bonus"] = sb
	var sk := {}
	for skill in Ability.SKILLS:
		sk[skill] = Creature.amod(c, Ability.SKILLS[skill])
	for skill in m.get("skills", {}):
		sk[skill] = int(m["skills"][skill])
	c["skill_bonus"] = sk
	c["resist"] = m.get("resistances", []).duplicate()
	c["vuln"] = m.get("vulnerabilities", []).duplicate()
	c["immune"] = m.get("immunities", []).duplicate()
	c["cond_immune"] = m.get("condition_immunities", []).duplicate()
	c["features"] = m.get("features", []).duplicate()
	var attacks: Array = []
	var recharge := {}
	for a in m.get("actions", []):
		var kind: String = str(a.get("kind", ""))
		if not kind.ends_with("weapon") and not kind.ends_with("spell"):
			continue
		var parts: Array = []
		for d in a.get("damage", []):
			var sd := split_damage(str(d.get("dice", "")))
			parts.append({"dice": sd["dice"], "bonus": sd["bonus"], "type": d.get("type", "bludgeoning")})
		var atk := {"id": a.get("id", ""), "name": a.get("name", ""), "kind": "melee" if kind.begins_with("melee") else "ranged",
			"to_hit": int(a.get("to_hit", 0)), "reach": int(a.get("reach_ft", 5)), "range": a.get("range", [int(a.get("reach_ft", 5)), int(a.get("reach_ft", 5))]),
			"damage": parts, "properties": a.get("properties", []).duplicate(), "mastery": "", "weapon_id": "",
			"source": "natural", "bonus_if_advantage": a.get("bonus_if_advantage", []).duplicate(true),
			"on_hit": a.get("on_hit", []).duplicate(true), "ability_mod": 0}
		if a.has("charge"):
			atk["charge"] = a["charge"].duplicate(true)      # rozběh: {ft, damage[], max_size, prone, then?: útok navíc}
			for cd in atk["charge"].get("damage", []):
				cd.merge(split_damage(str(cd.get("dice", ""))), true)
		for db_key in ["damage_bloodied", "damage_vs_bloodied"]:      # hejno pod polovinou HP | cíl pod polovinou HP
			if a.has(db_key):
				atk[db_key] = a[db_key].map(func(x):
					var sx := split_damage(str(x.get("dice", "")))
					return {"dice": sx["dice"], "bonus": sx["bonus"], "type": x.get("type", "bludgeoning")})
		if a.has("recharge"):
			atk["uses_res"] = str(a["id"])
			c["resources"][str(a["id"])] = {"max": 1, "current": 1, "name": str(a.get("name", ""))}
			recharge[str(a["id"])] = int(a["recharge"])
		attacks.append(atk)
	c["attacks"] = attacks
	c["bonus_actions"] = m.get("bonus_actions", []).duplicate(true)
	var tt: Array = []
	for sn in ["darkvision", "blindsight", "truesight"]:
		if int(m.get("senses", {}).get(sn, 0)) > 0:
			c[sn] = int(m["senses"][sn])
	var ma: Dictionary = m.get("multiattack", {})
	if not ma.is_empty():
		c["multiattack"] = {"count": int(ma.get("count", 1)), "attacks": ma.get("attacks", {}).duplicate()}
		c["attacks_per_action"] = int(ma.get("count", 1))
		tt.append({"id": "multiattack", "name": "Multiattack", "text": str(ma.get("text", ""))})
	for ra in m.get("reactions", []):
		if str(ra.get("id", "")) == "parry":
			c["parry"] = int(ra.get("value", 2))
		tt.append(ra)
	if m.has("regeneration"):
		c["regeneration"] = m["regeneration"].duplicate(true)
	for du in m.get("day_uses", {}):
		c["resources"][str(du)] = {"max": int(m["day_uses"][du]), "current": int(m["day_uses"][du])}
	# Zvláštní akce a kouzla ze statblocku
	var spl: Array = []
	for sx in m.get("specials", []):
		if bool(sx.get("legendary", false)):
			continue      # jen jako legendární akce, ve svém tahu ji nenabízí
		spl.append("%s:%s" % [mid, sx.get("id", "")])
		if sx.has("recharge") or sx.has("uses"):
			var n := int(sx.get("uses", 1))
			c["resources"][str(sx["id"])] = {"max": n, "current": n, "name": str(sx.get("name", ""))}
		if sx.has("recharge"):
			recharge[str(sx["id"])] = int(sx["recharge"])
	if not recharge.is_empty():
		c["recharge"] = recharge
	var msc: Dictionary = m.get("spellcasting", {})
	if not msc.is_empty():
		var sab := str(msc.get("ability", "wis"))
		var smod := Ability.mod(int(c["abilities"].get(sab, 10)))
		c["spellcasting"] = {"ability": sab, "mod": smod, "dc": int(msc.get("dc", 8 + smod + int(c["pb"]))),
			"attack": int(msc.get("attack", smod + int(c["pb"])))}
		for s1 in msc.get("at_will", []):
			spl.append(str(s1))
		c["at_will"] = msc.get("at_will", []).duplicate()
		c["cast_at"] = msc.get("cast_at", {}).duplicate()      # „level 4 version“: na jakém kruhu tvor kouzlo sesílá
		c["quick"] = msc.get("quick", []).duplicate()      # kouzla, která umí bonusovou akcí
		for s2 in msc.get("per_day", {}):
			spl.append(str(s2))
			c["free_casts"][str(s2)] = {"max": int(msc["per_day"][s2]), "current": int(msc["per_day"][s2])}
	c["spells"] = spl
	# Vlastnosti ze statblocku, které engine hlídá sám (viz monster_traits.gd a legendary.gd).
	for tk in ["absorb", "hit_back", "stench", "end_aura", "gaze", "legendary"]:
		if m.has(tk):
			c[tk] = m[tk].duplicate(true)
	if m.has("legendary"):
		var ln := int(m["legendary"].get("uses", 3))
		c["resources"]["legendary"] = {"max": ln, "current": ln, "name": "Legendární akce"}
		tt.append({"id": "legendary", "name": "Legendární akce (%d za kolo)" % ln, "text": "Po tahu jiného tvora: " + "; ".join(m["legendary"].get("options", []).map(func(x): return "%s – %s" % [x.get("name", ""), x.get("text", "")]))})
	for pk in m.get("pools", {}):      # zásoby, které hlídá engine (hlavy hydry)
		c["resources"][str(pk)] = {"max": int(m["pools"][pk]["max"]), "current": int(m["pools"][pk]["max"]), "grows": true, "name": str(m["pools"][pk].get("name", pk))}
	for sc0 in m.get("start_conditions", []):
		c["conditions"].append({"id": str(sc0), "source": cid, "ends": {"type": "long"}, "tag": "innate"})
	for t in m.get("traits", []):
		tt.append(t)
	c["traits_text"] = tt
	return c
