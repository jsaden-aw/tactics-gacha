extends Control
## Owned Lanterns, team selection, details and the shard exchange.

var _grid: GridContainer
var _detail: Label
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
	v.add_child(UIKit.label("Tap a Lantern to add/remove it from the team (max %d). Team order = deploy order." % int(PlayerProfile.eco().party_size), 16, UIKit.MUTED))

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
	dscroll.add_child(_detail)
	panel.add_child(dscroll)
	h.add_child(panel)
	_refresh()


func _refresh() -> void:
	var p := Game.profile
	_header.text = "  Team %d/%d   ·   Shards %d   ·   ✦ %d Glints" % [p.team.size(), int(PlayerProfile.eco().party_size), p.shards, p.glints]
	for c in _grid.get_children():
		c.queue_free()
	var ids := DataDB.characters().keys()
	ids.sort_custom(func(a, b):
		var oa := p.owned.has(a)
		var ob := p.owned.has(b)
		if oa != ob:
			return oa
		var ra := int(DataDB.characters()[a].rarity)
		var rb := int(DataDB.characters()[b].rarity)
		return ra > rb if ra != rb else a < b)
	for id in ids:
		var owned := p.owned.has(id)
		var sub := ""
		if owned:
			var o: Dictionary = p.owned[id]
			sub = "Lv %d · Echo %d" % [int(o.level), int(o.echo)]
			var slot := p.team.find(id)
			if slot >= 0:
				sub = "[Team %d] " % (slot + 1) + sub
		else:
			sub = "not kindled yet"
		_grid.add_child(UIKit.unit_card(id, sub, _tap.bind(id), p.team.has(id), not owned))
	_show_detail()


func _tap(id: String) -> void:
	_selected = id
	if Game.profile.owned.has(id):
		Game.profile.toggle_team(id)
		Game.save()
	_refresh()


func _show_detail() -> void:
	for c in _detail.get_children():
		c.queue_free()
	if _selected == "":
		_detail.text = "Select a Lantern to see details."
		return
	var d := DataDB.unit_def(_selected)
	var owned := Game.profile.owned.has(_selected)
	var lvl := int(Game.profile.owned[_selected].level) if owned else 1
	var echo := int(Game.profile.owned[_selected].echo) if owned else 0
	var u := BattleUnit.from_def(_selected, lvl, echo)
	var lines := [
		"%s — %s" % [d.name, d.get("title", "")],
		"%s  %s %s" % [UIKit.stars(int(d.rarity)), String(d.element).capitalize(), String(d["class"]).capitalize()],
		"",
		"HP %d   Power %d   Defense %d" % [u.max_hp, u.power, u.defense],
		"AP %d   MP %d   Jump %d   Initiative %d" % [u.base_ap, u.base_mp, u.jump, u.initiative],
	]
	if owned:
		var o: Dictionary = Game.profile.owned[_selected]
		lines.append("XP %d / %d to next level" % [int(o.xp), PlayerProfile.xp_to_next(int(o.level))])
	var res := []
	for k in d.get("resist", {}):
		res.append("%s %+d%%" % [String(k).capitalize(), int(d.resist[k])])
	if not res.is_empty():
		lines.append("Resist: " + ", ".join(res))
	lines.append("")
	lines.append("Skills:")
	for sk in d.skills:
		lines.append("• " + UIKit.skill_text(sk))
	_detail.text = "\n".join(lines)
	if int(d.rarity) == 5 and DataDB.banners()["standard"]["pool"]["5"].has(_selected):
		var price := int(PlayerProfile.eco().shard_price_5star)
		var b := UIKit.button("Exchange %d shards" % price, func():
			if Game.profile.buy_with_shards(_selected):
				Game.save()
			_refresh(), 0, 50)
		b.disabled = Game.profile.shards < price
		b.position = Vector2(0, _detail.get_minimum_size().y + 10)
		_detail.add_child(b)
