extends TestCase


func test_new_game_defaults() -> void:
	var p := PlayerProfile.new_game()
	assert_eq(p.glints, int(DataDB.config().economy.starting_glints))
	assert_eq(p.owned.size(), 3)
	assert_eq(p.team.size(), 3)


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
	var first := p.add_character("kaelo_thorne")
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
