# Replay system (input recording)

This implementation provides deterministic input capture, crash reproduction, and visual playback using `ReplaySystem`, `ReplayPlayer`, and a `GameReplayAdapter` seam.

## What is recorded

Back keeps the puzzle's recording open. Continue appends to the same replay, even after playing or finishing other games or restarting the app. Only completion, explicit Quit, or replacing a saved puzzle puts the recording in the replay library.

Puzzle codes are not replay codes. A puzzle code recreates the starting board without sharing any moves. Opening one starts an unranked practice game: it neither replaces nor appends to the active replay, and its results do not offer Save Replay.

The library's **…** menu and the viewer's **#** button use `PuzzleCode.from_replay()` on the same header, including for imported recordings. The **Share replay code** action still copies the complete recording. Code availability is independent of **Play from here**. Missing or imprecise generation data hides the puzzle action without disabling playback. Sudoku records `generation_difficulty` separately from its rating. Islands, Tents and Calcudoku record `fallback_seed` (−1 for normal generation, 0–7 for a fallback symmetry). Older recordings without these fields cannot reliably reproduce those games.

Nonograms stores a size-specific `picture_id` alongside the clues in new saves and replay initial states. The board reveals the named, colored picture only on completion; seeking backward hides it again. States without an ID retain their original clues and monochrome reveal. `NONOGRAMS-7P-0` selects picture 0 at size 7, whereas `NONOGRAMS-7C-0` uses the original beta generator with seed 0.

Each replay is stored as:

- **Header**
  - `game_mode`
  - `version`
  - `seed` (seeds outside JSON's safe integer range use a decimal string on disk and in shared codes)
  - `settings_snapshot`
  - `timestamp`
  - `initial_state`
- **Frames**
  - array of `{ tick, seq, input_event }` where `tick` is elapsed play time in milliseconds and `seq` preserves input order, including moves at the same tick
- **Footer**
  - `final_score`
  - `duration`
  - `outcome`
  - `final_state`

## Architecture

### ReplaySystem (unified autoload)

`scripts/autoload/replay_system.gd` is the single autoload and implementation that owns both the recording lifecycle and file I/O. Recorder and storage logic live in clearly delimited sections inside the module.

**Recorder section** (session lifecycle):

- `start_session(game_mode, seed, initial_state, settings_snapshot)` → `String` — begin a recording session, returns replay_id
- `resume_session(game_mode, data)` → `bool` — restore the saved recording by game and `replay_id` before board setup can emit moves
- `abandon_saved_session(data)` — finalize just the matching active or paused recording as abandoned
- `has_active_session()` → `bool` — whether a session is in progress
- `record_input(elapsed_time, event_type, payload)` — append a frame
- `finish_session(outcome, final_score, duration, final_state)` → `Dictionary` — finalize and return the completed replay; caller must persist it via `save_replay()`
- `flush_active_replay()` — immediately flush the in-progress snapshot to disk
- `get_crash_recovery_payload()` — crash reporter hook; returns the active in-progress replay, latest completed replay, and exported replay code

`GameScreen` flushes the replay before saving the board's `replay_id` and `replay_frame_count`. When an older board is recovered, its frame count discards any later inputs before recording continues. Legacy saves without a count keep all available frames. If no matching snapshot exists, the game starts a new recording from the saved board; earlier moves cannot be reconstructed.

**Storage section** (file I/O):

- `save_replay(replay)` → `String` — persist a completed replay dict; returns replay_id
- `delete_replay(replay_id)` — remove from index and disk
- `bookmark_replay(replay_id, bookmarked = true)` / `bookmark_latest_replay()` — retain a recording. Passing `false` restores normal rolling retention; both screens confirm first if `unbookmark_would_delete(replay_id)` is true.
- `get_recent_replays(limit)` — metadata list for the replays screen
- `get_local_metadata()` — all locally indexed recordings including older bookmarks. The leaderboard recovery action uses only eligible finished results; imported codes never enter the index.
- `get_replay_by_id(replay_id)` — full replay with frames
- `export_replay_code(replay_id)` / `import_replay_code(code)` — compact base64 payloads
- `set_pending_playback(replay)` / `get_pending_playback()` — pass a replay between screens

**Unit-test isolation:**

`ReplaySystem` exposes configurable path properties (`active_replay_path`, `replays_dir`, `index_path`, `legacy_replays_path`) so unit tests preload and instantiate `res://scripts/autoload/replay_system.gd` directly with temporary paths without touching live user data.

### ReplayPlayer (playback engine)

`scripts/replays/replay_player.gd` is a generic playback engine attached to `scenes/replay_viewer.tscn`. It:

- Reads the pending replay from `ReplaySystem`
- Selects a `GameReplayAdapter` based on `game_mode`
- Drives play/pause, speed cycling (1×/2×/4×), restart, previous/next move and scrubbing via the adapter
- Shows the same cover, game and variant as the library. Local bookmarks come from the index, not the recorded file. Imported codes can be played and shared without changing the library.
- All games use the single `replay_viewer.tscn` scene

**Play from here** uses the paused board, not its timestamp: multiple actions can share a tick. `DeductionReplayAdapter` opts in for Crosslights, Bridges, Slitherlink and Skyscrapers. `can_practice()` checks for an unfinished model; `practice_state()` serializes its current position and history, with a fresh hint count. Only offer practice for a visible game with a valid puzzle code. The code still describes the starting puzzle, not a shareable mid-game position.

The viewer pushes the practice game onto `SceneTransition` so returning restores the same local or imported replay, move and playback speed. The game uses the normal practice restrictions before decoding the snapshot. Retry restores the snapshot in memory without generating a new puzzle or touching the player's active recording.

### GameReplayAdapter (seam)

`scripts/replays/game_replay_adapter.gd` is a `RefCounted` base class. Each game provides one concrete adapter:

| Game         | Adapter file                                          |
|--------------|-------------------------------------------------------|
| Akari        | `scripts/akari/akari_replay_adapter.gd`               |
| Aquarium     | `scripts/aquarium/aquarium_replay_adapter.gd`         |
| Blockudoku   | `scripts/blockudoku/blockudoku_replay_adapter.gd`     |
| Bridges      | `scripts/bridges/bridges_replay_adapter.gd`           |
| Calcudoku    | `scripts/calcudoku/calcudoku_replay_adapter.gd`       |
| Charge Grid  | `scripts/charge_grid/charge_grid_replay_adapter.gd`   |
| Crosslights  | `scripts/crosslights/crosslights_replay_adapter.gd`   |
| Crown Grid   | `scripts/crown_grid/crown_grid_replay_adapter.gd`     |
| Domino Weave | `scripts/domino_weave/domino_weave_replay_adapter.gd` |
| Eclipse Grid | `scripts/eclipse_grid/eclipse_grid_replay_adapter.gd` |
| Harbor       | `scripts/harbor/harbor_replay_adapter.gd`             |
| Islands      | `scripts/islands/islands_replay_adapter.gd`           |
| Minesweeper  | `scripts/minesweeper/minesweeper_replay_adapter.gd`   |
| Nonograms    | `scripts/nonograms/nonograms_replay_adapter.gd`       |
| Number Path  | `scripts/number_path/number_path_replay_adapter.gd`   |
| Parcel Post  | `scripts/parcel_post/parcel_post_replay_adapter.gd`   |
| Pipes        | `scripts/pipes/pipes_replay_adapter.gd`               |
| Shikaku      | `scripts/shikaku/shikaku_replay_adapter.gd`           |
| Skyscrapers  | `scripts/skyscrapers/skyscrapers_replay_adapter.gd`   |
| Slitherlink  | `scripts/slitherlink/slitherlink_replay_adapter.gd`   |
| Sudoku       | `scripts/sudoku/sudoku_replay_adapter.gd`             |
| Tents & Trees | `scripts/tents/tents_replay_adapter.gd`              |

Pipes retains `game_mode = "pipes"` and the existing rotation, lock, hint and history events. Split Circuit stores `rule_set = 2`, `source_index` (A) and `source_b_index` (B) in the initial state. Playback and seeking recompute power and shorts from the masks. Missing `rule_set` still means Classic; Torus remains 1. Neither single-source mode requires a second index.

The adapter interface:

```gdscript
# Create and return the board Control. Called once before playback.
func setup_playback(initial_state: Dictionary) -> Control

# Apply one frame to the board.
func apply_frame(frame: Dictionary, visual: Control, suppress_effects: bool = false) -> void

# Reset the board to initial_state (enables backward scrubbing / replay-from-start).
func reset_to_state(initial_state: Dictionary, visual: Control) -> void

# Which event types are visually meaningful? Empty = include all.
func get_visual_event_types() -> Array[String]
```

## Storage and retention

- Replays are written to `user://replays/<id>.json`
- Index is stored at `user://replays_index.json`
- `user://active_replay.json` holds the foreground recording for crash recovery, including snapshots from earlier versions.
- On switching games, the recorder renames the outgoing snapshot to `user://active_replay.<replay_id>.json`. Resume moves it back. If a rename fails, the existing file stays in place and the other game uses its own ID-specific file. Paused files aren't rewritten by foreground moves, indexed, or subject to rolling eviction. Finishing or abandoning a puzzle removes its snapshot.
- Auto-retention keeps a rolling buffer of 20 non-bookmarked replays
- Bookmarked replays are retained permanently and excluded from rolling eviction

## Game-mode support

### Akari

- Starts from the saved wall layout and cell states.
- Bulbs, marks, hints, undo, and redo record the changed cell and its resulting value. Playback recomputes illumination and conflicts.

### Aquarium

- Starts from the tank layout, row and column targets, and water levels.
- Taps, undo, and redo record `level_changed` with the tank and resulting water level. Playback recalculates the wet cells and line counts.

### Bridges, Slitherlink and Skyscrapers

- `DeductionReplayAdapter` reconstructs a unique board from its tier, clues and any locked towers. A list of prior edits plus a cursor preserves undo and redo when a recording starts on resume.
- `puzzle_edit` and `hint_applied` record an index and the resulting value: bridge count, edge state (including optional X marks), or tower height. Routes and edges are indexed in row-major order, right before down; towers use row-major cell order. `board_reset`, `undo_applied` and `redo_applied` use the same history as live play.
- Slitherlink records `loop_stroke` once on release, with `dots` in traversal order (row-major dot indices, after backtracking). Its saved action `["s", dots]` restores one undo step, including any X marks the stroke replaced. Skyscrapers sightline holds are visual only and are never recorded.

### Charge Grid

- Playback starts from the circuit dimensions and initial values (negative battery capacities, positive numbers and zero for gaps). A command list and cursor restore any progress, including undo and redo history, if recording starts partway through a game.
- `charge_moved` and `hint_applied` specify the source and destination. `board_reset`, `undo_applied` and `redo_applied` rebuild both tiles and battery levels. Previewing a hint alone does not move a number.

### Crosslights

- The initial state stores `tier`, the ordered `puzzle.ports` and `puzzle.ends`, and the edit history with its cursor. Each edge index identifies a side (left, top, right, bottom) then a lane (top to bottom or left to right). Playback reconstructs the board from these clues rather than regenerating it.
- Version 2 stores `rule_set` in the header's initial state and puzzle clues. It must agree with the wall list: empty for Classic, populated for Detours. Both store `puzzle.side`, `puzzle.limit` and row-major `puzzle.walls`. Keep the generator version and rules when opening the same board or playing from a paused position.
- Version 1 retains the original wall-free `0C`–`2C` boards, three-beam `3C` Detours, 7×7 and 8×8 `3D` networks, and six-beam `4D`/`5D` boards. Older `3C` recordings have walls but no rule field.
- `puzzle_edit` stores a row-major `index` and resulting `value` (0 empty, 1 slash, 2 backslash). Reverse cycling uses the same event. `board_reset`, `undo_applied` and `redo_applied` replay through the same history. A hint is a preview, not an edit.

### Harbor

- The initial chart stores size, row then column targets, locked water and bow pairs (cell index, signed step). Playback verifies the unique solution from those clues and restores the command list and undo cursor, including progress before Resume.
- `harbor_mark` toggles a row-major cell `index` using `tool` (1 ship, 2 water). `harbor_fill` marks the remaining blanks of a satisfied `line` (rows first, then columns) as water. Each is one action for `undo_applied` and `redo_applied`. Hint previews and tool selection do not change the board.

### Minesweeper

`SVM1_` is a compact sharing format only. The gzip/base64 payload contains a zero-terminated JSON metadata array, one byte per starting cell (mine bit and cell state), then ordered moves with millisecond tick deltas, event/action IDs, origin and a count of changed cells. Each change stores an offset from the origin and the before/after pair. Playback restores exact changes without rerunning generation or hints. The event and action tables in `scripts/minesweeper/minesweeper_replay_code.gd` are wire IDs; never reorder them.

Disk recordings, replay IDs and starting puzzle codes are unchanged. Import still accepts `SVG1_` and legacy uncompressed recordings. Compatible older Minesweeper recordings are compacted on share; unsupported records retain the previous format. Clients predating `SVM1_` cannot open the new format.

### Parcel Post

- `generator_version` distinguishes the new Challenge routes (`2C2`) from the original `2C` generator. Hard (6×6, `3C2`) and Expert (7×7, `4C2`) only exist in version 2. A missing version means 1. Playback uses the stored map, not a fresh generation.
- The initial map stores `tier`, row-major `stops` (uppercase boxes, lowercase houses, dots elsewhere), undirected `roads` and a verified `route` starting at the van. The player’s `actions` are destination indices or `-1` for restart. `cursor` separates applied actions from redo history. Resume and backward seeks reconstruct the bag, deliveries and spent streets from those actions, not the example route.
- Each accepted street records `parcel_drive` with its destination `index`, including individual steps in a drag. Backtracking records `undo_applied`; `redo_applied` and `board_reset` restore or restart the route. Pickups and deliveries happen automatically. Hints and blocked moves do not change the replay board.

### Crown Grid

- Both variants use `crown_grid`. The recorded `rule_set` distinguishes Double Crown from Classic, including boards of the same size. Recordings without `rule_set` use Classic. The `generator_version` field identifies the region generator for puzzle codes, not the rule set. A missing version means 1.

### Domino Weave

- Starts from the exact tray, connected clue regions and current placements. The seed is not needed for playback.
- `tile_moved`, `undo_applied`, `redo_applied` and `hint_applied` store the tray slot and its resulting pair of squares in pip order. `(-1, -1)` returns a tile to the tray. Selection and drag previews are not moves.

### Blockudoku

- Seeded RNG for piece dealing (deterministic sequence)
- Records: piece selection, placement with grid coordinates, rejected placements
- Visual event type: `piece_placed`

### Sudoku

- The initial state stores the puzzle, grid size ID and rule set. Mixed 9×9 puzzles also store ordered thermometer paths and Kropki edges, so playback does not depend on regenerating the puzzle.
- Records: cell selections, number inputs, hints, erase, color actions
- Visual event types: `number_input` (non-notes), `hint_pressed`

### Shikaku

- The initial state stores dimensions, mode (0 Standard, 1 Shapes, 2 Perimeters), anchors and any already placed rectangles. Perimeters anchors store `perimeter` instead of `area` and `shape`.
- Dragging and tapping opposite corners record the same placement. A pending corner or canceled gesture is not a move.
- Visual event types: `rectangle_placed`, `rectangle_removed`

## Carom status

Carom-specific replay hooks are not added because no Carom gameplay scripts are present yet.
To add Carom replay support, implement a `CaromReplayAdapter extends GameReplayAdapter` and set `replay_adapter_path` in `assets/menu/carom_entry.tres` to its `res://` script path.
