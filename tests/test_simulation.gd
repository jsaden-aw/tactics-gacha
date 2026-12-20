extends TestCase
## Full AI-vs-AI fights: they must finish and be deterministic for a given seed.


func _party(level: int) -> Array:
	return [{"id": "brakka_stoneheart", "level": level}, {"id": "corvin_ashby", "level": level},
		{"id": "mira_flint", "level": level}, {"id": "odo_brine", "level": level}]


func test_every_stage_finishes() -> void:
	for sid in DataDB.stage_order():
		var lvl := int(DataDB.stages()[sid].recommended_level) + 1
		var b := Battle.from_stage(sid, _party(lvl), 99)
		var r := BattleAI.auto_battle(b, 40)
		assert_true(b.finished, "%s finished within 40 rounds (round %d)" % [sid, r.rounds])
		assert_true(r.actions > 5, "%s units actually acted" % sid)


func test_deterministic_with_seed() -> void:
	var a := BattleAI.auto_battle(Battle.from_stage("ferry_ruins", _party(2), 1234))
	var b := BattleAI.auto_battle(Battle.from_stage("ferry_ruins", _party(2), 1234))
	assert_eq(a, b)
