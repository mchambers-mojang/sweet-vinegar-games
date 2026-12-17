extends GutTest

## Unit tests for FeedbackManager — sound_enabled gating, audio player pool
## rotation, haptic_enabled gating, THROTTLE_MS debounce via clock seam, and
## stop() bypassing haptic_enabled.

const FeedbackManagerScript := preload("res://scripts/autoload/feedback_manager.gd")

var _fb: Node
var _saved_sound_enabled: bool = false
var _saved_haptic_enabled: bool = true
var _vibrate_calls: Array[int] = []
var _clock_msec: int = 0


func before_each() -> void:
	_saved_sound_enabled = PlatformSettings.sound_enabled
	_saved_haptic_enabled = PlatformSettings.haptic_enabled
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
	PlatformSettings.haptic_enabled = _saved_haptic_enabled


# ============================================================
# Sound — pool setup, sound_enabled gating & pool rotation
# ============================================================

func test_ready_initializes_audio_player_pool() -> void:
	assert_eq(_fb._players.size(), FeedbackManagerScript.POOL_SIZE)
	for player in _fb._players:
		assert_true(player is AudioStreamPlayer)
		assert_eq(player.bus, "Master")
		assert_null(player.stream)


func test_sound_disabled_keeps_all_players_silent() -> void:
	PlatformSettings.sound_enabled = false

	_fb.play_place()
	_fb.play_pencil()
	_fb.play_erase()
	_fb.play_error()
	_fb.play_select()
	_fb.play_unit_complete()
	_fb.play_win()

	for player in _fb._players:
		assert_null(player.stream, "No audio stream should be assigned when sound_enabled is false")
		assert_false(player.playing, "No player should play when sound_enabled is false")


func test_sound_enabled_generates_and_plays_wav_stream() -> void:
	PlatformSettings.sound_enabled = true

	_fb.play_place()

	var player: AudioStreamPlayer = _fb._players[0]
	assert_not_null(player.stream, "play_place() should assign an AudioStreamWAV")
	assert_true(player.stream is AudioStreamWAV)
	var wav := player.stream as AudioStreamWAV
	assert_eq(wav.mix_rate, FeedbackManagerScript.SAMPLE_RATE)
	assert_eq(wav.format, AudioStreamWAV.FORMAT_8_BITS)
	assert_false(wav.stereo)
	assert_eq(wav.data.size(), int(FeedbackManagerScript.SAMPLE_RATE * 0.06))
	assert_almost_eq(player.volume_db, -12.0, 0.001)
	assert_true(player.playing, "Player should be playing immediately after play_place()")


func test_sound_methods_each_assign_expected_volume_and_duration() -> void:
	PlatformSettings.sound_enabled = true

	var cases := [
		["play_pencil", 0.03, -18.0],
		["play_erase", 0.08, -14.0],
		["play_error", 0.15, -10.0],
		["play_select", 0.03, -20.0],
		["play_unit_complete", 0.08, -14.0],
		["play_win", 0.12, -10.0],
	]

	for entry in cases:
		for p in _fb._players:
			p.stop()
			p.stream = null
		_fb.call(entry[0])
		var player: AudioStreamPlayer = _fb._players[0]
		assert_not_null(player.stream, "%s should assign an audio stream" % entry[0])
		var wav := player.stream as AudioStreamWAV
		assert_eq(wav.data.size(), int(FeedbackManagerScript.SAMPLE_RATE * float(entry[1])),
			"%s sample count should match duration" % entry[0])
		assert_almost_eq(player.volume_db, float(entry[2]), 0.001,
			"%s volume_db should match expected level" % entry[0])


func test_audio_player_pool_rotates_and_wraps_when_full() -> void:
	PlatformSettings.sound_enabled = true

	# Trigger 4 concurrent tones (long enough to stay playing during synchronous calls).
	_fb._play_tone(400.0, 0.5, -10.0)
	_fb._play_tone(500.0, 0.5, -11.0)
	_fb._play_tone(600.0, 0.5, -12.0)
	_fb._play_tone(700.0, 0.5, -13.0)

	assert_almost_eq(_fb._players[0].volume_db, -10.0, 0.001)
	assert_almost_eq(_fb._players[1].volume_db, -11.0, 0.001)
	assert_almost_eq(_fb._players[2].volume_db, -12.0, 0.001)
	assert_almost_eq(_fb._players[3].volume_db, -13.0, 0.001)
	for i in range(FeedbackManagerScript.POOL_SIZE):
		assert_true(_fb._players[i].playing, "Pool player %d should be active" % i)

	# 5th concurrent tone must fall back to player 0 when all slots are busy.
	_fb._play_tone(800.0, 0.5, -6.0)
	assert_almost_eq(_fb._players[0].volume_db, -6.0, 0.001,
		"Full pool should wrap back to player 0")

	# Releasing slot 2 should cause the next tone to pick slot 2 instead of slot 0.
	_fb._players[2].stop()
	_fb._play_tone(900.0, 0.5, -8.0)
	assert_almost_eq(_fb._players[2].volume_db, -8.0, 0.001,
		"Next call should reuse the first idle player in pool order")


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
