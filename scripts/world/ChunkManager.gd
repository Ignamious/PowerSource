## ChunkManager.gd
## ============================================================
## CHUNK MANAGER
## ============================================================
## Manages the lifecycle of chunks: generation, loading into
## the scene tree, unloading when out of range.
##
## CHUNK LIFECYCLE:
## ----------------
## 1. UNKNOWN     -> No data. Player hasn't been near this chunk.
## 2. GENERATING  -> WorldGenerator is running in a worker thread.
## 3. GENERATED   -> Data exists but chunk is not in the scene.
## 4. LOADED      -> In scene tree, visible, ticking.
## 5. UNLOADED    -> Was loaded, now out of range (data kept in cache).
##
## THREADING MODEL:
## ----------------
## WorldGenerator runs on WorkerThreadPool threads.
## ChunkManager receives results via call_deferred on the main thread.
## No locks needed for chunk_data (only written from main thread).
##
## FOG OF WAR:
## -----------
## A chunk is ONLY generated if the player is within GENERATE_RADIUS
## chunks of any already-revealed chunk.
## On first play, only the starting chunk is revealed.
##
## PERFORMANCE:
## ------------
## - Max LOAD_RADIUS^2 chunks are rendered at once
## - Chunks outside UNLOAD_RADIUS are removed from scene (but cached)
## - Chunks outside CACHE_RADIUS are freed from memory
## - _ChunkRenderer bakes a 32×32 ImageTexture (1 draw call per chunk)
##   instead of 1024 draw_rect calls.
## - _update_chunk_loading() only runs when the player chunk changes
##   or a new chunk finishes generating (_update_needed flag).
## ============================================================

class_name ChunkManager
extends Node

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Chunk generation starts this many chunks beyond revealed area
const GENERATE_AHEAD := 1

## Chunks within this radius of the player are loaded (in scene tree)
const LOAD_RADIUS := 3  # ~= Settings.graphics_render_distance

## Chunks beyond this radius are removed from scene
const UNLOAD_RADIUS := 5

## Chunks beyond this radius are freed from memory entirely
const CACHE_RADIUS := 8

## Maximum parallel chunk generation tasks
const MAX_GEN_TASKS := 4

## Tile size in world-space pixels
const TILE_SIZE := 32

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## All chunks ever generated/loaded.
## Key: Vector2i(chunk_x, chunk_y)  Value: Chunk
var _chunks: Dictionary = {}

## Chunks currently generating (in flight on threads)
## Key: Vector2i  Value: true
var _generating: Dictionary = {}

## Number of currently running generation tasks
var _active_gen_count: int = 0

## World generator instance (reused across chunks; thread-local copies made)
var _world_generator: WorldGenerator = null

## The current seed
var _seed: String = ""

## Player's last known chunk position
var _player_chunk: Vector2i = Vector2i.ZERO

## Set of chunk positions the player has revealed (fog of war)
var _revealed_chunks: Dictionary = {}  # Vector2i -> true

## Centre-tile type for every chunk ever generated.
## Persists even after the chunk is freed from memory.
## Used by WorldMap terrain backfill to show explored areas.
var _chunk_summaries: Dictionary = {}  # Vector2i -> int (tile type)

## Container node for chunk rendering in the scene
var _chunk_container: Node2D = null

## Dirty flag: set true when chunk loading state may have changed.
## Avoids running the expensive load/unload scan every single frame.
var _update_needed: bool = true

# ─────────────────────────────────────────────
# INITIALIZATION
# ─────────────────────────────────────────────

func _ready() -> void:
	# Create a Node2D to hold all loaded chunk nodes (z_index 0 = world layer)
	_chunk_container = Node2D.new()
	_chunk_container.name = "ChunkContainer"
	_chunk_container.z_index = 0
	add_child(_chunk_container)

func initialize(seed: String, config: Dictionary = {}) -> void:
	_seed = seed
	_world_generator = WorldGenerator.new()
	_world_generator.initialize(seed, config)

	# Reveal a 5×5 chunk area around the origin so the player can see the
	# starting resource patches immediately on spawn (±2 chunks = ±64 tiles).
	# Emit area_revealed for each so FogOfWar and the minimap stay in sync.
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var pos := Vector2i(dx, dy)
			_revealed_chunks[pos] = true
			EventBus.area_revealed.emit(pos)
	_update_needed = true

	print("ChunkManager: Initialized with seed '%s'" % seed)

## Inject pre-generated chunk data from the loading screen.
## Each entry in the array is a Dictionary returned by WorldGenerator.generate_chunk().
func inject_pregenerated(chunks_data: Array) -> void:
	for gen_data in chunks_data:
		var cx: int = gen_data.get("chunk_x", 0)
		var cy: int = gen_data.get("chunk_y", 0)
		var pos := Vector2i(cx, cy)
		if _chunks.has(pos):
			continue
		var chunk := Chunk.new(cx, cy)
		chunk.apply_generation_data(gen_data)
		_chunks[pos] = chunk
	print("ChunkManager: Injected %d pre-generated chunks" % chunks_data.size())
	_update_needed = true

# ─────────────────────────────────────────────
# PER-FRAME UPDATE
# ─────────────────────────────────────────────

func _process(_delta: float) -> void:
	# Only run the expensive load/unload scan when something changed
	if _update_needed:
		_update_needed = false
		_update_chunk_loading()

## Called by Game when the player moves to a new tile position
func on_player_moved(world_tile_pos: Vector2i) -> void:
	var new_chunk_pos := Vector2i(
		floori(float(world_tile_pos.x) / Chunk.SIZE),
		floori(float(world_tile_pos.y) / Chunk.SIZE)
	)

	if new_chunk_pos != _player_chunk:
		_player_chunk = new_chunk_pos
		_update_needed = true
		# Reveal chunks around the player
		_reveal_chunks_around(_player_chunk)

# ─────────────────────────────────────────────
# CHUNK LOADING LOGIC
# ─────────────────────────────────────────────

## Main update: queue generation, load nearby, unload distant.
## Only called when _update_needed is true.
func _update_chunk_loading() -> void:
	# Determine which chunks should be loaded
	var load_radius := Settings.graphics_render_distance + 1

	for dy in range(-load_radius, load_radius + 1):
		for dx in range(-load_radius, load_radius + 1):
			var chunk_pos := Vector2i(_player_chunk.x + dx, _player_chunk.y + dy)

			# Skip chunks that aren't revealed (fog of war)
			if not _revealed_chunks.has(chunk_pos):
				continue

			if not _chunks.has(chunk_pos):
				# Need to generate this chunk
				_queue_chunk_generation(chunk_pos)
			elif not (_chunks[chunk_pos] as Chunk).is_rendered:
				# Generated but not in scene
				_load_chunk_to_scene(_chunks[chunk_pos])

	# Unload chunks too far from the player
	var chunks_to_unload: Array[Vector2i] = []
	for chunk_pos in _chunks:
		var dist = (chunk_pos - _player_chunk).length()
		if dist > UNLOAD_RADIUS:
			chunks_to_unload.append(chunk_pos)

	for chunk_pos in chunks_to_unload:
		var chunk: Chunk = _chunks[chunk_pos]
		if chunk.is_rendered:
			_unload_chunk_from_scene(chunk)
		if (chunk_pos - _player_chunk).length() > CACHE_RADIUS:
			# Remove from memory entirely (will regenerate if needed)
			# Only if unmodified! Modified chunks stay in cache.
			if not chunk.is_dirty:
				_chunks.erase(chunk_pos)

## Reveal chunks in a radius around a chunk position (fog of war)
func _reveal_chunks_around(center_chunk: Vector2i) -> void:
	# Reveal GENERATE_AHEAD+1 chunks around the player
	var reveal_radius := Settings.graphics_render_distance + GENERATE_AHEAD
	for dy in range(-reveal_radius, reveal_radius + 1):
		for dx in range(-reveal_radius, reveal_radius + 1):
			var pos := Vector2i(center_chunk.x + dx, center_chunk.y + dy)
			if not _revealed_chunks.has(pos):
				_revealed_chunks[pos] = true
				EventBus.area_revealed.emit(pos)

# ─────────────────────────────────────────────
# CHUNK GENERATION (threaded)
# ─────────────────────────────────────────────

## Queue a chunk for background generation
func _queue_chunk_generation(chunk_pos: Vector2i) -> void:
	if _generating.has(chunk_pos):
		return  # Already in flight
	if _active_gen_count >= MAX_GEN_TASKS:
		return  # Too many tasks running

	_generating[chunk_pos] = true
	_active_gen_count += 1

	# Capture values for closure (GDScript closures capture by reference!)
	var cx := chunk_pos.x
	var cy := chunk_pos.y
	var gen := _world_generator  # The generator is thread-safe (RefCounted)

	# Add to Godot's global worker thread pool
	WorkerThreadPool.add_task(func():
		# This runs on a background thread
		var gen_data := gen.generate_chunk(cx, cy)
		# Deliver result to main thread safely
		call_deferred("_on_chunk_generated", Vector2i(cx, cy), gen_data)
	)

## Called on main thread when a chunk finishes generating
func _on_chunk_generated(chunk_pos: Vector2i, gen_data: Dictionary) -> void:
	_active_gen_count -= 1
	_generating.erase(chunk_pos)

	# Create the chunk object and populate it
	var chunk := Chunk.new(chunk_pos.x, chunk_pos.y)
	chunk.apply_generation_data(gen_data)
	_chunks[chunk_pos] = chunk
	# Cache centre-tile type for WorldMap backfill
	if chunk.tile_data.size() == Chunk.TILE_COUNT:
		_chunk_summaries[chunk_pos] = chunk.tile_data[Chunk.SIZE / 2 * Chunk.SIZE + Chunk.SIZE / 2]

	EventBus.chunk_generated.emit(chunk_pos)

	# If this chunk is close enough, load it immediately
	var dist := (chunk_pos - _player_chunk).length()
	if dist <= Settings.graphics_render_distance + 1:
		_load_chunk_to_scene(chunk)
	else:
		# Signal that a new chunk is available (may need re-scan on next frame)
		_update_needed = true

# ─────────────────────────────────────────────
# SCENE LOADING / UNLOADING
# ─────────────────────────────────────────────

## Add a chunk to the scene tree (create its visual nodes)
func _load_chunk_to_scene(chunk: Chunk) -> void:
	if chunk.is_rendered:
		return

	var chunk_node := Node2D.new()
	chunk_node.name = "Chunk_%d_%d" % [chunk.chunk_x, chunk.chunk_y]

	# Position the chunk in world space
	chunk_node.position = Vector2(
		chunk.chunk_x * Chunk.SIZE * TILE_SIZE,
		chunk.chunk_y * Chunk.SIZE * TILE_SIZE
	)

	_chunk_container.add_child(chunk_node)
	chunk.tilemap_layer = chunk_node
	chunk.is_rendered = true

	# Render the chunk's tiles as a baked texture (single draw call)
	_render_chunk(chunk, chunk_node)

	EventBus.chunk_loaded.emit(Vector2i(chunk.chunk_x, chunk.chunk_y))

## Remove a chunk from the scene tree (free its visual nodes, keep data)
func _unload_chunk_from_scene(chunk: Chunk) -> void:
	if not chunk.is_rendered:
		return

	if chunk.tilemap_layer != null:
		chunk.tilemap_layer.queue_free()
		chunk.tilemap_layer = null

	chunk.is_rendered = false
	EventBus.chunk_unloaded.emit(Vector2i(chunk.chunk_x, chunk.chunk_y))

## Create the visual representation for a chunk using a baked ImageTexture.
## The _ChunkRenderer builds a 32×32 Image (one pixel per tile) and draws
## it with a single draw_texture_rect(), replacing 1024 draw_rect() calls.
func _render_chunk(chunk: Chunk, parent: Node2D) -> void:
	var draw_node := _ChunkRenderer.new()
	draw_node.chunk_ref = chunk
	draw_node.tile_size = TILE_SIZE
	draw_node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	parent.add_child(draw_node)

	# Bake the texture immediately after adding to tree
	draw_node.bake_texture()

	# Store reference so refresh_chunk_visual() can find it later
	parent.set_meta("chunk_renderer", draw_node)

	# Spawn any already-placed building nodes
	_spawn_building_nodes(chunk, parent)

## Refresh the baked texture for a chunk after its data changes
## (e.g. after the player mines a resource tile).
func refresh_chunk_visual(chunk: Chunk) -> void:
	if chunk.tilemap_layer == null:
		return
	if chunk.tilemap_layer.has_meta("chunk_renderer"):
		var renderer: _ChunkRenderer = chunk.tilemap_layer.get_meta("chunk_renderer")
		renderer.bake_texture()

# ─────────────────────────────────────────────
# BUILDING PLACEMENT (called by Player.gd)
# ─────────────────────────────────────────────

## Place a building at a world tile position.
## Validates the chunk exists and the tile is free, then delegates to
## Chunk.place_building() and spawns the building node if the chunk is loaded.
## Returns true on success, false if placement is not possible.
func place_building_at_world(building_id: String, world_tile: Vector2i,
		rotation: int) -> bool:
	var chunk := get_chunk_at_world(world_tile.x, world_tile.y)
	if chunk == null or not chunk.is_generated:
		return false

	var local := chunk.world_to_local(world_tile.x, world_tile.y)
	if local.x < 0:
		return false  # Out of bounds

	var building_data: Dictionary = {"rotation": rotation}
	if not chunk.place_building(local.x, local.y, building_id, building_data):
		return false  # Tile occupied or terrain mismatch

	# If the chunk is already rendered, spawn the node immediately
	if chunk.is_rendered and chunk.tilemap_layer != null:
		var top_left_idx := chunk.tile_index(local.x, local.y)
		var bstate: Dictionary = chunk.placed_buildings[top_left_idx]
		_spawn_single_building(chunk, chunk.tilemap_layer, building_id, world_tile, bstate)

	return true

## Remove a building at a world tile position.
## Cleans up the chunk data and frees the visual node.
## Returns the building_id that was removed, or "" if nothing was found.
func remove_building_at_world(world_tile: Vector2i) -> String:
	var chunk := get_chunk_at_world(world_tile.x, world_tile.y)
	if chunk == null:
		return ""

	var local := chunk.world_to_local(world_tile.x, world_tile.y)
	if local.x < 0:
		return ""

	## Remove from chunk data.  Chunk.remove_building() handles any tile in
	## the building's footprint and returns the full state dict (or {} if not found).
	var bdata: Dictionary = chunk.remove_building(local.x, local.y)
	if bdata.is_empty():
		return ""

	var bid: String = bdata.get("building_id", "")

	## The Building node's world_tile_pos is always the TOP-LEFT corner.
	## Reconstruct it from the stored local coords in bdata.
	var top_left_world := chunk.local_to_world(bdata["local_x"], bdata["local_y"])

	## Find and free the visual node (it's a child of the chunk's scene node)
	if chunk.tilemap_layer != null:
		for child in chunk.tilemap_layer.get_children():
			if "world_tile_pos" in child \
					and child.get("world_tile_pos") == top_left_world:
				child.queue_free()
				break

	return bid

## Instantiate Building scene nodes for each placed building in the chunk.
## These nodes handle click interaction and animated visuals.
func _spawn_building_nodes(chunk: Chunk, parent: Node2D) -> void:
	for building_offset in chunk.placed_buildings:
		var bstate: Dictionary = chunk.placed_buildings[building_offset]
		var bid: String        = bstate.get("building_id", "")
		if bid.is_empty():
			continue

		var lx: int = bstate.get("local_x", 0)
		var ly: int = bstate.get("local_y", 0)
		var world_tile := chunk.local_to_world(lx, ly)

		_spawn_single_building(chunk, parent, bid, world_tile, bstate)

## Instantiate a single building node and call its initialize() method.
func _spawn_single_building(chunk: Chunk, parent: Node2D, bid: String,
		world_tile: Vector2i, bstate: Dictionary) -> void:
	var script_res: Script = _get_building_script(bid)
	if script_res == null:
		return

	var building_node := Node2D.new()
	building_node.set_script(script_res)
	parent.add_child(building_node)
	# Call initialize after adding to tree (so _ready() has run)
	if building_node.has_method("initialize"):
		building_node.initialize(bid, world_tile, bstate, chunk)

## Returns the GDScript for the given building_id.
## This is the authoritative mapping from building ID to Node class.
func _get_building_script(bid: String) -> Script:
	## Miners (generic — detect resource from tile at runtime)
	if bid in ["mining_drill", "electric_mining_drill"]:
		return preload("res://scripts/buildings/Miner.gd")

	## Belts
	if bid in ["belt_basic", "belt_fast", "belt_express",
			"underground_belt"]:
		return preload("res://scripts/buildings/Belt.gd")

	## Inserters
	if bid in ["inserter_basic", "inserter_fast",
			"inserter_filter", "inserter_long"]:
		return preload("res://scripts/buildings/Inserter.gd")

	## Power poles
	if bid in ["power_pole_small", "power_pole_medium", "power_substation"]:
		return preload("res://scripts/buildings/PowerPole.gd")

	## Smelters
	if bid in ["stone_smelter", "electric_smelter"]:
		return preload("res://scripts/buildings/Smelter.gd")

	## Assemblers
	if bid in ["assembler_mk1", "assembler_mk2", "assembler_mk3"]:
		return preload("res://scripts/buildings/Assembler.gd")

	## Storage
	if bid in ["chest_wood", "chest_iron", "chest_steel"]:
		return preload("res://scripts/buildings/Chest.gd")

	## Oil driller
	if bid == "oil_driller":
		return preload("res://scripts/buildings/OilDriller.gd")

	## Forester
	if bid == "forester":
		return preload("res://scripts/buildings/Forester.gd")

	## Fallback: use the generic Building base class for all unrecognized IDs
	## (works for research labs, steam engines, solar panels, accumulators, etc.)
	return preload("res://scripts/buildings/Building.gd")

# ─────────────────────────────────────────────
# PUBLIC ACCESSORS
# ─────────────────────────────────────────────

## Get the chunk at world tile coordinates.
## Returns null if not generated.
func get_chunk_at_world(world_x: int, world_y: int) -> Chunk:
	var chunk_pos := world_to_chunk(world_x, world_y)
	return _chunks.get(chunk_pos, null)

## Get the chunk at chunk coordinates.
func get_chunk(chunk_pos: Vector2i) -> Chunk:
	return _chunks.get(chunk_pos, null)

## Get terrain tile type at world coordinates.
func get_tile_at_world(world_x: int, world_y: int) -> int:
	var chunk := get_chunk_at_world(world_x, world_y)
	if chunk == null:
		return -1
	var local := chunk.world_to_local(world_x, world_y)
	return chunk.get_tile(local.x, local.y)

## Convert world tile coordinates to chunk coordinates
static func world_to_chunk(world_x: int, world_y: int) -> Vector2i:
	return Vector2i(
		floori(float(world_x) / Chunk.SIZE),
		floori(float(world_y) / Chunk.SIZE)
	)

## Convert world tile coordinates to pixel position
static func world_to_pixel(world_x: int, world_y: int) -> Vector2:
	return Vector2(world_x * TILE_SIZE, world_y * TILE_SIZE)

## Convert pixel position to world tile coordinates
static func pixel_to_world(pixel_pos: Vector2) -> Vector2i:
	return Vector2i(
		floori(pixel_pos.x / TILE_SIZE),
		floori(pixel_pos.y / TILE_SIZE)
	)

## Is a chunk revealed (fog of war cleared)?
func is_revealed(chunk_pos: Vector2i) -> bool:
	return _revealed_chunks.has(chunk_pos)

# ─────────────────────────────────────────────
# SAVE / LOAD
# ─────────────────────────────────────────────

## Serialize all modified chunks for saving
func serialize_modified_chunks() -> Array:
	var result: Array = []
	for chunk_pos in _chunks:
		var chunk: Chunk = _chunks[chunk_pos]
		if chunk.is_dirty:
			result.append(chunk.to_dict())
	return result

## Load chunks from save data
func deserialize_chunks(chunk_data_array: Array) -> void:
	for chunk_dict in chunk_data_array:
		var chunk: Chunk = Chunk.new(chunk_dict.get("cx", 0) as int, chunk_dict.get("cy", 0) as int)
		chunk.from_dict(chunk_dict)
		_chunks[Vector2i(chunk.chunk_x, chunk.chunk_y)] = chunk
		# Restore summary for WorldMap backfill
		if chunk.tile_data.size() == Chunk.TILE_COUNT:
			_chunk_summaries[Vector2i(chunk.chunk_x, chunk.chunk_y)] = \
					chunk.tile_data[Chunk.SIZE / 2 * Chunk.SIZE + Chunk.SIZE / 2]

## Get the set of revealed chunks for saving
func get_revealed_set() -> Array:
	var result: Array = []
	for pos in _revealed_chunks:
		result.append([pos.x, pos.y])
	return result

## Restore revealed chunks from save.
## Emits area_revealed for every chunk so FogOfWar stays in sync.
func restore_revealed_set(data: Array) -> void:
	_revealed_chunks.clear()
	for pos_arr in data:
		var pos := Vector2i(pos_arr[0], pos_arr[1])
		_revealed_chunks[pos] = true
		EventBus.area_revealed.emit(pos)


# ─────────────────────────────────────────────
# INNER CLASS: CHUNK RENDERER (baked texture)
# ─────────────────────────────────────────────
## Renders a chunk's terrain as a single GPU draw call by baking a
## 32×32 Image (one pixel per tile) into an ImageTexture, then
## drawing it scaled up to cover the chunk's world-space footprint.
##
## bake_texture() must be called once after construction and again
## whenever the chunk's tile or resource data changes.

class _ChunkRenderer extends Node2D:
	## Reference to the chunk data
	var chunk_ref: Chunk = null
	## Size of each tile in pixels
	var tile_size: int = 32

	## The baked texture (rebuilt by bake_texture())
	var _texture: ImageTexture = null

	## Color cache populated from GameData.BIOMES at first bake
	var _color_cache: Dictionary = {}

	func _get_tile_color(biome_id: int) -> Color:
		if _color_cache.has(biome_id):
			return _color_cache[biome_id]
		var c := GameData.get_biome_color(biome_id)
		_color_cache[biome_id] = c
		return c

	## Resource overlay colors (drawn on top of terrain)
	const RESOURCE_COLORS := {
		1: Color(0.75, 0.40, 0.15),   # IRON_ORE
		2: Color(0.88, 0.55, 0.18),   # COPPER_ORE
		3: Color(0.12, 0.10, 0.08),   # COAL
		4: Color(0.80, 0.80, 0.88),   # SILVER_ORE
		5: Color(0.98, 0.85, 0.05),   # GOLD_ORE
		6: Color(0.08, 0.05, 0.08),   # OIL
		9: Color(0.60, 0.58, 0.55),   # STONE_DEPOSIT
		10: Color(0.88, 0.82, 0.60),  # SAND_DEPOSIT
		11: Color(0.40, 0.65, 0.40),  # THORIUM
		12: Color(0.25, 0.90, 0.25),  # URANIUM
	}

	func bake_texture() -> void:
		if chunk_ref == null or not chunk_ref.is_generated:
			return

		if chunk_ref.tile_data.size() < Chunk.TILE_COUNT \
				or chunk_ref.resource_data.size() < Chunk.TILE_COUNT:
			push_error("_ChunkRenderer: chunk (%d,%d) data arrays too small (%d/%d). Delete old saves."
					% [chunk_ref.chunk_x, chunk_ref.chunk_y,
					   chunk_ref.tile_data.size(), chunk_ref.resource_data.size()])
			return

		var img := Image.create(Chunk.SIZE, Chunk.SIZE, false, Image.FORMAT_RGB8)

		for ly in range(Chunk.SIZE):
			for lx in range(Chunk.SIZE):
				var idx := ly * Chunk.SIZE + lx
				var resource_type: int = chunk_ref.resource_data[idx]
				var color: Color

				if resource_type > 0 and RESOURCE_COLORS.has(resource_type):
					color = RESOURCE_COLORS[resource_type]
				else:
					var tile_type: int = chunk_ref.tile_data[idx]
					color = _get_tile_color(tile_type)

				img.set_pixel(lx, ly, color)

		_texture = ImageTexture.create_from_image(img)
		queue_redraw()

	## Single draw call: texture scaled to cover the entire chunk
	func _draw() -> void:
		if _texture == null:
			return
		var chunk_px := Chunk.SIZE * tile_size
		draw_texture_rect(_texture,
			Rect2(Vector2.ZERO, Vector2(chunk_px, chunk_px)),
			false)
