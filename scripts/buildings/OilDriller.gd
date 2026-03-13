## OilDriller.gd
## ============================================================
## OIL DRILLER BUILDING
## ============================================================
## The Oil Driller extracts crude oil from oil deposit tiles.
## Oil is a fluid - it uses pipes instead of belts.
##
## DIFFERENCES FROM REGULAR MINERS:
## ---------------------------------
## 1. Oil is a fluid, not a solid item.
##    It flows through pipes, not belts.
## 2. Oil deposits are very large (effectively infinite,
##    though they slowly decline over hundreds of hours).
## 3. The driller needs to be placed ON an oil deposit tile.
## 4. Output goes to a connected pipe network.
## 5. Pumps may be needed for long distances.
##
## GRID SIZE: 3x3 (large machine)
##
## UNLOCK REQUIREMENT: research "oil_processing"
##
## VISUAL:
## -------
## Placeholder shows:
## - Industrial triangular derrick tower
## - Rotating drill head animation
## - Oil flow indicator (dark liquid effect)
## - Pipe connection points at the edges
## ============================================================

class_name OilDriller
extends Building

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Base oil extraction rate (units/second, modified by upgrades)
const BASE_OIL_RATE := 10.0

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Drill rotation animation
var _drill_angle: float = 0.0
var _oil_bubble_timer: float = 0.0

## Cached oil deposit amount for UI display
var _deposit_remaining: int = 0

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	super.initialize(bid, tile_pos, bstate, chunk)

	## Verify we're on an oil tile
	var local := chunk.world_to_local(tile_pos.x, tile_pos.y)
	if local.x >= 0:
		var res_type := chunk.get_resource(local.x, local.y)
		if res_type != GameData.ResourceType.OIL:
			push_warning("OilDriller placed on non-oil tile at %s!" % str(tile_pos))
		else:
			_deposit_remaining = chunk.get_resource_amount(local.x, local.y)

	## Initialize fluid output storage
	if not state.has("fluid_out"):
		state["fluid_out"] = {"crude_oil": 0.0}
	state["produces"] = "crude_oil"

func _process(delta: float) -> void:
	super._process(delta)

	if state.get("active", false):
		## Animate drill (slow rotation - it's a big drill)
		_drill_angle += delta * 1.2
		_oil_bubble_timer += delta
	else:
		## Slow down when inactive
		_drill_angle += delta * 0.2

	if _draw_node:
		_draw_node.queue_redraw()

# ─────────────────────────────────────────────
# VISUAL
# ─────────────────────────────────────────────

func _create_visual() -> void:
	if _draw_node != null:
		_draw_node.queue_free()
	_draw_node = _OilDrillerDrawNode.new()
	(_draw_node as _OilDrillerDrawNode).driller = self
	add_child(_draw_node)

# ─────────────────────────────────────────────
# INNER CLASS: OIL DRILLER DRAWING
# ─────────────────────────────────────────────

class _OilDrillerDrawNode extends Node2D:
	var driller: OilDriller = null

	func _draw() -> void:
		if driller == null:
			return

		var bdef: Dictionary = driller._bdef
		var grid_size: Vector2i = bdef.get("grid_size", Vector2i(3, 3))
		var ts := ChunkManager.TILE_SIZE
		var width  := grid_size.x * ts
		var height := grid_size.y * ts

		var base_color: Color = bdef.get("color", Color(0.15, 0.12, 0.10))
		var is_active: bool   = driller.state.get("active", false)

		## ── Dark oil-stained base ──
		draw_rect(Rect2(2, 2, width - 4, height - 4), base_color)
		draw_rect(Rect2(0, 0, width, height), Color(0.08, 0.06, 0.05), false)
		draw_rect(Rect2(1, 1, width - 2, height - 2), Color(0.15, 0.12, 0.10), false)

		var cx := float(width) * 0.5
		var cy := float(height) * 0.5

		## ── Oil pool at base ──
		var pool_color := Color(0.05, 0.04, 0.04, 0.9)
		draw_rect(Rect2(cx - 30, cy + 20, 60, 20), pool_color)

		## ── Derrick tower (triangle shape) ──
		## Tower base legs
		var tower_base_w := float(width) * 0.65
		var tower_top_w  := 12.0
		var tower_h      := float(height) * 0.70
		var tower_top_y  := float(height) * 0.08
		var tower_bot_y  := tower_top_y + tower_h

		var tower_color := Color(0.60, 0.55, 0.40)  ## Rusty steel
		## Left leg
		draw_line(
			Vector2(cx - tower_top_w * 0.5, tower_top_y),
			Vector2(cx - tower_base_w * 0.5, tower_bot_y),
			tower_color, 5.0)
		## Right leg
		draw_line(
			Vector2(cx + tower_top_w * 0.5, tower_top_y),
			Vector2(cx + tower_base_w * 0.5, tower_bot_y),
			tower_color, 5.0)

		## Cross braces
		var braces := 3
		for i in range(1, braces + 1):
			var t := float(i) / (braces + 1)
			var bw = lerp(tower_top_w, tower_base_w, t) * 0.5
			var by = lerp(tower_top_y, tower_bot_y, t)
			draw_line(Vector2(cx - bw, by), Vector2(cx + bw, by), tower_color, 2.5)

		## Top cap
		draw_rect(Rect2(cx - 10, tower_top_y - 6, 20, 8), tower_color.lightened(0.2))

		## ── Rotating drill head (at bottom center) ──
		var drill_y := tower_bot_y - 10
		var drill_color := Color(0.70, 0.65, 0.30) if is_active else Color(0.35, 0.33, 0.28)
		var drill_radius := 16.0

		draw_circle(Vector2(cx, drill_y), drill_radius * 0.5, Color(0.05, 0.04, 0.04))
		for i in range(4):
			var angle := driller._drill_angle + i * PI * 0.5
			var ex := cx + cos(angle) * drill_radius
			var ey := drill_y + sin(angle) * drill_radius * 0.5
			draw_line(Vector2(cx, drill_y), Vector2(ex, ey), drill_color, 5.0)
		draw_circle(Vector2(cx, drill_y), 8, drill_color)

		## ── Oil flow animation (bubbles rising from drill) ──
		if is_active:
			var t := driller._oil_bubble_timer
			for i in range(3):
				var bx := cx + cos(t * 1.5 + i * 2.1) * 8
				var by := drill_y - fmod(t * 20 + i * 15, 40)
				var brad := 4.0 - float(i) * 0.8
				if by > tower_top_y and brad > 0:
					draw_circle(Vector2(bx, by),
						brad, Color(0.05, 0.04, 0.04, 0.7))

		## ── Pipe connection point (right side, center height) ──
		var pipe_y := cy
		draw_rect(Rect2(width - 10, pipe_y - 6, 10, 12), Color(0.50, 0.45, 0.40))
		draw_rect(Rect2(width - 4, pipe_y - 4, 4, 8), Color(0.30, 0.28, 0.22))

		## ── Status indicator ──
		var status_col := Color(0.05, 0.6, 0.1) if is_active else Color(0.6, 0.15, 0.1)
		draw_circle(Vector2(width - 12, 12), 7, status_col)

		## ── Output fluid level indicator ──
		var fluid_out: Dictionary = driller.state.get("fluid_out", {})
		var oil_amount: float = fluid_out.get("crude_oil", 0.0)
		if oil_amount > 0:
			var bar_h := 6.0
			var bar_y := float(height) - bar_h - 3
			draw_rect(Rect2(5, bar_y, width - 10, bar_h), Color(0.1, 0.1, 0.1))
			var fill := clampf(oil_amount / 100.0, 0.0, 1.0)
			draw_rect(Rect2(5, bar_y, (width - 10) * fill, bar_h), Color(0.1, 0.08, 0.08))

		## ── Label ──
		var font := ThemeDB.get_default_theme().default_font
		draw_string(font, Vector2(6, 18), bdef.get("name", "Oil Driller"),
			HORIZONTAL_ALIGNMENT_LEFT, width - 18, 11, Color(1, 0.95, 0.8, 0.8))
