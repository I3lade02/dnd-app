# items.gd – vybavení a kouzelné předměty: varianty zbraní a zbrojí ("longsword+1", "plate_armor+mithral"), účinky nošených
# předmětů (gear.wear), jednorázové předměty jako „kouzla“ ("item:potion_of_healing"), svitky ("scroll:fireball")
# a co se smí s inventářem dělat (nasadit, naladit, použít, předat).
# Položka inventáře: {item, qty, equipped?, attuned?}.
class_name Items
extends RefCounted

const MAX_ATTUNED := 3
const RARITY := {"common": "běžný", "uncommon": "neobvyklý", "rare": "vzácný", "very_rare": "velmi vzácný"}
# Kolik předmětů jednoho druhu jde nosit najednou.
const SLOT_MAX := {"ring": 2}
const SLOT_NAMES := {"cloak": "plášť", "boots": "boty", "hands": "rukavice", "neck": "náhrdelník", "head": "hlava", "belt": "opasek",
	"wrists": "nátepníky", "ring": "prsteny", "eyes": "brýle", "held": "v ruce"}

# Kouzelné varianty: id za znakem „+“ → úprava základní zbraně nebo zbroje.
const WEAPON_MODS := {
	"1": {"name": "%s +1", "bonus": 1, "rarity": "uncommon", "desc": "+1 na zásah i zranění."},
	"2": {"name": "%s +2", "bonus": 2, "rarity": "rare", "desc": "+2 na zásah i zranění."},
	"3": {"name": "%s +3", "bonus": 3, "rarity": "very_rare", "desc": "+3 na zásah i zranění."},
	"vicious": {"name": "Vicious %s", "extra": "2d6", "rarity": "rare", "desc": "Zásah dává navíc 2d6 zranění stejného typu."},
	"flame_tongue": {"name": "Flame Tongue (%s)", "extra": "2d6", "extra_type": "fire", "attune": true, "melee": true, "rarity": "rare",
		"desc": "Plamenná čepel: navíc 2d6 ohnivého zranění (plamen počítáme jako stále zapálený)."},
	"frost_brand": {"name": "Frost Brand (%s)", "extra": "1d6", "extra_type": "cold", "attune": true, "resist": ["fire"], "rarity": "very_rare",
		"bases": ["glaive", "greatsword", "longsword", "rapier", "scimitar", "shortsword"], "desc": "Navíc 1d6 mrazivého zranění a rezistence vůči ohni."},
}
const ARMOR_MODS := {
	"1": {"name": "%s +1", "ac": 1, "rarity": "rare", "desc": "+1 k AC."},
	"2": {"name": "%s +2", "ac": 2, "rarity": "very_rare", "desc": "+2 k AC."},
	"mithral": {"name": "Mithral %s", "mithral": true, "rarity": "uncommon", "metal": true, "desc": "Bez nevýhody na Stealth a bez požadavku na Sílu."},
	"adamantine": {"name": "Adamantine %s", "features": ["adamantine"], "rarity": "uncommon", "metal": true, "desc": "Kritický zásah proti tobě je jen obyčejný zásah."},
}


# --- Varianty zbraní a zbrojí ---------------------------------------------------------------

static func base_id(id: String) -> String:
	return id.get_slice("+", 0)


static func variant(base: Dictionary, id: String, kind: String) -> Dictionary:
	# Definice "zbraň+úprava" odvozená ze základu, {} když taková nejde.
	var key := id.get_slice("+", 1)
	var mods: Dictionary = WEAPON_MODS if kind == "weapons" else ARMOR_MODS
	if base.is_empty() or not mods.has(key) or not variant_fits(base, key, kind):
		return {}
	var m: Dictionary = mods[key]
	var out := base.duplicate(true)
	out["id"] = id
	out["base"] = str(base["id"])
	out["name"] = str(m["name"]) % str(base.get("name", base["id"]))
	out["desc"] = str(m["desc"])
	out["rarity"] = str(m["rarity"])
	if str(base.get("category", "")) == "shield" and key.is_valid_int():
		out["rarity"] = ["uncommon", "rare", "very_rare"][int(key) - 1]
	out["magic"] = m
	if bool(m.get("attune", false)):
		out["attune"] = true
	if bool(m.get("mithral", false)):
		out["stealth_disadvantage"] = false
		out["str_req"] = 0
	return out


static func variant_fits(base: Dictionary, key: String, kind: String) -> bool:
	if base.has("base"):
		return false
	if kind == "weapons":
		var m: Dictionary = WEAPON_MODS.get(key, {})
		return not m.is_empty() and (not bool(m.get("melee", false)) or str(base.get("kind", "melee")) == "melee") \
			and (not m.has("bases") or (m["bases"] as Array).has(base["id"]))
	var a: Dictionary = ARMOR_MODS.get(key, {})
	return not a.is_empty() and (not bool(a.get("metal", false)) or (["medium", "heavy"].has(str(base.get("category", ""))) and base["id"] != "hide_armor"))


# --- Předměty použité jako kouzla -------------------------------------------------------------

static func use_spell(db, id: String) -> Dictionary:
	# "item:<předmět>" (lektvar, lahvička kyseliny) nebo "scroll:<kouzlo>"; místo slotu stojí jeden kus z inventáře.
	if id.begins_with("item:"):
		var g: Dictionary = db.get_def("gear", id.substr(5))
		if not g.has("use"):
			return {}
		var s: Dictionary = g["use"].duplicate(true)
		s.merge({"id": id, "name": str(g.get("name", id)), "item": str(g["id"]), "level": 0, "classes": [], "components": [], "desc": str(g.get("desc", "")),
			"concentration": false, "resource_cost": id, "resource_name": str(g.get("name", id))}, true)
		if not s.has("casting_time"):
			s["casting_time"] = "bonus"
		if not s.has("target"):
			s["target"] = {"mode": "creature", "count": 1, "range_ft": 5, "allow": "any"}
		return s
	if id.begins_with("scroll:"):
		var sp: Dictionary = db.get_def("spells", id.substr(7))
		if not scroll_ok(sp):
			return {}
		var c := sp.duplicate(true)
		var lvl := int(sp.get("level", 1))
		c.merge({"id": id, "name": "%s (svitek)" % str(sp["name"]), "item": id, "classes": [], "resource_cost": id, "resource_name": "Svitek: %s" % str(sp["name"]),
			"save_dc": 13 if lvl <= 2 else 15, "attack_bonus": 5 if lvl <= 2 else 7}, true)
		return c
	return {}


static func scroll_ok(sp: Dictionary) -> bool:
	return not sp.is_empty() and int(sp.get("level", 0)) >= 1 and sp.get("classes", []).size() > 0 and not bool(sp.get("monster_action", false)) \
		and not bool(sp.get("rider", false)) and str(sp.get("casting_time", "")) != "reaction"


static func can_read(ch: Dictionary, db, id: String) -> bool:
	# Svitek přečte jen ten, kdo má kouzlo ve svém seznamu a dosáhne na jeho kruh (hod na vyšší kruh řeší DM).
	var sp: Dictionary = db.get_def("spells", id.substr(7))
	var cls: Dictionary = db.klass(str(ch.get("class", "")))
	var sc = cls.get("spellcasting")
	return sc is Dictionary and sp.get("classes", []).has(str(sc.get("list", ""))) \
		and int(sp.get("level", 9)) <= CharacterBuilder.max_spell_level(cls, CharacterBuilder.level_of(ch))


static func usable(ch: Dictionary, db) -> Dictionary:
	# Co z inventáře jde v souboji použít: {id kouzla: počet}.
	var out := {}
	for it in ch.get("inventory", []):
		var item := str(it.get("item", ""))
		var qty := int(it.get("qty", 1))
		if qty <= 0:
			continue
		if item.begins_with("scroll:"):
			if can_read(ch, db, item) and not db.spell(item).is_empty():
				out[item] = int(out.get(item, 0)) + qty
		elif db.get_def("gear", item).has("use"):
			out["item:" + item] = int(out.get("item:" + item, 0)) + qty
	return out


static func inventory_after(inv: Array, resources: Dictionary) -> Array:
	# Po souboji: odečte použité kusy (zdroje "item:…" a "scroll:…").
	var out := inv.duplicate(true)
	for k in resources:
		if not (str(k).begins_with("item:") or str(k).begins_with("scroll:")):
			continue
		var used := int(resources[k].get("max", 0)) - int(resources[k].get("current", 0))
		out = remove(out, str(k).trim_prefix("item:"), used)
	return out


static func count(inv: Array, item: String) -> int:
	var n := 0
	for it in inv:
		if str(it.get("item", "")) == item:
			n += int(it.get("qty", 1))
	return n


static func remove(inv: Array, item: String, qty: int) -> Array:
	var out := inv.duplicate(true)
	for it in out:
		if str(it.get("item", "")) == item and qty > 0:
			var n := mini(qty, int(it.get("qty", 1)))
			it["qty"] = int(it.get("qty", 1)) - n
			qty -= n
	return out.filter(func(x): return int(x.get("qty", 1)) > 0)


static func add(inv: Array, item: String, qty: int) -> Array:
	var out := inv.duplicate(true)
	for it in out:
		if str(it.get("item", "")) == item:
			it["qty"] = int(it.get("qty", 1)) + qty
			return out
	out.append({"item": item, "qty": qty})
	return out


# --- Nošené předměty --------------------------------------------------------------------------

static func def_of(db, item: String) -> Dictionary:
	for d in [db.weapon(item), db.armor(item), db.get_def("gear", item)]:
		if not d.is_empty():
			return d
	return {}


static func slot_of(d: Dictionary) -> String:
	# "armor" | "shield" | místo nošeného předmětu | "" (nenasazuje se).
	if d.has("ac_base") or ["light", "medium", "heavy"].has(str(d.get("category", ""))) and d.has("dex_cap"):
		return "armor"
	if str(d.get("category", "")) == "shield":
		return "shield"
	return str(d.get("wear", {}).get("slot", ""))


static func needs_attune(d: Dictionary) -> bool:
	return bool(d.get("attune", false)) or bool(d.get("wear", {}).get("attune", false))


static func worn(ch: Dictionary, db) -> Dictionary:
	# Součet účinků nošených předmětů. Předmět, který chce naladění, bez něj nic nedělá.
	var fx := {"ac": 0, "ac_unarmored": 0, "saves": 0, "checks": 0, "spell_attack": 0, "bow_damage": 0, "darkvision": 0, "speed_min": 0,
		"set": {}, "skills": {}, "features": [], "resist": []}
	for it in ch.get("inventory", []):
		if int(it.get("qty", 1)) <= 0:
			continue
		var item := str(it.get("item", ""))
		var on := bool(it.get("equipped", false))
		var tuned := bool(it.get("attuned", false))
		if item.contains("+"):
			var v := def_of(db, item)
			if tuned or (on and not needs_attune(v)):
				var m: Dictionary = v.get("magic", {})
				fx["resist"].append_array(m.get("resist", []))
				fx["features"].append_array(m.get("features", []))
			continue
		if not on:
			continue
		var w: Dictionary = db.get_def("gear", item).get("wear", {})
		if w.is_empty() or (bool(w.get("attune", false)) and not tuned):
			continue
		for k in ["ac", "ac_unarmored", "saves", "checks", "spell_attack", "bow_damage", "darkvision"]:
			fx[k] = int(fx[k]) + int(w.get(k, 0))
		fx["speed_min"] = maxi(int(fx["speed_min"]), int(w.get("speed_min", 0)))
		for ab in w.get("set", {}):
			fx["set"][ab] = maxi(int(fx["set"].get(ab, 0)), int(w["set"][ab]))
		for s in w.get("skills", {}):
			fx["skills"][s] = int(fx["skills"].get(s, 0)) + int(w["skills"][s])
		fx["features"].append_array(w.get("features", []))
		fx["resist"].append_array(w.get("resist", []))
	return fx


static func attuned_count(ch: Dictionary) -> int:
	return ch.get("inventory", []).filter(func(it): return bool(it.get("attuned", false)) and int(it.get("qty", 1)) > 0).size()


static func change(ch: Dictionary, db, item: String, op: String) -> Dictionary:
	# op: equip | unequip | attune | unattune. Vrací {ok, reason, character, text}.
	var inv: Array = ch.get("inventory", []).duplicate(true)
	var entry := {}
	for it in inv:
		if str(it.get("item", "")) == item and int(it.get("qty", 1)) > 0:
			entry = it
	if entry.is_empty():
		return _no("Tenhle předmět postava nemá.")
	var d := def_of(db, item)
	var nm := str(db.item_name(item))
	var slot := slot_of(d)
	var text := ""
	match op:
		"equip":
			if slot == "":
				return _no("%s se nenasazuje." % nm)
			var cls: Dictionary = db.klass(str(ch.get("class", "")))
			if (slot == "armor" or slot == "shield") and not CharacterBuilder.armor_proficient(cls, d, ch):
				return _no("Zbroj typu %s neumíš nosit." % str(d.get("category", "")))
			# Místo je plné → sundá se to, co tam bylo.
			var same: Array = inv.filter(func(x): return x != entry and bool(x.get("equipped", false)) and slot_of(def_of(db, str(x.get("item", "")))) == slot)
			while same.size() >= int(SLOT_MAX.get(slot, 1)):
				same.pop_front()["equipped"] = false
			entry["equipped"] = true
			text = "si nasazuje: %s" % nm
		"unequip":
			entry["equipped"] = false
			text = "si sundává: %s" % nm
		"attune":
			if not needs_attune(d):
				return _no("%s naladění nepotřebuje." % nm)
			if bool(entry.get("attuned", false)):
				return _no("Už je naladěný.")
			if attuned_count(ch) >= MAX_ATTUNED:
				return _no("Naladit se jde nejvýš na %d předměty." % MAX_ATTUNED)
			if bool(d.get("wear", {}).get("spellcaster", false)) and not (db.klass(str(ch.get("class", ""))).get("spellcasting") is Dictionary):
				return _no("Tenhle předmět je jen pro sesilatele.")
			entry["attuned"] = true
			text = "se ladí na: %s" % nm
		"unattune":
			entry["attuned"] = false
			text = "ruší naladění: %s" % nm
		_:
			return _no("Neznámá změna.")
	var out := ch.duplicate(true)
	out["inventory"] = inv
	return {"ok": true, "reason": "", "character": out, "text": text}


static func _no(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "character": {}, "text": ""}


static func describe(db, item: String) -> String:
	# Tooltip předmětu: vzácnost, naladění a popis.
	if item.begins_with("val:"):
		return "Cennost, v obchodě za ni dostaneš %s." % Money.text(int(item.get_slice(":", 1)))
	if item.begins_with("scroll:"):
		var sp: Dictionary = db.get_def("spells", item.substr(7))
		return "Svitek, %d. kruh. %s" % [int(sp.get("level", 1)), str(sp.get("desc", ""))]
	var d := def_of(db, item)
	var bits: Array = []
	if d.has("damage"):
		bits.append("%s %s" % [str(d["damage"].get("dice", "")), str(d["damage"].get("type", ""))])
		bits.append_array(d.get("properties", []).map(func(x): return str(x).replace("_", "-")))
	elif d.has("ac_base"):
		var cap = d.get("dex_cap")      # null = bez stropu
		if str(d.get("category", "")) == "shield":
			bits.append("+%d AC" % int(d["ac_base"]))
		else:
			bits.append("AC %d%s" % [int(d["ac_base"]), " + Dex" if cap == null else (" + Dex (nejvýš %d)" % int(cap) if int(cap) > 0 else "")])
		if int(d.get("str_req", 0)) > 0:
			bits.append("síla %d" % int(d["str_req"]))
		if bool(d.get("stealth_disadvantage", false)):
			bits.append("nevýhoda na Stealth")
	if d.has("rarity"):
		bits.append(str(RARITY.get(str(d["rarity"]), d["rarity"])))
	if needs_attune(d):
		bits.append("vyžaduje naladění")
	var slot := str(d.get("wear", {}).get("slot", ""))
	if slot != "":
		bits.append(str(SLOT_NAMES.get(slot, slot)))
	return ", ".join(bits) + ("\n" if bits.size() > 0 and str(d.get("desc", "")) != "" else "") + str(d.get("desc", ""))
