## InventoryUI.gd
## ============================================================
## INVENTORY + BUILD MENU  (unified layout)
## ============================================================
##
## Layout:  INVENTORY (left) | BUILD MENU (center) | SIDEBAR (right, toggled)
##
## Build menu: click = craft ×1, Shift+click = ×5, Ctrl+click = MAX
## Middle-click any build slot → open persistent sidebar with item details
## Right-click a building in inventory → close & enter build mode
##
## ============================================================

extends Control

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const COLUMNS    := 10
const SLOT_SIZE  := 32
const SLOT_GAP   := 3
const BUILD_COLS := 5
const BUILD_SLOT := 32

const EQUIP_SLOTS: Dictionary = {
	"tool":    "Tool",
	"solar":   "Solar",
	"battery": "Battery",
	"exosuit": "Exosuit",
	"legs":    "Legs",
}

const CRAFT_TABS: Array = [
	"All", "Items",
	"Mining", "Processing", "Logistics", "Power",
	"Research", "Storage", "Defense",
]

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
# SCENE REFERENCES
# ─────────────────────────────────────────────

@onready var _window_panel: PanelContainer = $WindowPanel
@onready var _header: HBoxContainer = $WindowPanel/RootVBox/Header
@onready var _character_btn: Button = $WindowPanel/RootVBox/Header/CharacterBtn
@onready var _close_btn: Button = $WindowPanel/RootVBox/Header/CloseBtn
@onready var _body_hbox: HBoxContainer = $WindowPanel/RootVBox/BodyHBox
@onready var _inv_vbox: VBoxContainer = $WindowPanel/RootVBox/BodyHBox/InventoryPanel/InvVBox
@onready var _inv_label: Label = $WindowPanel/RootVBox/BodyHBox/InventoryPanel/InvVBox/InvLabel
@onready var _inv_grid: GridContainer = $WindowPanel/RootVBox/BodyHBox/InventoryPanel/InvVBox/InvGrid
@onready var _inv_panel: PanelContainer = $WindowPanel/RootVBox/BodyHBox/InventoryPanel
@onready var _build_panel: PanelContainer = $WindowPanel/RootVBox/BodyHBox/BuildMenuPanel
@onready var _build_grid: GridContainer = $WindowPanel/RootVBox/BodyHBox/BuildMenuPanel/BuildVBox/BuildScroll/BuildGrid
@onready var _category_tabs: HBoxContainer = $WindowPanel/RootVBox/BodyHBox/BuildMenuPanel/BuildVBox/CategoryTabs
@onready var _sidebar_panel: PanelContainer = $WindowPanel/RootVBox/BodyHBox/SidebarPanel
@onready var _sidebar_label: Label = $WindowPanel/RootVBox/BodyHBox/SidebarPanel/SidebarVBox/SidebarLabel
@onready var _detail_label: Label = $WindowPanel/RootVBox/BodyHBox/SidebarPanel/SidebarVBox/DetailLabel
@onready var _sidebar_close_btn: Button = $WindowPanel/RootVBox/BodyHBox/SidebarPanel/SidebarVBox/SidebarCloseBtn

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

var _player: Player = null
var _crafting_system: CraftingSystem = null
var _linked_chest: Chest = null
var _is_open: bool = false

var _selected_inv_slot: int  = -1
var _selected_inv_item: String = ""
var _craft_tab: String = "All"
var _craft_tab_btns: Array = []

var _chest_section: Control = null
var _chest_grid: GridContainer = null

var _tooltip_panel: PanelContainer = null
var _tooltip_label: Label          = null

var _slot_bg_texture: Texture2D = null

var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slot_bg_texture = load("res://assets/hotbar/button.png") as Texture2D

	_setup_window_style()
	_setup_panel_styles()
	_setup_category_tabs()
	_setup_chest_section()
	_setup_tooltip()

	_character_btn.pressed.connect(func(): EventBus.open_character_ui.emit())
	_close_btn.pressed.connect(close)
	_sidebar_close_btn.pressed.connect(func(): _sidebar_panel.visible = false)

	_header.mouse_filter = Control.MOUSE_FILTER_STOP
	_header.gui_input.connect(_on_header_gui_input)

	for child in _inv_grid.get_children():
		child.queue_free()
	for child in _build_grid.get_children():
		child.queue_free()

	_inv_grid.columns = COLUMNS
	_inv_grid.add_theme_constant_override("h_separation", SLOT_GAP)
	_inv_grid.add_theme_constant_override("v_separation", SLOT_GAP)
	_build_grid.columns = BUILD_COLS
	_build_grid.add_theme_constant_override("h_separation", SLOT_GAP)
	_build_grid.add_theme_constant_override("v_separation", SLOT_GAP)

	hide()
	EventBus.open_building_ui.connect(_on_open_building_ui)
	EventBus.player_inventory_changed.connect(_on_inventory_changed)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB:
			toggle()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and _is_open:
			close()
			get_viewport().set_input_as_handled()
	elif _dragging and event is InputEventMouseMotion and _window_panel != null:
		var vp_size := get_viewport().get_visible_rect().size
		var new_pos: Vector2 = (event as InputEventMouseMotion).global_position + _drag_offset
		new_pos.x = clampf(new_pos.x, 0.0, vp_size.x - _window_panel.size.x)
		new_pos.y = clampf(new_pos.y, 0.0, vp_size.y - _window_panel.size.y)
		_window_panel.set_position(new_pos)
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
			_drag_offset = _window_panel.global_position - event.global_position
		else:
			_dragging = false
		get_viewport().set_input_as_handled()

# ─────────────────────────────────────────────
# SETUP / STYLING
# ─────────────────────────────────────────────

func _setup_window_style() -> void:
	var win_style := StyleBoxFlat.new()
	win_style.bg_color = C_BG
	win_style.border_color = C_BORDER
	win_style.set_border_width_all(2)
	win_style.corner_radius_top_left = 8; win_style.corner_radius_top_right = 8
	win_style.corner_radius_bottom_left = 8; win_style.corner_radius_bottom_right = 8
	_window_panel.add_theme_stylebox_override("panel", win_style)
	_window_panel.custom_minimum_size = Vector2(880, 600)
	_window_panel.mouse_filter = Control.MOUSE_FILTER_STOP

	_close_btn.flat = true
	_close_btn.add_theme_color_override("font_color", C_DIM)
	_close_btn.add_theme_font_size_override("font_size", 18)

	_character_btn.flat = false
	_character_btn.add_theme_font_size_override("font_size", 12)
	_apply_tab_btn_style(_character_btn, false)

func _setup_panel_styles() -> void:
	var inv_style := StyleBoxFlat.new()
	inv_style.bg_color = C_PANEL
	inv_style.set_content_margin_all(8)
	_inv_panel.add_theme_stylebox_override("panel", inv_style)

	var build_style := StyleBoxFlat.new()
	build_style.bg_color = C_PANEL2
	build_style.set_content_margin_all(8)
	_build_panel.add_theme_stylebox_override("panel", build_style)

	var sidebar_style := StyleBoxFlat.new()
	sidebar_style.bg_color = C_PANEL2
	sidebar_style.set_content_margin_all(10)
	_sidebar_panel.add_theme_stylebox_override("panel", sidebar_style)

	_inv_label.add_theme_color_override("font_color", C_ACCENT)
	_inv_label.add_theme_font_size_override("font_size", 12)

	_sidebar_label.add_theme_color_override("font_color", C_ACCENT)
	_sidebar_label.add_theme_font_size_override("font_size", 12)

	_detail_label.add_theme_color_override("font_color", C_DIM)
	_detail_label.add_theme_font_size_override("font_size", 11)
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_style_btn(_sidebar_close_btn, C_BORDER)
	_sidebar_close_btn.add_theme_font_size_override("font_size", 11)

func _setup_category_tabs() -> void:
	for child in _category_tabs.get_children():
		child.queue_free()
	_craft_tab_btns.clear()
	_category_tabs.add_theme_constant_override("separation", 2)
	for tab_name: String in CRAFT_TABS:
		var btn := Button.new()
		btn.text = tab_name
		btn.flat = false
		btn.add_theme_font_size_override("font_size", 9)
		btn.custom_minimum_size = Vector2(0, 22)
		_apply_tab_btn_style(btn, tab_name == _craft_tab)
		var tab_cap: String = tab_name
		btn.pressed.connect(func(): _on_craft_tab_selected(tab_cap))
		_craft_tab_btns.append(btn)
		_category_tabs.add_child(btn)

func _setup_chest_section() -> void:
	_chest_section = VBoxContainer.new()
	_chest_section.add_theme_constant_override("separation", 6)
	_chest_section.visible = false
	_inv_vbox.add_child(_chest_section)
	var chest_sep := HSeparator.new()
	chest_sep.modulate = C_BORDER
	_chest_section.add_child(chest_sep)
	_chest_section.add_child(_make_section_label("CHEST"))
	_chest_grid = GridContainer.new()
	_chest_grid.columns = COLUMNS
	_chest_grid.add_theme_constant_override("h_separation", SLOT_GAP)
	_chest_grid.add_theme_constant_override("v_separation", SLOT_GAP)
	_chest_section.add_child(_chest_grid)

func _setup_tooltip() -> void:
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
	if _window_panel != null:
		var vp_size := get_viewport().get_visible_rect().size
		_window_panel.set_position(Vector2(
			(vp_size.x - _window_panel.size.x) / 2.0,
			(vp_size.y - _window_panel.size.y) / 2.0))

func close() -> void:
	_is_open = false
	_dragging = false
	_linked_chest = null
	_selected_inv_slot = -1
	_selected_inv_item = ""
	hide()

func open_to_build_tab() -> void:
	open()

# ─────────────────────────────────────────────
# REFRESH
# ─────────────────────────────────────────────

func _refresh() -> void:
	if not _is_open:
		return
	_refresh_inventory_grid()
	_refresh_build_grid()
	_refresh_chest()

func _on_inventory_changed(_inv: Dictionary) -> void:
	if _is_open:
		_refresh_inventory_grid()
		_refresh_build_grid()

## ── Inventory grid ──────────────────────────────────────────
func _refresh_inventory_grid() -> void:
	if _inv_grid == null or _player == null:
		return
	for child in _inv_grid.get_children():
		child.queue_free()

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

## ── Build grid (all craftable items) ────────────────────────
func _refresh_build_grid() -> void:
	if _build_grid == null:
		return
	for child in _build_grid.get_children():
		child.queue_free()

	var completed: Array[String] = []
	if _crafting_system:
		completed = _crafting_system.get_completed_research()

	var entries: Array = []

	for recipe_id: String in GameData.RECIPES:
		var recipe: Dictionary = GameData.RECIPES[recipe_id]
		if recipe.get("building", "") != "player_craft":
			continue

		var is_bld: bool = GameData.is_building(recipe_id)
		var def: Dictionary = GameData.get_building(recipe_id) if is_bld else GameData.get_item(recipe_id)
		if def.is_empty():
			continue

		var item_craft_tab: String = def.get("craft_tab", "")
		if _craft_tab == "Items":
			if item_craft_tab != "Items": continue
		elif _craft_tab != "All":
			if item_craft_tab != _craft_tab: continue

		var req: String = def.get("requires_research", recipe.get("requires_research", ""))
		var is_locked: bool = req != "" and req not in completed

		var hand_craftable: bool = def.get("hand_craftable", true) if is_bld else true
		var craft_in: String = def.get("craft_in", "Hand")
		var row: int = def.get("row", 999)
		var col: int = def.get("col", 999)

		entries.append({
			"recipe_id": recipe_id,
			"def": def,
			"is_locked": is_locked,
			"hand_craftable": hand_craftable,
			"craft_in": craft_in,
			"row": row,
			"col": col,
		})

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["row"] != b["row"]:
			return a["row"] < b["row"]
		return a["col"] < b["col"]
	)

	if entries.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No recipes in this category."
		empty_lbl.add_theme_color_override("font_color", C_DIM)
		empty_lbl.add_theme_font_size_override("font_size", 12)
		_build_grid.add_child(empty_lbl)
		return

	for entry: Dictionary in entries:
		_build_grid.add_child(_make_build_slot(
			entry["recipe_id"], entry["def"],
			entry["is_locked"], entry["hand_craftable"], entry["craft_in"]))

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

## ── Sidebar ─────────────────────────────────────────────────
func _refresh_sidebar(item_id: String) -> void:
	if item_id.is_empty():
		_detail_label.text = "Middle-click an item to see details here."
		_detail_label.add_theme_color_override("font_color", C_DIM)
		return

	var is_bld: bool = GameData.is_building(item_id)
	var def: Dictionary = GameData.get_building(item_id) if is_bld else GameData.get_item(item_id)
	var recipe: Dictionary = GameData.get_recipe(item_id)

	var text: String = def.get("name", item_id) + "\n"
	var desc: String = def.get("description", "")
	if not desc.is_empty():
		text += desc + "\n"
	text += "\n"

	if not recipe.is_empty():
		text += "PRODUCES:\n"
		for out_id: String in recipe.get("outputs", {}):
			var cnt: int = recipe["outputs"][out_id] as int
			var out_def: Dictionary = GameData.get_item(out_id)
			text += "  ×%d  %s\n" % [cnt, out_def.get("name", out_id)]

		text += "\nREQUIRES:\n"
		for inp_id: String in recipe.get("inputs", {}):
			var need: int = recipe["inputs"][inp_id] as int
			var have: int = _player.get_item_count(inp_id) if _player else 0
			var inp_def: Dictionary = GameData.get_item(inp_id)
			var mark: String = "✓" if have >= need else "✗"
			text += "  %s ×%d %s  (have %d)\n" % [mark, need, inp_def.get("name", inp_id), have]

		var craft_time: float = recipe.get("time", 1.0)
		text += "\nTime: %.1f s" % craft_time

	if is_bld:
		var power_req: float = def.get("power_req", 0.0)
		if power_req > 0.0:
			text += "\nPower: %.0f kW" % (power_req / 1000.0)
		var gs = def.get("grid_size", null)
		if gs is Vector2i:
			text += "\nSize: %d × %d tiles" % [gs.x, gs.y]

	var hand_craftable: bool = def.get("hand_craftable", true) if is_bld else true
	if hand_craftable and not recipe.is_empty():
		text += "\n\nClick: ×1  |  Shift: ×5  |  Ctrl: MAX"

	_detail_label.text = text
	_detail_label.add_theme_color_override("font_color", C_TEXT)

# ─────────────────────────────────────────────
# SLOT CREATION
# ─────────────────────────────────────────────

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

	var bg_tex: Texture2D = _slot_bg_texture
	if bg_tex:
		var bg_rect := TextureRect.new()
		bg_rect.texture = bg_tex
		bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg_rect.stretch_mode = TextureRect.STRETCH_SCALE
		bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		btn.add_child(bg_rect)

	if not data.is_empty():
		var item_id: String = data.get("item", "")
		var count: int = data.get("count", 0)
		var def: Dictionary = GameData.get_item(item_id)

		var slot_tex: Texture2D = GameData.load_texture(
			def.get("icon", ""), def.get("icon_fallback", ""))
		if slot_tex:
			var tex_rect := TextureRect.new()
			tex_rect.texture = slot_tex
			tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
			btn.add_child(tex_rect)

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

		btn.pressed.connect(_on_inv_slot_clicked.bind(idx, item_id, count))
		btn.mouse_entered.connect(_show_item_tooltip.bind(item_id, count, btn))
		btn.mouse_exited.connect(_hide_tooltip)

		var item_id_cap: String = item_id
		btn.set_drag_forwarding(
			func(_pos: Vector2) -> Variant: return _get_drag_data_inv(item_id_cap, btn),
			func(_pos: Vector2, _data: Variant) -> bool: return false,
			func(_pos: Vector2, _data: Variant) -> void: pass
		)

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
		btn.pressed.connect(_on_inv_slot_clicked.bind(idx, "", 0))

		var idx_lbl := Label.new()
		idx_lbl.text = str(idx + 1)
		idx_lbl.add_theme_color_override("font_color", Color(0.3, 0.3, 0.35, 0.35))
		idx_lbl.add_theme_font_size_override("font_size", 9)
		idx_lbl.set_anchors_preset(Control.PRESET_TOP_LEFT)
		idx_lbl.offset_left = 3; idx_lbl.offset_top = 2
		idx_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(idx_lbl)

	return btn

func _make_build_slot(bid: String, bdef: Dictionary, is_locked: bool, hand_craftable: bool, craft_in: String) -> Control:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(BUILD_SLOT, BUILD_SLOT)
	btn.flat = true

	btn.add_theme_stylebox_override("normal",
		_slot_style(C_SLOT_BG, C_BORDER, 1, false))
	btn.add_theme_stylebox_override("hover",
		_slot_style(C_SLOT_HOVER, C_ACCENT, 1, false))
	btn.add_theme_stylebox_override("pressed",
		_slot_style(C_SLOT_SEL, C_ACCENT, 2, false))

	var bg_tex: Texture2D = _slot_bg_texture
	if bg_tex:
		var bg_rect := TextureRect.new()
		bg_rect.texture = bg_tex
		bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg_rect.stretch_mode = TextureRect.STRETCH_SCALE
		bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		btn.add_child(bg_rect)

	var slot_tex: Texture2D = GameData.load_texture(
		bdef.get("icon", ""), bdef.get("icon_fallback", ""))
	var tex_rect := TextureRect.new()
	tex_rect.texture = slot_tex
	tex_rect.modulate = Color(0.5, 0.5, 0.5) if is_locked else (
		Color(0.65, 0.65, 0.65) if not hand_craftable else Color.WHITE)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_child(tex_rect)

	var name_lbl := Label.new()
	name_lbl.text = _short_name(bdef.get("name", bid))
	name_lbl.add_theme_color_override("font_color",
		C_DIM if is_locked else (C_DIM if not hand_craftable else Color(0.85, 0.85, 0.85)))
	name_lbl.add_theme_font_size_override("font_size", 8)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_BOTTOM
	name_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_lbl.offset_top = -14; name_lbl.offset_bottom = -2
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(name_lbl)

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

	var bid_cap: String = bid
	var locked_cap: bool = is_locked
	var hc_cap: bool = hand_craftable
	var ci_cap: String = craft_in
	btn.gui_input.connect(func(ev: InputEvent) -> void:
		_on_build_slot_gui_input(ev, bid_cap, locked_cap, hc_cap, ci_cap)
	)
	btn.mouse_entered.connect(_show_item_tooltip.bind(bid, 0, btn))
	btn.mouse_exited.connect(_hide_tooltip)
	return btn

# ─────────────────────────────────────────────
# HELPERS
# ─────────────────────────────────────────────

func _make_section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", C_ACCENT)
	lbl.add_theme_font_size_override("font_size", 12)
	return lbl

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

func _slot_style(bg: Color, border: Color, bw: int, _round: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.corner_radius_top_left = 2; s.corner_radius_top_right = 2
	s.corner_radius_bottom_left = 2; s.corner_radius_bottom_right = 2
	return s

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

# ─────────────────────────────────────────────
# EVENT HANDLERS
# ─────────────────────────────────────────────

func _get_building_ui():
	var node = get_parent().get_node_or_null("BuildingUI")
	if node and node.has_method("is_open"):
		return node
	return null

func _on_inv_slot_clicked(slot_idx: int, item_id: String, count: int) -> void:
	var bui = _get_building_ui()
	if bui and bui.is_open():
		var ctrl := Input.is_key_pressed(KEY_CTRL)
		var shift := Input.is_key_pressed(KEY_SHIFT)
		if ctrl and item_id.is_empty():
			bui.auto_fill_inputs_from_player()
			_refresh_inventory_grid()
			return
		if not item_id.is_empty() and (ctrl or shift):
			if ctrl:
				bui.receive_item(item_id, count)
			elif shift:
				var stack_size: int = GameData.get_item(item_id).get("stack_size", 50)
				bui.receive_item(item_id, mini(count, stack_size))
			_refresh_inventory_grid()
			return
	_selected_inv_slot = slot_idx
	_selected_inv_item = item_id
	_refresh_inventory_grid()

func _on_craft_tab_selected(tab: String) -> void:
	_craft_tab = tab
	for i: int in _craft_tab_btns.size():
		_apply_tab_btn_style(_craft_tab_btns[i] as Button, CRAFT_TABS[i] == tab)
	_refresh_build_grid()

func _on_build_slot_gui_input(event: InputEvent, bid: String, is_locked: bool, hand_craftable: bool, _craft_in: String) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return

	var mb := event as InputEventMouseButton

	if mb.button_index == MOUSE_BUTTON_MIDDLE:
		_sidebar_panel.visible = true
		_refresh_sidebar(bid)
		get_viewport().set_input_as_handled()
		return

	if mb.button_index != MOUSE_BUTTON_LEFT:
		return

	if is_locked:
		var bdef: Dictionary = GameData.get_building(bid)
		var req: String = bdef.get("requires_research", "")
		var rdef: Dictionary = GameData.RESEARCH.get(req, {})
		EventBus.show_notification.emit(
			"Locked — requires: %s" % rdef.get("name", req), "warning", 2.5)
		return

	if hand_craftable and _crafting_system:
		var count: int = 1
		if Input.is_key_pressed(KEY_CTRL):
			count = maxi(1, _crafting_system.max_craftable_count(bid))
		elif Input.is_key_pressed(KEY_SHIFT):
			var max_avail: int = _crafting_system.max_craftable_count(bid)
			count = mini(5, maxi(1, max_avail))
		_crafting_system.player_craft(bid, count)
	elif not hand_craftable:
		EventBus.show_notification.emit(
			"Cannot hand-craft. Requires: %s" % _craft_in, "warning", 2.0)

	_refresh_build_grid()
	_refresh_inventory_grid()

func _on_open_building_ui(_tile_pos: Vector2i) -> void:
	pass

# ─────────────────────────────────────────────
# DRAG-AND-DROP
# ─────────────────────────────────────────────

func _get_drag_data_inv(item_id: String, control: Control) -> Variant:
	if item_id.is_empty():
		return null
	var def: Dictionary = GameData.get_item(item_id)
	var slot_tex: Texture2D = GameData.load_texture(
		def.get("icon", ""), def.get("icon_fallback", ""))
	var drag_preview := TextureRect.new()
	drag_preview.texture = slot_tex
	drag_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	drag_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	drag_preview.custom_minimum_size = Vector2(44, 44)
	drag_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.set_drag_preview(drag_preview)
	return {"type": "inv_item", "item_id": item_id}

# ─────────────────────────────────────────────
# TOOLTIP
# ─────────────────────────────────────────────

func _show_item_tooltip(item_id: String, count: int, anchor: Control) -> void:
	if item_id.is_empty() or _tooltip_panel == null:
		return
	var def: Dictionary = GameData.get_item(item_id)
	if def.is_empty():
		def = GameData.get_building(item_id)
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

func _short_name(n: String) -> String:
	if n.length() <= 8:
		return n
	return n.substr(0, 7) + "…"

func _fmt_count(n: int) -> String:
	if n >= 1000:
		return "%dk" % (n / 1000)
	return str(n)
