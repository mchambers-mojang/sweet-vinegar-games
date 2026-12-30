extends Node

signal score_submission_changed(enabled: bool)
signal score_deletion_started
signal score_deletion_finished(success: bool)
signal profile_synced

## Player identity manager — device UUID, display name, leaderboard visibility,
## and score data transmission preference.
## Persists identity to user://player_identity.cfg and device UUID to user://device_id.txt.
## Syncs profile to the server via PUT /profile on boot and on settings changes.
## leaderboard_data_enabled is local-only and is never synced to the server.
## Offline-safe: queues the sync and retries on the next successful connection.

const DEFAULT_SAVE_PATH := "user://player_identity.cfg"
const DEFAULT_DEVICE_ID_PATH := "user://device_id.txt"

## REST base URL derived from the signaling server (wss:// → https://).
## Single source of truth shared with LeaderboardManager and LeaderboardScreen.
const REST_BASE_URL := "https://carom-signaling-dae9dadjh0h9aqgb.westus3-01.azurewebsites.net"

## Maximum display name length enforced on client and server.
const MAX_DISPLAY_NAME_LENGTH := 20

## Overridable storage paths so unit tests can isolate persistence from user://.
var save_path: String = DEFAULT_SAVE_PATH
var device_id_path: String = DEFAULT_DEVICE_ID_PATH

## Optional sync transport override for tests:
## func(url: String, headers: PackedStringArray, body: String) -> Error.
## When unset (invalid Callable), profile sync uses the internal HTTPRequest node.
var sync_requester: Callable = Callable()

## Unique device identifier, generated once and persisted across launches.
var device_id: String = ""

## Player-chosen display name shown on leaderboards (max 20 chars).
var display_name: String = ""

## Whether this device's scores appear on public leaderboards.
var leaderboard_visible: bool = true

## Kill switch: when false, LeaderboardManager will not POST any score data.
## Persisted locally only — never sent to the server.
var leaderboard_data_enabled: bool = true:
	set(value):
		if leaderboard_data_enabled != value:
			leaderboard_data_enabled = value
			score_submission_changed.emit(value)

## True once the player has completed the first-boot name prompt.
var is_setup_complete: bool = false

## Exponential backoff retry delays in seconds (5s, 10s, 20s, 40s, …, capped at 5 min).
const _RETRY_BASE_DELAY := 5.0
const _RETRY_MAX_DELAY := 300.0

var _pending_sync: bool = false
var _sync_in_flight: bool = false
var _http: HTTPRequest = null
var _retry_timer: Timer = null
var _retry_attempt: int = 0
## Monotonically increasing counter; bumped on every sync_profile() call.
## Used to detect mutations that arrived while a request was in-flight.
var _local_version: int = 0
## Version number captured when the current in-flight request was sent.
## Compared against _local_version in _on_sync_completed to detect stale responses.
var _sent_version: int = 0


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 15.0
	add_child(_http)
	_http.request_completed.connect(_on_sync_completed)
	_retry_timer = Timer.new()
	_retry_timer.one_shot = true
	_retry_timer.timeout.connect(_on_retry_timeout)
	add_child(_retry_timer)
	_load()
	# Retry any queued sync from a previous offline session.
	if is_setup_complete and _pending_sync:
		sync_profile()


## Called by the name prompt screen to finalise first-boot setup.
func complete_setup(new_display_name: String, visible: bool, submit_scores := leaderboard_data_enabled) -> void:
	display_name = new_display_name.strip_edges().substr(0, MAX_DISPLAY_NAME_LENGTH)
	leaderboard_visible = visible
	leaderboard_data_enabled = submit_scores
	is_setup_complete = true
	sync_profile()


## Returns true when this device has a complete profile and score submission is enabled.
func can_submit_scores() -> bool:
	return (
		leaderboard_data_enabled
		and is_setup_complete
		and not device_id.is_empty()
		and not display_name.is_empty()
	)


func is_profile_pending() -> bool:
	return _pending_sync


func retry_pending_profile() -> void:
	if _pending_sync and not _sync_in_flight:
		sync_profile()


## Sync the current profile to the server.
## Safe to call at any time — queues for retry if offline or a request is already in flight.
func sync_profile() -> void:
	if not is_setup_complete:
		return
	_local_version += 1
	_retry_attempt = 0
	if _retry_timer != null:
		_retry_timer.stop()
	_pending_sync = true
	_save()
	if not _can_send_sync() or _sync_in_flight:
		return
	_send_sync_request()


func _can_send_sync() -> bool:
	return sync_requester.is_valid() or _http != null


func _send_sync_request() -> void:
	_sync_in_flight = true
	_sent_version = _local_version
	var body := JSON.stringify({
		"device_id": device_id,
		"display_name": display_name,
		"visible": leaderboard_visible,
	})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _dispatch_sync_request(REST_BASE_URL + "/profile", headers, body)
	if err != OK:
		_sync_in_flight = false
		_schedule_retry()


func _dispatch_sync_request(url: String, headers: PackedStringArray, body: String) -> Error:
	if sync_requester.is_valid():
		return sync_requester.call(url, headers, body)
	if _http == null:
		return ERR_UNAVAILABLE
	return _http.request(url, headers, HTTPClient.METHOD_PUT, body)


func _on_sync_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_sync_in_flight = false
	if result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300:
		if _sent_version != _local_version:
			# A mutation arrived while the request was in-flight; send the latest state.
			# _send_sync_request() is called directly (not sync_profile()) to avoid bumping
			# _local_version again. This is not recursive — it fires one HTTP request per
			# completion, so each re-send requires a full network round-trip.
			_send_sync_request()
		else:
			_pending_sync = false
			_retry_attempt = 0
			_save()
			profile_synced.emit()
	elif _pending_sync:
		_schedule_retry()


func _schedule_retry() -> void:
	var delay := minf(_RETRY_BASE_DELAY * pow(2.0, _retry_attempt), _RETRY_MAX_DELAY)
	_retry_attempt += 1
	if _retry_timer != null and _retry_timer.is_inside_tree():
		_retry_timer.start(delay)


func _on_retry_timeout() -> void:
	if _pending_sync and not _sync_in_flight:
		_send_sync_request()


func _load() -> void:
	# Load or generate the device UUID.
	if FileAccess.file_exists(device_id_path):
		var file := FileAccess.open(device_id_path, FileAccess.READ)
		if file:
			device_id = file.get_as_text().strip_edges()
	if device_id.is_empty():
		device_id = _generate_uuid_v4()
		_save_device_id()

	# Load identity settings.
	var config := ConfigFile.new()
	if config.load(save_path) != OK:
		return
	display_name = config.get_value("profile", "display_name", "")
	leaderboard_visible = config.get_value("profile", "visible", true)
	leaderboard_data_enabled = config.get_value("profile", "data_enabled", true)
	is_setup_complete = config.get_value("profile", "setup_complete", false)
	_pending_sync = config.get_value("profile", "pending_sync", false)


func _save() -> void:
	var config := ConfigFile.new()
	config.load(save_path)
	config.set_value("profile", "display_name", display_name)
	config.set_value("profile", "visible", leaderboard_visible)
	config.set_value("profile", "data_enabled", leaderboard_data_enabled)
	config.set_value("profile", "setup_complete", is_setup_complete)
	config.set_value("profile", "pending_sync", _pending_sync)
	config.save(save_path)


## Persists local-only settings (e.g. leaderboard_data_enabled) without triggering
## a server sync. Use sync_profile() when server-visible fields change.
func save_local() -> void:
	_save()


## Deletes all server-side scores for this device. Optionally enables the
## opt-out kill switch (stop_tracking=true) and purges the profile from the server.
## The callback receives true on success, false on failure.
func delete_all_scores(stop_tracking: bool, callback: Callable) -> void:
	if device_id.is_empty():
		callback.call(false)
		return
	var purge_query := "?purge_profile=true" if stop_tracking else ""
	var url := REST_BASE_URL + "/scores/" + device_id + purge_query
	var http := HTTPRequest.new()
	http.timeout = 15.0
	score_deletion_started.emit()
	add_child(http)
	http.request_completed.connect(func(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
		http.queue_free()
		var success := result == HTTPRequest.RESULT_SUCCESS and response_code == 204
		if success and stop_tracking:
			leaderboard_data_enabled = false
			_save()
		score_deletion_finished.emit(success)
		if callback.is_valid():
			callback.call(success)
	)
	var err := http.request(url, PackedStringArray(), HTTPClient.METHOD_DELETE)
	if err != OK:
		http.queue_free()
		score_deletion_finished.emit(false)
		callback.call(false)


func _save_device_id() -> void:
	var file := FileAccess.open(device_id_path, FileAccess.WRITE)
	if file:
		file.store_string(device_id)


## Generates a random UUID v4 string.
func _generate_uuid_v4() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var b: Array[int] = []
	for i in range(16):
		b.append(rng.randi() % 256)
	b[6] = (b[6] & 0x0f) | 0x40  # version 4
	b[8] = (b[8] & 0x3f) | 0x80  # variant bits
	return "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x" % [
		b[0], b[1], b[2], b[3],
		b[4], b[5],
		b[6], b[7],
		b[8], b[9],
		b[10], b[11], b[12], b[13], b[14], b[15]
	]
