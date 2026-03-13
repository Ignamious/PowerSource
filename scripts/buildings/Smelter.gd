## Smelter.gd
## ============================================================
## SMELTER BUILDING
## ============================================================
## Smelters convert raw ores into refined metal plates.
## They must be fed ore via inserters/belts, and fuel (for
## stone smelters) or electricity (for electric smelters).
##
## SMELTER TYPES (defined in GameData):
##   stone_smelter     - 2x2, uses coal as fuel, slow
##   electric_smelter  - 2x2, uses electricity, fast
##
## HOW SMELTING WORKS:
## -------------------
## 1. Inserters put ore (and fuel for stone smelter) into input inventory.
## 2. Smelter checks if it has the right inputs for a recipe.
## 3. CraftingSystem.execute_building_recipe() is called each tick.
## 4. After the recipe's craft_time seconds, the output item appears.
## 5. Inserters remove outputs from the output inventory.
##
## STONE SMELTER FUEL:
## -------------------
## Uses coal or wood as fuel (fuel_value in item definition = Joules).
## Fuel is consumed from inventory_in["coal"] or ["wood_log"].
##
## VISUAL:
## -------
## Placeholder shows:
## - Dark rectangular body
## - "Furnace door" with animated fire glow when active
## - Flame particles (simple animated circles) when burning
## - Smoke effect on top when active
## - Progress bar showing current smelt progress
## ============================================================

class_name Smelter
extends Building

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## How much fuel energy is consumed per second of operation
const FUEL_CONSUMPTION_RATE := 500_000.0  # 500 kJ per second

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Current smelt progress (0.0 = not started, 1.0 = done)
var _smelt_progress: float = 0.0

## Animated fire flicker value (for visual)
var _fire_intensity: float = 0.0
var _fire_direction: float = 1.0

## Smoke puff timer
var _smoke_timer: float = 0.0

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	super.initialize(bid, tile_pos, bstate, chunk)

	## Initialize smelter-specific state
	if not state.has("smelt_progress"):
		state["smelt_progress"] = 0.0
	if not state.has("fuel_stored"):
		state["fuel_stored"] = 0.0  ## Joules of fuel currently stored

func _process(delta: float) -> void:
	super._process(delta)

	## Animate fire flicker
	if state.get("active", false):
		_fire_intensity += _fire_direction * delta * 3.0
		if _fire_intensity >= 1.0:
			_fire_intensity = 1.0
			_fire_direction = -1.0
		elif _fire_intensity <= 0.3:
			_fire_intensity = 0.3
			_fire_direction = 1.0

		## Smoke timer
		_smoke_timer += delta

		## Sync visual progress from state
		_smelt_progress = state.get("smelt_progress", 0.0)
	else:
		_fire_intensity = max(_fire_intensity - delta * 2.0, 0.0)

	if _draw_node:
		_draw_node.queue_redraw()

# ─────────────────────────────────────────────
# VISUAL
# ─────────────────────────────────────────────

func _create_visual() -> void:
	if _draw_node != null:
		_draw_node.queue_free()
	_draw_node = _SmelterDrawNode.new()
	(_draw_node as _SmelterDrawNode).smelter = self
	add_child(_draw_node)

# ─────────────────────────────────────────────
# INNER CLASS: SMELTER DRAWING
# ─────────────────────────────────────────────

class _SmelterDrawNode extends Node2D:
	var smelter: Smelter = null

	func _draw() -> void:
		if smelter == null:
			return

		var bdef: Dictionary = smelter._bdef
		var grid_size: Vector2i = bdef.get("grid_size", Vector2i(2, 2))
		var ts := ChunkManager.TILE_SIZE
		var width  := grid_size.x * ts
		var height := grid_size.y * ts

		var base_color: Color = bdef.get("color", Color(0.35, 0.25, 0.15))
		var is_active: bool   = smelter.state.get("active", false)
		var fire: float       = smelter._fire_intensity
		var progress: float   = smelter._smelt_progress
		var is_electric: bool = smelter.building_id == "electric_smelter"

		## ── Main body ──
		draw_rect(Rect2(2, 2, width - 4, height - 4), base_color)
		draw_rect(Rect2(0, 0, width, height), base_color.darkened(0.4), false)
		draw_rect(Rect2(1, 1, width - 2, height - 2), base_color.darkened(0.2), false)

		## ── Furnace door (lower center) ──
		var door_w := width * 0.4
		var door_h := height * 0.35
		var door_x := (width - door_w) * 0.5
		var door_y := height * 0.45
		draw_rect(Rect2(door_x, door_y, door_w, door_h), Color(0.12, 0.10, 0.08))
		draw_rect(Rect2(door_x, door_y, door_w, door_h), Color(0.25, 0.20, 0.15), false)

		if is_electric:
			## ── Electric coil glow (blue-white) ──
			if is_active:
				var glow_color := Color(0.3, 0.6, 1.0, 0.3 + fire * 0.4)
				draw_rect(Rect2(door_x + 3, door_y + 3, door_w - 6, door_h - 6), glow_color)
				## Electric arc lines
				for i in range(3):
					var lx := door_x + randf_range(4, door_w - 4)
					var ly := door_y + randf_range(4, door_h - 4)
					draw_line(Vector2(lx, door_y + door_h * 0.5),
						Vector2(lx + randf_range(-8, 8), ly),
						Color(0.6, 0.8, 1.0, fire * 0.8), 1.5)
		else:
			## ── Coal fire glow (orange/yellow) ──
			if is_active and fire > 0.1:
				var glow := Color(1.0, 0.55 + fire * 0.3, 0.1 * fire, fire * 0.7)
				draw_rect(Rect2(door_x + 3, door_y + 3, door_w - 6, door_h - 6), glow)

				## Flame shapes (triangles)
				var flame_cx := door_x + door_w * 0.5
				var flame_by := door_y + door_h - 4
				for i in range(3):
					var fx := flame_cx + (i - 1) * door_w * 0.28
					var fh := door_h * 0.5 * (fire + randf() * 0.3)
					var flame_col := Color(1.0, 0.4 + randf() * 0.4, 0.0, 0.85)
					draw_colored_polygon(
						PackedVector2Array([
							Vector2(fx - door_w * 0.1, flame_by),
							Vector2(fx + door_w * 0.1, flame_by),
							Vector2(fx, flame_by - fh)
						]),
						flame_col
					)

		## ── Chimney (stone smelter only) ──
		if not is_electric:
			var ch_w := width * 0.15
			var ch_x := width * 0.75
			draw_rect(Rect2(ch_x, 2, ch_w, height * 0.35), base_color.darkened(0.15))
			draw_rect(Rect2(ch_x - 2, 2, ch_w + 4, 6), base_color.lightened(0.1))
			## Smoke puffs
			if is_active:
				var smoke_alpha := 0.2 + fire * 0.3
				var t := smelter._smoke_timer
				for i in range(3):
					var sy := 2 - fmod(t * 15 + i * 20, 40)
					var srad := 5.0 + i * 2
					draw_circle(Vector2(ch_x + ch_w * 0.5, sy),
						srad, Color(0.7, 0.7, 0.7, smoke_alpha * (1.0 - float(i) / 3)))

		## ── Progress bar (bottom of building) ──
		if is_active and progress > 0.0:
			var bar_h := 6.0
			var bar_y := height - bar_h - 2
			draw_rect(Rect2(4, bar_y, width - 8, bar_h), Color(0.2, 0.2, 0.2))
			var fill_color := Color(0.1, 0.9, 0.3) if is_electric else Color(1.0, 0.6, 0.1)
			draw_rect(Rect2(4, bar_y, (width - 8) * progress, bar_h), fill_color)

		## ── Status light ──
		var status_col := Color(0.2, 0.85, 0.4) if is_active else Color(0.6, 0.15, 0.15)
		draw_circle(Vector2(width - 12, 12), 6, status_col)

		## ── Label ──
		var font := ThemeDB.get_default_theme().default_font
		draw_string(font, Vector2(6, height - 16), bdef.get("name", "Smelter"),
			HORIZONTAL_ALIGNMENT_LEFT, width - 12, 11, Color(1, 1, 1, 0.7))
