extends Control
## Owned Lanterns, team selection, details and the shard exchange.

var _grid: GridContainer
var _detail: Label
var _detail_btns: HBoxContainer
var _header: Label
var _selected := ""


func _ready() -> void:
	UIKit.setup_root(self)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(UIKit.margin(v, 20))
	var top := HBoxContainer.new()
	top.add_child(UIKit.button("< Back", func(): Game.goto("res://scenes/main.tscn"), 130, 56))
	_header = UIKit.label("", 22)
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_header)
	top.add_child(UIKit.button("Campaign >", func(): Game.goto("res://scenes/campaign.tscn"), 170, 56))
	v.add_child(top)
	v.add_child(UIKit.label("Tap a Lantern for details, talents and team changes (team max %d; order = deploy order)." % int(PlayerProfile.eco().party_size), 16, UIKit.MUTED))

	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.6
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_grid)
	h.add_child(scroll)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var dscroll := ScrollContainer.new()
	dscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail = UIKit.label("", 17)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var dv := VBoxContainer.new()
	dv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dv.add_child(_detail)
	_detail_btns = HBoxContainer.new()
	_detail_btns.add_theme_constant_override("separation", 8)
	dv.add_child(_detail_btns)
	dscroll.add_child(dv)
	panel.add_child(dscroll)
	h.add_child(panel)
	_refresh()


func _refresh() -> void:
	var p := Game.profile
	_header.text = "  Team %d/%d   ·   Shards %d   ·   ✦ %d Glints   ·   %d Gold" % [p.team.size(), int(PlayerProfile.eco().party_size), p.shards, p.glints, p.gold]
	for c in _grid.get_children():
		c.queue_free()
	var ids := []   # only Lanterns from towns you've reached, town by town
	for tid in p.towns:
		var town_ids: Array = Towns.roster(tid).filter(func(id): return not ids.has(id))
		town_ids.sort_custom(func(a, b):
			var oa := p.owned.has(a)
			var ob := p.owned.has(b)
			if oa != ob:
				return oa
			var ra := int(DataDB.characters()[a].rarity)
			var rb := int(DataDB.characters()[b].rarity)
			return ra > rb if ra != rb else a < b)
		ids.append_array(town_ids)
	for id in p.owned:   # anything owned that no reached town offers
		if not ids.has(id):
			ids.append(id)
	for id in ids:
		var owned := p.owned.has(id)
		var sub := ""
		if owned:
			var o: Dictionary = p.owned[id]
			sub = "Lv %d · Copies %d" % [int(o.level), int(o.echo)]
			var slot := p.team.find(id)
			if slot >= 0:
				sub = "[Team %d] " % (slot + 1) + sub
		else:
			var need := PlayerProfile.copies_to_unlock(int(DataDB.characters()[id].rarity))
			sub = "Copies %d/%d to unlock" % [int(p.fragments.get(id, 0)), need]
		_grid.add_child(UIKit.unit_card(id, sub, _tap.bind(id), p.team.has(id), not owned))
	_show_detail()


func _tap(id: String) -> void:
	_selected = id
	_refresh()


func _show_detail() -> void:
	for c in _detail_btns.get_children():
		c.queue_free()
	if _selected == "":
		_detail.text = "Select a Lantern to see details."
		return
	var d := DataDB.unit_def(_selected)
	var owned := Game.profile.owned.has(_selected)
	var lvl := int(Game.profile.owned[_selected].level) if owned else 1
	var echo := int(Game.profile.owned[_selected].echo) if owned else 0
	var u := Game.profile.unit_of(_selected) if owned else BattleUnit.from_def(_selected, lvl, echo)
	var lines := [
		"%s — %s" % [d.name, d.get("title", "")],
		"%s %s   ·   %s element" % [UIKit.stars(int(d.rarity)), UIKit.rarity_name(int(d.rarity)), String(d.element).capitalize()],
		"CLASS: %s" % Classes.badge(String(d["class"])).to_upper(),
		Classes.info(String(d["class"])).get("desc", ""),
		"",
		"HP %d   Power %d   Defense %d" % [u.max_hp, u.power, u.defense],
		"AP %d   MP %d   Jump %d   Initiative %d" % [u.base_ap, u.base_mp, u.jump, u.initiative],
		"Dodge %d (slip away from melee)   Lock %d (stop enemies walking away)" % [u.dodge, u.lock],
	]
	if owned:
		var o: Dictionary = Game.profile.owned[_selected]
		lines.append("XP %d / %d to next level   ·   Copies %d / %d (+%d talent point each)" % [int(o.xp), PlayerProfile.xp_to_next(int(o.level)),
			int(o.echo), int(DataDB.config().growth.max_echo), int(Talents.cfg().get("points_per_copy", 1))])
		var eq := Game.profile.equipped(_selected)
		var gl := []
		for slot in Gear.slots():
			gl.append("%s: %s" % [String(slot).capitalize(), Gear.display_name(eq[slot]) if eq.has(slot) else "—"])
		lines.append("Gear: " + "   ".join(gl))
		var t := Game.profile.talents_of(_selected)
		var left := Talents.points_total(int(o.level), int(o.echo)) - Talents.points_spent(t)
		lines.append("Talents: %s%s" % [Talents.describe_effects(Talents.effects(String(d["class"]), t)) if not t.is_empty() else "none",
			"   (%d point%s to spend!)" % [left, "" if left == 1 else "s"] if left > 0 else ""])
	var res := []
	for k in d.get("resist", {}):
		res.append("%s %+d%%" % [String(k).capitalize(), int(d.resist[k])])
	if not res.is_empty():
		lines.append("Resist: " + ", ".join(res))
	lines.append("")
	if not owned:
		lines.append("Locked: %d / %d copies collected from the Kindle Shrine." % [int(Game.profile.fragments.get(_selected, 0)), PlayerProfile.copies_to_unlock(int(d.rarity))])
		lines.append("")
	lines.append("Skills:")
	for sk in d.skills:
		lines.append("• " + UIKit.skill_text(sk, String(d.element)))
	lines.append("%s skills (learned by level):" % Classes.display_name(String(d["class"])))
	for un in Classes.unlocks(String(d["class"])):
		lines.append("%s Lv %d: %s" % ["•" if lvl >= int(un.level) else "  (locked)", int(un.level), UIKit.skill_text(String(un.skill), String(d.element))])
	_detail.text = "\n".join(lines)
	if owned:
		var in_team := Game.profile.team.has(_selected)
		var tb := UIKit.button("Remove from team" if in_team else "Add to team", func():
			Game.profile.toggle_team(_selected)
			Game.save()
			_refresh(), 200, 56)
		tb.disabled = (in_team and Game.profile.team.size() <= 1) or (not in_team and Game.profile.team.size() >= int(PlayerProfile.eco().party_size))
		_detail_btns.add_child(tb)
		_detail_btns.add_child(UIKit.button("Gear", _gear_popup, 120, 56))
		_detail_btns.add_child(UIKit.button("Talents", func():
			Game.selected_char = _selected
			Game.goto("res://scenes/talents.tscn"), 160, 56))
	if int(d.rarity) == 5 and Game.profile.shard_exchange_pool().has(_selected):
		var price := int(PlayerProfile.eco().shard_price_5star)
		var b := UIKit.button("Exchange %d shards" % price, func():
			if Game.profile.buy_with_shards(_selected):
				Game.save()
			_refresh(), 0, 50)
		b.disabled = Game.profile.shards < price
		_detail_btns.add_child(b)


# ---------------------------------------------------------------- gear

var _gear_layer: Control


func _gear_popup() -> void:
	if _gear_layer != null:
		_gear_layer.queue_free()
	var p := Game.profile
	var id := _selected
	var cls: String = DataDB.unit_def(id)["class"]
	_gear_layer = ColorRect.new()
	(_gear_layer as ColorRect).color = Color(0, 0, 0, 0.65)
	_gear_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_gear_layer)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gear_layer.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(UIKit.margin(v, 18))
	var top := HBoxContainer.new()
	var t := UIKit.label("%s's gear" % DataDB.unit_def(id).name, 26, UIKit.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(UIKit.button("Close", func():
		_gear_layer.queue_free()
		_gear_layer = null
		_refresh(), 110, 50))
	v.add_child(top)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(880, 430)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	v.add_child(scroll)
	var eq := p.equipped(id)
	for slot in Gear.slots():
		list.add_child(UIKit.label(String(slot).capitalize(), 20, UIKit.ACCENT))
		if eq.has(slot):
			var row := HBoxContainer.new()
			var l := UIKit.label("Wearing: " + Gear.describe(eq[slot]), 16, Gear.rarity_color(eq[slot]))
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(700, 0)
			row.add_child(l)
			row.add_child(UIKit.button("Remove", func():
				p.unequip(id, slot)
				Game.save()
				_gear_popup(), 120, 46))
			list.add_child(row)
		var any := false
		for item in p.gear:
			if Gear.item(item).get("slot", "") != slot or not Gear.can_wear(cls, item):
				continue
			any = true
			var row := HBoxContainer.new()
			var l := UIKit.label("%s   (×%d)" % [Gear.describe(item), int(p.gear[item])], 16, Gear.rarity_color(item))
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(700, 0)
			row.add_child(l)
			row.add_child(UIKit.button("Equip", func():
				p.equip(id, item)
				Game.save()
				_gear_popup(), 120, 46))
			list.add_child(row)
		if not any:
			list.add_child(UIKit.label("No spare %s this Lantern can use. Buy at the Market or find it in the Labyrinth." % slot, 15, UIKit.MUTED))
