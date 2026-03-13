## BuildMenu.gd
## ============================================================
## BUILD MENU (In-Game)
## ============================================================
## A slide-in panel showing all available buildings organized
## by category. Player clicks a building to enter build mode.
##
## LAYOUT:
## -------
##   [Category tabs along the top]
##   [Building grid - each cell shows color swatch + name]
##   [Selected building info panel at bottom]
##
## BUILD MODE:
## -----------
## When a building is selected, a "ghost" appears under the mouse.
## The ghost turns green if placement is valid, red if not.
## Press R to rotate. ESC or B to cancel.
## Left-click to place.
## ============================================================

class_name BuildMenu
extends Control

const COLOR_BG      := Color(0.06, 0.08, 0.13, 0.95)
const COLOR_PANEL   := Color(0.09, 0.12, 0.18, 0.95)
const COLOR_ACCENT  := Color(0.90, 0.60, 0.08)
const COLOR_TEXT    := Color(0.88, 0.85, 0.78)

## Width of the slide-in panel
const PANEL_WIDTH := 380

## Category definitions: name -> BuildingCategory enum
const CATEGORY_NAMES: Dictionary = {
	"Mining":     0,  # GameData.BuildingCategory.MINING
	"Processing": 1,
	"Logistics":  2,
	"Power":      3,
	"Research":   4,
	"Storage":    5,
}

var _is_open: bool = false
var _current_category: int = 0
var _selected_building: String = ""
var _building_grid: GridContainer = null
var _info_label: Label = null
var _cost_label: Label = null
var _panel: Control = null

## Reference to completed research (updated from ResearchSystem)
var _completed_research: Array[String] = []

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	visible = false

	# Connect to keyboard shortcut
	# B key toggles the menu (handled in _input)

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("action_build"):
		toggle()
	if event.is_action_pressed("action_rotate") and _is_open and _selected_building != "":
		EventBus.show_notification.emit("Use [R] to rotate while placing", "info", 1.5)

func toggle() -> void:
	if _is_open:
		close()
	else:
		open()

func open() -> void:
	_is_open = true
	visible = true
	_refresh_building_grid()
	# Slide in from right
	_panel.offset_left = 0
	_panel.offset_right = PANEL_WIDTH

func close() -> void:
	_is_open = false
	visible = false
	_selected_building = ""

func _build_ui() -> void:
	# Panel background
	_panel = ColorRect.new()
	(_panel as ColorRect).color = COLOR_BG
	_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_panel.anchor_left = 1.0
	_panel.offset_left = -PANEL_WIDTH
	_panel.offset_right = 0
	_panel.offset_top = 0
	_panel.offset_bottom = 0
	add_child(_panel)

	# Title
	var title := Label.new()
	title.text = "BUILD MENU  [B]"
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.anchor_left = 1.0; title.anchor_right = 1.0
	title.anchor_bottom = 0.06
	title.offset_left = -PANEL_WIDTH + 10
	title.offset_right = -10
	title.offset_top = 8
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", COLOR_ACCENT)
	add_child(title)

	# Close button
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	close_btn.offset_left = -40; close_btn.offset_right = -6
	close_btn.offset_top = 6; close_btn.offset_bottom = 38
	close_btn.pressed.connect(close)
	add_child(close_btn)

	# Category tabs
	var tab_bar := HBoxContainer.new()
	tab_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	tab_bar.anchor_left = 1.0; tab_bar.anchor_right = 1.0
	tab_bar.anchor_top = 0.06; tab_bar.anchor_bottom = 0.12
	tab_bar.offset_left = -PANEL_WIDTH + 4
	tab_bar.offset_right = -4
	tab_bar.add_theme_constant_override("separation", 2)
	add_child(tab_bar)

	var cat_idx := 0
	for cat_name in CATEGORY_NAMES:
		var btn := Button.new()
		btn.text = cat_name
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 28)
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(_switch_category.bind(cat_idx))
		tab_bar.add_child(btn)
		cat_idx += 1

	# Building grid (scrollable)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.anchor_left = 1.0; scroll.anchor_right = 1.0
	scroll.anchor_top = 0.12; scroll.anchor_bottom = 0.75
	scroll.offset_left = -PANEL_WIDTH + 4
	scroll.offset_right = -4
	scroll.offset_top = 4
	scroll.offset_bottom = -4
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	_building_grid = GridContainer.new()
	_building_grid.columns = 4
	_building_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_building_grid.add_theme_constant_override("h_separation", 4)
	_building_grid.add_theme_constant_override("v_separation", 4)
	scroll.add_child(_building_grid)

	# Info panel (selected building)
	var info_bg := ColorRect.new()
	info_bg.color = COLOR_PANEL
	info_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	info_bg.anchor_left = 1.0; info_bg.anchor_right = 1.0
	info_bg.anchor_top = 0.75; info_bg.anchor_bottom = 1.0
	info_bg.offset_left = -PANEL_WIDTH + 4
	info_bg.offset_right = -4
	info_bg.offset_top = 4
	add_child(info_bg)

	_info_label = Label.new()
	_info_label.text = "Select a building to see info"
	_info_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_info_label.anchor_left = 1.0; _info_label.anchor_right = 1.0
	_info_label.anchor_top = 0.75; _info_label.anchor_bottom = 0.90
	_info_label.offset_left = -PANEL_WIDTH + 12
	_info_label.offset_right = -8; _info_label.offset_top = 10
	_info_label.add_theme_font_size_override("font_size", 13)
	_info_label.add_theme_color_override("font_color", COLOR_TEXT)
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_info_label)

	_cost_label = Label.new()
	_cost_label.text = ""
	_cost_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cost_label.anchor_left = 1.0; _cost_label.anchor_right = 1.0
	_cost_label.anchor_top = 0.90; _cost_label.anchor_bottom = 0.96
	_cost_label.offset_left = -PANEL_WIDTH + 12
	_cost_label.offset_right = -8; _cost_label.offset_top = 4
	_cost_label.add_theme_font_size_override("font_size", 12)
	_cost_label.add_theme_color_override("font_color", Color(0.70, 0.90, 0.50))
	_cost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_cost_label)

func _switch_category(cat_index: int) -> void:
	_current_category = cat_index
	_refresh_building_grid()

func _refresh_building_grid() -> void:
	for child in _building_grid.get_children():
		child.queue_free()

	var category_values := CATEGORY_NAMES.values()
	var target_category: int = category_values[_current_category]

	for building_id in GameData.BUILDINGS:
		var bdef: Dictionary = GameData.BUILDINGS[building_id]
		if bdef.get("category", -1) != target_category:
			continue

		# Check if unlocked
		var req: String = bdef.get("requires_research", "")
		var is_unlocked := req.is_empty() or req in _completed_research

		_add_building_button(building_id, bdef, is_unlocked)

func _add_building_button(building_id: String, bdef: Dictionary, is_unlocked: bool) -> void:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(72, 72)

	# Build rich tooltip
	var tt_grid_size: Vector2i = bdef.get("grid_size", Vector2i(1, 1))
	var tt_power_kw: float = (bdef.get("power_req", 0) as float) / 1000.0
	var tt_cost_parts: Array = []
	for tt_item in bdef.get("build_cost", {}):
		tt_cost_parts.append("×%d %s" % [bdef["build_cost"][tt_item], tt_item])
	var tt := "%s\n%s\nSize: %d×%d\nCost: %s" % [
		bdef.get("name", building_id),
		bdef.get("description", ""),
		tt_grid_size.x, tt_grid_size.y,
		", ".join(tt_cost_parts) if not tt_cost_parts.is_empty() else "Free",
	]
	if tt_power_kw > 0.0:
		tt += "\nPower: %.0f kW" % tt_power_kw
	var tt_req: String = bdef.get("requires_research", "")
	if not tt_req.is_empty() and not is_unlocked:
		tt += "\nRequires research: %s" % tt_req
	btn.tooltip_text = tt

	# Color swatch
	var color: Color = bdef.get("color", Color(0.4, 0.4, 0.5))
	if not is_unlocked:
		color = color.darkened(0.7)

	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color(0.20, 0.22, 0.30)
	style.border_width_left = 1; style.border_width_right = 1
	style.border_width_top = 1; style.border_width_bottom = 1
	style.corner_radius_top_left = 4; style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4; style.corner_radius_bottom_right = 4
	btn.add_theme_stylebox_override("normal", style)

	# Name label inside button
	var name_lbl := Label.new()
	var name_text: String = bdef.get("name", building_id)
	# Shorten long names
	name_lbl.text = name_text if name_text.length() <= 10 else name_text.substr(0, 9) + "…"
	name_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_lbl.anchor_top = 1.0
	name_lbl.offset_top = -20; name_lbl.offset_bottom = -2
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 9)
	name_lbl.add_theme_color_override("font_color", Color.WHITE if is_unlocked else Color(0.5, 0.5, 0.5))
	btn.add_child(name_lbl)

	# Lock icon if not unlocked
	if not is_unlocked:
		var lock := Label.new()
		lock.text = "🔒"
		lock.set_anchors_preset(Control.PRESET_CENTER)
		lock.offset_left = -12; lock.offset_right = 12
		lock.offset_top = -12; lock.offset_bottom = 12
		lock.add_theme_font_size_override("font_size", 18)
		lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.add_child(lock)

	if is_unlocked:
		btn.pressed.connect(_on_building_selected.bind(building_id))

	_building_grid.add_child(btn)

func _on_building_selected(building_id: String) -> void:
	_selected_building = building_id
	var bdef: Dictionary = GameData.get_building(building_id)

	# Update info panel
	var grid_size: Vector2i = bdef.get("grid_size", Vector2i(1, 1))
	var power_kw: float = (bdef.get("power_req", 0) as float) / 1000.0
	_info_label.text = "%s (%dx%d)\n%s\nPower: %.0f kW" % [
		bdef.get("name", building_id),
		grid_size.x, grid_size.y,
		bdef.get("description", ""),
		power_kw,
	]

	# Format build cost
	var cost_parts: Array = []
	for item_id in bdef.get("build_cost", {}):
		cost_parts.append("%dx %s" % [bdef["build_cost"][item_id], item_id])
	_cost_label.text = "Cost: " + ", ".join(cost_parts) if not cost_parts.is_empty() else "Free"

	# Signal player to enter build mode
	# In a full implementation, this would call player.start_build(building_id)
	EventBus.show_notification.emit("Selected: %s  [ESC] Cancel  [R] Rotate" % bdef.get("name"), "info", 3.0)

func set_completed_research(research: Array[String]) -> void:
	_completed_research = research
	if _is_open:
		_refresh_building_grid()
