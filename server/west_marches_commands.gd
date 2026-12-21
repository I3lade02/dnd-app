# west_marches_commands.gd – příkazy „wm.*“ (M10): plánovač, nástěnka, downtime, mapa světa, bezpečí postav.
# Kontroluje oprávnění (co smí hráč / jen DM) a vstupy; platný příkaz = události WestMarches.* v logu kampaně.
class_name WMCommands
extends RefCounted

const DM_ONLY := ["schedule_setting", "plan", "unplan", "downtime_resolve", "world_save", "pin_reveal", "safety"]


static func handle(r, conn_id: int, camp: Campaign, uid: String, is_dm: bool, cmd: String, p: Dictionary, rid: String) -> void:
	if DM_ONLY.has(cmd) and not is_dm:
		r._err(conn_id, "not_dm", "Tohle smí jen DM.", rid)
		return
	WestMarches.ensure(camp.state)
	var s: Dictionary = camp.state
	var g := camp.next_group()
	var evs: Array = []
	match cmd:
		"availability":
			var date := str(p.get("date", ""))
			var val := str(p.get("value", ""))
			if not WestMarches.valid_date(date) or not ["yes", "maybe", ""].has(val):
				r._err(conn_id, "bad_input", "Neplatné datum nebo volba.", rid)
				return
			evs.append(camp.emit(WestMarches.AVAIL_SET, {"user_id": uid, "date": date, "value": val}, "all", g))
		"schedule_setting":
			evs.append(camp.emit(WestMarches.SCHEDULE_SETTING, {"min_players": clampi(int(p.get("min_players", 2)), 1, 12)}, "all", g))
		"plan":
			var pdate := str(p.get("date", ""))
			if not WestMarches.valid_date(pdate):
				r._err(conn_id, "bad_input", "Neplatné datum.", rid)
				return
			var plan := {"id": "plan_%s_%d" % [pdate.replace("-", ""), camp.seq + 1], "date": pdate,
				"time": str(p.get("time", "")).left(20), "note": str(p.get("note", "")).left(500)}
			evs.append(camp.emit(WestMarches.PLANNED, {"plan": plan}, "all", g))
		"unplan":
			if not s["schedule"]["planned"].has(str(p.get("plan_id", ""))):
				r._err(conn_id, "not_found", "Termín neexistuje.", rid)
				return
			evs.append(camp.emit(WestMarches.UNPLANNED, {"plan_id": str(p["plan_id"]), "date": s["schedule"]["planned"][str(p["plan_id"])].get("date", "")}, "all", g))
		"board_post":
			var kind := str(p.get("kind", "proposal"))
			if kind == "rumor" and not is_dm:
				r._err(conn_id, "not_dm", "Pověsti píše DM.", rid)
				return
			if not ["rumor", "proposal"].has(kind):
				kind = "proposal"
			var title := str(p.get("title", "")).strip_edges().left(200)
			if title == "":
				r._err(conn_id, "bad_input", "Chybí název.", rid)
				return
			var post := {"id": "post_%d" % (camp.seq + 1), "kind": kind, "title": title,
				"text": str(p.get("text", "")).left(WestMarches.MAX_TEXT), "author": uid,
				"author_name": str(s["members"].get(uid, {}).get("name", "")), "ts": int(Time.get_unix_time_from_system()),
				"status": "open", "interested": [uid] if kind == "proposal" else [],
				"public": kind == "proposal" or bool(p.get("public", true)), "reward": str(p.get("reward", "")).left(300)}
			if is_dm:
				post["dm_note"] = str(p.get("dm_note", "")).left(WestMarches.MAX_TEXT)
			evs.append(camp.emit(WestMarches.BOARD_POSTED, {"post": post}, "all", g))
		"board_update":
			var bp: Dictionary = s["board"].get(str(p.get("post_id", "")), {})
			if bp.is_empty() or (not is_dm and str(bp.get("author", "")) != uid):
				r._err(conn_id, "not_owner", "Tento příspěvek nemůžeš měnit.", rid)
				return
			var fields := {}
			for k in ["title", "text", "status", "public", "reward", "dm_note"]:
				if p.has(k):
					if (k == "public" or k == "dm_note" or k == "reward") and not is_dm:
						continue
					fields[k] = p[k] if k == "public" else str(p[k]).left(WestMarches.MAX_TEXT)
			if fields.has("status") and not ["open", "closed"].has(str(fields["status"])):
				fields.erase("status")
			if fields.is_empty():
				r._err(conn_id, "bad_input", "Nic ke změně.", rid)
				return
			evs.append(camp.emit(WestMarches.BOARD_CHANGED, {"post_id": bp["id"], "title": str(fields.get("title", bp.get("title", ""))),
				"fields": fields}, "all", g))
		"board_interest":
			var ip: Dictionary = s["board"].get(str(p.get("post_id", "")), {})
			if ip.is_empty() or str(ip.get("kind", "")) != "proposal" or str(ip.get("status", "open")) != "open":
				r._err(conn_id, "bad_input", "K tomuto příspěvku se nelze přihlásit.", rid)
				return
			evs.append(camp.emit(WestMarches.BOARD_INTEREST, {"post_id": ip["id"], "user_id": uid, "on": bool(p.get("on", true)),
				"name": str(s["members"].get(uid, {}).get("name", ""))}, "all", g))
		"board_delete":
			var dp: Dictionary = s["board"].get(str(p.get("post_id", "")), {})
			if dp.is_empty() or (not is_dm and str(dp.get("author", "")) != uid):
				r._err(conn_id, "not_owner", "Tento příspěvek nemůžeš smazat.", rid)
				return
			evs.append(camp.emit(WestMarches.BOARD_DELETED, {"post_id": dp["id"]}, "all", g))
		"downtime_request":
			var ch: Dictionary = s["characters"].get(str(p.get("char_id", "")), {})
			if ch.is_empty() or (str(ch.get("owner_user_id", "")) != uid and not is_dm):
				r._err(conn_id, "not_owner", "To není tvoje postava.", rid)
				return
			var dkind := str(p.get("kind", "other"))
			if not WestMarches.DOWNTIME_KINDS.has(dkind):
				dkind = "other"
			var text := str(p.get("text", "")).strip_edges().left(WestMarches.MAX_TEXT)
			if text == "":
				r._err(conn_id, "bad_input", "Napiš, co postava dělá.", rid)
				return
			var owner := str(ch.get("owner_user_id", ""))
			var req := {"id": "dt_%d" % (camp.seq + 1), "char_id": ch["id"], "char_name": ch.get("name", ""), "user_id": owner,
				"kind": dkind, "text": text, "status": "pending", "response": "", "ts": int(Time.get_unix_time_from_system())}
			evs.append(camp.emit(WestMarches.DT_REQUESTED, {"req": req}, "dm+player:" + owner if owner != "" else "dm", g))
		"downtime_resolve":
			var rq: Dictionary = s["downtime"].get(str(p.get("req_id", "")), {})
			if rq.is_empty() or str(rq.get("status", "")) != "pending":
				r._err(conn_id, "not_found", "Žádost neexistuje nebo už je vyřízená.", rid)
				return
			var status := "rejected" if str(p.get("status", "done")) == "rejected" else "done"
			var chg := {}
			if status == "done":
				var item := str(p.get("item", "")).strip_edges().left(80)
				chg = {"gold": clampi(int(p.get("gold", 0)), -100000, 100000), "xp": clampi(int(p.get("xp", 0)), -100000, 100000),
					"item": item, "qty": clampi(int(p.get("qty", 1)), -99, 99) if item != "" else 0,
					"item_name": (camp.engine.content as ContentDB).item_name(item) if item != "" else ""}
			var owner2 := str(rq.get("user_id", ""))
			evs.append(camp.emit(WestMarches.DT_RESOLVED, {"req_id": rq["id"], "status": status, "char_name": rq.get("char_name", ""),
				"response": str(p.get("response", "")).left(WestMarches.MAX_TEXT), "changes": chg},
				"dm+player:" + owner2 if owner2 != "" else "dm", g))
		"world_save":
			var w: Dictionary = p.get("world", {})
			var werr := WestMarches.validate_world(w)
			if werr != "":
				r._err(conn_id, "bad_world", werr, rid)
				return
			var clean := {"width": int(w["width"]), "height": int(w["height"]), "seed": int(w.get("seed", 0)),
				"terrain": (w["terrain"] as Array).map(func(x): return str(x)), "pins": {}}
			if w.get("background") is Dictionary:
				clean["background"] = r.core.map_background(uid, camp.id, str(w["background"]["asset_id"]))
				if clean["background"].is_empty():
					r._err(conn_id, "no_asset", "Obrázek světa není k dispozici, nahraj ho znovu.", rid)
					return
			for pid in w.get("pins", {}):
				var pin: Dictionary = w["pins"][pid]
				clean["pins"][str(pid)] = {"id": str(pid), "name": str(pin.get("name", "")).left(80),
					"kind": str(pin.get("kind", "poi")) if WestMarches.PIN_KINDS.has(str(pin.get("kind", ""))) else "poi",
					"cell": [int(pin["cell"][0]), int(pin["cell"][1])], "wiki_id": str(pin.get("wiki_id", "")),
					"revealed": bool(pin.get("revealed", false)), "safe": bool(pin.get("safe", false)),
					"dm_note": str(pin.get("dm_note", "")).left(WestMarches.MAX_TEXT)}
			evs.append(camp.emit(WestMarches.WORLD_SAVED, {"world": clean}, "all", g))
		"pin_reveal":
			var pin2: Dictionary = s["world"].get("pins", {}).get(str(p.get("pin_id", "")), {})
			if pin2.is_empty():
				r._err(conn_id, "not_found", "Pin neexistuje.", rid)
				return
			evs.append(camp.emit(WestMarches.PIN_REVEALED, {"pin_id": pin2["id"], "revealed": bool(p.get("revealed", true)),
				"name": pin2.get("name", "")}, "all", g))
		"safety":
			var c3: Dictionary = s["characters"].get(str(p.get("char_id", "")), {})
			if c3.is_empty():
				r._err(conn_id, "not_found", "Postava neexistuje.", rid)
				return
			evs.append(camp.emit(WestMarches.SAFETY_SET, {"char_id": c3["id"], "name": c3.get("name", ""), "safe": bool(p.get("safe", true)),
				"where": str(p.get("where", "")).left(200)}, "all", g))
		_:
			r._err(conn_id, "unknown", "Neznámý příkaz wm.%s." % cmd, rid)
			return
	r._commit(camp, evs)
	r._ok(conn_id, rid)
