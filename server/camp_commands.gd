# camp_commands.gd – char.cast: kouzla a Lay On Hands mimo souboj (pravidla v rules/camp_magic.gd). Sesílá vlastník postavy nebo DM.
class_name CampCommands
extends RefCounted


static func handle(r, conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	var all: Dictionary = camp.state["characters"]
	var ch: Dictionary = all.get(str(p.get("char_id", "")), {})
	if ch.is_empty() or (str(ch.get("owner_user_id", "")) != uid and not is_dm):
		r._err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	var targets: Array = p.get("char_ids", [])
	for id in [str(ch["id"])] + targets:
		var c: Dictionary = all.get(str(id), {})
		if c.is_empty() or (not bool(c.get("approved", false)) and str(id) != str(ch["id"])):
			r._err(conn_id, "bad_target", "Neznámý cíl.", rid)
			return
		if camp.combat.is_active() and camp.combat.has_creature("pc_" + str(id)):
			r._err(conn_id, "in_combat", "%s je zrovna v souboji." % str(c.get("name", "")), rid)
			return
	var db: ContentDB = camp.engine.content
	var res := {}
	if str(p.get("spell_id", "")) == CampMagic.LAY:
		res = CampMagic.lay_on_hands(all, str(ch["id"]), str(targets[0]) if targets.size() > 0 else str(ch["id"]), int(p.get("amount", 1)), db)
	else:
		res = CampMagic.cast(all, str(ch["id"]), str(p.get("spell_id", "")), str(p.get("way", "")), targets, db, camp.dice, is_dm,
			TravelCommands.clock_of(camp.state), str(p.get("option", "")))
	if not bool(res["ok"]):
		r._err(conn_id, "cannot", str(res["reason"]), rid)
		return
	var g := camp.next_group()
	var evs: Array = [ItemCommands.save(camp, db, res["changed"][str(ch["id"])], str(res["text"]), g)]
	for id2 in res["changed"]:
		if str(id2) != str(ch["id"]):
			evs.append(ItemCommands.save(camp, db, res["changed"][id2], "", g))
	if str(p.get("way", "")) == "ritual":
		evs.append_array(TravelCommands.pass_time(camp, CampMagic.RITUAL_MINUTES, "", g))
	r._commit(camp, evs)
	r._ok(conn_id, rid)
