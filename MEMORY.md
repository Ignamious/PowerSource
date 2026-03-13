# PowerSource – Architecture & Development Guide
*Auto-generated reference for AI-assisted development sessions*

---

## 1. Project Overview

**PowerSource** is a factory automation game built with **Godot 4.6+** (GDScript 2.0).

| Property            | Value |
|---------------------|-------|
| Engine              | Godot 4.6+ |
| Language            | GDScript 2.0 |
| Main Scene          | `res://scenes/Main.tscn` |
| Working Directory   | `C:\Users\Jeremy\OneDrive\Documents\PowerSource` |
| Art Style           | Procedural placeholder graphics (all drawn via `_draw()`) |
| Target              | Desktop (Windows primary, then cross-platform) |

---

## 2. Scene & File Structure

```
PowerSource/
├── project.godot              ← Project config, input maps, autoloads
├── icon.svg                   ← Factory icon (SVG)
├── MEMORY.md                  ← This file
│
├── autoloads/                 ← Singleton nodes (always in memory)
│   ├── EventBus.gd            ← Global signal bus
│   ├── GameData.gd            ← All item/building/recipe/research definitions
│   ├── Settings.gd            ← Audio, graphics, gameplay settings
│   ├── SaveManager.gd         ← Save/load JSON files
│   └── ModManager.gd          ← Mod discovery and enable/disable
│
├── scenes/
│   ├── Main.tscn              ← Root scene; Main.gd is screen manager
│   ├── game/
│   │   └── Game.tscn          ← Gameplay scene (loaded from Main)
│   ├── main_menu/
│   │   ├── MainMenu.tscn
│   │   ├── NewGameScreen.tscn
│   │   ├── SettingsScreen.tscn
│   │   └── ModsScreen.tscn
│   └── entities/
│       └── Player.tscn        ← Player CharacterBody2D
│
└── scripts/
	├── Main.gd                ← Screen stack manager with fade transitions
	├── buildings/             ← Building classes (extend Building base)
	│   ├── Building.gd        ← BASE CLASS - all buildings extend this
	│   ├── Miner.gd           ← Ore extraction
	│   ├── Belt.gd            ← Conveyor belt (1×1)
	│   ├── Inserter.gd        ← Robotic transfer arm (1×1)
	│   ├── PowerPole.gd       ← Power distribution pole
	│   ├── Smelter.gd         ← Ore → plate conversion
	│   ├── Assembler.gd       ← Item crafting machine
	│   ├── Chest.gd           ← Passive storage container
	│   ├── OilDriller.gd      ← Fluid extraction (oil)
	│   └── Forester.gd        ← Tree harvesting + replanting drone
	├── entities/
	│   └── Player.gd          ← Bot player (CharacterBody2D)
	├── game/
	│   └── Game.gd            ← Game scene controller
	├── systems/
	│   ├── PowerSystem.gd     ← Electricity network (union-find)
	│   ├── ResearchSystem.gd  ← Research tree progress
	│   ├── FogOfWar.gd        ← Fog rendering (CanvasLayer)
	│   ├── CraftingSystem.gd  ← Recipe execution
	│   └── BeltSystem.gd      ← Belt + inserter simulation
	├── ui/
	│   ├── MainMenu.gd        ← Animated main menu
	│   ├── NewGameScreen.gd   ← Seed input + live world preview
	│   ├── SettingsScreen.gd  ← Audio/graphics/gameplay settings
	│   ├── ModsScreen.gd      ← Mod management
	│   ├── HUD.gd             ← Power bar, hotbar, notifications
	│   ├── BuildMenu.gd       ← Building placement panel (B key)
	│   ├── InventoryUI.gd     ← Inventory grid + crafting (I key)
	│   └── ResearchTreeUI.gd  ← Spider-web research view (T key)
	├── utils/
	│   ├── GridUtils.gd       ← Tile/chunk/pixel coordinate math
	│   └── ObjectPool.gd      ← Node pooling for performance
	└── world/
		├── WorldGenerator.gd  ← Seed→noise→chunk data (thread-safe)
		├── Chunk.gd           ← 32×32 tile data container (RefCounted)
		└── ChunkManager.gd    ← Chunk loading/unloading/rendering
```

---

## 3. Core Design Patterns

### 3.1 Data-Driven Architecture
All definitions live in **`GameData.gd`** (autoload):
- `ITEMS` dict: item_id → {name, category, color, stack_size, description, ...}
- `BUILDINGS` dict: building_id → {name, category, grid_size, color, power_req, ...}
- `RECIPES` dict: recipe_id → {input, output, craft_time, crafting_building, ...}
- `RESEARCH` dict: research_id → {name, cost, position, prerequisites, unlocks, ...}

**Add new content by editing GameData.gd** — no new files needed for data.

### 3.2 Signal Bus (EventBus)
All systems communicate via `EventBus` (autoload), never via direct references.

Key signals:
```
player_moved(tile_pos: Vector2i)
building_placed(building_id, tile_pos)
building_removed(tile_pos)
research_completed(research_id)
show_notification(message, type, duration)
area_revealed(chunk_pos)
chunk_generated(chunk_pos)
resource_exhausted(tile_pos, resource_id)
belt_jammed(tile_pos)
power_network_changed(network_id, supply, demand)
open_building_ui(tile_pos)
```

### 3.3 Chunk-Based World
- World is divided into **32×32 tile chunks** (each tile = 64×64 pixels)
- `Chunk` extends `RefCounted` (not Node) → thread-safe, no scene tree needed
- Chunk data stored as `PackedByteArray` / `PackedInt32Array` for performance
- `ChunkManager` loads chunks within 3 chunks of player, unloads beyond 5
- Chunks are generated in `WorkerThreadPool` threads, returned via `call_deferred()`
- Only chunks within 8 tiles of player's explored area are ever generated

### 3.4 Building Node Architecture
When a chunk enters the visible scene:
1. `ChunkManager` creates a `Node2D` for the chunk
2. For each `placed_buildings` entry, it instantiates the correct Building subclass
3. `building.initialize(bid, tile_pos, bstate, chunk)` is called
4. The `state` dictionary IS the building's data (shared reference to `chunk.placed_buildings[idx]`)
5. Simulation tick (1 Hz) reads/writes `state` directly
6. Building node just visualizes the state each frame

**No building 1×1 that takes inputs AND outputs** (except belts and inserters).

### 3.5 Tick-Based Simulation
`Game.gd._simulation_tick()` runs once per second:
1. Calculate sun intensity (day/night)
2. `PowerSystem.tick()` → distribute electricity
3. `BeltSystem.tick()` → move belt items, cycle inserters
4. Loop all loaded chunks → `_tick_chunk_buildings()` for each

### 3.6 Power System
- Buildings register with `PowerSystem` when placed
- Poles connect to each other via **Union-Find (Disjoint Set Union)**
- Each connected network has: `supply`, `demand`, `storage`
- `satisfaction = supply / demand` (clamped 0..1)
- Buildings that get satisfaction < 1.0 operate at reduced capacity

### 3.7 Threading
| Task | Thread |
|------|--------|
| Chunk generation | `WorkerThreadPool` (up to 4 parallel) |
| World preview image | `Thread` (one-off, in NewGameScreen) |
| Everything else | Main thread |

**Rule**: Never access Godot Nodes from background threads. Use `call_deferred()` to return results.

---

## 4. Key Classes & Responsibilities

| Class | Extends | Purpose |
|-------|---------|---------|
| `EventBus` | Node | Global signals (autoload) |
| `GameData` | Node | Static definitions (autoload) |
| `Settings` | Node | Persistent settings (autoload) |
| `SaveManager` | Node | JSON save files (autoload) |
| `ModManager` | Node | Mod loading (autoload) |
| `WorldGenerator` | RefCounted | Noise → tile/resource data |
| `Chunk` | RefCounted | 32×32 tile data container |
| `ChunkManager` | Node | Chunk lifecycle management |
| `Player` | CharacterBody2D | Bot character, inventory, power |
| `Building` | Node2D | Base class for all buildings |
| `PowerSystem` | Node | Electricity network simulation |
| `ResearchSystem` | Node | Research progress & unlocks |
| `FogOfWar` | CanvasLayer | Fog rendering (layer 3) |
| `CraftingSystem` | Node | Recipe execution |
| `BeltSystem` | Node | Belt & inserter simulation |
| `Main` | Node | Screen manager (fade transitions) |
| `GridUtils` | Object | Static tile/pixel math helpers |
| `ObjectPool` | Node | Reusable node pool |

---

## 5. Key Constants

| Constant | Value | Location |
|----------|-------|----------|
| `CHUNK_SIZE` | 32 tiles | `Chunk.SIZE`, `ChunkManager`, `GridUtils` |
| `TILE_SIZE` | 64 pixels | `ChunkManager.TILE_SIZE`, `GridUtils.TILE_SIZE` |
| `LOAD_RADIUS` | 3 chunks | `ChunkManager` |
| `UNLOAD_RADIUS` | 5 chunks | `ChunkManager` |
| `GENERATE_AHEAD` | 1 chunk | `ChunkManager` |
| `TICK_RATE` | 1.0 sec | `Game.TICK_RATE` |
| `DAY_LENGTH` | 600 sec | `Game.DAY_LENGTH` |
| `MAX_SAVE_SLOTS` | 10 | `SaveManager` |
| Player `BASE_MAX_POWER` | 100,000 J | `Player` |
| Player `BASE_SOLAR_GEN_RATE` | 50 W | `Player` |

---

## 6. Input Actions (defined in project.godot)

| Action | Key | Description |
|--------|-----|-------------|
| `move_left/right/up/down` | WASD / Arrow keys | Player movement |
| `action_build` | B | Toggle build menu |
| `action_mine` | LMB | Mine / interact |
| `action_interact` | E | Interact with building |
| `action_inventory` | I | Toggle inventory screen |
| `action_research` | T | Toggle research tree |
| `action_rotate` | R | Rotate build ghost |
| `action_cancel` | Escape | Cancel / pause |
| `zoom_in` | Mouse wheel up | Camera zoom in |
| `zoom_out` | Mouse wheel down | Camera zoom out |

---

## 7. Save File Format (JSON)

Save files live in `user://saves/slot_N.json` (N = 0..9).
Metadata in `user://saves/slot_N_meta.json`.

```json
{
  "seed": "IRONFORGE42",
  "game_time": 1234.5,
  "play_time_seconds": 600.0,
  "player": {
	"position_x": 128.0, "position_y": 64.0,
	"current_power": 80000.0,
	"inventory": {"iron_ore": 15, "coal": 5},
	"upgrades_applied": ["solar_panel_upgrade_1"]
  },
  "research": {
	"completed": ["manual_mining", "basic_belts"],
	"active_id": "electric_power",
	"progress": 0.45
  },
  "power": { "networks": {...} },
  "modified_chunks": [
	{ "cx": 0, "cy": 0, "buildings": {...}, ... }
  ],
  "revealed_chunks": [[0,0], [1,0], [-1,0], ...]
}
```

---

## 8. Adding New Content

### Add a new item:
Edit `GameData.ITEMS` in `autoloads/GameData.gd`:
```gdscript
"my_item": {
	"name": "My Item",
	"category": ItemCategory.COMPONENT,
	"stack_size": 50,
	"color": Color(0.8, 0.3, 0.1),
	"description": "What it does.",
},
```

### Add a new building:
1. Edit `GameData.BUILDINGS` to add the definition
2. Create `scripts/buildings/MyBuilding.gd` extending `Building`
3. Register it in `ChunkManager._get_building_script()` (map id → script)

### Add a new recipe:
Edit `GameData.RECIPES`:
```gdscript
"my_recipe": {
	"name": "My Recipe",
	"crafting_building": "assembler_mk1",
	"craft_time": 2.0,
	"input": [{"item": "iron_plate", "count": 2}],
	"output": [{"item": "my_item", "count": 1}],
},
```

### Add a new research node:
Edit `GameData.RESEARCH`:
```gdscript
"my_research": {
	"name": "My Technology",
	"description": "Unlocks ...",
	"cost": 100,
	"tier": 2,
	"prerequisites": ["basic_belts"],
	"unlocks_buildings": ["my_building"],
	"unlocks_recipes": ["my_recipe"],
	"position": Vector2(3.0, 1.5),  # Spider-web position
},
```

---

## 9. Building ID → Script Mapping

Buildings are identified by string IDs. When `ChunkManager` renders a chunk,
it needs to know which GDScript class to instantiate for each building_id.

This mapping should be maintained in `ChunkManager._get_building_script()`:

| Building IDs | Script |
|-------------|--------|
| `iron_miner`, `copper_miner`, `coal_miner`, `stone_miner`, `sand_miner`, `silver_miner`, `gold_miner` | `Miner.gd` |
| `belt_basic`, `belt_fast`, `belt_express` | `Belt.gd` |
| `inserter_basic`, `inserter_fast`, `inserter_filter`, `inserter_long` | `Inserter.gd` |
| `power_pole_small`, `power_pole_medium`, `power_substation` | `PowerPole.gd` |
| `stone_smelter`, `electric_smelter` | `Smelter.gd` |
| `assembler_mk1`, `assembler_mk2`, `assembler_mk3` | `Assembler.gd` |
| `chest_wood`, `chest_iron`, `chest_steel` | `Chest.gd` |
| `oil_driller` | `OilDriller.gd` |
| `forester` | `Forester.gd` |
| All others | `Building.gd` (base fallback) |

---

## 10. Fog of War

- `FogOfWar` is a `CanvasLayer` (layer = 3)
- Draws dark rectangles over all unrevealed chunks
- Chunks are revealed when player gets within `GENERATE_AHEAD` radius
- `EventBus.area_revealed(chunk_pos)` triggers chunk reveal
- `EventBus.player_moved(tile_pos)` updates visible area

---

## 11. Known Limitations / TODOs

- Fluid system (pipes, oil flow) is scaffolded but not fully implemented
- Splitter building logic not yet implemented
- Underground belts not yet implemented
- Nuclear reactor not yet implemented
- Building UI (right-click to open assembler recipe selector) needs a dedicated BuildingDetailUI
- BeltSystem inserter action (`_inserter_action`) needs ChunkManager integration
- Long-reach power wires are stub-drawn only; full wire routing between poles is a TODO
- Trees don't actually track individual growth timers yet (Forester simplified)
- Drones for tree collection are visual-only placeholders
- Multiplayer: not planned for initial release

---

## 12. Performance Guidelines

- **Chunks**: PackedByteArray for tile/resource data (no boxing overhead)
- **Tick system**: 1 Hz simulation, not every frame
- **Building nodes**: Only exist for rendered chunks (LOAD_RADIUS = 3)
- **FogOfWar**: Draws rects only for visible area, not entire world
- **ObjectPool**: Use for frequently spawned/despawned nodes (belt items, particles)
- **Thread limit**: MAX_GEN_TASKS = 4 for chunk generation
- **Avoid**: `get_tree().get_nodes_in_group()` every frame (cache references)
- **Avoid**: `find_child()` at runtime (use `@onready` in `_ready()`)
