## Belt.gd
## ============================================================
## CONVEYOR BELT BUILDING
## ============================================================
## Belts automatically move items in one direction.
## They are 1×1 buildings (the exception to the no-1x1 rule)
## because they form continuous item-transport networks.
##
## BELT TIERS (defined in GameData):
##   belt_basic   - 1 item/sec, cheap
##   belt_fast    - 3 items/sec, moderate cost
##   belt_express - 6 items/sec, expensive
##
## HOW BELTS WORK:
## ---------------
## 1. Belt is placed and registered with BeltSystem.
## 2. Inserters place items onto belts.
## 3. Every tick, BeltSystem moves items one tile in the belt's
##    direction if the next tile has space.
## 4. If the next tile is full, the belt is "jammed."
## 5. Items can wrap from belt → belt, or belt → building input.
##
## ROTATION:
## ---------
## Belts have a direction (NORTH/EAST/SOUTH/WEST).
## Items on the belt travel in that direction.
## Press R to rotate before placing.
##
## VISUAL:
## -------
## Placeholder shows:
## - Colored rectangle (color = belt tier)
## - Arrow indicating belt direction
## - Animated item dots sliding along the belt
## - Jam indicator if belt is blocked
## ============================================================

class_name Belt
extends Building

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Animation: how fast the "lane lines" scroll to show belt movement
const LANE_SCROLL_SPEED := 0.5  # tiles worth of scroll per second

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Visual scroll offset for the animated lane stripes
var _lane_offset: float = 0.0

## Is this belt visually showing a jam?
var _jammed: bool = false

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	## Connect to belt jam signal
	EventBus.belt_jammed.connect(_on_belt_jammed)
	super._ready()

func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	super.initialize(bid, tile_pos, bstate, chunk)

	## Register this belt with BeltSystem so it gets simulated
	var rotation: int = bstate.get("rotation", GameData.Rotation.EAST)
	var speed: float  = _bdef.get("belt_speed", 1.0)

	## BeltSystem is a singleton found via the scene tree
	var belt_sys := _get_belt_system()
	if belt_sys:
		belt_sys.register_belt(tile_pos, rotation, speed)

func _notification(what: int) -> void:
	## When this node is removed from the scene, unregister from BeltSystem
	if what == NOTIFICATION_PREDELETE:
		_unregister_from_belt_system()

func _process(delta: float) -> void:
	super._process(delta)

	## Animate lane scroll when active (not jammed, not powerless)
	if state.get("active", false) and not _jammed:
		_lane_offset += LANE_SCROLL_SPEED * delta
		if _lane_offset >= 1.0:
			_lane_offset -= 1.0
		if _draw_node:
			_draw_node.queue_redraw()

# ─────────────────────────────────────────────
# BELT SYSTEM INTEGRATION
# ─────────────────────────────────────────────

func _get_belt_system() -> BeltSystem:
	## Guard: get_tree() returns null during NOTIFICATION_PREDELETE
	if not is_inside_tree():
		return null
	## Walk the scene tree to find BeltSystem
	## This works because BeltSystem is a child of the Game node
	var game := get_tree().get_first_node_in_group("game_systems")
	if game:
		return game.get_node_or_null("BeltSystem") as BeltSystem
	## Fallback: search from root
	return get_tree().root.find_child("BeltSystem", true, false) as BeltSystem

func _unregister_from_belt_system() -> void:
	var belt_sys := _get_belt_system()
	if belt_sys:
		belt_sys.unregister_belt(world_tile_pos)

# ─────────────────────────────────────────────
# SIGNAL HANDLERS
# ─────────────────────────────────────────────

func _on_belt_jammed(jammed_tile: Vector2i) -> void:
	## Update jam visual if this is the belt that jammed
	if jammed_tile == world_tile_pos:
		_jammed = true
		if _draw_node:
			_draw_node.queue_redraw()
	else:
		## If the tile AHEAD of this one unjammed, we may be free again
		_jammed = false

# ─────────────────────────────────────────────
# VISUAL (custom belt appearance)
# ─────────────────────────────────────────────

func _create_visual() -> void:
	if _draw_node != null:
		_draw_node.queue_free()
	_draw_node = _BeltDrawNode.new()
	(_draw_node as _BeltDrawNode).belt = self
	add_child(_draw_node)

# ─────────────────────────────────────────────
# INNER CLASS: BELT DRAWING
# ─────────────────────────────────────────────

class _BeltDrawNode extends Node2D:
	var belt: Belt = null

	func _draw() -> void:
		if belt == null:
			return

		var ts := ChunkManager.TILE_SIZE
		var base_color: Color = belt._bdef.get("color", Color(0.55, 0.50, 0.15))
		var rotation: int = belt.state.get("rotation", 1)
		var is_active: bool = belt.state.get("active", true)
		var jammed: bool = belt._jammed

		## ── Belt body (dark strip) ──
		var body_color := base_color.darkened(0.3) if jammed else base_color
		draw_rect(Rect2(0, 0, ts, ts), body_color)

		## ── Lane stripes (animated to show movement direction) ──
		## These are short dark lines perpendicular to the belt direction,
		## spaced evenly, scrolling in the belt direction.
		var stripe_color := base_color.lightened(0.4) if is_active else base_color.darkened(0.1)
		_draw_moving_stripes(ts, rotation, stripe_color, belt._lane_offset)

		## ── Direction arrow ──
		var arrow_color := Color(1, 1, 1, 0.9) if is_active else Color(0.5, 0.5, 0.5, 0.6)
		_draw_direction_arrow(ts, rotation, arrow_color)

		## ── Jam indicator (orange X) ──
		if jammed:
			draw_line(Vector2(8, 8), Vector2(ts - 8, ts - 8), Color(1.0, 0.4, 0.0), 3.0)
			draw_line(Vector2(ts - 8, 8), Vector2(8, ts - 8), Color(1.0, 0.4, 0.0), 3.0)

		## ── Border ──
		draw_rect(Rect2(0, 0, ts, ts), Color(0, 0, 0, 0.5), false)

	func _draw_moving_stripes(ts: int, rotation: int, color: Color, offset: float) -> void:
		## Draw 4 stripes that scroll in the belt's direction
		var stripe_count := 4
		var stripe_gap := float(ts) / stripe_count
		var stripe_thickness := 3.0

		for i in range(stripe_count + 1):
			## Each stripe moves forward by offset fraction of a gap
			var pos := fmod(i * stripe_gap + offset * stripe_gap, float(ts))
			if rotation == 0 or rotation == 2:
				## North/South: horizontal stripes
				draw_line(Vector2(4, pos), Vector2(ts - 4, pos), color, stripe_thickness)
			else:
				## East/West: vertical stripes
				draw_line(Vector2(pos, 4), Vector2(pos, ts - 4), color, stripe_thickness)

	func _draw_direction_arrow(ts: int, rotation: int, color: Color) -> void:
		## Draw a triangle arrow pointing in the belt's direction
		var cx := ts * 0.5
		var cy := ts * 0.5
		var hs := ts * 0.18  # half-size of arrow

		var tip   := Vector2.ZERO
		var left  := Vector2.ZERO
		var right := Vector2.ZERO

		match rotation:
			0:  ## North
				tip   = Vector2(cx,      cy - hs)
				left  = Vector2(cx - hs, cy + hs * 0.5)
				right = Vector2(cx + hs, cy + hs * 0.5)
			1:  ## East
				tip   = Vector2(cx + hs, cy)
				left  = Vector2(cx - hs * 0.5, cy - hs)
				right = Vector2(cx - hs * 0.5, cy + hs)
			2:  ## South
				tip   = Vector2(cx,      cy + hs)
				left  = Vector2(cx + hs, cy - hs * 0.5)
				right = Vector2(cx - hs, cy - hs * 0.5)
			3:  ## West
				tip   = Vector2(cx - hs, cy)
				left  = Vector2(cx + hs * 0.5, cy + hs)
				right = Vector2(cx + hs * 0.5, cy - hs)

		draw_colored_polygon(PackedVector2Array([tip, left, right]), color)
