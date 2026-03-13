## DroneVisual.gd
## ============================================================
## DRONE TRANSPORT VISUAL
## ============================================================
## Animated mini-helicopter that renders the drone transport
## for buildings with drone_count > 0 (e.g. wind_generator).
##
## Added by Building._setup_drone_visual() if bdef["drone_count"] > 0.
##
## ANIMATION:
##   Body    : small ellipse (dark grey)
##   Rotors  : 4 lines spinning from the body centre using
##             Time.get_ticks_msec() for smooth rotation
##   Payload : coloured dot when drone_holding != ""
##
## MOVEMENT:
##   Each frame the drone position is lerped between its source
##   world position (generator) and the drone_target world pos
##   using drone_progress as the t value.  When drone_going==false
##   the progress is reversed so the drone visually returns home.
## ============================================================

class_name DroneVisual
extends Node2D

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const TILE_PX        := 64.0
const ROTOR_SPEED    := 12.0   ## full rotations per second
const BODY_W         := 10.0   ## body half-width  (px)
const BODY_H         := 5.0    ## body half-height (px)
const ROTOR_LEN      := 7.0    ## rotor blade half-length (px)
const ROTOR_SPREAD   := 9.0    ## distance from centre to rotor hub (px)
const CELL_DOT_R     := 3.5    ## payload dot radius (px)

const BODY_COLOR     := Color(0.25, 0.25, 0.28, 1.0)
const ROTOR_COLOR    := Color(0.80, 0.80, 0.85, 0.85)
const PAYLOAD_COLOR  := Color(0.95, 0.80, 0.10, 1.0)
const EMPTY_COLOR    := Color(0.50, 0.50, 0.55, 0.80)

# ─────────────────────────────────────────────
# RUNTIME STATE
# ─────────────────────────────────────────────

var _building: Building  = null
var _rotor_angle: float  = 0.0
var _src_px: Vector2     = Vector2.ZERO
var _drone_px: Vector2   = Vector2.ZERO

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	z_index = 15

func setup(building: Building) -> void:
	_building = building
	var bdef: Dictionary = building._bdef
	var grid: Vector2i = bdef.get("grid_size", Vector2i(1, 1))
	_src_px  = Vector2(grid.x * TILE_PX * 0.5, grid.y * TILE_PX * 0.5)
	_drone_px = _src_px

func _process(delta: float) -> void:
	if _building == null:
		return
	_rotor_angle = fmod(_rotor_angle + ROTOR_SPEED * TAU * delta, TAU)

	var bstate: Dictionary     = _building.state
	var drone_going: bool      = bstate.get("drone_going", false)
	var drone_progress: float  = bstate.get("drone_progress", 0.0)
	var target_dict: Dictionary = bstate.get("drone_target", {})

	var dest_px: Vector2 = _src_px
	if target_dict.has("x") and target_dict.has("y") and _building.chunk_ref != null:
		var src_world_x: float = float(bstate.get("local_x", 0)) + float(_building.chunk_ref.chunk_x * 32)
		var src_world_y: float = float(bstate.get("local_y", 0)) + float(_building.chunk_ref.chunk_y * 32)
		var diff_wx: float = float(target_dict["x"]) - src_world_x
		var diff_wy: float = float(target_dict["y"]) - src_world_y
		dest_px = _src_px + Vector2(diff_wx * TILE_PX, diff_wy * TILE_PX)

	var t: float = clampf(drone_progress, 0.0, 1.0)
	if drone_going:
		_drone_px = _src_px.lerp(dest_px, t)
	else:
		_drone_px = dest_px.lerp(_src_px, t)
	queue_redraw()

# ─────────────────────────────────────────────
# DRAWING
# ─────────────────────────────────────────────

func _draw() -> void:
	if _building == null:
		return
	var cx: float = _drone_px.x
	var cy: float = _drone_px.y

	## 4 spinning rotors (2 blades each)
	var rotor_offsets: Array = [
		Vector2(-ROTOR_SPREAD, -ROTOR_SPREAD),
		Vector2( ROTOR_SPREAD, -ROTOR_SPREAD),
		Vector2(-ROTOR_SPREAD,  ROTOR_SPREAD),
		Vector2( ROTOR_SPREAD,  ROTOR_SPREAD),
	]
	for hub: Vector2 in rotor_offsets:
		var hx: float = cx + hub.x
		var hy: float = cy + hub.y
		for blade: int in range(2):
			var a: float = _rotor_angle + blade * PI * 0.5
			draw_line(
				Vector2(hx + cos(a) * ROTOR_LEN, hy + sin(a) * ROTOR_LEN),
				Vector2(hx - cos(a) * ROTOR_LEN, hy - sin(a) * ROTOR_LEN),
				ROTOR_COLOR, 1.5
			)

	## Body ellipse
	_draw_ellipse(cx, cy, BODY_W, BODY_H, BODY_COLOR)

	## Payload dot
	var drone_holding: String = _building.state.get("drone_holding", "")
	if drone_holding != "":
		var dot_color: Color = EMPTY_COLOR if drone_holding.ends_with("_empty") else PAYLOAD_COLOR
		draw_circle(Vector2(cx, cy + BODY_H + CELL_DOT_R + 1.0), CELL_DOT_R, dot_color)

## Filled ellipse via polygon approximation
func _draw_ellipse(cx: float, cy: float, rx: float, ry: float, color: Color) -> void:
	const STEPS := 12
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(STEPS):
		var a: float = float(i) / float(STEPS) * TAU
		pts.append(Vector2(cx + cos(a) * rx, cy + sin(a) * ry))
	draw_colored_polygon(pts, color)
