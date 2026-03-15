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
const HOTBAR_SLOT_SIZE := 32    ## Pixel size of each slot
const HOTBAR_ROW_BTN_W := 13    ## Row selector button width (1/3 of slot)
const NOTIFICATION_DURATION := 3.0

# ─────────────────────────────────────────────
# NODE REFERENCES (from HUD.tscn scene)
# ─────────────────────────────────────────────

@onready var _power_bar: ProgressBar = $PowerBar
@onready var _power_label: Label = $PowerLabel
@onready var _time_label: Label = $TimeLabel
@onready var _status_label: Label = $StatusLabel
@onready var _hotbar_root: HBoxContainer = $HotbarRoot
@onready var _hotbar_bg: ColorRect = $HotbarBg
@onready var _hotbar_rows_vbox: VBoxContainer = $HotbarRoot/HotbarRowsVbox
@onready var _notification_container: VBoxContainer = $NotificationContainer
@onready var _minimap_viewport: SubViewport = $MinimapViewportContainer/MinimapViewport
@onready var _mining_bar_container: VBoxContainer = $MiningBarContainer
@onready var _mining_bar: ProgressBar = $MiningBarContainer/MiningBar
@onready var _craft_progress_bar: ProgressBar = $CraftQueuePanel/ProgressBar

## Flat array of slot controls (up to 3×10) — populated by _build_hotbar_section
var _hotbar_slots: Array = []
## Row selector buttons 1, 2, 3 — from scene
var _hotbar_row_buttons: Array[Button] = []
@onready var _hotbar_picker_popup: Control = $HotbarPickerPopup
var _hotbar_picker_slots: Array = []
var _hotbar_picker_slot_idx: int = -1  ## Which visible slot we're replacing

var _minimap_canvas: _MinimapCanvas = null
var _minimap_camera: Camera2D = null
var _tooltip: _TileTooltip = null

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

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_setup_scene_overrides()
	_build_hotbar_section(1)  # Default 1 row until player is set
	_connect_signals()

func _input(event: InputEvent) -> void:
	# ESC closes row picker popup
	if _hotbar_picker_popup and _hotbar_picker_popup.visible:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_close_hotbar_picker()
			get_viewport().set_input_as_handled()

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
# SCENE SETUP (overrides + dynamic parts)
# ─────────────────────────────────────────────

## Apply theme overrides and build parts that must be created in code (minimap internals, tooltip, etc.)
func _setup_scene_overrides() -> void:
	# Power bar: styles for color coding at runtime
	_power_bar.show_percentage = false
	var pb_style := StyleBoxFlat.new()
	pb_style.bg_color = COLOR_POWER_HIGH
	pb_style.set_corner_radius_all(3)
	_power_bar.add_theme_stylebox_override("fill", pb_style)
	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = Color(0.08, 0.10, 0.15)
	pb_bg.set_corner_radius_all(3)
	_power_bar.add_theme_stylebox_override("background", pb_bg)

	# Power icon + label theme
	$PowerIcon.add_theme_font_size_override("font_size", 22)
	$PowerIcon.add_theme_color_override("font_color", Color(0.90, 0.65, 0.10))
	$PowerIcon.mouse_filter = Control.MOUSE_FILTER_STOP
	_power_label.add_theme_font_size_override("font_size", 12)
	_power_label.add_theme_color_override("font_color", COLOR_TEXT)

	# Time label
	_time_label.add_theme_font_size_override("font_size", 16)
	_time_label.add_theme_color_override("font_color", COLOR_TEXT)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Status label
	_status_label.text = _build_status_text(false)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 15)
	_status_label.add_theme_color_override("font_color", Color(0.90, 0.60, 0.08))

	# Mining bar container: add bg, icon, label (scene has container + bar)
	_mining_bar_container.visible = false
	_mining_bar.show_percentage = false
	var mb_bg := ColorRect.new()
	mb_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	mb_bg.color = Color(0.07, 0.05, 0.02, 0.92)
	mb_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mining_bar_container.add_child(mb_bg)
	_mining_bar_container.move_child(mb_bg, 0)
	var mb_icon := Label.new()
	mb_icon.text = "⛏"
	mb_icon.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	mb_icon.offset_left = 5
	mb_icon.offset_right = 25
	mb_icon.add_theme_font_size_override("font_size", 13)
	mb_icon.add_theme_color_override("font_color", Color(0.90, 0.60, 0.08))
	mb_icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mb_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mining_bar_container.add_child(mb_icon)
	var mb_label := Label.new()
	mb_label.text = "Mining…"
	mb_label.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	mb_label.offset_left = -72
	mb_label.offset_right = -6
	mb_label.add_theme_font_size_override("font_size", 12)
	mb_label.add_theme_color_override("font_color", Color(0.90, 0.60, 0.08))
	mb_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mb_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mb_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mining_bar_container.add_child(mb_label)
	var mb_fill := StyleBoxFlat.new()
	mb_fill.bg_color = Color(0.90, 0.60, 0.08)
	mb_fill.set_corner_radius_all(3)
	_mining_bar.add_theme_stylebox_override("fill", mb_fill)
	var mb_track := StyleBoxFlat.new()
	mb_track.bg_color = Color(0.10, 0.08, 0.03)
	mb_track.set_corner_radius_all(3)
	_mining_bar.add_theme_stylebox_override("background", mb_track)

	# Craft queue progress bar (like MiningBar)
	_craft_progress_bar.min_value = 0
	_craft_progress_bar.max_value = 100
	_craft_progress_bar.value = 0
	_craft_progress_bar.show_percentage = false
	_craft_progress_bar.visible = false
	var cq_fill := StyleBoxFlat.new()
	cq_fill.bg_color = Color(0.20, 0.75, 0.45)
	cq_fill.set_corner_radius_all(3)
	_craft_progress_bar.add_theme_stylebox_override("fill", cq_fill)
	var cq_track := StyleBoxFlat.new()
	cq_track.bg_color = Color(0.10, 0.10, 0.15)
	cq_track.set_corner_radius_all(3)
	_craft_progress_bar.add_theme_stylebox_override("background", cq_track)

	# Minimap: add camera, canvas, marker to viewport
	_minimap_viewport.size = Vector2i(_MinimapCanvas.TILE_PX * _MinimapCanvas.TILE_RADIUS * 2, _MinimapCanvas.TILE_PX * _MinimapCanvas.TILE_RADIUS * 2)
	_minimap_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	_minimap_camera = Camera2D.new()
	_minimap_camera.enabled = true
	var mini_zoom := float(_MinimapCanvas.TILE_PX) / float(ChunkManager.TILE_SIZE)
	_minimap_camera.zoom = Vector2(mini_zoom, mini_zoom)
	_minimap_camera.position_smoothing_enabled = false
	_minimap_viewport.add_child(_minimap_camera)
	var marker_layer := CanvasLayer.new()
	_minimap_viewport.add_child(marker_layer)
	var mini_marker := _MinimapMarker.new()
	mini_marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	mini_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker_layer.add_child(mini_marker)
	_minimap_canvas = _MinimapCanvas.new()
	_minimap_canvas.custom_minimum_size = _minimap_viewport.size
	_minimap_viewport.add_child(_minimap_canvas)
	_minimap_viewport.move_child(_minimap_canvas, 0)

	# Notification container
	_notification_container.add_theme_constant_override("separation", 6)
	_notification_container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Tile tooltip (inner class builds its own UI)
	_tooltip = _TileTooltip.new()
	$TileTooltip.add_child(_tooltip)
	_tooltip.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tooltip.offset_left = 0
	_tooltip.offset_right = 0
	_tooltip.offset_top = 0
	_tooltip.offset_bottom = 0
	_tooltip.visible = false

	# Craft queue panel (inner class)
	$CraftQueuePanel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$CraftQueuePanel/QueueRows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_craft_queue_panel = _CraftQueuePanel.new()
	_craft_queue_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$CraftQueuePanel.add_child(_craft_queue_panel)
	_craft_queue_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_craft_queue_panel.visible = false

func _build_hotbar_section(visible_count: int) -> void:
	visible_count = clampi(visible_count, 1, 3)
	_hotbar_slots.clear()
	_hotbar_row_buttons.clear()

	var slot_step: int = HOTBAR_SLOT_SIZE + 3
	var rows_height: int = visible_count * slot_step - 3
	var grid_width: int = HOTBAR_COLS * slot_step - 3
	var row_btn_w: int = HOTBAR_ROW_BTN_W
	var total_width: int = grid_width + row_btn_w + 8

	# Update scene hotbar layout (user can tweak in editor)
	_hotbar_bg.offset_left = -total_width / 2 - 4
	_hotbar_bg.offset_right = total_width / 2 + 4
	_hotbar_bg.offset_top = -rows_height - 14
	_hotbar_bg.offset_bottom = -6
	_hotbar_root.offset_left = -total_width / 2
	_hotbar_root.offset_right = total_width / 2
	_hotbar_root.offset_top = -rows_height - 10
	_hotbar_root.offset_bottom = -8

	var btn_tex: Texture2D = load("res://assets/hotbar/button.png") as Texture2D
	# Row0, Row1, Row2 from scene — each has [RowBtn] then we add 10 slots
	for i in range(3):
		var row: HBoxContainer = _hotbar_rows_vbox.get_child(i) as HBoxContainer
		row.visible = (i < visible_count)
		if i >= visible_count:
			continue
		# Row button is first child (RowBtn1, RowBtn2, RowBtn3)
		var rb: Button = row.get_child(0) as Button
		rb.text = str(i + 1)
		if btn_tex:
			rb.icon = btn_tex
			rb.expand_icon = true
		rb.custom_minimum_size = Vector2(row_btn_w, HOTBAR_SLOT_SIZE)
		rb.add_theme_font_size_override("font_size", 12)
		for conn in rb.get_signal_connection_list("pressed"):
			rb.pressed.disconnect(conn.callable)
		rb.pressed.connect(_on_hotbar_row_btn_pressed.bind(i))
		_hotbar_row_buttons.append(rb)
		# Clear slots (children after index 0) and add new ones
		# Must remove_child first — queue_free() is deferred, so a plain while loop would never exit
		while row.get_child_count() > 1:
			var child := row.get_child(1)
			row.remove_child(child)
			child.queue_free()
		for c in HOTBAR_COLS:
			var slot := _create_hotbar_slot(i, c, i == 0)  # Only row 0 has number keys
			row.add_child(slot)
			_hotbar_slots.append(slot)

	# Row picker popup (built once, shown when needed)
	_build_hotbar_picker_popup()

func _build_hotbar_picker_popup() -> void:
	for c in _hotbar_picker_popup.get_children():
		c.queue_free()
	_hotbar_picker_popup.visible = false
	_hotbar_picker_popup.mouse_filter = Control.MOUSE_FILTER_STOP

	# Background (click to close)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.02, 0.03, 0.06, 0.85)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(_on_picker_bg_input)
	_hotbar_picker_popup.add_child(bg)

	# Panel with 10 rows
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.offset_left = -180
	panel.offset_right = 180
	panel.offset_top = 10
	panel.offset_bottom = 270
	var ps := StyleBoxFlat.new()
	ps.bg_color = COLOR_HOTBAR_BG
	ps.border_color = Color(0.20, 0.22, 0.30)
	ps.set_border_width_all(1)
	ps.set_corner_radius_all(6)
	ps.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", ps)
	_hotbar_picker_popup.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.gui_input.connect(_on_picker_bg_input)  # Click between rows to close
	panel.add_child(vbox)

	_hotbar_picker_slots.clear()
	for row in 10:
		var row_hbox := HBoxContainer.new()
		row_hbox.add_theme_constant_override("separation", 3)
		for col in HOTBAR_COLS:
			var slot := _create_picker_slot(row, col)
			row_hbox.add_child(slot)
			_hotbar_picker_slots.append(slot)
		vbox.add_child(row_hbox)

func _create_picker_slot(row: int, col: int) -> Control:
	var slot := Panel.new()
	slot.custom_minimum_size = Vector2(HOTBAR_SLOT_SIZE, HOTBAR_SLOT_SIZE)
	slot.set_meta("row", row)
	slot.set_meta("col", col)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.08, 0.12)
	style.border_color = Color(0.20, 0.22, 0.30)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	slot.add_theme_stylebox_override("panel", style)
	var item_icon := TextureRect.new()
	item_icon.name = "ItemSwatch"
	item_icon.set_anchors_preset(Control.PRESET_CENTER)
	item_icon.offset_left = -11; item_icon.offset_right = 11
	item_icon.offset_top = -9; item_icon.offset_bottom = 9
	item_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	item_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	item_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(item_icon)
	var count_lbl := Label.new()
	count_lbl.name = "CountLabel"
	count_lbl.text = ""
	count_lbl.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	count_lbl.anchor_left = 1.0; count_lbl.anchor_top = 1.0
	count_lbl.offset_left = -19; count_lbl.offset_right = -2
	count_lbl.offset_top = -11; count_lbl.offset_bottom = -2
	count_lbl.add_theme_font_size_override("font_size", 10)
	count_lbl.add_theme_color_override("font_color", Color.WHITE)
	count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(count_lbl)
	slot.gui_input.connect(_on_picker_slot_input.bind(row, col))
	return slot

func _on_hotbar_row_btn_pressed(slot_idx: int) -> void:
	_hotbar_picker_slot_idx = slot_idx
	_update_hotbar_picker_display()
	_hotbar_picker_popup.visible = true

func _on_picker_bg_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_hotbar_picker()

func _on_picker_slot_input(event: InputEvent, row: int, col: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		if _player_ref and _player_ref.has_method("set_hotbar_slot_mapping") and _hotbar_picker_slot_idx >= 0:
			_player_ref.set_hotbar_slot_mapping(_hotbar_picker_slot_idx, row)
			_close_hotbar_picker()

func _close_hotbar_picker() -> void:
	_hotbar_picker_popup.visible = false
	_hotbar_picker_slot_idx = -1

func _update_hotbar_picker_display() -> void:
	if not _player_ref or _hotbar_picker_slots.is_empty():
		return
	for i in range(_hotbar_picker_slots.size()):
		var row: int = i / HOTBAR_COLS
		var col: int = i % HOTBAR_COLS
		var slot: Panel = _hotbar_picker_slots[i]
		var item_id = _player_ref.get_hotbar_item(row, col)
		var item_name: String = str(item_id) if item_id != null else ""
		var count: int = _player_inventory.get(item_name, 0) if item_name != "" else 0
		var item_def: Dictionary = GameData.get_item(item_name) if item_name != "" else {}
		var icon_rect: TextureRect = slot.get_node_or_null("ItemSwatch")
		if icon_rect:
			icon_rect.texture = GameData.load_texture(
				item_def.get("icon", ""), item_def.get("icon_fallback", "")) if item_name != "" else null
		var lbl: Label = slot.get_node_or_null("CountLabel")
		if lbl:
			lbl.text = str(count) if (item_name != "" and count > 1) else ""

func _on_hotbar_config_changed() -> void:
	if _player_ref and _player_ref.has_method("get"):
		_build_hotbar_section(_player_ref.hotbar_visible_count)
		_update_hotbar_display()

func _create_hotbar_slot(vis_row: int, col: int, show_number_keys: bool = true) -> Control:
	## vis_row = 0..2 (which visible row), col = 0..9. Uses button.png texture.
	var btn_tex: Texture2D = load("res://assets/hotbar/button.png") as Texture2D
	var wrapper := Panel.new()
	wrapper.custom_minimum_size = Vector2(HOTBAR_SLOT_SIZE, HOTBAR_SLOT_SIZE)
	wrapper.set_meta("vis_row", vis_row)
	wrapper.set_meta("col", col)
	var style_empty := StyleBoxFlat.new()
	style_empty.bg_color = Color(0.06, 0.08, 0.12)
	style_empty.border_color = Color(0.20, 0.22, 0.30)
	style_empty.set_border_width_all(1)
	style_empty.set_corner_radius_all(4)
	wrapper.add_theme_stylebox_override("panel", style_empty)

	# Button texture as background (behind labels) — scale to slot size
	if btn_tex:
		var tex_rect := TextureRect.new()
		tex_rect.texture = btn_tex
		tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wrapper.add_child(tex_rect)

	# Number key label (only row 0)
	var num_label := Label.new()
	num_label.text = str((col + 1) % 10) if show_number_keys else ""
	num_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	num_label.offset_left = 2; num_label.offset_top = 1
	num_label.offset_right = 12; num_label.offset_bottom = 10
	num_label.add_theme_font_size_override("font_size", 10)
	num_label.add_theme_color_override("font_color", Color(0.45, 0.43, 0.40))
	num_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrapper.add_child(num_label)

	# Item icon (TextureRect; GameData.load_texture uses icon.svg fallback)
	var item_icon := TextureRect.new()
	item_icon.name = "ItemSwatch"
	item_icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	item_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	item_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	item_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrapper.add_child(item_icon)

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
	wrapper.add_child(count_label)

	# Click → select row/col; right-click → build mode
	wrapper.gui_input.connect(_on_hotbar_slot_input.bind(vis_row, col))

	## Accept inv_item drops from InventoryUI drag-and-drop
	var vis_row_cap: int = vis_row
	var col_cap: int = col
	wrapper.set_drag_forwarding(
		func(_pos: Vector2) -> Variant: return null,
		func(_pos: Vector2, data: Variant) -> bool: return _can_drop_on_hotbar(data),
		func(_pos: Vector2, data: Variant) -> void: _drop_on_hotbar(data, vis_row_cap, col_cap)
	)

	return wrapper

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
	EventBus.hotbar_config_changed.connect(_on_hotbar_config_changed)

func _on_craft_queue_changed(queue: Array) -> void:
	if _craft_queue_panel:
		_craft_queue_panel.update_queue(queue)
		_craft_queue_panel.visible = not queue.is_empty()
	if _craft_progress_bar:
		if queue.is_empty():
			_craft_progress_bar.visible = false
			_craft_progress_bar.value = 0
		else:
			_craft_progress_bar.visible = true
			var front: Dictionary = queue[0]
			var prog: float = float(front.get("progress", 0.0))
			var total: float = float(front.get("time_required", 1.0))
			if total <= 0.0:
				total = 1.0
			_craft_progress_bar.value = clampf(prog / total * 100.0, 0.0, 100.0)

func _on_hotbar_slot_input(event: InputEvent, vis_row: int, col: int) -> void:
	if event is InputEventMouseButton and event.pressed:
		get_viewport().set_input_as_handled()
		if not _player_ref:
			return
		var player_row: int = _player_ref.hotbar_slot_mapping[vis_row] if vis_row < _player_ref.hotbar_slot_mapping.size() else vis_row
		if event.button_index == MOUSE_BUTTON_LEFT:
			_player_ref.set_hotbar_active_slot(vis_row)
			_player_ref.selected_slot = col
			_update_hotbar_display()
			var lmb_item = _player_ref.get_hotbar_item(player_row, col)
			if lmb_item is String and lmb_item != "" and GameData.is_building(lmb_item):
				_player_ref.enter_build_mode_for(lmb_item)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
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
	var player_row: int = _player_ref.hotbar_slot_mapping[vis_row] if vis_row < _player_ref.hotbar_slot_mapping.size() else vis_row
	var item_id: String = data.get("item_id", "")
	_player_ref.assign_hotbar(player_row, col, item_id)
	_update_hotbar_display()

func _update_hotbar_display() -> void:
	if not _player_ref:
		return

	var mapping: Array = _player_ref.hotbar_slot_mapping
	var active_row: int = _player_ref.hotbar_active_row
	var active_slot: int = _player_ref.hotbar_active_slot
	var sel_col: int = _player_ref.selected_slot

	for vis_r in range(mini(mapping.size(), _hotbar_slots.size() / HOTBAR_COLS)):
		var player_row: int = mapping[vis_r] if vis_r < mapping.size() else vis_r
		for c in HOTBAR_COLS:
			var slot_idx: int = vis_r * HOTBAR_COLS + c
			if slot_idx >= _hotbar_slots.size():
				break
			var slot: Control = _hotbar_slots[slot_idx]

			var item_id = _player_ref.get_hotbar_item(player_row, c)
			var item_name: String = str(item_id) if item_id != null else ""
			var count: int = _player_inventory.get(item_name, 0) if item_name != "" else 0
			var item_def: Dictionary = GameData.get_item(item_name) if item_name != "" else {}

			# Item icon (icon.svg fallback when no item icon)
			var icon_rect: TextureRect = slot.get_node_or_null("ItemSwatch")
			if icon_rect:
				icon_rect.texture = GameData.load_texture(
					item_def.get("icon", ""), item_def.get("icon_fallback", "")) if item_name != "" else null

			# Count label
			var lbl: Label = slot.get_node_or_null("CountLabel")
			if lbl:
				lbl.text = str(count) if (item_name != "" and count > 1) else ""

			# Border highlighting (active slot = selected cell, active row = row with selection)
			var is_active_slot := (vis_r == active_slot and c == sel_col)
			var style := slot.get_theme_stylebox("panel") as StyleBoxFlat
			if style:
				if is_active_slot:
					style.border_color = Color(0.90, 0.60, 0.08)
					style.set_border_width_all(2)
					style.bg_color = Color(0.12, 0.10, 0.04)
				elif vis_r == active_slot:
					style.border_color = Color(0.60, 0.42, 0.08)
					style.set_border_width_all(1)
					style.bg_color = Color(0.09, 0.09, 0.06)
				else:
					style.border_color = Color(0.20, 0.22, 0.30)
					style.set_border_width_all(1)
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
	var vis_count: int = player.hotbar_visible_count if player.get("hotbar_visible_count") else 1
	_build_hotbar_section(vis_count)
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
	## Rows live inside CraftQueuePanel/QueueRows (VBoxContainer, alignment=END).
	## VBox pushes visible rows to the bottom, so the currently crafting item
	## (queue[0]) is always at the bottom, right above the scene ProgressBar.

	const MAX_VISIBLE := 6
	const ROW_H       := 30
	const C_BG     := Color(0.05, 0.07, 0.12, 0.90)
	const C_BORDER := Color(0.20, 0.75, 0.45, 1.00)
	const C_TEXT   := Color(0.88, 0.85, 0.78, 1.00)
	const C_DIM    := Color(0.55, 0.55, 0.60, 1.00)

	var _rows: Array = []
	var _vbox: VBoxContainer = null

	func _ready() -> void:
		_vbox = get_parent().get_node("QueueRows")
		for i in MAX_VISIBLE:
			var row := _make_row(i)
			_rows.append(row)
			_vbox.add_child(row)

	func _make_row(_idx: int) -> Control:
		var row := Control.new()
		row.custom_minimum_size = Vector2(0, ROW_H)
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.visible = false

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

		var lbl := Label.new()
		lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		lbl.offset_left = 8
		lbl.offset_right = -6
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", C_TEXT)
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.name = "Label"
		row.add_child(lbl)

		row.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton \
					and ev.button_index == MOUSE_BUTTON_RIGHT \
					and ev.pressed:
				get_viewport().set_input_as_handled()
				var qi: int = row.get_meta("queue_index", -1)
				if ev.shift_pressed:
					EventBus.craft_cancel_requested.emit(-1)
				else:
					EventBus.craft_cancel_requested.emit(qi)
		)
		return row

	func update_queue(queue: Array) -> void:
		var visible_count: int = mini(queue.size(), MAX_VISIBLE)
		for i in MAX_VISIBLE:
			var row: Control = _rows[i]
			if i >= visible_count:
				row.visible = false
				continue
			row.visible = true
			## VBox row 0 = top of group = last queue item; bottom row = queue[0]
			var qi: int = visible_count - 1 - i
			row.set_meta("queue_index", qi)
			var entry: Dictionary = queue[qi]
			var label_str: String = str(entry.get("label", "?"))
			var count: int = int(entry.get("count", 1))
			var display_count: int = maxi(1, count)

			var lbl: Label = row.get_node_or_null("Label")
			if lbl:
				var consumed: bool = entry.get("consumed", false)
				var prefix: String
				if qi == 0:
					prefix = "⚙ " if consumed else "⏳ "
				else:
					prefix = "  "
				lbl.text = prefix + "%s ×%d" % [label_str, display_count]
				lbl.add_theme_color_override("font_color", C_TEXT if qi == 0 else C_DIM)
