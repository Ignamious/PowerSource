## CharacterUI.gd -- CHARACTER WINDOW (equipment + stats)
## Opened: C key or CHARACTER button in InventoryUI. Closed: C/Esc/X.

extends Control

const EQUIP_SLOTS: Dictionary = {
	"tool":    "Tool",
	"solar":   "Solar",
	"battery": "Battery",
	"exosuit": "Exosuit",
	"legs":    "Legs",
}

const C_BG    := Color(0.09, 0.09, 0.11, 0.97)
const C_PANEL := Color(0.13, 0.13, 0.17, 1.00)
const C_PANEL2:= Color(0.10, 0.10, 0.13, 1.00)
const C_BORDER:= Color(0.28, 0.28, 0.38, 1.00)
const C_TEXT  := Color(0.92, 0.92, 0.95, 1.00)
const C_DIM   := Color(0.52, 0.52, 0.57, 1.00)
const C_ACCENT:= Color(0.95, 0.75, 0.10, 1.00)
const C_EQUIP_BG := Color(0.12, 0.16, 0.22, 1.00)
const C_EQUIP_FG := Color(0.35, 0.55, 0.80, 1.00)

var _player: Player = null
var _is_open: bool = false
var _stats_label: RichTextLabel  = null
var _equip_list_label: Label     = null
var _equip_slot_btns: Dictionary = {}
var _selected_inv_item: String   = ""
var _host: Control = null
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	hide()
	EventBus.open_character_ui.connect(_on_open_character_ui)
	EventBus.player_inventory_changed.connect(_on_inventory_changed)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_C:
			toggle()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and _is_open:
			close()
			get_viewport().set_input_as_handled()
	elif _dragging and event is InputEventMouseMotion and _host != null:
		var _vp := get_viewport().get_visible_rect().size
		var _np: Vector2 = (event as InputEventMouseMotion).global_position + _drag_offset
		_np.x = clampf(_np.x, 0.0, _vp.x - 520.0)
		_np.y = clampf(_np.y, 0.0, _vp.y - 440.0)
		_host.set_position(_np)
		get_viewport().set_input_as_handled()

func set_player(player: Player) -> void:
	_player = player

func toggle() -> void:
	if _is_open: close()
	else: open()

func open() -> void:
	_is_open = true
	_refresh()
	show()
	if _host != null:
		var _vp := get_viewport().get_visible_rect().size
		_host.set_position(Vector2((_vp.x - 520.0) / 2.0, (_vp.y - 440.0) / 2.0))
	EventBus.ui_blocking_input.emit(true)

func close() -> void:
	_is_open = false
	_dragging = false
	hide()
	EventBus.ui_blocking_input.emit(false)

func _on_header_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging = true
			_drag_offset = _host.global_position - event.global_position
		else:
			_dragging = false
		get_viewport().set_input_as_handled()

func _on_open_character_ui() -> void:
	toggle()

func _build_ui() -> void:
	var host := Control.new()
	host.set_size(Vector2(520, 440))
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(host)
	_host = host
	var win := PanelContainer.new()
	win.set_anchors_preset(Control.PRESET_FULL_RECT)
	win.mouse_filter = Control.MOUSE_FILTER_STOP
	var ws := StyleBoxFlat.new()
	ws.bg_color = C_BG; ws.border_color = C_BORDER
	ws.set_border_width_all(2)
	ws.corner_radius_top_left = 8; ws.corner_radius_top_right = 8
	ws.corner_radius_bottom_left = 8; ws.corner_radius_bottom_right = 8
	win.add_theme_stylebox_override("panel", ws)
	host.add_child(win)
	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 0)
	win.add_child(root_vbox)
	root_vbox.add_child(_make_header())
	var sep := HSeparator.new()
	sep.modulate = C_BORDER
	root_vbox.add_child(sep)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 0)
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_child(_make_equipment_panel())
	var vsep := VSeparator.new()
	vsep.modulate = C_BORDER
	hbox.add_child(vsep)
	hbox.add_child(_make_stats_panel())
	root_vbox.add_child(hbox)

func _make_header() -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	margin.add_child(hbox)
	var title := Label.new()
	title.text = "CHARACTER"
	title.add_theme_color_override("font_color", C_ACCENT)
	title.add_theme_font_size_override("font_size", 14)
	hbox.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_PASS
	hbox.add_child(spacer)
	var close_btn := Button.new()
	close_btn.text = "X"
	close_btn.flat = true
	close_btn.add_theme_color_override("font_color", C_DIM)
	close_btn.add_theme_font_size_override("font_size", 18)
	close_btn.pressed.connect(close)
	hbox.add_child(close_btn)
	margin.mouse_filter = Control.MOUSE_FILTER_STOP
	margin.gui_input.connect(_on_header_gui_input)
	return margin

func _make_equipment_panel() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(240, 0)
	var ps := StyleBoxFlat.new()
	ps.bg_color = C_PANEL; ps.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", ps)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	vbox.add_child(_make_section_label("EQUIPMENT"))
	var bot_rect := ColorRect.new()
	bot_rect.color = Color(0.15, 0.20, 0.30, 0.80)
	bot_rect.custom_minimum_size = Vector2(60, 70)
	bot_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var bot_lbl := Label.new()
	bot_lbl.text = "[ROBOT]"
	bot_lbl.add_theme_font_size_override("font_size", 11)
	bot_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bot_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bot_lbl.add_theme_color_override("font_color", C_DIM)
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
	hint.text = "Drag an item from inventory
onto a slot to equip it.
Click an equipped slot to unequip."
	hint.add_theme_color_override("font_color", C_DIM)
	hint.add_theme_font_size_override("font_size", 11)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)
	return panel

func _make_equip_slot_btn(slot_id: String, label: String) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(100, 40)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.clip_text = true
	btn.add_theme_font_size_override("font_size", 12)
	var sn := StyleBoxFlat.new()
	sn.bg_color = C_EQUIP_BG; sn.border_color = C_EQUIP_FG.darkened(0.4)
	sn.set_border_width_all(1); sn.set_content_margin_all(6)
	sn.corner_radius_top_left = 4; sn.corner_radius_top_right = 4
	sn.corner_radius_bottom_left = 4; sn.corner_radius_bottom_right = 4
	var sh := StyleBoxFlat.new()
	sh.bg_color = C_EQUIP_BG.lightened(0.1); sh.border_color = C_EQUIP_FG
	sh.set_border_width_all(2); sh.set_content_margin_all(6)
	sh.corner_radius_top_left = 4; sh.corner_radius_top_right = 4
	sh.corner_radius_bottom_left = 4; sh.corner_radius_bottom_right = 4
	btn.add_theme_stylebox_override("normal", sn)
	btn.add_theme_stylebox_override("hover",  sh)
	btn.add_theme_stylebox_override("pressed", sh)
	btn.text = "[%s]
(empty)" % label
	btn.add_theme_color_override("font_color", C_DIM)
	btn.pressed.connect(_on_equip_slot_pressed.bind(slot_id))
	## Drag support: drag out to unequip; accept drops to equip
	var slot_cap := slot_id
	btn.set_drag_forwarding(
		func(_pos: Vector2) -> Variant: return _get_equip_slot_drag_data(slot_cap),
		func(_pos: Vector2, data: Variant) -> bool: return _can_drop_on_equip(slot_cap, data),
		func(_pos: Vector2, data: Variant) -> void: _drop_on_equip(slot_cap, data)
	)
	return btn

func _make_stats_panel() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ps := StyleBoxFlat.new()
	ps.bg_color = C_PANEL2; ps.set_content_margin_all(14)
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

func _make_section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", C_ACCENT)
	lbl.add_theme_font_size_override("font_size", 12)
	return lbl

# ─────────────────────────────────────────────
# DRAG-AND-DROP  (inventory -> equip slot)
# ─────────────────────────────────────────────

## Called when starting a drag from an occupied equip slot.
func _get_equip_slot_drag_data(slot_id: String) -> Variant:
	if _player == null:
		return null
	var equipped_id: String = _player.equipped.get(slot_id, "")
	if equipped_id.is_empty():
		return null
	var def: Dictionary = GameData.get_item(equipped_id)
	var preview := ColorRect.new()
	preview.color = def.get("color", C_EQUIP_BG)
	preview.custom_minimum_size = Vector2(44, 44)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := Label.new()
	lbl.text = def.get("name", equipped_id).left(10)
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.add_child(lbl)
	set_drag_preview(preview)
	return {"type": "equip_slot", "slot_id": slot_id, "item_id": equipped_id}

## Returns true if the drag payload can be equipped in slot_id.
func _can_drop_on_equip(slot_id: String, data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var item_id: String = data.get("item_id", "")
	if item_id.is_empty():
		return false
	var t: String = data.get("type", "")
	if t == "inv_item" or t == "equip_slot":
		return GameData.get_item(item_id).get("equip_slot", "") == slot_id
	return false

## Equips the dropped item; if dragged from another equip slot, unequips that first.
func _drop_on_equip(slot_id: String, data: Variant) -> void:
	if not _can_drop_on_equip(slot_id, data) or _player == null:
		return
	var item_id: String = data.get("item_id", "")
	if data.get("type", "") == "equip_slot" and data.get("slot_id", "") != slot_id:
		_player.unequip_item(data.get("slot_id", ""))
	_player.equip_item(item_id)
	## _refresh triggered automatically via player_inventory_changed signal

func _refresh() -> void:
	if not _is_open: return
	_refresh_equip_slot_buttons()
	_refresh_stats()
	_refresh_equip_list()

func _on_inventory_changed(_inv: Dictionary) -> void:
	if _is_open:
		_refresh_equip_slot_buttons()
		_refresh_stats()
		_refresh_equip_list()

func _refresh_equip_slot_buttons() -> void:
	if _equip_slot_btns.is_empty() or _player == null:
		return
	for slot_id: String in _equip_slot_btns:
		var btn: Button = _equip_slot_btns[slot_id]
		var equipped_id: String = _player.equipped.get(slot_id, "")
		if equipped_id.is_empty():
			btn.text = "[%s]
(empty)" % EQUIP_SLOTS.get(slot_id, slot_id)
			btn.add_theme_color_override("font_color", C_DIM)
		else:
			var idef: Dictionary = GameData.get_item(equipped_id)
			btn.text = "[%s]
%s" % [EQUIP_SLOTS.get(slot_id, slot_id), idef.get("name", equipped_id)]
			btn.add_theme_color_override("font_color", C_EQUIP_FG)

func _refresh_stats() -> void:
	if _stats_label == null or _player == null:
		return
	var p := _player
	_stats_label.text = (
		"[color=#f5c842]Power:[/color]  %.1f / %.1f kJ
" % [p.current_power/1000.0, p.max_power/1000.0] +
		"[color=#f5c842]Solar:[/color]  %.0f W
" % p.solar_gen_rate +
		"[color=#f5c842]Mining:[/color] %.2fx
" % p.mining_speed_multiplier +
		"[color=#f5c842]Speed:[/color]  %.2fx
" % p.move_speed_multiplier
	)

func _refresh_equip_list() -> void:
	if _equip_list_label == null or _player == null:
		return
	var text: String = ""
	for slot_id: String in _player.equipped:
		var item_id: String = _player.equipped[slot_id]
		if not item_id.is_empty():
			var idef: Dictionary = GameData.get_item(item_id)
			text += "  * %s: %s
" % [EQUIP_SLOTS.get(slot_id, slot_id), idef.get("name", item_id)]
	if text.is_empty():
		_equip_list_label.text = "(nothing equipped)"
		_equip_list_label.add_theme_color_override("font_color", C_DIM)
	else:
		_equip_list_label.text = text.strip_edges()
		_equip_list_label.add_theme_color_override("font_color", C_TEXT)

func set_selected_item(item_id: String) -> void:
	_selected_inv_item = item_id

func _on_equip_slot_pressed(slot_id: String) -> void:
	if _player == null:
		return
	var cur: String = _player.equipped.get(slot_id, "")
	if not cur.is_empty():
		_player.unequip_item(slot_id)
	elif not _selected_inv_item.is_empty():
		var idef: Dictionary = GameData.get_item(_selected_inv_item)
		if idef.get("equip_slot", "") == slot_id:
			_player.equip_item(_selected_inv_item)
			_selected_inv_item = ""
	_refresh_equip_slot_buttons()
	_refresh_stats()
	_refresh_equip_list()
