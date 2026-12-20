extends Node
## Autoload "Game": holds the player profile and moves between screens.

var profile: PlayerProfile
var rng := RandomNumberGenerator.new()
var selected_stage := ""
var last_result: Dictionary = {}


func _ready() -> void:
	rng.randomize()
	profile = PlayerProfile.load_or_new()


func save() -> void:
	profile.save()


func today() -> String:
	return Time.get_date_string_from_system()


func goto(scene_path: String) -> void:
	get_tree().call_deferred("change_scene_to_file", scene_path)
