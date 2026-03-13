## RadarVisual.gd
## ============================================================
## RADAR SWEEP VISUAL
## ============================================================
## Draws the real-time radar sweep overlay for any building that
## has "is_radar": true in its definition.
##
## Added automatically in Building._setup_radar_visual() when
## the building definition includes "is_radar": true.
##
## CONE radars (observation_camera, small_radar):
##   Draws a filled arc sector rotating at radar_rpm RPM.
##   Angle is driven by bstate["radar_angle"] (radians, set by
##   Game.gd _tick_radar each tick).
##   Also draws a faint range-indicator ring.
##
## OMNI radars (standard_radar, large_radar):
##   Draws a pulsing circle whose radius oscillates slightly
##   using sin(time). Also draws a faint static range ring.
##
## COORDINATE NOTES:
##   All _draw() coords are in this node LOCAL space, which
##   has its origin at the building top-left corner tile.
##   Visual center is offset to the building footprint center.
##   Range values from the definition are in tiles; 1 tile = 64 px.
## ============================================================

class_name RadarVisual
extends Node2D

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const TILE_PX         := 64.0
const ARC_POINTS      := 32
const PULSE_SPEED     := 1.5
const PULSE_AMPLITUDE := 0.08

const CONE_COLOR      := Color(0.10, 0.90, 0.30, 0.18)
const CONE_EDGE_COLOR := Color(0.20, 1.00, 0.40, 0.55)
const RING_COLOR      := Color(0.20, 0.80, 0.35, 0.12)
const OMNI_COLOR      := Color(0.10, 0.90, 0.30, 0.14)
const OMNI_EDGE_COLOR := Color(0.20, 1.00, 0.40, 0.40)

# ─────────────────────────────────────────────
# RUNTIME STATE
# ─────────────────────────────────────────────

var _building: Building = null
var _radar_type: String  = "omni"
var _radar_range_px: float = 0.0
var _radar_fov_rad: float  = 0.0
var _center_offset: Vector2 = Vector2.ZERO
var _pulse_time: float = 0.0

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	z_index = 10

func setup(building: Building) -> void:
	_building = building
	var bdef: Dictionary = building._bdef

	_radar_type     = bdef.get("radar_type", "omni")
	_radar_range_px = float(bdef.get("radar_range", 30)) * TILE_PX

	var fov_deg: float = bdef.get("radar_fov", 45.0)
	_radar_fov_rad  = deg_to_rad(fov_deg)

	var grid: Vector2i = bdef.get("grid_size", Vector2i(1, 1))
	_center_offset = Vector2(grid.x * TILE_PX * 0.5, grid.y * TILE_PX * 0.5)

func _process(delta: float) -> void:
	if _building == null:
		return
	_pulse_time += delta * PULSE_SPEED
	queue_redraw()

# ─────────────────────────────────────────────
# DRAWING
# ─────────────────────────────────────────────

func _draw() -> void:
	if _building == null or _building.state.is_empty():
		return
	var cx: float = _center_offset.x
	var cy: float = _center_offset.y
	match _radar_type:
		"cone":
			_draw_cone(cx, cy)
		_:
			_draw_omni(cx, cy)

func _draw_cone(cx: float, cy: float) -> void:
	var angle: float = _building.state.get("radar_angle", 0.0)
	var half_fov: float = _radar_fov_rad * 0.5
	var r: float = _radar_range_px

	## Filled sector polygon: center + arc points
	var points: PackedVector2Array = PackedVector2Array()
	points.append(Vector2(cx, cy))
	for i: int in range(ARC_POINTS + 1):
		var t: float = float(i) / float(ARC_POINTS)
		var a: float = (angle - half_fov) + t * _radar_fov_rad
		points.append(Vector2(cx + cos(a) * r, cy + sin(a) * r))
	draw_colored_polygon(points, CONE_COLOR)

	## FOV edge lines
	var left_a: float  = angle - half_fov
	var right_a: float = angle + half_fov
	draw_line(Vector2(cx, cy), Vector2(cx + cos(left_a) * r, cy + sin(left_a) * r), CONE_EDGE_COLOR, 1.5)
	draw_line(Vector2(cx, cy), Vector2(cx + cos(right_a) * r, cy + sin(right_a) * r), CONE_EDGE_COLOR, 1.5)

	## Faint range ring
	draw_arc(Vector2(cx, cy), r, 0.0, TAU, 64, RING_COLOR, 1.0)

func _draw_omni(cx: float, cy: float) -> void:
	var r: float = _radar_range_px

	## Static range ring
	draw_arc(Vector2(cx, cy), r, 0.0, TAU, 64, RING_COLOR, 1.2)

	## Pulsing ring
	var pulse_r: float = r * (1.0 + sin(_pulse_time) * PULSE_AMPLITUDE)
	draw_arc(Vector2(cx, cy), pulse_r, 0.0, TAU, 64, OMNI_EDGE_COLOR, 1.5)

	## Very faint filled half-range disc (gives sense of coverage area)
	var disc_r: float = r * 0.5
	var disc_points: PackedVector2Array = PackedVector2Array()
	for i: int in range(32):
		var a: float = float(i) / 32.0 * TAU
		disc_points.append(Vector2(cx + cos(a) * disc_r, cy + sin(a) * disc_r))
	draw_colored_polygon(disc_points, OMNI_COLOR)
