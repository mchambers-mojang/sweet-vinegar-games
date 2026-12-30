# Sweet Vinegar Games

A multi-game collection built with Godot 4.6, published on iOS, Android, and Windows.

## Games

Classic Crown Grid, Akari, Domino Weave, Eclipse Grid, Number Path and Slitherlink now favor puzzles that keep asking you to combine clues as you play, rather than giving away the rest of the board after one tricky move. Even the smallest Number Path and Eclipse Grid puzzles require more than one such decision. Older puzzle codes still open their original boards.

### Sudoku
Classic number puzzle with pencil marks, cell coloring, difficulty tiers, error modes, and undo/redo. The selected square has a solid fill, matching digits have an outline, and double-tapping a cell highlights its row, column and box when enabled. The six Notes colors stay consistent across themes.
In the Sudoku menu, choose a board, a chess rule and any extra rules. **How to Play** explains your selections first, then the other options. During a puzzle, tap **?** for just the active rules and controls.

On a Standard board, choose **None**, **Anti-Knight** (equal digits cannot be a chess knight's move apart), or **Anti-King** (equal digits cannot touch diagonally). From Easy through Expert you can add any combination of:

- **X:** Each long diagonal contains 1–9 once.
- **Thermo:** Digits increase from the round bulb to the tip.
- **Kropki:** White dots join consecutive digits. Black dots join a digit to its double. Unmarked edges have no extra restriction.

Mini and Killer remain separate modes.

### Akari
Place bulbs to light every open square without two bulbs seeing each other. Numbers on walls count bulbs directly beside them. Choose Quick (5×5), Classic (7×7), Hard (9×9), Expert (11×11) or Master (13×13). The larger boards mix rotational, mirrored and irregular wall patterns. Some reward tracing long beams to the only possible light source; others rely more on ruling out neighbors around numbered walls. Every puzzle can be solved without guessing.

### Aquarium
Fill the colored tanks to match the row and column counts. Water fills each outlined tank from the bottom up and stays level, even around corners. Choose Quick (5×5), Classic (7×7), Hard (9×9) or Expert (11×11). On Hard and Expert, every row and column has both wet and dry cells in the solution.

### Bridges
Connect all the numbered islands in one network. Each number counts the bridges touching that island. Tap a dotted route, tap two islands, or drag between them to build one or two bridges. Bridges cannot cross or skip islands. Choose Starter (5×5), Challenge (7×7), Hard (9×9) or Expert (11×11).

### Calcudoku
Fill 1–N once per row and column while matching every bold cage's arithmetic target (`+`, `−`, `×`, `÷`, or single-cell `=`). Supports Starter (4×4), Classic (5×5), Challenge (6×6), and Expert (7×7) with pencil marks, explainable hints, and desktop keyboard entry.

### Charge Grid
Fill two batteries exactly on a 4×3, 4×4 or 5×4 circuit. Each battery shows how much charge it still needs. After the first delivery, its original target appears beside A or B. Drag a number onto a connected neighbor or tap the two squares in order. Numbers add up at the destination, even when they differ. The square you leave goes dark, so moving a 2 onto a 5 can leave a different route than moving the 5 onto the 2. A battery can take several deliveries but never more than its target. **Show hint** previews a safe move; **Apply hint** makes it without using another hint. If you cut off the last route, undo the move or reset the board.

### Crosslights
Route each beam from its solid letter to the matching ring. Tap to place a `/` mirror, tap again for `\`, then tap to clear. Right-click cycles backwards. Beams cross freely on empty tiles, but a mirror turns every beam that hits it. **Show hint** previews one change without playing it.

Pick **Classic** for a wall-free board or **Detours** for scattered striped walls that stop light and can't hold mirrors. Choose difficulty separately. If the last beam won't fit, try rerouting a pair you already linked: a turn that works for one beam can block another.

| Difficulty | Board | Beams | Classic mirrors | Detours mirrors | Detours walls |
|---|---|---|---|---|---|
| Challenge | 5×5 | 4 | 4 | 6 | 3 |
| Hard | 7×7 | 5 | 6–7 | 8 | 6 |
| Expert | 9×9 | 6 | 7–8 | 9–10 | 10 |
| Master | 10×10 | 7 | 8–9 | 10–11 | 12 |

Use arrows and **Space** to place, turn or clear mirrors. **Shift+Space** cycles backwards. **Z** or **Backspace** undoes, **Y** redoes, **H** toggles a hint, and **P** pauses. **Restart** clears mirrors without resetting your time or hints.

Compare `CROSSLIGHTS-5C2-0` (Classic Master) and `CROSSLIGHTS-5D2-0` (Detours Master). `CROSSLIGHTS-2C-0` still opens the original Challenge puzzle. Older Starter, Tricky and Detours saves and codes keep their original layouts.

### Crown Grid
Choose **Classic** for one crown per row, column and outlined region, or **Double Crown** for two of each on an 8×8, 9×9 or 10×10 board. Classic ranges from Easy (6×6) to **Master (10×10)**. On Master, no region starts with a single square, and you'll need to follow chains of deductions to rule out placements.

Crowns cannot touch, even diagonally. Tap to cycle through a mark, a crown and an empty square. Swipe from an empty square to mark a path or from a mark to erase. In Double Crown, right-click to toggle a crown directly. Both variants share one save slot but have separate best times and leaderboards.

New Classic boards have no single-square regions, even on Easy. After the opening, you'll need to combine clues again rather than just fill the remaining squares. Larger boards favor more of these decisions throughout the solve. Try `CROWNGRID-2C3-3` on Hard or `CROWNGRID-4C3-5` on Master. Older saved puzzles and codes keep their original layouts.

New Double Crown regions never give away a crown on their own. On Medium and Hard, look beyond individual regions: two neighboring rows need space for four separated crowns, and a group of regions can reserve entire rows or columns.

### Domino Weave
Choose 8, 9, 10, 11 or 12 dominoes and fit them across colored regions. Match pip totals, strict inequalities, equal faces or all-different faces. When two tiles fit, follow what each would force in the neighboring regions. One choice may leave another tile with nowhere to go. Larger trays require more of these deductions. Every generated board has one physical solution and a sequence of forced moves.

Drag either end to its square, or select a tile and tap the board. If the tile won't fit as held, the preview turns it to fit the gap. Swipe across two squares to specify both ends exactly. Tap the selected tile again, use Rotate (R), or right-click while dragging to turn it 90 degrees. Flip swaps its ends; Return puts it back in the tray.

### Islands
Carve one connected, pool-free ocean around every numbered island so each island contains exactly that many squares and no two islands touch edge-to-edge. Choose Quick (5×5), Classic (7×7), or Challenge (9×9).

### Minesweeper
Pure-deduction, guess-free Minesweeper with a guaranteed safe opening (`✦`), Reveal/Flag tools, chording, right-click flagging, explainable logical hints, and opt-in **Auto-Flag Numbers** and **No-Flag Mode** rules (off by default). Choose Quick (6×6), Classic (9×9), or Challenge (12×12).

**Settings → Minesweeper → Tap to flag, hold to reveal** changes touch only. Tap to flag or unflag; hold an unmarked square for 0.45 seconds to reveal it. Start by holding `✦`. Slide off the square to cancel before the bar fills. Tap an open number to chord as usual. On desktop, the tools still control left-click and right-click still flags. **No-Flag Mode** takes priority and restores tap to reveal.

### Nonograms
Solve 144 hand-drawn pixel pictures across Quick (5×5), Classic (7×7), and Challenge (10×10). **Start new game** cycles through all 48 pictures of a size before repeating a completed one. Or open **Picture gallery** to track progress by size, choose a numbered level, or resume your current puzzle. Match the row and column clues to reveal the picture's colors and name. The framed result stays on screen until you tap **Continue**.

Drag across or down to lock onto a row or column. The count includes the starting square. Drag back to shorten the line, then lift to finish it as one undoable move. Use **Fill** or **Mark X** (also right-click), or start on a matching mark to erase. For unrestricted painting, choose **Settings → Nonograms → Drag painting → Freehand** from the menu or board.

After a gallery level, choose **Next unsolved** to skip revealed pictures and wrap back to the first missing one in that size, or **Back to gallery** to see the picture you unlocked. When the size is complete, **Back to gallery** becomes the main action. Resuming a gallery puzzle from the Hub keeps your place, too.

Select a revealed picture in the gallery to admire it, copy its `P` code (for example, `NONOGRAMS-7P-0`), or replay it in practice without changing your save or progress. Older `C` codes still open their original patterns.

### Pipes
Tap to rotate a pipe 90° clockwise. Use Lock or right-click to pin a tile. In **Classic** and **Wrap-Around (Torus)**, power every tile from one source with no leaks or loops. In **Split Circuit**, trace each lit pipe back to A or B (orange in the built-in themes). Match every pipe end and keep the two sources apart. All three modes have separate times and leaderboards for 4×4, 6×6 and 8×8. Try `PIPES-6S-42` in practice.

### Shikaku
Divide the grid into rectangles that each satisfy one clue. All three modes offer 5×5, 7×7, 8×8, 10×10, 12×12 and 15×15. Standard counts cells; Shapes adds shape clues. In **Perimeters**, count edges around the outside instead. A 1×5 strip, a 2×4 rectangle and a 3×3 square all fit a 12. Drag or tap opposite corners; tap the first corner again to cancel. Tap a rectangle to erase it. Try `SHIKAKU-7P-42` in practice.

**Highlight mistakes** is off by default in all three modes. Turn it on in Shikaku Settings to mark rectangles that differ from the solution with stripes.

### Skyscrapers
Build a skyline with each height exactly once per row and column. Each arrow counts visible towers from that side; taller towers hide shorter ones. Select a square and tap or type a height. Hold a clue, or hold **Shift** and the arrow toward it, to see visible (+) and blocked (-) towers. Uncertain towers stay unmarked. Starter (4×4) has two locked towers; Challenge (5×5) and Hard (6×6) start empty.

### Slitherlink
Draw a single loop without branches. Each number counts the edges of its square used by the loop. Drag from dot to dot and backtrack to correct the stroke before releasing. Undo treats the stroke as one move. Tap between dots to cycle through line, X, and blank, or right-click to toggle an optional X. Choose Starter (4×4), Challenge (5×5), Hard (7×7) or Expert (9×9).

### Tents & Trees
Pitch one orthogonal tent beside every tree so no two tents touch (even diagonally) and every row and column matches its tent count. Tap to pitch or remove a tent. Drag or select **Grass** to mark squares you've ruled out. Grass is optional, and **Auto-Mark Grass** is off by default. Choose Quick (5×5), Classic (7×7), or Challenge (9×9).

### Harbor
Find the fleet using row and column counts of ship squares. Ships are straight and cannot touch, even diagonally. A locked bow counts as a ship square and points to the next one. Waves in a round porthole are fixed water.

| Chart | Fleet lengths |
|---|---|
| Starter (5×5) | 3, 2, 1, 1 |
| Challenge (7×7) | 4, 3, 2, 2, 1, 1, 1, 1 |
| Hard (9×9) | 4, 3, 3, 2, 2, 2, 1, 1, 1, 1 |
| Expert (10×10) | 5, 4, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1 |

Tap any ship above the chart to cross it off or restore it. This checklist saves with your game but never checks your placements. Choose **Ship** or **Water** and tap, then repeat to erase. Water is optional: right-click a square or tap a checked number to fill a line. **Show hint** circles a mark to clear or a ship square to add. Try `HARBOR-5C-42` or `HARBOR-10C-42` in practice.

With the chart focused, use the arrow keys to move between squares and counts. **Space** or **Enter** uses the selected tool or fills a checked line. **W** toggles water without changing tools.

### Parcel Post
Choose **Challenge** (four parcels on a 5×5 map), **Hard** (five on 6×6) or **Expert** (six on 7×7). Pick up boxes and deliver them to houses with the same letter. Your van still carries only two parcels. You can visit a house early or return to a junction, but each street can be used only once in either direction. The last delivery ends the route.

Tap an adjacent stop, use the arrow keys, or drag from the van along dotted streets. Drag back before lifting to undo steps in that drag. **Show hint** points out a safe next street or how far to undo. **Restart** restores the map without resetting the clock or hints. **Z** or **Backspace** undoes, **Y** redoes, **H** toggles a hint, and **P** pauses.

Try `PARCELPOST-2C2-42` for a route where you need to pass a house before bringing its box back, or `PARCELPOST-4C2-42` for an Expert route. `PARCELPOST-2C-0` opens the original Challenge route. Older Starter and Tricky saves and codes still work.

### Blockudoku
Block-placement puzzle combining Sudoku grid logic with Tetris-style pieces. Line and region clears with combo scoring.

### Carom
A physics-driven 3D arena game. Two turrets fire projectiles to push pucks into the opponent's goal. Features AI opponents (4 difficulty tiers), replays, and online multiplayer via WebRTC. For local or PC-vs-phone multiplayer testing with a watchable AI bot, see [docs/carom-multiplayer-bot.md](docs/carom-multiplayer-bot.md).

**Mobile:** In **Drag** mode, slide left or right to aim without firing. Half the usable screen width covers the full arc. The turret finishes turning at its normal speed even if you lift early. Tap to fire once or hold still for 0.3 seconds to keep firing. Use a second finger to fire while aiming. In **Hold Zones**, hold either side to steer; in **Gyroscope**, tilt to aim. Tap to fire in either mode. Change modes in Carom Settings and use the corner reload button when Auto Reload is off.

**Desktop:** Use the left and right arrows to aim, click or press Enter to fire, and press R to reload.

## Platform Features

- **Escape** — Go back one menu, cancel the open dialog or collapse the paused-games drawer. During a puzzle, Escape still toggles pause.
- **Switching apps** — By default, return straight to your puzzle. Turn on **Settings → General → Pause when switching apps** to stop the clock and cover an in-progress board until you tap **Resume**. Practice stays unsaved.
- **Show or hide games** — In **Settings → Appearance → Game order**, switch games on or off, then tap **Save changes**. Hidden games keep their place, progress and history but stay out of the gallery, Resume, Surprise Me and puzzle codes. If you hide every game, tap **Choose games** on the Hub to bring them back.
- **Remembered puzzle setups** — Each puzzle menu remembers your last size or difficulty and rule choices, including Shikaku Shapes and combined Sudoku rules. Playing a puzzle code leaves those choices alone.
- **Puzzle codes** — Tap **#** next to Surprise Me on the Hub or next to Settings in a puzzle menu. Paste a full code (try `PIPES-6W-42`) to open the same starting puzzle, size and mode. Tap the code in Pause, on the results screen or under **# → Current game** to copy it. Practice is temporary and unranked: it never replaces Continue, records a replay or changes stats, streaks or achievements. Leaving discards your moves. Codes are for grid puzzles, not Blockudoku or Carom.
- **Themes** — System, Light, Dark, Neon, and custom palettes. In Settings → Appearance → Customize palette, preview clues, moves, hints and errors, check contrast, or start with Blue & gold. Choose **Apply & save** to use the palette.
- **Precision lens** — Off by default in **Settings → General**. Magnify the cell under your finger or mouse while dragging on 15×15 Shikaku (Classic or Shapes) or pressing on 12×12 Minesweeper. Minesweeper acts on press by default. With **Tap to flag**, sliding to another cell cancels a pending touch. Slide to inspect without making another move; release to dismiss.
- **Mirror puzzle controls** — Turn this on in **Settings → General** to move Undo and the first tool from left to right, even mid-puzzle. The board, number keys, color swatches and block tray keep their order.
- **Replays** — In **…**, choose **Share replay code** to include the moves, or tap **Puzzle code** to copy just the starting puzzle. You can also tap **#** while watching a local or imported replay. Older recordings may not have enough information to identify the puzzle. Minesweeper uses shorter replay codes starting with `SVM1_`. Both players need the update for these codes; older codes still open.
- **Replay practice** — In Crosslights, Bridges, Slitherlink and Skyscrapers, pause on an unfinished position and tap **Play from here** to try a different move. Practice doesn't affect saves, stats or the recording. **Retry from here** restores that position; Back returns to the paused replay.
- **Leaderboards** — Tap **#** beside a score to copy its starting puzzle when available. Ranked submissions include the puzzle code, never the replay.
- **Offline scores** — With uploads on, ranked results retry automatically, even after restarting. To recover an older result, use **Replays → … → Resubmit score** or **Settings → Leaderboards → Resubmit local scores** for recent stats and saved replays. The server keeps your best eligible result per mode. Imported replays and practice games don't count.
- **Collection Stats** — The Hub tracks solves, completion rate, solve time, hintless wins and favorite games, with details for each game. Recent solves show which Pipes or Shikaku variant you played, even after you change modes.
- **Leaderboard privacy** — On first launch or in **Settings → Leaderboards**, choose whether to submit scores, times and puzzle codes and whether other players can see them. Turning off submissions clears pending uploads. Your display name, device ID and visibility setting still sync with the server. Explicitly resubmitting local results can restore deleted scores or send results earned with uploads off.
- **Achievements** — Each achievement earned at the end of a game gets its own notification and a medal on the results screen. Notifications appear one at a time for 5.5 seconds; tap one or its × button to dismiss it immediately. Reduced Motion keeps celebrations still.
- **Audio, Haptics & Effects** — Soft reel clicks, muted coins and mellow plucks give each puzzle [distinct feedback](docs/audio-design.md). Turn on **Settings → General → Sound effects** (off by default) and adjust **Sound volume** from 0% to 100%. Enable **Quiet sound mode** to skip routine taps and placements but still hear hints, errors, completed rows, Blockudoku shatters and wins. Device haptics work independently. Use **Settings → Effects → Reduce motion** for one-tap disabling of screen shake, shockwaves, particles, touch ripples, and scene transition fades (restoring your prior individual effect choices when turned back off), or toggle each effect independently—including **Touch ripples** without changing particle effects.
- **Save/Resume** — Mid-game persistence across all puzzle games, with a Hub Multi-Game Resume drawer (`+N more paused`) and live board previews
- **Interactive Quick Guides** — All 22 puzzle games teach their first three moves on the real board. Replay a guide anytime from **How to Play**.
- **Instant Puzzle Prefetch** — Background `PuzzlePrefetchCache` warming from menus and post-win screens across async puzzle games for near-zero start latency
- **Analytics** — Local-first event recording with pluggable sinks
- **Crash Reporting** — On-device crash logs with clipboard export
