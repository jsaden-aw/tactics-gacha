class_name DataDB
extends RefCounted
## Loads and caches the JSON files in res://data. All game numbers live there.

const DATA_DIR := "res://data/"

static var _cache: Dictionary = {}


static func load_json(file_name: String) -> Dictionary:
	if _cache.has(file_name):
		return _cache[file_name]
	var path := DATA_DIR + file_name
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("DataDB: cannot open %s" % path)
		return {}
	var json := JSON.new()
	var err := json.parse(f.get_as_text())
	if err != OK:
		push_error("DataDB: %s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	var data: Dictionary = json.data
	_cache[file_name] = data
	return data


static func clear_cache() -> void:
	_cache.clear()


static func config() -> Dictionary:
	return load_json("config.json")


static func combat_cfg() -> Dictionary:
	return config().get("combat", {})


static func characters() -> Dictionary:
	return load_json("characters.json").get("characters", {})


static func enemies() -> Dictionary:
	return load_json("enemies.json").get("enemies", {})


static func skills() -> Dictionary:
	return load_json("skills.json").get("skills", {})


static func stages() -> Dictionary:
	return load_json("stages.json").get("stages", {})


static func stage_order() -> Array:
	return load_json("stages.json").get("order", [])


static func banners() -> Dictionary:
	return load_json("banners.json").get("banners", {})


static func gacha_rules() -> Dictionary:
	return load_json("banners.json").get("rules", {})


static func unit_def(id: String) -> Dictionary:
	if characters().has(id):
		return characters()[id]
	return enemies().get(id, {})


static func skill(id: String) -> Dictionary:
	return skills().get(id, {})
