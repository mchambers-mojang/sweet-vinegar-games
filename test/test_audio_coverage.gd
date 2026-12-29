extends GutTest

## Automated audio coverage and soundscape integrity tests.
## Verifies:
## 1. Every cue in FeedbackManager.SOUNDS loads valid non-empty audio and matches PROFILES.
## 2. Every game registered in GameRegistry.ENTRIES wires sound feedback for its
##    gameplay actions (placement/action, hint, error, and win/loss) and references
##    only registered cues.
## 3. Thematic soundscapes and previously silent hint/error paths fire at runtime
##    while respecting PlatformSettings.sound_enabled and sfx_volume.

const FeedbackManagerScript := preload("res://scripts/autoload/feedback_manager.gd")
const Doubles := preload("res://test/test_game_screen.gd")
const CHARGE_EASY: Array[int] = [-11, 5, 1, 0, 2, 4, 2, 5, 0, 1, 5, -14]

const THEMATIC_CUES: Array[StringName] = [
	&"electric", &"wood", &"pop", &"stone", &"shatter", &"pour", &"drain", &"mirror_place", &"mirror_turn",
]
const ACTION_MARKERS: Array[String] = [
	"_sound.play_place(",
	"_sound.play_pencil(",
	"_sound.play_cue(&\"water\")",
	"_sound.play_cue(&\"electric\")",
	"_sound.play_cue(&\"wood\")",
	"_sound.play_cue(&\"pop\")",
	"_sound.play_cue(&\"stone\")",
	"_sound.play_cue(place_cue)",
]
const ERROR_MARKERS: Array[String] = [
	"_sound.play_error(",
	"_sound.play_cue(&\"error\")",
]
const OUTCOME_MARKERS: Array[String] = [
	"play_board_win_celebration(",
	"_sound.play_win(",
	"_sound.play_cue(&\"win\")",
	"_sound.play_cue(&\"loss\")",
]

var _saved_sound_enabled: bool = false
var _saved_sfx_volume: float = 1.0


func before_each() -> void:
	_saved_sound_enabled = PlatformSettings.sound_enabled
	_saved_sfx_volume = PlatformSettings.sfx_volume


func after_each() -> void:
	PlatformSettings.sound_enabled = _saved_sound_enabled
	PlatformSettings.sfx_volume = _saved_sfx_volume
	FeedbackManager.apply_sfx_bus_volume()


# ============================================================
# 1. FeedbackManager palette & profile integrity
# ============================================================

func test_every_registered_cue_loads_valid_non_empty_audio_and_matching_profile() -> void:
	assert_eq(
		FeedbackManagerScript.SOUNDS.size(),
		FeedbackManagerScript.PROFILES.size(),
		"SOUNDS and PROFILES must have a 1-to-1 cue mapping"
	)

	for cue: StringName in FeedbackManagerScript.SOUNDS:
		assert_true(
			FeedbackManagerScript.PROFILES.has(cue),
			"Cue '%s' is missing a PROFILES entry" % cue
		)
		var profile: Variant = FeedbackManagerScript.PROFILES.get(cue)
		assert_true(profile is Array and (profile as Array).size() == 4,
			"Cue '%s' profile must have [gain_db, pitch_spread, min_interval_ms, priority]" % cue)
		if profile is Array and (profile as Array).size() == 4:
			assert_lte(float(profile[0]), 0.0, "Cue '%s' gain_db must not boost above 0 dB" % cue)
			assert_gte(float(profile[1]), 0.0, "Cue '%s' pitch spread must be non-negative" % cue)
			assert_gt(int(profile[2]), 0, "Cue '%s' min interval must be positive" % cue)
			assert_between(int(profile[3]), 0, 3, "Cue '%s' priority must be in 0..3" % cue)

		var variants: Variant = FeedbackManagerScript.SOUNDS[cue]
		assert_true(variants is Array and not (variants as Array).is_empty(),
			"Cue '%s' must list at least one AudioStream" % cue)
		for stream in variants:
			assert_not_null(stream, "Cue '%s' contains a null stream" % cue)
			assert_true(stream is AudioStreamWAV, "Cue '%s' stream must be AudioStreamWAV" % cue)
			var wav := stream as AudioStreamWAV
			assert_gt(wav.data.size(), 0, "Cue '%s' WAV data must be non-empty" % cue)
			assert_gt(wav.get_length(), 0.05, "Cue '%s' WAV length must exceed 50ms" % cue)
			assert_eq(wav.mix_rate, FeedbackManagerScript.SAMPLE_RATE,
				"Cue '%s' must use %d Hz mix rate" % [cue, FeedbackManagerScript.SAMPLE_RATE])
			assert_false(wav.stereo, "Cue '%s' WAV must be mono" % cue)
			assert_ne(wav.format, AudioStreamWAV.FORMAT_8_BITS, "Cue '%s' must not be 8-bit" % cue)

	for cue: StringName in FeedbackManagerScript.PROFILES:
		assert_true(
			FeedbackManagerScript.SOUNDS.has(cue),
			"Orphan PROFILES entry '%s' has no SOUNDS entry" % cue
		)

	for cue: StringName in THEMATIC_CUES:
		assert_true(FeedbackManagerScript.SOUNDS.has(cue), "Thematic cue '%s' must be registered" % cue)
		assert_eq(
			(FeedbackManagerScript.SOUNDS[cue] as Array).size(),
			2,
			"Thematic cue '%s' should provide 2 alternating takes" % cue
		)


# ============================================================
# 2. Every registered game wires audio feedback
# ============================================================

func test_every_registered_game_screen_wires_sound_feedback() -> void:
	assert_gt(GameRegistry.ENTRIES.size(), 0, "GameRegistry.ENTRIES must not be empty")
	var cue_regex := RegEx.new()
	cue_regex.compile("play_cue\\(&\"([^\"]+)\"\\)")

	for entry: GameEntry in GameRegistry.ENTRIES:
		assert_not_null(entry.menu_config, "Entry '%s' must have a menu_config" % entry.id)
		var scene_path: String = entry.menu_config.game_scene_path
		assert_true(ResourceLoader.exists(scene_path),
			"Game '%s' game_scene_path must exist: %s" % [entry.id, scene_path])
		var packed := ResourceLoader.load(scene_path) as PackedScene
		assert_not_null(packed, "Game '%s' scene must load as PackedScene" % entry.id)
		if packed == null:
			continue

		var root := packed.instantiate()
		var root_script := root.get_script() as Script
		var is_puzzle_screen := root is GameScreen
		var combined_source := ""
		var script_paths: Array[String] = []

		if is_puzzle_screen:
			var cur := root_script
			while cur != null and cur.resource_path != "res://scripts/game_screen.gd":
				if not cur.resource_path.is_empty() and not (cur.resource_path in script_paths):
					script_paths.append(cur.resource_path)
					combined_source += "\n" + _read_script_source(cur)
				cur = cur.get_base_script()
		else:
			_collect_scene_scripts(root, script_paths)
			for path in script_paths:
				combined_source += "\n" + FileAccess.get_file_as_string(path)
		root.free()

		assert_false(combined_source.strip_edges().is_empty(),
			"Game '%s' must expose game screen script source" % entry.id)

		for m in cue_regex.search_all(combined_source):
			var cue_name := StringName(m.get_string(1))
			assert_true(
				FeedbackManagerScript.SOUNDS.has(cue_name),
				"Game '%s' calls unknown sound cue &\"%s\"" % [entry.id, cue_name]
			)

		if is_puzzle_screen:
			assert_true(
				_contains_any(combined_source, ACTION_MARKERS),
				"Puzzle game '%s' must wire placement/action audio in its game screen" % entry.id
			)
			assert_true(
				_contains_any(combined_source, ERROR_MARKERS),
				"Puzzle game '%s' must wire error/conflict audio in its game screen" % entry.id
			)
			assert_true(
				_contains_any(combined_source, OUTCOME_MARKERS),
				"Puzzle game '%s' must wire win or loss outcome audio in its game screen" % entry.id
			)
			var has_hint_handler := combined_source.contains("func _on_hint(") \
					or combined_source.contains("func _on_hint_pressed(")
			if has_hint_handler:
				assert_true(
					combined_source.contains("play_cue(&\"hint\")"),
					"Puzzle game '%s' has a hint handler and must play &'hint' audio" % entry.id
				)
		else:
			assert_true(
				combined_source.contains("FeedbackManager.play_"),
				"Non-GameScreen game '%s' must wire FeedbackManager audio" % entry.id
			)


func _read_script_source(script: Script) -> String:
	if script is GDScript and not (script as GDScript).source_code.is_empty():
		return (script as GDScript).source_code
	if not script.resource_path.is_empty():
		return FileAccess.get_file_as_string(script.resource_path)
	return ""


func _collect_scene_scripts(node: Node, out_paths: Array[String]) -> void:
	var s := node.get_script() as Script
	while s != null:
		if not s.resource_path.is_empty() and not (s.resource_path in out_paths):
			out_paths.append(s.resource_path)
		s = s.get_base_script()
	for child in node.get_children():
		_collect_scene_scripts(child, out_paths)


func _contains_any(text: String, markers: Array[String]) -> bool:
	for marker in markers:
		if text.contains(marker):
			return true
	return false


# ============================================================
# 3. Runtime thematic cues, fixed silent paths, and settings gating
# ============================================================

func test_thematic_cues_respect_sound_enabled_and_sfx_volume() -> void:
	var fb := FeedbackManagerScript.new()
	add_child_autofree(fb)
	var sfx_bus := AudioServer.get_bus_index(FeedbackManagerScript.SFX_BUS_NAME)
	assert_gte(sfx_bus, 0, "SFX bus must exist")

	PlatformSettings.sound_enabled = false
	for cue in THEMATIC_CUES:
		fb.play_cue(cue)
	for player in fb._players:
		assert_false(player.playing, "Thematic cues must stay silent when sound_enabled is false")

	PlatformSettings.sound_enabled = true
	PlatformSettings.sfx_volume = 0.5
	PlatformSettings.settings_changed.emit()
	assert_false(AudioServer.is_bus_mute(sfx_bus))
	assert_almost_eq(AudioServer.get_bus_volume_db(sfx_bus), linear_to_db(0.5), 0.01)

	for cue in THEMATIC_CUES:
		for p in fb._players:
			p.stop()
			p.stream = null
		fb.play_cue(cue)
		var p0: AudioStreamPlayer = fb._players[0]
		assert_true(p0.playing, "Thematic cue '%s' should play when enabled" % cue)
		assert_has(FeedbackManagerScript.SOUNDS[cue], p0.stream)
		assert_almost_eq(p0.volume_db, float(FeedbackManagerScript.PROFILES[cue][0]), 0.001)

	PlatformSettings.sfx_volume = 0.0
	PlatformSettings.settings_changed.emit()
	assert_true(AudioServer.is_bus_mute(sfx_bus), "sfx_volume = 0 must mute SFX bus")


func test_aquarium_pours_drains_and_prioritizes_an_overflow() -> void:
	var sound := Doubles.MockSound.new()
	var screen := preload("res://scenes/aquarium_game.tscn").instantiate()
	_inject_mocks(screen, sound)
	add_child_autofree(screen)
	screen._save_adapter = null
	var saved := AquariumGenerator.generate(5, 42)
	saved.random_seed = 42
	screen.resume_game(saved)
	screen._on_cell_tapped(7)
	assert_eq(sound.calls.back(), "play_cue:pour")
	screen._on_cell_tapped(7)
	assert_eq(sound.calls.back(), "play_cue:drain")
	screen._on_cell_tapped(0)
	assert_eq(sound.calls.back(), "play_error")


func test_charge_grid_plays_electric_hint_and_dead_end_error_cues() -> void:
	var sound := Doubles.MockSound.new()
	var screen := preload("res://scenes/charge_grid_game.tscn").instantiate()
	_inject_mocks(screen, sound)
	add_child_autofree(screen)
	screen._save_adapter = null
	screen.resume_game(ChargeGridLogic.new(0, CHARGE_EASY).serialize())

	screen._on_hint()
	assert_eq(sound.calls.back(), "play_cue:hint", "Charge Grid hint must play hint cue")

	screen._on_move(1, 0)
	assert_eq(sound.calls.back(), "play_cue:electric", "Charge Grid valid move must play electric cue")

	screen._on_undo()
	assert_eq(sound.calls.back(), "play_erase", "Charge Grid undo must play erase cue")

	# Move 1 -> 2 leaves a dead end on EASY.
	screen._on_move(1, 2)
	assert_true(screen.logic.dead_end)
	assert_eq(sound.calls.back(), "play_error", "Charge Grid dead end must play error cue")


func test_deduction_games_play_thematic_place_hint_and_error_cues() -> void:
	var expected := {
		"bridges": "play_cue:wood",
		"skyscrapers": "play_cue:stone",
		"slitherlink": "play_cue:place",
	}
	for game_id: String in expected:
		var entry := GameRegistry.get_entry(game_id)
		var sound := Doubles.MockSound.new()
		var screen := (load(entry.menu_config.game_scene_path) as PackedScene).instantiate() as DeductionGameScreen
		_inject_mocks(screen, sound)
		add_child_autofree(screen)
		screen._save_adapter = null
		screen.start_new_game(0, 42)
		var deadline := Time.get_ticks_msec() + 5000
		while not screen._is_initialized() and Time.get_ticks_msec() < deadline:
			await wait_process_frames(1)
		assert_true(screen._is_initialized(), "%s must finish generating" % game_id)
		if not screen._is_initialized():
			continue

		screen._on_hint()
		assert_eq(sound.calls.back(), "play_cue:hint", "%s hint must play hint cue" % game_id)

		screen._act("undo_applied")
		assert_eq(sound.calls.back(), "play_erase", "%s undo must play erase cue" % game_id)

		var target := -1
		for i in screen.logic.solution.size():
			if screen.logic.values[i] == 0 and screen.logic.solution[i] > 0:
				target = i
				break
		assert_gte(target, 0, "%s should have an editable positive solution entry" % game_id)
		if target >= 0:
			screen._on_move(target, screen.logic.solution[target])
			assert_eq(
				sound.calls.back(),
				expected[game_id],
				"%s placement must play %s" % [game_id, expected[game_id]]
			)

		if game_id == "bridges":
			screen.board.set_notice("Blocked route test.", "text_error")
			assert_eq(sound.calls.back(), "play_error", "Bridges error notice must play error cue")
		elif game_id == "skyscrapers":
			# Place the same height in two editable cells of the same row to force a duplicate conflict.
			var city := screen.logic as SkyscrapersLogic
			var row_cells: Array[int] = []
			for r in city.n:
				row_cells.clear()
				for c in city.n:
					var idx := r * city.n + c
					if city.initial[idx] == 0:
						row_cells.append(idx)
				if row_cells.size() >= 2:
					break
			assert_gte(row_cells.size(), 2)
			if row_cells.size() >= 2:
				if city.values[row_cells[0]] != 1:
					screen._on_move(row_cells[0], 1)
				if city.values[row_cells[1]] == 1:
					screen._on_move(row_cells[1], 0)
				screen._on_move(row_cells[1], 1)
				assert_eq(sound.calls.back(), "play_error", "Skyscrapers duplicate conflict must play error cue")


func test_domino_weave_plays_hint_and_conflict_error_cues() -> void:
	var sound := Doubles.MockSound.new()
	var screen := preload("res://scenes/domino_weave_game.tscn").instantiate()
	_inject_mocks(screen, sound)
	add_child_autofree(screen)
	screen._save_adapter = null
	var built: Dictionary = screen._build(func() -> bool: return false, 8, 42)
	assert_false(built.is_empty(), "Domino Weave seed 42 should build an 8-tile board")
	if built.is_empty():
		return
	screen.logic = built["model"]
	screen.begin_session({}, int(built["seed"]))

	screen._on_hint()
	assert_eq(sound.calls.back(), "play_cue:hint", "Domino Weave hint must play hint cue")

	screen._on_undo()
	assert_eq(sound.calls.back(), "play_erase", "Domino Weave undo back to tray must play erase cue")

	var triggered_conflict := false
	for slot in screen.logic.pieces.size():
		if triggered_conflict:
			break
		for a in screen.logic.region.size():
			if triggered_conflict or screen.logic.region[a] < 0:
				continue
			for b: int in [a + 1, a + DominoWeaveSolver.WIDTH]:
				if b >= screen.logic.region.size() or screen.logic.region[b] < 0:
					continue
				if b == a + 1 and (a % DominoWeaveSolver.WIDTH) == DominoWeaveSolver.WIDTH - 1:
					continue
				for pair: Vector2i in [Vector2i(a, b), Vector2i(b, a)]:
					if not screen.logic.fits(slot, pair):
						continue
					screen._on_placement(slot, pair)
					if screen.logic.has_conflict:
						assert_eq(sound.calls.back(), "play_error", "Domino Weave conflict must play error cue")
						triggered_conflict = true
						break
					screen._on_undo()
				if triggered_conflict:
					break
	assert_true(triggered_conflict, "Should be able to place a conflicting domino on seed 42")


func _inject_mocks(screen: GameScreen, sound: Object) -> void:
	screen._recorder = Doubles.MockRecorder.new()
	screen._storage = Doubles.MockStorage.new()
	screen._crash = Doubles.MockCrash.new()
	screen._analytics = Doubles.MockAnalytics.new()
	screen._achievements = Doubles.MockAchievements.new()
	screen._saves = Doubles.MockSaves.new()
	screen._stats = Doubles.MockStats.new()
	screen._sound = sound
	screen._haptic = Doubles.MockHaptic.new()
	screen._suppress_auto_resume = true
