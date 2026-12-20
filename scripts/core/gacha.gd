class_name Gacha
extends RefCounted
## Kindling (summon) rolls with pity. In-game currency only; there is no purchase code anywhere.
## Pity state per banner type: {"pity5": int, "pity4": int, "guaranteed": bool}


static func new_state() -> Dictionary:
	return {"pity5": 0, "pity4": 0, "guaranteed": false}


## 5-star chance for kindle number n (1-based count since the last 5-star).
static func rate5_at(n: int, rules: Dictionary = {}) -> float:
	if rules.is_empty():
		rules = DataDB.gacha_rules()
	if n >= int(rules.hard_pity):
		return 1.0
	var r := float(rules.base5)
	var soft := int(rules.soft_pity_start)
	if n >= soft:
		r += float(rules.soft_pity_step) * (n - soft + 1)
	return minf(r, 1.0)


## Chance that the NEXT kindle is a 5-star, given current pity.
static func next_rate5(state: Dictionary, rules: Dictionary = {}) -> float:
	return rate5_at(int(state.pity5) + 1, rules)


## Exact long-run 5-star rate including pity (1 / expected kindles per 5-star).
static func consolidated_rate5(rules: Dictionary = {}) -> float:
	if rules.is_empty():
		rules = DataDB.gacha_rules()
	var survive := 1.0
	var expected := 0.0
	for n in range(1, int(rules.hard_pity) + 1):
		expected += survive
		survive *= 1.0 - rate5_at(n, rules)
		if survive <= 0.0:
			break
	return 1.0 / expected


static func roll(banner_id: String, state: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var rules := DataDB.gacha_rules()
	var banner: Dictionary = DataDB.banners()[banner_id]
	var n5 := int(state.pity5) + 1
	var n4 := int(state.pity4) + 1
	var r := rng.randf()
	var p5 := rate5_at(n5, rules)
	var rarity := 3
	if r < p5:
		rarity = 5
	elif n4 >= int(rules.guarantee4) or r < p5 + float(rules.base4):
		rarity = 4
	var featured := false
	var pool: Array = banner["pool"][str(rarity)]
	var id: String = pool[rng.randi() % pool.size()]
	var feat: Dictionary = banner.get("featured", {})
	if rarity == 5:
		state.pity5 = 0
		state.pity4 = 0
		if feat.has("5"):
			if state.guaranteed or rng.randf() < float(rules.featured_chance):
				id = feat["5"]
				featured = true
				state.guaranteed = false
			else:
				var others := pool.filter(func(x): return x != feat["5"])
				id = others[rng.randi() % others.size()] if not others.is_empty() else feat["5"]
				state.guaranteed = true
	else:
		state.pity5 = n5
		if rarity == 4:
			state.pity4 = 0
			if feat.has("4") and rng.randf() < float(rules.featured4_chance):
				var f4: Array = feat["4"]
				id = f4[rng.randi() % f4.size()]
				featured = true
		else:
			state.pity4 = n4
	return {"id": id, "rarity": rarity, "featured": featured, "kindle_number": n5}
