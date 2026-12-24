# Crown Grid — Implementation Specification

**Status:** Implemented
**Title:** Crown Grid
**Classification:** Game
**Game ID:** `crown_grid`
**Modes:** Classic and Double Crown share one Hub entry and one active save.

## Outcome

Add an independently branded, unlimited generative region-placement Game. A session should be short, readable on a phone, replayable from a seed, and guaranteed to have one solution reachable without guessing.

The mechanic is inspired by region-based crown puzzles, but the name, presentation, progression, generated boards, and assets must be original to Sweet Vinegar Games.

## Rules

- The board is `N × N` and contains exactly `N` orthogonally connected regions.
- Select Classic (one Crown per row, column and region) or Double Crown (two per row, column and region) in the same Crown Grid menu.
- Two Crowns may not touch horizontally, vertically or diagonally.
- Crowns farther apart on the same diagonal are allowed.
- Excluded marks are player notes and do not affect solution validity.
- The Game is complete only when all `N` Classic or `2N` Double Crowns satisfy every rule.

## Player Experience

- Difficulty tiers map to board size:

  | Tier | Classic | Double Crown |
  |---|---:|---:|
  | Easy | 6×6 | 8×8 |
  | Medium | 7×7 | 9×9 |
  | Hard | 8×8 | 10×10 |
  | Expert | 9×9 | — |

  - Classic solver steps carry a stable reasoning rank:
    - Rank 1: one row, column, region, or adjacency constraint directly determines a cell.
    - Rank 2: a placement requires combining two constraint types.
    - Rank 3: a locked candidate set or region-line interaction propagates across multiple units.
    - Rank 4: a non-branching chain of three or more dependent eliminations is required.
  - Easy puzzles use Rank 1 only; Medium require at least one Rank 2 step; Hard require at least one Rank 3 step; Expert require at least one Rank 4 step. No rank may encode trial placement, speculative branching, or guessing.
- Tapping a cell cycles `Empty → Excluded → Crown → Empty`. In Double Crown, right-clicking toggles a Crown directly.
- Swiping from an empty cell paints Excluded marks; starting on an Excluded mark erases instead. A swipe starting on a Crown still paints empty cells. Neither action changes Crowns.
- Pressing shows directional cues. The board previews changes until release, when the entire swipe becomes one undoable move. Canceling the gesture discards the preview.
- The `auto_mark` Game Rule marks neighbors and excludes remaining squares in a row, column or region only when its quota is full. Classic groups automatic marks with the Crown placement for undo. Double Crown displays faint marks derived from the current board, so removing a Crown restores the player's own notes.
- Free assistance highlights current contradictions. Strict assistance rejects or penalizes an incorrect Crown consistently with other strict puzzle Games.
- A hint applies one deduction (a Crown or one or more exclusions) as a single undoable action. Double Crown first clears a mistaken Crown or note if there is one, then explains and highlights the change.

## Generation and Difficulty

The selected rule set determines the generator and board size. On an 8×8 Double Crown board, only two placements meet all row, column and non-touching constraints before considering regions. Easy varies the region boundaries to select one of them.

Every accepted puzzle must:

- contain exactly `N` non-empty, orthogonally connected regions;
- have exactly one valid Crown placement;
- be solvable without blind guessing;
- match the tier's required maximum reasoning rank for Classic;
- reproduce identical puzzle data for the same seed, tier and rule set.

The solver must expose structured deduction steps with a reason, affected cells, result, and reasoning rank for generation analysis and hints. Supported reasoning should include row/column/region singles, adjacency elimination, intersecting constraint elimination, and combined candidate propagation. The exact generation and solving algorithms are implementation choices.

## Technical Boundaries

Use the existing pure puzzle pattern:

- `CrownGridLogic` owns state, validation, completion, hints, and `UndoStack`; it has no Node or autoload dependency.
- `CrownGridGenerator` and `DoubleCrownGenerator` own deterministic generation and bounded retries for their respective modes.
- `CrownGridSolver` validates both modes, counts Classic solutions, and ranks Classic deductions.
- `DoubleCrownSolver` examines legal pairs in each row, column and region. It places a Crown required by every pair or excludes squares that no pair permits. Generation accepts only boards these deductions solve completely from a blank grid.
- `CrownGridBoard` owns drawing and input translation only.
- `CrownGridGameScreen` extends `GameScreen` and owns Platform side effects.
- `CrownGridMenu` uses `MenuConfig` and launches through `launch(params: LaunchParams)`.
- A `CrownGridSaveAdapter` and `CrownGridReplayAdapter` implement the existing adapter contracts.

Game-specific paths:

- `scripts/crown_grid/`
- `scenes/crown_grid_menu.tscn`
- `scenes/crown_grid_game.tscn`
- `scenes/crown_grid_stats.tscn`
- `assets/menu/crown_grid_menu.tres`, `assets/help/crown_grid_help.tres`, and other game-local resources
- `test/test_crown_grid_*.gd`

`assets/menu/crown_grid_entry.tres` routes both modes through `CrownGridMenu`. The recorded rule set, not the current menu choice, determines what Continue and replay playback load.

## State and Session Persistence

Persist a versioned state containing:

- rule set (0 or missing for Classic, 1 for Double Crown), tier, size, seed, region ID per cell, and solution;
- current Crown and Excluded states;
- elapsed time, assistance mode, hints used, and completion/failure state;
- undo/redo entries or enough action history to reconstruct them.

Resume must validate dimensions, region connectivity, array lengths, enum values, and solution compatibility. Invalid data is not resumable and must surface through existing adapter behavior.

## Replay

Record the initial generated state and the actions:

- `cell_state_changed`
- `exclusions_painted` (changed coordinates and `new_state`: 0 to erase, 1 to mark; omitted in older recordings and auto-marks, which always mark)
- `hint_applied`
- `board_state_snapshot` (undo, redo, or toggling Double Crown auto-mark)
- `game_completed`

Replay playback must reconstruct the exact board, filter non-visual ceremony, and support backward scrubbing without sound, haptics, or effects during suppressed playback.

## Platform Requirements

Both modes support save/resume, undo/redo, deterministic seeds, timer, immediate hints, statistics, achievements, replay, themes, haptics/effects, analytics/crash context, and time-based leaderboards. Classic retains its original time records. Double Crown uses separate time records for Easy, Medium and Hard.

## Accessibility and Layout

- Portrait-first board and controls; no zoom required at 10×10.
- Interactive targets should be 44 points where space permits.
- Region boundaries must remain identifiable in monochrome; color may reinforce but never define a region alone.
- Crown and Excluded glyphs require distinct silhouettes and accessible labels.
- Effects must honor Platform effect settings.

## Performance and Cancellation

- Target generation: at most 500 ms median and 3 seconds p95 on target mobile hardware.
- Generation that can exceed one frame runs on a background `Thread` with an animated spinner.
- Cancellation propagates through generator and solver loops using synchronized cross-thread state.
- Scene teardown cancels and joins promptly; it must not wait for a full solve.
- Exhaustion or cancellation returns `{}` and follows the existing generation-failure flow.

## Testing

Cover region connectivity, rule validation, adjacent-versus-long diagonal behavior, unique solution counting, deterministic seeds, solver-step validity, tier acceptance, undo/redo including auto-marks, save corruption, replay scrubbing, cancellation during expensive solver work, teardown timing, touch drag behavior, and monochrome rendering metadata.

## Non-goals

- Full chess-diagonal attacks
- Daily or curated puzzles
- Real-time multiplayer

## Acceptance Criteria

- All four Classic and three Double Crown tiers generate deterministic, uniquely solvable boards with the specified sizes.
- Every generated region is orthogonally connected and contains exactly the selected number of solution Crowns.
- Crowns cannot touch; distant same-diagonal Crowns are allowed.
- Tap cycling, drag exclusion, optional auto-mark, hints, and undo/redo behave atomically.
- Save/resume and replay preserve the exact generated board and player state.
- The Game meets Platform, accessibility, and generation-performance requirements.
- Generation cancellation and scene teardown are bounded and regression-tested.
- Classic saves and recordings without a rule set still load.
