## Chest.gd
## ============================================================
## CHEST / STORAGE BUILDING
## ============================================================
## Chests store items passively. Inserters load and unload them.
## Chests don't consume power and don't process items.
##
## CHEST TYPES (defined in GameData):
##   chest_wood   - 2x2, 50 slots, cheap
##   chest_iron   - 2x2, 100 slots, moderate
##   chest_steel  - 2x2, 200 slots, expensive
##
## HOW CHESTS WORK:
## ----------------
## Chests are essentially just big inventory containers.
## - Inserters call give_input() to load items in.
## - Inserters call take_output() to remove items.
## - Chests treat ALL their inventory as both input AND output.
##   (Whatever is in them can be taken; anything can be put in.)
##
## FILTER MODE (future feature):
## - A chest can be set to only accept certain item types.
##
## VISUAL:
## -------
## Placeholder shows:
## - Wooden/iron/steel crate body
## - Fill level bar showing how full the chest is
## - Small color swatches of the most-stocked items
## ============================================================

class_name Chest
extends Building

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Default number of storage slots (overridden by GameData)
const DEFAULT_SLOTS := 50

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func initialize(bid: String, tile_pos: Vector2i, bstate: Dictionary, chunk: Chunk) -> void:
	super.initialize(bid, tile_pos, bstate, chunk)

	## Chests are always "active" (they're passive storage)
	state["active"] = true

	## Initialize the unified storage inventory
	if not state.has("storage"):
		state["storage"] = {}

# ─────────────────────────────────────────────
# INVENTORY OVERRIDES
## Chests use a single "storage" dict for both input and output.
## The base class uses separate inventory_in / inventory_out,
## but chests merge these into one unified pool.
# ─────────────────────────────────────────────

func take_output(item_id: String = "", count: int = 1) -> Dictionary:
	## Pull items from the chest's storage
	var storage: Dictionary = state.get("storage", {})

	if item_id.is_empty():
		## Take any item (first available)
		if storage.is_empty():
			return {}
		item_id = storage.keys()[0]

	var available: int = storage.get(item_id, 0)
	if available <= 0:
		return {}

	var taken: int = mini(count, available)
	storage[item_id] -= taken
	if storage[item_id] <= 0:
		storage.erase(item_id)
	state["storage"] = storage
	return {item_id: taken}

func give_input(item_id: String, count: int) -> int:
	## Add items to the chest's storage
	var storage: Dictionary = state.get("storage", {})
	var max_slots: int      = _bdef.get("storage_slots", DEFAULT_SLOTS)
	var max_per_slot := 200  ## Items per slot (chests are generous)

	## Check slot count
	var existing: int = storage.get(item_id, 0)
	var has_slot: bool = existing > 0 or storage.size() < max_slots

	if not has_slot:
		return 0  ## Chest is full (all slots occupied by other items)

	var space: int = max_per_slot - existing
	var actually_added: int = mini(count, space)

	if actually_added <= 0:
		return 0

	storage[item_id] = existing + actually_added
	state["storage"] = storage
	return actually_added

## Calculate fill percentage for the progress bar
func get_fill_fraction() -> float:
	var storage: Dictionary = state.get("storage", {})
	if storage.is_empty():
		return 0.0
	var max_slots: int = _bdef.get("storage_slots", DEFAULT_SLOTS)
	## Rough measure: number of item types / max slots
	return clampf(float(storage.size()) / float(max_slots), 0.0, 1.0)

# ─────────────────────────────────────────────
# VISUAL
# ─────────────────────────────────────────────

func _create_visual() -> void:
	if _draw_node != null:
		_draw_node.queue_free()
	_draw_node = _ChestDrawNode.new()
	(_draw_node as _ChestDrawNode).chest = self
	add_child(_draw_node)

# ─────────────────────────────────────────────
# INNER CLASS: CHEST DRAWING
# ─────────────────────────────────────────────

class _ChestDrawNode extends Node2D:
	var chest: Chest = null

	func _draw() -> void:
		if chest == null:
			return

		var bdef: Dictionary = chest._bdef
		var grid_size: Vector2i = bdef.get("grid_size", Vector2i(2, 2))
		var ts := ChunkManager.TILE_SIZE
		var width  := grid_size.x * ts
		var height := grid_size.y * ts

		var base_color: Color = bdef.get("color", Color(0.50, 0.35, 0.20))
		var storage: Dictionary = chest.state.get("storage", {})
		var fill: float = chest.get_fill_fraction()

		## ── Box body ──
		draw_rect(Rect2(3, 3, width - 6, height - 6), base_color)

		## ── Wood planks pattern (horizontal lines) ──
		var plank_color := base_color.darkened(0.15)
		var plank_count := 4
		for i in range(1, plank_count):
			var py := float(height) / plank_count * i
			draw_line(Vector2(4, py), Vector2(width - 4, py), plank_color, 2.0)

		## ── Metal corner brackets ──
		var bracket_color := base_color.lightened(0.3)
		var bracket_size := 12
		for cx in [3, width - 3 - bracket_size]:
			for cy in [3, height - 3 - bracket_size]:
				## L-shaped bracket
				draw_rect(Rect2(cx, cy, bracket_size, 4), bracket_color)
				draw_rect(Rect2(cx, cy, 4, bracket_size), bracket_color)

		## ── Lid highlight ──
		draw_rect(Rect2(4, 4, width - 8, height * 0.15), base_color.lightened(0.25))
		draw_line(Vector2(4, height * 0.15 + 4),
			Vector2(width - 4, height * 0.15 + 4),
			base_color.darkened(0.3), 2.0)

		## ── Fill level bar ──
		var bar_h := 8.0
		var bar_y := height - bar_h - 4
		draw_rect(Rect2(5, bar_y, width - 10, bar_h), Color(0.1, 0.1, 0.1))
		if fill > 0.0:
			var fill_color := Color(0.2, 0.9, 0.3)
			if fill > 0.9:
				fill_color = Color(0.9, 0.3, 0.1)  ## Red when nearly full
			elif fill > 0.7:
				fill_color = Color(0.9, 0.7, 0.1)  ## Yellow when getting full
			draw_rect(Rect2(5, bar_y, (width - 10) * fill, bar_h), fill_color)

		## ── Item icons (up to 5 items; icon.svg fallback when no icon) ──
		var swatch_size := 14
		var swatch_margin := 4
		var swatch_y := height * 0.25
		var items_shown := 0
		for item_id in storage:
			if items_shown >= 5:
				break
			var item_def: Dictionary = GameData.get_item(item_id)
			var item_tex: Texture2D = GameData.load_texture(
				item_def.get("icon", ""), item_def.get("icon_fallback", ""))
			if item_tex:
				var swatch_x := swatch_margin + items_shown * (swatch_size + swatch_margin)
				draw_texture_rect(item_tex, Rect2(swatch_x, swatch_y, swatch_size, swatch_size), false)
				draw_rect(Rect2(swatch_x, swatch_y, swatch_size, swatch_size),
					Color(1, 1, 1, 0.4), false)
				items_shown += 1

		## ── Border ──
		draw_rect(Rect2(0, 0, width, height), base_color.darkened(0.5), false)
		draw_rect(Rect2(1, 1, width - 2, height - 2), base_color.darkened(0.3), false)

		## ── Label ──
		var font := ThemeDB.get_default_theme().default_font
		draw_string(font, Vector2(6, height - 16), bdef.get("name", "Chest"),
			HORIZONTAL_ALIGNMENT_LEFT, width - 12, 11, Color(1,1,1,0.7))
