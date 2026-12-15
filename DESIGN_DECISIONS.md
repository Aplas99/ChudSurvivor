# Chud Survivor — Current Design Decisions

This document captures the current gameplay, systems, visual, and architectural design decisions implemented in the **Chud Survivor** Godot 4 codebase.

---

## 1. High-Level Concept & Core Loop

- **Genre:** 3D Action-Combat Survivor Roguelite.
- **Design Pillar:** Pair responsive, frame-data-driven melee combat (3-hit combos, blocking, perfect parries, perfect dodges, sword dash) with a fast-paced Survivor wave/XP/card-drafting progression loop and uncapped power scaling.
- **Tone & Theme:** Moody 3D stone dungeons and torchlit catacombs contrasted with ironic internet/meme progression cards (*Bone Smashing*, *Mewing Streak*, *Sigma Grindset*, *Ascended Chud*, *Brainrot Overclock*, *Infinite Copium*).
- **Core Gameplay Loop:**
  1. Spawn into a 3D GridMap arena as a melee Ranger.
  2. Fight dynamically spawning, escalating waves of enemies telegraphed via glowing ground portals.
  3. Collect magnet-homing 3D XP gems burst from defeated enemies.
  4. Level up to pause the game and draft 1 of 3 rarity-weighted buff cards (Normal, Advanced, Legendary, or rule-breaking Red cards).
  5. Stack uncapped stats and build-warping effects to survive escalating waves; dying triggers a death animation and reloads the current level after `2.2s`.

---

## 2. Engine, Architecture & Conventions

- **Engine Configuration (`project.godot`):**
  - Godot `4.8`, **Forward Plus** renderer (`d3d12` on Windows), **Jolt Physics** 3D engine, multi-bounce occlusion enabled.
  - Display stretch mode: `canvas_items` with `expand` aspect.
  - Current entry scene: `res://world/levels/sample_dungeon.tscn`.
  - Global Autoload: `HitFeedback` (`res://autoloads/hit_feedback.gd`).
- **Project Layout (`FOLDER_STRUCTURE.md`):** Feature-First Hybrid layout—entity scenes and scripts live together under `entities/`, reusable systems/components under `core/`, custom `Resource` schemas in `core/resources/`, and authored `.tres` instances in `data/`.
- **Component Composition:** Actors are assembled from decoupled components rather than deep inheritance:
  - `HealthComponent`, `ManaComponent`, `HitboxComponent`, `HurtboxComponent`, `HitFlashComponent`, `TimeScaleComponent`, `ExperienceComponent`, `CardLoadoutComponent`, `DefenseController`, `CharacterOutfit`.
- **3D Physics Layer Allocation:**
  | Layer | Name | Purpose |
  | :---: | :--- | :--- |
  | 1 | `World` | Level geometry / GridMap |
  | 2 | `Player` | Player body & player hurtbox |
  | 3 | `Enemy` | Enemy bodies & enemy hurtboxes |
  | 4 | `PlayerHitbox` | Player attack hitboxes (scans layer 3) |
  | 5 | `EnemyHitbox` | Enemy attack hitboxes (scans layer 2) |
  - During **Dodge** and **Sword Dash**, the player temporarily strips bit 3 (`Enemy`) from `collision_mask` so they pass cleanly through enemy bodies without snagging.

---

## 3. Camera & Controls

### Camera (`IsoCameraRig`)
- **Perspective:** Megabonk-style close third-person follow camera (`PROJECTION_PERSPECTIVE`, `fov = 68°`, default distance `5.4`, zoom range `3.2–12.0`, follow height `1.25m`, smooth exponential tracking).
- **Mouse Look:** Free mouse look with `MOUSE_MODE_CAPTURED` during active gameplay (re-captures on click; automatically releases to visible cursor on Pause or Card Draft). Pitch is clamped between `-65°` and `-12°`.
- **Fallback / Extra Orbit:** Middle-mouse drag orbit, `Q`/`E` yaw orbit, and scroll-wheel zoom.
- **Movement Orientation:** `WASD` / Arrow movement is projected onto the camera's flattened XZ basis (camera-relative locomotion).
- **Screen Shake:** Trauma-based 2D `FastNoiseLite` camera offset (`strength = trauma²`), ticked using real wall-clock microseconds so shake feels crisp even during hit-stop or slow motion.
- **Dual Mode Support:** `ProceduralArena` also supports toggling between Orthographic overview and Perspective view (`V`).

### Control Scheme
| Input | Action |
| :--- | :--- |
| `W / A / S / D` or Arrow Keys | Camera-relative movement |
| Mouse Movement (captured) / `Q` & `E` / MMB Drag | Camera look / orbit |
| Mouse Wheel | Camera zoom |
| `LMB` / `Space` / `J` | Melee 3-hit combo (supports input buffering) |
| Hold `RMB` / `K` | Block (tap right before impact to **Perfect Parry**) |
| `Shift` | Dodge roll/dash with i-frames (evade early for **Perfect Dodge**) |
| `F` | Sword Dash (costs `10 MP`, `0.8s` cooldown) |
| Hold `Tab` | Live Combat Stats & Collected Cards overlay (works during combat & card draft) |
| `C` | Swap character live (Female / Male Ranger) preserving run state |
| `H` | Toggle Ranger hood on/off (swaps with hair mesh) |
| `1 / 2 / 3` (during Level Up) | Quick-pick offered card |
| `Esc` | Pause Menu (suppressed while Card Draft is open) |

---

## 4. Player Character & Modular Rigging

- **Playable Variants:** Female Ranger (`entities/player/player.tscn`, default) and Male Ranger (`entities/player/player_male.tscn`). Both share identical combat stats and scripts and can be swapped mid-run (`C` or Pause Menu) while seamlessly transferring transform, facing, HP, MP, XP/level, and collected card loadout.
- **Modular Outfit Architecture (`CharacterOutfit`):**
  - Uses Universal Base Character + Modular Fantasy Ranger outfit assets (`GeneralSkeleton` retargeting).
  - At startup, outfit meshes are reparented onto the base body's `Skeleton3D` and the base body mesh is dynamically trimmed down to triangles weighted to `Head` and `Neck` to prevent clothing clipping.
  - Hood visibility (`H`) automatically hides/shows the attached hair mesh (`RigidBoneAttachment`).
  - Weapon (`jian.glb`) attaches via `BoneAttachment3D` (`RightHandSocket`) + `HandGrip`.
- **Player State Machine (`Player3D`):**
  - States: `LOCOMOTION`, `ATTACK`, `SWORD_DASH`, `DODGE`, `BLOCK`, `HURT`, `DEATH`.
  - Base stats: `100 HP`, `0 Armor`, `50 MP` (`+2.0 MP/s` passive regen), `5.5 m/s` move speed, `1.0s` hurt invulnerability grace period, `0.35s` hurt stun.

---

## 5. Combat System & Action Feel

### Frame-Data Driven Attacks (`AttackData` @ 60 FPS)
- Every attack is authored as a `Resource` specifying `startup_frames`, `active_frames`, `recovery_frames`, `chain_frame` (earliest frame to chain combo or movement-cancel), `cancel_frame` (earliest frame to cancel into Block, Dodge, or Sword Dash), `movement_force` (forward lunge held through startup + active), hitbox size/offset, knockback, hit-stop, screen shake, slash ribbon (`SlashData`), and custom VFX (`AttackVfxData`).
- **Input Buffering:** 10-frame attack buffer (`attack_buffer_frames = 10`) plus per-attack combo queueing window.
- **Animation Fitting:** Attacks use `AnimationFit.CONTACT` so animation playback automatically scales to align the clip's contact timestamp with `startup_frames`, and further scales with the player's `attack_speed_multiplier`.

### Moveset (`data/items/sword.tres` & `sword_dash.tres`)
Base weapon damage is `18.0`, combo resets after `0.65s` idle:

| Move | Damage Mult | Startup / Active / Recovery (f) | Cancel (f) | Lunge (m/s) | Special / VFX |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Combo 1** (`Sword_Regular_A`) | `1.00x` | `7 / 7 / 18` | `13` | `1.6` | Diagonal 3D slash ribbon |
| **Combo 2** (`Sword_Regular_B`) | `1.15x` | `8 / 8 / 18` | `17` | `2.0` | Reverse slash, wider hitbox, stronger shake |
| **Combo 3 Finisher** (`Sword_Regular_C`) | `1.55x` | `25 / 9 / 30` | `48` | `2.2` | **Electric Finisher**: blade/body charge windup -> forked sky-to-ground lightning strike, shockwave ring, scorch decal, electric impact star + visual chain-lightning arcs (up to 2 nearby enemies within `4.5m`) |
| **Sword Dash** (`F`, `10 MP`, `0.8s` CD) | `0.90x` | `8 / 12 / 21` | — | `10.5` | Passes through enemies, grants frontal **Dash Guard** during active frames, can chain directly into combo |

### Defensive Mechanics (`DefenseController`)
- **Block (Hold `RMB` / `K`):**
  - Protects a generous ~195° front arc (`dot(facing, to_attacker) >= -0.15`).
  - Allows slow movement (`25%` move speed) while holding guard pose.
  - Normal block negates damage and applies `4.2 m/s` pushback, blue spark, `0.03s` hit-stop, and `0.15` camera trauma.
- **Perfect Parry:**
  - Blocking a hit within `0.18s` of raising guard triggers a **Parry** (`0.35s` rearm lockout after dropping guard to prevent spam).
  - **Rewards:** Zero pushback, staggers the attacker (`1.2s` on Zombies), restores `+12 MP`, triggers `0.25s` global slow-motion (`0.4x` time scale), gold hit-flash, `"PARRY"` 3D pulse indicator, `0.08s` hit-stop, and `0.45` camera trauma.
- **Dodge & Perfect Dodge (`Shift`):**
  - Burst at `11.0 m/s` for `0.28s` (`0.24s` i-frames, `0.45s` cooldown), passing through enemies.
  - Evading an attack during the first `0.18s` triggers **Perfect Dodge**: restores `+8 MP`, triggers `0.35s` global slow-motion (`0.3x` time scale), cyan hit-flash, and `"PERFECT"` 3D pulse indicator.

### Stat Formulas & Uncapped Scaling
- **No Upper Stat Caps:** `CardLoadoutComponent` intentionally enforces only lower safety floors (e.g., multipliers `>= 0.1`, crit/lifesteal `>= 0`), allowing runaway roguelite builds.
- **Melee Damage & Over-Crits:**
  - Base hit: `(weapon_base + melee_damage_flat) * attack_mult * melee_damage_multiplier`.
  - Base crit damage is `150%` (`1.5x`).
  - **Multi-Tier Over-Crits:** Crit chance above `100%` guarantees crits and rolls for extra tiers (`crit_tiers = floor(crit_chance) + (randf() < frac ? 1 : 0)`), multiplying damage by `1 + (crit_damage_mult - 1) * crit_tiers`.
- **Two-Layer Damage Mitigation (`HealthComponent`):**
  - **Armor (Hyperbolic Curve):** `K / (K + Armor)` with `K = 100` (every `+1 Armor` grants `+1% Effective HP`; negative armor scales damage up toward `2x`).
  - **Multiplicative % DR:** Stacks multiplicatively across cards via `prod(1.0 - dr_i)`, then multiplies with the Armor multiplier so DR approaches but avoids trivial 100% immunity from additive stacking.
- **Lifesteal:** Heals the player for `damage_dealt * lifesteal_percent` on each landed hit.

### Combat Juice (`HitFeedbackService`)
- **Per-Actor Hit-Stop:** Uses per-entity `TimeScaleComponent` (`0.05x` scale) so only the attacker and struck target freeze briefly, keeping particles, camera shake, and other actors fluid.
- **Visual Impact Suite:** Shader-based `HitFlashComponent`, procedural 3D `SlashEffect` ribbons, directional `HitSpark3D`, `PulseIndicator3D` rings/labels, and billboard `DamageNumber3D` (enlarged & gold for crits / heavy impacts `>= 1.3`).

---

## 6. Progression, XP & Card Draft System

### XP Drops & Level Curve
- **3D XP Pickups (`XpPickup3D`):** Defeated enemies burst 1–4 stylized cel-shaded crystals (count scales with XP reward; default `GOLD_GEM`, with `CYAN_GEM`, `EMERALD_ORB`, and `GOLD_COIN` styles built in).
  - Lifecycle: **Drop Hop** (gravity + floor bounce) -> **Idle Hover** (bob, spin, facet glint, 2 orbiting star motes, contact shadow) -> **Magnet Trigger** (`5.0m` radius after brief idle delay) -> **Anticipation Lift** (`0.10s` squash/stretch) -> **Bezier Flight** (`0.34s` accelerated quadratic Bezier arc with glowing ribbon trail) -> **Pop Absorption** (grants XP, micro camera trauma, shockwave ring, radial homing star sparks that boomerang into the player).
- **Leveling Curve (`ExperienceComponent`):** Starts at Level 1 (`100 XP`), scales geometrically at `1.35x` per level (`round(100 * 1.35^(level - 1))`). Multi-level XP overflow queues sequential card drafts.

### Rarity Tiers & Weighted Drafting (`CardPool` & `CardDraftOverlay`)
- On level-up, the game pauses (`SceneTree.paused = true`), unlocks the mouse cursor, and presents **3 distinct eligible cards** (1 pick per level, clickable or hotkeys `1 / 2 / 3`, with `max_stacks` support—currently `0` / unlimited on authored cards).
- Cards are auto-loaded from both explicit registry paths and directory scanning of `res://data/cards/<tier>/`.

| Rarity Tier | Roll Weight | Visual Accent Gradient | Role |
| :--- | :---: | :--- | :--- |
| **Normal** | `58%` | Grey → Blue | Reliable core stat upgrades |
| **Advanced** | `26%` | Purple → Black | Stronger multi-stat synergies |
| **Legendary** | `12%` | Purple → Gold | High-impact build definers |
| **Red (Game-Breaking)** | `4%` | Crimson → Dark Blood | Rule-bending mechanics isolated in `RedCardEffects` |

### Current Authored Card Roster (14 Cards)

| Tier | Card Title | Effects |
| :--- | :--- | :--- |
| **Normal** | **Bone Smashing** | `+15%` Melee Damage, `+15` Armor |
| **Normal** | **Hydrated King** | `+15` Max MP, `+1.5 MP/s` Regen, `+15%` XP Gain |
| **Normal** | **Locked In** | `+12%` Attack Speed, `+10%` Crit Chance |
| **Normal** | **Mewing Streak** | `+20` Armor, `+15` Max HP |
| **Normal** | **Touch Grass** | `+25` Max HP, `+10%` Move Speed |
| **Advanced** | **Built Different** | `+35` Armor, `10%` Less Damage Taken (Mult DR), `+35` Max HP |
| **Advanced** | **L + Ratio** | `+20%` Crit Chance, `+35%` Crit Damage, `+25%` Knockback |
| **Advanced** | **Raw Milk Bulk** | `+30%` Melee Damage, `+8%` Lifesteal, `+20` Max HP |
| **Advanced** | **Sigma Grindset** | `+25%` Melee Damage, `+10%` Move Speed, `+25%` XP Gain |
| **Legendary** | **Ascended Chud** | `+12%` Lifesteal, `+50` Armor, `20%` Less Damage Taken, `+60` Max HP |
| **Legendary** | **Main Character Syndrome** | `+35%` Melee Damage, `+35%` Crit Chance, `+75%` Crit Damage, `+30` Max MP |
| **Legendary** | **Mogging Aura** | `+45%` Melee Damage, `+20%` Attack Speed, `+45` Armor, `+15%` Move Speed |
| **Red** | **Brainrot Overclock** | **Game-Breaker:** Halves Max HP (`×0.5^stacks`) & forces Armor to `0`; `+200%` Melee Damage & `+100%` Attack Speed per stack |
| **Red** | **Infinite Copium** | `+25%` Lifesteal; **Game-Breaker:** `0s` Dodge & Sword Dash cooldown, Sword Dash costs `0 MP` |

### Red Card Extension Architecture (`RedCardEffects`)
- Designed as a dedicated central registry with 6 lifecycle hooks wired into combat:
  - `modify_final_stats` *(active: Brainrot Overclock, Infinite Copium)*
  - `on_attack_hit`, `on_player_hurt`, `on_parry`, `on_perfect_dodge`, `on_enemy_killed` *(wired in `Player3D` / `Zombie3D` / `CardLoadoutComponent`, ready for future Red cards)*.

---

## 7. Enemies & Dynamic Wave Spawner

### Base Enemy (`Zombie3D`)
- **Stats:** `50` base HP, `1.5 m/s` walk / `2.2 m/s` chase, `1.65m` scratch reach, `12` base damage, `1.0s` attack cooldown, `0.35s` hit stagger, `1.2s` parry stagger, `35 XP` drop burst.
- **Behavior:** Wanders/patrols around spawn when idle, chases player within aggro range (boosted to `>= 16m` by `EnemySpawner`), performs telegraphed scratch attack, shrinks and frees after `0.6s` corpse linger + `0.4s` fade.

### Dynamic Wave Spawner (`EnemySpawner`)
- **Spatial Awareness:** Automatically scans the level's `GridMap` for open walkable floor/bridge tiles (excluding water/lava/liquid and ceiling-blocked cells). Supports `DYNAMIC_AROUND_PLAYER` (default), `MARKERS_ONLY`, and `HYBRID` modes.
- **Fair Spawn Ring:** Places spawns `5.5m–15.0m` from the player with `>= 1.8m` spacing from other enemies.
- **Telegraph:** Spawns a color-coded `SpawnPortal3D` (rotating rings, energy pillar, particles) for `0.85s` before the enemy rises out of the floor with a back-eased scale tween facing the player.
- **Wave Escalation:**
  - Initial burst of `3` enemies after `0.8s`.
  - Waves advance every `25s`.
  - Active enemy cap: `min(8 + 2 * (wave - 1), 18)`.
  - Spawn interval: `max(3.4 - 0.35 * (wave - 1), 1.25)s`.
  - Batch size: `1` (Wave 1), `2` (Wave 2–3), `3` (Wave 4+).
  - Enemy Max HP scales by `+15%` per wave (`1.0 + (wave - 1) * 0.15`).
- **Enemy Variants:**
  | Variant | Availability | Scale | HP Mult | Speed Mult | Damage Mult | Visual / Portal Tint |
  | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
  | **Shambler** | Wave 1+ | `1.00x` | `1.00x` | `1.00x` | `1.00x` | Green |
  | **Runner** | Wave 1+ | `0.90x` | `0.75x` | `1.35x` | `0.90x` | Cyan / Teal |
  | **Brute** | Wave 2+ (`22%` chance) | `1.24x` | `1.65x` | `0.85x` | `1.35x` | Red / Crimson |

---

## 8. Levels, Environments & Procedural Generation

- **GridMap Scale:** Standardized on `2.0 × 1.0 × 2.0` cell size with `cell_center_y = false`.
- **Hand-Authored Playable Levels (via `LevelSpawner`):**
  - `world/levels/sample_dungeon.tscn` *(current main scene)*: Darkstone dungeon with elevated altar terrace and flickering `BrazierLight` props.
  - `world/levels/torchlit_catacomb.tscn`: Brick catacomb with wall torches, flooded channels, and plank bridges (generated/authored via the `godot-image-to-tilemap` pipeline & `torchlit_catacomb_spec.json`).
- **Procedural Level Pipeline (`ProceduralArena` + `LevelGenConfig`):**
  - **Mode 1 — `DUNGEON_ROOMS` (`DungeonRoomGenerator`):** Rejection-sampled rooms connected by a Minimum Spanning Tree plus `35%` extra loop edges specifically to ensure Survivor kiting loops; NW-biased elevation tiers relaxed to `|dh| <= 1` with automatic 2-wide staircases; tall North/West perimeter walls and low South/East walls so the camera sightline stays unobstructed.
  - **Mode 2 — `TERRACED_RUINS` (`TerracedRuinsGenerator`):** Multi-octave simplex noise blended with a NW amphitheater elevation gradient, plateau smoothing, flood-fill verified 2-wide staircases between tiers, sunken water ponds, ruined walls, and summit altar.
  - **Authored Presets (`data/levels/`):** `gen_dungeon_rooms.tres` (Stone Dungeon), `gen_catacomb_rooms.tres` (Torchlit Catacomb), `gen_terraced_ruins.tres` (Terraced Ruins).

---

## 9. UI & HUD Design

All UI overlays are constructed programmatically as self-contained `CanvasLayer`s with explicit z-ordering:

- **`PlayerHud` (Default Layer):**
  - Top-left: Custom-drawn HP, MP (highlights brighter while regenerating), and XP/Level bars plus an inline keybind hint strip.
  - Top-right: Live `WAVE | ALIVE | SLAIN` counter.
- **`CardDraftOverlay` (Layer 50, `PROCESS_MODE_ALWAYS`):**
  - Full-screen dimmed backdrop, staggered pop-in animation, hover scale feedback, rarity gradient banners/washes, auto-formatted stat bullets, owned stack badges (`xN`), meme flavor quotes, and `[1]/[2]/[3]` hints.
- **`StatsOverlay` (Layer 60, `PROCESS_MODE_ALWAYS`):**
  - Hold `Tab` to inspect live uncapped stats across three columns (**Offense**, **Defense** including Armor DR, Multiplicative DR, Total DR, and Effective HP, and **Utility**) plus color-coded collected card pills. Positioned above `CardDraftOverlay` so players can check their build mid-draft.
- **`PauseMenu` (Layer 100, `PROCESS_MODE_ALWAYS`):**
  - Toggled via `Esc` (blocked while Card Draft is open). Preserves and restores both `Engine.time_scale` and `Input.mouse_mode`. Actions: *Resume*, *Swap Character*, *Restart Level*, *Quit Game*.

---

## 10. Current Scope Boundaries & Scaffolded Expansion Points

The following areas are intentionally scaffolded or still in prototype state as of the current build:
- **Audio & Typography:** `assets/audio/{ambience,music,sfx,ui}/`, `assets/fonts/`, and `assets/themes/` are empty `.gitkeep` folders (UI currently uses Godot's fallback font; no SFX/music yet).
- **Game Flow & Menus:** `main/` is empty; the project currently boots directly into `sample_dungeon.tscn` with `config/name="New Game Project"`, and player death auto-reloads the scene rather than showing a Game Over / run-summary screen.
- **Content Breadth:** One playable weapon (`sword.tres`) and one enemy rig/AI (`Zombie3D` scaled into 3 variants). Folders for `entities/projectiles/`, `entities/interactables/`, `entities/npcs/`, and `data/characters/` are scaffolded for future expansion.
- **Procedural Arena Integration:** `ProceduralArena` (`world/levels/procedural_arena.tscn`) currently functions as an interactive generator/preview sandbox (`G`/`Space`/`1`/`2`/`3`/`V`) and has not yet been wired to `LevelSpawner` for live wave combat.
- **Automated Verification Scripts:** Headless/scripted test scenes exist under `test/` (`test_card_system.gd`, `test_electric_finisher.gd`, `test_xp_pickup.gd`) verifying card math, electric finisher VFX, and XP pickup collection.
