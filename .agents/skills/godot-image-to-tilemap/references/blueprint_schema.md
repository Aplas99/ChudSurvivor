# Tilemap Blueprint JSON Schema

`build_tilemap_from_spec.gd` consumes a single JSON file describing materials, modular tiles, lighting, camera framing, and multi-layer ASCII layouts.

## Top-Level Fields

| Field | Type | Description |
| :--- | :--- | :--- |
| `map_name` | `string` | Snake-case output level filename (`res://world/levels/<map_name>.tscn`). |
| `theme` | `string` | Snake-case prefix for materials (`assets/materials/<theme>/`), `MeshLibrary` (`<theme>_mesh_library.tres`), tile source scene, and lighting. |
| `cell_size` | `[x, y, z]` | GridMap cell dimensions. Default `[2.0, 1.0, 2.0]` (2m × 2m tiles, 1m vertical step height). |
| `set_main_scene` | `bool` | If `true`, updates `project.godot` `application/run/main_scene` to the new level. Default `false`. |
| `materials` | `object` | Map of material keys to `StandardMaterial3D` configs. |
| `tiles` | `array` | Ordered list of tile definitions included in the `MeshLibrary`. |
| `environment` | `object` | `WorldEnvironment` + Key/Fill `DirectionalLight3D` settings. |
| `camera` | `object` | `IsoCameraRig` defaults (`yaw_deg`, `pitch_deg`, `size`, `center`). |
| `legend` | `object` | Maps single-character ASCII map symbols to tile names, rotations, and optional point lights. |
| `layers` | `array` | List of `{ "y": int, "rows": [string, ...] }` grids. Spaces (`" "`) are empty cells. |
| `player_spawn_cell` | `[x, y, z]` | Optional grid coordinate (in 0-based `rows` space) for the `PlayerSpawn` `Marker3D`. |

## Materials (`materials`)

Each key becomes `res://assets/materials/<theme>/mat_<key>.tres`:

```json
"floor": {
  "color": "#474d5c",
  "roughness": 0.88,
  "metallic": 0.02,
  "noise_freq": 0.08,
  "normal_scale": 0.45,
  "uv_scale": 0.75,
  "emission": "#ff751f",
  "emission_energy": 3.5
}
```
- Omit `emission` for non-emissive surfaces.
- Set `normal_scale: 0` for completely smooth surfaces.

## Tile Templates (`tiles`)

Each entry in `tiles` has `{ "name": "<snake_case>", "template": "<template>", "mats": { ... } }`:

| Template | Geometry & Collider | Extra Options | Material Slots (`mats`) |
| :--- | :--- | :--- | :--- |
| `floor` | 2×2m recessed-mortar flagstone slab | — | `slab`, `base` |
| `floor_accent` | Flagstones + organic moss/snow/sand patches | — | `slab`, `base`, `accent` |
| `floor_runner` | Bordered stone/carpet path (trim runs along X at `rot_deg: 0`; rotate `90` for N-S) | — | `base`, `dark`, `trim` |
| `floor_grate` | Recessed border frame + iron bars | — | `base`, `trim`, `metal` |
| `floor_liquid` | Sunken water/lava/acid surface | `solid_collider` (`false`) | `base`, `liquid` |
| `floor_bridge` | Plank bridge spanning X (rotate `90` for Z) | — | `wood`, `metal` |
| `floor_altar` | Stepped centerpiece with emissive rune inlay | — | `base`, `dark`, `trim`, `rune` |
| `wall_solid` | Full architectural block wall + plinth & coping | `height` (`2.2`) | `base`, `wall`, `trim` |
| `wall_low` | Isometric-friendly parapet wall | `height` (`0.85`) | `base`, `wall`, `trim` |
| `wall_pillar` | Floor + square column (plinth/shaft/capital) | `height` (`2.24`) | `slab`, `base`, `wall`, `trim` |
| `wall_archway` | Floor + side jambs + lintel (passage along Z at `0°`, along X at `90°`) | — | `base`, `dark`, `wall`, `trim` |
| `stairs` | 4-step staircase ascending `cell_size.y` toward `-Z` (North) | — | `base`, `wall`, `trim` |
| `prop_brazier` | Floor + plinth + iron bowl + glowing embers | — | `slab`, `base`, `trim`, `metal`, `glow` |
| `prop_crate` | Floor + stacked supply crates with collider | — | `slab`, `base`, `wood`, `metal` |
| `prop_foliage` | Floor + stylized layered pine/tree trunk & canopy | — | `slab`, `base`, `wood`, `accent` |
| `foundation` | Solid pedestal supporting `y + 1` elevated tiles up to `cell_size.y - 0.28` | — | `wall`, `trim` |
| `custom` | Arbitrary `parts` (`box`/`cyl`) + `colliders` | `include_floor`, `parts`, `colliders` | Any key in `materials` |

### Custom Tile Example

```json
{
  "name": "crystal_obelisk",
  "template": "custom",
  "include_floor": true,
  "mats": { "slab": "floor", "base": "mortar" },
  "parts": [
    { "type": "box", "mat": "trim", "pos": [0, 0.15, 0], "size": [1.1, 0.3, 1.1] },
    { "type": "cyl", "mat": "rune", "pos": [0, 1.15, 0], "r_top": 0.08, "r_bot": 0.38, "h": 1.8, "segs": 6 }
  ],
  "colliders": [
    { "pos": [0, 1.0, 0], "size": [1.0, 2.0, 1.0] }
  ]
}
```

## Legend & Rotation Conventions (`legend`)

```json
"B": {
  "tile": "prop_brazier",
  "rot_deg": 0,
  "random_rot": false,
  "light": {
    "color": "#ff8f33",
    "energy": 2.6,
    "range": 10.5,
    "attenuation": 1.4,
    "offset": [0.0, 1.55, 0.0],
    "flicker": true,
    "shadow": true
  }
}
```

### Isometric Coordinate Reference (`yaw_deg: 45`, `pitch_deg: -35.264`)
- Camera sits at **South-East (`+X, +Y, +Z`)** looking toward **North-West (`-X, 0, -Z`)**.
- Top row of `rows` (`z = 0`) is **North (`-Z`)**; bottom row is **South (`+Z`)**.
- Left column (`x = 0`) is **West (`-X`)**; right column is **East (`+X`)**.
- **Stairs (`stairs`) rotations:** `0` ascends North (`-Z`), `90` ascends West (`-X`), `180` ascends South (`+Z`), `270` ascends East (`+X`).
- **Sightline rule:** Prefer `wall_solid` on North/West background walls and `wall_low` on South/East foreground borders so the isometric view stays open and readable.
- **Elevated platforms (`y >= 1`):** Place `foundation` tiles directly underneath at `y - 1` so platforms look grounded with zero floating gaps or z-fighting.
