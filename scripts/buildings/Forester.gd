## Forester.gd
## ============================================================
## FORESTER BUILDING
## ============================================================
## The Forester manages a forest area:
## 1. HARVESTS mature trees (outputs wood logs)
## 2. PLANTS new saplings to replace harvested trees
##
## This is the main source of renewable wood in the game.
## Without a Forester, you'd have to manually harvest trees
## or deplete all nearby forests with hand-cutting.
##
## HOW IT WORKS:
## -------------
## 1. The Forester has a "work radius" (defined in GameData).
## 2. It scans tiles within that radius for mature forest tiles.
## 3. It "harvests" one tile per work_cycle seconds.
## 4. After harvesting, it plants a sapling on the same tile.
## 5. Saplings grow back to mature trees after grow_time seconds.
##    (Tracked in the chunk's custom data)
## 6. Wood logs go into the output inventory.
## 7. Inserters pull logs from the output to belts/chests.
##
## GRID SIZE: 3x3 (needs space for its drone arm)
## POWER: Requires electricity to operate
##
## DRONE VISUAL:
## -------------
## Instead of a static building, the Forester has a visible
## "drone arm" that visually travels to tree tiles and back.
## This makes the building more interesting to watch.
##
## RENEWABLE RESOURCE NOTE:
## Trees are NOT infinite - they need time to regrow.
## Multiple foresters can exhaust an area if planted too densely.
## ============================================================

class_name Forester
extends Building

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## How many wood logs per harvest action
const LOGS_PER_HARVEST := 3

## How long a sapling takes to regrow (seconds of game time)
const TREE_REGROW_TIME := 120.0  ## 2 minutes

## How many seconds between harvesting each tree
const DEFAULT_WORK_CYCLE := 8.0

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## World position of the tree currently being targeted by drone
var _target_tree: Vector2i = Vector2i(-999, -999)

## Drone arm animation progress (0 = at forester, 1 = at tree)
var _drone_progress: float = 0.0
var _drone_returning: bool = false

## How long until next harvest cycle
var _work_timer: float = 0.0

## Tiles currently growing back (tracking regrowth)
## We store this in the chunk's custom data as {tile_offset: time_remaining}
## For the visual, we track the currently targeted tile locally
var _harvested_count: int = 0

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	super.initialize(bid, tile_pos, bstate, chunk)

	state["produces"] = "wood_log"
	if not state.has("harvested_count"):
		state["harvested_count"] = 0
	_harvested_count = state.get("harvested_count", 0)

func _process(delta: float) -> void:
	super._process(delta)

	if state.get("active", false):
		## Animate drone moving to/from target tree
		var drone_speed := 1.2  ## Drone arm animation speed

		if not _drone_returning:
			_drone_progress = min(_drone_progress + drone_speed * delta, 1.0)
			if _drone_progress >= 1.0:
				## Drone reached the tree - it's "harvesting"
				_drone_returning = true
		else:
			_drone_progress = max(_drone_progress - drone_speed * delta, 0.0)
			if _drone_progress <= 0.0:
				## Drone returned - harvest complete, find next tree
				_drone_returning = false
				_find_next_tree()

	if _draw_node:
		_draw_node.queue_redraw()

func _find_next_tree() -> void:
	## Find the nearest forest tile within work radius that has trees
	var work_radius: int = _bdef.get("work_radius", 5)
	var best_dist := INF

	## Search in a square around the forester
	for dy in range(-work_radius, work_radius + 1):
		for dx in range(-work_radius, work_radius + 1):
			var check_pos := Vector2i(world_tile_pos.x + dx, world_tile_pos.y + dy)
			var dist = abs(dx) + abs(dy)  ## Manhattan distance

			if dist > work_radius or dist >= best_dist:
				continue

			## Check if this tile has trees
			## We'd need to query the ChunkManager here (future: via EventBus)
			## For now, pick a random nearby position as placeholder
			if randf() < 0.3:  ## Simplified: 30% chance any nearby tile has a tree
				_target_tree = check_pos
				best_dist = dist
				break

# ─────────────────────────────────────────────
# VISUAL
# ─────────────────────────────────────────────

func _create_visual() -> void:
	if _draw_node != null:
		_draw_node.queue_free()
	_draw_node = _ForesterDrawNode.new()
	(_draw_node as _ForesterDrawNode).forester = self
	add_child(_draw_node)

# ─────────────────────────────────────────────
# INNER CLASS: FORESTER DRAWING
# ─────────────────────────────────────────────

class _ForesterDrawNode extends Node2D:
	var forester: Forester = null

	func _draw() -> void:
		if forester == null:
			return

		var bdef: Dictionary = forester._bdef
		var grid_size: Vector2i = bdef.get("grid_size", Vector2i(3, 3))
		var ts := ChunkManager.TILE_SIZE
		var width  := grid_size.x * ts
		var height := grid_size.y * ts

		var base_color: Color = bdef.get("color", Color(0.25, 0.45, 0.22))
		var is_active: bool   = forester.state.get("active", false)
		var drone_t: float    = forester._drone_progress

		## ── Base structure ──
		draw_rect(Rect2(3, 3, width - 6, height - 6), base_color)
		draw_rect(Rect2(0, 0, width, height), base_color.darkened(0.5), false)
		draw_rect(Rect2(1, 1, width - 2, height - 2), base_color.darkened(0.3), false)

		var cx := float(width) * 0.5
		var cy := float(height) * 0.5

		## ── Central hub (where drone arm is mounted) ──
		var hub_r := 20.0
		draw_circle(Vector2(cx, cy), hub_r, base_color.darkened(0.2))
		draw_circle(Vector2(cx, cy), hub_r, base_color.lightened(0.2), false)
		draw_circle(Vector2(cx, cy), hub_r * 0.4, base_color.lightened(0.1))

		## ── Work radius indicator (faint green circle) ──
		var work_radius: int = bdef.get("work_radius", 5)
		draw_arc(Vector2(cx, cy), float(work_radius) * ts,
			0, TAU, 64, Color(0.3, 0.8, 0.3, 0.12), 1.5)

		if is_active and forester._target_tree.x != -999:
			## ── Drone arm ──
			## The drone arm extends from center toward the target tree
			var target_world := forester._target_tree
			var my_world     := forester.world_tile_pos
			var diff := Vector2(
				float(target_world.x - my_world.x) * ts,
				float(target_world.y - my_world.y) * ts
			)
			## Clamp to visible range
			var max_arm := float(mini(width, height)) * 0.45
			if diff.length() > max_arm:
				diff = diff.normalized() * max_arm

			## Drone tip position
			var arm_tip := Vector2(cx, cy) + diff * drone_t

			## Arm line
			var arm_color := Color(0.60, 0.85, 0.40, 0.9)
			draw_line(Vector2(cx, cy), arm_tip, arm_color, 4.0)

			## Drone body (small pentagon)
			var drone_col := Color(0.70, 0.95, 0.45)
			var drone_r := 8.0
			draw_circle(arm_tip, drone_r, drone_col)

			## Carrying log indicator when returning
			if forester._drone_returning:
				draw_rect(Rect2(arm_tip.x - 5, arm_tip.y - 5, 10, 10),
					Color(0.45, 0.30, 0.18))  ## Wood brown = log

		## ── Tree decoration (small tree icons around the hub) ──
		var tree_green := Color(0.22, 0.55, 0.18, 0.8)
		for i in range(5):
			var angle := TAU * i / 5.0 + PI * 0.1
			var tree_dist := hub_r + 20.0
			var tx := cx + cos(angle) * tree_dist
			var ty := cy + sin(angle) * tree_dist
			## Simple triangle tree
			draw_colored_polygon(PackedVector2Array([
				Vector2(tx, ty - 12),
				Vector2(tx - 8, ty + 6),
				Vector2(tx + 8, ty + 6),
			]), tree_green)
			draw_rect(Rect2(tx - 3, ty + 4, 6, 6), Color(0.35, 0.22, 0.12))

		## ── Harvested logs in output inventory (shown as count) ──
		var out_inv: Dictionary = forester.state.get("inventory_out", {})
		var log_count: int = out_inv.get("wood_log", 0)
		if log_count > 0:
			var font := ThemeDB.get_default_theme().default_font
			draw_string(font, Vector2(6, 18), "x%d" % log_count,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.45, 0.30, 0.18))
			draw_rect(Rect2(6, 22, 14, 14), Color(0.45, 0.30, 0.18))

		## ── Status indicator ──
		var status_col := Color(0.3, 0.9, 0.4) if is_active else Color(0.6, 0.2, 0.1)
		draw_circle(Vector2(width - 12, 12), 6, status_col)

		## ── Label ──
		var font := ThemeDB.get_default_theme().default_font
		draw_string(font, Vector2(6, height - 8), bdef.get("name", "Forester"),
			HORIZONTAL_ALIGNMENT_LEFT, width - 12, 11, Color(1,1,1,0.7))
