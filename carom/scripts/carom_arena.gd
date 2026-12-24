class_name CaromArena
extends Node3D

## Carom arena root — provides spawn points and goal detection for the match controller.

const CaromAmbientParticlesScene := preload("res://carom/scripts/effects/carom_ambient_particles.gd")
const CAMERA_TRANSITION_SECONDS: float = 0.5
const TOP_DOWN_POSITION: Vector3 = Vector3(0.0, 20.0, 12.0)
const TOP_DOWN_ROTATION: Vector3 = Vector3(-90.0, 0.0, 0.0)
const ISOMETRIC_POSITION: Vector3 = Vector3(0.0, 16.0, 24.0)
const ISOMETRIC_ROTATION: Vector3 = Vector3(-45.0, 0.0, 0.0)

signal goal_scored(scoring_side: StringName, puck: CaromPuck)

## Flipped camera constants (joiner perspective — looking from the north end).
## Position stays the same (ortho camera framing); rotation adds 180° on Z to flip the view.
const TOP_DOWN_POSITION_FLIPPED: Vector3 = Vector3(0.0, 20.0, 12.0)
const TOP_DOWN_ROTATION_FLIPPED: Vector3 = Vector3(-90.0, 0.0, 180.0)

## Flipped isometric — camera on the north side looking south.
const ISOMETRIC_POSITION_FLIPPED: Vector3 = Vector3(0.0, 16.0, 0.0)
const ISOMETRIC_ROTATION_FLIPPED: Vector3 = Vector3(-45.0, 180.0, 0.0)

@export var arena_width: float = 20.0
@export var arena_depth: float = 12.0

var _goal_locked: bool = false
var _perspective_flipped: bool = false
var _camera_mode_tween: Tween = null
var _current_camera_mode: String = ""
var _launched: bool = false
var _prev_low_processor_mode: bool = false
var _low_processor_mode_overridden: bool = false

@onready var south_goal: Area3D = $SouthGoal
@onready var north_goal: Area3D = $NorthGoal
@onready var south_turret_spawn: Marker3D = $SpawnMarkers/SouthTurretSpawn
@onready var north_turret_spawn: Marker3D = $SpawnMarkers/NorthTurretSpawn
@onready var puck_spawn: Marker3D = $SpawnMarkers/PuckSpawn
@onready var puck_spawn_2: Marker3D = $SpawnMarkers/PuckSpawn2
@onready var _camera: Camera3D = $Camera3D


func _enter_tree() -> void:
	if not _low_processor_mode_overridden:
		_prev_low_processor_mode = OS.low_processor_usage_mode
		_low_processor_mode_overridden = true
	OS.low_processor_usage_mode = false


func _exit_tree() -> void:
	if _low_processor_mode_overridden:
		OS.low_processor_usage_mode = _prev_low_processor_mode
		_low_processor_mode_overridden = false


func _ready() -> void:
	_setup_ambient_particles()
	CaromSettings.ensure_loaded()
	set_camera_mode(CaromSettings.camera_mode, false)
	_apply_camera_safe_area()
	get_tree().root.size_changed.connect(_apply_camera_safe_area)
	_check_direct_cli_bot_launch.call_deferred()


## Start a new Carom match from a LaunchParams value.
## Called by CaromMenu (and CaromMenu._on_online_pressed) after the arena is
## added to the scene tree.  Replaces the carom_difficulty and carom_online metas.
func launch(params: LaunchParams) -> void:
	_launched = true
	if params.bot_config != null and params.bot_config.enabled:
		_switch_to_bot_mode(params.bot_config)
	elif params.online:
		_switch_to_online_mode()
	else:
		var match_ctrl := get_node_or_null("MatchController") as CaromMatchController
		if match_ctrl:
			match_ctrl.start_match(params.option_value)
		else:
			push_warning("CaromArena.launch(): MatchController node not found — match will not start.")


func _check_direct_cli_bot_launch() -> void:
	if _launched:
		return
	var bot_cfg := CaromBotConfig.from_cmdline()
	if bot_cfg.enabled:
		_launched = true
		_switch_to_bot_mode(bot_cfg)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		# F5: Toggle perspective flip (debug — test joiner view in single player)
		if key.keycode == KEY_F5:
			toggle_perspective_flip()
			print("[DEBUG] Perspective flipped: %s" % _perspective_flipped)
			get_viewport().set_input_as_handled()


func set_camera_mode(mode: String, animate: bool = true) -> void:
	if _camera == null:
		return

	var target_mode := CaromSettings.normalize_camera_mode(mode)
	_current_camera_mode = target_mode

	var target_position := TOP_DOWN_POSITION
	var target_rotation := TOP_DOWN_ROTATION
	if target_mode == CaromSettings.CAMERA_MODE_ISOMETRIC:
		target_position = ISOMETRIC_POSITION
		target_rotation = ISOMETRIC_ROTATION

	# Apply perspective flip if active (joiner sees from the opposite end)
	if _perspective_flipped:
		if target_mode == CaromSettings.CAMERA_MODE_ISOMETRIC:
			target_position = ISOMETRIC_POSITION_FLIPPED
			target_rotation = ISOMETRIC_ROTATION_FLIPPED
		else:
			target_position = TOP_DOWN_POSITION_FLIPPED
			target_rotation = TOP_DOWN_ROTATION_FLIPPED

	if is_instance_valid(_camera_mode_tween):
		_camera_mode_tween.kill()
		_camera_mode_tween = null

	if not animate:
		_camera.position = target_position
		_camera.rotation_degrees = target_rotation
		return

	_camera_mode_tween = create_tween()
	_camera_mode_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_camera_mode_tween.tween_property(_camera, "position", target_position, CAMERA_TRANSITION_SECONDS)
	_camera_mode_tween.parallel().tween_property(_camera, "rotation_degrees", target_rotation, CAMERA_TRANSITION_SECONDS)


## Flip the camera perspective so the viewer sees from the opposite end of the arena.
## Used in online multiplayer so the joiner always sees their turret at screen bottom.
func set_perspective_flipped(flipped: bool, animate: bool = false) -> void:
	_perspective_flipped = flipped
	# Re-apply current camera mode with the new flip state
	set_camera_mode(_current_camera_mode if _current_camera_mode != "" else CaromSettings.camera_mode, animate)


## Toggle perspective flip at runtime (debug shortcut).
func toggle_perspective_flip() -> void:
	set_perspective_flipped(not _perspective_flipped, true)


func _setup_ambient_particles() -> void:
	var ambient := CaromAmbientParticlesScene.new()
	ambient.name = "AmbientParticles"
	add_child(ambient)
	ambient.setup(arena_width, arena_depth)


## Adjust orthographic camera frustum offset so the playfield doesn't render
## behind the notch or home indicator. Uses frustum_offset to shift the visible
## area without moving the camera node itself.
func _apply_camera_safe_area() -> void:
	if _camera == null:
		return
	var insets := SafeAreaManager.get_insets()
	var viewport_h: float = ProjectSettings.get_setting("display/window/size/viewport_height", 844)
	var viewport_w: float = ProjectSettings.get_setting("display/window/size/viewport_width", 390)
	# Convert pixel insets to fraction of viewport.
	var top_frac: float = insets["top"] / viewport_h
	var bottom_frac: float = insets["bottom"] / viewport_h
	var left_frac: float = insets["left"] / viewport_w
	var right_frac: float = insets["right"] / viewport_w
	# Net vertical offset: push view down (positive Y in frustum) if top > bottom.
	var vert_offset: float = (top_frac - bottom_frac) * 0.5 * _camera.size
	# Net horizontal offset.
	var horiz_offset: float = (left_frac - right_frac) * 0.5 * _camera.size
	_camera.frustum_offset = Vector2(horiz_offset, vert_offset)
	# Increase camera size to add breathing room for the larger inset side.
	var inset_frac: float = maxf(top_frac + bottom_frac, left_frac + right_frac)
	var size := 26.0 * (1.0 + inset_frac)
	# Keep the original framing unless a goal would fall under the HUD.
	var height := get_viewport().get_visible_rect().size.y
	var margin := maxf(insets["top"], CaromHUD.scoreboard_inset(insets["bottom"])) + 5.0
	var goal_shape := $SouthGoal/CollisionShape3D.shape as BoxShape3D
	var goal_span := south_goal.position.z - north_goal.position.z + goal_shape.size.z
	if height > 2.0 * margin:
		size = maxf(size, goal_span * height / (height - 2.0 * margin))
	_camera.size = size


func reset_goal_lock() -> void:
	_goal_locked = false


func lock_goals() -> void:
	_goal_locked = true


func get_puck_spawn_positions() -> Array[Vector3]:
	return [puck_spawn.global_position, puck_spawn_2.global_position]


func get_puck_spawn_position() -> Vector3:
	# Legacy — returns midpoint for AI reference
	return (puck_spawn.global_position + puck_spawn_2.global_position) * 0.5


func get_turret_spawn_position(side: StringName) -> Vector3:
	if side == &"south":
		return south_turret_spawn.global_position
	return north_turret_spawn.global_position


func get_goal_targets() -> Array[Vector3]:
	return [south_goal.global_position, north_goal.global_position]


## Called by CaromMatchController when the sim reports a puck zone event.
## scoring_side is &"north" (AI scores) or &"south" (player scores).
func on_sim_puck_scored(puck: CaromPuck, scoring_side: StringName) -> void:
	if _goal_locked:
		return
	_goal_locked = true
	goal_scored.emit(scoring_side, puck)


## Replace the standard MatchController with the online multiplayer flow.
## Called from launch() when params.online is true.
func _switch_to_online_mode() -> void:
	# Remove the single-player match controller
	var match_ctrl := get_node_or_null("MatchController")
	if match_ctrl:
		match_ctrl.queue_free()

	# Add the online flow controller
	var flow := CaromOnlineFlow.new()
	flow.name = "OnlineFlow"
	add_child(flow)

	# Show the online menu for create/join selection
	var menu: CaromOnlineMenu = preload("res://carom/scenes/carom_online_menu.tscn").instantiate()
	menu.name = "OnlineMenu"
	var overlay_layer := get_node_or_null("HUD/OverlayLayer") as Control
	if overlay_layer:
		overlay_layer.add_child(menu)

	menu.room_create_requested.connect(func() -> void:
		menu.queue_free()
		flow.start_host()
	)
	menu.room_join_requested.connect(func(code: String) -> void:
		menu.queue_free()
		flow.start_join(code)
	)
	menu.matchmake_requested.connect(func() -> void:
		menu.queue_free()
		flow.start_matchmake()
	)
	menu.local_play_requested.connect(func() -> void:
		menu.queue_free()
		flow.start_local()
	)
	menu.bot_host_requested.connect(func(difficulty: int, force_relay: bool) -> void:
		menu.queue_free()
		flow.queue_free()
		var bot_cfg := CaromBotConfig.new()
		bot_cfg.enabled = true
		bot_cfg.mode = CaromBotConfig.MODE_HOST
		bot_cfg.difficulty = difficulty
		bot_cfg.force_relay = force_relay
		_switch_to_bot_mode(bot_cfg)
	)
	menu.bot_matchmake_requested.connect(func(difficulty: int, force_relay: bool) -> void:
		menu.queue_free()
		flow.queue_free()
		var bot_cfg := CaromBotConfig.new()
		bot_cfg.enabled = true
		bot_cfg.mode = CaromBotConfig.MODE_MATCHMAKE
		bot_cfg.difficulty = difficulty
		bot_cfg.force_relay = force_relay
		_switch_to_bot_mode(bot_cfg)
	)
	menu.play_vs_remote_bot_requested.connect(func(difficulty: int, force_relay: bool) -> void:
		menu.queue_free()
		flow.room_created.connect(func(code: String) -> void:
			var bot_cfg := CaromBotConfig.new()
			bot_cfg.enabled = true
			bot_cfg.mode = CaromBotConfig.MODE_JOIN
			bot_cfg.room_code = code
			bot_cfg.difficulty = difficulty
			bot_cfg.force_relay = force_relay
			bot_cfg.exit_on_disconnect = true
			if DebugFlags.signaling_url_override != "":
				bot_cfg.signaling_url = DebugFlags.signaling_url_override
			var pid := _spawn_side_by_side_bot(bot_cfg)
			if pid > 0:
				flow.track_spawned_bot_pid(pid)
		, CONNECT_ONE_SHOT)
		flow.start_host("", force_relay)
	)
	menu.play_vs_local_bot_requested.connect(func(difficulty: int) -> void:
		menu.queue_free()
		flow.start_host_local()
		var bot_cfg := CaromBotConfig.new()
		bot_cfg.enabled = true
		bot_cfg.mode = CaromBotConfig.MODE_LOCAL_JOIN
		bot_cfg.difficulty = difficulty
		bot_cfg.exit_on_disconnect = true
		var pid := _spawn_side_by_side_bot(bot_cfg)
		if pid > 0:
			flow.track_spawned_bot_pid(pid)
	)
	menu.cancelled.connect(func() -> void:
		menu.queue_free()
		SceneTransition.navigate(Scenes.CAROM_MENU)
	)


## Replace the single-player MatchController with a watchable multiplayer AI bot session.
func _switch_to_bot_mode(config: CaromBotConfig) -> void:
	var match_ctrl := get_node_or_null("MatchController")
	if match_ctrl:
		match_ctrl.queue_free()

	var session := CaromBotSession.new()
	session.name = "BotSession"
	add_child(session)
	session.start(config)


## Spawn a visible side-by-side desktop Godot window running Carom in bot mode.
func _spawn_side_by_side_bot(config: CaromBotConfig) -> int:
	var args := PackedStringArray()
	var project_dir := ProjectSettings.globalize_path("res://")
	if not OS.has_feature("standalone") and DirAccess.dir_exists_absolute(project_dir):
		args.append("--path")
		args.append(project_dir)

	if DisplayServer.get_name() != "headless":
		var screen_idx := DisplayServer.window_get_current_screen()
		var usable := DisplayServer.screen_get_usable_rect(screen_idx)
		var win_pos := DisplayServer.window_get_position()
		var win_size := DisplayServer.window_get_size()
		var target_x := win_pos.x + win_size.x + 24
		if target_x + win_size.x > usable.position.x + usable.size.x:
			target_x = maxi(usable.position.x, win_pos.x - win_size.x - 24)
		var target_y := clampi(win_pos.y, usable.position.y, usable.position.y + maxi(0, usable.size.y - win_size.y))
		args.append("--position")
		args.append("%d,%d" % [target_x, target_y])

	args.append("--")
	for bot_arg in config.to_cmdline_args():
		args.append(bot_arg)

	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid <= 0:
		push_warning("CaromArena: failed to spawn side-by-side bot process")
	else:
		print("[CaromArena] Spawned side-by-side bot process (pid=%d, mode=%s)" % [pid, config.mode])
	return pid
