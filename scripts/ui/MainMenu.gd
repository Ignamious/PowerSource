## MainMenu.gd
## ============================================================
## MAIN MENU SCREEN
## ============================================================
## The first screen the player sees. Shows the game title and
## navigation buttons. Builds its UI entirely in code so you
## can easily see and modify the layout without needing to use
## Godot's visual editor.
##
## BUTTONS:
##   New Game  -> NewGameScreen
##   Continue  -> Loads most recent save (grayed out if none)
##   Settings  -> SettingsScreen
##   Mods      -> ModsScreen
##   Exit Game -> Quits the application
##
## BACKGROUND:
##   Animated procedural background with "particle" lights to
##   suggest a running factory without needing art assets.
## ============================================================

extends Control

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Version shown at the bottom of the screen
const VERSION_STRING := "v0.1.0 Alpha"

## Industrial color palette
const COLOR_BG_TOP    := Color(0.04, 0.06, 0.10)  # Very dark blue-black
const COLOR_BG_BOT    := Color(0.07, 0.09, 0.14)  # Slightly lighter
const COLOR_ACCENT    := Color(0.90, 0.60, 0.08)  # Amber/orange (power color)
const COLOR_ACCENT2   := Color(0.20, 0.75, 0.45)  # Green (factory active)
const COLOR_TITLE     := Color(0.95, 0.92, 0.85)  # Near-white for title
const COLOR_BUTTON_NL := Color(0.12, 0.16, 0.24)  # Button normal bg
const COLOR_BUTTON_HV := Color(0.20, 0.28, 0.40)  # Button hover bg
const COLOR_BUTTON_PR := Color(0.25, 0.35, 0.50)  # Button pressed bg
const COLOR_BUTTON_TX := Color(0.90, 0.88, 0.82)  # Button text
const COLOR_BUTTON_DS := Color(0.40, 0.40, 0.40)  # Button disabled text

## Particle simulation (fake "factory lights" in background)
const PARTICLE_COUNT  := 50
const PARTICLE_SPEED  := 35.0

# ─────────────────────────────────────────────
# NODE REFERENCES
# ─────────────────────────────────────────────
## These are created in _build_ui() and stored for updates

var _btn_continue: Button = null
var _bg_canvas: Control = null  # For the animated background

# ─────────────────────────────────────────────
# ANIMATION STATE
# ─────────────────────────────────────────────

## Particle data for background animation
## Each particle: [position: Vector2, velocity: Vector2, color: Color, size: float]
var _particles: Array = []

var _time: float = 0.0

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	# Ensure this control fills the screen
	set_anchors_preset(Control.PRESET_FULL_RECT)

	# Build UI programmatically
	_build_ui()

	# Initialize particles
	_init_particles()

	# Update Continue button state (gray out if no saves)
	_update_continue_button()

func _process(delta: float) -> void:
	_time += delta
	# Update particles
	_update_particles(delta)
	# Redraw the background
	_bg_canvas.queue_redraw()

# ─────────────────────────────────────────────
# UI CONSTRUCTION
# ─────────────────────────────────────────────

func _build_ui() -> void:
	# ── ANIMATED BACKGROUND ───────────────────────────────────
	# A custom-drawn Control node that we redraw every frame
	_bg_canvas = Control.new()
	_bg_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_canvas.draw.connect(_draw_background)
	add_child(_bg_canvas)

	# ── DECORATIVE ELEMENTS ───────────────────────────────────
	# Horizontal accent line (industrial divider)
	var line := ColorRect.new()
	line.color = COLOR_ACCENT
	line.custom_minimum_size = Vector2(0, 2)
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.anchor_top = 0.14
	line.anchor_bottom = 0.145
	line.modulate.a = 0.6
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(line)

	# ── TITLE AREA ────────────────────────────────────────────
	# Outer container - centers everything horizontally
	var center_container := CenterContainer.new()
	center_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center_container)

	# VBox to stack title + buttons vertically
	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.custom_minimum_size = Vector2(420, 0)
	vbox.add_theme_constant_override("separation", 0)
	center_container.add_child(vbox)

	# Game title label
	var title := Label.new()
	title.text = "POWER SOURCE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", COLOR_ACCENT)
	title.add_theme_constant_override("outline_size", 3)
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.08))
	vbox.add_child(title)

	# Subtitle
	var subtitle := Label.new()
	subtitle.text = "Factory Automation"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 18)
	subtitle.add_theme_color_override("font_color", Color(0.65, 0.62, 0.55))
	vbox.add_child(subtitle)

	# Spacer between title and buttons
	var spacer1 := Control.new()
	spacer1.custom_minimum_size = Vector2(0, 50)
	vbox.add_child(spacer1)

	# ── MENU BUTTONS ──────────────────────────────────────────
	var button_vbox := VBoxContainer.new()
	button_vbox.add_theme_constant_override("separation", 10)
	button_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(button_vbox)

	# Helper: add a styled button
	_btn_continue = _add_menu_button(button_vbox, "Continue", _on_continue_pressed)

	_add_menu_button(button_vbox, "New Game",  _on_new_game_pressed)
	_add_menu_button(button_vbox, "Settings",  _on_settings_pressed)
	_add_menu_button(button_vbox, "Mods",      _on_mods_pressed)

	var spacer2 := Control.new()
	spacer2.custom_minimum_size = Vector2(0, 20)
	button_vbox.add_child(spacer2)

	_add_menu_button(button_vbox, "Exit Game", _on_exit_pressed, Color(0.70, 0.20, 0.20, 0.8))

	# ── VERSION TEXT ──────────────────────────────────────────
	var version_label := Label.new()
	version_label.text = VERSION_STRING
	version_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	version_label.anchor_left = 0.0
	version_label.anchor_top = 1.0
	version_label.offset_left = 10
	version_label.offset_top = -30
	version_label.offset_right = 300
	version_label.offset_bottom = -8
	version_label.add_theme_font_size_override("font_size", 13)
	version_label.add_theme_color_override("font_color", Color(0.40, 0.40, 0.40))
	add_child(version_label)

	# ── COPYRIGHT ─────────────────────────────────────────────
	var copy_label := Label.new()
	copy_label.text = "Press F11 for fullscreen"
	copy_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	copy_label.anchor_right = 0.0
	copy_label.anchor_top = 1.0
	copy_label.offset_left = 10
	copy_label.offset_top = -30
	copy_label.offset_right = 300
	copy_label.offset_bottom = -8
	copy_label.add_theme_font_size_override("font_size", 13)
	copy_label.add_theme_color_override("font_color", Color(0.35, 0.35, 0.35))
	add_child(copy_label)

## Helper function to create a styled menu button
func _add_menu_button(parent: Control, text: String, callback: Callable,
		bg_color: Color = COLOR_BUTTON_NL) -> Button:

	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(360, 52)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# ── STYLE: NORMAL ──────────────────────────────────────
	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = bg_color
	style_normal.border_color = COLOR_ACCENT.darkened(0.4)
	style_normal.border_width_left   = 2
	style_normal.border_width_right  = 2
	style_normal.border_width_top    = 2
	style_normal.border_width_bottom = 2
	style_normal.corner_radius_top_left     = 4
	style_normal.corner_radius_top_right    = 4
	style_normal.corner_radius_bottom_left  = 4
	style_normal.corner_radius_bottom_right = 4
	style_normal.content_margin_left   = 20
	style_normal.content_margin_right  = 20
	style_normal.content_margin_top    = 6
	style_normal.content_margin_bottom = 6

	# ── STYLE: HOVER ───────────────────────────────────────
	var style_hover := style_normal.duplicate() as StyleBoxFlat
	style_hover.bg_color = COLOR_BUTTON_HV
	style_hover.border_color = COLOR_ACCENT
	style_hover.border_width_left   = 3
	style_hover.border_width_right  = 3
	style_hover.border_width_top    = 3
	style_hover.border_width_bottom = 3

	# ── STYLE: PRESSED ─────────────────────────────────────
	var style_pressed := style_normal.duplicate() as StyleBoxFlat
	style_pressed.bg_color = COLOR_BUTTON_PR
	style_pressed.border_color = COLOR_ACCENT2

	# ── STYLE: DISABLED ────────────────────────────────────
	var style_disabled := style_normal.duplicate() as StyleBoxFlat
	style_disabled.bg_color = Color(0.08, 0.08, 0.08)
	style_disabled.border_color = Color(0.20, 0.20, 0.20)

	# Apply styles
	btn.add_theme_stylebox_override("normal", style_normal)
	btn.add_theme_stylebox_override("hover", style_hover)
	btn.add_theme_stylebox_override("pressed", style_pressed)
	btn.add_theme_stylebox_override("disabled", style_disabled)
	btn.add_theme_stylebox_override("focus", style_hover)

	# Text styling
	btn.add_theme_font_size_override("font_size", 20)
	btn.add_theme_color_override("font_color", COLOR_BUTTON_TX)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", COLOR_ACCENT2)
	btn.add_theme_color_override("font_disabled_color", COLOR_BUTTON_DS)

	# Connect callback
	btn.pressed.connect(callback)

	parent.add_child(btn)
	return btn

# ─────────────────────────────────────────────
# BACKGROUND ANIMATION
# ─────────────────────────────────────────────

## Initialize background particle positions
func _init_particles() -> void:
	var viewport_size := get_viewport_rect().size
	_particles.clear()

	for i in range(PARTICLE_COUNT):
		var pos := Vector2(
			randf() * viewport_size.x,
			randf() * viewport_size.y
		)
		# Random slow velocity
		var angle := randf() * TAU
		var speed := randf_range(5.0, PARTICLE_SPEED)
		var vel := Vector2(cos(angle), sin(angle)) * speed

		# Pick a color: mostly amber, some green
		var color: Color
		if randf() > 0.7:
			color = COLOR_ACCENT2.lerp(Color.WHITE, randf() * 0.3)
		else:
			color = COLOR_ACCENT.lerp(Color.WHITE, randf() * 0.2)
		color.a = randf_range(0.2, 0.7)

		_particles.append([pos, vel, color, randf_range(1.5, 4.0)])

## Update particle positions each frame
func _update_particles(delta: float) -> void:
	var vp := get_viewport_rect().size
	for p in _particles:
		p[0] += p[1] * delta  # Move by velocity
		# Wrap around screen edges
		if p[0].x < 0:   p[0].x += vp.x
		if p[0].x > vp.x: p[0].x -= vp.x
		if p[0].y < 0:   p[0].y += vp.y
		if p[0].y > vp.y: p[0].y -= vp.y
		# Pulsate alpha
		p[2].a = (sin(_time * 1.5 + p[3]) * 0.25 + 0.45)

## Draw the background (called via draw signal each frame)
func _draw_background() -> void:
	var vp := _bg_canvas.get_rect()

	# Gradient background: dark top to slightly lighter bottom
	_bg_canvas.draw_rect(vp, COLOR_BG_TOP)

	# Subtle grid lines (industrial feel)
	var grid_size := 64
	var grid_color := Color(0.10, 0.13, 0.20, 0.3)
	var vp_size := vp.size

	# Vertical grid lines
	var x := 0
	while x < vp_size.x:
		_bg_canvas.draw_line(Vector2(x, 0), Vector2(x, vp_size.y), grid_color, 1.0)
		x += grid_size

	# Horizontal grid lines
	var y := 0
	while y < vp_size.y:
		_bg_canvas.draw_line(Vector2(0, y), Vector2(vp_size.x, y), grid_color, 1.0)
		y += grid_size

	# Draw particles as glowing dots
	for p in _particles:
		var pos: Vector2 = p[0]
		var color: Color = p[2]
		var size: float = p[3]

		# Outer glow (larger, transparent)
		_bg_canvas.draw_circle(pos, size * 3.0, Color(color.r, color.g, color.b, color.a * 0.2))
		# Inner bright dot
		_bg_canvas.draw_circle(pos, size, color)

	# Top gradient overlay (darkens top for title readability)
	var top_rect := Rect2(Vector2.ZERO, Vector2(vp_size.x, vp_size.y * 0.5))
	_bg_canvas.draw_rect(top_rect, Color(0.02, 0.03, 0.06, 0.5))

# ─────────────────────────────────────────────
# STATE MANAGEMENT
# ─────────────────────────────────────────────

## Enable/disable the Continue button based on save file existence
func _update_continue_button() -> void:
	if _btn_continue:
		_btn_continue.disabled = not SaveManager.has_any_save()

# ─────────────────────────────────────────────
# BUTTON CALLBACKS
# ─────────────────────────────────────────────

func _on_new_game_pressed() -> void:
	# Navigate to the new game setup screen
	get_node("/root/Main").go_to("new_game")

func _on_continue_pressed() -> void:
	# Load the most recently saved game
	var slot := SaveManager.get_most_recent_slot()
	if slot >= 0:
		get_node("/root/Main").load_game(slot)
	else:
		# This shouldn't happen (button should be disabled), but just in case
		push_warning("MainMenu: Continue pressed but no save found!")

func _on_settings_pressed() -> void:
	get_node("/root/Main").go_to("settings")

func _on_mods_pressed() -> void:
	get_node("/root/Main").go_to("mods")

func _on_exit_pressed() -> void:
	# Gracefully close the game
	get_tree().quit()

# ─────────────────────────────────────────────
# INPUT HANDLING
# ─────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	# F11 toggles fullscreen
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_F11:
			var mode := DisplayServer.window_get_mode()
			if mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			else:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
