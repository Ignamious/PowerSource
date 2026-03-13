## Inserter.gd
## ============================================================
## INSERTER BUILDING
## ============================================================
## Inserters are robotic arms that pick up items from one
## location and deposit them into another.
##
## INSERTER TYPES (defined in GameData):
##   inserter_basic  - slow, 1 reach, cheap
##   inserter_fast   - faster, 1 reach, moderate cost
##   inserter_filter - fast, can filter a specific item type
##   inserter_long   - basic speed, 2 reach (spans across belts)
##
## HOW INSERTERS WORK:
## -------------------
## 1. The inserter has a SOURCE (pickup side) and DESTINATION (drop side).
## 2. Direction is set by rotation:
##    - EAST: picks up from the WEST, drops to the EAST
##    - etc.
## 3. Every 1/speed seconds, the inserter arm swings from source to dest.
## 4. Source can be:
##    - A belt (uses BeltSystem.extract_item)
##    - A building's output inventory (uses Building.take_output)
##    - The ground (future: picks up dropped items)
## 5. Destination can be:
##    - A belt (uses BeltSystem.insert_item)
##    - A building's input inventory (uses Building.give_input)
##
## FILTER INSERTERS:
## -----------------
## Only pick up items matching their filter_item. Useful for sorting.
##
## VISUAL:
## -------
## Placeholder shows the arm as two lines with a small hand:
## - Arm sweeping from source side to destination side
## - Item color shown at the hand tip when carrying
## ============================================================

class_name Inserter
extends Building

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## How many tiles away the arm can reach (1 = adjacent tile)
const DEFAULT_REACH := 1

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Arm animation progress (0.0 = at source, 1.0 = at destination)
var _arm_progress: float = 0.0

## Whether arm is currently moving toward destination (true) or source (false)
var _arm_going_to_dest: bool = true

## The item currently held by the inserter arm (visual only)
var _held_item: String = ""

## Cached references to neighboring buildings (updated when placed)
var _source_building: Building = null
var _dest_building: Building = null

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	super.initialize(bid, tile_pos, bstate, chunk)

	## Initialize state fields for inserter-specific data
	if not state.has("filter_item"):
		state["filter_item"] = ""   # Empty = pick up anything
	if not state.has("holding"):
		state["holding"] = ""       # Item currently held by arm

	## Register with BeltSystem for simulation
	var rotation: int = bstate.get("rotation", GameData.Rotation.EAST)
	var speed: float  = _bdef.get("insert_speed", 0.83)  # items/sec
	var reach: int    = _bdef.get("insert_reach", DEFAULT_REACH)

	var belt_sys := _get_belt_system()
	if belt_sys:
		belt_sys.register_inserter(tile_pos, rotation, speed, reach)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		var belt_sys := _get_belt_system()
		if belt_sys:
			belt_sys.unregister_inserter(world_tile_pos)

func _process(delta: float) -> void:
	super._process(delta)

	## Animate the arm smoothly
	var speed: float = _bdef.get("insert_speed", 0.83)
	var arm_speed := speed * 2.0  ## Full sweep = 2x cycle speed

	if _arm_going_to_dest:
		_arm_progress = min(_arm_progress + arm_speed * delta, 1.0)
		if _arm_progress >= 1.0:
			_arm_going_to_dest = false
			## Simulate drop when arm reaches destination
			_held_item = state.get("holding", "")
	else:
		_arm_progress = max(_arm_progress - arm_speed * delta, 0.0)
		if _arm_progress <= 0.0:
			_arm_going_to_dest = true
			_held_item = ""

	if _draw_node:
		_draw_node.queue_redraw()

# ─────────────────────────────────────────────
# HELPERS
# ─────────────────────────────────────────────

func _get_belt_system() -> BeltSystem:
	if not is_inside_tree():
		return null
	return get_tree().root.find_child("BeltSystem", true, false) as BeltSystem

## Get the world tile position of the source (pickup) tile
func get_source_tile() -> Vector2i:
	var rotation: int = state.get("rotation", GameData.Rotation.EAST)
	var reach: int = _bdef.get("insert_reach", DEFAULT_REACH)
	## Source is BEHIND the inserter (opposite direction)
	var opp := (rotation + 2) % 4
	return _offset_in_direction(world_tile_pos, opp, reach)

## Get the world tile position of the destination (drop) tile
func get_dest_tile() -> Vector2i:
	var rotation: int = state.get("rotation", GameData.Rotation.EAST)
	var reach: int = _bdef.get("insert_reach", DEFAULT_REACH)
	return _offset_in_direction(world_tile_pos, rotation, reach)

func _offset_in_direction(pos: Vector2i, dir: int, dist: int) -> Vector2i:
	match dir:
		GameData.Rotation.NORTH: return Vector2i(pos.x, pos.y - dist)
		GameData.Rotation.EAST:  return Vector2i(pos.x + dist, pos.y)
		GameData.Rotation.SOUTH: return Vector2i(pos.x, pos.y + dist)
		GameData.Rotation.WEST:  return Vector2i(pos.x - dist, pos.y)
		_: return pos

# ─────────────────────────────────────────────
# VISUAL
# ─────────────────────────────────────────────

func _create_visual() -> void:
	if _draw_node != null:
		_draw_node.queue_free()
	_draw_node = _InserterDrawNode.new()
	(_draw_node as _InserterDrawNode).inserter = self
	add_child(_draw_node)

# ─────────────────────────────────────────────
# INNER CLASS: INSERTER DRAWING
# ─────────────────────────────────────────────

class _InserterDrawNode extends Node2D:
	var inserter: Inserter = null

	func _draw() -> void:
		if inserter == null:
			return

		var ts := ChunkManager.TILE_SIZE
		var base_color: Color = inserter._bdef.get("color", Color(0.6, 0.6, 0.20))
		var rotation: int = inserter.state.get("rotation", 1)
		var progress: float = inserter._arm_progress  # 0.0 = source, 1.0 = dest

		## ── Background tile ──
		draw_rect(Rect2(1, 1, ts - 2, ts - 2), base_color.darkened(0.4))
		draw_rect(Rect2(0, 0, ts, ts), Color(0,0,0,0.4), false)

		## ── Base circle ──
		var cx := ts * 0.5
		var cy := ts * 0.5
		draw_circle(Vector2(cx, cy), 10, base_color)

		## ── Arm (from center toward source/dest based on progress) ──
		## Arm sweeps from source angle (-1.0) to dest angle (+1.0)
		## We'll represent the two positions as angles based on rotation

		## Source direction (behind inserter)
		var source_dir := (rotation + 2) % 4
		var src_angle := _dir_to_angle(source_dir)
		var dst_angle := _dir_to_angle(rotation)

		## Interpolate current arm angle
		var arm_angle := lerp_angle(src_angle, dst_angle, progress)
		var arm_len := ts * 0.38
		var arm_end := Vector2(cx + cos(arm_angle) * arm_len, cy + sin(arm_angle) * arm_len)

		## Draw arm
		var arm_color := base_color.lightened(0.3)
		draw_line(Vector2(cx, cy), arm_end, arm_color, 5.0)

		## Draw hand (small circle at tip)
		draw_circle(arm_end, 6, arm_color)

		## ── Held item indicator ──
		if not inserter._held_item.is_empty():
			var item_def := GameData.get_item(inserter._held_item)
			var item_color: Color = item_def.get("color", Color(0.5, 0.5, 0.5))
			draw_circle(arm_end, 5, item_color)

		## ── Source/destination indicator lines ──
		var src_end := Vector2(cx + cos(src_angle) * (ts * 0.48), cy + sin(src_angle) * (ts * 0.48))
		var dst_end := Vector2(cx + cos(dst_angle) * (ts * 0.48), cy + sin(dst_angle) * (ts * 0.48))
		draw_line(src_end, src_end + Vector2(cos(src_angle)*4, sin(src_angle)*4),
			Color(0.8, 0.3, 0.3, 0.7), 2.0)  ## Red = source side
		draw_line(dst_end, dst_end + Vector2(cos(dst_angle)*4, sin(dst_angle)*4),
			Color(0.3, 0.8, 0.3, 0.7), 2.0)  ## Green = destination side

		## ── Filter indicator (purple square if filter is set) ──
		var filter: String = inserter.state.get("filter_item", "")
		if not filter.is_empty():
			var fi := GameData.get_item(filter)
			draw_rect(Rect2(4, 4, 12, 12), fi.get("color", Color.PURPLE))
			draw_rect(Rect2(4, 4, 12, 12), Color.WHITE, false)

	func _dir_to_angle(dir: int) -> float:
		## Convert rotation direction to angle in radians
		## (right = 0, down = PI/2, left = PI, up = -PI/2)
		match dir:
			0: return -PI * 0.5  ## North = up
			1: return 0.0        ## East  = right
			2: return PI * 0.5   ## South = down
			3: return PI         ## West  = left
			_: return 0.0
