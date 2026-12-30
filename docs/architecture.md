# Sweet Vinegar Games — Architecture Guide

A concise map of the repository layout, Platform seams, and workflow for adding or modifying Games. Domain terminology is defined in `CONTEXT.md`.

## Repository Layout

```
sweet-vinegar-games/
├── assets/menu/          # Declarative GameEntry (*_entry.tres) & MenuConfig (*_menu.tres) resources
├── scenes/               # Collection scenes (Hub, replays, settings, and uniform <game>_{menu,game,stats}.tscn)
│   └── components/       # Shared inherited base scenes (e.g., base_stats.tscn)
├── scripts/
│   ├── autoload/         # Platform singletons registered in project.godot
│   ├── menu/             # GameRegistry, GameEntry, GameCard, MenuConfig, LaunchParams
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
│                         #   logic, generator, board, <game>_menu.gd, <game>_game_screen.gd,
│                         #   <game>_stats_screen.gd, <game>_save_adapter.gd, <game>_replay_adapter.gd
├── carom/                # Self-contained 3D physics Game + deterministic multiplayer Sim
│   └── scripts/          #   (see docs/adr/0001-custom-deterministic-physics-for-multiplayer.md
│                         #    and docs/carom-multiplayer-bot.md)
├── server/signaling/     # Node/TypeScript WebSocket signaling, matchmaking, TURN & leaderboard REST API
├── tools/                # Dev tooling (visual_verify/ GPU screenshot checks, start_carom_bot.ps1)
├── docs/                 # Game specs, ADRs, replay/visual/bot guides
└── test/                 # GUT unit and integration tests (test_*.gd)
```

Each puzzle Game (`sudoku`, `shikaku`, `blockudoku`, `crown_grid`, `eclipse_grid`, `number_path`, `akari`, `aquarium`, `domino_weave`, `charge_grid`, `bridges`, `slitherlink`, `skyscrapers`) is colocated inside `scripts/<game>/` — including its save and replay adapters — and follows uniform naming (`scenes/<game>_{menu,game,stats}.tscn` and `scripts/<game>/<game>_menu.gd`). `carom/` is a standalone 3D Game directory whose deterministic rollback Sim (`carom/scripts/sim/` & `carom/scripts/netcode/`) uses pure fixed-point math without Godot scene-tree dependencies per `docs/adr/0001-custom-deterministic-physics-for-multiplayer.md`.

Bridges, Slitherlink and Skyscrapers share `DeductionPuzzle` for single-index edits, hints and history, and `DeductionGameScreen` for timed multi-tier sessions (Bridges: 5×5–11×11 Starter/Challenge/Hard/Expert; Slitherlink: 4×4–9×9 Starter/Challenge/Hard/Expert; Skyscrapers: 4×4–6×6 Starter/Challenge/Hard). Their `DeductionBoard` controls emit move requests; only the model applies edits. Slitherlink previews a stroke on the board and commits its dot path as one history entry on release. Skyscrapers computes temporary sightlines from the entered heights in one row or column. `deduction_puzzle.tscn` extends the glass layout with an undoable Reset that keeps the timer running.

Each generator uses a seeded local RNG and checks for one solution from the clues. Bridges constrains the capacity of each route, forces cut-bridges via Tarjan bridge detection, and checks network connectivity. Slitherlink grows hole-free, pinch-free simple loops for larger grids, propagates cell, dot, corner, and premature-loop constraints, and verifies a single nonempty loop. Skyscrapers caches per-size row permutations and intersects the permitted row and column bitmasks. Saves and [replays](replay-system.md) keep the clues and edit history, not a trusted solution.

Charge Grid uses three rectangular circuits. A route exists if the remaining tiles can be split into two sets, each connected to its battery and totaling that battery's remaining capacity. Merging leaves toward their battery gives a legal move order. Different orders can solve the same board.

Harbor stores occupancy by row so charts can exceed 64 squares. Hard (9×9) and Expert (10×10) require at least four and eight possible arrangements respectively before checking ship lengths. Exactly one must match the fleet. A cancelled or incomplete search never certifies uniqueness. Saves and replays store chart clues and moves, not occupancy masks.

Crosslights and Parcel Post begin at Challenge (`tier` 2). `MenuConfig.option_values` and `leaderboard_modes` list only active choices. `tier_modes` prefixes those modes with retired Starter and Tricky so old saves, puzzle codes, replays and history keep IDs 0 and 1. Store the stable tier, not the shortened tile index, for these games. Play Again after finishing an old regular save starts Challenge.

Parcel Post Challenge (`PARCELPOST-2C2-42`) plants a 17–21 street route spanning all rows and columns. It varies the pickup and delivery schedule, requires at least seven forks, and rejects shortcuts and alternate wins. `2C` codes and saves without `generator_version` retain the original generator. Seed zero still opens the authored route.

Parcel Post Hard (`3C2`, 6×6) requires 24–28 streets and at least 11 legal forks. Expert (`4C2`, 7×7) requires 32–37 streets and at least 14 forks. Both keep the two-parcel bag, use `SolvePacing` to limit stretches between forks and the finish to seven moves, and verify a single winning route. Track east and south streets in separate masks: a full 7×7 map has 84 possible streets. Both tiers generate normally at seed zero.

Crosslights uses `LaunchParams.rule_set` for Classic (0) and Detours (1). Both use tiers 2–5 for Challenge, Hard, Expert and Master. Persist the tier and rules independently and include both in prefetch keys. If a profile predates the split, tier 2 was Classic and tiers 3–5 were Detours. Retain the original `t2`–`t5` buckets and `challenge`, `detours`, `expert`, `master` leaderboard keys for those combinations. The new combinations use `classic_t3`–`classic_t5` and `detours_t2` with `classic_hard`, `classic_expert`, `classic_master` and `detours_challenge` leaderboards.

Classic Challenge keeps `2C`. The three larger Classic tiers use `C2`; all four new Detours tiers use `D2`. `CrosslightsOpenNetworks` contains 128 layouts per new combination, indexed by seed remainder with one of eight symmetries selected by quotient. Preserve list order and length. Every emitter has at least two open first directions and multiple individual routes, but the shared mirror budget admits just one complete solution. Detours has 3, 6, 10 or 12 nonadjacent walls. The network solver grows paths from both ends. With undecided squares treated as empty, each mirror can close at most one more cycle of actual and required connections. This lower bound prunes open boards without guessing a solution; exhausted searches never certify uniqueness.

Version 1 Crosslights codes retain the original layouts. `3C` identifies the three-beam wall boards, `3D` the 192 four- and five-beam networks, and `4D`/`5D` the denser six-beam catalogs. No saved answer is trusted: rebuild from the recorded clues.

Crown Grid uses one Hub entry and one save slot. `LaunchParams.rule_set` selects Classic (0, also the default for legacy saves and recordings) or Double Crown (1). The tier alone cannot distinguish the two. Double Crown uses `double_t0` through `double_t2` for timed statistics and `double_easy`, `double_medium`, `double_hard` for leaderboard modes. Overall Crown Grid wins and streaks count both variants.

Pipes shares one entry and save slot across Classic (0, legacy default), Wrap-Around (1) and Split Circuit (2). Split Circuit grows two trees from separate sources, checks that walls and forced neighbors determine every orientation, then scrambles the board. Four-way junctions are allowed only in Split Circuit. Matching ends carry power; a tile reached from both sources is a short and does not count as powered. The win requires every tile to have exactly one source and no open ends. Sizes 4, 6 and 8 use `split_s<size>` for timed statistics and `split_<size>` for leaderboards. Overall wins and streaks remain shared.

`DominoWeaveGenerator` builds connected shapes on a 5×4 grid for 8 tiles, 5×5 for 9–10, and 5×6 for 11–12. It merges and loosens clues only while `DominoWeaveSolver` can still deduce every move. At most one sixth of the faces can be given outright, including zero and maximum region totals. At least a third of the placements in the hint trace must require more than a single-square deduction.

When square, tile and odd-island checks stall, the solver compares up to three fits for the most constrained square or tile. It follows at most two forced placements per alternative, ruling out fits that leave a square or tile with no options or an odd-sized island. The trace must use this deduction at least once for 8–9 tiles, twice for 10–11, and three times for 12. A separate count verifies exactly one physical placement and orientation of the tray. Capped searches never certify a puzzle.

The Game Screen tries up to three seeds on a worker, or just the requested seed in practice. Each seed gets up to 64 attempts and at most three qualifying boards to compare. Saves and replays rebuild the hint trace from the actual tray and clues, not a stored solution. Older 6- and 7-tile boards retain their 5×4 layout.

`SudokuVariants` preserves the existing Sudoku `LaunchParams.rule_set` IDs in the low three bits. Standard, Anti-Knight and Anti-King can also carry X, Thermo and Kropki flags. `SudokuVariantGenerator` builds clues from a seeded solution and adds givens when the logic solver stalls. Easier tiers reveal four more digits per step from Expert; tiers control starting information, not a required solving technique. The save and replay include the exact clue paths and edges, not just the seed.

## Authoritative Platform Seams

| Seam | Location | Responsibility |
|---|---|---|
| **GameRegistry & GameEntry** | `scripts/menu/game_registry.gd`, `scripts/menu/game_entry.gd`, `assets/menu/*_entry.tres` | Defines the Hub's gallery order, artwork, menu routes, adapters, and unlock rules. Hub, `GameMenu`, `GameScreen`, `ReplaysScreen`, and `ReplayPlayer` all query `GameRegistry` dynamically. |
| **Scenes** | `scripts/scenes.gd` | Centralized `Scenes.*` constants for every `.tscn` path (including uniform `scenes/<game>_{menu,game,stats}.tscn` across puzzle games). Always reference `Scenes.*` instead of raw `"res://scenes/..."` literals. |
| **AppTheme & ThemePalette** | `scripts/autoload/app_theme.gd`, `scripts/theme/theme_palette.gd` | Unified theme resource, reactive icon tinting, and palette persistence. Non-autoload nodes subscribe via `AppTheme.bind_theme_changed(self, callback)` so signals disconnect automatically on `tree_exiting` and reconnect + re-apply on `tree_entered` (safe across `SceneTransition.push()`/`pop()`). |
| **GameMenu & MenuConfig** | `scripts/game_menu.gd`, `scripts/menu/menu_config.gd`, `assets/menu/*_menu.tres` | Declarative per-Game setup, Continue/Quit, Stats navigation, and last-selection persistence via `PlatformSettings`. `MenuConfig.resume_game()` registers the Game's rules and launches the saved board from either the menu or Hub. |
| **GameScreen** | `scripts/game_screen.gd` | Base class for active play screens with DI constructor (`_init(...)` for unit tests). Owns timer, theme, help button, settings push, auto-resume, unified desktop keyboard shortcuts (`Ctrl/Cmd+Z`, `Ctrl/Cmd+Y` / `Ctrl/Cmd+Shift+Z`, `P`/`Esc`, `H` via `_unhandled_key_input`), `begin_session(saved_data, preset_seed)`, `complete_session(...)`, `show_completion_dialog(...)`, timed-puzzle helpers (`record_timed_win(...)`, `play_board_win_celebration(...)`, `toggle_pause_ui(...)`), and save/replay flushing. |
| **AsyncPuzzleGenerator** | `scripts/utils/async_puzzle_generator.gd` | Cooperative background-thread puzzle generation helper with cancellation, timeout budgets, fallback seeds, and deferred completion callbacks used by async puzzle screens. |
| **GameStatsScreen** | `scripts/game_stats_screen.gd`, `scenes/components/base_stats.tscn` | Base class for Game statistics screens with injectable `_stats`. Sets `%PageTitle` from `_get_display_name()`, wires Back/Reset, and provides `_add_overall_section()`, `_add_timed_bucket_section()`, and time-history graphs. Each `_add_header()` opens a new card. |
| **AchievementCatalog & AchievementsScreen** | `scripts/achievements/achievement_catalog.gd`, `scripts/achievements/achievements_screen.gd`, `scripts/autoload/achievement_engine.gd` | The full `AchievementEngine.get_achievement_snapshot()` retains progress for every Game. The screen and unlock toasts use `AchievementCatalog.is_available()` to exclude locked secret Games, not public Games the player has hidden. General appears first, followed by Games in registry order and then other categories alphabetically. |
| **GameRulesRegistry & SettingsScreen** | `scripts/autoload/game_rules_registry.gd`, `scripts/settings_screen.gd` | Games register declarative rule schemas (`register_rule_schema(...)` with `bool`/`enum` descriptors + scene paths). `SettingsScreen` renders per-Game rule sections automatically from the registry — no per-Game branches in `settings_screen.gd`. |
| **GameSaveManager & GameSaveAdapter** | `scripts/autoload/game_save_manager.gd`, `scripts/save/game_save_adapter.gd` | `GameSaveManager` owns the single `user://game_saves.cfg` store (with overridable `save_path` for tests). Each Game's colocated `<game>_save_adapter.gd` validates, migrates, and guards resume state via an injectable `_store`. |
| **ReplaySystem & GameReplayAdapter** | `scripts/autoload/replay_system.gd`, `scripts/replays/game_replay_adapter.gd`, `scripts/replays/replay_player.gd` | Unified autoload owning both recording lifecycle and `user://replays/` file I/O (see `docs/replay-system.md`). Each Game's colocated `<game>_replay_adapter.gd` renders frames inside `ReplayPlayer`. |
| **PlatformSettings** | `scripts/autoload/platform_settings.gd` | Single owner of `user://settings.cfg` (section read/write API shared by `GameRulesRegistry`, `DebugFlags`, `ThemePalette`, and `GameMenu`). Do not open `user://settings.cfg` directly elsewhere. |
| **AnalyticsManager & FeedbackManager** | `scripts/autoload/analytics_manager.gd`, `scripts/autoload/feedback_manager.gd` | Local-first event logging with overridable `AnalyticsManager.save_path` and pluggable sinks; cached, varied sound palette, shared UI audio and haptics with injectable `vibrate_handler` and `clock_msec_provider` seams for deterministic tests. See [audio design](audio-design.md). |
| **PlayerIdentity & LeaderboardManager** | `scripts/autoload/player_identity.gd`, `scripts/autoload/leaderboard_manager.gd` | `PlayerIdentity` owns device UUID, display name, privacy toggles, `REST_BASE_URL`, and offline-safe profile sync (with injectable paths & `sync_requester`). `LeaderboardManager` persists eligible `GameEvents.leaderboard_score_ready` results before submitting them one at a time. |
| **GameEvents** | `scripts/autoload/game_events.gd` | Typed domain event bus (`game_started`, `move_made`, `game_ended`, `leaderboard_score_ready`, `score_changed`) decoupling Game screens from Platform listeners (`CrashCollector`, `GameStatsManager`, `LeaderboardManager`, etc.). |

### Offline leaderboard submissions

`LeaderboardManager` stores pending submissions in `user://leaderboard_queue.json`, scoped to the device ID. Wait for pending profile changes before sending. A transport error, timeout, rate limit or server failure retries after 5 seconds, doubling to 5 minutes; a missing profile also triggers profile sync. Try the best result per board first, keeping alternatives until a valid server response confirms that score or a better one. A rejected score must not block the next candidate. Opting out or successfully deleting leaderboard data clears pending uploads.

Only explicit recovery reads `ReplaySystem`'s local index and the last 30 stats entries per game. `scripts/menu/leaderboard_history.gd` maps ranked finishes to their recorded mode, not current menu settings. Keep it aligned with live score submission when adding modes. Don't infer ranked finishes from aggregate counters or imported recordings. The server applies its normal limits and personal-best policy; no replay frames are uploaded or independently verified.

### Hub gallery and Resume

The Hub keeps its header and navigation fixed. Only the gallery scrolls, vertically. Its usable width after safe-area padding selects two, three (520+ logical units), or four (840+) columns, including on live window resizes. `menu_frame.gd` centers and bounds the Hub and shared Game Menus on wide displays. Selecting a cover opens the Game Menu; the optional full-row Resume card opens the saved Game Screen directly.

Game covers and Resume cards draw focus outlines only for visible keyboard/controller focus (`has_focus(true)`). Automatic or pointer-acquired hidden focus must not highlight a card for touch-only players.

Hub Resume, the paused-games drawer and Game Menu Continue pass the existing, non-interactive miniature to `SceneTransition` through `MenuConfig.resume_game()`. Only after the tap does the background loader request the selected Game scene. The menu stays visible while the scene is attached and laid out with safe-area insets. The miniature then scales in one motion to the playable `grid_rect()` without resizing its cells, tray or keypad. Cancelling before the scene swap restores the miniature; Reduce Motion and launches without a visible preview use ordinary navigation.

**Settings → Appearance → Game order** lists every public Game. Tap a name to move it to the top, use the arrows to move it one spot, or switch it off to hide it. Reset shows all public Games in registry order. **Save changes** writes `[hub] game_order` and `hidden_games` together through `PlatformSettings`. `GameRegistry.hub_order()` keeps hidden Games in place, prepends unseen Games in registry order, and drops removed, secret or duplicate IDs. The Hub remembers these additions even if the player never opens Settings.

`GameRegistry.is_visible_in_hub()` gates the gallery, Resume, Surprise Me and puzzle codes. Returning from Settings refreshes the same Hub. If all Games are hidden, **Choose games** opens the same editor. Hiding a Game never removes a save or changes recency, statistics, replays or achievements. History uses the full registry and `is_unlocked()` where secret Games need to stay concealed.

Carom uses the shared Game Menu without saves or statistics. Rapid taps on the Hub title reveal Carom for that Hub visit and scroll its cover into view. Nonograms is a public, unranked Game. The gallery supports vertical mouse drags as well as wheel, trackpad, and touch scrolling. Play solo uses the selected difficulty; Online (Beta) opens the multiplayer flow.

`GameScreen.begin_session()` updates `_hub.last_played` and `_hub.recent_played` in `game_saves.cfg` alongside the first save after successful setup. Ordinary saves, migrations, and menu visits do not change play order. The Hub checks visible Games in recency order using `GameSaveAdapter.restore_if_resumable()`. The newest resumable board gets the main Resume card and the rest appear in the drawer. Back preserves progress. Completion or confirmed Quit clears the matching save and recency entry.

`GameScreen` handles application focus loss and suspension, not individual window focus changes. `SceneTransition` forwards those notifications to scene roots held off-tree behind Settings. Always settle pending input in `_finish_interaction()`. By default, switching apps leaves the puzzle and timer in their current state. Only when `PlatformSettings.pause_on_app_switch` is enabled does a running puzzle call `_on_pause()` to cover the board and disable play, then flush the replay and save once. Practice pauses without writing either. Returning to the app never undoes a manual or automatic pause.

`GameSaveManager` stages and verifies `game_saves.cfg.tmp` before replacing the collection. A ConfigFile comment records the payload length to catch cuts between complete sections. The previous readable file becomes `.bak` via `.bak.tmp`; never promote a temporary file on startup. Reads fall back to `.bak` for missing or corrupt saves, not access errors. Without a readable copy, writes refuse to overwrite damaged data. A missing file or legacy zero-byte final clear with no backup starts an empty collection.

Save and clear operations return `bool`. Only after a matching clear succeeds may Quit or replacement update streaks, abandon a replay, dismiss a Resume card or start another board. A non-blocking warning survives navigation and repeated autosaves do not queue more notices. Tests should redirect `save_path` and use `clear_all()` to remove the backup as well as the primary.

### Illustrated menus

`base_menu.tscn` stacks the illustration and controls on phones and places them side by side at 740 logical units of usable width. How to Play, Statistics and Leaderboard stay in the safe-area footer outside `MenuScroll`. Each Game Menu uses the same saved-board preview as the Hub. `SceneTransition.push()` accepts an optional setup callback after `_ready()`, so a Game can jump to its own Settings section without losing the menu state.

`GameMenu` restores the `[last_mode]` tile index and `[last_rule_set]` rule ID per Game before warming prefetch. Use `_bind_rule_choices()` when rule IDs match `MenuChoices` indices. Sudoku stores the full `SudokuVariants` combination; Mini uses level 0 without replacing the 9×9 difficulty. Double Crown keeps its own `[last_mode] crown_grid_double` tier. Menu selections update launch options, leaderboards and preferences together. Resume and puzzle codes never write these preferences.

Use `AsyncPuzzleGenerator.start_puzzle()` for generated boards. It claims the matching menu or post-win worker before the outgoing scene exits, or takes its finished board immediately. The Game Screen owns cancellation after the handoff. Check the returned board against the requested mode and use the actual seed passed to the completion callback. Explicit seeds (including zero) bypass the cache. Bound searches by deterministic work where possible, poll cancellation inside expensive loops, and keep the timer and save inactive until a board is ready. Generation latency and cancellation latency are separate measurements.

`SolvePacing` compares verified boards by how often the solver needs more than a direct move, the longest gap between those decisions and the length of the finish. Positions count placements **before** a decision. Number Path, Eclipse Grid and Domino Weave use the ranks in their proofs. Classic Crown Grid groups eliminations that unlock the same crown. Slitherlink counts corner or loop deductions only when basic clue and dot rules stall, once per line count. Akari counts distant sole light sources and walls forced by prior exclusions, once per clue. These are solver measurements, not predictions of a player's exact moves. Keep the first equal-scoring board and bound candidate comparisons by count, never speed.

Replays, Achievements, Settings, Statistics and Leaderboard use `CollectionPage` for safe margins, a fixed header, optional `HubTabs` and one or two columns. Statistics reflows its cards on wide screens. Leaderboard keeps the mode picker and the player's rank outside the scroller when the player isn't in the top ten. Its standings card uses the server's rank, not row position, to number the shared Achievement medals so ties get the same medal. `menu_scroll.gd` keeps scrolling vertical. Inside the scroller, set interactive buttons and wrapping panels to `MOUSE_FILTER_PASS` so drags reach it, and disable mouse input on decoration.

Achievement rows, details, notifications and results share `scripts/achievements/achievement_medal.gd`. For unlocks earned at completion, `GameScreen` passes `_collect_result_award` to the achievement check. `UnlockPresenter` emits one platform request per unlock, adds the medal to the results card and queues its toast without a second chime. The card shows New best and the earned medals in its scrollable content; Play Again stays outside the scroller. `begin_session()` clears the previous results. Practice and replay do not earn medals.

Mid-game and completion unlocks share one queue of safe-area notifications above scene transitions, without a full-screen input blocker or automatic focus grab. Each notification lasts 5.5 seconds before a short fade; pressing its 44×44 close button or its body dismisses it immediately. While an exclusive dialog is open, the toast listens for window presses only on its uncovered area. Detail titles and dismissal controls stay outside their content scroller on short screens. Medal sparkles, trophy progress and detail/notification entrances are finite tweens, not idle animation loops. Reduced Motion skips motion and still allows dismissal and timed expiry; the particle setting also gates medal sparkles.

Settings and the palette editor share `scripts/menu/settings_page.gd` for cards, rows and fields. The editor previews a draft with `ThemePalette.build_custom()` and flags swatches below 4.5:1 against the background before bloom. Only **Apply & save** switches to the draft. Custom palettes retain the neon-style controls, but `AppTheme.uses_glow()` disables bloom on light backgrounds.

`GameDialog` shares the game cover, palette and scrolling behavior between How to Play, replay options, completion and Sudoku's Game Over. Pass the registry ID separately from the help topic so variant guides use their parent game's artwork. A topic named `<game>_<variant>` with a matching `scripts/ui/guides/<topic>.gd` gets its own lazy interactive guide and `seen_<topic>` preference; other topics use the parent guide. The body scrolls independently of the dialog actions.

`MicroTutorial.present()` mounts a top-level Control on the game's canvas. A separate higher `CanvasLayer` bypasses the game's glow and tonemapping but still applies the board's compensating tint. Use the real board, set `mode_title` for variant guides and keep target cues on the shared overlay.

Use `MenuStyle.destructive_confirmation()` for replacing or quitting a saved Game, resetting statistics, deleting replays, and discarding palette edits. Both buttons have equal touch targets and stay visible without hover or focus. Custom palettes use the menu's readable Error and Secondary colors for the destructive action and Cancel, respectively. Text below 4.5:1 against the resting button fill switches to black or white without changing the saved palette. The dialog dims the background, focuses Cancel, and dismisses on either choice. Put the question in the body because the dialog has no title bar.

### Puzzle codes

The digit after `C` or `D` is a generator version, not a new rule set. `PuzzleCode.current_version()` selects `C3` for Classic Crown Grid, `D2` for Double Crown and `C2` for Akari, Domino Weave, Eclipse Grid, Number Path, Slitherlink and Parcel Post's active tiers. Earlier codes keep their original algorithms. Preserve `generator_version` through Resume and replay; missing means version 1. The menu, prefetch and Play Again use the current version for the selected rules. A practice code bypasses prefetch and chooses its own version.

`PuzzleCodeDialog` opens from the **#** button on the Hub or a supported Game Menu. `PuzzleCode` resolves the full code against `GameRegistry` and the current Hub visit. Use the saved option and rule set, not the last menu selection. For example, `PIPES-6W-42` is a Wrap-Around 6×6 puzzle. The middle field combines a grid size, piece count or zero-based difficulty with `C` (default), `W` (Wrap-Around), `D` (Double Crown or Crosslights Detours networks), `S` (Pipes Split Circuit or Shikaku Shapes), `P` (Shikaku Perimeters) or `V` plus the Sudoku rule-set ID. The last field identifies the generation run. `F` identifies a verified fallback layout by symmetry in Islands, Tents and Calcudoku. Minesweeper records the successful fallback candidate's seed. Sudoku preserves the original generation difficulty separately from the rated difficulty.

`GameScreen.launch_practice()` sets the code and return route **before** calling the usual `launch(params)`. Forward `_launch_seed` to the generator and never retry a code with a different seed. Practice runs are local to that screen, including across a Settings push. Use `_emit_move()`, `_record_input()` and `_log_game_over()` instead of writing directly to global services: the active replay may still belong to a regular game. Practice skips the normal save, score, leaderboard, achievement and replay lifecycle. Back asks before discarding moves and returns to the originating Hub or Game Menu. Hiding a Game in Settings disables new code entry, but Restart and Play Again can still reopen the active practice code.

For Nonograms, `P` identifies an authored picture by its zero-based position within the size in `NonogramsPicture.CATALOG`. Append new entries without reordering or changing existing silhouettes: saves, replays and shared codes depend on them. Dots stay empty; every other character is a filled square with a reveal color. `test_nonograms_logic.gd` checks every picture for a unique solution by line deductions alone. `C` codes still reproduce legacy beta seeds.

Regular Nonograms play draws from the pictures with the fewest wins at the selected size. `record_timed_win()` increments `picture_s<size>_<id>`; the capped history only breaks ties in favor of less recent pictures. This keeps each size's rotation independent across sessions. Practice codes bypass both selection and win recording.

The Nonograms **Picture gallery** counts each positive picture counter once. Levels are numbered from 1 within each size, while saves and `P` codes keep their zero-based IDs. Selecting an unrevealed level passes its size and ID through the regular replacement confirmation and Quick Guide, bypassing random selection only for that launch. A matching unfinished save resumes instead. Revealed pictures use the shared code dialog's copy action and practice launch.

Only gallery attempts carry `gallery_scroll` in the Nonograms save, including Resume from a gallery tile. Hub and menu Resume preserve it; replay frames and puzzle codes do not use it. After **Continue**, **Next unsolved** scans forward once within that size, wrapping and skipping positive win counters. A complete size offers **Back to gallery** instead. Returning rebuilds the gallery from current counters, restores the scroll offset and focuses the latest tile, moving it into view if needed without changing the regular menu's size.

#### Released puzzle codes (GUT only)

`test/test_released_puzzle_codes.gd` parses each historical code, launches its practice scene and checks the starting board against `test/puzzle_codes/<tag>.json`. Each value is the SHA-256 of compact, key-sorted JSON for `BOARD_FIELDS`, preserving array order. Only GUT reads these files; keep the directory's `.gdignore` so Godot does not import or export them. There is no startup or in-game check.

The first set comes from **v1.0.71** (`e4a4087ffc224aa0dd7fa151637b889d51a94f6c`, Godot 4.6.3). It samples all 18 code-capable Games, including revealed Nonograms, and every rule set. `SUDOKU-0V3-9` was generated at difficulty 0 but rated 2. The ten `F` boards cover every fallback size in Islands, Tents and Calcudoku. Two fallbacks use ordinary `C` codes: `MINESWEEPER-12C-59068` was the successful second fallback candidate after seed 1262's first 16 boards failed, and `NUMBERPATH-0C-100` was the result of a zero primary budget for seed 42. Reopen those codes directly; do not race a timeout.

For each release:

1. Extract the **published tag** with `git archive` into a clean directory. Use its Godot version and [isolated user data](#running-tests). Copy in just the GUT test if needed. Choose fresh, fast seeds for each Game and rule set, and include verified fallback codes. Check the original board against the reopened one.
2. In that disposable test copy, loop over the new codes in place of the fixture comparison. For each `text`, use `var board := await _open_board(text)` and `samples[text] = JSON.stringify(board, "", true).sha256_text()`. Print `JSON.stringify(samples, "\t", false)` after the loop. Confirm a second clean run agrees before saving the result as a **new** `<tag>.json`.
3. Append the tag to `use_parameters` and run `-gconfig= -gtest=res://test/test_released_puzzle_codes.gd -gexit` with the isolated GUT command. Keep earlier fixtures unchanged. For a mismatch, compare `_open_board()` on the original tag and the new build; never refresh old hashes from the build under test.

### Puzzle screens

`glass_puzzle.tscn` and `scripts/ui/puzzle_layout.gd` share the header, progress strip, and action deck. In Neon and custom themes, gameplay uses the palette's primary color for controls and secondary color for hints. The illustrated menus keep their quieter styling. `GlassBoard` frames the game-specific surfaces and uses the same `grid_rect()` for drawing, touch input, and replay previews.

`BoardMotion` runs short, independent transitions for individual pieces and marks. Commit the move first; hit testing, saves, Undo and accessibility read the new state immediately. Sample the current pose before replacing a track with the same key. Tracks stop when the board hides or leaves the tree, and are skipped in replay previews and with Reduce Motion. They add no idle polling.

Sudoku and Calcudoku share `pencil_fold.gd` to move candidates into a digit and fan them back out on Undo. Tents & Trees animates the visible meadow masks so a grass swipe starts growing under the pointer and does not restart on release. Minesweeper staggers newly revealed tiles by distance from the tap within a single 220 ms transition, regardless of board size.

Pipes traces new branches through matched connections, including wrap ports. Shikaku and Islands use `BoardMotion.trace_line()` to follow the perimeter or shoreline. Skyscrapers lights only confirmed sightline results. Nonograms cancels stamps and line sweeps on retraction; Number Path reverses checkpoint rings from the visible angle. Blockudoku deals move only the tray artwork, not the input targets.

Islands interpolates water levels between cell centers. Each edit retargets just the changed cells; the sand, foam and sea use one continuous contour, including on Undo. Akari retains the old rays only for the light retreat; cells lit by another source keep their current light.

Aquarium sends a low swell from the tapped column across the whole tank, including split waterlines. The board finds contiguous swimming lanes once per puzzle: a reef fish in the widest bottom pocket and a pair or trio of silver minnows where an upper row has room. Only nearby schools dart from a direct tap, then rejoin their regular route. Undo, hints and replays use a centered swell without startling fish or saving visual state. The tank shader clips fish to the animated water beneath the grid. The particle setting controls fish, spray and bubbles; Reduce Motion hides them and snaps to the target level. In palettes with glow, matched and overfilled clues use a colored rim around a dark face so bloom stays off the digits.

`puzzle_meter.gd` updates the progress bar value immediately and eases only the painted fill, including both Charge Grid batteries. Pass the board's `play_solution` callback and best flag to `play_board_win_celebration`. The board owns its finish rather than stacking a whole-screen ring and shake over the solution. `GlassBoard` provides a 460 ms track and `_finish_wave()` for staggered highlights. Route-based boards can trace their own geometry: Crosslights pulses all beams, Harbor follows both flanks of each hull, and Pipes starts at the power supplies. Akari warms only lit tiles. The finish never gates input or delays the results timer. Nonograms keeps its picture reveal and Continue button.

For a game-specific cue, `AppTheme.custom_color(role, fallback)` preserves the original color in built-in themes and uses the custom hue with the fallback's opacity otherwise. Use `text_primary` for clues, `text_secondary` for moves and hints, and `text_error` for conflicts. Pass the same role to `%Layout.set_status(message, role)` so the message follows theme changes; omit it for ordinary instructions. Keep non-color cues such as stripes, symbols and double rings, and preserve distinct region and piece colors.

Blockudoku uses `blockudoku_glass.gdshader` for the Pinpoints board, Tube pieces, and three independent tray controls. Adjacent occupied cells with the same saved color share an outline. A valid drop preview is translucent in the shader input only, so it stays separate from matching pieces and never enters saves or replays.

Blockudoku batches glass fragments through `EffectFactory.tile_shatter` once per Neon clear or occupied game-over row. The shader animates a shared fracture mesh using each tile's color and sweep delay. Fragments never delay the next move, and restoring board state discards them.

Tune the shader's **Tube** group on a 0–100 scale: `rim`, `glow`, `seams`, `corners`, `gap`, and `grid_glow`. Edit the uniform defaults to update gameplay, the tray, and replays together. A material override only affects that instance; `grid_glow` only affects the board.

## Notable Game-Internal Seams

| Seam | Location | Responsibility |
|---|---|---|
| **CaromMatchRuntime** | `carom/scripts/carom_match_runtime.gd` | Shared scene-runtime seam used by both `CaromMatchController` (offline) and `CaromOnlineMatchController` (online). Owns `CaromSimBridge` lifecycle, goal/projectile zone routing, lazy `CaromEffectsController` attachment, scored-puck respawn, and turret-to-HUD ammo bindings while leaving scoring authority, tick loops, pause policy, and rematch flows to each controller. |
| **CaromNetworkTransport** | `carom/scripts/netcode/carom_network_transport.gd` | Typed base transport seam extended by `CaromNetwork` (WebRTC) and `CaromLocalNetwork` (local TCP) so `CaromMultiplayerController` binds to transports with static typing. Also centralizes canonical signaling URL resolution via `resolve_signaling_url()` (explicit URL → `DebugFlags.signaling_url_override` → `DEFAULT_SIGNALING_URL`). |
| **Signaling Server Lifecycle (`createServer().close()`)** | `server/signaling/server.ts` | `createServer(port, options)` returns a `ServerBundle` with an idempotent `close(): Promise<void>` disposal seam that terminates open WebSocket clients, closes the HTTP server, and closes any internally owned SQLite DB (leaving caller-injected `options.db` owned by the caller). |
| **SudokuInteraction** | `scripts/sudoku/sudoku_interaction.gd` | Pure, scene-tree-free interaction coordinator extracted from `SudokuGameScreen`. Owns cell selection, cell-first/number-first routing, notes mode, color painting, double-tap detection, multi-selection batch edits, and highlight/filter state, returning structured `ActionResult` bundles for the screen to render. |

## Adding a New Game

Start with a playthrough for new mechanics. Once the design is agreed, choose **one** path using the [Game and Mode definitions](../CONTEXT.md#language), then complete the shared integration, accessibility and verification checks below. These are the defaults for Collection puzzles. Explain any intentionally unsupported capability rather than silently skipping it.

### Prototype playthrough

For a new Game or a Mode that changes rules or controls, let the player try it **inside the GitHub Copilot app before implementing it in Godot**. Skip this step for an already approved prototype, an explicit request to go straight to implementation, or a size or difficulty change that keeps the same mechanics.

- [ ] Build a small, self-contained HTML prototype in the session's artifacts folder, outside the shipping project. Include a short explanation, a solvable starter board, real moves and feedback, a win state and restart. Add a harder example when difficulty matters. Keep state in memory; no Platform wiring yet.
- [ ] Open it in the app's **browser canvas**. Play through to completion using the visible controls, check mouse and touch interactions at phone width, then reset it and leave it open for the player. If the canvas is unavailable, provide the playable HTML and explain how to open it locally.
- [ ] **Stop for the player's verdict.** Iterate in the preview until the user asks to proceed. A successful agent playthrough is not player approval. Carry the agreed rules, controls and example boards into the native implementation and its tests, not the browser code. The preview does not replace Godot accessibility checks.

### New Game in the Hub

Example: [Charge Grid](../scripts/charge_grid/). Use one stable `snake_case` ID across resources, screens, adapters, events and storage.

- [ ] Put the board, scripts and scene-tree-independent logic, generator and solver (as needed) in `scripts/<game>/`. Register `Scenes.<GAME>_MENU`, `_GAME` and `_STATS` in `scripts/scenes.gd` for `scenes/<game>_{menu,game,stats}.tscn`.
- [ ] Inherit `scenes/components/base_menu.tscn` with a `GameMenu` script and `assets/menu/<game>_menu.tres` (`MenuConfig`). Set routes, display name, help, options and abandon counters. Set the illustration's `motif`, optional `scenery` and `night` color, and `Description`.
- [ ] Use `glass_puzzle.tscn` with `GameScreen` for play and `base_stats.tscn` with `GameStatsScreen` for statistics. Implement the identity, return path and stats hooks; `_get_display_name()` supplies the heading.
- [ ] Create `assets/menu/<game>_entry.tres` (`GameEntry`) and add it to `GameRegistry.ENTRIES` in `scripts/menu/game_registry.gd`. Reference the same `MenuConfig` as the menu and a text-free `cover` under `assets/menu/gallery/`. Use full-bleed art with the current puzzle symbols, rounded corners and a dark lower margin for the title. Check the silhouette at 34 px. When reusing a 768 × 708 cover as the menu `motif`, crop out the rim and title margin with `Rect2(6, 6, 756, 594)`. For Resume, set `accent` and `banner_path` to art with a dark left gradient and artwork on the right. Set `save_adapter_path` and `replay_adapter_path` to the applicable `res://` script paths. Use paths, not external resources, so building the Hub doesn't load every board and shader.
- [ ] Check the card appears once in both fresh and customized Hub orders. The Hub and replay browser/player read the registry; don't add parallel lists. A direct route may use `menu_scene_path` without a config. A non-saving menu sets `has_save_support = false`; no stats means an empty `stats_scene_path`.

### New Mode in an existing Game

Example: [Double Crown](../scripts/crown_grid/crown_grid_menu.gd). Keep the parent Game ID, Hub entry, scenes, save slot and adapters.

- [ ] Extend the existing menu. Use `LaunchParams.option_value` for a tier or size; use `rule_set` for independent rule variants. Preserve old IDs and defaults. Validate supported combinations and restore the last valid selection via `PlatformSettings.get_section_value()` with a non-null default.
- [ ] Carry the actual Mode through generation, play, Play Again, save, Resume, replay and history. Never infer it from a tier shared by two variants or the menu's current selection. Test legacy data missing the new field.
- [ ] Decide which counters remain shared and which need distinct keys. For example, Double Crown shares overall wins but has separate best times, abandon counts, help and leaderboard modes. Account for the **saved** Mode when quitting or replacing a board.

### Shared integration checks

- [ ] **Match the Collection's art.** Choose the closest shipped Game (the parent Game for a Mode). Use its visual language for lighting, depth, line weights, type, spacing and interaction cues. Keep the new puzzle's own recognizable motif. Prototype artwork, debug outlines and text standing in for pieces are not finished art.
- [ ] **Launch and play:** Keep `MenuChoices` labels, option values and leaderboard modes aligned. An empty `option_values` uses the index. Exercise `launch(params: LaunchParams)` and `resume_game(data)` separately. For worker generation use `AsyncPuzzleGenerator`; handle cancellation, timeouts and leaving the screen without saving a partial board.
- [ ] **Session:** Call `begin_session({}, seed)` for a new seeded board or `begin_session(saved_data)` on Resume. Emit `GameEvents.move_made` for accepted actions, save progress on Back, and finish once with `complete_session()` and `show_completion_dialog()`. Include Game and Mode in analytics and crash context. For timed puzzles reuse `record_timed_win()`, `play_board_win_celebration()` and `toggle_pause_ui()`.
- [ ] **Persistence and replay:** Validate and migrate state in `<game>_save_adapter.gd` (`GameSaveAdapter`). Reject malformed or finished saves. Preserve the actual puzzle, rules and history needed to resume. In `<game>_replay_adapter.gd` (`GameReplayAdapter`), implement `setup_playback`, `apply_frame` and `reset_to_state`; override `show_saved_board()` when the initial state alone cannot show progress. Check both Resume previews, playback and backward seeking.
- [ ] **Keep How to Play short.** Write `assets/help/<topic>_help.tres` for the first move: goal, how to act, and the rule or symbol most likely to trip someone up. Aim for 40–60 words in two or three short paragraphs. Leave walkthroughs to the Quick Guide and full shortcut or difficulty lists to the README. Open help from the menu and the board; the active rules should fit at 390 × 844 without scrolling or shrinking the type. Keep the guide and dismissal buttons visible.
- [ ] **Interactive Guide and Settings:** Add the Game ID to `MicroTutorialGuides.SUPPORTED_GAMES` and put its 3-move real-board guide in `scripts/ui/guides/<game>.gd` extending `MicroTutorialGuides`. Keep concrete board types in that script so the first Game Menu doesn't compile every guide. `GameMenu` automatically presents it on first play and `HowToPlay` adds the `"Interactive guide (3 moves)"` button for replay. For configurable rules, register descriptors, defaults and scene paths via `register_rule_schema()` in `scripts/autoload/game_rules_registry.gd`, not branches in `SettingsScreen`.
- [ ] **Audio and feedback:** Every Game must wire sound feedback via `FeedbackManager` (`_sound` helpers / `play_cue(&"...")` in `GameScreen`, or `FeedbackManager.play_cue` for non-`GameScreen` games) covering placement/action, erase/undo, hint (when supported), error/conflict, and win/loss outcomes — reusing or adding thematic procedural cues in `tools/audio/generate.py` and `FeedbackManager.SOUNDS` / `PROFILES` (see [audio design](audio-design.md)) while respecting `PlatformSettings.sound_enabled` and `sfx_volume`. Never ship a silent Game.
- [ ] **Progress:** Match starts, completions, abandons, streaks, bests and history to the stats screen. Check `CATEGORY_ORDER` and `DEFINITIONS` in `scripts/achievements/achievement_catalog.gd`; use unique achievement IDs and trigger keys that the Game actually emits.
- [ ] **Leaderboards:** For ranked choices, match the selected menu entry and `complete_session()` submission to `BOARD_CONFIG` in `server/signaling/db.ts`. Check units, sort direction and bounds in `server/signaling/server.test.ts`. Omit unranked choices from the picker and don't submit them.

### Accessibility and player settings

- [ ] **Apply palettes live.** Use `MenuStyle` and [shared puzzle styling](#puzzle-screens). Call `%Layout.apply_theme()` from `_apply_game_theme()`; refresh board drawings, shaders and visible messages on theme changes. Bind independent controls with `AppTheme.bind_theme_changed()`. Use `AppTheme.uses_glow()` for bloom, not `is_neon`: light custom palettes have Neon controls without glow.
- [ ] **Make meaning independent of color.** Use `AppTheme.custom_color(role, fallback)` for authored cues: `text_primary` for clues, `text_secondary` for moves/hints, `text_error` for conflicts. Pass the same role to `%Layout.set_status()`. Pair color with symbols, patterns, outlines or text. Keep distinct pieces identifiable in monochrome and give icon-only controls accessible names.
- [ ] **Respect player choices.** Check timer visibility, sound (`PlatformSettings.sound_enabled` and `sfx_volume`), haptics, screen shake, shockwaves, particles and touch ripples with each disabled in `PlatformSettings`. Route all Game SFX through `FeedbackManager` (`_sound.play_cue` / `_sound.play_*` for move, hint, error, and win) rather than standalone audio players so mute and volume controls apply universally. Keep essential feedback available without sound, vibration or effects. Honor Game-specific legibility settings such as Number Path's high-contrast and large numbers.
- [ ] **Verify the actual UI.** Check System, Light, Dark, Neon and **both light and dark custom backgrounds**. Change palettes via Settings mid-puzzle with a selection, hint or error visible; confirm the same board and tool return with updated colors. Inspect menus, dialogs, Resume and replay as well as the board. Check touch and mouse input, focus, small portrait and wide layouts.
- [ ] **Check rendered contrast.** Follow [visual verification](visual-verification.md) on a populated board, including monochrome and the 4.5:1 text contrast target. The default scenario is Number Path and the built-in custom capture uses a dark background. Use the affected Game's scenario or inspect it directly. A headless run or a capture with zero measured regions does not verify contrast.

### Verification and documentation

- [ ] **Review the art side by side.** Compare [native captures](visual-verification.md) of the new Game or Mode and its reference at the same phone and wide sizes, including Neon with glow. Check them together on the Hub and at 34 px. Follow the motif through the Game Menu, How to Play, Quick Guide, populated board, Resume, replay and results. Fix mismatched crops, bare controls, inconsistent pieces and distracting scenery; recapture before signing off. Contrast checks alone don't establish visual consistency.
- [ ] Add focused `test/test_<game>*.gd` coverage for rules, input, persistence, replay and completion. Exercise a palette switch with state on screen (see [Akari](../test/test_akari_game.gd)). For a new Game, extend `test/test_micro_tutorial.gd` to prove its 3-move interactive guide completes on the real board with off-step nudges. For a Mode, prove the old behavior still works and no extra Hub entry appears.
- [ ] The [shared integration tests](../test/test_logic_games_integration.gd) discover Hub entries and check menu wiring and shared puzzle palette roles, and [audio coverage tests](../test/test_audio_coverage.gd) verify every registered cue and require every Game in `GameRegistry.ENTRIES` to wire audio feedback. Extend explicit expectations for the new IDs, Mode mappings, adapters, help and achievement triggers. The generic checks cannot tell whether a tile launches the **right** rules or the board draws them legibly.
- [ ] Run [GUT](#running-tests) and, for leaderboard changes, the signaling build and tests.
- [ ] Update `README.md`, the relevant Game spec, and [replay documentation](replay-system.md) for changed rules or recording formats. Identify any unverified checks or deferred integration.

## Measuring cold Hub and menu latency

Use `tools/menu_latency.gd` instead of a test runner that already loaded the game scripts. Each command starts a new native process with the normal autoloads and Hub. This PowerShell example uses an isolated, onboarded profile without saves, then sends real button input at 390 × 844:

```powershell
$godot = 'C:\Godot\Godot_v4.6.3-stable_win64_console.exe'
$previous = $env:APPDATA
try {
    $env:APPDATA = Join-Path $env:TEMP ("menu_" + [guid]::NewGuid().ToString("N"))
    $profileDir = Join-Path $env:APPDATA 'Godot\app_userdata\Sweet Vinegar Games'
    New-Item -ItemType Directory -Path $profileDir -Force | Out-Null
    Set-Content "$profileDir\player_identity.cfg" "[profile]`nsetup_complete=true`ndata_enabled=false"
    Set-Content "$profileDir\settings.cfg" "[effects]`nreduce_motion=true"
    & $godot --headless --import
    foreach ($target in 'minesweeper','sudoku','settings','achievements') {
        & $godot --audio-driver Dummy --windowed --resolution 390x844 --main-loop MenuLatency -- $target --check
    }
} finally {
    $env:APPDATA = $previous
}
```

`BENCH` reports milliseconds from engine start to input-ready Hub (`hub`), button press to input-ready destination (`tap`), and New Game to first guide frame (`guide`, Game Menus only). `--check` rejects Game scenes cached before selection and unrelated Blockudoku resources; omit it to time a baseline predating lazy loading. Compare medians across several fresh processes on the same machine. Set `reduce_motion=false` for normal motion: `fade` is the configured time per leg (one on startup, two on navigation), not a measured load cost. For an exported Windows pack use the matching template with `override.cfg` beside the executable containing `[application]` and `run/main_loop_type="MenuLatency"` on separate lines, instead of `--main-loop MenuLatency`. Keep the override and isolated data out of distributions.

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

To run just the integration script during iteration, append `-gconfig= -gtest=res://test/test_logic_games_integration.gd -gexit` to the isolated `gut_cmdln.gd` command. Without `-gconfig=`, `.gutconfig.json` also selects the full test directory.

For the signaling & leaderboard backend (`server/signaling/`):

```powershell
Push-Location server\signaling
try {
    npm run build
    npm test -- --detectOpenHandles
} finally {
    Pop-Location
}
```
