class_name Gear
extends RefCounted
## Equipment (data/gear.json). A Lantern's gear is stored as {slot: item_id}.


static func cfg() -> Dictionary:
	return DataDB.load_json("gear.json")


static func items() -> Dictionary:
	return cfg().get("items", {})


static func item(id: String) -> Dictionary:
	return items().get(id, {})


static func slots() -> Array:
	return cfg().get("slots", ["weapon", "armor", "charm"])


static func can_wear(cls: String, id: String) -> bool:
	var d := item(id)
	if d.is_empty():
		return false
	var c: Array = d.get("classes", [])
	return c.is_empty() or c.has(cls)


## Sum of stats of the equipped items: {key: total}
static func effects(equipped: Dictionary) -> Dictionary:
	var out := {}
	for slot in equipped:
		var d := item(String(equipped[slot]))
		for k in d.get("stats", {}):
			out[k] = out.get(k, 0) + int(d.stats[k])
	return out


## Common gear sold at the Market. towns: unlocked towns (items with a "town" need it); [] = all.
static func shop_list(towns: Array = []) -> Array:
	var out := []
	for id in items():
		var d: Dictionary = items()[id]
		if d.get("rarity", "") == "common" and d.has("price") and (towns.is_empty() or towns.has(d.get("town", Towns.first()))):
			out.append(id)
	return out


static func sell_price(id: String) -> int:
	var d := item(id)
	return int(round(float(d.get("value", d.get("price", 0))) * float(cfg().get("sell_fraction", 0.25))))


static func rarity_color(id: String) -> Color:
	var r: Dictionary = cfg().get("rarities", {}).get(item(id).get("rarity", "common"), {})
	return Color.from_string(r.get("color", "#ffffff"), Color.WHITE)


static func rarity_name(id: String) -> String:
	var r: Dictionary = cfg().get("rarities", {}).get(item(id).get("rarity", "common"), {})
	return r.get("name", "")


static func display_name(id: String) -> String:
	return item(id).get("name", id)


## "Hollow Longbow (Rare weapon, Marksman): +7 power, +1 range"
static func describe(id: String) -> String:
	var d := item(id)
	var who := ""
	if not d.get("classes", []).is_empty():
		who = ", " + "/".join(d.classes.map(func(c): return String(c).capitalize()))
	var kind := "Relic" if d.get("slot", "") == "relic" else "%s %s" % [rarity_name(id), d.get("slot", "")]
	return "%s (%s%s): %s" % [d.get("name", id), kind, who, Talents.describe_effects(d.get("stats", {}))]
