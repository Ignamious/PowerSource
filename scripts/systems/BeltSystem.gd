## BeltSystem.gd
## ============================================================
## BELT SYSTEM
## ============================================================
## Simulates conveyor belt item transportation.
##
## PERFORMANCE STRATEGY:
## ---------------------
## Belts are the hottest path in a factory game.
## With thousands of belts and millions of items, naive per-item
## updates would be too slow.
##
## This system uses:
## 1. Belt "segments" - connected belts form one logical segment
## 2. Items are stored as distances along a segment, not world positions
## 3. Segments update as a batch (one pass per tick)
## 4. Only changed segments are re-simulated
##
## The full high-performance implementation is a TODO.
## The current implementation is a simpler but functional version.
##
## ITEM MOVEMENT:
## --------------
## Each belt has a speed (tiles/sec). Items on the belt move
## in the belt's direction. Items stack if the next position is full.
## ============================================================

class_name BeltSystem
extends Node

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Tile size in pixels (must match ChunkManager)
const TILE_SIZE := 32

## Max items per belt tile
const MAX_ITEMS_PER_TILE := 2

# ─────────────────────────────────────────────
# DATA
# ─────────────────────────────────────────────

## All registered belts
## Key: world_tile (Vector2i)  Value: BeltTileState
var _belts: Dictionary = {}

## Belt item transport (simplified)
## Key: world_tile  Value: Array of item_ids (up to MAX_ITEMS_PER_TILE)
var _belt_items: Dictionary = {}

## Inserter states
## Key: world_tile  Value: InserterState dict
var _inserters: Dictionary = {}

## ChunkManager reference — required for reading/writing building inventories
var _chunk_manager = null

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func initialize() -> void:
	_belts.clear()
	_belt_items.clear()
	_inserters.clear()
	print("BeltSystem: Initialized.")

func set_chunk_manager(cm) -> void:
	_chunk_manager = cm


func tick(delta: float) -> void:
	_update_belts(delta)
	_update_inserters(delta)

# ─────────────────────────────────────────────
# BELT MANAGEMENT
# ─────────────────────────────────────────────

## Register a belt when placed
func register_belt(tile_pos: Vector2i, rotation: int, speed: float) -> void:
	_belts[tile_pos] = {
		"rotation": rotation,   # GameData.Rotation: 0=N, 1=E, 2=S, 3=W
		"speed": speed,
		"items": [],            # Items currently on this tile
		"progress": 0.0,        # Movement progress (0.0-1.0)
		"jammed": false,
	}

## Remove a belt
func unregister_belt(tile_pos: Vector2i) -> void:
	# Drop items from removed belt to ground
	if _belt_items.has(tile_pos):
		_belt_items.erase(tile_pos)
	_belts.erase(tile_pos)

## Place an item on a belt
func insert_item(tile_pos: Vector2i, item_id: String) -> bool:
	if not _belts.has(tile_pos):
		return false
	var items: Array = _belt_items.get(tile_pos, [])
	if items.size() >= MAX_ITEMS_PER_TILE:
		return false
	items.append(item_id)
	_belt_items[tile_pos] = items
	return true

## Remove an item from a belt
func extract_item(tile_pos: Vector2i) -> String:
	var items: Array = _belt_items.get(tile_pos, [])
	if items.is_empty():
		return ""
	var item := items.pop_front() as String
	if items.is_empty():
		_belt_items.erase(tile_pos)
	else:
		_belt_items[tile_pos] = items
	return item

## Get items on a belt tile
func get_belt_items(tile_pos: Vector2i) -> Array:
	return _belt_items.get(tile_pos, [])

# ─────────────────────────────────────────────
# BELT UPDATE
# ─────────────────────────────────────────────

func _update_belts(delta: float) -> void:
	# Process belts that have items
	for tile_pos in _belt_items.keys():
		if not _belts.has(tile_pos):
			_belt_items.erase(tile_pos)
			continue

		var belt: Dictionary = _belts[tile_pos]
		var speed: float = belt.get("speed", 1.0)

		belt["progress"] += speed * delta
		if belt["progress"] >= 1.0:
			belt["progress"] -= 1.0
			_advance_items(tile_pos, belt)

func _advance_items(tile_pos: Vector2i, belt: Dictionary) -> void:
	var rotation: int = belt.get("rotation", 1)  # Default East
	var next_tile := _get_next_tile(tile_pos, rotation)

	var items: Array = _belt_items.get(tile_pos, [])
	if items.is_empty():
		return

	# Try to move first item to next tile
	var item_id: String = items[0]

	# Check if next tile has space (another belt, building input, etc.)
	if _can_receive_item(next_tile):
		items.pop_front()
		if items.is_empty():
			_belt_items.erase(tile_pos)
		else:
			_belt_items[tile_pos] = items

		insert_item(next_tile, item_id)
		belt["jammed"] = false
	else:
		# Belt is jammed
		if not belt.get("jammed", false):
			belt["jammed"] = true
			EventBus.call_deferred("emit_signal", "belt_jammed", tile_pos)

func _can_receive_item(tile_pos: Vector2i) -> bool:
	# Check if it's a belt with space
	if _belts.has(tile_pos):
		var items: Array = _belt_items.get(tile_pos, [])
		return items.size() < MAX_ITEMS_PER_TILE
	# TODO: Check if it's a building input tile
	return false

func _get_next_tile(tile_pos: Vector2i, rotation: int) -> Vector2i:
	match rotation:
		0: return Vector2i(tile_pos.x, tile_pos.y - 1)  # North
		1: return Vector2i(tile_pos.x + 1, tile_pos.y)  # East
		2: return Vector2i(tile_pos.x, tile_pos.y + 1)  # South
		3: return Vector2i(tile_pos.x - 1, tile_pos.y)  # West
		_: return tile_pos

# ─────────────────────────────────────────────
# INSERTER MANAGEMENT
# ─────────────────────────────────────────────

func register_inserter(tile_pos: Vector2i, rotation: int, speed: float, reach: int) -> void:
	_inserters[tile_pos] = {
		"rotation": rotation,
		"speed": speed,
		"reach": reach,
		"timer": 0.0,
		"holding": "",  # Item currently held by arm
		"filter": "",   # Filter item (for filter inserters)
	}

func unregister_inserter(tile_pos: Vector2i) -> void:
	_inserters.erase(tile_pos)

func _update_inserters(delta: float) -> void:
	for tile_pos in _inserters:
		var ins: Dictionary = _inserters[tile_pos]
		ins["timer"] += delta
		var cycle_time: float = 1.0 / (ins.get("speed", 0.83) as float)
		if ins["timer"] >= cycle_time:
			ins["timer"] -= cycle_time
			_inserter_action(tile_pos, ins)

func _inserter_action(tile_pos: Vector2i, ins: Dictionary) -> void:
	var rotation: int = ins.get("rotation", 1)
	var reach: int = ins.get("reach", 1)
	var source_dir: int = _opposite_direction(rotation)
	var source_tile: Vector2i = _offset_tile(tile_pos, source_dir, reach)
	var dest_tile: Vector2i = _offset_tile(tile_pos, rotation, reach)
	var holding: String = ins.get("holding", "")
	var filter_item: String = ins.get("filter", "")

	if holding.is_empty():
		## Try to pick up from source building output, then from belt
		var item: String = _take_from_building_out(source_tile, filter_item)
		if item.is_empty():
			item = extract_item(source_tile)
		if not item.is_empty():
			ins["holding"] = item
			## Sync to chunk bstate so Inserter.gd visual arm sees the held item
			_sync_inserter_bstate(tile_pos, item)
	else:
		## Deposit: belt takes priority over building (so items land on the belt,
		## not skipped into an adjacent building occupying the same tile area).
		var deposited: bool = false
		if _belts.has(dest_tile):
			deposited = insert_item(dest_tile, holding)
		if not deposited:
			deposited = _give_to_building_in(dest_tile, holding)
		if deposited:
			ins["holding"] = ""
			## Sync to chunk bstate so visual arm clears
			_sync_inserter_bstate(tile_pos, "")

## Take one item from a building's output inventory.
## Chests use "storage"; other buildings use "inventory_out".
## Returns the item_id taken, or "" if nothing was available.
func _take_from_building_out(tile_pos: Vector2i, filter_item: String) -> String:
	if _chunk_manager == null:
		return ""
	var chunk = _chunk_manager.get_chunk_at_world(tile_pos.x, tile_pos.y)
	if chunk == null:
		return ""
	var local: Vector2i = chunk.world_to_local(tile_pos.x, tile_pos.y)
	var bstate: Dictionary = chunk.get_building_at(local.x, local.y)
	if bstate.is_empty():
		return ""
	var bdef: Dictionary = GameData.get_building(bstate.get("building_id", ""))

	## Chests: pull from storage dict directly
	if bdef.has("storage_slots"):
		var storage: Dictionary = bstate.get("storage", {})
		for item_id: String in storage:
			if not filter_item.is_empty() and item_id != filter_item:
				continue
			var count: int = storage.get(item_id, 0) as int
			if count > 0:
				storage[item_id] = count - 1
				if (storage[item_id] as int) <= 0:
					storage.erase(item_id)
				bstate["storage"] = storage
				chunk.is_dirty = true
				return item_id
		return ""

	## Charger buildings: pull charged cells from inventory_out_cells array
	if bdef.get("is_charger", false):
		var out_cells: Array = bstate.get("inventory_out_cells", [])
		for i in out_cells.size():
			var cell = out_cells[i]
			if cell is Dictionary:
				var cid: String = cell.get("item_id", "")
				if not filter_item.is_empty() and cid != filter_item:
					continue
				out_cells[i] = null
				bstate["inventory_out_cells"] = out_cells
				chunk.is_dirty = true
				return cid
		return ""

	## Standard buildings: pull from inventory_out dict
	var inv_out: Dictionary = bstate.get("inventory_out", {})
	for item_id: String in inv_out:
		if not filter_item.is_empty() and item_id != filter_item:
			continue
		var count: int = inv_out.get(item_id, 0) as int
		if count > 0:
			inv_out[item_id] = count - 1
			if (inv_out[item_id] as int) <= 0:
				inv_out.erase(item_id)
			bstate["inventory_out"] = inv_out
			chunk.is_dirty = true
			return item_id
	return ""

## Give one item to a building's input inventory.
## Chests use "storage"; cell-powered buildings route cells to
## "inventory_cells" array; chargers to "inventory_in_cells"; others to "inventory_in".
## Returns true if accepted, false if no space.
func _give_to_building_in(tile_pos: Vector2i, item_id: String) -> bool:
	if _chunk_manager == null:
		return false
	var chunk = _chunk_manager.get_chunk_at_world(tile_pos.x, tile_pos.y)
	if chunk == null:
		return false
	var local: Vector2i = chunk.world_to_local(tile_pos.x, tile_pos.y)
	var bstate: Dictionary = chunk.get_building_at(local.x, local.y)
	if bstate.is_empty():
		return false
	var bdef: Dictionary = GameData.get_building(bstate.get("building_id", ""))

	## Chests: deposit directly into storage dict
	if bdef.has("storage_slots"):
		var storage: Dictionary = bstate.get("storage", {})
		var slots: int = bdef.get("storage_slots", 16)
		var existing_s: int = storage.get(item_id, 0) as int
		var types_s: int = storage.size()
		if existing_s <= 0 and types_s >= slots:
			return false   ## No free slot for a new item type
		if existing_s >= 50:
			return false   ## Stack full
		storage[item_id] = existing_s + 1
		bstate["storage"] = storage
		chunk.is_dirty = true
		return true

	## Power cells → inventory_cells array for cell-powered buildings
	var item_def: Dictionary = GameData.get_item(item_id)
	if bdef.get("cell_powered", false) and item_def.get("is_power_cell", false):
		var cell_count: int = bdef.get("cell_slots", bdef.get("input_slots", 1))
		var cells: Array = bstate.get("inventory_cells", [])
		while cells.size() < cell_count:
			cells.append(null)
		for i in cells.size():
			if cells[i] == null:
				var cap: float = item_def.get("cell_capacity", 50000.0)
				cells[i] = {"item_id": item_id, "current_energy": 0.0, "max_energy": cap}
				bstate["inventory_cells"] = cells
				chunk.is_dirty = true
				return true
		return false

	## Power cells → charger input slots
	if bdef.get("is_charger", false) and item_def.get("is_power_cell", false):
		var in_slots: Array = bstate.get("inventory_in_cells", [])
		var max_in: int = bdef.get("input_slots", 2)
		while in_slots.size() < max_in:
			in_slots.append(null)
		for i in in_slots.size():
			if in_slots[i] == null:
				var cap: float = item_def.get("cell_capacity", 50000.0)
				in_slots[i] = {"item_id": item_id, "current_energy": 0.0, "max_energy": cap}
				bstate["inventory_in_cells"] = in_slots
				chunk.is_dirty = true
				return true
		return false

	## Standard items → inventory_in dict
	var inv_in: Dictionary = bstate.get("inventory_in", {})
	var max_slots: int = bdef.get("input_slots", 2)
	var existing: int = inv_in.get(item_id, 0) as int
	var types_used: int = inv_in.size()
	if existing <= 0 and types_used >= max_slots:
		return false
	var max_stack: int = item_def.get("stack_size", 50) as int
	if existing >= max_stack:
		return false
	inv_in[item_id] = existing + 1
	bstate["inventory_in"] = inv_in
	chunk.is_dirty = true
	return true

## Sync BeltSystem holding state back to the inserter's own chunk bstate
## so Inserter.gd can animate the arm and show the correct held item.
func _sync_inserter_bstate(tile_pos: Vector2i, new_holding: String) -> void:
	if _chunk_manager == null:
		return
	var chunk = _chunk_manager.get_chunk_at_world(tile_pos.x, tile_pos.y)
	if chunk == null:
		return
	var local: Vector2i = chunk.world_to_local(tile_pos.x, tile_pos.y)
	var bstate: Dictionary = chunk.get_building_at(local.x, local.y)
	if bstate.is_empty():
		return
	bstate["holding"] = new_holding
	chunk.is_dirty = true

func _opposite_direction(rotation: int) -> int:
	return (rotation + 2) % 4

func _offset_tile(tile_pos: Vector2i, direction: int, distance: int) -> Vector2i:
	match direction:
		0: return Vector2i(tile_pos.x, tile_pos.y - distance)
		1: return Vector2i(tile_pos.x + distance, tile_pos.y)
		2: return Vector2i(tile_pos.x, tile_pos.y + distance)
		3: return Vector2i(tile_pos.x - distance, tile_pos.y)
		_: return tile_pos
