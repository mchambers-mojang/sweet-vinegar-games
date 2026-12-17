# Carom Multiplayer Bot & Remote Routing Guide

Carom includes a reusable, watchable multiplayer AI bot that drives a Turret with the real `CaromAI` Controller through the full multiplayer netcode stack (`CaromOnlineMatchController` → `CaromMultiplayerController` → `InputCodec` → `CaromNetwork` / `CaromLocalNetwork`). Use it to watch Carom multiplayer matches on desktop, test PC-vs-phone remote routing, or run automated headless multiplayer tests without manual setup.

## Architecture & Entry Points

| File | Responsibility |
|---|---|
| `carom/scripts/netcode/carom_bot_config.gd` | `CaromBotConfig` — parses and round-trips `--carom-bot` CLI flags (`mode`, `room_code`, `difficulty`, `signaling_url`, `force_relay`, `auto_rematch`, `auto_renew`, `exit_on_disconnect`). |
| `carom/scripts/netcode/carom_bot_session.gd` | `CaromBotSession` — self-healing bot lifecycle controller, waiting card (room code, Copy Code, mode/difficulty/Force Relay toggles, live ICE telemetry), and compact non-blocking in-match status bar. |
| `carom/scripts/netcode/carom_online_match_controller.gd` | `CaromOnlineMatchController.configure_bot(difficulty_level, force_relay)` attaches `CaromAI` to `_local_turret` while keeping `multiplayer_driven = true` so all AI aim/fire/reload inputs flow through `InputCodec` and the live transport. |
| `carom/scripts/netcode/carom_network.gd` | WebRTC transport: fetches `/ice-servers` for manual rooms, parses `iceServers` on `matched` / `room_joined`, tracks local/remote ICE candidate types, filters candidates/SDP when `force_relay` is enabled, and sends room `keepalive` heartbeats when supported. |
| `scripts/game_picker.gd` & `carom/scripts/carom_arena.gd` | Detect `--carom-bot` on boot (skipping first-boot name prompt and Hub) and support spawning a side-by-side desktop bot window via `OS.create_process`. |
| `carom/scripts/carom_online_menu.gd` | Exposes **Bot Tools** on desktop/debug builds. |
| `tools/start_carom_bot.ps1` | Reusable Windows PowerShell launcher that locates Godot 4 and launches a visible (or headless) bot session. |

## Launch Methods

### 1. PowerShell Launcher (`tools/start_carom_bot.ps1`)

```powershell
# Default: remote Azure room host (Medium AI) in a visible window — ready for phone play
.\tools\start_carom_bot.ps1

# Force remote routing even on the same Wi-Fi (drops LAN host candidates / uses TURN relay)
.\tools\start_carom_bot.ps1 -ForceRelay -Difficulty hard

# Queue on remote Azure matchmaking (tap "Play Online" on phone to match)
.\tools\start_carom_bot.ps1 -Mode matchmake

# Join an existing 4-character remote room code created on phone or another PC
.\tools\start_carom_bot.ps1 -Room A3K7

# Local TCP side-by-side testing (127.0.0.1:8081)
.\tools\start_carom_bot.ps1 -Mode local
```

Parameters: `-Mode` (`host` | `matchmake` | `join` | `local` | `local_host` | `local_join`), `-Room`, `-Difficulty` (`easy` | `medium` | `hard` | `brutal`), `-ForceRelay`, `-SignalingUrl`, `-GodotPath` (or `$env:GODOT_PATH`), `-Headless`, `-NoAutoRematch`, `-NoAutoRenew`.

### 2. In-App (`Carom → Online → Bot Tools`)

Available on desktop and debug builds inside `CaromOnlineMenu`:

- **Play vs Remote Bot** *(desktop)* — creates a remote room via Azure signaling and auto-spawns a watchable side-by-side bot window that joins it over WebRTC.
- **Host Remote Bot (Phone)** — turns the current window into a persistent watchable remote room host for phone play.
- **Queue Remote Bot (Matchmake)** — turns the current window into a persistent watchable remote matchmaking bot.
- **Play vs Local Bot** *(desktop)* — hosts local TCP and spawns a watchable side-by-side local TCP bot window.

### 3. Direct Godot CLI Flags

```powershell
Godot_v4.6.3-stable_win64_console.exe --path . -- `
  --carom-bot --bot-mode=host --difficulty=medium [--room=ABCD] `
  [--force-relay] [--signaling-url=wss://...] `
  [--no-auto-rematch] [--no-auto-renew] [--exit-on-disconnect]
```

Passing `--room=ABCD` without `--bot-mode` automatically selects `join` mode.

## PC-vs-Phone Remote Testing Workflow

1. Run `.\tools\start_carom_bot.ps1` (or click **Host Remote Bot (Phone)** in **Bot Tools**).
2. The desktop window displays the 4-character room code (also printed to console as `[CaromBot] Room ready: XXXX`).
3. On your phone, open **Carom → Online → Join Room**, enter the code, and connect (or use `-Mode matchmake` + **Play Online** once matchmaking is deployed).
4. Once gameplay starts, the waiting card collapses to a slim top banner so the full 3D arena is watchable. Press **F3** in the bot window to toggle the `CaromAI` debug overlay.
5. After a match ends, the bot automatically accepts/requests rematches. If the phone disconnects or leaves to the menu, the bot automatically opens a fresh session with no manual re-setup.

## Force Relay (`-ForceRelay`) & ICE Routing HUD

When a PC and phone share the same home Wi-Fi, WebRTC ICE normally selects local `host` LAN candidates. To verify true remote routing:

- Pass `-ForceRelay` / `--force-relay` or toggle **Force Remote Relay (skip LAN)** in the bot UI.
- **When the signaling server provides Cloudflare TURN credentials:** the bot advertises *only* `typ relay` candidates and drops incoming `typ host` candidates (accepting `relay` and `srflx` so even an un-updated STUN-only phone still routes through the bot's TURN allocation).
- **When the server provides no TURN credentials (STUN-only):** the bot drops `typ host` candidates and falls back to `srflx` (note: same-Wi-Fi `srflx`↔`srflx` depends on router NAT hairpinning; cellular or deployed TURN is recommended).

### Reading the Routing Telemetry

Both the waiting card, live top banner, and console logs report candidate counts:

- `host` — local LAN interface address (direct LAN shortcut).
- `srflx` — server-reflexive public NAT address discovered via STUN.
- `relay` — TURN server relay address (guaranteed remote routing across restrictive NATs / same-LAN tests).
- `filtered: L/R` — count of local/remote candidates dropped by `--force-relay`.

## Headless Bot Usage (Automated & Agent Testing)

Use `-Headless` (or `--headless`) to run automated bots without opening a GUI window — useful for agent verification, signaling smoke tests, and soak tests:

```powershell
# Smoke-test against the live Azure signaling server
.\tools\start_carom_bot.ps1 -Headless -Difficulty medium

# Match two headless WebRTC bots against a local signaling server
$env:PORT = "18090"; $env:DB_PATH = ":memory:"; node server\signaling\dist\server.js
.\tools\start_carom_bot.ps1 -Headless -Mode matchmake -Difficulty hard -SignalingUrl ws://127.0.0.1:18090
.\tools\start_carom_bot.ps1 -Headless -Mode matchmake -Difficulty medium -SignalingUrl ws://127.0.0.1:18090
```

GUT unit and end-to-end netcode tests live in `test/test_carom_multiplayer_bot.gd`:

```powershell
C:\Godot\Godot_v4.6.3-stable_win64_console.exe --headless -s res://addons/gut/gut_cmdln.gd -gselect=test_carom_multiplayer_bot -gexit
```

## Signaling Server (`server/signaling/`) Deployment Note

- `.github/workflows/deploy-signaling.yml` builds and deploys `server/signaling/` to Azure (`wss://carom-signaling-dae9dadjh0h9aqgb.westus3-01.azurewebsites.net`) on pushes to `main`.
- The signaling server supports manual rooms (`create`, `join`, `answer`, `ice`), room `keepalive` / `room_expired`, matchmaking (`matchmake`, `offer`, `cancel_matchmake`), `GET /health`, and `GET /ice-servers`.
- Ephemeral Cloudflare TURN credentials require `CLOUDFLARE_TURN_KEY_ID` and `CLOUDFLARE_TURN_API_TOKEN` in Azure App Service settings (cached 12h, 24h TTL). Without them, `GET /health` reports `turn_configured: false` and clients fall back to STUN.
- If targeting an older signaling deployment without `keepalive` / `/ice-servers`, manual room-code hosting still works automatically using a 55-second client-side room renewal timer.
