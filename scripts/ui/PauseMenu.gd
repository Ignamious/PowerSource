class_name PauseMenu
extends Control

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const COLOR_OVERLAY      := Color(0.0,  0.0,  0.0,  0.55)
const COLOR_PANEL_BG     := Color(0.05, 0.07, 0.12, 0.97)
const COLOR_BORDER       := Color(0.22, 0.28, 0.42)
const COLOR_TEXT         := Color(0.88, 0.85, 0.78)
const COLOR_TEXT_DIM     := Color(0.50, 0.48, 0.44)
const COLOR_ACCENT       := Color(0.90, 0.60, 0.08)
const COLOR_BTN          := Color(0.10, 0.13, 0.20)
const COLOR_BTN_HOVER    := Color(0.18, 0.22, 0.35)
const COLOR_BTN_BORDER   := Color(0.24, 0.30, 0.46)
const COLOR_DANGER       := Color(0.50, 0.10, 0.09)
const COLOR_DANGER_HOVER := Color(0.68, 0.18, 0.16)

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

var _game_ref: Node = null
var _is_multiplayer: bool = false

# UI node references
var _main_page:     VBoxContainer  = null
var _settings_page: ScrollContainer = null
var _keybinds_overlay: Control = null  ## Full-screen keybind editor overlay
var _save_dialog:   Control = null    ## Save name dialog (LineEdit + Save/Cancel)
var _save_name_edit: LineEdit = null
var _load_dialog:   Control = null    ## Load game popup (list of saves)
var _load_list_container: VBoxContainer = null
var _load_scroll: ScrollContainer = null
var _load_empty_label: Label = null

# Keybind rebind capture state
var _rebind_action_id: String = ""
var _rebind_slot: int = 0             ## 0=primary, 1=alt
var _rebind_btn: Button = null
var _rebind_prev_text: String = ""
var _mp_label:      Label          = null

# Settings widget references (for syncing values on open)
var _slider_master:  HSlider    = null
var _slider_music:   HSlider    = null
var _slider_sfx:     HSlider    = null
var _slider_ambient: HSlider    = null
var _slider_render:  HSlider    = null
var _check_vsync:    CheckButton = null
var _check_grid:     CheckButton = null
var _opt_hotbar_rows: OptionButton = null

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()

## Called by Game.gd after the scene is set up.
func setup(game: Node, is_multiplayer: bool) -> void:
	_game_ref = game
	_is_multiplayer = is_multiplayer
	if _mp_label:
		_mp_label.visible = is_multiplayer

## Show the menu, always starting on the main page.
func show_menu() -> void:
	_show_main_page()
	visible = true

## Hide the menu and reset to main page.
func hide_menu() -> void:
	visible = false
	_show_main_page()

# ─────────────────────────────────────────────
# UI CONSTRUCTION
# ─────────────────────────────────────────────

func _build_ui() -> void:
	# Semi-transparent overlay — blocks all clicks through to the world
	var overlay := ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.color = COLOR_OVERLAY
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	# Centers the panel on screen
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	# Styled panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 0)
	var ps := StyleBoxFlat.new()
	ps.bg_color = COLOR_PANEL_BG
	ps.border_color = COLOR_BORDER
	ps.set_border_width_all(1)
	ps.set_corner_radius_all(8)
	ps.content_margin_left   = 24
	ps.content_margin_right  = 24
	ps.content_margin_top    = 28
	ps.content_margin_bottom = 28
	panel.add_theme_stylebox_override("panel", ps)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", COLOR_ACCENT)
	vbox.add_child(title)

	# Multiplayer notice (hidden in single-player)
	_mp_label = Label.new()
	_mp_label.text = "Multiplayer  —  game continues running"
	_mp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mp_label.add_theme_font_size_override("font_size", 12)
	_mp_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	_mp_label.visible = false
	vbox.add_child(_mp_label)

	var divider := HSeparator.new()
	divider.add_theme_color_override("color", COLOR_BORDER)
	divider.add_theme_constant_override("separation", 14)
	vbox.add_child(divider)

	_main_page = _build_main_page()
	vbox.add_child(_main_page)

	_settings_page = _build_settings_page()
	_settings_page.visible = false
	vbox.add_child(_settings_page)

	_build_save_dialog()
	vbox.add_child(_save_dialog)

	_build_load_dialog()
	vbox.add_child(_load_dialog)



func _build_save_dialog() -> void:
	_save_dialog = VBoxContainer.new()
	_save_dialog.visible = false
	_save_dialog.add_theme_constant_override("separation", 10)

	var lbl := Label.new()
	lbl.text = "Save name:"
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	_save_dialog.add_child(lbl)

	_save_name_edit = LineEdit.new()
	_save_name_edit.custom_minimum_size = Vector2(260, 0)
	_save_name_edit.placeholder_text = "PowerSource-2026-03-13-23-50"
	_save_dialog.add_child(_save_name_edit)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var save_btn := Button.new()
	save_btn.text = "Save"
	_make_btn_style(save_btn, COLOR_BTN, COLOR_BTN_HOVER)
	save_btn.pressed.connect(_on_save_dialog_confirm)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	_make_btn_style(cancel_btn, COLOR_BTN, COLOR_BTN_HOVER)
	cancel_btn.pressed.connect(_on_save_dialog_cancel)
	row.add_child(save_btn)
	row.add_child(cancel_btn)
	_save_dialog.add_child(row)

func _build_load_dialog() -> void:
	_load_dialog = VBoxContainer.new()
	_load_dialog.visible = false
	_load_dialog.add_theme_constant_override("separation", 10)

	var title := Label.new()
	title.text = "Load Game"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", COLOR_ACCENT)
	_load_dialog.add_child(title)

	_load_empty_label = Label.new()
	_load_empty_label.text = "No save games found."
	_load_empty_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	_load_empty_label.add_theme_font_size_override("font_size", 12)
	_load_empty_label.visible = false
	_load_dialog.add_child(_load_empty_label)

	_load_scroll = ScrollContainer.new()
	_load_scroll.custom_minimum_size = Vector2(0, 200)
	_load_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_load_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_load_list_container = VBoxContainer.new()
	_load_list_container.add_theme_constant_override("separation", 4)
	_load_list_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_load_scroll.add_child(_load_list_container)
	_load_dialog.add_child(_load_scroll)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	_make_btn_style(cancel_btn, COLOR_BTN, COLOR_BTN_HOVER)
	cancel_btn.pressed.connect(_on_load_dialog_cancel)
	_load_dialog.add_child(cancel_btn)

func _make_btn_style(btn: Button, col: Color, col_hover: Color) -> void:
	var sn := StyleBoxFlat.new()
	sn.bg_color = col
	sn.border_color = COLOR_BTN_BORDER
	sn.set_border_width_all(1)
	sn.set_corner_radius_all(5)
	sn.set_content_margin_all(6)
	var sh := sn.duplicate() as StyleBoxFlat
	sh.bg_color = col_hover
	btn.add_theme_stylebox_override("normal", sn)
	btn.add_theme_stylebox_override("hover", sh)
	btn.add_theme_stylebox_override("pressed", sh)
	btn.add_theme_color_override("font_color", COLOR_TEXT)

func _build_main_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)

	_make_btn(page, "Resume",              COLOR_BTN,    COLOR_BTN_HOVER,   _on_resume_pressed)
	_make_sep(page)
	_make_btn(page, "Save Game",           COLOR_BTN,    COLOR_BTN_HOVER,   _on_save_pressed)
	_make_btn(page, "Load Game",           COLOR_BTN,    COLOR_BTN_HOVER,   _on_load_pressed)
	_make_sep(page)
	_make_btn(page, "Settings",            COLOR_BTN,    COLOR_BTN_HOVER,   _on_settings_pressed)
	_make_sep(page)
	_make_btn(page, "Return to Main Menu", COLOR_BTN,    COLOR_BTN_HOVER,   _on_return_to_menu_pressed)
	_make_btn(page, "Quit to Desktop",     COLOR_DANGER, COLOR_DANGER_HOVER, _on_quit_pressed)

	return page


func _build_settings_page() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 320)
	scroll.vertical_scroll_mode   = ScrollContainer.SCROLL_MODE_AUTO
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(page)

	# Audio
	_make_section(page, "AUDIO")
	_slider_master  = _make_slider(page, "Master Volume",   Settings.audio_master_volume)
	_slider_music   = _make_slider(page, "Music Volume",    Settings.audio_music_volume)
	_slider_sfx     = _make_slider(page, "SFX Volume",      Settings.audio_sfx_volume)
	_slider_ambient = _make_slider(page, "Ambient Volume",  Settings.audio_ambient_volume)
	_slider_master.value_changed.connect( func(v: float): Settings.audio_master_volume  = v)
	_slider_music.value_changed.connect(  func(v: float): Settings.audio_music_volume   = v)
	_slider_sfx.value_changed.connect(    func(v: float): Settings.audio_sfx_volume     = v)
	_slider_ambient.value_changed.connect(func(v: float): Settings.audio_ambient_volume = v)

	# Graphics
	_make_section(page, "GRAPHICS")
	_slider_render = _make_slider(page, "Render Distance",
			float(Settings.graphics_render_distance), 1.0, 6.0, true)
	_slider_render.value_changed.connect(func(v: float): Settings.graphics_render_distance = int(v))
	_check_vsync = _make_toggle(page, "V-Sync", Settings.graphics_vsync)
	_check_vsync.toggled.connect(func(on: bool):
		Settings.graphics_vsync = on
		DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if on else DisplayServer.VSYNC_DISABLED
		)
	)

	# Gameplay
	_make_section(page, "GAMEPLAY")
	_check_grid = _make_toggle(page, "Show Building Grid", Settings.gameplay_show_grid)
	_check_grid.toggled.connect(func(on: bool): Settings.gameplay_show_grid = on)
	_opt_hotbar_rows = _make_option_row(page, "Hotbar rows", ["1", "2", "3"], _get_hotbar_rows_index())
	_opt_hotbar_rows.item_selected.connect(_on_hotbar_rows_changed)

	_make_sep(page)
	_make_btn(page, "Keybinds...", COLOR_BTN, COLOR_BTN_HOVER, _on_keybinds_pressed)
	_make_sep(page)
	_make_btn(page, "Back", COLOR_BTN, COLOR_BTN_HOVER, _on_settings_back_pressed)

	return scroll

# ─────────────────────────────────────────────
# WIDGET HELPERS
# ─────────────────────────────────────────────

func _make_btn(parent: Node, label: String,
		bg: Color, hover: Color, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 42)
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color",         COLOR_TEXT)
	btn.add_theme_color_override("font_color_hover",   Color.WHITE)
	btn.add_theme_color_override("font_color_pressed", Color.WHITE)
	btn.add_theme_color_override("font_focus_color",   COLOR_TEXT)
	btn.add_theme_stylebox_override("normal",  _btn_style(bg))
	btn.add_theme_stylebox_override("hover",   _btn_style(hover))
	btn.add_theme_stylebox_override("pressed", _btn_style(hover.darkened(0.2)))
	btn.add_theme_stylebox_override("focus",   _btn_style(bg))
	btn.pressed.connect(cb)
	parent.add_child(btn)
	return btn


func _btn_style(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = COLOR_BTN_BORDER
	s.set_border_width_all(1)
	s.set_corner_radius_all(5)
	s.content_margin_left = 12; s.content_margin_right  = 12
	s.content_margin_top  = 8;  s.content_margin_bottom = 8
	return s


func _make_sep(parent: Node) -> void:
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", COLOR_BORDER)
	sep.add_theme_constant_override("separation", 4)
	parent.add_child(sep)


func _make_section(parent: Node, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", COLOR_ACCENT)
	parent.add_child(lbl)

func _make_option_row(parent: Node, label_text: String, options: Array, initial: int) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(130, 0)
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(lbl)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for o in options:
		opt.add_item(str(o))
	opt.select(clampi(initial, 0, options.size() - 1))
	row.add_child(opt)
	return opt


func _make_slider(parent: Node, label: String, init_val: float,
		min_v: float = 0.0, max_v: float = 1.0, as_int: bool = false) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label
	lbl.custom_minimum_size = Vector2(130, 0)
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(lbl)

	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step  = 1.0 if as_int else 0.05
	slider.value = init_val
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)

	var val_lbl := Label.new()
	val_lbl.custom_minimum_size = Vector2(40, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override("font_size", 13)
	val_lbl.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	if as_int:
		val_lbl.text = str(int(init_val))
		slider.value_changed.connect(func(v: float): val_lbl.text = str(int(v)))
	else:
		val_lbl.text = "%d%%" % int(init_val * 100.0)
		slider.value_changed.connect(func(v: float): val_lbl.text = "%d%%" % int(v * 100.0))
	row.add_child(val_lbl)

	return slider


func _make_toggle(parent: Node, label: String, init_val: bool) -> CheckButton:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(lbl)

	var check := CheckButton.new()
	check.button_pressed = init_val
	row.add_child(check)
	return check

func _open_keybinds_overlay() -> void:
	## Lazily build the full-screen keybind editor overlay.
	if _keybinds_overlay == null:
		_keybinds_overlay = _build_keybinds_overlay()
		add_child(_keybinds_overlay)
	_refresh_keybind_overlay()
	_keybinds_overlay.visible = true

func _close_keybinds_overlay() -> void:
	if _keybinds_overlay:
		_keybinds_overlay.visible = false
	_cancel_rebind()

## Build a 640×560 centered overlay (50%+ larger than the pause panel).
func _build_keybinds_overlay() -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP

	## Dim background
	var overlay := ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.color = COLOR_OVERLAY
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(overlay)

	## Center container
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	## Panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 560)
	var ps := StyleBoxFlat.new()
	ps.bg_color = COLOR_PANEL_BG
	ps.border_color = COLOR_BORDER
	ps.set_border_width_all(1)
	ps.set_corner_radius_all(8)
	ps.content_margin_left = 28; ps.content_margin_right  = 28
	ps.content_margin_top  = 24; ps.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", ps)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	## Title row
	var title_row := HBoxContainer.new()
	vbox.add_child(title_row)
	var title := Label.new()
	title.text = "KEYBINDS"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", COLOR_ACCENT)
	title_row.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.add_theme_font_size_override("font_size", 16)
	close_btn.add_theme_stylebox_override("normal",  _btn_style(COLOR_BTN))
	close_btn.add_theme_stylebox_override("hover",   _btn_style(COLOR_BTN_HOVER))
	close_btn.add_theme_stylebox_override("pressed", _btn_style(COLOR_BTN_HOVER))
	close_btn.add_theme_stylebox_override("focus",   _btn_style(COLOR_BTN))
	close_btn.pressed.connect(_close_keybinds_overlay)
	title_row.add_child(close_btn)

	## Column headers
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	vbox.add_child(hdr)
	var _hdr_action := Label.new()
	_hdr_action.text = "Action"
	_hdr_action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hdr_action.add_theme_font_size_override("font_size", 11)
	_hdr_action.add_theme_color_override("font_color", COLOR_ACCENT)
	hdr.add_child(_hdr_action)
	for col_lbl: String in ["Primary", "Alt"]:
		var cl := Label.new()
		cl.text = col_lbl
		cl.custom_minimum_size = Vector2(120, 0)
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cl.add_theme_font_size_override("font_size", 11)
		cl.add_theme_color_override("font_color", COLOR_ACCENT)
		hdr.add_child(cl)

	## Scroll area for the rows
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode   = ScrollContainer.SCROLL_MODE_AUTO
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	var rows_vbox := VBoxContainer.new()
	rows_vbox.name = "RowsVBox"
	rows_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(rows_vbox)

	## Hint
	var hint := Label.new()
	hint.text = "Click Primary or Alt, then press a key to bind it.  Escape = cancel.  Click bound key again to clear Alt."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	_make_sep(vbox)
	_make_btn(vbox, "Reset All to Defaults", COLOR_BTN, COLOR_BTN_HOVER, _on_keybinds_reset_pressed)
	_make_sep(vbox)
	_make_btn(vbox, "Back", COLOR_BTN, COLOR_BTN_HOVER, _close_keybinds_overlay)

	return root

## Populate / refresh the keybind rows inside the overlay.
func _refresh_keybind_overlay() -> void:
	if _keybinds_overlay == null:
		return
	var rows_vbox := _keybinds_overlay.find_child("RowsVBox", true, false) as VBoxContainer
	if rows_vbox == null:
		return
	for c in rows_vbox.get_children():
		c.queue_free()

	## Group by category
	var by_cat: Dictionary = {}
	for action_id: String in Settings.keybind_meta:
		var meta: Dictionary = Settings.keybind_meta[action_id]
		var cat: String = meta.get("category", "General")
		if not by_cat.has(cat):
			by_cat[cat] = []
		by_cat[cat].append(action_id)

	var cats: Array = by_cat.keys()
	cats.sort()
	for cat: String in cats:
		_make_section(rows_vbox, cat.to_upper())
		var actions: Array = by_cat[cat]
		actions.sort()
		for action_id: String in actions:
			_make_keybind_row(rows_vbox, action_id)

func _make_keybind_row(parent: VBoxContainer, action_id: String) -> void:
	var meta: Dictionary = Settings.keybind_meta.get(action_id, {})
	var label_text: String = meta.get("label", action_id)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(lbl)

	## Primary and Alt buttons
	for slot: int in [0, 1]:
		var key_btn := Button.new()
		key_btn.custom_minimum_size = Vector2(120, 30)
		key_btn.add_theme_font_size_override("font_size", 13)
		key_btn.text = Settings.get_key_display(action_id, slot)
		key_btn.add_theme_stylebox_override("normal",  _btn_style(COLOR_BTN))
		key_btn.add_theme_stylebox_override("hover",   _btn_style(COLOR_BTN_HOVER))
		key_btn.add_theme_stylebox_override("pressed", _btn_style(COLOR_BTN_HOVER))
		key_btn.add_theme_stylebox_override("focus",   _btn_style(COLOR_BTN))
		key_btn.pressed.connect(_start_rebind.bind(action_id, slot, key_btn))
		row.add_child(key_btn)

func _start_rebind(action_id: String, slot: int, btn: Button) -> void:
	## If already capturing, cancel the previous
	_cancel_rebind()
	_rebind_action_id = action_id
	_rebind_slot = slot
	_rebind_btn = btn
	_rebind_prev_text = btn.text
	btn.text = "[ Press key... ]"
	btn.add_theme_color_override("font_color", COLOR_ACCENT)
	set_process_unhandled_key_input(true)

func _cancel_rebind() -> void:
	if _rebind_btn != null:
		_rebind_btn.text = _rebind_prev_text
		_rebind_btn.remove_theme_color_override("font_color")
	_rebind_action_id = ""
	_rebind_slot = 0
	_rebind_btn = null
	set_process_unhandled_key_input(false)

func _unhandled_key_input(event: InputEvent) -> void:
	if _rebind_action_id == "" or not event is InputEventKey or not event.pressed:
		return
	get_viewport().set_input_as_handled()
	if event.keycode == KEY_ESCAPE:
		_cancel_rebind()
		return
	var kc: int = event.keycode
	var mods: Dictionary = {}
	if event.shift_pressed: mods["shift"] = true
	if event.ctrl_pressed:  mods["ctrl"]  = true
	if event.alt_pressed:   mods["alt"]   = true
	Settings.rebind_action(_rebind_action_id, kc, _rebind_slot, mods)
	Settings.save()
	if _rebind_btn != null:
		_rebind_btn.text = Settings.get_key_display(_rebind_action_id, _rebind_slot)
		_rebind_btn.remove_theme_color_override("font_color")
	_rebind_action_id = ""
	_rebind_slot = 0
	_rebind_btn = null
	set_process_unhandled_key_input(false)

# ─────────────────────────────────────────────
# PAGE MANAGEMENT
# ─────────────────────────────────────────────

func _show_main_page() -> void:
	if _main_page:
		_main_page.visible = true
	if _settings_page:
		_settings_page.visible = false
	if _load_dialog:
		_load_dialog.visible = false
	_close_keybinds_overlay()


func _show_settings_page() -> void:
	if _main_page:
		_main_page.visible = false
	if _settings_page:
		_refresh_settings_values()
		_settings_page.visible = true


func _get_hotbar_rows_index() -> int:
	if _game_ref and _game_ref.get("player"):
		# hotbar_visible_count 1->0, 2->1, 3->2
		return clampi(_game_ref.player.hotbar_visible_count - 1, 0, 2)
	return 0

func _on_hotbar_rows_changed(index: int) -> void:
	if _game_ref and _game_ref.get("player"):
		_game_ref.player.set_hotbar_visible_count(index + 1)

func _refresh_settings_values() -> void:
	if _slider_master:  _slider_master.value        = Settings.audio_master_volume
	if _slider_music:   _slider_music.value         = Settings.audio_music_volume
	if _slider_sfx:     _slider_sfx.value           = Settings.audio_sfx_volume
	if _slider_ambient: _slider_ambient.value       = Settings.audio_ambient_volume
	if _slider_render:  _slider_render.value        = float(Settings.graphics_render_distance)
	if _check_vsync:    _check_vsync.button_pressed = Settings.graphics_vsync
	if _check_grid:     _check_grid.button_pressed  = Settings.gameplay_show_grid
	if _opt_hotbar_rows: _opt_hotbar_rows.select(_get_hotbar_rows_index())

# ─────────────────────────────────────────────
# BUTTON HANDLERS
# ─────────────────────────────────────────────

func _on_resume_pressed() -> void:
	if _game_ref and _game_ref.has_method("close_pause_menu"):
		_game_ref.close_pause_menu()


func _on_save_pressed() -> void:
	_save_name_edit.text = SaveManager.get_default_manual_save_name()
	_save_dialog.visible = true
	_save_name_edit.grab_focus()

func _on_save_dialog_confirm() -> void:
	var name_text: String = _save_name_edit.text.strip_edges()
	if name_text.is_empty():
		name_text = SaveManager.get_default_manual_save_name()
	if _game_ref and _game_ref.has_method("save_manual"):
		_game_ref.save_manual(name_text)
	_save_dialog.visible = false

func _on_save_dialog_cancel() -> void:
	_save_dialog.visible = false

func _on_load_pressed() -> void:
	if _main_page:
		_main_page.visible = false
	_load_dialog.visible = true
	_populate_load_list()

func _populate_load_list() -> void:
	for child in _load_list_container.get_children():
		child.queue_free()

	var slots: Array = SaveManager.get_saved_slots()
	if slots.is_empty():
		_load_empty_label.visible = true
		_load_scroll.visible = false
		return

	_load_empty_label.visible = false
	_load_scroll.visible = true

	for entry in slots:
		var key: String = entry["key"]
		var display_name: String = entry.get("display_name", key)
		var btn := Button.new()
		btn.text = display_name
		btn.add_theme_font_size_override("font_size", 12)
		btn.custom_minimum_size = Vector2(0, 36)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_make_btn_style(btn, COLOR_BTN, COLOR_BTN_HOVER)
		btn.pressed.connect(_on_load_slot_pressed.bind(key))
		_load_list_container.add_child(btn)

func _on_load_slot_pressed(save_key: String) -> void:
	_load_dialog.visible = false
	if _main_page:
		_main_page.visible = true
	get_node("/root/Main").load_game(save_key)

func _on_load_dialog_cancel() -> void:
	_load_dialog.visible = false
	if _main_page:
		_main_page.visible = true


func _on_settings_pressed() -> void:
	_show_settings_page()

func _on_keybinds_pressed() -> void:
	_open_keybinds_overlay()

func _on_keybinds_reset_pressed() -> void:
	Settings.reset_to_defaults()
	_refresh_keybind_overlay()


func _on_settings_back_pressed() -> void:
	Settings.save()
	_show_main_page()


func _on_return_to_menu_pressed() -> void:
	# Game.gd._on_return_to_menu() auto-saves before the scene is freed
	EventBus.return_to_menu_requested.emit()


func _on_quit_pressed() -> void:
	get_tree().quit()
