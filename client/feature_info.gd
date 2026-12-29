# feature_info.gd – české názvy a krátké popisy schopností povolání, druhů a featů (pro kartu postavy
# a dialog postupu na úroveň). Popisy jsou vlastní shrnutí pravidel SRD 5.2.1.
class_name FeatureInfo
extends RefCounted

static var _options := {}

const INFO := {
	"fighting_style": ["Fighting Style", "Bojový styl (feat)."],
	"second_wind": ["Second Wind", "Bonusová akce: vyléčíš si 1d10 + úroveň."],
	"weapon_mastery": ["Weapon Mastery", "Vlastnosti mistrovství u vybraných zbraní."],
	"action_surge": ["Action Surge", "Jednou za krátký odpočinek akce navíc ve svém tahu."],
	"tactical_mind": ["Tactical Mind", "Neúspěšné ověření v souboji: +1d10 za Second Wind; když to nestačí, použití zůstane."],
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
	"channel_divinity": ["Channel Divinity", "Divine Spark (léčení / zranění 1d8 + Wis, od 7. úrovně 2d8) nebo Turn Undead; krátký odpočinek vrátí jedno použití."],
	"disciple_of_life": ["Disciple of Life", "Léčivá kouzla ze slotu vyléčí navíc 2 + kruh slotu."],
	"preserve_life": ["Preserve Life", "Channel Divinity: 5× úroveň HP zkrvaveným spojencům (do poloviny maxima)."],
	"ritual_adept": ["Ritual Adept", "Rituály z knihy kouzel."],
	"arcane_recovery": ["Arcane Recovery", "Jednou za dlouhý odpočinek vrátí krátký odpočinek část slotů (součet kruhů do poloviny úrovně)."],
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
	"asi": ["Ability Score Improvement", "+2 jedné vlastnosti, nebo +1 dvěma (nejvýš 20)."],
	"extra_attack": ["Extra Attack", "Akcí Attack dva útoky."],
	"tactical_shift": ["Tactical Shift", "Second Wind: pohyb o polovinu rychlosti bez příležitostných útoků."],
	"cunning_strike": ["Cunning Strike", "Za 1d6 Sneak Attacku: Trip, Poison nebo Withdraw (zapni u útoku)."],
	"uncanny_dodge": ["Uncanny Dodge", "Reakce: zranění ze zásahu na polovinu."],
	"sear_undead": ["Sear Undead", "Turn Undead navíc zraní (Wis × d8 zářivě)."],
	"mindless_rage": ["Mindless Rage", "V Rage jsi imunní vůči Charmed a Frightened; vstup do Rage je ukončí."],
	"feral_instinct": ["Feral Instinct", "Výhoda na iniciativu."],
	"instinctive_pounce": ["Instinctive Pounce", "Při vstupu do Rage pohyb navíc o polovinu rychlosti."],
	"brutal_strike": ["Brutal Strike", "S Reckless Attack se u jednoho útoku vzdáš výhody: zásah +1d10 a odhození o 15 stop, nebo rychlost cíle −15."],
	"retaliation": ["Retaliation", "Zraní-li tě tvor do 5 stop, vrátíš mu reakcí úder zblízka."],
	"magical_discoveries": ["Magical Discoveries", "Dvě kouzla ze seznamů Cleric, Druid nebo Wizard, vždy připravená."],
	"countercharm": ["Countercharm", "Reakce: tvor do 30 stop přehodí s výhodou záchranu proti Charmed nebo Frightened."],
	"magical_secrets": ["Magical Secrets", "Připravená kouzla vybíráš i ze seznamů Cleric, Druid a Wizard."],
	"blessed_healer": ["Blessed Healer", "Když kouzlem ze slotu vyléčíš někoho jiného, vyléčíš si 2 + kruh slotu."],
	"blessed_strikes": ["Blessed Strikes", "Divine Strike (zásah zbraní +1d8) nebo Potent Spellcasting (+Wis ke cantripům)."],
	"divine_intervention": ["Divine Intervention", "Jednou za dlouhý odpočinek akcí kterékoli kouzlo Cleric do 5. kruhu, bez slotu a materiálu."],
	"natural_recovery": ["Natural Recovery", "Jedno kouzlo kruhu zdarma za dlouhý odpočinek; po krátkém odpočinku se vrátí část slotů."],
	"natural_recovery_cast": ["Natural Recovery: kouzlo", "Jedno kouzlo kruhu bez slotu."],
	"natural_recovery_slots": ["Natural Recovery: sloty", "Krátký odpočinek vrátí sloty do poloviny úrovně."],
	"elemental_fury": ["Elemental Fury", "Potent Spellcasting (+Wis ke cantripům) nebo Primal Strike (zásah +1d8 živlem)."],
	"natures_ward": ["Nature's Ward", "Imunita vůči Poisoned a rezistence podle krajiny kruhu."],
	"additional_fighting_style": ["Additional Fighting Style", "Druhý bojový styl."],
	"indomitable": ["Indomitable", "Jednou za dlouhý odpočinek přehodíš neúspěšnou záchranu s bonusem podle úrovně."],
	"tactical_master": ["Tactical Master", "Mistrovství zbraně můžeš u útoku nahradit za Push, Sap nebo Slow."],
	"heroic_warrior": ["Heroic Warrior", "Začneš-li v souboji tah bez Heroic Inspiration, dostaneš ji."],
	"empowered_strikes": ["Empowered Strikes", "Údery beze zbraně zraňují silou (Force), když je to pro tebe lepší."],
	"wholeness_of_body": ["Wholeness of Body", "Bonusová akce: vyléčíš si kostku bojových umění + Wis."],
	"evasion": ["Evasion", "Záchrana Dex na půlku zranění: úspěch nic, neúspěch jen půlka."],
	"acrobatic_movement": ["Acrobatic Movement", "Ve svém tahu běháš po stěnách a po hladině (řeší DM)."],
	"heightened_focus": ["Heightened Focus", "Flurry of Blows dává 3 údery, Patient Defense dočasné HP, Step of the Wind vezme s sebou spojence (řeší DM)."],
	"self_restoration": ["Self-Restoration", "Na konci tahu ze sebe setřeseš Charmed, Frightened nebo Poisoned."],
	"aura_of_protection": ["Aura of Protection", "Ty a spojenci do 10 stop máte na záchrany +Charisma."],
	"aura_of_devotion": ["Aura of Devotion", "V auře jsou všichni imunní vůči Charmed."],
	"aura_of_courage": ["Aura of Courage", "V auře jsou všichni imunní vůči Frightened."],
	"abjure_foes": ["Abjure Foes", "Channel Divinity: nepřátelé do 60 stop (až Cha) hází Wis, jinak Frightened a zvládnou jen pohyb, akci, nebo bonusovou akci."],
	"roving": ["Roving", "+10 stop rychlosti bez těžké zbroje, šplhání a plavání celou rychlostí."],
	"defensive_tactics": ["Defensive Tactics", "Escape the Horde nebo Multiattack Defense."],
	"tireless": ["Tireless", "Akce: 1d8 + Wis dočasných HP; krátký odpočinek sníží vyčerpání o 1."],
	"reliable_talent": ["Reliable Talent", "U ovládaných dovedností platí hod 9 a níž jako 10."],
	"supreme_sneak": ["Supreme Sneak", "Cunning Strike navíc: Stealth Attack – útok tě neodhalí, když skončíš tah za ¾ krytím."],
	"elemental_affinity": ["Elemental Affinity", "Rezistence vůči zvolenému typu a +Charisma k jednomu hodu na zranění kouzla toho typu."],
	"sorcery_incarnate": ["Sorcery Incarnate", "Innate Sorcery jde i za 2 Sorcery Points; dokud trvá, smíš na kouzlo použít dvě metamagie."],
	"dark_ones_own_luck": ["Dark One's Own Luck", "K neúspěšné záchraně nebo ověření přidáš 1d10 (tolikrát, kolik Charisma)."],
	"contact_patron": ["Contact Patron", "Contact Other Plane vždy připravené, jednou zdarma a bez rizika."],
	"fiendish_resilience": ["Fiendish Resilience", "Rezistence vůči zvolenému typu zranění, po dlouhém odpočinku jde změnit."],
	"sculpt_spells": ["Sculpt Spells", "Tvoje evokace ušetří až 1 + kruh kouzla spojenců v oblasti."],
	"empowered_evocation": ["Empowered Evocation", "+Int k jednomu hodu na zranění evokačního kouzla."],
	"memorize_spell": ["Memorize Spell", "Po krátkém odpočinku vyměníš jedno připravené kouzlo (tlačítko na kartě)."],
	"rage": ["Rage", "Bonusová akce: rezistence vůči fyzickému zranění, +2 zranění útoky Silou (od 9. úrovně +3), výhoda na Sílu; nelze sesílat."],
	"unarmored_defense_barbarian": ["Unarmored Defense", "Beze zbroje AC 10 + Dex + Con (štít smí)."],
	"danger_sense": ["Danger Sense", "Výhoda na záchrany Dex."],
	"reckless_attack": ["Reckless Attack", "Výhoda na útoky Silou, ale i na útoky proti tobě."],
	"primal_knowledge": ["Primal Knowledge", "Dovednost navíc; v Rage jde Acrobatics, Intimidation, Perception, Stealth a Survival Silou."],
	"fast_movement": ["Fast Movement", "+10 stop rychlosti bez těžké zbroje."],
	"frenzy": ["Frenzy", "Reckless Attack v Rage: první zásah v tahu +2d6."],
	"bardic_inspiration": ["Bardic Inspiration", "Bonusová akce: spojenec dostane kostku k neúspěšnému hodu."],
	"jack_of_all_trades": ["Jack of All Trades", "Polovina zdatnostního bonusu k dovednostem bez zdatnosti."],
	"lore_proficiencies": ["Bonus Proficiencies", "Tři dovednosti navíc."],
	"cutting_words": ["Cutting Words", "Reakce: odečti kostku inspirace od zásahu nepřítele nebo od zranění, které by spoluhráče srazilo (ověření řeší DM)."],
	"font_of_inspiration": ["Font of Inspiration", "Inspirace se vrací i krátkým odpočinkem nebo za slot; kostka d8, od 10. úrovně d10."],
	"druidic": ["Druidic", "Tajný jazyk druidů, vždy připravené Speak with Animals."],
	"primal_order": ["Primal Order", "Magician (cantrip navíc) nebo Warden (válečné zbraně, střední zbroj)."],
	"primal_order_magician": ["Primal Order: Magician", "Cantrip navíc, +Wis k Arcana a Nature."],
	"primal_order_warden": ["Primal Order: Warden", "Válečné zbraně a střední zbroj."],
	"wild_shape": ["Wild Shape", "Bonusová akce: podoba zvířete, tvoje HP a dočasné HP podle úrovně."],
	"wild_companion": ["Wild Companion", "Find Familiar za použití Wild Shape nebo slot (řeší DM)."],
	"wild_resurgence": ["Wild Resurgence", "Bez použití Wild Shape: slot za jedno použití (jednou za tah)."],
	"wild_resurgence_slot": ["Wild Resurgence: slot", "Jednou za dlouhý odpočinek Wild Shape za slot 1. kruhu."],
	"land_spells": ["Circle Spells", "Kouzla podle druhu krajiny jsou vždy připravená."],
	"lands_aid": ["Land's Aid", "Akce za Wild Shape: 2d6 nekroticky nepřátelům v kouli, spojenec si vyléčí 2d6 (od 10. úrovně 3d6)."],
	"land_arid": ["Arid Land", "Kouzla pouští."], "land_polar": ["Polar Land", "Kouzla ledu."],
	"land_temperate": ["Temperate Land", "Kouzla mírného pásma."], "land_tropical": ["Tropical Land", "Kouzla tropů."],
	"martial_arts": ["Martial Arts", "Údery a zbraně Monka přes Dex s kostkou bojových umění, úder bonusovou akcí."],
	"unarmored_defense_monk": ["Unarmored Defense", "Beze zbroje a štítu AC 10 + Dex + Wis."],
	"monks_focus": ["Monk's Focus", "Focus Points: Flurry of Blows, Patient Defense, Step of the Wind."],
	"focus": ["Focus Points", "Vrací se krátkým odpočinkem."],
	"unarmored_movement": ["Unarmored Movement", "+10 stop rychlosti beze zbroje a štítu (od 6. úrovně +15, od 10. +20)."],
	"uncanny_metabolism": ["Uncanny Metabolism", "Na začátku souboje: všechny Focus Points a léčení, jednou za dlouhý odpočinek."],
	"deflect_attacks": ["Deflect Attacks", "Reakce: sníží fyzické zranění o 1d10 + Dex + úroveň; na nule ho za 1 Focus Point vrátíš."],
	"slow_fall": ["Slow Fall", "Reakce: zranění pádem −5× úroveň (řeší DM)."],
	"stunning_strike": ["Stunning Strike", "1 Focus při zásahu: záchrana Con, jinak Stunned."],
	"open_hand_technique": ["Open Hand Technique", "Flurry of Blows: Topple, Push nebo Addle."],
	"lay_on_hands": ["Lay On Hands", "Bonusová akce: léčení dotekem ze zásoby 5× úroveň; 5 HP ukončí Poisoned."],
	"paladins_smite": ["Paladin's Smite", "Vždy připravený Divine Smite, jednou zdarma."],
	"divine_sense": ["Channel Divinity: Divine Sense", "Bonusová akce: vnímáš nebešťany, běsy a nemrtvé do 60 stop (řeší DM)."],
	"faithful_steed": ["Faithful Steed", "Vždy připravené Find Steed, jednou zdarma."],
	"sacred_weapon": ["Sacred Weapon", "Channel Divinity: +Charisma k zásahu zbraní na blízko (10 minut)."],
	"favored_enemy": ["Favored Enemy", "Hunter's Mark vždy připravené, 2× zdarma (od 5. úrovně 3×, od 9. 4×)."],
	"deft_explorer": ["Deft Explorer", "Expertise v jedné dovednosti, dva jazyky."],
	"hunters_lore": ["Hunter's Lore", "U cíle s Hunter's Mark znáš imunity, rezistence a slabiny (řekne DM)."],
	"hunters_prey": ["Hunter's Prey", "Colossus Slayer nebo Horde Breaker."],
	"colossus_slayer": ["Colossus Slayer", "Jednou za tah +1d8 zranění zraněnému cíli."],
	"horde_breaker": ["Horde Breaker", "Jednou za tah útok na jiného tvora vedle prvního cíle."],
	"innate_sorcery": ["Innate Sorcery", "Bonusová akce, 2×: minutu DC +1 a výhoda na útoky kouzlem."],
	"font_of_magic": ["Font of Magic", "Sorcery Points; sloty lze měnit na body a zpět."],
	"sorcery_points": ["Sorcery Points", "Vrací se dlouhým odpočinkem."],
	"metamagic": ["Metamagic", "Úpravy kouzel za Sorcery Points: dvě, od 10. úrovně čtyři."],
	"sorcerous_restoration": ["Sorcerous Restoration", "Krátký odpočinek vrátí Sorcery Points (polovina úrovně), jednou za dlouhý."],
	"draconic_resilience": ["Draconic Resilience", "+1 HP za úroveň, beze zbroje AC 10 + Dex + Cha."],
	"draconic_spells": ["Draconic Spells", "Kouzla drakoní krve jsou vždy připravená."],
	"eldritch_invocations": ["Eldritch Invocations", "Trvalá vylepšení; nabídka roste s úrovní."],
	"pact_magic": ["Pact Magic", "Málo slotů nejvyššího kruhu, vrací se krátkým odpočinkem."],
	"magical_cunning": ["Magical Cunning", "Minutový rituál mimo souboj: vrátí polovinu slotů (utrať zdroj na kartě)."],
	"dark_ones_blessing": ["Dark One's Blessing", "Padne-li nepřítel tebou nebo do 10 stop, dočasné HP Cha + úroveň."],
	"fiend_spells": ["Fiend Spells", "Kouzla patrona jsou vždy připravená."],
	"draconic_ancestry": ["Draconic Ancestry", "Dračí předek určuje dech a rezistenci."],
	"breath_weapon": ["Breath Weapon", "Místo jednoho útoku kužel 15 stop nebo čára 30 stop (záchrana Dex)."],
	"draconic_flight": ["Draconic Flight", "Bonusová akce: křídla na 10 minut, jednou za dlouhý odpočinek."],
	"gnomish_cunning": ["Gnomish Cunning", "Výhoda na záchrany Int, Wis a Cha."],
	"giant_ancestry": ["Giant Ancestry", "Dar obřího předka, tolikrát kolik zdatnostní bonus."],
	"powerful_build": ["Powerful Build", "Výhoda na únik z Grappled, větší nosnost."],
	"large_form": ["Large Form", "Bonusová akce: 10 minut rychlost +10 a výhoda na ověření Síly."],
	"clouds_jaunt": ["Cloud's Jaunt", "Bonusová akce: teleport 30 stop."],
	"fires_burn": ["Fire's Burn", "Při zásahu +1d10 ohněm."],
	"frosts_chill": ["Frost's Chill", "Při zásahu +1d6 chladem a rychlost −10."],
	"hills_tumble": ["Hill's Tumble", "Při zásahu cíl padá (Large a menší)."],
	"stones_endurance": ["Stone's Endurance", "Reakce: zranění −1d12 − Con."],
	"storms_thunder": ["Storm's Thunder", "Reakce: 1d8 hromu útočníkovi do 60 stop."],
	"otherworldly_presence": ["Otherworldly Presence", "Cantrip Thaumaturgy."],
	"stealth_disadvantage": ["Zbroj", "Nevýhoda na Stealth."],
	"fighting_style_archery": ["Archery", "+2 k zásahu na dálku."],
	"fighting_style_defense": ["Defense", "+1 AC ve zbroji."],
	"fighting_style_great_weapon": ["Great Weapon Fighting", "Obouruč: 1 a 2 na kostce zranění platí jako 3."],
	"fighting_style_two_weapon": ["Two-Weapon Fighting", "Modifikátor i ke zranění druhou rukou."],
	"blessed_warrior": ["Blessed Warrior", "Dva cantripy ze seznamu Cleric."],
	"druidic_warrior": ["Druidic Warrior", "Dva cantripy ze seznamu Druid."],
	"skilled": ["Skilled", "Tři dovednosti navíc."],
}


static func _option(fid: String) -> Dictionary:
	# Volby povolání (invokace, metamagie…) mají název a popis přímo v classes.json.
	if _options.is_empty():
		for c in ContentDB.load_default().all("classes"):
			for p in (c.get("picks", []) as Array) + (c.get("subclass", {}).get("picks", []) as Array):
				for o in p.get("options", []):
					_options[str(o["id"])] = o
	return _options.get(fid, {})


static func name_of(fid: String) -> String:
	if INFO.has(fid):
		return str(INFO[fid][0])
	return str(_option(fid).get("name", fid.capitalize()))


static func desc_of(fid: String) -> String:
	if INFO.has(fid):
		return str(INFO[fid][1])
	return str(_option(fid).get("desc", ""))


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
	out.append_array(cls.get("subclass", {}).get("levels", {}).get(str(level), {}).get("features", []))
	return out
