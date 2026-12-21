extends Control
## The town hub (menu-based): the current town from data/towns.json.

var _popup_layer: Control


func _ready() -> void:
	UIKit.setup_root(self)
	var td := Towns.town(Game.profile.town)
	var skyc: Array = td.get("sky", ["#2a2347", "#6a3f62", "#c46a4a"])
	var sky := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(skyc[0]))
	g.set_color(1, Color(skyc[2]))
	g.add_point(0.55, Color(skyc[1]))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	sky.texture = gt
	sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	sky.stretch_mode = TextureRect.STRETCH_SCALE
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sky)

	var p := Game.profile
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 10)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.add_child(v)
	add_child(center)

	var title := UIKit.label("Driftlight", 44, UIKit.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := UIKit.label("%s — %s" % [td.get("name", ""), td.get("sub", "")], 18, Color("#f3dcc8"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var info := UIKit.label("✦ %d Glints   ·   %d Gold   ·   %d Lanterns   ·   Team HP %s" % [p.glints, p.gold, p.owned.size(), _team_hp_text()], 18)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(info)
	if Game.last_result.has("town_msg"):
		var m := UIKit.label(String(Game.last_result.town_msg), 17, UIKit.ACCENT)
		m.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		m.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		m.custom_minimum_size = Vector2(700, 0)
		v.add_child(m)
		Game.last_result.erase("town_msg")

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	var lab_text := "Labyrinth"
	if not p.expedition.is_empty():
		lab_text = "Resume dive (%s)" % String(Labyrinth.floors()[p.expedition.floor].name).get_slice(" ", 0)
	grid.add_child(UIKit.button(lab_text, _labyrinth, 320, 66))
	grid.add_child(UIKit.button("Boss Gates", func(): Game.goto("res://scenes/campaign.tscn"), 320, 66))
	grid.add_child(UIKit.button("Kindle Shrine", func(): Game.goto("res://scenes/kindle.tscn"), 320, 66))
	grid.add_child(UIKit.button("Roster & Team", func(): Game.goto("res://scenes/roster.tscn"), 320, 66))
	grid.add_child(UIKit.button("Inn (rest)", _inn, 320, 66))
	grid.add_child(UIKit.button("Market", _market, 320, 66))

	var corner := HBoxContainer.new()
	corner.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	corner.position = Vector2(-330, 12)
	if p.towns.size() > 1:
		corner.position = Vector2(-490, 12)
		corner.add_child(UIKit.button("Travel", _travel, 150, 50))
	corner.add_child(UIKit.button("Fullscreen", _toggle_fullscreen, 150, 50))
	corner.add_child(UIKit.button("Reset save", _confirm_reset, 150, 50))
	add_child(corner)


func _team_hp_text() -> String:
	var p := Game.profile
	var cur := 0
	var mx := 0
	for id in p.team:
		if p.owned.has(id):
			cur += p.current_hp(id)
			mx += p.max_hp_of(id)
	return "%d/%d" % [cur, mx]


# ---------------------------------------------------------------- popups

func _popup(title: String) -> VBoxContainer:
	_close_popup()
	_popup_layer = ColorRect.new()
	(_popup_layer as ColorRect).color = Color(0, 0, 0, 0.6)
	_popup_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_popup_layer)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup_layer.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(UIKit.margin(v, 22))
	var top := HBoxContainer.new()
	var t := UIKit.label(title, 30, UIKit.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(UIKit.button("Close", _close_popup, 110, 52))
	v.add_child(top)
	return v


func _close_popup() -> void:
	if _popup_layer != null:
		_popup_layer.queue_free()
		_popup_layer = null


func _labyrinth() -> void:
	var p := Game.profile
	if not p.expedition.is_empty():
		Game.lab_resume()
		Game.goto("res://scenes/labyrinth.tscn")
		return
	var v := _popup("The Hush Labyrinth")
	if p.alive_team_count() == 0:
		v.add_child(UIKit.label("Your team can't stand. Rest at the Inn first.", 20))
		return
	var note := UIKit.label("Each step fills the danger orb; when it's red, a fight is close.\nRed dots on the map are FOEs: strong, they move when you move. Avoid them early!\nYour bag (drops) is lost if the whole party falls. Stairs take you back to town.", 16, UIKit.MUTED)
	v.add_child(note)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(640, 300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	v.add_child(scroll)
	for fid in p.dive_floors():
		var need := p.dive_item_needed(fid)
		var have := int(p.consumables.get(need, 0)) if need != "" else 0
		var label := "Descend to " + String(Labyrinth.floors()[fid].name)
		if need != "":
			label += "   (uses 1 %s — you have %d)" % [String(PlayerProfile.shop_items()[need].name), have]
		var b := UIKit.button(label, func():
			if not Game.profile.begin_dive_from_town(fid):
				return
			Game.start_dive(fid)
			Game.save()
			Game.goto("res://scenes/labyrinth.tscn"), 0, 58)
		b.disabled = need != "" and have <= 0
		list.add_child(b)
	if p.dive_floors().size() > 1:
		list.add_child(UIKit.label("Deeper floors you've reached need a Waystone (Market → Supplies) to start on.", 15, UIKit.MUTED))
	var floors: Array = Towns.town(p.town).get("floors", [])
	var last_floor: Dictionary = Labyrinth.floors().get(floors[-1], {}) if not floors.is_empty() else {}
	if last_floor.has("next_town") and not p.towns.has(last_floor.next_town):
		list.add_child(UIKit.label("Rumor: somewhere below %s there is another town." % String(last_floor.name).get_slice(" ", 0), 15, UIKit.MUTED))


func _travel() -> void:
	var p := Game.profile
	var v := _popup("Skyferry")
	v.add_child(UIKit.label("Ferries run between the towns you've found. Free.", 16, UIKit.MUTED))
	if not p.expedition.is_empty():
		v.add_child(UIKit.label("Finish your dive first.", 18))
		return
	for tid in p.towns:
		var b := UIKit.button(Towns.display_name(tid) + ("  (you are here)" if tid == p.town else ""), func():
			p.town = tid
			Game.save()
			_close_popup()
			get_tree().reload_current_scene(), 0, 60)
		b.disabled = tid == p.town
		v.add_child(b)


func _inn() -> void:
	var p := Game.profile
	var v := _popup("The Lamplight Inn")
	var lines := []
	for id in p.team:
		if p.owned.has(id):
			var cur := p.current_hp(id)
			lines.append("%s: %s" % [DataDB.unit_def(id).name, "%d/%d" % [cur, p.max_hp_of(id)] if cur > 0 else "fallen"])
	v.add_child(UIKit.label("\n".join(lines), 18))
	if not p.expedition.is_empty():
		v.add_child(UIKit.label("You're in the middle of a dive. Finish it (stairs) before resting.", 17, UIKit.MUTED))
		return
	var cost := p.inn_cost()
	if cost == 0:
		v.add_child(UIKit.label("Everyone is already rested.", 18, UIKit.MUTED))
		return
	var label := "Rest — %d Gold (heals and revives everyone)" % cost
	if p.gold < cost:
		label = "Rest — you only have %d Gold; the innkeeper lets it slide" % p.gold
	v.add_child(UIKit.label("Price: %d Gold per level for each hurt Lantern, more for the fallen." % int(PlayerProfile.eco().get("inn", {}).get("per_level", 0)), 15, UIKit.MUTED))
	v.add_child(UIKit.button(label, func():
		var paid := p.inn_rest()
		Game.save()
		Game.last_result["town_msg"] = "A warm bed and a hot meal. Everyone is rested (%d Gold)." % paid
		_close_popup()
		get_tree().reload_current_scene(), 0, 60))


func _market(tab: String = "buy") -> void:
	var p := Game.profile
	var v := _popup("Harbor Market — %d Gold" % p.gold)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	for t in [["buy", "Supplies", 150], ["gear", "Gear", 120], ["sellgear", "Sell gear", 150], ["sell", "Sell materials", 200]]:
		var tb := UIKit.button(t[1], func(): _market(t[0]), t[2], 52)
		tb.disabled = tab == t[0]
		tabs.add_child(tb)
	v.add_child(tabs)
	if tab == "gear" or tab == "sellgear":
		_market_gear(v, tab)
		return
	if tab == "buy":
		v.add_child(UIKit.label("Supplies for the Labyrinth. Use them from the Items button while exploring.", 16, UIKit.MUTED))
		var shop := PlayerProfile.shop_items()
		for item in shop:
			var d: Dictionary = shop[item]
			var row := HBoxContainer.new()
			var l := UIKit.label("%s — %s  (have %d)" % [d.name, d.desc, int(p.consumables.get(item, 0))], 17)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(560, 0)
			row.add_child(l)
			var b := UIKit.button("%d Gold" % int(d.price), func():
				if p.buy(item):
					Game.save()
				_market("buy"), 130, 50)
			b.disabled = p.gold < int(d.price)
			row.add_child(b)
			v.add_child(row)
		return
	if p.materials.is_empty():
		v.add_child(UIKit.label("You have nothing to sell. Materials drop from monsters in the Labyrinth.", 18))
		return
	var total := 0
	for item in p.materials:
		var d := PlayerProfile.item_def(item)
		var cnt := int(p.materials[item])
		total += cnt * int(d.get("price", 1))
		var row := HBoxContainer.new()
		var l := UIKit.label("%s ×%d   (%d Gold each)" % [d.get("name", item), cnt, int(d.get("price", 1))], 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.custom_minimum_size = Vector2(420, 0)
		row.add_child(l)
		row.add_child(UIKit.button("Sell 1", func():
			p.sell(item, 1)
			Game.save()
			_market("sell"), 110, 50))
		v.add_child(row)
	v.add_child(UIKit.button("Sell everything (+%d Gold)" % total, func():
		p.sell_all()
		Game.save()
		_market("sell"), 0, 60))


func _market_gear(v: VBoxContainer, tab: String) -> void:
	var p := Game.profile
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(860, 400)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	var ids: Array = Gear.shop_list(p.towns) if tab == "gear" else p.gear.keys().filter(func(g): return Gear.item(g).get("slot", "") != "relic")
	if tab == "gear":
		v.add_child(UIKit.label("Common gear. Rare gear drops from Labyrinth monsters; epics from FOEs and bosses. Equip in Roster & Team.", 15, UIKit.MUTED))
	elif ids.is_empty():
		v.add_child(UIKit.label("No spare gear. (Equipped gear can't be sold; unequip it first. Relics can't be sold.)", 18))
		return
	v.add_child(scroll)
	for item in ids:
		var row := HBoxContainer.new()
		var have := int(p.gear.get(item, 0))
		var l := UIKit.label(Gear.describe(item) + ("   (have %d)" % have if have > 0 else ""), 16, Gear.rarity_color(item))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(680, 0)
		row.add_child(l)
		var b: Button
		if tab == "gear":
			var price := int(Gear.item(item).price)
			b = UIKit.button("%d Gold" % price, func():
				if p.buy_gear(item):
					Game.save()
				_market("gear"), 130, 48)
			b.disabled = p.gold < price
		else:
			b = UIKit.button("Sell +%d" % Gear.sell_price(item), func():
				p.sell_gear(item)
				Game.save()
				_market("sellgear"), 130, 48)
		row.add_child(b)
		list.add_child(row)


func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _confirm_reset() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.dialog_text = "Erase your save and start over?"
	dlg.confirmed.connect(func():
		Game.profile = PlayerProfile.new_game()
		Game.lab = null
		Game.save()
		get_tree().reload_current_scene())
	add_child(dlg)
	dlg.popup_centered()
