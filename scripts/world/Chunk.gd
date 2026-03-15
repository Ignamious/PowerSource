## Chunk.gd
## ============================================================
## CHUNK DATA CONTAINER
## ============================================================
## A Chunk holds all data for a 32x32 tile section of the world.
##
## WHAT A CHUNK STORES:
## --------------------
## - tile_data[]     : terrain type for each tile (byte)
## - resource_data[] : resource type for each tile (byte)
## - resource_amounts[]: remaining resource amount per tile (int32)
## - buildings_placed : Dictionary of tile_offset -> building_id
## - entities_in_chunk: list of entity references in this chunk
## - is_modified      : true if the player has changed anything
##                      (dirty chunks need to be saved)
##
## COORDINATE HELPERS:
## -------------------
## local_to_world(local_x, local_y) -> world tile coords
## world_to_local(world_x, world_y) -> local tile coords
## tile_index(local_x, local_y)     -> flat array index
##
## PERFORMANCE:
## ------------
## Chunk data is stored in PackedArrays for cache efficiency.
## The TileMapLayer is updated only when the chunk changes.
## ============================================================

class_name Chunk
extends RefCounted

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Tiles per chunk side
const SIZE := 32

## Total tiles per chunk
const TILE_COUNT := SIZE * SIZE  # 1024

# ─────────────────────────────────────────────
# CHUNK COORDINATES
# ─────────────────────────────────────────────

## This chunk's position in chunk-space
var chunk_x: int = 0
var chunk_y: int = 0

# ─────────────────────────────────────────────
# TERRAIN DATA (read-only after generation)
# ─────────────────────────────────────────────

## Terrain tile type for each tile (GameData.TileType values)
## Index = local_y * SIZE + local_x
var tile_data: PackedByteArray

## Resource type overlay (GameData.ResourceType values)
var resource_data: PackedByteArray

## How much resource remains on each tile
## (decremented as mining drills extract resources)
var resource_amounts: PackedInt32Array

## Depth level of each resource tile.
## 1 = surface deposit (default for all current world gen).
## 2+ = underground (future: revealed by Ground-Penetrating Radar research).
## Higher depth → slower extraction speed for miners.
var resource_depths: PackedByteArray

## Resource density level per tile (0 = none, 1–4 from outer to center).
## Used for selecting the correct density asset sprite.
var resource_densities: PackedByteArray

## Per-tile variant index for rendering (seeded random, 0–3).
## Used to pick between multiple tile asset variants for visual variety.
var tile_variants: PackedByteArray

## Tree data for this chunk.
## Array of dictionaries: {local_x, local_y, tree_type, health, growth_stage}
## Populated by WorldGenerator, modified by chopping.
var tree_data: Array = []

# ─────────────────────────────────────────────
# GAMEPLAY STATE (changes during play)
# ─────────────────────────────────────────────

## Buildings placed in this chunk.
## Key: tile_offset (int = local_y * SIZE + local_x of top-left tile)
## Value: Dictionary with building state
var placed_buildings: Dictionary = {}

## Set of tile offsets that are "occupied" by a building's footprint.
## Used for fast collision checking when placing new buildings.
var occupied_tiles: Dictionary = {}  # tile_offset -> building_offset (top-left)

## Ground items lying on tiles (not on belts)
## Key: tile_offset  Value: Array of {item_id, count}
var ground_items: Dictionary = {}

## Fluid levels for tiles that have fluid connections
## Key: tile_offset  Value: float (0.0 = empty, 1.0 = full)
var fluid_levels: Dictionary = {}

## Has this chunk been modified since last save?
var is_dirty: bool = false

## Has this chunk been generated yet?
var is_generated: bool = false

## Has this chunk's TileMapLayer been created/updated in the scene?
var is_rendered: bool = false

# ─────────────────────────────────────────────
# SCENE NODE REFERENCES
# ─────────────────────────────────────────────
## These are set by ChunkManager when the chunk enters the scene tree.
## null if the chunk is not currently rendered.

## The TileMapLayer node that renders this chunk's terrain
var tilemap_layer: Node = null  # TileMapLayer

# ─────────────────────────────────────────────
# INITIALIZATION
# ─────────────────────────────────────────────

func _init(cx: int, cy: int) -> void:
	chunk_x = cx
	chunk_y = cy

## Fill this chunk with data from the WorldGenerator output
func apply_generation_data(gen_data: Dictionary) -> void:
	tile_data = gen_data.get("tile_data", PackedByteArray())
	resource_data = gen_data.get("resource_data", PackedByteArray())
	resource_amounts = gen_data.get("resource_amounts", PackedInt32Array())

	var rd: PackedByteArray = gen_data.get("resource_depths", PackedByteArray())
	if rd.size() == TILE_COUNT:
		resource_depths = rd
	else:
		resource_depths = PackedByteArray()
		resource_depths.resize(TILE_COUNT)
		resource_depths.fill(1)

	var rdens: PackedByteArray = gen_data.get("resource_densities", PackedByteArray())
	if rdens.size() == TILE_COUNT:
		resource_densities = rdens
	else:
		resource_densities = PackedByteArray()
		resource_densities.resize(TILE_COUNT)
		resource_densities.fill(0)

	var tv: PackedByteArray = gen_data.get("tile_variants", PackedByteArray())
	if tv.size() == TILE_COUNT:
		tile_variants = tv
	else:
		tile_variants = PackedByteArray()
		tile_variants.resize(TILE_COUNT)
		tile_variants.fill(0)

	tree_data = gen_data.get("tree_data", [])

	if tile_data.size() != TILE_COUNT:
		push_error("Chunk %d,%d: tile_data wrong size %d (expected %d)" % [
			chunk_x, chunk_y, tile_data.size(), TILE_COUNT])
		tile_data.resize(TILE_COUNT)

	is_generated = true
	is_dirty = false

# ─────────────────────────────────────────────
# COORDINATE UTILITIES
# ─────────────────────────────────────────────

## Convert local tile coordinates to world tile coordinates
func local_to_world(local_x: int, local_y: int) -> Vector2i:
	return Vector2i(
		chunk_x * SIZE + local_x,
		chunk_y * SIZE + local_y
	)

## Convert world tile coordinates to local tile coordinates
## Returns (-1, -1) if the world position is not in this chunk
func world_to_local(world_x: int, world_y: int) -> Vector2i:
	var lx := world_x - chunk_x * SIZE
	var ly := world_y - chunk_y * SIZE
	if lx < 0 or lx >= SIZE or ly < 0 or ly >= SIZE:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

## Convert local (x, y) to flat array index
## NOTE: @inline is NOT supported in GDScript 2.0 (Godot 4.x).
## This function is intentionally simple so the compiler may
## optimize it automatically. It is called very frequently.
func tile_index(local_x: int, local_y: int) -> int:
	return local_y * SIZE + local_x

## Convert flat array index to local (x, y)
func index_to_local(idx: int) -> Vector2i:
	return Vector2i(idx % SIZE, idx / SIZE)

# ─────────────────────────────────────────────
# TILE ACCESSORS
# ─────────────────────────────────────────────

## Get terrain tile type at local coordinates
func get_tile(local_x: int, local_y: int) -> int:
	if not _valid_local(local_x, local_y):
		return -1
	return tile_data[tile_index(local_x, local_y)]

## Get resource type at local coordinates
func get_resource(local_x: int, local_y: int) -> int:
	if not _valid_local(local_x, local_y):
		return 0  # NONE
	return resource_data[tile_index(local_x, local_y)]

## Get remaining resource amount at local coordinates
func get_resource_amount(local_x: int, local_y: int) -> int:
	if not _valid_local(local_x, local_y):
		return 0
	return resource_amounts[tile_index(local_x, local_y)]

## Get the depth level of a resource tile.
## 1 = surface (fastest extraction), 2+ = underground (slower).
## Returns 1 as a safe fallback for any missing data.
func get_resource_depth(local_x: int, local_y: int) -> int:
	if not _valid_local(local_x, local_y):
		return 1
	if resource_depths.size() < TILE_COUNT:
		return 1
	var d: int = resource_depths[tile_index(local_x, local_y)]
	return maxi(1, d)

## Deplete a resource at local coordinates by amount.
## Returns how much was actually depleted (may be less if deposit is small).
func deplete_resource(local_x: int, local_y: int, amount: int) -> int:
	var idx: int = tile_index(local_x, local_y)
	var available: int = resource_amounts[idx]

	if available <= 0:
		return 0

	var depleted: int = mini(amount, available)
	resource_amounts[idx] -= depleted

	if resource_amounts[idx] <= 0:
		# Deposit exhausted - clear the resource marker
		resource_data[idx] = 0  # ResourceType.NONE
		var world_pos := local_to_world(local_x, local_y)
		EventBus.resource_exhausted.emit(Vector2i(world_pos.x, world_pos.y), "")

	is_dirty = true
	return depleted

# ─────────────────────────────────────────────
# BUILDING PLACEMENT
# ─────────────────────────────────────────────

## Check if a building can be placed at local_x, local_y with given size.
## Returns true if all tiles are unoccupied and valid for this building.
func can_place_building(local_x: int, local_y: int, size: Vector2i,
		allowed_tiles: Array = []) -> bool:
	for dy in range(size.y):
		for dx in range(size.x):
			var tx: int = local_x + dx
			var ty: int = local_y + dy

			# Check bounds
			if not _valid_local(tx, ty):
				return false  # Building partially outside this chunk

			var idx: int = tile_index(tx, ty)

			# Check if tile is already occupied
			if occupied_tiles.has(idx):
				return false

			# Check if terrain is valid for this building
			if not allowed_tiles.is_empty():
				var tile_type: int = tile_data[idx]
				if tile_type not in allowed_tiles:
					return false

	return true

## Place a building. Marks all occupied tiles and stores building data.
func place_building(local_x: int, local_y: int, building_id: String,
		building_data: Dictionary) -> bool:
	var size: Vector2i = GameData.BUILDINGS.get(building_id, {}).get("grid_size", Vector2i(1, 1))

	if not can_place_building(local_x, local_y, size):
		return false

	var top_left_idx := tile_index(local_x, local_y)

	# Mark all tiles as occupied
	for dy in range(size.y):
		for dx in range(size.x):
			occupied_tiles[tile_index(local_x + dx, local_y + dy)] = top_left_idx

	# Store building state
	var _build_time: float = GameData.get_building(building_id).get("craft_time", 3.0)
	placed_buildings[top_left_idx] = {
		"building_id": building_id,
		"local_x": local_x,
		"local_y": local_y,
		"rotation": building_data.get("rotation", 0),
		"inventory_in": {},
		"inventory_out": {},
		"active": false,
		"power": 0.0,
		"under_construction": true,
		"construction_progress": 0.0,
		"construction_time": _build_time,
		"custom": building_data.get("custom", {}),
	}

	is_dirty = true
	return true

## Remove a building from local coordinates.
func remove_building(local_x: int, local_y: int) -> Dictionary:
	var idx := tile_index(local_x, local_y)

	# Find the building's top-left if we clicked on a sub-tile
	var top_left_idx: int = occupied_tiles.get(idx, idx)

	if not placed_buildings.has(top_left_idx):
		return {}

	var building_data: Dictionary = placed_buildings[top_left_idx]
	var building_id: String = building_data.get("building_id", "")
	var size: Vector2i = GameData.BUILDINGS.get(building_id, {}).get("grid_size", Vector2i(1, 1))
	var blx: int = building_data["local_x"]
	var bly: int = building_data["local_y"]

	# Clear occupied tiles
	for dy in range(size.y):
		for dx in range(size.x):
			occupied_tiles.erase(tile_index(blx + dx, bly + dy))

	placed_buildings.erase(top_left_idx)
	is_dirty = true
	return building_data

## Get the building data at local_x, local_y (can be any tile of the footprint)
func get_building_at(local_x: int, local_y: int) -> Dictionary:
	var idx := tile_index(local_x, local_y)
	var top_left_idx: int = occupied_tiles.get(idx, -1)
	if top_left_idx < 0:
		return {}
	return placed_buildings.get(top_left_idx, {})

# ─────────────────────────────────────────────
# SERIALIZATION (for save/load)
# ─────────────────────────────────────────────

## Serialize this chunk to a dictionary for saving
func to_dict() -> Dictionary:
	return {
		"cx": chunk_x,
		"cy": chunk_y,
		"tile_data": Array(tile_data),
		"resource_data": Array(resource_data),
		"resource_amounts": Array(resource_amounts),
		"resource_depths": Array(resource_depths),
		"resource_densities": Array(resource_densities),
		"tile_variants": Array(tile_variants),
		"tree_data": tree_data,
		"buildings": placed_buildings,
		"ground_items": ground_items,
	}

## Restore chunk from a saved dictionary
func from_dict(data: Dictionary) -> void:
	chunk_x = data.get("cx", 0)
	chunk_y = data.get("cy", 0)

	# Restore packed arrays.
	# New format: Array of 1024 byte values → PackedByteArray directly.
	# Old format (bug): to_int32_array() gave 256 int32 values; recover by
	# reinterpreting those int32s as bytes via to_byte_array().
	var td: Array = data.get("tile_data", [])
	if td.size() == TILE_COUNT:
		tile_data = PackedByteArray(td)
	elif td.size() == TILE_COUNT / 4:
		tile_data = PackedInt32Array(td).to_byte_array()
	else:
		tile_data = PackedByteArray()

	var rd: Array = data.get("resource_data", [])
	if rd.size() == TILE_COUNT:
		resource_data = PackedByteArray(rd)
	elif rd.size() == TILE_COUNT / 4:
		resource_data = PackedInt32Array(rd).to_byte_array()
	else:
		resource_data = PackedByteArray()

	var ra: Array = data.get("resource_amounts", [])
	resource_amounts = PackedInt32Array(ra)

	var rdepth: Array = data.get("resource_depths", [])
	if rdepth.size() == TILE_COUNT:
		resource_depths = PackedByteArray(rdepth)
	else:
		resource_depths = PackedByteArray()
		resource_depths.resize(TILE_COUNT)
		resource_depths.fill(1)

	var rdens: Array = data.get("resource_densities", [])
	if rdens.size() == TILE_COUNT:
		resource_densities = PackedByteArray(rdens)
	else:
		resource_densities = PackedByteArray()
		resource_densities.resize(TILE_COUNT)
		resource_densities.fill(0)

	var tv: Array = data.get("tile_variants", [])
	if tv.size() == TILE_COUNT:
		tile_variants = PackedByteArray(tv)
	else:
		tile_variants = PackedByteArray()
		tile_variants.resize(TILE_COUNT)
		tile_variants.fill(0)

	tree_data = data.get("tree_data", [])

	# JSON serialises Dictionary int-keys as strings, so we must convert
	# them back to int here — otherwise occupied_tiles reconstruction (and
	# every other caller that uses int keys) will break on load.
	var raw_buildings: Dictionary = data.get("buildings", {})
	placed_buildings.clear()
	for key in raw_buildings:
		placed_buildings[int(key)] = raw_buildings[key]

	ground_items = data.get("ground_items", {})

	# Rebuild occupied_tiles from placed_buildings
	occupied_tiles.clear()
	for top_left_idx in placed_buildings:
		var b: Dictionary = placed_buildings[top_left_idx]
		var bid: String = b.get("building_id", "")
		var size: Vector2i = GameData.BUILDINGS.get(bid, {}).get("grid_size", Vector2i(1, 1))
		for dy in range(size.y):
			for dx in range(size.x):
				occupied_tiles[tile_index(b["local_x"] + dx, b["local_y"] + dy)] = top_left_idx

	is_generated = true
	is_dirty = false

# ─────────────────────────────────────────────
# PRIVATE HELPERS
# ─────────────────────────────────────────────

func _valid_local(lx: int, ly: int) -> bool:
	return lx >= 0 and lx < SIZE and ly >= 0 and ly < SIZE
