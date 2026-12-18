# feature_info.gd – české názvy a krátké popisy schopností povolání, druhů a featů (pro kartu postavy
# a dialog postupu na úroveň). Popisy jsou vlastní shrnutí pravidel SRD 5.2.1.
class_name FeatureInfo
extends RefCounted

const INFO := {
	"fighting_style": ["Fighting Style", "Bojový styl (feat)."],
	"second_wind": ["Second Wind", "Bonusová akce: vyléčíš si 1d10 + úroveň."],
	"weapon_mastery": ["Weapon Mastery", "Vlastnosti mistrovství u vybraných zbraní."],
	"action_surge": ["Action Surge", "Jednou za krátký odpočinek akce navíc ve svém tahu."],
	"tactical_mind": ["Tactical Mind", "Neúspěšné ověření: utrať Second Wind a přičti 1d10 (řeší DM ručně)."],
	"improved_critical": ["Improved Critical", "Kritický zásah zbraní už na 19–20."],
	"remarkable_athlete": ["Remarkable Athlete", "Výhoda na iniciativu a ověření Athletics."],
	"expertise": ["Expertise", "Dvojnásobný zdatnostní bonus u vybraných dovedností."],
	"sneak_attack": ["Sneak Attack", "Jednou za tah zranění navíc (finesse / na dálku, výhoda nebo spojenec u cíle)."],
	"thieves_cant": ["Thieves' Cant", "Tajná řeč zlodějů."],
	"cunning_action": ["Cunning Action", "Dash, Disengage nebo Hide jako bonusová akce."],
	"steady_aim": ["Steady Aim", "Bonusová akce: výhoda na další útok, pokud ses v tahu nepohnul."],
	"fast_hands": ["Fast Hands", "Utilize nebo Sleight of Hand jako bonusová akce."],
	"second_story_work": ["Second-Story Work", "Šplhání rychlostí chůze (mapa šplhání neřeší)."],
	"spellcasting": ["Spellcasting", "Sesílání kouzel."],
	"divine_order": ["Divine Order", "Protector (zbroj a zbraně) nebo Thaumaturge (cantrip navíc)."],
	"channel_divinity": ["Channel Divinity", "2× za odpočinek: Divine Spark (léčení / zranění 1d8 + Wis) nebo Turn Undead."],
	"disciple_of_life": ["Disciple of Life", "Léčivá kouzla ze slotu vyléčí navíc 2 + kruh slotu."],
	"preserve_life": ["Preserve Life", "Channel Divinity: 5× úroveň HP zkrvaveným spojencům (do poloviny maxima)."],
	"ritual_adept": ["Ritual Adept", "Rituály z knihy kouzel."],
	"arcane_recovery": ["Arcane Recovery", "Po krátkém odpočinku obnova slotů (řeší DM)."],
	"scholar": ["Scholar", "Expertise v jedné vědomostní dovednosti."],
	"evocation_savant": ["Evocation Savant", "2 evokační kouzla do knihy zdarma."],
	"potent_cantrip": ["Potent Cantrip", "Mine-li cantrip nebo cíl uspěje v záchraně, utrží polovinu zranění."],
	"subclass": ["Podtřída", ""],
	"darkvision": ["Darkvision", "Vidění ve tmě."],
	"dwarven_resilience": ["Dwarven Resilience", "Odolnost proti jedu, výhoda proti Poisoned."],
	"dwarven_toughness": ["Dwarven Toughness", "+1 HP za úroveň."],
	"stonecunning": ["Stonecunning", "Tremorsense v kamenném prostředí (řeší DM)."],
	"fey_ancestry": ["Fey Ancestry", "Výhoda proti Charmed."],
	"keen_senses": ["Keen Senses", "Zdatnost v Insight, Perception nebo Survival."],
	"trance": ["Trance", "Dlouhý odpočinek za 4 hodiny."],
	"brave": ["Brave", "Výhoda proti Frightened."],
	"halfling_nimbleness": ["Halfling Nimbleness", "Projdeš prostorem větších tvorů."],
	"luck": ["Luck", "Přehoď přirozenou 1 na d20."],
	"naturally_stealthy": ["Naturally Stealthy", "Skrytí za většími tvory."],
	"adrenaline_rush": ["Adrenaline Rush", "Dash bonusovou akcí + dočasné HP."],
	"relentless_endurance": ["Relentless Endurance", "Jednou za dlouhý odpočinek zůstaneš na 1 HP."],
	"resourceful": ["Resourceful", "Heroic Inspiration po dlouhém odpočinku."],
	"skillful": ["Skillful", "Dovednost navíc."],
	"versatile": ["Versatile", "Origin feat navíc."],
	"alert": ["Alert", "Zdatnostní bonus k iniciativě."],
	"savage_attacker": ["Savage Attacker", "Jednou za tah lepší ze dvou hodů zranění zbraní."],
	"magic_initiate": ["Magic Initiate", "2 cantripy a kouzlo 1. kruhu 1× zdarma."],
}


static func name_of(fid: String) -> String:
	return str(INFO.get(fid, [fid.capitalize(), ""])[0])


static func desc_of(fid: String) -> String:
	return str(INFO.get(fid, ["", ""])[1])


static func features_at(db: ContentDB, class_id: String, level: int) -> Array:
	# Schopnosti, které povolání získá právě na úrovni level (včetně podtřídy).
	var cls := db.klass(class_id)
	var out: Array = []
	for f in cls.get("levels", {}).get(str(level), {}).get("features", []):
		if f == "subclass":
			var sc: Dictionary = cls.get("subclass", {})
			out.append("subclass:" + str(sc.get("name", "")))
			for sf in sc.get("features", []):
				out.append(sf)
		else:
			out.append(f)
	return out
