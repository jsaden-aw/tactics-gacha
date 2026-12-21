extends Control
## Talent trees for one Lantern (Game.selected_char): 3 trees x 7 tiers, 50 points each.
## Points come from extra copies; reset costs Gold.

var _id := ""
var _cls := ""
var _header: Label
var _cols: HBoxContainer
var _info: Label
var _learn_btn: Button
var _reset_btn: Button
var _selected := ""


func _ready() -> void:
	UIKit.setup_root(self)
	_id = Game.selected_char
	if not Game.profile.owned.has(_id):
		Game.goto("res://scenes/roster.tscn")
		return
	_cls = DataDB.unit_def(_id).get("class", "")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(UIKit.margin(v, 18))
	var top := HBoxContainer.new()
	top.add_child(UIKit.button("< Roster", func(): Game.goto("res://scenes/roster.tscn"), 140, 56))
	_header = UIKit.label("", 22)
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_header)
	_reset_btn = UIKit.button("", _reset, 260, 56)
	top.add_child(_reset_btn)
	v.add_child(top)
	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	var cscroll := ScrollContainer.new()
	cscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cscroll.size_flags_stretch_ratio = 2.2
	cscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	h.add_child(cscroll)
	_cols = HBoxContainer.new()
	_cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cols.add_theme_constant_override("separation", 10)
	cscroll.add_child(_cols)
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(side)
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info = UIKit.label("", 17)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_info)
	side.add_child(panel)
	_learn_btn = UIKit.button("Learn", _learn, 0, 64)
	side.add_child(_learn_btn)
	_refresh()


func _refresh() -> void:
	var p := Game.profile
	var o: Dictionary = p.owned[_id]
	var t := p.talents_of(_id)
	var total := Talents.points_total(int(o.level), int(o.echo))
	var spent := Talents.points_spent(t)
	_header.text = "  %s — %s talents   ·   Lv %d   ·   points %d / %d   ·   %d Gold" % [
		DataDB.unit_def(_id).name, _cls.capitalize(), int(o.level), total - spent, total, p.gold]
	var cost := Talents.reset_cost(t)
	_reset_btn.text = "Reset (%d Gold)" % cost
	_reset_btn.disabled = t.is_empty() or p.gold < cost
	for c in _cols.get_children():
		c.queue_free()
	var tr := Talents.tree(_cls)
	for b in tr.branches.size():
		var in_tree := Talents.points_in_branch(_cls, t, b)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 6)
		var bl := UIKit.label("%s  %d/50" % [tr.branches[b], in_tree], 19, UIKit.ACCENT)
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(bl)
		for tier in range(1, int(Talents.cfg().get("tiers", 7)) + 1):
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 4)
			var locked := in_tree < Talents.tier_requirement(tier)
			for tal in tr.talents:
				if int(tal.branch) != b or int(tal.tier) != tier:
					continue
				var rank := int(t.get(tal.id, 0))
				var btn := UIKit.button("%s\n%d/%d" % [tal.name, rank, int(tal.max)], _select.bind(tal.id), 0, 58)
				btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				btn.clip_text = true
				btn.add_theme_font_size_override("font_size", 13)
				var sb := StyleBoxFlat.new()
				sb.set_corner_radius_all(8)
				sb.bg_color = Color("#3e4a7a") if rank > 0 else (Color("#22263a") if locked else Color("#323855"))
				sb.border_color = UIKit.ACCENT if tal.id == _selected else (Color("#f2c14e88") if rank >= int(tal.max) else Color(0, 0, 0, 0))
				sb.set_border_width_all(3)
				for st in ["normal", "hover", "pressed"]:
					btn.add_theme_stylebox_override(st, sb)
				if locked:
					btn.add_theme_color_override("font_color", Color("#6b7088"))
				row.add_child(btn)
			col.add_child(row)
		_cols.add_child(col)
	_show_info()


func _select(tid: String) -> void:
	_selected = tid
	_refresh()


func _show_info() -> void:
	var p := Game.profile
	var t := p.talents_of(_id)
	var lines := []
	if _selected == "":
		lines.append("Tap a talent to see what it does.")
		lines.append("")
		lines.append("+%d talent point for each extra copy you kindle (max %d). Levels raise HP, power and defense instead. Each tree holds 50 points; every tier needs %d more points spent in that same tree." % [
			int(Talents.cfg().get("points_per_copy", 1)), int(DataDB.config().growth.max_echo) * int(Talents.cfg().get("points_per_copy", 1)), Talents.tier_requirement(2)])
		_learn_btn.disabled = true
		_learn_btn.text = "Learn"
	else:
		var tal := Talents.find(_cls, _selected)
		var rank := int(t.get(_selected, 0))
		lines.append("%s  (tier %d, rank %d / %d)" % [tal.name, int(tal.tier), rank, int(tal.max)])
		lines.append(String(tal.desc))
		var why := Talents.can_learn(_cls, int(p.owned[_id].level), t, _selected, int(p.owned[_id].echo))
		_learn_btn.disabled = why != ""
		_learn_btn.text = "Learn rank %d" % (rank + 1) if why == "" else "Can't learn: " + why
	lines.append("")
	var e := Talents.effects(_cls, t)
	lines.append("Current bonuses: " + (Talents.describe_effects(e) if not e.is_empty() else "none yet"))
	_info.text = "\n".join(lines)


func _learn() -> void:
	if _selected == "":
		return
	if Game.profile.learn_talent(_id, _selected) == "":
		Game.save()
	_refresh()


func _reset() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.dialog_text = "Refund all talent points for %d Gold?" % Talents.reset_cost(Game.profile.talents_of(_id))
	dlg.confirmed.connect(func():
		if Game.profile.reset_talents(_id):
			Game.save()
		_refresh())
	add_child(dlg)
	dlg.popup_centered()
