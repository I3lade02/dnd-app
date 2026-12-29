# event_format.gd – převod událostí na řádky logu (česky, BBCode barvy) a kategorie pro filtr logu.
class_name EventFormat
extends RefCounted

const ABIL := {"str": "Sil", "dex": "Obr", "con": "Odl", "int": "Int", "wis": "Mdr", "cha": "Cha"}
const DMG_CS := {"slashing": "sečné", "piercing": "bodné", "bludgeoning": "drtivé", "fire": "ohnivé", "cold": "mrazivé",
	"lightning": "bleskové", "thunder": "hromové", "radiant": "zářivé", "necrotic": "nekrotické", "poison": "jedové",
	"acid": "kyselinové", "force": "silové", "psychic": "psychické", "bond": "z pouta"}
const ROLL_KIND := {"attack": "útok", "damage": "zranění", "save": "záchrana", "check": "ověření", "initiative": "iniciativa",
	"death_save": "záchrana před smrtí", "heal": "léčení", "other": "hod"}


static func category(ev: Dictionary) -> String:
	match str(ev.get("type", "")):
		"roll", "save_resolved", "check_resolved", "attack_resolved", Campaign.HIDDEN_ROLL, Campaign.ROLL_REQUEST_RESULT, Campaign.ROLL_REQUESTED, Campaign.CHAT_ROLL:
			return "rolls"
		"damage_applied", "healed", "died", "dropped_to_zero", "temp_hp_set", "death_save_recorded", "stabilized", "revived", "hp_max_changed":
			return "damage"
		"dm_override", "undo", "hidden_changed", Campaign.ACTION_REQUESTED, "setting_changed":
			return "dm"
		Campaign.CHAT_MESSAGE:
			return "chat"
	return "other"


static func name_of(cs: ClientState, cid: String) -> String:
	return plain(_name_of(cs, cid))


static func plain(s: String) -> String:
	# Text od lidí nesmí v logu fungovat jako BBCode (barvy, obrázky, odkazy).
	return s.replace("[", "(").replace("]", ")")


static func _plain_data(v: Variant, depth: int = 0) -> Variant:
	# Kopie dat události s textem bez BBCode (jen do hloubky, ze které log čte).
	if v is String:
		return plain(v)
	if v is Dictionary and depth < 3:
		var out := {}
		for k in v:
			out[k] = _plain_data(v[k], depth + 1)
		return out
	return v


static func _name_of(cs: ClientState, cid: String) -> String:
	var c := cs.creature(cid)
	if c.is_empty():
		if cs.names.has(cid):
			return str(cs.names[cid])
		if cid.begins_with("pc_"):
			return str(cs.campaign.get("characters", {}).get(cid.substr(3), {}).get("name", "?"))
		var tok: Dictionary = cs.explore.get("tokens", {}).get(cid, {})
		if not tok.is_empty():
			return str(tok.get("name", "?"))
		return "?" if cid != "" else ""
	return str(c.get("name", cid))


static func _b(t: String, col: Color) -> String:
	return "[color=#%s]%s[/color]" % [col.to_html(false), t]


static func format(ev: Dictionary, cs: ClientState) -> String:
	var d: Dictionary = _plain_data(ev.get("data", {}))
	var t: String = ev.get("type", "")
	match t:
		"combat_started":
			return _b("Souboj začíná!", UISkin.ACCENT)
		"combat_ended":
			var xp := int(d.get("xp_total", 0))
			return _b("Souboj skončil." + (" XP za poražené: %d" % xp if xp > 0 and cs.is_dm() else ""), UISkin.ACCENT)
		"round_started":
			return _b("—— Kolo %d ——" % int(d.get("round", 1)), UISkin.ACCENT)
		"turn_started":
			return _b("» Na tahu: %s" % name_of(cs, str(d.get("creature_id", ""))), UISkin.ACCENT2)
		"moved":
			return "%s se přesouvá (%d ft)" % [name_of(cs, str(d.get("creature_id", ""))), int(d.get("cost_ft", 0))]
		"ride_started":
			return "%s nasedá na %s" % [name_of(cs, str(d.get("creature_id", ""))), name_of(cs, str(d.get("mount_id", "")))]
		"ride_ended":
			var rw := name_of(cs, str(d.get("creature_id", "")))
			return _b("%s padá ze sedla!" % rw, UISkin.DANGER) if bool(d.get("fell", false)) else "%s sesedá" % rw
		"mount_ready":
			return ""
		"forced_movement":
			var fw := name_of(cs, str(d.get("creature_id", "")))
			if str(d.get("reason", "")) == "swap":
				return "%s mění místo" % fw
			return "%s ustupuje na volné místo" % fw if str(d.get("reason", "")) == "space" else "%s je odhozen/a" % fw
		"attack_declared":
			return "%s útočí na %s (%s)" % [_b(name_of(cs, str(d.get("attacker_id", ""))), UISkin.TEXT),
				name_of(cs, str(d.get("target_id", ""))), str(d.get("name", ""))]
		"roll":
			return format_roll(d, cs)
		"attack_resolved":
			if bool(d.get("crit", false)):
				return _b("  KRITICKÝ ZÁSAH!", UISkin.ACCENT)
			if bool(d.get("hit", false)):
				return _b("  Zásah!", UISkin.OK)
			return _b("  Vedle.", UISkin.TEXT_DIM) + (" (Shield)" if bool(d.get("shielded", false)) else (" (Parry)" if bool(d.get("parried", false)) else ""))
		"damage_applied":
			var tn := name_of(cs, str(d.get("target_id", "")))
			var dt := str(d.get("damage_type", ""))
			var s := "  %s: %d %s" % [tn, int(d.get("amount", 0)), DMG_CS.get(dt, dt)]
			if d.has("hp_after"):
				s += " (HP %d/%d)" % [int(d["hp_after"]), int(d.get("hp_max", 0))]
			elif d.has("hp_status"):
				s += " (%s)" % UISkin.HP_STATUS_NAMES.get(str(d["hp_status"]), "")
			return _b(s, UISkin.DANGER)
		"healed":
			var hs := "  %s se léčí o %d" % [name_of(cs, str(d.get("target_id", ""))), int(d.get("amount", 0))]
			if d.has("hp_after"):
				hs += " (HP %d)" % int(d["hp_after"])
			return _b(hs, UISkin.OK)
		"hp_max_changed":
			var mx := "  %s: maximum HP " % name_of(cs, str(d.get("target_id", "")))
			if d.has("hp_max_after"):
				mx += "%d » %d" % [int(d.get("hp_max_before", 0)), int(d["hp_max_after"])]
			else:
				mx += "se mění"
			return _b(mx, UISkin.OK)
		"temp_hp_set":
			return "  %s má %d dočasných HP" % [name_of(cs, str(d.get("target_id", ""))), int(d.get("temp", 0))]
		"dropped_to_zero":
			return _b("  %s padá v bezvědomí!" % name_of(cs, str(d.get("creature_id", ""))), UISkin.DANGER)
		"died":
			return _b("  † %s umírá." % name_of(cs, str(d.get("creature_id", ""))), UISkin.DANGER)
		"revived":
			return _b("  %s se probírá!" % name_of(cs, str(d.get("creature_id", ""))), UISkin.OK)
		"stabilized":
			return _b("  %s je stabilizovaný." % name_of(cs, str(d.get("creature_id", ""))), UISkin.OK)
		"death_save_recorded":
			return "  %s: záchrany před smrtí %d× úspěch, %d× neúspěch" % [name_of(cs, str(d.get("creature_id", ""))), int(d.get("successes", 0)), int(d.get("failures", 0))]
		"condition_added":
			return "  %s: %s" % [name_of(cs, str(d.get("target_id", ""))), Conditions.label(str(d.get("condition", "")))]
		"condition_removed":
			return _b("  %s už není %s" % [name_of(cs, str(d.get("target_id", ""))), Conditions.label(str(d.get("condition", ""))).to_lower()], UISkin.TEXT_DIM)
		"spell_cast":
			var lvl := int(d.get("slot_level", 0))
			var tail := " (slot %d)" % lvl if lvl > 0 and not bool(d.get("free", false)) and not bool(d.get("repeat", false)) else ""
			if str(d.get("metamagic", "")) != "":
				tail += " – %s Spell" % " + ".join(Array(str(d["metamagic"]).split("+")).map(func(m): return str(m).capitalize()))
			if bool(d.get("repeat", false)):
				tail += " (pokračuje)"
			if str(d.get("spell_id", "")).begins_with("item:"):
				return "%s používá %s" % [_b(name_of(cs, str(d.get("caster_id", ""))), UISkin.TEXT), _b(str(d.get("name", "")), UISkin.ACCENT)]
			return "%s sesílá %s%s" % [_b(name_of(cs, str(d.get("caster_id", ""))), UISkin.TEXT), _b(str(d.get("name", "")), Color(0.75, 0.6, 1.0)), tail]
		"zone_added":
			return _b("  Na mapě vzniká oblast: %s" % str(d.get("zone", {}).get("name", "")), Color(0.75, 0.6, 1.0))
		"zone_removed":
			return "" if str(d.get("reason", "")) == "moved" else _b("  Oblast %s mizí" % str(d.get("name", "")), UISkin.TEXT_DIM)
		"shape_changed":
			var who := name_of(cs, str(d.get("creature_id", "")))
			return _b(("  %s se mění: %s" % [who, str(d.get("name", ""))] if who != str(d.get("name", "")) else "  Proměna: %s" % who) if str(d.get("form", "")) != "" else "  %s je zpět ve své podobě" % who, Color(0.6, 0.85, 0.5))
		"save_resolved":
			var ok := bool(d.get("success", false))
			var txt := "  %s – záchrana %s" % [name_of(cs, str(d.get("creature_id", ""))), ABIL.get(str(d.get("ability", "")), "")]
			if d.has("total"):
				txt += " %d" % int(d["total"])
			if d.has("dc"):
				txt += " vs DC %d" % int(d["dc"])
			return txt + (_b(" » úspěch", UISkin.OK) if ok else _b(" » neúspěch", UISkin.DANGER))
		"check_resolved":
			var sk := str(d.get("skill", ""))
			var line := "  %s – %s" % [name_of(cs, str(d.get("creature_id", ""))), Ability.SKILL_NAMES.get(sk, sk)]
			if d.has("total"):
				line += ": %d" % int(d["total"])
			if d.get("success") != null:
				line += _b(" » úspěch", UISkin.OK) if bool(d["success"]) else _b(" » neúspěch", UISkin.DANGER)
			return line
		"action_taken":
			return "%s: %s%s" % [name_of(cs, str(d.get("creature_id", ""))), str(d.get("name", "")), " (bonusová akce)" if bool(d.get("as_bonus", false)) else ""]
		"concentration_started":
			return _b("  %s se soustředí na %s" % [name_of(cs, str(d.get("creature_id", ""))), str(d.get("name", d.get("spell_id", "")))], UISkin.TEXT_DIM)
		"concentration_ended":
			return _b("  %s ztrácí koncentraci" % name_of(cs, str(d.get("creature_id", ""))), UISkin.TEXT_DIM)
		"reaction_prompted":
			if str(d.get("kind", "")) == "legendary":
				return ""      # ptá se po každém tahu, log by se utopil
			return _b("  … čeká se na reakci (%s)" % _prompt_kind(str(d.get("kind", ""))), UISkin.TEXT_DIM)
		"reaction_answered":
			var ch := str(d.get("choice", ""))
			if str(d.get("kind", "")) == "legendary":
				return ""
			return _b("  reakce: %s" % ("ne" if ["no", ""].has(ch) else ("hod zadán" if ch == "roll" else "ano")), UISkin.TEXT_DIM)
		"dm_override":
			var what := str(d.get("what", ""))
			var who := name_of(cs, str(d.get("target_id", "")))
			if d.has("after") and what == "hp":
				return _b("DM: %s HP » %d" % [who, int(d["after"])], UISkin.ACCENT)
			if d.has("after") and what == "side":
				return _b("%s je teď %s" % [who, {"party": "spojenec družiny", "neutral": "neutrální"}.get(str(d["after"]), "nepřítel")], UISkin.ACCENT)
			if d.has("after") and what == "controller":
				return _b("%s: ovládá %s" % [who, "DM" if str(d["after"]) == "dm" else plain(cs.member_name(str(d["after"])))], UISkin.ACCENT)
			return _b("DM upravil: %s (%s)" % [who, what], UISkin.ACCENT)
		"undo":
			return _b("« DM vrátil poslední akci", UISkin.ACCENT)
		"hidden_changed":
			return _b("%s %s" % [name_of(cs, str(d.get("creature_id", ""))), "je skrytý" if bool(d.get("hidden", false)) else "se objevuje!"], UISkin.ACCENT)
		"door_changed":
			return "Dveře se %s." % ("otevírají" if bool(d.get("open", false)) else "zavírají")
		"note":
			return _b(str(d.get("text", "")), UISkin.TEXT_DIM)
		"combatant_added":
			return "Do boje vstupuje %s" % str(d.get("creature", {}).get("name", "?"))
		"combatant_removed":
			return "%s opouští boj" % name_of(cs, str(d.get("creature_id", "")))
		"initiative_reordered":
			if bool(d.get("by_dm", false)):
				return _b("DM změnil pořadí iniciativy", UISkin.ACCENT)
			var names: Array = []
			for cid in d.get("order", []):
				var cc := cs.creature(str(cid))
				if not cc.is_empty():
					names.append(str(cc.get("name", cid)))
			return _b("Pořadí: " + ", ".join(names), UISkin.TEXT_DIM)
		Campaign.CHAT_MESSAGE:
			var to := str(d.get("to", ""))
			return "%s%s: %s" % [_b(str(d.get("from_name", "?")), UISkin.ACCENT2), " (šeptem)" if to != "" else "", str(d.get("text", ""))]
		Campaign.CHAT_ROLL:
			var cr := "• %s: %s%s %s" % [_b(str(d.get("from_name", "?")), UISkin.ACCENT2), str(d.get("label", "")) + " " if str(d.get("label", "")) != "" else "",
				str(d.get("dice", "")), str(d.get("results", []))]
			if d.has("dropped"):
				cr += " (%s, druhá %d)" % ["výhoda" if str(d.get("adv", "")) == "adv" else "nevýhoda", int(d["dropped"])]
			return cr + " = " + _b(str(int(d.get("total", 0))), UISkin.ACCENT) + (" (jen DM)" if bool(d.get("secret", false)) else "")
		Campaign.ROLL_REQUESTED:
			var rq: Dictionary = d.get("req", {})
			var what := "%s: %s" % [str(rq.get("char_name", "")), RollRequest.label_of(str(rq.get("kind", "")), str(rq.get("key", "")))]
			if rq.has("dc"):
				what += " (DC %d)" % int(rq["dc"])
			return _b("DM žádá o hod – " + what, UISkin.ACCENT2)
		Campaign.ROLL_REQUEST_RESULT:
			var line2 := "• %s: %s d20 %s %s = %d" % [str(d.get("char_name", "")), RollRequest.label_of(str(d.get("kind", "")), str(d.get("key", ""))),
				str(d.get("results", [])), Ability.fmt_mod(int(d.get("bonus", 0))), int(d.get("total", 0))]
			if bool(d.get("physical", false)):
				line2 += " (fyzická kostka)"
			if d.has("dc"):
				line2 += " vs DC %d" % int(d["dc"])
			if d.has("success"):
				return line2 + (_b(" » úspěch", UISkin.OK) if bool(d["success"]) else _b(" » neúspěch", UISkin.DANGER))
			return line2
		Campaign.HIDDEN_ROLL:
			if d.has("total"):
				return _b("• DM za plentou: %s %s = %d" % [str(d.get("label", "")), str(d.get("dice", "")), int(d["total"])], UISkin.ACCENT)
			return _b("• DM hází za plentou…", UISkin.TEXT_DIM)
		Campaign.CHARACTER_SAVED:
			if d.has("log"):
				var lg := str(d["log"])
				return _b("%s %s" % [str(d.get("character", {}).get("name", "")), lg], UISkin.ACCENT2) if lg != "" else ""
			return _b("Postava %s uložena" % str(d.get("character", {}).get("name", "")), UISkin.TEXT_DIM)
		Campaign.CHARACTER_APPROVED:
			return _b("DM %s postavu" % ("schválil" if bool(d.get("approved", true)) else "vrátil k úpravě"), UISkin.ACCENT)
		Campaign.CHARACTER_CLAIMED:
			return _b("Postava %s %s" % [str(cs.campaign.get("characters", {}).get(str(d.get("char_id", "")), {}).get("name", "")),
				"má nového hráče" if str(d.get("user_id", "")) != "" else "je volná"], UISkin.TEXT_DIM)
		Campaign.ITEM_GIVEN:
			var who_i := str(cs.campaign.get("characters", {}).get(str(d.get("char_id", "")), {}).get("name", "?"))
			var got: Array = []
			if str(d.get("item_name", "")) != "":
				got.append("%s%s" % [str(d["item_name"]), " ×%d" % int(d.get("qty", 1)) if int(d.get("qty", 1)) > 1 else ""])
			if int(d.get("gold", 0)) != 0:
				got.append("%+d zl" % int(d["gold"]))
			return _b("%s dostává: %s" % [plain(who_i), ", ".join(got)], UISkin.ACCENT2) if got.size() > 0 else ""
		TravelCommands.TIME:
			var tx := str(d.get("text", ""))
			return _b("%s%s" % [tx + " – " if tx != "" else "", Lasting.clock_text(int(d.get("clock", 0)))], UISkin.TEXT_DIM) if int(d.get("minutes", 0)) >= 60 or tx != "" else ""
		TravelCommands.SET:
			return ""
		TravelCommands.STAGE:
			return _b("Na cestě: %d mil, %s, %s%s" % [int(d.get("miles", 0)), str(d.get("terrain", "")), str(d.get("weather", "")),
				". V cíli: %s" % str(d["arrived"]) if str(d.get("arrived", "")) != "" else ""], UISkin.ACCENT2)
		TradeCommands.LOOT_OPENED:
			return _b("Kořist k rozebrání: %s" % str(d.get("title", "")), UISkin.ACCENT)
		TradeCommands.SHOP_OPENED:
			return _b("Otevřeno má obchod %s" % str(d.get("name", "")), UISkin.ACCENT)
		TradeCommands.LOOT_SAVED, TradeCommands.LOOT_TAKEN, TradeCommands.LOOT_DELETED, TradeCommands.SHOP_SAVED, TradeCommands.SHOP_STOCK, TradeCommands.SHOP_DELETED:
			return ""
		Campaign.XP_AWARDED:
			return _b("Postavy získávají %d XP" % int(d.get("amount", 0)), UISkin.ACCENT)
		SessionLog.STARTED:
			return _b("Začíná sezení %s%s" % [str(d.get("session", {}).get("date", "")),
				(" – " + str(d["session"]["goal"])) if str(d.get("session", {}).get("goal", "")) != "" else ""], UISkin.ACCENT)
		SessionLog.ENDED:
			return _b("Sezení skončilo – shrnutí je v Deníku", UISkin.ACCENT)
		SessionLog.RECAP:
			return _b("DM zapsal recap sezení (Deník)", UISkin.TEXT_DIM)
		WestMarches.AVAIL_SET, WestMarches.SCHEDULE_SETTING, WestMarches.BOARD_INTEREST, WestMarches.WORLD_SAVED:
			return ""
		WestMarches.PLANNED:
			var pl: Dictionary = d.get("plan", {})
			return _b("» Příští sezení: %s%s%s" % [ScheduleView.human_date(str(pl.get("date", ""))),
				(" v " + str(pl["time"])) if str(pl.get("time", "")) != "" else "",
				(" – " + str(pl["note"])) if str(pl.get("note", "")) != "" else ""], UISkin.OK)
		WestMarches.UNPLANNED:
			return _b("Termín %s zrušen" % ScheduleView.human_date(str(d.get("date", ""))), UISkin.DANGER)
		WestMarches.BOARD_POSTED:
			var post: Dictionary = d.get("post", {})
			if str(post.get("kind", "")) == "rumor":
				return _b("Na nástěnce je nová pověst: %s" % str(post.get("title", "")), UISkin.ACCENT2)
			return _b("%s navrhuje výpravu: %s" % [str(post.get("author_name", "")), str(post.get("title", ""))], UISkin.ACCENT2)
		WestMarches.BOARD_CHANGED:
			if bool(d.get("fields", {}).get("public", false)):
				return _b("Na nástěnce je nová pověst: %s" % str(d.get("title", "")), UISkin.ACCENT2)
			return ""
		WestMarches.BOARD_DELETED:
			return ""
		WestMarches.DT_REQUESTED:
			var rq: Dictionary = d.get("req", {})
			return _b("Downtime – %s: %s" % [str(rq.get("char_name", "")), str(WestMarches.DOWNTIME_KINDS.get(str(rq.get("kind", "")), ""))], UISkin.TEXT_DIM)
		WestMarches.DT_RESOLVED:
			return _b("DM %s downtime postavy %s" % ["zamítl" if str(d.get("status", "")) == "rejected" else "vyřídil", str(d.get("char_name", ""))], UISkin.ACCENT2)
		WestMarches.PIN_REVEALED:
			if str(d.get("name", "")) == "":
				return ""
			return _b("Na mapě světa přibylo místo: %s" % str(d["name"]), UISkin.ACCENT2)
		WestMarches.SAFETY_SET:
			if bool(d.get("safe", true)):
				return _b("%s je zpět v bezpečí" % str(d.get("name", "")), UISkin.OK)
			return _b("%s zůstává mimo bezpečí%s" % [str(d.get("name", "")), (" (" + str(d["where"]) + ")") if str(d.get("where", "")) != "" else ""], UISkin.DANGER)
		Homebrew.SAVED:
			var ho: Dictionary = d.get("obj", {})
			return _b("Homebrew (%s): %s uloženo" % [str(Homebrew.KINDS.get(str(d.get("kind", "")), "")).to_lower(), str(ho.get("name", ""))], UISkin.TEXT_DIM)
		Homebrew.DELETED:
			return _b("Homebrew: %s smazáno" % str(d.get("name", "")), UISkin.TEXT_DIM)
		"resource_spent", "resource_restored":
			if bool(d.get("manual", false)):
				return _b("%s: %s %d » %d (ručně)" % [name_of(cs, str(d.get("creature_id", ""))), str(d.get("label", str(d.get("resource", "")).trim_prefix("res:"))),
					int(d.get("before", 0)), int(d.get("after", 0))], UISkin.TEXT_DIM)
		Campaign.CHARACTER_LEVELED:
			return _b("» %s postupuje na úroveň %d! (HP max +%d)" % [str(d.get("name", "")), int(d.get("level", 0)), int(d.get("hp_gain", 0))], UISkin.OK)
		Campaign.REST_TAKEN:
			var hint: bool = not cs.is_dm() and d.get("characters", {}).values().any(func(x): return x is Dictionary and bool(x.get("rest_open", false)) and str(x.get("owner_user_id", "")) == cs.user_id())
			return _b("Družina si dává %s odpočinek" % ("dlouhý" if str(d.get("kind", "")) == "long_rest" else "krátký"), UISkin.ACCENT) \
				+ (" – na kartě postavy si můžeš změnit přípravu" if hint else "")
		Campaign.MEMBER_JOINED:
			return _b("%s se přidává ke kampani" % str(d.get("username", "")), UISkin.ACCENT2)
		Exploration.STARTED:
			return _b("Průzkum: %s" % str(d.get("map_name", "")), UISkin.ACCENT)
		Exploration.ENDED:
			return _b("Průzkum skončil", UISkin.TEXT_DIM)
		Exploration.HANDOUT_SENT:
			var h: Dictionary = d.get("handout", {})
			var what := "Text k přečtení" if str(h.get("kind", "")) == "read_aloud" else "Handout"
			var who := (" pro " + cs.member_name(str(h["to"]))) if str(h.get("to", "")) != "" else ""
			return _b("%s%s: %s" % [what, who, str(h.get("title", ""))], UISkin.ACCENT2)
		Exploration.TOKEN_SET:
			if cs.is_dm():
				return _b("Token %s%s" % [str(d.get("token", {}).get("name", "")), " (skrytý)" if bool(d.get("token", {}).get("hidden", false)) else ""], UISkin.TEXT_DIM)
		Campaign.DOOR_TOGGLED:
			return _b("%s %s dveře" % [str(d.get("by", "")), "otevírá" if bool(d.get("open", false)) else "zavírá"], UISkin.TEXT_DIM)
	return ""


static func format_roll(d: Dictionary, cs: ClientState) -> String:
	if bool(d.get("hidden", false)) and not d.has("total"):
		return _b("  • DM hází za plentou", UISkin.TEXT_DIM)
	var kind := str(d.get("kind", "other"))
	var res: Array = d.get("results", [])
	var mod := int(d.get("modifier", 0))
	var who := name_of(cs, str(d.get("roller_id", ""))) if str(d.get("roller_id", "")) != "" else ""
	var s := "  • %s%s %s %s" % [(who + ": ") if who != "" else "", ROLL_KIND.get(kind, kind), str(d.get("dice", "")), str(res)]
	if kind in ["attack", "save", "check", "initiative", "death_save"]:
		var adv := str(d.get("adv", "none"))
		if adv == "adv":
			s += " (výhoda)"
		elif adv == "dis":
			s += " (nevýhoda)"
	if mod != 0:
		s += " %s%d" % ["+" if mod > 0 else "", mod]
	if int(d.get("bless", 0)) > 0:
		s += " +%d Bless" % int(d["bless"])
	if int(d.get("bonus_dice", 0)) > 0:
		s += " +%d Guidance" % int(d["bonus_dice"])
	s += " = %d" % int(d.get("total", 0))
	if d.has("ac") and kind == "attack":
		s += " proti AC %d" % int(d["ac"])
	if bool(d.get("physical", false)):
		s += " (fyzická kostka)"
	if bool(d.get("hidden", false)):
		s += " [skrytý]"
	return _b(s, UISkin.TEXT_DIM.lightened(0.15))


static func _prompt_kind(k: String) -> String:
	match k:
		"opportunity_attack":
			return "příležitostný útok"
		"shield":
			return "Shield"
		"physical_roll":
			return "fyzický hod"
		"parry":
			return "Parry"
		"cutting_words":
			return "Cutting Words"
		"reduce_damage":
			return "snížení zranění"
		"retaliate":
			return "odveta"
		"counterspell":
			return "Counterspell"
		"redirect":
			return "Redirect Attack"
		"orb_leap":
			return "přeskok Chromatic Orb"
		"seeking_spell":
			return "Seeking Spell"
		"tactical_mind":
			return "Tactical Mind"
		"deflect_back":
			return "vrácení úderu"
		"bardic_inspiration":
			return "Bardic Inspiration"
		"heroic_inspiration":
			return "Heroic Inspiration"
		"dark_luck":
			return "Dark One's Own Luck"
		"legendary":
			return "legendární akce"
		"legendary_resistance":
			return "Legendary Resistance"
		"indomitable":
			return "Indomitable"
		"countercharm":
			return "Countercharm"
	return k
