extends Node
## Thin app-level scene transitions (Arch §5). Match systems stay scene-local — not here.

const MAIN_SCENE := "res://scenes/main/main.tscn"
const MATCH_SCENE := "res://scenes/match/match.tscn"

## Consumed once by MatchController after load (menu → training drill).
var pending_training: bool = false


func should_boot_match_directly() -> bool:
	## Headless / capture paths need Match as current_scene (smoke, screenshots).
	var args := OS.get_cmdline_user_args()
	for flag in [
		"--smoke",
		"--screenshot",
		"--screenshot-demo",
		"--screenshot-steps",
		"--screenshot-phase3",
		"--screenshot-phase4",
		"--screenshot-phase5",
		"--screenshot-camera-feel",
		"--screenshot-arena",
		"--screenshot-kits",
	]:
		if flag in args:
			return true
	return false


func go_to_match(start_training: bool = false) -> void:
	pending_training = start_training
	get_tree().change_scene_to_file(MATCH_SCENE)


func go_to_main() -> void:
	## Free match tree via change_scene; clear match-transient MetaMode only.
	pending_training = false
	if MetaMode.play_mode == MetaMode.PlayMode.TRAINING:
		MetaMode.play_mode = MetaMode.PlayMode.FRIENDLY
		MetaMode.training_shots = 0
		MetaMode.training_goals = 0
	get_tree().change_scene_to_file(MAIN_SCENE)


func consume_pending_training() -> bool:
	var v := pending_training
	pending_training = false
	return v
