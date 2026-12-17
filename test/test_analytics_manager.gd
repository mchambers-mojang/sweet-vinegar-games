extends GutTest

## Unit tests for AnalyticsManager — isolated save_path persistence & reload,
## MAX_EVENTS ring-buffer eviction, sink registration/unregistration,
## query_events filtering, track_achievement_unlocked, and get_event_counts.

const AnalyticsManagerScript := preload("res://scripts/autoload/analytics_manager.gd")
const TEST_SAVE_PATH := "user://test_analytics_events.json"


class RecordingSink extends RefCounted:
	var events: Array[Dictionary] = []

	func push_event(event: Dictionary) -> void:
		events.append(event)


class InvalidSink extends RefCounted:
	pass


func _remove_test_file() -> void:
	if FileAccess.file_exists(TEST_SAVE_PATH):
		DirAccess.remove_absolute(TEST_SAVE_PATH)


func _make_manager() -> AnalyticsManagerScript:
	var mgr: AnalyticsManagerScript = AnalyticsManagerScript.new()
	mgr.save_path = TEST_SAVE_PATH
	add_child_autofree(mgr)
	return mgr


func before_each() -> void:
	_remove_test_file()


func after_all() -> void:
	_remove_test_file()


# ============================================================
# Isolated save_path persistence & reload
# ============================================================

func test_default_save_path_and_isolated_persistence_round_trip() -> void:
	var fresh: AnalyticsManagerScript = AnalyticsManagerScript.new()
	assert_eq(fresh.save_path, AnalyticsManagerScript.DEFAULT_SAVE_PATH)
	fresh.free()

	var mgr := _make_manager()
	assert_true(FileAccess.file_exists(TEST_SAVE_PATH), "_ready() should persist initial session event to save_path")
	assert_false(mgr._session_id.is_empty())

	var payload := {"game": "sudoku", "nested": {"difficulty": 2}}
	mgr.log_event("puzzle_started", payload)
	payload["nested"]["difficulty"] = 99

	# Stored event must keep an independent deep copy of properties.
	var stored: Array[Dictionary] = mgr.query_events("puzzle_started")
	assert_eq(stored.size(), 1)
	assert_eq(stored[0]["properties"]["nested"]["difficulty"], 2)

	# Verify JSON payload persisted on disk at the isolated save_path.
	var raw_json := FileAccess.open(TEST_SAVE_PATH, FileAccess.READ).get_as_text()
	var parsed = JSON.parse_string(raw_json)
	assert_true(parsed is Dictionary)
	assert_true((parsed as Dictionary).has("events"))

	# Reloading a second manager from the same isolated path recovers prior events.
	var reloaded := _make_manager()
	var reloaded_puzzles: Array[Dictionary] = reloaded.query_events("puzzle_started")
	assert_eq(reloaded_puzzles.size(), 1)
	assert_eq(reloaded_puzzles[0]["properties"]["game"], "sudoku")
	assert_eq(int(reloaded_puzzles[0]["properties"]["nested"]["difficulty"]), 2)
	assert_eq(reloaded.query_events("session").size(), 2, "Reload should retain prior session and append a new one")


func test_log_event_ignores_empty_name() -> void:
	var mgr := _make_manager()
	var sink := RecordingSink.new()
	mgr.register_sink(sink)
	var before_count: int = mgr._events.size()

	mgr.log_event("", {"ignored": true})

	assert_eq(mgr._events.size(), before_count)
	assert_eq(sink.events.size(), 0)


func test_load_events_handles_malformed_payload_schemas_gracefully() -> void:
	# Empty file should not crash.
	var empty_file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	empty_file.store_string("")
	empty_file.close()
	var mgr_empty := _make_manager()
	assert_eq(mgr_empty._events.size(), 1)
	assert_eq(mgr_empty._events[0]["name"], "session")

	# Non-dictionary root JSON should be ignored gracefully.
	var array_file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	array_file.store_string("[]")
	array_file.close()
	var mgr_array := _make_manager()
	assert_eq(mgr_array._events.size(), 1)
	assert_eq(mgr_array._events[0]["name"], "session")

	# Non-dictionary entries inside events array should be skipped while valid dicts load.
	var mixed_file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	mixed_file.store_string(JSON.stringify({
		"events": [
			"bad_entry",
			42,
			{"name": "recovered", "timestamp": 10.0, "session_id": "prev", "properties": {}},
		],
	}))
	mixed_file.close()
	var mgr_mixed := _make_manager()
	assert_eq(mgr_mixed.query_events("recovered").size(), 1)
	assert_eq(mgr_mixed._events.size(), 2)


# ============================================================
# MAX_EVENTS (500) ring-buffer eviction
# ============================================================

func test_ring_buffer_evicts_oldest_events_at_max_events_limit() -> void:
	assert_eq(AnalyticsManagerScript.MAX_EVENTS, 500)
	var mgr := _make_manager()
	mgr._events.clear()

	# Pre-populate 498 buffered events so logging 7 more exercises real eviction
	# and disk persistence without hundreds of redundant file writes.
	for i in range(498):
		mgr._events.append({
			"name": "seq_event",
			"timestamp": float(1000 + i),
			"session_id": mgr._session_id,
			"properties": {"idx": i},
		})

	for i in range(498, 505):
		mgr.log_event("seq_event", {"idx": i})

	assert_eq(mgr._events.size(), AnalyticsManagerScript.MAX_EVENTS)
	assert_eq(mgr._events[0]["properties"]["idx"], 5, "Oldest 5 events (0..4) must be evicted")
	assert_eq(mgr._events[499]["properties"]["idx"], 504, "Newest event must be retained at tail")

	# Verify persisted file also contains only the capped 500 events.
	var verifier: AnalyticsManagerScript = AnalyticsManagerScript.new()
	verifier.save_path = TEST_SAVE_PATH
	autofree(verifier)
	verifier._load_events()
	assert_eq(verifier._events.size(), AnalyticsManagerScript.MAX_EVENTS)
	assert_eq(int(verifier._events[0]["properties"]["idx"]), 5)
	assert_eq(int(verifier._events[499]["properties"]["idx"]), 504)


# ============================================================
# register_sink / unregister_sink
# ============================================================

func test_sink_registration_filters_invalid_and_duplicate_sinks() -> void:
	var mgr := _make_manager()
	var sink_a := RecordingSink.new()
	var sink_b := RecordingSink.new()
	var invalid := InvalidSink.new()

	mgr.register_sink(null)
	mgr.register_sink(invalid)
	mgr.register_sink(sink_a)
	mgr.register_sink(sink_a)  # duplicate must be ignored
	mgr.register_sink(sink_b)

	assert_eq(mgr._sinks.size(), 2)

	mgr.log_event("move_made", {"step": 1})
	assert_eq(sink_a.events.size(), 1, "Duplicate registration must not deliver twice")
	assert_eq(sink_b.events.size(), 1)
	assert_eq(sink_a.events[0]["name"], "move_made")
	assert_eq(sink_a.events[0]["properties"]["step"], 1)

	mgr.unregister_sink(sink_a)
	mgr.unregister_sink(invalid)  # unregistering unknown object must be safe
	mgr.log_event("move_made", {"step": 2})

	assert_eq(sink_a.events.size(), 1, "Unregistered sink must stop receiving events")
	assert_eq(sink_b.events.size(), 2, "Remaining sink must keep receiving events")
	assert_eq(sink_b.events[1]["properties"]["step"], 2)


# ============================================================
# query_events — name, timestamp, limit & combined filters
# ============================================================

func test_query_events_filters_by_name_timestamp_and_limit() -> void:
	var mgr := _make_manager()
	mgr._events = [
		{"name": "alpha", "timestamp": 100.0, "session_id": "s1", "properties": {"n": 1}},
		{"name": "beta", "timestamp": 200.0, "session_id": "s1", "properties": {"n": 2}},
		{"name": "alpha", "timestamp": 300.0, "session_id": "s1", "properties": {"n": 3}},
		{"name": "alpha", "timestamp": 400.0, "session_id": "s1", "properties": {"n": 4}},
		{"name": "beta", "timestamp": 500.0, "session_id": "s1", "properties": {"n": 5}},
	] as Array[Dictionary]

	# Name filter
	var alphas: Array[Dictionary] = mgr.query_events("alpha")
	assert_eq(alphas.size(), 3)
	assert_eq(alphas[0]["properties"]["n"], 1)
	assert_eq(alphas[2]["properties"]["n"], 4)

	# Timestamp filter (inclusive lower bound)
	var since_300: Array[Dictionary] = mgr.query_events("", 300.0)
	assert_eq(since_300.size(), 3)
	assert_eq(since_300[0]["properties"]["n"], 3)
	assert_eq(since_300[2]["properties"]["n"], 5)

	# Limit returns the most recent N matching events in chronological order
	var last_two_alphas: Array[Dictionary] = mgr.query_events("alpha", 0.0, 2)
	assert_eq(last_two_alphas.size(), 2)
	assert_eq(last_two_alphas[0]["properties"]["n"], 3)
	assert_eq(last_two_alphas[1]["properties"]["n"], 4)

	# limit <= 0 means unlimited
	var all_events: Array[Dictionary] = mgr.query_events("", 0.0, 0)
	assert_eq(all_events.size(), 5)

	# Combined name + timestamp + limit
	var combined: Array[Dictionary] = mgr.query_events("alpha", 250.0, 1)
	assert_eq(combined.size(), 1)
	assert_eq(combined[0]["properties"]["n"], 4)


# ============================================================
# track_achievement_unlocked & get_event_counts
# ============================================================

func test_track_achievement_unlocked_logs_event_without_mutating_caller_dict() -> void:
	var mgr := _make_manager()
	var sink := RecordingSink.new()
	mgr.register_sink(sink)

	var extra := {"game": "shikaku", "tier": "gold"}
	mgr.track_achievement_unlocked("first_win", extra)

	assert_false(extra.has("achievement_id"), "Caller properties dictionary must not be mutated")
	assert_eq(sink.events.size(), 1)
	assert_eq(sink.events[0]["name"], "achievement_unlocked")
	assert_eq(sink.events[0]["properties"]["achievement_id"], "first_win")
	assert_eq(sink.events[0]["properties"]["game"], "shikaku")
	assert_eq(sink.events[0]["properties"]["tier"], "gold")


func test_get_event_counts_tallies_each_event_name() -> void:
	var mgr := _make_manager()
	mgr._events.clear()

	mgr.log_event("game_started", {"game": "sudoku"})
	mgr.log_event("score_changed", {"new_score": 10})
	mgr.log_event("score_changed", {"new_score": 25})
	mgr.track_achievement_unlocked("speed_demon")

	var counts: Dictionary = mgr.get_event_counts()
	assert_eq(counts, {
		"game_started": 1,
		"score_changed": 2,
		"achievement_unlocked": 1,
	})
