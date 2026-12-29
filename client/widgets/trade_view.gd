# trade_view.gd – sekce Obchody a kořist. DM: připravit kořist (ze souboje, z odměny výpravy, ručně), obchody a jejich sortiment.
# Hráči: rozebrat zveřejněnou kořist a nakupovat i prodávat v otevřených obchodech.
class_name TradeView
extends VBoxContainer

signal send(t: String, p: Dictionary)
signal confirm(text: String, cb: Callable)
signal dialog(title: String, content: Control, ok_text: String, cb: Callable)

var cs: ClientState
var db: ContentDB
var mode := ""            # "" = přehled, "shop" = u obchodníka, "edit_shop" / "edit_loot" = úprava (rozepsané ve draft)
var shop_id := ""
var draft: Dictionary = {}
var who := ""             # za kterou postavu se nakupuje
var tab := "buy"
var cat := ""
var find := ""
var _key := ""


func _init() -> void:
	add_theme_constant_override("separation", 12)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func refresh(force: bool = false) -> void:
	if mode.begins_with("edit") and not force:
		return      # rozepsanou úpravu cizí změna nepřekreslí
	var chars := my_chars()
	if not chars.any(func(c): return c["id"] == who):
		who = str(chars[0]["id"]) if chars.size() > 0 else ""
	var key := str([mode, shop_id, who, tab, cat, find, cs.in_combat(), hash(cs.campaign.get("loots", {})), hash(cs.campaign.get("shops", {})),
		chars.map(func(c): return [c["id"], Money.total(c), hash(c.get("inventory", []))]), _fight_end().hash()])
	if key == _key and not force:
		return
	_key = key
	var sc := _scroll()
	var at := sc.scroll_vertical if sc != null else 0
	UITheme.clear(self)
	match mode:
		"shop":
			var sh: Dictionary = cs.campaign.get("shops", {}).get(shop_id, {})
			if sh.is_empty():
				go("")
				return
			_shop(sh)
		"edit_shop":
			_edit_shop()
		"edit_loot":
			_edit_loot()
		_:
			_overview()
	if sc != null:
		sc.set_deferred("scroll_vertical", at)


func _scroll() -> ScrollContainer:
	var n := get_parent()
	while n != null and not (n is ScrollContainer):
		n = n.get_parent()
	return n


func go(m: String, d: Dictionary = {}) -> void:
	mode = m
	draft = d
	if _scroll() != null:
		_scroll().scroll_vertical = 0
	refresh(true)


func my_chars() -> Array:
	# DM jedná za kohokoli, hráč za svoje postavy.
	var out: Array = cs.campaign.get("characters", {}).values().filter(func(c): return bool(c.get("approved", false)) and not bool(c.get("dead", false)) and (cs.is_dm() or str(c.get("owner_user_id", "")) == cs.user_id()))
	out.sort_custom(func(a, b): return [0 if str(a.get("owner_user_id", "")) != "" else 1, str(a["name"])] < [0 if str(b.get("owner_user_id", "")) != "" else 1, str(b["name"])])
	return out


# --- Přehled ----------------------------------------------------------------------------------

func _overview() -> void:
	var dm := cs.is_dm()
	add_child(UITheme.page_header("Obchody a kořist", "Připrav kořist a obchody. Hráči uvidí jen to, co zveřejníš, a nakoupí si sami." if dm
		else "Co je k rozebrání a kde se dá utratit.", [UITheme.primary("Nový obchod", _new_shop), UITheme.button("Nová kořist", func(): go("edit_loot", {"title": "", "cp": 0, "items": []}))] if dm else []))
	var fight := _fight_end()
	if dm and (fight.get("monster_ids", []) as Array).size() > 0:
		var live := PanelContainer.new()
		live.theme_type_variation = "Live"
		var defeated := ", ".join((fight.get("defeated", []) as Array).slice(0, 6))
		live.add_child(UITheme.hbox([UITheme.expand(UITheme.vbox([UITheme.title("Poslední souboj", UITheme.SIZE_BODY), UITheme.para(defeated, UITheme.SIZE_SMALL)], 2)),
			UITheme.primary("Vygenerovat kořist", func(): loot_from_fight(fight), "Mince, zbraně a drobnosti podle poražených. Před zveřejněním ji upravíš.")]))
		add_child(live)
	var loots: Array = cs.campaign.get("loots", {}).values()
	var shops: Array = cs.campaign.get("shops", {}).values()
	loots.sort_custom(func(a, b): return str(a["id"]).naturalnocasecmp_to(str(b["id"])) > 0)
	shops.sort_custom(func(a, b): return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0)
	add_child(UITheme.section_title("Kořist"))
	if loots.is_empty():
		add_child(UITheme.para("Teď není co dělit." if not dm else "Žádná kořist. Po souboji ji appka navrhne sama, odměnu výpravy zveřejníš z jejího scénáře."))
	for l in loots:
		_loot_row(l)
	add_child(UITheme.section_title("Obchody"))
	if shops.is_empty():
		add_child(UITheme.para("Žádný obchod nemá otevřeno." if not dm else "Zatím žádný. Vyber druh a velikost místa, sortiment a ceny se doplní samy."))
	for s in shops:
		_shop_row(s)


func _row(children: Array) -> void:
	var p := PanelContainer.new()
	p.theme_type_variation = "Row"
	p.add_child(UITheme.vbox(children, 8))
	add_child(p)


func _flow(children: Array) -> HFlowContainer:
	var h := HFlowContainer.new()
	h.add_theme_constant_override("h_separation", 8)
	h.add_theme_constant_override("v_separation", 6)
	for c in children:
		h.add_child(c)
	return h


func _loot_row(l: Dictionary) -> void:
	var dm := cs.is_dm()
	var head := _flow([UITheme.title(str(l["title"]), UITheme.SIZE_H3)])
	if dm:
		head.add_child(UITheme.badge("Vidí hráči" if bool(l["open"]) else "Skrytá", UISkin.OK if bool(l["open"]) else UISkin.TEXT_DIM))
	var rows: Array = [head]
	if int(l["cp"]) > 0:
		var mr := UITheme.hbox([UITheme.expand(UITheme.label(Money.text(int(l["cp"])), UITheme.SIZE_BODY, UISkin.ACCENT))])
		mr.add_child(UITheme.button("Rozdělit rovným dílem", func(): split_dialog(l), "Každý dostane stejně, zbylé měďáky připadnou prvním v pořadí"))
		rows.append(mr)
	for it in l["items"]:
		var id := str(it["item"])
		var qty := int(it["qty"])
		var name_l := UITheme.label("%s%s" % [db.item_name(id), " ×%d" % qty if qty > 1 else ""])
		name_l.tooltip_text = Items.describe(db, id)
		name_l.mouse_filter = Control.MOUSE_FILTER_STOP
		name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var r := UITheme.hbox([UITheme.expand(name_l)])
		var v := Shop.value(db, id)
		if v > 0:
			r.add_child(UITheme.label(Money.text(v), UITheme.SIZE_SMALL, UISkin.TEXT_DIM))
		r.add_child(UITheme.button("Dát…" if dm else "Vzít", func(): _take(l, id, qty)))
		rows.append(r)
	if dm:
		rows.append(_flow([UITheme.button("Skrýt", func(): send.emit("dm.save_loot", {"loot": {"id": l["id"], "open": false}})) if bool(l["open"])
				else UITheme.primary("Zveřejnit hráčům", func(): send.emit("dm.save_loot", {"loot": {"id": l["id"], "open": true}})),
			UITheme.button("Upravit", func(): go("edit_loot", l.duplicate(true))),
			UITheme.ghost("Smazat", func(): confirm.emit("Smazat kořist „%s“?" % str(l["title"]), func(): send.emit("dm.delete_loot", {"loot_id": l["id"]})))]))
	_row(rows)


func _shop_row(s: Dictionary) -> void:
	var dm := cs.is_dm()
	var head := _flow([UITheme.title(str(s["name"]), UITheme.SIZE_H3), UITheme.badge(Shop.KINDS[str(s["kind"])]["name"]), UITheme.badge(Shop.SIZES[str(s["size"])])])
	if dm:
		head.add_child(UITheme.badge("Otevřeno" if bool(s["open"]) else "Zavřeno", UISkin.OK if bool(s["open"]) else UISkin.TEXT_DIM))
	var rows: Array = [head]
	var bits: Array = []
	if str(s.get("keeper", "")) != "":
		bits.append("Obsluhuje %s." % str(s["keeper"]))
	bits.append("%d druhů zboží." % s["stock"].size() if s["stock"].size() > 4 else "Skoro vyprodáno.")
	rows.append(UITheme.para(" ".join(bits), UITheme.SIZE_SMALL))
	if dm and str(s.get("note", "")) != "":
		rows.append(UITheme.para(str(s["note"]), UITheme.SIZE_SMALL))
	var acts: Array = [UITheme.button("Vstoupit", func():
		shop_id = str(s["id"])
		tab = "buy"
		cat = ""
		find = ""
		go("shop"))]
	if dm:
		acts.append(UITheme.button("Zavřít" if bool(s["open"]) else "Otevřít hráčům", func(): send.emit("dm.save_shop", {"shop": {"id": s["id"], "open": not bool(s["open"])}})))
		acts.append(UITheme.button("Upravit", func(): go("edit_shop", s.duplicate(true))))
		acts.append(UITheme.ghost("Smazat", func(): confirm.emit("Smazat obchod „%s“?" % str(s["name"]), func(): send.emit("dm.delete_shop", {"shop_id": s["id"]}))))
	rows.append(_flow(acts))
	_row(rows)


func _take(l: Dictionary, id: String, qty: int) -> void:
	# Hráč s jednou postavou a jedním kusem bere rovnou, jinak se zeptá.
	var chars := my_chars()
	if chars.is_empty():
		return
	if not cs.is_dm() and chars.size() == 1 and qty == 1:
		send.emit(Protocol.LOOT_TAKE, {"loot_id": l["id"], "char_id": chars[0]["id"], "item": id, "qty": 1})
		return
	var ob := char_pick(chars)
	var sp := _spin(1, qty, qty if cs.is_dm() else 1)
	dialog.emit(db.item_name(id), UITheme.vbox([UITheme.label("Komu:"), ob, UITheme.label("Kolik:"), sp]), "Dát" if cs.is_dm() else "Vzít", func():
		send.emit(Protocol.LOOT_TAKE, {"loot_id": l["id"], "char_id": ob.get_selected_metadata(), "item": id, "qty": int(sp.value)}))


func split_dialog(l: Dictionary) -> void:
	if not cs.is_dm():
		send.emit(Protocol.LOOT_SPLIT, {"loot_id": l["id"]})
		return
	var party := TradeCommands.party(cs.campaign)
	var sel := {}
	var flow := HFlowContainer.new()
	var info := UITheme.label("", UITheme.SIZE_SMALL, UISkin.ACCENT)
	var upd := func():
		var n: int = sel.values().count(true)
		info.text = "Každý dostane %s." % Money.text(int(l["cp"]) / n) if n > 0 else "Vyber aspoň jednoho."
	for ch in my_chars():
		var cb := CheckBox.new()
		cb.text = str(ch["name"])
		sel[ch["id"]] = party.has(ch["id"])
		cb.button_pressed = sel[ch["id"]]
		cb.toggled.connect(func(v):
			sel[ch["id"]] = v
			upd.call())
		flow.add_child(cb)
	upd.call()
	dialog.emit("Rozdělit %s" % Money.text(int(l["cp"])), UITheme.vbox([UITheme.label("Mezi koho:"), flow, info]), "Rozdělit", func():
		var ids: Array = sel.keys().filter(func(k): return bool(sel[k]))
		if ids.size() > 0:
			send.emit(Protocol.LOOT_SPLIT, {"loot_id": l["id"], "char_ids": ids}))


func char_pick(chars: Array) -> OptionButton:
	var ob := OptionButton.new()
	for ch in chars:
		ob.add_item("%s (%s)" % [str(ch["name"]), Money.text(Money.total(ch))])
		ob.set_item_metadata(ob.item_count - 1, str(ch["id"]))
		if str(ch["id"]) == who:
			ob.select(ob.item_count - 1)
	return ob


func _spin(lo: float, hi: float, val: float, step: float = 1.0, suffix: String = "") -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = lo
	sp.max_value = hi
	sp.step = step
	sp.suffix = suffix
	sp.value = val
	return sp


# --- Kořist ze souboje ------------------------------------------------------------------------

func _fight_end() -> Dictionary:
	# Poslední souboj, za který ještě kořist nevznikla.
	for i in range(cs.log.size() - 1, -1, -1):
		var e: Dictionary = cs.log[i]
		match str(e.get("type", "")):
			EventTypes.COMBAT_ENDED:
				return e.get("data", {})
			TradeCommands.LOOT_SAVED:
				if str(e.get("data", {}).get("from", "")) == "combat":
					return {}
	return {}


func loot_from_fight(fight: Dictionary) -> void:
	var defs: Array = fight.get("monster_ids", []).map(func(id): return db.monster(str(id))).filter(func(m): return not m.is_empty())
	var rnd := RandomNumberGenerator.new()
	var l := Loot.from_monsters(defs, db, rnd)
	l["title"] = "Kořist po souboji"
	l["_combat"] = true
	l["_monsters"] = fight.get("monster_ids", [])
	go("edit_loot", l)


func _edit_loot() -> void:
	add_child(UITheme.hbox([UITheme.ghost("‹ Obchody a kořist", func(): go(""))]))
	add_child(UITheme.page_header("Upravit kořist" if draft.has("id") else "Nová kořist", "Hráči ji uvidí, až ji zveřejníš."))
	var name_e := UITheme.line_edit("název, třeba Truhla v zadní komoře")
	name_e.text = str(draft.get("title", ""))
	name_e.text_changed.connect(func(t): draft["title"] = t)
	add_child(name_e)
	var gp := _spin(0, 1000000, int(draft["cp"]) / 100.0, 0.01, "zl")
	gp.value_changed.connect(func(v): draft["cp"] = Money.from_gp(v))
	add_child(_flow([UITheme.label("Peníze"), gp]))
	if draft.has("_monsters"):
		add_child(UITheme.para("Peníze a výbava vyšly z toho, kdo padl. Zvířata a podobní tvorové nic nenosí.", UITheme.SIZE_SMALL))
		add_child(_flow([UITheme.button("Hodit znovu", func(): loot_from_fight({"monster_ids": draft["_monsters"]}))]))
	add_child(UITheme.section_title("Předměty"))
	for it in draft["items"].duplicate():
		var sp := _spin(1, 999, int(it["qty"]))
		sp.value_changed.connect(func(v): it["qty"] = int(v))
		var r := UITheme.hbox([UITheme.expand(_item_label(str(it["item"]))), sp, UITheme.ghost("Odebrat", func():
			draft["items"].erase(it)
			refresh(true))])
		add_child(r)
	if draft["items"].is_empty():
		add_child(UITheme.para("Zatím nic."))
	add_child(_flow([UITheme.button("Přidat předmět…", func(): _add_item(func(id, qty, _price): draft["items"] = Items.add(draft["items"], id, qty))),
		UITheme.button("Přidat cennost…", _add_valuable, "Pohár, prsten, drahokam: v obchodě se prodá za plnou cenu")]))
	add_child(HSeparator.new())
	add_child(_flow([UITheme.primary("Uložit a zveřejnit", func(): _save_loot(true)), UITheme.button("Uložit skrytě", func(): _save_loot(false)), UITheme.ghost("Zahodit změny", func(): go(""))]))


func _item_label(id: String) -> Control:
	var l := UITheme.label(db.item_name(id))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.tooltip_text = Items.describe(db, id)
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	return l


func _save_loot(open: bool) -> void:
	var l := {"title": str(draft.get("title", "")).strip_edges(), "cp": int(draft["cp"]), "items": draft["items"], "open": open}
	if l["title"] == "":
		l["title"] = "Kořist"
	for k in ["id", "rev"]:
		if draft.has(k):
			l[k] = draft[k]
	var p := {"loot": l}
	if draft.has("_combat"):
		p["kind"] = "combat"
	send.emit("dm.save_loot", p)
	go("")


func _add_item(cb: Callable, with_price: bool = false) -> void:
	var pick := ItemPicker.make(db)
	var qty := _spin(1, 999, 1)
	var price := _spin(0, 1000000, 0, 0.01, "zl")
	var inf := CheckBox.new()
	inf.text = "Má jich, kolik chceš"
	var box := UITheme.vbox([pick, UITheme.label("Počet:"), qty])
	if with_price:
		box.add_child(inf)
		box.add_child(UITheme.label("Vlastní cena (0 = podle ceníku):"))
		box.add_child(price)
	dialog.emit("Přidat předmět", box, "Přidat", func():
		if pick.item() != "":
			cb.call(pick.item(), -1 if with_price and inf.button_pressed else int(qty.value), Money.from_gp(price.value))
			refresh(true))


func _add_valuable() -> void:
	var nm := UITheme.line_edit("co to je, třeba Stříbrný pohár")
	var gp := _spin(0, 1000000, 25, 0.01, "zl")
	var qty := _spin(1, 999, 1)
	dialog.emit("Přidat cennost", UITheme.vbox([nm, UITheme.label("Hodnota za kus:"), gp, UITheme.label("Počet:"), qty, UITheme.button("Vymyslet", func():
		var rnd := RandomNumberGenerator.new()
		var v := Loot.pick_valuable(rnd.randi_range(1, 3), rnd)
		nm.text = str(v[0])
		gp.value = float(v[1]))]), "Přidat", func():
		if nm.text.strip_edges() != "":
			draft["items"] = Items.add(draft["items"], Loot.valuable(nm.text.strip_edges(), gp.value), int(qty.value))
			refresh(true))


# --- U obchodníka -----------------------------------------------------------------------------

const CATS := {"": "Vše", "weapon": "Zbraně", "armor": "Zbroje", "gear": "Vybavení", "potion": "Lektvary", "scroll": "Svitky", "magic": "Kouzelné", "valuable": "Cennosti"}


func _shop(s: Dictionary) -> void:
	add_child(UITheme.hbox([UITheme.ghost("‹ Obchody a kořist", func(): go(""))]))
	var head := UITheme.page_header(str(s["name"]), "%s, %s.%s" % [Shop.KINDS[str(s["kind"])]["name"], str(Shop.SIZES[str(s["size"])]).to_lower(),
		" Obsluhuje %s." % str(s["keeper"]) if str(s.get("keeper", "")) != "" else ""])
	add_child(UITheme.hbox([PortraitView.make(str(s["portrait"]), 72, UISkin.ACCENT, str(s["keeper"])), UITheme.expand(head)], 16) if str(s.get("portrait", "")) != "" else head)
	var chars := my_chars()
	if chars.is_empty():
		add_child(UITheme.para("Nakupovat může jen postava, a ty zatím žádnou schválenou nemáš."))
		return
	var ob := char_pick(chars)
	ob.item_selected.connect(func(i):
		who = str(ob.get_item_metadata(i))
		refresh())
	var ch: Dictionary = chars.filter(func(c): return str(c["id"]) == who)[0]
	var group := ButtonGroup.new()
	var tabs: Array = []
	for t in [["buy", "Koupit"], ["sell", "Prodat"]]:
		var b := UITheme.chip(str(t[1]), tab == t[0], func(on):
			if on and tab != t[0]:
				tab = str(t[0])
				refresh())
		b.button_group = group
		tabs.append(b)
	add_child(_flow([ob] + tabs))
	if tab == "sell":
		_sell(s, ch)
		return
	var cats := {}
	for e in s["stock"]:
		cats[Shop.category(db, str(e["item"]))] = true
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", 6)
	if cats.size() > 1:
		var g2 := ButtonGroup.new()
		for k in CATS:
			if k == "" or cats.has(k):
				var c := UITheme.chip(str(CATS[k]), cat == k, func(on):
					if on and cat != k:
						cat = k
						refresh())
				c.button_group = g2
				bar.add_child(c)
		add_child(bar)
	else:
		cat = ""
	var stock: Array = s["stock"].filter(func(e): return cat == "" or Shop.category(db, str(e["item"])) == cat)
	stock.sort_custom(func(a, b): return db.item_name(str(a["item"])).naturalnocasecmp_to(db.item_name(str(b["item"]))) < 0)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	if stock.size() > 12:
		var fe := UITheme.line_edit("hledat zboží")
		fe.clear_button_enabled = true
		fe.text = find
		fe.text_changed.connect(func(t):
			find = t
			for r in list.get_children():
				r.visible = t == "" or str(r.get_meta("q")).containsn(t))
		add_child(fe)
	else:
		find = ""
	add_child(list)
	if stock.is_empty():
		add_child(UITheme.para("Regály jsou prázdné."))
	for e in stock:
		var id := str(e["item"])
		var pr := Shop.price(db, s, e)
		var qty := int(e["qty"])
		var btn := UITheme.button("Koupit", func(): _deal(s, ch, id, pr, qty, true))
		btn.disabled = pr <= 0 or Money.total(ch) < pr
		btn.tooltip_text = "Na to nemáš peníze" if pr > 0 and btn.disabled else ("Cenu ti řekne DM" if pr <= 0 else "")
		var row := _goods(id, "skladem %d" % qty if qty >= 0 else "", Money.text(pr) if pr > 0 else "cena dohodou", btn)
		row.set_meta("q", db.item_name(id) + " " + id)
		row.visible = find == "" or str(row.get_meta("q")).containsn(find)
		list.add_child(row)


func _goods(id: String, sub: String, price: String, btn: Button) -> Control:
	var desc := Items.describe(db, id).replace("\n", " ")
	var t := UITheme.vbox([_item_label(id)], 0)
	var line := ", ".join([sub, desc].filter(func(x): return x != ""))
	if line != "":
		var d := UITheme.para(line.left(140) + ("…" if line.length() > 140 else ""), UITheme.SIZE_CAPTION)
		d.tooltip_text = desc
		d.mouse_filter = Control.MOUSE_FILTER_STOP
		t.add_child(d)
	var pl := UITheme.label(price, UITheme.SIZE_SMALL, UISkin.ACCENT)
	pl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var p := PanelContainer.new()
	p.theme_type_variation = "Row"
	p.add_child(UITheme.hbox([UITheme.expand(t), pl, btn], 12))
	return p


func _sell(s: Dictionary, ch: Dictionary) -> void:
	add_child(UITheme.para("Obchodník dává %d %% ceny, cennosti bere za plnou." % int(s["buy_rate"]), UITheme.SIZE_SMALL))
	var any := false
	for it in ch.get("inventory", []):
		var id := str(it["item"])
		var of := Shop.offer(db, s, id)
		if of <= 0:
			continue
		any = true
		var qty := int(it.get("qty", 1))
		var worn := bool(it.get("equipped", false)) or bool(it.get("attuned", false))
		add_child(_goods(id, ("máš %d" % qty) + (", nosíš to" if worn else ""), Money.text(of), UITheme.button("Prodat", func(): _deal(s, ch, id, of, qty, false))))
	if not any:
		add_child(UITheme.para("%s nemá nic, o co by tu stáli." % str(ch["name"])))


func _deal(s: Dictionary, ch: Dictionary, id: String, pr: int, qty: int, buy: bool) -> void:
	var most := qty if qty >= 0 else 999
	if buy:
		most = clampi(Money.total(ch) / pr, 1, most)
	var go_deal := func(n: int):
		send.emit(Protocol.SHOP_BUY if buy else Protocol.SHOP_SELL, {"shop_id": s["id"], "char_id": ch["id"], "item": id, "qty": n, "amount": pr})
	var sp := _spin(1, most, 1)
	var sum := UITheme.label("Celkem %s" % Money.text(pr), UITheme.SIZE_BODY, UISkin.ACCENT)
	sp.value_changed.connect(func(v): sum.text = "Celkem %s" % Money.text(pr * int(v)))
	var body := UITheme.vbox([UITheme.label("%s %s" % [str(ch["name"]), "kupuje" if buy else "prodává"], UITheme.SIZE_SMALL, UISkin.TEXT_DIM)])
	if most > 1:
		body.add_child(UITheme.hbox([UITheme.label("Kolik:"), sp]))
	body.add_child(sum)
	dialog.emit(db.item_name(id), body, "Koupit" if buy else "Prodat", func(): go_deal.call(int(sp.value)))


# --- Úprava obchodu ---------------------------------------------------------------------------

func _new_shop() -> void:
	var rnd := RandomNumberGenerator.new()
	var s := Shop.make("general", "town", db, rnd)
	s["keeper"] = str(NpcGen.giver(rnd).get("name", ""))
	go("edit_shop", s)


func _reroll(what: String) -> void:
	var rnd := RandomNumberGenerator.new()
	var n := Shop.make(str(draft["kind"]), str(draft["size"]), db, rnd)
	if what == "name":
		draft["name"] = n["name"]
	draft["stock"] = n["stock"]
	refresh(true)


func _pick(pairs: Dictionary, cur: String, cb: Callable) -> OptionButton:
	var ob := OptionButton.new()
	for k in pairs:
		ob.add_item(str(pairs[k]))
		ob.set_item_metadata(ob.item_count - 1, k)
		if k == cur:
			ob.select(ob.item_count - 1)
	ob.item_selected.connect(func(i): cb.call(str(ob.get_item_metadata(i))))
	return ob


func _edit_shop() -> void:
	add_child(UITheme.hbox([UITheme.ghost("‹ Obchody a kořist", func(): go(""))]))
	add_child(UITheme.page_header("Upravit obchod" if draft.has("id") else "Nový obchod", "Druh a velikost místa určí, co mají a co vykupují. Všechno jde přepsat."))
	var name_e := UITheme.line_edit("název obchodu")
	name_e.text = str(draft["name"])
	name_e.text_changed.connect(func(t): draft["name"] = t)
	var keep := UITheme.line_edit("kdo obsluhuje")
	keep.text = str(draft["keeper"])
	keep.text_changed.connect(func(t): draft["keeper"] = t)
	var narrow := UITheme.screen_size().x < 700.0
	add_child(UITheme.vbox([name_e, keep]) if narrow else UITheme.hbox([UITheme.expand(name_e), UITheme.expand(keep)]))
	var kinds := {}
	for k in Shop.KINDS:
		kinds[k] = Shop.KINDS[k]["name"]
	add_child(_flow([_pick(kinds, str(draft["kind"]), func(k):
			draft["kind"] = k
			_reroll("name" if not draft.has("id") else "stock")),
		_pick(Shop.SIZES, str(draft["size"]), func(k):
			draft["size"] = k
			_reroll("stock")),
		UITheme.button("Jiný sortiment", func(): _reroll("stock"), "Zahodí současné zboží a naplní regály znovu")]))
	var mk := _spin(10, 1000, int(draft["markup"]), 5, "%")
	mk.value_changed.connect(func(v): draft["markup"] = int(v))
	var br := _spin(0, 100, int(draft["buy_rate"]), 5, "%")
	br.value_changed.connect(func(v): draft["buy_rate"] = int(v))
	add_child(_flow([UITheme.label("Prodává za"), mk, UITheme.label("ceny, vykupuje za"), br]))
	var note := UITheme.line_edit("poznámka jen pro tebe")
	note.text = str(draft.get("note", ""))
	note.text_changed.connect(func(t): draft["note"] = t)
	add_child(note)
	var port := UITheme.button("Portrét obchodníka…" if str(draft.get("portrait", "")) == "" else "Změnit portrét…", func():
		PortraitPicker.open(self, PortraitPicker.pc_groups("", ""), str(draft.get("portrait", "")), db, func(id):
			draft["portrait"] = id
			refresh(true), true))
	add_child(_flow([PortraitView.make(str(draft["portrait"]), 56, UISkin.ACCENT, str(draft["keeper"])), port] if str(draft.get("portrait", "")) != "" else [port]))
	add_child(UITheme.section_title("Zboží", "Počet 0 věc stáhne z prodeje. Kde cena chybí, domluví se hráč s tebou."))
	add_child(_flow([UITheme.button("Přidat zboží…", func(): _add_item(func(id, qty, price):
		draft["stock"] = draft["stock"].filter(func(e): return str(e["item"]) != id)
		draft["stock"].push_front({"item": id, "qty": qty, "price": price}), true))]))
	for e in draft["stock"]:
		var id := str(e["item"])
		var q := _spin(-1, 999, int(e["qty"]))
		q.tooltip_text = "−1 = má jich, kolik chceš"
		q.value_changed.connect(func(v): e["qty"] = int(v))
		var pr := _spin(0, 1000000, Shop.price(db, draft, e) / 100.0, 0.01, "zl")
		pr.value_changed.connect(func(v): e["price"] = Money.from_gp(v))
		var rm := UITheme.ghost("Odebrat", func():
			draft["stock"].erase(e)
			refresh(true))
		add_child(UITheme.vbox([_item_label(id), UITheme.hbox([q, pr, rm])], 2) if narrow else UITheme.hbox([UITheme.expand(_item_label(id)), q, pr, rm]))
	add_child(HSeparator.new())
	add_child(_flow([UITheme.primary("Uložit a otevřít hráčům", func(): _save_shop(true)), UITheme.button("Uložit zavřený", func(): _save_shop(false)), UITheme.ghost("Zahodit změny", func(): go(""))]))


func _save_shop(open: bool) -> void:
	var s := draft.duplicate(true)
	s["open"] = open
	if str(s["name"]).strip_edges() == "":
		s["name"] = "Obchod"
	send.emit("dm.save_shop", {"shop": s})
	go("")
