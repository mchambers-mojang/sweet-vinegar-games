extends CollectionPage

const TrophyBanner := preload("res://scripts/achievements/trophy_banner.gd")
const Medal := preload("res://scripts/achievements/achievement_medal.gd")
const TROPHY_ICON := preload("res://assets/icons/trophy.svg")
const CHECK_ICON := preload("res://assets/icons/rule_check.svg")

var _category := ""
var _overview_scroll := 0
var _detail_id := ""
var _return_focus: Control
var _refresh_pending := false
var _detail_tween: Tween


func _ready() -> void:
	setup_page("Achievements", Scenes.ACHIEVEMENTS)
	back_button.pressed.connect(_back)
	%Detail.add_theme_stylebox_override("panel", MenuStyle.panel(Color("010711a8"), 0))
	%Detail.resized.connect(_fit_detail)
	get_viewport().size_changed.connect(_fit_detail)
	%Detail.gui_input.connect(_on_backdrop_input)
	%DetailContent.minimum_size_changed.connect(_fit_detail)
	%DetailHeader.minimum_size_changed.connect(_fit_detail)
	%DetailDone.pressed.connect(_back)
	%DetailCard.resized.connect(func() -> void: %DetailCard.pivot_offset = %DetailCard.size * 0.5)
	PlatformSettings.settings_changed.connect(_sync_motion)
	AppTheme.bind_theme_changed(self, _build_ui)
	AchievementEngine.achievement_unlocked.connect(_request_refresh.unbind(2))
	GameStatsManager.stats_recorded.connect(_request_refresh.unbind(1))


func _request_refresh() -> void:
	# One stats check can unlock a prerequisite and then advance its successor.
	if not _refresh_pending:
		_refresh_pending = true
		_build_ui.call_deferred()


func _build_ui() -> void:
	_refresh_pending = false
	if not is_inside_tree():
		return
	var awards := AchievementEngine.get_achievement_snapshot().filter(
			func(award: Dictionary) -> bool: return AchievementCatalog.is_available(award.id))
	_clear(columns)
	if _category.is_empty():
		back_button.accessibility_name = "Back to games"
		_build_overview(awards)
	else:
		back_button.accessibility_name = "Back to categories"
		_build_category(_in_category(awards, _category))
	if not _detail_id.is_empty():
		for award in awards:
			if award.id == _detail_id:
				_show_detail(award)
				break


func _build_overview(awards: Array[Dictionary]) -> void:
	var summary := _stack(10)
	summary.size_flags_vertical = SIZE_SHRINK_BEGIN
	columns.add_child(summary)
	summary.add_child(TrophyBanner.new(awards))
	var candidates := awards.filter(func(a: Dictionary) -> bool: return a.is_visible and not a.unlocked)
	var near := candidates.filter(func(a: Dictionary) -> bool: return a.current_value > 0)
	if not candidates.is_empty():
		var heading := MenuStyle.section("Start here" if near.is_empty() else "Almost there")
		heading.custom_minimum_size.y = 33
		heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		summary.add_child(heading)
		if not near.is_empty():
			near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.current_value * b.target_value > b.current_value * a.target_value
			)
			candidates = near
		for award in candidates.slice(0, 2):
			_add_award(summary, award)

	var categories := _stack(10)
	categories.size_flags_vertical = SIZE_SHRINK_BEGIN
	columns.add_child(categories)
	var heading := MenuStyle.section("By category")
	heading.custom_minimum_size.y = 20
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	categories.add_child(heading)
	var panel := PanelContainer.new()
	panel.mouse_filter = MOUSE_FILTER_PASS
	panel.add_theme_stylebox_override("panel", MenuStyle.card())
	categories.add_child(panel)
	var list := _stack(0)
	list.name = "Categories"
	panel.add_child(list)
	for category in _get_ordered_categories(awards):
		var items := _in_category(awards, category)
		_add_category_row(list, category, _unlocked_count(items), items.size())


func _get_ordered_categories(awards: Array[Dictionary]) -> Array[String]:
	var remaining: Array[String] = []
	for award in awards:
		if not remaining.has(award.category):
			remaining.append(award.category)
	var ordered: Array[String] = []
	if remaining.has("General"):
		ordered.append("General")
		remaining.erase("General")
	for entry in GameRegistry.ENTRIES:
		if remaining.has(entry.title):
			ordered.append(entry.title)
			remaining.erase(entry.title)
	remaining.sort()
	ordered.append_array(remaining)
	return ordered


func _in_category(awards: Array[Dictionary], category: String) -> Array[Dictionary]:
	return awards.filter(func(a: Dictionary) -> bool: return a.category == category)


func _unlocked_count(awards: Array[Dictionary]) -> int:
	return awards.filter(func(a: Dictionary) -> bool: return a.unlocked).size()


func _add_category_row(list: VBoxContainer, category: String, unlocked: int, total: int) -> void:
	if list.get_child_count() > 0:
		var divider := ColorRect.new()
		divider.color = Color(MenuStyle.ink(), 0.14)
		divider.custom_minimum_size.y = 1
		divider.mouse_filter = MOUSE_FILTER_IGNORE
		list.add_child(divider)
	var row := _row()
	row.add_child(_thumbnail(category))
	var copy := _stack(7)
	copy.add_child(_label(category, 16, MenuStyle.ink(), true))
	copy.add_child(_meter(unlocked, total, 4))
	row.add_child(copy)
	row.add_child(_label("%d / %d" % [unlocked, total], 13, MenuStyle.muted()))
	row.add_child(_label("›", 21, MenuStyle.muted()))
	var button := _add_action(list, row, "%s, %d of %d unlocked" % [category, unlocked, total], false)
	button.pressed.connect(_open_category.bind(category))


func _open_category(category: String) -> void:
	_overview_scroll = scroll.scroll_vertical
	_category = category
	_build_ui()
	scroll.scroll_vertical = 0


func _build_category(awards: Array[Dictionary]) -> void:
	var content := _stack(18)
	content.size_flags_vertical = SIZE_SHRINK_BEGIN
	columns.add_child(content)
	var header := _row()
	header.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	header.add_child(_thumbnail(_category, 66))
	var copy := _stack(3)
	copy.add_child(_label(_category, 23, MenuStyle.ink(), true))
	copy.add_child(_label("%d of %d unlocked" % [_unlocked_count(awards), awards.size()], 15, MenuStyle.muted()))
	header.add_child(copy)
	content.add_child(header)
	var list := GridContainer.new()
	list.name = "AwardList"
	list.add_theme_constant_override("h_separation", 12)
	list.add_theme_constant_override("v_separation", 10)
	list.resized.connect(func() -> void: list.columns = 2 if list.size.x >= 720 else 1)
	content.add_child(list)
	for award in awards:
		_add_award(list, award)


func _add_award(parent: Container, award: Dictionary) -> void:
	var row := _row()
	row.add_child(Medal.new(award))
	var copy := _stack(3)
	row.add_child(copy)
	var title := _title(award)
	copy.add_child(_label(title, 16, MenuStyle.ink(), true))
	var tier := _label(award.tier.to_upper(), 11, MenuStyle.muted(), true)
	copy.add_child(tier)
	var note := _description(award)
	if award.unlocked:
		note = _unlock_date(award)
		row.add_child(_icon(CHECK_ICON, 16, MenuStyle.accent()))
	var description := _label(note, 13, MenuStyle.muted())
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_child(description)
	var caption := "%s, %s, %s" % [title, award.tier, note]
	if award.is_visible and not award.unlocked:
		copy.add_child(_progress(award))
		caption += ", %d of %d" % [award.current_value, award.target_value]
	var button := _add_action(parent, row, caption, true)
	if award.unlocked:
		var panel := button.get_parent() as PanelContainer
		var metal: Color = Medal.METAL[award.tier]
		var frame := MenuStyle.panel(Color(MenuStyle.ink(), 0.07), 18, Color(metal, 0.42))
		frame.border_width_left = 3
		panel.add_theme_stylebox_override("panel", frame)
	button.pressed.connect(_show_detail.bind(award))


func _title(award: Dictionary) -> String:
	return award.title if award.is_visible else "Hidden achievement"


func _description(award: Dictionary) -> String:
	return award.description if award.is_visible else "Keep playing to reveal this achievement."


func _unlock_date(award: Dictionary) -> String:
	if award.unlocked_at <= 0:
		return "Unlocked"
	return "Unlocked · " + Time.get_date_string_from_unix_time(award.unlocked_at)


func _progress(award: Dictionary) -> HBoxContainer:
	var line := _row()
	line.add_child(_meter(award.current_value, award.target_value, 6))
	line.add_child(_label("%d / %d" % [award.current_value, award.target_value], 12, MenuStyle.accent(), true))
	return line


func _show_detail(award: Dictionary) -> void:
	var opening := _detail_id.is_empty()
	if opening:
		_return_focus = get_viewport().gui_get_focus_owner()
	else:
		_finish_detail_animation()
	_detail_id = award.id
	$MarginContainer.focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED
	$MarginContainer.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	%Detail.show()
	_fit_detail()
	var edge := MenuStyle.ink()
	if award.unlocked:
		edge = Medal.METAL[award.tier]
	var card := MenuStyle.panel(MenuStyle.background().lerp(MenuStyle.ink(), 0.06), 24, Color(edge, 0.44))
	card.set_content_margin_all(20)
	card.shadow_color = Color(0, 0, 0, 0.28)
	card.shadow_size = 24
	%DetailCard.add_theme_stylebox_override("panel", card)
	%DetailCard.modulate = MenuStyle.content_tint()
	var content: VBoxContainer = %DetailContent
	_clear(content)
	var header: HBoxContainer = %DetailHeader
	_clear(header)
	var title := _label(_title(award), 21, MenuStyle.ink(), true)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(title)
	var close := Button.new()
	close.text = "×"
	close.custom_minimum_size = Vector2(44, 44)
	close.accessibility_name = "Close"
	close.add_theme_font_size_override("font_size", 22)
	MenuStyle.circle(close)
	close.pressed.connect(_back)
	header.add_child(close)
	var medal := Medal.new(award, true)
	content.add_child(medal)
	if opening:
		medal.celebrate()
	var meta := _label("%s · %s" % [award.category, award.tier], 16, MenuStyle.ink(), true)
	meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(meta)
	var description := _label(_description(award), 15, MenuStyle.muted())
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(description)
	if award.unlocked:
		var date := _label(_unlock_date(award), 16, MenuStyle.accent(), true)
		date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		content.add_child(date)
	elif award.is_visible:
		content.add_child(_progress(award))
	if award.is_visible and not award.reward_type.is_empty() and not award.reward_id.is_empty():
		var reward := _label("Reward: %s · %s" % [award.reward_type, award.reward_id], 15, MenuStyle.ink())
		reward.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reward.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		content.add_child(reward)
	var done: Button = %DetailDone
	MenuStyle.primary(done, MenuStyle.accent())
	done.grab_focus()
	if opening and not PlatformSettings.reduce_motion:
		%DetailCard.scale = Vector2.ONE * 0.96
		%DetailCard.modulate.a = 0.0
		_detail_tween = create_tween().set_parallel(true)
		_detail_tween.tween_property(%DetailCard, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_detail_tween.tween_property(%DetailCard, "modulate:a", 1.0, 0.18)


func _sync_motion() -> void:
	if PlatformSettings.reduce_motion:
		_finish_detail_animation()


func _finish_detail_animation() -> void:
	if _detail_tween:
		_detail_tween.kill()
	%DetailCard.scale = Vector2.ONE
	%DetailCard.modulate.a = 1.0


func _fit_detail() -> void:
	SafeAreaManager.apply(%DetailMargins)
	var insets := SafeAreaManager.get_insets()
	var available := get_viewport().get_visible_rect().size
	%DetailCard.custom_minimum_size.x = minf(382, available.x - insets.left - insets.right)
	var fixed_height: float = %DetailHeader.get_combined_minimum_size().y + %DetailDone.get_combined_minimum_size().y
	fixed_height += 40 + 2 * %DetailFrame.get_theme_constant("separation")
	%DetailScroll.custom_minimum_size.y = minf(%DetailContent.get_combined_minimum_size().y,
			maxf(0, available.y - insets.top - insets.bottom - fixed_height))


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_back()


func _back() -> void:
	if not _detail_id.is_empty():
		_detail_id = ""
		_finish_detail_animation()
		%Detail.hide()
		$MarginContainer.focus_behavior_recursive = FOCUS_BEHAVIOR_INHERITED
		$MarginContainer.mouse_behavior_recursive = MOUSE_BEHAVIOR_INHERITED
		if is_instance_valid(_return_focus) and _return_focus.is_inside_tree():
			_return_focus.grab_focus()
	elif not _category.is_empty():
		_category = ""
		_build_ui()
		# Changing the bar during sort_children updates its value but cannot queue
		# the second layout that moves the content to that value.
		if not scroll.sort_children.is_connected(_restore_overview_scroll):
			scroll.sort_children.connect(_restore_overview_scroll, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
	else:
		SceneTransition.navigate(Scenes.GAME_PICKER)


func _restore_overview_scroll() -> void:
	if _category.is_empty():
		scroll.scroll_vertical = _overview_scroll


func _thumbnail(category: String, side := 41) -> Control:
	for entry in GameRegistry.ENTRIES:
		if entry.title == category and entry.cover:
			return _icon(entry.cover, side, Color.WHITE)
	if side > 41:
		return _icon(TrophyBanner.TROPHY, side, Color.WHITE)
	var tile := PanelContainer.new()
	tile.size_flags_vertical = SIZE_SHRINK_CENTER
	tile.custom_minimum_size = Vector2.ONE * side
	tile.add_theme_stylebox_override("panel", MenuStyle.panel(Color(MenuStyle.ink(), 0.05), 11))
	tile.add_child(_icon(TROPHY_ICON, 21, MenuStyle.accent()))
	return tile


func _icon(texture: Texture2D, side: int, tint: Color) -> TextureRect:
	var image := TextureRect.new()
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.custom_minimum_size = Vector2.ONE * side
	image.size_flags_horizontal = SIZE_SHRINK_CENTER
	image.size_flags_vertical = SIZE_SHRINK_CENTER
	image.modulate = tint
	return image


func _meter(value: int, target: int, height: int) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.size_flags_vertical = SIZE_SHRINK_CENTER
	bar.custom_minimum_size.y = height
	bar.max_value = target
	bar.value = value
	bar.add_theme_stylebox_override("background", MenuStyle.panel(Color(MenuStyle.muted(), 0.18), 3))
	bar.add_theme_stylebox_override("fill", MenuStyle.panel(MenuStyle.accent(), 3))
	return bar


func _add_action(parent: Container, content: Control, caption: String, card: bool) -> Button:
	# Size to the wrapped copy, with a single focus and tap target over the entire row.
	var panel := PanelContainer.new()
	panel.mouse_filter = MOUSE_FILTER_PASS
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.custom_minimum_size.y = 90 if card else 70
	panel.add_theme_stylebox_override("panel", MenuStyle.card() if card else StyleBoxEmpty.new())
	parent.add_child(panel)
	var padding := MarginContainer.new()
	padding.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	padding.add_theme_constant_override("margin_left", 13)
	padding.add_theme_constant_override("margin_right", 15)
	padding.add_theme_constant_override("margin_top", 12)
	padding.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(padding)
	padding.add_child(content)
	var button := Button.new()
	button.accessibility_name = caption
	MenuStyle.button(button, MenuStyle.accent(), Color.TRANSPARENT, Color.TRANSPARENT, 18)
	panel.add_child(button)
	return button


func _stack(gap: int) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = SIZE_EXPAND_FILL
	stack.size_flags_vertical = SIZE_SHRINK_CENTER
	stack.add_theme_constant_override("separation", gap)
	return stack


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.size_flags_vertical = SIZE_SHRINK_CENTER
	return row


func _label(text: String, font_size: int, color: Color, bold := false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if bold:
		label.add_theme_font_override("font", MenuStyle.bold())
	return label


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
