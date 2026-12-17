extends GutTest

const AppThemeScript := preload("res://scripts/autoload/app_theme.gd")


func make_app_theme() -> Node:
	var app_theme := Node.new()
	app_theme.set_script(AppThemeScript)
	# These tests intentionally target popup helper methods directly and do not
	# require full _ready() autoload setup.
	return app_theme


func test_force_popup_opacity_sets_option_button_popup_non_transparent() -> void:
	var app_theme := make_app_theme()
	add_child_autofree(app_theme)
	var option := OptionButton.new()
	add_child_autofree(option)
	option.get_popup().transparent = true

	app_theme._force_popup_opacity(option)

	assert_false(option.get_popup().transparent)


func test_force_popup_opacity_sets_color_picker_popup_non_transparent() -> void:
	var app_theme := make_app_theme()
	add_child_autofree(app_theme)
	var picker := ColorPickerButton.new()
	add_child_autofree(picker)
	picker.get_popup().transparent = true

	app_theme._force_popup_opacity(picker)

	assert_false(picker.get_popup().transparent)


func test_on_node_added_applies_popup_fix_for_nested_dropdowns() -> void:
	var app_theme := make_app_theme()
	add_child_autofree(app_theme)
	var root := VBoxContainer.new()
	add_child_autofree(root)
	var option := OptionButton.new()
	option.get_popup().transparent = true
	root.add_child(option)

	app_theme._on_node_added(root)

	assert_false(option.get_popup().transparent)


class _DummyThemeTarget extends Control:
	var apply_count: int = 0

	func apply_theme() -> void:
		apply_count += 1


func test_bind_theme_changed_invoke_immediately_controls_initial_call() -> void:
	var app_theme := make_app_theme()
	autofree(app_theme)
	var immediate_target := _DummyThemeTarget.new()
	var deferred_target := _DummyThemeTarget.new()
	add_child_autofree(immediate_target)
	add_child_autofree(deferred_target)

	app_theme.bind_theme_changed(immediate_target, immediate_target.apply_theme, true)
	app_theme.bind_theme_changed(deferred_target, deferred_target.apply_theme, false)

	assert_eq(immediate_target.apply_count, 1)
	assert_eq(deferred_target.apply_count, 0)


func test_bind_theme_changed_invokes_callback_while_in_tree() -> void:
	var app_theme := make_app_theme()
	autofree(app_theme)
	var target := _DummyThemeTarget.new()
	add_child_autofree(target)

	app_theme.bind_theme_changed(target, target.apply_theme, false)
	assert_eq(target.apply_count, 0)

	app_theme.theme_changed.emit(true)
	assert_eq(target.apply_count, 1)

	app_theme.theme_changed.emit(false)
	assert_eq(target.apply_count, 2)


func test_bind_theme_changed_disconnects_on_queue_free() -> void:
	var app_theme := make_app_theme()
	autofree(app_theme)
	var baseline: int = app_theme.theme_changed.get_connections().size()
	var target := _DummyThemeTarget.new()
	add_child(target)

	var calls := [0]
	app_theme.bind_theme_changed(target, func() -> void: calls[0] += 1, false)
	assert_eq(app_theme.theme_changed.get_connections().size(), baseline + 1)

	target.queue_free()
	# Emitting before frame cleanup must not invoke callback on a dying node.
	app_theme.theme_changed.emit(true)
	assert_eq(calls[0], 0)

	await get_tree().process_frame

	assert_eq(app_theme.theme_changed.get_connections().size(), baseline)
	app_theme.theme_changed.emit(false)
	assert_eq(calls[0], 0)


func test_bind_theme_changed_disconnects_on_remove_and_free() -> void:
	var app_theme := make_app_theme()
	autofree(app_theme)
	var baseline: int = app_theme.theme_changed.get_connections().size()
	var target := _DummyThemeTarget.new()
	add_child(target)

	var calls := [0]
	app_theme.bind_theme_changed(target, func() -> void: calls[0] += 1, false)
	assert_eq(app_theme.theme_changed.get_connections().size(), baseline + 1)

	remove_child(target)
	target.free()

	assert_eq(app_theme.theme_changed.get_connections().size(), baseline)
	app_theme.theme_changed.emit(true)
	assert_eq(calls[0], 0)


func test_bind_theme_changed_simulates_push_pop_disconnect_and_refresh() -> void:
	var app_theme := make_app_theme()
	autofree(app_theme)
	var baseline: int = app_theme.theme_changed.get_connections().size()
	var target := _DummyThemeTarget.new()
	add_child(target)

	app_theme.bind_theme_changed(target, target.apply_theme)
	assert_eq(target.apply_count, 1)
	assert_eq(app_theme.theme_changed.get_connections().size(), baseline + 1)

	# Simulate SceneTransition.push(): node leaves tree and stays alive off-tree.
	remove_child(target)
	assert_eq(app_theme.theme_changed.get_connections().size(), baseline)

	# Theme changes while pushed (e.g. in Settings) must not call off-tree target.
	app_theme.theme_changed.emit(true)
	assert_eq(target.apply_count, 1)

	# Simulate SceneTransition.pop(): re-entering reconnects and refreshes immediately.
	add_child(target)
	assert_eq(app_theme.theme_changed.get_connections().size(), baseline + 1)
	assert_eq(target.apply_count, 2)

	# Subsequent theme changes while back in tree continue invoking apply_fn.
	app_theme.theme_changed.emit(false)
	assert_eq(target.apply_count, 3)

	remove_child(target)
	target.free()
	assert_eq(app_theme.theme_changed.get_connections().size(), baseline)


func test_bind_theme_changed_off_tree_node_connects_on_tree_entered() -> void:
	var app_theme := make_app_theme()
	autofree(app_theme)
	var baseline: int = app_theme.theme_changed.get_connections().size()
	var target := _DummyThemeTarget.new()

	app_theme.bind_theme_changed(target, target.apply_theme, false)
	assert_eq(target.apply_count, 0)
	assert_eq(app_theme.theme_changed.get_connections().size(), baseline)

	app_theme.theme_changed.emit(true)
	assert_eq(target.apply_count, 0)

	add_child_autofree(target)
	assert_eq(app_theme.theme_changed.get_connections().size(), baseline + 1)
	assert_eq(target.apply_count, 1)

	app_theme.theme_changed.emit(false)
	assert_eq(target.apply_count, 2)


func test_bind_theme_changed_guards_against_double_connection() -> void:
	var app_theme := make_app_theme()
	autofree(app_theme)
	var baseline: int = app_theme.theme_changed.get_connections().size()
	var target := _DummyThemeTarget.new()
	add_child_autofree(target)

	app_theme.bind_theme_changed(target, target.apply_theme, false)
	app_theme.bind_theme_changed(target, target.apply_theme, false)

	assert_eq(app_theme.theme_changed.get_connections().size(), baseline + 1)
	app_theme.theme_changed.emit(true)
	assert_eq(target.apply_count, 1)


func test_bind_theme_changed_on_autoload_cleans_up_back_to_baseline() -> void:
	var baseline: int = AppTheme.theme_changed.get_connections().size()
	var target := _DummyThemeTarget.new()
	add_child(target)

	AppTheme.bind_theme_changed(target, target.apply_theme)
	assert_eq(target.apply_count, 1)
	assert_eq(AppTheme.theme_changed.get_connections().size(), baseline + 1)

	target.queue_free()
	await get_tree().process_frame

	assert_eq(AppTheme.theme_changed.get_connections().size(), baseline)
