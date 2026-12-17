<#
.SYNOPSIS
    Launches a watchable Carom multiplayer AI bot window for testing online or local play.

.DESCRIPTION
    Starts Sweet Vinegar Games directly in Carom multiplayer bot mode using the real
    CaromAI and multiplayer netcode stack. By default it connects to the remote Azure
    signaling server and hosts a 4-character room code so you can join from your phone
    or another PC while watching the bot play in a visible desktop window.

.EXAMPLE
    .\tools\start_carom_bot.ps1
    Hosts a remote room on Azure (Medium AI) ready to join from a phone.

.EXAMPLE
    .\tools\start_carom_bot.ps1 -ForceRelay -Difficulty hard
    Hosts a remote room and forces TURN relay / drops LAN host candidates so traffic
    routes remotely even on the same home Wi-Fi.

.EXAMPLE
    .\tools\start_carom_bot.ps1 -Mode matchmake
    Enters the remote Azure matchmaking queue (tap "Play Online" on your phone).

.EXAMPLE
    .\tools\start_carom_bot.ps1 -Room A3K7
    Joins an existing remote room code created on your phone or PC.

.EXAMPLE
    .\tools\start_carom_bot.ps1 -Mode local
    Starts a local TCP bot for quick same-machine side-by-side testing.
#>
[CmdletBinding()]
param(
    [ValidateSet("host", "matchmake", "join", "local", "local_host", "local_join")]
    [string]$Mode = "host",

    [string]$Room = "",

    [ValidateSet("easy", "medium", "hard", "brutal")]
    [string]$Difficulty = "medium",

    [switch]$ForceRelay,

    [string]$SignalingUrl = "",

    [string]$GodotPath = "",

    [switch]$Headless,

    [switch]$NoAutoRematch,

    [switch]$NoAutoRenew
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Resolve-GodotExecutable {
    param([string]$ExplicitPath)

    if ($ExplicitPath) {
        if (Test-Path -LiteralPath $ExplicitPath) {
            return (Resolve-Path -LiteralPath $ExplicitPath).Path
        }
        throw "Godot executable not found at '$ExplicitPath'."
    }

    if ($env:GODOT_PATH -and (Test-Path -LiteralPath $env:GODOT_PATH)) {
        return (Resolve-Path -LiteralPath $env:GODOT_PATH).Path
    }

    foreach ($cmdName in @("godot4", "godot")) {
        $cmd = Get-Command $cmdName -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source) {
            return $cmd.Source
        }
    }

    # Prefer console build when present so room code and ICE routing logs print in this terminal
    # while still opening the visible desktop game window.
    $searchDirs = @(
        "C:\Godot",
        "$env:LOCALAPPDATA\Programs\Godot",
        "C:\Program Files\Godot",
        "$env:USERPROFILE\scoop\apps\godot\current"
    )
    foreach ($dir in $searchDirs) {
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        $consoleExe = Get-ChildItem -Path $dir -Filter "*godot*console*.exe" -File -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -First 1
        if ($consoleExe) { return $consoleExe.FullName }

        $guiExe = Get-ChildItem -Path $dir -Filter "*godot*.exe" -File -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -First 1
        if ($guiExe) { return $guiExe.FullName }
    }

    throw "Could not find Godot 4 executable. Set GODOT_PATH or pass -GodotPath 'C:\Godot\Godot_v4.6.3-stable_win64_console.exe'."
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$godotExe = Resolve-GodotExecutable -ExplicitPath $GodotPath

if ($Room -and $Mode -eq "host") {
    $Mode = "join"
}

$godotArgs = @("--path", $repoRoot)
if ($Headless) {
    $godotArgs += "--headless"
}

$godotArgs += "--"
$godotArgs += "--carom-bot"
$godotArgs += "--bot-mode=$Mode"
$godotArgs += "--difficulty=$Difficulty"

if ($Room) {
    $godotArgs += "--room=$($Room.Trim().ToUpper())"
}
if ($SignalingUrl) {
    $godotArgs += "--signaling-url=$SignalingUrl"
}
if ($ForceRelay) {
    $godotArgs += "--force-relay"
}
if ($NoAutoRematch) {
    $godotArgs += "--no-auto-rematch"
}
if ($NoAutoRenew) {
    $godotArgs += "--no-auto-renew"
}

$effectiveServer = if ($SignalingUrl) {
    $SignalingUrl
} elseif ($Mode -like "local*") {
    "Local TCP (127.0.0.1:8081)"
} else {
    "wss://carom-signaling-dae9dadjh0h9aqgb.westus3-01.azurewebsites.net"
}

Write-Host "=== Carom Multiplayer Bot ===" -ForegroundColor Cyan
Write-Host "Godot      : $godotExe"
Write-Host "Mode       : $Mode"
Write-Host "Difficulty : $Difficulty"
Write-Host "Server     : $effectiveServer"
Write-Host "ForceRelay : $(if ($ForceRelay) { 'ON (drop LAN host candidates / prefer TURN relay)' } else { 'OFF' })"
if ($Room) {
    Write-Host "Room Code  : $($Room.Trim().ToUpper())" -ForegroundColor Yellow
}
Write-Host ""

& $godotExe @godotArgs
exit $LASTEXITCODE
