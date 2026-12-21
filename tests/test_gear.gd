extends TestCase
## Equipment: data, equipping, stats, market, drops, echo talent points, enemy scaling.


func test_gear_data_valid() -> void:
	var classes := ["vanguard", "striker", "marksman", "arcanist", "warden"]
	var keys := ["power", "defense", "hp_pct", "crit", "initiative", "mp", "ap", "jump", "dmg_pct", "heal_pct",
		"range", "start_shield", "regen", "back_pct", "lifesteal_pct", "status_dur"]
	for id in Gear.items():
		var d: Dictionary = Gear.items()[id]
		assert_true(Gear.slots().has(d.get("slot", "")), "%s slot" % id)
		assert_true(Gear.cfg().rarities.has(d.get("rarity", "")), "%s rarity" % id)
		if d.slot == "relic":
			assert_eq(d.rarity, "relic", "%s relic rarity" % id)
		else:
			assert_true(d.has("price") or d.has("value"), "%s has a price or value" % id)
		for c in d.get("classes", []):
			assert_true(classes.has(c), "%s class %s" % [id, c])
		for k in d.get("stats", {}):
			assert_true(keys.has(k), "%s stat %s" % [id, k])
	for eid in DataDB.enemies():
		for g in DataDB.enemies()[eid].get("gear_drops", []):
			assert_false(Gear.item(g.item).is_empty(), "%s drops unknown gear %s" % [eid, g.item])
	for fid in Labyrinth.floors():
		for g in Labyrinth.floors()[fid].get("rare_drops", {}).get("pool", []):
			assert_eq(Gear.item(g).get("rarity", ""), "rare", "%s rare pool: %s" % [fid, g])
	for sid in DataDB.stages():
		for g in DataDB.stages()[sid].rewards.get("first_clear_gear", []):
			assert_false(Gear.item(g).is_empty(), "%s first-clear gear %s" % [sid, g])
	for c in classes:
		var has_weapon := false
		for id in Gear.shop_list():
			if Gear.item(id).slot == "weapon" and Gear.can_wear(c, id):
				has_weapon = true
		assert_true(has_weapon, "market sells a weapon for %s" % c)


func test_equip_changes_stats_and_returns_old_item() -> void:
	var p := PlayerProfile.new_game()
	var id := "tamsin_reed"   # striker
	var base := p.unit_of(id)
	p.gold = 5000
	assert_true(p.buy_gear("quarry_knife"))
	assert_true(p.buy_gear("ferry_dirk"))
	assert_false(p.buy_gear("stalker_fang"), "epics aren't sold")
	assert_ne_str(p.equip(id, "iron_maul"), "", "can't equip what you don't have")
	p.add_gear("iron_maul")
	assert_true(p.equip(id, "iron_maul").contains("can't use"), "class restriction")
	assert_eq(p.equip(id, "quarry_knife"), "")
	assert_eq(p.unit_of(id).power, base.power + 3)
	assert_eq(p.unit_of(id).crit, base.crit + 2)
	assert_eq(p.equip(id, "ferry_dirk"), "")
	assert_eq(int(p.gear.get("quarry_knife", 0)), 1, "swapped item goes back to the bag")
	assert_false(p.gear.has("ferry_dirk"))
	assert_eq(p.unit_of(id).power, base.power + 6)
	p.unequip(id, "weapon")
	assert_eq(p.unit_of(id).power, base.power)
	assert_eq(int(p.gear["ferry_dirk"]), 1)
	var g := p.gold
	assert_eq(p.sell_gear("ferry_dirk"), Gear.sell_price("ferry_dirk"))
	assert_eq(p.gold, g + Gear.sell_price("ferry_dirk"))


func test_gear_reaches_battle_and_saves() -> void:
	var p := PlayerProfile.new_game()
	p.add_gear("padded_coat")
	p.equip("odo_brine", "padded_coat")
	var m: Dictionary = p.party().filter(func(x): return x.id == "odo_brine")[0]
	assert_eq(String(m.gear.armor), "padded_coat")
	var b := Battle.from_stage("ferry_ruins", p.party(), 1)
	for u in b.units:
		if u.def_id == "odo_brine":
			assert_eq(u.defense, p.unit_of("odo_brine").defense)
			assert_true(u.defense > BattleUnit.from_def("odo_brine").defense)
	p.add_gear("lucky_coin", 2)
	var q := PlayerProfile.from_dict(p.to_dict())
	assert_eq(String(q.owned["odo_brine"].gear.armor), "padded_coat")
	assert_eq(int(q.gear["lucky_coin"]), 2)


func test_gear_drops_go_to_bag_and_are_lost_on_wipe() -> void:
	var p := PlayerProfile.new_game()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	p.start_dive("b1")
	# FOE gear drops: roll many kills, at least one epic should show up
	var got := []
	for i in 40:
		got.append_array(p.grant_encounter_rewards([{"id": "hush_stalker", "level": 6}], [], rng, "").gear)
	assert_true(got.size() > 0, "FOEs drop epics sometimes")
	for g in got:
		assert_eq(Gear.item(g).rarity, "epic")
	assert_true(p.gear.is_empty(), "gear waits in the bag during a dive")
	var res := p.end_dive(true)
	assert_eq(res.gear.size() > 0, true)
	assert_true(p.gear.size() > 0, "bag gear comes home")
	p.gear.clear()
	p.start_dive("b1")
	for i in 40:
		p.grant_encounter_rewards([{"id": "hush_stalker", "level": 6}], [], rng, "")
	p.end_dive(false)
	assert_true(p.gear.is_empty(), "bag gear lost on a wipe")


func test_rare_drops_are_rare() -> void:
	var p := PlayerProfile.new_game()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var n := 2000
	var rares := 0
	for i in n:
		for g in p.grant_encounter_rewards([{"id": "mist_hound", "level": 1}], [], rng, "b1").gear:
			assert_eq(Gear.item(g).rarity, "rare")
			rares += 1
	var want := float(Labyrinth.floors().b1.rare_drops.chance)
	assert_true(abs(float(rares) / n - want) < 0.015, "rare drop rate ~%.1f%% (got %d/%d)" % [want * 100, rares, n])


func test_story_first_clear_gives_gear_once() -> void:
	var p := PlayerProfile.new_game()
	var r := p.grant_battle_rewards("ferry_ruins", true, 3, 0, p.team, "2026-01-01")
	assert_eq(r.gear, ["packmother_fang"])
	assert_eq(int(p.gear["packmother_fang"]), 1)
	r = p.grant_battle_rewards("ferry_ruins", true, 3, 0, p.team, "2026-01-01")
	assert_false(r.has("gear"))
	assert_eq(int(p.gear["packmother_fang"]), 1)
	assert_eq(p.sell_gear("packmother_fang"), 0, "relics can't be sold")
	assert_eq(p.equip("odo_brine", "packmother_fang"), "")
	var with_relic := p.unit_of("odo_brine").dmg_bonus
	assert_eq(p.equip("tamsin_reed", "packmother_fang"), "you don't have that", "only one copy")
	p.unequip("odo_brine", "relic")
	assert_true(p.unit_of("odo_brine").dmg_bonus < with_relic, "refund: take it off")
	assert_eq(p.equip("tamsin_reed", "packmother_fang"), "", "and give it to someone else")


func test_boss_gates_open_by_town_in_order() -> void:
	var p := PlayerProfile.new_game()
	assert_true(p.is_unlocked("ferry_ruins"))
	assert_false(p.is_unlocked("cliffside_steps"))
	assert_false(p.is_unlocked("moth_cathedral"), "Gloamwell gates need Gloamwell")
	p.cleared["ferry_ruins"] = 1
	assert_true(p.is_unlocked("cliffside_steps"))
	p.unlock_town("gloamwell")
	assert_true(p.is_unlocked("moth_cathedral"), "first gate of a town opens on arrival")
	assert_false(p.is_unlocked("sunken_bell"))
	var per_town := {}
	for sid in DataDB.stage_order():
		var t: String = DataDB.stages()[sid].town
		per_town[t] = int(per_town.get(t, 0)) + 1
		assert_eq(DataDB.stages()[sid].rewards.first_clear_gear.size(), 1, "%s gives a relic" % sid)
		assert_eq(Gear.item(DataDB.stages()[sid].rewards.first_clear_gear[0]).slot, "relic")
	for t in Towns.order():
		assert_eq(int(per_town.get(t, 0)), 3, "%s has 3 boss gates" % t)


func test_copies_give_talent_points() -> void:
	assert_eq(Talents.points_total(4, 0), 0, "levels give stats, not talent points")
	assert_eq(Talents.points_total(4, 3), 3, "1 talent point per copy")
	assert_true(BattleUnit.from_def("brakka_stoneheart", 10).max_hp > BattleUnit.from_def("brakka_stoneheart", 1).max_hp, "levels raise stats")
	assert_eq(Talents.can_learn("vanguard", 0, {}, "iron_skin", 1), "", "copy points usable right away")
	var plain := BattleUnit.from_def("brakka_stoneheart", 10)
	assert_eq(BattleUnit.from_def("brakka_stoneheart", 10, 5).max_hp, plain.max_hp, "copies no longer add stats")


func test_enemies_scale_harder_than_lanterns() -> void:
	var e1 := BattleUnit.from_def("mist_hound", 1, 0, BattleUnit.Team.ENEMY)
	var e5 := BattleUnit.from_def("mist_hound", 5, 0, BattleUnit.Team.ENEMY)
	var es: Dictionary = DataDB.config().enemy_scaling
	assert_eq(e1.max_hp, int(round(55 * float(es.hp))))
	assert_true(float(e5.max_hp) / e1.max_hp > 1.0 + 4 * 0.05 + 0.01, "monster growth beats the 5%/level of Lanterns")
	var ally := BattleUnit.from_def("mist_hound", 1, 0, BattleUnit.Team.PLAYER)
	assert_eq(ally.max_hp, 55, "scaling only applies to monsters")


func test_towns_unlock_banners_floors_and_market() -> void:
	var p := PlayerProfile.new_game()
	assert_eq(p.town, "lantern_harbor")
	assert_false(p.is_banner_unlocked("gloam_echoes"))
	assert_true(p.kindle("gloam_echoes", 1, RandomNumberGenerator.new()).is_empty(), "locked banner can't be used")
	assert_false(Gear.shop_list(p.towns).has("gloam_dirk"), "Gloamwell gear not sold yet")
	assert_eq(p.dive_floors(), ["b1"])
	p.deepest = Labyrinth.floor_order().find("b4")
	assert_eq(p.dive_floors(), ["b1", "b2", "b3", "b4"], "shortcuts to reached floors")
	p.start_dive("b5")
	p.add_material("hush_core", 2, true)
	assert_true(p.unlock_town("gloamwell"))
	p.end_dive(true)
	assert_false(p.unlock_town("gloamwell"), "only new once")
	assert_eq(p.town, "gloamwell")
	assert_true(p.is_banner_unlocked("gloam_echoes"))
	assert_true(Gear.shop_list(p.towns).has("gloam_dirk"))
	assert_eq(p.dive_floors(), ["b6"])
	assert_true(p.shard_exchange_pool().has("vesper_nightbloom"))
	var q := PlayerProfile.from_dict(p.to_dict())
	assert_eq(q.towns, ["lantern_harbor", "gloamwell"])
	assert_eq(q.town, "gloamwell")


func test_town_rosters_and_banners() -> void:
	# each town: 2 legendaries (5), 4 epics (4), 4 rares (3), and every character is on some banner
	var on_banner := {}
	for tid in Towns.order():
		var pools := {}
		for bid in Towns.town(tid).banners:
			for r in DataDB.banners()[bid].pool:
				for id in DataDB.banners()[bid].pool[r]:
					assert_eq(int(DataDB.unit_def(id).rarity), int(r), "%s listed at the right rarity" % id)
					pools[id] = int(r)
					on_banner[id] = true
		var count := {3: 0, 4: 0, 5: 0}
		for id in pools:
			count[pools[id]] += 1
		assert_eq(count, {3: 4, 4: 4, 5: 2}, "%s roster" % tid)
	for id in DataDB.characters():
		assert_true(on_banner.has(id), "%s can be kindled somewhere" % id)


func test_old_talents_are_refunded_on_load() -> void:
	var p := PlayerProfile.new_game()
	p.owned["tamsin_reed"]["echo"] = 1
	p.owned["tamsin_reed"]["talents"] = {"keen_edge": 1, "talent_that_no_longer_exists": 3}
	var q := PlayerProfile.from_dict(p.to_dict())
	assert_eq(q.talents_of("tamsin_reed"), {"keen_edge": 1})
	p.owned["tamsin_reed"]["talents"] = {"keen_edge": 3}
	assert_true(PlayerProfile.from_dict(p.to_dict()).talents_of("tamsin_reed").is_empty(), "overspent talents are refunded")
