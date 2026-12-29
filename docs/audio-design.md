# Collection audio

The puzzle palette borrows the small mechanical sounds of a slot machine:
a spring catches and seats on selection, a muted coin lands on placement,
and three spaced coin strikes resolve into a warm chord on a win. There is
no spinning loop, background music or separate payout timer. Sounds are
synthesized offline or mixed from the recorded water, glass, wood and ice below.

Filtered contact noise gives pencil and erase strokes a brushed texture.
Game-specific actions keep their own shapes: rising drops, relay clicks,
hollow wood knocks, falling pops and low stone taps. Hints rise, corrections
fall softly, and milestones use plucked notes from the same C major pentatonic
scale. Carom retains its own shot, impact, wall, reload and goal sounds.

## Loudness and repetition

All 41 shipped WAVs are mono, 44.1 kHz, 16-bit PCM, normalized to **-18 dBFS RMS**
(within 0.01 dB), with at least 1 dB of peak headroom and smooth, zero-valued
boundaries. Godot imports/compresses them using its standard WAV importer.
Do not enable importer normalization: it would undo the shared source level.

`FeedbackManager.PROFILES` sets the mix. At full volume, individual selections
and pencil strokes sit at -42 and -41 dBFS RMS, placements at -39 to -36,
corrections at -38 and wins at -32. The first action plays immediately.
Subsequent strokes of the same kind within 70–90 ms are coalesced, not queued.
The feedback tests mix a second of each repeated action at its fastest allowed
rate and check for -46 to -32 dBFS RMS and peaks below -20 dBFS before limiting.

**Settings → General → Sound volume** (`PlatformSettings.sfx_volume`,
persisted in `[feedback] sfx_volume`, default `1.0`) scales overall playback at
the `SFX` audio bus fader (`AudioServer.set_bus_volume_db` / `set_bus_mute`) on
startup and whenever settings change, keeping individual player gains fixed to
`PROFILES` and preserving the saved **Sound effects** toggle (muted by default).

**Quiet sound mode** (`[feedback] quiet_sounds`, off by default) skips cues
below priority 2 before they use a voice or start a cooldown. This silences
UI clicks, routine moves and collisions but keeps hints, errors, completed
units, shatters, goals, wins and losses. It never enables sound, changes the
volume or affects vibration.

Repeated textures alternate between two source takes and use bounded pitch
variation with no immediately repeated pitch. Corrections, hints, unit completions
and outcomes retain their tuning. A dedicated RNG never touches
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
| Aquarium | Rising pour on fill, hollow gurgle on drain, overflow error instead of a pour, neutral water on undo/redo, hints, completion |
| Blockudoku | Grab, quiet grid preview, rotation, stone placement/rejection, undo/redo, glass shatter, game-over cadence |
| Domino Weave | Tile placement, tray return/erase, conflict errors, undo/redo, hints, completion |
| Charge Grid | Electric conduit moves, dead-end & rejected move errors, undo/redo/reset, hints, completion |
| Crosslights | Single glass contact on placement, damped double click on a turn, wrong ring and mirror limit errors, erasing, restart, undo/redo, hint previews, completion |
| Bridges | Wood bridge placement, blocked/full route errors, checkpoint/revert, undo/redo/reset, hints, completion |
| Slitherlink | Edge placement, X-mark pencil, clear/undo/reset, dot/clue conflict errors, checkpoint/revert, hints, completion |
| Skyscrapers | Stone tower placement, notes toggle & pencil, locked/conflict errors, checkpoint/revert, undo/redo/reset, hints, completion |
| Minesweeper | Soft pop reveals/chords, flag pencil, unflag/undo erase, conflict & over-flagged chord errors, hints, win/loss |
| Pipes | Electric conduit rotation, lock/unlock, locked-tile select, closed-loop and short-circuit errors, undo/redo, hints, completion |
| Islands | Liquid Sea paint, Land dot pencil, erase, conflict errors, undo/redo, hints, completion |
| Tents & Trees | Wood tent placement, grass pencil, erase, conflict errors, undo/redo, hints, completion |
| Harbor | Wood ship placement, water marks and line fills, erase, undo/redo, conflict errors, hint previews, completion |
| Parcel Post | Wood street steps, pop pickups, delivery chimes, blocked streets and full bags, undo/redo/restart, hints, completion |
| Calcudoku | Selection, stone digit placement, notes pencil, erase/undo, cage completion, conflict & invalid-note errors, hints, completion |
| Nonograms | Soft pop fills/redo, X-mark pencil, erase/undo, line conflict errors, hints, completion |
| Carom, offline and online | Shots, projectile and puck collisions, reload start/ready, goals, win/loss and opponent-forfeit win |
| Achievements | Completion chime on mid-game toasts; results medals share the win sound rather than stacking chimes |

Blockudoku plays the stone click only on drops that don't clear tiles.
Clearing drops play just the recorded `shatter` when the first tile breaks,
with no placement click or completion chime. Multi-line clears and game-over
sweeps each trigger one shatter. The two original 640 ms takes alternate
at -18 dB player gain with a 350 ms cooldown. Particle settings only affect visuals.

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
C:\Godot\Godot_v4.6.3-stable_win64_console.exe --headless -s res://addons/gut/gut_cmdln.gd -gconfig= '-gtest=res://test/test_feedback_manager.gd,res://test/test_audio_coverage.gd,res://test/test_blockudoku_game_screen.gd' -gexit
```

Use an isolated `APPDATA` for Godot runs as described in `architecture.md`.

To audition the actual mix, enable **Settings → General → Sound effects**.
Drag a Number Path, alternate Sudoku notes, numbers and undo, and clear a
Blockudoku line. Finish a puzzle to hear the resolving cadence. Playing the
raw files in `assets/audio/` skips the per-cue gain and repetition controls.

### Recording sources

These sources are dedicated to the public domain under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
The excerpts in `tools/audio/recordings/` are mono 44.1 kHz, 16-bit PCM.
They are build inputs only (`.gdignore`); only the mixed cues ship. The new takes
are peak-scaled to 0.87 before mixing. `generate.py` shapes the same two glass
takes into a single placement and a pair of contacts 43 ms apart for rotation.

| Excerpts | Source | Start times | Processing before trimming |
|---|---|---|---|
| `pour_1.wav`, `pour_2.wav` | Breviceps, [Faucet + sink + drain gurgling](https://freesound.org/people/Breviceps/sounds/458401/) (Freesound HQ MP3 preview) | 0.650 s, 2.210 s | 180–6800 Hz, 250 ms |
| `drain_1.wav`, `drain_2.wav` | Same recording, drain section | 12.762 s, 13.218 s | 95–5000 Hz, 240 ms |
| `glass_1.wav`, `glass_2.wav` | Kenney, [Impact Sounds](https://kenney.nl/assets/impact-sounds) 1.0, `impactGlass_light_003.ogg` and `_004.ogg` | 0 s | 220–7000 Hz, 180 ms |
| `wood_1.wav`, `wood_2.wav` | Kenney, [Impact Sounds](https://kenney.nl/assets/impact-sounds) 1.0, `impactWood_light_000.ogg` and `_002.ogg` | 0 s | 90–5500 Hz, 150 ms |
| `ice_1.wav`, `ice_2.wav` | Nox_Sound, [Foley_Natural_Ice_Breaking_Sequence_Stereo.wav](https://freesound.org/people/Nox_Sound/sounds/625740/) (Freesound HQ MP3 preview) | 0.115 s, 38.056 s | 65 Hz high-pass, downmix and resample |
| `window_1.wav`, `window_2.wav` | USC Cinema, digitized by Craig Smith, [Red Library: Crashes](https://archive.org/details/Red_Library_Crashes), `R28-13-Glass Windows Smashed` (FLAC) | 8.535 s, 12.614 s | 90 Hz high-pass and resample |
