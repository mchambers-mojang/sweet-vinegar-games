extends GutTest

## Unit tests for PlatformSettings — defaults, validation, and persistence.
## Theme mode (dark_mode) is owned by ThemePalette; see test_theme_palette.gd.

const PlatformSettingsScript := preload("res://scripts/autoload/platform_settings.gd")
const DebugFlagsScript := preload("res://scripts/autoload/debug_flags.gd")
const TEST_SETTINGS_PATH := "user://test_platform_settings.cfg"


func before_each() -> void:
	_cleanup_test_file()


func after_each() -> void:
	_cleanup_test_file()


func _cleanup_test_file() -> void:
	if FileAccess.file_exists(TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(TEST_SETTINGS_PATH)


func _make_settings() -> PlatformSettingsScript:
	var s: PlatformSettingsScript = PlatformSettingsScript.new()
	autofree(s)
	s.save_path = TEST_SETTINGS_PATH
	return s


# --- Default values ---

func test_default_show_timer_is_true() -> void:
	var s := _make_settings()
	assert_true(s.show_timer)


func test_default_sound_enabled_is_false() -> void:
	var s := _make_settings()
	assert_false(s.sound_enabled)


func test_default_haptic_enabled_is_true() -> void:
	var s := _make_settings()
	assert_true(s.haptic_enabled)


func test_default_screen_shake_enabled_is_true() -> void:
	var s := _make_settings()
	assert_true(s.screen_shake_enabled)


func test_default_shockwave_enabled_is_true() -> void:
	var s := _make_settings()
	assert_true(s.shockwave_enabled)


func test_default_particle_effects_enabled_is_true() -> void:
	var s := _make_settings()
	assert_true(s.particle_effects_enabled)


func test_default_sfx_volume_is_one() -> void:
	var s := _make_settings()
	assert_almost_eq(s.sfx_volume, 1.0, 0.0001)


func test_default_reduce_motion_is_false() -> void:
	var s := _make_settings()
	assert_false(s.reduce_motion)


func test_sfx_volume_clamps_and_persists() -> void:
	var s := _make_settings()
	s.sfx_volume = -0.25
	assert_almost_eq(s.sfx_volume, 0.0, 0.0001)
	s.sfx_volume = 1.75
	assert_almost_eq(s.sfx_volume, 1.0, 0.0001)
	s.sfx_volume = NAN
	assert_almost_eq(s.sfx_volume, 1.0, 0.0001)
	s.sfx_volume = 0.42
	s.save_settings()

	var restored := _make_settings()
	restored.load_settings()
	assert_almost_eq(restored.sfx_volume, 0.42, 0.0001)

	var out_of_range := ConfigFile.new()
	out_of_range.set_value("feedback", "sfx_volume", 2.5)
	var clamped := _make_settings()
	clamped._load_from_config(out_of_range)
	assert_almost_eq(clamped.sfx_volume, 1.0, 0.0001)


func test_reduce_motion_disables_all_effects_and_restores_prior_preferences_across_save() -> void:
	var s := _make_settings()
	s.screen_shake_enabled = false
	s.shockwave_enabled = true
	s.particle_effects_enabled = false
	s.touch_ripples_enabled = true

	s.reduce_motion = true
	assert_true(s.reduce_motion)
	assert_false(s.screen_shake_enabled)
	assert_false(s.shockwave_enabled)
	assert_false(s.particle_effects_enabled)
	assert_false(s.touch_ripples_enabled)
	# Setting true again must not overwrite saved prior preferences.
	s.reduce_motion = true
	s.save_settings()

	var reloaded := _make_settings()
	reloaded.load_settings()
	assert_true(reloaded.reduce_motion)
	assert_false(reloaded.screen_shake_enabled)
	assert_false(reloaded.shockwave_enabled)
	assert_false(reloaded.particle_effects_enabled)
	assert_false(reloaded.touch_ripples_enabled)

	reloaded.reduce_motion = false
	assert_false(reloaded.reduce_motion)
	assert_false(reloaded.screen_shake_enabled)
	assert_true(reloaded.shockwave_enabled)
	assert_false(reloaded.particle_effects_enabled)
	assert_true(reloaded.touch_ripples_enabled)


func test_reduce_motion_off_without_prior_preferences_enables_all_effects() -> void:
	var s := _make_settings()
	s.screen_shake_enabled = false
	s.shockwave_enabled = false
	s.particle_effects_enabled = false
	s.touch_ripples_enabled = false
	assert_true(s.reduce_motion)

	s.reduce_motion = false
	assert_false(s.reduce_motion)
	assert_true(s.screen_shake_enabled)
	assert_true(s.shockwave_enabled)
	assert_true(s.particle_effects_enabled)
	assert_true(s.touch_ripples_enabled)


func test_individual_effect_re_enabled_clears_reduce_motion_without_overriding_others() -> void:
	var s := _make_settings()
	s.screen_shake_enabled = true
	s.shockwave_enabled = false
	s.particle_effects_enabled = true
	s.touch_ripples_enabled = false
	s.reduce_motion = true

	s.touch_ripples_enabled = true
	assert_false(s.reduce_motion)
	assert_false(s.screen_shake_enabled)
	assert_false(s.shockwave_enabled)
	assert_false(s.particle_effects_enabled)
	assert_true(s.touch_ripples_enabled)

	# Re-enabling Reduce Motion now snapshots the new individual configuration.
	s.reduce_motion = true
	assert_true(s.reduce_motion)
	s.reduce_motion = false
	assert_false(s.screen_shake_enabled)
	assert_false(s.shockwave_enabled)
	assert_false(s.particle_effects_enabled)
	assert_true(s.touch_ripples_enabled)


# --- save / load round-trip ---

func test_save_load_show_timer_false() -> void:
	var s := _make_settings()
	s.show_timer = false
	var config := ConfigFile.new()
	s._save_to_config(config)

	var s2 := _make_settings()
	s2._load_from_config(config)
	assert_false(s2.show_timer)


func test_save_load_sound_disabled() -> void:
	var s := _make_settings()
	s.sound_enabled = false
	var config := ConfigFile.new()
	s._save_to_config(config)

	var s2 := _make_settings()
	s2._load_from_config(config)
	assert_false(s2.sound_enabled)


func test_save_load_haptic_disabled() -> void:
	var s := _make_settings()
	s.haptic_enabled = false
	var config := ConfigFile.new()
	s._save_to_config(config)

	var s2 := _make_settings()
	s2._load_from_config(config)
	assert_false(s2.haptic_enabled)


func test_save_load_screen_shake_disabled() -> void:
	var s := _make_settings()
	s.screen_shake_enabled = false
	var config := ConfigFile.new()
	s._save_to_config(config)

	var s2 := _make_settings()
	s2._load_from_config(config)
	assert_false(s2.screen_shake_enabled)


func test_save_load_shockwave_disabled() -> void:
	var s := _make_settings()
	s.shockwave_enabled = false
	var config := ConfigFile.new()
	s._save_to_config(config)

	var s2 := _make_settings()
	s2._load_from_config(config)
	assert_false(s2.shockwave_enabled)


func test_save_load_particles_disabled() -> void:
	var s := _make_settings()
	s.particle_effects_enabled = false
	var config := ConfigFile.new()
	s._save_to_config(config)

	var s2 := _make_settings()
	s2._load_from_config(config)
	assert_false(s2.particle_effects_enabled)


func test_touch_ripples_inherit_legacy_particles_until_saved_separately() -> void:
	var config := ConfigFile.new()
	config.set_value("effects", "particles", false)
	var settings := _make_settings()
	settings._load_from_config(config)
	assert_false(settings.touch_ripples_enabled)
	settings.touch_ripples_enabled = true
	settings.save_settings()
	var restored := _make_settings()
	restored.load_settings()
	assert_true(restored.touch_ripples_enabled)
	assert_false(restored.particle_effects_enabled)


func test_save_load_all_feedback_disabled() -> void:
	var s := _make_settings()
	s.sound_enabled = false
	s.haptic_enabled = false
	s.screen_shake_enabled = false
	s.shockwave_enabled = false
	s.particle_effects_enabled = false
	var config := ConfigFile.new()
	s._save_to_config(config)

	var s2 := _make_settings()
	s2._load_from_config(config)
	assert_false(s2.sound_enabled)
	assert_false(s2.haptic_enabled)
	assert_false(s2.screen_shake_enabled)
	assert_false(s2.shockwave_enabled)
	assert_false(s2.particle_effects_enabled)


func test_load_from_missing_keys_uses_defaults() -> void:
	var config := ConfigFile.new()
	# No keys set — defaults should be preserved
	var s := _make_settings()
	s._load_from_config(config)
	assert_true(s.show_timer)
	assert_false(s.mirror_controls)
	assert_false(s.pause_on_app_switch)
	assert_false(s.sound_enabled)
	assert_false(s.quiet_sounds)
	assert_true(s.haptic_enabled)
	assert_true(s.screen_shake_enabled)
	assert_true(s.shockwave_enabled)
	assert_true(s.particle_effects_enabled)


func test_malformed_preferences_do_not_enable_opt_in_features() -> void:
	var config := ConfigFile.new()
	config.set_value("display", "mirror_controls", "false")
	config.set_value("display", "pause_on_app_switch", "true")
	config.set_value("feedback", "quiet_sounds", 1)
	var s := _make_settings()
	s._load_from_config(config)
	assert_false(s.mirror_controls)
	assert_false(s.pause_on_app_switch)
	assert_false(s.quiet_sounds)


# --- Section persistence API (isolated via temporary save_path) ---

func test_read_section_returns_defaults_when_file_missing() -> void:
	var s := _make_settings()
	var result: Dictionary = s.read_section("custom", {"alpha": 1, "beta": "hi"})
	assert_eq(result, {"alpha": 1, "beta": "hi"})


func test_write_and_read_section_round_trip_preserves_other_sections() -> void:
	var s := _make_settings()
	s.write_section("section_a", {"k1": "v1", "k2": 42})
	s.write_section("section_b", {"flag": true})

	var s2 := _make_settings()
	assert_eq(s2.read_section("section_a"), {"k1": "v1", "k2": 42})
	assert_eq(s2.read_section("section_b"), {"flag": true})
	# Defaults fill in only missing keys
	assert_eq(s2.read_section("section_a", {"k1": "default", "k3": 99}), {"k1": "v1", "k2": 42, "k3": 99})


func test_get_and_set_section_value_round_trip_and_default() -> void:
	var s := _make_settings()
	assert_eq(s.get_section_value("display", "dark_mode", "neon"), "neon")

	s.set_section_value("display", "dark_mode", "dark")
	s.show_timer = false
	s.save_settings()

	var s2 := _make_settings()
	s2.load_settings()
	assert_false(s2.show_timer)
	assert_eq(s2.get_section_value("display", "dark_mode", "neon"), "dark")


func test_debug_flags_persist_through_platform_settings_and_preserve_signaling_override() -> void:
	var store := _make_settings()
	var flags: Node = DebugFlagsScript.new()
	autofree(flags)
	flags.settings_store = store

	var emitted := {"count": 0}
	flags.settings_changed.connect(func() -> void: emitted["count"] += 1)

	flags.debug_show_fps = false
	flags.debug_fire_screen_shake = true
	flags.signaling_url_override = "ws://localhost:9001"
	flags.save_settings()

	assert_eq(emitted["count"], 1)
	assert_eq(flags.signaling_url_override, "ws://localhost:9001")

	var flags2: Node = DebugFlagsScript.new()
	autofree(flags2)
	flags2.settings_store = store
	flags2.load_settings()

	assert_false(flags2.debug_show_fps)
	assert_true(flags2.debug_fire_screen_shake)
	assert_true(flags2.debug_show_memory)
	assert_eq(flags2.signaling_url_override, "")
