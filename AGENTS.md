## Agent skills

### Issue tracker

Issues are tracked in GitHub Issues on this repo. See `docs/agents/issue-tracker.md`.

### Triage labels

Default label vocabulary (needs-triage, needs-info, ready-for-agent, ready-for-human, wontfix). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout — one CONTEXT.md at the repo root. See `docs/agents/domain.md`.

### Codebase architecture

High-level repo layout, authoritative Platform seams, "Adding a new Game" checklist, and headless GUT test commands live in `docs/architecture.md`.

### Visual verification

Real GPU-rendered screenshot capture (with `WorldEnvironment` neon glow/ACES active), WCAG contrast checks, monochrome simulation, and before/after visual diffing live in `tools/visual_verify/`. See `docs/visual-verification.md`.

### Carom multiplayer bot & remote routing

Reusable watchable/headless `CaromAI` netcode bot (`tools/start_carom_bot.ps1`, `--carom-bot` CLI flags, in-app Bot Tools, `-ForceRelay` ICE filtering, and `server/signaling/` TURN/matchmaking notes). See `docs/carom-multiplayer-bot.md`.
