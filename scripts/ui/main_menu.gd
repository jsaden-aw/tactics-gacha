extends Control
## Lantern Harbor: the town hub (menu-based, dusk).

var _popup_layer: Control


func _ready() -> void:
	UIKit.setup_root(self)
	var sky := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color("#2a2347"))
	g.set_color(1, Color("#c46a4a"))
	g.add_point(0.55, Color("#6a3f62"))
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

	var title := UIKit.label("Driftlight", 50, UIKit.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := UIKit.label("Lantern Harbor — the lamps are being lit as the sun goes down.", 18, Color("#f3dcc8"))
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
	grid.add_child(UIKit.button("Story Isles", func(): Game.goto("res://scenes/campaign.tscn"), 320, 66))
	grid.add_child(UIKit.button("Kindle Shrine", func(): Game.goto("res://scenes/kindle.tscn"), 320, 66))
	grid.add_child(UIKit.button("Roster & Team", func(): Game.goto("res://scenes/roster.tscn"), 320, 66))
	grid.add_child(UIKit.button("Inn (rest)", _inn, 320, 66))
	grid.add_child(UIKit.button("Market", _market, 320, 66))

	var corner := HBoxContainer.new()
	corner.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	corner.position = Vector2(-330, 12)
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
	var order := Labyrinth.floor_order()
	for i in mini(p.deepest + 1, order.size()):
		var fid: String = order[i]
		var b := UIKit.button("Descend to " + String(Labyrinth.floors()[fid].name), func():
			Game.start_dive(fid)
			Game.goto("res://scenes/labyrinth.tscn"), 0, 62)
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
	v.add_child(UIKit.button("Rest (free) — restore everyone", func():
		p.inn_rest()
		Game.save()
		_close_popup()
		get_tree().reload_current_scene(), 0, 60))


func _market(tab: String = "buy") -> void:
	var p := Game.profile
	var v := _popup("Harbor Market — %d Gold" % p.gold)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	var bb := UIKit.button("Buy", func(): _market("buy"), 140, 52)
	bb.disabled = tab == "buy"
	var sb := UIKit.button("Sell materials", func(): _market("sell"), 200, 52)
	sb.disabled = tab == "sell"
	tabs.add_child(bb)
	tabs.add_child(sb)
	v.add_child(tabs)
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
