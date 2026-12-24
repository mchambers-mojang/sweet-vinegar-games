extends Node

## Platform settings — timer, sound, haptic, and effects.
## Also owns section persistence for user://settings.cfg so platform modules
## share a single settings store rather than reading/writing ConfigFile directly.
## Theme mode (dark/light/neon/custom) is owned by ThemePalette — access via AppTheme.palette.

signal settings_changed

const DEFAULT_SAVE_PATH := "user://settings.cfg"

var save_path: String = DEFAULT_SAVE_PATH

## Display settings
var _show_timer: bool = true

## Feedback settings
var _sound_enabled: bool = false
var _haptic_enabled: bool = true
var _screen_shake_enabled: bool = true
var _shockwave_enabled: bool = true
var _particle_effects_enabled: bool = true
var _touch_ripples_enabled: bool = true

var show_timer: bool:
	get:
		return _show_timer
	set(value):
		_show_timer = value

var sound_enabled: bool:
	get:
		return _sound_enabled
	set(value):
		_sound_enabled = value

var haptic_enabled: bool:
	get:
		return _haptic_enabled
	set(value):
		_haptic_enabled = value

var screen_shake_enabled: bool:
	get:
		return _screen_shake_enabled
	set(value):
		_screen_shake_enabled = value

var shockwave_enabled: bool:
	get:
		return _shockwave_enabled
	set(value):
		_shockwave_enabled = value

var particle_effects_enabled: bool:
	get:
		return _particle_effects_enabled
	set(value):
		_particle_effects_enabled = value

var touch_ripples_enabled: bool:
	get:
		return _touch_ripples_enabled
	set(value):
		_touch_ripples_enabled = value


func _ready() -> void:
	load_settings()
	# Ensure window is resizable on desktop
	if not OS.has_feature("mobile"):
		get_window().unresizable = false


func save_settings() -> void:
	var previous := _snapshot()
	var config := ConfigFile.new()
	config.load(save_path)
	_save_to_config(config)
	_save_config(config)
	settings_changed.emit()

	var current := _snapshot()
	for key in current.keys():
		if previous.get(key) != current.get(key):
			if is_instance_valid(AnalyticsManager):
				AnalyticsManager.log_event("setting_changed", {
					"setting": key,
					"value": current[key],
				})


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(save_path) != OK:
		return
	_load_from_config(config)


## Read all persisted keys from `section`, filled in with any missing `defaults`.
func read_section(section: String, defaults: Dictionary = {}) -> Dictionary:
	var result: Dictionary = defaults.duplicate(true)
	var config := ConfigFile.new()
	if config.load(save_path) != OK:
		return result
	if config.has_section(section):
		for key in config.get_section_keys(section):
			result[key] = config.get_value(section, key)
	return result


## Write every key/value pair in `values` into `section`, preserving other sections and keys.
func write_section(section: String, values: Dictionary) -> void:
	var config := ConfigFile.new()
	config.load(save_path)
	for key in values.keys():
		config.set_value(section, str(key), values[key])
	_save_config(config)


## Read a single value from `section`/`key`, returning `default` if absent.
func get_section_value(section: String, key: String, default: Variant = null) -> Variant:
	var config := ConfigFile.new()
	if config.load(save_path) != OK:
		return default
	return config.get_value(section, key, default)


## Write a single value into `section`/`key`, preserving all other sections and keys.
func set_section_value(section: String, key: String, value: Variant) -> Error:
	var config := ConfigFile.new()
	var error := config.load(save_path)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		push_error("Cannot update settings: %s" % error_string(error))
		return error
	config.set_value(section, key, value)
	return _save_config(config)


func _save_config(config: ConfigFile) -> Error:
	var dir_path := save_path.get_base_dir()
	if not dir_path.is_empty() and dir_path != "user://" and not DirAccess.dir_exists_absolute(dir_path):
		DirAccess.make_dir_recursive_absolute(dir_path)
	var error := config.save(save_path)
	if error != OK:
		push_error("Cannot save settings: %s" % error_string(error))
	return error


func _save_to_config(config: ConfigFile) -> void:
	config.set_value("display", "show_timer", _show_timer)
	config.set_value("feedback", "sound_enabled", _sound_enabled)
	config.set_value("feedback", "haptic_enabled", _haptic_enabled)
	config.set_value("effects", "screen_shake", _screen_shake_enabled)
	config.set_value("effects", "shockwave", _shockwave_enabled)
	config.set_value("effects", "particles", _particle_effects_enabled)
	config.set_value("effects", "touch_ripples", _touch_ripples_enabled)


func _load_from_config(config: ConfigFile) -> void:
	show_timer = config.get_value("display", "show_timer", _show_timer)
	sound_enabled = config.get_value("feedback", "sound_enabled", _sound_enabled)
	haptic_enabled = config.get_value("feedback", "haptic_enabled", _haptic_enabled)
	screen_shake_enabled = config.get_value("effects", "screen_shake", _screen_shake_enabled)
	shockwave_enabled = config.get_value("effects", "shockwave", _shockwave_enabled)
	particle_effects_enabled = config.get_value("effects", "particles", _particle_effects_enabled)
	# Older settings used the particle switch for drag feedback too.
	touch_ripples_enabled = config.get_value("effects", "touch_ripples", particle_effects_enabled)


func _snapshot() -> Dictionary:
	return {
		"show_timer": show_timer,
		"sound_enabled": sound_enabled,
		"haptic_enabled": haptic_enabled,
		"screen_shake_enabled": screen_shake_enabled,
		"shockwave_enabled": shockwave_enabled,
		"particle_effects_enabled": particle_effects_enabled,
		"touch_ripples_enabled": touch_ripples_enabled,
	}
