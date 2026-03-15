## BuildingUI.gd – Complete rewrite using scene-defined nodes
class_name BuildingUI
extends Control

const SLOT_SIZE  := 32
const SLOT_GAP   := 3
const INV_COLS   := 10

const C_BG         := Color(0.09, 0.09, 0.11, 0.97)
const C_PANEL      := Color(0.13, 0.13, 0.17, 1.00)
const C_BORDER     := Color(0.28, 0.28, 0.38, 1.00)
const C_SLOT_BG    := Color(0.07, 0.07, 0.10, 1.00)
const C_SLOT_HOVER := Color(0.20, 0.20, 0.30, 1.00)
const C_TEXT       := Color(0.92, 0.92, 0.95, 1.00)
const C_DIM        := Color(0.52, 0.52, 0.57, 1.00)
const C_ACCENT     := Color(0.95, 0.75, 0.10, 1.00)
const C_GREEN      := Color(0.20, 0.85, 0.40, 1.00)
const C_FUEL_BG    := Color(0.14, 0.09, 0.04, 1.00)
const C_ORE_BG     := Color(0.05, 0.09, 0.14, 1.00)
const C_OUT_BG     := Color(0.05, 0.12, 0.07, 1.00)
const C_CELL_BG    := Color(0.08, 0.14, 0.10, 1.00)

const REFRESH_INTERVAL := 0.1

# ── Scene refs ──
@onready var _overlay: ColorRect            = $Overlay
@onready var _window: PanelContainer        = $WindowPanel
@onready var _title_label: Label            = $WindowPanel/RootVBox/Header/TitleLabel
@onready var _close_btn: Button             = $WindowPanel/RootVBox/Header/CloseBtn
@onready var _top_hbox: HBoxContainer       = $WindowPanel/RootVBox/TopHBox
@onready var _cell_grid: GridContainer      = $WindowPanel/RootVBox/TopHBox/CellGrid
@onready var _fuel_section: VBoxContainer   = $WindowPanel/RootVBox/TopHBox/FuelSection
@onready var _fuel_grid: GridContainer      = $WindowPanel/RootVBox/TopHBox/FuelSection/FuelGrid
@onready var _recipe_section: VBoxContainer = $WindowPanel/RootVBox/TopHBox/RecipeSection
@onready var _recipe_btn: Button            = $WindowPanel/RootVBox/TopHBox/RecipeSection/RecipeBtn
@onready var _recipe_icon: TextureRect      = $WindowPanel/RootVBox/TopHBox/RecipeSection/RecipeIcon
@onready var _recipe_name: Label            = $WindowPanel/RootVBox/TopHBox/RecipeSection/RecipeNameLabel
@onready var _craft_progress: ProgressBar   = $WindowPanel/RootVBox/CraftProgress
@onready var _bottom_hbox: HBoxContainer    = $WindowPanel/RootVBox/BottomHBox
@onready var _input_grid: GridContainer     = $WindowPanel/RootVBox/BottomHBox/InputGrid
@onready var _output_grid: GridContainer    = $WindowPanel/RootVBox/BottomHBox/OutputGrid
@onready var _storage_section: VBoxContainer = $WindowPanel/RootVBox/StorageSection
@onready var _storage_grid: GridContainer   = $WindowPanel/RootVBox/StorageSection/StorageScroll/StorageGrid
@onready var _player_inv_section: VBoxContainer = $WindowPanel/RootVBox/PlayerInvSection
@onready var _player_inv_grid: GridContainer = $WindowPanel/RootVBox/PlayerInvSection/PlayerInvGrid
@onready var _recipe_popup: PanelContainer  = $RecipePopup
@onready var _recipe_grid: GridContainer    = $RecipePopup/PopupVBox/PopupScroll/RecipeGrid
@onready var _popup_close_btn: Button       = $RecipePopup/PopupVBox/PopupHeader/PopupCloseBtn

# ── State ──
var _player: Player = null
var _chunk_manager: ChunkManager = null
var _bstate: Dictionary = {}
var _chunk: Chunk = null
var _bdef: Dictionary = {}
var _building_id: String = ""
var _refresh_timer: float = 0.0
var _slot_bg_tex: Texture2D = null

var _dragging_window: bool = false
var _drag_offset: Vector2 = Vector2.ZERO

var _drone_pick_mode: bool = false
var _drone_pick_source_bstate: Dictionary = {}
var _drone_pick_source_chunk: Chunk = null

func _ready() -> void:
	_slot_bg_tex = load("res://assets/hotbar/button.png") as Texture2D
	_close_btn.pressed.connect(_close)
	_popup_close_btn.pressed.connect(func(): _recipe_popup.hide())
	_recipe_btn.pressed.connect(_on_recipe_btn_pressed)
	_overlay.visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var header := $WindowPanel/RootVBox/Header as HBoxContainer
	header.gui_input.connect(_on_header_gui_input)

	_setup_grid_drop_targets()

	hide()
	EventBus.open_building_ui.connect(_on_open_building_ui)
	EventBus.close_building_ui.connect(_close)

func _setup_grid_drop_targets() -> void:
	var grids: Array[Control] = [_input_grid, _cell_grid, _storage_grid, _bottom_hbox]
	for grid in grids:
		if grid == null:
			continue
		grid.set_drag_forwarding(
			func(_pos: Vector2) -> Variant: return null,
			func(_pos: Vector2, data: Variant) -> bool: return _can_drop_inv_item(data),
			func(_pos: Vector2, data: Variant) -> void: _drop_inv_item_to_building(data)
		)

func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_timer += delta
	if _refresh_timer >= REFRESH_INTERVAL:
		_refresh_timer = 0.0
		GameData.sim_mutex.lock()
		_refresh_all()
		GameData.sim_mutex.unlock()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		if _recipe_popup.visible:
			_recipe_popup.hide()
		else:
			_close()
		get_viewport().set_input_as_handled()

func set_references(player: Player, cm: ChunkManager) -> void:
	_player = player
	_chunk_manager = cm

# ── Drag ──
func _on_header_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging_window = true
				_drag_offset = _window.global_position - mb.global_position
			else:
				_dragging_window = false
	elif event is InputEventMouseMotion and _dragging_window:
		var mm := event as InputEventMouseMotion
		_window.global_position = mm.global_position + _drag_offset

# ── Open / Close ──
func _on_open_building_ui(tile_pos: Vector2i) -> void:
	if _drone_pick_mode:
		_drone_pick_mode = false
		if not _drone_pick_source_bstate.is_empty() and _drone_pick_source_chunk != null:
			_drone_pick_source_bstate["drone_target"] = {"x": tile_pos.x, "y": tile_pos.y}
			_drone_pick_source_chunk.is_dirty = true
			EventBus.show_notification.emit("Drone target set to (%d, %d)" % [tile_pos.x, tile_pos.y], "success", 2.0)
		return
	if _chunk_manager == null or _player == null:
		return
	var chunk := _chunk_manager.get_chunk_at_world(tile_pos.x, tile_pos.y)
	if chunk == null:
		return
	var local := chunk.world_to_local(tile_pos.x, tile_pos.y)
	var bstate: Dictionary = chunk.get_building_at(local.x, local.y)
	if bstate.is_empty():
		return

	_bstate = bstate
	_chunk = chunk
	_building_id = bstate.get("building_id", "")
	_bdef = GameData.get_building(_building_id)
	_configure_layout()
	_refresh_all()
	_refresh_timer = 0.0
	show()
	_open_inventory()

func _open_inventory() -> void:
	var inv_ui = get_parent().get_node_or_null("InventoryUI")
	if inv_ui and inv_ui.has_method("open") and not inv_ui.visible:
		inv_ui.open()

func is_open() -> bool:
	return visible and not _bstate.is_empty()

func receive_item(item_id: String, amount: int) -> void:
	if not is_open() or _player == null:
		return
	GameData.sim_mutex.lock()
	_transfer_to_building(item_id, amount)
	_refresh_all()
	GameData.sim_mutex.unlock()

func auto_fill_inputs_from_player() -> void:
	if not is_open() or _player == null:
		return
	GameData.sim_mutex.lock()
	_auto_fill_inputs()
	_refresh_all()
	GameData.sim_mutex.unlock()

func _close() -> void:
	if not visible:
		return
	_bstate = {}
	_chunk = null
	_building_id = ""
	_recipe_popup.hide()
	hide()

# ── Layout configuration ──
func _configure_layout() -> void:
	_title_label.text = _bdef.get("name", _building_id)

	var is_chest: bool = _bdef.has("storage_slots")
	var is_cell_powered: bool = _bdef.get("cell_powered", false)
	var uses_fuel: bool = _bdef.get("uses_fuel", false)
	var has_craft_type: bool = _bdef.has("craft_type")
	var is_charger: bool = _bdef.get("is_charger", false)

	_top_hbox.visible = not is_chest
	_cell_grid.visible = is_cell_powered and not is_chest
	_fuel_section.visible = uses_fuel and not is_cell_powered and not is_chest
	_recipe_section.visible = (has_craft_type or is_charger) and not is_chest
	_craft_progress.visible = not is_chest
	_bottom_hbox.visible = not is_chest
	_storage_section.visible = is_chest
	_player_inv_section.visible = false

	if has_craft_type:
		_recipe_btn.text = "Select Recipe"
	elif is_charger:
		_recipe_btn.visible = false

	var input_count: int = _bdef.get("input_slots", 0)
	var output_count: int = _bdef.get("output_slots", 0)
	if input_count > 4:
		_input_grid.columns = mini(input_count, 6)
	else:
		_input_grid.columns = maxi(input_count, 1)
	if output_count > 3:
		_output_grid.columns = mini(output_count, 4)
	else:
		_output_grid.columns = maxi(output_count, 1)

# ── Full refresh ──
func _refresh_all() -> void:
	if _bstate.is_empty():
		return
	if _bdef.has("storage_slots"):
		_refresh_chest()
	else:
		_refresh_cells()
		_refresh_inputs()
		_refresh_outputs()
		_refresh_progress()
		_refresh_recipe_display()
		if _bdef.get("uses_fuel", false) and not _bdef.get("cell_powered", false):
			_refresh_fuel()

# ── Cell grid ──
func _refresh_cells() -> void:
	if not _cell_grid.visible:
		return
	for c in _cell_grid.get_children():
		c.queue_free()

	var cell_count: int = _bdef.get("cell_slots", _bdef.get("input_slots", 1))
	var cells: Array = _bstate.get("inventory_cells", [])

	for i in cell_count:
		var cell_data = cells[i] if i < cells.size() else null
		var slot := _make_cell_slot(cell_data, i)
		_cell_grid.add_child(slot)

func _make_cell_slot(cell_data, slot_idx: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE + 6)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	panel.add_child(vb)

	var btn := _make_empty_slot(C_CELL_BG)
	btn.pressed.connect(func(): _on_cell_slot_clicked(slot_idx))
	_make_cell_drop_target(btn, slot_idx)
	vb.add_child(btn)

	var charge_bar := ProgressBar.new()
	charge_bar.custom_minimum_size = Vector2(SLOT_SIZE, 4)
	charge_bar.min_value = 0.0
	charge_bar.max_value = 1.0
	charge_bar.show_percentage = false

	if cell_data is Dictionary:
		var item_id: String = cell_data.get("item_id", "")
		var cur: float = cell_data.get("current_energy", 0.0)
		var cap: float = cell_data.get("max_energy", 1.0)
		charge_bar.value = cur / cap if cap > 0 else 0.0

		if not item_id.is_empty():
			var idef: Dictionary = GameData.get_item(item_id)
			var tex: Texture2D = GameData.load_texture(idef.get("icon", ""), idef.get("icon_fallback", ""))
			if tex:
				var tr := TextureRect.new()
				tr.texture = tex
				tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
				tr.set_anchors_preset(Control.PRESET_FULL_RECT)
				btn.add_child(tr)
	else:
		charge_bar.value = 0.0

	vb.add_child(charge_bar)
	return panel

# ── Fuel section ──
func _refresh_fuel() -> void:
	if not _fuel_section.visible:
		return
	for c in _fuel_grid.get_children():
		c.queue_free()

	var inv_in: Dictionary = _bstate.get("inventory_in", {})
	var fuel_id: String = ""
	var fuel_count: int = 0
	for iid: String in inv_in:
		var idef: Dictionary = GameData.get_item(iid)
		if idef.get("fuel_value", 0.0) > 0.0:
			fuel_id = iid
			fuel_count = inv_in[iid]
			break

	var btn := _make_filled_slot({"item_id": fuel_id, "count": fuel_count} if fuel_count > 0 else {}, C_FUEL_BG)
	if fuel_count > 0:
		btn.pressed.connect(func(): _on_building_slot_clicked("fuel"))
	_fuel_grid.add_child(btn)

# ── Input grid ──
func _refresh_inputs() -> void:
	for c in _input_grid.get_children():
		c.queue_free()

	var input_count: int = _bdef.get("input_slots", 0)
	var inv_in: Dictionary = _bstate.get("inventory_in", {})
	var uses_fuel: bool = _bdef.get("uses_fuel", false)

	var items: Array[Dictionary] = []
	for iid: String in inv_in:
		var idef: Dictionary = GameData.get_item(iid)
		if uses_fuel and idef.get("fuel_value", 0.0) > 0.0:
			continue
		items.append({"item_id": iid, "count": inv_in[iid]})

	for i in maxi(input_count, 1):
		var data: Dictionary = items[i] if i < items.size() else {}
		var btn := _make_filled_slot(data, C_ORE_BG)
		if not data.is_empty():
			var iid: String = data["item_id"]
			btn.pressed.connect(func(): _on_building_slot_clicked("input"))
		_make_drop_target(btn)
		_input_grid.add_child(btn)

# ── Output grid ──
func _refresh_outputs() -> void:
	for c in _output_grid.get_children():
		c.queue_free()

	var output_count: int = _bdef.get("output_slots", 0)
	var inv_out: Dictionary = _bstate.get("inventory_out", {})

	var items: Array[Dictionary] = []
	for iid: String in inv_out:
		items.append({"item_id": iid, "count": inv_out[iid]})

	for i in maxi(output_count, 1):
		var data: Dictionary = items[i] if i < items.size() else {}
		var btn := _make_filled_slot(data, C_OUT_BG)
		if not data.is_empty():
			var iid: String = data["item_id"]
			btn.pressed.connect(func(): _on_building_slot_clicked("output"))
		_output_grid.add_child(btn)

# ── Progress ──
func _refresh_progress() -> void:
	var prog: float = _bstate.get("smelt_progress", _bstate.get("craft_progress", 0.0))
	_craft_progress.value = prog * 100.0

# ── Recipe display ──
func _refresh_recipe_display() -> void:
	if not _recipe_section.visible:
		return

	var recipe_id: String = _bstate.get("recipe_id", "")
	if recipe_id.is_empty():
		if _bdef.has("smelting_speed"):
			var inv_in: Dictionary = _bstate.get("inventory_in", {})
			for iid: String in inv_in:
				var idef: Dictionary = GameData.get_item(iid)
				if idef.has("smelts_into"):
					recipe_id = idef["smelts_into"]
					break
	if recipe_id.is_empty():
		_recipe_name.text = "No Recipe"
		_recipe_icon.texture = null
		return

	var idef: Dictionary = GameData.get_item(recipe_id)
	_recipe_name.text = idef.get("name", recipe_id)
	_recipe_icon.texture = GameData.load_texture(idef.get("icon", ""), idef.get("icon_fallback", ""))

# ── Chest ──
func _refresh_chest() -> void:
	for c in _storage_grid.get_children():
		c.queue_free()

	var storage: Dictionary = _bstate.get("storage", {})
	var slots: int = _bdef.get("storage_slots", 16)

	var items: Array[Dictionary] = []
	for iid: String in storage:
		items.append({"item_id": iid, "count": storage[iid]})

	for i in slots:
		var data: Dictionary = items[i] if i < items.size() else {}
		var btn := _make_filled_slot(data, C_SLOT_BG)
		if not data.is_empty():
			var iid: String = data["item_id"]
			var cnt: int = data["count"]
			btn.pressed.connect(func(): _on_chest_slot_clicked(iid, cnt))
		_storage_grid.add_child(btn)

# ── Player inventory ──
func _refresh_player_inv() -> void:
	if _player == null:
		return
	for c in _player_inv_grid.get_children():
		c.queue_free()

	var inv: Dictionary = _player.inventory
	var items: Array[Dictionary] = []
	for iid: String in inv:
		if inv[iid] > 0:
			items.append({"item_id": iid, "count": inv[iid]})

	var show_count: int = maxi(items.size() + 2, 10)
	show_count = mini(show_count, _player.max_inventory_slots)

	for i in show_count:
		var data: Dictionary = items[i] if i < items.size() else {}
		var btn := _make_filled_slot(data, C_SLOT_BG)
		if not data.is_empty():
			var iid: String = data["item_id"]
			var cnt: int = data["count"]
			btn.pressed.connect(func(): _on_player_slot_clicked(iid, cnt))
			var _iid_cap: String = iid
			btn.set_drag_forwarding(
				func(_p: Vector2) -> Variant:
					return {"type": "inv_item", "item_id": _iid_cap},
				func(_p: Vector2, _d: Variant) -> bool: return false,
				func(_p: Vector2, _d: Variant) -> void: pass
			)
		_player_inv_grid.add_child(btn)

# ═══════════════════════════════════════
# INTERACTIONS
# ═══════════════════════════════════════

func _on_cell_slot_clicked(slot_idx: int) -> void:
	if _bstate.is_empty() or _player == null:
		return
	GameData.sim_mutex.lock()
	var cells: Array = _bstate.get("inventory_cells", [])
	if slot_idx >= cells.size():
		GameData.sim_mutex.unlock()
		return
	var cell = cells[slot_idx]
	if cell == null or not (cell is Dictionary):
		GameData.sim_mutex.unlock()
		return
	var item_id: String = cell.get("item_id", "")
	if item_id.is_empty():
		GameData.sim_mutex.unlock()
		return
	_player.add_to_inventory(item_id, 1)
	cells[slot_idx] = null
	_bstate["inventory_cells"] = cells
	if _chunk:
		_chunk.is_dirty = true
	_refresh_all()
	GameData.sim_mutex.unlock()

func _on_building_slot_clicked(slot_type: String) -> void:
	if _bstate.is_empty() or _player == null:
		return
	GameData.sim_mutex.lock()
	var take_all: bool = Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL)

	var item_id: String = ""
	var available: int = 0

	match slot_type:
		"fuel":
			var inv_in: Dictionary = _bstate.get("inventory_in", {})
			for iid: String in inv_in:
				var idef: Dictionary = GameData.get_item(iid)
				if idef.get("fuel_value", 0.0) > 0.0:
					item_id = iid
					available = inv_in[iid]
					break
		"input":
			var inv_in: Dictionary = _bstate.get("inventory_in", {})
			for iid: String in inv_in:
				var idef: Dictionary = GameData.get_item(iid)
				if idef.get("fuel_value", 0.0) <= 0.0:
					item_id = iid
					available = inv_in[iid]
					break
		"output":
			var inv_out: Dictionary = _bstate.get("inventory_out", {})
			if not inv_out.is_empty():
				item_id = inv_out.keys()[0]
				available = inv_out[item_id]

	if item_id.is_empty() or available <= 0:
		GameData.sim_mutex.unlock()
		return
	var to_take: int = available if take_all else 1
	_transfer_from_building(slot_type, item_id, to_take)
	GameData.sim_mutex.unlock()

func _on_chest_slot_clicked(item_id: String, count: int) -> void:
	if _bstate.is_empty() or _player == null:
		return
	GameData.sim_mutex.lock()
	var take_all: bool = Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL)
	var to_take: int = count if take_all else 1
	_transfer_from_building("chest", item_id, to_take)
	GameData.sim_mutex.unlock()

func _on_player_slot_clicked(item_id: String, _count: int) -> void:
	if _bstate.is_empty() or _player == null or item_id.is_empty():
		return
	var send_all: bool = Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL)
	var player_count: int = _player.inventory.get(item_id, 0)
	if player_count <= 0:
		return

	var ctrl_on_empty: bool = Input.is_key_pressed(KEY_CTRL) and not send_all
	if ctrl_on_empty:
		_auto_fill_inputs()
		return

	var to_send: int = player_count if send_all else 1
	_transfer_to_building(item_id, to_send)

func _auto_fill_inputs() -> void:
	var recipe_id: String = _bstate.get("recipe_id", "")
	if recipe_id.is_empty():
		return
	var recipe: Dictionary = GameData.get_any_recipe(recipe_id)
	if recipe.is_empty():
		return
	var inputs: Dictionary = recipe.get("inputs", {})
	for iid: String in inputs:
		var needed: int = inputs[iid]
		var have: int = _player.inventory.get(iid, 0)
		if have > 0:
			_transfer_to_building(iid, mini(have, needed * 5))

# ═══════════════════════════════════════
# TRANSFER LOGIC
# ═══════════════════════════════════════

func _transfer_from_building(slot_type: String, item_id: String, amount: int) -> void:
	var taken: int = 0

	match slot_type:
		"chest":
			var storage: Dictionary = _bstate.get("storage", {})
			var avail: int = storage.get(item_id, 0)
			taken = mini(amount, avail)
			if taken > 0:
				storage[item_id] -= taken
				if storage[item_id] <= 0:
					storage.erase(item_id)
				_bstate["storage"] = storage

		"fuel", "input":
			var inv_in: Dictionary = _bstate.get("inventory_in", {})
			var avail: int = inv_in.get(item_id, 0)
			taken = mini(amount, avail)
			if taken > 0:
				inv_in[item_id] -= taken
				if inv_in[item_id] <= 0:
					inv_in.erase(item_id)
				_bstate["inventory_in"] = inv_in

		"output":
			var inv_out: Dictionary = _bstate.get("inventory_out", {})
			var avail: int = inv_out.get(item_id, 0)
			taken = mini(amount, avail)
			if taken > 0:
				inv_out[item_id] -= taken
				if inv_out[item_id] <= 0:
					inv_out.erase(item_id)
				_bstate["inventory_out"] = inv_out

	if taken > 0:
		_player.add_to_inventory(item_id, taken)
		if _chunk:
			_chunk.is_dirty = true
		_refresh_all()

func _transfer_to_building(item_id: String, amount: int) -> void:
	var player_has: int = _player.inventory.get(item_id, 0)
	var to_give: int = mini(amount, player_has)
	if to_give <= 0:
		return

	var actually_given: int = 0
	var item_def: Dictionary = GameData.get_item(item_id)
	var is_power_cell: bool = item_def.get("is_power_cell", false)

	if _bdef.has("storage_slots"):
		var storage: Dictionary = _bstate.get("storage", {})
		var slots: int = _bdef.get("storage_slots", 16)
		var existing: int = storage.get(item_id, 0)
		var has_slot: bool = existing > 0 or storage.size() < slots
		if not has_slot:
			EventBus.show_notification.emit("Chest is full!", "warning", 1.5)
			return
		var max_stack: int = item_def.get("stack_size", 50)
		var space: int = max_stack - existing
		actually_given = mini(to_give, space)
		if actually_given > 0:
			storage[item_id] = existing + actually_given
			_bstate["storage"] = storage

	elif is_power_cell and _bdef.get("cell_powered", false):
		var cell_count: int = _bdef.get("cell_slots", _bdef.get("input_slots", 1))
		var cells: Array = _bstate.get("inventory_cells", [])
		while cells.size() < cell_count:
			cells.append(null)
		var placed := false
		for i in cells.size():
			if cells[i] == null:
				var cap: float = item_def.get("cell_capacity", 50000.0)
				cells[i] = {"item_id": item_id, "current_energy": 0.0, "max_energy": cap}
				placed = true
				break
		if placed:
			actually_given = 1
			_bstate["inventory_cells"] = cells
		else:
			EventBus.show_notification.emit("No empty cell slots!", "warning", 1.5)
			return

	elif is_power_cell and _bdef.get("is_charger", false):
		var in_slots: Array = _bstate.get("inventory_in_cells", [])
		var max_slots: int = _bdef.get("input_slots", 2)
		while in_slots.size() < max_slots:
			in_slots.append(null)
		var placed := false
		for i in in_slots.size():
			if in_slots[i] == null:
				var cap: float = item_def.get("cell_capacity", 50000.0)
				in_slots[i] = {"item_id": item_id, "current_energy": 0.0, "max_energy": cap}
				placed = true
				break
		if placed:
			actually_given = 1
			_bstate["inventory_in_cells"] = in_slots
		else:
			EventBus.show_notification.emit("Charger input full!", "warning", 1.5)
			return

	else:
		var inv_in: Dictionary = _bstate.get("inventory_in", {})
		var input_slots: int = _bdef.get("input_slots", 2)
		var existing: int = inv_in.get(item_id, 0)
		var has_slot: bool = existing > 0 or inv_in.size() < input_slots
		if not has_slot:
			EventBus.show_notification.emit("Building input is full!", "warning", 1.5)
			return
		var max_stack: int = item_def.get("stack_size", 50)
		var space: int = max_stack - existing
		actually_given = mini(to_give, space)
		if actually_given > 0:
			inv_in[item_id] = existing + actually_given
			_bstate["inventory_in"] = inv_in

	if actually_given > 0:
		_player.remove_from_inventory(item_id, actually_given)
		if _chunk:
			_chunk.is_dirty = true
		_refresh_all()

# ── Recipe picker ──
func _on_recipe_btn_pressed() -> void:
	if not _bdef.has("craft_type"):
		return
	var craft_type: String = _bdef["craft_type"]
	var recipes: Array = GameData.get_recipes_for_building(craft_type)

	for c in _recipe_grid.get_children():
		c.queue_free()

	for rid in recipes:
		var idef: Dictionary = GameData.get_item(rid)
		var btn := _make_empty_slot(C_SLOT_BG)
		btn.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
		var tex: Texture2D = GameData.load_texture(idef.get("icon", ""), idef.get("icon_fallback", ""))
		if tex:
			var tr := TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tr.set_anchors_preset(Control.PRESET_FULL_RECT)
			btn.add_child(tr)
		btn.tooltip_text = idef.get("name", rid)
		var _rid: String = rid as String
		btn.pressed.connect(func(): _select_recipe(_rid))
		_recipe_grid.add_child(btn)

	_recipe_popup.visible = true

func _select_recipe(recipe_id: String) -> void:
	GameData.sim_mutex.lock()
	_bstate["recipe_id"] = recipe_id
	if _chunk:
		_chunk.is_dirty = true
	GameData.sim_mutex.unlock()
	_recipe_popup.hide()
	_refresh_all()

# ═══════════════════════════════════════
# SLOT HELPERS
# ═══════════════════════════════════════

func _make_empty_slot(bg: Color) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
	btn.flat = true
	btn.add_theme_stylebox_override("normal", _slot_style(bg, C_BORDER, 1))
	btn.add_theme_stylebox_override("hover",  _slot_style(C_SLOT_HOVER, C_ACCENT, 1))
	btn.add_theme_stylebox_override("pressed", _slot_style(C_SLOT_HOVER, C_ACCENT, 2))
	btn.add_theme_stylebox_override("focus", _slot_style(bg, C_BORDER, 1))
	if _slot_bg_tex:
		var bg_rect := TextureRect.new()
		bg_rect.texture = _slot_bg_tex
		bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg_rect.stretch_mode = TextureRect.STRETCH_SCALE
		bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		btn.add_child(bg_rect)
	return btn

func _make_filled_slot(data: Dictionary, bg: Color) -> Button:
	var btn := _make_empty_slot(bg)
	if data.is_empty() or data.get("item_id", "").is_empty() or data.get("count", 0) <= 0:
		return btn

	var item_id: String = data["item_id"]
	var count: int = data["count"]
	var idef: Dictionary = GameData.get_item(item_id)

	var tex: Texture2D = GameData.load_texture(idef.get("icon", ""), idef.get("icon_fallback", ""))
	if tex:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		btn.add_child(tr)

	if count > 1:
		var cnt_lbl := Label.new()
		cnt_lbl.text = str(count) if count < 1000 else "%dk" % (count / 1000)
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

	return btn

func _can_drop_inv_item(data: Variant) -> bool:
	return data is Dictionary and data.get("type", "") == "inv_item" and data.get("item_id", "") != ""

func _drop_inv_item_to_building(data: Variant) -> void:
	if not _can_drop_inv_item(data) or _player == null:
		return
	var item_id: String = data.get("item_id", "")
	var have: int = _player.inventory.get(item_id, 0)
	if have > 0:
		GameData.sim_mutex.lock()
		_transfer_to_building(item_id, have)
		GameData.sim_mutex.unlock()

func _make_drop_target(btn: Button) -> void:
	btn.set_drag_forwarding(
		func(_pos: Vector2) -> Variant: return null,
		func(_pos: Vector2, data: Variant) -> bool: return _can_drop_inv_item(data),
		func(_pos: Vector2, data: Variant) -> void: _drop_inv_item_to_building(data)
	)

func _drop_cell_to_slot(data: Variant, slot_idx: int) -> void:
	if not _can_drop_inv_item(data) or _player == null:
		return
	var item_id: String = data.get("item_id", "")
	var idef: Dictionary = GameData.get_item(item_id)
	if not idef.get("is_power_cell", false):
		return
	GameData.sim_mutex.lock()
	var cells: Array = _bstate.get("inventory_cells", [])
	var cell_count: int = _bdef.get("cell_slots", _bdef.get("input_slots", 1))
	while cells.size() < cell_count:
		cells.append(null)
	if slot_idx >= cells.size() or cells[slot_idx] != null:
		GameData.sim_mutex.unlock()
		return
	var have: int = _player.inventory.get(item_id, 0)
	if have <= 0:
		GameData.sim_mutex.unlock()
		return
	var cap: float = idef.get("cell_capacity", 50000.0)
	cells[slot_idx] = {"item_id": item_id, "current_energy": 0.0, "max_energy": cap}
	_bstate["inventory_cells"] = cells
	_player.remove_from_inventory(item_id, 1)
	if _chunk:
		_chunk.is_dirty = true
	_refresh_all()
	GameData.sim_mutex.unlock()

func _make_cell_drop_target(btn: Button, slot_idx: int) -> void:
	btn.set_drag_forwarding(
		func(_pos: Vector2) -> Variant: return null,
		func(_pos: Vector2, data: Variant) -> bool: return _can_drop_inv_item(data),
		func(_pos: Vector2, data: Variant) -> void: _drop_cell_to_slot(data, slot_idx)
	)

func _slot_style(bg: Color, border: Color, bw: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(3)
	return s
