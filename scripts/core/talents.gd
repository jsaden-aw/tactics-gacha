class_name Talents
extends RefCounted
## Talent trees (data/talents.json). A Lantern's talents are stored as {talent_id: rank}.


static func cfg() -> Dictionary:
	return DataDB.load_json("talents.json")


static func tree(cls: String) -> Dictionary:
	return cfg().get("trees", {}).get(cls, {"branches": [], "talents": []})


static func find(cls: String, talent_id: String) -> Dictionary:
	for t in tree(cls).talents:
		if t.id == talent_id:
			return t
	return {}


## 1 point every points_every_levels levels, plus points_per_echo for each duplicate (echo rank).
static func points_total(level: int, echo: int = 0) -> int:
	return level / maxi(1, int(cfg().get("points_every_levels", 2))) + echo * int(cfg().get("points_per_echo", 1))


static func points_spent(talents: Dictionary) -> int:
	var n := 0
	for k in talents:
		n += int(talents[k])
	return n


static func tier_requirement(tier: int) -> int:
	var req: Array = cfg().get("tier_requirements", [0, 3, 6])
	return int(req[clampi(tier - 1, 0, req.size() - 1)])


## "" if the next rank can be learned, else the reason.
static func can_learn(cls: String, level: int, talents: Dictionary, talent_id: String, echo: int = 0) -> String:
	var t := find(cls, talent_id)
	if t.is_empty():
		return "unknown talent"
	if int(talents.get(talent_id, 0)) >= int(t.get("max", 1)):
		return "already at max rank"
	if points_spent(talents) >= points_total(level, echo):
		return "no talent points left (1 every %d levels, +1 per echo)" % int(cfg().get("points_every_levels", 2))
	var need := tier_requirement(int(t.get("tier", 1)))
	if points_spent(talents) < need:
		return "spend %d points in this tree first" % need
	return ""


## Sum of all effects: {key: total}
static func effects(cls: String, talents: Dictionary) -> Dictionary:
	var out := {}
	for tid in talents:
		var t := find(cls, tid)
		if t.is_empty():
			continue
		var rank := int(talents[tid])
		for k in t.get("per_rank", {}):
			out[k] = out.get(k, 0) + int(t.per_rank[k]) * rank
	return out


static func reset_cost(talents: Dictionary) -> int:
	var rc: Dictionary = cfg().get("reset_cost", {"base": 100, "per_point": 25})
	return int(rc.base) + int(rc.per_point) * points_spent(talents)


static func describe_effects(e: Dictionary) -> String:
	var names := {"hp_pct": "+%d%% HP", "power": "+%d power", "defense": "+%d defense", "mp": "+%d MP", "ap": "+%d AP",
		"crit": "+%d%% crit", "initiative": "+%d initiative", "jump": "+%d jump", "dmg_pct": "+%d%% damage",
		"heal_pct": "+%d%% healing", "range": "+%d range", "start_shield": "%d shield at start", "regen": "%d regen/turn",
		"status_dur": "+%d status turns", "back_pct": "+%d%% back damage", "lifesteal_pct": "%d%% lifesteal"}
	var parts := []
	for k in e:
		parts.append(String(names.get(k, k + " %d")) % int(e[k]))
	return ", ".join(parts)
