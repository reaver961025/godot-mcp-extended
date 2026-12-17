---
name: godot-tiles-workflow
description: Tile pipeline for Godot 4 — build a TileSet resource, paint on TileMapLayer nodes, use native terrains (autotile) and optionally the Better Terrain addon. Use when the agent works with tilemaps.
---

# Godot tiles workflow

Four on-demand groups cover the whole tile pipeline. Activate them with `discover_tools` as needed: `tileset` (35 tools), `tilemap` (21), `autotile` (18, native Godot terrains), `better_terrain` (25, only when the Better Terrain addon is installed in the project — check with `detect_addons`).

## Decision guide

| Goal | Group | Entry points |
| --- | --- | --- |
| Create/extend a TileSet resource (atlas sources, physics, navigation) | `tileset` | `tileset_create`, `tileset_add_atlas_source` |
| Draw/erase cells on TileMapLayer nodes of the open scene | `tilemap` | `tilemap_set_cell`, `tilemap_pattern_fill` |
| Paint with Godot's terrain system (peering bits, autotiling) | `autotile` | `autotile_paint`, `autotile_set_terrain` |
| Use the Better Terrain addon's categories/peering rules | `better_terrain` | `better_terrain_paint`, `better_terrain_define_terrain` |

## Typical build order

1. `tileset_create` (or `tileset_get` to inspect an existing resource).
2. `tileset_add_atlas_source` + `tileset_create_tiles` for the tiles you need; add physics layers with `tileset_add_physics_layer` and collide shapes via `tileset_set_collision_polygons`.
3. Make sure the scene has a `TileMapLayer` node with the TileSet assigned (`node_set_property` property `tile_set`).
4. Draw with `tilemap_set_cell` per cell or fill areas with patterns/rects; use `autotile_paint` so edges pick the right neighbors automatically.
5. Verify with `tilemap_get_used_cells` / `tilemap_get_cell` and, for Better Terrain, `better_terrain_get_cell`.

## Pitfalls

- Coordinates are `[x, y]` arrays in tile coordinates, not pixels.
- A TileSet change is saved with the resource; save the open scene afterwards so the node keeps referencing the same file.
- Better Terrain and native terrains are different systems: never mix `autotile_*` terrain bits into tiles managed by `better_terrain_*`.
