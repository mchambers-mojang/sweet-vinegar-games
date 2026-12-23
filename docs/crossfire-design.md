# Carom — Game Design Document

## Vision

A neon-drenched, physics-driven arena game inspired by the 90s board game Crossfire. Players fire limited ammunition to ricochet a puck into their opponent's goal. The aesthetic is Geometry Wars meets Rocket League — glowing wireframes, particle trails, screen-shaking impacts, all wrapped in the Sweet Vinegar Games visual identity.

## Core Loop

1. **Aim** — rotate your mounted turret within a constrained firing arc
2. **Fire** — spend ammo from a finite clip to shoot projectiles at the puck
3. **Reload** — manually trigger a reload that refills the clip over time, creating timing risk
4. **Ricochet** — use arena walls and the puck's irregular contact shape for unpredictable deflections
5. **Score** — puck enters opponent's goal zone = 1 point, then resets to center until score limit reached

## Mechanics

### Ammo System
- Players start each round with a finite clip (target M1: 8 shots)
- Reloading is manual and refills one round at a time over a short interval
- Reload can be interrupted so you can fire whatever ammo has already been restored
- Ammo pickups are out of scope for M1; future variants can add alternate ammo types or arena refills
- Ammo types (future): standard, heavy (slow but high force), scatter, guided

### Puck Physics
- Each match starts with a triangular puck and a six-point star. Both have the same mass, tip radius, and scoring rules.
- The neon rims follow the collision outlines. A shot can enter a notch or glance off a point, and off-center impacts impart spin.
- Impacts use the speed of the rim at the contact point. A turning edge can drive a shot back harder, and clipping a wall can start, slow, or reverse a puck's spin.
- Ricochets off arena walls with controlled energy loss (doesn't bounce forever)
- Multiple projectiles hitting simultaneously = big momentum transfer
- Puck speed cap to prevent instant-goal cheese

### Player / Turret
- Players are stationary mounted turrets in M1 — no player movement
- Core interaction is aiming left/right within a firing arc and choosing when to shoot or reload
- Turrets sit just inside their own goal line, creating an immediate offense/defense tradeoff
- Getting hit by projectiles or adding stun/elimination rules is deferred until the stationary-turret prototype proves fun

### Arena
- M1 starts with a rectangular arena roughly 20×12 units with goals at opposite ends
- Arena should be authored with future curvature/sloping in mind; a slight arc or grade can help the puck naturally drift back toward scoring spaces
- Corners should be beveled, rounded, or otherwise shaped so the puck does not get trapped
- Goals sit at opposite ends as slot/zone targets the puck must fully enter
- Possible arena hazards (future): bumpers, moving walls, gravity wells
- Multiple arena layouts for variety

### Scoring
- First to N goals wins (configurable: 3, 5, 7)
- Match timer optional (sudden death if tied at time)

## Camera

- **M1 camera**: top-down, centered to show the full arena and both turrets at all times
- **Future options**: isometric and first-person experiments can happen later if the prototype benefits from them

Top-down is the default because stationary turrets and ricochet planning both benefit from full-board readability.

## Visual Style

- **Neon wireframe** arena walls and floor grid
- **Glowing projectiles** with motion trails (reuse ring/ribbon system from drag effect)
- **Puck** — bright, pulsing, leaves a trail showing momentum direction
- **Impact effects** — screen shake, particle burst, ripple distortion on wall hits
- **Goal scored** — explosion of particles, board shatter-style celebration
- **Player** — simple geometric avatar (sphere, triangle) with glow outline
- **UI** — minimal, neon-styled score display at top

## AI (Single Player)

### Difficulty Levels
- **Easy** — slow reaction, random-ish aim, weak reload timing
- **Medium** — decent aim, occasional bank shots, better reload timing
- **Hard** — predicts puck trajectory, uses bank shots, pressures during player reload windows
- **Brutal** — near-perfect aim, stronger defensive reads, minimal wasted shots

### AI Architecture
- M1 baseline: stationary opposing turret that sweeps aim, fires periodically, and reloads when depleted
- Offline AI and multiplayer bots reassess both pucks at their reaction interval, prioritizing the one closest to their own goal. Switching targets resets the velocity estimate used for defensive aim.
- Difficulty scales: reaction delay, aim accuracy (spread cone), decision quality
- AI should feel fair, not omniscient — add intentional imperfection even at high levels

## Multiplayer

### Architecture (Decided)
- **Rollback netcode** — full rollback, no input delay in normal conditions
- **Custom deterministic physics** in `carom/scripts/sim/` — pure RefCounted GDScript, zero Godot dependencies (see ADR 0001)
- **Fixed-point arithmetic** (48.16 format) for all sim math — guarantees cross-platform determinism (ARM vs x86)
- **2D simulation on XZ plane** — current gameplay is effectively top-down; 3D rendering reads from 2D sim state
- **WebRTC** via Godot's WebRTCMultiplayerPeer for transport — handles NAT traversal (ICE/STUN/TURN)

### Sim Details
- **Tick rate**: 30 Hz. The bridge interpolates across the single physics step taken by the rollback manager per input frame.
- **Rollback buffer**: 10 frames (333ms one-way latency coverage)
- **Input format**: 4-byte bitfield per tick — 10-bit quantized aim angle + fire bit + reload bit
- **Collision shapes**: circle (projectiles), triangle and six-point star (pucks), line segments (walls), point-in-zone (goals)
- **Build order**: deterministic sim → render adapters → networking layer

### Networking
- **Signaling server**: self-hosted WebSocket service for SDP exchange (room code → peer introduction)
- **TURN server**: self-hosted coturn for the ~15% of connections where STUN hole-punching fails
- **Matchmaking (M4)**: simple 4-character room codes shared out-of-band
- **Disconnect handling**: pause sim + 10-second reconnect window → forfeit on timeout
- **Match length**: 3-minute maximum (timer in sim, agreed by both peers)

### Modes
- **M4**: 1v1 via room codes (friends only)
- **Future**: quick-match queue, ranked with ELO, 2v2, 4-player FFA, LAN discovery

## Technical Architecture

### Scene Structure
```
carom/
├── scenes/
│   ├── carom_arena.tscn      # Main 3D arena scene with goals, walls, camera
│   ├── carom_turret.tscn     # Mounted player / AI turret
│   ├── carom_puck.tscn       # Puck render adapter
│   └── carom_projectile.tscn # Ammo projectile
├── scripts/
│   ├── carom_game.gd         # Match state machine
│   ├── carom_arena.gd        # Arena setup and goal detection
│   ├── carom_turret.gd       # Aim, firing, reload behavior
│   ├── carom_puck.gd         # Shared puck outlines, neon rims and interpolation
│   └── carom_projectile.gd   # Projectile motion + impact logic
├── materials/
│   └── neon_grid.tres        # Arena visual materials (future)
└── shaders/
    ├── neon_trail.gdshader   # Projectile/puck trails
    └── impact_ripple.gdshader # Hit effects
```

### Physics Approach (Decided)

**Custom Deterministic Sim** (Option A — chosen for M4):
- Fixed-point math (48.16 format, no floating point in sim)
- The star is one spinning body. The sim tests its two overlapping triangles before resolving a contact, so the notches stay open without double impulses.
- Full control over state serialization for rollback
- GDScript RefCounted classes in `carom/scripts/sim/`
- See `docs/adr/0001-custom-deterministic-physics-for-multiplayer.md`

Offline and online matches use the same deterministic sim. **Godot Jolt** may still drive visual-only physics (debris, particles).

## Milestones

### M1: Playable Prototype (Single Player)
- [x] 3D arena with walls, goals, and anti-trap corners
- [x] Stationary mounted turrets with aim-arc control (keyboard + touch)
- [x] Shooting mechanic with finite clip and manual slow reload
- [x] Puck physics using built-in 3D physics, including speed cap and naturally resolving arena flow
- [x] Placeholder irregular puck contact setup (sphere first, star/compound follow-up)
- [x] Basic scoring (first to 5)
- [x] Single-player top-down camera
- [x] Neon visual style (basic wireframe placeholders)
- [x] Basic AI turret that aims and fires periodically

### M2: AI Opponent
- [x] Expand beyond baseline turret AI into clearer difficulty tiers
- [x] AI state machine (defend/attack/reload pressure)
- [x] Medium + Hard difficulty tuning
- [x] Game over / rematch flow

### M3: Polish & Feel
- [ ] Particle effects (trails, impacts, goal explosions)
- [ ] Screen shake and camera effects
- [ ] Sound design (shots, ricochets, goals, ambient)
- [ ] Multiple camera angles (top-down, isometric)
- [ ] First-person camera experiment

> **Note:** Stun mechanic is deferred beyond M3. It doesn't apply to the current stationary-turret design — it only becomes relevant if turrets gain mobility or the game moves to a first-person perspective.

### M4: Multiplayer Foundation
- [ ] Fixed-point math library (`carom/scripts/sim/fixed_point.gd`)
- [ ] Deterministic physics sim — bodies, collisions, impulse resolution (`carom/scripts/sim/`)
- [ ] Render adapter layer — existing scene scripts read from sim, interpolate visuals
- [ ] Single-player works through sim (Jolt replaced for gameplay bodies)
- [ ] Rollback manager — state snapshots, rewind, re-simulate
- [ ] Input serialization (4-byte bitfield) and network input buffer
- [ ] WebRTC peer connection via WebRTCMultiplayerPeer
- [ ] Signaling server (WebSocket, room codes)
- [ ] 1v1 online play with rollback working end-to-end
- [ ] Disconnect handling (pause + 10s timeout)
- [ ] 3-minute match timer (in sim)

### M5: Online Polish
- [ ] TURN server deployment for NAT-failure fallback
- [ ] Quick-match queue (matchmaking server)
- [ ] Ranked mode with skill rating
- [ ] Connection quality indicator in HUD
- [ ] Spectator mode

### M6: Expansion
- [ ] 4-player and 8-player arena layouts
- [ ] New ammo types (heavy, scatter, guided)
- [ ] Arena hazards (bumpers, gravity wells)
- [ ] Team modes (2v2)
- [ ] Cosmetic unlocks tied to achievement system
- [ ] Trick shot / physics puzzle mode (see below)

## Trick Shot Mode (Physics Puzzles)

A single-player puzzle mode that uses the core Carom mechanics in a different context:

- **Concept**: Given a fixed arena layout with bumpers/walls/obstacles, score a goal using a limited number of shots (par system like golf)
- **Trajectory preview**: Optional faint line showing first bounce to help plan
- **Star rating**: 3 stars for par, 2 for par+1, 1 for completing at all
- **Progression**: Unlock packs of increasingly complex arenas
- **Level editor**: Reuse arena editor to let players create and share trick shot puzzles
- **Leaderboard**: Fewest shots / fastest completion per puzzle
- **Training value**: Teaches ricochet angles that transfer to competitive play

## Open Questions

- **Reload pacing**: How vulnerable should a player feel while manually reloading? Too slow = downtime, too fast = spam.
- **Puck irregularity**: How weird can the contact shape get before bounces feel unfair instead of exciting?
- **Arena curvature**: Is a subtle slope enough to prevent stalls, or should curvature be more explicit in the floor shape?
- **Corner treatment**: Which anti-trap corner shape preserves readability while keeping the puck live?
- **First-person viability**: Can you track a fast puck in first-person? May need aim assist or puck highlighting.
- **Cross-platform determinism**: If custom physics sim, need to ensure fixed-point math works identically on iOS/Android/PC.
- **Arena size**: Too big = boring downtime. Too small = chaotic. Needs to scale with player count.

## Integration with Sweet Vinegar Games

- Accessible from the main game selection menu alongside Sudoku, Shikaku, Blockudoku
- Shares: settings system, haptic manager, theme system (neon theme is natural fit), achievement system, analytics
- Does NOT share: 2D game infrastructure, board/grid systems
- New autoloads as needed: CaromMatchManager, CaromNetcode
