## InventoryUI.gd
## ============================================================
## INVENTORY SCREEN  (Factorio-style, 2-tab)
## ============================================================
##
## INVENTORY tab:
##   Left crafting panel  |  Right inventory grid + hotbar assignment
##
## BUILD tab:
##   Character is a separate window (C key or header button).
##   Category row at top  |  Building grid (left)  |  Info + CRAFT (right)
##   CRAFT button: click=×1, Shift+click=×5, Ctrl+click=MAX
##
## Hotbar assignment:
##   Drag inventory items → hotbar slots at bottom of INVENTORY tab.
##   Click a filled hotbar slot to clear it.
##   Right-click a building item in inventory → close & enter build mode.
##
## ============================================================

extends Control

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const COLUMNS    := 10   ## Inventory grid columns
const SLOT_SIZE  := 48   ## Pixel size of each inventory slot
const SLOT_GAP   := 3    ## Gap between slots
const CRAFT_W    := 622  ## Width of the left crafting panel
const BUILD_COLS := 5    ## Columns in the building browser grid
const BUILD_SLOT := 8   ## Pixel size of each building slot

## Equipment slot definitions: id → display label
const EQUIP_SLOTS: Dictionary = {
	"tool":    "Tool",
	"solar":   "Solar",
	"battery": "Battery",
	"exosuit": "Exosuit",
	"legs":    "Legs",
}

## Building category names — order matches GameData.BuildingCategory enum
const BUILD_CATEGORIES: Array = [
	"Mining", "Processing", "Logistics", "Power",
	"Research", "Storage", "Defense", "Environ",
]

## Craft panel filter tabs: "All" shows everything, "Items" shows non-buildings only,
## the rest filter by building category.
const CRAFT_TABS: Array = [
	"All", "Items",
	"Mining", "Processing", "Logistics", "Power",
	"Research", "Storage", "Defense",
]

## Colors
const C_BG         := Color(0.09, 0.09, 0.11, 0.97)
const C_PANEL      := Color(0.13, 0.13, 0.17, 1.00)
const C_PANEL2     := Color(0.10, 0.10, 0.13, 1.00)
const C_BORDER     := Color(0.28, 0.28, 0.38, 1.00)
const C_SLOT_BG    := Color(0.07, 0.07, 0.10, 1.00)
const C_SLOT_HOVER := Color(0.20, 0.20, 0.30, 1.00)
const C_SLOT_SEL   := Color(0.14, 0.35, 0.65, 1.00)
const C_TEXT       := Color(0.92, 0.92, 0.95, 1.00)
const C_DIM        := Color(0.52, 0.52, 0.57, 1.00)
const C_ACCENT     := Color(0.95, 0.75, 0.10, 1.00)
const C_GREEN      := Color(0.20, 0.85, 0.40, 1.00)
const C_RED        := Color(0.85, 0.25, 0.25, 1.00)
const C_EQUIP_BG   := Color(0.12, 0.16, 0.22, 1.00)
const C_EQUIP_FG   := Color(0.35, 0.55, 0.80, 1.00)

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

var _player: Player = null
var _crafting_system: CraftingSystem = null
var _linked_chest: Chest = null
var _is_open: bool = false

## Inventory tab
var _selected_inv_slot: int  = -1
var _selected_inv_item: String = ""
var _selected_recipe: String = ""
var _search_text: String = ""

## Build tab
var _build_category: int = 0
var _selected_build_id: String = ""

## Craft-tab filter (category filter in the crafting panel)
var _craft_tab: String = "All"
var _pending_build_mode_id: String = ""  ## Set when a building has been queued; auto-enters build mode when crafted
var _craft_tab_btns: Array = []

## Node references — rebuilt each open or on explicit refresh
var _inv_grid: GridContainer        = null
var _chest_section: Control         = null
var _chest_grid: GridContainer      = null
var _recipe_list_vbox: Control = null
var _recipe_detail_label: Label     = null
var _craft_btn_1: Button            = null
var _craft_btn_5: Button            = null
var _craft_btn_max: Button          = null
var _tab_inv_content: Control       = null
var _tab_build_content: Control     = null
var _tab_btns: Array                = []   ## Header tab Buttons (INVENTORY, BUILD)
var _stats_label: RichTextLabel     = null
var _equip_list_label: Label        = null
var _equip_slot_btns: Dictionary    = {}   ## slot_id → Button
var _build_grid: GridContainer      = null
var _build_info_label: Label        = null
var _build_craft_btn: Button        = null
var _build_category_btns: Array     = []
var _hotbar_inv_container: GridContainer = null

## Tooltip
var _tooltip_panel: PanelContainer = null
var _tooltip_label: Label          = null

var _host: Control = null
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	hide()
	EventBus.open_building_ui.connect(_on_open_building_ui)
	EventBus.player_inventory_changed.connect(_on_inventory_changed)
	set_process_unhandled_input(true)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB:
			toggle()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and _is_open:
			## Escape closes inventory before it reaches Game.gd's pause handler
			close()
			get_viewport().set_input_as_handled()
	elif _dragging and event is InputEventMouseMotion and _host != null:
		var _vp := get_viewport().get_visible_rect().size
		var _np: Vector2 = (event as InputEventMouseMotion).global_position + _drag_offset
		_np.x = clampf(_np.x, 0.0, _vp.x - 880.0)
		_np.y = clampf(_np.y, 0.0, _vp.y - 600.0)
		_host.set_position(_np)
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("action_inventory"):
		toggle()
		get_viewport().set_input_as_handled()

func set_references(player: Player, crafting: CraftingSystem) -> void:
	_player = player
	_crafting_system = crafting

func _on_header_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging = true
			_drag_offset = _host.global_position - event.global_position
		else:
			_dragging = false
		get_viewport().set_input_as_handled()

# ─────────────────────────────────────────────
# OPEN / CLOSE
# ─────────────────────────────────────────────

func toggle() -> void:
	if _is_open:
		close()
	else:
		open()

func open(linked_chest: Chest = null) -> void:
	_is_open = true
	_linked_chest = linked_chest
	_refresh()
	show()
	if _host != null:
		var _vp := get_viewport().get_visible_rect().size
		_host.set_position(Vector2((_vp.x - 880.0) / 2.0, (_vp.y - 600.0) / 2.0))

func close() -> void:
	_is_open = false
	_dragging = false
	_linked_chest = null
	_selected_inv_slot = -1
	_selected_inv_item = ""
	_selected_recipe = ""
	hide()

## Opens the inventory directly to the BUILD tab.  Called by B key in Game.gd.
func open_to_build_tab() -> void:
	open()

# ─────────────────────────────────────────────
# UI CONSTRUCTION
# ─────────────────────────────────────────────

func _build_ui() -> void:
	## Fixed-size centered host — 880×600 px window that doesn't dominate the screen
	var host := Control.new()
	host.set_size(Vector2(880, 600))
	host.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	add_child(host)
	_host = host

	## Main window fills the host
	var win := PanelContainer.new()
	win.set_anchors_preset(Control.PRESET_FULL_RECT)
	win.mouse_filter = Control.MOUSE_FILTER_STOP
	var win_style := StyleBoxFlat.new()
	win_style.bg_color = C_BG
	win_style.border_color = C_BORDER
	win_style.set_border_width_all(2)
	win_style.corner_radius_top_left = 8; win_style.corner_radius_top_right = 8
	win_style.corner_radius_bottom_left = 8; win_style.corner_radius_bottom_right = 8
	win.add_theme_stylebox_override("panel", win_style)
	host.add_child(win)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 0)
	win.add_child(root_vbox)

	## Header: tabs + close
	root_vbox.add_child(_make_header())

	var sep := HSeparator.new()
	sep.modulate = C_BORDER
	root_vbox.add_child(sep)

	## Tab content panels
	_tab_inv_content = _make_inventory_tab()
	_tab_inv_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(_tab_inv_content)

	## Floating tooltip (always on top)
	_tooltip_panel = PanelContainer.new()
	_tooltip_panel.visible = false
	_tooltip_panel.z_index = 20
	_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tt_style := StyleBoxFlat.new()
	tt_style.bg_color = Color(0.08, 0.08, 0.12, 0.96)
	tt_style.border_color = C_ACCENT
	tt_style.set_border_width_all(1)
	tt_style.set_content_margin_all(8)
	_tooltip_panel.add_theme_stylebox_override("panel", tt_style)
	_tooltip_label = Label.new()
	_tooltip_label.add_theme_color_override("font_color", C_TEXT)
	_tooltip_label.add_theme_font_size_override("font_size", 12)
	_tooltip_panel.add_child(_tooltip_label)
	add_child(_tooltip_panel)

## ── Header ──────────────────────────────────────────────────
func _make_header() -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	margin.add_child(hbox)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_PASS
	hbox.add_child(spacer)

	## Character window shortcut button
	var char_btn := Button.new()
	char_btn.text = "👤 CHARACTER"
	char_btn.flat = false
	char_btn.add_theme_font_size_override("font_size", 12)
	_apply_tab_btn_style(char_btn, false)
	char_btn.pressed.connect(func(): EventBus.open_character_ui.emit())
	hbox.add_child(char_btn)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.flat = true
	close_btn.add_theme_color_override("font_color", C_DIM)
	close_btn.add_theme_font_size_override("font_size", 18)
	close_btn.pressed.connect(close)
	hbox.add_child(close_btn)

	margin.mouse_filter = Control.MOUSE_FILTER_STOP
	margin.gui_input.connect(_on_header_gui_input)
	return margin

func _make_tab_button(label: String, active: bool) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.toggle_mode = false
	btn.flat = false
	btn.add_theme_font_size_override("font_size", 13)
	_apply_tab_btn_style(btn, active)
	return btn

func _apply_tab_btn_style(btn: Button, active: bool) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = C_ACCENT.darkened(0.5) if active else C_PANEL
	style.border_color = C_ACCENT if active else C_BORDER
	style.set_border_width_all(1)
	style.set_content_margin_all(6)
	style.corner_radius_top_left = 4; style.corner_radius_top_right = 4
	btn.add_theme_stylebox_override("normal",  style)
	btn.add_theme_stylebox_override("hover",   style)
	btn.add_theme_stylebox_override("pressed", style)
	btn.add_theme_color_override("font_color", C_ACCENT if active else C_DIM)

func _switch_tab(idx: int) -> void:
	_tab_inv_content.visible   = (idx == 0)
	_tab_build_content.visible = (idx == 1)
	for i: int in _tab_btns.size():
		_apply_tab_btn_style(_tab_btns[i] as Button, i == idx)
	if idx == 1:
		_refresh_build_grid()

## ── INVENTORY TAB ───────────────────────────────────────────
func _make_inventory_tab() -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 0)
	hbox.add_child(_make_crafting_panel())
	var vsep := VSeparator.new()
	vsep.modulate = C_BORDER
	hbox.add_child(vsep)
	hbox.add_child(_make_grid_panel())
	return hbox

func _make_crafting_panel() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(CRAFT_W, 0)
	var ps := StyleBoxFlat.new()
	ps.bg_color = C_PANEL
	ps.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", ps)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	vbox.add_child(_make_section_label("CRAFTING"))

	## Craft-tab category filter
	_craft_tab_btns.clear()
	var tab_scroll := ScrollContainer.new()
	tab_scroll.custom_minimum_size = Vector2(0, 26)
	tab_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(tab_scroll)
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 2)
	tab_scroll.add_child(tab_row)
	for tab_name: String in CRAFT_TABS:
		var tbtn := Button.new()
		tbtn.text = tab_name
		tbtn.flat = false
		tbtn.add_theme_font_size_override("font_size", 9)
		tbtn.custom_minimum_size = Vector2(0, 22)
		_apply_tab_btn_style(tbtn, tab_name == _craft_tab)
		var tab_cap: String = tab_name
		tbtn.pressed.connect(func(): _on_craft_tab_selected(tab_cap))
		_craft_tab_btns.append(tbtn)
		tab_row.add_child(tbtn)

	var search := LineEdit.new()
	search.placeholder_text = "🔍 Search recipes..."
	search.add_theme_font_size_override("font_size", 12)
	search.text_changed.connect(_on_search_changed)
	vbox.add_child(search)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 80)
	vbox.add_child(scroll)

	_recipe_list_vbox = VBoxContainer.new()
	_recipe_list_vbox.add_theme_constant_override("separation", 4)
	_recipe_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_recipe_list_vbox)

	var sep := HSeparator.new()
	sep.modulate = C_BORDER
	vbox.add_child(sep)

	_recipe_detail_label = Label.new()
	_recipe_detail_label.text = "Select a recipe"
	_recipe_detail_label.add_theme_color_override("font_color", C_DIM)
	_recipe_detail_label.add_theme_font_size_override("font_size", 11)
	_recipe_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_recipe_detail_label.custom_minimum_size = Vector2(0, 90)
	vbox.add_child(_recipe_detail_label)

	var btn_hbox := HBoxContainer.new()
	btn_hbox.add_theme_constant_override("separation", 4)
	vbox.add_child(btn_hbox)

	_craft_btn_1   = _make_craft_btn("CRAFT ×1")
	_craft_btn_5   = _make_craft_btn("×5")
	_craft_btn_max = _make_craft_btn("MAX")
	_craft_btn_1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_craft_btn_5.custom_minimum_size   = Vector2(42, 0)
	_craft_btn_max.custom_minimum_size = Vector2(44, 0)
	_craft_btn_1.pressed.connect(func(): _do_craft(1))
	_craft_btn_5.pressed.connect(func(): _do_craft(5))
	_craft_btn_max.pressed.connect(_do_craft_max)
	_craft_btn_1.disabled   = true
	_craft_btn_5.disabled   = true
	_craft_btn_max.disabled = true
	btn_hbox.add_child(_craft_btn_1)
	btn_hbox.add_child(_craft_btn_5)
	btn_hbox.add_child(_craft_btn_max)

	return panel

func _make_craft_btn(label: String) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.add_theme_font_size_override("font_size", 12)
	_style_btn(btn, C_GREEN)
	return btn

func _make_grid_panel() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical   = Control.SIZE_EXPAND_FILL

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   10)
	margin.add_theme_constant_override("margin_right",  10)
	margin.add_theme_constant_override("margin_top",    8)
	margin.add_theme_constant_override("margin_bottom", 8)
	scroll.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	## Player inventory
	vbox.add_child(_make_section_label("PLAYER INVENTORY"))
	_inv_grid = GridContainer.new()
	_inv_grid.columns = COLUMNS
	_inv_grid.add_theme_constant_override("h_separation", SLOT_GAP)
	_inv_grid.add_theme_constant_override("v_separation", SLOT_GAP)
	vbox.add_child(_inv_grid)

	## Chest (shown when a chest is linked)
	_chest_section = VBoxContainer.new()
	_chest_section.add_theme_constant_override("separation", 6)
	_chest_section.visible = false
	vbox.add_child(_chest_section)
	var chest_sep := HSeparator.new()
	chest_sep.modulate = C_BORDER
	_chest_section.add_child(chest_sep)
	_chest_section.add_child(_make_section_label("CHEST"))
	_chest_grid = GridContainer.new()
	_chest_grid.columns = COLUMNS
	_chest_grid.add_theme_constant_override("h_separation", SLOT_GAP)
	_chest_grid.add_theme_constant_override("v_separation", SLOT_GAP)
	_chest_section.add_child(_chest_grid)

	## Hotbar assignment section
	vbox.add_child(_make_hotbar_section())

	return scroll

## ── Hotbar assignment section ────────────────────────────────
func _make_hotbar_section() -> Control:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)

	var sep := HSeparator.new()
	sep.modulate = C_BORDER
	vbox.add_child(sep)

	var hdr_hbox := HBoxContainer.new()
	hdr_hbox.add_theme_constant_override("separation", 6)
	hdr_hbox.add_child(_make_section_label("HOTBAR ASSIGNMENT"))
	var hint := Label.new()
	hint.text = "Drag items here  ·  Click filled slot to clear  ·  Right-click building to enter build mode"
	hint.add_theme_color_override("font_color", C_DIM)
	hint.add_theme_font_size_override("font_size", 10)
	hdr_hbox.add_child(hint)
	vbox.add_child(hdr_hbox)

	## 10 rows × 10 cols = 100 hotbar slots
	_hotbar_inv_container = GridContainer.new()
	_hotbar_inv_container.columns = COLUMNS
	_hotbar_inv_container.add_theme_constant_override("h_separation", SLOT_GAP)
	_hotbar_inv_container.add_theme_constant_override("v_separation", SLOT_GAP)
	vbox.add_child(_hotbar_inv_container)

	return vbox

func _make_hotbar_inv_slot(row: int, col: int) -> Control:
	var panel := Panel.new()
	panel.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP

	## Highlight the active hotbar row
	var active_row: int = _player.hotbar_active_row if _player else 0
	panel.add_theme_stylebox_override("panel",
		_slot_style(
			C_EQUIP_BG if row == active_row else C_SLOT_BG,
			C_ACCENT   if row == active_row else C_BORDER,
			2          if row == active_row else 1,
			false
		)
	)

	var item_id = _player.get_hotbar_item(row, col) if _player else null

	if item_id is String and item_id != "":
		var def: Dictionary = GameData.get_item(item_id)
		var item_color: Color = def.get("color", Color(0.5, 0.5, 0.5))

		var swatch := ColorRect.new()
		swatch.color = item_color
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.set_anchors_preset(Control.PRESET_FULL_RECT)
		swatch.offset_left = 5; swatch.offset_right = -5
		swatch.offset_top = 4; swatch.offset_bottom = -16
		panel.add_child(swatch)

		var name_lbl := Label.new()
		name_lbl.text = _short_name(def.get("name", item_id))
		name_lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
		name_lbl.add_theme_font_size_override("font_size", 8)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_BOTTOM
		name_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		name_lbl.offset_top = -14; name_lbl.offset_bottom = -2
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(name_lbl)
	else:
		## Empty slot: show col key (1-9, 0)
		var col_lbl := Label.new()
		col_lbl.text = str((col + 1) % 10)
		col_lbl.add_theme_color_override("font_color", Color(0.3, 0.3, 0.35, 0.35))
		col_lbl.add_theme_font_size_override("font_size", 9)
		col_lbl.set_anchors_preset(Control.PRESET_TOP_LEFT)
		col_lbl.offset_left = 3; col_lbl.offset_top = 2
		col_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(col_lbl)
		## Row number (top right)
		var row_lbl := Label.new()
		row_lbl.text = "R%d" % row
		row_lbl.add_theme_color_override("font_color", Color(0.25, 0.25, 0.30, 0.3))
		row_lbl.add_theme_font_size_override("font_size", 8)
		row_lbl.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		row_lbl.offset_left = -22; row_lbl.offset_top = 2
		row_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(row_lbl)

	## Drag forwarding: hotbar slots accept drops from inventory
	var row_cap: int = row
	var col_cap: int = col
	panel.set_drag_forwarding(
		func(_pos: Vector2) -> Variant: return null,
		func(_pos: Vector2, data: Variant) -> bool: return _can_drop_on_hotbar(data),
		func(_pos: Vector2, data: Variant): _drop_on_hotbar(data, row_cap, col_cap)
	)

	## Click to clear a filled slot
	if item_id is String and item_id != "":
		panel.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton \
					and ev.button_index == MOUSE_BUTTON_LEFT \
					and ev.pressed:
				if _player:
					_player.clear_hotbar(row_cap, col_cap)
				_refresh_hotbar_in_inv()
		)

	return panel

## ── CHARACTER TAB ───────────────────────────────────────────
func _make_character_tab() -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 0)
	hbox.add_child(_make_equipment_panel())
	var vsep := VSeparator.new()
	vsep.modulate = C_BORDER
	hbox.add_child(vsep)
	hbox.add_child(_make_stats_panel())
	return hbox

func _make_equipment_panel() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(280, 0)
	var ps := StyleBoxFlat.new()
	ps.bg_color = C_PANEL
	ps.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", ps)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	vbox.add_child(_make_section_label("EQUIPMENT"))

	var bot_rect := ColorRect.new()
	bot_rect.color = Color(0.15, 0.20, 0.30, 0.80)
	bot_rect.custom_minimum_size = Vector2(60, 80)
	bot_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var bot_lbl := Label.new()
	bot_lbl.text = "🤖"
	bot_lbl.add_theme_font_size_override("font_size", 36)
	bot_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bot_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	bot_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	bot_rect.add_child(bot_lbl)
	vbox.add_child(bot_rect)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	vbox.add_child(grid)

	for slot_id: String in EQUIP_SLOTS:
		var btn := _make_equip_slot_btn(slot_id, EQUIP_SLOTS[slot_id])
		_equip_slot_btns[slot_id] = btn
		grid.add_child(btn)

	var hint := Label.new()
	hint.text = "Select an item in inventory,\nthen click a slot to equip it.\nClick an equipped slot to unequip."
	hint.add_theme_color_override("font_color", C_DIM)
	hint.add_theme_font_size_override("font_size", 11)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	return panel

func _make_equip_slot_btn(slot_id: String, label: String) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(116, 44)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.clip_text = true
	btn.add_theme_font_size_override("font_size", 12)

	var sn := StyleBoxFlat.new()
	sn.bg_color = C_EQUIP_BG
	sn.border_color = C_EQUIP_FG.darkened(0.4)
	sn.set_border_width_all(1)
	sn.set_content_margin_all(6)
	sn.corner_radius_top_left = 4; sn.corner_radius_top_right = 4
	sn.corner_radius_bottom_left = 4; sn.corner_radius_bottom_right = 4

	var sh := StyleBoxFlat.new()
	sh.bg_color = C_EQUIP_BG.lightened(0.1)
	sh.border_color = C_EQUIP_FG
	sh.set_border_width_all(2)
	sh.set_content_margin_all(6)
	sh.corner_radius_top_left = 4; sh.corner_radius_top_right = 4
	sh.corner_radius_bottom_left = 4; sh.corner_radius_bottom_right = 4

	btn.add_theme_stylebox_override("normal",  sn)
	btn.add_theme_stylebox_override("hover",   sh)
	btn.add_theme_stylebox_override("pressed", sh)
	btn.text = "[%s]\n(empty)" % label
	btn.add_theme_color_override("font_color", C_DIM)
	btn.pressed.connect(_on_equip_slot_pressed.bind(slot_id))
	return btn

func _make_stats_panel() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ps := StyleBoxFlat.new()
	ps.bg_color = C_PANEL2
	ps.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", ps)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	vbox.add_child(_make_section_label("PLAYER STATS"))

	_stats_label = RichTextLabel.new()
	_stats_label.bbcode_enabled = true
	_stats_label.fit_content = true
	_stats_label.scroll_active = false
	_stats_label.add_theme_color_override("default_color", C_TEXT)
	_stats_label.add_theme_font_size_override("normal_font_size", 13)
	vbox.add_child(_stats_label)

	var sep := HSeparator.new()
	sep.modulate = C_BORDER
	vbox.add_child(sep)

	vbox.add_child(_make_section_label("EQUIPPED"))

	_equip_list_label = Label.new()
	_equip_list_label.text = "(nothing equipped)"
	_equip_list_label.add_theme_color_override("font_color", C_DIM)
	_equip_list_label.add_theme_font_size_override("font_size", 13)
	_equip_list_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_equip_list_label)

	return panel

## ── BUILD TAB ───────────────────────────────────────────────
func _make_build_tab() -> Control:
	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 0)
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical   = Control.SIZE_EXPAND_FILL

	## Category button row at top
	var cat_container := PanelContainer.new()
	var cat_style := StyleBoxFlat.new()
	cat_style.bg_color = C_PANEL
	cat_style.set_content_margin_all(6)
	cat_container.add_theme_stylebox_override("panel", cat_style)
	root_vbox.add_child(cat_container)

	var cat_hbox := HBoxContainer.new()
	cat_hbox.add_theme_constant_override("separation", 4)
	cat_container.add_child(cat_hbox)

	_build_category_btns.clear()
	for i: int in BUILD_CATEGORIES.size():
		var cat_btn := Button.new()
		cat_btn.text = BUILD_CATEGORIES[i]
		cat_btn.add_theme_font_size_override("font_size", 11)
		_style_btn(cat_btn, C_ACCENT if i == 0 else C_BORDER)
		cat_btn.add_theme_color_override("font_color", C_ACCENT if i == 0 else C_DIM)
		var i_cap: int = i
		cat_btn.pressed.connect(func(): _on_build_category_selected(i_cap))
		_build_category_btns.append(cat_btn)
		cat_hbox.add_child(cat_btn)

	var sep := HSeparator.new()
	sep.modulate = C_BORDER
	root_vbox.add_child(sep)

	## Main body: building grid (left) + info panel (right)
	var body_hbox := HBoxContainer.new()
	body_hbox.add_theme_constant_override("separation", 0)
	body_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(body_hbox)

	## Left: scrollable building grid
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(BUILD_COLS * (BUILD_SLOT + SLOT_GAP) + 20, 0)
	var lps := StyleBoxFlat.new()
	lps.bg_color = C_PANEL
	lps.set_content_margin_all(8)
	left_panel.add_theme_stylebox_override("panel", lps)
	body_hbox.add_child(left_panel)

	var grid_scroll := ScrollContainer.new()
	grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_scroll.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	left_panel.add_child(grid_scroll)

	_build_grid = GridContainer.new()
	_build_grid.columns = BUILD_COLS
	_build_grid.add_theme_constant_override("h_separation", SLOT_GAP)
	_build_grid.add_theme_constant_override("v_separation", SLOT_GAP)
	grid_scroll.add_child(_build_grid)

	## Separator
	var vsep := VSeparator.new()
	vsep.modulate = C_BORDER
	body_hbox.add_child(vsep)

	## Right: info + craft
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rps := StyleBoxFlat.new()
	rps.bg_color = C_PANEL2
	rps.set_content_margin_all(14)
	right_panel.add_theme_stylebox_override("panel", rps)
	body_hbox.add_child(right_panel)

	var info_vbox := VBoxContainer.new()
	info_vbox.add_theme_constant_override("separation", 8)
	right_panel.add_child(info_vbox)

	info_vbox.add_child(_make_section_label("BUILDING DETAILS"))

	_build_info_label = Label.new()
	_build_info_label.text = "Select a building to see details."
	_build_info_label.add_theme_color_override("font_color", C_DIM)
	_build_info_label.add_theme_font_size_override("font_size", 12)
	_build_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_info_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info_vbox.add_child(_build_info_label)

	_build_craft_btn = Button.new()
	_build_craft_btn.text = "CRAFT   (×1  |  Shift=×5  |  Ctrl=MAX)"
	_build_craft_btn.add_theme_font_size_override("font_size", 12)
	_build_craft_btn.disabled = true
	_style_btn(_build_craft_btn, C_GREEN)
	_build_craft_btn.pressed.connect(_do_build_craft)
	info_vbox.add_child(_build_craft_btn)

	return root_vbox

func _make_build_slot(bid: String, bdef: Dictionary, is_locked: bool) -> Control:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(BUILD_SLOT, BUILD_SLOT)
	btn.flat = true

	var is_sel: bool = (bid == _selected_build_id)
	btn.add_theme_stylebox_override("normal",
		_slot_style(C_SLOT_SEL if is_sel else C_SLOT_BG, C_ACCENT, 2 if is_sel else 1, false))
	btn.add_theme_stylebox_override("hover",
		_slot_style(C_SLOT_HOVER, C_ACCENT, 1, false))
	btn.add_theme_stylebox_override("pressed",
		_slot_style(C_SLOT_SEL, C_ACCENT, 2, false))

	## Color swatch
	var col: Color = bdef.get("color", Color(0.5, 0.5, 0.5))
	if is_locked:
		col = col.darkened(0.6)
	var swatch := ColorRect.new()
	swatch.color = col
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.set_anchors_preset(Control.PRESET_FULL_RECT)
	swatch.offset_left = 3; swatch.offset_right = -3
	swatch.offset_top = 3; swatch.offset_bottom = -16
	btn.add_child(swatch)

	## Name label (bottom strip)
	var name_lbl := Label.new()
	name_lbl.text = _short_name(bdef.get("name", bid))
	name_lbl.add_theme_color_override("font_color", C_DIM if is_locked else Color(0.85, 0.85, 0.85))
	name_lbl.add_theme_font_size_override("font_size", 8)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_BOTTOM
	name_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_lbl.offset_top = -14; name_lbl.offset_bottom = -2
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(name_lbl)

	## Lock icon
	if is_locked:
		var lock := Label.new()
		lock.text = "🔒"
		lock.add_theme_font_size_override("font_size", 14)
		lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lock.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
		lock.set_anchors_preset(Control.PRESET_CENTER)
		lock.offset_left = -12; lock.offset_right  = 12
		lock.offset_top  = -12; lock.offset_bottom = 12
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(lock)

	btn.pressed.connect(_on_build_slot_clicked.bind(bid, is_locked))
	btn.mouse_entered.connect(_show_item_tooltip.bind(bid, 0, btn))
	btn.mouse_exited.connect(_hide_tooltip)
	return btn

## ── HELPERS ─────────────────────────────────────────────────
func _make_section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", C_ACCENT)
	lbl.add_theme_font_size_override("font_size", 12)
	return lbl

func _style_btn(btn: Button, accent: Color) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = accent.darkened(0.55)
	s.border_color = accent
	s.set_border_width_all(1)
	s.set_content_margin_all(6)
	s.corner_radius_top_left = 3; s.corner_radius_top_right = 3
	s.corner_radius_bottom_left = 3; s.corner_radius_bottom_right = 3
	var sh := StyleBoxFlat.new()
	sh.bg_color = accent.darkened(0.35)
	sh.border_color = accent
	sh.set_border_width_all(1)
	sh.set_content_margin_all(6)
	sh.corner_radius_top_left = 3; sh.corner_radius_top_right = 3
	sh.corner_radius_bottom_left = 3; sh.corner_radius_bottom_right = 3
	var sd := StyleBoxFlat.new()
	sd.bg_color = Color(0.15, 0.15, 0.18)
	sd.border_color = Color(0.3, 0.3, 0.35)
	sd.set_border_width_all(1)
	sd.set_content_margin_all(6)
	sd.corner_radius_top_left = 3; sd.corner_radius_top_right = 3
	sd.corner_radius_bottom_left = 3; sd.corner_radius_bottom_right = 3
	btn.add_theme_stylebox_override("normal",   s)
	btn.add_theme_stylebox_override("hover",    sh)
	btn.add_theme_stylebox_override("pressed",  sh)
	btn.add_theme_stylebox_override("disabled", sd)
	btn.add_theme_color_override("font_color",          accent.lightened(0.3))
	btn.add_theme_color_override("font_disabled_color", C_DIM)

# ─────────────────────────────────────────────
# REFRESH
# ─────────────────────────────────────────────

func _refresh() -> void:
	if not _is_open:
		return
	_refresh_inventory_grid()
	_refresh_recipe_list()
	_refresh_chest()
	_refresh_hotbar_in_inv()

func _on_inventory_changed(_inv: Dictionary) -> void:
	if _is_open:
		_refresh_inventory_grid()
		_refresh_recipe_list()

## ── Inventory grid ──────────────────────────────────────────
func _refresh_inventory_grid() -> void:
	if _inv_grid == null or _player == null:
		return
	for child in _inv_grid.get_children():
		child.queue_free()

	## Expand inventory into individual stack slots (one slot per stack, not per item type)
	var items: Array = []
	for item_id: String in _player.inventory:
		var count: int = _player.inventory[item_id]
		var idef: Dictionary = GameData.get_item(item_id)
		var ss: int = idef.get("stack_size", 50)
		var remaining: int = count
		while remaining > 0:
			var stack_count: int = mini(ss, remaining)
			items.append({"item": item_id, "count": stack_count})
			remaining -= stack_count

	var num_slots: int = _player.max_inventory_slots
	for i: int in range(num_slots):
		var data: Dictionary = items[i] if i < items.size() else {}
		_inv_grid.add_child(_make_inv_slot(i, data))

func _make_inv_slot(idx: int, data: Dictionary) -> Control:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
	btn.flat = true

	var s_normal := _slot_style(C_SLOT_BG, C_BORDER, 1, false)
	var s_hover  := _slot_style(C_SLOT_HOVER, C_ACCENT, 1, false)
	var s_sel    := _slot_style(C_SLOT_SEL,   C_ACCENT, 2, false)
	btn.add_theme_stylebox_override("normal",  s_sel if idx == _selected_inv_slot else s_normal)
	btn.add_theme_stylebox_override("hover",   s_hover)
	btn.add_theme_stylebox_override("pressed", s_sel)
	btn.add_theme_stylebox_override("focus",   s_sel)

	if not data.is_empty():
		var item_id: String = data.get("item", "")
		var count: int = data.get("count", 0)
		var def: Dictionary = GameData.get_item(item_id)
		var item_color: Color = def.get("color", Color(0.5, 0.5, 0.5))

		## Show icon if available; fall back to color swatch only when no icon
		var _slot_tex: Texture2D = GameData.load_texture(
			def.get("icon", ""), def.get("icon_fallback", ""))
		if _slot_tex != null:
			var tex_rect := TextureRect.new()
			tex_rect.texture = _slot_tex
			tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
			tex_rect.offset_bottom = -14
			btn.add_child(tex_rect)
		else:
			var swatch := ColorRect.new()
			swatch.color = item_color
			swatch.custom_minimum_size = Vector2(SLOT_SIZE - 14, SLOT_SIZE - 16)
			swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sm := MarginContainer.new()
			sm.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sm.add_theme_constant_override("margin_left",   5)
			sm.add_theme_constant_override("margin_right",  5)
			sm.add_theme_constant_override("margin_top",    4)
			sm.add_theme_constant_override("margin_bottom", 14)
			sm.add_child(swatch)
			btn.add_child(sm)

		## Item name (tiny, bottom)
		var name_lbl := Label.new()
		name_lbl.text = _short_name(def.get("name", item_id))
		name_lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
		name_lbl.add_theme_font_size_override("font_size", 8)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_BOTTOM
		name_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		name_lbl.offset_top = -14; name_lbl.offset_bottom = -2
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(name_lbl)

		## Count (bottom-right)
		if count > 1:
			var cnt_lbl := Label.new()
			cnt_lbl.text = _fmt_count(count)
			cnt_lbl.add_theme_color_override("font_color", Color.WHITE)
			cnt_lbl.add_theme_font_size_override("font_size", 10)
			cnt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			cnt_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_BOTTOM
			cnt_lbl.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
			cnt_lbl.anchor_left = 1.0; cnt_lbl.anchor_top = 1.0
			cnt_lbl.offset_left = -32; cnt_lbl.offset_right  = -2
			cnt_lbl.offset_top  = -14; cnt_lbl.offset_bottom = -2
			cnt_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			btn.add_child(cnt_lbl)

		## LMB: select slot
		btn.pressed.connect(_on_inv_slot_clicked.bind(idx, item_id, count))
		btn.mouse_entered.connect(_show_item_tooltip.bind(item_id, count, btn))
		btn.mouse_exited.connect(_hide_tooltip)

		## Drag support: drag item_id to hotbar slots
		var item_id_cap: String = item_id
		btn.set_drag_forwarding(
			func(_pos: Vector2) -> Variant: return _get_drag_data_inv(item_id_cap),
			func(_pos: Vector2, _data: Variant) -> bool: return false,
			func(_pos: Vector2, _data: Variant) -> void: pass
		)

		## RMB on a building: close inventory and enter build mode
		if GameData.is_building(item_id):
			var bid_cap: String = item_id
			btn.gui_input.connect(func(ev: InputEvent) -> void:
				if ev is InputEventMouseButton \
						and ev.button_index == MOUSE_BUTTON_RIGHT \
						and ev.pressed:
					get_viewport().set_input_as_handled()
					close()
					if _player:
						_player.enter_build_mode_for(bid_cap)
			)

	else:
		## Empty slot — faint index
		var idx_lbl := Label.new()
		idx_lbl.text = str(idx + 1)
		idx_lbl.add_theme_color_override("font_color", Color(0.3, 0.3, 0.35, 0.35))
		idx_lbl.add_theme_font_size_override("font_size", 9)
		idx_lbl.set_anchors_preset(Control.PRESET_TOP_LEFT)
		idx_lbl.offset_left = 3; idx_lbl.offset_top = 2
		idx_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(idx_lbl)

	return btn

func _slot_style(bg: Color, border: Color, bw: int, _round: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.corner_radius_top_left = 2; s.corner_radius_top_right = 2
	s.corner_radius_bottom_left = 2; s.corner_radius_bottom_right = 2
	return s

## ── Chest grid ──────────────────────────────────────────────
func _refresh_chest() -> void:
	if _chest_section == null:
		return
	if _linked_chest == null:
		_chest_section.visible = false
		return
	_chest_section.visible = true
	for child in _chest_grid.get_children():
		child.queue_free()
	var storage: Dictionary = _linked_chest.state.get("storage", {})
	var items: Array = []
	for item_id: String in storage:
		items.append({"item": item_id, "count": storage[item_id]})
	var chest_size: int = Chest.DEFAULT_SLOTS
	for i: int in range(chest_size):
		var data: Dictionary = items[i] if i < items.size() else {}
		_chest_grid.add_child(_make_inv_slot(-1 - i, data))

## ── Hotbar section ──────────────────────────────────────────
func _refresh_hotbar_in_inv() -> void:
	if _hotbar_inv_container == null or _player == null:
		return
	for child in _hotbar_inv_container.get_children():
		child.queue_free()
	for row: int in 10:
		for col: int in 10:
			_hotbar_inv_container.add_child(_make_hotbar_inv_slot(row, col))

## ── Recipe list ─────────────────────────────────────────────
func _refresh_recipe_list() -> void:
	if _recipe_list_vbox == null:
		return
	for child in _recipe_list_vbox.get_children():
		child.queue_free()

	var completed: Array[String] = []
	if _crafting_system:
		completed = _crafting_system.get_completed_research()

	var search_lower: String = _search_text.to_lower()

	## Collect eligible items grouped by row
	## rows_data: row_int → Array[{recipe_id, col, def, recipe, can_craft}]
	var rows_data: Dictionary = {}

	for recipe_id: String in GameData.RECIPES:
		var recipe: Dictionary = GameData.RECIPES[recipe_id]
		if recipe.get("building", "") != "player_craft":
			continue

		var is_bld: bool = GameData.is_building(recipe_id)
		var def: Dictionary = GameData.get_building(recipe_id) if is_bld else GameData.get_item(recipe_id)
		if def.is_empty():
			continue

		## craft_tab filter using the "craft_tab" field from the JSON definition
		var item_craft_tab: String = def.get("craft_tab", "")
		if _craft_tab == "Items":
			if item_craft_tab != "Items": continue
		elif _craft_tab != "All":
			if item_craft_tab != _craft_tab: continue

		## Research gate
		var req: String = def.get("requires_research", recipe.get("requires_research", ""))
		if req != "" and req not in completed:
			continue

		## Search filter
		var recipe_name: String = def.get("name", recipe_id)
		if search_lower != "" and not recipe_name.to_lower().contains(search_lower):
			continue

		var row: int = def.get("row", 999)
		var col: int = def.get("col", 999)

		var can_craft: bool = _can_craft_now(recipe)
		var outputs: Dictionary = recipe.get("outputs", {})
		var first_out: String = outputs.keys()[0] if not outputs.is_empty() else recipe_id
		var first_count: int = (outputs.get(first_out, 1) as int)
		var out_def: Dictionary = GameData.get_item(first_out)
		if out_def.is_empty():
			out_def = GameData.get_building(first_out)

		if not rows_data.has(row):
			rows_data[row] = []
		rows_data[row].append({
			"recipe_id": recipe_id,
			"col": col,
			"def": def,
			"recipe": recipe,
			"can_craft": can_craft,
			"first_out": first_out,
			"first_count": first_count,
			"out_def": out_def,
		})

	## Sort rows, then within each row sort by col, render packed left (no gaps)
	var row_keys: Array = rows_data.keys()
	row_keys.sort()

	for row_key in row_keys:
		var items: Array = rows_data[row_key]
		items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["col"] < b["col"])

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 3)
		_recipe_list_vbox.add_child(hbox)

		for entry: Dictionary in items:
			var recipe_id: String = entry["recipe_id"]
			var out_def: Dictionary  = entry["out_def"]
			var can_craft: bool      = entry["can_craft"]
			var first_count: int     = entry["first_count"]

			var _is_sel: bool = (recipe_id == _selected_recipe)
			var _border_col: Color = C_ACCENT if _is_sel else (C_GREEN if can_craft else C_BORDER)
			var _bw: int = 2 if _is_sel else 1

			var btn := Button.new()
			btn.flat = true
			btn.custom_minimum_size = Vector2(52, 52)
			btn.clip_contents = true
			btn.add_theme_stylebox_override("normal",  _slot_style(C_SLOT_SEL if _is_sel else C_SLOT_BG, _border_col, _bw, false))
			btn.add_theme_stylebox_override("hover",   _slot_style(C_SLOT_HOVER, C_ACCENT, 2, false))
			btn.add_theme_stylebox_override("pressed", _slot_style(C_SLOT_SEL, C_ACCENT, 2, false))
			btn.add_theme_stylebox_override("focus",   _slot_style(C_SLOT_SEL if _is_sel else C_SLOT_BG, _border_col, _bw, false))

			## Icon or color swatch
			var _rec_tex: Texture2D = GameData.load_texture(
				out_def.get("icon", ""), out_def.get("icon_fallback", ""))
			if _rec_tex != null:
				var _tr := TextureRect.new()
				_tr.texture = _rec_tex
				_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_tr.set_anchors_preset(Control.PRESET_FULL_RECT)
				_tr.offset_bottom = -14
				btn.add_child(_tr)
			else:
				var _rc_col: Color = out_def.get("color", Color(0.5, 0.5, 0.5))
				var _sw := ColorRect.new()
				_sw.color = _rc_col
				_sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_sw.set_anchors_preset(Control.PRESET_FULL_RECT)
				_sw.offset_left = 3; _sw.offset_right = -3
				_sw.offset_top = 3; _sw.offset_bottom = -14
				btn.add_child(_sw)

			## Name label at bottom
			var _nlbl := Label.new()
			_nlbl.text = _short_name(out_def.get("name", recipe_id))
			_nlbl.add_theme_color_override("font_color",
				Color.WHITE if _is_sel else (Color(0.9, 0.9, 0.9) if can_craft else C_DIM))
			_nlbl.add_theme_font_size_override("font_size", 8)
			_nlbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_nlbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			_nlbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
			_nlbl.offset_top = -14; _nlbl.offset_bottom = -1
			_nlbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			btn.add_child(_nlbl)

			## Output count overlay (top-right) if > 1
			if first_count > 1:
				var _clbl := Label.new()
				_clbl.text = "x%d" % first_count
				_clbl.add_theme_color_override("font_color", C_ACCENT)
				_clbl.add_theme_font_size_override("font_size", 8)
				_clbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				_clbl.set_anchors_preset(Control.PRESET_TOP_RIGHT)
				_clbl.offset_left = -28; _clbl.offset_right = -2
				_clbl.offset_top = 2; _clbl.offset_bottom = 14
				_clbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
				btn.add_child(_clbl)

			btn.pressed.connect(_on_recipe_selected.bind(recipe_id))
			hbox.add_child(btn)

func _can_craft_now(recipe: Dictionary) -> bool:
	if _player == null:
		return false
	for item_id: String in recipe.get("inputs", {}):
		if _player.get_item_count(item_id) < (recipe["inputs"][item_id] as int):
			return false
	return true

func _max_craft_count(recipe: Dictionary) -> int:
	if _player == null:
		return 0
	var min_count: int = 9999
	for item_id: String in recipe.get("inputs", {}):
		var need: int = recipe["inputs"][item_id] as int
		if need <= 0:
			continue
		min_count = mini(min_count, _player.get_item_count(item_id) / need)
	return min_count if min_count != 9999 else 0

func _update_recipe_detail(recipe_id: String) -> void:
	if _recipe_detail_label == null:
		return
	if recipe_id.is_empty():
		_recipe_detail_label.text = "Select a recipe"
		_recipe_detail_label.add_theme_color_override("font_color", C_DIM)
		_set_craft_btns(false)
		return
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty():
		_set_craft_btns(false)
		return

	var text: String = "PRODUCES:\n"
	for item_id: String in recipe.get("outputs", {}):
		var cnt: int = recipe["outputs"][item_id] as int
		var def: Dictionary = GameData.get_item(item_id)
		text += "  ×%d  %s\n" % [cnt, def.get("name", item_id)]

	text += "\nREQUIRES:\n"
	for item_id: String in recipe.get("inputs", {}):
		var need: int = recipe["inputs"][item_id] as int
		var have: int = _player.get_item_count(item_id) if _player else 0
		var def: Dictionary = GameData.get_item(item_id)
		var mark: String = "✓" if have >= need else "✗"
		text += "  %s ×%d %s  (have %d)\n" % [mark, need, def.get("name", item_id), have]

	var craft_time: float = recipe.get("time", 1.0)
	text += "\nTime: %.1f s" % craft_time

	## Extra info for buildings
	if GameData.is_building(recipe_id):
		var bdef: Dictionary = GameData.get_building(recipe_id)
		var power_req: float = bdef.get("power_req", 0.0)
		if power_req > 0.0:
			text += "\nPower: %.0f W" % power_req
		var gs = bdef.get("grid_size", null)
		if gs is Vector2i:
			text += "\nSize: %d × %d tiles" % [gs.x, gs.y]

	_recipe_detail_label.text = text
	_recipe_detail_label.add_theme_color_override("font_color", C_TEXT)
	## Always enable — the deferred queue system handles prereqs automatically
	_set_craft_btns(true)

func _set_craft_btns(enabled: bool) -> void:
	if _craft_btn_1 == null:
		return
	_craft_btn_1.disabled   = not enabled
	_craft_btn_5.disabled   = not enabled
	_craft_btn_max.disabled = not enabled

## ── Build grid ──────────────────────────────────────────────
func _refresh_build_grid() -> void:
	if _build_grid == null:
		return
	for child in _build_grid.get_children():
		child.queue_free()

	var completed: Array[String] = []
	if _crafting_system:
		completed = _crafting_system.get_completed_research()

	var buildings: Array = GameData.get_buildings_in_category(_build_category)
	if buildings.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No buildings in this category."
		empty_lbl.add_theme_color_override("font_color", C_DIM)
		empty_lbl.add_theme_font_size_override("font_size", 12)
		_build_grid.add_child(empty_lbl)
		return

	for bid: String in buildings:
		var bdef: Dictionary = GameData.get_building(bid)
		var req_research: String = bdef.get("requires_research", "")
		var is_locked: bool = req_research != "" and req_research not in completed
		_build_grid.add_child(_make_build_slot(bid, bdef, is_locked))

func _refresh_build_info(bid: String) -> void:
	if _build_info_label == null:
		return
	if bid.is_empty():
		_build_info_label.text = "Select a building to see details."
		_build_info_label.add_theme_color_override("font_color", C_DIM)
		if _build_craft_btn:
			_build_craft_btn.disabled = true
		return

	var bdef: Dictionary = GameData.get_building(bid)
	if bdef.is_empty():
		if _build_craft_btn:
			_build_craft_btn.disabled = true
		return

	var text: String = bdef.get("name", bid) + "\n"
	var desc: String = bdef.get("description", "")
	if not desc.is_empty():
		text += desc + "\n"
	text += "\n"

	## Recipe
	var recipe: Dictionary = GameData.get_recipe(bid)
	if not recipe.is_empty():
		var inputs: Dictionary = recipe.get("inputs", {})
		if not inputs.is_empty():
			text += "CRAFT REQUIRES:\n"
			for item_id: String in inputs:
				var need: int = inputs[item_id] as int
				var have: int = _player.get_item_count(item_id) if _player else 0
				var def: Dictionary = GameData.get_item(item_id)
				var mark: String = "✓" if have >= need else "✗"
				text += "  %s ×%d  %s  (have %d)\n" % [mark, need, def.get("name", item_id), have]
		var craft_time: float = recipe.get("time", 1.0)
		text += "\nCraft time: %.1f s" % craft_time
	else:
		text += "(Cannot be hand-crafted)"

	## Power info when placed
	var power_req: float = bdef.get("power_req", 0.0)
	if power_req > 0.0:
		text += "\nPower: %.0f kW (when running)" % (power_req / 1000.0)

	## Grid size
	var gs = bdef.get("grid_size", null)
	if gs is Vector2i:
		text += "\nSize: %d × %d tiles" % [gs.x, gs.y]

	_build_info_label.text = text
	_build_info_label.add_theme_color_override("font_color", C_TEXT)

	## Enable craft button if craftable and player has materials
	var can_hand_craft: bool = bdef.get("hand_craftable", false)
	if _build_craft_btn:
		_build_craft_btn.disabled = not (can_hand_craft and not recipe.is_empty() and _can_craft_now(recipe))

## ── Character tab ───────────────────────────────────────────
func _refresh_character() -> void:
	_refresh_stats()
	_refresh_equip_slot_buttons()
	_refresh_equip_list()

func _refresh_stats() -> void:
	if _stats_label == null or _player == null:
		return
	var pwr_pct: int = int((_player.current_power / _player.max_power) * 100)
	var pwr_col: String = "green" if pwr_pct > 50 else ("yellow" if pwr_pct > 20 else "red")
	_stats_label.text = (
		"[color=#aaaacc]Power[/color]  [color=%s]%d%%[/color]  (%d / %d kJ)\n\n" % [
			pwr_col, pwr_pct,
			int(_player.current_power / 1000), int(_player.max_power / 1000)] +
		"[color=#aaaacc]Solar[/color]   %.0f W/s\n\n" % _player.solar_gen_rate +
		"[color=#aaaacc]Speed[/color]   %.2f×\n\n" % _player.move_speed_multiplier +
		"[color=#aaaacc]Mining[/color]  %.2f×\n\n" % _player.mining_speed_multiplier +
		"[color=#aaaacc]Reach[/color]   %d tiles\n\n" % _player.reach +
		"[color=#aaaacc]Slots[/color]   %d / %d" % [_player.inventory.size(), _player.max_inventory_slots]
	)

func _refresh_equip_slot_buttons() -> void:
	if _player == null:
		return
	for slot_id: String in _equip_slot_btns:
		var btn: Button = _equip_slot_btns[slot_id]
		var item_id: String = _player.get_equipped(slot_id)
		var label: String = EQUIP_SLOTS[slot_id]
		if item_id.is_empty():
			btn.text = "[%s]\n(empty)" % label
			btn.add_theme_color_override("font_color", C_DIM)
		else:
			var def: Dictionary = GameData.get_item(item_id)
			btn.text = "[%s]\n%s" % [label, def.get("name", item_id)]
			btn.add_theme_color_override("font_color", C_GREEN)

func _refresh_equip_list() -> void:
	if _equip_list_label == null or _player == null:
		return
	var text: String = ""
	for slot_id: String in EQUIP_SLOTS:
		var item_id: String = _player.get_equipped(slot_id)
		var label: String = EQUIP_SLOTS[slot_id]
		if item_id.is_empty():
			text += "%s:  (empty)\n" % label
		else:
			var def: Dictionary = GameData.get_item(item_id)
			text += "%s:  %s\n" % [label, def.get("name", item_id)]
	_equip_list_label.text = text.strip_edges()
	_equip_list_label.add_theme_color_override("font_color", C_TEXT)

# ─────────────────────────────────────────────
# EVENT HANDLERS
# ─────────────────────────────────────────────

func _on_inv_slot_clicked(slot_idx: int, item_id: String, _count: int) -> void:
	_selected_inv_slot = slot_idx
	_selected_inv_item = item_id
	_refresh_inventory_grid()

func _on_recipe_selected(recipe_id: String) -> void:
	_selected_recipe = recipe_id
	_update_recipe_detail(recipe_id)
	_refresh_recipe_list()

func _on_search_changed(text: String) -> void:
	_search_text = text
	_refresh_recipe_list()

func _on_craft_tab_selected(tab: String) -> void:
	_craft_tab = tab
	for i: int in _craft_tab_btns.size():
		_apply_tab_btn_style(_craft_tab_btns[i] as Button, CRAFT_TABS[i] == tab)
	_refresh_recipe_list()

func _do_craft(count: int) -> void:
	if _selected_recipe.is_empty() or _crafting_system == null:
		return
	var _recipe: Dictionary = GameData.get_recipe(_selected_recipe)
	var _name: String = _recipe.get("name", _selected_recipe)
	## Buildings: craft ×1 then auto-close and enter build mode (Factorio-style)
	if GameData.is_building(_selected_recipe):
		var bid: String = _selected_recipe
		## Try immediate build mode if already in inventory
		if _player and _player.inventory.get(bid, 0) > 0:
			close()
			_player.enter_build_mode_for(bid)
			return
		## Otherwise queue the craft; auto-enter build mode when it's ready
		if _crafting_system.player_craft(bid, 1):
			_pending_build_mode_id = bid
			close()
			EventBus.show_notification.emit(
				"Crafting %s… will enter build mode when ready" % GameData.get_building(bid).get("name", bid),
				"info", 3.0)
		return
	## Queue the requested count as one batch (prereqs auto-queued inside)
	_crafting_system.player_craft(_selected_recipe, count)
	_refresh()

func _do_craft_max() -> void:
	if _selected_recipe.is_empty():
		return
	var recipe: Dictionary = GameData.get_recipe(_selected_recipe)
	var max_count: int = _max_craft_count(recipe)
	if max_count > 0:
		_do_craft(max_count)

func _on_equip_slot_pressed(slot_id: String) -> void:
	if _player == null:
		return
	var currently_equipped: String = _player.get_equipped(slot_id)
	if not currently_equipped.is_empty():
		_player.unequip_item(slot_id)
		var def: Dictionary = GameData.get_item(currently_equipped)
		EventBus.show_notification.emit(
			"Unequipped: %s" % def.get("name", currently_equipped), "info", 1.5)
		_refresh_character()
		_refresh_inventory_grid()
		return
	if _selected_inv_item.is_empty():
		EventBus.show_notification.emit("Select an item in inventory first.", "warning", 1.5)
		return
	var def: Dictionary = GameData.get_item(_selected_inv_item)
	var item_slot: String = def.get("equip_slot", "")
	if item_slot != slot_id:
		var slot_label: String = EQUIP_SLOTS.get(slot_id, slot_id)
		EventBus.show_notification.emit(
			"%s cannot go in the %s slot." % [def.get("name", _selected_inv_item), slot_label],
			"warning", 2.0)
		return
	var ok: bool = _player.equip_item(_selected_inv_item)
	if ok:
		_selected_inv_item = ""
		_selected_inv_slot = -1
	_refresh_character()
	_refresh_inventory_grid()

func _on_open_building_ui(_tile_pos: Vector2i) -> void:
	pass   ## Handled by BuildingUI.gd — do NOT open the main inventory here

## ── Build tab handlers ──────────────────────────────────────
func _on_build_category_selected(cat_id: int) -> void:
	_build_category = cat_id
	_selected_build_id = ""
	## Restyle category buttons
	for i: int in _build_category_btns.size():
		var btn: Button = _build_category_btns[i]
		_style_btn(btn, C_ACCENT if i == cat_id else C_BORDER)
		btn.add_theme_color_override("font_color", C_ACCENT if i == cat_id else C_DIM)
	_refresh_build_grid()
	_refresh_build_info("")

func _on_build_slot_clicked(bid: String, is_locked: bool) -> void:
	if is_locked:
		var bdef: Dictionary = GameData.get_building(bid)
		var req: String = bdef.get("requires_research", "")
		var rdef: Dictionary = GameData.RESEARCH.get(req, {})
		EventBus.show_notification.emit(
			"Locked — requires: %s" % rdef.get("name", req), "warning", 2.5)
		return
	_selected_build_id = bid
	_refresh_build_grid()   ## Re-render to show selection highlight
	_refresh_build_info(bid)

## Craft the selected building — modifier keys determine quantity.
## Click = ×1,  Shift+click = ×5,  Ctrl+click = MAX possible.
func _do_build_craft() -> void:
	if _selected_build_id.is_empty() or _crafting_system == null:
		return
	var recipe: Dictionary = GameData.get_recipe(_selected_build_id)
	if recipe.is_empty():
		EventBus.show_notification.emit("Not craftable by hand.", "warning", 2.0)
		return

	var count: int = 1
	if Input.is_key_pressed(KEY_CTRL):
		count = max(1, _max_craft_count(recipe))
	elif Input.is_key_pressed(KEY_SHIFT):
		count = 5

	var result: bool = _crafting_system.player_craft(_selected_build_id, count)
	if result:
		## Auto-enter build mode: close inventory and start placing immediately.
		## This is the natural Factorio-style flow — craft → ghost appears → LMB to place.
		var bid: String = _selected_build_id
		close()
		if _player:
			_player.enter_build_mode_for(bid)
		return  # Inventory is closing; no need to refresh UI nodes.
	else:
		EventBus.show_notification.emit("Cannot craft — missing materials.", "warning", 2.0)
	## Refresh detail info so ✓/✗ ingredient indicators update
	_refresh_build_info(_selected_build_id)
	_refresh_inventory_grid()

# ─────────────────────────────────────────────
# DRAG-AND-DROP  (inventory → hotbar)
# ─────────────────────────────────────────────

## Called from the drag_func of set_drag_forwarding on inventory slots.
## Returns drag data dict, or null to cancel the drag.
func _get_drag_data_inv(item_id: String) -> Variant:
	if item_id.is_empty():
		return null
	var def: Dictionary = GameData.get_item(item_id)

	## Build a small colored preview rect with the item name
	var preview := ColorRect.new()
	preview.color = def.get("color", Color(0.5, 0.5, 0.5))
	preview.custom_minimum_size = Vector2(44, 44)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var preview_lbl := Label.new()
	preview_lbl.text = _short_name(def.get("name", item_id))
	preview_lbl.add_theme_font_size_override("font_size", 9)
	preview_lbl.add_theme_color_override("font_color", Color.WHITE)
	preview_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	preview_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	preview_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.add_child(preview_lbl)

	set_drag_preview(preview)
	return {"type": "inv_item", "item_id": item_id}

func _can_drop_on_hotbar(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	return data.get("type", "") == "inv_item" and data.get("item_id", "") != ""

func _drop_on_hotbar(data: Variant, row: int, col: int) -> void:
	if not _can_drop_on_hotbar(data):
		return
	var item_id: String = data.get("item_id", "")
	if _player and not item_id.is_empty():
		_player.assign_hotbar(row, col, item_id)
	_refresh_hotbar_in_inv()

# ─────────────────────────────────────────────
# TOOLTIP
# ─────────────────────────────────────────────

func _show_item_tooltip(item_id: String, count: int, anchor: Control) -> void:
	if item_id.is_empty() or _tooltip_panel == null:
		return
	var def: Dictionary = GameData.get_item(item_id)
	var lines: String = def.get("name", item_id)
	if count > 1:
		lines += "  ×%d" % count
	var desc: String = def.get("description", "")
	if not desc.is_empty():
		lines += "\n" + desc
	var stack: int = def.get("stack_size", 50)
	lines += "\nStack: %d" % stack
	if def.has("equip_slot"):
		lines += "\nEquip slot: %s" % EQUIP_SLOTS.get(def["equip_slot"], def["equip_slot"])
	if GameData.is_building(item_id):
		lines += "\n[RMB in inventory → enter build mode]"
	_tooltip_label.text = lines
	_tooltip_panel.visible = true
	_tooltip_panel.reset_size()
	var rect: Rect2 = anchor.get_global_rect()
	_tooltip_panel.global_position = rect.position + Vector2(0, -_tooltip_panel.size.y - 4)

func _hide_tooltip() -> void:
	if _tooltip_panel:
		_tooltip_panel.visible = false

# ─────────────────────────────────────────────
# UTILITIES
# ─────────────────────────────────────────────

func _short_name(name: String) -> String:
	if name.length() <= 8:
		return name
	return name.substr(0, 7) + "…"

func _fmt_count(n: int) -> String:
	if n >= 1000:
		return "%dk" % (n / 1000)
	return str(n)
