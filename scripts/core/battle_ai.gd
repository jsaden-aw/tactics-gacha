class_name BattleAI
extends RefCounted
## Greedy AI: for every reachable tile x every skill x every sensible target, score the expected
## outcome, take the best. Call choose_action repeatedly until it returns {"type": "end"}.

const KILL_BONUS := 30.0
const ALLY_HIT_PENALTY := 1.5
const MOVE_COST := 0.15
const HEIGHT_PREF := 0.4
const TAUNT_WEIGHT := 2.0
const RISK_WEIGHT := 0.7        # how much a fragile unit dislikes standing where enemies can hit it
const DEATH_RISK := 25.0        # extra penalty when the enemies in reach could kill it


## Rough damage the enemies could deal to u if it stood on p next enemy turn.
static func _threat(b: Battle, u: BattleUnit, p: Vector2i) -> float:
	var total := 0.0
	for e in b.alive_units(1 - u.team):
		var rng_max := 1
		for sk in e.skills:
			var s := DataDB.skill(sk)
			if s.get("effects", []).any(func(x): return x.type == "damage"):
				rng_max = maxi(rng_max, int(s.get("range", [1, 1])[1]))
		if BattleGrid.manhattan(e.pos, p) <= e.base_mp + rng_max:
			total += 14.0 * (1.0 + e.power / 100.0) * (100.0 / (100.0 + maxf(0.0, u.defense))) * (1.0 + e.dmg_bonus)
	return total


## 1 = squishy (avoids danger, stays behind the tank), lower = sturdy front-liners.
static func _fragility(u: BattleUnit) -> float:
	if u.is_boss:
		return 0.2
	if u.cls == "vanguard" or u.lock >= 30:
		return 0.3
	if u.team == BattleUnit.Team.ENEMY:
		return 0.5
	return 1.0


static func _risk(b: Battle, u: BattleUnit, p: Vector2i) -> float:
	var t := _threat(b, u, p)
	var f := _fragility(u)
	return f * (t * RISK_WEIGHT + (DEATH_RISK if t >= u.hp + u.status_value("shield") else 0.0))


## Distance from the team's nearest-to-the-enemy tank to the enemies (-1 if no other tank).
static func _tank_front(b: Battle, u: BattleUnit, enemies: Array[BattleUnit]) -> int:
	var best := -1
	for a in b.alive_units(u.team):
		if a == u or not (a.cls == "vanguard" or a.lock >= 30) or a.is_boss:
			continue
		var d := 9999
		for e in enemies:
			d = mini(d, BattleGrid.manhattan(a.pos, e.pos))
		if best < 0 or d < best:
			best = d
	return best


static func choose_action(b: Battle, u: BattleUnit) -> Dictionary:
	if b.finished or not u.is_alive():
		return {"type": "end"}
	var reach := b.reachable(u)
	var best_score := 0.5
	var best: Dictionary = {}
	var taunters := _taunters(b, u)
	var risk_at := {}
	var risk_here := _risk(b, u, u.pos)
	for dest in reach:
		var move_cost: int = reach[dest].cost
		for skill_id in u.skills:
			var s := DataDB.skill(skill_id)
			if u.ap < int(s.get("ap", 0)) or u.cooldown_left(skill_id) > 0:
				continue
			for t in _candidate_targets(b, u, s, dest):
				if b.can_cast(u, skill_id, t, dest) != "":
					continue
				var sc := _score_cast(b, u, skill_id, s, t, dest, taunters)
				if sc <= 0.0:
					continue
				sc -= MOVE_COST * move_cost
				sc += HEIGHT_PREF * b.height_at(dest) * 0.25
				sc += 3.0 * b.terrain(dest, "ai")
				if not risk_at.has(dest):
					risk_at[dest] = _risk(b, u, dest)
				sc -= maxf(0.0, float(risk_at[dest]) - risk_here)   # only the extra danger of moving there
				if sc > best_score:
					best_score = sc
					best = {"dest": dest, "skill": skill_id, "target": t}
	if not best.is_empty():
		if best.dest != u.pos:
			return {"type": "move", "dest": best.dest}
		return {"type": "cast", "skill": best.skill, "target": best.target}
	return _approach(b, u, reach)


static func _taunters(b: Battle, u: BattleUnit) -> Array:
	var out := []
	for o in b.alive_units():
		if o.team != u.team and o.has_status("taunt"):
			out.append(o.uid)
	return out


static func _candidate_targets(b: Battle, u: BattleUnit, s: Dictionary, origin: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var tgt := String(s.get("target", "enemy"))
	if tgt == "self":
		out.append(origin)
		return out
	var area: Dictionary = s.get("area", {})
	var radius := int(area.get("radius", 0)) if String(area.get("shape", "single")) in ["circle", "cross"] else 0
	var seen := {}
	for o in b.alive_units():
		var p: Vector2i = origin if o == u else o.pos
		if tgt == "tile" and radius > 0:
			for y in range(p.y - radius, p.y + radius + 1):
				for x in range(p.x - radius, p.x + radius + 1):
					var q := Vector2i(x, y)
					if BattleGrid.manhattan(q, p) <= radius and not seen.has(q):
						seen[q] = true
						out.append(q)
		elif not seen.has(p):
			seen[p] = true
			out.append(p)
	return out


static func _score_cast(b: Battle, u: BattleUnit, skill_id: String, s: Dictionary, t: Vector2i, origin: Vector2i, taunters: Array) -> float:
	var score := 0.0
	var healer := u.ai_profile == "healer"
	for r in b.preview(u, skill_id, t, origin):
		var v := b.unit_by_uid(r.uid)
		var avg: float = (r.min + r.max) * 0.5
		var enemy := v.team != u.team
		match String(r.kind):
			"damage":
				if enemy:
					var val := minf(avg, v.hp + v.status_value("shield"))
					if avg >= v.hp + v.status_value("shield"):
						val += KILL_BONUS
					if not taunters.is_empty():
						val *= TAUNT_WEIGHT if taunters.has(v.uid) else 0.5
					score += val
				else:
					score -= avg * ALLY_HIT_PENALTY + (KILL_BONUS * 2.0 if avg >= v.hp else 0.0)
			"heal":
				var missing := v.max_hp - v.hp
				var w := 1.4 if healer else 1.0
				if enemy:
					score -= minf(avg, missing)
				elif missing > v.max_hp * 0.15:
					score += minf(avg, missing) * w
			"shield":
				if not enemy and v.status_value("shield") == 0:
					var danger := 1.0 if v.hp < v.max_hp * 0.8 else 0.5
					score += avg * 0.5 * danger
			"status":
				score += _status_value(b, u, v, String(r.get("status", "")), enemy)
			"push", "pull":
				if enemy:
					score += 2.0
	return score


static func _status_value(b: Battle, u: BattleUnit, v: BattleUnit, status: String, enemy: bool) -> float:
	match status:
		"burn":
			return 7.0 if enemy else -7.0
		"root", "slow":
			return 6.0 if enemy else -6.0
		"weaken":
			return 8.0 if enemy else -8.0
		"haste":
			return 8.0 if not enemy else -8.0
		"taunt":
			if v == u:
				for o in b.alive_units():
					if o.team != u.team and BattleGrid.manhattan(o.pos, u.pos) <= 4:
						return 10.0
			return 0.0
	return 0.0


## Nothing to cast: walk toward a good distance from the nearest enemy, preferring high ground.
static func _approach(b: Battle, u: BattleUnit, reach: Dictionary) -> Dictionary:
	if u.mp <= 0:
		return {"type": "end"}
	var enemies := b.alive_units(1 - u.team)
	if enemies.is_empty():
		return {"type": "end"}
	var want := 1
	for sk in u.skills:
		var s := DataDB.skill(sk)
		if s.get("effects", []).any(func(e): return e.type == "damage"):
			want = maxi(want, int(s.get("range", [1, 1])[1]) - 1)
	var tank_d := _tank_front(b, u, enemies) if _fragility(u) >= 1.0 else -1
	var best_tile := u.pos
	var best_val := _approach_value(b, u, u.pos, enemies, want) + 0.6 * b.terrain(u.pos, "ai") + _caution(b, u, u.pos, enemies, tank_d)
	for p in reach:
		var val := _approach_value(b, u, p, enemies, want) - 0.01 * int(reach[p].cost) + 0.6 * b.terrain(p, "ai") + _caution(b, u, p, enemies, tank_d)
		if val > best_val + 0.001:
			best_val = val
			best_tile = p
	if best_tile == u.pos:
		return {"type": "end"}
	return {"type": "move", "dest": best_tile}


## Fragile units don't walk ahead of their tank and keep out of enemy reach while closing in.
static func _caution(b: Battle, u: BattleUnit, p: Vector2i, enemies: Array[BattleUnit], tank_d: int) -> float:
	var c := -0.03 * _risk(b, u, p)
	if tank_d >= 0:
		var nearest := 9999
		for e in enemies:
			nearest = mini(nearest, BattleGrid.manhattan(p, e.pos))
		c -= 1.5 * maxi(0, tank_d - nearest)
	return c


static func _approach_value(b: Battle, u: BattleUnit, p: Vector2i, enemies: Array[BattleUnit], want: int) -> float:
	var nearest := 9999
	for e in enemies:
		nearest = mini(nearest, BattleGrid.manhattan(p, e.pos))
	return -absf(nearest - want) + 0.2 * b.height_at(p)


## Plays a whole battle with AI on both sides. Used by tests and tools/simulate.gd.
static func auto_battle(b: Battle, max_rounds: int = 40) -> Dictionary:
	b.start()
	var actions := 0
	while not b.finished and b.round_num <= max_rounds:
		var u := b.current_unit()
		for _i in 16:
			if b.finished:
				break
			var a := choose_action(b, u)
			if a.type == "end":
				break
			var ev := b.apply_action(u, a)
			actions += 1
			if not ev.is_empty() and ev[0].type == "error":
				break
		if not b.finished:
			b.end_turn()
	return {
		"winner": b.winner_team,
		"rounds": b.round_num,
		"actions": actions,
		"player_alive": b.alive_units(BattleUnit.Team.PLAYER).size(),
		"enemy_alive": b.alive_units(BattleUnit.Team.ENEMY).size(),
	}
