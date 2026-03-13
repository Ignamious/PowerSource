## ModsScreen.gd
## ============================================================
## MODS SCREEN
## ============================================================
## Shows available mods and lets the player enable/disable them.
## Changes take effect on next game launch.
## ============================================================

extends Control

const COLOR_BG     := Color(0.05, 0.07, 0.12)
const COLOR_PANEL  := Color(0.08, 0.11, 0.18)
const COLOR_ACCENT := Color(0.90, 0.60, 0.08)
const COLOR_TEXT   := Color(0.88, 0.85, 0.78)
const COLOR_DIM    := Color(0.50, 0.48, 0.42)

var _mod_list_container: VBoxContainer = null
var _detail_panel: Control = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_populate_mod_list()

func setup(_params: Dictionary) -> void:
	pass

func _build_ui() -> void:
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
	title.text = "MODS"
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
	back_btn.pressed.connect(_on_back)
	add_child(back_btn)

	# Accent line
	var line := ColorRect.new()
	line.color = COLOR_ACCENT
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.anchor_top = 0.079; line.anchor_bottom = 0.082
	line.modulate.a = 0.7; line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(line)

	# Info label
	var info := Label.new()
	info.text = "Place mod folders in: %s/mods/\nChanges take effect on game restart." % OS.get_user_data_dir()
	info.set_anchors_preset(Control.PRESET_FULL_RECT)
	info.anchor_top = 0.085; info.anchor_bottom = 0.135
	info.offset_left = 20; info.offset_right = -120
	info.add_theme_font_size_override("font_size", 13)
	info.add_theme_color_override("font_color", COLOR_DIM)
	add_child(info)

	# Open mods folder button
	var open_btn := Button.new()
	open_btn.text = "Open Mods Folder"
	open_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	open_btn.anchor_left = 0.75; open_btn.anchor_right = 1.0
	open_btn.anchor_top = 0.085; open_btn.anchor_bottom = 0.135
	open_btn.offset_left = 5; open_btn.offset_right = -20
	open_btn.offset_top = 5; open_btn.offset_bottom = -5
	open_btn.add_theme_font_size_override("font_size", 14)
	open_btn.pressed.connect(func(): ModManager.open_mods_folder())
	add_child(open_btn)

	# Left panel: mod list
	var left_scroll := ScrollContainer.new()
	left_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	left_scroll.anchor_right = 0.45; left_scroll.anchor_top = 0.14
	left_scroll.anchor_bottom = 0.93
	left_scroll.offset_left = 20; left_scroll.offset_right = -5
	left_scroll.offset_top = 5; left_scroll.offset_bottom = -5
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(left_scroll)

	_mod_list_container = VBoxContainer.new()
	_mod_list_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mod_list_container.add_theme_constant_override("separation", 6)
	left_scroll.add_child(_mod_list_container)

	# Right panel: mod details
	_detail_panel = ColorRect.new()
	(_detail_panel as ColorRect).color = COLOR_PANEL
	_detail_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_detail_panel.anchor_left = 0.46; _detail_panel.anchor_top = 0.14
	_detail_panel.anchor_bottom = 0.93
	_detail_panel.offset_left = 5; _detail_panel.offset_right = -20
	_detail_panel.offset_top = 5; _detail_panel.offset_bottom = -5
	add_child(_detail_panel)

	var detail_label := Label.new()
	detail_label.text = "Select a mod to see details.\n\nMods can add new items, buildings,\nrecipes, and research to the game.\n\nTo install a mod, extract its folder\ninto the Mods directory."
	detail_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	detail_label.anchor_left = 0.46
	detail_label.offset_left = 25; detail_label.offset_top = 20
	detail_label.offset_right = -25
	detail_label.add_theme_font_size_override("font_size", 15)
	detail_label.add_theme_color_override("font_color", COLOR_DIM)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(detail_label)

func _populate_mod_list() -> void:
	if _mod_list_container == null:
		return

	var mods := ModManager.get_available_mods()

	if mods.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No mods found.\n\nPlace mod folders in:\n%s/mods/" % OS.get_user_data_dir()
		empty_label.add_theme_font_size_override("font_size", 15)
		empty_label.add_theme_color_override("font_color", COLOR_DIM)
		empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_mod_list_container.add_child(empty_label)
		return

	for mod in mods:
		_add_mod_entry(mod)

func _add_mod_entry(mod: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 52)
	row.add_theme_constant_override("separation", 10)

	var bg := StyleBoxFlat.new()
	bg.bg_color = COLOR_PANEL
	bg.corner_radius_top_left = 4; bg.corner_radius_top_right = 4
	bg.corner_radius_bottom_left = 4; bg.corner_radius_bottom_right = 4

	var mod_id: String = mod.get("id", "unknown")
	var is_enabled := ModManager.is_mod_enabled(mod_id)

	# Enable/disable toggle
	var toggle := CheckButton.new()
	toggle.button_pressed = is_enabled
	toggle.custom_minimum_size = Vector2(60, 0)
	toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	toggle.toggled.connect(func(v): ModManager.set_mod_enabled(mod_id, v))
	row.add_child(toggle)

	# Mod info
	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var name_label := Label.new()
	name_label.text = mod.get("name", mod_id)
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.add_theme_color_override("font_color", COLOR_TEXT)
	info_vbox.add_child(name_label)

	var meta_label := Label.new()
	meta_label.text = "v%s by %s" % [mod.get("version", "?"), mod.get("author", "Unknown")]
	meta_label.add_theme_font_size_override("font_size", 12)
	meta_label.add_theme_color_override("font_color", COLOR_DIM)
	info_vbox.add_child(meta_label)

	row.add_child(info_vbox)
	_mod_list_container.add_child(row)

func _on_back() -> void:
	get_node("/root/Main").go_back()
