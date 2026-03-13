## SettingsScreen.gd
## ============================================================
## SETTINGS SCREEN
## ============================================================
## Displays and edits all game settings: audio, graphics,
## gameplay, and accessibility. Changes are applied live and
## saved when the player clicks Apply or navigates away.
## ============================================================

extends Control

const COLOR_BG     := Color(0.05, 0.07, 0.12)
const COLOR_PANEL  := Color(0.08, 0.11, 0.18)
const COLOR_ACCENT := Color(0.90, 0.60, 0.08)
const COLOR_TEXT   := Color(0.88, 0.85, 0.78)
const COLOR_DIM    := Color(0.50, 0.48, 0.42)

# Tab tracking
var _current_tab: int = 0
var _tab_buttons: Array[Button] = []
var _tab_panels: Array[Control] = []

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()

func setup(_params: Dictionary) -> void:
	pass

func _build_ui() -> void:
	# Background
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# Title bar
	var title_bar := ColorRect.new()
	title_bar.color = Color(0.04, 0.06, 0.10, 0.95)
	title_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_bar.anchor_bottom = 0.08
	title_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title_bar)

	var title := Label.new()
	title.text = "SETTINGS"
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.anchor_right = 0.5; title.anchor_bottom = 0.08
	title.offset_left = 80
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", COLOR_ACCENT)
	add_child(title)

	# Back button
	var back_btn := Button.new()
	back_btn.text = "← Back"
	back_btn.set_anchors_preset(Control.PRESET_TOP_LEFT)
	back_btn.offset_right = 100; back_btn.offset_bottom = 44
	back_btn.offset_top = 12; back_btn.offset_left = 10
	back_btn.add_theme_font_size_override("font_size", 14)
	back_btn.pressed.connect(_on_back)
	add_child(back_btn)

	# Accent line
	var line := ColorRect.new()
	line.color = COLOR_ACCENT
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.anchor_top = 0.079; line.anchor_bottom = 0.082
	line.modulate.a = 0.7
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(line)

	# Tab bar
	var tab_names := ["Audio", "Graphics", "Gameplay", "Accessibility", "Keybinds"]
	var tab_bar := HBoxContainer.new()
	tab_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	tab_bar.anchor_top = 0.09; tab_bar.anchor_bottom = 0.15
	tab_bar.offset_left = 20; tab_bar.offset_right = -20
	tab_bar.offset_top = 5; tab_bar.offset_bottom = -5
	tab_bar.add_theme_constant_override("separation", 4)
	add_child(tab_bar)

	for i in range(tab_names.size()):
		var tab_btn := Button.new()
		tab_btn.text = tab_names[i]
		tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_btn.custom_minimum_size = Vector2(0, 36)
		tab_btn.add_theme_font_size_override("font_size", 16)
		tab_btn.pressed.connect(_switch_tab.bind(i))
		tab_bar.add_child(tab_btn)
		_tab_buttons.append(tab_btn)

	# Content panels (one per tab)
	for i in range(tab_names.size()):
		var panel := _build_tab_panel(i)
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)
		panel.anchor_top = 0.15; panel.anchor_bottom = 0.90
		panel.offset_left = 20; panel.offset_right = -20
		panel.offset_top = 5
		panel.visible = (i == 0)
		add_child(panel)
		_tab_panels.append(panel)

	# Apply/Reset buttons
	var bottom_bar := HBoxContainer.new()
	bottom_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bottom_bar.anchor_top = 0.91; bottom_bar.anchor_bottom = 1.0
	bottom_bar.offset_left = 20; bottom_bar.offset_right = -20
	bottom_bar.add_theme_constant_override("separation", 12)
	bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(bottom_bar)

	var apply_btn := Button.new()
	apply_btn.text = "Apply & Save"
	apply_btn.custom_minimum_size = Vector2(180, 44)
	apply_btn.add_theme_font_size_override("font_size", 18)
	apply_btn.pressed.connect(_on_apply)
	bottom_bar.add_child(apply_btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset Defaults"
	reset_btn.custom_minimum_size = Vector2(180, 44)
	reset_btn.add_theme_font_size_override("font_size", 18)
	reset_btn.pressed.connect(_on_reset_defaults)
	bottom_bar.add_child(reset_btn)

	_switch_tab(0)

func _build_tab_panel(tab_index: int) -> Control:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 16)
	scroll.add_child(vbox)

	match tab_index:
		0: _build_audio_tab(vbox)
		1: _build_graphics_tab(vbox)
		2: _build_gameplay_tab(vbox)
		3: _build_accessibility_tab(vbox)
		4: _build_keybinds_tab(vbox)

	return scroll

func _build_audio_tab(vbox: VBoxContainer) -> void:
	_add_slider_row(vbox, "Master Volume",  Settings.audio_master_volume,
		func(v): Settings.audio_master_volume = v)
	_add_slider_row(vbox, "Music Volume",   Settings.audio_music_volume,
		func(v): Settings.audio_music_volume = v)
	_add_slider_row(vbox, "SFX Volume",     Settings.audio_sfx_volume,
		func(v): Settings.audio_sfx_volume = v)
	_add_slider_row(vbox, "Ambient Volume", Settings.audio_ambient_volume,
		func(v): Settings.audio_ambient_volume = v)

func _build_graphics_tab(vbox: VBoxContainer) -> void:
	_add_option_row(vbox, "Quality", ["Low", "Medium", "High", "Ultra"],
		Settings.graphics_quality, func(v): Settings.graphics_quality = v)
	_add_checkbox_row(vbox, "Shadows", Settings.graphics_shadows,
		func(v): Settings.graphics_shadows = v)
	_add_option_row(vbox, "Anti-Aliasing", ["None", "FXAA", "MSAA 2x", "MSAA 4x"],
		Settings.graphics_antialiasing, func(v): Settings.graphics_antialiasing = v)
	_add_checkbox_row(vbox, "V-Sync", Settings.graphics_vsync,
		func(v): Settings.graphics_vsync = v)
	_add_checkbox_row(vbox, "Particles", Settings.graphics_particles,
		func(v): Settings.graphics_particles = v)
	_add_option_row(vbox, "Render Distance (chunks)",
		["1", "2", "3 (Default)", "4", "5"],
		Settings.graphics_render_distance - 1,
		func(v): Settings.graphics_render_distance = v + 1)

func _build_gameplay_tab(vbox: VBoxContainer) -> void:
	_add_checkbox_row(vbox, "Show Building Grid", Settings.gameplay_show_grid,
		func(v): Settings.gameplay_show_grid = v)
	_add_checkbox_row(vbox, "Enable Tooltips", Settings.gameplay_tooltips,
		func(v): Settings.gameplay_tooltips = v)
	_add_checkbox_row(vbox, "Edge Scrolling", Settings.gameplay_edge_scroll,
		func(v): Settings.gameplay_edge_scroll = v)
	_add_slider_row(vbox, "Camera Speed", Settings.gameplay_camera_speed,
		func(v): Settings.gameplay_camera_speed = v, 0.1, 3.0)
	_add_option_row(vbox, "Autosave Interval",
		["Off", "1 minute", "5 minutes (Default)", "10 minutes", "30 minutes"],
		_autosave_to_option(Settings.gameplay_autosave_interval),
		func(v): Settings.gameplay_autosave_interval = _option_to_autosave(v))

func _build_accessibility_tab(vbox: VBoxContainer) -> void:
	_add_option_row(vbox, "Colorblind Mode",
		["None", "Deuteranopia", "Protanopia", "Tritanopia"],
		Settings.accessibility_colorblind_mode,
		func(v): Settings.accessibility_colorblind_mode = v)
	_add_checkbox_row(vbox, "Screen Shake", Settings.accessibility_screen_shake,
		func(v): Settings.accessibility_screen_shake = v)
	_add_checkbox_row(vbox, "Flashing Lights", Settings.accessibility_flashing_lights,
		func(v): Settings.accessibility_flashing_lights = v)

# ─── Keybinds tab ──────────────────────────────────────────

## The button currently waiting for a keypress to rebind
var _rebind_action_id: String = ""
var _rebind_slot: int = 0
var _rebind_btn: Button = null
var _rebind_prev_text: String = ""

func _build_keybinds_tab(vbox: VBoxContainer) -> void:
	## Group actions by category
	var by_cat: Dictionary = {}
	for action_id: String in Settings.keybind_meta:
		var meta: Dictionary = Settings.keybind_meta[action_id]
		var cat: String = meta.get("category", "General")
		if not by_cat.has(cat):
			by_cat[cat] = []
		by_cat[cat].append(action_id)

	## Sort categories
	var cats: Array = by_cat.keys()
	cats.sort()

	## Column header row
	var col_hdr := HBoxContainer.new()
	col_hdr.add_theme_constant_override("separation", 8)
	vbox.add_child(col_hdr)
	var _ch_action := Label.new()
	_ch_action.text = "Action"
	_ch_action.custom_minimum_size = Vector2(180, 0)
	_ch_action.add_theme_font_size_override("font_size", 11)
	_ch_action.add_theme_color_override("font_color", COLOR_ACCENT)
	col_hdr.add_child(_ch_action)
	for ch_label: String in ["Primary", "Alt", ""]:
		var ch := Label.new()
		ch.text = ch_label
		ch.custom_minimum_size = Vector2(120 if ch_label != "" else 36, 0)
		ch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ch.add_theme_font_size_override("font_size", 11)
		ch.add_theme_color_override("font_color", COLOR_ACCENT)
		col_hdr.add_child(ch)

	for cat: String in cats:
		## Category header
		var hdr := Label.new()
		hdr.text = cat.to_upper()
		hdr.add_theme_font_size_override("font_size", 13)
		hdr.add_theme_color_override("font_color", COLOR_ACCENT)
		hdr.add_theme_constant_override("margin_top", 8)
		vbox.add_child(hdr)

		## Separator line
		var sep := HSeparator.new()
		sep.modulate = Color(COLOR_ACCENT, 0.3)
		vbox.add_child(sep)

		## Sort actions within category
		var actions: Array = by_cat[cat]
		actions.sort()

		for action_id: String in actions:
			_add_keybind_row(vbox, action_id)

	## Hint at bottom
	var hint := Label.new()
	hint.text = "Click a key button, then press any key to rebind."
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", COLOR_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)

func _add_keybind_row(parent: VBoxContainer, action_id: String) -> void:
	var meta: Dictionary = Settings.keybind_meta.get(action_id, {})
	var label_text: String = meta.get("label", action_id)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(180, 0)
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(lbl)

	## Primary and Alt key buttons
	var primary_btn := Button.new()
	primary_btn.custom_minimum_size = Vector2(120, 32)
	primary_btn.add_theme_font_size_override("font_size", 13)
	primary_btn.text = Settings.get_key_display(action_id, 0)
	primary_btn.pressed.connect(_start_rebind.bind(action_id, 0, primary_btn))
	row.add_child(primary_btn)

	var alt_btn := Button.new()
	alt_btn.custom_minimum_size = Vector2(120, 32)
	alt_btn.add_theme_font_size_override("font_size", 13)
	alt_btn.text = Settings.get_key_display(action_id, 1)
	alt_btn.pressed.connect(_start_rebind.bind(action_id, 1, alt_btn))
	row.add_child(alt_btn)

	var reset_btn := Button.new()
	reset_btn.text = "↺"
	reset_btn.custom_minimum_size = Vector2(36, 32)
	reset_btn.add_theme_font_size_override("font_size", 14)
	reset_btn.pressed.connect(_reset_single_keybind.bind(action_id, primary_btn, alt_btn))
	row.add_child(reset_btn)

func _start_rebind(action_id: String, slot: int, btn: Button) -> void:
	## Cancel any existing rebind capture
	if _rebind_btn != null:
		_rebind_btn.text = _rebind_prev_text
		_rebind_btn.remove_theme_color_override("font_color")
	_rebind_action_id = action_id
	_rebind_slot = slot
	_rebind_btn = btn
	_rebind_prev_text = btn.text
	btn.text = "[ Press a key... ]"
	btn.add_theme_color_override("font_color", COLOR_ACCENT)
	set_process_unhandled_key_input(true)

func _unhandled_key_input(event: InputEvent) -> void:
	if _rebind_action_id == "":
		return
	if not event is InputEventKey:
		return
	if not event.pressed:
		return

	## Escape cancels the rebind
	if event.keycode == KEY_ESCAPE:
		if _rebind_btn != null:
			_rebind_btn.text = _rebind_prev_text
			_rebind_btn.remove_theme_color_override("font_color")
		_rebind_action_id = ""
		_rebind_btn = null
		set_process_unhandled_key_input(false)
		get_viewport().set_input_as_handled()
		return

	## Commit the new keybind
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
	get_viewport().set_input_as_handled()

func _reset_single_keybind(action_id: String, primary_btn: Button, alt_btn: Button) -> void:
	## Reload defaults and pick just this action
	var file := FileAccess.open(Settings.KEYBINDS_DEFAULT_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return
	var entry: Dictionary = parsed.get("actions", {}).get(action_id, {})
	var default_keys: Array = entry.get("keys", [])
	if default_keys.is_empty():
		return
	Settings.keybinds[action_id] = default_keys
	Settings.key_modifiers[action_id] = entry.get("key_modifiers", [])
	Settings.apply_keybinds()
	Settings.save()
	primary_btn.text = Settings.get_key_display(action_id, 0)
	alt_btn.text = Settings.get_key_display(action_id, 1)

# ─── Widget helpers ──────────────────────────────────────────

func _add_slider_row(parent: VBoxContainer, label_text: String, initial: float,
		on_change: Callable, min_val: float = 0.0, max_val: float = 1.0) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(220, 0)
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(lbl)

	var slider := HSlider.new()
	slider.min_value = min_val; slider.max_value = max_val
	slider.step = 0.01; slider.value = initial
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(200, 0)
	slider.value_changed.connect(func(v): on_change.call(v))
	row.add_child(slider)

	var val_lbl := Label.new()
	val_lbl.custom_minimum_size = Vector2(50, 0)
	val_lbl.text = "%.0f%%" % (initial * 100.0)
	val_lbl.add_theme_font_size_override("font_size", 14)
	val_lbl.add_theme_color_override("font_color", COLOR_ACCENT)
	row.add_child(val_lbl)
	slider.value_changed.connect(func(v): val_lbl.text = "%.0f%%" % (v * 100.0))

func _add_checkbox_row(parent: VBoxContainer, label_text: String, initial: bool,
		on_change: Callable) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(lbl)

	var cb := CheckButton.new()
	cb.button_pressed = initial
	cb.toggled.connect(func(v): on_change.call(v))
	row.add_child(cb)

func _add_option_row(parent: VBoxContainer, label_text: String, options: Array,
		initial: int, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(220, 0)
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(lbl)

	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for o in options:
		opt.add_item(o)
	opt.select(clampi(initial, 0, options.size() - 1))
	opt.item_selected.connect(func(v): on_change.call(v))
	row.add_child(opt)

func _switch_tab(index: int) -> void:
	_current_tab = index
	for i in range(_tab_panels.size()):
		_tab_panels[i].visible = (i == index)
	# TODO: style active tab button

func _autosave_to_option(seconds: float) -> int:
	if seconds <= 0: return 0
	if seconds <= 60: return 1
	if seconds <= 300: return 2
	if seconds <= 600: return 3
	return 4

func _option_to_autosave(option: int) -> float:
	match option:
		0: return 0.0
		1: return 60.0
		2: return 300.0
		3: return 600.0
		4: return 1800.0
	return 300.0

func _on_apply() -> void:
	Settings.save()
	EventBus.show_notification.emit("Settings saved!", "success", 2.0)

func _on_reset_defaults() -> void:
	Settings.reset_to_defaults()
	# Rebuild to reflect new values (simple approach)
	get_node("/root/Main").go_to("settings", {}, false)

func _on_back() -> void:
	Settings.save()
	get_node("/root/Main").go_back()
