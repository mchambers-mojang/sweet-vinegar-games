class_name MenuConfig
extends Resource

## Declarative configuration resource for GameMenu.
## Create one .tres per game and assign it to GameMenu.config.
## GameMenu reads all fields here; per-game subclasses reduce to a single
## _init() that preloads the resource.

# --- Identity ---

## Unique game identifier (matches GameSaveManager / GameStatsManager keys).
@export var game_id: String = ""

## Title shown in the menu.
@export var display_name: String = ""

## HowToPlay topic key. Empty = no How to Play button.
@export var help_topic: String = ""

# --- Scene paths ---

## Scene path for this menu (used as the Settings return target).
@export var menu_scene_path: String = ""

## Scene path for the game scene to launch.
@export var game_scene_path: String = ""

## Scene path for the stats screen. Empty = no statistics button.
@export var stats_scene_path: String = ""

# --- Save / continue flow ---

## For these games a board's dimensions alone don't describe its mode.
const TIER_ONLY_GAMES := ["bridges", "slitherlink", "skyscrapers", "crosslights", "parcel_post"]

## Whether this menu offers a save-and-continue flow.
## Set false for games with no persistent save (e.g. Carom).
@export var has_save_support: bool = true

## Unit for saves whose size is a count rather than a board dimension.
@export var save_size_unit: String = ""

## Saves and completion history use the same variant fields, even when the
## player has since picked a different mode for the same board size.
func size_label(data: Dictionary, width: int, height: int) -> String:
	if not save_size_unit.is_empty():
		return "%d %s" % [width, save_size_unit]
	var dimensions := "%d×%d" % [width, height]
	if game_id == "pipes":
		var rules := int(data.get("rule_set", PipesPuzzle.RULE_CLASSIC))
		if rules in PipesPuzzle.RULES and rules != PipesPuzzle.RULE_CLASSIC:
			return PipesPuzzle.MODE_NAMES[rules] + " " + dimensions
	elif game_id == "shikaku":
		var mode := int(data.get("mode", ShikakuLogic.RULE_SET_STANDARD))
		if mode in ShikakuLogic.MODE_NAMES and mode != ShikakuLogic.RULE_SET_STANDARD:
			return ShikakuLogic.MODE_NAMES[mode] + " " + dimensions
	return dimensions


# --- Button wiring ---

## Unique-name of the start button in the scene tree.
## Defaults to "NewGameButton" (the button in scenes/components/base_menu.tscn).
## Set to "PlayButton" for menus that use a different button node.
@export var start_button_unique_name: String = "NewGameButton"

## Optional text override for the start button. Empty keeps the scene default.
@export var start_button_text: String = ""

# --- Option tiles (difficulty / grid-size / etc.) ---

## Unique-name of the optional MenuChoices grid. Empty = no option tiles.
@export var option_button_unique_name: String = ""

## Default selected index for the option button.
@export var option_default_index: int = 0

## Integer values mapped from the option index.
## If empty the selected index itself is used as the value.
## e.g. Shikaku grid sizes: PackedInt32Array(5, 7, 8, 10, 12, 15)
@export var option_values: PackedInt32Array = PackedInt32Array()

# --- Game-scene launch ---

## Build a LaunchParams instance for the given resolved option value.
## Called by GameMenu._start_game() to produce the params passed to
## game_scene.launch(params).
func build_launch_params(option_val: int) -> LaunchParams:
	var p := LaunchParams.new()
	p.option_value = option_val
	return p


func resume_game(data: Dictionary, preview: Control = null) -> void:
	# A cold launch from the Hub bypasses GameMenu._on_menu_ready().
	if not game_rules.is_empty():
		GameRulesRegistry.register_rules(game_id, game_rules)
	SceneTransition.navigate(game_scene_path, func(game_scene: Node) -> void:
		game_scene.resume_game(data)
	, preview)


# --- Abandon stats ---

## Key looked up in the save Dictionary to obtain the game-variant identifier
## (e.g. "difficulty" for Sudoku, "width" for Shikaku).
@export var abandon_stat_save_key: String = ""

## Prefix for the abandon stat counter key.
## The full key is abandon_stat_prefix + str(variant_value).
## e.g. "abandoned_d" → "abandoned_d2" for difficulty 2.
@export var abandon_stat_prefix: String = ""

## Fallback value used when abandon_stat_save_key is absent from save data.
@export var abandon_stat_default: int = 0


## Record abandonment statistics and reset streaks for a saved session, matching
## GameMenu / ShikakuMenu / CrownGridMenu counter keys when quitting from the Hub.
func record_abandon(save_data: Dictionary) -> void:
	if abandon_stat_prefix.is_empty():
		return
	var stat_val: int = int(save_data.get(abandon_stat_save_key, abandon_stat_default))
	var key := abandon_stat_prefix + str(stat_val)
	if game_id == "shikaku":
		var mode := int(save_data.get("mode", ShikakuLogic.RULE_SET_STANDARD))
		key = "abandoned_%ss%d" % [ShikakuLogic.MODE_PREFIXES.get(mode, ""), stat_val]
	elif game_id == "crown_grid":
		var rules := int(save_data.get("rule_set", CrownGridLogic.RULE_CLASSIC))
		key = ("abandoned_double_t%d" if rules == CrownGridLogic.RULE_DOUBLE else "abandoned_t%d") % stat_val
	elif game_id == "crosslights":
		key = "abandoned_" + tier_stat_key(stat_val, int(save_data.get("rule_set", -1)))
	elif game_id == "pipes":
		var rules := int(save_data.get("rule_set", PipesPuzzle.RULE_CLASSIC))
		if rules not in PipesPuzzle.RULES:
			push_warning("Cannot record an unknown Pipes mode: %d" % rules)
			return
		key = "abandoned_" + PipesPuzzle.stat_suffix(rules, stat_val)
	GameStatsManager.increment_counter(game_id, key)
	GameStatsManager.set_counter(game_id, "current_streak", 0)
	GameStatsManager.set_counter("general", "current_win_streak", 0)

# --- Theme ---

## AppTheme color key applied to the TitleLabel font color.
## Empty = no override (the label keeps its default color).
## e.g. "text_given" for the Sudoku menu.
@export var title_color_key: String = ""

# --- Game rules ---

## Default game rules registered with GameRulesRegistry on menu load.
## The registry ignores duplicate registrations, so this is safe to call
## on every menu visit.
@export var game_rules: Dictionary = {}

# --- Leaderboard ---

## Server mode strings, indexed to match the option tiles.
## Empty string at a given index means no leaderboard for that option.
## For games with no option tiles (e.g. Blockudoku), provide one entry.
## e.g. for Sudoku: PackedStringArray("easy", "medium", "hard", "expert", "")
@export var leaderboard_modes: PackedStringArray = PackedStringArray()

## Historical tier IDs still identify saves, codes and recordings. Only the
## remaining modes have new-game tiles and appear in the leaderboard picker.
@export var retired_tier_modes := PackedStringArray()
var tier_modes: PackedStringArray:
	get:
		return retired_tier_modes + leaderboard_modes


func next_playable_tier(tier: int) -> int:
	return maxi(tier, retired_tier_modes.size())


func tier_label(tier: int, rules := -1) -> String:
	if game_id == "crosslights" and rules >= 0:
		return CrosslightsLogic.mode_title(tier, rules)
	return DeductionPuzzle.mode_name(tier_modes, tier)


func tier_stat_key(tier: int, rules := -1) -> String:
	if game_id == "crosslights" and rules >= 0:
		return CrosslightsLogic.stat_key(tier, rules)
	return "t%d" % tier


func tier_board(tier: int, rules: int) -> String:
	# Keep the original scoreboards for their original combinations.
	if game_id == "crosslights" and rules != CrosslightsLogic.original_rules(tier):
		return ("%s_%s" % [CrosslightsLogic.MODE_NAMES[rules], CrosslightsLogic.DIFFICULTIES[tier]]).to_lower()
	return tier_modes[tier]


## True for time-based leaderboards (values are seconds; display as MM:SS.cc).
## False for score-based leaderboards (plain integers, descending).
@export var leaderboard_is_time_based: bool = true
