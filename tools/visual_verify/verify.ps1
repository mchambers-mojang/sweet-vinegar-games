<#
.SYNOPSIS
  Reusable visual verification & screenshot comparison runner for Sweet Vinegar Games.

.DESCRIPTION
  Launches Godot with real GPU rendering (so WorldEnvironment ACES tonemapping and
  additive HDR neon glow are active), captures screenshots, evaluates perceptual WCAG
  contrast / bloom-washout / edge-sharpness metrics, and optionally diffs against a
  previous capture directory.

.EXAMPLE
  .\tools\visual_verify\verify.ps1 -Themes neon,dark,light,custom -Mono -Crops -Assert

.EXAMPLE
  .\tools\visual_verify\verify.ps1 -OutDir visual_verify_out\after -CompareBefore visual_verify_out\before -Assert
#>
[CmdletBinding()]
param(
	[string]$Scenario = "number_path",
	[string]$Scene = "",
	[string]$Preset = "showcase",
	[string[]]$Themes = @("neon", "dark", "light", "custom"),
	[string]$NumberStyle = "",
	[string]$NumberSize = "",
	[string]$OutDir = "visual_verify_out",
	[string]$Prefix = "",
	[string]$Resolution = "390x844",
	[double]$MinContrast = 4.5,
	[string]$CompareBefore = "",
	[string]$GodotBin = "",
	[switch]$Mono,
	[switch]$Crops,
	[switch]$Assert
)

$ErrorActionPreference = "Stop"

function Resolve-GodotBin {
	param([string]$Explicit)
	if ($Explicit -and (Test-Path $Explicit)) { return $Explicit }
	if ($env:GODOT_BIN -and (Test-Path $env:GODOT_BIN)) { return $env:GODOT_BIN }
	$candidates = @(
		"C:\Godot\Godot_v4.6.3-stable_win64_console.exe",
		"C:\Godot\Godot_v4.6.3-stable_win64.exe"
	)
	foreach ($c in $candidates) {
		if (Test-Path $c) { return $c }
	}
	$cmd = Get-Command godot -ErrorAction SilentlyContinue
	if ($cmd) { return $cmd.Source }
	throw "Godot binary not found. Set `$env:GODOT_BIN or pass -GodotBin <path>."
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$godot = Resolve-GodotBin -Explicit $GodotBin

$resolvedOut = if ([System.IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $repoRoot $OutDir }

$themesCsv = ($Themes -join ",")

$captureArgs = @(
	"--path", $repoRoot,
	"--windowed",
	"--resolution", $Resolution,
	"--audio-driver", "Dummy",
	"res://tools/visual_verify/capture_runner.tscn",
	"--",
	"--scenario=$Scenario",
	"--preset=$Preset",
	"--themes=$themesCsv",
	"--out=$resolvedOut",
	"--min-contrast=$MinContrast"
)
if ($Scene) { $captureArgs += "--scene=$Scene" }
if ($Prefix) { $captureArgs += "--prefix=$Prefix" }
if ($NumberStyle) { $captureArgs += "--number-style=$NumberStyle" }
if ($NumberSize) { $captureArgs += "--number-size=$NumberSize" }
if ($Mono) { $captureArgs += "--mono" }
if ($Crops) { $captureArgs += "--crops" }
if ($Assert) { $captureArgs += "--assert" }

& $godot @captureArgs
$captureExit = $LASTEXITCODE

if ($CompareBefore) {
	$resolvedBefore = if ([System.IO.Path]::IsPathRooted($CompareBefore)) { $CompareBefore } else { Join-Path $repoRoot $CompareBefore }
	$compareOut = Join-Path $resolvedOut "compare"
	New-Item -ItemType Directory -Force -Path $compareOut | Out-Null

	$afterPngs = Get-ChildItem -Path $resolvedOut -Filter "*.png" | Where-Object {
		$_.Name -notlike "*.mono.png" -and $_.Name -notlike "*.crops.png"
	}
	foreach ($afterFile in $afterPngs) {
		$afterStem = [System.IO.Path]::GetFileNameWithoutExtension($afterFile.Name)
		$cleanStem = if ($Prefix -and $afterStem.StartsWith($Prefix)) { $afterStem.Substring($Prefix.Length) } else { $afterStem }

		$beforeFile = Get-ChildItem -Path $resolvedBefore -Filter "*$cleanStem.png" | Where-Object {
			$_.Name -notlike "*.mono.png" -and $_.Name -notlike "*.crops.png"
		} | Select-Object -First 1

		if (-not $beforeFile) { continue }

		$beforeStem = [System.IO.Path]::GetFileNameWithoutExtension($beforeFile.Name)
		$metaPath = Join-Path $resolvedOut "$afterStem.meta.json"
		$beforeReport = Join-Path $resolvedBefore "$beforeStem.report.json"
		$afterReport = Join-Path $resolvedOut "$afterStem.report.json"
		$diffPng = Join-Path $compareOut "diff_$cleanStem.png"
		$sheetPng = Join-Path $compareOut "compare_$cleanStem.png"
		$compJson = Join-Path $compareOut "compare_$cleanStem.json"

		$cmpArgs = @(
			"--headless",
			"--path", $repoRoot,
			"-s", "res://tools/visual_verify/compare_screenshots.gd",
			"--",
			"--before=$($beforeFile.FullName)",
			"--after=$($afterFile.FullName)",
			"--out-diff=$diffPng",
			"--out-sheet=$sheetPng",
			"--out-report=$compJson"
		)
		if (Test-Path $metaPath) { $cmpArgs += "--meta=$metaPath" }
		if (Test-Path $beforeReport) { $cmpArgs += "--before-report=$beforeReport" }
		if (Test-Path $afterReport) { $cmpArgs += "--after-report=$afterReport" }

		& $godot @cmpArgs
	}
}

exit $captureExit
