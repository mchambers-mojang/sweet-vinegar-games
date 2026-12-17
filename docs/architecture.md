# Sweet Vinegar Games — Architecture Guide

A concise map of the repository layout, Platform seams, and workflow for adding or modifying Games. Domain terminology is defined in `CONTEXT.md`.

## Repository Layout

```
sweet-vinegar-games/
├── assets/menu/          # Declarative GameEntry (*_entry.tres) & MenuConfig (*_menu.tres) resources
├── scenes/               # Collection scenes (Hub, menus, game screens, stats, replays, settings)
│   └── components/       # Shared inherited base scenes (e.g., base_stats.tscn)
├── scripts/
│   ├── autoload/         # Platform singletons registered in project.godot
│   ├── menu/             # GameRegistry, GameEntry, MenuConfig, LaunchParams
│   ├── replays/          # ReplayPlayer, ReplaysScreen, GameReplayAdapter base class
│   ├── save/             # GameSaveAdapter base class
│   ├── theme/            # ThemePalette & theme helpers
│   ├── ui/               # Shared UI widgets (LeaderboardScreen, TimeHistoryGraph, etc.)
│   ├── utils/            # AsyncPuzzleGenerator, TimeFormat, UndoStack
│   ├── scenes.gd         # Centralized Scenes.* path constants
│   ├── game_picker.gd    # Hub screen (dynamically renders GameRegistry.ENTRIES)
│   ├── game_menu.gd      # Base class for per-Game menus
│   ├── game_screen.gd    # Base class for per-Game play screens
│   ├── game_stats_screen.gd  # Base class for per-Game statistics screens
│   ├── settings_screen.gd    # Data-driven Settings UI (Platform + GameRulesRegistry schemas)
│   └── <game>/           # Self-contained puzzle Game package:
│                         #   logic, generator, board, menu, game_screen, stats_screen,
│                         #   <game>_save_adapter.gd, <game>_replay_adapter.gd
├── carom/                # Self-contained 3D physics Game + deterministic multiplayer Sim
│   └── scripts/          #   (see docs/adr/0001-custom-deterministic-physics-for-multiplayer.md
│                         #    and docs/carom-multiplayer-bot.md)
├── server/signaling/     # Node/TypeScript WebSocket signaling, matchmaking, TURN & leaderboard REST API
├── tools/                # Dev tooling (visual_verify/ GPU screenshot checks, start_carom_bot.ps1)
├── docs/                 # Game specs, ADRs, replay/visual/bot guides
└── test/                 # GUT unit and integration tests (test_*.gd)
```

Each puzzle Game (`sudoku`, `shikaku`, `blockudoku`, `crown_grid`, `eclipse_grid`, `number_path`) is colocated inside `scripts/<game>/` — including its save and replay adapters. `carom/` is a standalone 3D Game directory whose deterministic rollback Sim (`carom/scripts/sim/` & `carom/scripts/netcode/`) uses pure fixed-point math without Godot scene-tree dependencies per `docs/adr/0001-custom-deterministic-physics-for-multiplayer.md`.

## Authoritative Platform Seams

| Seam | Location | Responsibility |
|---|---|---|
| **GameRegistry & GameEntry** | `scripts/menu/game_registry.gd`, `scripts/menu/game_entry.gd`, `assets/menu/*_entry.tres` | Single source of truth for Games in the Hub and their capabilities (`save_adapter_script`, `replay_adapter_script`, unlock rule). Hub, `GameMenu`, `GameScreen`, `ReplaysScreen`, and `ReplayPlayer` all query `GameRegistry` dynamically. |
| **Scenes** | `scripts/scenes.gd` | Centralized `Scenes.*` constants for every `.tscn` path. Always reference `Scenes.*` instead of raw `"res://scenes/..."` literals. |
| **GameMenu & MenuConfig** | `scripts/game_menu.gd`, `scripts/menu/menu_config.gd`, `assets/menu/*_menu.tres` | Declarative per-Game setup menu (mode/difficulty buttons, Resume/Abandon flow via `GameSaveAdapter`, Stats navigation, last-selection persistence via `PlatformSettings`). |
| **GameScreen** | `scripts/game_screen.gd` | Base class for active play screens with DI constructor (`_init(...)` for unit tests). Owns timer, theme, help button, settings push, auto-resume, `begin_session(saved_data, preset_seed)`, `complete_session(...)`, `show_completion_dialog(...)`, timed-puzzle helpers (`record_timed_win(...)`, `play_board_win_celebration(...)`, `toggle_pause_ui(...)`), and save/replay flushing. |
| **AsyncPuzzleGenerator** | `scripts/utils/async_puzzle_generator.gd` | Cooperative background-thread puzzle generation helper with cancellation, timeout budgets, fallback seeds, and deferred completion callbacks used by async puzzle screens. |
| **GameStatsScreen** | `scripts/game_stats_screen.gd`, `scenes/components/base_stats.tscn` | Base class for Game statistics screens with injectable `_stats`. Sets `%Title` from `_get_display_name()`, wires Back/Reset, and provides `_add_overall_section()`, `_add_timed_bucket_section()`, and time-history graphs. |
| **AchievementCatalog & AchievementsScreen** | `scripts/achievements/achievement_catalog.gd`, `scripts/achievements/achievements_screen.gd`, `scripts/autoload/achievement_engine.gd` | Declarative achievement catalog (`CATEGORY_ORDER`, `TIER_ORDER`). `AchievementsScreen` dynamically renders sections from `AchievementCatalog` (with alphabetical fallback for extra categories) so new Games never drift out of the achievements UI. |
| **GameRulesRegistry & SettingsScreen** | `scripts/autoload/game_rules_registry.gd`, `scripts/settings_screen.gd` | Games register declarative rule schemas (`register_rule_schema(...)` with `bool`/`enum` descriptors + scene paths). `SettingsScreen` renders per-Game rule sections automatically from the registry — no per-Game branches in `settings_screen.gd`. |
| **GameSaveManager & GameSaveAdapter** | `scripts/autoload/game_save_manager.gd`, `scripts/save/game_save_adapter.gd` | `GameSaveManager` owns the single `user://game_saves.cfg` store (with overridable `save_path` for tests). Each Game's colocated `<game>_save_adapter.gd` validates, migrates, and guards resume state via an injectable `_store`. |
| **ReplaySystem & GameReplayAdapter** | `scripts/autoload/replay_system.gd`, `scripts/replays/game_replay_adapter.gd`, `scripts/replays/replay_player.gd` | Unified autoload owning both recording lifecycle and `user://replays/` file I/O (see `docs/replay-system.md`). Each Game's colocated `<game>_replay_adapter.gd` renders frames inside `ReplayPlayer`. |
| **PlatformSettings** | `scripts/autoload/platform_settings.gd` | Single owner of `user://settings.cfg` (section read/write API shared by `GameRulesRegistry`, `DebugFlags`, `ThemePalette`, and `GameMenu`). Do not open `user://settings.cfg` directly elsewhere. |
| **AnalyticsManager & FeedbackManager** | `scripts/autoload/analytics_manager.gd`, `scripts/autoload/feedback_manager.gd` | Local-first event logging with overridable `AnalyticsManager.save_path` and pluggable sinks; unified audio + haptic feedback with injectable `vibrate_handler` and `clock_msec_provider` seams for deterministic tests. |
| **PlayerIdentity & LeaderboardManager** | `scripts/autoload/player_identity.gd`, `scripts/autoload/leaderboard_manager.gd` | `PlayerIdentity` owns device UUID, display name, privacy toggles, `REST_BASE_URL`, and offline-safe profile sync (with injectable paths & `sync_requester`). `LeaderboardManager` listens to `GameEvents.leaderboard_score_ready` and submits scores asynchronously. |
| **GameEvents** | `scripts/autoload/game_events.gd` | Typed domain event bus (`game_started`, `move_made`, `game_ended`, `leaderboard_score_ready`, `score_changed`) decoupling Game screens from Platform listeners (`CrashCollector`, `GameStatsManager`, `LeaderboardManager`, etc.). |

## Notable Game-Internal Seams

| Seam | Location | Responsibility |
|---|---|---|
| **CaromMatchRuntime** | `carom/scripts/carom_match_runtime.gd` | Shared scene-runtime seam used by both `CaromMatchController` (offline) and `CaromOnlineMatchController` (online). Owns `CaromSimBridge` lifecycle, goal/projectile zone routing, lazy `CaromEffectsController` attachment, scored-puck respawn, and turret-to-HUD ammo bindings while leaving scoring authority, tick loops, pause policy, and rematch flows to each controller. |
| **SudokuInteraction** | `scripts/sudoku/sudoku_interaction.gd` | Pure, scene-tree-free interaction coordinator extracted from `SudokuGameScreen`. Owns cell selection, cell-first/number-first routing, notes mode, color painting, double-tap detection, multi-selection batch edits, and highlight/filter state, returning structured `ActionResult` bundles for the screen to render. |

## Adding a New Game

Follow this checklist when adding a new Game `<game>` to the Collection:

1. **Create the package directory**: Put pure logic, puzzle generator, board control, menu script, game screen, and stats screen under `scripts/<game>/`. Keep logic and generation decoupled from scene-tree nodes so they unit-test cleanly.
2. **Add scene constants**: Register `<GAME>_MENU`, `<GAME>_GAME`, and `<GAME>_STATS` in `scripts/scenes.gd`.
3. **Create scenes**:
   - Menu scene (`scenes/<game>_menu.tscn`) extending `GameMenu` with a `MenuConfig` resource (`assets/menu/<game>_menu.tres`).
   - Game screen (`scenes/<game>_game.tscn`) extending `GameScreen`, using `AsyncPuzzleGenerator` if generation runs on a worker thread, and calling `begin_session()`, `complete_session()`, `show_completion_dialog()`, plus `record_timed_win()` / `play_board_win_celebration()` / `toggle_pause_ui()` for timed puzzles.
   - Stats scene (`scenes/<game>_stats.tscn`) inheriting `scenes/components/base_stats.tscn` with a script extending `GameStatsScreen` (no `TopBar/Title` node override needed; `_get_display_name()` sets `%Title` automatically).
4. **Add colocated adapters** (when supported):
   - `scripts/<game>/<game>_save_adapter.gd` extending `GameSaveAdapter` (schema validation + migration).
   - `scripts/<game>/<game>_replay_adapter.gd` extending `GameReplayAdapter` (`setup_playback`, `apply_frame`, `reset_to_state`).
5. **Register in `GameRegistry`**: Create `assets/menu/<game>_entry.tres` (`GameEntry`) pointing to the menu scene and adapter scripts, and add it to `GameRegistry.ENTRIES` in `scripts/menu/game_registry.gd`. Hub, Replays, and Save/Resume auto-discover it.
6. **Register per-Game rules (if any)**: Add a `register_rule_schema(...)` declaration in `scripts/autoload/game_rules_registry.gd` with the Game's rule descriptors and scene paths so `SettingsScreen` renders them automatically.
7. **Add tests**: Add `test/test_<game>*.gd` covering logic, save adapter validation, replay adapter playback, and stats/menu wiring.

## Running Tests

Always refresh Godot's UID/class cache with `--import` after adding or renaming scripts/resources, then run the full GUT suite against an isolated `APPDATA` directory so local user data stays untouched:

```powershell
# 1. Refresh Godot class cache and resource imports
C:\Godot\Godot_v4.6.3-stable_win64_console.exe --headless --import

# 2. Run the full GUT suite with isolated APPDATA
$tmp = Join-Path $env:TEMP ("godot_gut_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$orig = $env:APPDATA
try {
    $env:APPDATA = $tmp
    C:\Godot\Godot_v4.6.3-stable_win64_console.exe --headless -s res://addons/gut/gut_cmdln.gd
} finally {
    $env:APPDATA = $orig
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
```

To run a single test script during iteration, pass `-gtest=res://test/test_<name>.gd` to `gut_cmdln.gd`.
