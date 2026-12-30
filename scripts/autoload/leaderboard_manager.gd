extends Node

## Keep eligible results until the server acknowledges them, even across restarts.
signal queue_changed
signal score_synced(game_id: String, mode: String)

const History := preload("res://scripts/menu/leaderboard_history.gd")
const RETRY_MAX_SECONDS := 300.0

var queue_path := "user://leaderboard_queue.json"
var _queue: Array[Dictionary] = []
var _active: HTTPRequest
var _retry := Timer.new()
var _delay := 5.0
var _deleting := false
var _save_failed := false
var _rejected := 0
var _synced := 0


func _ready() -> void:
	_retry.one_shot = true
	_retry.timeout.connect(_send_next)
	add_child(_retry)
	GameEvents.leaderboard_score_ready.connect(_on_leaderboard_score_ready)
	PlayerIdentity.score_submission_changed.connect(_on_submission_changed)
	PlayerIdentity.score_deletion_started.connect(_on_deletion_started)
	PlayerIdentity.score_deletion_finished.connect(_on_deletion_finished)
	PlayerIdentity.profile_synced.connect(_send_next)
	_load_queue()
	_send_next()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and is_node_ready():
		retry_now()


func _on_leaderboard_score_ready(game_id: String, mode: String, value: float, puzzle_code: String) -> void:
	if not PlayerIdentity.can_submit_scores() or _deleting:
		return
	var score := {"game": game_id, "mode": mode, "value": value}
	if not puzzle_code.is_empty():
		score["puzzle_code"] = puzzle_code
	if _enqueue(score):
		_save_queue()
	_send_next()


func _enqueue(score: Dictionary) -> bool:
	for queued in _queue:
		if queued.game == score.game and queued.mode == score.mode and queued.value == score.value:
			if not queued.has("puzzle_code") and score.has("puzzle_code"):
				queued["puzzle_code"] = score.puzzle_code
				return true
			return false
	score["device_id"] = PlayerIdentity.device_id
	_queue.append(score)
	return true


func resubmit_replay(replay_id: String) -> String:
	if not PlayerIdentity.can_submit_scores() or _deleting:
		return "Score submission unavailable"
	for replay in ReplaySystem.get_local_metadata():
		if replay.get("id") != replay_id:
			continue
		var score := History.from_replay(replay)
		if score.is_empty():
			break
		if _enqueue(score):
			_save_queue()
		retry_now()
		return status_text()
	return "No ranked result for this replay"


## Only an explicit player action can republish historical results. Imported
## recordings are never indexed and don't enter this path.
func recover_local_scores() -> void:
	if not PlayerIdentity.can_submit_scores() or _deleting:
		return
	_rejected = 0
	_synced = 0
	for replay in ReplaySystem.get_local_metadata():
		var score := History.from_replay(replay)
		if not score.is_empty():
			_enqueue(score)
	for game in GameRegistry.ENTRIES:
		if not game.menu_config or game.menu_config.leaderboard_modes.is_empty():
			continue
		for entry in GameStatsManager.get_history(game.id):
			if entry is Dictionary:
				var score := History.from_history(game.menu_config, entry)
				if not score.is_empty():
					_enqueue(score)
	_save_queue()
	retry_now()


func retry_now() -> void:
	if _queue.is_empty() or _deleting or not PlayerIdentity.can_submit_scores():
		return
	_retry.stop()
	PlayerIdentity.retry_pending_profile()
	_send_next()


func has_pending_scores() -> bool:
	return not _queue.is_empty()


func status_text() -> String:
	if _save_failed:
		return "Couldn't save pending scores on this device."
	if _deleting:
		return "Deleting scores…"
	if not _queue.is_empty():
		var action := "Syncing" if _active else "Waiting to retry"
		return "%s: %d pending" % [action, _queue.size()]
	if _rejected > 0:
		return "%d synced · %d rejected by the leaderboard" % [_synced, _rejected]
	return "Scores synced" if _synced > 0 else "No pending scores"


func _send_next() -> void:
	if _active or _deleting or not _retry.is_stopped() or _queue.is_empty() or not PlayerIdentity.can_submit_scores():
		return
	# Wait for the latest display name and public visibility preference to reach the server.
	if PlayerIdentity.is_profile_pending():
		return
	# Try the best first, but keep alternatives until the server validates it.
	# An impossibly fast time must not displace a valid slower finish.
	var score := _queue.front() as Dictionary
	for candidate in _queue:
		if _better(candidate, score):
			score = candidate
	if score.device_id != PlayerIdentity.device_id:
		_clear()
		return
	_active = HTTPRequest.new()
	_active.timeout = 15.0
	add_child(_active)
	_active.request_completed.connect(_on_request_done.bind(_active, score))
	var err := _post(_active, score)
	if err != OK:
		_on_request_done(HTTPRequest.RESULT_CANT_CONNECT, 0, [], PackedByteArray(), _active, score)
	else:
		queue_changed.emit()


static func _better(a: Dictionary, b: Dictionary) -> bool:
	if a.game != b.game or a.mode != b.mode:
		return false
	return a.value > b.value if a.game == "blockudoku" else a.value < b.value


func _post(http: HTTPRequest, score: Dictionary) -> Error:
	return http.request(PlayerIdentity.REST_BASE_URL + "/scores",
			PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, JSON.stringify(score))


func _on_request_done(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray,
		http: HTTPRequest, score: Dictionary) -> void:
	if http != _active:
		return
	_active.queue_free()
	_active = null
	var delivered := result == HTTPRequest.RESULT_SUCCESS
	var json := JSON.new()
	var response: Variant = null
	if delivered and status == 200 and json.parse(body.get_string_from_utf8()) == OK:
		response = json.data
	if response is Dictionary and response.get("accepted") is bool and response.get("personal_best") is float \
			and is_finite(response.personal_best):
		_synced += 1
		_queue.erase(score)
		_queue = _queue.filter(func(other: Dictionary) -> bool: return not _better(score, other))
		score_synced.emit(score.game, score.mode)
	elif delivered and status >= 400 and status < 500 and status not in [404, 408, 429]:
		_rejected += 1
		_queue.erase(score)
		push_warning("Leaderboard rejected %s/%s (HTTP %d)" % [score.game, score.mode, status])
	else:
		_retry.start(_delay)
		_delay = minf(_delay * 2.0, RETRY_MAX_SECONDS)
		if delivered and status == 404:
			PlayerIdentity.sync_profile()
		queue_changed.emit()
		return
	_delay = 5.0
	_save_queue()
	_send_next.call_deferred()


func _on_submission_changed(enabled: bool) -> void:
	if not enabled:
		_clear()
	else:
		queue_changed.emit()


func _on_deletion_started() -> void:
	_deleting = true
	_stop_sending()
	queue_changed.emit()


func _on_deletion_finished(success: bool) -> void:
	_deleting = false
	if success:
		_clear()
	else:
		_send_next()
		queue_changed.emit()


func _stop_sending() -> void:
	_retry.stop()
	_delay = 5.0
	if _active:
		_active.cancel_request()
		_active.queue_free()
		_active = null


func _clear() -> void:
	_stop_sending()
	_queue.clear()
	_synced = 0
	_rejected = 0
	_save_queue()


func _save_queue() -> void:
	var err := OK
	if _queue.is_empty():
		if FileAccess.file_exists(queue_path):
			err = DirAccess.remove_absolute(queue_path)
	else:
		var tmp := queue_path + ".tmp"
		var file := FileAccess.open(tmp, FileAccess.WRITE)
		if not file:
			err = FileAccess.get_open_error()
		elif not file.store_string(JSON.stringify(_queue, "", true, true)):
			err = ERR_FILE_CANT_WRITE
		else:
			file.flush()
			err = file.get_error()
			file.close()
			if err == OK:
				err = DirAccess.rename_absolute(tmp, queue_path)
		if err != OK and FileAccess.file_exists(tmp):
			if file and file.is_open():
				file.close()
			DirAccess.remove_absolute(tmp)
	_save_failed = err != OK
	if _save_failed:
		push_warning("Could not save leaderboard queue: " + error_string(err))
	queue_changed.emit()


func _load_queue() -> void:
	if not FileAccess.file_exists(queue_path):
		return
	if not PlayerIdentity.leaderboard_data_enabled:
		_clear()
		return
	var file := FileAccess.open(queue_path, FileAccess.READ)
	if not file:
		_save_failed = true
		push_warning("Could not read leaderboard queue: " + error_string(FileAccess.get_open_error()))
		return
	var json := JSON.new()
	var err := json.parse(file.get_as_text())
	file.close()
	if err != OK or not json.data is Array:
		_save_failed = true
		push_warning("Invalid leaderboard queue")
		return
	var saved: Array = json.data
	for score in saved:
		if not score is Dictionary or score.get("device_id") != PlayerIdentity.device_id \
				or not score.get("game") is String or not score.get("mode") is String \
				or not score.get("value") is float or not is_finite(score.value) \
				or not score.get("puzzle_code", "") is String:
			push_warning("Skipping invalid or unrelated queued score")
			continue
		var entry := {"game": score.game, "mode": score.mode, "value": score.value}
		if score.has("puzzle_code"):
			entry["puzzle_code"] = score.puzzle_code
		_enqueue(entry)
	if _queue.size() != saved.size():
		_save_queue()
