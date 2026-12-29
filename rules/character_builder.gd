# character_builder.gd – tvorba postavy podle pravidel 2024 (povolání → původ → vlastnosti → dovednosti →
# vybavení → kouzla), validace voleb, odvozené hodnoty (HP, AC, útoky, DC…) a převod na tvora do souboje.
#
# Volby (choices): {name, class, species, background, lineage, size, ability_method, base_abilities{},
#   rolled[], background_bonus{}, skills[], extra_skill, keen_senses, expertise[], fighting_style,
#   weapon_masteries[], cantrips[], prepared[], spellbook[], mi_cantrips[], mi_spell, origin_feat,
#   skilled_skills[], divine_order, picks{klíč: [volby]} (invokace, metamagie, kořist lovce… – viz „picks“
#   v classes.json), asi{} (součet všech zvýšení vlastností), level}
class_name CharacterBuilder
extends RefCounted

const REST_NAMES := {"prepared": "Připravená kouzla", "cantrips": "Cantripy", "weapon_masteries": "Weapon Mastery", "pick:land": "Krajina kruhu",
	"pick:hunters_prey": "Hunter's Prey", "pick:defensive_tactics": "Defensive Tactics", "pick:fiendish_resilience": "Fiendish Resilience"}
const STANDARD_ARRAY := [15, 14, 13, 12, 10, 8]
const MAX_LEVEL := 10   # úrovně 1–10 (data povolání a podtříd)
const MAX_SPELL_CIRCLE := 5   # nejvyšší kruh kouzel, který jde na téhle úrovni sesílat
const SCHOLAR_SKILLS := ["arcana", "history", "investigation", "medicine", "nature", "religion"]
const CHANNEL_DIVINITY_ACTIONS := ["divine_spark_heal", "divine_spark_harm", "turn_undead"]
const POINT_COST := {8: 0, 9: 1, 10: 2, 11: 3, 12: 4, 13: 5, 14: 7, 15: 9}


static func point_buy_cost(abilities: Dictionary) -> int:
	var total := 0
	for ab in Ability.ABILITIES:
		var v := int(abilities.get(ab, 8))
		if not POINT_COST.has(v):
			return 999
		total += int(POINT_COST[v])
	return total


static func at_level(d: Dictionary, lvl: int, default_value = 0):
	# Hodnota s nejvyšším klíčem ≤ úroveň: {"1": 2, "5": 3} → na 4. úrovni 2.
	var best := 0
	var out = default_value
	for k in d:
		if int(k) <= lvl and int(k) >= best:
			best = int(k)
			out = d[k]
	return out


# --- Volby povolání z dat („picks“) ---------------------------------------------------------

static func picked(ch: Dictionary, key: String) -> Array:
	var v = ch.get("picks", {}).get(key, []) if ch.get("picks", {}) is Dictionary else []
	return v if v is Array else []


static func has_pick(ch: Dictionary, id: String) -> bool:
	if str(ch.get("fighting_style", "")) == id:
		return true
	var p = ch.get("picks", {})
	if p is Dictionary:
		for k in p:
			if p[k] is Array and p[k].has(id):
				return true
	return false


static func pick_defs(ch: Dictionary, db: ContentDB) -> Array:
	# Volby, které má postava na své úrovni udělat; každá má navíc "need" (kolik).
	var lvl := level_of(ch)
	var defs: Array = (db.klass(str(ch.get("class", ""))).get("picks", []) as Array).duplicate()
	var subc := subclass_of(ch, db)
	if lvl >= int(subc.get("level", 99)) and not bool(subc.get("homebrew", false)):
		defs.append_array(subc.get("picks", []))
	var out: Array = []
	for p in defs:
		var need := int(at_level(p.get("count", {}), lvl, 0))
		if need <= 0 or lvl < int(p.get("level", 1)) or (p.has("if_feature") and not has_pick(ch, str(p["if_feature"]))):
			continue
		var q: Dictionary = p.duplicate()
		q["need"] = need
		out.append(q)
	return out


static func pick_options(ch: Dictionary, db: ContentDB, p: Dictionary) -> Array:
	# Možnosti volby [{id, name, desc}], které postava smí vybrat (úroveň, předpoklady, dovednosti, které ještě nemá).
	var out: Array = []
	var from := str(p.get("from", "options"))
	match from.get_slice(":", 0):
		"spells":
			# Magical Discoveries: cantrip nebo kouzlo kruhu, na který má postava slot, z vyjmenovaných seznamů.
			var top := max_spell_level(db.klass(str(ch.get("class", ""))), level_of(ch))
			var lists := from.get_slice(":", 1).split(",")
			for s in db.all("spells"):
				if int(s.get("level", 0)) <= top and Array(lists).any(func(l): return s.get("classes", []).has(l)):
					out.append({"id": s["id"], "name": str(s.get("name", "")), "desc": str(s.get("desc", ""))})
		"skills", "class_skills":
			var tmp := ch.duplicate(true)
			if tmp.get("picks", {}) is Dictionary:
				tmp["picks"].erase(p["key"])
			var have := proficient_skills(tmp, db)
			for s in (skill_list(db.klass(str(ch.get("class", "")))) if from == "class_skills" else Ability.SKILLS.keys()):
				if not have.has(s):
					out.append({"id": s, "name": str(Ability.SKILL_NAMES.get(s, s)), "desc": ""})
		"cantrips", "rituals":
			var arg := from.get_slice(":", 1)
			for s in db.all("spells"):
				var ok: bool = int(s.get("level", 0)) == 0 and (arg == "any" or s.get("classes", []).has(arg)) if from.begins_with("cantrips") \
					else int(s.get("level", 0)) == int(arg) and bool(s.get("ritual", false))
				if ok and s.get("classes", []).size() > 0:
					out.append({"id": s["id"], "name": str(s.get("name", "")), "desc": str(s.get("desc", ""))})
		_:
			for o in p.get("options", []):
				if level_of(ch) < int(o.get("level", 1)):
					continue
				if o.has("requires") and not has_pick(ch, str(o["requires"])):
					continue
				if str(o["id"]) == str(ch.get("fighting_style", "-")):
					continue      # druhý Fighting Style musí být jiný
				if o.has("requires_spell") and not ch.get("cantrips", []).has(o["requires_spell"]) and not has_pick(ch, str(o["requires_spell"])):
					continue
				out.append(o)
	return out


static func pick_errors(ch: Dictionary, db: ContentDB) -> Array:
	var errs: Array = []
	for p in pick_defs(ch, db):
		var opts := pick_options(ch, db, p).map(func(o): return str(o["id"]))
		var got := picked(ch, str(p["key"]))
		var need := mini(int(p["need"]), opts.size())
		if got.size() != need:
			errs.append("%s: vyber %d." % [str(p.get("title", p["key"])), need])
		var seen := {}
		for x in got:
			if not opts.has(str(x)) or seen.has(x):
				errs.append("%s: volba %s nejde (předpoklad, úroveň nebo dvakrát)." % [str(p.get("title", p["key"])), str(x)])
			seen[x] = true
	return errs


static func skill_list(cls: Dictionary) -> Array:
	var f = cls.get("skill_choices", {}).get("from", [])
	return f if f is Array else Ability.SKILLS.keys()


static func expertise_need(cls: Dictionary, lvl: int) -> int:
	return int(at_level(cls.get("expertise", {}), lvl, 0))


static func mastery_need(cls: Dictionary, lvl: int) -> int:
	return int(at_level(cls.get("weapon_mastery", {}), lvl, 0))


static func cantrip_need(ch: Dictionary, db: ContentDB) -> int:
	var sc = db.klass(str(ch.get("class", ""))).get("spellcasting")
	if not (sc is Dictionary):
		return 0
	var n := int(at_level(sc.get("cantrips", {}), level_of(ch), 0))
	if n > 0 and (str(ch.get("divine_order", "")) == "thaumaturge" or has_pick(ch, "primal_order_magician")):
		n += 1
	return n


static func asi_count(cls: Dictionary, lvl: int) -> int:
	# Kolikrát už povolání dostalo zvýšení vlastností (4. a 8. úroveň, Fighter i 6., Rogue i 10.).
	var n := 0
	for L in cls.get("levels", {}):
		if int(L) <= lvl and (cls["levels"][L].get("features", []) as Array).has("asi"):
			n += 1
	return n


static func subclass_features(subc: Dictionary, lvl: int) -> Array:
	# Schopnosti podtřídy z dat do dané úrovně (homebrew podtřída má vlastní seznam s texty).
	if bool(subc.get("homebrew", false)) or lvl < int(subc.get("level", 99)):
		return []
	var out: Array = (subc.get("features", []) as Array).duplicate()
	for L in subc.get("levels", {}):
		if int(L) <= lvl:
			out.append_array(subc["levels"][L].get("features", []))
	return out


static func spell_pool(ch: Dictionary, db: ContentDB) -> Array:
	# Kouzla, ze kterých si postava vybírá připravená (kruhy, na které má sloty). Magical Secrets přidá další seznamy.
	var cls := db.klass(str(ch.get("class", "")))
	var sc = cls.get("spellcasting")
	if not (sc is Dictionary):
		return []
	var lvl := level_of(ch)
	var lists: Array = [str(sc.get("list", ""))]
	if str(ch.get("class", "")) == "bard" and lvl >= 10:
		lists.append_array(["cleric", "druid", "wizard"])
	var out: Array = []
	for L in range(1, max_spell_level(cls, lvl) + 1):
		for l in lists:
			for s in db.spells_for_class(l, L):
				if not out.has(s["id"]):
					out.append(s["id"])
	return out


static func fighting_style_options(cls: Dictionary, lvl: int) -> Array:
	return cls.get("choices", {}).get("fighting_style", []) if lvl >= int(cls.get("fighting_style_level", 1)) else []


static func lineage_of(c: Dictionary, sp: Dictionary) -> Dictionary:
	var ls: Dictionary = sp.get("lineages", {})
	return ls.get(str(c.get("lineage", "")), ls.get(str(sp.get("default_lineage", "")), {}))


static func always_prepared(ch: Dictionary, db: ContentDB) -> Array:
	# Kouzla, která má postava vždy připravená (povolání, podtřída, kruh druida) – do limitu se nepočítají.
	var lvl := level_of(ch)
	var srcs: Array = [db.klass(str(ch.get("class", ""))).get("always_spells", {})]
	var subc := subclass_of(ch, db)
	if lvl >= int(subc.get("level", 99)):
		srcs.append(subc.get("spells", {}))
	for p in pick_defs(ch, db):
		if str(p.get("from", "")).begins_with("spells:"):
			srcs.append({"1": picked(ch, str(p["key"]))})
		for o in p.get("options", []):
			if picked(ch, str(p["key"])).has(o["id"]):
				srcs.append(o.get("spells", {}))
	var out: Array = []
	for src in srcs:
		for L in src:
			if int(L) <= lvl:
				for s in src[L]:
					if not out.has(s) and not db.spell(str(s)).is_empty():
						out.append(s)
	return out


static func with_level_changes(old: Dictionary, changes: Dictionary, db: ContentDB) -> Dictionary:
	# Postava po postupu na další úroveň s novými volbami (server i náhled v dialogu). Zvýšení vlastností se přičte
	# k uloženým hodnotám, aby zůstaly případné ruční úpravy DM.
	var ch: Dictionary = old.duplicate(true)
	ch["level"] = level_of(old) + 1
	for k in changes:
		ch[k] = changes[k].duplicate(true) if changes[k] is Array or changes[k] is Dictionary else changes[k]
	if ch.get("abilities", {}) is Dictionary and not ch.get("abilities", {}).is_empty() and ch.get("asi", {}) is Dictionary:
		for ab in Ability.ABILITIES:
			var delta := int(ch.get("asi", {}).get(ab, 0)) - int(old.get("asi", {}).get(ab, 0))
			ch["abilities"][ab] = mini(maxi(20, int(old["abilities"].get(ab, 10))), int(old["abilities"].get(ab, 10)) + delta)
	var feats: Array = ch.get("feats", []).duplicate()
	for f in all_feats(ch, db):
		if not feats.has(f):
			feats.append(f)
	ch["feats"] = feats
	return ch


# --- Změny po dlouhém odpočinku ---------------------------------------------------------------

static func rest_changes(ch: Dictionary, db: ContentDB) -> Dictionary:
	# Co smí postava po dlouhém odpočinku změnit a kolik položek: {prepared, cantrips, weapon_masteries, "pick:klíč"}.
	var cls := db.klass(str(ch.get("class", "")))
	var rc: Dictionary = cls.get("rest_change", {})
	var out := {}
	if bool(ch.get("rest_short", false)):
		return {"prepared": 1}      # Memorize Spell: po krátkém odpočinku jedno kouzlo
	for k in rc:
		var key := str(k)
		var has := false
		if key.begins_with("pick:"):
			has = pick_defs(ch, db).any(func(p): return "pick:" + str(p["key"]) == key)
		elif key == "weapon_masteries":
			has = mastery_need(cls, level_of(ch)) > 0
		else:
			has = ch.get(key, []) is Array and ch.get(key, []).size() > 0
		if has:
			out[key] = int(rc[k])
	return out


static func rest_value(ch: Dictionary, key: String) -> Array:
	if key.begins_with("pick:"):
		return picked(ch, key.substr(5)).duplicate()
	var v = ch.get(key, [])
	return v.duplicate() if v is Array else []


static func with_rest_changes(old: Dictionary, changes: Dictionary, db: ContentDB) -> Dictionary:
	# Postava s novou přípravou; bere jen to, co se po odpočinku měnit smí.
	var ch: Dictionary = old.duplicate(true)
	for key in rest_changes(old, db):
		if not (changes.get(key) is Array):
			continue
		var v: Array = changes[key].map(func(x): return str(x))
		if key.begins_with("pick:"):
			if not (ch.get("picks") is Dictionary):
				ch["picks"] = {}
			ch["picks"][key.substr(5)] = v
		else:
			ch[key] = v
	return ch


static func rest_change_errors(old: Dictionary, new: Dictionary, db: ContentDB) -> Array:
	# Pravidla počtu změn + běžná kontrola postavy (chyby, které měla už předtím, změnu neblokují).
	var errs: Array = []
	var lim := rest_changes(old, db)
	for key in lim:
		var before := rest_value(old, key)
		var fresh := rest_value(new, key).filter(func(x): return not before.has(x)).size()
		if fresh > int(lim[key]):
			errs.append("%s: po odpočinku jde vyměnit jen %d." % [str(REST_NAMES.get(key, key)), int(lim[key])])
	var known := validate(old, db)
	errs.append_array(validate(new, db).filter(func(e): return not known.has(e)))
	return errs


static func validate(ch: Dictionary, db: ContentDB) -> Array:
	# Vrátí seznam chyb (česky); prázdný = v pořádku.
	var errs: Array = []
	if str(ch.get("name", "")).strip_edges() == "":
		errs.append("Postava musí mít jméno.")
	var cls := db.klass(str(ch.get("class", "")))
	var sp := db.species_def(str(ch.get("species", "")))
	var bg := db.background(str(ch.get("background", "")))
	if cls.is_empty():
		errs.append("Vyber povolání.")
	if sp.is_empty():
		errs.append("Vyber druh.")
	if bg.is_empty():
		errs.append("Vyber původ (background).")
	if cls.is_empty() or sp.is_empty() or bg.is_empty():
		return errs
	if level_of(ch) > MAX_LEVEL:
		errs.append("Nejvyšší úroveň je %d." % MAX_LEVEL)
		return errs
	# Vlastnosti
	var base: Dictionary = ch.get("base_abilities", {})
	var vals: Array = []
	for ab in Ability.ABILITIES:
		if not base.has(ab):
			errs.append("Chybí hodnota vlastnosti %s." % ab.to_upper())
			return errs
		vals.append(int(base[ab]))
	vals.sort()
	match str(ch.get("ability_method", "standard_array")):
		"standard_array":
			var sa := STANDARD_ARRAY.duplicate()
			sa.sort()
			if vals != sa:
				errs.append("Standardní sada musí být přesně 15, 14, 13, 12, 10, 8.")
		"point_buy":
			var cost := point_buy_cost(base)
			if cost > 27:
				errs.append("Point buy: utraceno %d z 27 bodů (hodnoty 8–15)." % cost)
		"roll":
			var rolled: Array = ch.get("rolled", []).duplicate()
			rolled.sort()
			if rolled.size() != 6 or vals != rolled:
				errs.append("Hodnoty musí odpovídat hodům 4d6 ze serveru.")
		_:
			errs.append("Neznámá metoda vlastností.")
	# Bonus z backgroundu: +2/+1 nebo +1/+1/+1 mezi třemi uvedenými, max 20.
	var bb: Dictionary = ch.get("background_bonus", {})
	var allowed: Array = bg.get("abilities", [])
	var amounts: Array = []
	for ab in bb:
		if not allowed.has(ab):
			errs.append("Bonus z původu lze dát jen do %s." % ", ".join(allowed).to_upper())
		amounts.append(int(bb[ab]))
	amounts.sort()
	if amounts != [1, 2] and amounts != [1, 1, 1]:
		errs.append("Bonus z původu: +2 a +1, nebo +1/+1/+1.")
	var asi: Dictionary = ch.get("asi", {}) if ch.get("asi", {}) is Dictionary else {}
	for ab in Ability.ABILITIES:
		if int(base.get(ab, 10)) + int(bb.get(ab, 0)) + int(asi.get(ab, 0)) > 20:
			errs.append("Vlastnost nesmí přesáhnout 20.")
	var asi_sum := 0
	var asi_n := asi_count(cls, level_of(ch))
	for ab in asi:
		asi_sum += int(asi[ab])
		if not Ability.ABILITIES.has(ab) or int(asi[ab]) < 0 or int(asi[ab]) > 2 * asi_n:
			errs.append("Zvýšení vlastností: pokaždé +2 jedné, nebo +1 dvěma.")
	if asi_sum != 2 * asi_n:
		errs.append("Zvýšení vlastností: rozděl celkem %d bodů (2 za každé)." % (2 * asi_n) if asi_n > 0 else "Zvýšení vlastností je až na 4. úrovni.")
	# Dovednosti
	var picks: Array = ch.get("skills", [])
	var sc: Dictionary = cls.get("skill_choices", {})
	if picks.size() != int(sc.get("count", 0)):
		errs.append("Vyber dovednosti povolání (%d)." % int(sc.get("count", 0)))
	for s in picks:
		if not skill_list(cls).has(s):
			errs.append("Dovednost %s není na seznamu povolání." % s)
		if bg.get("skills", []).has(s):
			errs.append("Dovednost %s už dává původ – vyber jinou." % s)
	var dup := {}
	for s in picks:
		if dup.has(s):
			errs.append("Dovednost vybrána dvakrát.")
		dup[s] = true
	var prof := proficient_skills(ch, db)
	if str(ch.get("species", "")) == "human":
		var ex: String = str(ch.get("extra_skill", ""))
		if ex == "" or not Ability.SKILLS.has(ex):
			errs.append("Human: vyber dovednost navíc (Skillful).")
	if str(ch.get("species", "")) == "elf":
		if not sp.get("keen_senses", []).has(str(ch.get("keen_senses", ""))):
			errs.append("Elf: Keen Senses – vyber Insight, Perception nebo Survival.")
	if sp.has("lineages") and str(ch.get("lineage", "")) != "" and not sp["lineages"].has(str(ch["lineage"])):
		errs.append("Neznámá linie druhu.")
	errs.append_array(pick_errors(ch, db))
	# Expertise
	var exp_n := expertise_need(cls, level_of(ch))
	var expv: Array = ch.get("expertise", [])
	if expv.size() != exp_n:
		if exp_n > 0:
			errs.append("Vyber dovednosti pro Expertise (%d)." % exp_n)
	for s in expv:
		if not prof.has(s):
			errs.append("Expertise jen pro dovednosti, které ovládáš.")
	# Featy a styly
	var fso := fighting_style_options(cls, level_of(ch))
	if fso.size() > 0 and not fso.has(str(ch.get("fighting_style", ""))):
		errs.append("%s: vyber Fighting Style." % str(cls.get("name", "")))
	if str(ch.get("species", "")) == "human":
		var of: String = str(ch.get("origin_feat", ""))
		var fd := db.feat(of)
		if fd.is_empty() or str(fd.get("category", "")) != "origin":
			errs.append("Human: vyber origin feat (Versatile).")
		elif of == bg.get("feat", "") and of != "skilled":
			errs.append("Tento feat už máš z původu.")
	if all_feats(ch, db).has("skilled"):
		if ch.get("skilled_skills", []).size() != 3:
			errs.append("Skilled: vyber 3 dovednosti.")
	var wm_n := mastery_need(cls, level_of(ch))
	if wm_n > 0 and ch.get("weapon_masteries", []).size() != wm_n:
		errs.append("Vyber zbraně pro Weapon Mastery (%d)." % wm_n)
	for w in ch.get("weapon_masteries", []):
		var wd := db.weapon(str(w))
		if wd.is_empty():
			errs.append("Neznámá zbraň pro mastery: %s" % w)
		elif not weapon_proficient(cls, wd, ch):
			errs.append("Mastery jen u zbraní, které ovládáš: %s" % w)
	# Kouzla
	var sc2 = cls.get("spellcasting")
	if sc2 is Dictionary:
		var lvl := str(level_of(ch))
		var need_c := cantrip_need(ch, db)
		var need_p := int(sc2.get("prepared", {}).get(lvl, 0))
		var list: String = sc2.get("list", "")
		var avail_c := db.spells_for_class(list, 0).size()
		var cantrips: Array = ch.get("cantrips", [])
		if cantrips.size() != mini(need_c, avail_c):
			errs.append("Vyber cantripy (%d)." % mini(need_c, avail_c))
		for s in cantrips:
			var sd := db.spell(str(s))
			if sd.is_empty() or int(sd.get("level", 0)) != 0 or not sd.get("classes", []).has(list):
				errs.append("Neplatný cantrip: %s" % s)
		var prepared: Array = ch.get("prepared", [])
		var pool := spell_pool(ch, db)
		if str(ch.get("class", "")) == "wizard":
			var book: Array = ch.get("spellbook", [])
			var need_book := mini(spellbook_size(cls, level_of(ch), subclass_of(ch, db)) + copied_spells(ch).size(), pool.size())
			if book.size() != need_book:
				errs.append("Vyber kouzla do knihy (%d)." % need_book)
			for s in book:
				if not pool.has(s):
					errs.append("Kouzlo %s do knihy nepatří (kruh / seznam)." % s)
			pool = book
		if prepared.size() != mini(need_p, pool.size()):
			errs.append("Vyber připravená kouzla (%d)." % mini(need_p, pool.size()))
		for s in prepared:
			if not pool.has(s):
				errs.append("Kouzlo %s nelze připravit." % s)
	if str(ch.get("class", "")) == "wizard" and level_of(ch) >= 2:
		var sch := str(ch.get("scholar", ""))
		if not SCHOLAR_SKILLS.has(sch) or not prof.has(sch):
			errs.append("Scholar: vyber dovednost (Arcana, History, Investigation, Medicine, Nature, Religion), kterou ovládáš.")
		elif ch.get("expertise", []).has(sch):
			errs.append("Scholar: tuto dovednost už máš jako Expertise.")
	var subid := str(ch.get("subclass", ""))
	if subid != "":
		var hsc := db.get_def("subclasses", subid)
		if hsc.is_empty() or str(hsc.get("class", "")) != str(ch.get("class", "")):
			errs.append("Neznámá podtřída pro toto povolání.")
	if str(ch.get("class", "")) == "cleric" and not ["protector", "thaumaturge"].has(str(ch.get("divine_order", ""))):
		errs.append("Cleric: vyber Divine Order.")
	# Magic Initiate
	var mi := magic_initiate_def(ch, db)
	if not mi.is_empty():
		var mic: Array = ch.get("mi_cantrips", [])
		var list2: String = mi.get("list", "")
		var avail2 := db.spells_for_class(list2, 0).size()
		if mic.size() != mini(2, avail2):
			errs.append("Magic Initiate: vyber 2 cantripy.")
		for s in mic:
			var sd2 := db.spell(str(s))
			if sd2.is_empty() or int(sd2.get("level", 0)) != 0 or not sd2.get("classes", []).has(list2):
				errs.append("Magic Initiate: neplatný cantrip %s." % s)
		var mis := db.spell(str(ch.get("mi_spell", "")))
		if mis.is_empty() or int(mis.get("level", 0)) != 1 or not mis.get("classes", []).has(list2):
			errs.append("Magic Initiate: vyber kouzlo 1. kruhu.")
	return errs


static func spellbook_size(cls: Dictionary, level: int, subc = null) -> int:
	# Wizard: 6 kouzel na 1. úrovni, +2 za každou další; Evoker (úr. 3) +2 evokační zdarma a +1 za každý nový kruh.
	var sc = cls.get("spellcasting")
	if not (sc is Dictionary) or not sc.has("spellbook"):
		return 0
	var n := int(sc.get("spellbook", 6)) + 2 * (level - 1)
	if not (subc is Dictionary):
		subc = cls.get("subclass", {})
	if subclass_features(subc, level).has("evocation_savant"):
		n += 2 + int((level - int(subc.get("level", 3))) / 2)
	return n


static func copied_spells(ch: Dictionary) -> Array:
	# Kouzla opsaná ze svitků – do knihy patří navíc k těm z postupu na úroveň.
	var v = ch.get("copied_spells", [])
	return v if v is Array else []


static func subclass_of(c: Dictionary, db: ContentDB) -> Dictionary:
	# Podtřída postavy: homebrew (c.subclass, stejné povolání) nebo SRD podtřída povolání.
	var cls := db.klass(str(c.get("class", "")))
	var sid := str(c.get("subclass", ""))
	if sid != "":
		var h := db.get_def("subclasses", sid)
		if not h.is_empty() and str(h.get("class", "")) == str(c.get("class", "")):
			return h
	return cls.get("subclass", {})


static func can_level_up(ch: Dictionary) -> bool:
	return level_of(ch) < MAX_LEVEL and int(ch.get("xp", 0)) >= Ability.xp_for_level(level_of(ch) + 1)


static func level_of(ch: Dictionary) -> int:
	return maxi(1, int(ch.get("level", 1)))


static func max_spell_level(cls: Dictionary, level: int) -> int:
	var sc = cls.get("spellcasting")
	if not (sc is Dictionary):
		return 0
	var slots: Dictionary = sc.get("slots", {}).get(str(level), {})
	var m := 0
	for k in slots:
		m = maxi(m, int(k))
	return m


static func magic_initiate_def(ch: Dictionary, db: ContentDB) -> Dictionary:
	for f in all_feats(ch, db):
		var fd := db.feat(f)
		if fd.has("magic_initiate"):
			return fd["magic_initiate"]
	return {}


static func all_feats(ch: Dictionary, db: ContentDB) -> Array:
	var out: Array = []
	var bg := db.background(str(ch.get("background", "")))
	if str(bg.get("feat", "")) != "":
		out.append(bg["feat"])
	if str(ch.get("origin_feat", "")) != "" and str(ch.get("species", "")) == "human":
		if not out.has(ch["origin_feat"]):
			out.append(ch["origin_feat"])
	if fighting_style_options(db.klass(str(ch.get("class", ""))), level_of(ch)).has(str(ch.get("fighting_style", ""))):
		out.append(ch["fighting_style"])
	return out


static func final_abilities(ch: Dictionary) -> Dictionary:
	var out := {}
	var base: Dictionary = ch.get("base_abilities", {})
	var bb: Dictionary = ch.get("background_bonus", {})
	for ab in Ability.ABILITIES:
		out[ab] = mini(20, int(base.get(ab, 10)) + int(bb.get(ab, 0)) + int(ch.get("asi", {}).get(ab, 0)))
	return out


static func proficient_skills(ch: Dictionary, db: ContentDB) -> Array:
	var out: Array = []
	for s in ch.get("skills", []):
		if not out.has(s):
			out.append(s)
	for s in db.background(str(ch.get("background", ""))).get("skills", []):
		if not out.has(s):
			out.append(s)
	for s in [str(ch.get("extra_skill", "")), str(ch.get("keen_senses", ""))]:
		if s != "" and not out.has(s):
			out.append(s)
	for s in ch.get("skilled_skills", []):
		if Ability.SKILLS.has(s) and not out.has(s):
			out.append(s)
	for p in pick_defs(ch, db):
		if ["skills", "class_skills"].has(str(p.get("from", ""))):
			for s in picked(ch, str(p["key"])):
				if Ability.SKILLS.has(s) and not out.has(s):
					out.append(s)
	return out


static func weapon_proficient(cls: Dictionary, wd: Dictionary, ch: Dictionary = {}) -> bool:
	var cats: Array = cls.get("weapons", [])
	var cat: String = wd.get("category", "simple")
	if cats.has(cat):
		return true
	if cat == "martial" and (str(ch.get("divine_order", "")) == "protector" or has_pick(ch, "primal_order_warden")):
		return true
	if cat == "martial" and cats.has("martial_light"):
		return wd.get("properties", []).has("light")
	if cat == "martial" and cats.has("martial_finesse_light"):
		var props: Array = wd.get("properties", [])
		return props.has("finesse") or props.has("light")
	return false


static func armor_proficient(cls: Dictionary, ad: Dictionary, ch: Dictionary = {}) -> bool:
	var cat: String = ad.get("category", "light")
	if cls.get("armor", []).has(cat):
		return true
	return (cat == "heavy" and str(ch.get("divine_order", "")) == "protector") or (cat == "medium" and has_pick(ch, "primal_order_warden"))


# --- Vytvoření záznamu postavy ------------------------------------------------------

static func build(ch: Dictionary, db: ContentDB) -> Dictionary:
	# Vrátí {ok, errors, character}. Postava obsahuje volby i vybavení; odvozené hodnoty se počítají zvlášť.
	var errs := validate(ch, db)
	if errs.size() > 0:
		return {"ok": false, "errors": errs, "character": {}}
	var cls := db.klass(str(ch["class"]))
	var bg := db.background(str(ch["background"]))
	var c := ch.duplicate(true)
	c["level"] = level_of(ch)
	c["xp"] = int(ch.get("xp", 0))
	c["abilities"] = final_abilities(ch)
	c["proficiencies"] = {"saves": cls.get("saves", []).duplicate(), "skills": proficient_skills(ch, db),
		"armor": cls.get("armor", []).duplicate(), "weapons": cls.get("weapons", []).duplicate()}
	c["feats"] = all_feats(ch, db)
	if not ch.has("inventory"):
		var inv: Array = []
		for it in cls.get("equipment_a", []):
			inv.append(it.duplicate())
		for it in bg.get("equipment_a", []):
			var found := false
			for x in inv:
				if x["item"] == it["item"]:
					x["qty"] = int(x.get("qty", 1)) + int(it.get("qty", 1))
					found = true
			if not found:
				inv.append(it.duplicate())
		c["inventory"] = inv
		c["gold"] = int(cls.get("gold_a", 0)) + int(bg.get("gold_a", 0))
	var d := derive(c, db)
	c["hp"] = {"max": d["hp_max"], "current": d["hp_max"], "temp": 0}
	c["hit_dice"] = {"die": "d%d" % int(cls.get("hit_die", 8)), "total": c["level"], "spent": 0}
	c["resources"] = d["resources"].duplicate(true)
	c["slots"] = d["slots"].duplicate(true)
	c["free_casts"] = d["free_casts"].duplicate(true)
	c["heroic_inspiration"] = str(ch.get("species", "")) == "human"
	c["conditions"] = []
	c["death_saves"] = {"s": 0, "f": 0}
	if not c.has("notes"):
		c["notes"] = ""
	return {"ok": true, "errors": [], "character": c}


static func hp_max_for(c: Dictionary, db: ContentDB) -> int:
	var cls := db.klass(str(c.get("class", "")))
	var die := int(cls.get("hit_die", 8))
	var con := Ability.mod(int(abilities_with_items(c, db).get("con", 10)))
	var lvl := level_of(c)
	var hp := die + con
	for i in range(2, lvl + 1):
		hp += int(die / 2) + 1 + con
	var sp := db.species_def(str(c.get("species", "")))
	hp += int(sp.get("hp_per_level", 0)) * lvl
	var subc := subclass_of(c, db)
	if subclass_features(subc, lvl).has("draconic_resilience"):
		hp += lvl   # Draconic Resilience: +3 na 3. úrovni, pak +1 za úroveň
	return maxi(1, hp) + int(c.get("aid", 0))      # Aid seslaný mimo souboj platí do dlouhého odpočinku


static func final_or_stored(c: Dictionary) -> Dictionary:
	if c.has("abilities") and c["abilities"] is Dictionary and c["abilities"].size() == 6:
		return c["abilities"]
	return final_abilities(c)


static func abilities_with_items(c: Dictionary, db: ContentDB, fx: Dictionary = {}) -> Dictionary:
	# Vlastnosti i s předměty, které je nastavují (Gauntlets of Ogre Power: Síla 19).
	if fx.is_empty():
		fx = Items.worn(c, db)
	var ab := final_or_stored(c)
	if fx["set"].is_empty():
		return ab
	var out := ab.duplicate()
	for a in fx["set"]:
		out[a] = maxi(int(out.get(a, 10)), int(fx["set"][a]))
	return out


# --- Odvozené hodnoty ------------------------------------------------------------------

static func darkvision_of(ch: Dictionary, db: ContentDB = null) -> int:
	# Jen dosah darkvision (výhled v průzkumu ho potřebuje často, celé derive by bylo zbytečné).
	if db == null:
		db = ContentDB.load_default()
	var sp := db.species_def(str(ch.get("species", "")))
	var dv := int(lineage_of(ch, sp).get("darkvision", sp.get("darkvision", 0)))
	for it in ch.get("inventory", []):
		if bool(it.get("equipped", false)):
			dv += int(db.get_def("gear", str(it.get("item", ""))).get("wear", {}).get("darkvision", 0))
	return maxi(dv, 120) if has_pick(ch, "devils_sight") else dv


static func light_kinds(ch: Dictionary, db: ContentDB) -> Array:
	# Světla, která může postava nést: z výbavy (i z balíčků) a cantrip Light.
	var out: Array = []
	for it in ch.get("inventory", []):
		if int(it.get("qty", 1)) <= 0:
			continue
		for k in db.get_def("gear", str(it.get("item", ""))).get("light", []):
			if not out.has(k):
				out.append(k)
	if derive(ch, db)["spells"].has("light"):
		out.append("light")
	return out


static func _res_value(v, pb: int, mods: Dictionary) -> int:
	# Počet použití zdroje: číslo, "pb" (zdatnostní bonus) nebo vlastnost ("cha" → modifikátor, aspoň 1).
	if str(v) == "pb":
		return pb
	if mods.has(str(v)):
		return maxi(1, int(mods[str(v)]))
	return int(v)


static func derive(c: Dictionary, db: ContentDB) -> Dictionary:
	var cls := db.klass(str(c.get("class", "")))
	var sp := db.species_def(str(c.get("species", "")))
	var lin := lineage_of(c, sp)
	var fx := Items.worn(c, db)
	var ab := abilities_with_items(c, db, fx)
	var lvl := level_of(c)
	var pb := Ability.prof_bonus(lvl)
	var mods := {}
	for a in Ability.ABILITIES:
		mods[a] = Ability.mod(int(ab.get(a, 10)))
	var feats: Array = c.get("feats", all_feats(c, db))
	var features: Array = []
	var add_features := func(list):
		for x in list:
			if not features.has(x):
				features.append(x)
	add_features.call(sp.get("features", []))
	add_features.call(lin.get("features", []))
	for L in sp.get("level_features", {}):
		if int(L) <= lvl:
			add_features.call(sp["level_features"][L])
	for f in feats:
		add_features.call(db.feat(str(f)).get("features", []))
	var resources := {}
	for L in range(1, lvl + 1):
		var ld: Dictionary = cls.get("levels", {}).get(str(L), {})
		add_features.call(ld.get("features", []))
		for r in ld.get("resources", {}):
			resources[r] = _res_value(ld["resources"][r], pb, mods)
	var subc := subclass_of(c, db)
	var hb_features: Array = []
	var res_info := {}
	if bool(subc.get("homebrew", false)):
		# Homebrew podtřída (v1): schopnosti jen jako text, zdroje se počítají ručně.
		if lvl >= int(subc.get("level", 3)):
			for hf in subc.get("features", []):
				if int(hf.get("level", 3)) <= lvl:
					hb_features.append(hf)
			for hr in subc.get("resources", []):
				resources[str(hr["id"])] = pb if str(hr.get("max", 1)) == "pb" else int(hr.get("max", 1))
				res_info[str(hr["id"])] = {"name": str(hr.get("name", "")), "recharge": str(hr.get("recharge", "long"))}
	elif lvl >= int(subc.get("level", 99)):
		add_features.call(subclass_features(subc, lvl))
		for L in subc.get("levels", {}):
			if int(L) <= lvl:
				for r in subc["levels"][L].get("resources", {}):
					resources[r] = _res_value(subc["levels"][L]["resources"][r], pb, mods)
	for r in sp.get("resources", {}):
		resources[r] = _res_value(sp["resources"][r], pb, mods)
	for L in sp.get("level_resources", {}):
		if int(L) <= lvl:
			for r in sp["level_resources"][L]:
				resources[r] = _res_value(sp["level_resources"][L][r], pb, mods)
	# Volby z dat: invokace, metamagie, kruh… (id volby = schopnost)
	var at_will: Array = []
	var pick_resist: Array = []
	var affinity := ""
	for p in pick_defs(c, db):
		for o in p.get("options", []):
			if picked(c, str(p["key"])).has(o["id"]):
				add_features.call([o["id"]])
				at_will.append_array(o.get("at_will", []))
				pick_resist.append_array(o.get("resist", []))
				if o.has("affinity"):
					affinity = str(o["affinity"])
				if o.has("ward") and features.has("natures_ward"):
					pick_resist.append(str(o["ward"]))      # Nature's Ward podle krajiny
				for r in o.get("resources", {}):
					resources[r] = _res_value(o["resources"][r], pb, mods)
	var res_out := {}
	var stored_res: Dictionary = c.get("resources", {})
	for r in resources:
		var cur := int(resources[r])
		if stored_res.has(r) and stored_res[r] is Dictionary:
			cur = mini(int(stored_res[r].get("current", resources[r])), int(resources[r]))
		res_out[r] = {"max": int(resources[r]), "current": cur}
	# Záchrany a dovednosti
	var saves := {}
	var save_profs: Array = cls.get("saves", [])
	for a in Ability.ABILITIES:
		saves[a] = int(mods[a]) + (pb if save_profs.has(a) else 0) + int(fx["saves"])
	var prof := proficient_skills(c, db)
	var expertise: Array = c.get("expertise", []).duplicate()
	if str(c.get("class", "")) == "wizard" and lvl >= 2 and str(c.get("scholar", "")) != "":
		expertise.append(str(c["scholar"]))
	var skills := {}
	for s in Ability.SKILLS:
		var v2 := int(mods[Ability.SKILLS[s]])
		if prof.has(s):
			v2 += pb * (2 if expertise.has(s) else 1)
		elif features.has("jack_of_all_trades"):
			v2 += int(pb / 2)
		if (s == "arcana" or s == "religion") and str(c.get("divine_order", "")) == "thaumaturge":
			v2 += maxi(1, int(mods["wis"]))
		if (s == "arcana" or s == "nature") and features.has("primal_order_magician"):
			v2 += maxi(1, int(mods["wis"]))
		skills[s] = v2 + int(fx["checks"]) + int(fx["skills"].get(s, 0))
	# Zbroj a AC
	var armor := {}
	var shield := false
	var shield_magic := 0
	var shield_prof: bool = cls.get("armor", []).has("shield")
	var inv: Array = c.get("inventory", [])
	for it in inv:
		if not bool(it.get("equipped", false)):
			continue
		var ad := db.armor(str(it.get("item", "")))
		if ad.is_empty():
			continue
		if ad.get("category", "") == "shield":
			shield = true
			shield_magic = int(ad.get("magic", {}).get("ac", 0))
		else:
			armor = ad
	var ac := 10 + int(mods["dex"])
	var stealth_dis := false
	var speed := int(lin.get("speed", sp.get("speed", 30)))
	var heavy: bool = str(armor.get("category", "")) == "heavy"
	if not armor.is_empty():
		var cap = armor.get("dex_cap")
		var dexb := int(mods["dex"])
		if cap != null:
			dexb = mini(dexb, int(cap))
		ac = int(armor.get("ac_base", 10)) + dexb + int(armor.get("magic", {}).get("ac", 0))
		if bool(armor.get("stealth_disadvantage", false)):
			stealth_dis = true
		if int(armor.get("str_req", 0)) > int(ab.get("str", 10)):
			speed -= 10
		if features.has("fighting_style_defense"):
			ac += 1
	else:
		# Obrana beze zbroje: Barbarian (Con, štít smí), Monk (Wis, bez štítu), Draconic Sorcery (Cha).
		if features.has("unarmored_defense_barbarian"):
			ac = maxi(ac, 10 + int(mods["dex"]) + int(mods["con"]))
		if features.has("unarmored_defense_monk") and not shield:
			ac = maxi(ac, 10 + int(mods["dex"]) + int(mods["wis"]))
		if features.has("draconic_resilience"):
			ac = maxi(ac, 10 + int(mods["dex"]) + int(mods["cha"]))
	var ac_extra := int(fx["ac"]) + (int(fx["ac_unarmored"]) if armor.is_empty() and not shield else 0)
	if shield and shield_prof:
		ac_extra += 2 + shield_magic
	ac += ac_extra
	var ac_mage := 0
	if armor.is_empty():
		ac_mage = 13 + int(mods["dex"]) + ac_extra
	if stealth_dis:
		features.append("stealth_disadvantage")
	if features.has("fast_movement") and not heavy:
		speed += 10
	if features.has("roving") and not heavy:
		speed += 10
	if features.has("unarmored_movement") and armor.is_empty() and not shield:
		speed += 10 if lvl < 6 else (15 if lvl < 10 else 20)
	speed = maxi(speed, int(fx["speed_min"]))
	add_features.call(fx["features"])
	# Kouzla
	var spellcasting := {}
	var spells: Array = []
	var slots := {}
	var free_casts := {}
	var stored_fc: Dictionary = c.get("free_casts", {})
	var add_spells := func(list):
		for s in list:
			if not spells.has(s) and not db.spell(str(s)).is_empty():
				spells.append(s)
	var add_free := func(sid: String, n: int):
		add_spells.call([sid])
		var mx := int(free_casts.get(sid, {}).get("max", 0)) + n
		free_casts[sid] = {"max": mx, "current": mini(mx, int(stored_fc.get(sid, {}).get("current", mx)))}
	var csc = cls.get("spellcasting")
	if csc is Dictionary:
		var sab: String = csc.get("ability", "int")
		spellcasting = {"ability": sab, "mod": int(mods[sab]), "dc": 8 + int(mods[sab]) + pb, "attack": int(mods[sab]) + pb}
		add_spells.call(c.get("cantrips", []))
		add_spells.call(c.get("prepared", []))
		add_spells.call(always_prepared(c, db))
		for p in pick_defs(c, db):
			if str(p.get("from", "")).begins_with("cantrips") or str(p.get("from", "")).begins_with("rituals"):
				add_spells.call(picked(c, str(p["key"])))
		add_spells.call(at_will)
		for s in cls.get("free_casts", {}):
			var fn := int(at_level(cls["free_casts"][s], lvl, 0))
			if fn > 0:
				add_free.call(str(s), fn)
		var sl: Dictionary = csc.get("slots", {}).get(str(lvl), {})
		var stored_slots: Dictionary = c.get("slots", {})
		for k in sl:
			var cur2 := int(sl[k])
			if stored_slots.has(k):
				cur2 = mini(int(stored_slots[k].get("current", sl[k])), int(sl[k]))
			slots[k] = {"max": int(sl[k]), "current": cur2}
	var mi := magic_initiate_def(c, db)
	if not mi.is_empty():
		if spellcasting.is_empty():
			var mab: String = mi.get("ability", "int")
			spellcasting = {"ability": mab, "mod": int(mods[mab]), "dc": 8 + int(mods[mab]) + pb, "attack": int(mods[mab]) + pb}
		add_spells.call(c.get("mi_cantrips", []))
		if str(c.get("mi_spell", "")) != "":
			add_free.call(str(c["mi_spell"]), 1)
	# Kouzla druhu a linie: cantripy a kouzla na 3. a 5. úrovni (jednou zdarma)
	add_spells.call(sp.get("cantrips", []))
	add_spells.call(lin.get("cantrips", []))
	for L in lin.get("spells", {}):
		if int(L) <= lvl:
			var ls := str(lin["spells"][L])
			add_free.call(ls, _res_value(lin.get("free", {}).get(ls, 1), pb, mods))
	if spellcasting.is_empty() and spells.size() > 0:
		var best := "int"
		for a in ["wis", "cha"]:
			if int(mods[a]) > int(mods[best]):
				best = a
		spellcasting = {"ability": best, "mod": int(mods[best]), "dc": 8 + int(mods[best]) + pb, "attack": int(mods[best]) + pb}
	if not spellcasting.is_empty():
		spellcasting["attack"] = int(spellcasting["attack"]) + int(fx["spell_attack"])
	# Schopnosti zapsané jako „kouzla“ (Channel Divinity, dech, Land's Aid…)
	if features.has("channel_divinity"):
		add_spells.call(CHANNEL_DIVINITY_ACTIONS + (["preserve_life"] if features.has("preserve_life") else []))
	if features.has("lands_aid"):
		add_spells.call(["lands_aid"])
	if features.has("abjure_foes"):
		add_spells.call(["abjure_foes"])
	for src in [sp.get("actions", {}), lin.get("actions", {})]:
		for L in src:
			if int(L) <= lvl:
				add_spells.call(src[L])
	# Útoky
	var martial: bool = features.has("martial_arts") and armor.is_empty() and not shield
	var opts := {"martial_die": str(at_level(cls.get("martial_die", {}), lvl, "1d6")) if martial else "",
		"pact": features.has("pact_of_the_blade"), "spell_mod": int(spellcasting.get("mod", 0)), "spell_ability": str(spellcasting.get("ability", "int")),
		"cha": int(mods["cha"]), "true_strike": spells.has("true_strike"), "shillelagh": spells.has("shillelagh"), "level": lvl}
	var attacks: Array = []
	var masteries: Array = c.get("weapon_masteries", [])
	var seen := {}
	if opts["pact"]:
		# Pact of the Blade: vyčarovaná zbraň (obouruční meč) podle Charismatu.
		var pw := db.weapon("greatsword").duplicate(true)
		if not pw.is_empty() and not shield:
			for x in weapon_attacks(pw, mods, pb, true, false, features, false, opts):
				if not bool(x.get("cast_action", false)):
					x["id"] = "pact_blade"
					x["name"] = "Pact weapon (%s)" % str(pw.get("name", ""))
					attacks.append(x)
	for it in inv:
		var wid: String = str(it.get("item", ""))
		var wd := db.weapon(wid)
		if wd.is_empty() or seen.has(wid) or int(it.get("qty", 1)) <= 0:
			continue
		seen[wid] = true
		if wd.has("magic") and Items.needs_attune(wd) and not bool(it.get("attuned", false)):
			# Nenaladěná zbraň funguje jako obyčejná.
			wd = wd.duplicate()
			wd["magic"] = {}
		var bow := int(fx["bow_damage"]) > 0 and ["longbow", "shortbow"].has(str(wd.get("base", wid)))
		var wa := weapon_attacks(wd, mods, pb, weapon_proficient(cls, wd, c) or bow, masteries.has(str(wd.get("base", wid))), features, shield, opts)
		if bow:
			for x in wa:
				x["damage"][0]["bonus"] = int(x["damage"][0].get("bonus", 0)) + int(fx["bow_damage"])
		attacks.append_array(wa)
	var sneak := ""
	if features.has("sneak_attack"):
		sneak = str(cls.get("sneak_attack", {}).get(str(lvl), "1d6"))
	var init := int(mods["dex"]) + (pb if features.has("alert") else 0) + int(fx["checks"])
	var darkvision := darkvision_of(c, db)
	var resist: Array = sp.get("resistances", []).duplicate()
	for x in lin.get("resistances", []) + fx["resist"] + pick_resist:
		if not resist.has(x):
			resist.append(x)
	var out := {"abilities": ab, "mods": mods, "pb": pb, "level": lvl, "hp_max": maxi(1, hp_max_for(c, db) - int(c.get("hp_max_loss", 0))), "ac": ac,
		"ac_mage_armor": ac_mage, "speed": speed, "initiative": init, "saves": saves, "skills": skills,
		"attacks_per_action": 2 if features.has("extra_attack") or features.has("thirsting_blade") else 1,
		"skill_prof": prof, "passive_perception": 10 + int(skills["perception"]), "attacks": attacks,
		"spellcasting": spellcasting, "spells": spells, "slots": slots, "free_casts": free_casts, "at_will": at_will,
		"resources": res_out, "features": features, "sneak_dice": sneak, "size": str(c.get("size", sp.get("size", "medium"))),
		"darkvision": darkvision, "resist": resist, "heavy_armor": heavy, "martial": martial,
		"armor_name": armor.get("name", "bez zbroje"), "shield": shield, "hb_features": hb_features,
		"resource_info": res_info, "subclass_name": str(subc.get("name", "")) if lvl >= int(subc.get("level", 99)) else ""}
	if features.has("rage"):
		out["rage_damage"] = 3 if lvl >= 9 else 2
	if features.has("bardic_inspiration"):
		out["bardic_die"] = 6 if lvl < 5 else (8 if lvl < 10 else 10)
	if features.has("natures_ward"):
		out["cond_immune"] = ["poisoned"]
	if affinity != "":
		out["affinity"] = affinity
	if features.has("natural_recovery"):
		# Jedno kouzlo kruhu zdarma za dlouhý odpočinek (kterékoli z nich, od 1. kruhu).
		out["free_group"] = {"res": "natural_recovery_cast", "spells": always_prepared(c, db).filter(func(s): return int(db.spell(str(s)).get("level", 0)) > 0 \
			and not cls.get("always_spells", {}).values().any(func(a): return a.has(s)))}
	if str(lin.get("breath_type", "")) != "":
		out["breath_type"] = str(lin["breath_type"])
	if martial:
		var um := maxi(int(mods["str"]), int(mods["dex"]))
		out["martial_die"] = str(opts["martial_die"])
		out["unarmed"] = {"id": "unarmed", "name": "Unarmed Strike", "kind": "melee", "reach": 5, "to_hit": um + pb,
			"ability": "dex" if int(mods["dex"]) > int(mods["str"]) else "str", "ability_mod": um, "monk": true,
			"damage": [{"dice": str(opts["martial_die"]), "bonus": um, "type": "bludgeoning"}], "properties": [], "mastery": "",
			"weapon_id": "", "source": "unarmed"}
	return out


static func _die_avg(d: String) -> float:
	return float(d.get_slice("d", 0)) * (float(d.get_slice("d", 1)) + 1.0) / 2.0


static func weapon_attacks(wd: Dictionary, mods: Dictionary, pb: int, proficient: bool, mastery: bool,
		features: Array, shield: bool, opts: Dictionary = {}) -> Array:
	var props: Array = wd.get("properties", [])
	var is_melee: bool = wd.get("kind", "melee") == "melee"
	var ab := "str" if is_melee else "dex"
	if props.has("finesse"):
		ab = "str" if int(mods["str"]) >= int(mods["dex"]) else "dex"
	var die: String = str(opts.get("martial_die", ""))
	# Monk: jednoduché zbraně na blízko a válečné lehké – Dex místo Str a kostka bojových umění, je-li lepší.
	var monk: bool = die != "" and is_melee and (str(wd.get("category", "")) == "simple" or props.has("light"))
	if monk and int(mods["dex"]) > int(mods["str"]):
		ab = "dex"
	if bool(opts.get("pact", false)) and is_melee and int(mods["cha"]) > int(mods[ab]):
		ab = "cha"
	var m := int(mods[ab])
	var better := func(x: String) -> String: return die if monk and _die_avg(die) > _die_avg(x) else x
	var dice: String = better.call(str(wd.get("damage", {}).get("dice", "1d4")))
	var two_handed_grip := false
	if props.has("versatile") and not shield and str(wd.get("versatile_dice", "")) != "":
		dice = better.call(str(wd["versatile_dice"]))
		two_handed_grip = true
	if props.has("two_handed"):
		two_handed_grip = true
	var dtype: String = str(wd.get("damage", {}).get("type", "bludgeoning"))
	var prof := pb if proficient or (bool(opts.get("pact", false)) and is_melee) else 0
	var to_hit := m + prof
	var out: Array = []
	var base := {"id": wd["id"], "name": wd.get("name", wd["id"]), "weapon_id": wd["id"], "properties": props.duplicate(),
		"mastery": str(wd.get("mastery", "")) if mastery else "", "ability": ab, "ability_mod": m, "source": "weapon"}
	if monk:
		base["monk"] = true
	if bool(opts.get("pact", false)) and is_melee:
		base["pact"] = true
	if is_melee:
		var a := base.duplicate(true)
		a["kind"] = "melee"
		a["reach"] = 10 if props.has("reach") else 5
		a["to_hit"] = to_hit
		a["damage"] = [{"dice": dice, "bonus": m, "type": dtype}]
		a["gwf"] = features.has("fighting_style_great_weapon") and two_handed_grip
		out.append(a)
		if props.has("thrown"):
			var t := base.duplicate(true)
			t["id"] = wd["id"] + "_thrown"
			t["name"] = "%s (hod)" % wd.get("name", wd["id"])
			t["kind"] = "ranged"
			t["range"] = wd.get("range", [20, 60]).duplicate()
			t["to_hit"] = to_hit
			t["damage"] = [{"dice": better.call(str(wd.get("damage", {}).get("dice", "1d4"))), "bonus": m, "type": dtype}]
			out.append(t)
	else:
		var r := base.duplicate(true)
		r["kind"] = "ranged"
		r["range"] = wd.get("range", [80, 320]).duplicate()
		r["to_hit"] = to_hit + (2 if features.has("fighting_style_archery") else 0)
		r["damage"] = [{"dice": dice, "bonus": m, "type": dtype}]
		out.append(r)
	# Kouzelná zbraň: bonus na zásah i zranění, zranění navíc (Flame Tongue, Vicious…).
	var mg: Dictionary = wd.get("magic", {})
	if not mg.is_empty():
		for x in out:
			x["to_hit"] = int(x["to_hit"]) + int(mg.get("bonus", 0))
			x["damage"][0]["bonus"] = int(x["damage"][0]["bonus"]) + int(mg.get("bonus", 0))
			if mg.has("extra"):
				x["damage"].append({"dice": str(mg["extra"]), "bonus": 0, "type": str(mg.get("extra_type", dtype))})
	# Cantripy se zbraní: True Strike (akce, sesílací vlastnost, od 5. úrovně +1d6 zářivě) a Shillelagh (hůl / kyj).
	var sm := int(opts.get("spell_mod", 0))
	if bool(opts.get("true_strike", false)) and proficient:
		var ts: Dictionary = out[0].duplicate(true)
		ts["id"] = str(wd["id"]) + "_true_strike"
		ts["name"] = "True Strike: %s" % str(wd.get("name", ""))
		ts["cast_action"] = true
		ts["ability"] = str(opts.get("spell_ability", "int"))
		ts["ability_mod"] = sm
		ts["to_hit"] = int(out[0]["to_hit"]) - m + sm
		ts["damage"][0]["bonus"] = sm
		if int(opts.get("level", 1)) >= 5:
			ts["damage"].append({"dice": "1d6", "bonus": 0, "type": "radiant"})
		out.append(ts)
	if bool(opts.get("shillelagh", false)) and ["club", "quarterstaff"].has(str(wd["id"])):
		var sh: Dictionary = out[0].duplicate(true)
		sh["id"] = str(wd["id"]) + "_shillelagh"
		sh["name"] = "Shillelagh: %s" % str(wd.get("name", ""))
		sh["requires_effect"] = "shillelagh"
		sh["requires_name"] = "Shillelagh"
		sh["ability"] = str(opts.get("spell_ability", "wis"))
		sh["ability_mod"] = sm
		sh["to_hit"] = sm + prof
		sh["damage"] = [{"dice": "1d10" if int(opts.get("level", 1)) >= 5 else "1d8", "bonus": sm, "type": "force"}]
		out.append(sh)
	return out


# --- Portrét ---------------------------------------------------------------------------
# Id obrázku v client/theme/portraits (bez přípony). Postava si ho může zvolit; jinak výchozí podle rasy,
# povolání a (stabilně podle id) ženské či mužské varianty. Server jen hlídá tvar id – chybí-li obrázek,
# klient kreslí kolečko s iniciálami.

static func valid_portrait(p) -> bool:
	return p is String and RegEx.create_from_string("^[a-z0-9_]{1,48}$").search(p) != null


# Povolání bez vlastních obrázků si půjčí portrét nejbližšího ze čtyř původních.
const PORTRAIT_CLASS := {"barbarian": "fighter", "paladin": "fighter", "ranger": "rogue", "monk": "rogue", "bard": "rogue",
	"druid": "cleric", "sorcerer": "wizard", "warlock": "wizard"}


static func portrait_class(cls_id: String) -> String:
	return str(PORTRAIT_CLASS.get(cls_id, cls_id))


static func default_portrait(c: Dictionary) -> String:
	var g := "f" if abs(hash(str(c.get("id", c.get("name", ""))))) % 2 == 1 else "m"
	return "pc_%s_%s_%s" % [str(c.get("species", "human")), portrait_class(str(c.get("class", "fighter"))), g]


static func portrait_of(c: Dictionary) -> String:
	var p := str(c.get("portrait", ""))
	return p if p != "" and valid_portrait(p) else default_portrait(c)


# --- Postava → tvor do souboje --------------------------------------------------------

static func to_creature(c: Dictionary, db: ContentDB, cid: String = "") -> Dictionary:
	var d := derive(c, db)
	var cr := Creature.blank(cid if cid != "" else "pc_" + str(c.get("id", "x")), str(c.get("name", "?")))
	cr["kind"] = "pc"
	cr["side"] = "party"
	cr["controller"] = str(c.get("owner_user_id", "dm")) if str(c.get("owner_user_id", "")) != "" else "dm"
	cr["char_id"] = str(c.get("id", ""))
	cr["portrait"] = portrait_of(c)
	cr["creature_type"] = "humanoid"
	cr["size"] = d["size"]
	var hp: Dictionary = c.get("hp", {})
	cr["hp_max"] = int(d["hp_max"])
	cr["hp_max_full"] = int(d["hp_max"]) + int(c.get("hp_max_loss", 0))
	cr["hp"] = clampi(int(hp.get("current", d["hp_max"])), 0, int(d["hp_max"]))
	cr["temp_hp"] = int(hp.get("temp", 0))
	if int(c.get("aid", 0)) > 0:
		cr["aid"] = int(c["aid"])
	cr["ac"] = int(d["ac"])
	cr["ac_mage_armor"] = int(d["ac_mage_armor"])
	cr["abilities"] = d["abilities"].duplicate()
	cr["pb"] = int(d["pb"])
	cr["species"] = str(c.get("species", ""))
	cr["attacks_per_action"] = int(d["attacks_per_action"])
	cr["level"] = int(d["level"])
	cr["class_levels"] = {str(c.get("class", "")): int(d["level"])}
	cr["save_bonus"] = d["saves"].duplicate()
	cr["skill_bonus"] = d["skills"].duplicate()
	cr["skill_prof"] = d["skill_prof"].duplicate()
	cr["initiative_bonus"] = int(d["initiative"])
	cr["speed"] = int(d["speed"])
	cr["attacks"] = d["attacks"].duplicate(true)
	cr["spellcasting"] = d["spellcasting"].duplicate()
	cr["spells"] = d["spells"].duplicate()
	cr["slots"] = d["slots"].duplicate(true)
	cr["free_casts"] = d["free_casts"].duplicate(true)
	cr["resources"] = d["resources"].duplicate(true)
	cr["features"] = d["features"].duplicate()
	# Lektvary, svitky a házecí lahvičky: použijí se jako kouzla, počet kusů je zdroj.
	var use := Items.usable(c, db)
	for k in use:
		cr["spells"].append(k)
		cr["resources"][k] = {"max": int(use[k]), "current": int(use[k])}
	cr["resist"] = d["resist"].duplicate()
	cr["masteries"] = c.get("weapon_masteries", []).duplicate()
	cr["sneak_dice"] = d["sneak_dice"]
	cr["darkvision"] = int(d["darkvision"])
	var lt := LightMap.carried(str(c.get("light", "")))
	if not lt.is_empty():
		cr["light"] = lt
	for k in ["martial", "unarmed", "martial_die", "bardic_die", "rage_damage", "heavy_armor", "breath_type", "at_will", "cond_immune", "affinity", "free_group"]:
		if d.has(k):
			cr[k] = d[k].duplicate(true) if d[k] is Dictionary or d[k] is Array else d[k]
	cr["inspiration"] = bool(c.get("heroic_inspiration", false))
	var conds: Array = []
	for x in c.get("conditions", []):
		if x is Dictionary:
			conds.append(x.duplicate(true))
		else:
			conds.append({"id": str(x), "source": "", "ends": {}})
	cr["conditions"] = conds
	var ds: Dictionary = c.get("death_saves", {})
	cr["death"] = {"s": int(ds.get("s", 0)), "f": int(ds.get("f", 0)), "stable": bool(ds.get("stable", false)), "dead": bool(c.get("dead", false))}
	if bool(c.get("mage_armor", false)):
		cr["effects"] = [{"eid": 0, "kind": "mage_armor", "name": "Mage Armor", "ends": {"type": "long"}}]
	Lasting.enter_combat(cr, c)
	return cr


static func sync_from_creature(c: Dictionary, cr: Dictionary) -> Dictionary:
	# Po souboji: přenes HP, zdroje, sloty, stavy zpět na postavu. Vrací změněnou kopii postavy.
	var out := c.duplicate(true)
	# Dočasné zvýšení maxima (Aid) platí jen v souboji – na kartu se vrací základní maximum.
	var base_max := int(cr.get("hp_max", 1)) - int(cr.get("hp_max_bonus", 0))
	var loss := int(cr.get("hp_max_full", base_max)) - base_max      # Life Drain a kletby: do dlouhého odpočinku
	if loss > 0:
		out["hp_max_loss"] = loss
	else:
		out.erase("hp_max_loss")
	out["hp"] = {"max": base_max, "current": mini(base_max, int(cr.get("hp", 0))), "temp": int(cr.get("temp_hp", 0))}
	out["resources"] = {}
	for k in cr.get("resources", {}):
		if not (str(k).begins_with("item:") or str(k).begins_with("scroll:")):
			out["resources"][k] = cr["resources"][k].duplicate(true) if cr["resources"][k] is Dictionary else cr["resources"][k]
	out["inventory"] = Items.inventory_after(c.get("inventory", []), cr.get("resources", {}))
	out["slots"] = cr.get("slots", {}).duplicate(true)
	out["free_casts"] = cr.get("free_casts", {}).duplicate(true)
	out["heroic_inspiration"] = bool(cr.get("inspiration", false))
	var conds: Array = []
	for x in cr.get("conditions", []):
		if not bool(x.get("lasting", false)) and ["exhaustion", "poisoned", "prone", "unconscious", "blinded", "deafened", "charmed", "frightened"].has(str(x.get("id", ""))):
			conds.append({"id": x["id"], "source": "", "ends": {}, "level": int(x.get("level", 1)), "tag": str(x.get("tag", ""))})
	out["conditions"] = conds
	var dth: Dictionary = cr.get("death", {})
	out["death_saves"] = {"s": int(dth.get("s", 0)), "f": int(dth.get("f", 0)), "stable": bool(dth.get("stable", false))}
	out["dead"] = bool(dth.get("dead", false))
	var ma := false
	for e in cr.get("effects", []):
		if str(e.get("kind", "")) == "mage_armor":
			ma = true
	out["mage_armor"] = ma
	return out
