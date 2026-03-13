## Building.gd
## ============================================================
## BUILDING BASE CLASS
## ============================================================
## The base class for all placeable buildings in the game.
##
## IMPORTANT DESIGN NOTE:
## ----------------------
## Buildings in PowerSource follow a DATA-DRIVEN approach.
## The actual building DATA lives in:
##   - GameData.BUILDINGS  (static definition)
##   - Chunk.placed_buildings  (runtime state per-placement)
##
## Building.gd is used for the SCENE NODE that represents a
## building visually in the world. Not all placed buildings
## have an active Node - only those in loaded chunks.
##
## For buildings that need per-frame behavior (animations,
## particle effects, sounds), they have a Node. Others are
## purely data-driven and simulated by the tick system.
##
## INPUTS / OUTPUTS:
## -----------------
## Buildings don't directly know about belts or inserters.
## They expose "slots" (input/output inventory).
## Inserters move items in/out of these slots.
## This makes buildings "agnostic" to their logistics setup.
##
## POWER:
## ------
## Buildings don't directly connect to the grid.
## PowerSystem scans nearby poles and connects automatically.
## Buildings check their power level from their state dict.
## ============================================================

class_name Building
extends Node2D

# ─────────────────────────────────────────────
# EXPORTED PROPERTIES
# ─────────────────────────────────────────────

## The building definition ID (key into GameData.BUILDINGS)
@export var building_id: String = ""

# ─────────────────────────────────────────────
# STATE REFERENCE
# ─────────────────────────────────────────────

## Reference to this building's state dictionary in the chunk.
## This is the "source of truth" for building data.
## The node reads from this dict, the simulation writes to it.
var state: Dictionary = {}

## The chunk this building is in
var chunk_ref: Chunk = null

## The tile position (top-left corner) in world coordinates
var world_tile_pos: Vector2i = Vector2i.ZERO

# ─────────────────────────────────────────────
# CACHED DEFINITION
# ─────────────────────────────────────────────

## Cached building definition for performance
var _bdef: Dictionary = {}

# ─────────────────────────────────────────────
# VISUAL
# ─────────────────────────────────────────────

## Placeholder draw node
var _draw_node: Node2D = null

## Whether the building is visually "active" (animated)
var _visual_active: bool = false

## True while the build timer is still counting down
var _is_constructing: bool = false

# ─────────────────────────────────────────────
# DECONSTRUCTION
# ─────────────────────────────────────────────

## How long (seconds) the player must hold RMB to deconstruct
const DECON_TIME := 0.5

## True while the player is holding RMB to deconstruct
var _is_deconstructing: bool = false

## Accumulated hold time (0 → DECON_TIME)
var _decon_timer: float = 0.0

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	if building_id.is_empty():
		return
	_bdef = GameData.get_building(building_id)
	_create_visual()
	_try_load_sprite()

## Called by ChunkManager when creating the visual node
func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	building_id = bid
	world_tile_pos = tile_pos
	state = bstate
	chunk_ref = chunk
	_bdef = GameData.get_building(bid)

	# Position LOCAL to the chunk_node (which is already offset to the chunk's
	# world-space origin).  Using world tile coords here would double-count the
	# chunk offset and place the node 1–N chunks off-screen for every chunk
	# other than (0,0).
	var local_x := tile_pos.x - chunk.chunk_x * Chunk.SIZE
	var local_y := tile_pos.y - chunk.chunk_y * Chunk.SIZE
	position = Vector2(local_x * ChunkManager.TILE_SIZE, local_y * ChunkManager.TILE_SIZE)

	_create_visual()
	_try_load_sprite()
	_setup_radar_visual()
	_setup_drone_visual()
	_setup_collision()

func _process(delta: float) -> void:
	# ── Deconstruction timer (takes priority over everything) ────────────
	if _is_deconstructing:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_decon_timer += delta
			if _draw_node:
				_draw_node.queue_redraw()
			if _decon_timer >= DECON_TIME:
				# Deconstruction complete — signal Game.gd to remove + refund
				_is_deconstructing = false
				_decon_timer = 0.0
				EventBus.ui_blocking_input.emit(false)
				EventBus.deconstruct_building_requested.emit(world_tile_pos)
				return
		else:
			# Player released RMB early — cancel
			_cancel_deconstruction()
		return   # Hold all other logic while deconstructing

	# ── Construction timer ───────────────────────────────────
	if state.get("under_construction", false):
		_is_constructing = true
		var build_time: float = maxf(state.get("construction_time", 3.0), 0.1)
		var progress: float = state.get("construction_progress", 0.0)
		progress = minf(progress + delta / build_time, 1.0)
		state["construction_progress"] = progress
		if progress >= 1.0:
			state["under_construction"] = false
			if chunk_ref:
				chunk_ref.is_dirty = true
		if _draw_node:
			_draw_node.queue_redraw()
		return   # Don't sync active state while building is being constructed

	_is_constructing = false

	# ── Normal visual sync ───────────────────────────────────
	var is_active: bool = state.get("active", false)
	if is_active != _visual_active:
		_visual_active = is_active
		_on_active_changed(is_active)

# ─────────────────────────────────────────────
# VISUAL CREATION
# ─────────────────────────────────────────────

func _create_visual() -> void:
	## Create placeholder visual. Subclasses override for custom looks.
	if _draw_node != null:
		_draw_node.queue_free()

	_draw_node = _BuildingDrawNode.new()
	(_draw_node as _BuildingDrawNode).building = self
	add_child(_draw_node)

## Load and display a sprite from the building definition's "sprite" / "sprite_fallback"
## paths if any asset exists. Called after _create_visual() so subclasses can override
## the procedural draw without this being affected.
func _try_load_sprite() -> void:
	var tex: Texture2D = GameData.load_texture(
		_bdef.get("sprite", ""),
		_bdef.get("sprite_fallback", "")
	)
	if tex == null:
		return
	## Remove any existing sprite so we don't double-up on hot-reload
	var existing: Node = get_node_or_null("_BuildingSprite")
	if existing:
		existing.queue_free()
	var sp := Sprite2D.new()
	sp.name = "_BuildingSprite"
	sp.centered = false
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sp.texture = tex
	add_child(sp)

## Attach a RadarVisual child node if this is a radar building.
func _setup_radar_visual() -> void:
	if not _bdef.get("is_radar", false):
		return
	var existing: Node = get_node_or_null("_RadarVisual")
	if existing:
		return
	var rv := RadarVisual.new()
	rv.name = "_RadarVisual"
	add_child(rv)
	rv.setup(self)

## Attach a DroneVisual child node if this building has drones.
func _setup_drone_visual() -> void:
	if _bdef.get("drone_count", 0) <= 0:
		return
	var existing: Node = get_node_or_null("_DroneVisual")
	if existing:
		return
	var dv := DroneVisual.new()
	dv.name = "_DroneVisual"
	add_child(dv)
	dv.setup(self)


func _setup_collision() -> void:
	## Create a collision area for mouse interaction
	var area := Area2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()

	var grid_size: Vector2i = _bdef.get("grid_size", Vector2i(1, 1))
	rect.size = Vector2(
		grid_size.x * ChunkManager.TILE_SIZE - 4,
		grid_size.y * ChunkManager.TILE_SIZE - 4
	)
	shape.shape = rect
	# Center the shape in the building's tiles
	shape.position = Vector2(rect.size.x / 2.0, rect.size.y / 2.0)

	area.add_child(shape)
	add_child(area)
	area.input_event.connect(_on_mouse_input)

func _on_active_changed(active: bool) -> void:
	## Called when building turns on or off.
	## Subclasses can override to play animations, particles, etc.
	if _draw_node:
		_draw_node.queue_redraw()

func _on_mouse_input(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			EventBus.open_building_ui.emit(world_tile_pos)

		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed and not _is_deconstructing:
				## Start the deconstruction hold timer.
				## Close any open building UI and block player mining while holding.
				EventBus.close_building_ui.emit()
				_is_deconstructing = true
				_decon_timer = 0.0
				EventBus.ui_blocking_input.emit(true)
				if _draw_node:
					_draw_node.queue_redraw()
			elif not event.pressed and _is_deconstructing:
				## Player released before the timer finished — cancel
				_cancel_deconstruction()

func _cancel_deconstruction() -> void:
	_is_deconstructing = false
	_decon_timer = 0.0
	EventBus.ui_blocking_input.emit(false)
	if _draw_node:
		_draw_node.queue_redraw()

# ─────────────────────────────────────────────
# INVENTORY ACCESS (for inserters)
# ─────────────────────────────────────────────

## Try to remove an item from the building's output inventory
func take_output(item_id: String = "", count: int = 1) -> Dictionary:
	var inv_out: Dictionary = state.get("inventory_out", {})

	if item_id.is_empty():
		# Take any item
		if inv_out.is_empty():
			return {}
		item_id = inv_out.keys()[0]

	var available: int = inv_out.get(item_id, 0)
	if available <= 0:
		return {}

	var taken: int = mini(count, available)
	inv_out[item_id] -= taken
	if inv_out[item_id] <= 0:
		inv_out.erase(item_id)
	state["inventory_out"] = inv_out
	return {item_id: taken}

## Try to add an item to the building's input inventory
func give_input(item_id: String, count: int) -> int:
	var inv_in: Dictionary = state.get("inventory_in", {})
	var input_slots: int = _bdef.get("input_slots", 1)

	# Simple stack logic: one type per slot
	var existing: int = inv_in.get(item_id, 0)

	# Check if there's room
	var types_used: int = inv_in.size()
	var has_existing_slot: bool = existing > 0

	if not has_existing_slot and types_used >= input_slots:
		return 0  # No slot for this item type

	# Add to slot (no stack size limit for building inputs)
	var max_in_slot: int = 50  # Items per building input slot
	var space: int = max_in_slot - existing
	var actually_added: int = mini(count, space)

	if actually_added <= 0:
		return 0

	inv_in[item_id] = existing + actually_added
	state["inventory_in"] = inv_in
	return actually_added

# ─────────────────────────────────────────────
# INNER CLASS: DRAWING
# ─────────────────────────────────────────────

class _BuildingDrawNode extends Node2D:
	var building: Building = null

	func _draw() -> void:
		if building == null:
			return

		var bdef: Dictionary = building._bdef
		var grid_size: Vector2i = bdef.get("grid_size", Vector2i(1, 1))
		var ts := ChunkManager.TILE_SIZE

		# Building bounds
		var width := grid_size.x * ts
		var height := grid_size.y * ts

		# Base color
		var base_color: Color = bdef.get("color", Color(0.4, 0.4, 0.5))
		var is_active: bool = building.state.get("active", false)
		var under_construction: bool = building.state.get("under_construction", false)

		# While under construction: dim the body, skip active indicator
		var draw_color := base_color.darkened(0.45) if under_construction else base_color
		draw_rect(Rect2(2, 2, width - 4, height - 4), draw_color)

		# Draw border
		var border_color: Color
		if under_construction:
			border_color = Color(0.80, 0.65, 0.10, 0.9)   # amber during construction
		elif is_active:
			border_color = base_color.lightened(0.3)
		else:
			border_color = base_color.darkened(0.3)
		for i in range(2):
			draw_rect(Rect2(i, i, width - i * 2, height - i * 2), border_color, false)

		if under_construction:
			# ── Construction progress bar ──────────────────────
			const BAR_H := 8
			const BAR_PAD := 4
			var progress: float = building.state.get("construction_progress", 0.0)
			var bar_y: float = height - BAR_H - BAR_PAD
			var bar_w: float = width - BAR_PAD * 2

			# Track (dark)
			draw_rect(Rect2(BAR_PAD, bar_y, bar_w, BAR_H), Color(0.15, 0.15, 0.15, 0.85))
			# Fill (amber → green as it completes)
			var fill_color := Color(0.95, 0.70, 0.10).lerp(Color(0.20, 0.85, 0.40), progress)
			draw_rect(Rect2(BAR_PAD, bar_y, bar_w * progress, BAR_H), fill_color)
			# Border around bar
			draw_rect(Rect2(BAR_PAD, bar_y, bar_w, BAR_H), Color(0.6, 0.6, 0.6, 0.5), false)

			# "BUILDING…" label
			var font := ThemeDB.get_default_theme().default_font
			draw_string(font, Vector2(6, bar_y - 2), "BUILDING...",
				HORIZONTAL_ALIGNMENT_LEFT, width - 12, 10, Color(0.95, 0.75, 0.10, 0.9))
		else:
			# Draw active indicator dot
			if is_active:
				draw_circle(Vector2(width - 12, 12), 6, Color(0.20, 0.85, 0.45))
			else:
				draw_circle(Vector2(width - 12, 12), 6, Color(0.50, 0.20, 0.20))

		# Draw building name
		var font := ThemeDB.get_default_theme().default_font
		var name_text: String = bdef.get("name", building.building_id)
		draw_string(font, Vector2(6, height / 2 + 6), name_text,
			HORIZONTAL_ALIGNMENT_LEFT, width - 12, 12, Color(1, 1, 1, 0.8))

		# ── Deconstruction overlay (drawn last — appears on top) ─────────
		if building._is_deconstructing:
			const DECON_BAR_H  := 8
			const DECON_BAR_PAD := 4
			var decon_progress: float = building._decon_timer / Building.DECON_TIME

			# Red tint over the whole building
			draw_rect(Rect2(2, 2, width - 4, height - 4), Color(0.75, 0.10, 0.10, 0.30))
			# Red border flash
			for i: int in range(2):
				draw_rect(Rect2(i, i, width - i * 2, height - i * 2),
					Color(0.90, 0.20, 0.20, 0.80), false)

			# Progress bar (top of building, fills left → right)
			var bar_y := float(DECON_BAR_PAD)
			var bar_w := float(width - DECON_BAR_PAD * 2)
			draw_rect(Rect2(DECON_BAR_PAD, bar_y, bar_w, DECON_BAR_H),
				Color(0.15, 0.05, 0.05, 0.88))
			draw_rect(Rect2(DECON_BAR_PAD, bar_y, bar_w * decon_progress, DECON_BAR_H),
				Color(0.95, 0.25, 0.25))
			draw_rect(Rect2(DECON_BAR_PAD, bar_y, bar_w, DECON_BAR_H),
				Color(0.60, 0.20, 0.20, 0.60), false)

			# "REMOVING…" label below the bar
			var dfont := ThemeDB.get_default_theme().default_font
			draw_string(dfont,
				Vector2(DECON_BAR_PAD, bar_y + DECON_BAR_H + 10),
				"REMOVING...",
				HORIZONTAL_ALIGNMENT_LEFT, width - DECON_BAR_PAD * 2,
				10, Color(0.95, 0.35, 0.35, 0.95))
