extends TestCase


func test_new_game_defaults() -> void:
	var p := PlayerProfile.new_game()
	assert_eq(p.glints, int(DataDB.config().economy.starting_glints))
	assert_eq(p.owned.size(), 4)
	assert_eq(p.team.size(), 4)


func test_kindle_costs_glints_and_refuses_when_broke() -> void:
	var p := PlayerProfile.new_game()
	p.glints = 1000
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var res := p.kindle("standard", 10, rng)
	assert_eq(res.size(), 10)
	assert_eq(p.glints, 0)
	assert_eq(p.history.size(), 10)
	assert_true(res.any(func(r): return r.rarity >= 4), "10-kindle has a 4-star+")
	assert_eq(p.kindle("standard", 1, rng), [], "no glints, no kindle")


func test_duplicates_raise_echo_then_shards() -> void:
	var p := PlayerProfile.new_game()
	var first := p.add_character("kaelo_thorne", true)
	assert_true(first.new)
	var max_echo := int(DataDB.config().growth.max_echo)
	for i in max_echo:
		assert_true(p.add_character("kaelo_thorne").echo_up)
	assert_eq(int(p.owned["kaelo_thorne"].echo), max_echo)
	var extra := p.add_character("kaelo_thorne")
	assert_eq(extra.shards, 100)
	assert_eq(p.shards, 100)


func test_shard_shop() -> void:
	var p := PlayerProfile.new_game()
	p.shards = 300
	assert_false(p.buy_with_shards("tamsin_reed"), "only standard 5-stars")
	assert_true(p.buy_with_shards("seren_vale"))
	assert_true(p.owned.has("seren_vale"))
	assert_eq(p.shards, 0)


func test_rewards_first_clear_then_replay_and_daily() -> void:
	var p := PlayerProfile.new_game()
	var g := p.glints
	var r1 := p.grant_battle_rewards("ferry_ruins", true, 5, 0, p.team, "2026-12-20")
	assert_true(r1.first_clear)
	assert_eq(r1.stars, 3)
	assert_eq(p.glints, g + 300 + int(PlayerProfile.eco().daily_first_win), "first clear + daily")
	var r2 := p.grant_battle_rewards("ferry_ruins", true, 9, 1, p.team, "2026-12-20")
	assert_false(r2.first_clear)
	assert_eq(r2.stars, 1)
	assert_eq(int(p.cleared["ferry_ruins"]), 3, "best stars kept")
	assert_true(p.is_unlocked("cliffside_steps"))
	assert_false(p.is_unlocked("ghals_spire"))


func test_xp_levels_up() -> void:
	var p := PlayerProfile.new_game()
	var id: String = p.team[0]
	var need := PlayerProfile.xp_to_next(1) + PlayerProfile.xp_to_next(2)
	assert_eq(p.give_xp(id, need), 2)
	assert_eq(int(p.owned[id].level), 3)


func test_save_roundtrip() -> void:
	var p := PlayerProfile.new_game()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	p.glints = 1000
	p.kindle("radiant_dawn", 10, rng)
	p.cleared["ferry_ruins"] = 2
	var path := "user://test_save.json"
	assert_true(p.save(path))
	var q := PlayerProfile.load_or_new(path)
	assert_eq(q.glints, p.glints)
	assert_eq(q.owned.size(), p.owned.size())
	assert_eq(q.history.size(), 10)
	assert_eq(int(q.pity["featured"].pity5), int(p.pity["featured"].pity5))
	assert_eq(int(q.cleared["ferry_ruins"]), 2)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_new_game_owns_first_town_rares_and_100_glints() -> void:
	var p := PlayerProfile.new_game()
	assert_eq(p.glints, 100)
	var rares: Array = Towns.roster(Towns.first()).filter(func(id): return int(DataDB.unit_def(id).rarity) == 3)
	assert_eq(rares.size(), 4)
	for id in rares:
		assert_true(p.owned.has(id), "%s owned at start" % id)
	assert_eq(p.owned.size(), 4, "only the rares")
	assert_eq(p.team.size(), 4)


func test_epics_need_5_copies_legendaries_10() -> void:
	var p := PlayerProfile.new_game()
	for i in 4:
		var r := p.add_character("brakka_stoneheart")
		assert_false(r.new)
		assert_eq(int(r.progress), i + 1)
	assert_false(p.owned.has("brakka_stoneheart"))
	assert_true(p.add_character("brakka_stoneheart").new, "5th copy unlocks the Epic")
	assert_true(p.add_character("brakka_stoneheart").echo_up, "then copies give talent points")
	for i in 9:
		p.add_character("kaelo_thorne")
	assert_false(p.owned.has("kaelo_thorne"))
	assert_eq(int(PlayerProfile.from_dict(p.to_dict()).fragments.kaelo_thorne), 9, "progress is saved")
	assert_true(p.add_character("kaelo_thorne").new, "10th copy unlocks the Legendary")


func test_class_skills_learned_by_level() -> void:
	var base := BattleUnit.from_def("brakka_stoneheart", 4).skills.size()
	assert_eq(BattleUnit.from_def("brakka_stoneheart", 5).skills.size(), base + 1)
	assert_eq(BattleUnit.from_def("brakka_stoneheart", 20).skills.size(), base + 4)
	var u := BattleUnit.from_def("brakka_stoneheart", 20)
	assert_eq(Rules.skill_element(u, DataDB.skill("cls_earthbreaker")), u.element, "class skills use the Lantern's element")
	assert_eq(BattleUnit.from_def("mist_hound", 20, 0, BattleUnit.Team.ENEMY).skills.size(), BattleUnit.from_def("mist_hound", 1, 0, BattleUnit.Team.ENEMY).skills.size(), "monsters don't learn class skills")
