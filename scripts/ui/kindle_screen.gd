extends Control
## Kindling (summon) screen: banners, odds, pity, results and history. Glints only.

var _banner := "standard"
var _info: Label
var _results: HFlowContainer
var _btn1: Button
var _btn10: Button
var _tabs: HBoxContainer
var _history_box: Label
var _glints: Label


func _ready() -> void:
	UIKit.setup_root(self)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(UIKit.margin(v, 20))
	var top := HBoxContainer.new()
	top.add_child(UIKit.button("< Back", func(): Game.goto("res://scenes/main.tscn"), 130, 56))
	_tabs = HBoxContainer.new()
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_tabs)
	_glints = UIKit.label("", 24, UIKit.ACCENT)
	top.add_child(_glints)
	v.add_child(top)

	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.5
	h.add_child(left)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	_btn1 = UIKit.button("", func(): _kindle(1), 260, 70)
	_btn10 = UIKit.button("", func(): _kindle(10), 260, 70)
	btns.add_child(_btn1)
	btns.add_child(_btn10)
	btns.add_child(UIKit.button("History", _toggle_history, 140, 70))
	left.add_child(btns)
	var rscroll := ScrollContainer.new()
	rscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_results = HFlowContainer.new()
	_results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results.add_theme_constant_override("h_separation", 8)
	_results.add_theme_constant_override("v_separation", 8)
	rscroll.add_child(_results)
	left.add_child(rscroll)
	_history_box = UIKit.label("", 16)
	_history_box.visible = false
	_history_box.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_history_box)

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var iscroll := ScrollContainer.new()
	iscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_info = UIKit.label("", 17)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	iscroll.add_child(_info)
	panel.add_child(iscroll)
	h.add_child(panel)
	_refresh()


func _refresh() -> void:
	for c in _tabs.get_children():
		c.queue_free()
	if not Game.profile.is_banner_unlocked(_banner):
		_banner = Game.profile.unlocked_banners()[0]
	for bid in Game.profile.unlocked_banners():
		var b := UIKit.button(DataDB.banners()[bid].name, _select.bind(bid), 0, 56)
		b.disabled = bid == _banner
		_tabs.add_child(b)
	var p := Game.profile
	var banner: Dictionary = DataDB.banners()[_banner]
	var rules := DataDB.gacha_rules()
	var st := p.pity_state(_banner)
	_glints.text = "✦ %d Glints" % p.glints
	_btn1.text = "Kindle ×1  (%d)" % p.kindle_cost(_banner, 1)
	_btn10.text = "Kindle ×10  (%d)" % p.kindle_cost(_banner, 10)
	_btn1.disabled = p.glints < p.kindle_cost(_banner, 1)
	_btn10.disabled = p.glints < p.kindle_cost(_banner, 10)
	var lines := [
		banner.name, String(banner.get("desc", "")), "",
		"ODDS",
		"5★  base %.1f%%  ·  with pity %.2f%% overall" % [100.0 * float(rules.base5), 100.0 * Gacha.consolidated_rate5()],
		"4★  base %.0f%%  ·  at least one every %d kindles" % [100.0 * float(rules.base4), int(rules.guarantee4)],
		"3★  the rest",
		"Soft pity: from kindle %d the 5★ chance rises by %.0f%% per kindle; kindle %d is a guaranteed 5★." % [
			int(rules.soft_pity_start), 100.0 * float(rules.soft_pity_step), int(rules.hard_pity)],
		"",
		"YOUR PITY (%s banners)" % String(banner.type),
		"Kindles since last 5★: %d   ·   next 5★ chance: %.1f%%" % [int(st.pity5), 100.0 * Gacha.next_rate5(st)],
		"4★ guaranteed within: %d kindle(s)" % (int(rules.guarantee4) - int(st.pity4)),
	]
	if banner.has("featured"):
		lines.append("Featured 5★: %s — %s" % [DataDB.unit_def(banner.featured["5"]).name,
			"next 5★ is GUARANTEED featured" if st.guaranteed else "%.0f%% chance per 5★" % (100.0 * float(rules.featured_chance))])
	lines.append("")
	lines.append("POOL")
	for r in ["5", "4", "3"]:
		var names := []
		for id in banner.pool[r]:
			names.append(DataDB.unit_def(id).name)
		lines.append("%s %s  %s" % [UIKit.stars(int(r)), UIKit.rarity_name(int(r)), ", ".join(names)])
	lines.append("")
	lines.append("Unlocking: Rares join with 1 copy, Epics need %d copies, Legendaries %d. Once unlocked, each extra copy gives +%d talent point (up to %d); after that, copies become shards. Shards %d." % [
		PlayerProfile.copies_to_unlock(4), PlayerProfile.copies_to_unlock(5),
		int(Talents.cfg().get("points_per_copy", 1)), int(DataDB.config().growth.max_echo), p.shards])
	lines.append("Glints are earned by playing only.")
	_info.text = "\n".join(lines)


func _select(bid: String) -> void:
	_banner = bid
	_refresh()


func _kindle(count: int) -> void:
	var res := Game.profile.kindle(_banner, count, Game.rng)
	if res.is_empty():
		return
	Game.save()
	for c in _results.get_children():
		c.queue_free()
	var i := 0
	for r in res:
		var sub := "UNLOCKED!" if r.new else ("+%d talent pt" % int(Talents.cfg().get("points_per_copy", 1)) if r.echo_up else
			("Copies %d/%d" % [int(r.progress), int(r.need)] if r.has("progress") else "+%d shards" % r.shards))
		var card := UIKit.unit_card(r.id, sub)
		card.modulate = Color(1, 1, 1, 0)
		_results.add_child(card)
		var tw := create_tween()
		tw.tween_interval(0.08 * i)
		if r.rarity == 5:
			tw.tween_property(card, "modulate", Color(2.2, 2.0, 1.2, 1), 0.25)
			tw.tween_property(card, "modulate", Color.WHITE, 0.4)
		else:
			tw.tween_property(card, "modulate", Color.WHITE, 0.25)
		i += 1
	_refresh()


func _toggle_history() -> void:
	_history_box.visible = not _history_box.visible
	if not _history_box.visible:
		return
	var lines := ["Last kindles (newest first):"]
	var h := Game.profile.history
	for k in range(h.size() - 1, maxi(-1, h.size() - 51), -1):
		var e: Dictionary = h[k]
		lines.append("%s %s  (%s, kindle #%d since last 5★)" % [UIKit.stars(int(e.rarity)), DataDB.unit_def(e.id).get("name", e.id),
			DataDB.banners().get(e.banner, {}).get("name", e.banner), int(e.n)])
	_history_box.text = "\n".join(lines)
