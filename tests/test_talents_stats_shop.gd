extends TestCase


func test_talent_points_and_tiers() -> void:
	var t := {}
	assert_eq(Talents.points_total(1), 0, "levels give no talent points")
	assert_eq(Talents.points_total(50), 0)
	assert_eq(Talents.points_total(1, 10), 10, "1 point per copy")
	assert_eq(Talents.points_total(50, int(DataDB.config().growth.max_echo)), 75, "max: 75 copies")
	assert_true(Talents.can_learn("vanguard", 1, t, "iron_skin", 0).begins_with("no talent points"))
	assert_eq(Talents.can_learn("vanguard", 1, t, "iron_skin", 10), "")
	assert_eq(Talents.can_learn("vanguard", 1, t, "stone_wall", 10), "spend 5 more in Bulwark first", "tier 2 locked")
	t["heavy_hands"] = 5
	assert_eq(Talents.can_learn("vanguard", 1, t, "stone_wall", 20), "spend 5 more in Bulwark first", "points in another tree don't count")
	t["iron_skin"] = 5
	assert_eq(Talents.can_learn("vanguard", 1, t, "iron_skin", 20), "already at max rank")
	assert_eq(Talents.can_learn("vanguard", 1, t, "stone_wall", 20), "", "tier 2 open after 5 points in the tree")
	assert_eq(Talents.can_learn("vanguard", 1, t, "unbreakable", 50), "spend 25 more in Bulwark first")
	assert_eq(Talents.can_learn("vanguard", 1, t, "stone_wall", 10), "no talent points left")
	assert_eq(Talents.reset_cost(t), 100 + 10 * 10)


func test_every_tree_holds_50_points() -> void:
	for cls in Talents.cfg().trees:
		var tr := Talents.tree(cls)
		assert_eq(tr.branches.size(), 3, cls)
		var ids := {}
		for b in 3:
			var total := 0
			var tiers := {}
			for t in tr.talents:
				if int(t.branch) == b:
					total += int(t.max)
					tiers[int(t.tier)] = true
			assert_eq(total, 50, "%s tree %d holds 50 points" % [cls, b])
			assert_eq(tiers.size(), 7, "%s tree %d has 7 tiers" % [cls, b])
		for t in tr.talents:
			assert_false(ids.has(t.id), "%s duplicate talent %s" % [cls, t.id])
			ids[t.id] = true


func test_talents_change_unit_stats() -> void:
	var base := BattleUnit.from_def("brakka_stoneheart", 10)
	var tal := {"iron_skin": 2, "thick_hide": 1, "warlord": 1}
	var u := BattleUnit.from_def("brakka_stoneheart", 10, 0, 0, tal)
	assert_eq(u.max_hp, int(round(base.max_hp * 1.04)))
	assert_eq(u.defense, base.defense + 2)
	assert_eq(u.base_ap, base.base_ap + 1)
	assert_eq(u.hp, u.max_hp)


func test_damage_and_range_talents_apply_in_battle() -> void:
	var b := flat_battle(9, 1)
	var a := BattleUnit.from_def("corvin_ashby", 10, 0, 0, {"far_sight": 1, "deadeye": 3, "steady_aim": 5})
	var e := BattleUnit.from_def("mist_hound", 1, 0, 1)
	b.add_unit(a, Vector2i(0, 0))
	b.add_unit(e, Vector2i(8, 0))
	assert_eq(b.can_cast(a, "gale_arrow", e.pos), "", "range 7 + 1 from Far Sight")
	var plain := BattleUnit.from_def("corvin_ashby", 10)
	var m1 := Rules.damage_multiplier(plain, Vector2i(0, 0), 1, e, 1, "gale")
	var m2 := Rules.damage_multiplier(a, Vector2i(0, 0), 1, e, 1, "gale")
	var lvl_bonus := plain.dmg_bonus   # damage from levels (growth.damage_per_level); talents add on top
	assert_near(m2.mult / m1.mult, (1.0 + lvl_bonus + 0.11) / (1.0 + lvl_bonus), 0.001, "+11% damage")


func test_start_shield_and_regen() -> void:
	var b := flat_battle()
	var w := BattleUnit.from_def("seren_vale", 10, 0, 0, {"sturdy_faith": 3, "sanctuary": 3, "haven": 5})
	b.add_unit(w, Vector2i(0, 0))
	b.add_unit(BattleUnit.from_def("mist_hound", 1, 0, 1), Vector2i(7, 7))
	w.initiative = 99
	w.hp = w.max_hp - 20
	b.start()
	assert_eq(w.status_value("shield"), 12, "shield at battle start")
	assert_eq(w.hp, w.max_hp - 15, "regen 5 at turn start")


func test_stats_track_damage_heals_kills_per_skill() -> void:
	var b := flat_battle()
	var a := b.add_unit(BattleUnit.from_def("tamsin_reed", 5), Vector2i(0, 0))
	var h := b.add_unit(BattleUnit.from_def("odo_brine", 5), Vector2i(0, 2))
	var e := b.add_unit(BattleUnit.from_def("mist_hound", 1, 0, 1), Vector2i(0, 1))
	b.add_unit(BattleUnit.from_def("mist_hound", 1, 0, 1), Vector2i(7, 7))  # keeps the battle going
	b.start()
	a.hp -= 30
	e.hp = 5
	a.ap = 99
	b.cast(a, "pick_strike", e.pos)
	var st: Dictionary = b.stats[a.uid]
	assert_eq(int(st.casts), 1)
	assert_eq(int(st.kills), 1)
	assert_eq(int(st.damage), 5, "damage counts HP actually lost")
	assert_eq(int(st.skills.pick_strike.hits), 1)
	assert_eq(int(b.stats[e.uid].taken), 5)
	h.ap = 99
	b.cast(h, "splash_heal", a.pos)
	assert_true(int(b.stats[h.uid].heal) > 0)
	assert_eq(int(b.stats[h.uid].heal), int(b.stats[a.uid].healed))
	assert_eq(int(b.stats[h.uid].skills.splash_heal.casts), 1)


func test_burn_damage_credited_to_caster() -> void:
	var b := flat_battle()
	var m := b.add_unit(BattleUnit.from_def("pell_harrow", 5), Vector2i(0, 0))
	var e := b.add_unit(BattleUnit.from_def("shard_golem", 5, 0, 1), Vector2i(0, 4))
	m.initiative = 99
	b.start()
	b.cast(m, "scorch_arrow", e.pos)
	var before := int(b.stats[m.uid].damage)
	b.end_turn()   # golem's turn starts: burn ticks
	assert_true(int(b.stats[m.uid].damage) > before, "burn tick credited to Pell")
	assert_true(int(b.stats[m.uid].skills.scorch_arrow.damage) > 0)


func test_status_duration_talent() -> void:
	var b := flat_battle()
	var m := b.add_unit(BattleUnit.from_def("pell_harrow", 5, 0, 0, {"trapper": 1}), Vector2i(0, 0))
	var e := b.add_unit(BattleUnit.from_def("shard_golem", 5, 0, 1), Vector2i(0, 4))
	b.start()
	m.ap = 99
	b.cast(m, "scorch_arrow", e.pos)
	for st in e.statuses:
		if st.id == "burn":
			assert_eq(int(st.duration), 3, "2 + 1 from Trapper")


func test_profile_talents_learn_and_reset() -> void:
	var p := PlayerProfile.new_game()
	var id := "tamsin_reed"
	assert_ne_str(p.learn_talent(id, "keen_edge"), "", "no copies = no points")
	p.owned[id].level = 30
	assert_ne_str(p.learn_talent(id, "keen_edge"), "", "levels give no points")
	p.owned[id].echo = 2
	assert_eq(p.learn_talent(id, "keen_edge"), "", "a copy gives a point")
	assert_eq(p.learn_talent(id, "keen_edge"), "")
	assert_ne_str(p.learn_talent(id, "keen_edge"), "", "2 copies = 2 points")
	assert_eq(int(p.talents_of(id).keen_edge), 2)
	assert_eq(p.party()[0].talents.keen_edge, 2, "party carries talents")
	p.gold = 10
	assert_false(p.reset_talents(id), "not enough gold")
	p.gold = 1000
	assert_true(p.reset_talents(id))
	assert_eq(p.gold, 1000 - int(Talents.reset_cost({"keen_edge": 2})))
	assert_true(p.talents_of(id).is_empty())


func test_shop_buy_and_use() -> void:
	var p := PlayerProfile.new_game()
	p.gold = 300
	assert_true(p.buy("mist_tonic", 2))
	assert_eq(p.gold, 180)
	assert_false(p.buy("revival_ember"), "can't afford")
	p.hp["tamsin_reed"] = 10
	var r := p.use_item("mist_tonic", "tamsin_reed")
	assert_true(r.ok)
	assert_eq(p.current_hp("tamsin_reed"), 10 + 45)
	assert_eq(int(p.consumables.mist_tonic), 1)
	p.hp["odo_brine"] = 0
	assert_false(p.use_item("mist_tonic", "odo_brine").ok, "tonic can't revive")
	p.consumables["revival_ember"] = 1
	assert_true(p.use_item("revival_ember", "odo_brine").ok)
	assert_true(p.current_hp("odo_brine") > 0)
	p.consumables["return_lantern"] = 1
	assert_false(p.use_item("return_lantern").ok, "only in the labyrinth")
	p.start_dive("b1")
	assert_true(p.use_item("return_lantern").get("return_town", false))
	assert_false(p.consumables.has("return_lantern"))


func test_ward_blocks_encounters() -> void:
	var l := Labyrinth.create("b1", 5)
	l.foes.clear()
	l.ward = 1000
	l.facing = 1
	for i in 300:
		var r := l.step()
		if r.bump:
			l.turn(1)
		assert_false(r.encounter, "no fights while warded")
