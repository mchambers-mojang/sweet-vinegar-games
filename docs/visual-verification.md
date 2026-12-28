# Visual Verification & Screenshot Comparison

Sweet Vinegar Games uses Godot's mobile renderer with a `WorldEnvironment` (ACES tonemapping + additive HDR glow at `glow_hdr_threshold = 0.8`) when `AppTheme.uses_glow()` is true: Neon and dark-background custom palettes. Light-background custom palettes skip bloom to avoid washing out text. Because `--headless` disables GPU rendering and viewport capture, visual/contrast bugs caused by bloom or tonemapping **cannot** be caught by headless unit tests alone.

`tools/visual_verify/` provides an automated, repeatable, zero-dependency visual verification loop that captures real GPU-rendered screenshots, measures pixel-level WCAG contrast and bloom washout, simulates monochrome output, and generates before/after visual diff sheets.

## Quick Start

### Capture and Assert (Windows PowerShell)

```powershell
.\tools\visual_verify\verify.ps1 -Themes neon,dark,light,custom -Mono -Crops -Assert
```

### Capture and Assert (macOS / Linux)

```bash
./tools/visual_verify/verify.sh --themes=neon,dark,light,custom --mono --crops --assert
```

### Direct Godot Invocation

```powershell
C:\Godot\Godot_v4.6.3-stable_win64_console.exe `
  --path . --windowed --resolution 390x844 --audio-driver Dummy `
  res://tools/visual_verify/capture_runner.tscn -- `
  --scenario=number_path --preset=showcase --themes=neon,dark,light,custom `
  --out=visual_verify_out --mono --crops --assert
```

`capture_runner.tscn` automatically backs up and restores `user://settings.cfg` before quitting, cancels `SceneTransition`'s initial fade overlay so the first frame is captured at full brightness, and exits with code `0` on pass or `1` when `--assert` detects a legibility failure.

## Before / After Comparison Workflow (Autopilot Loop)

1. **Capture baseline ("before")** before editing rendering code:
   ```powershell
   .\tools\visual_verify\verify.ps1 -OutDir visual_verify_out\before -Prefix before_ -Themes neon,dark,light,custom -Mono -Crops
   ```
2. **Apply the fix**, then **capture + compare + assert ("after")**:
   ```powershell
   .\tools\visual_verify\verify.ps1 -OutDir visual_verify_out\after -Prefix after_ -Themes neon,dark,light,custom -Mono -Crops -Assert -CompareBefore visual_verify_out\before
   ```
3. **Inspect outputs**:
   - `visual_verify_out\after\after_summary.json` and per-capture `*.report.json`: exact WCAG 2.1 contrast ratios (`fg_bg_contrast`), stroke edge sharpness (`edge_p95`), bloom washout ratios (`clipped_white_ratio`), monochrome contrast (`mono_contrast`), and per-ROI pass/fail status.
   - `visual_verify_out\after\compare\compare_<name>.png`: side-by-side `[BEFORE | AFTER | DIFF]` sheet with 4× nearest-neighbor zoomed crops of checkpoints underneath.
   - `*.mono.png`: Rec. 709 grayscale render for verifying non-color accessibility.

### Standalone Headless Diff Tool

To compare any two PNG screenshots directly (works with `--headless`):

```powershell
C:\Godot\Godot_v4.6.3-stable_win64_console.exe --headless --path . `
  -s res://tools/visual_verify/compare_screenshots.gd -- `
  --before=path\before.png --after=path\after.png `
  --meta=path\after.meta.json `
  --before-report=path\before.report.json --after-report=path\after.report.json `
  --out-diff=path\diff.png --out-sheet=path\compare.png --out-report=path\compare.json
```

## Supported Capture Flags

| Flag | Default | Description |
|---|---|---|
| `--scenario=<name>` | `number_path` | Named deterministic scenario in `capture_runner.gd` |
| `--scene=res://...` | _(empty)_ | Capture any arbitrary `.tscn` directly |
| `--preset=<name>` | `showcase` | For `number_path`: `showcase` (7×7 with barriers, visited/head/unvisited, 1–12), or real generated `easy`, `medium`, `hard`, `expert` |
| `--themes=<csv>` | `neon` | Comma-separated subset of `neon,dark,light,custom` |
| `--number-style=<id>` | _(settings default)_ | Override Number Path checkpoint style (`auto`, `high_contrast`, `dark_core`, `solid_fill`) |
| `--number-size=<id>` | _(settings default)_ | Override Number Path number size (`normal`, `large`) |
| `--out=<dir>` | `visual_verify_out` | Output directory for PNGs and JSON reports |
| `--prefix=<str>` | _(empty)_ | Optional filename prefix (e.g., `before_`, `after_`) |
| `--mono` | `false` | Emit Rec. 709 monochrome `.mono.png` screenshots |
| `--crops` | `false` | Emit 4× zoomed ROI crop strip `.crops.png` |
| `--min-contrast=<n>` | `4.5` | Minimum WCAG 2.1 contrast ratio required per ROI |
| `--assert` | `false` | Exit with code `1` if any ROI fails legibility assertions |

For `--scenario=nonograms`, `--preset=showcase` samples clues on a populated board. Use `stroke` or `stroke_full` to also measure the live count for a six-square row or a ten-square column. Use `reveal_quick`, `reveal`, or `reveal_challenge` for the 5×5, 7×7, or 10×10 picture, and `reveal_dialog` for the results preview. Reveal checks sample the boundary between filled squares and blank canvas, not the caption. Include `custom_light` alongside `custom` to check both custom backgrounds.

## Extending to Other Games

Use `--scenario=micro_tutorial --preset=<guide>` to capture the real Quick Guide overlay, including its gameplay lighting. Use a game ID, `pipes_split` or `shikaku_perimeters`. Append `_step2` or `_complete` to the preset to inspect the next move or the finished board. Guide captures are for visual inspection; use the board scenarios below for measured contrast.

Use `--scenario=crosslights` with `--preset=starter` or `--preset=showcase` for a hint on a partially lit Starter or Challenge board, or `--preset=conflict` for beam C at the wrong ring on Tricky. `--preset=detours_7` and `--preset=detours_8` show hints on four- and five-beam networks; `detours` and `detours_6` cover legacy wall boards. `expert` and `master` show the 9×9 and 10×10 networks. Every emitter and receiver letter is measured. Use `--themes=system,light,dark,neon,custom,custom_light --mono --assert` for the palette sweep.

Use `--scenario=pipes --preset=split` for a partially solved 6×6 Split Circuit board with a hint. `split_4` and `split_8` exercise the other sizes. Each checks both source letters and powered conduits. Include `--themes=system,light,dark,neon,custom,custom_light --mono --assert` for the full palette sweep.

Use `--scenario=harbor` with `--preset=starter` for a filled zero row and hint, `--preset=showcase` for a populated Challenge chart with a hint, `hard` or `expert` for a 9×9 or 10×10 chart, or `--preset=conflict` for touching ships and overfilled lines. Each includes a partly crossed-off fleet. Every ship button and every row and column number is measured. Use `--themes=system,light,dark,neon,custom,custom_light --mono --assert` for the palette checks.

Use `--scenario=parcel_post` to measure the visible box, house and van letters. `--preset=starter` shows the first pickup, `--preset=showcase` shows a Challenge route with a full bag and a hint, and `--preset=conflict` tries to collect a third box in Tricky. `hard` and `expert` show hints on partially driven 6×6 and 7×7 routes. Include `--themes=system,light,dark,neon,custom,custom_light --mono --assert` and check the van badge at 320×568 as well as 390×844.

- Add a new `_setup_<game>_scenario()` + `_collect_<game>_rois()` branch in `tools/visual_verify/capture_runner.gd` that instantiates the game screen, populates deterministic board state, and returns circular/labeled ROIs (`{label, cx, cy, radius}`).
- Reuse `tools/visual_verify/visual_metrics.gd` (`analyze_badge_legibility`, `contrast_ratio`, `to_monochrome`, `compare_images`, `build_comparison_sheet`) — unit-tested in `test/test_visual_metrics.gd`.
