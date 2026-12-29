# ui_trade.gd – UI test obchodů a kořisti: nový obchod, nákup, prodej, kořist ze souboje, rozdělení peněz, pohled hráče.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_trade.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_trade"
var cm
var tv: TradeView


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	cm = load("res://client/client_main.gd").new()
	cm.local_data_dir = out_dir.path_join("demo_%d" % Time.get_ticks_usec())
	cm.args = {"local": true}
	root.add_child(cm)
	await _wait(1.2)
	cm.screen.open_tab("Obchody")
	tv = cm.screen._trade
	await _wait(0.3)
	await _shot("t1_prazdno")
	tv._new_shop()
	tv.draft["kind"] = "smith"
	tv._reroll("name")
	tv.draft["portrait"] = str(UISkin.portraits_with_prefix("pc_")[0])
	tv.refresh(true)
	await _wait(0.4)
	await _shot("t2_uprava_obchodu")
	tv._add_item(func(_a, _b, _c): pass, true)
	await _wait(0.4)
	await _shot("t3_pridat_zbozi")
	_close_dialogs()
	tv._save_shop(true)
	tv._new_shop()
	tv._save_shop(false)
	await _wait(0.5)
	cm.send("dm.start_combat", {"encounter_id": cm.cs.campaign["encounters"].keys()[0], "character_ids": ["ch_mara", "ch_thorin", "ch_pip"]})
	await _wait(1.5)
	for c in cm.cs.combat_state().creatures():
		if str(c.get("side", "")) == "enemy":
			cm.send("dm.set_hp", {"creature_id": c["id"], "hp": 0})
	await _wait(0.8)
	cm.send("dm.end_combat", {})
	await _wait(2.0)
	print("obrazovka po souboji: ", cm.screen_kind)
	if cm.screen_kind != "campaign":
		cm._show_campaign()
		await _wait(0.5)
	cm.screen.open_tab("Obchody")
	tv = cm.screen._trade
	tv.refresh(true)
	await _wait(0.4)
	await _shot("t4_po_souboji")
	tv.loot_from_fight(tv._fight_end())
	tv.draft["items"] = Items.add(tv.draft["items"], Loot.valuable("Stříbrný pohár", 25), 2)
	tv.refresh(true)
	await _wait(0.4)
	await _shot("t5_korist")
	tv._save_loot(true)
	await _wait(0.6)
	await _shot("t6_prehled")
	var l: Dictionary = cm.cs.campaign["loots"].values()[0]
	tv.split_dialog(l)
	await _wait(0.4)
	await _shot("t7_rozdelit")
	_close_dialogs()
	cm.send(Protocol.LOOT_SPLIT, {"loot_id": l["id"], "char_ids": ["ch_mara", "ch_thorin", "ch_pip"]})
	cm.send(Protocol.LOOT_TAKE, {"loot_id": l["id"], "char_id": "ch_thorin", "item": "val:2500:Stříbrný pohár", "qty": 2})
	await _wait(0.6)
	tv.shop_id = str(cm.cs.campaign["shops"].values().filter(func(s): return s["kind"] == "smith")[0]["id"])
	tv.who = "ch_thorin"
	tv.go("shop")
	await _wait(0.4)
	await _shot("t8_nakup")
	var s: Dictionary = cm.cs.campaign["shops"][tv.shop_id]
	var e: Dictionary = s["stock"][0]
	tv._deal(s, cm.cs.campaign["characters"]["ch_thorin"], str(e["item"]), Shop.price(tv.db, s, e), int(e["qty"]), true)
	await _wait(0.4)
	await _shot("t9_koupit")
	_close_dialogs()
	tv.tab = "sell"
	tv.refresh(true)
	await _wait(0.4)
	await _shot("t10_prodej")
	cm.screen.show_sheet.emit("ch_thorin")
	await _wait(0.5)
	await _shot("t11_karta")
	print("hotovo")
	quit()


func _close_dialogs() -> void:
	for d in cm.find_children("*", "AcceptDialog", true, false):
		d.hide()
		d.queue_free()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
