## Miner.gd
## ============================================================
## MINER BUILDING
## ============================================================
## Miners extract ore from the ground.
##
## HOW MINERS WORK:
## ----------------
## 1. When placed on a tile with an ore resource, the miner
##    "locks on" to that resource type.
## 2. Every second, it depletes some of the ore from the tile
##    and puts the corresponding item into its output inventory.
## 3. Inserters pull items from the output inventory and put
##    them onto belts to be transported.
## 4. When the deposit is exhausted, the miner stops producing
##    and displays an "exhausted" indicator.
##
## MINER BUILDING IDs (in GameData):
##   mining_drill        — basic, hand-craftable, works on any ore/stone/sand
##   electric_mining_drill — faster, requires research, higher power draw
##
## POWER:
##   Miners consume power_req watts while running.
##   Without power they stop.
##
## VISUAL:
##   Placeholder shows a colored rectangle with:
##   - Drill bit animation (rotating cross)
##   - Extracted item color swatch
##   - Active/inactive indicator light
## ============================================================

class_name Miner
extends Building

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## How fast the drill bit rotates visually (radians per second)
const DRILL_ROTATION_SPEED := 2.0  # rad/sec

## How many output items before the building "backs up" and stops
const MAX_OUTPUT_BUFFER := 100

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## The resource type this miner is on (set when placed)
var _resource_type: int = 0  # GameData.ResourceType

## The item this miner produces (derived from resource type)
var _produces_item: String = ""

## Visual rotation for the drill bit animation
var _drill_angle: float = 0.0

## Whether the deposit under this miner is exhausted
var _deposit_exhausted: bool = false

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	## Connect to the resource exhaustion signal to know when to stop
	EventBus.resource_exhausted.connect(_on_resource_exhausted)
	super._ready()

func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	## Call parent initialize first
	super.initialize(bid, tile_pos, bstate, chunk)

	## Detect what resource this miner is on
	_detect_resource(chunk, tile_pos)

	## Store what we produce in the state (for the tick system to use)
	state["produces"] = _produces_item
	state["deposit_exhausted"] = false

func _process(delta: float) -> void:
	super._process(delta)

	## Animate the drill bit when active
	if state.get("active", false) and not _deposit_exhausted:
		_drill_angle += DRILL_ROTATION_SPEED * delta
		if _draw_node:
			_draw_node.queue_redraw()

# ─────────────────────────────────────────────
# RESOURCE DETECTION
# ─────────────────────────────────────────────

func _detect_resource(chunk: Chunk, world_tile: Vector2i) -> void:
	## Figure out what ore is at this position and what item we produce
	var local := chunk.world_to_local(world_tile.x, world_tile.y)
	if local.x < 0:
		return  # Not in this chunk

	_resource_type = chunk.get_resource(local.x, local.y)
	_produces_item = _item_for_resource(_resource_type)

	if _produces_item.is_empty():
		push_warning("Miner at %s placed on non-minable tile (resource type %d)" % [
			str(world_tile), _resource_type])

func _item_for_resource(res_type: int) -> String:
	## Map resource types to item IDs
	## This is the authoritative mapping between the world's resource types
	## and the items that miners produce from them.
	match res_type:
		GameData.ResourceType.IRON_ORE:     return "iron_ore"
		GameData.ResourceType.COPPER_ORE:   return "copper_ore"
		GameData.ResourceType.COAL:         return "coal"
		GameData.ResourceType.SILVER_ORE:   return "silver_ore"
		GameData.ResourceType.GOLD_ORE:     return "gold_ore"
		GameData.ResourceType.STONE_DEPOSIT: return "stone"
		GameData.ResourceType.SAND_DEPOSIT: return "sand"
		_: return ""

# ─────────────────────────────────────────────
# SIGNAL HANDLERS
# ─────────────────────────────────────────────

func _on_resource_exhausted(tile_pos: Vector2i, _resource_id: String) -> void:
	## Check if the exhausted resource is at our tile
	if tile_pos == world_tile_pos:
		_deposit_exhausted = true
		state["deposit_exhausted"] = true
		state["active"] = false
		if _draw_node:
			_draw_node.queue_redraw()
		EventBus.show_notification.emit(
			"%s deposit exhausted at %s" % [_bdef.get("name", "Miner"), str(world_tile_pos)],
			"warning", 3.0)

# ─────────────────────────────────────────────
# VISUAL (override base class drawing)
# ─────────────────────────────────────────────

func _create_visual() -> void:
	## Replace base class visual with our custom miner visual
	if _draw_node != null:
		_draw_node.queue_free()

	_draw_node = _MinerDrawNode.new()
	(_draw_node as _MinerDrawNode).miner = self
	add_child(_draw_node)

# ─────────────────────────────────────────────
# INNER CLASS: CUSTOM MINER DRAWING
# ─────────────────────────────────────────────

class _MinerDrawNode extends Node2D:
	var miner: Miner = null

	func _draw() -> void:
		if miner == null:
			return

		var bdef: Dictionary = miner._bdef
		var grid_size: Vector2i = bdef.get("grid_size", Vector2i(2, 2))
		var ts := ChunkManager.TILE_SIZE
		var width  := grid_size.x * ts
		var height := grid_size.y * ts

		var base_color: Color = bdef.get("color", Color(0.45, 0.35, 0.25))
		var is_active: bool   = miner.state.get("active", false)
		var exhausted: bool   = miner._deposit_exhausted

		## ── Body ──
		draw_rect(Rect2(2, 2, width - 4, height - 4), base_color)

		## ── Border ──
		var border_col := base_color.lightened(0.3) if is_active else base_color.darkened(0.2)
		for i in range(2):
			draw_rect(Rect2(i, i, width - i*2, height - i*2), border_col, false)

		## ── Drill bit (animated rotating cross) ──
		var cx := float(width) * 0.5
		var cy := float(height) * 0.5
		var arm_len := float(mini(width, height)) * 0.3

		var drill_color := Color(0.90, 0.85, 0.10) if is_active else Color(0.40, 0.40, 0.40)
		for i in range(4):
			var angle := miner._drill_angle + i * PI * 0.5
			var end_x := cx + cos(angle) * arm_len
			var end_y := cy + sin(angle) * arm_len
			draw_line(Vector2(cx, cy), Vector2(end_x, end_y), drill_color, 4.0)

		## Center hub
		draw_circle(Vector2(cx, cy), 8, drill_color)

		## ── Resource item icon (top-left; icon.svg fallback when no icon) ──
		if not miner._produces_item.is_empty():
			var item_def: Dictionary = GameData.get_item(miner._produces_item)
			var item_tex: Texture2D = GameData.load_texture(
				item_def.get("icon", ""), item_def.get("icon_fallback", ""))
			if item_tex:
				draw_texture_rect(item_tex, Rect2(6, 6, 18, 18), false)
				draw_rect(Rect2(6, 6, 18, 18), Color(1, 1, 1, 0.4), false)

		## ── Status indicator (top-right) ──
		if exhausted:
			## Orange = exhausted
			draw_circle(Vector2(width - 12, 12), 7, Color(1.0, 0.5, 0.0))
		elif is_active:
			## Green = working
			draw_circle(Vector2(width - 12, 12), 7, Color(0.2, 0.9, 0.4))
		else:
			## Red = no power / no resource
			draw_circle(Vector2(width - 12, 12), 7, Color(0.7, 0.15, 0.15))

		## ── Label ──
		var font := ThemeDB.get_default_theme().default_font
		var label: String = bdef.get("name", "Miner")
		draw_string(font, Vector2(6, height - 8), label,
			HORIZONTAL_ALIGNMENT_LEFT, width - 12, 11, Color(1,1,1,0.7))
