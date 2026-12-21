class_name UIKit
extends RefCounted
## Small helpers to build touch-friendly UI in code (big buttons, readable fonts).

const BG := Color("#1b1f2e")
const PANEL := Color("#262b3f")
const ACCENT := Color("#f2c14e")
const TEXT := Color("#e8e6df")
const MUTED := Color("#9aa0b5")
const RARITY_COLORS := {3: Color("#78b4ff"), 4: Color("#c878ff"), 5: Color("#ffd23c")}
const ELEMENT_COLORS := {
	"flame": Color("#ff7a2e"), "tide": Color("#3c96ff"), "gale": Color("#78e6a0"),
	"stone": Color("#be965a"), "radiant": Color("#fff096"), "umbral": Color("#aa6eff"), "none": Color.WHITE,
}

static var _theme: Theme


static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 22
	var normal := _box(Color("#323855"), 10)
	var hover := _box(Color("#3e4568"), 10)
	var pressed := _box(Color("#4b5380"), 10)
	var disabled := _box(Color("#262a3c"), 10)
	for s in [["normal", normal], ["hover", hover], ["pressed", pressed], ["disabled", disabled], ["focus", _box(Color(0, 0, 0, 0), 10)]]:
		t.set_stylebox(s[0], "Button", s[1])
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", Color("#6b7088"))
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("panel", "PanelContainer", _box(PANEL, 12))
	_theme = t
	return t


static func _box(c: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


static func setup_root(root: Control) -> void:
	root.theme = theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)


static func button(text: String, cb: Callable, min_w: int = 0, min_h: int = 60) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.pressed.connect(cb)
	return b


static func label(text: String, size: int = 22, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func margin(child: Control, px: int = 16) -> MarginContainer:
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, px)
	m.add_child(child)
	return m


static func sprite_tex(id: String) -> Texture2D:
	var path := "res://assets/sprites/%s.png" % id
	if ResourceLoader.exists(path):
		return load(path)
	return null


static func stars(n: int) -> String:
	return "★".repeat(n)


static func rarity_name(n: int) -> String:
	return {5: "Legendary", 4: "Epic", 3: "Rare"}.get(n, "")


## A tappable card for a Lantern (roster / kindle results).
static func unit_card(id: String, subtitle: String, cb: Callable = Callable(), highlight: bool = false, dim: bool = false) -> Button:
	var d := DataDB.unit_def(id)
	var r := int(d.get("rarity", 3))
	var b := Button.new()
	b.custom_minimum_size = Vector2(150, 210)
	b.clip_contents = true
	var sb := _box(Color("#2c3250") if not highlight else Color("#45507e"), 10)
	sb.border_color = RARITY_COLORS.get(r, Color.WHITE)
	sb.set_border_width_all(3 if not highlight else 5)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	b.add_theme_stylebox_override("pressed", sb)
	if cb.is_valid():
		b.pressed.connect(cb)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_child(v)
	var tr := TextureRect.new()
	tr.texture = sprite_tex(id)
	tr.custom_minimum_size = Vector2(64, 80)
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if dim:
		tr.modulate = Color(0, 0, 0, 0.7)
	v.add_child(tr)
	var cls := String(d.get("class", ""))
	var cls_l := label(Classes.badge(cls) if cls != "" else "", 13, Classes.color(cls))
	for l in [label(d.get("name", id), 16), cls_l, label(stars(r), 16, RARITY_COLORS.get(r, TEXT)), label(subtitle, 14, MUTED)]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	return b


static func skill_text(skill_id: String, caster_element: String = "") -> String:
	var s := DataDB.skill(skill_id).duplicate()
	if String(s.get("element", "")) == "caster":
		s.element = caster_element if caster_element != "" else "own-element"
	var r: Array = s.get("range", [1, 1])
	var parts := ["%s (%d AP, range %d-%d)" % [s.get("name", skill_id), int(s.get("ap", 0)), int(r[0]), int(r[1])]]
	var fx := []
	for e in s.get("effects", []):
		match String(e.type):
			"damage":
				fx.append("%d-%d %s dmg" % [int(e.min), int(e.max), s.get("element", "")])
			"heal":
				fx.append("heal %d-%d" % [int(e.min), int(e.max)])
			"shield":
				fx.append("shield %d" % int(e.value))
			"status":
				fx.append("%s %d turn(s)" % [e.status, int(e.get("duration", 1))])
			"push":
				fx.append("push %d" % int(e.distance))
			"pull":
				fx.append("pull %d" % int(e.distance))
			"teleport_behind":
				fx.append("teleport behind target")
	if int(s.get("cooldown", 0)) > 0:
		fx.append("cooldown %d" % int(s.cooldown))
	if s.has("area"):
		fx.append("area: %s" % s.area.get("shape", ""))
	if not s.get("los", false):
		fx.append("no LoS needed")
	return parts[0] + " — " + ", ".join(fx)
