## BuildingUI.gd
## ============================================================
## BUILDING INTERACTION UI
## ============================================================
## Floating panel that opens when a building is left-clicked.
## Shows the building's internal state and lets the player
## transfer items to/from their inventory.
##
## SUPPORTED BUILDING TYPES:
##   chest_*    — Storage grid (N slots from GameData)
##   *smelter   — Fuel slot + ore slot + output slot + progress
##   Other      — Generic input/output view
##
## INTERACTIONS:
##   Click building slot      → take 1 item to player inventory
##   Shift+click building slot→ take all items to player
##   Click player inv slot    → send 1 item to building
##   Shift+click player slot  → send all items to building
##   ESC / close btn          → close panel
## ============================================================

class_name BuildingUI
extends Control

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const SLOT_SIZE  := 56
const SLOT_GAP   := 3
const INV_COLS   := 8    ## Columns in compact player inventory

## Colors (match InventoryUI palette)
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

const REFRESH_INTERVAL := 0.4   ## Seconds between auto-refresh

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

var _player: Player = null
var _chunk_manager: ChunkManager = null

## Live reference to the building's state dict inside the chunk.
## Direct modifications here are reflected in the simulation.
var _bstate: Dictionary = {}
var _chunk: Chunk = null
var _bdef: Dictionary = {}
var _building_id: String = ""
var _building_type: String = ""   ## "chest" | "smelter" | "generic"

var _refresh_timer: float = 0.0

# ─────────────────────────────────────────────
# NODE REFERENCES
# ─────────────────────────────────────────────

## Frame (built once)
var _title_label: Label = null
var _building_section: MarginContainer = null
var _player_inv_grid: GridContainer = null

## Building-type-specific nodes (rebuilt on open)
var _chest_grid: GridContainer = null

var _fuel_btn: Button = null
var _ore_btn: Button = null
var _out_btn: Button = null
var _smelt_bar: ProgressBar = null
var _fuel_bar: ProgressBar = null
var _status_label: Label = null

## Cell-powered building extras
var _cell_btn: Button = null
var _battery_bar: ProgressBar = null

## Charger-building extras
var _charge_prog_bar: ProgressBar = null
var _power_out_label: Label = null

## Drone-transport extras
var _drone_battery_bar: ProgressBar = null
var _drone_status_label: Label = null
var _drone_target_label: Label = null
## True while waiting for player to click a building to set as drone target
var _drone_pick_mode: bool = false
var _drone_pick_source_bstate: Dictionary = {}
var _drone_pick_source_chunk: Chunk = null

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE   ## Pass-through for background area
	_build_frame()
	hide()
	EventBus.open_building_ui.connect(_on_open_building_ui)
	EventBus.close_building_ui.connect(_close)

func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_timer += delta
	if _refresh_timer >= REFRESH_INTERVAL:
		_refresh_timer = 0.0
		_refresh_all()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()

## Called by Game._wire_ui() after systems are ready
func set_references(player: Player, cm: ChunkManager) -> void:
	_player = player
	_chunk_manager = cm

# ─────────────────────────────────────────────
# OPEN / CLOSE
# ─────────────────────────────────────────────

func _on_open_building_ui(tile_pos: Vector2i) -> void:
	## Intercept click for drone target pick mode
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

	_rebuild_building_section()
	_refresh_all()
	_refresh_timer = 0.0
	show()
	EventBus.ui_blocking_input.emit(true)

func _close() -> void:
	if not visible:
		return
	_bstate = {}
	_chunk = null
	_building_id = ""
	hide()
	EventBus.ui_blocking_input.emit(false)

# ─────────────────────────────────────────────
# FRAME CONSTRUCTION  (called once in _ready)
# ─────────────────────────────────────────────

func _build_frame() -> void:
	## Dark click-through overlay
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.50)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	## Centered container
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	## Main panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var ps := StyleBoxFlat.new()
	ps.bg_color = C_BG
	ps.border_color = C_BORDER
	ps.set_border_width_all(2)
	ps.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", ps)
	center.add_child(panel)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 0)
	panel.add_child(root_vb)

	## ── Header ──
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	var hm := MarginContainer.new()
	hm.add_theme_constant_override("margin_left",   12)
	hm.add_theme_constant_override("margin_right",  8)
	hm.add_theme_constant_override("margin_top",    8)
	hm.add_theme_constant_override("margin_bottom", 8)
	hm.add_child(header)
	root_vb.add_child(hm)

	_title_label = Label.new()
	_title_label.text = "Building"
	_title_label.add_theme_color_override("font_color", C_TEXT)
	_title_label.add_theme_font_size_override("font_size", 14)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.flat = true
	close_btn.add_theme_color_override("font_color", C_DIM)
	close_btn.add_theme_font_size_override("font_size", 13)
	close_btn.custom_minimum_size = Vector2(28, 28)
	close_btn.pressed.connect(_close)
	header.add_child(close_btn)

	root_vb.add_child(_make_separator())

	## ── Building-specific section (rebuilt on open) ──
	_building_section = MarginContainer.new()
	_building_section.add_theme_constant_override("margin_left",   10)
	_building_section.add_theme_constant_override("margin_right",  10)
	_building_section.add_theme_constant_override("margin_top",    8)
	_building_section.add_theme_constant_override("margin_bottom", 8)
	root_vb.add_child(_building_section)

	root_vb.add_child(_make_separator())

	## ── Player inventory section ──
	var inv_section := MarginContainer.new()
	inv_section.add_theme_constant_override("margin_left",   10)
	inv_section.add_theme_constant_override("margin_right",  10)
	inv_section.add_theme_constant_override("margin_top",    8)
	inv_section.add_theme_constant_override("margin_bottom", 10)
	root_vb.add_child(inv_section)

	var inv_vb := VBoxContainer.new()
	inv_vb.add_theme_constant_override("separation", 4)
	inv_section.add_child(inv_vb)

	var inv_lbl := Label.new()
	inv_lbl.text = "Inventory  (click=1  ·  Shift/Ctrl=all  ·  drag to input slot)"
	inv_lbl.add_theme_color_override("font_color", C_DIM)
	inv_lbl.add_theme_font_size_override("font_size", 10)
	inv_vb.add_child(inv_lbl)

	_player_inv_grid = GridContainer.new()
	_player_inv_grid.columns = INV_COLS
	_player_inv_grid.add_theme_constant_override("h_separation", SLOT_GAP)
	_player_inv_grid.add_theme_constant_override("v_separation", SLOT_GAP)
	inv_vb.add_child(_player_inv_grid)

# ─────────────────────────────────────────────
# BUILDING SECTION (rebuilt per building type)
# ─────────────────────────────────────────────

func _rebuild_building_section() -> void:
	## Clear old contents
	for child in _building_section.get_children():
		child.queue_free()
	_chest_grid = null
	_fuel_btn = null
	_ore_btn = null
	_out_btn = null
	_smelt_bar = null
	_fuel_bar = null
	_status_label = null
	_cell_btn = null
	_battery_bar = null
	_charge_prog_bar = null
	_power_out_label = null
	_drone_battery_bar = null
	_drone_status_label = null
	_drone_target_label = null

	_title_label.text = _bdef.get("name", _building_id)

	## Detect type
	if _bdef.has("storage_slots"):
		_building_type = "chest"
		_build_chest_section()
	elif _bdef.get("is_charger", false):
		_building_type = "charger"
		_build_charger_section()
	elif _bdef.has("smelting_speed"):
		_building_type = "smelter"
		_build_smelter_section()
	else:
		_building_type = "generic"
		_build_generic_section()

## ── Chest ──────────────────────────────────────────────────

func _build_chest_section() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_building_section.add_child(vb)

	var hb := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = "Storage"
	lbl.add_theme_color_override("font_color", C_DIM)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(lbl)

	var hint := Label.new()
	hint.text = "click=take 1 · shift=take all"
	hint.add_theme_color_override("font_color", Color(C_DIM, 0.6))
	hint.add_theme_font_size_override("font_size", 9)
	hb.add_child(hint)
	vb.add_child(hb)

	var slots: int = _bdef.get("storage_slots", 16)
	_chest_grid = GridContainer.new()
	_chest_grid.columns = mini(slots, 8)
	_chest_grid.add_theme_constant_override("h_separation", SLOT_GAP)
	_chest_grid.add_theme_constant_override("v_separation", SLOT_GAP)
	vb.add_child(_chest_grid)

## ── Smelter ────────────────────────────────────────────────

func _build_smelter_section() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_building_section.add_child(vb)

	var uses_fuel: bool = _bdef.get("uses_fuel", false)

	## Slots row
	var slots_hb := HBoxContainer.new()
	slots_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	slots_hb.add_theme_constant_override("separation", 16)
	vb.add_child(slots_hb)

	## Fuel slot (only for fuel-burning smelters)
	if uses_fuel:
		var fvb := VBoxContainer.new()
		fvb.add_theme_constant_override("separation", 3)
		slots_hb.add_child(fvb)
		var fl := Label.new()
		fl.text = "Fuel"
		fl.add_theme_color_override("font_color", C_ACCENT)
		fl.add_theme_font_size_override("font_size", 10)
		fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fvb.add_child(fl)
		_fuel_btn = _make_empty_slot(C_FUEL_BG)
		_fuel_btn.pressed.connect(func() -> void: _on_building_slot_clicked("fuel", Input.is_key_pressed(KEY_SHIFT)))
		fvb.add_child(_fuel_btn)

	## Ore / input slot
	var ovb := VBoxContainer.new()
	ovb.add_theme_constant_override("separation", 3)
	slots_hb.add_child(ovb)
	var ol := Label.new()
	ol.text = "Input"
	ol.add_theme_color_override("font_color", C_DIM)
	ol.add_theme_font_size_override("font_size", 10)
	ol.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ovb.add_child(ol)
	_ore_btn = _make_empty_slot(C_ORE_BG)
	_ore_btn.pressed.connect(func() -> void: _on_building_slot_clicked("ore", Input.is_key_pressed(KEY_SHIFT)))
	_make_drop_target(_ore_btn)
	ovb.add_child(_ore_btn)

	## Arrow
	var arrow := Label.new()
	arrow.text = "→"
	arrow.add_theme_font_size_override("font_size", 20)
	arrow.add_theme_color_override("font_color", C_DIM)
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	arrow.custom_minimum_size = Vector2(20, SLOT_SIZE + 18)
	slots_hb.add_child(arrow)

	## Output slot
	var outvb := VBoxContainer.new()
	outvb.add_theme_constant_override("separation", 3)
	slots_hb.add_child(outvb)
	var outl := Label.new()
	outl.text = "Output"
	outl.add_theme_color_override("font_color", C_GREEN)
	outl.add_theme_font_size_override("font_size", 10)
	outl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outvb.add_child(outl)
	_out_btn = _make_empty_slot(C_OUT_BG)
	_out_btn.pressed.connect(func() -> void: _on_building_slot_clicked("output", Input.is_key_pressed(KEY_SHIFT)))
	outvb.add_child(_out_btn)

	## Progress bars
	var bars_vb := VBoxContainer.new()
	bars_vb.add_theme_constant_override("separation", 5)
	vb.add_child(bars_vb)

	if uses_fuel:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		bars_vb.add_child(row)
		var lbl := Label.new()
		lbl.text = "Fuel  "
		lbl.add_theme_color_override("font_color", C_ACCENT)
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.custom_minimum_size = Vector2(48, 0)
		row.add_child(lbl)
		_fuel_bar = ProgressBar.new()
		_fuel_bar.min_value = 0.0
		_fuel_bar.max_value = 8_000_000.0
		_fuel_bar.value = 0.0
		_fuel_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_fuel_bar.custom_minimum_size = Vector2(0, 14)
		_fuel_bar.show_percentage = false
		row.add_child(_fuel_bar)

	var prog_row := HBoxContainer.new()
	prog_row.add_theme_constant_override("separation", 6)
	bars_vb.add_child(prog_row)
	var prog_lbl := Label.new()
	prog_lbl.text = "Progress"
	prog_lbl.add_theme_color_override("font_color", C_DIM)
	prog_lbl.add_theme_font_size_override("font_size", 10)
	prog_lbl.custom_minimum_size = Vector2(48, 0)
	prog_row.add_child(prog_lbl)
	_smelt_bar = ProgressBar.new()
	_smelt_bar.min_value = 0.0
	_smelt_bar.max_value = 1.0
	_smelt_bar.value = 0.0
	_smelt_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_smelt_bar.custom_minimum_size = Vector2(0, 14)
	_smelt_bar.show_percentage = false
	prog_row.add_child(_smelt_bar)

	_status_label = Label.new()
	_status_label.text = "Idle"
	_status_label.add_theme_color_override("font_color", C_DIM)
	_status_label.add_theme_font_size_override("font_size", 10)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_status_label)

	if _bdef.get("drone_count", 0) > 0:
		vb.add_child(_make_separator())
		_build_drone_section(vb)

## ── Charger ──────────────────────────────────────────────────────────

func _build_charger_section() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_building_section.add_child(vb)

	## Power output label
	_power_out_label = Label.new()
	_power_out_label.add_theme_color_override("font_color", C_ACCENT)
	_power_out_label.add_theme_font_size_override("font_size", 11)
	_power_out_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_power_out_label)

	## Slots row: input -> arrow -> output
	var slots_hb := HBoxContainer.new()
	slots_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	slots_hb.add_theme_constant_override("separation", 16)
	vb.add_child(slots_hb)

	var invb := VBoxContainer.new()
	invb.add_theme_constant_override("separation", 3)
	slots_hb.add_child(invb)
	var il := Label.new()
	il.text = "Empty Cells"
	il.add_theme_color_override("font_color", C_DIM)
	il.add_theme_font_size_override("font_size", 10)
	il.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	invb.add_child(il)
	_ore_btn = _make_empty_slot(C_ORE_BG)
	_ore_btn.pressed.connect(func() -> void: _on_building_slot_clicked("ore", Input.is_key_pressed(KEY_SHIFT)))
	_make_drop_target(_ore_btn)
	invb.add_child(_ore_btn)

	var arrow := Label.new()
	arrow.text = "→"
	arrow.add_theme_font_size_override("font_size", 20)
	arrow.add_theme_color_override("font_color", C_DIM)
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	arrow.custom_minimum_size = Vector2(20, SLOT_SIZE + 18)
	slots_hb.add_child(arrow)

	var outvb := VBoxContainer.new()
	outvb.add_theme_constant_override("separation", 3)
	slots_hb.add_child(outvb)
	var outl := Label.new()
	outl.text = "Charged Cells"
	outl.add_theme_color_override("font_color", C_GREEN)
	outl.add_theme_font_size_override("font_size", 10)
	outl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outvb.add_child(outl)
	_out_btn = _make_empty_slot(C_OUT_BG)
	_out_btn.pressed.connect(func() -> void: _on_building_slot_clicked("output", Input.is_key_pressed(KEY_SHIFT)))
	outvb.add_child(_out_btn)

	## Charge progress bar
	var prog_row := HBoxContainer.new()
	prog_row.add_theme_constant_override("separation", 6)
	vb.add_child(prog_row)
	var prog_lbl := Label.new()
	prog_lbl.text = "Charging"
	prog_lbl.add_theme_color_override("font_color", C_DIM)
	prog_lbl.add_theme_font_size_override("font_size", 10)
	prog_lbl.custom_minimum_size = Vector2(60, 0)
	prog_row.add_child(prog_lbl)
	_charge_prog_bar = ProgressBar.new()
	_charge_prog_bar.min_value = 0.0
	_charge_prog_bar.max_value = 1.0
	_charge_prog_bar.value = 0.0
	_charge_prog_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_charge_prog_bar.custom_minimum_size = Vector2(0, 14)
	_charge_prog_bar.show_percentage = true
	prog_row.add_child(_charge_prog_bar)

	_status_label = Label.new()
	_status_label.text = "Idle"
	_status_label.add_theme_color_override("font_color", C_DIM)
	_status_label.add_theme_font_size_override("font_size", 10)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_status_label)

## ── Drone Section ──────────────────────────────────────

func _build_drone_section(vb: VBoxContainer) -> void:
	var header := Label.new()
	header.text = "Drone Transport"
	header.add_theme_color_override("font_color", C_ACCENT)
	header.add_theme_font_size_override("font_size", 11)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(header)

	var bat_row := HBoxContainer.new()
	bat_row.add_theme_constant_override("separation", 6)
	vb.add_child(bat_row)
	var bat_lbl := Label.new()
	bat_lbl.text = "Battery"
	bat_lbl.add_theme_color_override("font_color", C_DIM)
	bat_lbl.add_theme_font_size_override("font_size", 10)
	bat_lbl.custom_minimum_size = Vector2(50, 0)
	bat_row.add_child(bat_lbl)
	_drone_battery_bar = ProgressBar.new()
	_drone_battery_bar.min_value = 0.0
	_drone_battery_bar.max_value = 1.0
	_drone_battery_bar.value = 1.0
	_drone_battery_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drone_battery_bar.custom_minimum_size = Vector2(0, 12)
	_drone_battery_bar.show_percentage = true
	bat_row.add_child(_drone_battery_bar)

	_drone_status_label = Label.new()
	_drone_status_label.text = "Idle"
	_drone_status_label.add_theme_color_override("font_color", C_DIM)
	_drone_status_label.add_theme_font_size_override("font_size", 10)
	_drone_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_drone_status_label)

	_drone_target_label = Label.new()
	_drone_target_label.text = "Target: none"
	_drone_target_label.add_theme_color_override("font_color", C_DIM)
	_drone_target_label.add_theme_font_size_override("font_size", 9)
	_drone_target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_drone_target_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 8)
	vb.add_child(btn_row)

	var set_btn := Button.new()
	set_btn.text = "Set Target"
	set_btn.add_theme_font_size_override("font_size", 10)
	set_btn.custom_minimum_size = Vector2(80, 0)
	set_btn.pressed.connect(_on_drone_set_target_pressed)
	btn_row.add_child(set_btn)

	var clr_btn := Button.new()
	clr_btn.text = "Clear"
	clr_btn.add_theme_font_size_override("font_size", 10)
	clr_btn.custom_minimum_size = Vector2(50, 0)
	clr_btn.pressed.connect(_on_drone_clear_target_pressed)
	btn_row.add_child(clr_btn)

func _refresh_drone() -> void:
	var battery_max: float = _bdef.get("drone_battery", 10_000.0)
	var battery: float = _bstate.get("drone_battery", battery_max)
	if _drone_battery_bar != null:
		_drone_battery_bar.value = battery / maxf(1.0, battery_max)

	var drone_holding: String  = _bstate.get("drone_holding", "")
	var drone_going: bool      = _bstate.get("drone_going", false)
	var progress: float        = _bstate.get("drone_progress", 0.0)
	var target_dict: Dictionary = _bstate.get("drone_target", {})

	var status: String
	if _drone_pick_mode:
		status = "Picking target..."
	elif not target_dict.has("x"):
		status = "No target set"
	elif drone_holding != "":
		if drone_going:
			status = "Flying to target (%.0f%%)" % (progress * 100.0)
		else:
			status = "Returning home (%.0f%%)" % (progress * 100.0)
	else:
		status = "Waiting for charged cell"
	if _drone_status_label != null:
		_drone_status_label.text = status

	if _drone_target_label != null:
		if target_dict.has("x"):
			_drone_target_label.text = "Target: (%d, %d)" % [target_dict["x"], target_dict["y"]]
		else:
			_drone_target_label.text = "Target: none"

func _on_drone_set_target_pressed() -> void:
	_drone_pick_mode = true
	_drone_pick_source_bstate = _bstate
	_drone_pick_source_chunk  = _chunk
	_close()
	EventBus.show_notification.emit("Click a building to set as drone target", "info", 4.0)

func _on_drone_clear_target_pressed() -> void:
	if not _bstate.is_empty():
		_bstate.erase("drone_target")
		if _chunk != null:
			_chunk.is_dirty = true
		_refresh_drone()
		EventBus.show_notification.emit("Drone target cleared", "info", 2.0)

## ── Generic ────────────────────────────────────────────────

func _build_generic_section() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_building_section.add_child(vb)

	## Cell-powered buildings get a dedicated cell input slot + battery bar
	if _bdef.get("cell_powered", false):
		_build_cell_slot_row(vb)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 16)
	vb.add_child(hb)

	var invb := VBoxContainer.new()
	invb.add_theme_constant_override("separation", 3)
	hb.add_child(invb)
	var il := Label.new()
	il.text = "Input"
	il.add_theme_color_override("font_color", C_DIM)
	il.add_theme_font_size_override("font_size", 10)
	il.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	invb.add_child(il)
	_ore_btn = _make_empty_slot(C_ORE_BG)
	_ore_btn.pressed.connect(func() -> void: _on_building_slot_clicked("ore", Input.is_key_pressed(KEY_SHIFT)))
	_make_drop_target(_ore_btn)
	invb.add_child(_ore_btn)

	var arrow := Label.new()
	arrow.text = "→"
	arrow.add_theme_font_size_override("font_size", 20)
	arrow.add_theme_color_override("font_color", C_DIM)
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	arrow.custom_minimum_size = Vector2(20, SLOT_SIZE + 18)
	hb.add_child(arrow)

	var outvb := VBoxContainer.new()
	outvb.add_theme_constant_override("separation", 3)
	hb.add_child(outvb)
	var outl := Label.new()
	outl.text = "Output"
	outl.add_theme_color_override("font_color", C_GREEN)
	outl.add_theme_font_size_override("font_size", 10)
	outl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outvb.add_child(outl)
	_out_btn = _make_empty_slot(C_OUT_BG)
	_out_btn.pressed.connect(func() -> void: _on_building_slot_clicked("output", Input.is_key_pressed(KEY_SHIFT)))
	outvb.add_child(_out_btn)

## Cell slot row: shown at the top of cell-powered buildings
func _build_cell_slot_row(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = "Power Cell:"
	lbl.add_theme_color_override("font_color", C_ACCENT)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.custom_minimum_size = Vector2(72, 0)
	row.add_child(lbl)

	_cell_btn = _make_empty_slot(Color(0.08, 0.14, 0.10, 1.0))
	_cell_btn.pressed.connect(func() -> void: _on_building_slot_clicked("cell", Input.is_key_pressed(KEY_SHIFT)))
	_make_drop_target(_cell_btn)
	row.add_child(_cell_btn)

	## Battery progress bar
	var bat_vb := VBoxContainer.new()
	bat_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bat_vb.add_theme_constant_override("separation", 2)
	row.add_child(bat_vb)
	var bat_lbl := Label.new()
	bat_lbl.text = "Battery"
	bat_lbl.add_theme_color_override("font_color", C_DIM)
	bat_lbl.add_theme_font_size_override("font_size", 9)
	bat_vb.add_child(bat_lbl)
	_battery_bar = ProgressBar.new()
	_battery_bar.min_value = 0.0
	_battery_bar.max_value = 1.0
	_battery_bar.value = 0.0
	_battery_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_battery_bar.custom_minimum_size = Vector2(0, 14)
	_battery_bar.show_percentage = true
	bat_vb.add_child(_battery_bar)

	var sep := HSeparator.new()
	sep.modulate = C_BORDER
	parent.add_child(sep)

# ─────────────────────────────────────────────
# REFRESH  (updates slot visuals from live state)
# ─────────────────────────────────────────────

func _refresh_all() -> void:
	if _bstate.is_empty():
		return
	_refresh_building()
	_refresh_player_inv()

func _refresh_building() -> void:
	match _building_type:
		"chest":
			_refresh_chest()
		"charger":
			_refresh_charger()
		"smelter":
			_refresh_smelter()
		"generic":
			_refresh_generic()

## ── Chest refresh ──────────────────────────────────────────

func _refresh_chest() -> void:
	if _chest_grid == null:
		return
	for child in _chest_grid.get_children():
		child.queue_free()

	var storage: Dictionary = _bstate.get("storage", {})
	var slots: int = _bdef.get("storage_slots", 16)

	## Build sorted list: filled slots first
	var items: Array[Dictionary] = []
	for iid: String in storage:
		items.append({"item_id": iid, "count": storage[iid]})

	for i: int in range(slots):
		var data: Dictionary = items[i] if i < items.size() else {}
		var btn := _make_filled_slot(data, C_SLOT_BG)
		if not data.is_empty():
			var iid: String = data["item_id"]
			var cnt: int = data["count"]
			btn.pressed.connect(func() -> void: _on_building_slot_clicked_chest(iid, cnt, Input.is_key_pressed(KEY_SHIFT)))
		_chest_grid.add_child(btn)

## ── Smelter refresh ────────────────────────────────────────

func _refresh_smelter() -> void:
	if _bstate.is_empty():
		return

	var inv_in: Dictionary = _bstate.get("inventory_in", {})
	var inv_out: Dictionary = _bstate.get("inventory_out", {})

	## Split inventory_in into fuel and ore
	var fuel_id: String = ""
	var fuel_count: int = 0
	var ore_id: String = ""
	var ore_count: int = 0

	for iid: String in inv_in:
		var idef: Dictionary = GameData.get_item(iid)
		if idef.get("fuel_value", 0.0) > 0.0:
			if fuel_id.is_empty():
				fuel_id = iid
				fuel_count = inv_in[iid]
		else:
			if ore_id.is_empty():
				ore_id = iid
				ore_count = inv_in[iid]

	## Get first output item
	var out_id: String = ""
	var out_count: int = 0
	if not inv_out.is_empty():
		out_id = inv_out.keys()[0]
		out_count = inv_out[out_id]

	## Update fuel slot
	if _fuel_btn != null:
		_fill_slot_btn(_fuel_btn, {"item_id": fuel_id, "count": fuel_count} if fuel_count > 0 else {}, C_FUEL_BG)

	## Update ore slot
	if _ore_btn != null:
		_fill_slot_btn(_ore_btn, {"item_id": ore_id, "count": ore_count} if ore_count > 0 else {}, C_ORE_BG)

	## Update output slot
	if _out_btn != null:
		_fill_slot_btn(_out_btn, {"item_id": out_id, "count": out_count} if out_count > 0 else {}, C_OUT_BG)

	## Update progress bars
	if _fuel_bar != null:
		_fuel_bar.value = _bstate.get("fuel_stored", 0.0)

	if _smelt_bar != null:
		_smelt_bar.value = _bstate.get("smelt_progress", 0.0)

	## Status label
	if _status_label != null:
		var is_active: bool = _bstate.get("active", false)
		if is_active:
			_status_label.text = "Smelting..."
			_status_label.add_theme_color_override("font_color", C_GREEN)
		elif not ore_id.is_empty() and _bstate.get("fuel_stored", 0.0) <= 0.0 and _bdef.get("uses_fuel", false):
			_status_label.text = "No fuel"
			_status_label.add_theme_color_override("font_color", C_ACCENT)
		elif ore_id.is_empty():
			_status_label.text = "No input"
			_status_label.add_theme_color_override("font_color", C_DIM)
		else:
			_status_label.text = "Idle"
			_status_label.add_theme_color_override("font_color", C_DIM)

## ── Charger refresh ────────────────────────────────────────────

func _refresh_charger() -> void:
	if _bstate.is_empty():
		return

	var inv_in: Dictionary = _bstate.get("inventory_in", {})
	var inv_out: Dictionary = _bstate.get("inventory_out", {})

	var in_id: String = ""
	var in_count: int = 0
	if not inv_in.is_empty():
		in_id = inv_in.keys()[0]
		in_count = inv_in[in_id]

	var out_id: String = ""
	var out_count: int = 0
	if not inv_out.is_empty():
		out_id = inv_out.keys()[0]
		out_count = inv_out[out_id]

	if _ore_btn != null:
		_fill_slot_btn(_ore_btn, {"item_id": in_id, "count": in_count} if in_count > 0 else {}, C_ORE_BG)
	if _out_btn != null:
		_fill_slot_btn(_out_btn, {"item_id": out_id, "count": out_count} if out_count > 0 else {}, C_OUT_BG)

	## Charge progress bar
	const CELL_CAPACITY: Dictionary = {
		"mini_power_cell_empty":   50_000.0,
		"small_power_cell_empty":  200_000.0,
		"medium_power_cell_empty": 1_000_000.0,
	}
	var charge_prog: float = _bstate.get("charge_progress", 0.0)
	var capacity: float = 50_000.0
	for eid: String in CELL_CAPACITY:
		if inv_in.has(eid):
			capacity = CELL_CAPACITY[eid]
			break
	if _charge_prog_bar != null:
		_charge_prog_bar.value = charge_prog / capacity

	var charge_rate: float = _bdef.get("charge_rate", 0.0)
	if _power_out_label != null:
		if charge_rate >= 1000.0:
			_power_out_label.text = "Output: %.1f kW" % (charge_rate / 1000.0)
		else:
			_power_out_label.text = "Output: %.0f W" % charge_rate

	if _status_label != null:
		if in_count > 0:
			_status_label.text = "Charging..."
			_status_label.add_theme_color_override("font_color", C_GREEN)
		else:
			_status_label.text = "No empty cells"
			_status_label.add_theme_color_override("font_color", C_DIM)
	if _bdef.get("drone_count", 0) > 0:
		_refresh_drone()

## ── Generic refresh ────────────────────────────────────────

func _refresh_generic() -> void:
	var inv_in: Dictionary = _bstate.get("inventory_in", {})
	var inv_out: Dictionary = _bstate.get("inventory_out", {})

	var in_id: String = ""
	var in_count: int = 0
	if not inv_in.is_empty():
		in_id = inv_in.keys()[0]
		in_count = inv_in[in_id]

	var out_id: String = ""
	var out_count: int = 0
	if not inv_out.is_empty():
		out_id = inv_out.keys()[0]
		out_count = inv_out[out_id]

	if _ore_btn != null:
		_fill_slot_btn(_ore_btn, {"item_id": in_id, "count": in_count} if in_count > 0 else {}, C_ORE_BG)
	if _out_btn != null:
		_fill_slot_btn(_out_btn, {"item_id": out_id, "count": out_count} if out_count > 0 else {}, C_OUT_BG)

	## Refresh cell slot and battery bar (cell-powered buildings)
	if _cell_btn != null:
		var inv_cell: Dictionary = _bstate.get("inventory_cell", {})
		var cell_id: String = ""
		var cell_count: int = 0
		if not inv_cell.is_empty():
			cell_id = inv_cell.keys()[0]
			cell_count = inv_cell[cell_id]
		_fill_slot_btn(_cell_btn, {"item_id": cell_id, "count": cell_count} if cell_count > 0 else {}, Color(0.08, 0.14, 0.10, 1.0))
	if _battery_bar != null:
		var stored: float = _bstate.get("cell_energy_stored", 0.0)
		var power_req: float = _bdef.get("power_req", 1.0)
		var battery_max: float = _bdef.get("battery_capacity", power_req * 30.0)
		_battery_bar.value = stored / battery_max if battery_max > 0.0 else 0.0

## ── Player inventory refresh ───────────────────────────────

func _refresh_player_inv() -> void:
	if _player_inv_grid == null or _player == null:
		return
	for child in _player_inv_grid.get_children():
		child.queue_free()

	var inv: Dictionary = _player.inventory
	## Build list of non-empty slots
	var items: Array[Dictionary] = []
	for iid: String in inv:
		if inv[iid] > 0:
			items.append({"item_id": iid, "count": inv[iid]})

	## Show non-empty slots + a few empty ones (up to 40 total)
	var show_count: int = maxi(items.size() + 2, 8)
	show_count = mini(show_count, 40)

	for i: int in range(show_count):
		var data: Dictionary = items[i] if i < items.size() else {}
		var btn := _make_filled_slot(data, C_SLOT_BG)
		if not data.is_empty():
			var iid: String = data["item_id"]
			var cnt: int = data["count"]
			## Click = send 1, Shift/Ctrl = send all
			btn.pressed.connect(func() -> void:
				_on_player_slot_clicked(iid, cnt,
					Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL)))
			## Drag to building input slot
			var _iid_cap: String = iid
			btn.set_drag_forwarding(
				func(_p: Vector2) -> Variant:
					return {"type": "inv_item", "item_id": _iid_cap},
				func(_p: Vector2, _d: Variant) -> bool: return false,
				func(_p: Vector2, _d: Variant) -> void: pass
			)
		_player_inv_grid.add_child(btn)

# ─────────────────────────────────────────────
# INTERACTIONS
# ─────────────────────────────────────────────

## Building slot clicked → move item(s) to player
func _on_building_slot_clicked(slot_type: String, take_all: bool) -> void:
	if _bstate.is_empty() or _player == null:
		return

	var item_id: String = ""
	var available: int = 0

	match slot_type:
		"cell":
			var inv_cell: Dictionary = _bstate.get("inventory_cell", {})
			if not inv_cell.is_empty():
				item_id = inv_cell.keys()[0]
				available = inv_cell[item_id]
		"fuel":
			var inv_in: Dictionary = _bstate.get("inventory_in", {})
			for iid: String in inv_in:
				var idef: Dictionary = GameData.get_item(iid)
				if idef.get("fuel_value", 0.0) > 0.0:
					item_id = iid
					available = inv_in[iid]
					break
		"ore":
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
		return

	var to_take: int = available if take_all else 1
	_transfer_from_building_to_player(slot_type, item_id, to_take)

## Chest slot clicked → move item(s) to player
func _on_building_slot_clicked_chest(item_id: String, count: int, take_all: bool) -> void:
	if _bstate.is_empty() or _player == null or item_id.is_empty():
		return
	var to_take: int = count if take_all else 1
	_transfer_from_building_to_player("chest", item_id, to_take)

## Player slot clicked → move item(s) to building
func _on_player_slot_clicked(item_id: String, _count: int, send_all: bool) -> void:
	if _bstate.is_empty() or _player == null or item_id.is_empty():
		return
	var player_count: int = _player.inventory.get(item_id, 0)
	if player_count <= 0:
		return
	var to_send: int = player_count if send_all else 1
	_transfer_from_player_to_building(item_id, to_send)

# ─────────────────────────────────────────────
# TRANSFER LOGIC
# ─────────────────────────────────────────────

func _transfer_from_building_to_player(slot_type: String, item_id: String, amount: int) -> void:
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

		"cell":
			var inv_cell: Dictionary = _bstate.get("inventory_cell", {})
			var avail_c: int = inv_cell.get(item_id, 0)
			taken = mini(amount, avail_c)
			if taken > 0:
				inv_cell[item_id] -= taken
				if inv_cell[item_id] <= 0:
					inv_cell.erase(item_id)
				_bstate["inventory_cell"] = inv_cell

		"fuel", "ore":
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
		if _chunk != null:
			_chunk.is_dirty = true
		_refresh_all()

func _transfer_from_player_to_building(item_id: String, amount: int) -> void:
	var player_has: int = _player.inventory.get(item_id, 0)
	var to_give: int = mini(amount, player_has)
	if to_give <= 0:
		return

	var actually_given: int = 0

	match _building_type:
		"chest":
			var storage: Dictionary = _bstate.get("storage", {})
			var slots: int = _bdef.get("storage_slots", 16)
			var max_per_slot: int = 50
			var existing: int = storage.get(item_id, 0)
			## Check if we have space
			var types_used: int = storage.size()
			var has_slot: bool = existing > 0 or types_used < slots
			if not has_slot:
				EventBus.show_notification.emit("Chest is full!", "warning", 1.5)
				return
			var space: int = max_per_slot - existing
			actually_given = mini(to_give, space)
			if actually_given > 0:
				storage[item_id] = existing + actually_given
				_bstate["storage"] = storage

		"charger":
			## Charger accepts empty cells into inventory_in
			var inv_in_c: Dictionary = _bstate.get("inventory_in", {})
			var c_slots: int = _bdef.get("input_slots", 2)
			var c_existing: int = inv_in_c.get(item_id, 0)
			if c_existing <= 0 and inv_in_c.size() >= c_slots:
				EventBus.show_notification.emit("Cell charger input is full!", "warning", 1.5)
				return
			var c_space: int = 20 - c_existing
			actually_given = mini(to_give, c_space)
			if actually_given > 0:
				inv_in_c[item_id] = c_existing + actually_given
				_bstate["inventory_in"] = inv_in_c

		"smelter", "generic":
			## If sending a power cell to a cell-powered building, route to inventory_cell
			var item_def: Dictionary = GameData.get_item(item_id)
			var is_power_cell: bool = item_def.get("is_power_cell", false)
			if is_power_cell and _bdef.get("cell_powered", false):
				var inv_cell_t: Dictionary = _bstate.get("inventory_cell", {})
				var cell_existing: int = inv_cell_t.get(item_id, 0)
				var cell_space: int = 20 - cell_existing
				actually_given = mini(to_give, cell_space)
				if actually_given > 0:
					inv_cell_t[item_id] = cell_existing + actually_given
					_bstate["inventory_cell"] = inv_cell_t
			else:
				var inv_in: Dictionary = _bstate.get("inventory_in", {})
				var input_slots: int = _bdef.get("input_slots", 2)
				var existing: int = inv_in.get(item_id, 0)
				var types_used: int = inv_in.size()
				var has_slot: bool = existing > 0 or types_used < input_slots
				if not has_slot:
					EventBus.show_notification.emit("Building input is full!", "warning", 1.5)
					return
				var max_stack: int = 50
				var space: int = max_stack - existing
				actually_given = mini(to_give, space)
				if actually_given > 0:
					inv_in[item_id] = existing + actually_given
					_bstate["inventory_in"] = inv_in

	if actually_given > 0:
		_player.remove_from_inventory(item_id, actually_given)
		if _chunk != null:
			_chunk.is_dirty = true
		_refresh_all()

# ─────────────────────────────────────────────
# SLOT VISUAL HELPERS
# ─────────────────────────────────────────────

func _make_empty_slot(bg: Color) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
	btn.flat = true
	btn.add_theme_stylebox_override("normal", _slot_style(bg, C_BORDER, 1))
	btn.add_theme_stylebox_override("hover",  _slot_style(C_SLOT_HOVER, C_ACCENT, 1))
	btn.add_theme_stylebox_override("pressed", _slot_style(C_SLOT_HOVER, C_ACCENT, 2))
	btn.add_theme_stylebox_override("focus", _slot_style(bg, C_BORDER, 1))
	return btn

func _make_filled_slot(data: Dictionary, bg: Color) -> Button:
	var btn := _make_empty_slot(bg)
	_fill_slot_btn(btn, data, bg)
	return btn

func _fill_slot_btn(btn: Button, data: Dictionary, bg: Color) -> void:
	## Clear existing children
	for child in btn.get_children():
		child.queue_free()

	if data.is_empty() or data.get("item_id", "").is_empty() or data.get("count", 0) <= 0:
		return

	var item_id: String = data["item_id"]
	var count: int = data["count"]
	var idef: Dictionary = GameData.get_item(item_id)
	var item_color: Color = idef.get("color", Color(0.5, 0.5, 0.5))

	## Show icon if available; fall back to color swatch
	var _b_tex: Texture2D = GameData.load_texture(idef.get("icon", ""), idef.get("icon_fallback", ""))
	if _b_tex != null:
		var _b_tr := TextureRect.new()
		_b_tr.texture = _b_tex
		_b_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_b_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_b_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_b_tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		_b_tr.offset_bottom = -14
		btn.add_child(_b_tr)
	else:
		var swatch := ColorRect.new()
		swatch.color = item_color
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sm := MarginContainer.new()
		sm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sm.add_theme_constant_override("margin_left",   5)
		sm.add_theme_constant_override("margin_right",  5)
		sm.add_theme_constant_override("margin_top",    4)
		sm.add_theme_constant_override("margin_bottom", 14)
		sm.add_child(swatch)
		btn.add_child(sm)

	## Item name
	var name_lbl := Label.new()
	name_lbl.text = _short_name(idef.get("name", item_id))
	name_lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
	name_lbl.add_theme_font_size_override("font_size", 8)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_BOTTOM
	name_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_lbl.offset_top = -14; name_lbl.offset_bottom = -2
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(name_lbl)

	## Count (bottom-right, if > 1)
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

	## Update slot background to match item
	btn.add_theme_stylebox_override("normal", _slot_style(bg.lerp(item_color, 0.10), C_BORDER, 1))

## Drag-drop helpers for player-inventory → building transfers
func _can_drop_inv_item(data: Variant) -> bool:
	return data is Dictionary and data.get("type", "") == "inv_item" and data.get("item_id", "") != ""

func _drop_inv_item_to_building(data: Variant) -> void:
	if not _can_drop_inv_item(data) or _player == null:
		return
	var item_id: String = data.get("item_id", "")
	var have: int = _player.inventory.get(item_id, 0)
	if have > 0:
		_transfer_from_player_to_building(item_id, have)

## Make btn a drag-drop target that accepts player inventory items
func _make_drop_target(btn: Button) -> void:
	btn.set_drag_forwarding(
		func(_pos: Vector2) -> Variant: return null,
		func(_pos: Vector2, data: Variant) -> bool: return _can_drop_inv_item(data),
		func(_pos: Vector2, data: Variant) -> void: _drop_inv_item_to_building(data)
	)

func _slot_style(bg: Color, border: Color, bw: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(3)
	return s

func _make_separator() -> HSeparator:
	var sep := HSeparator.new()
	sep.modulate = C_BORDER
	return sep

func _short_name(full: String) -> String:
	if full.length() <= 6:
		return full
	## Abbreviate long names
	var words := full.split(" ")
	if words.size() >= 2:
		return words[0].substr(0, 3) + " " + words[1].substr(0, 3)
	return full.substr(0, 6)
