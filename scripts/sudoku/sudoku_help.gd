class_name SudokuHelp
extends AcceptDialog

## The menu also explains choices the player has not selected yet.
const RULES := [SudokuVariants.STANDARD, SudokuVariants.ANTI_KNIGHT, SudokuVariants.ANTI_KING,
	SudokuVariants.X, SudokuVariants.THERMO, SudokuVariants.KROPKI, SudokuVariants.KILLER, SudokuVariants.MINI]


static func content(rule: int) -> HelpContent:
	return HowToPlay._load_help(SudokuVariants.help_topic(rule))


static func show_for(parent: Control, rules: int, show_other_rules: bool) -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	parent.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dialog := SudokuHelp.new()
	shade.add_child(dialog)
	dialog.confirmed.connect(shade.queue_free)
	dialog.canceled.connect(shade.queue_free)
	dialog._build(rules, show_other_rules)


func _build(rules: int, show_other_rules: bool) -> void:
	title = "How to Play"
	borderless = true
	# HDR glow makes the entire embedded window translucent, not just its corners.
	transparent_bg = not AppTheme.is_neon
	ok_button_text = "Got it"
	get_ok_button().add_theme_color_override("font_focus_color", AppTheme.get_color("button_text"))
	get_ok_button().add_theme_stylebox_override("focus", get_parent().get_theme_stylebox("hover", "Button"))
	var panel := StyleBoxFlat.new()
	panel.bg_color = AppTheme.get_color("background")
	panel.set_content_margin_all(16)
	panel.border_color = AppTheme.get_color("text_secondary")
	panel.set_border_width_all(2)
	panel.set_corner_radius_all(14)
	add_theme_stylebox_override("panel", panel)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 12)
	scroll.add_child(list)

	var base := rules & SudokuVariants.BASE_MASK
	var active := [SudokuVariants.MINI if base == SudokuVariants.MINI else SudokuVariants.STANDARD]
	if base != SudokuVariants.STANDARD and base != SudokuVariants.MINI:
		active.append(base)
	for flag: int in SudokuVariants.EXTRAS:
		if rules & flag:
			active.append(flag)

	_label(list, title, 22)
	for rule: int in active:
		_rule(list, rule)
	var controls := HowToPlay._load_help("sudoku_controls")
	_section(list, controls.title, controls.body)
	if show_other_rules:
		list.add_child(HSeparator.new())
		_label(list, "Other rules", 20)
		_label(list, HowToPlay._load_help("sudoku_variants").body, 14)
		for rule: int in RULES:
			if rule not in active:
				_rule(list, rule)

	var height := 660 if show_other_rules else mini(660, 340 + 108 * active.size())
	var available := Vector2i(get_parent().get_viewport().get_visible_rect().size) - Vector2i(36, 100)
	popup_centered(Vector2i(354, height).min(available))


func _rule(list: VBoxContainer, rule: int) -> void:
	var entry := content(rule)
	_section(list, "Standard" if rule == SudokuVariants.STANDARD else entry.title, entry.body)


func _section(list: VBoxContainer, heading: String, body: String) -> void:
	var section := VBoxContainer.new()
	list.add_child(section)
	_label(section, heading, 16).add_theme_color_override("font_color", AppTheme.get_color("text_secondary"))
	_label(section, body, 15)


func _label(parent: Control, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label
