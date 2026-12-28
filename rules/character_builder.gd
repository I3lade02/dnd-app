# character_builder.gd – tvorba postavy podle pravidel 2024 (povolání → původ → vlastnosti → dovednosti →
# vybavení → kouzla), validace voleb, odvozené hodnoty (HP, AC, útoky, DC…) a převod na tvora do souboje.
#
# Volby (choices): {name, class, species, background, lineage, size, ability_method, base_abilities{},
#   rolled[], background_bonus{}, skills[], extra_skill, keen_senses, expertise[], fighting_style,
#   weapon_masteries[], cantrips[], prepared[], spellbook[], mi_cantrips[], mi_spell, origin_feat,
#   skilled_skills[], divine_order, level}
class_name CharacterBuilder
extends RefCounted

const STANDARD_ARRAY := [15, 14, 13, 12, 10, 8]
const MAX_LEVEL := 3   # v1: úrovně 1–3 (data povolání a podtříd)
const SCHOLAR_SKILLS := ["arcana", "history", "investigation", "medicine", "nature", "religion"]
const LIFE_DOMAIN_SPELLS := {3: ["aid", "bless", "cure_wounds", "lesser_restoration"]}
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
	for ab in Ability.ABILITIES:
		if int(base.get(ab, 10)) + int(bb.get(ab, 0)) > 20:
			errs.append("Vlastnost nesmí přesáhnout 20.")
	# Dovednosti
	var picks: Array = ch.get("skills", [])
	var sc: Dictionary = cls.get("skill_choices", {})
	if picks.size() != int(sc.get("count", 0)):
		errs.append("Vyber %d dovednosti povolání." % int(sc.get("count", 0)))
	for s in picks:
		if not sc.get("from", []).has(s):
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
	# Expertise
	var exp_n := int(cls.get("expertise", {}).get("1", 0))
	var expv: Array = ch.get("expertise", [])
	if expv.size() != exp_n:
		if exp_n > 0:
			errs.append("Vyber %d dovednosti pro Expertise." % exp_n)
	for s in expv:
		if not prof.has(s):
			errs.append("Expertise jen pro dovednosti, které ovládáš.")
	# Featy a styly
	if str(ch.get("class", "")) == "fighter":
		var fs: String = str(ch.get("fighting_style", ""))
		if not cls.get("choices", {}).get("fighting_style", []).has(fs):
			errs.append("Fighter: vyber Fighting Style.")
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
	var wm_n := int(cls.get("weapon_mastery", {}).get(str(level_of(ch)), cls.get("weapon_mastery", {}).get("1", 0)))
	if wm_n > 0 and ch.get("weapon_masteries", []).size() != wm_n:
		errs.append("Vyber %d zbraní pro Weapon Mastery." % wm_n)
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
		var need_c := int(sc2.get("cantrips", {}).get(lvl, 0))
		var need_p := int(sc2.get("prepared", {}).get(lvl, 0))
		var list: String = sc2.get("list", "")
		var avail_c := db.spells_for_class(list, 0).size()
		var cantrips: Array = ch.get("cantrips", [])
		if cantrips.size() != mini(need_c + (1 if str(ch.get("divine_order", "")) == "thaumaturge" else 0), avail_c):
			errs.append("Vyber %d cantripy." % mini(need_c, avail_c))
		for s in cantrips:
			var sd := db.spell(str(s))
			if sd.is_empty() or int(sd.get("level", 0)) != 0 or not sd.get("classes", []).has(list):
				errs.append("Neplatný cantrip: %s" % s)
		var prepared: Array = ch.get("prepared", [])
		var maxlvl := max_spell_level(cls, level_of(ch))
		var pool: Array = []
		for L in range(1, maxlvl + 1):
			for s in db.spells_for_class(list, L):
				pool.append(s["id"])
		if str(ch.get("class", "")) == "wizard":
			var book: Array = ch.get("spellbook", [])
			var need_book := mini(spellbook_size(cls, level_of(ch), subclass_of(ch, db)), pool.size())
			if book.size() != need_book:
				errs.append("Kniha kouzel: vyber %d kouzel." % need_book)
			for s in book:
				if not pool.has(s):
					errs.append("Kouzlo %s do knihy nepatří (kruh / seznam)." % s)
			pool = book
		if prepared.size() != mini(need_p, pool.size()):
			errs.append("Připrav %d kouzla." % mini(need_p, pool.size()))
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
	# Wizard: 6 kouzel na 1. úrovni, +2 za každou další; Evoker (úr. 3) +2 evokační zdarma (Evocation Savant).
	var sc = cls.get("spellcasting")
	if not (sc is Dictionary) or not sc.has("spellbook"):
		return 0
	var n := int(sc.get("spellbook", 6)) + 2 * (level - 1)
	if not (subc is Dictionary):
		subc = cls.get("subclass", {})
	if level >= int(subc.get("level", 99)) and subc.get("features", []).has("evocation_savant"):
		n += 2
	return n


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
	if str(ch.get("fighting_style", "")) != "":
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
	return out


static func weapon_proficient(cls: Dictionary, wd: Dictionary, ch: Dictionary = {}) -> bool:
	var cats: Array = cls.get("weapons", [])
	var cat: String = wd.get("category", "simple")
	if cats.has(cat):
		return true
	if cat == "martial" and str(ch.get("divine_order", "")) == "protector":
		return true
	if cat == "martial" and cats.has("martial_finesse_light"):
		var props: Array = wd.get("properties", [])
		return props.has("finesse") or props.has("light")
	return false


static func armor_proficient(cls: Dictionary, ad: Dictionary, ch: Dictionary = {}) -> bool:
	var cat: String = ad.get("category", "light")
	if cls.get("armor", []).has(cat):
		return true
	return cat == "heavy" and str(ch.get("divine_order", "")) == "protector"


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
	var con := Ability.mod(int(final_or_stored(c).get("con", 10)))
	var lvl := level_of(c)
	var hp := die + con
	for i in range(2, lvl + 1):
		hp += int(die / 2) + 1 + con
	var sp := db.species_def(str(c.get("species", "")))
	hp += int(sp.get("hp_per_level", 0)) * lvl
	return maxi(1, hp)


static func final_or_stored(c: Dictionary) -> Dictionary:
	if c.has("abilities") and c["abilities"] is Dictionary and c["abilities"].size() == 6:
		return c["abilities"]
	return final_abilities(c)


# --- Odvozené hodnoty ------------------------------------------------------------------

static func derive(c: Dictionary, db: ContentDB) -> Dictionary:
	var cls := db.klass(str(c.get("class", "")))
	var sp := db.species_def(str(c.get("species", "")))
	var ab := final_or_stored(c)
	var lvl := level_of(c)
	var pb := Ability.prof_bonus(lvl)
	var mods := {}
	for a in Ability.ABILITIES:
		mods[a] = Ability.mod(int(ab.get(a, 10)))
	var feats: Array = c.get("feats", all_feats(c, db))
	var features: Array = []
	for f in sp.get("features", []):
		features.append(f)
	for f in feats:
		for x in db.feat(str(f)).get("features", []):
			if not features.has(x):
				features.append(x)
	var resources := {}
	for L in range(1, lvl + 1):
		var ld: Dictionary = cls.get("levels", {}).get(str(L), {})
		for f in ld.get("features", []):
			if not features.has(f):
				features.append(f)
		for r in ld.get("resources", {}):
			resources[r] = int(ld["resources"][r])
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
		for f in subc.get("features", []):
			if not features.has(f):
				features.append(f)
	for r in sp.get("resources", {}):
		var v = sp["resources"][r]
		resources[r] = pb if str(v) == "pb" else int(v)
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
		saves[a] = int(mods[a]) + (pb if save_profs.has(a) else 0)
	var prof := proficient_skills(c, db)
	var expertise: Array = c.get("expertise", []).duplicate()
	if str(c.get("class", "")) == "wizard" and lvl >= 2 and str(c.get("scholar", "")) != "":
		expertise.append(str(c["scholar"]))
	var skills := {}
	for s in Ability.SKILLS:
		var v2 := int(mods[Ability.SKILLS[s]])
		if prof.has(s):
			v2 += pb * (2 if expertise.has(s) else 1)
		if (s == "arcana" or s == "religion") and str(c.get("divine_order", "")) == "thaumaturge":
			v2 += maxi(1, int(mods["wis"]))
		skills[s] = v2
	# Zbroj a AC
	var armor := {}
	var shield := false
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
		else:
			armor = ad
	var ac := 10 + int(mods["dex"])
	var stealth_dis := false
	var speed := int(sp.get("speed", 30))
	if str(c.get("lineage", "")) == "wood_elf":
		speed = 35
	if not armor.is_empty():
		var cap = armor.get("dex_cap")
		var dexb := int(mods["dex"])
		if cap != null:
			dexb = mini(dexb, int(cap))
		ac = int(armor.get("ac_base", 10)) + dexb
		if bool(armor.get("stealth_disadvantage", false)):
			stealth_dis = true
		if int(armor.get("str_req", 0)) > int(ab.get("str", 10)):
			speed -= 10
		if features.has("fighting_style_defense"):
			ac += 1
	if shield and shield_prof:
		ac += 2
	var ac_mage := 0
	if armor.is_empty():
		ac_mage = 13 + int(mods["dex"]) + (2 if shield and shield_prof else 0)
	if stealth_dis:
		features.append("stealth_disadvantage")
	# Útoky
	var attacks: Array = []
	var masteries: Array = c.get("weapon_masteries", [])
	var seen := {}
	for it in inv:
		var wid: String = str(it.get("item", ""))
		var wd := db.weapon(wid)
		if wd.is_empty() or seen.has(wid):
			continue
		seen[wid] = true
		attacks.append_array(weapon_attacks(wd, mods, pb, weapon_proficient(cls, wd, c), masteries.has(wid), features, shield))
	# Kouzla
	var spellcasting := {}
	var spells: Array = []
	var slots := {}
	var free_casts := {}
	var csc = cls.get("spellcasting")
	if csc is Dictionary:
		var sab: String = csc.get("ability", "int")
		spellcasting = {"ability": sab, "mod": int(mods[sab]), "dc": 8 + int(mods[sab]) + pb, "attack": int(mods[sab]) + pb}
		for s in c.get("cantrips", []):
			if not spells.has(s):
				spells.append(s)
		for s in c.get("prepared", []):
			if not spells.has(s):
				spells.append(s)
		if features.has("disciple_of_life"):
			for L in LIFE_DOMAIN_SPELLS:
				if lvl >= int(L):
					for s in LIFE_DOMAIN_SPELLS[L]:
						if not spells.has(s) and not db.spell(s).is_empty():
							spells.append(s)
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
		for s in c.get("mi_cantrips", []):
			if not spells.has(s):
				spells.append(s)
		var mis: String = str(c.get("mi_spell", ""))
		if mis != "":
			if not spells.has(mis):
				spells.append(mis)
			var stored_fc: Dictionary = c.get("free_casts", {})
			free_casts[mis] = {"max": 1, "current": int(stored_fc.get(mis, {}).get("current", 1))}
	var lin: Dictionary = sp.get("lineages", {}).get(str(c.get("lineage", "")), {})
	for s in lin.get("cantrips", []):
		if not spells.has(s):
			spells.append(s)
		if spellcasting.is_empty():
			spellcasting = {"ability": "int", "mod": int(mods["int"]), "dc": 8 + int(mods["int"]) + pb, "attack": int(mods["int"]) + pb}
	if features.has("channel_divinity"):
		for s in CHANNEL_DIVINITY_ACTIONS + (["preserve_life"] if features.has("preserve_life") else []):
			if not spells.has(s) and not db.spell(s).is_empty():
				spells.append(s)
	var sneak := ""
	if features.has("sneak_attack"):
		sneak = str(cls.get("sneak_attack", {}).get(str(lvl), "1d6"))
	var init := int(mods["dex"]) + (pb if features.has("alert") else 0)
	return {"abilities": ab, "mods": mods, "pb": pb, "level": lvl, "hp_max": hp_max_for(c, db), "ac": ac,
		"ac_mage_armor": ac_mage, "speed": speed, "initiative": init, "saves": saves, "skills": skills,
		"attacks_per_action": 2 if features.has("extra_attack") else 1,
		"skill_prof": prof, "passive_perception": 10 + int(skills["perception"]), "attacks": attacks,
		"spellcasting": spellcasting, "spells": spells, "slots": slots, "free_casts": free_casts,
		"resources": res_out, "features": features, "sneak_dice": sneak, "size": str(c.get("size", sp.get("size", "medium"))),
		"darkvision": int(sp.get("darkvision", 0)), "resist": sp.get("resistances", []).duplicate(),
		"armor_name": armor.get("name", "bez zbroje"), "shield": shield, "hb_features": hb_features,
		"resource_info": res_info, "subclass_name": str(subc.get("name", "")) if lvl >= int(subc.get("level", 99)) else ""}


static func weapon_attacks(wd: Dictionary, mods: Dictionary, pb: int, proficient: bool, mastery: bool,
		features: Array, shield: bool) -> Array:
	var props: Array = wd.get("properties", [])
	var is_melee: bool = wd.get("kind", "melee") == "melee"
	var ab := "str" if is_melee else "dex"
	if props.has("finesse"):
		ab = "str" if int(mods["str"]) >= int(mods["dex"]) else "dex"
	var m := int(mods[ab])
	var dice: String = str(wd.get("damage", {}).get("dice", "1d4"))
	var two_handed_grip := false
	if props.has("versatile") and not shield and str(wd.get("versatile_dice", "")) != "":
		dice = str(wd["versatile_dice"])
		two_handed_grip = true
	if props.has("two_handed"):
		two_handed_grip = true
	var dtype: String = str(wd.get("damage", {}).get("type", "bludgeoning"))
	var to_hit := m + (pb if proficient else 0)
	var out: Array = []
	var base := {"id": wd["id"], "name": wd.get("name", wd["id"]), "weapon_id": wd["id"], "properties": props.duplicate(),
		"mastery": str(wd.get("mastery", "")) if mastery else "", "ability": ab, "ability_mod": m, "source": "weapon"}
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
			t["damage"] = [{"dice": str(wd.get("damage", {}).get("dice", "1d4")), "bonus": m, "type": dtype}]
			out.append(t)
	else:
		var r := base.duplicate(true)
		r["kind"] = "ranged"
		r["range"] = wd.get("range", [80, 320]).duplicate()
		r["to_hit"] = to_hit + (2 if features.has("fighting_style_archery") else 0)
		r["damage"] = [{"dice": dice, "bonus": m, "type": dtype}]
		out.append(r)
	return out


# --- Portrét ---------------------------------------------------------------------------
# Id obrázku v client/theme/portraits (bez přípony). Postava si ho může zvolit; jinak výchozí podle rasy,
# povolání a (stabilně podle id) ženské či mužské varianty. Server jen hlídá tvar id – chybí-li obrázek,
# klient kreslí kolečko s iniciálami.

static func valid_portrait(p) -> bool:
	return p is String and RegEx.create_from_string("^[a-z0-9_]{1,48}$").search(p) != null


static func default_portrait(c: Dictionary) -> String:
	var g := "f" if abs(hash(str(c.get("id", c.get("name", ""))))) % 2 == 1 else "m"
	return "pc_%s_%s_%s" % [str(c.get("species", "human")), str(c.get("class", "fighter")), g]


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
	cr["hp"] = clampi(int(hp.get("current", d["hp_max"])), 0, int(d["hp_max"]))
	cr["temp_hp"] = int(hp.get("temp", 0))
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
	cr["resist"] = d["resist"].duplicate()
	cr["masteries"] = c.get("weapon_masteries", []).duplicate()
	cr["sneak_dice"] = d["sneak_dice"]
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
	return cr


static func sync_from_creature(c: Dictionary, cr: Dictionary) -> Dictionary:
	# Po souboji: přenes HP, zdroje, sloty, stavy zpět na postavu. Vrací změněnou kopii postavy.
	var out := c.duplicate(true)
	# Dočasné zvýšení maxima (Aid) platí jen v souboji – na kartu se vrací základní maximum.
	var base_max := int(cr.get("hp_max", 1)) - int(cr.get("hp_max_bonus", 0))
	out["hp"] = {"max": base_max, "current": mini(base_max, int(cr.get("hp", 0))), "temp": int(cr.get("temp_hp", 0))}
	out["resources"] = cr.get("resources", {}).duplicate(true)
	out["slots"] = cr.get("slots", {}).duplicate(true)
	out["free_casts"] = cr.get("free_casts", {}).duplicate(true)
	out["heroic_inspiration"] = bool(cr.get("inspiration", false))
	var conds: Array = []
	for x in cr.get("conditions", []):
		if ["exhaustion", "poisoned", "prone", "unconscious", "blinded", "deafened", "charmed", "frightened"].has(str(x.get("id", ""))):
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
