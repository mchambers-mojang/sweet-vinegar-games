extends Node

## Debug-only overlay flags and dev keyboard shortcuts

signal settings_changed

## Optional override for unit-test isolation; defaults to the PlatformSettings autoload.
var settings_store: Object = null

var debug_show_fps: bool = true
var debug_show_touch_points: bool = true
var debug_show_safe_area: bool = true
var debug_show_scene_name: bool = true
var debug_show_memory: bool = true
var debug_show_analytics_tail: bool = true
var debug_show_grid_coordinates: bool = true
var debug_fire_screen_shake: bool = false

## Override signaling server URL for local development (empty = use default).
var signaling_url_override: String = ""


func _ready() -> void:
	load_settings()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		# Ctrl+Shift+R: reload current scene (note: script changes require F5 restart)
		if key.keycode == KEY_R and key.ctrl_pressed and key.shift_pressed:
			print("Reloading current scene...")
			get_tree().reload_current_scene()
			get_viewport().set_input_as_handled()
		# Ctrl+Shift+C: copy latest crash report for easy sharing
		elif key.keycode == KEY_C and key.ctrl_pressed and key.shift_pressed:
			if CrashCollector.copy_latest_report_to_clipboard():
				print("Copied latest crash report to clipboard")
			else:
				print("No crash report found to copy")
			get_viewport().set_input_as_handled()


func save_settings() -> void:
	var store := _get_settings_store()
	if store != null:
		store.write_section("debug", {
			"show_fps": debug_show_fps,
			"show_touch_points": debug_show_touch_points,
			"show_safe_area": debug_show_safe_area,
			"show_scene_name": debug_show_scene_name,
			"show_memory": debug_show_memory,
			"show_analytics_tail": debug_show_analytics_tail,
			"show_grid_coordinates": debug_show_grid_coordinates,
			"fire_screen_shake": debug_fire_screen_shake,
		})
	settings_changed.emit()


func load_settings() -> void:
	var store := _get_settings_store()
	if store == null:
		return
	var values: Dictionary = store.read_section("debug", {
		"show_fps": debug_show_fps,
		"show_touch_points": debug_show_touch_points,
		"show_safe_area": debug_show_safe_area,
		"show_scene_name": debug_show_scene_name,
		"show_memory": debug_show_memory,
		"show_analytics_tail": debug_show_analytics_tail,
		"show_grid_coordinates": debug_show_grid_coordinates,
		"fire_screen_shake": debug_fire_screen_shake,
	})
	debug_show_fps = values["show_fps"]
	debug_show_touch_points = values["show_touch_points"]
	debug_show_safe_area = values["show_safe_area"]
	debug_show_scene_name = values["show_scene_name"]
	debug_show_memory = values["show_memory"]
	debug_show_analytics_tail = values["show_analytics_tail"]
	debug_show_grid_coordinates = values["show_grid_coordinates"]
	debug_fire_screen_shake = values["fire_screen_shake"]


func _get_settings_store() -> Object:
	if settings_store != null:
		return settings_store
	return PlatformSettings
