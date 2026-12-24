extends GameMenu

## Blockudoku main menu — config-driven via assets/menu/blockudoku_menu.tres
##
## Shape and rotation preferences remain owned by Settings.

func _init() -> void:
	config = preload("res://assets/menu/blockudoku_menu.tres")


func _on_menu_ready() -> void:
	super._on_menu_ready()
	%ShapesButton.pressed.connect(func() -> void:
		_open_settings(func(screen: Node) -> void: screen.open_game_options(config.game_id))
	)

