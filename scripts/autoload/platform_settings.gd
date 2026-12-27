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
var pause_on_app_switch := false
var precision_lens_enabled := false
var mirror_controls := false

## Feedback settings
var _sound_enabled: bool = false
var quiet_sounds := false
var _sfx_volume: float = 1.0
var _haptic_enabled: bool = true
var _screen_shake_enabled: bool = true
var _shockwave_enabled: bool = true
var _particle_effects_enabled: bool = true
var _touch_ripples_enabled: bool = true
var _reduce_motion_saved_effects: Dictionary = {}

const _MOTION_EFFECT_KEYS := ["screen_shake", "shockwave", "particles", "touch_ripples"]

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

var sfx_volume: float:
	get:
		return _sfx_volume
	set(value):
		if is_nan(value):
			_sfx_volume = 1.0
		else:
			_sfx_volume = clampf(value, 0.0, 1.0)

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
		if value:
			_reduce_motion_saved_effects.clear()

var shockwave_enabled: bool:
	get:
		return _shockwave_enabled
	set(value):
		_shockwave_enabled = value
		if value:
			_reduce_motion_saved_effects.clear()

var particle_effects_enabled: bool:
	get:
		return _particle_effects_enabled
	set(value):
		_particle_effects_enabled = value
		if value:
			_reduce_motion_saved_effects.clear()

var touch_ripples_enabled: bool:
	get:
		return _touch_ripples_enabled
	set(value):
		_touch_ripples_enabled = value
		if value:
			_reduce_motion_saved_effects.clear()

var reduce_motion: bool:
	get:
		return not (
			_screen_shake_enabled
			or _shockwave_enabled
			or _particle_effects_enabled
			or _touch_ripples_enabled
		)
	set(value):
		set_reduce_motion(value)


func set_reduce_motion(enabled: bool) -> void:
	if enabled:
		if reduce_motion:
			return
		_reduce_motion_saved_effects = {
			"screen_shake": _screen_shake_enabled,
			"shockwave": _shockwave_enabled,
			"particles": _particle_effects_enabled,
			"touch_ripples": _touch_ripples_enabled,
		}
		_screen_shake_enabled = false
		_shockwave_enabled = false
		_particle_effects_enabled = false
		_touch_ripples_enabled = false
		return

	if not reduce_motion:
		_reduce_motion_saved_effects.clear()
		return

	if _has_restorable_motion_effects():
		_screen_shake_enabled = bool(_reduce_motion_saved_effects.get("screen_shake", true))
		_shockwave_enabled = bool(_reduce_motion_saved_effects.get("shockwave", true))
		_particle_effects_enabled = bool(_reduce_motion_saved_effects.get("particles", true))
		_touch_ripples_enabled = bool(_reduce_motion_saved_effects.get("touch_ripples", true))
	else:
		_screen_shake_enabled = true
		_shockwave_enabled = true
		_particle_effects_enabled = true
		_touch_ripples_enabled = true
	_reduce_motion_saved_effects.clear()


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
func write_section(section: String, values: Dictionary) -> Error:
	var config := ConfigFile.new()
	var error := config.load(save_path)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		push_error("Cannot update settings: %s" % error_string(error))
		return error
	for key in values.keys():
		config.set_value(section, str(key), values[key])
	return _save_config(config)


## Read a single value from `section`/`key`, returning `default` if absent.
func get_section_value(section: String, key: String, default: Variant = null) -> Variant:
	var config := ConfigFile.new()
	if config.load(save_path) != OK:
		return default
	return config.get_value(section, key, default)


## Write a single value into `section`/`key`, preserving all other sections and keys.
func set_section_value(section: String, key: String, value: Variant) -> Error:
	return write_section(section, {key: value})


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
	config.set_value("display", "pause_on_app_switch", pause_on_app_switch)
	config.set_value("display", "precision_lens", precision_lens_enabled)
	config.set_value("display", "mirror_controls", mirror_controls)
	config.set_value("feedback", "sound_enabled", _sound_enabled)
	config.set_value("feedback", "quiet_sounds", quiet_sounds)
	config.set_value("feedback", "sfx_volume", _sfx_volume)
	config.set_value("feedback", "haptic_enabled", _haptic_enabled)
	config.set_value("effects", "screen_shake", _screen_shake_enabled)
	config.set_value("effects", "shockwave", _shockwave_enabled)
	config.set_value("effects", "particles", _particle_effects_enabled)
	config.set_value("effects", "touch_ripples", _touch_ripples_enabled)
	config.set_value("effects", "reduce_motion", reduce_motion)
	config.set_value("effects", "reduce_motion_previous", _reduce_motion_saved_effects.duplicate())


func _load_from_config(config: ConfigFile) -> void:
	show_timer = config.get_value("display", "show_timer", _show_timer)
	var pause: Variant = config.get_value("display", "pause_on_app_switch", false)
	pause_on_app_switch = pause is bool and pause
	var lens: Variant = config.get_value("display", "precision_lens", false)
	precision_lens_enabled = lens is bool and lens
	var mirror: Variant = config.get_value("display", "mirror_controls", false)
	mirror_controls = mirror is bool and mirror
	sound_enabled = config.get_value("feedback", "sound_enabled", _sound_enabled)
	var quiet: Variant = config.get_value("feedback", "quiet_sounds", false)
	quiet_sounds = quiet is bool and quiet
	var raw_volume: Variant = config.get_value("feedback", "sfx_volume", _sfx_volume)
	if raw_volume is float or raw_volume is int:
		sfx_volume = float(raw_volume)
	else:
		sfx_volume = 1.0
	haptic_enabled = config.get_value("feedback", "haptic_enabled", _haptic_enabled)
	screen_shake_enabled = config.get_value("effects", "screen_shake", _screen_shake_enabled)
	shockwave_enabled = config.get_value("effects", "shockwave", _shockwave_enabled)
	particle_effects_enabled = config.get_value("effects", "particles", _particle_effects_enabled)
	# Older settings used the particle switch for drag feedback too.
	touch_ripples_enabled = config.get_value("effects", "touch_ripples", particle_effects_enabled)
	if bool(config.get_value("effects", "reduce_motion", false)) and not reduce_motion:
		set_reduce_motion(true)
	var saved_effects: Variant = config.get_value("effects", "reduce_motion_previous", {})
	if saved_effects is Dictionary and reduce_motion:
		var sanitized := _sanitize_motion_effects(saved_effects)
		if not sanitized.is_empty():
			_reduce_motion_saved_effects = sanitized
	elif not reduce_motion:
		_reduce_motion_saved_effects.clear()


func _sanitize_motion_effects(raw: Dictionary) -> Dictionary:
	var result := {}
	for key in _MOTION_EFFECT_KEYS:
		if raw.has(key):
			result[key] = bool(raw[key])
	return result if result.size() == _MOTION_EFFECT_KEYS.size() else {}


func _has_restorable_motion_effects() -> bool:
	if _reduce_motion_saved_effects.size() != _MOTION_EFFECT_KEYS.size():
		return false
	for key in _MOTION_EFFECT_KEYS:
		if bool(_reduce_motion_saved_effects.get(key, false)):
			return true
	return false


func _snapshot() -> Dictionary:
	return {
		"show_timer": show_timer,
		"pause_on_app_switch": pause_on_app_switch,
		"precision_lens": precision_lens_enabled,
		"mirror_controls": mirror_controls,
		"sound_enabled": sound_enabled,
		"quiet_sounds": quiet_sounds,
		"sfx_volume": sfx_volume,
		"haptic_enabled": haptic_enabled,
		"screen_shake_enabled": screen_shake_enabled,
		"shockwave_enabled": shockwave_enabled,
		"particle_effects_enabled": particle_effects_enabled,
		"touch_ripples_enabled": touch_ripples_enabled,
		"reduce_motion": reduce_motion,
	}
