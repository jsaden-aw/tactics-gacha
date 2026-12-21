extends Node3D
## 2.5D battle view: 3D height-map terrain, billboard pixel sprites, rotatable isometric camera.
## All rules live in Battle; this script only renders, takes input and animates events.

const LH := 0.5                       # world units per height level
const PITCH := -35.0
const NONE := Vector2i(-999, -999)
const THEMES := {
	"ferry_ruins": {"top": Color("#6fa35a"), "side": Color("#6b5640"), "bg": Color("#9fb4c8")},
	"cliffside_steps": {"top": Color("#8aa169"), "side": Color("#7d7465"), "bg": Color("#a9b8c9")},
	"ghals_spire": {"top": Color("#6f6a8a"), "side": Color("#3f3a52"), "bg": Color("#59607a")},
}
const STATUS_COLORS := {"burn": Color("#ff7a2e"), "slow": Color("#7fb7ff"), "root": Color("#b08d57"),
	"weaken": Color("#b07cff"), "haste": Color("#fff07a"), "taunt": Color("#ff5555"), "shield": Color("#9fe8ff")}

var battle: Battle
var stage_id := ""
var deployed_ids: Array = []
var max_rounds := 40
var encounter: Dictionary = {}       # labyrinth fight (empty = story stage)
var lab_theme: Dictionary = {}
var fled := false
var auto_all_btn: Button
var speed_btn: Button

var cam_pivot: Node3D
var cam_arm: Node3D
var cam: Camera3D
var yaw_deg := 45.0
var highlight_nodes := {}            # Vector2i -> MeshInstance3D
var unit_nodes := {}                 # uid -> {root, sprite, label, ring, nose}
var marker: Label3D
var marker_holder: Node3D
var _mats := {}

var busy := false
var mode := "move"
var selected_skill := ""
var pending_target := NONE
var reach := {}

# input state
var _touches := {}
var _press_pos := Vector2.ZERO
var _dragged := false
var _mouse_down := false
var _pinch_dist := 0.0

# UI
var ui: Control
var info_label: Label
var unit_label: Label
var skill_bar: HBoxContainer
var end_btn: Button
var auto_btn: Button
var confirm_btn: Button
var order_bar: HBoxContainer
var round_label: Label


func _ready() -> void:
	encounter = Game.pending_encounter
	Game.pending_encounter = {}
	if not encounter.is_empty():
		lab_theme = Labyrinth.floors()[encounter.floor].get("arena", {})
		var arena := ArenaGen.generate(int(encounter.seed), int(lab_theme.get("max_height", 2)))
		var lparty := Game.profile.party_with_hp()
		for m in lparty:
			if int(m.hp) > 0:
				deployed_ids.append(m.id)
		battle = Battle.from_encounter(arena, lparty, encounter.enemies, int(encounter.seed))
		stage_id = "labyrinth"
	else:
		stage_id = Game.selected_stage if Game.selected_stage != "" else DataDB.stage_order()[0]
		var party := Game.profile.party()
		for m in party:
			deployed_ids.append(m.id)
		battle = Battle.from_stage(stage_id, party)
	max_rounds = int(DataDB.combat_cfg().get("max_rounds", 40))
	_build_world()
	_build_units()
	_build_ui()
	var ev := battle.start()
	await _play(ev)
	_on_turn_started()


# ======================================================================= world

func _mat(c: Color, unshaded: bool = false) -> StandardMaterial3D:
	var key := "%s_%s" % [c.to_html(), unshaded]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m


func tile_top(p: Vector2i) -> float:
	return battle.grid.height_at(p) * LH


func world_pos(p: Vector2i) -> Vector3:
	return Vector3(p.x + 0.5, tile_top(p) + 0.03, p.y + 0.5)


func _build_world() -> void:
	var th: Dictionary = lab_theme if not lab_theme.is_empty() else THEMES.get(stage_id, THEMES["ferry_ruins"])
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(th.bg)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.85, 0.95)
	env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.9
	add_child(sun)

	var g := battle.grid
	for p in g.all_tiles():
		var h := g.height_at(p)
		var col_h := h * LH + 1.0
		var body := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.0, col_h, 1.0)
		body.mesh = bm
		body.position = Vector3(p.x + 0.5, h * LH - col_h / 2.0, p.y + 0.5)
		body.material_override = _mat(Color(th.side).darkened(0.04 * ((p.x + p.y) % 2)))
		add_child(body)
		var top := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.97, 0.06, 0.97)
		top.mesh = tm
		top.position = Vector3(p.x + 0.5, h * LH, p.y + 0.5)
		var shade := Color(th.top).lightened(0.05 * h)
		if (p.x + p.y) % 2 == 1:
			shade = shade.darkened(0.07)
		var feat := g.feature_at(p)
		if feat != "":
			shade = Color(Terrain.info(feat).get("color", "#ffffff"))
		top.material_override = _mat(shade)
		add_child(top)
		if feat != "":   # a small glowing marker so special tiles stand out from any angle
			var mk := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.12
			cm.bottom_radius = 0.18
			cm.height = 0.18 if Terrain.info(feat).get("good", false) else 0.08
			mk.mesh = cm
			mk.position = Vector3(p.x + 0.5, h * LH + 0.1, p.y + 0.5)
			mk.material_override = _mat(Color(Terrain.info(feat).get("color", "#ffffff")).lightened(0.35), true)
			add_child(mk)
		var hl := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(0.9, 0.9)
		hl.mesh = pm
		hl.position = Vector3(p.x + 0.5, h * LH + 0.045, p.y + 0.5)
		hl.visible = false
		add_child(hl)
		highlight_nodes[p] = hl

	# the Hush: a sea of mist below the isle
	var mist := MeshInstance3D.new()
	var mp := PlaneMesh.new()
	mp.size = Vector2(80, 80)
	mist.mesh = mp
	mist.position = Vector3(g.width / 2.0, -0.9, g.depth / 2.0)
	mist.material_override = _mat(Color(0.92, 0.94, 0.98, 0.75), true)
	add_child(mist)

	cam_pivot = Node3D.new()
	var avg_h := 0.0
	var tiles := g.all_tiles()
	for p in tiles:
		avg_h += g.height_at(p) * LH
	avg_h /= maxi(tiles.size(), 1)
	cam_pivot.position = Vector3(g.width / 2.0, avg_h, g.depth / 2.0)
	add_child(cam_pivot)
	cam_arm = Node3D.new()
	cam_arm.rotation_degrees.x = PITCH
	cam_pivot.add_child(cam_arm)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(g.width, g.depth) * 0.85
	cam.position = Vector3(0, 0, 30)
	cam.far = 200
	cam_arm.add_child(cam)
	cam.current = true
	cam_pivot.rotation_degrees.y = yaw_deg


func _build_units() -> void:
	for u in battle.units:
		var root := Node3D.new()
		root.position = world_pos(u.pos)
		add_child(root)
		var ring := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.38
		cm.bottom_radius = 0.38
		cm.height = 0.03
		ring.mesh = cm
		ring.material_override = _mat(Color("#4aa3ff") if u.team == BattleUnit.Team.PLAYER else Color("#ff5a5a"), true)
		root.add_child(ring)
		var nose := MeshInstance3D.new()
		var nm := BoxMesh.new()
		nm.size = Vector3(0.16, 0.04, 0.16)
		nose.mesh = nm
		nose.material_override = _mat(Color.WHITE, true)
		ring.add_child(nose)
		var spr := Sprite3D.new()
		spr.texture = UIKit.sprite_tex(u.def_id)
		spr.pixel_size = 0.85 / 32.0 * (1.35 if u.is_boss else 1.0)
		spr.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		spr.shaded = false
		spr.offset = Vector2(0, 20)
		root.add_child(spr)
		var lbl := Label3D.new()
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.font_size = 32
		lbl.outline_size = 10
		lbl.pixel_size = 0.006
		lbl.position = Vector3(0, 1.45 * (1.35 if u.is_boss else 1.0), 0)
		root.add_child(lbl)
		unit_nodes[u.uid] = {"root": root, "sprite": spr, "label": lbl, "ring": ring, "nose": nose}
		_update_unit_visual(u)
	marker_holder = Node3D.new()
	add_child(marker_holder)
	marker = Label3D.new()
	marker.text = "▼"
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.no_depth_test = true
	marker.font_size = 64
	marker.outline_size = 12
	marker.modulate = UIKit.ACCENT
	marker.pixel_size = 0.006
	marker_holder.add_child(marker)
	var tw := create_tween().set_loops()
	tw.tween_property(marker, "position:y", 0.15, 0.4)
	tw.tween_property(marker, "position:y", 0.0, 0.4)


func _update_unit_visual(u: BattleUnit) -> void:
	var n: Dictionary = unit_nodes[u.uid]
	var lbl: Label3D = n.label
	var col := Color("#9fd0ff") if u.team == BattleUnit.Team.PLAYER else Color("#ffb0b0")
	var tags := ""
	for s in u.statuses:
		tags += " " + String(s.id).substr(0, 1).to_upper()
	lbl.text = "%d/%d%s" % [u.hp, u.max_hp, tags]
	lbl.modulate = col
	var nose: MeshInstance3D = n.nose
	nose.position = Vector3(u.facing.x * 0.38, 0.02, u.facing.y * 0.38)
	var spr: Sprite3D = n.sprite
	var right := cam.global_transform.basis.x
	spr.flip_h = Vector3(u.facing.x, 0, u.facing.y).dot(right) < -0.01
	(n.root as Node3D).visible = u.is_alive() or (n.root as Node3D).visible


func _refresh_all_visuals() -> void:
	for u in battle.units:
		if u.is_alive():
			_update_unit_visual(u)
	var cu := battle.current_unit()
	if cu != null and cu.is_alive():
		marker_holder.position = world_pos(cu.pos) + Vector3(0, 1.85 * (1.35 if cu.is_boss else 1.0), 0)
		marker_holder.visible = true


# ======================================================================= UI

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.theme = UIKit.theme()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)

	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 10
	top.offset_right = -10
	top.offset_top = 8
	top.add_theme_constant_override("separation", 8)
	ui.add_child(top)
	order_bar = HBoxContainer.new()
	order_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	order_bar.add_theme_constant_override("separation", 4)
	order_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(order_bar)
	var rp := PanelContainer.new()
	round_label = UIKit.label("", 20)
	rp.add_child(round_label)
	top.add_child(rp)
	top.add_child(UIKit.button("↺", func(): _rotate(-1), 60, 56))
	top.add_child(UIKit.button("↻", func(): _rotate(1), 60, 56))
	top.add_child(UIKit.button("−", func(): _zoom(1.15), 56, 56))
	top.add_child(UIKit.button("+", func(): _zoom(1.0 / 1.15), 56, 56))
	auto_all_btn = UIKit.button("", _toggle_full_auto, 130, 56)
	top.add_child(auto_all_btn)
	speed_btn = UIKit.button("", _toggle_speed, 64, 56)
	top.add_child(speed_btn)
	top.add_child(UIKit.button("Flee" if not encounter.is_empty() else "Retreat", _retreat, 110, 56))
	_update_toggle_labels()

	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = 10
	bottom.offset_right = -10
	bottom.offset_bottom = -8
	bottom.add_theme_constant_override("separation", 6)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(bottom)
	var info_panel := PanelContainer.new()
	info_panel.self_modulate = Color(1, 1, 1, 0.85)
	info_label = UIKit.label("", 18)
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_panel.add_child(info_label)
	bottom.add_child(info_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bottom.add_child(row)
	var up := PanelContainer.new()
	up.custom_minimum_size = Vector2(250, 0)
	unit_label = UIKit.label("", 17)
	up.add_child(unit_label)
	row.add_child(up)
	var skill_scroll := ScrollContainer.new()   # 8+ skills at high level: scroll sideways if they don't fit
	skill_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skill_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	skill_scroll.custom_minimum_size = Vector2(0, 74)
	skill_bar = HBoxContainer.new()
	skill_bar.add_theme_constant_override("separation", 6)
	skill_scroll.add_child(skill_bar)
	row.add_child(skill_scroll)
	confirm_btn = UIKit.button("Confirm", _confirm_cast, 120, 72)
	confirm_btn.visible = false
	confirm_btn.add_theme_color_override("font_color", UIKit.ACCENT)
	row.add_child(confirm_btn)
	auto_btn = UIKit.button("Auto", _auto_turn, 90, 72)
	row.add_child(auto_btn)
	end_btn = UIKit.button("End turn", _end_turn_pressed, 130, 72)
	row.add_child(end_btn)


func _refresh_ui() -> void:
	var u := battle.current_unit()
	round_label.text = "Round %d" % battle.round_num
	for c in order_bar.get_children():
		c.queue_free()
	var q := battle.turn_queue
	var shown := 0
	for k in q.size():
		var o: BattleUnit = q[(battle.turn_index + k) % q.size()]
		if not o.is_alive():
			continue
		var box := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#2a4a7a") if o.team == BattleUnit.Team.PLAYER else Color("#7a2a2a")
		sb.set_corner_radius_all(6)
		sb.set_border_width_all(3 if k == 0 else 0)
		sb.border_color = UIKit.ACCENT
		box.add_theme_stylebox_override("panel", sb)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tr := TextureRect.new()
		tr.texture = UIKit.sprite_tex(o.def_id)
		tr.custom_minimum_size = Vector2(36, 45)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		box.add_child(tr)
		order_bar.add_child(box)
		shown += 1
		if shown >= 9:
			break
	for c in skill_bar.get_children():
		c.queue_free()
	var mine := u != null and u.team == BattleUnit.Team.PLAYER and not battle.finished
	end_btn.disabled = not mine or busy
	auto_btn.disabled = not mine or busy
	confirm_btn.visible = mine and not busy and mode == "target" and pending_target != NONE
	if u == null:
		return
	var st := []
	for s in u.statuses:
		st.append("%s(%d)" % [s.id, int(s.duration)])
	unit_label.text = "%s  Lv%d%s\nHP %d/%d\nAP %d   MP %d%s" % [u.display_name, u.level, ("  " + Classes.display_name(u.cls)) if u.team == BattleUnit.Team.PLAYER else "", u.hp, u.max_hp, u.ap, u.mp,
		("\n" + " ".join(st)) if not st.is_empty() else ""] + \
		(("\nOn " + String(Terrain.info(battle.grid.feature_at(u.pos)).get("name", ""))) if battle.grid.feature_at(u.pos) != "" else "") + \
		(("\nLocked in melee: %d%% to slip away" % int(round(battle.dodge_chance(u) * 100))) if battle.dodge_chance(u) >= 0.0 and u.mp > 0 else "")
	if not mine:
		return
	for sk in u.skills:
		var s := DataDB.skill(sk)
		var cd := u.cooldown_left(sk)
		var txt := "%s\n%d AP" % [s.get("name", sk), int(s.get("ap", 0))]
		if cd > 0:
			txt = "%s\nwait %d" % [s.get("name", sk), cd - 1 if cd > 1 else 1]
		var many := u.skills.size() > 5
		var b := UIKit.button(txt, _select_skill.bind(sk), 104 if many else 120, 72)
		b.add_theme_font_size_override("font_size", 15 if many else 17)
		b.disabled = busy or u.ap < int(s.get("ap", 0)) or cd > 0
		if sk == selected_skill:
			b.add_theme_color_override("font_color", UIKit.ACCENT)
		b.add_theme_color_override("font_outline_color", UIKit.ELEMENT_COLORS.get(Rules.skill_element(u, s), Color.WHITE))
		b.add_theme_constant_override("outline_size", 2)
		skill_bar.add_child(b)


func _set_info(t: String) -> void:
	info_label.text = t


# ======================================================================= highlights

func _clear_highlights() -> void:
	for p in highlight_nodes:
		highlight_nodes[p].visible = false


func _hl(p: Vector2i, c: Color) -> void:
	if highlight_nodes.has(p):
		var n: MeshInstance3D = highlight_nodes[p]
		n.material_override = _mat(c, true)
		n.visible = true


func _refresh_highlights() -> void:
	_clear_highlights()
	var u := battle.current_unit()
	if busy or u == null or u.team != BattleUnit.Team.PLAYER or battle.finished:
		return
	if mode == "move":
		for p in reach:
			if p != u.pos:
				_hl(p, Color(0.3, 0.6, 1.0, 0.45))
		_hl(u.pos, Color(1.0, 0.85, 0.3, 0.5))
	else:
		for p in battle.range_tiles(u, selected_skill):
			var ok := battle.can_cast(u, selected_skill, p) == ""
			_hl(p, Color(1.0, 0.25, 0.25, 0.6) if ok else Color(1.0, 0.45, 0.45, 0.35))
		if pending_target != NONE:
			for p in battle.area_tiles(DataDB.skill(selected_skill), u.pos, pending_target):
				_hl(p, Color(1.0, 0.65, 0.1, 0.75))


# ======================================================================= turn flow

func _on_turn_started() -> void:
	if battle.finished or battle.round_num > max_rounds:
		if not battle.finished:
			fled = true   # ran out of rounds: treated as slipping away, not a wipe
		_show_result()
		return
	var u := battle.current_unit()
	mode = "move"
	selected_skill = ""
	pending_target = NONE
	_refresh_all_visuals()
	if u.team == BattleUnit.Team.PLAYER and Game.full_auto:
		_set_info("Full Auto: %s is acting..." % u.display_name)
		_refresh_ui()
		_run_ai_turn(u)
	elif u.team == BattleUnit.Team.PLAYER:
		reach = battle.reachable(u)
		_set_info("%s's turn. Tap a blue tile to move, or pick a skill. Drag to pan, pinch/scroll to zoom." % u.display_name)
		_refresh_ui()
		_refresh_highlights()
	else:
		_set_info("%s is acting..." % u.display_name)
		_refresh_ui()
		_clear_highlights()
		_run_ai_turn(u)


func _run_ai_turn(u: BattleUnit) -> void:
	busy = true
	_refresh_ui()
	_clear_highlights()
	await get_tree().create_timer(0.3).timeout
	for _i in 16:
		if battle.finished:
			break
		var a := BattleAI.choose_action(battle, u)
		if a.type == "end":
			break
		if a.type == "cast":
			for p in battle.area_tiles(DataDB.skill(a.skill), u.pos, a.target):
				_hl(p, Color(1.0, 0.4, 0.2, 0.7))
			_set_info("%s uses %s" % [u.display_name, DataDB.skill(a.skill).get("name", a.skill)])
			await get_tree().create_timer(0.35).timeout
			_clear_highlights()
		var ev := battle.apply_action(u, a)
		await _play(ev)
		if not ev.is_empty() and ev[0].type == "error":
			break
	busy = false
	_advance_turn()


func _advance_turn() -> void:
	if not battle.finished:
		var ev := battle.end_turn()
		await _play(ev)
	_on_turn_started()


func _end_turn_pressed() -> void:
	if busy:
		return
	_advance_turn()


func _update_toggle_labels() -> void:
	auto_all_btn.text = "Full Auto: ON" if Game.full_auto else "Full Auto"
	auto_all_btn.add_theme_color_override("font_color", UIKit.ACCENT if Game.full_auto else UIKit.TEXT)
	speed_btn.text = "%d×" % Game.battle_speed
	Engine.time_scale = Game.battle_speed


func _toggle_full_auto() -> void:
	Game.full_auto = not Game.full_auto
	_update_toggle_labels()
	var u := battle.current_unit()
	if Game.full_auto and not busy and u != null and u.team == BattleUnit.Team.PLAYER and not battle.finished:
		_run_ai_turn(u)


func _toggle_speed() -> void:
	Game.battle_speed = 2 if Game.battle_speed == 1 else (3 if Game.battle_speed == 2 else 1)
	_update_toggle_labels()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _auto_turn() -> void:
	if busy:
		return
	_run_ai_turn(battle.current_unit())


func _select_skill(sk: String) -> void:
	if busy:
		return
	var u := battle.current_unit()
	if selected_skill == sk:
		mode = "move"
		selected_skill = ""
		pending_target = NONE
		_set_info("Skill cancelled.")
	else:
		mode = "target"
		selected_skill = sk
		pending_target = NONE
		var s := DataDB.skill(sk)
		_set_info(UIKit.skill_text(sk) + "\nTap a red tile to aim, tap again (or Confirm) to cast.")
		if s.get("target", "") == "self":
			_aim(u.pos)
	_refresh_ui()
	_refresh_highlights()


func _aim(p: Vector2i) -> void:
	var u := battle.current_unit()
	pending_target = p
	var lines := []
	for r in battle.preview(u, selected_skill, p):
		var v := battle.unit_by_uid(r.uid)
		var t := "%s: " % v.display_name
		match String(r.kind):
			"damage":
				t += "%d–%d damage" % [r.min, r.max]
				var bits := []
				if r.flank == "back":
					bits.append("from behind ×1.25")
				elif r.flank == "side":
					bits.append("from the side ×1.1")
				if float(r.element_mult) > 1.0:
					bits.append("element ×%.2f" % r.element_mult)
				elif float(r.element_mult) < 1.0:
					bits.append("resisted ×%.2f" % r.element_mult)
				if not bits.is_empty():
					t += " (" + ", ".join(bits) + ")"
				if r.lethal:
					t += "  LETHAL"
			"heal":
				t += "heal %d–%d" % [r.min, r.max]
			"shield":
				t += "shield"
			_:
				t += String(r.get("status", r.kind))
		lines.append(t)
	_set_info("%s → %s" % [DataDB.skill(selected_skill).get("name", ""), "; ".join(lines) if not lines.is_empty() else "no one in the area"])
	_refresh_ui()
	_refresh_highlights()


func _confirm_cast() -> void:
	if busy or pending_target == NONE:
		return
	var u := battle.current_unit()
	busy = true
	_clear_highlights()
	_refresh_ui()
	var ev := battle.cast(u, selected_skill, pending_target)
	mode = "move"
	selected_skill = ""
	pending_target = NONE
	await _play(ev)
	busy = false
	_after_player_action()


func _after_player_action() -> void:
	if battle.finished:
		_show_result()
		return
	var u := battle.current_unit()
	reach = battle.reachable(u)
	_refresh_all_visuals()
	_refresh_ui()
	_refresh_highlights()


func _on_tile_tapped(p: Vector2i) -> void:
	if busy or battle.finished:
		return
	var u := battle.current_unit()
	var tu := battle.unit_at(p)
	if u.team != BattleUnit.Team.PLAYER:
		if tu != null:
			_inspect(tu)
		return
	if mode == "target":
		if p == pending_target:
			_confirm_cast()
			return
		var why := battle.can_cast(u, selected_skill, p)
		if why == "":
			_aim(p)
		elif tu != null and not battle.in_skill_range(u, selected_skill, p):
			_inspect(tu, "Out of range. ")
		else:
			_set_info("Can't cast there: " + why)
		return
	if tu != null and tu != u:
		_inspect(tu)
		return
	if battle.grid.feature_at(p) != "" and not reach.has(p):
		_set_info("Special tile — " + Terrain.describe(battle.grid.feature_at(p)))
		return
	if reach.has(p) and p != u.pos:
		busy = true
		_clear_highlights()
		var ev := battle.move_unit(u, p)
		await _play(ev)
		busy = false
		_after_player_action()


func _inspect(v: BattleUnit, prefix: String = "") -> void:
	var st := []
	for s in v.statuses:
		st.append("%s %d" % [s.id, int(s.duration)])
	_set_info("%s%s Lv%d — %s %s — HP %d/%d, Power %d, Def %d, MP %d, Jump %d, Dodge %d, Lock %d%s" % [prefix, v.display_name, v.level,
		v.element.capitalize(), v.cls.capitalize(), v.hp, v.max_hp, v.power, v.defense, v.base_mp, v.jump, v.dodge, v.lock,
		(" — " + ", ".join(st)) if not st.is_empty() else ""] +
		(("\nStanding on " + Terrain.describe(battle.grid.feature_at(v.pos))) if battle.grid.feature_at(v.pos) != "" else ""))


# ======================================================================= animation

func _play(events: Array) -> void:
	for e in events:
		match String(e.type):
			"move":
				await _anim_path(e.uid, e.path, 0.16)
			"push":
				await _anim_path(e.uid, e.path, 0.09)
			"teleport":
				await _anim_teleport(e.uid, e.to)
			"cast":
				await _anim_cast(e)
			"damage":
				var txt := str(e.amount) if int(e.amount) > 0 or int(e.absorbed) == 0 else "absorbed"
				if e.crit:
					txt += "!"
				if e.source == "collision":
					txt += " bump"
				elif e.source == "fall":
					txt += " fall"
				_float_text(e.uid, txt, Color("#ff6b6b") if e.source != "burn" else Color("#ff9f43"), 1.3 if e.crit else 1.0)
				_shake(e.uid)
				_update_unit_visual(battle.unit_by_uid(e.uid))
				await get_tree().create_timer(0.18).timeout
			"heal":
				_float_text(e.uid, "+%d" % e.amount, Color("#7dff9a"))
				_update_unit_visual(battle.unit_by_uid(e.uid))
				await get_tree().create_timer(0.15).timeout
			"status":
				_float_text(e.uid, String(e.status), STATUS_COLORS.get(e.status, Color.WHITE), 0.8)
				_update_unit_visual(battle.unit_by_uid(e.uid))
				await get_tree().create_timer(0.12).timeout
			"dodge":
				if e.ok:
					_float_text(e.uid, "Dodged!", Color("#9fe8ff"), 0.9)
				else:
					_float_text(e.uid, "Tackled! (-MP, -%d AP)" % int(battle.cfg.get("dodge", {}).get("ap_loss", 1)), Color("#ffb347"), 1.0)
				await get_tree().create_timer(0.35).timeout
			"death":
				await _anim_death(e.uid)
			"round", "turn_start":
				_refresh_ui()
	_refresh_all_visuals()


func _anim_path(uid: int, path: Array, step_time: float) -> void:
	var root: Node3D = unit_nodes[uid].root
	var u := battle.unit_by_uid(uid)
	marker_holder.visible = false
	for i in range(1, path.size()):
		var a: Vector3 = world_pos(path[i - 1])
		var b: Vector3 = world_pos(path[i])
		var d: Vector2i = path[i] - path[i - 1]
		(unit_nodes[uid].sprite as Sprite3D).flip_h = Vector3(d.x, 0, d.y).dot(cam.global_transform.basis.x) < -0.01
		var tw := create_tween()
		var mid := (a + b) / 2.0 + Vector3(0, 0.25 + absf(b.y - a.y) * 0.5, 0)
		tw.tween_property(root, "position", mid, step_time / 2.0)
		tw.tween_property(root, "position", b, step_time / 2.0)
		await tw.finished
	_update_unit_visual(u)


func _anim_teleport(uid: int, to: Vector2i) -> void:
	var root: Node3D = unit_nodes[uid].root
	var tw := create_tween()
	tw.tween_property(root, "scale", Vector3(0.05, 1.4, 0.05), 0.15)
	tw.tween_callback(func(): root.position = world_pos(to))
	tw.tween_property(root, "scale", Vector3.ONE, 0.15)
	await tw.finished


func _anim_cast(e: Dictionary) -> void:
	var s := DataDB.skill(e.skill)
	var col: Color = UIKit.ELEMENT_COLORS.get(Rules.skill_element(battle.unit_by_uid(e.uid), s), Color.WHITE)
	col.a = 0.8
	for p in e.tiles:
		_hl(p, col)
	var root: Node3D = unit_nodes[e.uid].root
	var u := battle.unit_by_uid(e.uid)
	_update_unit_visual(u)
	var tw := create_tween()
	tw.tween_property(root, "position:y", 0.3, 0.1).as_relative()
	tw.tween_property(root, "position:y", -0.3, 0.1).as_relative()
	await tw.finished
	_float_text(e.uid, s.get("name", ""), col.lightened(0.3), 0.8)
	await get_tree().create_timer(0.15).timeout
	_clear_highlights()


func _anim_death(uid: int) -> void:
	var root: Node3D = unit_nodes[uid].root
	var spr: Sprite3D = unit_nodes[uid].sprite
	var tw := create_tween()
	tw.tween_property(spr, "modulate", Color(1, 1, 1, 0), 0.4)
	await tw.finished
	root.visible = false


func _shake(uid: int) -> void:
	var spr: Sprite3D = unit_nodes[uid].sprite
	var tw := create_tween()
	for i in 3:
		tw.tween_property(spr, "position:x", 0.08, 0.03)
		tw.tween_property(spr, "position:x", -0.08, 0.03)
	tw.tween_property(spr, "position:x", 0.0, 0.03)


func _float_text(uid: int, text: String, col: Color, scale_mult: float = 1.0) -> void:
	var root: Node3D = unit_nodes[uid].root
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = int(56 * scale_mult)
	l.outline_size = 14
	l.modulate = col
	l.pixel_size = 0.006
	l.position = root.position + Vector3(0, 1.2, 0)
	add_child(l)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", 0.9, 0.9).as_relative()
	tw.tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)


# ======================================================================= camera & input

func _rotate(dir: int) -> void:
	yaw_deg += 90.0 * dir
	var tw := create_tween()
	tw.tween_property(cam_pivot, "rotation_degrees:y", yaw_deg, 0.3)
	tw.tween_callback(func():
		for u in battle.units:
			if u.is_alive():
				_update_unit_visual(u))


func _zoom(f: float) -> void:
	var g := battle.grid
	cam.size = clampf(cam.size * f, 4.0, maxf(g.width, g.depth) * 1.8)


func _pan(rel: Vector2) -> void:
	var upp := cam.size / get_viewport().get_visible_rect().size.y
	var right := cam.global_transform.basis.x
	right.y = 0
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var move := (-right.normalized() * rel.x + fwd * rel.y / sin(deg_to_rad(-PITCH))) * upp
	var p := cam_pivot.position + move
	var g := battle.grid
	p.x = clampf(p.x, 0, g.width)
	p.z = clampf(p.z, 0, g.depth)
	cam_pivot.position = p


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position
			if _touches.size() == 1:
				_press_pos = e.position
				_dragged = false
		else:
			_touches.erase(e.index)
			if _touches.is_empty() and not _dragged:
				_tap(e.position)
			if _touches.size() < 2:
				_pinch_dist = 0.0
	elif e is InputEventScreenDrag:
		_touches[e.index] = e.position
		if _touches.size() >= 2:
			var pts := _touches.values()
			var d: float = (pts[0] as Vector2).distance_to(pts[1])
			if _pinch_dist > 0.0 and d > 0.0:
				_zoom(_pinch_dist / d)
			_pinch_dist = d
			_dragged = true
		else:
			if e.position.distance_to(_press_pos) > 14.0:
				_dragged = true
			if _dragged:
				_pan(e.relative)
	elif e is InputEventMouseButton and e.device != InputEvent.DEVICE_ID_EMULATION:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			_zoom(1.0 / 1.1)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			_zoom(1.1)
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_mouse_down = true
				_press_pos = e.position
				_dragged = false
			else:
				_mouse_down = false
				if not _dragged:
					_tap(e.position)
	elif e is InputEventMouseMotion and e.device != InputEvent.DEVICE_ID_EMULATION and _mouse_down:
		if e.position.distance_to(_press_pos) > 8.0:
			_dragged = true
		if _dragged:
			_pan(e.relative)
	elif e is InputEventMagnifyGesture:
		_zoom(1.0 / e.factor)
	elif e is InputEventKey and e.pressed:
		match e.keycode:
			KEY_Q:
				_rotate(-1)
			KEY_E:
				_rotate(1)
			KEY_SPACE, KEY_ENTER:
				_end_turn_pressed()
			KEY_ESCAPE:
				if mode == "target":
					_select_skill(selected_skill)


func _tap(screen_pos: Vector2) -> void:
	var p := pick(screen_pos)
	if p != NONE:
		_on_tile_tapped(p)


## Screen position -> tile. Unit sprites first (they stand above their tile), then tile tops.
func pick(screen_pos: Vector2) -> Vector2i:
	var best := NONE
	var best_depth := INF
	for u in battle.alive_units():
		var root: Node3D = unit_nodes[u.uid].root
		var feet := root.global_position
		if cam.is_position_behind(feet):
			continue
		var s := 1.35 if u.is_boss else 1.0
		var f2 := cam.unproject_position(feet)
		var h2 := cam.unproject_position(feet + Vector3(0, 1.2 * s, 0))
		var half_w := absf(f2.y - h2.y) * 0.35
		if screen_pos.x >= f2.x - half_w and screen_pos.x <= f2.x + half_w and screen_pos.y >= h2.y and screen_pos.y <= f2.y + 6:
			var depth := cam.global_position.distance_to(feet)
			if depth < best_depth:
				best_depth = depth
				best = u.pos
	if best != NONE:
		return best
	var o := cam.project_ray_origin(screen_pos)
	var d := cam.project_ray_normal(screen_pos)
	if absf(d.y) < 1e-5:
		return NONE
	var best_t := INF
	for p in battle.grid.all_tiles():
		var y := tile_top(p) + 0.03
		var t := (y - o.y) / d.y
		if t < 0 or t >= best_t:
			continue
		var hit := o + d * t
		if hit.x >= p.x and hit.x <= p.x + 1 and hit.z >= p.y and hit.z <= p.y + 1:
			best_t = t
			best = p
	return best


# ======================================================================= results

func _retreat() -> void:
	if battle.finished:
		return
	var dlg := ConfirmationDialog.new()
	dlg.dialog_text = "Flee back into the labyrinth? No rewards." if not encounter.is_empty() else "Retreat? Counts as a defeat (you keep a little XP)."
	dlg.confirmed.connect(func():
		fled = true
		battle.finished = true
		battle.winner_team = BattleUnit.Team.ENEMY
		_show_result())
	ui.add_child(dlg)
	dlg.popup_centered()


var _result_shown := false


func _show_result() -> void:
	if _result_shown:
		return
	_result_shown = true
	busy = true
	_refresh_ui()
	_clear_highlights()
	marker_holder.visible = false
	if not encounter.is_empty():
		_show_lab_result()
		return
	var won := battle.finished and battle.winner_team == BattleUnit.Team.PLAYER
	var kos := 0
	for u in battle.units:
		if u.team == BattleUnit.Team.PLAYER and not u.is_alive():
			kos += 1
	var r := Game.profile.grant_battle_rewards(stage_id, won, battle.round_num, kos, deployed_ids, Game.today())
	Game.save()
	Game.last_result = r
	var lines := []
	if won:
		lines.append("★".repeat(r.stars) + "☆".repeat(3 - r.stars) + "   (rounds: %d, fallen: %d)" % [battle.round_num, kos])
	lines.append("+%d Glints%s%s   ·   +%d Gold" % [r.glints, "  (first clear!)" if r.first_clear else "", "  (+daily bonus)" if r.get("daily", false) else "", int(r.get("gold", 0))])
	lines.append("%d XP split between %d Lanterns: +%d each" % [int(r.get("xp_total", r.xp)), maxi(1, int(r.get("xp_total", r.xp)) / maxi(1, r.xp)), r.xp])
	for g in r.get("gear", []):
		lines.append("First-clear reward: " + Gear.describe(g))
	for id in r.levels:
		lines.append("%s reached Lv %d!" % [DataDB.unit_def(id).name, int(Game.profile.owned[id].level)])
	if r.account_level_up:
		lines.append("Account level up! Lv %d" % Game.profile.account_level)
	_results_panel("Victory!" if won else "Defeat", UIKit.ACCENT if won else Color("#ff8080"), lines,
		[["Retry", func(): get_tree().reload_current_scene()], ["Continue", func(): Game.goto("res://scenes/campaign.tscn")]])


func _show_lab_result() -> void:
	var p := Game.profile
	var lab := Game.lab_resume()
	var won := not fled and battle.finished and battle.winner_team == BattleUnit.Team.PLAYER
	p.record_hp(battle.units)
	var title := ""
	var col := UIKit.ACCENT
	var lines := []
	var next_scene := "res://scenes/labyrinth.tscn"
	var foe_i := int(encounter.get("foe", -1))
	if won:
		title = "Victory!"
		var survivors := []
		for u in battle.units:
			if u.team == BattleUnit.Team.PLAYER and u.is_alive():
				survivors.append(u.def_id)
		var r := p.grant_encounter_rewards(encounter.enemies, survivors, Game.rng, String(encounter.get("floor", "")))
		lines.append("%d XP split between the Lanterns still standing: +%d each" % [int(r.get("xp_total", r.xp)), r.xp])
		lines.append("+%d Gold   ·   +%d Glints" % [r.gold, r.glints])
		var drops := []
		for item in r.drops:
			drops.append("%d× %s" % [int(r.drops[item]), PlayerProfile.item_def(item).get("name", item)])
		if not drops.is_empty():
			lines.append("Found: " + ", ".join(drops) + "  (in your bag until you get back to town)")
		for g in r.gear:
			lines.append("%s DROP!  %s  (in your bag)" % [Gear.rarity_name(g).to_upper(), Gear.describe(g)])
		for id in r.levels:
			lines.append("%s reached Lv %d!" % [DataDB.unit_def(id).name, int(p.owned[id].level)])
		if foe_i >= 0 and lab != null:
			lab.foes[foe_i].alive = false
			var bonus := p.claim_foe_first(String(encounter.get("floor", "")), foe_i, int(encounter.enemies[0].get("level", 1)))
			if bonus > 0:
				lines.append("FIRST TIME BEATING THIS FOE!  +%d Glints" % bonus)
			lines.append("The FOE is gone... for this dive.")
	elif fled:
		title = "You slipped away"
		col = UIKit.TEXT
		lines.append("No rewards. Your Lanterns keep their wounds.")
		if foe_i >= 0 and lab != null:
			var f: Dictionary = lab.foes[foe_i]
			f.pos = f.path[0]
			f.target_i = 1 if f.path.size() > 1 else 0
			f.dir = 1
	else:
		title = "Your party fell..."
		col = Color("#ff8080")
		var res := Game.end_dive(false)
		lines.append("Harbor rescuers carried you home and took %d Gold for the trouble. Rest at the Inn." % int(res.gold_lost))
		var lost := []
		for item in res.gear:
			lost.append("%d× %s" % [int(res.gear[item]), Gear.display_name(item)])
		for item in res.haul:
			lost.append("%d× %s" % [int(res.haul[item]), PlayerProfile.item_def(item).get("name", item)])
		if not lost.is_empty():
			lines.append("Your bag was lost: " + ", ".join(lost))
		next_scene = "res://scenes/main.tscn"
	if lab != null and not p.expedition.is_empty():
		Game.lab_save_state()
	Game.save()

	_results_panel(title, col, lines, [["Continue", func(): Game.goto(next_scene)]])


# ======================================================================= results page (stats)

var _detail_label: Label
var _stats_grid: GridContainer
var _show_enemies := false


func _results_panel(title: String, col: Color, lines: Array, buttons: Array) -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(980, minf(640.0, get_viewport().get_visible_rect().size.y - 40))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	scroll.add_child(UIKit.margin(v, 18))
	var head := HBoxContainer.new()
	var t := UIKit.label(title, 40, col)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	for b in buttons:
		head.add_child(UIKit.button(b[0], b[1], 150, 58))
	v.add_child(head)
	for l in lines:
		var lb := UIKit.label(l, 18)
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(lb)
	var sh := HBoxContainer.new()
	sh.add_child(UIKit.label("Battle report — tap a name for details", 20, UIKit.ACCENT))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_child(spacer)
	sh.add_child(UIKit.button("Show enemies", func():
		_show_enemies = not _show_enemies
		_fill_stats(), 170, 48))
	v.add_child(sh)
	_stats_grid = GridContainer.new()
	_stats_grid.columns = 8
	_stats_grid.add_theme_constant_override("h_separation", 14)
	_stats_grid.add_theme_constant_override("v_separation", 4)
	v.add_child(_stats_grid)
	var dp := PanelContainer.new()
	_detail_label = UIKit.label("", 16)
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dp.add_child(_detail_label)
	v.add_child(dp)
	_fill_stats()
	var first := _report_units()
	if not first.is_empty():
		_show_unit_detail(first[0])


func _report_units() -> Array:
	var out := []
	for u in battle.units:
		if u.team == BattleUnit.Team.PLAYER or _show_enemies:
			out.append(u)
	return out


func _fill_stats() -> void:
	for c in _stats_grid.get_children():
		c.queue_free()
	var rounds := maxi(1, battle.round_num)
	for h in ["", "Damage", "Dmg/round", "Healing", "Shields", "Taken", "Kills", "Best hit"]:
		_stats_grid.add_child(UIKit.label(h, 16, UIKit.MUTED))
	var best_dmg := 0
	for u in _report_units():
		best_dmg = maxi(best_dmg, int(battle.stats.get(u.uid, {}).get("damage", 0)))
	for u in _report_units():
		var st: Dictionary = battle.stats.get(u.uid, battle._stat(u.uid))
		var name_btn := UIKit.button(("%s%s" % [u.display_name, "" if u.is_alive() else " ✝"]), _show_unit_detail.bind(u), 210, 44)
		name_btn.add_theme_font_size_override("font_size", 16)
		name_btn.add_theme_color_override("font_color", Color("#9fd0ff") if u.team == BattleUnit.Team.PLAYER else Color("#ffb0b0"))
		_stats_grid.add_child(name_btn)
		var dmg := int(st.damage)
		var dl := UIKit.label(str(dmg), 17, UIKit.ACCENT if dmg == best_dmg and dmg > 0 else UIKit.TEXT)
		_stats_grid.add_child(dl)
		_stats_grid.add_child(UIKit.label("%.1f" % (float(dmg) / rounds), 17))
		_stats_grid.add_child(UIKit.label(str(int(st.heal)), 17, Color("#7dff9a") if int(st.heal) > 0 else UIKit.TEXT))
		_stats_grid.add_child(UIKit.label(str(int(st.shield)), 17))
		_stats_grid.add_child(UIKit.label(str(int(st.taken)), 17))
		_stats_grid.add_child(UIKit.label(str(int(st.kills)), 17))
		_stats_grid.add_child(UIKit.label(str(int(st.max_hit)), 17))


func _show_unit_detail(u: BattleUnit) -> void:
	var st: Dictionary = battle.stats.get(u.uid, battle._stat(u.uid))
	var rounds := maxi(1, battle.round_num)
	var lines := ["%s  Lv%d  —  %s (%d/%d HP at the end)" % [u.display_name, u.level, "standing" if u.is_alive() else "fell", maxi(0, u.hp), u.max_hp],
		"Damage %d (%.1f per round) · healing done %d · shields %d · healed by others/self %d · damage taken %d · kills %d · crits %d" % [
			int(st.damage), float(st.damage) / rounds, int(st.heal), int(st.shield), int(st.healed), int(st.taken), int(st.kills), int(st.crits)], ""]
	var sk: Dictionary = st.skills
	var ids := sk.keys()
	ids.sort_custom(func(a, b): return int(sk[a].damage) + int(sk[a].heal) > int(sk[b].damage) + int(sk[b].heal))
	if ids.is_empty():
		lines.append("Did not act.")
	for id in ids:
		var s: Dictionary = sk[id]
		var name := String(DataDB.skill(id).get("name", {"regen": "Regeneration", "lifesteal": "Lifesteal", "burn": "Burn", "start_shield": "Opening shield"}.get(id, id)))
		var parts := []
		if int(s.casts) > 0:
			parts.append("%d cast%s" % [int(s.casts), "" if int(s.casts) == 1 else "s"])
		if int(s.damage) > 0:
			parts.append("%d damage over %d hit%s (avg %d, best %d)" % [int(s.damage), int(s.hits), "" if int(s.hits) == 1 else "s",
				int(s.damage) / maxi(1, int(s.hits)), int(s.max_hit)])
		if int(s.crits) > 0:
			parts.append("%d crit%s" % [int(s.crits), "" if int(s.crits) == 1 else "s"])
		if int(s.kills) > 0:
			parts.append("%d kill%s" % [int(s.kills), "" if int(s.kills) == 1 else "s"])
		if int(s.heal) > 0:
			parts.append("%d healing" % int(s.heal))
		if int(s.shield) > 0:
			parts.append("%d shields" % int(s.shield))
		if int(s.statuses) > 0:
			parts.append("%d status%s applied" % [int(s.statuses), "" if int(s.statuses) == 1 else "es"])
		lines.append("• %s: %s" % [name, ", ".join(parts) if not parts.is_empty() else "no effect"])
	_detail_label.text = "\n".join(lines)
