extends Node
## Autoload "Game": holds the player profile, the current labyrinth dive, and moves between screens.

var profile: PlayerProfile
var rng := RandomNumberGenerator.new()
var selected_stage := ""
var selected_char := ""      # talents screen
var last_result: Dictionary = {}
var lab: Labyrinth = null
## Set before switching to the battle scene for a labyrinth fight:
## {enemies: [{id, level}], foe: index or -1, seed: int, floor: id}
var pending_encounter: Dictionary = {}
var full_auto := false      # battle: AI plays your Lanterns too (kept between fights)
var battle_speed := 1       # battle animation speed: 1, 2 or 3


func _ready() -> void:
	rng.randomize()
	profile = PlayerProfile.load_or_new()


func save() -> void:
	profile.save()


func today() -> String:
	return Time.get_date_string_from_system()


func goto(scene_path: String) -> void:
	get_tree().call_deferred("change_scene_to_file", scene_path)


# ---------------------------------------------------------------- labyrinth

## Current floor, rebuilt from the save if needed (e.g. after reloading the page).
func lab_resume() -> Labyrinth:
	var ex := profile.expedition
	if ex.is_empty():
		return null
	if lab != null and lab.floor_id == ex.floor:
		return lab
	lab = Labyrinth.create(ex.floor)
	if ex.has("pos"):
		lab.pos = Vector2i(int(ex.pos[0]), int(ex.pos[1]))
		lab.facing = int(ex.get("facing", 2))
	lab.danger = int(ex.get("danger", 0))
	lab.ward = int(ex.get("ward", 0))
	var foes: Dictionary = ex.get("foes", {})
	if foes.has(ex.floor):
		lab.load_foe_state(foes[ex.floor])
	return lab


func lab_save_state() -> void:
	if lab == null or profile.expedition.is_empty():
		return
	var ex := profile.expedition
	ex["floor"] = lab.floor_id
	ex["pos"] = [lab.pos.x, lab.pos.y]
	ex["facing"] = lab.facing
	ex["danger"] = lab.danger
	ex["ward"] = lab.ward
	var foes: Dictionary = ex.get("foes", {})
	foes[lab.floor_id] = lab.foe_state()
	ex["foes"] = foes
	save()


## Enter a floor, arriving on the given tile ("S", "<" or ">").
func lab_enter_floor(floor_id: String, arrive_on: String) -> void:
	if lab != null:
		lab_save_state()
	lab = Labyrinth.create(floor_id)
	var p := lab.find_tile(arrive_on)
	if p.x >= 0:
		lab.pos = p
		lab.facing = lab.first_open_facing(p)
	var foes: Dictionary = profile.expedition.get("foes", {})
	if foes.has(floor_id):
		lab.load_foe_state(foes[floor_id])
	profile.expedition["floor"] = floor_id
	profile.reach_floor(floor_id)
	profile.mark_explored(floor_id, lab.pos)
	lab_save_state()


func start_dive(floor_id: String) -> void:
	profile.start_dive(floor_id)
	lab = null
	var has_exit := Labyrinth.create(floor_id).find_tile("S").x >= 0
	lab_enter_floor(floor_id, "S" if has_exit else "<")


## Ends the dive in the town above the current floor.
func end_dive(success: bool) -> Dictionary:
	var floor_id: String = profile.expedition.get("floor", "")
	var haul := profile.end_dive(success)
	var t := Towns.of_floor(floor_id)
	if t != "" and profile.towns.has(t):
		profile.town = t
	lab = null
	save()
	return haul


## Walked down the last floor's stairs into the next town: the dive ends there.
func reach_town(tid: String) -> Dictionary:
	var res := profile.end_dive(true)
	res["first_time"] = profile.unlock_town(tid)
	lab = null
	save()
	return res
