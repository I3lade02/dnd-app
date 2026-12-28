# chat_command.gd – příkazy psané do chatu: /r 2d6+3 (hod pro všechny), /rs (hod jen pro DM), /s (šepot).
# Jen rozbor textu; hod i odeslání dělá router, výsledek hodu tedy vždy určí server.
class_name ChatCommand
extends RefCounted

const HELP := "Umím /r 2d6+3 popis (hod), /r 1d20+5 výhoda, /rs 1d20 (vidí jen DM) a /s text (šepot)."
const MAX_DICE := 60
const ROLL := ["r", "roll", "hod"]
const SECRET := ["rs", "gmroll", "tajne"]
const WHISPER := ["s", "w", "sept"]
const ADV := ["adv", "výhoda", "vyhoda", "v"]
const DIS := ["dis", "nevýhoda", "nevyhoda", "n"]


static func parse(text: String) -> Dictionary:
	# Vrací {kind: "text" | "roll" | "whisper" | "error", …}. Obyčejná zpráva = "text".
	var t := text.strip_edges()
	if not t.begins_with("/"):
		return {"kind": "text", "text": t}
	var sp := t.find(" ")
	var cmd := (t.substr(1) if sp < 0 else t.substr(1, sp - 1)).to_lower()
	var rest := "" if sp < 0 else t.substr(sp + 1).strip_edges()
	if WHISPER.has(cmd):
		return {"kind": "whisper", "text": rest} if rest != "" else {"kind": "error", "msg": HELP}
	if not ROLL.has(cmd) and not SECRET.has(cmd):
		return {"kind": "error", "msg": HELP}
	var r := parse_roll(rest)
	if r.has("dice"):
		r["kind"] = "roll"
		r["secret"] = SECRET.has(cmd)
		return r
	return {"kind": "error", "msg": "Tomuhle hodu nerozumím. " + HELP}


static func parse_roll(rest: String) -> Dictionary:
	# „2d6 + 3 zranění mečem“ → {dice, adv, label}. Zápis kostek smí mít mezery kolem + a −.
	var re := RegEx.create_from_string("^[+-]?\\s*\\d*d?\\d+(\\s*[+-]\\s*\\d*d?\\d+)*(?=\\s|$)")
	var m := re.search(rest.to_lower().replace("k", "d") if rest.to_lower().begins_with("k") else _czech_dice(rest))
	if m == null:
		return {}
	var expr := m.get_string().replace(" ", "")
	if not Dice.is_valid(expr):
		return {}
	var sides := Dice.sides_list(expr)
	if sides.is_empty() or sides.size() > MAX_DICE:
		return {}
	var label := rest.substr(m.get_end()).strip_edges()
	var adv := "none"
	var first := label.get_slice(" ", 0).to_lower()
	if ADV.has(first) or DIS.has(first):
		if sides.count(20) != 1:
			return {}
		adv = "adv" if ADV.has(first) else "dis"
		label = label.substr(first.length()).strip_edges()
	return {"dice": expr, "adv": adv, "label": label.trim_prefix("#").strip_edges().left(80)}


static func _czech_dice(rest: String) -> String:
	# Český zápis „2k6“ = „2d6“ (jen v části s kostkami, délka textu se nezmění).
	return RegEx.create_from_string("(?<=\\d|\\s|\\+|-)[kK](?=\\d)").sub(rest, "d", true).to_lower()


static func roll(dice: Dice, cmd: Dictionary) -> Dictionary:
	# Provede hod. Výhoda přihodí druhou d20 a nechá lepší (nevýhoda horší); zahozená je v "dropped".
	var expr := str(cmd["dice"])
	var sides := Dice.sides_list(expr)
	var res := dice.roll_many(sides)
	var out := {"dice": expr, "sides": sides, "adv": str(cmd.get("adv", "none")), "label": str(cmd.get("label", ""))}
	if out["adv"] != "none":
		var i := sides.find(20)
		var other := dice.roll_die(20)
		var pair := [int(res[i]), other]
		res[i] = Dice.pick_d20(pair, out["adv"])
		out["dropped"] = pair[0] + pair[1] - int(res[i])
	out["results"] = res
	out["total"] = Dice.sum_with_signs(expr, res)
	return out


static func whisper_target(text: String, members: Dictionary, skip: String) -> Dictionary:
	# DM šeptá „/s Jméno text“: člen podle začátku zprávy (nejdelší shoda). {} = nenalezen.
	var best := {}
	for uid in members:
		var n := str(members[uid].get("name", ""))
		if uid == skip or n == "" or not text.to_lower().begins_with(n.to_lower() + " "):
			continue
		if n.length() > int(best.get("len", 0)):
			best = {"uid": uid, "len": n.length(), "text": text.substr(n.length()).strip_edges()}
	return best
