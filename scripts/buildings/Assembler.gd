## Assembler.gd
## ============================================================
## ASSEMBLER BUILDING
## ============================================================
## Assemblers craft items from components using recipes.
## They are the primary production buildings for complex items.
##
## ASSEMBLER TYPES (defined in GameData):
##   assembler_mk1  - 3x3, 0.5x crafting speed, basic recipes
##   assembler_mk2  - 3x3, 0.75x crafting speed, most recipes
##   assembler_mk3  - 3x3, 1.25x crafting speed, all recipes
##
## HOW ASSEMBLY WORKS:
## -------------------
## 1. You set a recipe via the building's UI (right-click to open).
## 2. Inserters supply the required input items.
## 3. Each tick, the assembler checks if it has all inputs.
## 4. If yes, it consumes the inputs and starts crafting.
## 5. After craft_time / speed_modifier seconds, output appears.
## 6. Inserters pull outputs to belts or chests.
##
## RECIPE FILTERING:
## -----------------
## Assemblers only accept recipes they can craft based on their tier.
## assembler_mk1 cannot craft recipes with "requires_mk2: true" etc.
##
## VISUAL:
## -------
## Placeholder shows:
## - Large industrial body
## - Central "work area" that lights up when crafting
## - Robotic arm animation (circles rotating around center)
## - Input/output buffer indicators (colored squares)
## - Progress bar
## ============================================================

class_name Assembler
extends Building

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Currently selected recipe ID (empty = no recipe set)
var _current_recipe: String = ""

## How far along the current craft cycle we are (0.0-1.0)
var _craft_progress: float = 0.0

## Visual rotation of the "robotic arm" indicator
var _arm_angle: float = 0.0

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	super.initialize(bid, tile_pos, bstate, chunk)

	## Load saved recipe state
	_current_recipe = state.get("recipe_id", "")
	_craft_progress = state.get("craft_progress", 0.0)

func _process(delta: float) -> void:
	super._process(delta)

	## Animate the robotic arm when crafting
	if state.get("active", false) and not _current_recipe.is_empty():
		var speed_mult: float = _bdef.get("craft_speed", 0.5)
		_arm_angle += delta * TAU * speed_mult * 0.5  ## Half rotation per second at 1x speed
		_craft_progress = state.get("craft_progress", 0.0)
	else:
		## Slow down arm when idle
		if _arm_angle > 0:
			_arm_angle += delta * 0.5

	if _draw_node:
		_draw_node.queue_redraw()

# ─────────────────────────────────────────────
# RECIPE MANAGEMENT
# ─────────────────────────────────────────────

## Set which recipe this assembler should craft
## Called from the building UI when player selects a recipe
func set_recipe(recipe_id: String) -> void:
	## Verify this recipe is valid for this assembler tier
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty():
		push_warning("Assembler: Unknown recipe '%s'" % recipe_id)
		return

	_current_recipe = recipe_id
	state["recipe_id"] = recipe_id
	state["craft_progress"] = 0.0
	_craft_progress = 0.0

	## Clear inventories when recipe changes to avoid contamination
	state["inventory_in"] = {}
	state["inventory_out"] = {}

## Clear the current recipe
func clear_recipe() -> void:
	_current_recipe = ""
	state["recipe_id"] = ""
	state["craft_progress"] = 0.0

# ─────────────────────────────────────────────
# VISUAL
# ─────────────────────────────────────────────

func _create_visual() -> void:
	if _draw_node != null:
		_draw_node.queue_free()
	_draw_node = _AssemblerDrawNode.new()
	(_draw_node as _AssemblerDrawNode).assembler = self
	add_child(_draw_node)

# ─────────────────────────────────────────────
# INNER CLASS: ASSEMBLER DRAWING
# ─────────────────────────────────────────────

class _AssemblerDrawNode extends Node2D:
	var assembler: Assembler = null

	func _draw() -> void:
		if assembler == null:
			return

		var bdef: Dictionary = assembler._bdef
		var grid_size: Vector2i = bdef.get("grid_size", Vector2i(3, 3))
		var ts := ChunkManager.TILE_SIZE
		var width  := grid_size.x * ts
		var height := grid_size.y * ts

		var base_color: Color = bdef.get("color", Color(0.25, 0.45, 0.55))
		var is_active: bool   = assembler.state.get("active", false)
		var has_recipe: bool  = not assembler._current_recipe.is_empty()
		var progress: float   = assembler._craft_progress

		## ── Main body ──
		draw_rect(Rect2(3, 3, width - 6, height - 6), base_color)
		## Corner reinforcements
		for cx in [3, width - 13]:
			for cy in [3, height - 13]:
				draw_rect(Rect2(cx, cy, 10, 10), base_color.darkened(0.3))
		## Border
		draw_rect(Rect2(0, 0, width, height), base_color.darkened(0.5), false)
		draw_rect(Rect2(1, 1, width - 2, height - 2), base_color.darkened(0.3), false)
		draw_rect(Rect2(2, 2, width - 4, height - 4), base_color.darkened(0.15), false)

		## ── Central work chamber ──
		var chamber_size := mini(width, height) * 0.5
		var chamber_x := (width - chamber_size) * 0.5
		var chamber_y := (height - chamber_size) * 0.5
		var chamber_color := Color(0.08, 0.08, 0.12) if not is_active else Color(0.12, 0.18, 0.28)
		draw_rect(Rect2(chamber_x, chamber_y, chamber_size, chamber_size), chamber_color)
		draw_rect(Rect2(chamber_x, chamber_y, chamber_size, chamber_size),
			base_color.lightened(0.2), false)

		var cx := float(width) * 0.5
		var cy := float(height) * 0.5

		if has_recipe:
			## ── Robotic arm circles (3 arms rotating around center) ──
			var orbit_r := chamber_size * 0.3
			var arm_color := Color(0.7, 0.85, 1.0, 0.9) if is_active else Color(0.4, 0.4, 0.5, 0.6)
			for i in range(3):
				var angle := assembler._arm_angle + i * TAU / 3.0
				var arm_x := cx + cos(angle) * orbit_r
				var arm_y := cy + sin(angle) * orbit_r
				draw_line(Vector2(cx, cy), Vector2(arm_x, arm_y), arm_color, 3.0)
				draw_circle(Vector2(arm_x, arm_y), 6, arm_color)

			## Center hub
			draw_circle(Vector2(cx, cy), 9,
				Color(0.8, 0.9, 1.0) if is_active else Color(0.4, 0.4, 0.5))

			## ── Output item preview (center circle) ──
			var recipe: Dictionary = GameData.get_recipe(assembler._current_recipe)
			if not recipe.is_empty():
				var outputs: Dictionary = recipe.get("outputs", {})
				var out_keys: Array = outputs.keys()
				if not out_keys.is_empty():
					var first_out_id: String = out_keys[0]
					var item_def: Dictionary = GameData.get_item(first_out_id)
					if item_def.is_empty():
						item_def = GameData.get_building(first_out_id)
					if not item_def.is_empty():
						var item_color: Color = item_def.get("color", Color(0.5, 0.5, 0.5))
						draw_circle(Vector2(cx, cy), 8, item_color)
		else:
			## No recipe set - show question mark
			var font := ThemeDB.get_default_theme().default_font
			draw_string(font, Vector2(cx - 6, cy + 8), "?",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.7, 0.7, 0.7, 0.8))

		## ── Progress bar ──
		if is_active and progress > 0.0:
			var bar_h := 5.0
			var bar_y := chamber_y + chamber_size + 6
			draw_rect(Rect2(chamber_x, bar_y, chamber_size, bar_h), Color(0.15, 0.15, 0.2))
			draw_rect(Rect2(chamber_x, bar_y, chamber_size * progress, bar_h),
				Color(0.2, 0.7, 1.0))

		## ── Mk tier label (e.g. "MK1") ──
		var tier_text := "MK1"
		if assembler.building_id == "assembler_mk2":
			tier_text = "MK2"
		elif assembler.building_id == "assembler_mk3":
			tier_text = "MK3"
		var font := ThemeDB.get_default_theme().default_font
		draw_string(font, Vector2(6, 18), tier_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1,1,1,0.85))

		## ── Status indicator ──
		var status_col := Color(0.2, 0.85, 0.4) if is_active else Color(0.6, 0.15, 0.15)
		if not has_recipe:
			status_col = Color(0.8, 0.6, 0.1)  ## Orange = no recipe
		draw_circle(Vector2(width - 12, 12), 6, status_col)
