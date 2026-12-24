class_name CaromMenu
extends GameMenu

## Carom menu — config-driven via assets/menu/carom_menu.tres
##
## Carom has no save support and uses a NewGameButton.
## The online button launches the arena in online mode by passing
## LaunchParams(online=true) to CaromArena.launch().

func _init() -> void:
	config = preload("res://assets/menu/carom_menu.tres")


func _on_menu_ready() -> void:
	super._on_menu_ready()
	%OnlineButton.pressed.connect(_on_online_pressed)


func _on_online_pressed() -> void:
	var params := LaunchParams.new()
	params.online = true
	SceneTransition.navigate(config.game_scene_path, func(arena_scene: Node) -> void:
		arena_scene.launch(params)
	)
