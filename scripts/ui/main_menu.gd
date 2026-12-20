extends Control
## Title screen / hub.


func _ready() -> void:
	UIKit.setup_root(self)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.add_child(v)
	add_child(center)

	var title := UIKit.label("Driftlight Tactics", 54, UIKit.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := UIKit.label("Isles above the Hush", 22, UIKit.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var p := Game.profile
	var info := UIKit.label("✦ %d Glints   ·   %d Lanterns   ·   Account Lv %d" % [p.glints, p.owned.size(), p.account_level], 20)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(info)
	v.add_child(Control.new())
	v.add_child(UIKit.button("Campaign", func(): Game.goto("res://scenes/campaign.tscn"), 360, 70))
	v.add_child(UIKit.button("Kindle (summon)", func(): Game.goto("res://scenes/kindle.tscn"), 360, 70))
	v.add_child(UIKit.button("Roster & Team", func(): Game.goto("res://scenes/roster.tscn"), 360, 70))

	var corner := HBoxContainer.new()
	corner.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	corner.position = Vector2(-330, 12)
	corner.add_child(UIKit.button("Fullscreen", _toggle_fullscreen, 150, 50))
	corner.add_child(UIKit.button("Reset save", _confirm_reset, 150, 50))
	add_child(corner)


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
		Game.save()
		get_tree().reload_current_scene())
	add_child(dlg)
	dlg.popup_centered()
