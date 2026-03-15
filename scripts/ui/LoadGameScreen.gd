## LoadGameScreen.gd
## ============================================================
## LOAD GAME SCREEN
## ============================================================
## Lists all saved games (from Documents/PowerSource/saves).
## User picks one to load, or Back to return to main menu.
## ============================================================

extends Control

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const COLOR_BUTTON_NL := Color(0.12, 0.16, 0.24)
const COLOR_BUTTON_HV := Color(0.20, 0.28, 0.40)
const COLOR_BUTTON_PR := Color(0.25, 0.35, 0.50)
const COLOR_ACCENT := Color(0.90, 0.60, 0.08)
const COLOR_ACCENT2 := Color(0.20, 0.75, 0.45)
const COLOR_BUTTON_TX := Color(0.90, 0.88, 0.82)
const COLOR_BUTTON_DS := Color(0.40, 0.40, 0.40)

# ─────────────────────────────────────────────
# NODE REFERENCES
# ─────────────────────────────────────────────

@onready var _title: Label = $CenterContainer/MainVBox/Title
@onready var _list_container: VBoxContainer = $CenterContainer/MainVBox/ScrollContainer/ListVBox
@onready var _empty_label: Label = $CenterContainer/MainVBox/EmptyLabel
@onready var _scroll: ScrollContainer = $CenterContainer/MainVBox/ScrollContainer
@onready var _back_btn: Button = $CenterContainer/MainVBox/BackButton

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_apply_button_style(_back_btn, COLOR_BUTTON_NL)
	_back_btn.pressed.connect(_on_back_pressed)
	_populate_list()

# ─────────────────────────────────────────────
# LIST POPULATION
# ─────────────────────────────────────────────

func _populate_list() -> void:
	# Clear existing list items (except we're not creating them in code; we create one per save)
	for child in _list_container.get_children():
		child.queue_free()

	var slots: Array = SaveManager.get_saved_slots()

	if slots.is_empty():
		_empty_label.visible = true
		_scroll.visible = false
		return

	_empty_label.visible = false
	_scroll.visible = true

	for entry in slots:
		var key: String = entry["key"]
		var display_name: String = entry.get("display_name", key)
		var meta: Dictionary = entry["meta"]
		var save_time_str: String = SaveManager.get_save_time_string_from_meta(meta)
		var play_time_str: String = SaveManager.get_play_time_string_from_meta(meta)
		var seed_str: String = meta.get("seed", "—")
		var line: String = "%s  ·  %s  ·  %s  ·  Seed: %s" % [display_name, save_time_str, play_time_str, seed_str]

		var btn := Button.new()
		btn.text = line
		btn.custom_minimum_size = Vector2(0, 48)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_apply_button_style(btn, COLOR_BUTTON_NL)
		btn.pressed.connect(_on_slot_pressed.bind(key))
		_list_container.add_child(btn)

# ─────────────────────────────────────────────
# BUTTON STYLING
# ─────────────────────────────────────────────

func _apply_button_style(btn: Button, bg_color: Color) -> void:
	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = bg_color
	style_normal.border_color = COLOR_ACCENT.darkened(0.4)
	style_normal.set_border_width_all(2)
	style_normal.set_corner_radius_all(4)
	style_normal.set_content_margin_all(6)
	style_normal.content_margin_left = 16
	style_normal.content_margin_right = 16

	var style_hover := style_normal.duplicate() as StyleBoxFlat
	style_hover.bg_color = COLOR_BUTTON_HV
	style_hover.border_color = COLOR_ACCENT
	style_hover.set_border_width_all(3)

	var style_pressed := style_normal.duplicate() as StyleBoxFlat
	style_pressed.bg_color = COLOR_BUTTON_PR
	style_pressed.border_color = COLOR_ACCENT2

	var style_disabled := style_normal.duplicate() as StyleBoxFlat
	style_disabled.bg_color = Color(0.08, 0.08, 0.08)
	style_disabled.border_color = Color(0.20, 0.20, 0.20)

	btn.add_theme_stylebox_override("normal", style_normal)
	btn.add_theme_stylebox_override("hover", style_hover)
	btn.add_theme_stylebox_override("pressed", style_pressed)
	btn.add_theme_stylebox_override("disabled", style_disabled)
	btn.add_theme_stylebox_override("focus", style_hover)

	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", COLOR_BUTTON_TX)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", COLOR_ACCENT2)
	btn.add_theme_color_override("font_disabled_color", COLOR_BUTTON_DS)

# ─────────────────────────────────────────────
# SIGNALS
# ─────────────────────────────────────────────

func _on_back_pressed() -> void:
	get_node("/root/Main").go_back()

func _on_slot_pressed(save_key: String) -> void:
	get_node("/root/Main").load_game(save_key)
