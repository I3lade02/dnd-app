# companions.gd – společníci postavy: familiár (Find Familiar, Wild Companion, Pact of the Chain), oř z Find Steed a spojenci,
# které přidá DM. Na kartě postavy je seznam `companions` [{id, kind, monster_id, name, form, level, hp, dead, away}];
# do souboje jdou jako samostatní tvorové na straně družiny a ovládá je hráč, kterému postava patří.
class_name Companions
extends RefCounted

const FAMILIARS := ["bat", "cat", "frog", "hawk", "lizard", "octopus", "owl", "rat", "raven", "spider", "weasel"]
const CHAIN := ["imp", "pseudodragon", "quasit", "skeleton", "sphinx_of_wonder", "sprite", "venomous_snake"]
const STEED := "otherworldly_steed"
const FORMS := {"celestial": ["Celestial", "radiant", "healing_touch"], "fey": ["Fey", "psychic", "fey_step"], "fiend": ["Fiend", "necrotic", "fell_glare"]}
const KIND_NAMES := {"familiar": "Familiár", "steed": "Oř", "ally": "Spojenec"}
const MAX := 6


static func list(ch: Dictionary) -> Array:
	return ch.get("companions", []) if ch.get("companions") is Array else []


static func find(ch: Dictionary, id: String) -> Dictionary:
	for k in list(ch):
		if str(k.get("id", "")) == id:
			return k
	return {}


static func creature_id(char_id: String, id: String) -> String:
	return "co_%s_%s" % [char_id, id]


static func present(k: Dictionary) -> bool:
	return not bool(k.get("dead", false)) and not bool(k.get("away", false))


static func knows(ch: Dictionary, d: Dictionary, spell_id: String) -> bool:
	# Kouzelník umí rituál rovnou z knihy, ostatní musí mít kouzlo připravené (nebo z invokace, linie…).
	return d.get("spells", []).has(spell_id) or ch.get("spellbook", []).has(spell_id)


static func options(ch: Dictionary, db: ContentDB) -> Array:
	# Co si hráč může přivolat sám: [{kind, monster_id, name}].
	var out: Array = []
	var d := CharacterBuilder.derive(ch, db)
	if knows(ch, d, "find_familiar") or d.get("features", []).has("wild_companion"):
		var ids: Array = FAMILIARS.duplicate()
		for m in db.all("monsters"):
			if str(m.get("cr", "")) == "0" and str(m.get("type", "")) == "beast" and not ids.has(m["id"]):
				ids.append(m["id"])
		if d.get("features", []).has("pact_of_the_chain"):
			ids = CHAIN + ids
		for id in ids:
			if not db.monster(id).is_empty():
				out.append({"kind": "familiar", "monster_id": id, "name": str(db.monster(id).get("name", id))})
	if knows(ch, d, "find_steed"):
		out.append({"kind": "steed", "monster_id": STEED, "name": "Otherworldly Steed"})
	return out


static func hp_max(ch: Dictionary, k: Dictionary, db: ContentDB) -> int:
	if str(k.get("monster_id", "")) == STEED:
		return 5 + 10 * _level(k)
	return int(db.monster(str(k.get("monster_id", ""))).get("hp", {}).get("avg", 1))


static func _level(k: Dictionary) -> int:
	return clampi(int(k.get("level", 2)), 2, 9)


static func make(ch: Dictionary, k: Dictionary, db: ContentDB) -> Dictionary:
	# Tvor do souboje. {} = neznámé monstrum (třeba smazaný homebrew).
	var mid := str(k.get("monster_id", ""))
	var c := db.monster_to_creature(mid, creature_id(str(ch.get("id", "")), str(k.get("id", ""))), str(k.get("name", "")))
	if c.is_empty():
		return c
	c["side"] = "party"
	c["controller"] = str(ch.get("owner_user_id", "")) if str(ch.get("owner_user_id", "")) != "" else "dm"
	c["companion_of"] = str(ch.get("id", ""))
	c["companion_id"] = str(k.get("id", ""))
	c["token_color"] = str(ch.get("token_color", ""))
	var d := CharacterBuilder.derive(ch, db)
	match str(k.get("kind", "")):
		"familiar":
			# Familiár je duch v podobě zvířete a sám neútočí. S Pact of the Chain smí útočit místo jednoho útoku pána.
			c["creature_type"] = str(k.get("form", "fey")) if FORMS.has(str(k.get("form", "fey"))) else "fey"
			if d.get("features", []).has("pact_of_the_chain"):
				c["traits_text"].append({"id": "chain", "name": "Pact of the Chain",
					"text": "Útočí jen reakcí, když se jeho pán vzdá jednoho svého útoku (hlídá hráč)."})
			else:
				c["features"].append("no_attacks")
				c["attacks"] = []
				c.erase("multiattack")
				c["attacks_per_action"] = 1
		"steed":
			var lvl := _level(k)
			var f: Array = FORMS.get(str(k.get("form", "celestial")), FORMS["celestial"])
			var sc: Dictionary = d.get("spellcasting", {})
			c["creature_type"] = str(f[0]).to_lower()
			c["ac"] = 10 + lvl
			c["hp_max"] = 5 + 10 * lvl
			c["hp"] = c["hp_max"]
			c["pb"] = int(d.get("pb", 2))
			c["spellcasting"] = {"ability": "wis", "mod": lvl, "dc": int(sc.get("dc", 10)), "attack": int(sc.get("attack", 2))}
			for a in c["attacks"]:
				a["to_hit"] = int(sc.get("attack", 2))
				a["damage"] = [{"dice": "1d8", "bonus": lvl, "type": str(f[1])}]
			c["spells"] = c["spells"].filter(func(s): return str(s).ends_with(":" + str(f[2])))
			for r in c["resources"].keys():
				if r != str(f[2]):
					c["resources"].erase(r)
	if int(k.get("hp", -1)) >= 0:
		c["hp"] = clampi(int(k["hp"]), 0, int(c["hp_max"]))
	return c


static func after_combat(ch: Dictionary, creatures: Array) -> Dictionary:
	# HP společníků po souboji zpátky na kartu; kdo klesl na 0, zmizel (lze ho vyvolat znovu).
	var out := ch.duplicate(true)
	for c in creatures:
		if str(c.get("companion_of", "")) != str(ch.get("id", "")):
			continue
		var k := find(out, str(c.get("companion_id", "")))
		if k.is_empty():
			continue
		k["hp"] = int(c.get("hp", 0))
		if Creature.is_dead(c) or int(c.get("hp", 0)) <= 0:
			k["dead"] = true
			k["hp"] = 0
	return out


static func after_long_rest(ch: Dictionary) -> void:
	for k in list(ch):
		if not bool(k.get("dead", false)):
			k.erase("hp")
