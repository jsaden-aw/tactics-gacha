extends TestCase


func test_hard_pity_guarantees_5star() -> void:
	var rules := DataDB.gacha_rules()
	assert_eq(Gacha.rate5_at(int(rules.hard_pity), rules), 1.0)
	var rng := RandomNumberGenerator.new()
	for s in 20:
		rng.seed = 1000 + s
		var state := Gacha.new_state()
		var got := false
		for i in int(rules.hard_pity):
			if Gacha.roll("standard", state, rng).rarity == 5:
				got = true
				break
		assert_true(got, "5-star within hard pity (seed %d)" % s)


func test_soft_pity_ramps() -> void:
	var rules := DataDB.gacha_rules()
	var soft := int(rules.soft_pity_start)
	assert_near(Gacha.rate5_at(1, rules), float(rules.base5), 1e-9)
	assert_near(Gacha.rate5_at(soft - 1, rules), float(rules.base5), 1e-9)
	assert_true(Gacha.rate5_at(soft, rules) > float(rules.base5))
	assert_true(Gacha.rate5_at(soft + 3, rules) > Gacha.rate5_at(soft + 2, rules))


func test_4star_guarantee_every_10() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var state := Gacha.new_state()
	var since := 0
	for i in 5000:
		var r := Gacha.roll("standard", state, rng)
		since = 0 if r.rarity >= 4 else since + 1
		assert_true(since < 10, "9 kindles without 4-star max")
		if since >= 10:
			return


func test_featured_guarantee_after_loss() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var state := Gacha.new_state()
	var feat: String = DataDB.banners()["radiant_dawn"]["featured"]["5"]
	var lost_last := false
	var fives := 0
	for i in 20000:
		var r := Gacha.roll("radiant_dawn", state, rng)
		if r.rarity != 5:
			continue
		fives += 1
		if lost_last:
			assert_eq(r.id, feat, "guaranteed featured after a loss")
		lost_last = r.id != feat
	assert_true(fives > 100)


func test_measured_rates_match_consolidated() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var state := Gacha.new_state()
	var n := 200000
	var c := {3: 0, 4: 0, 5: 0}
	for i in n:
		c[Gacha.roll("standard", state, rng).rarity] += 1
	var measured := float(c[5]) / n
	var expected := Gacha.consolidated_rate5()
	assert_near(measured, expected, expected * 0.08, "5-star rate")
	assert_true(float(c[4]) / n > float(DataDB.gacha_rules().base4), "4-star rate above base thanks to guarantee")


func test_results_come_from_pool() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var state := Gacha.new_state()
	var pool: Dictionary = DataDB.banners()["standard"]["pool"]
	for i in 2000:
		var r := Gacha.roll("standard", state, rng)
		assert_true(pool[str(r.rarity)].has(r.id), "%s in %d-star pool" % [r.id, r.rarity])
