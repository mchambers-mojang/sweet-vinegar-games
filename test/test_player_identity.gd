extends GutTest

## Unit tests for PlayerIdentity — isolated storage, UUID v4 persistence,
## setup normalization, eligibility checks, local-only persistence, and
## offline-safe sync / stale-response version tracking.

const PlayerIdentityScript := preload("res://scripts/autoload/player_identity.gd")
const NamePrompt := preload("res://scripts/name_prompt_screen.gd")
const _TEST_SAVE_PATH := "user://test_player_identity.cfg"
const _TEST_DEVICE_ID_PATH := "user://test_player_device_id.txt"

var _sent_requests: Array[Dictionary] = []
var _next_request_error: Error = OK


func _remove_test_files() -> void:
	if FileAccess.file_exists(_TEST_SAVE_PATH):
		DirAccess.remove_absolute(_TEST_SAVE_PATH)
	if FileAccess.file_exists(_TEST_DEVICE_ID_PATH):
		DirAccess.remove_absolute(_TEST_DEVICE_ID_PATH)


func _make_identity() -> Node:
	var identity: Node = PlayerIdentityScript.new()
	identity.save_path = _TEST_SAVE_PATH
	identity.device_id_path = _TEST_DEVICE_ID_PATH
	identity.sync_requester = func(url: String, headers: PackedStringArray, body: String) -> Error:
		_sent_requests.append({
			"url": url,
			"headers": headers,
			"body": JSON.parse_string(body),
			"raw_body": body,
		})
		return _next_request_error
	add_child_autofree(identity)
	return identity


func before_each() -> void:
	_remove_test_files()
	_sent_requests.clear()
	_next_request_error = OK


func after_all() -> void:
	_remove_test_files()


# ============================================================
# UUID v4 generation & persistence
# ============================================================

func test_generates_and_persists_uuid_v4_to_isolated_device_id_path() -> void:
	var identity := _make_identity()

	var uuid_regex := RegEx.new()
	uuid_regex.compile("^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
	assert_not_null(uuid_regex.search(identity.device_id), "device_id should match UUID v4 format")
	assert_true(FileAccess.file_exists(_TEST_DEVICE_ID_PATH), "device_id should be written to isolated path")

	var persisted := FileAccess.open(_TEST_DEVICE_ID_PATH, FileAccess.READ).get_as_text().strip_edges()
	assert_eq(persisted, identity.device_id)

	var reloaded := _make_identity()
	assert_eq(reloaded.device_id, identity.device_id, "Reloaded instance must reuse persisted device_id")


func test_regenerates_uuid_when_device_id_file_is_blank() -> void:
	var file := FileAccess.open(_TEST_DEVICE_ID_PATH, FileAccess.WRITE)
	file.store_string("   \n\t ")
	file.close()

	var identity := _make_identity()
	assert_false(identity.device_id.is_empty(), "Blank device_id file should trigger regeneration")
	var persisted := FileAccess.open(_TEST_DEVICE_ID_PATH, FileAccess.READ).get_as_text().strip_edges()
	assert_eq(persisted, identity.device_id)


# ============================================================
# complete_setup() normalization, persistence & reload fidelity
# ============================================================

func test_first_launch_saves_submission_separately_from_visibility(submit = use_parameters([true, false])) -> void:
	var identity := _make_identity()
	var prompt := load(Scenes.NAME_PROMPT).instantiate() as NamePrompt
	prompt._identity = identity
	add_child_autofree(prompt)
	assert_true(prompt.data_toggle.button_pressed)
	assert_true(prompt.visible_toggle.button_pressed)
	prompt.data_toggle.button_pressed = submit
	prompt.visible_toggle.button_pressed = not submit
	prompt.name_field.text = "   "
	prompt.name_field.text_submitted.emit(prompt.name_field.text)
	assert_false(identity.is_setup_complete)
	assert_true(_sent_requests.is_empty())

	prompt.name_field.text = "  Robin  "
	prompt.name_field.text_changed.emit(prompt.name_field.text)
	assert_false(prompt.continue_button.disabled)
	if submit:
		prompt.continue_button.pressed.emit()
	else:
		prompt.name_field.text_submitted.emit(prompt.name_field.text)
	SceneTransition.cancel_transition()
	assert_eq(identity.can_submit_scores(), submit)
	assert_eq(_sent_requests.size(), 1)
	assert_eq(_sent_requests[0].body, {
		"device_id": identity.device_id, "display_name": "Robin", "visible": not submit,
	})
	identity._on_sync_completed(HTTPRequest.RESULT_SUCCESS, 200, [], PackedByteArray())
	assert_eq(_sent_requests.size(), 1, "Finishing setup must not queue another profile sync")
	var reloaded := _make_identity()
	assert_true(reloaded.is_setup_complete)
	assert_eq(reloaded.leaderboard_visible, not submit)
	assert_eq(reloaded.can_submit_scores(), submit)


func test_first_launch_privacy_choices_fit_and_scroll_on_short_phones() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var prompt := load(Scenes.NAME_PROMPT).instantiate() as NamePrompt
	viewport.add_child(prompt)
	await wait_process_frames(4)
	assert_false(prompt.scroll.get_v_scroll_bar().visible)
	viewport.size = Vector2i(320, 480)
	await wait_process_frames(4)
	assert_lte(prompt.columns.size.x, prompt.scroll.size.x)
	for control in [prompt.name_field, prompt.data_toggle, prompt.visible_toggle, prompt.get_node("%ProfileNote")]:
		prompt.scroll.ensure_control_visible(control)
		await wait_process_frames(2)
		assert_true(prompt.scroll.get_global_rect().encloses(control.get_global_rect()))
		assert_true(viewport.get_visible_rect().encloses(prompt.continue_button.get_global_rect()))


func test_complete_setup_strips_whitespace_truncates_and_persists() -> void:
	var identity := _make_identity()
	var long_name := "   PlayerNameExceedingTwentyChars12345   "

	identity.complete_setup(long_name, false)

	assert_eq(identity.display_name, "PlayerNameExceedingT")
	assert_eq(identity.display_name.length(), PlayerIdentityScript.MAX_DISPLAY_NAME_LENGTH)
	assert_false(identity.leaderboard_visible)
	assert_true(identity.is_setup_complete)
	assert_true(FileAccess.file_exists(_TEST_SAVE_PATH))

	assert_eq(_sent_requests.size(), 1)
	assert_eq(_sent_requests[0]["url"], PlayerIdentityScript.REST_BASE_URL + "/profile")
	assert_eq(_sent_requests[0]["body"], {
		"device_id": identity.device_id,
		"display_name": "PlayerNameExceedingT",
		"visible": false,
	})

	# Complete the sync so reload does not trigger a boot retry.
	identity._on_sync_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray())
	_sent_requests.clear()

	var reloaded := _make_identity()
	assert_eq(reloaded.device_id, identity.device_id)
	assert_eq(reloaded.display_name, "PlayerNameExceedingT")
	assert_false(reloaded.leaderboard_visible)
	assert_true(reloaded.leaderboard_data_enabled)
	assert_true(reloaded.is_setup_complete)
	assert_false(reloaded._pending_sync)
	assert_eq(_sent_requests.size(), 0, "Completed sync should not re-send on reload")


func test_reload_retries_pending_sync_from_previous_session() -> void:
	var identity := _make_identity()
	identity.complete_setup("  Alice  ", true)
	assert_eq(identity.display_name, "Alice")
	assert_true(identity._pending_sync)
	_sent_requests.clear()

	var reloaded := _make_identity()
	assert_eq(reloaded.display_name, "Alice")
	assert_true(reloaded.is_setup_complete)
	assert_eq(_sent_requests.size(), 1, "Pending sync should automatically retry on _ready()")
	assert_eq(_sent_requests[0]["body"]["display_name"], "Alice")


# ============================================================
# can_submit_scores() eligibility matrix
# ============================================================

func test_can_submit_scores_matrix() -> void:
	var identity := _make_identity()
	identity.device_id = "00000000-0000-0000-0000-000000000001"
	identity.display_name = "Tester"
	identity.is_setup_complete = true
	identity.leaderboard_data_enabled = true
	assert_true(identity.can_submit_scores(), "All conditions met -> eligible")

	identity.is_setup_complete = false
	assert_false(identity.can_submit_scores(), "Incomplete setup -> ineligible")
	identity.is_setup_complete = true

	identity.display_name = ""
	assert_false(identity.can_submit_scores(), "Empty display_name -> ineligible")
	identity.display_name = "Tester"

	identity.device_id = ""
	assert_false(identity.can_submit_scores(), "Empty device_id -> ineligible")
	identity.device_id = "00000000-0000-0000-0000-000000000001"

	identity.leaderboard_data_enabled = false
	assert_false(identity.can_submit_scores(), "Kill switch disabled -> ineligible")


# ============================================================
# save_local() local-only persistence
# ============================================================

func test_save_local_persists_data_enabled_without_server_sync() -> void:
	var identity := _make_identity()
	identity.complete_setup("LocalOnly", true)
	identity._on_sync_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray())
	_sent_requests.clear()

	identity.leaderboard_data_enabled = false
	identity.save_local()

	assert_eq(_sent_requests.size(), 0, "save_local() must not trigger a server sync")
	assert_false(identity._pending_sync, "save_local() must not mark profile pending_sync")

	var reloaded := _make_identity()
	assert_false(reloaded.leaderboard_data_enabled, "leaderboard_data_enabled=false must survive reload")
	assert_eq(reloaded.display_name, "LocalOnly")
	assert_eq(_sent_requests.size(), 0)


# ============================================================
# Stale-response & version-tracking sync behavior
# ============================================================

func test_sync_profile_noop_before_setup_complete() -> void:
	var identity := _make_identity()
	identity.sync_profile()

	assert_eq(identity._local_version, 0)
	assert_false(identity._pending_sync)
	assert_eq(_sent_requests.size(), 0)


func test_stale_response_triggers_single_followup_with_latest_state() -> void:
	var identity := _make_identity()
	identity.complete_setup("First", true)
	assert_eq(_sent_requests.size(), 1)
	assert_eq(identity._local_version, 1)
	assert_eq(identity._sent_version, 1)
	assert_true(identity._sync_in_flight)

	# Mutate twice while the first request is still in-flight.
	identity.display_name = "Second"
	identity.sync_profile()
	identity.display_name = "Third"
	identity.leaderboard_visible = false
	identity.sync_profile()

	assert_eq(_sent_requests.size(), 1, "Must not send concurrent requests while one is in-flight")
	assert_eq(identity._local_version, 3)
	assert_eq(identity._sent_version, 1)

	# Stale response for version 1 completes: should immediately re-send latest state (version 3).
	identity._on_sync_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray())
	assert_eq(_sent_requests.size(), 2, "Stale completion must dispatch one coalesced follow-up")
	assert_eq(identity._local_version, 3, "Re-send must not bump _local_version again")
	assert_eq(identity._sent_version, 3)
	assert_true(identity._sync_in_flight)
	assert_true(identity._pending_sync)
	assert_eq(_sent_requests[1]["body"]["display_name"], "Third")
	assert_eq(_sent_requests[1]["body"]["visible"], false)

	# Latest response completes: pending_sync clears and persists.
	identity._on_sync_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray())
	assert_eq(_sent_requests.size(), 2)
	assert_false(identity._sync_in_flight)
	assert_false(identity._pending_sync)
	assert_eq(identity._retry_attempt, 0)


func test_failed_sync_schedules_exponential_backoff_and_retries() -> void:
	var identity := _make_identity()
	identity.complete_setup("RetryMe", true)
	assert_eq(_sent_requests.size(), 1)

	# Server 500 keeps _pending_sync and schedules first retry (5s).
	identity._on_sync_completed(HTTPRequest.RESULT_SUCCESS, 500, PackedStringArray(), PackedByteArray())
	assert_false(identity._sync_in_flight)
	assert_true(identity._pending_sync)
	assert_eq(identity._retry_attempt, 1)
	assert_false(identity._retry_timer.is_stopped())
	assert_almost_eq(identity._retry_timer.wait_time, 5.0, 0.01)

	# Trigger retry timeout; simulate immediate transport error on second attempt (10s).
	_next_request_error = ERR_CANT_CONNECT
	identity._on_retry_timeout()
	assert_eq(_sent_requests.size(), 2)
	assert_false(identity._sync_in_flight)
	assert_true(identity._pending_sync)
	assert_eq(identity._retry_attempt, 2)
	assert_almost_eq(identity._retry_timer.wait_time, 10.0, 0.01)

	# Subsequent sync_profile() resets retry backoff and succeeds.
	_next_request_error = OK
	identity.sync_profile()
	assert_eq(identity._retry_attempt, 0)
	assert_eq(_sent_requests.size(), 3)
	identity._on_sync_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), PackedByteArray())
	assert_false(identity._pending_sync)
