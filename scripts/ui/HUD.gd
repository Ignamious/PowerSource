## HUD.gd
## ============================================================
## HEADS-UP DISPLAY (In-Game)
## ============================================================
## Shows all the important real-time information the player needs:
##   - Power bar (current/max with color coding)
##   - Hotbar (quick item slots)
##   - Mini-map
##   - Game time / day indicator
##   - Notifications (toast messages)
##   - Status text (what mode the player is in)
##   - Tile tooltip (lower-right, shows terrain/resource under cursor)
##
## UPDATE FREQUENCY:
## -----------------
## Power bar updates on EventBus.player_power_changed (per frame)
## Inventory updates on EventBus.player_inventory_changed
## Game time updates every 0.5 seconds (_process timer)
## Tooltip updates every frame
## ============================================================

class_name HUD
extends Control

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const COLOR_POWER_HIGH   := Color(0.20, 0.75, 0.45)  # Green: >50%
const COLOR_POWER_MED    := Color(0.90, 0.65, 0.10)  # Yellow: 20-50%
const COLOR_POWER_LOW    := Color(0.85, 0.20, 0.20)  # Red: <20%
const COLOR_PANEL_BG     := Color(0.05, 0.07, 0.12, 0.85)
const COLOR_HOTBAR_BG    := Color(0.08, 0.10, 0.16, 0.90)
const COLOR_HOTBAR_SEL   := Color(0.90, 0.60, 0.08, 0.40)
const COLOR_TEXT         := Color(0.88, 0.85, 0.78)

const HOTBAR_COLS      := 10    ## Slots per row
const HOTBAR_ROWS_VIS  := 3     ## Visible rows in HUD at once
const HOTBAR_SLOT_SIZE := 38    ## Pixel size of each slot
const NOTIFICATION_DURATION := 3.0

# ─────────────────────────────────────────────
# NODE REFERENCES
# ─────────────────────────────────────────────

var _power_bar: ProgressBar = null
var _power_label: Label = null
var _time_label: Label = null
var _status_label: Label = null
## Root container for the hotbar block (rows + scroll arrows)
var _hotbar_root: HBoxContainer = null
## VBox holding the 3 HBoxContainers (one per visible row)
# var _hotbar_rows_vbox: VBoxContainer = null
## Flat array of 30 slot Panel nodes (HOTBAR_ROWS_VIS × HOTBAR_COLS)
var _hotbar_slots: Array = []
var _scroll_up_btn: Button = null
var _scroll_dn_btn: Button = null
var _notification_container: VBoxContainer = null
var _minimap_canvas: _MinimapCanvas = null
var _minimap_viewport: SubViewport = null
var _minimap_camera: Camera2D = null
var _tooltip: _TileTooltip = null
@onready var _hotbar_rows_vbox = $Control/HBoxContainer

## Craft queue panel (bottom-left, above hotbar)
var _craft_queue_panel: _CraftQueuePanel = null

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

var _current_power: float = 0.0
var _max_power: float = 100.0
var _player_inventory: Dictionary = {}
var _selected_slot: int = 0
var _time_update_timer: float = 0.0
var _game_ref: Node = null         # Reference to Game.gd
var _camera: Camera2D = null       # Main game camera (for tooltip world-pos)
var _chunk_manager_ref: ChunkManager = null  # For tooltip tile lookup
## Cached reference to the player node (set via set_minimap_refs)
var _player_ref: Node = null

var _minimap_player: Node2D = null
var _minimap_chunk_manager: ChunkManager = null

## Container for the mining progress bar (hidden when not mining)
var _mining_bar_container: Control = null
var _mining_bar: ProgressBar = null

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP  # HUD doesn't eat input by default

	_build_ui()
	_connect_signals()

func _process(delta: float) -> void:
	# Update game time display and minimap every 0.5 seconds
	_time_update_timer += delta
	if _time_update_timer >= 0.5:
		_time_update_timer = 0.0
		_update_time_display()
		if _minimap_camera != null and _minimap_player != null:
			_minimap_camera.position = _minimap_player.position

	# Update cursor tile tooltip every frame
	if _tooltip != null:
		_tooltip.update_tooltip(_camera, _chunk_manager_ref)

	# Update mining progress bar every frame
	if _mining_bar_container != null and _minimap_player != null:
		var player_is_mining: bool = _minimap_player.get("is_mining")
		_mining_bar_container.visible = player_is_mining
		if player_is_mining and _mining_bar != null:
			_mining_bar.value = _minimap_player.get("mining_progress")

# ─────────────────────────────────────────────
# UI CONSTRUCTION
# ─────────────────────────────────────────────

func _build_ui() -> void:
	# ── POWER BAR (top-left) ─────────────────────────────────
	var power_panel := _make_panel()
	power_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	power_panel.offset_right = 300
	power_panel.offset_bottom = 60
	power_panel.offset_left = 10
	power_panel.offset_top = 10
	add_child(power_panel)

	# Lightning bolt icon
	var power_icon := Label.new()
	power_icon.text = "⚡"
	power_icon.set_anchors_preset(Control.PRESET_TOP_LEFT)
	power_icon.offset_left = 18; power_icon.offset_top = 16
	power_icon.offset_right = 45; power_icon.offset_bottom = 50
	power_icon.add_theme_font_size_override("font_size", 22)
	power_icon.add_theme_color_override("font_color", Color(0.90, 0.65, 0.10))
	power_icon.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(power_icon)

	_power_bar = ProgressBar.new()
	_power_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_power_bar.offset_left = 45; _power_bar.offset_top = 18
	_power_bar.offset_right = 290; _power_bar.offset_bottom = 40
	_power_bar.min_value = 0.0; _power_bar.max_value = 1.0
	_power_bar.value = 0.8
	_power_bar.show_percentage = false
	_power_bar.mouse_filter = Control.MOUSE_FILTER_STOP

	var pb_style := StyleBoxFlat.new()
	pb_style.bg_color = COLOR_POWER_HIGH
	pb_style.corner_radius_top_left = 3; pb_style.corner_radius_top_right = 3
	pb_style.corner_radius_bottom_left = 3; pb_style.corner_radius_bottom_right = 3
	_power_bar.add_theme_stylebox_override("fill", pb_style)
	var pb_bg_style := StyleBoxFlat.new()
	pb_bg_style.bg_color = Color(0.08, 0.10, 0.15)
	pb_bg_style.corner_radius_top_left = 3; pb_bg_style.corner_radius_top_right = 3
	pb_bg_style.corner_radius_bottom_left = 3; pb_bg_style.corner_radius_bottom_right = 3
	_power_bar.add_theme_stylebox_override("background", pb_bg_style)
	add_child(_power_bar)

	_power_label = Label.new()
	_power_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_power_label.offset_left = 45; _power_label.offset_top = 40
	_power_label.offset_right = 290; _power_label.offset_bottom = 60
	_power_label.text = "100 kJ / 100 kJ"
	_power_label.add_theme_font_size_override("font_size", 12)
	_power_label.add_theme_color_override("font_color", COLOR_TEXT)
	_power_label.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_power_label)

	# ── TIME DISPLAY (top-right) ──────────────────────────────
	var time_panel := _make_panel()
	time_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	time_panel.anchor_left = 1.0
	time_panel.offset_left = -180; time_panel.offset_right = -10
	time_panel.offset_top = 10; time_panel.offset_bottom = 50
	add_child(time_panel)

	_time_label = Label.new()
	_time_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_time_label.anchor_left = 1.0
	_time_label.offset_left = -175; _time_label.offset_right = -14
	_time_label.offset_top = 14; _time_label.offset_bottom = 46
	_time_label.text = "Day 1  00:00"
	_time_label.add_theme_font_size_override("font_size", 16)
	_time_label.add_theme_color_override("font_color", COLOR_TEXT)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_time_label.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_time_label)

	# ── HOTBAR (bottom-center) ────────────────────────────────
	# Layout: [▲] [VBox of 3 row HBoxContainers] [▼]
	# Total visible: 3 rows × 10 cols of HOTBAR_SLOT_SIZE slots

	var slot_step: int = HOTBAR_SLOT_SIZE + 3
	var rows_height: int = HOTBAR_ROWS_VIS * slot_step - 3
	var grid_width: int  = HOTBAR_COLS * slot_step - 3
	var arrow_w: int     = 22
	var total_width: int = grid_width + arrow_w * 2 + 8  # 8px padding between arrows and grid

	# Background panel
	var hotbar_bg := _make_panel()
	hotbar_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hotbar_bg.anchor_left  = 0.5
	hotbar_bg.anchor_right = 0.5
	hotbar_bg.offset_left   = -total_width / 2 - 4
	hotbar_bg.offset_right  =  total_width / 2 + 4
	hotbar_bg.offset_top    = -rows_height - 14
	hotbar_bg.offset_bottom = -6
	add_child(hotbar_bg)

	# Root HBox: scroll-up | rows | scroll-down
	_hotbar_root = HBoxContainer.new()
	_hotbar_root.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hotbar_root.anchor_left  = 0.5
	_hotbar_root.anchor_right = 0.5
	_hotbar_root.offset_left   = -total_width / 2
	_hotbar_root.offset_right  =  total_width / 2
	_hotbar_root.offset_top    = -rows_height - 10
	_hotbar_root.offset_bottom = -8
	_hotbar_root.add_theme_constant_override("separation", 4)
	_hotbar_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_hotbar_root)

	# ▲ scroll button
	_scroll_up_btn = Button.new()
	_scroll_up_btn.text = "▲"
	_scroll_up_btn.custom_minimum_size = Vector2(arrow_w, rows_height)
	_scroll_up_btn.size_flags_vertical = Control.SIZE_FILL
	_scroll_up_btn.pressed.connect(_on_hotbar_scroll.bind(-1))
	_hotbar_root.add_child(_scroll_up_btn)

	# VBox of 3 visible rows
	_hotbar_rows_vbox = VBoxContainer.new()
	_hotbar_rows_vbox.add_theme_constant_override("separation", 3)
	_hotbar_rows_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hotbar_rows_vbox.mouse_filter = Control.MOUSE_FILTER_STOP
	_hotbar_root.add_child(_hotbar_rows_vbox)

	# ▼ scroll button
	_scroll_dn_btn = Button.new()
	_scroll_dn_btn.text = "▼"
	_scroll_dn_btn.custom_minimum_size = Vector2(arrow_w, rows_height)
	_scroll_dn_btn.size_flags_vertical = Control.SIZE_FILL
	_scroll_dn_btn.pressed.connect(_on_hotbar_scroll.bind(1))
	_hotbar_root.add_child(_scroll_dn_btn)

	# Create 3 visible rows × 10 slots each
	for r in HOTBAR_ROWS_VIS:
		var row_hbox := HBoxContainer.new()
		row_hbox.add_theme_constant_override("separation", 3)
		row_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_hbox.mouse_filter = Control.MOUSE_FILTER_STOP
		_hotbar_rows_vbox.add_child(row_hbox)
		for c in HOTBAR_COLS:
			var slot := _create_hotbar_slot(r, c)
			row_hbox.add_child(slot)
			_hotbar_slots.append(slot)

	# ── STATUS TEXT (above hotbar) ────────────────────────────
	var hotbar_total_h: int = HOTBAR_ROWS_VIS * (HOTBAR_SLOT_SIZE + 3)
	_status_label = Label.new()
	_status_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_status_label.anchor_left = 0.2; _status_label.anchor_right = 0.8
	_status_label.offset_top = -hotbar_total_h - 36
	_status_label.offset_bottom = -hotbar_total_h - 16
	_status_label.text = _build_status_text(false)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 15)
	_status_label.add_theme_color_override("font_color", Color(0.90, 0.60, 0.08))
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_status_label)

	# ── MINING PROGRESS BAR (above hotbar, visible only while mining) ─────────
	var mb_width: int = HOTBAR_COLS * (HOTBAR_SLOT_SIZE + 3)

	_mining_bar_container = Control.new()
	_mining_bar_container.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_mining_bar_container.anchor_left  = 0.5
	_mining_bar_container.anchor_right = 0.5
	_mining_bar_container.offset_left   = -mb_width / 2
	_mining_bar_container.offset_right  =  mb_width / 2
	_mining_bar_container.offset_top    = -hotbar_total_h - 56
	_mining_bar_container.offset_bottom = -hotbar_total_h - 38
	_mining_bar_container.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	_mining_bar_container.visible = false
	add_child(_mining_bar_container)

	# Dark amber tinted background
	var mb_bg := ColorRect.new()
	mb_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	mb_bg.color = Color(0.07, 0.05, 0.02, 0.92)
	mb_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mining_bar_container.add_child(mb_bg)

	# Pickaxe icon on the left
	var mb_icon := Label.new()
	mb_icon.text = "⛏"
	mb_icon.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	mb_icon.offset_left  = 5
	mb_icon.offset_right = 25
	mb_icon.add_theme_font_size_override("font_size", 13)
	mb_icon.add_theme_color_override("font_color", Color(0.90, 0.60, 0.08))
	mb_icon.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	mb_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mining_bar_container.add_child(mb_icon)

	# "Mining…" label on the right
	var mb_label := Label.new()
	mb_label.text = "Mining…"
	mb_label.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	mb_label.offset_left  = -72
	mb_label.offset_right = -6
	mb_label.add_theme_font_size_override("font_size", 12)
	mb_label.add_theme_color_override("font_color", Color(0.90, 0.60, 0.08))
	mb_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mb_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	mb_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mining_bar_container.add_child(mb_label)

	# Amber progress bar filling the space between icon and label
	_mining_bar = ProgressBar.new()
	_mining_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mining_bar.offset_left   = 28
	_mining_bar.offset_right  = -76
	_mining_bar.offset_top    = 4
	_mining_bar.offset_bottom = -4
	_mining_bar.min_value = 0.0
	_mining_bar.max_value = 1.0
	_mining_bar.value = 0.0
	_mining_bar.show_percentage = false
	_mining_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var mb_fill := StyleBoxFlat.new()
	mb_fill.bg_color = Color(0.90, 0.60, 0.08)
	mb_fill.corner_radius_top_left    = 3
	mb_fill.corner_radius_top_right   = 3
	mb_fill.corner_radius_bottom_left = 3
	mb_fill.corner_radius_bottom_right = 3
	_mining_bar.add_theme_stylebox_override("fill", mb_fill)

	var mb_track := StyleBoxFlat.new()
	mb_track.bg_color = Color(0.10, 0.08, 0.03)
	mb_track.corner_radius_top_left    = 3
	mb_track.corner_radius_top_right   = 3
	mb_track.corner_radius_bottom_left = 3
	mb_track.corner_radius_bottom_right = 3
	_mining_bar.add_theme_stylebox_override("background", mb_track)
	_mining_bar_container.add_child(_mining_bar)

	# Pre-compute minimap dimensions so the notification container can avoid overlap
	var mini_canvas_px: int = _MinimapCanvas.TILE_PX * _MinimapCanvas.TILE_RADIUS * 2
	var mini_panel_w: int = mini_canvas_px + 16   # 8px margin each side → 176
	var mini_panel_h: int = mini_canvas_px + 44   # label + canvas + padding → 204
	var mini_top: int     = 60                     # starts below time display (y≈50)

	# ── NOTIFICATIONS (right side, left of minimap) ───────────
	_notification_container = VBoxContainer.new()
	_notification_container.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_notification_container.anchor_left = 1.0
	_notification_container.offset_left  = -400
	_notification_container.offset_right = -(mini_panel_w + 20)  # stay left of minimap
	_notification_container.offset_top   = 70
	_notification_container.offset_bottom = 500
	_notification_container.add_theme_constant_override("separation", 6)
	_notification_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_notification_container)

	# ── MINIMAP (top-right, below time display) ───────────────
	var minimap_bg := _make_panel()
	minimap_bg.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	minimap_bg.anchor_left   = 1.0
	minimap_bg.anchor_top    = 0.0
	minimap_bg.offset_left   = -(mini_panel_w + 10)
	minimap_bg.offset_right  = -10
	minimap_bg.offset_top    = mini_top
	minimap_bg.offset_bottom = mini_top + mini_panel_h
	add_child(minimap_bg)

	var minimap_label := Label.new()
	minimap_label.text = "MAP  [M]"
	minimap_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	minimap_label.anchor_left   = 1.0
	minimap_label.anchor_top    = 0.0
	minimap_label.offset_left   = -(mini_panel_w + 6)
	minimap_label.offset_right  = -14
	minimap_label.offset_top    = mini_top + 4
	minimap_label.offset_bottom = mini_top + 20
	minimap_label.add_theme_font_size_override("font_size", 11)
	minimap_label.add_theme_color_override("font_color", Color(0.70, 0.68, 0.62))
	minimap_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	minimap_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(minimap_label)

	var _mini_svc := SubViewportContainer.new()
	_mini_svc.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_mini_svc.anchor_left   = 1.0
	_mini_svc.anchor_top    = 0.0
	_mini_svc.offset_left   = -(mini_canvas_px + 18)
	_mini_svc.offset_right  = -18
	_mini_svc.offset_top    = mini_top + 22
	_mini_svc.offset_bottom = mini_top + 22 + mini_canvas_px
	_mini_svc.custom_minimum_size = Vector2(mini_canvas_px, mini_canvas_px)
	_mini_svc.stretch = true
	_mini_svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_mini_svc)
	_minimap_viewport = SubViewport.new()
	_minimap_viewport.size = Vector2i(mini_canvas_px, mini_canvas_px)
	_minimap_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	_mini_svc.add_child(_minimap_viewport)
	_minimap_camera = Camera2D.new()
	_minimap_camera.enabled = true
	var _mini_zoom := float(_MinimapCanvas.TILE_PX) / float(ChunkManager.TILE_SIZE)
	_minimap_camera.zoom = Vector2(_mini_zoom, _mini_zoom)
	_minimap_camera.position_smoothing_enabled = false
	_minimap_viewport.add_child(_minimap_camera)
	var _mini_marker_layer := CanvasLayer.new()
	_minimap_viewport.add_child(_mini_marker_layer)
	var _mini_marker := _MinimapMarker.new()
	_mini_marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mini_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini_marker_layer.add_child(_mini_marker)

	# ── TILE TOOLTIP (lower-right, above hotbar area) ─────────
	_tooltip = _TileTooltip.new()
	_tooltip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_tooltip.anchor_left = 1.0
	_tooltip.anchor_top  = 1.0
	_tooltip.offset_left   = -230
	_tooltip.offset_right  = -10
	_tooltip.offset_top    = -(HOTBAR_SLOT_SIZE + 100)   # 100px panel above hotbar
	_tooltip.offset_bottom = -(HOTBAR_SLOT_SIZE + 18)
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.visible = false
	add_child(_tooltip)

	# ── CRAFT QUEUE (bottom-left, above hotbar) ────────────────
	_craft_queue_panel = _CraftQueuePanel.new()
	_craft_queue_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_craft_queue_panel.anchor_top = 1.0
	_craft_queue_panel.offset_left   = 10
	_craft_queue_panel.offset_right  = 240
	_craft_queue_panel.offset_top    = -(rows_height + 14 + 160)  # above hotbar, up to 5 slots
	_craft_queue_panel.offset_bottom = -(rows_height + 14)
	_craft_queue_panel.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	_craft_queue_panel.visible = false
	add_child(_craft_queue_panel)

func _create_hotbar_slot(vis_row: int, col: int) -> Control:
	## vis_row = 0..2 (which visible row), col = 0..9
	var slot := Panel.new()
	slot.custom_minimum_size = Vector2(HOTBAR_SLOT_SIZE, HOTBAR_SLOT_SIZE)
	slot.set_meta("vis_row", vis_row)
	slot.set_meta("col", col)

	var style_empty := StyleBoxFlat.new()
	style_empty.bg_color = Color(0.06, 0.08, 0.12)
	style_empty.border_color = Color(0.20, 0.22, 0.30)
	style_empty.border_width_left = 1; style_empty.border_width_right = 1
	style_empty.border_width_top = 1; style_empty.border_width_bottom = 1
	style_empty.corner_radius_top_left = 4; style_empty.corner_radius_top_right = 4
	style_empty.corner_radius_bottom_left = 4; style_empty.corner_radius_bottom_right = 4
	slot.add_theme_stylebox_override("panel", style_empty)

	# Number key label (col 0 = key 1 … col 9 = key 0)
	var num_label := Label.new()
	num_label.text = str((col + 1) % 10)
	num_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	num_label.offset_left = 2; num_label.offset_top = 1
	num_label.offset_right = 12; num_label.offset_bottom = 10
	num_label.add_theme_font_size_override("font_size", 10)
	num_label.add_theme_color_override("font_color", Color(0.45, 0.43, 0.40))
	num_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(num_label)

	# Item color swatch (placeholder for icon)
	var item_swatch := ColorRect.new()
	item_swatch.name = "ItemSwatch"
	item_swatch.color = Color.TRANSPARENT
	item_swatch.set_anchors_preset(Control.PRESET_CENTER)
	item_swatch.offset_left = -11; item_swatch.offset_right = 11
	item_swatch.offset_top  = -9; item_swatch.offset_bottom = 9
	item_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(item_swatch)

	# Count label (bottom-right)
	var count_label := Label.new()
	count_label.name = "CountLabel"
	count_label.text = ""
	count_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	count_label.anchor_left = 1.0; count_label.anchor_top = 1.0
	count_label.offset_left = -19; count_label.offset_right = -2
	count_label.offset_top  = -11; count_label.offset_bottom = -2
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count_label.add_theme_font_size_override("font_size", 10)
	count_label.add_theme_color_override("font_color", Color.WHITE)
	count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(count_label)

	# Click → select row/col; right-click → build mode
	slot.gui_input.connect(_on_hotbar_slot_input.bind(vis_row, col))

	## Accept inv_item drops from InventoryUI drag-and-drop
	var vis_row_cap: int = vis_row
	var col_cap: int = col
	slot.set_drag_forwarding(
		func(_pos: Vector2) -> Variant: return null,
		func(_pos: Vector2, data: Variant) -> bool: return _can_drop_on_hotbar(data),
		func(_pos: Vector2, data: Variant) -> void: _drop_on_hotbar(data, vis_row_cap, col_cap)
	)

	return slot

func _make_panel() -> ColorRect:
	var p := ColorRect.new()
	p.color = COLOR_PANEL_BG
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

# ─────────────────────────────────────────────
# SIGNAL CONNECTIONS
# ─────────────────────────────────────────────

func _connect_signals() -> void:
	EventBus.player_power_changed.connect(_on_power_changed)
	EventBus.player_inventory_changed.connect(_on_inventory_changed)
	EventBus.show_notification.connect(_on_show_notification)
	EventBus.build_menu_toggled.connect(_on_build_mode_changed)
	EventBus.craft_queue_changed.connect(_on_craft_queue_changed)

func _on_craft_queue_changed(queue: Array) -> void:
	if _craft_queue_panel:
		_craft_queue_panel.update_queue(queue)
		_craft_queue_panel.visible = not queue.is_empty()

func _on_hotbar_scroll(direction: int) -> void:
	if _player_ref and _player_ref.has_method("scroll_hotbar_rows"):
		_player_ref.scroll_hotbar_rows(direction)
		_update_hotbar_display()

func _on_hotbar_slot_input(event: InputEvent, vis_row: int, col: int) -> void:
	if event is InputEventMouseButton and event.pressed:
		get_viewport().set_input_as_handled()  ## Prevent click passing through to game world
		if not _player_ref:
			return
		var player_row: int = _player_ref.hotbar_row_scroll + vis_row
		if event.button_index == MOUSE_BUTTON_LEFT:
			## LMB: make this row active, select the column; enter build mode if building
			_player_ref.set_hotbar_active_row(player_row)
			_player_ref.selected_slot = col
			_update_hotbar_display()
			var lmb_item = _player_ref.get_hotbar_item(player_row, col)
			if lmb_item is String and lmb_item != "" and GameData.is_building(lmb_item):
				_player_ref.enter_build_mode_for(lmb_item)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			## RMB: if slot has a building, enter build mode
			var item_id = _player_ref.get_hotbar_item(player_row, col)
			if item_id is String and item_id != "":
				_player_ref.enter_build_mode_for(item_id)

# ─────────────────────────────────────────────
# SIGNAL HANDLERS
# ─────────────────────────────────────────────

func _on_power_changed(current: float, max_pwr: float) -> void:
	_current_power = current
	_max_power = max_pwr

	var fraction := current / max_pwr if max_pwr > 0 else 0.0
	_power_bar.value = fraction

	# Color coding
	var bar_color: Color
	if fraction > 0.5:
		bar_color = COLOR_POWER_HIGH
	elif fraction > 0.2:
		bar_color = COLOR_POWER_MED
	else:
		bar_color = COLOR_POWER_LOW

	(_power_bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = bar_color

	# Update label
	var cur_kj := int(current / 1000)
	var max_kj := int(max_pwr / 1000)
	_power_label.text = "%d kJ / %d kJ" % [cur_kj, max_kj]

func _on_inventory_changed(inventory: Dictionary) -> void:
	_player_inventory = inventory
	_update_hotbar_display()

func _on_show_notification(message: String, type: String, duration: float) -> void:
	_show_notification(message, type, duration)

func _build_status_text(in_build_mode: bool) -> String:
	var inv_key  := Settings.get_key_display("action_inventory")
	var rot_key  := Settings.get_key_display("action_rotate_cw")
	var res_key  := Settings.get_key_display("action_research")
	var char_key := Settings.get_key_display("action_character")
	if in_build_mode:
		return "[LMB] Place  |  [%s] Rotate  |  [RMB] Cancel" % rot_key
	return "[RMB] Mine  |  [%s] Inv  |  [%s] Research  |  [%s] Char" % [inv_key, res_key, char_key]

func _on_build_mode_changed(is_open: bool) -> void:
	if _status_label:
		_status_label.text = _build_status_text(is_open)

# ─────────────────────────────────────────────
# UPDATES
# ─────────────────────────────────────────────

func _can_drop_on_hotbar(data: Variant) -> bool:
	return data is Dictionary and data.get("type", "") == "inv_item" and data.get("item_id", "") != ""

func _drop_on_hotbar(data: Variant, vis_row: int, col: int) -> void:
	if not _can_drop_on_hotbar(data) or not _player_ref:
		return
	var player_row: int = _player_ref.hotbar_row_scroll + vis_row
	var item_id: String = data.get("item_id", "")
	_player_ref.assign_hotbar(player_row, col, item_id)
	_update_hotbar_display()

func _update_hotbar_display() -> void:
	if not _player_ref:
		return

	var scroll: int   = _player_ref.hotbar_row_scroll
	var active: int   = _player_ref.hotbar_active_row
	var sel_col: int  = _player_ref.selected_slot

	# Tint for active vs. inactive rows
	var COLOR_ACTIVE_ROW   := Color(0.90, 0.60, 0.08, 0.30)  # Amber tint
	var COLOR_INACTIVE_ROW := Color(0.0, 0.0, 0.0, 0.0)

	for vis_r in HOTBAR_ROWS_VIS:
		var player_row: int = scroll + vis_r
		for c in HOTBAR_COLS:
			var slot_idx: int = vis_r * HOTBAR_COLS + c
			if slot_idx >= _hotbar_slots.size():
				break
			var slot: Panel = _hotbar_slots[slot_idx]

			var item_id = _player_ref.get_hotbar_item(player_row, c)
			var item_name: String = str(item_id) if item_id != null else ""
			var count: int = _player_inventory.get(item_name, 0) if item_name != "" else 0
			var item_def: Dictionary = GameData.get_item(item_name) if item_name != "" else {}

			# Swatch color
			var swatch: ColorRect = slot.get_node_or_null("ItemSwatch")
			if swatch:
				if item_name != "":
					swatch.color = item_def.get("color", Color(0.4, 0.4, 0.5))
				else:
					swatch.color = Color.TRANSPARENT

			# Count label
			var lbl: Label = slot.get_node_or_null("CountLabel")
			if lbl:
				lbl.text = str(count) if (item_name != "" and count > 1) else ""

			# Border highlighting
			var is_active_slot := (player_row == active and c == sel_col)
			var style := slot.get_theme_stylebox("panel") as StyleBoxFlat
			if style:
				if is_active_slot:
					style.border_color = Color(0.90, 0.60, 0.08)
					style.border_width_left = 2; style.border_width_right = 2
					style.border_width_top = 2;  style.border_width_bottom = 2
					style.bg_color = Color(0.12, 0.10, 0.04)
				elif player_row == active:
					style.border_color = Color(0.60, 0.42, 0.08)
					style.border_width_left = 1; style.border_width_right = 1
					style.border_width_top = 1;  style.border_width_bottom = 1
					style.bg_color = Color(0.09, 0.09, 0.06)
				else:
					style.border_color = Color(0.20, 0.22, 0.30)
					style.border_width_left = 1; style.border_width_right = 1
					style.border_width_top = 1;  style.border_width_bottom = 1
					style.bg_color = Color(0.06, 0.08, 0.12)

func _update_time_display() -> void:
	if _game_ref and _game_ref.has_method("get_game_time_string"):
		_time_label.text = _game_ref.get_game_time_string()

func _show_notification(message: String, type: String, _duration: float) -> void:
	## Create a toast notification that fades out
	var notif := Label.new()
	notif.text = message
	notif.add_theme_font_size_override("font_size", 15)

	var color: Color
	match type:
		"success": color = Color(0.20, 0.85, 0.45)
		"warning": color = Color(0.90, 0.65, 0.10)
		"error":   color = Color(0.85, 0.20, 0.20)
		_:         color = Color.WHITE

	notif.add_theme_color_override("font_color", color)
	notif.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.07, 0.12, 0.90)
	style.border_color = color
	style.border_width_left = 3
	style.corner_radius_top_left = 4; style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4; style.corner_radius_bottom_right = 4
	style.content_margin_left = 12; style.content_margin_right = 12
	style.content_margin_top = 6; style.content_margin_bottom = 6
	notif.add_theme_stylebox_override("normal", style)

	_notification_container.add_child(notif)

	# Animate fade out and remove
	var tween := create_tween()
	tween.tween_interval(_duration - 0.5)
	tween.tween_property(notif, "modulate:a", 0.0, 0.5)
	tween.tween_callback(notif.queue_free)

func set_game_reference(game: Node) -> void:
	_game_ref = game
	# Cache camera and chunk_manager for the tooltip
	_camera = game.get("camera")
	_chunk_manager_ref = game.get("chunk_manager")
	if _minimap_viewport != null:
		_minimap_viewport.world_2d = game.get_viewport().world_2d

## Wire the minimap to the player and chunk manager after game setup.
func set_minimap_refs(player: Node2D, chunk_manager: ChunkManager) -> void:
	_player_ref = player
	_minimap_player = player
	_minimap_chunk_manager = chunk_manager
	if _minimap_canvas:
		_minimap_canvas.player = player
		_minimap_canvas.chunk_manager = chunk_manager
	_update_hotbar_display()

# ─────────────────────────────────────────────
# INNER CLASS: tile tooltip (lower-right)
# ─────────────────────────────────────────────

class _TileTooltip extends Control:
	## Displays terrain and resource information for the tile under the cursor.

	const TILE_NAMES := {
		0: "Deep Water",
		1: "Shallow Water",
		2: "Sand",
		3: "Grass",
		4: "Forest",
		5: "Dirt",
		6: "Stone",
		7: "Mountain",
	}
	const RESOURCE_NAMES := {
		1: "Iron Ore",
		2: "Copper Ore",
		3: "Coal",
		4: "Silver Ore",
		5: "Gold Ore",
		6: "Oil",
		7: "Trees",
		8: "Water Source",
		9: "Stone",
		10: "Sand",
	}
	const RESOURCE_COLORS := {
		1: Color(0.75, 0.40, 0.15),
		2: Color(0.88, 0.55, 0.18),
		3: Color(0.35, 0.33, 0.30),
		4: Color(0.80, 0.80, 0.88),
		5: Color(0.98, 0.85, 0.05),
		6: Color(0.25, 0.20, 0.30),
		7: Color(0.24, 0.50, 0.20),
		9: Color(0.55, 0.53, 0.50),
		10: Color(0.78, 0.72, 0.52),
	}

	var _bg: ColorRect = null
	var _terrain_label: Label = null
	var _resource_label: Label = null
	var _amount_label: Label = null
	var _building_label: Label = null

	func _ready() -> void:
		# Background panel
		_bg = ColorRect.new()
		_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_bg.color = Color(0.04, 0.06, 0.10, 0.88)
		_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_bg)

		# Left accent bar
		var bar := ColorRect.new()
		bar.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		bar.offset_right = 3
		bar.color = Color(0.22, 0.28, 0.42)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bar)

		var vbox := VBoxContainer.new()
		vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
		vbox.offset_left = 10; vbox.offset_right = -6
		vbox.offset_top = 6; vbox.offset_bottom = -6
		vbox.add_theme_constant_override("separation", 3)
		vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(vbox)

		_terrain_label = _make_label(Color(0.70, 0.68, 0.62), 12)
		_resource_label = _make_label(Color(0.90, 0.78, 0.50), 13)
		_amount_label = _make_label(Color(0.55, 0.65, 0.55), 11)
		_building_label = _make_label(Color(0.50, 0.70, 0.90), 11)

		vbox.add_child(_terrain_label)
		vbox.add_child(_resource_label)
		vbox.add_child(_amount_label)
		vbox.add_child(_building_label)

	func _make_label(color: Color, font_size: int) -> Label:
		var l := Label.new()
		l.add_theme_color_override("font_color", color)
		l.add_theme_font_size_override("font_size", font_size)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return l

	## Called every frame by HUD._process().
	func update_tooltip(camera: Camera2D, cm: ChunkManager) -> void:
		if camera == null or cm == null:
			visible = false
			return

		# Convert screen mouse position to world position via camera transform
		var screen_pos := get_viewport().get_mouse_position()
		var vp_size := get_viewport().get_visible_rect().size
		var world_pos := camera.global_position + (screen_pos - vp_size * 0.5) / camera.zoom.x
		var tile_pos := Vector2i(
			floori(world_pos.x / ChunkManager.TILE_SIZE),
			floori(world_pos.y / ChunkManager.TILE_SIZE)
		)

		var chunk := cm.get_chunk_at_world(tile_pos.x, tile_pos.y)
		if chunk == null or not chunk.is_generated:
			visible = false
			return

		var local := chunk.world_to_local(tile_pos.x, tile_pos.y)
		var tile_type     := chunk.get_tile(local.x, local.y)
		var resource_type := chunk.get_resource(local.x, local.y)
		var resource_amt  := chunk.get_resource_amount(local.x, local.y)

		# Terrain
		_terrain_label.text = TILE_NAMES.get(tile_type, "Unknown")

		# Resource
		if resource_type > 0:
			var res_name: String = RESOURCE_NAMES.get(resource_type, "Resource")
			_resource_label.text = res_name
			_resource_label.add_theme_color_override(
				"font_color", RESOURCE_COLORS.get(resource_type, Color.WHITE))
			_resource_label.visible = true
			# Amount (0 means infinite / pump-based)
			if resource_amt > 0:
				_amount_label.text = "%s units" % _fmt(resource_amt)
				_amount_label.visible = true
			else:
				_amount_label.visible = false
		else:
			_resource_label.visible = false
			_amount_label.visible = false

		# Building
		var building := chunk.get_building_at(local.x, local.y)
		if not building.is_empty():
			var bid: String = building.get("building_id", "")
			_building_label.text = "■ " + bid.replace("_", " ").capitalize()
			_building_label.visible = true
		else:
			_building_label.visible = false

		# Tile coords
		visible = true

	## Format large numbers with commas: 12345 → "12,345"
	static func _fmt(n: int) -> String:
		var s := str(n)
		var out := ""
		var count := 0
		for i in range(s.length() - 1, -1, -1):
			if count > 0 and count % 3 == 0:
				out = "," + out
			out = s[i] + out
			count += 1
		return out

# ─────────────────────────────────────────────
# INNER CLASS: minimap canvas
# ─────────────────────────────────────────────

class _MinimapCanvas extends Control:
	## Tile pixels and radius (40×40 tiles → 160×160 px canvas)
	const TILE_PX     := 4
	const TILE_RADIUS := 20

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

	var player: Node2D = null
	var chunk_manager: ChunkManager = null

	func _draw() -> void:
		var canvas_px: int = TILE_RADIUS * 2 * TILE_PX
		draw_rect(Rect2(Vector2.ZERO, Vector2(canvas_px, canvas_px)), Color(0.02, 0.03, 0.05))

		if chunk_manager == null or player == null:
			return
#TODO the player does not snap to a tile.
		# Player's tile position
		var player_tile_x: int = floori(player.position.x / ChunkManager.TILE_SIZE)
		var player_tile_y: int = floori(player.position.y / ChunkManager.TILE_SIZE)

		for dy: int in range(-TILE_RADIUS, TILE_RADIUS):
			for dx: int in range(-TILE_RADIUS, TILE_RADIUS):
				var tile_x: int = player_tile_x + dx
				var tile_y: int = player_tile_y + dy

				var chunk_x: int = floori(float(tile_x) / Chunk.SIZE)
				var chunk_y: int = floori(float(tile_y) / Chunk.SIZE)
				var chunk_pos := Vector2i(chunk_x, chunk_y)

				if not chunk_manager._revealed_chunks.has(chunk_pos):
					continue  # Fog of war – skip

				var color := Color(0.08, 0.10, 0.15)  # Revealed but not loaded
				if chunk_manager._chunks.has(chunk_pos):
					var chunk: Chunk = chunk_manager._chunks[chunk_pos]
					if chunk.is_generated and not chunk.tile_data.is_empty():
						var local_x: int = tile_x - chunk_x * Chunk.SIZE
						var local_y: int = tile_y - chunk_y * Chunk.SIZE
						if local_x >= 0 and local_x < Chunk.SIZE and local_y >= 0 and local_y < Chunk.SIZE:
							var idx: int = local_y * Chunk.SIZE + local_x
							if idx < chunk.tile_data.size():
								var tile_type: int = chunk.tile_data[idx]
								if TILE_COLORS.has(tile_type):
									color = TILE_COLORS[tile_type]

				var sx: int = (dx + TILE_RADIUS) * TILE_PX
				var sy: int = (dy + TILE_RADIUS) * TILE_PX
				draw_rect(Rect2(Vector2(sx, sy), Vector2(TILE_PX, TILE_PX)), color)

		# Player marker (white + amber)
		var cx: float = TILE_RADIUS * TILE_PX
		var cy: float = TILE_RADIUS * TILE_PX
		draw_circle(Vector2(cx, cy), 3.0, Color(1.0, 1.0, 1.0, 0.90))
		draw_circle(Vector2(cx, cy), 2.0, Color(0.90, 0.60, 0.08))

# ─────────────────────────────────────────────
# INNER CLASS: minimap player marker
# ─────────────────────────────────────────────

class _MinimapMarker extends Control:
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 3.0, Color(1.0, 1.0, 1.0, 0.90))
		draw_circle(c, 2.0, Color(0.90, 0.60, 0.08))

# ─────────────────────────────────────────────
# INNER CLASS: craft queue display (bottom-left)
# ─────────────────────────────────────────────

class _CraftQueuePanel extends Control:
	## Shows up to 6 queued craft items.
	## The front item shows an animated progress bar.

	const MAX_VISIBLE := 6
	const ROW_H       := 30
	const C_BG        := Color(0.05, 0.07, 0.12, 0.90)
	const C_BORDER    := Color(0.20, 0.75, 0.45, 1.00)
	const C_FILL      := Color(0.20, 0.75, 0.45, 1.00)
	const C_TEXT      := Color(0.88, 0.85, 0.78, 1.00)
	const C_DIM       := Color(0.55, 0.55, 0.60, 1.00)

	var _rows: Array = []

	func _ready() -> void:
		## Hint label (shown on hover)
		var _hint := Label.new()
		_hint.text = "Right-click to cancel"
		_hint.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65, 0.7))
		_hint.add_theme_font_size_override("font_size", 9)
		_hint.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_hint.offset_left = -130; _hint.offset_right = -4
		_hint.offset_top = -14; _hint.offset_bottom = 0
		_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_hint)
		for i in MAX_VISIBLE:
			var row := _make_row(i)
			_rows.append(row)
			add_child(row)

	func _make_row(idx: int) -> Control:
		var row := Control.new()
		row.set_anchors_preset(Control.PRESET_TOP_WIDE)
		row.offset_top    = idx * (ROW_H + 2)
		row.offset_bottom = idx * (ROW_H + 2) + ROW_H
		row.mouse_filter  = Control.MOUSE_FILTER_STOP  ## Must stop to receive RMB

		var bg := ColorRect.new()
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.color = C_BG
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(bg)

		var accent := ColorRect.new()
		accent.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		accent.offset_right = 3
		accent.color = C_BORDER
		accent.name = "Accent"
		accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(accent)

		var pbar := ProgressBar.new()
		pbar.set_anchors_preset(Control.PRESET_FULL_RECT)
		pbar.offset_left = 3
		pbar.min_value = 0.0; pbar.max_value = 1.0; pbar.value = 0.0
		pbar.show_percentage = false
		pbar.name = "PBar"
		pbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill_sty := StyleBoxFlat.new()
		fill_sty.bg_color = Color(C_FILL.r, C_FILL.g, C_FILL.b, 0.25)
		pbar.add_theme_stylebox_override("fill", fill_sty)
		var bg_sty := StyleBoxFlat.new()
		bg_sty.bg_color = Color.TRANSPARENT
		pbar.add_theme_stylebox_override("background", bg_sty)
		row.add_child(pbar)

		var lbl := Label.new()
		lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		lbl.offset_left = 8; lbl.offset_right = -6
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", C_TEXT)
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.name = "Label"
		row.add_child(lbl)

		## Right-click to cancel this item (and its batch siblings)
		var idx_cap: int = idx
		row.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton \
					and ev.button_index == MOUSE_BUTTON_RIGHT \
					and ev.pressed:
				get_viewport().set_input_as_handled()
				EventBus.craft_cancel_requested.emit(idx_cap)
		)
		return row

	func update_queue(queue: Array) -> void:
		for i in MAX_VISIBLE:
			var row: Control = _rows[i]
			if i >= queue.size():
				row.visible = false
				continue
			row.visible = true
			var entry: Dictionary = queue[i]
			var prog: float  = entry.get("progress", 0.0)
			var total: float = entry.get("time_required", 1.0)
			var label: String = entry.get("label", "?")
			var count: int    = entry.get("count", 1)

			var lbl: Label = row.get_node_or_null("Label")
			if lbl:
				var _consumed: bool = entry.get("consumed", false)
				var _prefix: String
				if i == 0:
					_prefix = "⚙ " if _consumed else "⏳ "
				else:
					_prefix = "  "
				lbl.text = _prefix + "%s ×%d" % [label, count]
				lbl.add_theme_color_override("font_color", C_TEXT if i == 0 else C_DIM)

			var pbar: ProgressBar = row.get_node_or_null("PBar")
			if pbar:
				pbar.visible = (i == 0)
				pbar.value = prog / total if total > 0 else 0.0
