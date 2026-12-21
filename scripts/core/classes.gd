class_name Classes
extends RefCounted
## Classes (data/classes.json): name, role, description, color, and skills learned by level.


static func info(cls: String) -> Dictionary:
	return DataDB.load_json("classes.json").get("classes", {}).get(cls, {})


static func display_name(cls: String) -> String:
	return info(cls).get("name", cls.capitalize())


static func role(cls: String) -> String:
	return info(cls).get("role", "")


static func color(cls: String) -> Color:
	return Color(info(cls).get("color", "#ffffff"))


## "Vanguard · Tank"
static func badge(cls: String) -> String:
	var r := role(cls)
	return display_name(cls) + (" · " + r if r != "" else "")


## [{level, skill}], sorted by level.
static func unlocks(cls: String) -> Array:
	return info(cls).get("unlocks", [])


## Class skills a Lantern of this class knows at this level.
static func skills_at(cls: String, level: int) -> Array:
	var out := []
	for u in unlocks(cls):
		if level >= int(u.level):
			out.append(String(u.skill))
	return out
