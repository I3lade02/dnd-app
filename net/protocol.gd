# protocol.gd – síťový protokol: obálka {"t": typ, "id": id požadavku, "p": data}, textové JSON rámce.
# Seznam typů zpráv (kap. 3.5 zadání) a pomocné funkce pro (de)serializaci.
class_name Protocol
extends RefCounted

const VERSION := 1
const DEFAULT_PORT := 9080
const MAX_MESSAGE_BYTES := 4 * 1024 * 1024

# Klient → server
const AUTH_REGISTER := "auth.register"
const AUTH_LOGIN := "auth.login"
const AUTH_RESUME := "auth.resume"
const AUTH_DEV := "auth.dev"
const AUTH_LOGOUT := "auth.logout"
const CAMPAIGN_LIST := "campaign.list"
const CAMPAIGN_CREATE := "campaign.create"
const CAMPAIGN_JOIN := "campaign.join"
const CAMPAIGN_OPEN := "campaign.open"
const CAMPAIGN_CLOSE := "campaign.close"
const CHAR_CREATE := "char.create"
const CHAR_UPDATE := "char.update"
const CHAR_CLAIM := "char.claim"
const CHAR_RELEASE := "char.release"
const CHAR_ROLL_ABILITIES := "char.roll_abilities"
const CHAR_RESOURCE := "char.resource"     # {char_id, resource, delta} – ruční počitadlo zdroje (vlastník/DM)
const CHAR_LIGHT := "char.light"           # {char_id, kind} – nesené světlo (LightMap.CARRIED), "" = zhasnout (vlastník/DM)
const CHAR_LEVEL_UP := "char.level_up"      # {char_id, changes: {spellbook, prepared, cantrips, scholar}}
const CHAR_PREPARE := "char.prepare"        # {char_id, changes: {prepared, cantrips, weapon_masteries, "pick:land"}} po dlouhém odpočinku
const CHAR_ITEM := "char.item"              # {char_id, item, op: equip|unequip|attune|unattune|use|learn|give|drop, qty?, to_char_id?}
const CHAR_LASTING := "char.lasting"        # {char_id, id} – ukončí trvající kouzlo na postavě
const LOOT_TAKE := "loot.take"              # {loot_id, char_id, item, qty}
const LOOT_SPLIT := "loot.split"            # {loot_id, char_ids?: jen DM} – peníze rovným dílem
const SHOP_BUY := "shop.buy"                # {shop_id, char_id, item, qty, amount?: cena za kus, kterou hráč viděl}
const SHOP_SELL := "shop.sell"              # {shop_id, char_id, item, qty, amount?}
const CHAR_CAST := "char.cast"              # {char_id, spell_id, way: slot:N|free|ritual|res, char_ids: cíle, amount?} – kouzlo mimo souboj
const CHAR_COMPANION := "char.companion"    # {char_id, op: add|restore|away|back|rename|remove, companion_id?, kind?, monster_id?, name?, form?}
const ACTION_REQUEST := "action.request"
const REACTION_ANSWER := "reaction.answer"
const ROLL_PHYSICAL_RESULT := "roll.physical_result"
const EXPLORE_MOVE_TOKEN := "explore.move_token"
const PREFS_SET := "prefs.set"
const CHAT_SEND := "chat.send"
const ROLL_REQUEST_ANSWER := "roll.request_answer"
const EXPLORE_MOVE := "explore.move"      # {token_id, to: [x, y]} – volný pohyb při průzkumu
const EXPLORE_DOOR := "explore.door"      # {door_id, open} – hráč u dveří je otevře / zavře   # {req_id, result?} – odpověď hráče na žádost DM o hod
const PING := "ping"
# Assety (obrázky map, kap. 4 zadání map): nahrávání po kouscích (jen DM) a stahování (členové kampaně).
const ASSET_UPLOAD_BEGIN := "asset.upload_begin"   # {campaign_id, mime, size, sha256, width_px, height_px} → ok {upload_id, chunk_bytes} | ok {asset_id, exists}
const ASSET_UPLOAD_CHUNK := "asset.upload_chunk"   # {upload_id, index, data_b64} → ok {received}
const ASSET_UPLOAD_END := "asset.upload_end"       # {upload_id} → ok {asset_id, info}
const ASSET_GET := "asset.get"                     # {asset_id, from?} → asset.chunk … asset.done

# Server → klient
const AUTH_OK := "auth.ok"
const ERROR := "error"
const OK := "ok"
const CAMPAIGN_LIST_RESULT := "campaign.list"
const CAMPAIGN_SNAPSHOT := "campaign.snapshot"
const STATE_PATCH := "state.patch"
const EVENTS := "events"
const REACTION_PROMPT := "reaction.prompt"
const ROLL_PROMPT := "roll.prompt"
const ABILITY_ROLLS := "char.ability_rolls"
const CHAT := "chat"
const PONG := "pong"
const ASSET_CHUNK := "asset.chunk"                 # {asset_id, index, total, size, data_b64}
const ASSET_DONE := "asset.done"                   # {asset_id, size, total, mime} (id = id požadavku asset.get)
const HELLO := "hello"                 # {name, version, dev} – posílá server hned po připojení
const APP_VERSION := "0.1.0"


static func make(t: String, p: Dictionary = {}, id: String = "") -> String:
	return JSON.stringify({"t": t, "id": id, "p": p})


static func parse(text: String) -> Dictionary:
	# Vrátí {t, id, p} nebo {} při chybě.
	if text.length() > MAX_MESSAGE_BYTES:
		return {}
	var v = JsonUtil.parse(text)
	if not (v is Dictionary) or not v.has("t"):
		return {}
	var p = v.get("p", {})
	return {"t": str(v["t"]), "id": str(v.get("id", "")), "p": p if p is Dictionary else {}}


static func error_msg(code: String, message: String, ref_id: String = "") -> Dictionary:
	return {"t": ERROR, "id": ref_id, "p": {"code": code, "message": message, "ref_id": ref_id}}


static func web_server_url(href: String) -> String:
	# Odvození URL serveru z adresy stránky (kap. 3.2): ?ws= má přednost, port 8060 → ws://host:9080,
	# jinak wss://host/ws (https) nebo ws://host/ws (http).
	var q := href.find("?")
	if q >= 0:
		var query := href.substr(q + 1)
		var hash_pos := query.find("#")
		if hash_pos >= 0:
			query = query.substr(0, hash_pos)
		for part in query.split("&"):
			if part.begins_with("ws="):
				return part.substr(3).uri_decode()
	var scheme := "http"
	var rest := href
	var sp := href.find("://")
	if sp >= 0:
		scheme = href.substr(0, sp)
		rest = href.substr(sp + 3)
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.substr(0, slash)
	var qq := hostport.find("?")
	if qq >= 0:
		hostport = hostport.substr(0, qq)
	var host := hostport
	var port := ""
	var colon := hostport.rfind(":")
	if colon >= 0 and not hostport.ends_with("]"):
		host = hostport.substr(0, colon)
		port = hostport.substr(colon + 1)
	if port == "8060":
		return "ws://%s:%d" % [host, DEFAULT_PORT]
	if scheme == "https":
		return "wss://%s/ws" % hostport
	return "ws://%s/ws" % hostport
