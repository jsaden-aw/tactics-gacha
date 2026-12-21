extends TestCase


func _reachable(l: Labyrinth, from: Vector2i) -> Dictionary:
	var seen := {from: true}
	var q: Array[Vector2i] = [from]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		for d in Labyrinth.DIRS:
			var n: Vector2i = c + d
			if l.is_open(n) and not seen.has(n):
				seen[n] = true
				q.append(n)
	return seen


func test_floors_are_connected_and_valid() -> void:
	for fid in Labyrinth.floor_order():
		var l := Labyrinth.create(fid, 1)
		var seen := _reachable(l, l.pos)
		for y in l.height:
			for x in l.width:
				var p := Vector2i(x, y)
				if l.is_open(p):
					assert_true(seen.has(p), "%s tile %s reachable from start" % [fid, p])
		var tid := Towns.of_floor(fid)
		assert_ne_str(tid, "", "%s belongs to a town" % fid)
		var tfloors: Array = Towns.town(tid).get("floors", [])
		if tfloors.find(fid) == 0:
			assert_true(l.find_tile("S").x >= 0, "%s has town exit S" % fid)
			assert_true(l.find_tile("<").x < 0, "%s: first floor has no stairs up" % fid)
		else:
			assert_true(l.find_tile("<").x >= 0, "%s has stairs up" % fid)
		assert_true(l.find_tile(">").x >= 0, "%s has stairs down" % fid)
		if fid == tfloors[-1] and l.data.has("next_town"):
			assert_false(Towns.town(l.data.next_town).is_empty(), "%s leads to a real town" % fid)
		for fd in l.data.get("foes", []):
			for e in fd.get("escort", []):
				assert_true(DataDB.enemies().has(e.id), "%s escort %s exists" % [fid, e.id])
		for k in l.data.get("chests", {}):
			var parts: PackedStringArray = k.split(",")
			assert_eq(l.tile(Vector2i(parts[0].to_int(), parts[1].to_int())), "T", "%s chest %s on a T tile" % [fid, k])
		for f in l.foes:
			for w in f.path:
				assert_true(l.is_open(w), "%s FOE path %s open" % [fid, w])
				assert_false(Labyrinth.STAIRS.has(l.tile(w)), "%s FOE waypoint %s not on stairs" % [fid, w])
			assert_true(DataDB.enemies().has(f.id), "FOE %s exists" % f.id)
		for g in l.data.encounters:
			for e in g.enemies:
				assert_true(DataDB.enemies().has(e.id), "%s encounter enemy %s exists" % [fid, e.id])


func test_walls_block_and_turning() -> void:
	var l := Labyrinth.create("b1", 1)
	assert_eq(l.pos, Vector2i(1, 1))
	l.facing = 0  # north is a wall
	var r := l.step()
	assert_true(r.bump)
	assert_eq(l.pos, Vector2i(1, 1))
	l.turn(1)
	assert_eq(l.facing, 1)
	l.turn(-2)
	assert_eq(l.facing, 3)
	l.facing = 1
	r = l.step()
	assert_true(r.moved)
	assert_eq(l.pos, Vector2i(2, 1))
	r = l.step(-1)
	assert_eq(l.pos, Vector2i(1, 1), "step back keeps facing")
	assert_eq(l.facing, 1)


func test_danger_meter_triggers_encounters() -> void:
	var l := Labyrinth.create("b1", 5)
	l.foes.clear()
	l.facing = 1
	var encounters := 0
	var steps := 0
	for i in 400:
		var r := l.step()
		if r.bump:
			l.turn(2)
			continue
		steps += 1
		if r.encounter:
			encounters += 1
			assert_false(l.roll_encounter().is_empty())
	assert_true(encounters > 5, "encounters happen (%d in %d steps)" % [encounters, steps])
	assert_true(steps / encounters >= 7, "not every step (%d steps/encounter)" % (steps / encounters))


func test_no_encounters_on_stairs() -> void:
	var l := Labyrinth.create("b1", 5)
	l.danger = 99
	l.pos = Vector2i(13, 10)
	l.facing = 2
	var r := l.step()
	assert_eq(r.tile, ">")
	assert_false(r.encounter)


func test_foe_patrols_and_chases() -> void:
	var l := Labyrinth.create("b1", 3)
	var f: Dictionary = l.foes[0]
	assert_eq(f.pos, Vector2i(2, 11))
	# player far away: FOE walks its patrol toward (11,11)
	l.pos = Vector2i(13, 1)
	l.facing = 2
	l.step()
	assert_eq(f.pos, Vector2i(3, 11), "patrols one step per player step")
	# player in the same corridor within chase range: FOE steps toward player
	f.pos = Vector2i(6, 11)
	l.pos = Vector2i(9, 11)
	l.facing = 1
	var r := l.step(-1)  # player steps back west, toward the FOE (8,11); FOE at 6 moves to 7
	assert_eq(l.pos, Vector2i(8, 11))
	assert_eq(f.pos, Vector2i(7, 11), "chases")
	r = l.step(-1)  # blocked by the FOE -> fight
	assert_eq(r.foe, 0)


func test_foe_state_roundtrip() -> void:
	var l := Labyrinth.create("b1", 3)
	l.foes[0].pos = Vector2i(5, 11)
	l.foes[0].alive = false
	var st := l.foe_state()
	var l2 := Labyrinth.create("b1", 3)
	l2.load_foe_state(st)
	assert_eq(l2.foes[0].pos, Vector2i(5, 11))
	assert_false(l2.foes[0].alive)


func test_arena_is_walkable_and_deterministic() -> void:
	for seed in range(1, 30):
		var a := ArenaGen.generate(seed, 3)
		var b := ArenaGen.generate(seed, 3)
		assert_eq(a.rows, b.rows, "same seed same arena")
		var g := BattleGrid.from_rows(a.rows)
		for sp in a.player_spawns + a.enemy_spawns:
			assert_true(g.is_tile(Vector2i(sp[0], sp[1])), "spawn on tile")


func test_encounter_battle_uses_hp_and_skips_fallen() -> void:
	var a := ArenaGen.generate(4, 2)
	var party := [{"id": "tamsin_reed", "level": 3, "hp": 20}, {"id": "odo_brine", "level": 3, "hp": 0},
		{"id": "pell_harrow", "level": 3}]
	var b := Battle.from_encounter(a, party, [{"id": "mist_hound", "level": 2}, {"id": "mist_hound", "level": 2}], 9)
	var players := b.alive_units(BattleUnit.Team.PLAYER)
	assert_eq(players.size(), 2, "fallen Lantern stays out")
	assert_eq(players[0].hp, 20)
	assert_eq(b.alive_units(BattleUnit.Team.ENEMY).size(), 2)
	var r := BattleAI.auto_battle(b, 40)
	assert_true(b.finished)


func test_profile_haul_hp_inn_and_market() -> void:
	var p := PlayerProfile.new_game()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	p.start_dive("b1")
	var res := p.grant_encounter_rewards([{"id": "shard_golem", "level": 3}], ["tamsin_reed"], rng)
	var rc := Labyrinth.rewards_cfg()
	assert_eq(res.xp, 3 * int(rc.xp_per_enemy_level))
	assert_eq(res.gold, 3 * int(rc.gold_per_enemy_level), "gold per enemy level")
	assert_true(p.materials.is_empty(), "drops go to the dive haul first")
	p.expedition.haul["mist_fur"] = 2
	var g := p.gold
	p.end_dive(true)
	assert_eq(int(p.materials["mist_fur"]), 2, "haul kept when walking out")
	assert_eq(p.sell("mist_fur", 5), 12, "sells what you have")
	assert_eq(p.gold, g + 12, "selling pays Gold")
	p.start_dive("b1")
	p.add_material("hush_core", 1, true)
	p.gold = 1000
	var wipe := p.end_dive(false)
	assert_false(p.materials.has("hush_core"), "haul lost on wipe")
	assert_eq(int(wipe.gold_lost), int(1000 * float(PlayerProfile.eco().wipe_gold_loss)), "rescuers take a cut")
	assert_eq(p.gold, 1000 - int(wipe.gold_lost))
	p.hp["tamsin_reed"] = 0
	assert_eq(p.alive_team_count(), p.team.size() - 1)
	p.heal_team_fraction(0.5)
	assert_eq(p.current_hp("tamsin_reed"), 0, "springs don't revive")
	var cost := p.inn_cost()
	assert_true(cost > 0, "inn costs gold when someone is hurt")
	var before := p.gold
	assert_eq(p.inn_rest(), cost)
	assert_eq(p.gold, before - cost)
	assert_eq(p.current_hp("tamsin_reed"), p.max_hp_of("tamsin_reed"))
	assert_eq(p.inn_cost(), 0, "nothing to pay when rested")
	p.hp["tamsin_reed"] = 0
	p.gold = 0
	p.inn_rest()
	assert_eq(p.current_hp("tamsin_reed"), p.max_hp_of("tamsin_reed"), "free if you're broke: no soft-lock")


func test_profile_lab_state_saves() -> void:
	var p := PlayerProfile.new_game()
	p.start_dive("b2")
	p.expedition["pos"] = [3, 4]
	p.mark_explored("b1", Vector2i(2, 1))
	p.lab_chests["b1"] = ["3,3"]
	p.materials["bog_herb"] = 3
	p.hp["odo_brine"] = 5
	p.reach_floor("b2")
	var path := "user://test_lab_save.json"
	p.save(path)
	var q := PlayerProfile.load_or_new(path)
	assert_eq(q.expedition.floor, "b2")
	assert_eq(q.lab_maps["b1"], ["2,1"])
	assert_eq(q.lab_chests["b1"], ["3,3"])
	assert_eq(int(q.materials["bog_herb"]), 3)
	assert_eq(q.current_hp("odo_brine"), 5)
	assert_eq(q.deepest, 1)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_deeper_floors_need_a_waystone() -> void:
	var p := PlayerProfile.new_game()
	p.reach_floor("b3")
	assert_eq(p.dive_item_needed("b1"), "", "first floor is free")
	assert_true(p.begin_dive_from_town("b1"))
	assert_eq(p.dive_item_needed("b3"), "waystone")
	assert_false(p.begin_dive_from_town("b3"), "no waystone, no skipping")
	p.gold = 1000
	assert_true(p.buy("waystone"))
	assert_false(p.use_item("waystone").ok, "not usable as a normal item")
	assert_eq(int(p.consumables.waystone), 1)
	assert_true(p.begin_dive_from_town("b3"))
	assert_false(p.consumables.has("waystone"), "used up")
	assert_false(p.begin_dive_from_town("b4"), "can't start on unreached floors")


func test_xp_is_split_between_survivors() -> void:
	var p := PlayerProfile.new_game()
	var rng := RandomNumberGenerator.new()
	var four := p.grant_encounter_rewards([{"id": "mist_hound", "level": 5}], p.team.slice(0, 4), rng)
	var two := p.grant_encounter_rewards([{"id": "mist_hound", "level": 5}], p.team.slice(0, 2), rng)
	assert_eq(int(four.xp_total), int(two.xp_total))
	assert_eq(int(four.xp), int(four.xp_total) / 4)
	assert_eq(int(two.xp), int(two.xp_total) / 2, "fewer survivors = bigger share")


func test_foe_first_kill_bonus_once() -> void:
	var p := PlayerProfile.new_game()
	var g := p.glints
	var bonus := p.claim_foe_first("b1", 0, 9)
	assert_true(bonus > 0)
	assert_eq(p.glints, g + bonus)
	assert_eq(p.claim_foe_first("b1", 0, 9), 0, "only the first time")
	assert_eq(PlayerProfile.from_dict(p.to_dict()).claim_foe_first("b1", 0, 9), 0, "remembered in the save")
	assert_true(p.claim_foe_first("b2", 0, 12) > 0, "each FOE has its own bonus")
