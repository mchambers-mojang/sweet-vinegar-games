class_name GameEntry
extends Resource

## Declarative configuration for a single game shown in the Hub.
## Create one .tres per game; add it to GameRegistry.ENTRIES.

## Unique game identifier.
@export var id: String = ""

## Display title shown on the Hub button.
@export var title: String = ""

## Share the menu's routes and rules so the Hub can resume without opening it.
@export var menu_config: MenuConfig

## Games without a MenuConfig can still point directly at a scene.
@export var menu_scene_path: String = "":
	get:
		return menu_config.menu_scene_path if menu_config else menu_scene_path

## Optional stats screen path delegated to MenuConfig when present.
@export var stats_scene_path: String = "":
	get:
		return menu_config.stats_scene_path if menu_config else stats_scene_path

## Text-free artwork for the gallery and the wide in-progress card.
@export var cover: Texture2D
@export var banner: Texture2D
@export var accent := Color("8dfff7")

## Optional save adapter script (subclass of GameSaveAdapter).
## Leave null for games without persistent save support (e.g. Carom).
@export var save_adapter_script: Script = null

## Optional replay adapter script (subclass of GameReplayAdapter).
## Leave null for games that do not support generic replay playback.
@export var replay_adapter_script: Script = null

## Unlock rule controlling button visibility.
## "" (empty)    — always visible (default)
## "secret_tap"  — hidden until the player taps the title area rapidly
@export var unlock_rule: String = ""

# --- Secret-tap unlock parameters (used when unlock_rule == "secret_tap") ---

## Number of mouse clicks required within tap_mouse_window_sec.
@export var tap_mouse_count: int = 5

## Time window in seconds for counting mouse clicks.
@export var tap_mouse_window_sec: float = 1.0

## Number of touch taps required within tap_touch_window_sec.
@export var tap_touch_count: int = 7

## Time window in seconds for counting touch taps.
@export var tap_touch_window_sec: float = 0.6
