## Game.gd
## ============================================================
## MAIN GAME SCENE CONTROLLER
## ============================================================
## The root node of the actual gameplay.
## Initializes all game systems and connects them together.
##
## SCENE STRUCTURE:
##   Game (Node2D)
##   ├─ Camera2D          <- Follows player, handles zoom
##   ├─ WorldRoot (Node2D)
##   │   └─ ChunkManager  <- Handles chunk loading/rendering
##   ├─ Player            <- The player character
##   ├─ PowerSystem       <- Manages electricity networks
##   ├─ ResearchSystem    <- Manages research progress
##   ├─ FogOfWar          <- Manages visibility (CanvasLayer 3)
##   ├─ CraftingSystem    <- Handles recipes and crafting
##   ├─ BeltSystem        <- Manages item belt simulation
##   └─ UILayer (CanvasLayer 5)
##       ├─ HUD             <- Main HUD (power bar, hotbar, time)
##       ├─ BuildMenu       <- Building placement menu (B key)
##       ├─ InventoryUI     <- Player inventory + crafting (I key)
##       ├─ ResearchTreeUI  <- Research spider-web viewer (T key)
##       └─ Notifications   <- Toast notification area
##
## SETUP FLOW:
##   1. Main.gd calls go_to("game", {seed:..., new_game:true})
##   2. Game.gd.setup() is called with those params
##   3. If new_game: initialize all systems fresh
##   4. If not new_game: load from save slot
## ============================================================

class_name GameScene
extends Node2D

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## How many seconds between simulation ticks
## (buildings produce/consume items and power this often)
const TICK_RATE := 1.0 / 120.0  # 120 sim ticks per second for belts/power/buildings
## Ticks per second (for hand-craft finish_tick = start_tick + craft_time * TICKS_PER_SECOND)
const TICKS_PER_SECOND: int = 120
## Hand-craft check interval (10/s) so progress bar updates smoothly
const CRAFT_CHECK_INTERVAL := 0.1
const AUTOSAVE_CHECK_INTERVAL := 30.0  # Check autosave every 30 seconds

# ─────────────────────────────────────────────
# CHILD NODE REFERENCES
# (set in _ready after scene loads)
# ─────────────────────────────────────────────

@onready var camera: Camera2D = $Camera2D
@onready var world_root: Node2D = $WorldRoot
@onready var chunk_manager: ChunkManager = $WorldRoot/ChunkManager
@onready var player: Node2D = $Player
@onready var power_system = $PowerSystem
@onready var research_system = $ResearchSystem
@onready var fog_of_war = $FogOfWar
@onready var crafting_system = $CraftingSystem
@onready var belt_system = $BeltSystem
@onready var tree_system: TreeSystem = $WorldRoot/TreeSystem
@onready var ui_layer: CanvasLayer = $UILayer
@onready var hud = $UILayer/HUD
@onready var inventory_ui = $UILayer/InventoryUI
@onready var research_tree_ui = $UILayer/ResearchTreeUI
@onready var notifications = $UILayer/Notifications
@onready var pause_menu: PauseMenu = $UILayer/PauseMenuUI
@onready var world_map: WorldMap = $UILayer/WorldMapUI

## CharacterUI is created programmatically
var character_ui = null

## BuildingUI is scene-instanced; added in _wire_ui if not in tree
var building_ui: BuildingUI = null
const BUILDING_UI_SCENE := preload("res://scenes/ui/BuildingUI.tscn")

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Current game seed
var _seed: String = ""

## World generation config (moisture, resource_spacing, richness, preset)
var _world_config: Dictionary = {}

## Whether this is a new game or a loaded save
var _is_new_game: bool = true

## Save key for loaded game (e.g. "Auto_Save_3" or "MySave"); empty if new game.
var _save_key: String = ""

## Total play time in this session (seconds)
var _session_play_time: float = 0.0

## Total play time across all sessions
var _total_play_time: float = 0.0

## Tick accumulator
var _tick_timer: float = 0.0

## Global sim tick counter (64-bit); hand-craft finish_tick = start_tick + craft_time * TICKS_PER_SECOND
var _sim_tick_count: int = 0

## Timer for 10/s hand-craft check
var _craft_check_timer: float = 0.0

## Autosave timer
var _autosave_timer: float = 0.0

## Is the game paused? (always false in multiplayer)
var _paused: bool = false

## Is this a multiplayer session? Pause menu shows but simulation doesn't stop.
var _is_multiplayer: bool = false

## Current game time (seconds since world creation)
var _game_time: float = 0.0

## Day length in real seconds
const DAY_LENGTH := 600.0  # 10 minutes = 1 game day

# ─────────────────────────────────────────────
# SIMULATION THREADS
# ─────────────────────────────────────────────

var _power_thread: Thread = null
var _belt_thread: Thread = null
var _building_thread: Thread = null
var _threads_running: bool = false

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	# Connect global signals
	EventBus.return_to_menu_requested.connect(_on_return_to_menu)
	EventBus.building_placed.connect(_on_building_placed)
	EventBus.player_moved.connect(_on_player_moved)
	EventBus.game_paused.connect(_on_pause_changed)
	EventBus.deconstruct_building_requested.connect(_on_deconstruct_building)

	print("Game: Scene ready.")

## Called by Main.gd with parameters from the screen transition
func setup(params: Dictionary) -> void:
	_seed = params.get("seed", "DEFAULT")
	_world_config = params.get("world_config", {})
	_is_new_game = params.get("new_game", true)
	_save_key = params.get("save_key", "")
	_is_multiplayer = params.get("is_multiplayer", false)
	var pregenerated: Array = params.get("pregenerated_chunks", [])

	if _is_new_game:
		_start_new_game(pregenerated)
	else:
		_load_saved_game(_save_key)

func _process(delta: float) -> void:
	if _paused:
		return

	_game_time += delta
	_session_play_time += delta

	# Hand-crafting: 10/s check if current_tick >= finish_tick (tick-based)
	_craft_check_timer += delta
	if _craft_check_timer >= CRAFT_CHECK_INTERVAL:
		_craft_check_timer -= CRAFT_CHECK_INTERVAL
		if crafting_system:
			crafting_system.process_crafting(_sim_tick_count, TICKS_PER_SECOND)
	if crafting_system:
		crafting_system.emit_craft_queue_ui(_sim_tick_count, TICKS_PER_SECOND)

	# Autosave check
	if Settings.gameplay_autosave_interval > 0:
		_autosave_timer += delta
		if _autosave_timer >= AUTOSAVE_CHECK_INTERVAL:
			_autosave_timer = 0.0
			_check_autosave()

	if player:
		camera.position = player.position

func _exit_tree() -> void:
	_stop_sim_threads()

# ─────────────────────────────────────────────
# GAME INITIALIZATION
# ─────────────────────────────────────────────

func _start_new_game(pregenerated_chunks: Array = []) -> void:
	print("Game: Starting new game with seed '%s'" % _seed)

	fog_of_war.initialize(Vector2i.ZERO)
	chunk_manager.initialize(_seed, _world_config)

	# Inject pre-generated chunks from the loading screen
	if not pregenerated_chunks.is_empty():
		chunk_manager.inject_pregenerated(pregenerated_chunks)

	if player:
		player.position = Vector2.ZERO
		player.initialize_new()

	power_system.initialize()
	research_system.initialize_new()
	crafting_system.initialize()
	belt_system.initialize()
	chunk_manager.on_player_moved(Vector2i.ZERO)

	# Give player some starting items
	_give_starter_items()

	# Wire up UI references so they can talk to game systems
	_wire_ui()

	EventBus.game_started.emit(_seed, {})
	EventBus.show_notification.emit("New world created! Seed: %s" % _seed, "info", 4.0)

func _load_saved_game(save_key: String) -> void:
	_stop_sim_threads()
	print("Game: Loading save '%s'" % save_key)

	var save_data := SaveManager.load_game(save_key)
	if save_data.is_empty():
		push_error("Game: Failed to load save '%s', starting new game instead." % save_key)
		_seed = "DEFAULT"
		_start_new_game()
		return

	_seed = save_data.get("seed", "DEFAULT")
	_world_config = save_data.get("world_config", {})
	_game_time = save_data.get("game_time", 0.0)
	_total_play_time = save_data.get("play_time_seconds", 0.0)
	_sim_tick_count = save_data.get("sim_tick_count", int(_game_time * float(TICKS_PER_SECOND)))

	# Initialize world
	chunk_manager.initialize(_seed, _world_config)
	chunk_manager.deserialize_chunks(save_data.get("modified_chunks", []))

	# Initialise fog before restore_revealed_set so area_revealed signals are received
	fog_of_war.initialize()
	fog_of_war.restore_vis_state_data(save_data.get("fog_vis", []))

	chunk_manager.restore_revealed_set(save_data.get("revealed_chunks", []))

	# Restore player
	if player:
		player.from_save_data(save_data.get("player", {}))

	# Restore systems
	research_system.from_save_data(save_data.get("research", {}))
	power_system.from_save_data(save_data.get("power", {}))
	crafting_system.initialize()

	# Move to player's saved position
	chunk_manager.on_player_moved(Vector2i(
		int(player.position.x / ChunkManager.TILE_SIZE),
		int(player.position.y / ChunkManager.TILE_SIZE)
	))
	# Re-apply fog live range for the player's restored position
	fog_of_war.set_player_tile(Vector2i(
		int(player.position.x / ChunkManager.TILE_SIZE),
		int(player.position.y / ChunkManager.TILE_SIZE)
	))

	# Wire up UI references so they can talk to game systems
	_wire_ui()

	# Restore hand-craft queue after set_player so CraftingSystem can run
	if crafting_system and crafting_system.has_method("from_save_data"):
		crafting_system.from_save_data(save_data.get("craft_queue", []))

	EventBus.game_loaded.emit(0)

func _wire_ui() -> void:
	## Connect UI panels to game systems so they can read/write game state.
	## Called once after a new game starts or a save is loaded.

	## Give the player a reference to the chunk manager so it can mine and
	## place buildings without going through Game as an intermediary.
	if player and player.has_method("set_chunk_manager"):
		player.set_chunk_manager(chunk_manager)

	## Give CraftingSystem its required references
	if crafting_system:
		if crafting_system.has_method("set_player"):
			crafting_system.set_player(player as Player)
		if crafting_system.has_method("set_research_system"):
			crafting_system.set_research_system(research_system)

	## Give InventoryUI access to player and crafting system
	if inventory_ui and inventory_ui.has_method("set_references"):
		inventory_ui.set_references(player as Player, crafting_system)

	## Give ResearchTreeUI access to research system
	if research_tree_ui and research_tree_ui.has_method("set_research_system"):
		research_tree_ui.set_research_system(research_system)

	## Give HUD access to the game node for time display
	if hud and hud.has_method("set_game_reference"):
		hud.set_game_reference(self)

	## Wire minimap to player and world data
	if hud and hud.has_method("set_minimap_refs"):
		hud.set_minimap_refs(player, chunk_manager)

	## Set up the pause menu with game reference and multiplayer mode
	if pause_menu:
		pause_menu.setup(self, _is_multiplayer)

	## Set up the world map overlay
	if world_map:
		world_map.setup(self)

	## Create BuildingUI from scene and add to UI layer (done once)
	if building_ui == null:
		building_ui = BUILDING_UI_SCENE.instantiate() as BuildingUI
		ui_layer.add_child(building_ui)
	building_ui.set_references(player as Player, chunk_manager)

	## Wire belt system to chunk manager for inserter item movement
	if belt_system and belt_system.has_method("set_chunk_manager"):
		belt_system.set_chunk_manager(chunk_manager)

	if tree_system:
		tree_system.set_chunk_manager(chunk_manager)

	## Create CharacterUI and add it to the UI layer (done once)
	if character_ui == null:
		var CharacterUIScript = load("res://scripts/ui/CharacterUI.gd")
		character_ui = CharacterUIScript.new()
		ui_layer.add_child(character_ui)
	character_ui.set_player(player as Player)

	## Connect research completion signal to update UI.
	## The signal lives on EventBus, not on research_system directly.
	if not EventBus.is_connected("research_completed",
			Callable(self, "_on_research_completed")):
		EventBus.research_completed.connect(_on_research_completed)

	_start_sim_threads()

func _on_research_completed(research_id: String) -> void:
	## Refresh research tree UI when research completes
	if research_tree_ui and research_tree_ui.has_method("refresh"):
		research_tree_ui.refresh()
	## Notify the player (build tab will auto-update on next open)
	EventBus.show_notification.emit("Research complete: %s" % research_id, "success", 3.0)

func _give_starter_items() -> void:
	## Give new players some starting resources so they can begin
	if player and player.has_method("add_to_inventory"):
		player.add_to_inventory("wood_log", 20)
		player.add_to_inventory("stone", 10)
		player.add_to_inventory("coal", 5)
		player.add_to_inventory("iron_ore", 10)
		player.add_to_inventory("basic_drill", 1)
		# player.add_to_inventory("axe", 1)
		player.add_to_inventory("", 2)

# ─────────────────────────────────────────────
# SIMULATION TICK
# ─────────────────────────────────────────────

## Start the three simulation threads (power, belt, building).
## Each thread runs at TICK_RATE independently, sharing GameData.sim_mutex.
func _start_sim_threads() -> void:
	if _threads_running:
		return
	_threads_running = true

	_power_thread = Thread.new()
	_power_thread.start(_power_thread_loop)

	_belt_thread = Thread.new()
	_belt_thread.start(_belt_thread_loop)

	_building_thread = Thread.new()
	_building_thread.start(_building_thread_loop)

	print("Game: Simulation threads started (power, belt, building @ %d Hz)." % TICKS_PER_SECOND)

## Gracefully stop all simulation threads.
func _stop_sim_threads() -> void:
	if not _threads_running:
		return
	_threads_running = false
	if _power_thread:
		_power_thread.wait_to_finish()
		_power_thread = null
	if _belt_thread:
		_belt_thread.wait_to_finish()
		_belt_thread = null
	if _building_thread:
		_building_thread.wait_to_finish()
		_building_thread = null
	print("Game: Simulation threads stopped.")

# ── Thread loops ──

func _power_thread_loop() -> void:
	var tick_us := int(TICK_RATE * 1_000_000.0)
	while _threads_running:
		if _paused:
			OS.delay_usec(10_000)
			continue
		var t0 := Time.get_ticks_usec()
		GameData.sim_mutex.lock()
		var day_frac := fmod(_game_time, DAY_LENGTH) / DAY_LENGTH
		var sun := _calculate_sun_intensity(day_frac)
		if power_system:
			power_system.tick(TICK_RATE, sun)
		GameData.sim_mutex.unlock()
		var elapsed := int(Time.get_ticks_usec() - t0)
		var sleep_us := tick_us - elapsed
		if sleep_us > 100:
			OS.delay_usec(sleep_us)

func _belt_thread_loop() -> void:
	var tick_us := int(TICK_RATE * 1_000_000.0)
	while _threads_running:
		if _paused:
			OS.delay_usec(10_000)
			continue
		var t0 := Time.get_ticks_usec()
		GameData.sim_mutex.lock()
		if belt_system:
			belt_system.tick(TICK_RATE)
		GameData.sim_mutex.unlock()
		var elapsed := int(Time.get_ticks_usec() - t0)
		var sleep_us := tick_us - elapsed
		if sleep_us > 100:
			OS.delay_usec(sleep_us)

func _building_thread_loop() -> void:
	var tick_us := int(TICK_RATE * 1_000_000.0)
	while _threads_running:
		if _paused:
			OS.delay_usec(10_000)
			continue
		var t0 := Time.get_ticks_usec()
		GameData.sim_mutex.lock()
		_sim_tick_count += 1
		for chunk_pos in chunk_manager._chunks:
			var chunk: Chunk = chunk_manager._chunks[chunk_pos]
			if not chunk.is_generated:
				continue
			_tick_chunk_buildings(chunk, TICK_RATE)
		GameData.sim_mutex.unlock()
		var elapsed := int(Time.get_ticks_usec() - t0)
		var sleep_us := tick_us - elapsed
		if sleep_us > 100:
			OS.delay_usec(sleep_us)

## Calculate solar power intensity based on time of day (0.0 - 1.0)
func _calculate_sun_intensity(day_fraction: float) -> float:
	# Sun rises at 0.25, peaks at 0.5, sets at 0.75
	if day_fraction < 0.25 or day_fraction > 0.75:
		return 0.0
	# Sine curve for smooth rise/set
	return sin((day_fraction - 0.25) / 0.5 * PI)

## Tick all buildings in a chunk
func _tick_chunk_buildings(chunk: Chunk, delta: float) -> void:
	for building_offset in chunk.placed_buildings:
		var bstate: Dictionary = chunk.placed_buildings[building_offset]
		_tick_building(chunk, bstate, delta)

## Tick an individual building
func _tick_building(chunk: Chunk, bstate: Dictionary, delta: float) -> void:
	var building_id: String = bstate.get("building_id", "")
	var bdef: Dictionary = GameData.get_building(building_id)

	if bdef.is_empty():
		return

	# Skip buildings still under construction
	if bstate.get("under_construction", false):
		return

	# ── Power check ──────────────────────────────────────────────────────────
	# Buildings with "cell_powered": true draw energy from cells in their
	# inventory_cells array. Each cell is a dict with current_energy/max_energy.
	var power_req: float = bdef.get("power_req", 0.0)
	if power_req > 0 and bdef.get("cell_powered", false):
		# Charge battery from cells each tick
		_charge_battery_from_cells(bstate, bdef, delta)
		var stored: float = bstate.get("cell_energy_stored", 0.0)
		# Not enough energy → inactive this tick
		if stored < power_req * delta:
			bstate["active"] = false
			return
		# Drain the energy for this tick
		bstate["cell_energy_stored"] = stored - power_req * delta

	bstate["active"] = true

	# Handle mining buildings (generic miners use "is_miner" flag;
	# resource-specific miners used "produces"+"requires_ore" — kept as fallback)
	if bdef.get("is_miner", false) or (bdef.has("produces") and bdef.has("requires_ore")):
		_tick_miner(chunk, bstate, bdef, delta)

	# Handle cell charger buildings (wind generator, solar charger, etc.)
	elif bdef.get("is_charger", false):
		_tick_charger(chunk, bstate, bdef, delta)
		## Drone transport (runs after charger so cells are ready to pick up)
		if bdef.get("drone_count", 0) > 0:
			_tick_drone(chunk, bstate, bdef, delta)

	# Handle radar buildings
	elif bdef.get("is_radar", false):
		_tick_radar(chunk, bstate, bdef, delta)

	# Handle smelter buildings (stone or electric)
	elif bdef.has("smelting_speed"):
		_tick_smelter(chunk, bstate, bdef, delta)

	# Handle assembler buildings (recipe-based crafting)
	elif building_id in ["assembler_mk1", "assembler_mk2", "assembler_mk3"]:
		_tick_assembler(chunk, bstate, bdef, delta)

## Tick an assembler building. Advances craft_progress; when >= 1.0 consumes inputs and produces outputs via CraftingSystem.
func _tick_assembler(_chunk: Chunk, bstate: Dictionary, bdef: Dictionary, delta: float) -> void:
	var recipe_id: String = bstate.get("recipe_id", "")
	if recipe_id.is_empty():
		bstate["active"] = false
		return
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty():
		bstate["active"] = false
		return
	if not crafting_system.can_building_run_recipe(bstate, recipe_id):
		bstate["active"] = false
		bstate["craft_progress"] = 0.0
		return
	var craft_time: float = float(recipe.get("time", 1.0))
	var speed: float = float(bdef.get("craft_speed", 0.5))
	var progress: float = bstate.get("craft_progress", 0.0) + delta * speed / craft_time
	if progress < 1.0:
		bstate["craft_progress"] = progress
		return
	# Complete one craft
	if crafting_system.execute_building_recipe(bstate, recipe_id):
		bstate["craft_progress"] = 0.0
		bstate["active"] = true
	else:
		bstate["craft_progress"] = 0.0
		bstate["active"] = false

## Tick a miner building.
## Uses a mine_progress accumulator (0.0–1.0) so fractional mining speeds
## (e.g. 0.5 ore/sec) work correctly without int-truncation to 0.
func _tick_miner(chunk: Chunk, bstate: Dictionary, bdef: Dictionary, delta: float) -> void:
	var lx: int = bstate["local_x"]
	var ly: int = bstate["local_y"]

	## Apply depth modifier — deeper deposits mine slower
	## depth=1 (surface) → no penalty; depth=2 → half speed; etc.
	var depth: int = chunk.get_resource_depth(lx, ly)
	## Accumulate progress this tick
	var speed: float = bdef.get("mining_speed", 0.5) / float(maxi(1, depth))
	var progress: float = bstate.get("mine_progress", 0.0) + speed * delta

	## Not ready to produce yet
	if progress < 1.0:
		bstate["mine_progress"] = progress
		return

	## Ready — deplete exactly one unit from the resource deposit
	var depleted: int = chunk.deplete_resource(lx, ly, 1)
	if depleted <= 0:
		bstate["active"] = false
		bstate["mine_progress"] = 0.0
		return

	## Carry the remainder forward so fast drills can produce multiple per tick
	bstate["mine_progress"] = progress - 1.0

	## Add to output inventory.
	## Generic miners write "produces" to bstate at placement time (Miner.gd).
	## Legacy resource-specific miners stored it in the building definition.
	var produces: String = bstate.get("produces", bdef.get("produces", ""))
	if produces != "":
		var out_inv: Dictionary = bstate.get("inventory_out", {})
		out_inv[produces] = out_inv.get(produces, 0) + depleted
		bstate["inventory_out"] = out_inv


## ── Radar Buildings ──────────────────────────────────────────────────────────

## Tick a radar building. Calculates covered chunks and emits radar_coverage_updated.
## Called from _tick_building for buildings with "is_radar": true.
func _tick_radar(chunk: Chunk, bstate: Dictionary, bdef: Dictionary, delta: float) -> void:
	var radar_type: String = bdef.get("radar_type", "omni")
	var base_range: int = bdef.get("radar_range", 30)
	var building_id: String = bstate.get("building_id", "")

	## World tile position of the radar's origin tile (derived from chunk + local coords)
	var wx: int = chunk.chunk_x * Chunk.SIZE + bstate.get("local_x", 0)
	var wy: int = chunk.chunk_y * Chunk.SIZE + bstate.get("local_y", 0)

	var covered: Array[Vector2i] = []

	if radar_type == "cone":
		## Advance rotation angle
		var rpm: float = _get_effective_radar_rpm(bdef, building_id)
		var rad_per_tick: float = rpm * TAU / 60.0 * delta
		var angle: float = fmod(bstate.get("radar_angle", 0.0) + rad_per_tick, TAU)
		bstate["radar_angle"] = angle
		var fov_rad: float = deg_to_rad(bdef.get("radar_fov", 45.0))
		covered = _radar_cone_chunks(wx, wy, angle, fov_rad, base_range)
		## Dual-camera upgrade for observation_camera
		if building_id == "observation_camera" 				and research_system != null 				and research_system.is_completed("obs_cam_dual"):
			var opp_angle: float = fmod(angle + PI, TAU)
			var opp_covered: Array[Vector2i] = _radar_cone_chunks(wx, wy, opp_angle, fov_rad, base_range)
			for cp: Vector2i in opp_covered:
				if cp not in covered:
					covered.append(cp)
	else:
		## Omni radar — all chunks within range
		var eff_range: int = _get_effective_radar_range(bdef, building_id)
		covered = _radar_omni_chunks(wx, wy, eff_range)

	EventBus.call_deferred("emit_signal", "radar_coverage_updated", covered)
	chunk.is_dirty = true

## Get the effective RPM for a cone radar, applying completed research upgrades.
func _get_effective_radar_rpm(bdef: Dictionary, building_id: String) -> float:
	var rpm: float = bdef.get("radar_rpm", 2.0)
	if research_system == null:
		return rpm
	if building_id == "observation_camera":
		if research_system.is_completed("obs_cam_rpm_1"): rpm += 1.0
		if research_system.is_completed("obs_cam_rpm_2"): rpm += 1.0
		if research_system.is_completed("obs_cam_rpm_3"): rpm += 1.0
	elif building_id == "small_radar":
		if research_system.is_completed("small_radar_rpm_1"): rpm += 2.0
		if research_system.is_completed("small_radar_rpm_2"): rpm += 2.0
		if research_system.is_completed("small_radar_rpm_3"): rpm += 2.0
		if research_system.is_completed("small_radar_rpm_4"): rpm += 2.0
	return rpm

## Get the effective power_req for a radar after efficiency upgrades.
func _get_effective_radar_range(bdef: Dictionary, building_id: String) -> int:
	## (Range upgrades not currently in the research tree, but extensible here)
	return bdef.get("radar_range", 30)

## Calculate chunks covered by a cone radar.
func _radar_cone_chunks(
		wx: int, wy: int,
		angle: float, fov_half: float,
		range_tiles: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var chunk_x: int = floori(float(wx) / 32.0)
	var chunk_y: int = floori(float(wy) / 32.0)
	var chunk_range: int = ceili(float(range_tiles) / 32.0) + 1
	for dy: int in range(-chunk_range, chunk_range + 1):
		for dx: int in range(-chunk_range, chunk_range + 1):
			var cp := Vector2i(chunk_x + dx, chunk_y + dy)
			## Check distance from radar to chunk center (in tiles)
			var ccx: float = float(cp.x) * 32.0 + 16.0
			var ccy: float = float(cp.y) * 32.0 + 16.0
			var to_x: float = ccx - float(wx)
			var to_y: float = ccy - float(wy)
			var dist: float = sqrt(to_x * to_x + to_y * to_y)
			if dist > float(range_tiles):
				continue
			## Check angular difference
			var chunk_angle: float = atan2(to_y, to_x)
			var diff: float = abs(wrapf(chunk_angle - angle, -PI, PI))
			if diff <= fov_half * 0.5:
				result.append(cp)
	return result

## Calculate chunks covered by an omni radar.
func _radar_omni_chunks(wx: int, wy: int, range_tiles: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var chunk_x: int = floori(float(wx) / 32.0)
	var chunk_y: int = floori(float(wy) / 32.0)
	var chunk_range: int = ceili(float(range_tiles) / 32.0) + 1
	for dy: int in range(-chunk_range, chunk_range + 1):
		for dx: int in range(-chunk_range, chunk_range + 1):
			var cp := Vector2i(chunk_x + dx, chunk_y + dy)
			var ccx: float = float(cp.x) * 32.0 + 16.0
			var ccy: float = float(cp.y) * 32.0 + 16.0
			var to_x: float = ccx - float(wx)
			var to_y: float = ccy - float(wy)
			var dist: float = sqrt(to_x * to_x + to_y * to_y)
			if dist <= float(range_tiles):
				result.append(cp)
	return result

## Per-cell max discharge rates in watts (joules per second)
const CELL_DISCHARGE_RATES: Dictionary = {
	"mini_power_cell":   1000.0,
	"small_power_cell":  3000.0,
	"medium_power_cell": 10000.0,
}
## ── Drone Transport ──────────────────────────────────────────────────────────

## Drone battery discharge / recharge rate during flight and docking (watts)
const DRONE_DISCHARGE_W := 1000.0
## Power cell item IDs (priority order for pickup); cells are rechargeable batteries
const DRONE_CELL_IDS: Array = ["mini_power_cell", "small_power_cell", "medium_power_cell"]

## Tick the drone transport system for a building with drone_count > 0.
## Called from _tick_building after _tick_charger so output cells are ready.
##
## bstate drone fields:
##   drone_holding  : String  — item ID carried ("" = empty-handed)
##   drone_target   : Dict    — {"x":int, "y":int} world tile of destination
##   drone_going    : bool    — true = flying to dest, false = returning home
##   drone_progress : float   — 0.0..1.0 progress of current leg
##   drone_battery  : float   — remaining joules (recharged when docked)
func _tick_drone(chunk: Chunk, bstate: Dictionary, bdef: Dictionary, delta: float) -> void:
	var battery_max: float  = bdef.get("drone_battery", 10_000.0)
	var drone_speed: float  = bdef.get("drone_speed", 3.0)   ## tiles/second

	var drone_holding: String  = bstate.get("drone_holding", "")
	var drone_going: bool      = bstate.get("drone_going", false)
	var drone_progress: float  = bstate.get("drone_progress", 0.0)
	var drone_battery: float   = bstate.get("drone_battery", battery_max)

	## Source world tile position
	var src_wx: int = chunk.chunk_x * Chunk.SIZE + bstate.get("local_x", 0)
	var src_wy: int = chunk.chunk_y * Chunk.SIZE + bstate.get("local_y", 0)

	## Drone target ({"x":int, "y":int}; empty dict = no target)
	var target_dict: Dictionary = bstate.get("drone_target", {})
	var has_target: bool = target_dict.has("x") and target_dict.has("y")

	## ── Idle / no target ────────────────────────────────────────────────────
	if not has_target and drone_holding == "" and not drone_going:
		## Recharge battery at docking rate
		drone_battery = minf(drone_battery + DRONE_DISCHARGE_W * delta, battery_max)
		bstate["drone_battery"] = drone_battery
		return

	var tx: int = target_dict.get("x", src_wx) if has_target else src_wx
	var ty: int = target_dict.get("y", src_wy) if has_target else src_wy
	var diff_x: float = float(tx - src_wx)
	var diff_y: float = float(ty - src_wy)
	var dist_tiles: float = maxf(1.0, sqrt(diff_x * diff_x + diff_y * diff_y))

	## ── Ready to depart: pick up a charged cell ──────────────────────────────
	if drone_holding == "" and not drone_going and has_target:
		## Check if the target building actually needs a delivery (battery below threshold)
		var needs_delivery: bool = true
		var dest_chunk_check = chunk_manager.get_chunk_at_world(tx, ty)
		if dest_chunk_check != null:
			var local_check := dest_chunk_check.world_to_local(tx, ty)
			if local_check.x >= 0:
				var dest_bs: Dictionary = dest_chunk_check.get_building_at(local_check.x, local_check.y)
				if not dest_bs.is_empty():
					var dest_bdef_chk: Dictionary = GameData.get_building(dest_bs.get("building_id", ""))
					var threshold: float = dest_bs.get("drone_charge_threshold", 0.8)
					var pwr_req: float = dest_bdef_chk.get("power_req", 1.0)
					var bat_max: float = dest_bdef_chk.get("battery_capacity", pwr_req * 30.0)
					var bat_now: float = dest_bs.get("cell_energy_stored", 0.0)
					## Also check if there's an empty or depleted slot to receive a cell
					var dest_bdef2: Dictionary = dest_bdef_chk
					var dest_slots_chk: Array = _get_cell_slots(dest_bs, dest_bdef2)
					var has_empty_slot: bool = false
					for _sc in dest_slots_chk:
						if _sc == null:
							has_empty_slot = true
							break
					needs_delivery = has_empty_slot and (bat_max <= 0.0 or (bat_now / bat_max) < threshold)

		if not needs_delivery:
			## Building battery is fine — recharge drone battery while docked
			drone_battery = minf(drone_battery + DRONE_DISCHARGE_W * delta, battery_max)
			bstate["drone_battery"] = drone_battery
			## Write back and return
			bstate["drone_holding"]  = drone_holding
			bstate["drone_going"]    = drone_going
			bstate["drone_progress"] = drone_progress
			bstate["drone_battery"]  = drone_battery
			return

		var out_slots: Array = _get_charger_out_slots(bstate, bdef)
		var picked: bool = false
		for _oi: int in out_slots.size():
			var cid = out_slots[_oi]
			var cell_id: String = ""
			if cid is Dictionary:
				cell_id = cid.get("item_id", "")
			elif cid is String:
				cell_id = cid
			if not cell_id.is_empty() and cell_id in DRONE_CELL_IDS:
				out_slots[_oi] = "" if cid is String else null
				bstate["inventory_out_cells"] = out_slots
				drone_holding  = cell_id
				drone_going    = true
				drone_progress = 0.0
				picked = true
				break
		if not picked:
			## No charged cell ready — recharge drone battery while waiting at dock
			drone_battery = minf(drone_battery + DRONE_DISCHARGE_W * delta, battery_max)
			bstate["drone_battery"] = drone_battery
			return

	## ── In flight: advance progress, drain battery ───────────────────────────
	drone_progress += drone_speed * delta / dist_tiles
	drone_battery   = maxf(0.0, drone_battery - DRONE_DISCHARGE_W * delta)

	if drone_progress < 1.0:
		bstate["drone_holding"]  = drone_holding
		bstate["drone_going"]    = drone_going
		bstate["drone_progress"] = drone_progress
		bstate["drone_battery"]  = drone_battery
		chunk.is_dirty = true
		return

	## ── Arrival ──────────────────────────────────────────────────────────────
	drone_progress = 0.0

	if drone_going:
		## ── Arrived at destination ───────────────────────────────────────────
		var dest_chunk := chunk_manager.get_chunk_at_world(tx, ty)
		if dest_chunk != null:
			var local_pos := dest_chunk.world_to_local(tx, ty)
			if local_pos.x >= 0:
				var dest_bstate: Dictionary = dest_chunk.get_building_at(local_pos.x, local_pos.y)
				if not dest_bstate.is_empty():
					## Deposit charged cell into first empty (null) slot of destination inventory_cells
					var dest_bdef: Dictionary = GameData.get_building(dest_bstate.get("building_id", ""))
					var dest_slots: Array = _get_cell_slots(dest_bstate, dest_bdef)
					var deposited_cell: bool = false
					for _si: int in dest_slots.size():
						if dest_slots[_si] == null:
							var idef: Dictionary = GameData.get_item(drone_holding)
							var cap: float = idef.get("cell_capacity", 50000.0)
							dest_slots[_si] = {"item_id": drone_holding, "current_energy": cap, "max_energy": cap}
							dest_bstate["inventory_cells"] = dest_slots
							deposited_cell = true
							break
					if deposited_cell:
						drone_holding = ""
					## Pick up a depleted cell (current_energy <= 0) from destination
					if drone_holding == "":
						for _si2: int in dest_slots.size():
							var sc = dest_slots[_si2]
							if sc is Dictionary and sc.get("current_energy", 0.0) <= 0.0:
								drone_holding = sc.get("item_id", "")
								dest_slots[_si2] = null
								dest_bstate["inventory_cells"] = dest_slots
								break
					dest_chunk.is_dirty = true
		drone_going = false

	else:
		## ── Arrived back at source ───────────────────────────────────────────
		if drone_holding != "":
			## Deposit empty cell into first free input slot of the charger
			var in_slots_ret: Array = _get_charger_in_slots(bstate, bdef)
			var placed_ret: bool = false
			for _ri: int in in_slots_ret.size():
				if in_slots_ret[_ri] == "":
					in_slots_ret[_ri] = drone_holding
					bstate["inventory_in_cells"] = in_slots_ret
					placed_ret = true
					break
			if placed_ret:
				drone_holding = ""
			## If no slot available, drone holds the cell until there's space

	bstate["drone_holding"]  = drone_holding
	bstate["drone_going"]    = drone_going
	bstate["drone_progress"] = drone_progress
	bstate["drone_battery"]  = drone_battery
	chunk.is_dirty = true

## Returns the inventory_cells array for a cell-powered building.
## Each element is null (empty slot) or {"item_id":String, "current_energy":float, "max_energy":float}.
## Uses cell_slots from building def; falls back to input_slots for backward compat.
func _get_cell_slots(bstate: Dictionary, bdef: Dictionary) -> Array:
	var n: int = max(1, bdef.get("cell_slots", bdef.get("input_slots", 1)))
	if not bstate.has("inventory_cells") or not (bstate["inventory_cells"] is Array):
		bstate["inventory_cells"] = []
	var slots: Array = bstate["inventory_cells"]
	for i in slots.size():
		if slots[i] is String:
			var cell_id: String = slots[i]
			if cell_id.is_empty():
				slots[i] = null
			else:
				var idef: Dictionary = GameData.get_item(cell_id)
				var cap: float = idef.get("cell_capacity", 50000.0)
				slots[i] = {"item_id": cell_id, "current_energy": cap, "max_energy": cap}
	while slots.size() < n:
		slots.append(null)
	return slots

## Returns the inventory_in_cells array for a charger building.
## Each element is null or {"item_id":String, "current_energy":float, "max_energy":float}.
func _get_charger_in_slots(bstate: Dictionary, bdef: Dictionary) -> Array:
	var n: int = max(1, bdef.get("input_slots", 1))
	if not bstate.has("inventory_in_cells") or not (bstate["inventory_in_cells"] is Array):
		bstate["inventory_in_cells"] = []
	var slots: Array = bstate["inventory_in_cells"]
	for i in slots.size():
		if slots[i] is String:
			var cell_id: String = slots[i]
			if cell_id.is_empty():
				slots[i] = null
			else:
				var idef: Dictionary = GameData.get_item(cell_id)
				var cap: float = idef.get("cell_capacity", 50000.0)
				var is_charged: bool = idef.get("is_power_cell", false)
				var cur: float = cap if is_charged else 0.0
				slots[i] = {"item_id": cell_id, "current_energy": cur, "max_energy": cap}
	while slots.size() < n:
		slots.append(null)
	return slots

## Returns the inventory_out_cells array for a charger building.
## Each element is null or {"item_id":String, "current_energy":float, "max_energy":float}.
func _get_charger_out_slots(bstate: Dictionary, bdef: Dictionary) -> Array:
	var n: int = max(1, bdef.get("output_slots", 1))
	if not bstate.has("inventory_out_cells") or not (bstate["inventory_out_cells"] is Array):
		bstate["inventory_out_cells"] = []
	var slots: Array = bstate["inventory_out_cells"]
	for i in slots.size():
		if slots[i] is String:
			var cell_id: String = slots[i]
			if cell_id.is_empty():
				slots[i] = null
			else:
				var idef: Dictionary = GameData.get_item(cell_id)
				var cap: float = idef.get("cell_capacity", 50000.0)
				slots[i] = {"item_id": cell_id, "current_energy": cap, "max_energy": cap}
	while slots.size() < n:
		slots.append(null)
	return slots

func _charge_battery_from_cells(bstate: Dictionary, bdef: Dictionary, delta: float) -> void:
	var power_req: float = bdef.get("power_req", 0.0)
	var battery_max: float = bdef.get("battery_capacity", power_req * 30.0)
	var battery: float = bstate.get("cell_energy_stored", 0.0)
	if battery >= battery_max:
		return

	var slots: Array = _get_cell_slots(bstate, bdef)
	var any_drained := false

	for i: int in slots.size():
		if battery >= battery_max:
			break
		var cell = slots[i]
		if cell == null or not (cell is Dictionary):
			continue
		var energy: float = cell.get("current_energy", 0.0)
		if energy <= 0.0:
			continue
		var cell_id: String = cell.get("item_id", "")
		var discharge_rate: float = CELL_DISCHARGE_RATES.get(cell_id, 1000.0)
		var max_transfer: float = minf(discharge_rate * delta, battery_max - battery)
		var actual: float = minf(max_transfer, energy)
		battery += actual
		cell["current_energy"] = energy - actual
		any_drained = true

	bstate["cell_energy_stored"] = battery
	if any_drained:
		bstate["inventory_cells"] = slots

## Tick a cell charger building (wind_generator, solar_charger, tidal_generator, etc.)
## Recharges cells in input slots by increasing current_energy. When full, moves to output.
func _tick_charger(chunk: Chunk, bstate: Dictionary, bdef: Dictionary, delta: float) -> void:
	var charge_rate: float = bdef.get("charge_rate", 1000.0)
	var energy_budget: float = charge_rate * delta

	var in_slots: Array  = _get_charger_in_slots(bstate, bdef)
	var out_slots: Array = _get_charger_out_slots(bstate, bdef)

	var charge_slot: int = bstate.get("charge_slot", -1)

	if charge_slot < 0 or charge_slot >= in_slots.size() or in_slots[charge_slot] == null:
		charge_slot = -1
		for i: int in in_slots.size():
			var cell = in_slots[i]
			if cell is Dictionary and cell.get("current_energy", 0.0) < cell.get("max_energy", 1.0):
				charge_slot = i
				break

	if charge_slot < 0:
		bstate["charge_slot"] = -1
		bstate["charge_progress"] = 0.0
		bstate["inventory_in_cells"] = in_slots
		bstate["inventory_out_cells"] = out_slots
		chunk.is_dirty = true
		return

	var cell: Dictionary = in_slots[charge_slot]
	var cur: float = cell.get("current_energy", 0.0)
	var cap: float = cell.get("max_energy", 50000.0)
	var needed: float = cap - cur
	var transfer: float = minf(energy_budget, needed)
	cur += transfer
	cell["current_energy"] = cur
	bstate["charge_progress"] = cur

	if cur >= cap:
		var placed: bool = false
		for i: int in out_slots.size():
			if out_slots[i] == null:
				out_slots[i] = cell
				placed = true
				break
		if placed:
			in_slots[charge_slot] = null
			charge_slot = -1
			bstate["charge_progress"] = 0.0
		else:
			cell["current_energy"] = cap

	bstate["charge_slot"] = charge_slot
	bstate["inventory_in_cells"] = in_slots
	bstate["inventory_out_cells"] = out_slots
	chunk.is_dirty = true

## Tick a smelter building (stone_smelter or electric_smelter)
func _tick_smelter(chunk: Chunk, bstate: Dictionary, bdef: Dictionary, delta: float) -> void:
	var inv_in: Dictionary = bstate.get("inventory_in", {})
	var inv_out: Dictionary = bstate.get("inventory_out", {})
	var fuel_stored: float = bstate.get("fuel_stored", 0.0)
	var uses_fuel: bool = bdef.get("uses_fuel", false)

	# ── Fuel-burning smelters: load fuel items into energy buffer ──
	if uses_fuel:
		const MAX_FUEL_BUFFER := 8_000_000.0   # 1 coal worth
		if fuel_stored < MAX_FUEL_BUFFER:
			for item_id: String in inv_in.keys():
				var idef: Dictionary = GameData.get_item(item_id)
				var fval: float = idef.get("fuel_value", 0.0)
				if fval > 0.0 and inv_in.get(item_id, 0) > 0:
					inv_in[item_id] -= 1
					if inv_in[item_id] <= 0:
						inv_in.erase(item_id)
					fuel_stored += fval
					break   # Only consume one piece of fuel at a time

	# ── Find the first smeltable ore in input ──
	var ore_id: String = ""
	var ore_count: int = 0
	for item_id: String in inv_in:
		var idef: Dictionary = GameData.get_item(item_id)
		# Skip fuel items — only look for smeltable ore
		if idef.get("fuel_value", 0.0) <= 0.0 and idef.has("smelts_into"):
			ore_id = item_id
			ore_count = inv_in.get(item_id, 0)
			break

	# ── Require ore to proceed ──
	if ore_id.is_empty() or ore_count <= 0:
		bstate["active"] = false
		bstate["fuel_stored"] = fuel_stored
		bstate["inventory_in"] = inv_in
		return

	# ── Fuel-burning smelters also need fuel energy ──
	if uses_fuel and fuel_stored <= 0.0:
		bstate["active"] = false
		bstate["fuel_stored"] = 0.0
		bstate["inventory_in"] = inv_in
		return

	# ── Determine output ──
	var ore_def: Dictionary = GameData.get_item(ore_id)
	var output_id: String = ore_def.get("smelts_into", "")
	var smelt_time: float = ore_def.get("smelt_time", 3.5)
	if output_id.is_empty():
		bstate["active"] = false
		return

	bstate["active"] = true

	# ── Drain fuel buffer for fuel-burning smelters ──
	if uses_fuel:
		const FUEL_RATE := 500_000.0   # 500 kJ/s
		fuel_stored = maxf(fuel_stored - FUEL_RATE * delta, 0.0)

	# ── Advance smelt progress ──
	var speed: float = bdef.get("smelting_speed", 1.0)
	var progress: float = bstate.get("smelt_progress", 0.0)
	progress += delta * speed / smelt_time

	if progress >= 1.0:
		progress = 0.0
		# Consume one ore
		inv_in[ore_id] -= 1
		if inv_in[ore_id] <= 0:
			inv_in.erase(ore_id)
		# Produce one output (cap at 100 items)
		var current_out: int = inv_out.get(output_id, 0)
		if current_out < 100:
			inv_out[output_id] = current_out + 1

	bstate["smelt_progress"] = progress
	bstate["fuel_stored"] = fuel_stored
	bstate["inventory_in"] = inv_in
	bstate["inventory_out"] = inv_out
	chunk.is_dirty = true

# ─────────────────────────────────────────────
# AUTOSAVE
# ─────────────────────────────────────────────

func _check_autosave() -> void:
	if Settings.gameplay_autosave_interval <= 0:
		return
	if _session_play_time >= Settings.gameplay_autosave_interval:
		save_autosave()
		_session_play_time = 0.0

func _get_save_data() -> Dictionary:
	GameData.sim_mutex.lock()
	var data := {
		"seed": _seed,
		"world_config": _world_config,
		"game_time": _game_time,
		"play_time_seconds": _total_play_time + _session_play_time,
		"sim_tick_count": _sim_tick_count,
		"player": player.to_save_data() if player and player.has_method("to_save_data") else {},
		"research": research_system.to_save_data() if research_system else {},
		"power": power_system.to_save_data() if power_system else {},
		"craft_queue": crafting_system.to_save_data() if crafting_system else [],
		"modified_chunks": chunk_manager.serialize_modified_chunks(),
		"revealed_chunks": chunk_manager.get_revealed_set(),
		"fog_vis": fog_of_war.get_vis_state_data() if fog_of_war else [],
	}
	GameData.sim_mutex.unlock()
	return data

## Autosave to next of 5 rotating slots. Used by timer and return-to-menu.
func save_autosave() -> void:
	var save_data: Dictionary = _get_save_data()
	if SaveManager.save_autosave(save_data):
		EventBus.show_notification.emit("Game saved (autosave)!", "success", 2.0)

## Manual save with user-chosen name. Call from pause menu Save dialog.
func save_manual(save_name: String) -> void:
	var save_data: Dictionary = _get_save_data()
	if SaveManager.save_manual(save_name, save_data):
		_save_key = SaveManager.current_save_key
		EventBus.show_notification.emit("Game saved!", "success", 2.0)

# ─────────────────────────────────────────────
# SIGNAL HANDLERS
# ─────────────────────────────────────────────

func _on_building_placed(building_id: String, tile_pos: Vector2i) -> void:
	GameData.sim_mutex.lock()
	var bdef := GameData.get_building(building_id)
	if not bdef.is_empty():
		power_system.register_building(building_id, tile_pos, bdef)
	GameData.sim_mutex.unlock()

func _on_player_moved(new_tile_pos: Vector2i) -> void:
	chunk_manager.on_player_moved(new_tile_pos)

func _on_pause_changed(is_paused: bool) -> void:
	_paused = is_paused

func _on_return_to_menu() -> void:
	_stop_sim_threads()

func _on_deconstruct_building(tile_pos: Vector2i) -> void:
	GameData.sim_mutex.lock()
	var bid: String = chunk_manager.remove_building_at_world(tile_pos)
	GameData.sim_mutex.unlock()
	if bid.is_empty():
		return

	if player and player.has_method("add_to_inventory"):
		player.add_to_inventory(bid, 1)

	EventBus.close_building_ui.emit()

	GameData.sim_mutex.lock()
	if power_system and power_system.has_method("unregister_building"):
		power_system.unregister_building(tile_pos)
	GameData.sim_mutex.unlock()

	var bdef: Dictionary = GameData.get_building(bid)
	EventBus.building_removed.emit(bid, tile_pos)
	EventBus.show_notification.emit(
		"Picked up %s" % bdef.get("name", bid), "info", 1.5)

# ─────────────────────────────────────────────
# INPUT HANDLING
# ─────────────────────────────────────────────

const CAMERA_ZOOM_MIN := Vector2(0.25, 0.25)
const CAMERA_ZOOM_MAX := Vector2(4.0,  4.0)
const CAMERA_ZOOM_STEP := 1.15

func _unhandled_input(event: InputEvent) -> void:
	# B key opens inventory directly to the BUILD tab (was previously BuildMenu)
	if event.is_action_pressed("action_build"):
		if inventory_ui:
			inventory_ui.open_to_build_tab()
		get_viewport().set_input_as_handled()
		return

	# M key toggles world map
	if event.is_action_pressed("action_map"):
		if world_map:
			world_map.toggle()
		return

	# Camera zoom (scroll wheel — only when cursor is over game world, not a UI window)
	if event.is_action_pressed("zoom_in") or event.is_action_pressed("zoom_out"):
		var _hov := get_viewport().gui_get_hovered_control()
		if _hov == null or _hov.mouse_filter != Control.MOUSE_FILTER_STOP:
			if event.is_action_pressed("zoom_in"):
				camera.zoom = (camera.zoom * CAMERA_ZOOM_STEP).clamp(CAMERA_ZOOM_MIN, CAMERA_ZOOM_MAX)
			else:
				camera.zoom = (camera.zoom / CAMERA_ZOOM_STEP).clamp(CAMERA_ZOOM_MIN, CAMERA_ZOOM_MAX)
		return

	# Escape to pause menu
	if event.is_action_pressed("action_cancel"):
		_toggle_pause()

	# Quick save
	if event is InputEventKey and event.pressed:
		if event.ctrl_pressed and event.keycode == KEY_S:
			save_autosave()
		elif event.keycode == KEY_X and not event.ctrl_pressed and not event.alt_pressed:
			player.scroll_hotbar_rows(1 if event.shift_pressed else -1)
			get_viewport().set_input_as_handled()

func _toggle_pause() -> void:
	if pause_menu.visible:
		close_pause_menu()
	else:
		if not _is_multiplayer:
			_paused = true
			EventBus.game_paused.emit(true)
		pause_menu.show_menu()

## Close the pause menu and resume simulation (single-player only).
## Called by PauseMenu when Resume is pressed, or by _toggle_pause.
func close_pause_menu() -> void:
	if not _is_multiplayer:
		_paused = false
		EventBus.game_paused.emit(false)
	pause_menu.hide_menu()

## Reload from the current save. Called by PauseMenu's Load button.
func reload_current_save() -> void:
	if _save_key.is_empty():
		return
	_load_saved_game(_save_key)

# ─────────────────────────────────────────────
# GETTERS
# ─────────────────────────────────────────────

## Get current game time as a nicely formatted string
func get_game_time_string() -> String:
	var total_seconds := int(_game_time)
	var days := total_seconds / int(DAY_LENGTH)
	var hours := (total_seconds % int(DAY_LENGTH)) * 24 / int(DAY_LENGTH)
	var minutes := (total_seconds % (int(DAY_LENGTH) / 24)) * 60 / (int(DAY_LENGTH) / 24)
	return "Day %d  %02d:%02d" % [days + 1, hours, minutes]
