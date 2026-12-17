extends GutTest

## Unit tests for AsyncPuzzleGenerator thread lifecycle, cooperative
## cancellation, stale-callback suppression, restart safety, and overlay helpers.


func test_start_delivers_result_to_main_thread_and_joins_cleanly() -> void:
	var gen := AsyncPuzzleGenerator.new()
	var received: Array = []
	var running_in_callback := {"value": true}
	var ran_on_main_thread := {"value": false}
	var main_thread_id := OS.get_main_thread_id()

	gen.start(
		func(is_cancelled: Callable) -> Dictionary:
			return {"seed": 42, "ok": true, "cancelled": is_cancelled.call()},
		func(result: Variant) -> void:
			running_in_callback["value"] = gen.is_running()
			ran_on_main_thread["value"] = (OS.get_thread_caller_id() == main_thread_id)
			received.append(result)
	)

	assert_true(gen.is_running(), "generator must report running after start()")
	var deadline := Time.get_ticks_msec() + 5000
	while gen.is_running() and Time.get_ticks_msec() < deadline:
		await wait_process_frames(1)

	assert_false(gen.is_running(), "worker thread must be joined after completion")
	assert_false(gen.is_cancelled(), "completed run must not be marked cancelled")
	assert_eq(received.size(), 1, "on_complete must run exactly once")
	assert_eq(received[0], {"seed": 42, "ok": true, "cancelled": false})
	assert_false(running_in_callback["value"],
			"worker thread must already be joined before on_complete runs")
	assert_true(ran_on_main_thread["value"],
			"on_complete must run on the main thread")


func test_cancel_before_completion_suppresses_callback_and_joins_cleanly() -> void:
	var gen := AsyncPuzzleGenerator.new()
	var callback_called := {"value": false}
	var worker_observed_cancel := {"value": false}
	var mutex := Mutex.new()

	gen.start(
		func(is_cancelled: Callable) -> Dictionary:
			var stop_at := Time.get_ticks_msec() + 5000
			while Time.get_ticks_msec() < stop_at:
				if is_cancelled.call():
					mutex.lock()
					worker_observed_cancel["value"] = true
					mutex.unlock()
					return {"aborted": true}
				OS.delay_msec(1)
			return {"aborted": false},
		func(_result: Variant) -> void:
			callback_called["value"] = true
	)

	# Give the OS thread a brief window to start polling cancellation.
	await get_tree().create_timer(0.02).timeout

	var start_ms := Time.get_ticks_msec()
	gen.cancel()
	var elapsed_ms := Time.get_ticks_msec() - start_ms

	await wait_process_frames(2)

	assert_false(gen.is_running(), "cancel() must join and clear the worker thread")
	assert_true(gen.is_cancelled(), "cancel() must mark generator as cancelled")
	assert_lt(elapsed_ms, 500, "cooperative cancellation must join promptly")
	assert_false(callback_called["value"],
			"on_complete must not fire after cancel()")
	mutex.lock()
	var observed: bool = worker_observed_cancel["value"]
	mutex.unlock()
	assert_true(observed, "worker must observe cooperative cancel_check == true")


func test_cancel_after_deferred_enqueue_suppresses_callback() -> void:
	var gen := AsyncPuzzleGenerator.new()
	var callback_called := {"value": false}
	var worker_finished := {"value": false}
	var mutex := Mutex.new()

	gen.start(
		func(_is_cancelled: Callable) -> Dictionary:
			mutex.lock()
			worker_finished["value"] = true
			mutex.unlock()
			return {"done": true},
		func(_result: Variant) -> void:
			callback_called["value"] = true
	)

	# Wait synchronously on the main thread (without yielding to idle) so the
	# worker completes and queues its call_deferred before cancel() runs.
	var wait_until := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < wait_until:
		mutex.lock()
		var done: bool = worker_finished["value"]
		mutex.unlock()
		if done:
			OS.delay_msec(5)
			break
		OS.delay_msec(1)

	gen.cancel()
	await wait_process_frames(2)

	assert_false(gen.is_running())
	assert_true(gen.is_cancelled())
	assert_false(callback_called["value"],
			"queued deferred completion must be suppressed once cancelled")


func test_cancel_when_idle_and_repeated_cancel_are_safe() -> void:
	var gen := AsyncPuzzleGenerator.new()
	assert_false(gen.is_running())
	assert_false(gen.is_cancelled())

	gen.cancel()
	assert_false(gen.is_running())
	assert_true(gen.is_cancelled())

	gen.cancel()
	assert_false(gen.is_running())
	assert_true(gen.is_cancelled())


func test_restart_cancels_prior_run_and_delivers_only_latest_result() -> void:
	var gen := AsyncPuzzleGenerator.new()
	var first_calls := {"count": 0}
	var second_results: Array = []

	gen.start(
		func(is_cancelled: Callable) -> Dictionary:
			var stop_at := Time.get_ticks_msec() + 5000
			while Time.get_ticks_msec() < stop_at and not is_cancelled.call():
				OS.delay_msec(1)
			return {"run": 1},
		func(_result: Variant) -> void:
			first_calls["count"] += 1
	)

	# Immediately restart with a second run — must cancel/join run 1 safely.
	gen.start(
		func(_is_cancelled: Callable) -> Dictionary:
			return {"run": 2},
		func(result: Variant) -> void:
			second_results.append(result)
	)

	var deadline := Time.get_ticks_msec() + 5000
	while gen.is_running() and Time.get_ticks_msec() < deadline:
		await wait_process_frames(1)
	await wait_process_frames(2)

	assert_false(gen.is_running())
	assert_false(gen.is_cancelled())
	assert_eq(first_calls["count"], 0, "superseded run callback must never fire")
	assert_eq(second_results, [{"run": 2}], "latest run result must be delivered")


func test_overlay_and_label_spinner_lifecycle() -> void:
	var host := Control.new()
	add_child_autofree(host)
	var gen := AsyncPuzzleGenerator.new()

	gen.show_overlay(host, "Generating puzzle")
	var overlay := host.get_node_or_null(AsyncPuzzleGenerator.OVERLAY_NODE_NAME) as Label
	assert_not_null(overlay, "show_overlay() must create the overlay label")
	assert_true(overlay.visible, "overlay must be visible after show_overlay()")
	assert_eq(overlay.text, "Generating puzzle")

	gen.hide_overlay()
	assert_false(overlay.visible, "hide_overlay() must hide the overlay label")

	var status_label := Label.new()
	host.add_child(status_label)
	gen.animate_label(host, status_label, "Generating")
	assert_eq(status_label.text, "Generating")

	gen.cancel()
	assert_eq(status_label.text, "", "cancel() must clear animated external label text")
