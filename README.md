# Sweet Vinegar Games

A multi-game collection built with Godot 4.6, published on iOS, Android, and Windows.

## Release v1.0.60

- Improve Eclipse Grid relation clue readability and draw order.
- Improve Number Path neon checkpoint visibility.
- Fix Crown Grid puzzle generation for 9x9 grids and Medium/Hard difficulties.

## Games

### Sudoku
Classic number puzzle with pencil marks, cell coloring, difficulty tiers, error modes, and undo/redo.

### Shikaku
Rectangle-partitioning puzzle with multiple grid sizes and timed play.

### Blockudoku
Block-placement puzzle combining Sudoku grid logic with Tetris-style pieces. Line and region clears with combo scoring.

### Carom
A physics-driven 3D arena game. Two turrets fire projectiles to push pucks into the opponent's goal. Features AI opponents (4 difficulty tiers), replays, and online multiplayer via WebRTC. For local or PC-vs-phone multiplayer testing with a watchable AI bot, see [docs/carom-multiplayer-bot.md](docs/carom-multiplayer-bot.md).

## Platform Features

- **Themes** — Light, Dark, Neon, and a custom theme editor
- **Replays** — Input-based recording with scrubbing and playback for all games
- **Achievements** — Cross-game achievement system with per-game milestones
- **Haptics & Effects** — Screen shake, particles, device haptics (all toggleable)
- **Save/Resume** — Mid-game persistence across all puzzle games
- **Analytics** — Local-first event recording with pluggable sinks
- **Crash Reporting** — On-device crash logs with clipboard export
