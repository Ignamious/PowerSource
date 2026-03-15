## NewGameScreen.gd
## ============================================================
## NEW GAME SETUP SCREEN
## ============================================================
## Lets the player configure a new game:
##   - Enter or randomize a seed (alpha-numeric, max 32 chars)
##   - See a live preview of the generated world
##   - Click Play to start
##
## SEED FORMAT:
## ------------
## Alpha-numeric characters A-Z and 0-9, up to 32 characters.
## Same seed always produces the same world.
## The random seed generator creates memorable seeds like "VOLCANO7".
##
## WORLD PREVIEW:
## --------------
## When the seed changes, a background thread generates a 256x256
## color image showing terrain and resource deposits.
## The preview updates 300ms after the player stops typing (debounce).
##
## The preview shows a 16x16 chunk area centered on spawn.
## Colors match the in-game tile colors.
## A white cross marks the player's starting position.
## ============================================================

extends Control

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Maximum seed length
const MAX_SEED_LENGTH := 32

## Characters allowed in a seed
const VALID_SEED_CHARS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

## How many chunks to preview (NxN square centered on origin)
const PREVIEW_CHUNKS := 16

## Delay after typing before regenerating preview (seconds)
const PREVIEW_DEBOUNCE := 0.35

## Preview display size in the UI (pixels)
const PREVIEW_DISPLAY_SIZE := 480

## Color palette (matching WorldGenerator)
const COLOR_BG := Color(0.05, 0.07, 0.12)
const COLOR_PANEL := Color(0.08, 0.11, 0.18)
const COLOR_ACCENT := Color(0.90, 0.60, 0.08)
const COLOR_ACCENT2 := Color(0.20, 0.75, 0.45)
const COLOR_TEXT := Color(0.88, 0.85, 0.78)
const COLOR_DIM := Color(0.50, 0.48, 0.42)

## Legend entries: [display_name, color]
const LEGEND_ENTRIES := [
	["Deep Water",      Color(0.05, 0.15, 0.35)],
	["Shallow Water",   Color(0.15, 0.38, 0.65)],
	["Shoreline",       Color(0.55, 0.50, 0.38)],
	["Beach",           Color(0.90, 0.85, 0.65)],
	["Sand",            Color(0.78, 0.72, 0.52)],
	["Desert",          Color(0.85, 0.75, 0.45)],
	["Dirt",            Color(0.48, 0.35, 0.20)],
	["Grass",           Color(0.24, 0.48, 0.22)],
	["Swamp",           Color(0.22, 0.32, 0.18)],
	["Barren Plains",   Color(0.62, 0.58, 0.42)],
	["Verdant Plains",  Color(0.45, 0.60, 0.30)],
	["Lush Plains",     Color(0.30, 0.55, 0.20)],
	["Iron Ore",        Color(0.75, 0.40, 0.15)],
	["Copper Ore",      Color(0.88, 0.55, 0.18)],
	["Coal",            Color(0.08, 0.07, 0.06)],
	["Silver (Rare)",   Color(0.80, 0.80, 0.88)],
	["Gold (V.Rare)",   Color(0.98, 0.85, 0.05)],
	["Oil",             Color(0.08, 0.05, 0.08)],
	["Thorium (Rare)",  Color(0.40, 0.65, 0.40)],
	["Uranium (V.Rare)",Color(0.25, 0.90, 0.25)],
]

## Preset definitions
const PRESETS := {
	"normal":         {"label": "Normal",          "moisture": 50, "resource_spacing": 100, "richness": 100},
	"mass_transit":   {"label": "Mass Transit",    "moisture": 50, "resource_spacing": 150, "richness": 125},
	"chaos":          {"label": "Chaos",           "moisture": 50, "resource_spacing": 100, "richness": 100},
	"island_hopping": {"label": "Island Hopping",  "moisture": 80, "resource_spacing": 100, "richness": 100},
}

# ─────────────────────────────────────────────
# NODE REFERENCES
# ─────────────────────────────────────────────

var _seed_input: LineEdit = null
var _game_name_input: LineEdit = null
var _preview_texture_rect: TextureRect = null
var _loading_label: Label = null
var _play_button: Button = null
var _seed_info_label: Label = null
var _moisture_slider: HSlider = null
var _moisture_label: Label = null
var _spacing_slider: HSlider = null
var _spacing_label: Label = null
var _richness_slider: HSlider = null
var _richness_label: Label = null
var _preset_buttons: Dictionary = {}
var _current_preset: String = "normal"

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Timer for debouncing preview updates
var _debounce_timer: float = 0.0
var _debounce_active: bool = false

## Thread for generating the preview in the background
var _preview_thread: Thread = null

## Mutex to safely pass data between threads
var _preview_mutex: Mutex = Mutex.new()

## Flag: is the thread currently generating?
var _generating: bool = false

## The seed that the thread is generating for (check against current seed on done)
var _generating_seed: String = ""

## Current world seed (normalized to uppercase)
var _current_seed: String = ""

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	# Generate an initial random seed on first open
	_randomize_seed()

func _process(delta: float) -> void:
	# Handle debounce timer for preview updates
	if _debounce_active:
		_debounce_timer -= delta
		if _debounce_timer <= 0.0:
			_debounce_active = false
			_request_preview_update()

# ─────────────────────────────────────────────
# SETUP (called by Main when navigating here)
# ─────────────────────────────────────────────

func setup(_params: Dictionary) -> void:
	# Nothing needed for new game screen
	pass

# ─────────────────────────────────────────────
# UI CONSTRUCTION
# ─────────────────────────────────────────────

func _build_ui() -> void:
	# ── BACKGROUND ────────────────────────────────────────────
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# ── TITLE BAR ─────────────────────────────────────────────
	var title_bar := _make_panel_rect(Rect2(0, 0, 1, 0.08))
	title_bar.color = Color(0.04, 0.06, 0.10, 0.95)
	add_child(title_bar)

	var title_label := Label.new()
	title_label.text = "NEW GAME"
	title_label.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	title_label.anchor_right = 0.5
	title_label.anchor_top = 0.0
	title_label.anchor_bottom = 0.08
	title_label.offset_left = 80
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 32)
	title_label.add_theme_color_override("font_color", COLOR_ACCENT)
	add_child(title_label)

	# Accent line under title bar
	var accent_line := ColorRect.new()
	accent_line.color = COLOR_ACCENT
	accent_line.set_anchors_preset(Control.PRESET_FULL_RECT)
	accent_line.anchor_top = 0.079
	accent_line.anchor_bottom = 0.082
	accent_line.modulate.a = 0.7
	accent_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(accent_line)

	# ── BACK BUTTON ───────────────────────────────────────────
	var back_btn := _make_icon_button("← Back", _on_back_pressed)
	back_btn.set_anchors_preset(Control.PRESET_TOP_LEFT)
	back_btn.offset_right = 100
	back_btn.offset_bottom = 50
	back_btn.offset_top = 15
	back_btn.offset_left = 10
	add_child(back_btn)

	# ── LEFT PANEL: SEED INPUT ─────────────────────────────────
	# Panel background
	var left_panel := ColorRect.new()
	left_panel.color = COLOR_PANEL
	left_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	left_panel.anchor_right = 0.35
	left_panel.anchor_top = 0.09
	left_panel.anchor_bottom = 0.92
	left_panel.offset_left = 20
	left_panel.offset_right = -10
	left_panel.offset_top = 10
	left_panel.offset_bottom = -10
	add_child(left_panel)

	# Content VBox for left panel
	var left_vbox := VBoxContainer.new()
	left_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	left_vbox.anchor_right = 0.35
	left_vbox.anchor_top = 0.09
	left_vbox.anchor_bottom = 0.92
	left_vbox.offset_left = 40
	left_vbox.offset_right = -20
	left_vbox.offset_top = 25
	left_vbox.offset_bottom = -20
	left_vbox.add_theme_constant_override("separation", 12)
	add_child(left_vbox)

	# Section header
	_add_section_header(left_vbox, "WORLD SEED")

	# Seed label
	var seed_desc := Label.new()
	seed_desc.text = "Enter up to 32 alphanumeric characters\n(A-Z, 0-9). Same seed = same world."
	seed_desc.add_theme_font_size_override("font_size", 13)
	seed_desc.add_theme_color_override("font_color", COLOR_DIM)
	seed_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_vbox.add_child(seed_desc)

	# Seed input row (LineEdit + Randomize button)
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 8)
	left_vbox.add_child(seed_row)

	_seed_input = LineEdit.new()
	_seed_input.max_length = MAX_SEED_LENGTH
	_seed_input.placeholder_text = "Enter seed..."
	_seed_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_input.custom_minimum_size = Vector2(0, 44)
	_seed_input.add_theme_font_size_override("font_size", 18)
	_style_line_edit(_seed_input)
	_seed_input.text_changed.connect(_on_seed_text_changed)
	seed_row.add_child(_seed_input)

	var randomize_btn := _make_small_button("⟳", _on_randomize_pressed)
	randomize_btn.tooltip_text = "Generate a random seed"
	randomize_btn.custom_minimum_size = Vector2(44, 44)
	seed_row.add_child(randomize_btn)

	# Seed info (character count, validity)
	_seed_info_label = Label.new()
	_seed_info_label.text = "0 / 32 characters"
	_seed_info_label.add_theme_font_size_override("font_size", 12)
	_seed_info_label.add_theme_color_override("font_color", COLOR_DIM)
	left_vbox.add_child(_seed_info_label)

	# Divider
	left_vbox.add_child(_make_divider())

	# ── GAME NAME ─────────────────────────────────────────────
	_add_section_header(left_vbox, "GAME NAME")

	_game_name_input = LineEdit.new()
	_game_name_input.placeholder_text = "My Game"
	_game_name_input.max_length = 64
	_game_name_input.custom_minimum_size = Vector2(0, 36)
	_game_name_input.add_theme_font_size_override("font_size", 15)
	_style_line_edit(_game_name_input)
	left_vbox.add_child(_game_name_input)

	left_vbox.add_child(_make_divider())

	# ── PRESETS ───────────────────────────────────────────────
	_add_section_header(left_vbox, "PRESETS")

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 6)
	left_vbox.add_child(preset_row)

	for preset_id in PRESETS:
		var pdef: Dictionary = PRESETS[preset_id]
		var btn := Button.new()
		btn.text = pdef["label"]
		btn.toggle_mode = true
		btn.button_pressed = (preset_id == "normal")
		btn.add_theme_font_size_override("font_size", 12)
		btn.custom_minimum_size = Vector2(0, 28)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_secondary_button(btn)
		btn.pressed.connect(_on_preset_selected.bind(preset_id))
		preset_row.add_child(btn)
		_preset_buttons[preset_id] = btn

	left_vbox.add_child(_make_divider())

	# ── WORLD SETTINGS ────────────────────────────────────────
	_add_section_header(left_vbox, "WORLD SETTINGS")

	# Moisture slider
	var moisture_row := _make_slider_row("Moisture:", 0, 80, 50)
	_moisture_slider = moisture_row[0]
	_moisture_label = moisture_row[1]
	_moisture_slider.value_changed.connect(_on_moisture_changed)
	left_vbox.add_child(moisture_row[2])

	# Resource Spacing slider
	var spacing_row := _make_slider_row("Spacing:", 50, 200, 100)
	_spacing_slider = spacing_row[0]
	_spacing_label = spacing_row[1]
	_spacing_slider.value_changed.connect(_on_spacing_changed)
	left_vbox.add_child(spacing_row[2])

	# Richness slider
	var richness_row := _make_slider_row("Richness:", 50, 200, 100)
	_richness_slider = richness_row[0]
	_richness_label = richness_row[1]
	_richness_slider.value_changed.connect(_on_richness_changed)
	left_vbox.add_child(richness_row[2])

	left_vbox.add_child(_make_divider())

	# ── LEGEND ────────────────────────────────────────────────
	_add_section_header(left_vbox, "MAP LEGEND")

	var legend_scroll := ScrollContainer.new()
	legend_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	legend_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_vbox.add_child(legend_scroll)

	var legend_vbox := VBoxContainer.new()
	legend_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend_vbox.add_theme_constant_override("separation", 3)
	legend_scroll.add_child(legend_vbox)

	for entry in LEGEND_ENTRIES:
		_add_legend_entry(legend_vbox, entry[0], entry[1])

	# ── RIGHT PANEL: WORLD PREVIEW ────────────────────────────
	var right_panel := ColorRect.new()
	right_panel.color = COLOR_PANEL
	right_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	right_panel.anchor_left = 0.36
	right_panel.anchor_top = 0.09
	right_panel.anchor_bottom = 0.92
	right_panel.offset_left = 10
	right_panel.offset_right = -20
	right_panel.offset_top = 10
	right_panel.offset_bottom = -10
	add_child(right_panel)

	# Preview header
	var preview_header := Label.new()
	preview_header.text = "WORLD PREVIEW"
	preview_header.set_anchors_preset(Control.PRESET_FULL_RECT)
	preview_header.anchor_left = 0.36
	preview_header.anchor_right = 1.0
	preview_header.anchor_top = 0.09
	preview_header.anchor_bottom = 0.155
	preview_header.offset_left = 20
	preview_header.offset_top = 10
	preview_header.add_theme_font_size_override("font_size", 18)
	preview_header.add_theme_color_override("font_color", COLOR_ACCENT)
	add_child(preview_header)

	var preview_desc := Label.new()
	preview_desc.text = "16 × 16 chunks centered on spawn  |  White marker = starting position"
	preview_desc.set_anchors_preset(Control.PRESET_FULL_RECT)
	preview_desc.anchor_left = 0.36
	preview_desc.anchor_right = 1.0
	preview_desc.anchor_top = 0.145
	preview_desc.anchor_bottom = 0.185
	preview_desc.offset_left = 20
	preview_desc.add_theme_font_size_override("font_size", 12)
	preview_desc.add_theme_color_override("font_color", COLOR_DIM)
	add_child(preview_desc)

	# Preview image container (centered in right panel, square)
	var preview_container := CenterContainer.new()
	preview_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	preview_container.anchor_left = 0.36
	preview_container.anchor_top = 0.185
	preview_container.anchor_bottom = 0.91
	preview_container.offset_left = 10
	preview_container.offset_right = -20
	preview_container.offset_bottom = -10
	add_child(preview_container)

	# The TextureRect that displays the preview image
	_preview_texture_rect = TextureRect.new()
	_preview_texture_rect.custom_minimum_size = Vector2(PREVIEW_DISPLAY_SIZE, PREVIEW_DISPLAY_SIZE)
	_preview_texture_rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	_preview_texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# Nearest-neighbor filtering keeps pixels crisp
	_preview_texture_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview_container.add_child(_preview_texture_rect)

	# Loading overlay label (shown while generating)
	_loading_label = Label.new()
	_loading_label.text = "Generating..."
	_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_loading_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_label.anchor_left = 0.36
	_loading_label.anchor_top = 0.3
	_loading_label.anchor_bottom = 0.6
	_loading_label.add_theme_font_size_override("font_size", 24)
	_loading_label.add_theme_color_override("font_color", COLOR_ACCENT)
	_loading_label.visible = false
	add_child(_loading_label)

	# ── BOTTOM BAR: PLAY BUTTON ───────────────────────────────
	var bottom_bar := ColorRect.new()
	bottom_bar.color = Color(0.04, 0.06, 0.10, 0.95)
	bottom_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bottom_bar.anchor_top = 0.92
	bottom_bar.anchor_bottom = 1.0
	add_child(bottom_bar)

	var bottom_line := ColorRect.new()
	bottom_line.color = COLOR_ACCENT
	bottom_line.set_anchors_preset(Control.PRESET_FULL_RECT)
	bottom_line.anchor_top = 0.918
	bottom_line.anchor_bottom = 0.921
	bottom_line.modulate.a = 0.7
	bottom_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bottom_line)

	var bottom_center := CenterContainer.new()
	bottom_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bottom_center.anchor_top = 0.92
	bottom_center.anchor_bottom = 1.0
	add_child(bottom_center)

	_play_button = Button.new()
	_play_button.text = "▶  PLAY"
	_play_button.custom_minimum_size = Vector2(300, 54)
	_play_button.add_theme_font_size_override("font_size", 24)
	_style_play_button(_play_button)
	_play_button.pressed.connect(_on_play_pressed)
	bottom_center.add_child(_play_button)

# ─────────────────────────────────────────────
# HELPER UI BUILDERS
# ─────────────────────────────────────────────

func _make_panel_rect(anchor_rect: Rect2) -> ColorRect:
	var r := ColorRect.new()
	r.anchor_left = anchor_rect.position.x
	r.anchor_top = anchor_rect.position.y
	r.anchor_right = anchor_rect.position.x + anchor_rect.size.x
	r.anchor_bottom = anchor_rect.position.y + anchor_rect.size.y
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

func _add_section_header(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", COLOR_ACCENT)
	parent.add_child(label)

func _add_legend_entry(parent: Control, name: String, color: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	# Color swatch
	var swatch := ColorRect.new()
	swatch.color = color
	swatch.custom_minimum_size = Vector2(20, 14)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Black border
	var swatch_style := StyleBoxFlat.new()
	swatch_style.bg_color = color
	swatch_style.border_color = Color(0, 0, 0, 0.5)
	swatch_style.border_width_left = 1; swatch_style.border_width_right = 1
	swatch_style.border_width_top = 1; swatch_style.border_width_bottom = 1
	row.add_child(swatch)

	# Label
	var lbl := Label.new()
	lbl.text = name
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(lbl)

func _make_divider() -> HSeparator:
	var sep := HSeparator.new()
	var sep_style := StyleBoxFlat.new()
	sep_style.bg_color = Color(0.20, 0.22, 0.28)
	sep_style.content_margin_top = 4; sep_style.content_margin_bottom = 4
	sep.add_theme_stylebox_override("separator", sep_style)
	return sep

func _make_icon_button(text: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_size_override("font_size", 14)
	_style_secondary_button(btn)
	btn.pressed.connect(callback)
	return btn

func _make_small_button(text: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_size_override("font_size", 22)
	_style_secondary_button(btn)
	btn.pressed.connect(callback)
	return btn

func _style_line_edit(edit: LineEdit) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.14)
	style.border_color = COLOR_ACCENT.darkened(0.5)
	style.border_width_left = 2; style.border_width_right = 2
	style.border_width_top = 2; style.border_width_bottom = 2
	style.corner_radius_top_left = 4; style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4; style.corner_radius_bottom_right = 4
	style.content_margin_left = 10; style.content_margin_right = 10
	style.content_margin_top = 6; style.content_margin_bottom = 6
	edit.add_theme_stylebox_override("normal", style)

	var focus_style := style.duplicate() as StyleBoxFlat
	focus_style.border_color = COLOR_ACCENT
	focus_style.border_width_left = 2; focus_style.border_width_right = 2
	focus_style.border_width_top = 2; focus_style.border_width_bottom = 2
	edit.add_theme_stylebox_override("focus", focus_style)

	edit.add_theme_color_override("font_color", Color.WHITE)
	edit.add_theme_color_override("font_placeholder_color", Color(0.40, 0.38, 0.35))
	edit.add_theme_color_override("caret_color", COLOR_ACCENT)
	edit.add_theme_color_override("selection_color", COLOR_ACCENT.darkened(0.3))

func _style_secondary_button(btn: Button) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.10, 0.14, 0.20)
	s.border_color = Color(0.25, 0.30, 0.40)
	s.border_width_left = 1; s.border_width_right = 1
	s.border_width_top = 1; s.border_width_bottom = 1
	s.corner_radius_top_left = 4; s.corner_radius_top_right = 4
	s.corner_radius_bottom_left = 4; s.corner_radius_bottom_right = 4
	s.content_margin_left = 10; s.content_margin_right = 10
	btn.add_theme_stylebox_override("normal", s)
	var sh := s.duplicate() as StyleBoxFlat
	sh.bg_color = Color(0.15, 0.22, 0.32)
	sh.border_color = COLOR_ACCENT.darkened(0.2)
	btn.add_theme_stylebox_override("hover", sh)
	var sp := s.duplicate() as StyleBoxFlat
	sp.bg_color = Color(0.20, 0.28, 0.40)
	btn.add_theme_stylebox_override("pressed", sp)
	btn.add_theme_color_override("font_color", COLOR_TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)

func _style_play_button(btn: Button) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.12, 0.38, 0.20)
	s.border_color = COLOR_ACCENT2
	s.border_width_left = 3; s.border_width_right = 3
	s.border_width_top = 3; s.border_width_bottom = 3
	s.corner_radius_top_left = 6; s.corner_radius_top_right = 6
	s.corner_radius_bottom_left = 6; s.corner_radius_bottom_right = 6
	s.content_margin_left = 20; s.content_margin_right = 20
	btn.add_theme_stylebox_override("normal", s)
	var sh := s.duplicate() as StyleBoxFlat
	sh.bg_color = Color(0.18, 0.52, 0.28)
	sh.border_color = Color.WHITE
	btn.add_theme_stylebox_override("hover", sh)
	var sp := s.duplicate() as StyleBoxFlat
	sp.bg_color = Color(0.10, 0.28, 0.15)
	btn.add_theme_stylebox_override("pressed", sp)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", COLOR_ACCENT2)

func _make_slider_row(label_text: String, min_val: float, max_val: float, default_val: float) -> Array:
	var container := VBoxContainer.new()
	container.add_theme_constant_override("separation", 2)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	container.add_child(header)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", COLOR_TEXT)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.text = "%d" % int(default_val)
	val_lbl.add_theme_font_size_override("font_size", 13)
	val_lbl.add_theme_color_override("font_color", COLOR_ACCENT)
	val_lbl.custom_minimum_size = Vector2(40, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(val_lbl)

	var slider := HSlider.new()
	slider.min_value = min_val
	slider.max_value = max_val
	slider.value = default_val
	slider.step = 1.0
	slider.custom_minimum_size = Vector2(0, 20)
	container.add_child(slider)

	return [slider, val_lbl, container]

func _on_preset_selected(preset_id: String) -> void:
	_current_preset = preset_id
	for pid in _preset_buttons:
		_preset_buttons[pid].button_pressed = (pid == preset_id)

	var pdef: Dictionary = PRESETS.get(preset_id, {})
	var is_custom := (preset_id == "normal")

	if _moisture_slider:
		_moisture_slider.value = pdef.get("moisture", 50)
		_moisture_slider.editable = is_custom
	if _spacing_slider:
		_spacing_slider.value = pdef.get("resource_spacing", 100)
		_spacing_slider.editable = is_custom
	if _richness_slider:
		_richness_slider.value = pdef.get("richness", 100)
		_richness_slider.editable = is_custom

	_schedule_preview_update()

func _on_moisture_changed(val: float) -> void:
	if _moisture_label:
		_moisture_label.text = "%d" % int(val)
	_schedule_preview_update()

func _on_spacing_changed(val: float) -> void:
	if _spacing_label:
		_spacing_label.text = "%d%%" % int(val)

func _on_richness_changed(val: float) -> void:
	if _richness_label:
		_richness_label.text = "%d%%" % int(val)

func _get_world_config() -> Dictionary:
	return {
		"moisture": int(_moisture_slider.value) if _moisture_slider else 50,
		"resource_spacing": int(_spacing_slider.value) if _spacing_slider else 100,
		"richness": int(_richness_slider.value) if _richness_slider else 100,
		"preset": _current_preset,
	}

# ─────────────────────────────────────────────
# SEED MANAGEMENT
# ─────────────────────────────────────────────

## Generate a memorable random seed like "IRONVOLT7" or "COALFIRE42"
func _randomize_seed() -> void:
	# Adjectives and nouns for memorable seeds
	var adjectives := ["IRON", "STEEL", "COAL", "FIRE", "VOLT", "POWER", "MEGA",
		"SUPER", "TURBO", "ULTRA", "HYPER", "SOLAR", "STORM", "DARK", "GOLD",
		"SILVER", "COPPER", "RAPID", "EPIC", "PRIME", "CORE"]
	var nouns := ["FORGE", "WORKS", "CITY", "MINE", "PLANT", "ENGINE", "TOWER",
		"WORLD", "REALM", "GATE", "FIELD", "BASE", "VAULT", "PEAK", "DELTA",
		"GRID", "NEXUS", "PULSE", "FLUX", "NODE", "CORE"]

	# Random combination + 1-99 number
	var adj: String = adjectives[randi() % adjectives.size()]
	var noun: String = nouns[randi() % nouns.size()]
	var num := randi() % 99 + 1
	var seed_str := "%s%s%d" % [adj, noun, num]

	# Ensure it doesn't exceed max length
	seed_str = seed_str.substr(0, MAX_SEED_LENGTH)

	# Set in the input field
	if _seed_input:
		_seed_input.text = seed_str
		_on_seed_text_changed(seed_str)

## Validate and normalize seed text: uppercase, only valid chars
func _normalize_seed(raw: String) -> String:
	var normalized := ""
	for ch in raw.to_upper():
		if ch in VALID_SEED_CHARS:
			normalized += ch
		# Ignore invalid characters silently
	return normalized.substr(0, MAX_SEED_LENGTH)

# ─────────────────────────────────────────────
# PREVIEW GENERATION
# ─────────────────────────────────────────────

## Start the debounce timer when seed changes.
## We don't generate immediately to avoid spamming the thread.
func _schedule_preview_update() -> void:
	_debounce_timer = PREVIEW_DEBOUNCE
	_debounce_active = true
	# Show loading state immediately so user gets feedback
	_set_loading_state(true)

## Request a new preview generation (called after debounce)
func _request_preview_update() -> void:
	var seed := _current_seed
	if seed.is_empty():
		seed = "DEFAULT"

	# If already generating, wait for it to finish first
	if _generating:
		# Re-schedule to try again soon
		_schedule_preview_update()
		return

	_generating = true
	_generating_seed = seed
	_set_loading_state(true)

	# Start worker thread for generation
	# IMPORTANT: WorldGenerator is RefCounted (not a Node),
	# so it's safe to create in a thread.
	var config := _get_world_config()
	_preview_thread = Thread.new()
	_preview_thread.start(_generate_preview_threaded.bind(seed, config))

func _generate_preview_threaded(seed: String, config: Dictionary) -> void:
	var generator := WorldGenerator.new()
	generator.initialize(seed, config)
	var image := generator.generate_preview_image(PREVIEW_CHUNKS)
	call_deferred("_on_preview_generated", image, seed)

## Called on main thread when preview generation is done
func _on_preview_generated(image: Image, seed: String) -> void:
	# Clean up thread
	if _preview_thread:
		_preview_thread.wait_to_finish()
		_preview_thread = null

	_generating = false

	# If seed changed while we were generating, regenerate
	if seed != _current_seed:
		_request_preview_update()
		return

	# Convert Image to ImageTexture and apply to the TextureRect
	var texture := ImageTexture.create_from_image(image)
	_preview_texture_rect.texture = texture
	_set_loading_state(false)

func _set_loading_state(loading: bool) -> void:
	if _loading_label:
		_loading_label.visible = loading
	if _preview_texture_rect:
		_preview_texture_rect.modulate.a = 0.3 if loading else 1.0

# ─────────────────────────────────────────────
# CALLBACKS
# ─────────────────────────────────────────────

func _on_seed_text_changed(new_text: String) -> void:
	# Normalize the seed (uppercase, valid chars only)
	var normalized := _normalize_seed(new_text)

	# Update the LineEdit if normalization changed anything
	if _seed_input and new_text != normalized:
		# Temporarily disconnect to avoid recursion
		_seed_input.text_changed.disconnect(_on_seed_text_changed)
		var caret := _seed_input.caret_column
		_seed_input.text = normalized
		_seed_input.caret_column = caret
		_seed_input.text_changed.connect(_on_seed_text_changed)

	_current_seed = normalized

	# Update the character counter
	if _seed_info_label:
		var count := normalized.length()
		var color := Color(0.80, 0.20, 0.20) if count == MAX_SEED_LENGTH else COLOR_DIM
		_seed_info_label.text = "%d / %d characters" % [count, MAX_SEED_LENGTH]
		_seed_info_label.add_theme_color_override("font_color", color)

	# Schedule preview update
	_schedule_preview_update()

func _on_randomize_pressed() -> void:
	_randomize_seed()

func _on_play_pressed() -> void:
	var seed := _current_seed
	if seed.is_empty():
		seed = "DEFAULT"

	if _generating:
		_play_button.disabled = true
		await get_tree().create_timer(0.1).timeout
		if _preview_thread:
			_preview_thread.wait_to_finish()
			_preview_thread = null
		_play_button.disabled = false

	var config := _get_world_config()
	var game_name := ""
	if _game_name_input:
		game_name = _game_name_input.text.strip_edges()
	if not game_name.is_empty():
		config["game_name"] = game_name

	get_node("/root/Main").start_new_game(seed, config)

func _on_back_pressed() -> void:
	# Clean up thread if running
	if _preview_thread and _preview_thread.is_alive():
		# Thread will be orphaned (it'll finish on its own)
		# In a production game you'd want a cancellation token
		_preview_thread = null
	get_node("/root/Main").go_back()

# ─────────────────────────────────────────────
# CLEANUP
# ─────────────────────────────────────────────

func _exit_tree() -> void:
	# Wait for any running thread before this node is freed
	if _preview_thread:
		_preview_thread.wait_to_finish()
		_preview_thread = null
