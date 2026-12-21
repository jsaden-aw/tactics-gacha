extends Control
## Boss Gates: the current town's 3 boss fights. First clears give a relic.


func _ready() -> void:
	UIKit.setup_root(self)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	add_child(UIKit.margin(v, 20))

	var top := HBoxContainer.new()
	top.add_child(UIKit.button("< Back", func(): Game.goto("res://scenes/main.tscn"), 130, 56))
	var t := UIKit.label("  Boss Gates — " + Towns.display_name(Game.profile.town), 30, UIKit.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(UIKit.button("Edit team", func(): Game.goto("res://scenes/roster.tscn"), 170, 56))
	v.add_child(top)

	var team_names := []
	for m in Game.profile.party():
		team_names.append("%s Lv%d" % [DataDB.unit_def(m.id).name, m.level])
	v.add_child(UIKit.label("Team: " + ", ".join(team_names), 18, UIKit.MUTED))
	v.add_child(UIKit.label("Each boss gives a one-of-a-kind relic on its first clear. Equip it in Roster → Gear (relic slot); move it to another Lantern any time.", 15, UIKit.MUTED))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	v.add_child(scroll)

	for sid in DataDB.stage_order():
		var st: Dictionary = DataDB.stages()[sid]
		if st.get("town", Towns.first()) != Game.profile.town:
			continue
		var unlocked := Game.profile.is_unlocked(sid)
		var stars := int(Game.profile.cleared.get(sid, 0))
		var txt := "%s%s   ·   Recommended Lv %d   ·   %s" % [
			st.name, "  [BOSS]" if st.get("boss", false) else "", int(st.recommended_level),
			("★".repeat(stars) + "☆".repeat(3 - stars)) if unlocked else "Locked"]
		var b := UIKit.button(txt, _start.bind(sid), 0, 76)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = not unlocked
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_child(b)
		var relic := "   First clear: +%d Glints" % int(st.get("rewards", {}).get("first_clear_glints", 0))
		for g in st.get("rewards", {}).get("first_clear_gear", []):
			relic += " and " + Gear.describe(g)
		if Game.profile.cleared.has(sid):
			relic += "  (claimed)"
		var intro := UIKit.label("     " + String(st.get("intro", "")) + relic + "   Objectives: win · within %d rounds · no Lantern falls" % _rounds(st), 16, UIKit.MUTED)
		intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(intro)


func _rounds(st: Dictionary) -> int:
	for o in st.get("objectives", []):
		if o.type == "rounds_max":
			return int(o.value)
	return 0


func _start(sid: String) -> void:
	Game.selected_stage = sid
	Game.goto("res://scenes/battle.tscn")
