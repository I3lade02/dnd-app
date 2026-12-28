# client_state.gd – stav na straně klienta: poslední filtrovaný pohled ze serveru (kampaň, souboj, „ty“, výzva)
# a přijaté události (log). Klient stav nepočítá – jen ho přebírá ze snapshotů/patchů od serveru.
class_name ClientState
extends RefCounted

signal changed
signal events_received(events: Array)
signal live_events(events: Array)
signal snapshot_received
signal prompt_received(prompt: Dictionary)
signal server_error(code: String, message: String)
signal campaigns_listed(list: Array)
signal chat_received(ev: Dictionary)

const MAX_LOG := 600

var seq: int = 0
var campaign: Dictionary = {}
var combat: Dictionary = {}
var explore: Dictionary = {}        # průzkum: {map_id, tokens, grid} nebo {}
var you: Dictionary = {}
var prompt: Dictionary = {}
var prompt_received_at: int = 0
var log: Array = []
var campaigns: Array = []
var ability_rolls: Dictionary = {}
var _seen_seq: Dictionary = {}
var names: Dictionary = {}           # cid -> jméno (i tvorů z dřívějších soubojů; pro log)


func handle(t: String, p: Dictionary) -> void:
	match t:
		Protocol.CAMPAIGN_SNAPSHOT:
			campaign = p.get("campaign", {})
			combat = p.get("combat", {})
			explore = p.get("explore", {})
			you = p.get("you", {})
			seq = int(p.get("seq", seq))
			_set_prompt(p.get("prompt", {}))
			snapshot_received.emit()
			changed.emit()
		Protocol.STATE_PATCH:
			if p.has("campaign"):
				campaign = p["campaign"]
			if p.has("combat"):
				combat = p["combat"]
			if p.has("explore"):
				explore = p["explore"]
			if p.has("you"):
				you = p["you"]
			seq = maxi(seq, int(p.get("seq", seq)))
			if p.has("prompt"):
				_set_prompt(p["prompt"])
			changed.emit()
		Protocol.EVENTS:
			var evs: Array = []
			for e in p.get("events", []):
				var s := int(e.get("seq", 0))
				if s > 0 and _seen_seq.has(s):
					continue
				_seen_seq[s] = true
				_note_names(e)
				evs.append(e)
				log.append(e)
				if e.get("type", "") == Campaign.CHAT_MESSAGE:
					chat_received.emit(e)
			while log.size() > MAX_LOG:
				log.pop_front()
			if evs.size() > 0:
				events_received.emit(evs)
				if not bool(p.get("catch_up", false)):
					live_events.emit(evs)
		Protocol.REACTION_PROMPT:
			_set_prompt(p)
		Protocol.CAMPAIGN_LIST_RESULT:
			campaigns = p.get("campaigns", [])
			campaigns_listed.emit(campaigns)
		Protocol.ABILITY_ROLLS:
			ability_rolls = p
			changed.emit()
		Protocol.ERROR:
			server_error.emit(str(p.get("code", "")), str(p.get("message", "")))


func _note_names(e: Dictionary) -> void:
	var d: Dictionary = e.get("data", {})
	match str(e.get("type", "")):
		EventTypes.COMBAT_STARTED:
			for cid in d.get("creatures", {}):
				names[cid] = str(d["creatures"][cid].get("name", ""))
		EventTypes.COMBATANT_ADDED:
			var c: Dictionary = d.get("creature", {})
			if c.has("id"):
				names[str(c["id"])] = str(c.get("name", ""))


func _set_prompt(p: Dictionary) -> void:
	var old_id := str(prompt.get("prompt_id", ""))
	prompt = p
	if not p.is_empty() and str(p.get("prompt_id", "")) != old_id:
		prompt_received_at = Time.get_ticks_msec()
		prompt_received.emit(p)


func reset_campaign() -> void:
	campaign = {}
	combat = {}
	explore = {}
	you = {}
	prompt = {}
	log = []
	seq = 0
	_seen_seq = {}
	names = {}


# --- Pohodlné dotazy pro UI ---------------------------------------------------------------

func is_dm() -> bool:
	return bool(you.get("is_dm", false))


func user_id() -> String:
	return str(you.get("user_id", ""))


func in_combat() -> bool:
	return bool(combat.get("active", false))


func exploring() -> bool:
	return str(explore.get("map_id", "")) != ""


func explore_view() -> Dictionary:
	# Průzkum ve tvaru, který kreslí GridView (tokeny jako „tvorové“ s pozicí).
	if not exploring():
		return {}
	return {"map_id": explore["map_id"], "grid": explore.get("grid", {}), "creatures": explore.get("tokens", {})}


func my_token_ids() -> Array:
	var out: Array = []
	for tid in explore.get("tokens", {}):
		var t: Dictionary = explore["tokens"][tid]
		var ch: Dictionary = campaign.get("characters", {}).get(str(t.get("char_id", "")), {})
		if not ch.is_empty() and str(ch.get("owner_user_id", "")) == user_id():
			out.append(tid)
	return out


func creature(cid: String) -> Dictionary:
	return combat.get("creatures", {}).get(cid, {})


func current_id() -> String:
	return str(combat.get("current_id", ""))


func can_control(cid: String) -> bool:
	var c := creature(cid)
	if c.is_empty():
		return false
	if is_dm() or str(c.get("controller", "")) == user_id():
		return true
	# Oře (třeba půjčeného od DM) vede ten, kdo na něm jede.
	return c.has("rider") and str(creature(str(c["rider"])).get("controller", "")) == user_id()


func my_creature_ids() -> Array:
	var out: Array = []
	for cid in combat.get("creatures", {}):
		if str(combat["creatures"][cid].get("controller", "")) == user_id():
			out.append(cid)
	return out


func combat_state() -> CombatState:
	# Lokální kopie pro náhledy (dosah, cesta) – nikdy se nemění, jen čte.
	return CombatState.new(combat.duplicate(true))


func member_name(uid: String) -> String:
	return str(campaign.get("members", {}).get(uid, {}).get("name", uid))
