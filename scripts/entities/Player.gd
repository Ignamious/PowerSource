## Player.gd
## ============================================================
## PLAYER CHARACTER (Bot)
## ============================================================
## The player controls a robot character in the world.
##
## THE PLAYER IS A BOT:
## --------------------
## - Has a power battery (like a phone - needs charging)
## - Has a built-in solar panel that generates power when exposed to sun
## - Actions cost power (mining, building, crafting)
## - If power reaches 0: the bot goes into sleep mode until recharged
## - Everything is upgradeable via the research tree
##
## PLAYER STATS (all upgradeable):
## --------------------------------
## - max_power          : Battery capacity (Joules)
## - solar_gen_rate     : Solar panel output (Watts)
## - move_speed         : Pixels/sec movement speed
## - mining_speed       : Mining speed multiplier
## - inventory_size     : Number of inventory slots
## - reach              : How far the player can interact (tiles)
##
## MOVEMENT:
## ---------
## Uses CharacterBody2D.move_and_slide() for collision
## WASD or arrow keys to move
## Camera follows player (managed by Game.gd)
## ============================================================

class_name Player
extends CharacterBody2D

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const BASE_MOVE_SPEED     := 1600.0   # pixels/sec
const BASE_MAX_POWER      := 100_000.0  # Joules (100 kJ)
const BASE_SOLAR_GEN_RATE := 50.0    # Watts (50W)
const BASE_MINING_SPEED   := 1.0     # multiplier
var BASE_INVENTORY_SIZE := 60      # slots
const BASE_REACH          := 6       # tiles

## Power costs per action
const POWER_COST_MINE        := 50.0    # Joules per item mined  (sustainable ~0.8/sec at solar)
const POWER_COST_BUILD       := 100.0   # Joules per build/deconstruct
const POWER_COST_CRAFT       := 50.0    # Joules per item crafted
const POWER_COST_MOVE_PER_M  := 5.0    # Joules per pixel moved (very low)

## Sleep mode threshold - if power drops below this, bot goes to sleep
const SLEEP_THRESHOLD := 0.05  # 5% of max power

## Tile size (must match ChunkManager.TILE_SIZE)
const TILE_SIZE := 32

# ─────────────────────────────────────────────
# STATS (base values, modified by upgrades)
# ─────────────────────────────────────────────

## Maximum power capacity (Joules)
var max_power: float = BASE_MAX_POWER

## Current power level (Joules)
var current_power: float = BASE_MAX_POWER * 0.8  # Start at 80% power

## Solar panel power generation rate (Watts)
var solar_gen_rate: float = BASE_SOLAR_GEN_RATE

## Movement speed multiplier (1.0 = base)
var move_speed_multiplier: float = 1.0

## Mining speed multiplier
var mining_speed_multiplier: float = 1.0

## Maximum inventory slots
var max_inventory_slots: int = BASE_INVENTORY_SIZE

## Interaction reach in tiles
var reach: int = BASE_REACH

# ─────────────────────────────────────────────
# APPLIED UPGRADES
# ─────────────────────────────────────────────

## Tracks which player upgrades have been applied
## Key: upgrade_id  Value: true
var applied_upgrades: Dictionary = {}

# ─────────────────────────────────────────────
# EQUIPMENT
# ─────────────────────────────────────────────

## Currently equipped items by slot name.
## Key: slot (e.g. "tool", "solar", "battery", "exosuit", "legs")
## Value: item_id string
var equipped: Dictionary = {}

# ─────────────────────────────────────────────
# INVENTORY
# ─────────────────────────────────────────────

## Player's inventory
## Key: item_id  Value: count
var inventory: Dictionary = {}

## Currently selected column in the active hotbar row (0-9, mapped to keys 1-0)
var selected_slot: int = 0

## Items in the hotbar – flat 100-element array (10 rows × 10 cols).
## Index = row * 10 + col.  null = empty slot.
var hotbar: Array = []

## Which row the 1–0 number keys currently control (0-9). Derived from hotbar_slot_mapping[hotbar_active_slot].
var hotbar_active_row: int = 0

## How many hotbar rows to show (1-3). Per-save setting.
var hotbar_visible_count: int = 1

## Which of the 10 rows each visible slot displays. [0,1,2] = show rows 0,1,2. Per-save.
var hotbar_slot_mapping: Array = [0, 1, 2]

## Which visible slot (0, 1, or 2) is active. Active row = hotbar_slot_mapping[hotbar_active_slot].
var hotbar_active_slot: int = 0

## @deprecated Kept for save compatibility. Replaced by hotbar_slot_mapping.
var hotbar_row_scroll: int = 0

## When true (single-player pause menu open), movement and actions are disabled.
var _game_paused: bool = false

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Is the bot in sleep mode (out of power)?
var is_sleeping: bool = false

## Is the player currently mining something?
var is_mining: bool = false

## What tile is being mined?
var mining_target: Vector2i = Vector2i(-1, -1)

## Mining progress (0.0 - 1.0)
var mining_progress: float = 0.0

## Is the player in build mode?
var is_in_build_mode: bool = false

## Building being placed (id), or "" if none
var build_ghost_id: String = ""

## Rotation of building ghost
var build_ghost_rotation: int = 0

## Previous tile position (for movement signals)
var _last_tile_pos: Vector2i = Vector2i.ZERO

## Reference to the world's chunk manager (set by Game.gd after setup)
var _chunk_manager: ChunkManager = null

## Previous RMB state for edge-detection in _handle_mining_progress.
## We poll Input directly (rather than relying on _unhandled_input) because
## UI Controls with MOUSE_FILTER_STOP absorb mouse events before they reach
## _unhandled_input, making event-based start/stop unreliable.
var _rmb_prev: bool = false
var _ui_is_blocking: bool = false

## Current build ghost visual (world-space transparent footprint at cursor)
var _build_ghost: Node2D = null

# ─────────────────────────────────────────────
# VISUAL (placeholder)
# ─────────────────────────────────────────────

var _visual: Node2D = null

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	_build_visual()
	_init_hotbar()
	EventBus.ui_blocking_input.connect(func(blocked: bool) -> void: _ui_is_blocking = blocked)
	EventBus.game_paused.connect(_on_game_paused)

func _init_hotbar() -> void:
	hotbar.resize(100)
	hotbar.fill(null)

## Called by Game.gd after world setup so the player can access chunk data.
func set_chunk_manager(cm: ChunkManager) -> void:
	_chunk_manager = cm

func _on_game_paused(is_paused: bool) -> void:
	_game_paused = is_paused

func _process(delta: float) -> void:
	if _game_paused:
		return
	_update_power(delta)
	_handle_mining_progress(delta)
	_update_build_ghost()

func _physics_process(delta: float) -> void:
	if _game_paused or is_sleeping:
		return  # Bot can't move while paused or in sleep mode

	var move_dir := Vector2.ZERO

	# WASD movement
	if Input.is_action_pressed("move_left"):  move_dir.x -= 1.0
	if Input.is_action_pressed("move_right"): move_dir.x += 1.0
	if Input.is_action_pressed("move_up"):    move_dir.y -= 1.0
	if Input.is_action_pressed("move_down"):  move_dir.y += 1.0

	# Normalize diagonal movement (so you don't go faster diagonally)
	if move_dir.length() > 0:
		move_dir = move_dir.normalized()

	# Biome speed modifier and walkability check
	var biome_modifier: float = 1.0
	if _chunk_manager and move_dir.length_squared() > 0:
		var target_px := position + move_dir * 4.0
		var tx: int = floori(target_px.x / TILE_SIZE)
		var ty: int = floori(target_px.y / TILE_SIZE)
		var biome_id: int = _chunk_manager.get_tile_at_world(tx, ty)
		if biome_id >= 0:
			if not GameData.is_biome_walkable(biome_id):
				move_dir = Vector2.ZERO
			else:
				biome_modifier = 1.0 + GameData.get_biome_speed_modifier(biome_id)

	# Apply speed
	var speed := BASE_MOVE_SPEED * move_speed_multiplier * biome_modifier
	velocity = move_dir * speed

	# Built-in Godot physics movement with collision
	move_and_slide()

	# Emit signal if we crossed a tile boundary
	var new_tile_pos := Vector2i(
		floori(position.x / TILE_SIZE),
		floori(position.y / TILE_SIZE)
	)
	if new_tile_pos != _last_tile_pos:
		_last_tile_pos = new_tile_pos
		EventBus.player_moved.emit(new_tile_pos)

# ─────────────────────────────────────────────
# INPUT HANDLING
# ─────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	if _game_paused or is_sleeping:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton

		# ── LEFT CLICK: place building (in build mode only) ───────────
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if is_in_build_mode:
				var tile := _get_cursor_tile()
				if try_place_building(tile):
					get_viewport().set_input_as_handled()

		# NOTE: RMB (mining + build-cancel) is handled entirely by
		# Input polling in _handle_mining_progress() rather than here.
		# _unhandled_input is unreliable for RMB because CanvasLayer UI
		# controls (MOUSE_FILTER_STOP) absorb the events first.

	# ── Keyboard ──────────────────────────────────────────────────────
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			# ── Rotate building (action_rotate_cw / action_rotate_ccw) ──
			if event.is_action_pressed("action_rotate_cw") or event.is_action_pressed("action_rotate_ccw"):
				var dir: int = -1 if event.is_action_pressed("action_rotate_ccw") else 1
				if is_in_build_mode:
					rotate_build_ghost(dir)
				else:
					_try_rotate_building_at_cursor(dir)
				get_viewport().set_input_as_handled()

			# ── Hotbar scroll (action_hotbar_scroll_down / _up) ─────
			elif event.is_action_pressed("action_hotbar_scroll_down") and not event.is_action_pressed("action_hotbar_scroll_up"):
				scroll_hotbar_rows(1)
				get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_scroll_up"):
				scroll_hotbar_rows(-1)
				get_viewport().set_input_as_handled()

			# ── Hotbar slots 1-0 ──────────────────────────────────
			elif event.is_action_pressed("action_hotbar_1"): _activate_hotbar_col(0); get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_2"): _activate_hotbar_col(1); get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_3"): _activate_hotbar_col(2); get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_4"): _activate_hotbar_col(3); get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_5"): _activate_hotbar_col(4); get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_6"): _activate_hotbar_col(5); get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_7"): _activate_hotbar_col(6); get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_8"): _activate_hotbar_col(7); get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_9"): _activate_hotbar_col(8); get_viewport().set_input_as_handled()
			elif event.is_action_pressed("action_hotbar_0"): _activate_hotbar_col(9); get_viewport().set_input_as_handled()

## Activate hotbar column col in the active row — same effect as RMB clicking the slot.
## If the slot holds a building, enters build mode. Otherwise selects the slot.
func _activate_hotbar_col(col: int) -> void:
	selected_slot = col
	var item_id = get_hotbar_item(hotbar_active_row, col)
	if item_id is String and item_id != "":
		if GameData.is_building(item_id):
			enter_build_mode_for(item_id)

## Convert current mouse screen position to world tile coordinates.
## get_global_mouse_position() is the correct Godot 4 way to convert
## the mouse position from screen-space to world-space on any Node2D —
## it automatically accounts for Camera2D zoom, offset and viewport scaling.
func _get_cursor_tile() -> Vector2i:
	var world_pos := get_global_mouse_position()
	return Vector2i(floori(world_pos.x / TILE_SIZE), floori(world_pos.y / TILE_SIZE))

# ─────────────────────────────────────────────
# POWER MANAGEMENT
# ─────────────────────────────────────────────

func _update_power(delta: float) -> void:
	# Solar power generation
	# TODO: Get actual sun intensity from Game.gd
	# For now, assume daytime (sun_intensity = 0.8)
	var sun_intensity := 0.8
	var solar_gain := solar_gen_rate * sun_intensity * delta

	current_power = minf(current_power + solar_gain, max_power)

	# Check sleep mode
	if current_power < max_power * SLEEP_THRESHOLD:
		if not is_sleeping:
			is_sleeping = true
			push_warning("Player: Power low! Entering sleep mode.")
	elif current_power > max_power * 0.15:  # Wake up at 15%
		if is_sleeping:
			is_sleeping = false

	EventBus.player_power_changed.emit(current_power, max_power)

## Consume power for an action. Returns true if there was enough power.
func consume_power(amount: float) -> bool:
	if current_power < amount:
		EventBus.show_notification.emit("Not enough power!", "warning", 1.5)
		return false
	current_power -= amount
	return true

## Add power (from external charger)
func charge(amount: float) -> void:
	current_power = minf(current_power + amount, max_power)

## Get power as a 0.0-1.0 fraction
func get_power_fraction() -> float:
	return current_power / max_power

# ─────────────────────────────────────────────
# INVENTORY MANAGEMENT
# ─────────────────────────────────────────────

## Add items to player's inventory. Returns how many were actually added.
func add_to_inventory(item_id: String, count: int) -> int:
	# Check stack size limits
	var item_def: Dictionary = GameData.get_item(item_id)
	var stack_size: int = item_def.get("stack_size", 50)

	var current_count: int = inventory.get(item_id, 0)
	var available_space: int = _get_available_space(item_id, stack_size)
	var actually_added: int = mini(count, available_space)

	if actually_added > 0:
		inventory[item_id] = current_count + actually_added
		EventBus.player_inventory_changed.emit(inventory)

	return actually_added

## Remove items from player's inventory. Returns how many were removed.
func remove_from_inventory(item_id: String, count: int) -> int:
	var current_count: int = inventory.get(item_id, 0)
	var actually_removed: int = mini(count, current_count)

	if actually_removed > 0:
		inventory[item_id] = current_count - actually_removed
		if inventory[item_id] == 0:
			inventory.erase(item_id)
		EventBus.player_inventory_changed.emit(inventory)

	return actually_removed

## Check how many of an item the player has
func get_item_count(item_id: String) -> int:
	return inventory.get(item_id, 0)

## Check if the player has all items needed for a recipe
func has_recipe_ingredients(recipe_id: String) -> bool:
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty():
		return false
	for item_id in recipe.get("inputs", {}):
		if get_item_count(item_id) < recipe["inputs"][item_id]:
			return false
	return true

## Available space for an item (considering stacks and slot count)
func _get_available_space(item_id: String, stack_size: int) -> int:
	var current_count: int = inventory.get(item_id, 0)
	var partial_in_stack: int = current_count % stack_size
	var space_in_partial: int = stack_size - partial_in_stack if partial_in_stack > 0 else 0

	## Count total occupied slots across ALL items (multi-stack items take multiple slots)
	var total_occupied: int = 0
	for iid: String in inventory:
		var idef: Dictionary = GameData.get_item(iid)
		var ss: int = idef.get("stack_size", 50)
		total_occupied += ceili(float(inventory[iid]) / float(ss))

	var free_slots: int = maxi(0, max_inventory_slots - total_occupied)
	return space_in_partial + free_slots * stack_size

# ─────────────────────────────────────────────
# MINING
# ─────────────────────────────────────────────

## Start mining a tile at world tile coordinates.
## Does NOT consume power up front — power is spent per item mined.
func start_mining(world_tile: Vector2i) -> void:
	print("Player: start_mining tile=%s  (global mouse=%s)" % [
		str(world_tile), str(get_global_mouse_position())])
	mining_target = world_tile
	is_mining = true
	mining_progress = 0.0

## Stop mining
func stop_mining() -> void:
	is_mining = false
	mining_progress = 0.0

func _handle_mining_progress(delta: float) -> void:
	# ── RMB state machine (polling-based, runs every _process frame) ──────
	# We use Input.is_mouse_button_pressed() + edge detection instead of
	# _unhandled_input because UI Controls absorb events before they reach
	# _unhandled_input, making event-based detection unreliable.
	var rmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

	if _ui_is_blocking:
		if is_mining:
			stop_mining()
		_rmb_prev = rmb
		return

	if rmb and not _rmb_prev and not is_sleeping:
		# ── Rising edge: RMB just pressed this frame ──────────────────
		if is_in_build_mode:
			cancel_build()          # RMB cancels build — do NOT start mining
		elif not is_mining:
			start_mining(_get_cursor_tile())

	elif not rmb and _rmb_prev and is_mining:
		# ── Falling edge: RMB just released — stop mining ─────────────
		stop_mining()

	_rmb_prev = rmb

	# ── Mine progress accumulation ────────────────────────────────────────
	if not is_mining:
		return

	# 0.5 items/sec = 1 item every 2 seconds (multiplier speeds this up via upgrades)
	var speed := mining_speed_multiplier * 0.5
	mining_progress += speed * delta

	if mining_progress >= 1.0:
		mining_progress -= 1.0
		_complete_mine_action()

func _complete_mine_action() -> void:
	# ── Chunk manager sanity check ─────────────────────────────────────────
	if _chunk_manager == null:
		push_error("Player._complete_mine_action: _chunk_manager is null! " +
			"Was set_chunk_manager() called from Game.gd?")
		EventBus.show_notification.emit(
			"Mining error: world not connected!", "error", 3.0)
		stop_mining()
		return

	# ── Get the chunk at the target tile ──────────────────────────────────
	var chunk := _chunk_manager.get_chunk_at_world(mining_target.x, mining_target.y)
	if chunk == null:
		# Chunk is still generating in the background — keep mining state,
		# progress will try again next cycle once the chunk arrives.
		print("Player: mine chunk not ready yet at tile=", mining_target, " (will retry)")
		return

	# ── Convert world tile → local tile ───────────────────────────────────
	var local := chunk.world_to_local(mining_target.x, mining_target.y)
	if local.x < 0 or local.y < 0:
		push_error("Player: world_to_local returned invalid coords for tile=%s in chunk (%d,%d)" % [
			str(mining_target), chunk.chunk_x, chunk.chunk_y])
		stop_mining()
		return

	var resource_type := chunk.get_resource(local.x, local.y)
	var resource_amount := chunk.get_resource_amount(local.x, local.y)

	print("Player: mine tick  tile=%s  local=%s  resource_type=%d  amount=%d" % [
		str(mining_target), str(local), resource_type, resource_amount])

	# ── Nothing to mine here ───────────────────────────────────────────────
	if resource_type == 0 or resource_amount <= 0:
		EventBus.show_notification.emit(
			"No resource here!  Look for colored ore patches.", "info", 2.0)
		stop_mining()
		return

	# ── Require power per item mined ───────────────────────────────────────
	if not consume_power(POWER_COST_MINE):
		stop_mining()
		return

	# ── Deplete 1 unit of resource from the tile ───────────────────────────
	var depleted := chunk.deplete_resource(local.x, local.y, 1)
	if depleted <= 0:
		EventBus.show_notification.emit("Resource exhausted!", "info", 2.0)
		stop_mining()
		return

	# ── Convert resource type → item id and add to inventory ──────────────
	var item_id := _resource_to_item(resource_type)
	if item_id != "":
		add_to_inventory(item_id, depleted)
		EventBus.show_notification.emit(
			"+ %d %s" % [depleted, item_id.replace("_", " ")], "success", 1.0)

	# ── Refresh chunk visual when resource data changes ────────────────────
	_chunk_manager.refresh_chunk_visual(chunk)

## Map GameData.ResourceType int to item_id string.
func _resource_to_item(resource_type: int) -> String:
	match resource_type:
		1:  return "iron_ore"
		2:  return "copper_ore"
		3:  return "coal"
		4:  return "silver_ore"
		5:  return "gold_ore"
		6:  return ""          # OIL – handled by oil driller, not hand-mined
		7:  return "wood_log"
		9:  return "stone"
		10: return "sand"
	return ""

# ─────────────────────────────────────────────
# BUILDING PLACEMENT
# ─────────────────────────────────────────────

## Enter build mode for a specific building
func start_build(building_id: String) -> void:
	if not GameData.BUILDINGS.has(building_id):
		push_error("Player: Unknown building '%s'" % building_id)
		return
	is_in_build_mode = true
	build_ghost_id = building_id
	build_ghost_rotation = 0
	EventBus.build_menu_toggled.emit(true)

	# Prevent the RMB that triggered build-mode entry from being detected as a
	# new "rising edge" by _handle_mining_progress on the very next _process
	# frame.  Without this, build mode would be instantly cancelled because:
	#   previous frame:  _rmb_prev = false (RMB not held while UI was open)
	#   this frame:      rmb = true  (user is still holding the button)
	#   → edge detector fires → cancel_build()  ← the bug
	# Setting _rmb_prev = true here means the detector sees no edge this frame.
	_rmb_prev = true

	# Notify the player they entered build mode
	var bdef: Dictionary = GameData.get_building(building_id)
	var bname: String = bdef.get("name", building_id.replace("_", " "))
	EventBus.show_notification.emit(
		"🔨 Placing: %s   LMB=Place  R=Rotate  RMB=Cancel" % bname, "info", 4.0)

	# Spawn the transparent footprint ghost
	_create_build_ghost(bdef)

## Rotate the building ghost CW (clockwise, +1) or CCW (-1)
func rotate_build_ghost(delta: int = 1) -> void:
	build_ghost_rotation = (build_ghost_rotation + delta + 4) % 4
	if _build_ghost != null:
		_build_ghost.rotation_dir = build_ghost_rotation
		_build_ghost.queue_redraw()

## Rotate a placed building at the cursor tile (R key outside build mode)
func _try_rotate_building_at_cursor(delta: int) -> void:
	if _chunk_manager == null:
		return
	var tile := _get_cursor_tile()
	var chunk = _chunk_manager.get_chunk_at_world(tile.x, tile.y)
	if chunk == null:
		return
	var local := chunk.world_to_local(tile.x, tile.y)
	var bstate: Dictionary = chunk.get_building_at(local.x, local.y)
	if bstate.is_empty():
		return
	var bid: String = bstate.get("id", "")
	var bdef: Dictionary = GameData.get_building(bid)
	if not bdef.get("rotatable", false):
		EventBus.show_notification.emit("This building cannot be rotated", "warning", 1.5)
		return
	var cur_rot: int = bstate.get("rotation", 0)
	## Dictionaries are reference types in GDScript - this modifies the stored building data
	bstate["rotation"] = (cur_rot + delta + 4) % 4
	chunk.is_dirty = true
	EventBus.show_notification.emit("Building rotated", "info", 0.8)

## Exit build mode without placing
func cancel_build() -> void:
	is_in_build_mode = false
	build_ghost_id = ""
	EventBus.build_menu_toggled.emit(false)
	_free_build_ghost()

# ─────────────────────────────────────────────
# BUILD GHOST
# ─────────────────────────────────────────────

## Spawn a transparent building footprint ghost at the current cursor tile.
## The ghost is a sibling of the Player node so it lives in world-space.
func _create_build_ghost(bdef: Dictionary) -> void:
	_free_build_ghost()
	var ghost := _BuildGhostNode.new()
	ghost.grid_size    = bdef.get("grid_size", Vector2i(1, 1))
	ghost.build_color  = bdef.get("color", Color(0.35, 0.75, 1.0))
	ghost.rotation_dir = build_ghost_rotation
	ghost.z_index      = 20   # Always on top of terrain and buildings
	ghost.z_as_relative = false
	# Add to the same parent as Player so it inherits world-space coords
	get_parent().add_child(ghost)
	_build_ghost = ghost

## Destroy the ghost node if it exists.
func _free_build_ghost() -> void:
	if _build_ghost != null:
		_build_ghost.queue_free()
		_build_ghost = null

## Called every frame to snap the ghost to the cursor tile position.
func _update_build_ghost() -> void:
	if _build_ghost == null:
		return
	# Hide ghost while UI is open (inventory, etc.)
	_build_ghost.visible = not _ui_is_blocking
	if _ui_is_blocking:
		return
	var cursor_tile := _get_cursor_tile()
	_build_ghost.position = Vector2(cursor_tile.x * TILE_SIZE, cursor_tile.y * TILE_SIZE)

## Try to place the current build ghost at a world tile position.
## Returns true on success.
func try_place_building(world_tile: Vector2i) -> bool:
	if not is_in_build_mode or build_ghost_id.is_empty():
		return false

	if _chunk_manager == null:
		push_error("Player: chunk_manager not set — call set_chunk_manager() from Game.gd")
		EventBus.show_notification.emit("Error: World not ready!", "error", 2.0)
		return false

	# Check player has the building item in inventory
	if get_item_count(build_ghost_id) <= 0:
		EventBus.show_notification.emit(
			"Need %s in inventory!" % build_ghost_id.replace("_", " "), "warning", 2.0)
		cancel_build()
		return false

	# Check power cost
	if not consume_power(POWER_COST_BUILD):
		return false

	# Ask chunk manager to validate and place the building
	if _chunk_manager.place_building_at_world(build_ghost_id, world_tile, build_ghost_rotation):
		remove_from_inventory(build_ghost_id, 1)
		EventBus.building_placed.emit(build_ghost_id, world_tile)
		# Stay in build mode for Factorio-style chaining.
		# Auto-cancel if the player has run out of this building item.
		if get_item_count(build_ghost_id) <= 0:
			cancel_build()
		return true
	else:
		# Placement invalid — refund power
		charge(POWER_COST_BUILD)
		EventBus.show_notification.emit("Can't place here!", "warning", 1.5)
		return false

# ─────────────────────────────────────────────
# UPGRADES
# ─────────────────────────────────────────────

## Apply a player upgrade from research.
## Records the upgrade and recalculates all stats from scratch.
func apply_upgrade(upgrade_id: String) -> void:
	if applied_upgrades.has(upgrade_id):
		push_warning("Player: Upgrade '%s' already applied." % upgrade_id)
		return

	var upgrade: Dictionary = GameData.PLAYER_UPGRADES.get(upgrade_id, {})
	if upgrade.is_empty():
		push_error("Player: Unknown upgrade '%s'" % upgrade_id)
		return

	applied_upgrades[upgrade_id] = true
	_recalculate_stats()
	EventBus.player_upgraded.emit(upgrade_id)
	print("Player: Applied upgrade '%s'" % upgrade_id)

## Recalculate all stats from BASE values, then apply research upgrades and equipment.
## Called after equip/unequip or when a research upgrade is applied.
func _recalculate_stats() -> void:
	var pwr_frac: float = get_power_fraction()

	# Reset to base
	mining_speed_multiplier = BASE_MINING_SPEED
	move_speed_multiplier   = 1.0
	solar_gen_rate          = BASE_SOLAR_GEN_RATE
	max_power               = BASE_MAX_POWER
	max_inventory_slots     = BASE_INVENTORY_SIZE

	# Apply research upgrades
	for upgrade_id: String in applied_upgrades:
		var upgrade: Dictionary = GameData.PLAYER_UPGRADES.get(upgrade_id, {})
		var value: float = float(upgrade.get("value", 1.0))
		match upgrade.get("stat", ""):
			"mining_speed_multiplier":        mining_speed_multiplier *= value
			"move_speed_multiplier":          move_speed_multiplier   *= value
			"solar_multiplier":               solar_gen_rate          *= value
			"battery_capacity_multiplier":    max_power               *= value
			"inventory_bonus_slots":          max_inventory_slots     += int(value)

	# Apply equipment stats
	for slot: String in equipped:
		var def: Dictionary = GameData.get_item(equipped[slot])
		if def.has("equip_mining_speed"): mining_speed_multiplier *= float(def["equip_mining_speed"])
		if def.has("equip_move_speed"):   move_speed_multiplier   *= float(def["equip_move_speed"])
		if def.has("equip_solar"):        solar_gen_rate          += float(def["equip_solar"])
		if def.has("equip_battery"):      max_power               += float(def["equip_battery"])

	# Preserve power fraction after capacity changes
	current_power = max_power * pwr_frac

# ─────────────────────────────────────────────
# EQUIPMENT
# ─────────────────────────────────────────────

## Equip an item from the player's inventory into its designated slot.
## Returns true on success.
func equip_item(item_id: String) -> bool:
	var def: Dictionary = GameData.get_item(item_id)
	if def.is_empty() or not def.has("equip_slot"):
		EventBus.show_notification.emit("This item cannot be equipped.", "warning", 1.5)
		return false

	var slot: String = def["equip_slot"]

	# Check the player has this item
	if get_item_count(item_id) < 1:
		EventBus.show_notification.emit("You don't have that item.", "warning", 1.5)
		return false

	# Unequip whatever is in the slot already
	if equipped.has(slot):
		unequip_item(slot)

	# Move item from inventory to equipment
	remove_from_inventory(item_id, 1)
	equipped[slot] = item_id
	_recalculate_stats()
	EventBus.player_inventory_changed.emit(inventory)
	EventBus.show_notification.emit("Equipped: %s" % def.get("name", item_id), "success", 1.5)
	return true

## Unequip the item in the given slot back into the player's inventory.
## Returns true on success.
func unequip_item(slot: String) -> bool:
	if not equipped.has(slot):
		return false

	var item_id: String = equipped[slot]
	equipped.erase(slot)
	add_to_inventory(item_id, 1)
	_recalculate_stats()
	EventBus.player_inventory_changed.emit(inventory)
	return true

## Return the item_id equipped in a slot, or "" if empty.
func get_equipped(slot: String) -> String:
	return equipped.get(slot, "")

# ─────────────────────────────────────────────
# SAVE / LOAD
# ─────────────────────────────────────────────

## Initialize as a completely new player
func initialize_new() -> void:
	position = Vector2.ZERO
	current_power = max_power * 0.8
	inventory.clear()
	applied_upgrades.clear()
	hotbar_visible_count = 1
	hotbar_slot_mapping = [0, 1, 2]
	hotbar_active_slot = 0
	hotbar_active_row = 0
	hotbar_row_scroll = 0
	_init_hotbar()

## Serialize player state for saving
func to_save_data() -> Dictionary:
	return {
		"position": [position.x, position.y],
		"current_power": current_power,
		"max_power": max_power,
		"solar_gen_rate": solar_gen_rate,
		"move_speed_multiplier": move_speed_multiplier,
		"mining_speed_multiplier": mining_speed_multiplier,
		"max_inventory_slots": max_inventory_slots,
		"inventory": inventory,
		"hotbar": hotbar,
		"hotbar_active_row": hotbar_active_row,
		"hotbar_row_scroll": hotbar_row_scroll,
		"hotbar_visible_count": hotbar_visible_count,
		"hotbar_slot_mapping": hotbar_slot_mapping.duplicate(),
		"hotbar_active_slot": hotbar_active_slot,
		"applied_upgrades": applied_upgrades,
		"equipped": equipped,
	}

## Restore player state from save data
func from_save_data(data: Dictionary) -> void:
	var pos_arr: Array = data.get("position", [0.0, 0.0])
	position = Vector2(pos_arr[0], pos_arr[1])
	current_power = data.get("current_power", max_power)
	max_power = data.get("max_power", BASE_MAX_POWER)
	solar_gen_rate = data.get("solar_gen_rate", BASE_SOLAR_GEN_RATE)
	move_speed_multiplier = data.get("move_speed_multiplier", 1.0)
	mining_speed_multiplier = data.get("mining_speed_multiplier", 1.0)
	max_inventory_slots = data.get("max_inventory_slots", BASE_INVENTORY_SIZE)
	inventory = data.get("inventory", {})
	# Upgrade old 10-slot saves to 100-slot format
	var saved_hotbar: Array = data.get("hotbar", [])
	_init_hotbar()
	for i in mini(saved_hotbar.size(), 100):
		hotbar[i] = saved_hotbar[i]
	hotbar_visible_count = clampi(data.get("hotbar_visible_count", 1), 1, 3)
	var saved_mapping: Array = data.get("hotbar_slot_mapping", [])
	if saved_mapping.is_empty():
		# Old save: use hotbar_row_scroll for slot mapping
		var scroll: int = clampi(data.get("hotbar_row_scroll", 0), 0, 7)
		hotbar_slot_mapping = [scroll, scroll + 1, scroll + 2]
		for i in range(3):
			hotbar_slot_mapping[i] = clampi(hotbar_slot_mapping[i], 0, 9)
		hotbar_active_row = clampi(data.get("hotbar_active_row", 0), 0, 9)
		# Find which slot shows the active row
		hotbar_active_slot = 0
		for i in range(hotbar_visible_count):
			if hotbar_slot_mapping[i] == hotbar_active_row:
				hotbar_active_slot = i
				break
	else:
		hotbar_slot_mapping = [0, 1, 2]
		for i in range(mini(saved_mapping.size(), 3)):
			hotbar_slot_mapping[i] = clampi(int(saved_mapping[i]), 0, 9)
		hotbar_active_slot = clampi(data.get("hotbar_active_slot", 0), 0, hotbar_visible_count - 1)
		hotbar_active_row = hotbar_slot_mapping[hotbar_active_slot]
	hotbar_row_scroll = data.get("hotbar_row_scroll", 0)  # Keep for compat
	applied_upgrades = data.get("applied_upgrades", {})
	equipped = data.get("equipped", {})

# ─────────────────────────────────────────────
# HOTBAR HELPERS
# ─────────────────────────────────────────────

## Assign item_id to hotbar[row, col]. Pass "" or null to clear.
func assign_hotbar(row: int, col: int, item_id) -> void:
	if row < 0 or row > 9 or col < 0 or col > 9:
		return
	hotbar[row * 10 + col] = item_id if (item_id is String and item_id != "") else null
	EventBus.player_inventory_changed.emit(inventory)  # Trigger HUD refresh

## Clear a hotbar slot.
func clear_hotbar(row: int, col: int) -> void:
	assign_hotbar(row, col, null)

## Returns item_id at hotbar[row, col], or null.
func get_hotbar_item(row: int, col: int):
	if row < 0 or row > 9 or col < 0 or col > 9:
		return null
	return hotbar[row * 10 + col]

## Returns the item currently selected by keyboard (active row + selected_slot).
func get_selected_hotbar_item():
	return get_hotbar_item(hotbar_active_row, selected_slot)

## Scroll hotbar active slot (X key). Cycles through visible slots.
func scroll_hotbar_rows(direction: int) -> void:
	hotbar_active_slot = (hotbar_active_slot + direction) % hotbar_visible_count
	if hotbar_active_slot < 0:
		hotbar_active_slot += hotbar_visible_count
	hotbar_active_row = hotbar_slot_mapping[hotbar_active_slot]
	EventBus.player_inventory_changed.emit(inventory)

## Set the active row (0-9). Finds matching visible slot or slot 0.
func set_hotbar_active_row(row: int) -> void:
	hotbar_active_row = clamp(row, 0, 9)
	for i in range(hotbar_visible_count):
		if hotbar_slot_mapping[i] == hotbar_active_row:
			hotbar_active_slot = i
			EventBus.player_inventory_changed.emit(inventory)
			return
	hotbar_active_slot = 0
	EventBus.player_inventory_changed.emit(inventory)

## Set how many hotbar rows to show (1-3). Per-save.
func set_hotbar_visible_count(count: int) -> void:
	hotbar_visible_count = clampi(count, 1, 3)
	hotbar_active_slot = clampi(hotbar_active_slot, 0, hotbar_visible_count - 1)
	hotbar_active_row = hotbar_slot_mapping[hotbar_active_slot]
	EventBus.player_inventory_changed.emit(inventory)
	EventBus.hotbar_config_changed.emit()

## Replace visible slot slot_idx (0,1,2) with hotbar row row (0-9).
func set_hotbar_slot_mapping(slot_idx: int, row: int) -> void:
	if slot_idx < 0 or slot_idx > 2:
		return
	hotbar_slot_mapping[slot_idx] = clamp(row, 0, 9)
	if hotbar_active_slot == slot_idx:
		hotbar_active_row = hotbar_slot_mapping[slot_idx]
	EventBus.player_inventory_changed.emit(inventory)

## Set active visible slot (0, 1, or 2).
func set_hotbar_active_slot(slot: int) -> void:
	hotbar_active_slot = clampi(slot, 0, hotbar_visible_count - 1)
	hotbar_active_row = hotbar_slot_mapping[hotbar_active_slot]
	EventBus.player_inventory_changed.emit(inventory)

## Enter build mode for a building item. Returns true if successful.
func enter_build_mode_for(item_id: String) -> bool:
	if not GameData.is_building(item_id):
		return false
	if inventory.get(item_id, 0) <= 0:
		EventBus.show_notification.emit("No %s in inventory." % GameData.get_item(item_id).get("name", item_id), "warning", 2.0)
		return false
	start_build(item_id)
	return true

# ─────────────────────────────────────────────
# VISUAL (placeholder sprite)
# ─────────────────────────────────────────────

func _build_visual() -> void:
	## Create a simple geometric placeholder for the player.
	## Replace with actual sprite/animation when art is ready.

	_visual = Node2D.new()
	add_child(_visual)

	# Body rectangle (main bot chassis)
	# We draw using a _DrawNode helper
	var draw := _PlayerDrawNode.new()
	_visual.add_child(draw)

	# Add a collision shape (required for CharacterBody2D)
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(40, 40)
	collision.shape = shape
	add_child(collision)

## Inner class for drawing the player placeholder
class _PlayerDrawNode extends Node2D:
	func _draw() -> void:
		# Bot body: dark metallic rectangle
		draw_rect(Rect2(-20, -24, 40, 40), Color(0.30, 0.35, 0.45))
		# Antenna
		draw_rect(Rect2(-3, -34, 6, 12), Color(0.40, 0.45, 0.55))
		draw_circle(Vector2(0, -38), 5, Color(0.90, 0.60, 0.08))  # Amber top light
		# Eyes
		draw_rect(Rect2(-12, -16, 8, 6), Color(0.20, 0.80, 0.95))
		draw_rect(Rect2(4, -16, 8, 6), Color(0.20, 0.80, 0.95))
		# Arms
		draw_rect(Rect2(-28, -14, 8, 20), Color(0.25, 0.30, 0.40))
		draw_rect(Rect2(20, -14, 8, 20), Color(0.25, 0.30, 0.40))
		# Legs
		draw_rect(Rect2(-14, 16, 10, 16), Color(0.25, 0.30, 0.40))
		draw_rect(Rect2(4, 16, 10, 16), Color(0.25, 0.30, 0.40))
		# Solar panel on back (shown as blue stripe)
		draw_rect(Rect2(-18, -22, 36, 8), Color(0.15, 0.25, 0.70))

## Inner class: transparent building footprint ghost drawn at the cursor tile.
## Created/destroyed by _create_build_ghost() / _free_build_ghost().
class _BuildGhostNode extends Node2D:
	## Building footprint size in tiles
	var grid_size: Vector2i = Vector2i(1, 1)
	## Tint color taken from the building's "color" field in GameData
	var build_color: Color = Color(0.35, 0.75, 1.0)
	## Current rotation: 0=right, 1=down, 2=left, 3=up
	var rotation_dir: int = 0

	func _draw() -> void:
		const TS := 32  # Must match TILE_SIZE
		var w: float = grid_size.x * TS
		var h: float = grid_size.y * TS

		# Semi-transparent colored fill
		var fill := Color(build_color.r, build_color.g, build_color.b, 0.28)
		draw_rect(Rect2(0, 0, w, h), fill)

		# Bright outer border (2px double ring)
		var border := build_color.lightened(0.35)
		border.a = 0.90
		for i in range(2):
			draw_rect(Rect2(i, i, w - i * 2, h - i * 2), border, false)

		# Inner cross-hatch to signal "click to place here"
		draw_line(Vector2(6, 6), Vector2(w - 6, h - 6), Color(1, 1, 1, 0.18), 1.0)
		draw_line(Vector2(w - 6, 6), Vector2(6, h - 6), Color(1, 1, 1, 0.18), 1.0)

		# Direction arrow pointing in the facing direction
		var cx: float = w * 0.5
		var cy: float = h * 0.5
		var arrow_len: float = minf(w, h) * 0.30
		const DIRS: Array = [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]
		var dir: Vector2 = DIRS[rotation_dir]
		var tip := Vector2(cx + dir.x * arrow_len, cy + dir.y * arrow_len)
		var base := Vector2(cx - dir.x * arrow_len * 0.3, cy - dir.y * arrow_len * 0.3)
		var perp := Vector2(-dir.y, dir.x) * arrow_len * 0.25
		var arrow_color := Color(1.0, 1.0, 0.2, 0.85)
		draw_line(base, tip, arrow_color, 3.0)
		# Arrowhead triangle
		var wing1 := tip - dir * arrow_len * 0.35 + perp
		var wing2 := tip - dir * arrow_len * 0.35 - perp
		draw_colored_polygon([tip, wing1, wing2], arrow_color)
