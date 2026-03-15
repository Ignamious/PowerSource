## EventBus.gd
## ============================================================
## GLOBAL SIGNAL BUS (Singleton / Autoload)
## ============================================================
## This is the central communication hub for all game systems.
##
## WHY USE AN EVENT BUS?
## ---------------------
## In a complex game, systems need to talk to each other.
## Without an event bus you'd need direct references everywhere,
## creating tight coupling (System A knows about System B).
## With an event bus, systems just emit/listen to signals without
## knowing who else is involved. This makes the code much easier
## to modify, test, and extend.
##
## HOW TO USE:
## -----------
## EMIT:   EventBus.building_placed.emit(building_data, tile_pos)
## LISTEN: EventBus.building_placed.connect(_on_building_placed)
##
## NOTE: All signal names use snake_case and are grouped by system.
## ============================================================

extends Node

# ─────────────────────────────────────────────
# GAME FLOW SIGNALS
# ─────────────────────────────────────────────

## Emitted when a new game is started with the given seed and config
signal game_started(seed: String, config: Dictionary)

## Emitted when an existing save is loaded
signal game_loaded(save_slot: int)

## Emitted when the game is saved
signal game_saved(save_slot: int)

## Emitted when the game is paused or unpaused
signal game_paused(is_paused: bool)

## Emitted when the game requests to return to the main menu
signal return_to_menu_requested()

# ─────────────────────────────────────────────
# PLAYER SIGNALS
# ─────────────────────────────────────────────

## Emitted every time the player moves to a new tile position
signal player_moved(new_tile_pos: Vector2i)

## Emitted when the player's power level changes (0.0 - 1.0)
signal player_power_changed(current_power: float, max_power: float)

## Emitted when the player's inventory changes
signal player_inventory_changed(inventory: Dictionary)

## Emitted when hotbar visible count or slot mapping changes (HUD rebuilds)
signal hotbar_config_changed()

## Emitted when the player levels up or gains an upgrade
signal player_upgraded(upgrade_id: String)

## Emitted when the player dies (power = 0)
signal player_died()

## Emitted when the player respawns
signal player_respawned(position: Vector2)

# ─────────────────────────────────────────────
# BUILDING SIGNALS
# ─────────────────────────────────────────────

## Emitted when a building is successfully placed in the world
## building_id: String key from GameData.BUILDINGS
## tile_pos: The top-left tile position of the building
signal building_placed(building_id: String, tile_pos: Vector2i)

## Emitted when a building is removed/deconstructed
signal building_removed(building_id: String, tile_pos: Vector2i)

## Emitted by Building.gd after the player holds RMB for DECON_TIME seconds.
## Game.gd handles the actual removal + item return.
signal deconstruct_building_requested(tile_pos: Vector2i)

## Emitted when a building's internal state changes (for UI updates)
signal building_state_changed(tile_pos: Vector2i, state: Dictionary)

## Emitted when a building's inventory changes
signal building_inventory_changed(tile_pos: Vector2i, inventory: Dictionary)

## Emitted when a building runs out of power
signal building_power_lost(tile_pos: Vector2i)

## Emitted when a building regains power
signal building_power_restored(tile_pos: Vector2i)

# ─────────────────────────────────────────────
# RESOURCE / WORLD SIGNALS
# ─────────────────────────────────────────────

## Emitted when a resource deposit's amount changes
signal resource_depleted(tile_pos: Vector2i, resource_id: String)

## Emitted when a resource deposit is fully exhausted
signal resource_exhausted(tile_pos: Vector2i, resource_id: String)

## Emitted when water level in an area changes (rain, consumption)
signal water_level_changed(chunk_pos: Vector2i, new_level: float)

## Emitted when a tree grows to a new stage
signal tree_grew(tile_pos: Vector2i, stage: int)

## Emitted when rain occurs in an area
signal rain_event(chunk_pos: Vector2i, intensity: float)

# ─────────────────────────────────────────────
# CHUNK / WORLD GENERATION SIGNALS
# ─────────────────────────────────────────────

## Emitted when a chunk finishes generating (from worker thread)
signal chunk_generated(chunk_pos: Vector2i)

## Emitted when a chunk is loaded into the scene tree
signal chunk_loaded(chunk_pos: Vector2i)

## Emitted when a chunk is unloaded from the scene tree (but kept in cache)
signal chunk_unloaded(chunk_pos: Vector2i)

# ─────────────────────────────────────────────
# POWER SYSTEM SIGNALS
# ─────────────────────────────────────────────

## Emitted when a power network's total supply/demand changes
signal power_network_changed(network_id: int, supply: float, demand: float)

## Emitted when a power pole connects to another pole
signal power_pole_connected(pole_a_pos: Vector2i, pole_b_pos: Vector2i)

## Emitted when a battery bank's charge changes
signal battery_charge_changed(tile_pos: Vector2i, charge: float, capacity: float)

# ─────────────────────────────────────────────
# RESEARCH SIGNALS
# ─────────────────────────────────────────────

## Emitted when research on a specific node begins
signal research_started(research_id: String)

## Emitted each tick while research is in progress (for progress bar UI)
signal research_progress(research_id: String, progress: float)

## Emitted when a research node is completed
signal research_completed(research_id: String)

## Emitted when a new research node becomes available (prerequisites met)
signal research_unlocked(research_id: String)

# ─────────────────────────────────────────────
# BELT / LOGISTICS SIGNALS
# ─────────────────────────────────────────────

## Emitted when an item is picked up by an inserter
signal item_picked_up(item_id: String, from_pos: Vector2i)

## Emitted when an item is placed by an inserter
signal item_placed(item_id: String, to_pos: Vector2i)

## Emitted when a belt segment becomes jammed (full)
signal belt_jammed(tile_pos: Vector2i)

## Emitted when a jammed belt clears
signal belt_cleared(tile_pos: Vector2i)

# ─────────────────────────────────────────────
# UI SIGNALS
# ─────────────────────────────────────────────

## Emitted to request opening a building's info panel
signal open_building_ui(tile_pos: Vector2i)

## Emitted to close any open building UI
signal close_building_ui()

## Emitted when the player opens/closes the build menu
signal build_menu_toggled(is_open: bool)

## Emitted to show a notification/toast message to the player
## duration_sec: how long to show it (default 3 seconds)
signal show_notification(message: String, type: String, duration_sec: float)

## Emitted when research UI requests to focus on a specific node
signal research_ui_focus(research_id: String)

## Emitted when a UI panel opens/closes and should block world input
signal ui_blocking_input(is_blocked: bool)

## Emitted when the hand-crafting queue changes (item added, progressed, or completed)
signal craft_queue_changed(queue: Array)

## Emitted by HUD craft queue panel when player right-clicks an entry
signal craft_cancel_requested(idx: int)

## Request to open the Character window (equipment + stats)
signal open_character_ui()

# ─────────────────────────────────────────────
# FOG OF WAR SIGNALS
# ─────────────────────────────────────────────

## Emitted when a new area is revealed (fog cleared)
signal area_revealed(chunk_pos: Vector2i)

## Emitted each simulation tick by radar buildings with the list of
## chunk positions currently within radar coverage.  FogOfWar listens
## to this to keep those chunks in the LIVE visibility state.
signal radar_coverage_updated(covered_chunks: Array)

# ─────────────────────────────────────────────
# MOD SIGNALS
# ─────────────────────────────────────────────

## Emitted when all mods have finished loading
signal mods_loaded(mod_count: int)

## Emitted if a mod fails to load
signal mod_load_failed(mod_id: String, error: String)
