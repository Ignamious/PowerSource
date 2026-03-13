class_name WorldMap
extends Control
## ============================================================
## WORLD MAP OVERLAY
## ============================================================
## Full-screen map showing the actual game world via a
## SubViewport that shares the main scene's World2D.
## [M] to open/close. [ESC] or [M] again to close.
## Scroll wheel to zoom in/out.
##
## Zoom is expressed as a Camera2D zoom scalar.
## At DEFAULT_MAP_ZOOM the view shows ~20 chunks across.
## ============================================================

## Camera2D zoom values (higher = more zoomed in).
const DEFAULT_MAP_ZOOM := 0.03
const ZOOM_MIN         := 0.005
const ZOOM_MAX         := 0.15
const ZOOM_STEP        := 1.2

const COLOR_BG       := Color(0.05, 0.07, 0.12, 0.97)
const COLOR_BORDER   := Color(0.22, 0.28, 0.42)
const COLOR_ACCENT   := Color(0.90, 0.60, 0.08)
const COLOR_TEXT_DIM := Color(0.50, 0.48, 0.44)

var _player: Node2D = null
var _map_zoom: float = DEFAULT_MAP_ZOOM
var _map_camera: Camera2D = null
var _map_viewport: SubViewport = null
var _backfill: Node2D = null

# ─────────────────────────────────────────────
# INNER CLASS: fixed-size player marker drawn at SubViewport centre
# ─────────────────────────────────────────────

class _CenterMarker extends Control:
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 14.0, Color(1.0, 1.0, 1.0, 0.90))
		draw_circle(c, 9.0,  Color(0.90, 0.60, 0.08))


# ─────────────────────────────────────────────
# INNER CLASS: terrain backfill for explored areas
# ─────────────────────────────────────────────
## Draws coloured chunk rectangles (in world space) for every chunk that
## has been explored, even if it is outside the LOAD_RADIUS and therefore
## has no rendered terrain in the shared world_2d.  z_index=-100 keeps it
## behind the actual tile sprites for loaded chunks.

class _TerrainBackfill extends Node2D:
	const CHUNK_PX := Chunk.SIZE * ChunkManager.TILE_SIZE  # 32*64 = 2048 px
	const TILE_COLORS := {
		0: Color(0.05, 0.15, 0.35),  # DEEP_WATER
		1: Color(0.15, 0.38, 0.65),  # SHALLOW_WATER
		2: Color(0.78, 0.72, 0.52),  # SAND
		3: Color(0.24, 0.48, 0.22),  # GRASS
		4: Color(0.12, 0.32, 0.10),  # FOREST
		5: Color(0.48, 0.35, 0.20),  # DIRT
		6: Color(0.48, 0.48, 0.46),  # STONE
		7: Color(0.72, 0.72, 0.70),  # MOUNTAIN
	}
	const COLOR_EXPLORED_UNKNOWN := Color(0.08, 0.10, 0.15)

	var chunk_manager: ChunkManager = null
	var fog_of_war: FogOfWar = null

	func _draw() -> void:
		if chunk_manager == null:
			return
		for chunk_pos: Vector2i in chunk_manager._chunk_summaries:
			if fog_of_war != null and not fog_of_war.is_chunk_revealed(chunk_pos):
				continue
			var tile_type: int = chunk_manager._chunk_summaries[chunk_pos]
			var color: Color = TILE_COLORS.get(tile_type, COLOR_EXPLORED_UNKNOWN)
			draw_rect(
				Rect2(chunk_pos.x * CHUNK_PX, chunk_pos.y * CHUNK_PX, CHUNK_PX, CHUNK_PX),
				color)

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()

func setup(game: Node) -> void:
	_player = game.player
	# Share the main viewport's World2D so the SubViewport renders
	# the actual game world instead of a blank scene.
	if _map_viewport != null:
		_map_viewport.world_2d = game.get_viewport().world_2d
	if _backfill != null:
		_backfill.set("chunk_manager", game.get("chunk_manager"))
		_backfill.set("fog_of_war",   game.get("fog_of_war"))

func toggle() -> void:
	if visible:
		hide()
	else:
		show()

func _process(_delta: float) -> void:
	if not visible or _map_camera == null or _player == null:
		return
	_map_camera.position = _player.position
	if _backfill != null:
		_backfill.queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return

	if event.is_action_pressed("action_cancel") or event.is_action_pressed("action_map"):
		hide()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("zoom_in"):
		_map_zoom = clampf(_map_zoom * ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
		_map_camera.zoom = Vector2(_map_zoom, _map_zoom)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("zoom_out"):
		_map_zoom = clampf(_map_zoom / ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
		_map_camera.zoom = Vector2(_map_zoom, _map_zoom)
		get_viewport().set_input_as_handled()

# ─────────────────────────────────────────────
# UI CONSTRUCTION
# ─────────────────────────────────────────────

func _build_ui() -> void:
	# Dark overlay
	var overlay := ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.0, 0.0, 0.0, 0.70)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	# Panel — fills 80% of screen width and 90% of height
	var panel := PanelContainer.new()
	panel.anchor_left   = 0.10
	panel.anchor_right  = 0.90
	panel.anchor_top    = 0.05
	panel.anchor_bottom = 0.95
	panel.offset_left   = 0.0
	panel.offset_right  = 0.0
	panel.offset_top    = 0.0
	panel.offset_bottom = 0.0
	var ps := StyleBoxFlat.new()
	ps.bg_color = COLOR_BG
	ps.border_color = COLOR_BORDER
	ps.set_border_width_all(1)
	ps.set_corner_radius_all(8)
	ps.content_margin_left   = 16.0
	ps.content_margin_right  = 16.0
	ps.content_margin_top    = 12.0
	ps.content_margin_bottom = 12.0
	panel.add_theme_stylebox_override("panel", ps)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Header row: title left, controls hint right
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vbox.add_child(header)

	var title := Label.new()
	title.text = "WORLD MAP"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", COLOR_ACCENT)
	header.add_child(title)

	var controls_label := Label.new()
	controls_label.text = "scroll — zoom  |  [M] / [ESC] — close"
	controls_label.add_theme_font_size_override("font_size", 12)
	controls_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	controls_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(controls_label)

	# Separator
	var sep := HSeparator.new()
	sep.modulate = COLOR_BORDER
	vbox.add_child(sep)

	# SubViewport container — expands to fill remaining space
	var svc := SubViewportContainer.new()
	svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svc.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	svc.stretch = true
	vbox.add_child(svc)

	# SubViewport renders the actual game world. world_2d is assigned in
	# setup() once the game node is available.
	_map_viewport = SubViewport.new()
	_map_viewport.size = Vector2i(1920, 1080)
	_map_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	svc.add_child(_map_viewport)

	# Terrain backfill — draws explored chunk colours behind the live terrain
	var backfill := _TerrainBackfill.new()
	backfill.z_index = -100
	_map_viewport.add_child(backfill)
	_backfill = backfill

	# Camera that controls the zoomed-out view; follows player in _process().
	_map_camera = Camera2D.new()
	_map_camera.enabled = true
	_map_camera.zoom = Vector2(_map_zoom, _map_zoom)
	_map_camera.position_smoothing_enabled = false
	_map_viewport.add_child(_map_camera)

	# Fixed screen-space player marker drawn at the SubViewport centre via
	# a CanvasLayer so it stays the same size regardless of world-zoom.
	var marker_layer := CanvasLayer.new()
	_map_viewport.add_child(marker_layer)

	var marker := _CenterMarker.new()
	marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker_layer.add_child(marker)
