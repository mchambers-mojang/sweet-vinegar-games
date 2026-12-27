---
name: add-game
description: Guides Sweet Vinegar Games and Modes from a playable Copilot app prototype through Godot integration, accessibility and palette checks. Use when prototyping or adding a game, puzzle, Hub entry, game mode, rule variant, difficulty or board size, or checking an addition for missing boilerplate.
---

# Add a Game or Mode

Read [the glossary](../../../CONTEXT.md#language) and the
[integration checklist](../../../docs/architecture.md#adding-a-new-game).
Use that checklist as the source of truth, not a previous release's task split.
For a read-only audit, report gaps with file references instead of building anything.

1. **Play before building.** Follow the [prototype playthrough](../../../docs/architecture.md#prototype-playthrough)
   for new Games and changed mechanics. Open the playable prototype in the
   Copilot app's browser canvas and stop for player feedback before Godot
   work. A prototype-only request ends here. If the user asks to implement
   a prototype they've already played, use that version and their feedback.
2. **Choose the path by player experience.** A separate Hub card is a Game
   (see `scripts/charge_grid/`). A choice inside a Game is a Mode
   (see Double Crown in `scripts/crown_grid/`). A new size may need only
   another option, not a new rule set.
3. **Map each choice before integration.** Trace the label to its launch value,
   saved/replayed identity, help topic, stats bucket and leaderboard key.
   For example, Double Crown Hard is `crown_grid`, tier `2`, rule set `1`,
   topic `crown_grid_double`, bucket `double_t2`, board `crown_grid:double_hard`.
4. **Implement the chosen path and the shared checks.** Compare with the
   closest existing Game. Reuse Platform services; don't copy a second
   registry. For every new Game, register its ID in `MicroTutorialGuides.SUPPORTED_GAMES`
   and put its 3-move real-board guide in `scripts/ui/guides/<game>.gd`
   (`GameMenu` and `HowToPlay` wire
   first-play launch and replay automatically), and wire mandatory sound
   feedback through `FeedbackManager` (`_sound` helpers / `play_cue(&"...")`
   for placement/action, hint, error/conflict, and win/loss — reusing or adding
   thematic procedural cues in `tools/audio/generate.py` while respecting
   `PlatformSettings.sound_enabled` and `sfx_volume`; verified by
   `test/test_audio_coverage.gd`). If the task explicitly defers shared wiring,
   identify what remains for integration rather than treating the feature as
   shipped.
5. **Review art and help in Godot.** Follow the [shared checks](../../../docs/architecture.md#shared-integration-checks).
   Compare phone and wide captures side by side with a shipped Game (for a
   Mode, its parent Game), from the Hub through the guide, board, Resume and replay.
   Keep How to Play to the goal, first move and essential rules (aim for
   40–60 words). Check that the active rules fit on a phone without scrolling.
6. **Exercise the actual addition.** Run the [relevant tests](../../../docs/architecture.md#running-tests)
   and the [accessibility checks](../../../docs/architecture.md#accessibility-and-player-settings).
   Check a populated board, including a hint or conflict, after returning
   from Settings. A headless test cannot establish rendered contrast.
7. **Close the checklist.** Report any missing, intentionally unsupported
   or unverified items and why.
