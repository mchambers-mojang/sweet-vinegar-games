extends GutTest

## Sound palette, variation, voice budget, UI wiring and haptic feedback.

const FeedbackManagerScript := preload("res://scripts/autoload/feedback_manager.gd")

var _fb: Node
var _saved_sound_enabled: bool = false
var _saved_quiet_sounds: bool
var _saved_sfx_volume: float = 1.0
var _saved_haptic_enabled: bool = true
var _vibrate_calls: Array[int] = []
var _clock_msec: int = 0


func before_each() -> void:
	_saved_sound_enabled = PlatformSettings.sound_enabled
	_saved_quiet_sounds = PlatformSettings.quiet_sounds
	_saved_sfx_volume = PlatformSettings.sfx_volume
	_saved_haptic_enabled = PlatformSettings.haptic_enabled
	PlatformSettings.quiet_sounds = false
	PlatformSettings.sfx_volume = 1.0
	_vibrate_calls.clear()
	_clock_msec = 0

	_fb = FeedbackManagerScript.new()
	_fb.vibrate_handler = func(duration_ms: int) -> void:
		_vibrate_calls.append(duration_ms)
	_fb.clock_msec_provider = func() -> int:
		return _clock_msec
	add_child_autofree(_fb)


func after_each() -> void:
	PlatformSettings.sound_enabled = _saved_sound_enabled
	PlatformSettings.quiet_sounds = _saved_quiet_sounds
	PlatformSettings.sfx_volume = _saved_sfx_volume
	PlatformSettings.haptic_enabled = _saved_haptic_enabled
	FeedbackManager.apply_sfx_bus_volume()


# ============================================================
# Sound — pool setup, sound_enabled gating & pool rotation
# ============================================================

func test_ready_initializes_audio_player_pool() -> void:
	assert_eq(_fb._players.size(), FeedbackManagerScript.POOL_SIZE)
	for player in _fb._players:
		assert_true(player is AudioStreamPlayer)
		assert_eq(player.bus, "SFX")
		assert_null(player.stream)


func test_sound_disabled_keeps_all_players_silent() -> void:
	PlatformSettings.sound_enabled = false

	for cue in FeedbackManagerScript.SOUNDS:
		_fb.play_cue(cue)

	for player in _fb._players:
		assert_null(player.stream, "No audio stream should be assigned when sound_enabled is false")
		assert_false(player.playing, "No player should play when sound_enabled is false")


func test_sound_enabled_plays_cached_high_quality_sample() -> void:
	PlatformSettings.sound_enabled = true

	_fb.play_place()

	var player: AudioStreamPlayer = _fb._players[0]
	assert_not_null(player.stream)
	assert_true(player.stream is AudioStreamWAV)
	var wav := player.stream as AudioStreamWAV
	assert_eq(wav.mix_rate, FeedbackManagerScript.SAMPLE_RATE)
	assert_ne(wav.format, AudioStreamWAV.FORMAT_8_BITS)
	assert_false(wav.stereo)
	assert_lte(wav.get_length(), 0.16, "Placement should decay quickly during a drag")
	assert_has(FeedbackManagerScript.SOUNDS[&"place"], player.stream)
	assert_true(player.playing, "Player should be playing immediately after play_place()")


func test_quiet_sounds_skip_ui_and_routine_moves_without_affecting_haptics_or_cooldowns() -> void:
	PlatformSettings.sound_enabled = true
	PlatformSettings.quiet_sounds = true
	PlatformSettings.haptic_enabled = true
	var button := Button.new()
	button.pressed.connect(_fb.play_place)
	add_child_autofree(button)
	await get_tree().process_frame
	button.pressed.emit()
	await get_tree().process_frame
	for cue in [&"pencil", &"erase", &"water", &"electric", &"wood", &"pop", &"stone",
			&"pour", &"drain", &"mirror_place", &"mirror_turn"]:
		_fb.play_cue(cue)
	assert_null(_fb._players[0].stream)
	_fb.vibrate_light()
	assert_eq(_vibrate_calls, [15])

	PlatformSettings.quiet_sounds = false
	_fb.play_place()
	assert_true(_fb._players[0].playing, "A skipped placement must not consume its cooldown")


func test_quiet_sounds_keep_milestones_and_feedback_but_still_respect_mute() -> void:
	PlatformSettings.sound_enabled = true
	PlatformSettings.quiet_sounds = true
	for cue in [&"unit_complete", &"shatter", &"hint", &"error", &"win", &"loss", &"goal"]:
		_fb.play_cue(cue)
		_fb.play_select()
		assert_has(FeedbackManagerScript.SOUNDS[cue], _fb._players[0].stream)
		assert_true(_fb._players[0].playing)
		assert_null(_fb._players[1].stream)
		_fb.stop_all_sounds()
	PlatformSettings.sound_enabled = false
	_clock_msec += 2000
	_fb.play_win()
	assert_false(_fb._players[0].playing)


func test_every_cue_has_playable_audio_and_respects_its_mix() -> void:
	PlatformSettings.sound_enabled = true

	for cue in FeedbackManagerScript.SOUNDS:
		for p in _fb._players:
			p.stop()
			p.stream = null
		_fb.play_cue(cue)
		var player: AudioStreamPlayer = _fb._players[0]
		assert_not_null(player.stream, "%s should assign an audio stream" % cue)
		var wav := player.stream as AudioStreamWAV
		assert_gt(wav.get_length(), 0.05)
		assert_eq(wav.loop_mode, AudioStreamWAV.LOOP_DISABLED, "%s must be a one-shot" % cue)
		assert_almost_eq(player.volume_db, float(FeedbackManagerScript.PROFILES[cue][0]), 0.001)


func test_imported_palette_decodes_with_matched_loudness_and_headroom() -> void:
	for cue in FeedbackManagerScript.SOUNDS:
		for stream: AudioStreamWAV in FeedbackManagerScript.SOUNDS[cue]:
			var playback := stream.instantiate_playback()
			playback.start()
			var frames := playback.mix_audio(1.0, ceili(AudioServer.get_mix_rate() * stream.get_length()))
			var energy := 0.0
			var peak := 0.0
			for frame in frames:
				energy += frame.x * frame.x
				peak = maxf(peak, absf(frame.x))
			assert_gt(energy, 0.0, "%s must decode to audible samples" % cue)
			var rms_db := linear_to_db(sqrt(energy / frames.size()))
			assert_almost_eq(rms_db, -18.0, 0.5, "%s imported source loudness" % cue)
			assert_lt(peak, db_to_linear(-0.8), "%s must retain peak headroom" % cue)
			playback.stop()


func test_rapid_puzzle_strokes_vary_without_building_up_loud_tails() -> void:
	PlatformSettings.sound_enabled = true
	_fb._rng.seed = 1234
	var rate := AudioServer.get_mix_rate()
	for cue: StringName in [
		&"select", &"place", &"pencil", &"erase", &"stone", &"wood", &"pop", &"water", &"electric",
		&"pour", &"drain", &"mirror_place", &"mirror_turn",
	]:
		var interval := int(FeedbackManagerScript.PROFILES[cue][2])
		var last_stream: AudioStream
		var last_pitch := 0.0
		# Sum one second of actual pitched voices at the fastest accepted cadence, before the limiter.
		var mix := PackedFloat32Array()
		mix.resize(roundi(rate))
		for ms in range(0, 1000, interval):
			_clock_msec = ms
			_fb.play_cue(cue)
			var player: AudioStreamPlayer = _fb._players[0]
			assert_true(player.playing, "%s should retrigger at its interval" % cue)
			assert_ne(player.stream, last_stream)
			assert_ne(player.pitch_scale, last_pitch)
			assert_between(player.pitch_scale, 0.96, 1.04)
			last_stream = player.stream
			last_pitch = player.pitch_scale
			var playback := player.stream.instantiate_playback()
			playback.start()
			var offset := roundi(rate * ms / 1000.0)
			var length := ceili(rate * player.stream.get_length() / player.pitch_scale)
			var frames := playback.mix_audio(player.pitch_scale, mini(length, mix.size() - offset))
			var gain := player.volume_linear
			for i in frames.size():
				mix[offset + i] += frames[i].x * gain
			playback.stop()
			player.stop()
		var energy := 0.0
		var peak := 0.0
		for sample in mix:
			energy += sample * sample
			peak = maxf(peak, absf(sample))
		assert_between(linear_to_db(sqrt(energy / mix.size())), -46.0, -32.0, "%s burst RMS" % cue)
		assert_lt(linear_to_db(peak), -20.0, "%s burst peak" % cue)


func test_shatter_alternates_full_recordings_at_quiet_gain_after_cooldown() -> void:
	PlatformSettings.sound_enabled = true
	_fb.play_cue(&"shatter")
	_clock_msec = 349
	_fb.play_cue(&"shatter")
	assert_false(_fb._players[1].playing, "A second clear inside the cooldown must stay quiet")
	_clock_msec = 350
	_fb.play_cue(&"shatter")
	assert_ne(_fb._players[0].stream, _fb._players[1].stream)
	for i in 2:
		var player: AudioStreamPlayer = _fb._players[i]
		assert_true(player.playing)
		assert_almost_eq(player.stream.get_length(), 0.64, 0.001)
		assert_almost_eq(player.volume_db, -18.0, 0.001)


func test_corrections_and_outcomes_stay_in_tune_and_do_not_stack_with_themselves() -> void:
	PlatformSettings.sound_enabled = true
	for cue: StringName in [&"error", &"hint", &"win", &"loss"]:
		_fb.play_cue(cue)
		var player: AudioStreamPlayer = _fb._players[0]
		assert_eq(player.pitch_scale, 1.0)
		_clock_msec += floori(player.stream.get_length() * 1000) - 1
		_fb.play_cue(cue)
		assert_false(_fb._players[1].playing, "%s should finish before retriggering" % cue)
		player.stop()


func test_rapid_cues_are_coalesced_but_distinct_events_can_overlap() -> void:
	PlatformSettings.sound_enabled = true
	_fb.play_place()
	_clock_msec = 50
	_fb.play_place()
	assert_null(_fb._players[1].stream, "Same cue inside its interval must not stack")
	_fb.play_pencil()
	assert_true(_fb._players[1].playing, "A distinct cue may overlap")
	_clock_msec = int(FeedbackManagerScript.PROFILES[&"place"][2])
	_fb.play_place()
	assert_true(_fb._players[2].playing, "The exact interval boundary is allowed")


func test_quiet_inputs_cannot_steal_milestones_and_equal_priority_steals_oldest() -> void:
	PlatformSettings.sound_enabled = true
	for i in FeedbackManagerScript.POOL_SIZE:
		_fb.play_win()
		_clock_msec += int(FeedbackManagerScript.PROFILES[&"win"][2])
	_fb.play_select()
	for player in _fb._players:
		assert_eq(player.stream, FeedbackManagerScript.SOUNDS[&"win"][0])
	_fb.play_cue(&"loss")
	assert_eq(_fb._players[0].stream, FeedbackManagerScript.SOUNDS[&"loss"][0])
	assert_eq(_fb._players[1].stream, FeedbackManagerScript.SOUNDS[&"win"][0])


func test_feedback_manager_does_not_run_per_frame_process() -> void:
	assert_false(_fb.is_processing(), "FeedbackManager should not poll settings in _process")


func test_muting_stops_an_active_celebration_without_later_notes() -> void:
	PlatformSettings.sound_enabled = true
	_fb.play_win()
	assert_true(_fb._players[0].playing, "Win cue should start playing before mute")
	PlatformSettings.sound_enabled = false
	PlatformSettings.settings_changed.emit()
	for player in _fb._players:
		assert_false(player.playing)
	await get_tree().create_timer(0.15).timeout
	for player in _fb._players:
		assert_false(player.playing)


func test_play_cue_while_muted_stops_any_active_voice() -> void:
	PlatformSettings.sound_enabled = true
	_fb.play_win()
	assert_true(_fb._players[0].playing)
	PlatformSettings.sound_enabled = false
	_fb.play_select()
	for player in _fb._players:
		assert_false(player.playing, "Guarded playback should stop any still-playing voices when muted")


func test_re_enabling_sound_after_mute_allows_cues_again() -> void:
	PlatformSettings.sound_enabled = true
	_fb.play_win()
	PlatformSettings.sound_enabled = false
	PlatformSettings.settings_changed.emit()
	assert_false(_fb._players[0].playing)
	PlatformSettings.sound_enabled = true
	PlatformSettings.settings_changed.emit()
	_clock_msec += 1000
	_fb.play_place()
	assert_true(_fb._players[0].playing)


func test_sfx_volume_updates_sfx_bus_reactively_and_preserves_profile_levels() -> void:
	var sfx_bus := AudioServer.get_bus_index(FeedbackManagerScript.SFX_BUS_NAME)
	assert_gte(sfx_bus, 0, "SFX bus must exist")
	assert_false(AudioServer.is_bus_mute(sfx_bus))
	assert_almost_eq(AudioServer.get_bus_volume_db(sfx_bus), 0.0, 0.01)

	PlatformSettings.sound_enabled = true
	PlatformSettings.sfx_volume = 0.5
	PlatformSettings.settings_changed.emit()
	assert_false(AudioServer.is_bus_mute(sfx_bus))
	assert_almost_eq(AudioServer.get_bus_volume_db(sfx_bus), linear_to_db(0.5), 0.01)

	_fb.play_place()
	assert_almost_eq(_fb._players[0].volume_db, float(FeedbackManagerScript.PROFILES[&"place"][0]), 0.001,
			"Per-player cue mix must remain at PROFILES[cue][0] when SFX bus volume changes")

	PlatformSettings.sfx_volume = 0.0
	PlatformSettings.settings_changed.emit()
	assert_true(AudioServer.is_bus_mute(sfx_bus), "Zero volume must mute the SFX bus")
	assert_almost_eq(AudioServer.get_bus_volume_db(sfx_bus), FeedbackManagerScript.MUTED_VOLUME_DB, 0.01)

	PlatformSettings.sfx_volume = 0.75
	PlatformSettings.settings_changed.emit()
	assert_false(AudioServer.is_bus_mute(sfx_bus), "Raising volume above zero must unmute the SFX bus")
	assert_almost_eq(AudioServer.get_bus_volume_db(sfx_bus), linear_to_db(0.75), 0.01)


func test_ready_applies_persisted_sfx_volume_to_sfx_bus() -> void:
	var sfx_bus := AudioServer.get_bus_index(FeedbackManagerScript.SFX_BUS_NAME)
	assert_gte(sfx_bus, 0)
	PlatformSettings.sfx_volume = 0.25
	var fresh := FeedbackManagerScript.new()
	add_child_autofree(fresh)
	assert_false(AudioServer.is_bus_mute(sfx_bus))
	assert_almost_eq(AudioServer.get_bus_volume_db(sfx_bus), linear_to_db(0.25), 0.01)


func test_dynamic_button_gets_one_cue_and_programmatic_toggle_is_silent() -> void:
	PlatformSettings.sound_enabled = true
	var button := Button.new()
	button.toggle_mode = true
	add_child_autofree(button)
	await get_tree().process_frame
	_fb._bind_control(button)
	button.button_pressed = true
	await get_tree().process_frame
	assert_null(_fb._players[0].stream)
	button.pressed.emit()
	await get_tree().process_frame
	assert_has(FeedbackManagerScript.SOUNDS[&"select"], _fb._players[0].stream)
	assert_null(_fb._players[1].stream)


func test_button_with_gameplay_feedback_does_not_also_click() -> void:
	PlatformSettings.sound_enabled = true
	var button := Button.new()
	button.pressed.connect(_fb.play_place)
	add_child_autofree(button)
	await get_tree().process_frame
	button.pressed.emit()
	await get_tree().process_frame
	assert_has(FeedbackManagerScript.SOUNDS[&"place"], _fb._players[0].stream)
	assert_null(_fb._players[1].stream)


func test_programmatic_slider_changes_stay_silent_even_when_focused() -> void:
	PlatformSettings.sound_enabled = true
	var slider := HSlider.new()
	add_child_autofree(slider)
	await get_tree().process_frame
	slider.value = 25.0
	await get_tree().process_frame
	assert_null(_fb._players[0].stream)
	slider.grab_focus()
	slider.value = 30.0
	await get_tree().process_frame
	assert_null(_fb._players[0].stream)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	slider.gui_input.emit(click)
	await get_tree().process_frame
	assert_has(FeedbackManagerScript.SOUNDS[&"select"], _fb._players[0].stream)


# ============================================================
# Haptic — haptic_enabled gating, durations, throttle & stop()
# ============================================================

func test_haptic_disabled_suppresses_all_vibrate_methods() -> void:
	PlatformSettings.haptic_enabled = false

	_fb.vibrate_light()
	_clock_msec += 100
	_fb.vibrate_medium()
	_clock_msec += 100
	_fb.vibrate_heavy()
	_clock_msec += 100
	_fb.vibrate_error()
	_clock_msec += 100
	_fb.vibrate_success()

	assert_eq(_vibrate_calls.size(), 0, "No vibration should fire when haptic_enabled is false")


func test_haptic_enabled_dispatches_expected_durations() -> void:
	PlatformSettings.haptic_enabled = true

	_fb.vibrate_light()
	_clock_msec += FeedbackManagerScript.THROTTLE_MS
	_fb.vibrate_medium()
	_clock_msec += FeedbackManagerScript.THROTTLE_MS
	_fb.vibrate_heavy()
	_clock_msec += FeedbackManagerScript.THROTTLE_MS
	_fb.vibrate_error()

	assert_eq(_vibrate_calls, [15, 30, 50, 80])


func test_vibrate_success_emits_double_pulse() -> void:
	PlatformSettings.haptic_enabled = true

	_fb.vibrate_success()
	assert_eq(_vibrate_calls, [40], "First success pulse should fire immediately")

	# Advance fake clock past THROTTLE_MS so the 0.1s tween callback pulse is not throttled.
	_clock_msec += FeedbackManagerScript.THROTTLE_MS + 50
	await get_tree().create_timer(0.16).timeout

	assert_eq(_vibrate_calls, [40, 40], "Second success pulse should fire after tween delay")


func test_haptic_throttle_ms_debounce_uses_clock_seam() -> void:
	PlatformSettings.haptic_enabled = true

	# Very first call at t=0 must succeed (initial _last_vibrate_msec = -THROTTLE_MS).
	_clock_msec = 0
	_fb.vibrate_light()
	assert_eq(_vibrate_calls, [15])

	# Rapid calls within THROTTLE_MS (0ms and 49ms) must be suppressed.
	_fb.vibrate_medium()
	_clock_msec = FeedbackManagerScript.THROTTLE_MS - 1
	_fb.vibrate_heavy()
	assert_eq(_vibrate_calls, [15], "Calls within THROTTLE_MS must be suppressed")

	# Exactly at THROTTLE_MS (50ms) the call must pass through.
	_clock_msec = FeedbackManagerScript.THROTTLE_MS
	_fb.vibrate_medium()
	assert_eq(_vibrate_calls, [15, 30])

	# Another call 49ms later is suppressed; 50ms later passes through.
	_clock_msec = FeedbackManagerScript.THROTTLE_MS * 2 - 1
	_fb.vibrate_error()
	assert_eq(_vibrate_calls, [15, 30])

	_clock_msec = FeedbackManagerScript.THROTTLE_MS * 2
	_fb.vibrate_error()
	assert_eq(_vibrate_calls, [15, 30, 80])


func test_stop_sends_zero_duration_even_when_haptic_disabled_or_throttled() -> void:
	# Enabled and immediately inside throttle window: stop() must still send 0.
	PlatformSettings.haptic_enabled = true
	_clock_msec = 0
	_fb.vibrate_heavy()
	_fb.stop()
	assert_eq(_vibrate_calls, [50, 0], "stop() must bypass throttle and emit duration 0")

	# Disabled: stop() must STILL send 0 to prevent stuck vibrations.
	_vibrate_calls.clear()
	PlatformSettings.haptic_enabled = false
	_fb.stop()
	assert_eq(_vibrate_calls, [0], "stop() must emit duration 0 even when haptic_enabled is false")
