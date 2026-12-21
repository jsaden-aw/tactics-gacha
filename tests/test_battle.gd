extends TestCase
## Movement, line of sight, skills, statuses, turn order.


func _setup_skills() -> void:
	var sk := DataDB.skills()
	sk["t_hit"] = {"name": "t", "ap": 3, "range": [1, 1], "los": true, "target": "enemy", "element": "none",
		"effects": [{"type": "damage", "min": 10, "max": 10}]}
	sk["t_shot"] = {"name": "t", "ap": 3, "range": [2, 4], "los": true, "target": "enemy", "element": "none",
		"effects": [{"type": "damage", "min": 10, "max": 10}]}


func _unit(b: Battle, team: int, p: Vector2i, id: String = "tamsin_reed") -> BattleUnit:
	var u := BattleUnit.from_def(id, 1, 0, team)
	u.crit = -100  # no crits in deterministic tests
	return b.add_unit(u, p)


func _plain(u: BattleUnit) -> BattleUnit:
	u.power = 0
	u.defense = 0
	u.resist = {}
	u.element = "none"
	u.skills.append_array(["t_hit", "t_shot"])
	return u


func test_movement_costs_mp() -> void:
	var b := flat_battle()
	var u := _unit(b, 0, Vector2i(0, 0))
	u.mp = 3
	var reach := b.reachable(u)
	assert_true(reach.has(Vector2i(3, 0)))
	assert_false(reach.has(Vector2i(4, 0)), "4 tiles away with 3 MP")
	assert_true(reach.has(Vector2i(1, 2)))
	b.move_unit(u, Vector2i(2, 0))
	assert_eq(u.pos, Vector2i(2, 0))
	assert_eq(u.mp, 1)
	assert_eq(u.facing, Vector2i(1, 0), "faces direction of last step")


func test_units_block_and_dodge_rolls() -> void:
	var b := flat_battle()
	var u := _unit(b, 0, Vector2i(0, 0))
	var e := _unit(b, 1, Vector2i(1, 0))
	u.mp = 3
	var reach := b.reachable(u)
	assert_false(reach.has(Vector2i(1, 0)), "can't enter enemy tile")
	u.dodge = 0
	e.lock = 20
	assert_near(b.dodge_chance(u), 0.3, 0.001, "base 50% + dodge - lock")
	assert_eq(b.dodge_chance(u, Vector2i(0, 2)), -1.0, "no roll away from enemies")
	e.lock = 100
	assert_near(b.dodge_chance(u), float(b.cfg.dodge.min), 0.001, "never below the minimum")
	# force a fail: you stay put, lose MP and AP
	b.cfg.dodge.min = 0.0
	u.ap = 6
	var ev := b.move_unit(u, Vector2i(0, 2))
	assert_eq(u.pos, Vector2i(0, 0), "tackled: can't walk away")
	assert_eq(u.mp, 0)
	assert_eq(u.ap, 6 - int(b.cfg.dodge.ap_loss))
	assert_true(ev.any(func(x): return x.type == "dodge" and not x.ok))
	# force a success: walk away, and no second roll from that tile this turn
	b.cfg.dodge.max = 1.0
	b.cfg.dodge.base = 5.0
	u.mp = 3
	b.move_unit(u, Vector2i(0, 2))
	assert_eq(u.pos, Vector2i(0, 2))
	assert_eq(u.mp, 1, "dodging costs no extra MP")
	b.cfg.dodge.base = 0.5
	b.cfg.dodge.min = 0.1
	b.cfg.dodge.max = 0.95


func test_side_is_half_the_back_bonus() -> void:
	var side := Rules.flank_mult("side") - 1.0
	var back := Rules.flank_mult("back") - 1.0
	assert_true(back > 0.0)
	assert_near(side, back / 2.0, 0.001)


func test_jump_limits_climbing() -> void:
	var b := rows_battle(["0300", "0000"])
	var u := _unit(b, 0, Vector2i(0, 0))
	u.jump = 2
	u.mp = 5
	var reach := b.reachable(u)
	assert_false(reach.has(Vector2i(1, 0)), "3-level cliff with jump 2")
	assert_true(reach.has(Vector2i(2, 0)), "walks around")
	u.jump = 3
	assert_true(b.reachable(u).has(Vector2i(1, 0)))


func test_void_not_walkable() -> void:
	var b := rows_battle(["1x1"])
	var u := _unit(b, 0, Vector2i(0, 0))
	u.mp = 5
	assert_false(b.reachable(u).has(Vector2i(2, 0)))


func test_los_blocked_by_pillar_but_high_ground_sees_over() -> void:
	var b := rows_battle(["00200"])
	assert_false(b.has_los(Vector2i(0, 0), Vector2i(4, 0)), "2-level wall blocks")
	var b2 := rows_battle(["50300"])
	assert_true(b2.has_los(Vector2i(0, 0), Vector2i(4, 0)), "from height 5 you see over a 3")
	var b3 := rows_battle(["00100"])
	assert_true(b3.has_los(Vector2i(0, 0), Vector2i(4, 0)), "eye height sees over 1-level bump")


func test_los_blocked_by_units() -> void:
	var b := flat_battle(6, 1)
	var a := _unit(b, 0, Vector2i(0, 0))
	_unit(b, 1, Vector2i(2, 0))
	assert_false(b.has_los(Vector2i(0, 0), Vector2i(4, 0)), "unit in the way")
	assert_true(b.has_los(Vector2i(0, 0), Vector2i(4, 0), [], null) == false)
	assert_true(b.has_los(Vector2i(0, 0), Vector2i(1, 0)))


func test_cast_requires_range_ap_los() -> void:
	_setup_skills()
	var b := flat_battle()
	var a := _plain(_unit(b, 0, Vector2i(0, 0)))
	var e := _plain(_unit(b, 1, Vector2i(3, 0)))
	assert_eq(b.can_cast(a, "t_hit", e.pos), "out of range")
	assert_eq(b.can_cast(a, "t_shot", e.pos), "")
	assert_eq(b.can_cast(a, "t_shot", Vector2i(2, 2)), "needs an enemy")
	a.ap = 2
	assert_eq(b.can_cast(a, "t_shot", e.pos), "not enough AP")


func test_damage_basic_and_defense() -> void:
	_setup_skills()
	var b := flat_battle()
	var a := _plain(_unit(b, 0, Vector2i(0, 0)))
	var e := _plain(_unit(b, 1, Vector2i(0, 1)))
	e.facing = Vector2i(0, -1)  # facing attacker: front
	var hp := e.hp
	b.cast(a, "t_hit", e.pos)
	assert_eq(e.hp, hp - 10, "plain hit")
	assert_eq(a.ap, a.base_ap - 3)
	e.defense = 100
	hp = e.hp
	b.cast(a, "t_hit", e.pos)
	assert_eq(e.hp, hp - 5, "100 defense halves damage")


func test_backstab_and_height_bonus() -> void:
	_setup_skills()
	var b := rows_battle(["11", "11", "33"])
	var a := _plain(_unit(b, 0, Vector2i(0, 0)))
	var e := _plain(_unit(b, 1, Vector2i(0, 1)))
	e.facing = Vector2i(0, 1)  # facing away from attacker
	var hp := e.hp
	b.cast(a, "t_hit", e.pos)
	assert_eq(e.hp, hp - 13, "back hit 10*1.25 = 12.5 -> 13")
	# attacker on height 3 vs target on 1, front: +20%
	var c := _plain(_unit(b, 0, Vector2i(1, 2)))
	var t := _plain(_unit(b, 1, Vector2i(1, 1)))
	t.facing = Vector2i(0, 1)
	c.jump = 5
	hp = t.hp
	b.cast(c, "t_hit", t.pos)
	assert_eq(t.hp, hp - 12, "height +20%")


func test_high_ground_extends_range() -> void:
	_setup_skills()
	var b := rows_battle(["300000"])
	var a := _plain(_unit(b, 0, Vector2i(0, 0)))
	var e := _plain(_unit(b, 1, Vector2i(5, 0)))
	assert_eq(b.can_cast(a, "t_shot", e.pos), "", "range 4 +1 from height")
	var b2 := rows_battle(["000000"])
	var a2 := _plain(_unit(b2, 0, Vector2i(0, 0)))
	var e2 := _plain(_unit(b2, 1, Vector2i(5, 0)))
	assert_eq(b2.can_cast(a2, "t_shot", e2.pos), "out of range")


func test_shield_absorbs() -> void:
	_setup_skills()
	var b := flat_battle()
	var a := _plain(_unit(b, 0, Vector2i(0, 0)))
	var e := _plain(_unit(b, 1, Vector2i(0, 1)))
	e.facing = Vector2i(0, -1)
	e.add_status("shield", 6, 2)
	var hp := e.hp
	b.cast(a, "t_hit", e.pos)
	assert_eq(e.hp, hp - 4)
	assert_false(e.has_status("shield"), "used-up shield removed")


func test_push_collision_damage() -> void:
	var b := flat_battle(5, 1)
	var a := _unit(b, 0, Vector2i(0, 0), "brakka_stoneheart")
	var e := _plain(_unit(b, 1, Vector2i(1, 0)))
	var blocker := _unit(b, 1, Vector2i(3, 0))
	a.crit = -100
	var ev := b.cast(a, "shield_bash", e.pos)
	assert_eq(e.pos, Vector2i(2, 0), "pushed 1, then blocked")
	var collision := ev.filter(func(x): return x.type == "damage" and x.source == "collision")
	assert_eq(collision.size(), 1)
	assert_eq(int(collision[0].amount), 8, "1 tile short x 8")


func test_pull_toward_caster() -> void:
	var b := flat_battle(7, 1)
	var a := _unit(b, 0, Vector2i(0, 0), "ilyse_marrow")
	var e := _unit(b, 1, Vector2i(4, 0))
	b.cast(a, "undertow", e.pos)
	assert_eq(e.pos, Vector2i(2, 0))


func test_shadowstep_teleports_behind() -> void:
	var b := flat_battle()
	var a := _unit(b, 0, Vector2i(0, 0), "kaelo_thorne")
	var e := _unit(b, 1, Vector2i(2, 3))
	e.facing = Vector2i(0, -1)
	assert_eq(b.can_cast(a, "shadowstep", e.pos), "")
	b.cast(a, "shadowstep", e.pos)
	assert_eq(a.pos, Vector2i(2, 4), "behind = opposite of facing")
	assert_eq(Rules.flank_side(a.pos, e.pos, e.facing), "back")
	assert_eq(a.cooldown_left("shadowstep"), 3)


func test_root_and_slow_and_burn() -> void:
	var b := flat_battle()
	var a := _unit(b, 0, Vector2i(0, 0))
	var e := _unit(b, 1, Vector2i(5, 5))
	b.start()
	e.add_status("root", 1, 1)
	e.add_status("burn", 5, 2)
	# advance until e's turn
	var guard := 0
	while b.current_unit() != e and guard < 10:
		b.end_turn()
		guard += 1
	assert_eq(e.mp, 0, "rooted")
	assert_eq(e.hp, e.max_hp - 5, "burn ticks at turn start")
	b.end_turn()
	while b.current_unit() != e and guard < 20:
		b.end_turn()
		guard += 1
	assert_eq(e.mp, e.base_mp, "root expired")
	assert_eq(e.hp, e.max_hp - 10, "second burn tick")
	assert_false(e.has_status("burn"))


func test_cooldown_blocks_recast() -> void:
	var b := flat_battle()
	var a := _unit(b, 0, Vector2i(0, 0), "brakka_stoneheart")
	var e := _unit(b, 1, Vector2i(5, 5))
	b.start()
	while b.current_unit() != a:
		b.end_turn()
	b.cast(a, "bulwark", a.pos)
	assert_true(a.has_status("taunt"))
	assert_eq(b.can_cast(a, "bulwark", a.pos), "on cooldown")
	for i in 4:
		b.end_turn()
		while b.current_unit() != a:
			b.end_turn()
		if i < 3:
			assert_eq(b.can_cast(a, "bulwark", a.pos), "on cooldown", "turn %d" % i)
	assert_eq(b.can_cast(a, "bulwark", a.pos), "", "usable on the 4th turn")


func test_taunt_lasts_through_enemy_turn() -> void:
	var b := flat_battle()
	var a := _unit(b, 0, Vector2i(0, 0), "brakka_stoneheart")
	var e := _unit(b, 1, Vector2i(5, 5))
	a.initiative = 99
	b.start()
	b.cast(a, "bulwark", a.pos)
	b.end_turn()
	assert_eq(b.current_unit(), e)
	assert_true(a.has_status("taunt"), "taunt active during enemy turn")


func test_turn_order_by_initiative_and_victory() -> void:
	_setup_skills()
	var b := flat_battle()
	var slow := _plain(_unit(b, 0, Vector2i(0, 0)))
	var fast := _plain(_unit(b, 1, Vector2i(0, 1)))
	slow.initiative = 1
	fast.initiative = 50
	b.start()
	assert_eq(b.current_unit(), fast)
	fast.hp = 1
	b.end_turn()
	assert_eq(b.current_unit(), slow)
	var ev := b.cast(slow, "t_hit", fast.pos)
	assert_true(b.finished)
	assert_eq(b.winner_team, 0)
	assert_true(ev.any(func(x): return x.type == "battle_end"))


func test_preview_matches_fixed_roll() -> void:
	_setup_skills()
	var b := flat_battle()
	var a := _plain(_unit(b, 0, Vector2i(0, 0)))
	var e := _plain(_unit(b, 1, Vector2i(0, 1)))
	e.facing = Vector2i(0, 1)
	var pv := b.preview(a, "t_hit", e.pos)
	assert_eq(pv.size(), 1)
	assert_eq(int(pv[0].min), 13)
	assert_eq(String(pv[0].flank), "back")


func test_area_shapes() -> void:
	var b := flat_battle(9, 9)
	var circle := b.area_tiles({"area": {"shape": "circle", "radius": 1}}, Vector2i(0, 0), Vector2i(4, 4))
	assert_eq(circle.size(), 5)
	var line := b.area_tiles({"area": {"shape": "line", "length": 3}}, Vector2i(4, 0), Vector2i(4, 2))
	assert_eq(line, [Vector2i(4, 2), Vector2i(4, 3), Vector2i(4, 4)] as Array[Vector2i])


func test_special_tiles() -> void:
	var b := Battle.from_stage("ferry_ruins", [{"id": "corvin_ashby", "level": 5}], 3)
	assert_true(b.grid.features.size() >= 3, "maps get special tiles")
	for e in b.units:
		assert_eq(b.grid.feature_at(e.pos), "", "never on spawn tiles")
	var u: BattleUnit = b.units[0]
	var v: BattleUnit = b.units[1]
	b.grid.features = {u.pos: "ember", v.pos: "brittle"}
	assert_near(b.terrain_damage_mult(u.pos, v.pos), 1.2 * 1.2, 0.001)
	var s := DataDB.skill(u.skills[0])
	var base := Battle.from_stage("ferry_ruins", [{"id": "corvin_ashby", "level": 5}], 3)
	base.grid.features = {}
	var mx := b.skill_range(u, s, u.pos, u.pos).y
	b.grid.features = {u.pos: "beacon"}
	assert_eq(b.skill_range(u, s, u.pos, u.pos).y, mx + (1 if mx >= 2 else 0), "lantern post adds range")
	b.grid.features = {u.pos: "mire"}
	b._begin_turn(u)
	assert_eq(u.mp, maxi(0, u.base_mp - 2), "mire: -2 MP")
	b.grid.features = {u.pos: "thorns"}
	var hp := u.hp
	b._begin_turn(u)
	assert_true(u.hp < hp, "thorns hurt")
