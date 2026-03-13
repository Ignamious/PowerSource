## PowerPole.gd
## ============================================================
## POWER POLE BUILDING
## ============================================================
## Power poles distribute electricity from generators to consumers.
## They form the "grid" that all powered buildings connect to.
##
## POWER POLE TYPES (defined in GameData):
##   power_pole_small  - 1x1, 7-tile wire reach, 5-tile supply area
##   power_pole_medium - 1x1, 15-tile wire reach, 9-tile supply area
##   power_substation  - 2x2, 24-tile wire reach, 18-tile supply area
##
## HOW THE POWER GRID WORKS:
## -------------------------
## 1. Poles connect to nearby poles within their "wire_reach."
##    This forms a graph/network automatically.
## 2. Buildings within the pole's "supply_area" radius are
##    automatically connected to the grid.
## 3. PowerSystem manages the network, calculating supply vs demand
##    and distributing power proportionally.
## 4. If demand > supply, all consumers get reduced power
##    (blackout proportionally, not picking winners/losers).
##
## KEY PROPERTIES:
##   wire_reach   : Max distance (in tiles) to connect to other poles
##   supply_area  : Radius of tiles (buildings in here get powered)
##   max_throughput: Max Watts this pole can carry
##
## VISUAL:
## -------
## Placeholder shows:
## - Tall vertical pole
## - Horizontal crossarm at top
## - Yellow wire arcs to connected poles
## - Blue supply-area circle outline
## ============================================================

class_name PowerPole
extends Building

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## List of world positions of poles this one is wired to (for visual)
var _connected_poles: Array[Vector2i] = []

## Whether this pole is part of a powered network
var _has_power: bool = false

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	## Listen for power network changes to update our visual
	EventBus.power_network_changed.connect(_on_power_network_changed)
	super._ready()

func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	super.initialize(bid, tile_pos, bstate, chunk)

	## Register this pole with PowerSystem immediately
	## PowerSystem will handle connecting to adjacent poles and buildings
	var power_sys := _get_power_system()
	if power_sys:
		power_sys.register_building(bid, tile_pos, _bdef)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		var power_sys := _get_power_system()
		if power_sys and power_sys.has_method("unregister_building"):
			power_sys.unregister_building(world_tile_pos)

# ─────────────────────────────────────────────
# SIGNAL HANDLERS
# ─────────────────────────────────────────────

func _on_power_network_changed(network_id: int, _supply: float, _demand: float) -> void:
	## Update visual when the grid state changes
	## We don't need to know which network - just redraw
	_has_power = state.get("power", 0.0) > 0.0
	if _draw_node:
		_draw_node.queue_redraw()

## Called by PowerSystem when connections update
func update_connections(connected: Array[Vector2i]) -> void:
	_connected_poles = connected
	if _draw_node:
		_draw_node.queue_redraw()

# ─────────────────────────────────────────────
# HELPERS
# ─────────────────────────────────────────────

func _get_power_system() -> PowerSystem:
	if not is_inside_tree():
		return null
	return get_tree().root.find_child("PowerSystem", true, false) as PowerSystem

# ─────────────────────────────────────────────
# VISUAL
# ─────────────────────────────────────────────

func _create_visual() -> void:
	if _draw_node != null:
		_draw_node.queue_free()
	_draw_node = _PoleDrawNode.new()
	(_draw_node as _PoleDrawNode).pole = self
	add_child(_draw_node)

# ─────────────────────────────────────────────
# INNER CLASS: POLE DRAWING
# ─────────────────────────────────────────────

class _PoleDrawNode extends Node2D:
	var pole: PowerPole = null

	func _draw() -> void:
		if pole == null:
			return

		var bdef: Dictionary = pole._bdef
		var grid_size: Vector2i = bdef.get("grid_size", Vector2i(1, 1))
		var ts := ChunkManager.TILE_SIZE
		var width  := grid_size.x * ts
		var height := grid_size.y * ts

		var pole_color: Color = bdef.get("color", Color(0.7, 0.65, 0.20))
		var supply_area: int  = bdef.get("supply_area", 5)
		var powered: bool     = pole._has_power

		## ── Supply area circle (faint blue outline) ──
		## Shows how far this pole powers buildings
		var radius_px := float(supply_area) * ts
		draw_arc(Vector2(width * 0.5, height * 0.5), radius_px,
			0, TAU, 64, Color(0.3, 0.6, 1.0, 0.15), 1.0)

		## ── Pole base/foundation ──
		draw_rect(Rect2(width * 0.35, height * 0.7, width * 0.3, height * 0.3),
			pole_color.darkened(0.3))

		## ── Vertical pole body ──
		var pole_x := width * 0.5 - 4
		var pole_top_y := height * 0.1
		var pole_bot_y := height * 0.9
		draw_rect(Rect2(pole_x, pole_top_y, 8, pole_bot_y - pole_top_y), pole_color)

		## ── Crossarm at top ──
		var arm_y := pole_top_y + height * 0.1
		var arm_halfwidth := width * 0.35
		draw_rect(Rect2(width * 0.5 - arm_halfwidth, arm_y - 4, arm_halfwidth * 2, 8), pole_color)

		## ── Insulator discs (small circles at crossarm ends) ──
		var insulator_color := Color(0.85, 0.85, 0.85)
		draw_circle(Vector2(width * 0.5 - arm_halfwidth, arm_y), 5, insulator_color)
		draw_circle(Vector2(width * 0.5 + arm_halfwidth, arm_y), 5, insulator_color)

		## ── Power status indicator (top of pole) ──
		var status_color := Color(0.95, 0.85, 0.1) if powered else Color(0.3, 0.3, 0.3)
		draw_circle(Vector2(width * 0.5, pole_top_y), 6, status_color)

		## ── Wires to connected poles ──
		## These are drawn relative to this pole's CENTER,
		## but connected poles may be far away.
		## For simplicity, we draw short stub lines pointing toward them.
		var my_center := Vector2(width * 0.5, arm_y)
		var wire_color := Color(0.95, 0.85, 0.1, 0.8) if powered else Color(0.5, 0.5, 0.5, 0.5)

		for other_pos in pole._connected_poles:
			## Direction from this pole to the other (in world space)
			var diff := Vector2(other_pos.x - pole.world_tile_pos.x,
				other_pos.y - pole.world_tile_pos.y) * ts
			## Draw a stub line (full wire is drawn by ChunkManager or PowerSystem visuals)
			var stub_len := minf(diff.length(), float(ts) * 1.5)
			var stub_end := my_center + diff.normalized() * stub_len
			## Catenary sag effect (wire droops in the middle)
			var mid := (my_center + stub_end) * 0.5 + Vector2(0, stub_len * 0.1)
			draw_line(my_center, mid, wire_color, 2.0)
			draw_line(mid, stub_end, wire_color, 2.0)
