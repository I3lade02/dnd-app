# dev_seed.gd – režim --dev: uživatelé dm, hrac1, hrac2, hrac3 BEZ hesel a demo kampaň (mapa, encounter,
# předpřipravené postavy, wiki). NIKDY nepoužívat v produkci (viz DEPLOY.md).
class_name DevSeed
extends RefCounted

const DEMO_DIR := "res://data/demo/"
const DEV_USERS := ["dm", "hrac1", "hrac2", "hrac3"]


static func seed(core) -> void:
	var users := {}
	for name in DEV_USERS:
		users[name] = core.auth.ensure_dev_user(name)
	if core.index.has("demo"):
		return
	var camp: Campaign = core.create_campaign("Demo kampaň", users["dm"], "demo")
	load_demo_content(camp, core.assets, core.now_ms())
	for name in ["hrac1", "hrac2", "hrac3"]:
		camp.emit(Campaign.MEMBER_JOINED, {"user_id": users[name]["id"], "username": name, "role": "player"})
	core.update_meta(camp)
	camp.save_snapshot()
	core.log_line("DEV: vytvořena demo kampaň a uživatelé dm, hrac1, hrac2, hrac3 (bez hesel)")


static func load_demo_content(camp: Campaign, assets: AssetStore, now_ms: int) -> void:
	# Mapa, encounter, wiki a předpřipravené postavy (schválené, bez vlastníka – hráči si je vyberou).
	var info: Dictionary = JsonUtil.load_file(DEMO_DIR + "campaign.json", {})
	camp.emit(Campaign.CAMPAIGN_INFO, {"name": str(info.get("name", camp.state.get("name", ""))),
		"description": str(info.get("description", ""))}, "all")
	var m: Dictionary = MapData.normalize(JsonUtil.load_file(DEMO_DIR + "map_cave1.json", {}))
	if not m.is_empty():
		if m.get("background") is Dictionary:
			var bg: Dictionary = m["background"]
			var bytes := FileAccess.get_file_as_bytes(DEMO_DIR + "map_cave1_bg.bin")
			var saved := assets.store(bytes, str(bg["mime"]), "demo", camp.id, now_ms)
			if saved.get("asset_id", "") != bg["asset_id"]:
				push_warning("Nelze načíst obrázek demo jeskyně. Použiji mapu bez podkladu.")
				m["background"] = null
		camp.emit(Campaign.MAP_SAVED, {"map": m}, "dm")
		camp.emit(Campaign.FOG_CHANGED, {"map_id": m["id"], "enabled": bool(m.get("vision", {}).get("enabled", false)),
			"revealed": m.get("vision", {}).get("revealed", [])}, "dm")
	for enc in JsonUtil.load_file(DEMO_DIR + "encounters.json", []):
		camp.emit(Campaign.ENCOUNTER_SAVED, {"encounter": enc}, "dm")
	for w in info.get("wiki", []):
		camp.emit(Campaign.WIKI_SAVED, {"obj": w}, "dm")
	var db: ContentDB = camp.engine.content
	for choices in JsonUtil.load_file(DEMO_DIR + "premade.json", []):
		var b := CharacterBuilder.build(choices, db)
		if not b["ok"]:
			push_error("Demo postava %s: %s" % [choices.get("id"), str(b["errors"])])
			continue
		var ch: Dictionary = b["character"]
		ch["id"] = choices["id"]
		ch["owner_user_id"] = ""
		ch["approved"] = true
		ch["premade"] = true
		ch["description"] = str(choices.get("description", ""))
		ch["token_color"] = str(choices.get("token_color", "#4a7fc0"))
		camp.emit(Campaign.CHARACTER_SAVED, {"character": ch}, "all")
