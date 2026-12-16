# Chud Survivor — Unified Game Design Document

**Version 0.6 | Godot 4.8 | Verified Implementation Baseline + Integrated Roadmap**

This document is the single source of truth for **Chud Survivor**, merging the verified implementation baseline ([DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)) with the hybrid-combat, per-ability dual elemental infusions, 1-Aura + 1-Projectile auxiliary weapons, Megabonk-style 3D world powerups & relics, RNG architecture, and replayability roadmap.

- **Sections 1–10 `[Baseline]`:** Verified directly against the current repository code and `.tres` resources. The baseline takes precedence where proposals have not yet been implemented.
- **Sections 11–24 `[Proposed]`:** Integrated design direction, mechanics, RNG systems, Godot architecture, roadmap, and open decisions.

**North Star:** A mechanically expressive 3D melee action game that escalates into a ridiculous Survivor power fantasy. Player-controlled attacks, parries, and Bullet Time dodges remain deeply meaningful; automatic effects amplify, prepare, or exploit combat opportunities. Moody stone dungeons contrast with absurd internet/meme progression cards.

---

## 1. High-Level Concept & Core Loop [Baseline]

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

## 2. Engine, Architecture & Conventions [Baseline]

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

## 3. Camera & Controls [Baseline]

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
| `Shift` | Dodge dash with i-frames (evade early for **Perfect Dodge**) |
| `F` | Sword Dash (costs `10 MP`, `0.8s` cooldown) |
| Hold `Tab` | Live Combat Stats & Collected Cards overlay (works during combat & card draft) |
| `C` | Swap character live (Female / Male Ranger) preserving run state |
| `H` | Toggle Ranger hood on/off (swaps with hair mesh) |
| `1 / 2 / 3` (during Level Up) | Quick-pick offered card |
| `Esc` | Pause Menu (suppressed while Card Draft is open) |

---

## 4. Player Character & Modular Rigging [Baseline]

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

## 5. Combat System & Action Feel [Baseline]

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
- **Dodge & Perfect Dodge (`Shift` — current baseline before v0.5 updates):**
  - Burst at `11.0 m/s` for `0.28s` (`0.24s` i-frames, `0.45s` cooldown), passing through enemies.
  - Evading an attack during the first `0.18s` triggers **Perfect Dodge**: restores `+8 MP`, triggers `0.35s` global slow-motion (`0.3x` time scale), cyan hit-flash, and `"PERFECT"` 3D pulse indicator. *(See Section 12 for approved v0.5 upgrade to always-available `Shift` dodge + true Bullet Time + card triggers + extendable window.)*

### Stat Formulas & Uncapped Scaling
- **No Upper Stat Caps:** `CardLoadoutComponent` intentionally enforces only lower safety floors (e.g., multipliers `>= 0.1`, crit/lifesteal `>= 0`), allowing runaway roguelite builds.
- **Melee Damage & Over-Crits:**
  - Base hit: `(weapon_base + melee_damage_flat) * attack_mult * melee_damage_multiplier`.
  - Base crit damage is `150%` (`1.5x`).
  - **Multi-Tier Over-Crits:** Crit chance above `100%` guarantees crits and rolls for extra tiers (`crit_tiers = floor(crit_chance) + (randf() < frac ? 1 : 0)`), multiplying damage by `1 + (crit_damage_mult - 1) * crit_tiers`.
- **Two-Layer Damage Mitigation (`HealthComponent`):**
  - **Armor (Hyperbolic Curve):** When `armor >= 0`, multiplier is `K / (K + armor)` with `K = 100` (every `+1 Armor` grants `+1% Effective HP`). Verified negative armor formula: `2.0 - (K / (K - armor))` (scales smoothly toward `2.0x` damage taken as armor goes to `-∞`).
  - **Multiplicative % DR:** Stacks multiplicatively across cards via `prod(1.0 - dr_i)`, then multiplies with the Armor multiplier so DR approaches but avoids trivial 100% immunity from additive stacking.
- **Lifesteal:** Heals the player for `damage_dealt * lifesteal_percent` on each landed hit.

### Combat Juice (`HitFeedbackService`)
- **Per-Actor Hit-Stop:** Uses per-entity `TimeScaleComponent` (`0.05x` scale) so only the attacker and struck target freeze briefly, keeping particles, camera shake, and other actors fluid.
- **Visual Impact Suite:** Shader-based `HitFlashComponent`, procedural 3D `SlashEffect` ribbons, directional `HitSpark3D`, `PulseIndicator3D` rings/labels, and billboard `DamageNumber3D` (enlarged & gold for crits / heavy impacts `>= 1.3`).

---

## 6. Progression, XP & Card Draft System [Baseline]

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
| **Red** | **Infinite Copium** | `+25%` Lifesteal; **Game-Breaker:** `0s` Dodge & Sword Dash cooldown, Sword Dash costs `0 MP` *(dodge perk to be upgraded once `0s` dodge CD becomes baseline; see Section 12 & 14)* |

### Red Card Extension Architecture (`RedCardEffects`)
- Dedicated central registry with 6 lifecycle hooks wired into combat:
  - `modify_final_stats` *(active: Brainrot Overclock, Infinite Copium)*
  - `on_attack_hit`, `on_player_hurt`, `on_parry`, `on_perfect_dodge`, `on_enemy_killed` *(wired in `Player3D` / `Zombie3D` / `CardLoadoutComponent`)*.

---

## 7. Enemies & Dynamic Wave Spawner [Baseline]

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
  - Enemy Max HP scales by `+15%` per wave (`1.0 + (wave - 1) * 0.15`). Note: `xp_reward` is currently not scaled per variant or wave.
- **Enemy Variants:**
  | Variant | Availability | Scale | HP Mult | Speed Mult | Damage Mult | Visual / Portal Tint |
  | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
  | **Shambler** | Wave 1+ | `1.00x` | `1.00x` | `1.00x` | `1.00x` | Green |
  | **Runner** | Wave 1+ | `0.90x` | `0.75x` | `1.35x` | `0.90x` | Cyan / Teal |
  | **Brute** | Wave 2+ (`22%` chance) | `1.24x` | `1.65x` | `0.85x` | `1.35x` | Red / Crimson |

---

## 8. Levels, Environments & Procedural Generation [Baseline]

- **GridMap Scale:** Standardized on `2.0 × 1.0 × 2.0` cell size with `cell_center_y = false`.
- **Hand-Authored Playable Levels (via `LevelSpawner`):**
  - `world/levels/sample_dungeon.tscn` *(current main scene)*: Darkstone dungeon with elevated altar terrace and flickering `BrazierLight` props.
  - `world/levels/torchlit_catacomb.tscn`: Brick catacomb with wall torches, flooded channels, and plank bridges (generated/authored via the `godot-image-to-tilemap` pipeline & `torchlit_catacomb_spec.json`).
- **Procedural Level Pipeline (`ProceduralArena` + `LevelGenConfig`):**
  - **Mode 1 — `DUNGEON_ROOMS` (`DungeonRoomGenerator`):** Rejection-sampled rooms connected by a Minimum Spanning Tree plus `35%` extra loop edges specifically to ensure Survivor kiting loops; NW-biased elevation tiers relaxed to `|dh| <= 1` with automatic 2-wide staircases; tall North/West perimeter walls and low South/East walls so the camera sightline stays unobstructed.
  - **Mode 2 — `TERRACED_RUINS` (`TerracedRuinsGenerator`):** Multi-octave simplex noise blended with a NW amphitheater elevation gradient, plateau smoothing, flood-fill verified 2-wide staircases between tiers, sunken water ponds, ruined walls, and summit altar.
  - **Authored Presets (`data/levels/`):** `gen_dungeon_rooms.tres` (Stone Dungeon), `gen_catacomb_rooms.tres` (Torchlit Catacomb), `gen_terraced_ruins.tres` (Terraced Ruins).

---

## 9. UI & HUD Design [Baseline]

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

## 10. Current Scope Boundaries & Scaffolded Expansion Points [Baseline]

- **Audio & Typography:** `assets/audio/{ambience,music,sfx,ui}/`, `assets/fonts/`, and `assets/themes/` are empty `.gitkeep` folders (UI currently uses Godot's fallback font; no SFX/music yet).
- **Game Flow & Menus:** `main/` is empty; the project currently boots directly into `sample_dungeon.tscn` with `config/name="New Game Project"`, and player death auto-reloads the scene rather than showing a Game Over / run-summary screen.
- **Content Breadth:** One playable weapon (`sword.tres`) and one enemy rig/AI (`Zombie3D` scaled into 3 variants). Folders for `entities/projectiles/`, `entities/interactables/`, `entities/npcs/`, and `data/characters/` are scaffolded for future expansion.
- **Procedural Arena Integration:** `ProceduralArena` (`world/levels/procedural_arena.tscn`) currently functions as an interactive generator/preview sandbox (`G`/`Space`/`1`/`2`/`3`/`V`) and has not yet been wired to `LevelSpawner` for live wave combat.
- **Automated Verification Scripts:** Headless/scripted test scenes exist under `test/` (`test_card_system.gd`, `test_electric_finisher.gd`, `test_xp_pickup.gd`) verifying card math, electric finisher VFX, and XP pickup collection.

---

## 11. Product Vision & Design Pillars [Proposed]

- **Action first:** The sword combo, commitment windows, cancels, perfect parry, always-ready dodge + Bullet Time, and Sword Dash are the foundation—not temporary substitutes for auto-attacks.
- **Survivor escalation:** Early encounters reward execution; later encounters reward execution plus increasingly absurd builds. Uncapped player stat scaling (including projectiles, lightning bounces, DoT spread, and dodge windows) and Red cards are intentional differentiators.
- **Low barrier, high ceiling:** Ordinary attacks, blocking, and always-available dodging are sufficient to start. Timing, positioning, targeting, mana management, Bullet Time counter-combos, reaction ordering, and drafting reward mastery.
- **Interconnected damage:** Active attacks, passive effects, statuses, critical tiers, and defensive events (parries, perfect dodges) feed each other.
- **Distinctive tone:** Keep moody stone dungeons, readable cel-shaded effects, and meme card names. Use humor in rewards rather than undermining enemy attack readability.
- **Agency under randomness:** Preserve 3-card drafts and rarity weights while using structured RNG (Marble Bags, Flat-Increment Pity, Split Seeds) so runs feel exciting, varied, and fair rather than frustrating.
- **Performance and readability:** Increase enemy density only when combat telegraphs, frame pacing, and close-camera visibility remain acceptable.

### Reference-Game Design Lessons

| Reference | Lesson | Chud Survivor Application |
| :--- | :--- | :--- |
| **Megabonk** | Movement, exploration, escalating 3D chaos | Keep close perspective camera, navigable loops, and optional objectives |
| **Vampire Survivors** | Frequent growth, evolution, discovery | Card drafts, dramatic upgrades, and evolutions |
| **The Spell Brigade** | Infusions, elemental combinations, spell modification | Same-element mastery, mixed infusions, and cross-ability reactions |
| **Brotato** | Tradeoffs and specialized builds | Weighted drafts, limited passive capacity, meaningful drawbacks |
| **20 Minutes Till Dawn** | Manual combat plus automatic effects | Sword attacks remain deliberate while passives amplify them |
| **Risk of Rain 2** | Stacking and proc chains | Over-crits, projectile/bounce scaling, on-hit/on-kill/on-dodge effects |
| **Death Must Die** | Layered build identities | Status, equipment, and class synergies |
| **Hades / Bayonetta** | Responsive combat, timing, Witch Time | Frame data, input buffer, hit-stop, always-ready dodge, Bullet Time |
| **Deep Rock Galactic: Survivor** | Terrain and secondary objectives | GridMap loops, shrines, and risky detours |
| **Halls of Torment** | Mastery and unlock goals | Discovery journal and challenge unlocks |
| **Warhammer Survivors** | Distinct combat and enemy fantasies | Readable enemy archetypes and class identities |
| **Balatro** | Rule-bending interactions | Red cards that redefine the rules rather than merely inflate numbers |

---

## 12. Hybrid Combat, Always-On Dodge & Bullet Time [Proposed]

The existing controls and state machine in Sections 3–5 remain authoritative. Do not replace `RMB` block with a secondary attack, `Shift` dodge with `Space`, or `Q`/`E` camera orbit with an ultimate. The baseline Ranger already has two manual offensive actions: `LMB` combo and `F` Sword Dash.

### Approved Mobility & Defense Upgrades (v0.5)
1. **Always-Available `Shift` Dodge (`dodge_cooldown = 0.0`):**
   - `Shift` dodge is always available as soon as the previous dodge finishes (`0.28s` duration), giving the player snappy, unrestricted evasive flow.
   - Playtest tuning: tune base `dodge_invulnerability` (e.g., `0.20s` vs. `0.24s`) and an optional short `perfect_dodge_rearm` lockout (analogous to `perfect_block_rearm = 0.35s`) so dodging stays fluid while Perfect Dodge rewards deliberate timing over mashing.
   - **Impact on `Infinite Copium` (Red Card):** Because `0s` dodge cooldown moves to baseline, `Infinite Copium` keeps `+25%` Lifesteal, `0s` Sword Dash cooldown, and `0 MP` Sword Dash, and upgrades its dodge perk to a true rule-breaker (e.g., **Dodge cancels any attack frame with full-duration i-frames**).
2. **Perfect Dodge → True Bullet Time:**
   - Upgrade Perfect Dodge from brief uniform global slow-mo (`0.35s` at `0.3x` for everyone) to **true Bayonetta/Witch-Time Bullet Time** leveraging per-actor `TimeScaleComponent`:
     - Enemies, enemy projectiles, and spawner timers slow heavily (e.g., `0.25x` time scale) for a meaningful counterattack window (e.g., `1.0s–1.4s` real time, extendable by cards).
     - The **player remains fast and responsive** (e.g., `0.85x–1.0x` real time) so they can unload a full 3-hit combo or Sword Dash through slowed enemies.
     - Add subtle visual framing (brief cyan vignette/desaturation tint + pulse indicator) and a stacking guardrail so chained dodges cannot lock the world at `0.25x` indefinitely.
3. **Extendable Perfect Dodge Window & Card-Driven Perfect Dodge Triggers:**
   - Cards can directly increase `perfect_dodge_window` (above base `0.18s`) and `bullet_time_duration`.
   - Any rarity tier—not just Red cards—can register `on_perfect_dodge` triggers via a generalized card-event dispatcher (e.g., **Thunder Step**: completing a Perfect Dodge drops `ElectricStrike3D` lightning bolts onto all nearby enemies, applying **Shock**, bouncing via `bonus_lightning_bounces`, and detonating **Plasma** on burning enemies).

### Hybrid Combat Layers

| Layer | Activation | Proposed Role |
| :--- | :--- | :--- |
| **Primary Sword Combo** | Existing manual `LMB` / `Space` / `J` | Deliberate targeting, melee damage, status detonation |
| **Sword Dash** | Existing manual `F`, `10 MP`, `0.8s` CD | Reposition, engage, spread or detonate statuses |
| **Block / Perfect Parry** | Existing `RMB` / `K` | Frontal defense, stamina-free guard, stagger, MP recovery, parry triggers |
| **Always-On Dodge / Bullet Time** | Existing `Shift` (`0s` CD) | Free evasion; Perfect Dodge triggers **Bullet Time**, MP gain, and card triggers |
| **Passive Abilities** | Interval, persistent, or event-driven | Orbitals, auras, familiars, projectiles, and utility |
| **Optional Class Ultimate** | Future manual input, unassigned | Burst or utility; not required for initial slice |

- **Auxiliary Weapon Slots (Strict 1 Aura + 1 Projectile Cap):**
  - **1 Aura Slot:** Close-range persistent field around the player (e.g., *Burn Aura*).
  - **1 Projectile Slot:** Autonomous ranged/orbital delivery (e.g., *Frost Orbit* orbiting crystals **or** *Blade Volley* homing daggers).
  - Once a category slot is filled, drafts stop offering competing weapons of that same category and focus on upgrading/infusing the equipped weapon.
- **Per-Ability 2-Slot Dual Elemental Infusions (Spell Brigade Style):**
  - Both the **Sword** and each **Auxiliary Weapon** hold up to **2 elemental infusions** (`fire`, `frost`, `lightning`, `poison`):
    - **Same + Same = Mastery:** *Wildfire* (`Fire+Fire`), *Absolute Zero* (`Frost+Frost`), *Thunderstorm* (`Lightning+Lightning`), *Pandemic* (`Poison+Poison`).
    - **Mix A + B = Compound Infusion:** *Plasma* (`Fire+Lightning`), *Thermal Shock* (`Fire+Frost`), *Brimstone* (`Fire+Poison`), *Superconductor* (`Frost+Lightning`), *Cryotoxin* (`Frost+Poison`), *Toxic Current* (`Lightning+Poison`).
  - **Dual Acquisition Paths:** Sword infusions come from Legendary Element cards (*Mr. Electric*, *Let Him Cook*, *Cold Shoulder*, *Toxic Chat*, stackable up to 2 elements); Auxiliary Weapons trigger dedicated **Milestone Infusion Drafts** at **Level 3** (Slot 1) and **Level 6** (Slot 2).
- **Megabonk-Style 3D World Powerups & Relics:**
  - **Temporary Floor Powerups (`FloorPowerup3D`):** Dropped by Brutes/Bosses & waves—*XP Vacuum* (collects all XP gems on map), *Frenzy* (`10s` attack/move speed surge), *Mana Surge* (`10s` free skills + rapid MP refill), *Aegis Shield* (`12s` damage-absorbing overshield).
  - **3D Dungeon Relic Shrines (`RelicShrine3D`):** Spawned across walkable dungeon rooms/altars; opening offers 3 persistent **Relics** (*Offensive Defense*, *Parry Capacitor*, *Momentum Boots*, *Boss Slayer Knuckles*, *Magnet Charm*, *Glass Prism*) separate from level-up cards.
- **Combo 3 Swappable Finishers & Perfect-Dodge Shortcut:** Baseline Combo 3 is a heavy Physical cleave; elemental unlocks/finisher cards swap Combo 3 into *Lightning Strike*, *Frost Nova*, *Flame Slam*, or *Venom Rend*, and *Flow State* makes a Perfect Dodge jump the player's next attack straight to Combo 3.
- **Percentage-Based Regen:** Health regen uses `% Max HP/s` (`hp_regen_percent`) and mana regen cards use `+% Base MP Regen` (`mana_regen_percent`) rather than flat MP/s so Parries & Perfect Dodges stay central to mana management.
- Activation is separate from delivery and element: passives never interrupt `ATTACK`/`BLOCK`/`DODGE` states and do not apply player-side hit-stop.
- **Primer/Detonator Examples:**
  - *Frost Orbit* chills/freezes enemies → Combo 3 finisher **Shatters** them.
  - *Burn Aura* primes crowds → *Sword Dash* spreads fire and Combo 3 / *Perfect-Dodge Lightning* detonates **Plasma**.
  - *Perfect Parry* staggers + restores MP and can trigger a shock pulse via a card.

### Ability Design Rules
- Keep frame data and `AnimationFit.CONTACT` authoritative for manually animated attacks. Add a physics-tick safeguard in `Player3D` so extreme attack speed (stacked `Brainrot Overclock`) never skips past an entire `active_frames` window in one step.
- Define each passive's targeting (`nearest`, `densest_cluster`, `random`, `self_centered`, `orbit`, `on_event`), cadence, range, hit policy, and visual feedback.
- Keep base sword damage meaningful through scaling and reaction opportunities even when passives clear trash mobs.

---

## 13. Damage, Status, Scaling & Elemental Synergies [Proposed]

Retain the verified melee, over-crit, hyperbolic Armor, multiplicative % DR, and lifesteal formulas in Section 5. Extend calculation through explicit source categories, uncapped multi-hit scaling, and eligibility rules.

### New Uncapped Build-Scaling Modifiers (v0.5)
In addition to existing offense/defense/utility fields in `CardData` & `CardLoadoutComponent`, cards can scale structural combat parameters (all displayed in Hold-`Tab` `StatsOverlay`, no upper caps):

| Stat Field | Purpose & Affected Systems |
| :--- | :--- |
| **`bonus_projectiles`** (`+int`) | Adds extra projectiles to projectile passives/abilities; can also scale orbiting crystal count or Shatter shard bursts where explicitly tagged |
| **`bonus_lightning_bounces`** (`+int`) | Increases chain-lightning hop count (`max_chain_hops`) on Combo 3 Electric Finisher (base `2`), lightning passives, Plasma chains, and Perfect-Dodge Lightning |
| **`dot_spread_radius`** (`+float`) & **`dot_spread_targets`** (`+int`) | Increases distance and target count when Burn (and later Poison/Bleed) spreads on tick, Sword Dash pass-through, or enemy death |
| **`perfect_dodge_window_bonus`** (`+float`) | Extends the Perfect Dodge trigger window above base `0.18s` |
| **`bullet_time_duration_bonus`** (`+float`) | Extends Bullet Time duration triggered by Perfect Dodge |

### Damage Taxonomy

| Dimension | Examples |
| :--- | :--- |
| **Activation** | Manual, automatic interval, conditional, persistent, event-triggered (`on_parry`, `on_perfect_dodge`, `on_kill`) |
| **Delivery** | Melee, projectile, area, beam, summon, aura, orbit |
| **Element** | Physical, Fire, Frost, Lightning *(initial 4)*; Poison, Void *(later)* |
| **Event Role** | Direct hit, damage over time, reaction, secondary proc |

### Foundation Elements

| Element | Status / Role | Same-Element Mastery |
| :--- | :--- | :--- |
| **Physical** | Direct impact; bleed/stagger where explicitly granted | **Hemorrhage:** rupture bleed with heavy hits |
| **Fire** | Burn DoT and spreading damage (scales with DoT spread stats) | **Inferno:** intensified fire spread & higher burn cap |
| **Frost** | Deterministic Chill buildup → Freeze control | **Absolute Zero:** faster freeze & amplified shatter |
| **Lightning** | Shock buildup & chain arcs (scales with Lightning Bounces) | **Thunderstorm:** threshold lightning strikes |
| **Poison** *(later)* | Stacking toxins (scales with DoT spread stats) | **Pandemic:** spread toxins on death |
| **Void** *(later)* | Curse and delayed detonation | **Oblivion:** curse detonations |

> **Electric Finisher Alignment Note:** Combo 3 (`Sword_Regular_C`) already visually calls down a sky-to-ground lightning strike with 2 chain arcs at Level 1. To avoid visual-vs-mechanical dissonance, the recommended default is to make Combo 3 **natively apply Shock + light chain lightning damage** (scaling with `bonus_lightning_bounces`), immediately giving the Ranger built-in synergy with *Burn Aura* → *Plasma* while cards/infusions amplify or override its element. (Alternative: tone down Combo 3's baseline VFX to Physical until Lightning-infused.)

### Two Distinct Synergy Layers (Spell Brigade-Inspired)
1. **Infusion:** Changes a weapon or compatible ability's element and behavior (proposed max 2 infusion slots per compatible ability; base Physical does not consume a slot). Same-element choices deepen mastery; mixed choices create compound effects.
2. **Battlefield Reaction:** A hit or event interacts with a target's existing status regardless of which ability primed it. Status application and reaction triggers are **deterministic** (never RNG-gated % chances on hit) so players can reliably plan combos.

### Mixed-Element Reaction Catalogue

| Elements | Reaction | Proposed Behavior | Scope |
| :--- | :--- | :--- | :--- |
| **Physical + Frost** | **Shatter** | Heavy physical hit fractures a frozen target, bursting AoE shards (scales with `bonus_projectiles`) | **First prototype** |
| **Fire + Lightning** | **Plasma** | Lightning hitting a burning target triggers an electrical detonation + chain (scales with `bonus_lightning_bounces`) | **First prototype** |
| **Fire + Frost** | Thermal Shock | Fire hits frozen target, releasing a temperature shockwave | Next |
| **Frost + Lightning** | Superconductor | Lightning chains reach farther and bounce more through chilled targets | Next |
| **Physical + Fire** | Searing Wounds | Physical hit amplifies & spreads existing burn | Next |
| **Physical + Lightning** | Magnetic Impact | Impact against shocked target emits a pull/shock pulse | Next |
| **Physical + Poison** | Septic Wound | Bleed accelerates poison buildup | Later |
| **Physical + Void** | Execution | Physical hit detonates curse on weakened targets | Later |
| **Fire + Poison** | Combustion | Ignite accumulated toxins | Later |
| **Fire + Void** | Soulfire | Burning cursed deaths release seeking flames | Later |
| **Frost + Poison** | Cryotoxin | Freeze preserves toxins; thaw/shatter spreads them | Later |
| **Frost + Void** | Soul Prison | Store and release part of damage on thaw | Later |
| **Lightning + Poison** | Toxic Current | Chains distribute poison | Later |
| **Lightning + Void** | Dark Current | Chains distribute curses | Later |
| **Poison + Void** | Decay | Poison accelerates curse detonation | Later |

### Initial Prototype Recipes (Illustrative, Tuning TBD)

| Recipe | Primer | Trigger | Consumption & Guardrail |
| :--- | :--- | :--- | :--- |
| **Shatter** | Frost Orbit builds deterministic Chill to `100` (Freeze) | Tagged heavy sword finisher | Consume Freeze once; emit radial shard burst per target; shards cannot recursively re-trigger Shatter |
| **Plasma** | Burn Aura applies Burn stacks | Combo 3 Electric Finisher, Lightning passive, or Perfect-Dodge Lightning | Consume configured Burn stacks; trigger AoE electrical burst + chain hops; per-target short cooldown |

### Event Resolution Contract
1. Resolve valid hit and source identity, respecting hitbox deduplication and `DefenseController`.
2. Compute base damage, existing modifiers, eligible new modifiers, and over-crit tiers (using smoothed fractional PRD; see Section 15).
3. Apply target mitigation through the authoritative `HealthComponent` path (never double-mitigate).
4. Apply HP change and eligible lifesteal.
5. Evaluate reactions against the pre-hit status snapshot, then consume/apply statuses deterministically according to recipe rules.
6. Queue secondary effects with explicit `HitContext` (`root_event_id`, `source_ability_id`, `crit_tiers`, `delivery_tags`, `element_tags`, `proc_coeff`, `trigger_depth`).
7. Process death and kill rewards exactly once, allowing on-death spread/explosion effects before freeing target state.

Default secondary events cannot recursively trigger themselves; explicit permitted chains run within a finite per-event depth/work budget. **These are computational stability guardrails, never upper caps on player stats.**

---

## 14. Card Drafting, Passives & Build Evolution [Proposed]

Integrate all new mechanics directly into `CardPool` and `CardDraftOverlay`—do not invent a competing level-up system.

| Card Family | Purpose | Example Proposed Cards (Tier Provisional) |
| :--- | :--- | :--- |
| **Stat** | Reliable core scaling | Existing *Bone Smashing*, *Locked In*, etc. |
| **Multi-Hit / Spread Scaling** | Uncapped build multipliers | *Multitasking* (+1 Projectile), *High Voltage* (+2 Lightning Bounces), *Superspreader* (+DoT Spread Radius & +1 Spread Target), *Ultra Instinct* (+0.08s Perfect Dodge Window & +0.35s Bullet Time) |
| **Passive Unlock** | Adds an autonomous ability | *Personal Space* (Normal): unlock **Frost Orbit**; *Hot Take* (Normal): unlock **Burn Aura** |
| **Passive Upgrade** | Alters an owned passive | *Aura Farming* (Advanced): larger orbit/aura radius & faster buildup |
| **Infusion** | Changes ability element directly | *Spicy Take* (Advanced): infuse Sword Combo with Fire *(explicit target on card—no slow nested sub-menu during 1/2/3 draft)* |
| **Reaction Modifier** | Amplifies a known reaction | *Crash Out* (Legendary): Shatter fires extra shards with wider radius |
| **Defense / Bullet Time Trigger** | Rewards parry & perfect dodge skill | *Thunder Step* (Advanced/Legendary): Perfect Dodge strikes all nearby enemies with lightning; *Parry Pilled* (Advanced): Perfect Parry emits a shock pulse |
| **Behavior** | Changes manual attack shape | *Main Quest Energy* (Legendary): Combo 3 sends a piercing shockwave |
| **Tradeoff** | High upside with real risk | *Glass Jaw* (Advanced): high melee damage, reduced max HP |
| **Rule Breaker (Red)** | Rewrites core rules | Existing *Brainrot Overclock* and updated *Infinite Copium* |

### Draft UX & Eligibility Rules
- Show prerequisites, affected ability, current stack count (`xN`), and next-stack effect clearly on every card.
- Avoid dead offers: cards requiring a specific passive/element only enter eligibility once owned, with safe fallback to generic stat/scaling cards so 3 distinct choices are always offered.
- **Early Hybrid Exposure:** Guarantee at least 1 Passive Unlock offer early (e.g., Level 2) so runs consistently enter the hybrid primer/detonator loop within the first minute.
- **Rerolls / Bans (Later):** Modest reroll/ban tokens may be introduced after core drafting is playtested.

### Evolutions & Fusion Forge
- **Evolution:** Transform an owned ability once prerequisites are met (e.g., *Frost Orbit* → *Absolute Zero Orbit*). Retains its original activation category.
- **Fusion (Deferred):** Optional later system combining two compatible passives into a handcrafted hybrid (e.g., *Burn Aura* + *Lightning Orbit* → *Plasma Halo*), freeing one passive slot. Never allow fusions to remove the Ranger's core sword combo, block, dodge, or Sword Dash.
- Validate 1 evolution first before considering a Fusion Forge.

### Red Card Philosophy
- Keep Red cards rare and genuinely rule-breaking—never quietly nerf them.
- **Brainrot Overclock:** Halves Max HP (`×0.5^stacks`), sets Armor to `0`, grants `+200%` Melee Damage and `+100%` Attack Speed per stack. Requires the `Player3D` active-frame step safeguard so ultra-high attack speeds never skip hitboxes.
- **Infinite Copium (Updated for Always-On Dodge):** `+25%` Lifesteal, `0s` Sword Dash cooldown, `0 MP` Sword Dash, and **Dodge cancels any attack frame with full-duration i-frames** (subject to Bullet Time re-trigger guardrail).
- Future Red candidates: redirecting parry rewards into massive shockwaves, converting overhealing into AoE blasts, or letting reactions chain-trigger other reactions within a bounded budget.

### Example Build Identities

| Build | Active Contribution | Passive / Card Contribution | Weakness to Preserve |
| :--- | :--- | :--- | :--- |
| **Shatter Ranger** | Heavy Combo 3 finisher, dodge positioning | Frost Orbit, `+Projectiles`, Shatter modifiers | Slow finisher windup & control-resistant bosses |
| **Thunder Step Bullet-Timer** | Precision `Shift` Perfect Dodges → Bullet Time combos | Extended dodge window, *Thunder Step* lightning, `+Lightning Bounces`, Burn Aura (→ Plasma) | Demands active attack reading & timing |
| **Plasma Dash** | Sword Dash & Combo 3 finisher | Burn Aura, `+DoT Spread`, Lightning infusion | Mana demand before Red-card overrides |
| **Parry Engine** | Perfect Parry & counterattacks | Armor, *Parry Pilled*, MP recovery | Requires enemy engagement & frontal arc awareness |
| **Over-Crit Chud** | Combo & target selection | *Locked In*, *L + Ratio*, *Main Character Syndrome* | Narrower crowd coverage early |
| **Copium Blender** | Non-stop Sword Dash + attack-cancel dodges | *Infinite Copium*, Lifesteal, on-dash/on-dodge triggers | Rare Red spike; requires state & slow-mo safety |

---

## 15. RNG Architecture & Fairness Philosophy [Proposed]

Inspired by Wyatt Cheng's *Games Made Here* (Episode 2: *Types of Randomness, Controlling Randomness, Psychology of Randomness*), Chud Survivor deliberately separates **Input RNG** from **Output RNG** and matches each system to the right control tool instead of relying on raw `randf()` everywhere.

### Core Principle
- **Lean into Input RNG** (randomness presented *before* the player acts: card drafts, wave mixes, dungeon layouts, boss move selection) because it creates adaptation and skill expression.
- **Tame Output RNG** (randomness *after* the player commits: crit rolls, secondary spread tie-breaks) so dry streaks never feel broken or rigged.

### System-by-System RNG Mapping

| System | RNG Type | Chosen Control Tool | Concrete Behavior |
| :--- | :--- | :--- | :--- |
| **Enemy Wave Spawns** (`EnemySpawner`) | Input | **Marble Bag** *(Tool 1: Draw without replacement)* | Replace independent `_roll_variant()` rolls with a per-wave shuffle bag (e.g., Wave 2 = `[4 Shamblers, 3 Runners, 2 Brutes]`, refill when empty). Preserves unpredictable order while eliminating unfair all-Brute spikes or dull Shambler streaks. |
| **Card Draft Rarity** (`CardPool`) | Input | **Flat Increments / Pity** *(Tool 3)* + **Cascading-Table Guard** | Add hidden pity counters for Legendary & Red tiers (e.g., `+1.5%` Red / `+3%` Legendary chance per missed draft, reset on offer) so a 15-minute run reliably surfaces exciting high rolls. Guard against the **Cascading-Table Gotcha**: when prerequisites shrink a rarity bucket, monitor/clamp effective per-card weights so one remaining card doesn't spike artificially. |
| **Card Offer Variety & Early Passives** | Input | **Marble Bag / Managed Rotation** *(Tools 1 & 4)* | Exclude immediately rejected cards from appearing back-to-back where pool size permits, and reserve an early managed slot (e.g., Level 2) for a Passive Unlock. |
| **Crits & Over-Crits** (`CardLoadoutComponent`) | Output | **Flat Increments / PRD** *(Tool 3)* + **Roll Lots of Dice** *(Tool 5)* | Apply Pseudo-Random Distribution to the fractional crit remainder (`0%–99%`, or the `35%` Tier-2 remainder of `135%` crit). Eliminates early 15-swing crit droughts while preserving exact long-run crit rate; late-game multi-hits further smooth variance via Law of Large Numbers. |
| **Status Buildup & Reactions** | Gameplay | **Zero RNG (Deterministic)** | Chill → Freeze, Burn stacks, Shock, Shatter, and Plasma are 100% deterministic. Only minor flavor (e.g., equidistant DoT spread tie-breaks) uses RNG. |
| **Boss AI** (`Iron Colossus`) | Input | **Handcrafted + Random** *(Butcher model)* + **Marble Bag** | Script phase transitions and signature openers; draw regular attacks from a cooldown-gated Marble Bag so the boss stays dynamic without looping one attack 4× in a row. |
| **Maps & Seeded Runs** (`ProceduralArena`) | Input | **Predetermination / Split Seed Streams** *(Tool 2)* | Derive isolated `RandomNumberGenerator` streams (`map`, `draft`, `wave`, `combat`) from one Run Seed. Prevents save-scumming, makes automated tests reproducible, and unlocks Daily/Shared Seed runs. |

### "The Unspoken Contract" — Zero-RNG Zones
RNG feels worst when it violates player trust. The following systems must **always remain 100% deterministic**:
1. **Defensive Timing:** Block arc, Perfect Parry (`0.18s`), Dodge i-frames, Perfect Dodge + Bullet Time (and card-extended windows). Never add "% chance to evade/block."
2. **Primer → Detonator Triggers:** Hitting a Frozen enemy with a Heavy Finisher **always** triggers Shatter; hitting a Burning enemy with Lightning **always** triggers Plasma.
3. **Explicit Card Promises:** `+1` Projectile, `+2` Lightning Bounces, `+0.08s` Dodge Window, `0s` cooldowns—always exact.
4. **Spawn Fairness:** Minimum spawn ring distance (`5.5m+`) and `SpawnPortal3D` telegraphs are never bypassed by RNG.

### Lightweight Utilities (`core/utilities/`)
- **`RunRng`:** Owns split deterministic `RandomNumberGenerator` streams (`map`, `draft`, `wave`, `combat`) from a run seed.
- **`MarbleBag`:** Generic ~25-line draw-without-replacement shuffle bag reused by `EnemySpawner`, Boss AI, and card rotation.
- **`PityRoll` / `PrdCounter`:** Generic ~20-line flat-increment probability helper reused by `CardPool` rarity pity and `CardLoadoutComponent` fractional crit smoothing.

---

## 16. Characters, Outfits & Future Classes [Proposed]

- Keep **Female / Male Ranger** as mechanically identical, live-swappable (`C`) visual variants.
- Future class outfits represent **distinct combat kits** selected pre-run (mid-run class swapping deferred). Live `C` variant swaps must preserve passive abilities, cooldowns, infusions, active status ownership, Bullet Time state, and run statistics without duplicating nodes or signal connections.

| Future Class | Manual Kit Concept | Passive / Synergy Identity |
| :--- | :--- | :--- |
| **Ranger** *(existing foundation)* | Sword combo (Electric Finisher), Sword Dash, Block/Parry, Bullet-Time Dodge | Frost/Fire/Lightning orbits, parry & perfect-dodge procs |
| **Berserker** | Heavy axe, ground slam | Low-HP damage, bleed, Hemorrhage |
| **Arcanist** | Aimed spell, burst | Rapid status buildup & multi-reaction chains |
| **Warden** | Hammer, shield counter | Armor-to-damage conversion & parry shockwaves |
| **Engineer** | Aimed ranged weapon, deploy | Turrets, projectiles & summon scaling |
| **Reaper** | Scythe, soul strike | Death-triggered soul & Void detonations |
| **Gunslinger** | Manual firearm, piercing shot | Over-crits & projectile/ricochet scaling |

Reuse `GeneralSkeleton`, `CharacterOutfit` body trimming, `RigidBoneAttachment` hair/hood toggling, and `AttackData` frame conventions across future classes.

---

## 17. Enemies, Bosses & Wave Escalation [Proposed]

Retain `Zombie3D` variants and the `25s` wave clock while upgrading spawning from raw `randf()` to per-wave **Marble Bags**. Current concurrent enemy cap is `18`; introduce new *behaviors* before raising density.

| New Archetype | Purpose | Counterplay |
| :--- | :--- | :--- |
| **Shieldbearer** | Tests facing & positioning | Flank, Sword Dash through, parry, heavy finisher |
| **Charger** | Creates directional rush pressure | Read telegraph, Perfect Dodge → Bullet Time |
| **Ranged Caster** | Prevents passive kiting | Close distance, parry/dodge projectile, prioritize |
| **Summoner** | Escalates local threat | Focus before adds overwhelm |
| **Exploder** | Forces spacing decisions | Retreat, knockback, or ranged/passive detonation |

- **Close-Camera Fairness Rule:** Because `IsoCameraRig` is a close third-person camera (`distance = 5.4`, `fov = 68°`), roughly half the arena sits behind the camera. Chargers, Ranged Casters, and Exploders must pair with **directional off-screen threat indicators** and/or forward-hemisphere spawn weighting plus distinct audio windups so off-screen attacks never feel cheap.
- **Elite Traits:** Healing aura, haste, telegraphed AoE slam, or add summoning. Avoid hard elemental immunity; use shorter freeze duration / control resistance on elites and bosses while keeping full reaction damage.
- **First Boss Proposal — Iron Colossus:** Handcrafted phase beats + Marble Bag attack rotation (sweeping cleaves, ground slams, armored adds, hazard zones). Explicitly telegraph blockable/parryable vs. dodge-only attacks; drops an evolution catalyst or rare reward.

### Wave Director & XP Pacing Fix
- **Verified Pacing Bottleneck:** The current geometric XP curve (`100 * 1.35^(level - 1)`) demands `~6,678 XP` at Level 15 and `~29,938 XP` at Level 20, while all enemy variants still drop a flat `35 XP` under an `18`-enemy cap.
- **Proposed Fix (Phase 3):**
  - Scale `xp_reward` by enemy variant/elite tier and wave progression (e.g., Brutes & elites drop higher-value/multi-gem bursts).
  - Replace pure `1.35^n` scaling with a softer piecewise or polynomial curve so players keep drafting smoothly across a 15-minute run.
  - Instrument level timings, kills/min, and active saturation before changing the 18-enemy cap.

---

## 18. Maps, Exploration & Risk/Reward [Proposed]

Integrate `ProceduralArena` with `LevelSpawner` and `EnemySpawner` before adding new biomes. Preserve `2×1×2` GridMap conventions, authored arenas, and generation algorithms, validating stair navigation, safe spawn tiles, and close-camera wall occlusion.

- **Optional In-Map Objectives (Risk/Reward):**
  - *Shrine Defense:* Hold a zone against an escalating surge for a rare card/catalyst.
  - *Cursed Chest:* Accept visible extra danger for an upgraded reward.
  - *Optional Elite:* Trigger a telegraphed mini-boss for a targeted upgrade.
  - *Relic Delivery:* Carry a brief movement handicap to an altar.
  - *Environmental Elemental Interactions (Later):* Water conductivity, combustible braziers/oil, frozen barriers.
- Keep optional objectives genuinely optional. Candidate future biomes: *Ashen Wastes*, *Clockwork Factory*, *Frozen Ruins*, and *Corrupted Forest*.

---

## 19. Run Flow, Replayability & Progression [Proposed]

Target first complete run length: **~15 minutes** (36 waves at `25s` each, or tuned via playtesting; 15–25 minutes for full release).

| Elapsed Time | Proposed Experience |
| :--- | :--- |
| **0–3 min** | Learn melee/parry/Bullet-Time dodge feel; draft first cards + guaranteed early passive ability |
| **3–7 min** | Build identity emerges; acquire scaling stats (`+Projectiles`, `+Bounces`, `+DoT Spread`, `+Dodge Window`), first infusion, optional shrine/elite |
| **7–12 min** | Reactions (`Shatter`, `Plasma`) online; escalating archetypes; possible Red card or first evolution |
| **12–15 min** | Boss encounter (**Iron Colossus**), Victory / Defeat **Run Summary Screen** |
| **Post-Victory** | Optional Endless Mode *(later)* |

- **Run Summary Screen (replaces `2.2s` auto-reload after death animation):** Shows wave reached, duration, kills, cards/stacks, damage breakdown by source/reaction (no double-counting), damage taken, parries, Perfect Dodges / Bullet Time triggers, and Run Seed; includes Retry and Main Menu buttons.
- **Meta-Progression Philosophy:** Unlock *options* (cards, passives, classes, biomes, modular difficulty modifiers, cosmetics, Discovery Journal, Build Archive, Shared Seed Challenges) rather than mandatory permanent damage creep. Single-player PC/Steam first; online co-op/leaderboards deferred.

---

## 20. UI, Feedback & Accessibility [Proposed]

Extend existing programmatic `CanvasLayer`s (`PlayerHud`, `CardDraftOverlay` L50, `StatsOverlay` L60, `PauseMenu` L100) rather than rebuilding the UI stack.

- **`PlayerHud`:** Add 2 compact passive slot icons (active/cooldown/element badge), Bullet Time indicator, boss HP bar, optional objective tracker, and **off-screen directional threat arrows** for close-camera readability.
- **`CardDraftOverlay`:** Show affected ability, prerequisite/synergy tags, next-stack delta, and highlight Perfect-Dodge / Reaction cards cleanly while preserving `1/2/3` quick-pick.
- **`StatsOverlay`:** Keep uncapped stats + add **Projectiles**, **Lightning Bounces**, **DoT Spread**, **Perfect Dodge Window**, **Bullet Time Duration**, and damage/reaction breakdown.
- **Audio & Typography (Pull Minimal SFX Earlier):** Rather than waiting until Phase 5 for all audio, drop a small **6–8 placeholder SFX pass** during Phases 1–2 (sword impact, parry clang, Bullet Time whoosh, lightning strike, shatter crunch, plasma burst, level-up chime) so combat timing and reaction playtesting feel accurate. Full ambience, music, custom fonts, and themes follow in Phase 5.
- **Accessibility & Polish (Later):** Toggles/sliders for screen shake, hit flash, damage numbers, particle density, hold-to-attack, remappable inputs, and controller support. Prioritize enemy telegraphs over friendly VFX; differentiate elements by shape, motion, and audio—not color alone.

---

## 21. Godot Integration & Data Architecture [Proposed]

Retain Feature-First Hybrid layout, existing components, `HitFeedback` autoload, Forward Plus, and physics layers. Do not rewrite working melee before tests exist.

| Existing Integration Point | Planned Extension |
| :--- | :--- |
| `AttackData` / `sword.tres` | Explicit `delivery`/`element` `StringName` tags, `is_heavy_finisher`, native Shock decision |
| `HitboxComponent` / `HurtboxComponent` | Lightweight `HitContext` carrying source ID, tags, crit tiers, `trigger_depth` |
| `HealthComponent` | Authoritative HP, verified hyperbolic Armor (`K=100`, negative `2 - K/(K-A)`), multiplicative DR, single-fire death |
| `Player3D` / `DefenseController` | `dodge_cooldown = 0.0`, true **Bullet Time** via `TimeScaleComponent`, card-extended dodge window & Bullet Time duration, high-attack-speed active-frame safeguard |
| `CardData` / `CardLoadoutComponent` | Add `bonus_projectiles`, `bonus_lightning_bounces`, `dot_spread_radius/targets`, `perfect_dodge_window_bonus`, `bullet_time_duration_bonus`, general (all-rarity) event trigger dispatcher, PRD crit smoothing |
| `CardPool` | Pity increments (`PityRoll`), prerequisite filtering with cascading-table safety, early Passive Unlock guarantee, recent-offer avoidance |
| `RedCardEffects` | Preserve all 6 hooks; update `Infinite Copium` dodge perk; avoid double-firing with general card triggers |
| `Zombie3D` | Attach `StatusEffectComponent` (Chill/Freeze, Burn, Shock) + visual indicators |
| `EnemySpawner` / `LevelSpawner` | Per-wave `MarbleBag` variants, wave/variant `xp_reward` scaling, `PassiveLoadoutComponent` preservation across `C` swaps, `ProceduralArena` combat integration |
| `HitFeedback` / `TimeScaleComponent` | Separate enemy/world Bullet Time scale from player scale; source-aware hit-stop & VFX budgets |

### Proposed Additions to Folder Layout
```text
core/
  resources/       # PassiveAbilityData, StatusEffectData, ReactionData, InfusionData
  components/      # StatusEffectComponent, PassiveLoadoutComponent
  utilities/       # run_rng.gd, marble_bag.gd, pity_roll.gd
  combat/          # hit_context.gd, reaction_resolver.gd, card_trigger_dispatcher.gd
entities/
  projectiles/     # Shard bursts, ranged enemy bolts, passive projectiles
  passives/        # FrostOrbit3D, BurnAura3D
data/
  cards/           # Expanded normal/advanced/legendary/red .tres cards
  abilities/       # frost_orbit.tres, burn_aura.tres
test/              # Extended headless regression tests
```

### Performance Strategy
- Benchmark incrementally from the current `18`-enemy baseline → `32` → `64` (200+ is exploratory, not a shipping requirement). Target steady **60 FPS (`<= 16.67 ms/frame`)**, profiling CPU/GPU spikes rather than just average FPS.
- Profile before optimizing: spatial hashing for chain/spread/reaction lookups, staggered AI/status ticks, pooling high-churn projectiles/sparks. Bound secondary-event depth/VFX counts independently of uncapped player stats (aggregate damage rather than silently dropping it).

---

## 22. Development Roadmap & Vertical Slice [Proposed]

| Phase | Deliverable | Exit Criteria |
| :--- | :--- | :--- |
| **0. Baseline** | Run `test_card_system`, `test_electric_finisher`, `test_xp_pickup`; lock Combo 3 Shock & Level-2 passive rules; commit clean baseline | All existing tests green; melee, parry, swap, XP, and drafts verified |
| **1A. Dodge, Bullet Time & Scaling Stats** | Always-on `Shift` dodge (`0s` CD), true Bullet Time via `TimeScaleComponent`, extendable dodge window, `CardData` scaling fields (`projectiles`, `bounces`, `dot_spread`, `dodge_window`), general card event dispatcher + *Thunder Step* (Perfect-Dodge Lightning), updated *Infinite Copium*, `RunRng`/`MarbleBag`/`PityRoll` utilities | Bullet Time slows enemies while player stays fast; Perfect Dodge triggers lightning & scales with bounces; attack-speed frame-skip safeguard verified |
| **1B. Hybrid Combat & Statuses** | `HitContext`, `StatusEffectComponent` (Chill/Freeze, Burn, Shock), `PassiveLoadoutComponent` (2 slots), **Frost Orbit** & **Burn Aura** | Passives coexist with all player states, persist across `C` swap without duplication, pause/slow correctly |
| **2. Elemental Reactions** | Deterministic **Shatter** & **Plasma** via `ReactionResolver` (with depth guardrails), HUD passive icons, `StatsOverlay` breakdown, minimal placeholder SFX pass (6–8 core sounds) | Primer → detonator combos feel unmistakable; zero recursion loops; clean damage attribution |
| **3. Draft Expansion & Pacing** | 6–10 new cards (passive unlocks/upgrades, infusions, scaling, reaction & parry/dodge triggers), `CardPool` pity/prerequisite/fallback rules, softened XP curve + variant/wave XP scaling | 3 distinct viable builds within 5 minutes; smooth leveling past Level 15; zero empty-pool or cascading-table bugs |
| **4. Complete Run** | Wire `ProceduralArena` to `LevelSpawner`/`EnemySpawner`, 1–2 new enemy archetypes (Charger / Ranged Caster) + off-screen threat arrows, **Iron Colossus** boss, optional Shrine, **Run Summary** & **Main Menu** | Complete replayable ~15-minute run with victory/defeat flow and no generation softlocks |
| **5. Polish & Performance** | Full audio (SFX/music/ambience), typography/themes, accessibility sliders, staged `18 → 32 → 64` stress benchmarks | Stable 60 FPS on target hardware; telegraphs readable under dense effects |
| **6. Expansion** | Poison & Void elements, remaining reactions, evolutions & optional Fusion Forge, new classes, biomes, Discovery Journal, seeded challenges | Added only after Phases 1–4 prove consistently fun |

### First Hybrid-Combat Slice Content Budget

| Content | Baseline | Proposed Next Slice |
| :--- | :--- | :--- |
| **Manual Kit** | Sword 3-hit + Sword Dash + Block/Parry + `0.45s` CD Dodge | Same kit + **always-on `Shift` Dodge** + **Bullet Time** |
| **Playable Variants** | Female / Male Ranger | Retain both; one gameplay class |
| **Passives** | None | **Frost Orbit** and **Burn Aura** (2 slots) |
| **Elements & Reactions** | Electric Finisher VFX only | Physical, Fire, Frost, Lightning; **Shatter** & **Plasma** |
| **Cards** | 14 | Add 6–10 experimental cards (incl. scaling, passives, *Thunder Step*, infusions) |
| **RNG Helpers** | Raw `randf()` | `RunRng`, `MarbleBag` (waves), `PityRoll` (draft rarity & PRD crits) |
| **Enemies** | 1 rig/AI, 3 stat variants | Retain variants + 1–2 new behaviors + **Iron Colossus** boss |
| **Maps & Flow** | 2 authored maps, procedural preview, death reload | Playable procedural preset + Run Summary + Main Menu |

---

## 23. Test Plan & Success Metrics [Proposed]

### Automated & Manual Regression Suite
- **Combat Invariants:** Preserve authored attack frames, chain/cancel windows, input buffer, `AnimationFit.CONTACT`, guard arc, MP rewards, and hurt grace period. Test extreme `Brainrot Overclock` attack speed against active-frame skipping.
- **Dodge & Bullet Time:** Test `0s` dodge cooldown, `perfect_dodge_window` card extensions, enemy vs. player time scales during Bullet Time, Bullet Time re-trigger guardrails, and *Thunder Step* lightning strikes scaling with `bonus_lightning_bounces`.
- **Stat & Card Math:** Regression-test over-crits (`>100%`) with PRD smoothing, positive & negative hyperbolic Armor (`2 - K/(K-A)`), multiplicative DR, lifesteal, unlimited stacks, `bonus_projectiles`, `dot_spread`, and multi-level overflow drafts.
- **Status & Reactions:** Test deterministic Chill → Freeze, Burn DoT + spread, Shock, Shatter/Plasma consumption, fatal-hit edge cases, single death reward, and max `trigger_depth` budget (no infinite loops).
- **RNG & Determinism:** Test `MarbleBag` composition ratios, `PityRoll` guaranteed upper bounds, `CardPool` prerequisite filtering + fallback, and identical outcomes under fixed `RunRng` seeds.
- **State Preservation:** Test live `C` variant swap with active passives, cooldowns, infusions, and Bullet Time—zero duplicated nodes or orphaned signals.
- **Levels & Telemetry:** Test procedural walkability, stairs, portal ring placement, and close-camera visibility; log level timings, kills/min, damage by source, parry/perfect-dodge rates, and frame-time percentiles.

### Initial Playtest Goals (Hypotheses to Validate)
- First meaningful draft within **30–60 seconds**; first passive ability online by **Level 2**.
- Recognizable build identity within **5 minutes**; at least **3 distinct viable builds** (e.g., Shatter Ranger, Thunder Step Bullet-Timer, Plasma Dash).
- Players clearly understand deaths, intentionally fish for Perfect Parries & Bullet Time Dodges, and voluntarily hit Retry.
- Steady **60 FPS** on defined target hardware.

---

## 24. Decision Register & Open Questions [Proposed]

| Topic | Unified Decision | Status |
| :--- | :--- | :--- |
| **Identity, Tone, Engine** | Chud Survivor; moody dungeon + meme cards; Godot 4.8 Forward Plus + Jolt | Baseline retained |
| **Controls & Manual Kit** | Preserve `LMB` combo, `RMB` parry, `F` Sword Dash, `Q`/`E` orbit; upgrade `Shift` dodge to `0s` CD | Baseline + v0.5 update |
| **Perfect Dodge & Bullet Time** | Perfect Dodge triggers true Bullet Time (slow enemies, fast player), triggers cards (e.g., nearby lightning), window & duration extendable by cards | Approved v0.5 direction |
| **Uncapped Scaling Stats** | Keep no upper stat caps; add `+Projectiles`, `+Lightning Bounces`, `+DoT Spread`, `+Dodge Window`, `+Bullet Time` | Approved v0.5 direction |
| **RNG Systems** | Input > Output RNG; Marble Bags for waves/bosses, Flat-Increment Pity for rarity & PRD crits, Split Seeds, 100% deterministic defense & reactions | Approved v0.5 direction |
| **Hybrid Combat & Passives** | 2 passive slots initially (**Frost Orbit**, **Burn Aura**); no separate equipment inventory | Proposal to validate |
| **Elements & Reactions** | 4 initial elements; **Shatter** & **Plasma** first; Poison/Void later; Combo 3 native Shock recommended | Proposal (confirm Combo 3 rule) |
| **XP Pacing** | Soften `1.35^n` curve & scale `xp_reward` per variant/wave | Approved fix for Phase 3 |
| **Class Selection** | Female/Male Ranger stay cosmetic (`C` swap); future classes chosen pre-run | Proposal |
| **Fusion Forge** | Optional later handcrafted fusion; deferred until passives & reactions feel great | Deferred |
| **Run Completion** | ~15-minute run + **Iron Colossus** boss + Run Summary screen; Endless later | Proposal |
| **Enemy Density** | Retain `18` cap; add new archetypes + close-camera off-screen indicators before scaling density | Proposal |
| **Co-op / Online / Model** | Single-player PC/Steam first; co-op & leaderboards deferred | Unconfirmed product assumption |

### Open Tuning Questions (Resolve via Small Prototypes)
- Exact `dodge_invulnerability` vs. `perfect_dodge_rearm` tuning once `Shift` has `0s` cooldown.
- Exact Bullet Time scale (`0.25x` enemy vs. `0.85x–1.0x` player) and base duration (`1.0s–1.4s`).
- Confirm Combo 3 baseline Shock vs. Physical-until-infused.
- Exact Chill/Burn/Shock stack thresholds, reaction damage coefficients, boss control resistance, and DoT spread tick rules.
- Exact `PityRoll` increment rates for Legendary/Red drafts and whether secondary procs inherit lifesteal/crit.
