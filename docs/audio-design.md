# Collection audio

The Collection uses a reusable tactile palette rather than runtime
beeps: felt/glass taps, brushed pencil/erase textures, liquid Aquarium/Islands
drops, electric conduit snaps (`Pipes`, `Charge Grid`), hollow wood knocks
(`Tents & Trees`, `Bridges`), crisp tile pops (`Minesweeper`, `Nonograms`),
grounded stone clicks (`Calcudoku`, `Skyscrapers`, `Sudoku`, `Blockudoku`),
muted mechanical Carom transients, and layered musical milestone chimes.
The sounds are generated procedurally except for Blockudoku's recorded glass and ice.

## Loudness and repetition

All 33 source WAVs are mono, 44.1 kHz, 16-bit PCM, normalized to **-18 dBFS RMS**
(within 0.01 dB), with at least 1 dB of peak headroom and smooth, zero-valued
boundaries. Godot imports/compresses them using its standard WAV importer.
Do not enable importer normalization: it would undo the shared source level.

`FeedbackManager.PROFILES` supplies the intentional playback hierarchy, keeping
the existing restrained overall level: selections, notes, wall ticks and
rapid shots are very quiet; placements and errors are intermediate; goals,
completion and wins are fuller. Errors are soft, low-register corrections,
not harsh buzzers. Longer events feel bigger through layering and duration,
not just gain. **Settings → General → Sound volume** (`PlatformSettings.sfx_volume`,
persisted in `[feedback] sfx_volume`, default `1.0`) scales overall playback at
the `SFX` audio bus fader (`AudioServer.set_bus_volume_db` / `set_bus_mute`) on
startup and whenever settings change, keeping individual player gains fixed to
`PROFILES` and preserving the saved **Sound effects** toggle (muted by default).

Repeated textures alternate between two source takes and use bounded pitch
variation with no immediately repeated pitch. Musical wins/losses retain their
tuning; smaller musical cues vary only slightly. A dedicated RNG never touches
gameplay randomness. Per-cue minimum intervals coalesce rapid strokes/collisions
without delaying input. Twelve pooled voices reuse cached streams, and quiet
input cannot steal a goal or completion voice. Muting stops active sounds
immediately when settings change, including an in-flight celebration.
All voices feed the SFX bus through a -1 dB hard safety limiter so overlapping
events cannot overload the output.

## Coverage and reuse

| Interaction | Feedback |
|---|---|
| Hub, menus, settings, dialogs, replay controls | Shared quiet button/select cue; user-operated sliders and option selections also tick |
| Sudoku | Selection, stone number placement, color/note input, erase, undo/redo, hints, rejection, unit completion, win/failure |
| Shikaku | Quiet changing drag dimensions, placement, rejection, rectangle removal, undo/redo, hints, completion |
| Crown Grid | Inspect/select, crown placement, mark/erase strokes, strict & free-assist conflict errors, undo/redo, hints, completion |
| Eclipse Grid | Glyph placement/removal, strict & free-assist conflict errors, undo/redo, hints, completion |
| Number Path | Drag selection, accepted path steps, truncation, contradiction, undo/redo, hints, completion |
| Akari | Bulbs, exclusion marks, erase, bulb & clue conflicts, undo/redo, hints, completion |
| Aquarium | Liquid placement/level-change cue, row/column overflow errors, undo/redo, hints, completion |
| Blockudoku | Grab, quiet grid preview, rotation, stone placement/rejection, undo/redo, glass shatter, game-over cadence |
| Domino Weave | Tile placement, tray return/erase, conflict errors, undo/redo, hints, completion |
| Charge Grid | Electric conduit moves, dead-end & rejected move errors, undo/redo/reset, hints, completion |
| Bridges | Wood bridge placement, blocked/full route errors, checkpoint/revert, undo/redo/reset, hints, completion |
| Slitherlink | Edge placement, X-mark pencil, clear/undo/reset, dot/clue conflict errors, checkpoint/revert, hints, completion |
| Skyscrapers | Stone tower placement, notes toggle & pencil, locked/conflict errors, checkpoint/revert, undo/redo/reset, hints, completion |
| Minesweeper | Crisp pop reveals/chords, flag pencil, unflag/undo erase, conflict & over-flagged chord errors, hints, win/loss |
| Pipes | Electric conduit rotation, lock/unlock, locked-tile select, closed-loop errors, undo/redo, hints, completion |
| Islands | Liquid Sea paint, Land dot pencil, erase, conflict errors, undo/redo, hints, completion |
| Tents & Trees | Wood tent placement, grass pencil, erase, conflict errors, undo/redo, hints, completion |
| Calcudoku | Selection, stone digit placement, notes pencil, erase/undo, cage completion, conflict & invalid-note errors, hints, completion |
| Nonograms | Crisp pop fills/redo, X-mark pencil, erase/undo, line conflict errors, hints, completion |
| Carom, offline and online | Shots, projectile and puck collisions, reload start/ready, goals, win/loss and opponent-forfeit win |
| Achievements | Completion chime when the toast appears |

Blockudoku plays the stone click only on drops that don't clear tiles.
Clearing drops play just the recorded ice and glass shatter when the first
tile breaks, with no placement click or completion chime. Multi-line clears
and game-over sweeps each trigger one shatter. Particle settings only affect visuals.

Generic UI feedback is deferred until gameplay handlers run; if that input
already produced a semantic cue, the extra button tick is suppressed. Setting
a toggle programmatically does not click. Native button activation preserves
scroll-drag cancellation. Replay adapters remain silent during playback/seek;
the replay's actual UI controls still sound. Continuous aim, scrolling, timers,
and animations are deliberately silent rather than adding an ambient drone.
Carom sound observes presentation events, never changes the deterministic Sim,
and deduplicates puck-puck collision pairs and projectile-puck mirror events.

## Maintaining the palette

Rebuild or verify from the repository root using only Python's standard library:

```powershell
python tools\audio\generate.py
python tools\audio\generate.py --check
```

Commit regenerated WAVs with any generator changes. `--check` verifies exact PCM,
format, matched RMS, peak headroom and click-free boundaries. Run Godot
`--headless --import` before tests in a fresh checkout. Focused sound regression:

```powershell
C:\Godot\Godot_v4.6.3-stable_win64_console.exe --headless -s res://addons/gut/gut_cmdln.gd -gconfig= -gtest=res://test/test_feedback_manager.gd -gexit
```

Use an isolated `APPDATA` for Godot runs as described in `architecture.md`.

### Blockudoku recording sources

Both sources are dedicated to the public domain under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
The 640 ms excerpts in `tools/audio/recordings/` are mono 44.1 kHz, 16-bit PCM.
They are build inputs only (`.gdignore`); only the two mixed shatter cues ship.

| Excerpts | Source | Start times | Processing before trimming |
|---|---|---|---|
| `ice_1.wav`, `ice_2.wav` | Nox_Sound, [Foley_Natural_Ice_Breaking_Sequence_Stereo.wav](https://freesound.org/people/Nox_Sound/sounds/625740/) (Freesound HQ MP3 preview) | 0.115 s, 38.056 s | 65 Hz high-pass, downmix and resample |
| `window_1.wav`, `window_2.wav` | USC Cinema, digitized by Craig Smith, [Red Library: Crashes](https://archive.org/details/Red_Library_Crashes), `R28-13-Glass Windows Smashed` (FLAC) | 8.535 s, 12.614 s | 90 Hz high-pass and resample |
