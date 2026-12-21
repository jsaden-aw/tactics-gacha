class_name Rules
extends RefCounted
## Pure combat formulas (damage multipliers). Numbers come from data/config.json.


static func element_mult(skill_element: String, target_element: String) -> float:
	var cfg := DataDB.combat_cfg()
	var wheel: Dictionary = DataDB.config().get("elements", {})
	if wheel.get(skill_element, []).has(target_element):
		return float(cfg.get("element_advantage", 1.25))
	if wheel.get(target_element, []).has(skill_element):
		return float(cfg.get("element_disadvantage", 0.75))
	return 1.0


static func height_mult(attacker_height: int, target_height: int) -> float:
	var cfg := DataDB.combat_cfg()
	var step := float(cfg.get("height_step_bonus", 0.1))
	var cap := float(cfg.get("height_bonus_cap", 0.3))
	return 1.0 + clampf(step * (attacker_height - target_height), -cap, cap)


## "front" / "side" / "back" relative to the target's facing.
static func flank_side(attacker_pos: Vector2i, target_pos: Vector2i, target_facing: Vector2i) -> String:
	var d := attacker_pos - target_pos
	if d == Vector2i.ZERO:
		return "front"
	var dot := d.x * target_facing.x + d.y * target_facing.y
	if dot > 0:
		return "front"
	if dot < 0:
		return "back"
	return "side"


static func flank_mult(side: String) -> float:
	var cfg := DataDB.combat_cfg()
	match side:
		"side":
			return float(cfg.get("flank_side", 1.1))
		"back":
			return float(cfg.get("flank_back", 1.25))
	return 1.0


static func crit_chance(attacker: BattleUnit) -> float:
	return float(DataDB.combat_cfg().get("base_crit_chance", 0.05)) + attacker.crit / 100.0


## Damage before random roll / crit: returns the multiplier applied to a base roll.
static func damage_multiplier(attacker: BattleUnit, attacker_pos: Vector2i, attacker_height: int,
		target: BattleUnit, target_height: int, element: String) -> Dictionary:
	var m := 1.0 + attacker.power / 100.0
	m *= 100.0 / (100.0 + maxf(0.0, target.defense))
	var em := element_mult(element, target.element)
	var hm := height_mult(attacker_height, target_height)
	var side := flank_side(attacker_pos, target.pos, target.facing)
	var fm := flank_mult(side)
	if side == "back":
		fm += attacker.back_bonus
	m *= em * hm * fm * (1.0 + attacker.dmg_bonus)
	m *= 1.0 - target.resist_for(element)
	if attacker.has_status("weaken"):
		m *= float(DataDB.combat_cfg().get("weaken_multiplier", 0.75))
	return {"mult": maxf(0.0, m), "element": em, "height": hm, "flank": side}


static func heal_multiplier(caster: BattleUnit) -> float:
	return (1.0 + caster.power / 100.0) * (1.0 + caster.heal_bonus)


## A skill's element; "caster" (class skills) means the caster's own element.
static func skill_element(u: BattleUnit, s: Dictionary) -> String:
	var e := String(s.get("element", "none"))
	return u.element if e == "caster" and u != null else e
