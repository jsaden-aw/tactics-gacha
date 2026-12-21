extends Node3D
## First-person labyrinth view (Etrian Odyssey style). Rules live in Labyrinth (scripts/core).

const WALL_H := 1.2
const EYE := 0.6
const MOVE_TIME := 0.16
const TURN_TIME := 0.14
const DANGER_COLORS := [Color("#4aa3ff"), Color("#f2c14e"), Color("#ff4d4d")]

var lab: Labyrinth
var cam: Camera3D
var cam_yaw := 0.0
var busy := false
var chest_nodes := {}       # "x,y" -> Node3D
var foe_nodes := []         # index -> Sprite3D

var ui: Control
var floor_label: Label
var danger_orb: Panel
var party_label: Label
var msg_label: Label
var action_btn: Button
var town_btn: Button
var minimap: MapView
var bigmap_layer: Control
var bigmap: MapView

var _press_pos := Vector2.ZERO
var _pressing := false


## Auto-map drawing (explored tiles, walls next to them, icons, FOEs, player arrow).
class MapView extends Control:
	var scene
	var cell := 12.0

	func _draw() -> void:
		var lab: Labyrinth = scene.lab
		if lab == null:
			return
		var p := Game.profile
		var explored: Array = p.lab_maps.get(lab.floor_id, [])
		var opened: Array = p.lab_chests.get(lab.floor_id, [])
		cell = floorf(minf(size.x / lab.width, size.y / lab.height))
		var off := (size - Vector2(lab.width, lab.height) * cell) / 2.0
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.06, 0.1, 0.75))
		var known := {}
		for k in explored:
			var parts: PackedStringArray = k.split(",")
			var c := Vector2i(parts[0].to_int(), parts[1].to_int())
			known[c] = true
			for d in Labyrinth.DIRS:
				known[c + d] = true
		for c in known:
			var r := Rect2(off + Vector2(c) * cell, Vector2(cell, cell))
			var t := lab.tile(c)
			if t == "#":
				draw_rect(r, Color("#59607a"))
			elif explored.has(Labyrinth.key(c)):
				draw_rect(r.grow(-0.5), Color("#2a3350"))
				var ctr := r.get_center()
				match t:
					">":
						draw_colored_polygon(PackedVector2Array([ctr + Vector2(-cell * 0.35, -cell * 0.25), ctr + Vector2(cell * 0.35, -cell * 0.25), ctr + Vector2(0, cell * 0.3)]), Color("#f2c14e"))
					"<", "S":
						draw_colored_polygon(PackedVector2Array([ctr + Vector2(-cell * 0.35, cell * 0.25), ctr + Vector2(cell * 0.35, cell * 0.25), ctr + Vector2(0, -cell * 0.3)]), Color("#9fe8ff"))
					"T":
						draw_rect(Rect2(ctr - Vector2(cell, cell) * 0.25, Vector2(cell, cell) * 0.5), Color("#7a6a3a") if opened.has(Labyrinth.key(c)) else Color("#ffd23c"))
					"H":
						draw_circle(ctr, cell * 0.25, Color("#5fd3ff"))
		for f in lab.foes:
			if f.alive:
				draw_circle(off + (Vector2(f.pos) + Vector2(0.5, 0.5)) * cell, cell * 0.38, Color("#ff4d4d"))
		var pc := off + (Vector2(lab.pos) + Vector2(0.5, 0.5)) * cell
		var fwd := Vector2(Labyrinth.DIRS[lab.facing])
		var side := Vector2(-fwd.y, fwd.x)
		draw_colored_polygon(PackedVector2Array([pc + fwd * cell * 0.45, pc - fwd * cell * 0.3 + side * cell * 0.3, pc - fwd * cell * 0.3 - side * cell * 0.3]), Color.WHITE)


func _ready() -> void:
	lab = Game.lab_resume()
	if lab == null:
		Game.goto("res://scenes/main.tscn")
		return
	_build_world()
	_build_ui()
	Game.profile.mark_explored(lab.floor_id, lab.pos)
	_place_camera()
	_refresh()
	_set_msg(String(lab.data.get("name", "")) + (" — tap ▲ or swipe up to walk." if lab.tile(lab.pos) == "S" else ""))
	_update_action()


# ======================================================================= world

func _mat(tex_name: String, uv: Vector3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/textures/%s.png" % tex_name)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.uv1_scale = uv
	return m


func _cell_pos(p: Vector2i, y: float = 0.0) -> Vector3:
	return Vector3(p.x + 0.5, y, p.y + 0.5)


func _build_world() -> void:
	var arena: Dictionary = lab.data.get("arena", {})
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(arena.get("bg", "#10141f"))
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.5, 0.7)
	env.ambient_light_energy = 0.12
	env.fog_enabled = true
	env.fog_light_color = Color(arena.get("bg", "#10141f"))
	env.fog_density = 0.18
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var wall_mat := _mat("lab_wall", Vector3(3, 2, 1))
	var box := BoxMesh.new()
	box.size = Vector3(1, WALL_H, 1)
	for y in lab.height:
		for x in lab.width:
			var p := Vector2i(x, y)
			if lab.is_open(p):
				continue
			var near_open := false
			for d in Labyrinth.DIRS:
				if lab.is_open(p + d):
					near_open = true
			if not near_open:
				continue
			var w := MeshInstance3D.new()
			w.mesh = box
			w.material_override = wall_mat
			w.position = _cell_pos(p, WALL_H / 2.0)
			add_child(w)
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(lab.width, lab.height)
	var fl := MeshInstance3D.new()
	fl.mesh = floor_mesh
	fl.material_override = _mat("lab_floor", Vector3(lab.width, lab.height, 1))
	fl.position = Vector3(lab.width / 2.0, 0, lab.height / 2.0)
	add_child(fl)
	var ce := MeshInstance3D.new()
	ce.mesh = floor_mesh
	ce.material_override = _mat("lab_ceiling", Vector3(lab.width, lab.height, 1))
	ce.position = Vector3(lab.width / 2.0, WALL_H, lab.height / 2.0)
	ce.rotation_degrees.x = 180
	add_child(ce)

	var opened: Array = Game.profile.lab_chests.get(lab.floor_id, [])
	for y in lab.height:
		for x in lab.width:
			var p := Vector2i(x, y)
			match lab.tile(p):
				"T":
					if not opened.has(Labyrinth.key(p)):
						chest_nodes[Labyrinth.key(p)] = _make_chest(p)
				"H":
					_make_spring(p)
				">", "<", "S":
					_make_stairs(p, lab.tile(p))
	for f in lab.foes:
		var s := Sprite3D.new()
		s.texture = UIKit.sprite_tex(f.id)
		s.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		s.shaded = false
		s.pixel_size = 1.05 / 40.0
		s.offset = Vector2(0, 20)
		s.modulate = Color(1.0, 0.75, 0.8)
		s.position = _cell_pos(f.pos)
		s.visible = f.alive
		add_child(s)
		foe_nodes.append(s)

	cam = Camera3D.new()
	cam.fov = 80
	cam.near = 0.05
	add_child(cam)
	cam.current = true
	var lantern := OmniLight3D.new()
	lantern.light_color = Color(1.0, 0.82, 0.55)
	lantern.light_energy = 1.6
	lantern.omni_range = 5.0
	lantern.omni_attenuation = 1.3
	lantern.position = Vector3(0.15, -0.1, 0)
	cam.add_child(lantern)


func _make_chest(p: Vector2i) -> Node3D:
	var n := Node3D.new()
	n.position = _cell_pos(p)
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.45, 0.3, 0.3)
	m.mesh = b
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#b8862e")
	mat.emission_enabled = true
	mat.emission = Color("#5a3a00")
	m.material_override = mat
	m.position.y = 0.15
	n.add_child(m)
	add_child(n)
	return n


func _make_spring(p: Vector2i) -> void:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.35
	c.bottom_radius = 0.35
	c.height = 0.04
	m.mesh = c
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#5fd3ff")
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material_override = mat
	m.position = _cell_pos(p, 0.02)
	add_child(m)


func _make_stairs(p: Vector2i, t: String) -> void:
	var m := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.8, 0.8)
	m.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#f2c14e") if t == ">" else Color("#9fe8ff")
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material_override = mat
	m.position = _cell_pos(p, 0.01)
	add_child(m)
	var l := Label3D.new()
	l.text = {">": "▼ down", "<": "▲ up", "S": "▲ town"}[t]
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 48
	l.outline_size = 10
	l.pixel_size = 0.004
	l.modulate = mat.albedo_color
	l.position = _cell_pos(p, 0.55)
	add_child(l)


## Camera sits toward the back of its square so walls right in front aren't point-blank.
func _cam_pos() -> Vector3:
	var f := Labyrinth.DIRS[lab.facing]
	return _cell_pos(lab.pos, EYE) - Vector3(f.x, 0, f.y) * 0.32


func _place_camera() -> void:
	cam_yaw = -90.0 * lab.facing
	cam.position = _cam_pos()
	cam.rotation_degrees = Vector3(0, cam_yaw, 0)


# ======================================================================= UI

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.theme = UIKit.theme()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)

	var tl := VBoxContainer.new()
	tl.position = Vector2(12, 10)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(tl)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	danger_orb = Panel.new()
	danger_orb.custom_minimum_size = Vector2(28, 28)
	row.add_child(danger_orb)
	floor_label = UIKit.label("", 20, UIKit.ACCENT)
	row.add_child(floor_label)
	tl.add_child(row)
	var pp := PanelContainer.new()
	pp.self_modulate = Color(1, 1, 1, 0.85)
	party_label = UIKit.label("", 16)
	pp.add_child(party_label)
	tl.add_child(pp)

	minimap = MapView.new()
	minimap.scene = self
	minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	minimap.custom_minimum_size = Vector2(220, 190)
	minimap.size = Vector2(220, 190)
	minimap.position = Vector2(-232, 10)
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(minimap)

	# D-pad (bottom right)
	var pad := GridContainer.new()
	pad.columns = 3
	pad.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	pad.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	pad.grow_vertical = Control.GROW_DIRECTION_BEGIN
	pad.offset_right = -12
	pad.offset_bottom = -12
	pad.add_theme_constant_override("h_separation", 6)
	pad.add_theme_constant_override("v_separation", 6)
	pad.add_child(UIKit.button("◀", func(): _turn(-1), 72, 72))
	pad.add_child(UIKit.button("▲", func(): _step(1), 72, 72))
	pad.add_child(UIKit.button("▶", func(): _turn(1), 72, 72))
	pad.add_child(Control.new())
	pad.add_child(UIKit.button("▼", func(): _step(-1), 72, 72))
	pad.add_child(Control.new())
	ui.add_child(pad)

	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = 12
	bottom.offset_bottom = -12
	bottom.add_theme_constant_override("separation", 6)
	ui.add_child(bottom)
	var mp := PanelContainer.new()
	mp.self_modulate = Color(1, 1, 1, 0.85)
	mp.custom_minimum_size = Vector2(430, 0)
	msg_label = UIKit.label("", 17)
	msg_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mp.add_child(msg_label)
	bottom.add_child(mp)
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 6)
	bottom.add_child(brow)
	brow.add_child(UIKit.button("Map", _toggle_map, 100, 64))
	brow.add_child(UIKit.button("Items", _items_menu, 110, 64))
	action_btn = UIKit.button("", _do_action, 200, 64)
	action_btn.add_theme_color_override("font_color", UIKit.ACCENT)
	brow.add_child(action_btn)
	town_btn = UIKit.button("Return to town", _return_to_town, 200, 64)
	brow.add_child(town_btn)

	bigmap_layer = ColorRect.new()
	(bigmap_layer as ColorRect).color = Color(0, 0, 0, 0.6)
	bigmap_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	bigmap_layer.visible = false
	bigmap_layer.gui_input.connect(func(e):
		if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed:
			_toggle_map())
	ui.add_child(bigmap_layer)
	bigmap = MapView.new()
	bigmap.scene = self
	bigmap.set_anchors_preset(Control.PRESET_FULL_RECT)
	bigmap.offset_left = 80
	bigmap.offset_right = -80
	bigmap.offset_top = 40
	bigmap.offset_bottom = -40
	bigmap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bigmap_layer.add_child(bigmap)


func _refresh() -> void:
	var p := Game.profile
	var haul: Dictionary = p.expedition.get("haul", {})
	var n := 0
	for k in haul:
		n += int(haul[k])
	var hg: Dictionary = p.expedition.get("haul_gear", {})
	for k in hg:
		n += int(hg[k])
	floor_label.text = "  %s   ·   bag: %d%s" % [lab.data.get("name", ""), n, "   ·   warded: %d steps" % lab.ward if lab.ward > 0 else ""]
	var sb := StyleBoxFlat.new()
	sb.bg_color = DANGER_COLORS[lab.danger_level()]
	sb.set_corner_radius_all(14)
	sb.set_border_width_all(2)
	sb.border_color = Color(0, 0, 0, 0.6)
	danger_orb.add_theme_stylebox_override("panel", sb)
	var lines := []
	for id in p.team:
		if p.owned.has(id):
			var cur := p.current_hp(id)
			lines.append("%s  %s" % [DataDB.unit_def(id).name, ("%d/%d" % [cur, p.max_hp_of(id)]) if cur > 0 else "fallen"])
	party_label.text = "\n".join(lines)
	minimap.queue_redraw()
	if bigmap_layer.visible:
		bigmap.queue_redraw()


func _set_msg(t: String) -> void:
	msg_label.text = t


func _update_action() -> void:
	var t := lab.tile(lab.pos)
	action_btn.visible = true
	match t:
		">":
			action_btn.text = ("To %s ▼" % Towns.display_name(lab.data.next_town)) if lab.data.has("next_town") else "Go down ▼"
		"<":
			action_btn.text = "Go up ▲"
		"S":
			action_btn.text = "Leave labyrinth"
		_:
			action_btn.visible = false
	town_btn.visible = t in ["<", ">"]


var _items_layer: Control


func _items_menu(target_item: String = "") -> void:
	if busy:
		return
	if _items_layer != null:
		_items_layer.queue_free()
	var p := Game.profile
	_items_layer = ColorRect.new()
	(_items_layer as ColorRect).color = Color(0, 0, 0, 0.6)
	_items_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(_items_layer)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_items_layer.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(UIKit.margin(v, 18))
	var top := HBoxContainer.new()
	var t := UIKit.label("Items" if target_item == "" else "Use %s on..." % PlayerProfile.shop_items()[target_item].name, 26, UIKit.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(UIKit.button("Close", _close_items, 110, 52))
	v.add_child(top)
	if target_item != "":
		for id in p.team:
			if p.owned.has(id):
				var cur := p.current_hp(id)
				v.add_child(UIKit.button("%s  %s" % [DataDB.unit_def(id).name, "%d/%d" % [cur, p.max_hp_of(id)] if cur > 0 else "fallen"],
					func(): _use_item(target_item, id), 420, 56))
		return
	if p.consumables.is_empty():
		v.add_child(UIKit.label("Your item pouch is empty. Buy supplies at the Harbor Market.", 18))
	for item in p.consumables:
		var d: Dictionary = PlayerProfile.shop_items().get(item, {})
		var e: Dictionary = d.get("effect", {})
		var needs_target := e.has("heal_one_pct") or e.has("revive_pct")
		v.add_child(UIKit.button("%s ×%d — %s" % [d.get("name", item), int(p.consumables[item]), d.get("desc", "")],
			(func(): _items_menu(item)) if needs_target else (func(): _use_item(item, "")), 640, 56))


func _close_items() -> void:
	if _items_layer != null:
		_items_layer.queue_free()
		_items_layer = null


func _use_item(item: String, target: String) -> void:
	var r := Game.profile.use_item(item, target)
	_close_items()
	_set_msg(String(r.msg))
	if not r.ok:
		return
	if r.has("ward_steps"):
		lab.ward += int(r.ward_steps)
	Game.lab_save_state()
	Game.save()
	_refresh()
	if r.get("return_town", false):
		_return_to_town()


func _toggle_map() -> void:
	bigmap_layer.visible = not bigmap_layer.visible
	bigmap.queue_redraw()


# ======================================================================= movement

func _turn(d: int) -> void:
	if busy:
		return
	busy = true
	lab.turn(d)
	cam_yaw -= 90.0 * d
	var tw := create_tween().set_parallel(true)
	tw.tween_property(cam, "rotation_degrees:y", cam_yaw, TURN_TIME)
	tw.tween_property(cam, "position", _cam_pos(), TURN_TIME)
	await tw.finished
	busy = false
	Game.lab_save_state()
	_refresh()


func _step(dir: int) -> void:
	if busy:
		return
	busy = true
	var r := lab.step(dir)
	if r.bump:
		var tw := create_tween()
		var fwd := Vector3(Labyrinth.DIRS[lab.facing].x, 0, Labyrinth.DIRS[lab.facing].y) * 0.12 * dir
		tw.tween_property(cam, "position", cam.position + fwd, 0.06)
		tw.tween_property(cam, "position", _cam_pos(), 0.08)
		await tw.finished
		busy = false
		return
	if r.moved:
		var tw := create_tween().set_parallel(true)
		tw.tween_property(cam, "position", _cam_pos(), MOVE_TIME)
		for f in lab.foes:
			var s: Sprite3D = foe_nodes[f.index]
			s.visible = f.alive
			tw.tween_property(s, "position", _cell_pos(f.pos), MOVE_TIME)
		await tw.finished
		Game.profile.mark_explored(lab.floor_id, lab.pos)
	Game.lab_save_state()
	_refresh()
	if r.foe >= 0:
		_start_fight([], r.foe)
		return
	if r.moved:
		_on_arrive()
	if r.encounter:
		_set_msg("Something moves in the mist...")
		await _flash(Color(1, 0.2, 0.2, 0.5))
		_start_fight(lab.roll_encounter(), -1)
		return
	busy = false


func _on_arrive() -> void:
	var p := Game.profile
	var k := Labyrinth.key(lab.pos)
	var chasing := false
	for f in lab.foes:
		if f.alive and f.get("chasing", false):
			chasing = true
	_set_msg("An FOE has spotted you!" if chasing else "")
	match lab.tile(lab.pos):
		"T":
			var opened: Array = p.lab_chests.get(lab.floor_id, [])
			if not opened.has(k):
				opened.append(k)
				p.lab_chests[lab.floor_id] = opened
				var c: Dictionary = lab.data.get("chests", {}).get(k, {})
				var got := []
				if c.has("glints"):
					p.glints += int(c.glints)
					got.append("%d Glints" % int(c.glints))
				if c.has("gear"):
					var hg: Dictionary = p.expedition.get("haul_gear", {})
					hg[c.gear] = int(hg.get(c.gear, 0)) + 1
					p.expedition["haul_gear"] = hg
					got.append(Gear.display_name(c.gear))
				if c.has("item"):
					p.add_material(c.item, int(c.get("count", 1)), true)
					got.append("%d× %s" % [int(c.get("count", 1)), PlayerProfile.item_def(c.item).get("name", c.item)])
				_set_msg("Treasure! Found " + (", ".join(got) if not got.is_empty() else "nothing... someone was here first."))
				if chest_nodes.has(k):
					chest_nodes[k].queue_free()
					chest_nodes.erase(k)
				Game.save()
		"H":
			var used: Array = p.expedition.get("springs", [])
			var sk := lab.floor_id + ":" + k
			if used.has(sk):
				_set_msg("The spring is still. It will refill on your next dive.")
			else:
				used.append(sk)
				p.expedition["springs"] = used
				p.heal_team_fraction(float(Labyrinth.rewards_cfg().get("spring_heal", 0.4)))
				_set_msg("A healing spring. Your Lanterns feel restored.")
				Game.save()
		">":
			if lab.data.has("next_town"):
				_set_msg("Lights below... a town? Stairs down to %s." % Towns.display_name(lab.data.next_town))
			else:
				_set_msg("Stairs lead down into the mist.")
		"<":
			_set_msg("Stairs lead up.")
		"S":
			_set_msg("The way back to %s." % Towns.display_name(Towns.of_floor(lab.floor_id)))
	_update_action()
	_refresh()


func _do_action() -> void:
	if busy:
		return
	var order := Labyrinth.floor_order()
	var i := order.find(lab.floor_id)
	match lab.tile(lab.pos):
		">":
			if lab.data.has("next_town"):
				_enter_town(String(lab.data.next_town))
			elif i + 1 < order.size():
				Game.lab_enter_floor(order[i + 1], "<")
				get_tree().reload_current_scene()
			else:
				_set_msg("The stairs end in thick mist. (Deeper floors are coming soon.)")
		"<":
			if i > 0:
				Game.lab_enter_floor(order[i - 1], ">")
				get_tree().reload_current_scene()
		"S":
			_return_to_town()


func _enter_town(tid: String) -> void:
	if busy:
		return
	var res := Game.reach_town(tid)
	var t := Towns.town(tid)
	var msg := "You made it to %s." % t.get("name", tid)
	if res.first_time:
		var banners := []
		for b in t.get("banners", []):
			banners.append(String(DataDB.banners()[b].name))
		msg = "You found %s! %s New Kindle banner: %s. New gear at the Market." % [t.get("name", tid), t.get("sub", ""), ", ".join(banners)]
	Game.last_result = {"town_msg": msg}
	Game.goto("res://scenes/main.tscn")


func _return_to_town() -> void:
	if busy:
		return
	var res := Game.end_dive(true)
	var parts := []
	for item in res.gear:
		parts.append("%d× %s" % [int(res.gear[item]), Gear.display_name(item)])
	for item in res.haul:
		parts.append("%d× %s" % [int(res.haul[item]), PlayerProfile.item_def(item).get("name", item)])
	Game.last_result = {"town_msg": "Back in %s." % Towns.display_name(Game.profile.town) + (" Brought back: " + ", ".join(parts) + "." if not parts.is_empty() else "")}
	Game.goto("res://scenes/main.tscn")


func _flash(c: Color) -> void:
	var r := ColorRect.new()
	r.color = c
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(r)
	var tw := create_tween()
	tw.tween_property(r, "color:a", 0.0, 0.45)
	await tw.finished
	r.queue_free()


func _start_fight(enemies: Array, foe_index: int) -> void:
	busy = true
	if foe_index >= 0:
		var f: Dictionary = lab.foes[foe_index]
		enemies = lab.foe_enemies(foe_index)
		_set_msg("The %s attacks!" % DataDB.unit_def(f.id).name)
		await _flash(Color(0.6, 0.1, 0.9, 0.6))
	Game.pending_encounter = {"enemies": enemies, "foe": foe_index, "seed": Game.rng.randi(), "floor": lab.floor_id}
	Game.lab_save_state()
	Game.goto("res://scenes/battle.tscn")


# ======================================================================= input

func _unhandled_input(e: InputEvent) -> void:
	if bigmap_layer.visible:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_W, KEY_UP:
				_step(1)
			KEY_S, KEY_DOWN:
				_step(-1)
			KEY_A, KEY_LEFT, KEY_Q:
				_turn(-1)
			KEY_D, KEY_RIGHT, KEY_E:
				_turn(1)
			KEY_M:
				_toggle_map()
			KEY_ENTER, KEY_SPACE:
				if action_btn.visible:
					_do_action()
	# swipe: up = forward, down = back, swipe left = turn left, swipe right = turn right (matches ◀ ▶)
	var pressed := false
	var released := false
	var pos := Vector2.ZERO
	if e is InputEventScreenTouch:
		pressed = e.pressed
		released = not e.pressed
		pos = e.position
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.device != InputEvent.DEVICE_ID_EMULATION:
		pressed = e.pressed
		released = not e.pressed
		pos = e.position
	if pressed:
		_pressing = true
		_press_pos = pos
	elif released and _pressing:
		_pressing = false
		var d := pos - _press_pos
		if d.length() < 40:
			return
		if absf(d.x) > absf(d.y):
			_turn(-1 if d.x < 0 else 1)
		else:
			_step(1 if d.y < 0 else -1)
