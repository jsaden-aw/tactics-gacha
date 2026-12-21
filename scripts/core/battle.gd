class_name Battle
extends RefCounted
## Battle state and rules. No nodes / rendering: the view and the simulator both drive this.
## Every mutating call returns an Array of event Dictionaries the view can animate.

## Statuses whose duration ticks down at the END of the affected unit's turn
## (they modify what that unit does during its turn). Everything else ticks at turn start.
const END_TICK_STATUSES := ["weaken"]

var grid: BattleGrid
var units: Array[BattleUnit] = []
var rng := RandomNumberGenerator.new()
var round_num := 1
var turn_queue: Array[BattleUnit] = []
var turn_index := -1
var finished := false
var winner_team := -1
var stage_id := ""
var cfg: Dictionary
var _next_uid := 1
## Per-unit fight statistics: uid -> {damage, taken, heal, healed, shield, kills, casts, crits, hits,
## max_hit, skills: {skill_id: {casts, hits, damage, crits, max_hit, heal, shield, kills, statuses}}}
var stats: Dictionary = {}
var _actor: BattleUnit = null
var _skill := ""


func _init(p_grid: BattleGrid = null, p_seed: int = 0) -> void:
	grid = p_grid
	cfg = DataDB.combat_cfg()
	if p_seed != 0:
		rng.seed = p_seed
	else:
		rng.randomize()


## party: Array of {id, level, echo}
static func from_stage(p_stage_id: String, party: Array, p_seed: int = 0) -> Battle:
	var st: Dictionary = DataDB.stages()[p_stage_id]
	var b := Battle.new(BattleGrid.from_rows(st["map"]), p_seed)
	b.stage_id = p_stage_id
	var spawns: Array = st["player_spawns"]
	for i in mini(party.size(), spawns.size()):
		var m: Dictionary = party[i]
		var u := BattleUnit.from_def(m["id"], int(m.get("level", 1)), int(m.get("echo", 0)), BattleUnit.Team.PLAYER, m.get("talents", {}), m.get("gear", {}))
		u.facing = Vector2i(0, -1)
		b.add_unit(u, Vector2i(int(spawns[i][0]), int(spawns[i][1])))
	for e in st["enemies"]:
		var u := BattleUnit.from_def(e["id"], int(e.get("level", 1)), 0, BattleUnit.Team.ENEMY)
		u.facing = Vector2i(0, 1)
		b.add_unit(u, Vector2i(int(e["pos"][0]), int(e["pos"][1])))
	b._scatter_terrain(spawns + st["enemies"].map(func(e): return e["pos"]))
	return b


func _scatter_terrain(spawns: Array) -> void:
	var ex := []
	for s in spawns:
		ex.append(Vector2i(int(s[0]), int(s[1])))
	var r := RandomNumberGenerator.new()   # own rng so combat rolls stay the same per seed
	r.seed = rng.seed ^ 0x5eed
	grid.features = Terrain.scatter(grid, ex, r)


func terrain(p: Vector2i, key: String) -> float:
	return Terrain.val(grid.feature_at(p), key)


## Damage multiplier from special tiles: attacker's tile (dmg_pct) x victim's tile (taken_pct).
func terrain_damage_mult(att_pos: Vector2i, victim_pos: Vector2i) -> float:
	return maxf(0.0, (1.0 + terrain(att_pos, "dmg_pct") / 100.0) * (1.0 + terrain(victim_pos, "taken_pct") / 100.0))


## Labyrinth fight on a generated arena. party: [{id, level, echo, hp?}] (hp <= 0 = stays out).
## enemies: [{id, level}]
static func from_encounter(arena: Dictionary, party: Array, enemies: Array, p_seed: int = 0) -> Battle:
	var b := Battle.new(BattleGrid.from_rows(arena["rows"]), p_seed)
	var ps: Array = arena["player_spawns"]
	var es: Array = arena["enemy_spawns"]
	var i := 0
	for m in party:
		if m.has("hp") and int(m.hp) <= 0:
			continue
		if i >= ps.size():
			break
		var u := BattleUnit.from_def(m["id"], int(m.get("level", 1)), int(m.get("echo", 0)), BattleUnit.Team.PLAYER, m.get("talents", {}), m.get("gear", {}))
		if m.has("hp"):
			u.hp = clampi(int(m.hp), 1, u.max_hp)
		u.facing = Vector2i(0, -1)
		b.add_unit(u, Vector2i(int(ps[i][0]), int(ps[i][1])))
		i += 1
	for j in mini(enemies.size(), es.size()):
		var e: Dictionary = enemies[j]
		var u := BattleUnit.from_def(e["id"], int(e.get("level", 1)), 0, BattleUnit.Team.ENEMY)
		u.facing = Vector2i(0, 1)
		b.add_unit(u, Vector2i(int(es[j][0]), int(es[j][1])))
	b._scatter_terrain(ps + es)
	return b


func add_unit(u: BattleUnit, p: Vector2i) -> BattleUnit:
	u.uid = _next_uid
	_next_uid += 1
	u.pos = p
	units.append(u)
	return u


func unit_by_uid(uid: int) -> BattleUnit:
	for u in units:
		if u.uid == uid:
			return u
	return null


func unit_at(p: Vector2i) -> BattleUnit:
	for u in units:
		if u.is_alive() and u.pos == p:
			return u
	return null


## Occupancy as if `mover` stood at `origin` instead of its real tile.
func _unit_at_h(p: Vector2i, mover: BattleUnit, origin: Vector2i) -> BattleUnit:
	if p == origin:
		return mover
	if p == mover.pos:
		return null
	return unit_at(p)


func alive_units(team: int = -1) -> Array[BattleUnit]:
	var out: Array[BattleUnit] = []
	for u in units:
		if u.is_alive() and (team == -1 or u.team == team):
			out.append(u)
	return out


func height_at(p: Vector2i) -> int:
	return grid.height_at(p)


# ---------------------------------------------------------------- turns

func start() -> Array:
	turn_queue = units.duplicate()
	turn_queue.sort_custom(func(a: BattleUnit, b: BattleUnit) -> bool:
		if a.initiative != b.initiative:
			return a.initiative > b.initiative
		return a.uid < b.uid)
	turn_index = -1
	round_num = 1
	for u in units:
		_stat(u.uid)
		if u.start_shield > 0:
			u.add_status("shield", u.start_shield, 2, u.uid, "start_shield")
	return _advance()


# ---------------------------------------------------------------- stats

func _stat(uid: int) -> Dictionary:
	if not stats.has(uid):
		stats[uid] = {"damage": 0, "taken": 0, "heal": 0, "healed": 0, "shield": 0, "kills": 0, "casts": 0,
			"crits": 0, "hits": 0, "max_hit": 0, "skills": {}}
	return stats[uid]


func _skill_stat(uid: int, skill_id: String) -> Dictionary:
	var sk: Dictionary = _stat(uid).skills
	if not sk.has(skill_id):
		sk[skill_id] = {"casts": 0, "hits": 0, "damage": 0, "crits": 0, "max_hit": 0, "heal": 0, "shield": 0,
			"kills": 0, "statuses": 0}
	return sk[skill_id]


func _record(by: BattleUnit, skill_id: String, key: String, amount: int) -> void:
	if by == null:
		return
	_stat(by.uid)[key] = int(_stat(by.uid)[key]) + amount
	if skill_id != "":
		var ss := _skill_stat(by.uid, skill_id)
		ss[key] = int(ss[key]) + amount


func current_unit() -> BattleUnit:
	if turn_index < 0 or turn_index >= turn_queue.size():
		return null
	return turn_queue[turn_index]


func end_turn() -> Array:
	var ev: Array = []
	var u := current_unit()
	if u != null:
		_tick_statuses(u, true)
		ev.append({"type": "turn_end", "uid": u.uid})
	if finished:
		return ev
	ev.append_array(_advance())
	return ev


func _advance() -> Array:
	var ev: Array = []
	for _i in turn_queue.size() * 2 + 1:
		turn_index += 1
		if turn_index >= turn_queue.size():
			turn_index = 0
			round_num += 1
			ev.append({"type": "round", "round": round_num})
		var u := turn_queue[turn_index]
		if not u.is_alive():
			continue
		ev.append_array(_begin_turn(u))
		_check_end(ev)
		if finished or u.is_alive():
			return ev
		# died to burn at turn start -> next unit
	return ev


func _begin_turn(u: BattleUnit) -> Array:
	var ev: Array = [{"type": "turn_start", "uid": u.uid, "round": round_num}]
	for k in u.cooldowns.keys():
		u.cooldowns[k] = int(u.cooldowns[k]) - 1
		if u.cooldowns[k] <= 0:
			u.cooldowns.erase(k)
	u.dodged_from = []
	u.ap = u.base_ap + u.status_value("haste")
	u.mp = maxi(0, u.base_mp - u.status_value("slow") + int(terrain(u.pos, "mp")))
	if u.has_status("root"):
		u.mp = 0
	var burn := u.status_value("burn")
	if burn > 0:
		var src: BattleUnit = null
		var src_skill := "burn"
		for st in u.statuses:
			if st.id == "burn":
				src = unit_by_uid(int(st.get("src", 0)))
				src_skill = String(st.get("skill", "burn"))
		_actor = src
		_skill = src_skill
		_deal_damage(u, burn, false, ev, "burn")
		_actor = null
		_skill = ""
	var tile_hp := terrain(u.pos, "hp_pct")
	if tile_hp < 0.0 and u.is_alive():
		_deal_damage(u, maxi(1, int(round(u.max_hp * -tile_hp / 100.0))), false, ev, "terrain")
	elif tile_hp > 0.0 and u.is_alive():
		var th := u.heal(maxi(1, int(round(u.max_hp * tile_hp / 100.0))))
		if th > 0:
			ev.append({"type": "heal", "uid": u.uid, "amount": th})
	if u.regen > 0 and u.is_alive():
		var g := u.heal(u.regen)
		if g > 0:
			ev.append({"type": "heal", "uid": u.uid, "amount": g})
			_record(u, "regen", "heal", g)
			_stat(u.uid).healed = int(_stat(u.uid).healed) + g
	_tick_statuses(u, false)
	return ev


func _tick_statuses(u: BattleUnit, at_end: bool) -> void:
	for s in u.statuses:
		if END_TICK_STATUSES.has(s.id) == at_end:
			s.duration = int(s.duration) - 1
	u.statuses = u.statuses.filter(func(s): return int(s.duration) > 0)


func _check_end(ev: Array) -> void:
	if finished:
		return
	var p := alive_units(BattleUnit.Team.PLAYER).size()
	var e := alive_units(BattleUnit.Team.ENEMY).size()
	if p == 0 or e == 0:
		finished = true
		winner_team = BattleUnit.Team.ENEMY if p == 0 else BattleUnit.Team.PLAYER
		ev.append({"type": "battle_end", "winner": winner_team})


# ---------------------------------------------------------------- movement

func _adjacent_enemy(p: Vector2i, u: BattleUnit) -> bool:
	for d in BattleGrid.DIRS:
		var o := unit_at(p + d)
		if o != null and o.team != u.team:
			return true
	return false


## Chance (0..1) to slip away when leaving tile p, or -1 if no enemy is adjacent (no roll).
func dodge_chance(u: BattleUnit, p: Vector2i = Vector2i(-999, -999)) -> float:
	if p.x == -999:
		p = u.pos
	if u.dodged_from.has(p):
		return -1.0
	var lock_sum := 0
	var any := false
	for d in BattleGrid.DIRS:
		var o := unit_at(p + d)
		if o != null and o.team != u.team and o.is_alive():
			any = true
			lock_sum += o.lock
	if not any:
		return -1.0
	var dc: Dictionary = cfg.get("dodge", {})
	return clampf(float(dc.get("base", 0.5)) + (u.dodge - lock_sum) / 100.0, float(dc.get("min", 0.1)), float(dc.get("max", 0.95)))


## Tiles the unit can reach this turn: {Vector2i: {"cost": int, "prev": Vector2i}}.
## Includes the unit's own tile at cost 0.
func reachable(u: BattleUnit) -> Dictionary:
	var lock := int(cfg.get("lock_extra_mp", 1))
	var res := {u.pos: {"cost": 0, "prev": u.pos}}
	var frontier: Array[Vector2i] = [u.pos]
	while not frontier.is_empty():
		var bi := 0
		for i in frontier.size():
			if res[frontier[i]].cost < res[frontier[bi]].cost:
				bi = i
		var cur: Vector2i = frontier.pop_at(bi)
		var c: int = res[cur].cost
		var step := 1 + (lock if _adjacent_enemy(cur, u) else 0)
		var hc := grid.height_at(cur)
		for d in BattleGrid.DIRS:
			var n := cur + d
			var hn := grid.height_at(n)
			if hn == BattleGrid.VOID or absi(hn - hc) > u.jump:
				continue
			var occ := unit_at(n)
			if occ != null and occ != u:
				continue
			var nc := c + step
			if nc > u.mp:
				continue
			if not res.has(n) or res[n].cost > nc:
				res[n] = {"cost": nc, "prev": cur}
				frontier.append(n)
	return res


static func path_from(reach: Dictionary, dest: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if not reach.has(dest):
		return path
	var cur := dest
	while true:
		path.push_front(cur)
		var prev: Vector2i = reach[cur].prev
		if prev == cur:
			break
		cur = prev
	return path


func move_unit(u: BattleUnit, dest: Vector2i) -> Array:
	if finished or dest == u.pos:
		return []
	var reach := reachable(u)
	if not reach.has(dest):
		return [{"type": "error", "msg": "unreachable"}]
	var path := path_from(reach, dest)
	var ev: Array = []
	var stop := path.size() - 1
	var tackled := false
	for i in path.size() - 1:   # dodge roll each time you leave a tile next to an enemy
		var ch := dodge_chance(u, path[i])
		if ch < 0.0:
			continue
		if rng.randf() < ch:
			u.dodged_from.append(path[i])
			ev.append({"type": "dodge", "uid": u.uid, "ok": true, "chance": ch})
		else:
			stop = i
			tackled = true
			ev.append({"type": "dodge", "uid": u.uid, "ok": false, "chance": ch})
			break
	var walked := path.slice(0, stop + 1)
	var end: Vector2i = walked[-1]
	u.mp -= int(reach[end].cost)
	if walked.size() >= 2:
		u.facing = walked[-1] - walked[-2]
	u.pos = end
	if tackled:
		u.mp = 0
		u.ap = maxi(0, u.ap - int(cfg.get("dodge", {}).get("ap_loss", 1)))
	# order: successful dodges, the walk, then a failed roll ("Tackled!") where you stopped
	var out: Array = ev.filter(func(x): return x.ok)
	if walked.size() >= 2:
		out.append({"type": "move", "uid": u.uid, "path": walked})
	out.append_array(ev.filter(func(x): return not x.ok))
	return out


# ---------------------------------------------------------------- line of sight

## 3D line of sight: from caster eye to target body, blocked by higher ground and by units.
func has_los(from: Vector2i, to: Vector2i, ignore_uids: Array = [], mover: BattleUnit = null) -> bool:
	if from == to:
		return true
	var eye := float(cfg.get("eye_height", 1.5))
	var aim := float(cfg.get("target_height", 1.0))
	var body := float(cfg.get("unit_height", 1.4))
	var h0 := grid.height_at(from) + eye
	var h1 := grid.height_at(to) + aim
	var a := Vector2(from) + Vector2(0.5, 0.5)
	var b := Vector2(to) + Vector2(0.5, 0.5)
	var steps := int(ceil(a.distance_to(b) * 8.0))
	for i in range(1, steps):
		var t := float(i) / steps
		var p := a.lerp(b, t)
		var tile := Vector2i(floori(p.x), floori(p.y))
		if tile == from or tile == to:
			continue
		var th := grid.height_at(tile)
		if th == BattleGrid.VOID:
			continue
		var ly := lerpf(h0, h1, t)
		if th > ly:
			return false
		var occ: BattleUnit = _unit_at_h(tile, mover, from) if mover != null else unit_at(tile)
		if occ != null and not ignore_uids.has(occ.uid) and th + body > ly:
			return false
	return true


# ---------------------------------------------------------------- skills

func skill_range(u: BattleUnit, s: Dictionary, origin: Vector2i, target: Vector2i) -> Vector2i:
	var r: Array = s.get("range", [1, 1])
	var mn := int(r[0])
	var mx := int(r[1])
	if mx >= 2 and grid.height_at(origin) - grid.height_at(target) >= int(cfg.get("height_range_bonus_min_diff", 2)):
		mx += 1
	if mx >= 2:
		mx += u.range_bonus + int(terrain(origin, "range"))
	return Vector2i(mn, mx)


## Range/line/LoS only (what to paint as the skill's range).
func in_skill_range(u: BattleUnit, skill_id: String, target: Vector2i, origin: Vector2i = Vector2i(-999, -999)) -> bool:
	if origin.x == -999:
		origin = u.pos
	var s := DataDB.skill(skill_id)
	if not grid.is_tile(target):
		return false
	var r := skill_range(u, s, origin, target)
	var dist := BattleGrid.manhattan(origin, target)
	if dist < r.x or dist > r.y:
		return false
	if s.get("line", false) and origin.x != target.x and origin.y != target.y:
		return false
	if s.get("los", false) and not has_los(origin, target, [u.uid], u):
		return false
	return true


func range_tiles(u: BattleUnit, skill_id: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for p in grid.all_tiles():
		if in_skill_range(u, skill_id, p):
			out.append(p)
	return out


## "" when castable, otherwise a short reason. `origin` lets the AI test hypothetical positions.
func can_cast(u: BattleUnit, skill_id: String, target: Vector2i, origin: Vector2i = Vector2i(-999, -999)) -> String:
	if origin.x == -999:
		origin = u.pos
	if finished:
		return "battle over"
	var s := DataDB.skill(skill_id)
	if s.is_empty():
		return "unknown skill"
	if not u.skills.has(skill_id):
		return "skill not known"
	if u.ap < int(s.get("ap", 0)):
		return "not enough AP"
	if u.cooldown_left(skill_id) > 0:
		return "on cooldown"
	if not grid.is_tile(target):
		return "no tile"
	var r := skill_range(u, s, origin, target)
	var dist := BattleGrid.manhattan(origin, target)
	if dist < r.x or dist > r.y:
		return "out of range"
	if s.get("line", false) and origin.x != target.x and origin.y != target.y:
		return "must be in a straight line"
	if s.get("los", false) and not has_los(origin, target, [u.uid], u):
		return "no line of sight"
	var tu := _unit_at_h(target, u, origin)
	match String(s.get("target", "enemy")):
		"enemy":
			if tu == null or tu.team == u.team:
				return "needs an enemy"
		"ally":
			if tu == null or tu.team != u.team:
				return "needs an ally"
		"unit":
			if tu == null or tu == u:
				return "needs a unit"
		"empty":
			if tu != null:
				return "tile occupied"
		"self":
			if target != origin:
				return "self only"
	for e in s.get("effects", []):
		if e.type == "teleport_behind":
			var behind: Vector2i = tu.pos - tu.facing
			if not grid.is_tile(behind):
				return "nothing behind target"
			var occ := _unit_at_h(behind, u, origin)
			if occ != null and occ != u:
				return "behind target is blocked"
	return ""


func area_tiles(s: Dictionary, origin: Vector2i, target: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var area: Dictionary = s.get("area", {"shape": "single"})
	match String(area.get("shape", "single")):
		"circle":
			var r := int(area.get("radius", 1))
			for y in range(target.y - r, target.y + r + 1):
				for x in range(target.x - r, target.x + r + 1):
					var p := Vector2i(x, y)
					if BattleGrid.manhattan(p, target) <= r and grid.is_tile(p):
						out.append(p)
		"cross":
			var r := int(area.get("radius", 1))
			if grid.is_tile(target):
				out.append(target)
			for d in BattleGrid.DIRS:
				for i in range(1, r + 1):
					var p: Vector2i = target + d * i
					if grid.is_tile(p):
						out.append(p)
		"line":
			var dir := BattleGrid.dir_toward(origin, target)
			if dir == Vector2i.ZERO:
				dir = Vector2i(0, 1)
			for i in int(area.get("length", 3)):
				var p: Vector2i = target + dir * i
				if grid.is_tile(p):
					out.append(p)
		_:
			if grid.is_tile(target):
				out.append(target)
	return out


static func _matches(v: BattleUnit, caster: BattleUnit, who: String) -> bool:
	match who:
		"enemies":
			return v.team != caster.team
		"allies":
			return v.team == caster.team
		"self":
			return v == caster
	return true


func cast(u: BattleUnit, skill_id: String, target: Vector2i) -> Array:
	var why := can_cast(u, skill_id, target)
	if why != "":
		return [{"type": "error", "msg": why}]
	var s := DataDB.skill(skill_id)
	var ev: Array = []
	u.ap -= int(s.get("ap", 0))
	var cd := int(s.get("cooldown", 0))
	if cd > 0:
		u.cooldowns[skill_id] = cd + 1  # +1: ticks at the start of this unit's next turn
	var face := BattleGrid.dir_toward(u.pos, target)
	if face != Vector2i.ZERO:
		u.facing = face
	var area := area_tiles(s, u.pos, target)
	ev.append({"type": "cast", "uid": u.uid, "skill": skill_id, "target": target, "tiles": area})
	_actor = u
	_skill = skill_id
	_record(u, skill_id, "casts", 1)
	var affects := String(s.get("affects", "all"))
	var hit: Array[BattleUnit] = []
	for p in area:
		var v := unit_at(p)
		if v != null:
			hit.append(v)
	for e in s.get("effects", []):
		match String(e.type):
			"teleport_behind":
				var tu := unit_at(target)
				var dest: Vector2i = tu.pos - tu.facing
				var from := u.pos
				u.pos = dest
				u.facing = tu.facing
				ev.append({"type": "teleport", "uid": u.uid, "from": from, "to": dest})
			"teleport":
				var from2 := u.pos
				u.pos = target
				ev.append({"type": "teleport", "uid": u.uid, "from": from2, "to": target})
			_:
				var who := String(e.get("to", affects))
				var victims: Array[BattleUnit] = []
				if who == "self":
					victims.append(u)
				else:
					for v in hit:
						if _matches(v, u, who):
							victims.append(v)
				for v in victims:
					if v.is_alive():
						_apply_effect(u, v, s, e, ev)
	_actor = null
	_skill = ""
	_check_end(ev)
	return ev


func _apply_effect(u: BattleUnit, v: BattleUnit, s: Dictionary, e: Dictionary, ev: Array) -> void:
	var element := Rules.skill_element(u, s)
	match String(e.type):
		"damage":
			var roll := rng.randi_range(int(e.min), int(e.max))
			var m := Rules.damage_multiplier(u, u.pos, grid.height_at(u.pos), v, grid.height_at(v.pos), element)
			var dmg: float = roll * m.mult * terrain_damage_mult(u.pos, v.pos)
			var crit := rng.randf() < Rules.crit_chance(u)
			if crit:
				dmg *= float(cfg.get("crit_multiplier", 1.5))
			_deal_damage(v, maxi(1, int(round(dmg))), crit, ev, "hit", m)
		"heal":
			var amount := int(round(rng.randi_range(int(e.min), int(e.max)) * Rules.heal_multiplier(u)))
			var gained := v.heal(amount)
			ev.append({"type": "heal", "uid": v.uid, "amount": gained})
			_record(u, _skill, "heal", gained)
			_stat(v.uid).healed = int(_stat(v.uid).healed) + gained
		"shield":
			var val := int(round(int(e.value) * Rules.heal_multiplier(u)))
			v.add_status("shield", val, int(e.get("duration", 2)), u.uid, _skill)
			ev.append({"type": "status", "uid": v.uid, "status": "shield", "value": val})
			_record(u, _skill, "shield", val)
		"status":
			var dur := int(e.get("duration", 1))
			if v.team != u.team and String(e.status) in ["burn", "slow", "root", "weaken"]:
				dur += u.status_dur_bonus
			v.add_status(String(e.status), int(e.get("value", 1)), dur, u.uid, _skill)
			if _skill != "":
				_skill_stat(u.uid, _skill).statuses = int(_skill_stat(u.uid, _skill).statuses) + 1
			ev.append({"type": "status", "uid": v.uid, "status": String(e.status), "value": int(e.get("value", 1))})
		"push":
			_push(v, BattleGrid.dir_toward(u.pos, v.pos), int(e.get("distance", 1)), true, u, ev)
		"pull":
			_push(v, BattleGrid.dir_toward(v.pos, u.pos), int(e.get("distance", 1)), false, u, ev)


func _deal_damage(v: BattleUnit, amount: int, crit: bool, ev: Array, source: String, m: Dictionary = {}) -> void:
	var r := v.take_damage(amount)
	ev.append({"type": "damage", "uid": v.uid, "amount": r.hp_lost, "absorbed": r.absorbed, "crit": crit,
		"source": source, "flank": m.get("flank", ""), "element_mult": m.get("element", 1.0)})
	var dealt: int = r.hp_lost + r.absorbed
	_stat(v.uid).taken = int(_stat(v.uid).taken) + dealt
	if _actor != null:
		var a := _actor
		_record(a, _skill, "damage", dealt)
		_record(a, _skill, "hits", 1)
		if crit:
			_record(a, _skill, "crits", 1)
		var st := _stat(a.uid)
		st.max_hit = maxi(int(st.max_hit), dealt)
		if _skill != "":
			var ss := _skill_stat(a.uid, _skill)
			ss.max_hit = maxi(int(ss.max_hit), dealt)
		if not v.is_alive():
			_record(a, _skill, "kills", 1)
		if a.lifesteal > 0.0 and a.is_alive() and a != v and source == "hit":
			var g := a.heal(int(round(dealt * a.lifesteal)))
			if g > 0:
				ev.append({"type": "heal", "uid": a.uid, "amount": g})
				_record(a, "lifesteal", "heal", g)
				st.healed = int(st.healed) + g
	if not v.is_alive():
		ev.append({"type": "death", "uid": v.uid})


## Slides a unit tile by tile. Push: obstacles deal collision damage. Pull: stops before the caster.
func _push(v: BattleUnit, dir: Vector2i, distance: int, is_push: bool, caster: BattleUnit, ev: Array) -> void:
	if dir == Vector2i.ZERO or v.is_boss:
		return
	var start := v.pos
	var cur := v.pos
	var path: Array[Vector2i] = [cur]
	var blocked_left := 0
	for i in distance:
		var nxt := cur + dir
		var hn := grid.height_at(nxt)
		var blocked := hn == BattleGrid.VOID or unit_at(nxt) != null or nxt == caster.pos \
			or hn - grid.height_at(cur) > 1
		if blocked:
			blocked_left = distance - i
			break
		cur = nxt
		path.append(cur)
	if cur != start:
		v.pos = cur
		ev.append({"type": "push", "uid": v.uid, "path": path})
	if is_push and blocked_left > 0:
		_deal_damage(v, int(cfg.get("collision_damage_per_tile", 8)) * blocked_left, false, ev, "collision")
	var drop := grid.height_at(start) - grid.height_at(cur)
	if v.is_alive() and drop >= int(cfg.get("fall_damage_min_drop", 3)):
		_deal_damage(v, int(cfg.get("fall_damage_per_level", 5)) * drop, false, ev, "fall")


## Expected outcome of a cast without rolling dice: [{uid, kind, min, max, lethal}].
## `origin` allows evaluating hypothetical positions (AI).
func preview(u: BattleUnit, skill_id: String, target: Vector2i, origin: Vector2i = Vector2i(-999, -999)) -> Array:
	if origin.x == -999:
		origin = u.pos
	var s := DataDB.skill(skill_id)
	var out: Array = []
	var affects := String(s.get("affects", "all"))
	var area := area_tiles(s, origin, target)
	var element := Rules.skill_element(u, s)
	var att_pos := origin
	var behind_target: BattleUnit = null
	for e in s.get("effects", []):
		if e.type == "teleport_behind":
			behind_target = _unit_at_h(target, u, origin)
			if behind_target != null:
				att_pos = behind_target.pos - behind_target.facing
	for e in s.get("effects", []):
		var t := String(e.type)
		if t == "teleport_behind" or t == "teleport":
			continue
		var who := String(e.get("to", affects))
		var victims: Array[BattleUnit] = []
		if who == "self":
			victims.append(u)
		else:
			for p in area:
				var v := _unit_at_h(p, u, origin)
				if v != null and _matches(v, u, who):
					victims.append(v)
		for v in victims:
			match t:
				"damage":
					var saved_facing := u.facing
					var m := Rules.damage_multiplier(u, att_pos, grid.height_at(att_pos), v, grid.height_at(v.pos), element)
					u.facing = saved_facing
					var shield := v.status_value("shield")
					var tm := terrain_damage_mult(att_pos, v.pos)
					var mn := maxi(1, int(round(int(e.min) * m.mult * tm)))
					var mx := maxi(1, int(round(int(e.max) * m.mult * tm)))
					out.append({"uid": v.uid, "kind": "damage", "min": mn, "max": mx,
						"lethal": mn - shield >= v.hp, "flank": m.flank, "element_mult": m.element})
				"heal":
					var hm := Rules.heal_multiplier(u)
					out.append({"uid": v.uid, "kind": "heal", "min": int(round(int(e.min) * hm)),
						"max": int(round(int(e.max) * hm)), "lethal": false})
				"shield":
					out.append({"uid": v.uid, "kind": "shield", "min": int(e.value), "max": int(e.value), "lethal": false})
				_:
					out.append({"uid": v.uid, "kind": t, "min": 0, "max": 0, "lethal": false,
						"status": String(e.get("status", ""))})
	return out


# ---------------------------------------------------------------- actions (shared by AI, sim and view)

func apply_action(u: BattleUnit, action: Dictionary) -> Array:
	match String(action.get("type", "")):
		"move":
			return move_unit(u, action["dest"])
		"cast":
			return cast(u, action["skill"], action["target"])
	return []
