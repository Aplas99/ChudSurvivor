---
name: godot-image-to-tilemap
description: >-
  Converts a reference image (concept art, dungeon screenshot, floorplan, biome
  sketch, or isometric map) into a complete Godot 4 3D isometric GridMap level,
  modular MeshLibrary, editable tile source scene, procedural materials, and
  matching lighting rig. Use when the user provides or references an image and
  asks to build a Godot tilemap, GridMap, level, or dungeon matching its look.
---

# Godot Image-to-TileMap Builder

Translate a visual reference image into a native Godot 4 3D isometric `GridMap` level (`MeshLibrary` + procedural materials + lighting + playable scene) and visually verify the rendered result against the input image.

## Prerequisites

Locate the Godot 4 console executable before running scripts (on Windows, check `PATH` or common dev folders like `T:\GameDev\Godot*` for `*_console.exe`). Always run Godot scripts with `--path <project_root>`.

## Workflow

### 1. Inspect the Reference Image
Read the user's image with `read_file` and extract a structured visual analysis:
- **Palette & Biome:** Primary floor hue, mortar/grout shade, accent patches (moss, snow, ash, sand, rugs), wall body & cap stone colors, wood/metal tones, liquid/hazard colors, and emissive highlights (torches, crystals, lava, runes).
- **Lighting & Mood:** Background void/sky color, ambient tint, directional key light color/angle, fog density, and point-light sources.
- **Architectural Kit:** Which modular tiles appear in the image (floors, runners, grates, liquids, bridges, solid/low walls, pillars, archways, stairs, braziers, crates, trees/foliage, foundations, plus any bespoke landmarks needing `custom` geometry).
- **Spatial Layout & Elevation:** Room proportions, corridors, loop paths, chasms/water bodies, raised platforms (`y = 1+`), stairs orientation, and light placements.

### 2. Author the JSON Blueprint
Read [blueprint_schema.md](./references/blueprint_schema.md) for the exact JSON schema and available tile templates.

Write a blueprint JSON file (for example, in the conversation scratch directory or `data/levels/<map_name>_spec.json`):
- Keep grid dimensions playable and crisp (typically `16×16` to `32×28` cells at `cell_size: [2.0, 1.0, 2.0]`).
- Match the reference image's colors closely via hex codes in `materials` and `environment`.
- Preserve isometric sightlines: use `wall_solid` on North (`-Z`) and West (`-X`) edges and `wall_low` on South (`+Z`) and East (`+X`) foreground edges unless the image explicitly shows closed tall foreground walls.
- Place `foundation` tiles on `y = 0` directly beneath any elevated `y = 1` floor tiles so platforms look solid from every angle.
- Use `template: "custom"` for distinctive landmarks in the image (statues, obelisks, glowing crystals, fountains, machinery) instead of editing the builder script.

### 3. Generate Native Godot Assets
Run [build_tilemap_from_spec.gd](./scripts/build_tilemap_from_spec.gd) via Godot headless so Godot natively serializes all `.tres` and `.tscn` files with zero parse errors:

```powershell
& "<godot_console_exe>" --headless --path "<project_root>" `
  --script ".agents/skills/godot-image-to-tilemap/scripts/build_tilemap_from_spec.gd" `
  -- --spec "<path_to_spec.json>"
```

This generates:
- `res://assets/materials/<theme>/mat_*.tres` — procedural `StandardMaterial3D` library
- `res://world/mesh_libraries/<theme>_tiles_source.tscn` — editable source tile scene
- `res://world/mesh_libraries/<theme>_mesh_library.tres` — ready-to-paint `MeshLibrary` with colliders
- `res://world/environment/<theme>_environment.tres` & `<theme>_lighting.tscn`
- `res://world/levels/<map_name>.tscn` — playable `GridMap` level with `IsoCameraRig`, point lights, and `PlayerSpawn`

### 4. Render & Visually Compare Against the Reference Image
Capture live Forward+ screenshots using [render_preview.gd](./scripts/render_preview.gd):

```powershell
& "<godot_console_exe>" --path "<project_root>" --windowed --resolution 1280x720 `
  --script ".agents/skills/godot-image-to-tilemap/scripts/render_preview.gd" `
  -- --scene "res://world/levels/<map_name>.tscn" --out "<scratch_dir>"
```

Open `preview_gameplay.png` and `preview_overview.png` with `read_file` and compare them against the original reference image:
1. **Color & Lighting Match:** Does the overall temperature (warm/cool), contrast, floor/wall value separation, and emissive glow match the reference?
2. **Layout & Proportions:** Do room shapes, pathways, bridges/hazards, and landmarks correspond cleanly to the image?
3. **Geometry & Sightlines:** Check for clipped walls, reversed stairs, missing foundations under raised tiles, or foreground walls occluding walkable spaces.

If any mismatch stands out, adjust the JSON blueprint and re-run Steps 3–4 once before finalizing.

### 5. Clean Up & Report
- Delete `.gitkeep` placeholders in any newly populated project folders if the project follows `FOLDER_STRUCTURE.md`.
- Summarize the generated files with clickable links and note how to tweak or paint over the `GridMap` in Godot.
