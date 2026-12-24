extends GutTest

const ArenaScene := preload("res://carom/scenes/carom_arena.tscn")
const _SETTINGS_PATH := "user://carom_settings.cfg"


func after_each() -> void:
	if FileAccess.file_exists(_SETTINGS_PATH):
		DirAccess.remove_absolute(_SETTINGS_PATH)
	CaromSettings._loaded = false
	CaromSettings.aim_mode = CaromSettings.AimMode.DRAG
	CaromSettings.reload_button_side = CaromSettings.ReloadButtonSide.RIGHT
	CaromSettings.camera_mode = CaromSettings.CAMERA_MODE_TOP_DOWN


func test_camera_mode_persists_in_carom_settings() -> void:
	CaromSettings._loaded = true
	CaromSettings.camera_mode = CaromSettings.CAMERA_MODE_ISOMETRIC
	CaromSettings.save()

	CaromSettings.camera_mode = CaromSettings.CAMERA_MODE_TOP_DOWN
	CaromSettings._loaded = false
	CaromSettings.ensure_loaded()

	assert_eq(CaromSettings.camera_mode, CaromSettings.CAMERA_MODE_ISOMETRIC)


func test_arena_applies_camera_modes_without_animation() -> void:
	CaromSettings._loaded = true
	CaromSettings.camera_mode = CaromSettings.CAMERA_MODE_TOP_DOWN
	var arena := ArenaScene.instantiate() as CaromArena
	add_child_autofree(arena)

	var camera := arena.get_node("Camera3D") as Camera3D
	assert_not_null(camera)

	arena.set_camera_mode("isometric", false)
	assert_eq(camera.position, CaromArena.ISOMETRIC_POSITION)
	assert_eq(camera.rotation_degrees, CaromArena.ISOMETRIC_ROTATION)

	arena.set_camera_mode("top_down", false)
	assert_eq(camera.position, CaromArena.TOP_DOWN_POSITION)
	assert_eq(camera.rotation_degrees, CaromArena.TOP_DOWN_ROTATION)


func test_scoreboard_clears_both_goal_lines_and_home_indicator() -> void:
	var saved := SafeAreaManager._safe_insets
	SafeAreaManager._safe_insets = Rect2i(16, 59, 16, 34)
	var arena := ArenaScene.instantiate() as CaromArena
	add_child_autofree(arena)
	var camera := arena.get_node("Camera3D") as Camera3D
	var hud := arena.get_node("%HUDController") as CaromHUD
	hud.update_timer(0, true)
	await get_tree().process_frame
	await get_tree().process_frame
	SafeAreaManager._safe_insets = saved

	var board := hud._scoreboard.get_global_rect()
	var screen := arena.get_viewport().get_visible_rect()
	assert_lte(board.end.y, screen.end.y - 34.0)
	assert_true(screen.encloses(board))
	var half_depth := (arena.get_node("SouthGoal/CollisionShape3D").shape as BoxShape3D).size.z * 0.5
	for flipped in [false, true]:
		arena.set_perspective_flipped(flipped)
		for goal in arena.get_goal_targets():
			for dz in [-half_depth, half_depth]:
				var y := camera.unproject_position(goal + Vector3.BACK * dz).y
				assert_lt(y, board.position.y)
				assert_gt(y, 59.0)


func test_project_enables_low_processor_mode() -> void:
	assert_true(bool(ProjectSettings.get_setting("application/run/low_processor_mode", false)),
			"project.godot should enable low_processor_mode for idle puzzle screens")


func test_carom_arena_disables_and_restores_low_processor_mode() -> void:
	var original := OS.low_processor_usage_mode

	OS.low_processor_usage_mode = true
	var arena := ArenaScene.instantiate() as CaromArena
	add_child(arena)
	assert_false(OS.low_processor_usage_mode,
			"Active CaromArena must disable low_processor_usage_mode for smooth 3D gameplay")
	remove_child(arena)
	assert_true(OS.low_processor_usage_mode,
			"Leaving CaromArena must restore prior low_processor_usage_mode=true")
	arena.free()

	OS.low_processor_usage_mode = false
	var arena2 := ArenaScene.instantiate() as CaromArena
	add_child(arena2)
	assert_false(OS.low_processor_usage_mode)
	remove_child(arena2)
	assert_false(OS.low_processor_usage_mode,
			"Leaving CaromArena must restore prior low_processor_usage_mode=false")
	arena2.free()

	OS.low_processor_usage_mode = original
