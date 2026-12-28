# test_chat_rolls.gd – hody a šepot z chatu: rozbor zápisu, výhoda, viditelnost, chyby, text bez BBCode v logu.
extends "res://tests/test_roll_request.gd"


func test_parse() -> void:
	var c := ChatCommand.parse("/r 2d6 + 3 zranění mečem")
	assert_eq([c["kind"], c["dice"], c["label"], c["secret"]], ["roll", "2d6+3", "zranění mečem", false])
	assert_eq(ChatCommand.parse("/hod 2k6+1k4")["dice"], "2d6+1d4", "český zápis")
	assert_eq(ChatCommand.parse("/r k20")["dice"], "d20")
	assert_eq(ChatCommand.parse("/R d20+5 Výhoda útok")["adv"], "adv")
	assert_eq(ChatCommand.parse("/r d20+5 Výhoda útok")["label"], "útok")
	assert_true(ChatCommand.parse("/rs 1d20")["secret"])
	for bad in ["/r", "/r 5", "/r abc", "/r 0d6", "/r 2d6 výhoda", "/r 999d6", "/r 1d999", "/xyz", "/", "/s", "/r 2d6d8"]:
		assert_eq(ChatCommand.parse(bad)["kind"], "error", bad)
	assert_eq(ChatCommand.parse("ahoj /r 1d6")["kind"], "text")


func test_roll_values() -> void:
	var d := Dice.new(1)
	d.force([4, 17])
	var r := ChatCommand.roll(d, ChatCommand.parse("/r 1d20+5 adv"))
	assert_eq([r["results"], r["dropped"], r["total"]], [[17], 4, 22])
	d.force([3, 5, 2])
	r = ChatCommand.roll(d, ChatCommand.parse("/r 2d6-1d4+1"))
	assert_eq(r["total"], 7)


func test_visibility_and_whisper() -> void:
	var core := _setup()
	_msg(core, 2, Protocol.CHAT_SEND, {"text": "/r 2d6+3 meč"})
	assert_eq(_events(1, Campaign.CHAT_ROLL).size(), 1)
	assert_eq(_events(2, Campaign.CHAT_ROLL).size(), 1)
	var d: Dictionary = _events(2, Campaign.CHAT_ROLL)[0]["data"]
	assert_eq(int(d["total"]), int(d["results"][0]) + int(d["results"][1]) + 3)
	_msg(core, 1, Protocol.CHAT_SEND, {"text": "/rs 1d20"})
	assert_eq(_events(1, Campaign.CHAT_ROLL).size(), 2)
	assert_eq(_events(2, Campaign.CHAT_ROLL).size(), 1, "tajný hod DM hráč nedostane")
	_msg(core, 1, Protocol.CHAT_SEND, {"text": "/s hrac1 něco slyšíš"})
	assert_eq(_events(2, Campaign.CHAT_MESSAGE)[0]["data"]["text"], "něco slyšíš")
	_msg(core, 1, Protocol.CHAT_SEND, {"text": "/s nikdo ahoj"})
	assert_eq(_events(1, Campaign.CHAT_MESSAGE).size(), 1, "neznámé jméno se neodešle všem")
	_msg(core, 2, Protocol.CHAT_SEND, {"text": "/s otevřu dveře"})
	assert_eq(_events(1, Campaign.CHAT_MESSAGE).back()["data"]["text"], "otevřu dveře")
	core.connect_client(3)
	_msg(core, 3, Protocol.AUTH_DEV, {"username": "hrac2"})
	_msg(core, 3, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	assert_eq(_events(3, Campaign.CHAT_MESSAGE).size(), 0, "šepot třetí hráč nevidí")
	_msg(core, 2, Protocol.CHAT_SEND, {"text": "/rs 1d20"})
	assert_eq(_events(1, Campaign.CHAT_ROLL).size(), 3)
	assert_eq(_events(3, Campaign.CHAT_ROLL).size(), 0)


func test_log_text_without_bbcode() -> void:
	var cs := ClientState.new()
	var s := EventFormat.format({"type": Campaign.CHAT_MESSAGE, "data": {"from_name": "[b]Zlý", "text": "[img]res://icon.png[/img]"}}, cs)
	assert_false(s.contains("[img]") or s.contains("[b]"), s)
	assert_true(EventFormat.format({"type": Campaign.CHAT_ROLL, "data": {"from_name": "Pip", "dice": "1d20+5", "results": [17], "dropped": 4,
		"adv": "adv", "total": 22, "label": "útok"}}, cs).contains("22"))
