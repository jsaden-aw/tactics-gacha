class_name Towns
extends RefCounted
## Towns (data/towns.json): each has labyrinth floors below it and Kindle banners.


static func cfg() -> Dictionary:
	return DataDB.load_json("towns.json")


static func order() -> Array:
	return cfg().get("order", [])


static func town(id: String) -> Dictionary:
	return cfg().get("towns", {}).get(id, {})


static func first() -> String:
	return String(order()[0]) if not order().is_empty() else ""


## The town a labyrinth floor belongs to ("" if none).
static func of_floor(floor_id: String) -> String:
	for tid in order():
		if town(tid).get("floors", []).has(floor_id):
			return tid
	return ""


## Town that owns a banner ("" = always available).
static func of_banner(banner_id: String) -> String:
	for tid in order():
		if town(tid).get("banners", []).has(banner_id):
			return tid
	return ""


static func display_name(id: String) -> String:
	return town(id).get("name", id)


## Every Lantern that can be kindled from a town's banners.
static func roster(tid: String) -> Array:
	var out := []
	for bid in town(tid).get("banners", []):
		var pool: Dictionary = DataDB.load_json("banners.json").get("banners", {}).get(bid, {}).get("pool", {})
		for r in pool:
			for id in pool[r]:
				if not out.has(id):
					out.append(id)
	return out


## Town whose banners offer this Lantern ("" if none).
static func of_character(id: String) -> String:
	for tid in order():
		if roster(tid).has(id):
			return tid
	return ""
