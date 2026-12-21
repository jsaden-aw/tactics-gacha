class_name Terrain
extends RefCounted
## Special battle tiles (data/terrain.json).


static func cfg() -> Dictionary:
	return DataDB.load_json("terrain.json")


static func info(id: String) -> Dictionary:
	return cfg().get("types", {}).get(id, {})


static func val(id: String, key: String) -> float:
	return float(info(id).get(key, 0)) if id != "" else 0.0


## "Mire (hazard): -2 MP at turn start."
static func describe(id: String) -> String:
	var t := info(id)
	if t.is_empty():
		return ""
	return "%s (%s): %s" % [t.get("name", id), "blessing" if t.get("good", false) else "hazard", t.get("desc", "")]


## Picks feature tiles for a battle map: {Vector2i: type id}. exclude = spawn tiles.
static func scatter(grid: BattleGrid, exclude: Array, rng: RandomNumberGenerator) -> Dictionary:
	var c := cfg()
	var types: Dictionary = c.get("types", {})
	if types.is_empty():
		return {}
	var cnt: Array = c.get("count", [0, 0])
	var free: Array = grid.all_tiles().filter(func(p): return not exclude.has(p))
	var n := mini(rng.randi_range(int(cnt[0]), int(cnt[1])), free.size())
	var total := 0.0
	for id in types:
		total += float(types[id].get("weight", 1))
	var out := {}
	for i in n:
		var p: Vector2i = free.pop_at(rng.randi_range(0, free.size() - 1))
		var roll := rng.randf() * total
		for id in types:
			roll -= float(types[id].get("weight", 1))
			if roll <= 0.0:
				out[p] = String(id)
				break
		if not out.has(p):
			out[p] = String(types.keys()[0])
	return out
