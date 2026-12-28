# resolution.gd – kontext řešení akce: explicitní fronta kroků (žádné await/coroutines),
# takže se dá kdykoli pozastavit (reakce, fyzický hod) a serializovat do JSON.
#
# steps: [{op: "attack_roll", ...}, ...]  – zpracovávají se zepředu
# vars:  pracovní proměnné řešení (výsledky hodů, zásahy…)
# prompt: aktuální výzva, na kterou se čeká ({} = nic nečeká)
# answer: odpověď na výzvu (nastaví resume), krok si ji při opakovaném spuštění přečte
class_name ResolutionContext
extends RefCounted

var group: String = ""
var actor_id: String = ""
var action: Dictionary = {}
var steps: Array = []
var vars: Dictionary = {}
var prompt: Dictionary = {}
var answer: Dictionary = {}
var has_answer: bool = false
var manual := false          # ruční zásah DM: přidané kroky už nikdo neprovede, účinky musí nastat hned


func push_front(new_steps: Array) -> void:
	# Vloží kroky na začátek fronty (v daném pořadí) – provedou se jako další.
	for i in range(new_steps.size() - 1, -1, -1):
		steps.push_front(new_steps[i])


func push_back(new_steps: Array) -> void:
	steps.append_array(new_steps)


func to_dict() -> Dictionary:
	return {"group": group, "actor_id": actor_id, "action": action, "steps": steps, "vars": vars,
		"prompt": prompt, "answer": answer, "has_answer": has_answer}


static func from_dict(d: Dictionary) -> ResolutionContext:
	var c := ResolutionContext.new()
	c.group = d.get("group", "")
	c.actor_id = d.get("actor_id", "")
	c.action = d.get("action", {})
	c.steps = d.get("steps", [])
	c.vars = d.get("vars", {})
	c.prompt = d.get("prompt", {})
	c.answer = d.get("answer", {})
	c.has_answer = bool(d.get("has_answer", false))
	return c
