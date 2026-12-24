# Sweet Vinegar Games

A multi-game collection built with Godot 4.6, published on iOS, Android, and Windows.

## Release v1.0.60

- Improve Eclipse Grid relation clue readability and draw order.
- Improve Number Path neon checkpoint visibility.
- Fix Crown Grid puzzle generation for 9x9 grids and Medium/Hard difficulties.

## Games

### Sudoku
Classic number puzzle with pencil marks, cell coloring, difficulty tiers, error modes, and undo/redo.
In the Sudoku menu, choose a board, a chess rule and any extra rules. **How to Play** explains your selections first, then the other options. During a puzzle, tap **?** for just the active rules and controls.

On a Standard board, choose **None**, **Anti-Knight** (equal digits cannot be a chess knight's move apart), or **Anti-King** (equal digits cannot touch diagonally). From Easy through Expert you can add any combination of:

- **X:** Each long diagonal contains 1–9 once.
- **Thermo:** Digits increase from the round bulb to the tip.
- **Kropki:** White dots join consecutive digits. Black dots join a digit to its double. Unmarked edges have no extra restriction.

Mini and Killer remain separate modes.

### Akari
Place bulbs to light every open square without two bulbs seeing each other. Numbers on walls count bulbs directly beside them. Play on 5×5, 7×7, or 9×9 grids.

### Aquarium
Fill the colored tanks to match the row and column counts. Water fills each outlined tank from the bottom up and stays level, even around corners. Choose Quick (5×5), Classic (7×7), Hard (9×9) or Expert (11×11). On Hard and Expert, every row and column has both wet and dry cells in the solution.

### Domino Weave
Choose 8, 9, 10, 11 or 12 dominoes and fit them across colored regions. Match pip totals, strict inequalities, equal faces or all-different faces. Drag either end to its square, or select a tile and tap the board or swipe across two squares. Tap the selected tile again, use Rotate (R), or right-click while dragging to turn it 90 degrees. Flip swaps its ends; Return puts it back in the tray. Every generated board has one physical solution and a sequence of forced moves.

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
