# homebrew.gd – homebrew obsah kampaně (kap. 7.1, M11): monstra, zbraně, zbroje, předměty, kouzla a podtřídy
# (ve v1 text + ruční zdroje). Ukládá se do stavu kampaně (state.homebrew[kind][id]), ne do SRD dat; engine kampaně
# ho vidí jako vrstvu nad SRD (ContentDB.fresh_with_homebrew). Normalizace (doplnění odvozených polí), kontrola
# a dohledání, kde se položka používá (smazání použité položky se odmítne).
class_name Homebrew
extends RefCounted

const SAVED := "homebrew_saved"        # {kind, obj}
const DELETED := "homebrew_deleted"    # {kind, id, name}
const EVENT_TYPES := [SAVED, DELETED]

const KINDS := {"monsters": "Monstra", "weapons": "Zbraně", "armor": "Zbroje", "gear": "Předměty", "spells": "Kouzla",
	"subclasses": "Podtřídy"}
const MAX_PER_KIND := 300
const MAX_JSON := 60000
const WEAPON_PROPERTIES := ["ammunition", "finesse", "heavy", "light", "loading", "reach", "thrown", "two_handed", "versatile"]
const SCHOOLS := ["abjuration", "conjuration", "divination", "enchantment", "evocation", "illusion", "necromancy",
	"transmutation"]
const SUBCLASS_LEVEL := 3


const TRANSLIT := {"á": "a", "č": "c", "ď": "d", "é": "e", "ě": "e", "í": "i", "ň": "n", "ó": "o", "ř": "r", "š": "s",
	"ť": "t", "ú": "u", "ů": "u", "ý": "y", "ž": "z", "ä": "a", "ö": "o", "ü": "u", "ľ": "l", "ĺ": "l", "ŕ": "r", "ô": "o"}


static func new_id(kind: String, name: String, existing: Dictionary) -> String:
	# Id z názvu: „Mlžný vlk“ → hb_mlzny_vlk (unikátní v rámci druhu).
	var slug := ""
	for ch0 in name.to_lower().strip_edges():
		var ch: String = TRANSLIT.get(ch0, ch0)
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			slug += ch
		elif slug != "" and not slug.ends_with("_"):
			slug += "_"
	slug = slug.trim_suffix("_").left(40)
	if slug == "":
		slug = kind.trim_suffix("s")
	var id := "hb_" + slug
	var n := 2
	while existing.has(id):
		id = "hb_%s_%d" % [slug, n]
		n += 1
	return id


static func normalize(kind: String, o: Dictionary) -> Dictionary:
	# Doplní odvozená a chybějící volitelná pole, aby se homebrew choval jako SRD obsah.
	var x := o.duplicate(true)
	x["name"] = str(x.get("name", "")).strip_edges().left(80)
	x["source"] = "homebrew"
	x.erase("homebrew")
	if x.has("portrait") and not (str(x["portrait"]) != "" and CharacterBuilder.valid_portrait(x["portrait"])):
		x.erase("portrait")
	match kind:
		"monsters":
			var cr := str(x.get("cr", "1"))
			x["cr"] = cr
			x["xp"] = Ability.xp_for_cr(cr)
			x["pb"] = Ability.pb_for_cr(cr)
			var ab: Dictionary = x.get("abilities", {})
			for a in Ability.ABILITIES:
				ab[a] = clampi(num(ab.get(a, 10), 10), 1, 30)
			x["abilities"] = ab
			x["initiative"] = num(x.get("initiative"), Ability.mod(int(ab["dex"])))
			var hp: Dictionary = x.get("hp", {})
			x["hp"] = {"avg": maxi(1, num(hp.get("avg"), 1)), "dice": str(hp.get("dice", "")).strip_edges()}
			x["ac"] = num(x.get("ac"), 10)
			var sp: Dictionary = x.get("speed", {})
			var sp2 := {}
			for k in sp:
				if num(sp[k], 0) > 0:
					sp2[k] = num(sp[k], 0)
			if not sp2.has("walk"):
				sp2["walk"] = 0
			x["speed"] = sp2
			for k in ["saves", "skills", "senses"]:
				if not (x.get(k) is Dictionary):
					x[k] = {}
			# Pasivní vnímání: 10 + Perception (dovednost), jinak 10 + mod Moudrosti.
			var perc := num(x["skills"]["perception"], 0) if x["skills"].has("perception") else Ability.mod(int(ab["wis"]))
			x["senses"]["passive_perception"] = 10 + perc
			for k in ["resistances", "vulnerabilities", "immunities", "condition_immunities", "gear", "traits", "features",
					"actions", "bonus_actions", "reactions"]:
				if not (x.get(k) is Array):
					x[k] = []
			x["size"] = str(x.get("size", "medium"))
			x["type"] = str(x.get("type", "monstrosity")).strip_edges()
			x["languages"] = str(x.get("languages", ""))
			var acts: Array = []
			for i in x["actions"].size():
				var a2: Dictionary = x["actions"][i]
				if str(a2.get("id", "")) == "":
					a2["id"] = "a%d" % (i + 1)
				if a2.get("damage") is Array:
					a2["damage"] = (a2["damage"] as Array).filter(func(dm): return dm is Dictionary and str(dm.get("dice", "")).strip_edges() != "")
				acts.append(a2)
			x["actions"] = acts
		"weapons":
			x["properties"] = (x.get("properties", []) as Array).filter(func(p): return WEAPON_PROPERTIES.has(str(p)))
			if not x["properties"].has("versatile"):
				x.erase("versatile_dice")
			if str(x.get("kind", "melee")) != "ranged" and not x["properties"].has("thrown"):
				x.erase("range")
			if str(x.get("mastery", "")) == "":
				x.erase("mastery")
		"spells":
			x["level"] = clampi(num(x.get("level"), 0), 0, 9)
			x["classes"] = (x.get("classes", []) as Array).map(func(c): return str(c))
			for k in ["components"]:
				if not (x.get(k) is Array):
					x[k] = []
			x["concentration"] = bool(x.get("concentration", false))
		"subclasses":
			x["level"] = SUBCLASS_LEVEL
			var feats: Array = []
			for f in x.get("features", []):
				if f is Dictionary and str(f.get("name", "")).strip_edges() != "":
					feats.append({"level": clampi(num(f.get("level"), SUBCLASS_LEVEL), 1, 20), "name": str(f["name"]).strip_edges().left(80),
						"text": str(f.get("text", "")).left(4000)})
			x["features"] = feats
			var res: Array = []
			for r in x.get("resources", []):
				if r is Dictionary and str(r.get("name", "")).strip_edges() != "":
					var rid := str(r.get("id", ""))
					if rid == "":
						rid = new_id("res", str(r["name"]), {})
					var mx = r.get("max", 1)
					res.append({"id": rid, "name": str(r["name"]).strip_edges().left(60),
						"max": "pb" if str(mx) == "pb" else clampi(num(mx, 1), 1, 20),
						"recharge": "short" if str(r.get("recharge", "long")) == "short" else "long"})
			x["resources"] = res
			x["description"] = str(x.get("description", "")).left(8000)
	return x


static func num(v: Variant, fallback: int) -> int:
	# Číslo od klienta: cokoli jiného (null, slovník…) nahradí výchozí hodnota.
	return int(v) if v is int or v is float or v is bool or v is String else fallback


static func validate(kind: String, o: Dictionary, db: ContentDB) -> Array:
	var errs: Array = []
	if not KINDS.has(kind):
		return ["Neznámý druh homebrew."]
	var id := str(o.get("id", ""))
	if not id.begins_with("hb_") or id.length() > 64:
		errs.append("Id musí začínat „hb_“.")
	for ch in id:
		if not ((ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_"):
			errs.append("Id smí obsahovat jen a–z, 0–9 a _.")
			break
	if str(o.get("name", "")) == "":
		errs.append("Chybí název.")
	if JSON.stringify(o).length() > MAX_JSON:
		errs.append("Položka je příliš velká.")
	match kind:
		"monsters":
			if not Ability.CR_LIST.has(str(o.get("cr", ""))):
				errs.append("Neplatné CR.")
			if int(o.get("ac", 0)) < 1 or int(o.get("ac", 0)) > 30:
				errs.append("AC musí být 1–30.")
			if int(o.get("hp", {}).get("avg", 0)) < 1 or int(o.get("hp", {}).get("avg", 0)) > 1000:
				errs.append("HP musí být 1–1000.")
			var hd := str(o.get("hp", {}).get("dice", ""))
			if hd != "" and not Dice.is_valid(hd):
				errs.append("Neplatné kostky HP „%s“." % hd)
			for a in o.get("actions", []):
				if str(a.get("name", "")).strip_edges() == "":
					errs.append("Akce musí mít název.")
				for d in a.get("damage", []):
					if not Dice.is_valid(str(d.get("dice", ""))):
						errs.append("%s: neplatné kostky „%s“." % [str(a.get("name", "")), str(d.get("dice", ""))])
		"weapons":
			if not Dice.is_valid(str(o.get("damage", {}).get("dice", ""))):
				errs.append("Neplatné kostky zranění.")
			if o.has("versatile_dice") and not Dice.is_valid(str(o["versatile_dice"])):
				errs.append("Neplatné kostky (obouručně).")
		"spells":
			for c in o.get("classes", []):
				if db.klass(str(c)).is_empty():
					errs.append("Neznámé povolání %s." % str(c))
			if str(o.get("school", "")) != "" and not SCHOOLS.has(str(o.get("school", ""))):
				errs.append("Neznámá škola magie.")
			_check_dice(errs, o.get("effects", []))
			var up = o.get("upcast", {})
			if up is Dictionary and up.has("dice_per_level") and not Dice.is_valid(str(up["dice_per_level"])):
				errs.append("Neplatné kostky za vyšší slot.")
		"subclasses":
			if db.klass(str(o.get("class", ""))).is_empty():
				errs.append("Neznámé povolání.")
			var seen := {}
			for r in o.get("resources", []):
				if seen.has(str(r.get("id", ""))):
					errs.append("Zdroj %s je dvakrát." % str(r.get("name", "")))
				seen[str(r.get("id", ""))] = true
	if errs.is_empty() and kind != "subclasses":
		# Stejná kontrola jako u SRD obsahu (povinná pole, typy zranění, efekty…).
		var t := ContentDB.new()
		t.tables[kind] = {id: o}
		for e in ContentValidator.validate_db(t):
			if str(e).begins_with(kind + "/" + id):
				errs.append(str(e).trim_prefix(kind + "/" + id + ": ").trim_prefix(kind + "/" + id + "/"))
	return errs


static func _check_dice(errs: Array, effects: Array) -> void:
	for e in effects:
		if not (e is Dictionary):
			errs.append("Efekt musí být objekt.")
			continue
		if e.has("dice") and not Dice.is_valid(str(e["dice"])):
			errs.append("Neplatné kostky „%s“ v efektu." % str(e["dice"]))
		for k in ["on_hit", "on_fail", "on_success"]:
			if e.get(k) is Array:
				_check_dice(errs, e[k])


static func usage(s: Dictionary, kind: String, id: String) -> Array:
	# Kde se položka používá (jména) – takovou položku nelze smazat.
	var out: Array = []
	match kind:
		"monsters":
			for eid in s.get("encounters", {}):
				var en: Dictionary = s["encounters"][eid]
				for m in en.get("monsters", []):
					if str(m.get("monster_id", "")) == id:
						out.append("encounter " + str(en.get("name", eid)))
						break
		"weapons", "armor", "gear":
			for chid in s.get("characters", {}):
				var ch: Dictionary = s["characters"][chid]
				for it in ch.get("inventory", []):
					if str(it.get("item", "")) == id:
						out.append("postava " + str(ch.get("name", chid)))
						break
		"spells":
			for chid in s.get("characters", {}):
				var ch2: Dictionary = s["characters"][chid]
				for k in ["spellbook", "prepared", "cantrips", "spells"]:
					if ch2.get(k, []) is Array and ch2.get(k, []).has(id):
						out.append("postava " + str(ch2.get("name", chid)))
						break
		"subclasses":
			for chid in s.get("characters", {}):
				if str(s["characters"][chid].get("subclass", "")) == id:
					out.append("postava " + str(s["characters"][chid].get("name", chid)))
	return out


static func apply(s: Dictionary, t: String, d: Dictionary) -> void:
	if not s.has("homebrew") or not (s["homebrew"] is Dictionary):
		s["homebrew"] = {}
	var kind := str(d.get("kind", ""))
	if not s["homebrew"].has(kind):
		s["homebrew"][kind] = {}
	match t:
		SAVED:
			var o: Dictionary = d.get("obj", {})
			s["homebrew"][kind][str(o.get("id", ""))] = o.duplicate(true)
		DELETED:
			s["homebrew"][kind].erase(str(d.get("id", "")))
