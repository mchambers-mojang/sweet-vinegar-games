class_name HowToPlay
extends Node

## Shows a "How to Play" dialog for each game mode.
## Usage: HowToPlay.show_for(parent, game_mode, game_id)

const HELP_DIR := "res://assets/help/"


static func _load_help(game_mode: String) -> HelpContent:
	var path := HELP_DIR + game_mode + "_help.tres"
	if not ResourceLoader.exists(path):
		return null
	return ResourceLoader.load(path) as HelpContent


static func show_for(parent: Node, game_mode: String, game_id: String) -> void:
	var content := _load_help(game_mode)
	if content == null or content.body.is_empty():
		return
	var dialog := GameDialog.new()
	dialog.setup(parent, game_id, "How to Play", "Got it", content.title)
	dialog.add_section("", content.body)
	if MicroTutorial.is_supported(game_id):
		dialog.add_action("Interactive guide (3 moves)", &"interactive_guide")
		dialog.custom_action.connect(func(action: StringName) -> void:
			if action == &"interactive_guide":
				dialog.hide()
				dialog.queue_free()
				MicroTutorial.present(parent, game_id, Callable(), true, null, game_mode)
		)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.present()
