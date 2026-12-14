# Project Folder Structure (3D Isometric — Feature-First Hybrid)

This Godot 4 project uses a **Feature-First Hybrid** layout: gameplay scenes and their scripts stay together by feature/entity, while raw imported art/audio, shared core systems, and data resources live in dedicated folders.

## Directory Layout

```text
res://
├── addons/                       # Third-party Godot plugins
├── assets/                       # Raw external media & shared visual/audio resources
│   ├── animations/               # Shared AnimationLibrary (.res / .tres)
│   ├── audio/
│   │   ├── ambience/             # Environmental loops
│   │   ├── music/                # Background tracks
│   │   ├── sfx/                  # Gameplay sound effects
│   │   └── ui/                   # Clicks, hovers, notifications
│   ├── fonts/                    # .ttf / .otf fonts
│   ├── materials/                # Shared StandardMaterial3D / ShaderMaterial (.tres)
│   ├── models/                   # Raw .glb / .gltf / .fbx imports (never edit in-place)
│   │   ├── characters/
│   │   ├── environment/          # Modular floor tiles, walls, ramps, terrain kits
│   │   ├── props/
│   │   └── weapons/
│   ├── shaders/                  # .gdshader (wall cutaway/dither, outlines, stylized)
│   ├── textures/                 # Shared albedo/normal/ORM textures, decals, icons
│   │   ├── environment/
│   │   ├── ui/
│   │   └── vfx/
│   └── themes/                   # Shared UI Theme resources (.tres)
├── autoloads/                    # Global singletons (EventBus, GameManager, AudioManager)
├── core/                         # Reusable systems, base classes & isometric utilities
│   ├── camera/                   # Isometric orthographic rig, zoom, screen shake, picking
│   ├── components/               # Composable nodes (Health, Hitbox, Hurtbox, StateMachine)
│   ├── resources/                # Custom Resource schema scripts (class_name definitions)
│   └── utilities/                # Isometric math, grid snapping, targeting helpers
├── data/                         # Authored .tres instances created from core/resources/
│   ├── characters/
│   ├── items/
│   └── levels/
├── entities/                     # Feature-first actors (each keeps .tscn + .gd together)
│   ├── enemies/                  # e.g. enemies/goblin/goblin.tscn + goblin.gd
│   ├── interactables/            # Pickups, chests, doors, triggers
│   ├── npcs/
│   ├── player/                   # player.tscn, player.gd, player-specific states
│   └── projectiles/
├── main/                         # Entry point & root scene switcher (main.tscn, main.gd)
├── test/                         # Sandboxes, test arenas, lighting/shader gyms
├── ui/                           # Control / CanvasLayer scenes & scripts
│   ├── components/               # Reusable widgets (buttons, slots, tooltips)
│   ├── hud/                      # In-game HUD & world-to-screen floating indicators
│   └── menus/                    # Main menu, pause, settings, game over
├── vfx/                          # 3D particles (GPUParticles3D), decals, AoE telegraphs
└── world/                        # Playable maps & 3D environment assembly
    ├── environment/              # WorldEnvironment presets & directional lighting rigs
    ├── levels/                   # Playable level/arena scenes (.tscn)
    ├── mesh_libraries/           # GridMap MeshLibrary (.tres) & source tile scenes
    └── props/                    # Scene-wrapped 3D props with collision & scripts
```

## Organization Conventions

- **Naming:** Use lowercase `snake_case` for all folders, scenes, scripts, and resources (e.g., `iso_camera_rig.tscn`, `health_component.gd`). Use `PascalCase` for node names inside the Scene Tree and `class_name` declarations.
- **Feature-First Entities:** Give each distinct entity its own subfolder under `entities/` (for example, `entities/player/` or `entities/enemies/skeleton/`) so its `.tscn`, `.gd`, and entity-specific materials or sub-scenes stay side by side.
- **Raw Assets vs. Playable Scenes:** Keep raw `.glb`/`.gltf` files inside `assets/models/`. Wrap them into Godot scenes with collision shapes, hitboxes, or scripts inside `entities/` or `world/props/`.
- **Schemas vs. Data:** Define custom `Resource` classes (`class_name`) in `core/resources/`, and save the authored `.tres` instances in `data/`.
- **`.gitkeep` Files:** Empty leaf folders include a `.gitkeep` file so Git tracks the folder hierarchy while Godot keeps the FileSystem dock tidy. You can delete a folder's `.gitkeep` once you add real files to it.
