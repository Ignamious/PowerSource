## MainMenu.gd
## ============================================================
## MAIN MENU SCREEN
## ============================================================
## The first screen the player sees. UI is built from the
## MainMenu.tscn scene (Button, Label, Container nodes).
## This script wires up signals and applies theme styling.
##
## BUTTONS:
##   New Game  -> NewGameScreen
##   Continue  -> Loads most recent save (grayed out if none)
##   Load Game -> LoadGameScreen (list all saves)
##   Settings  -> SettingsScreen
##   Mods      -> ModsScreen
##   Exit Game -> Quits the application
##
## BACKGROUND:
##   Animated procedural background on BackgroundCanvas node.
## ============================================================

extends Control

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Version shown at the bottom of the screen
const VERSION_STRING := "v0.1.0 Alpha"

## Industrial color palette
const COLOR_BG_TOP    := Color(0.04, 0.06, 0.10)  # Very dark blue-black (background)
const COLOR_ACCENT    := Color(0.90, 0.60, 0.08)  # Amber/orange (power color)
const COLOR_ACCENT2   := Color(0.20, 0.75, 0.45)  # Green (factory active)
const COLOR_BUTTON_NL := Color(0.12, 0.16, 0.24)  # Button normal bg
const COLOR_BUTTON_HV := Color(0.20, 0.28, 0.40)  # Button hover bg
const COLOR_BUTTON_PR := Color(0.25, 0.35, 0.50)  # Button pressed bg
const COLOR_BUTTON_TX := Color(0.90, 0.88, 0.82)  # Button text
const COLOR_BUTTON_DS := Color(0.40, 0.40, 0.40)  # Button disabled text

## Particle simulation (fake "factory lights" in background)
const PARTICLE_COUNT  := 50
const PARTICLE_SPEED  := 35.0

# ─────────────────────────────────────────────
# NODE REFERENCES (from MainMenu.tscn)
# ─────────────────────────────────────────────

@onready var _bg_canvas: Control = $BackgroundCanvas
@onready var _btn_continue: Button = $CenterContainer/MainVBox/ButtonVBox/BtnContinue
@onready var _continue_subtitle: Label = $CenterContainer/MainVBox/ButtonVBox/ContinueSubtitle
@onready var _btn_load_game: Button = $CenterContainer/MainVBox/ButtonVBox/BtnLoadGame
@onready var _btn_new_game: Button = $CenterContainer/MainVBox/ButtonVBox/BtnNewGame
@onready var _btn_settings: Button = $CenterContainer/MainVBox/ButtonVBox/BtnSettings
@onready var _btn_mods: Button = $CenterContainer/MainVBox/ButtonVBox/BtnMods
@onready var _btn_exit: Button = $CenterContainer/MainVBox/ButtonVBox/BtnExit
@onready var _version_label: Label = $VersionLabel
@onready var _accent_line: ColorRect = $AccentLine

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

	# Wire background canvas draw callback
	_bg_canvas.draw.connect(_draw_background)
	_accent_line.modulate.a = 0.6

	# Apply styling to menu buttons and connect signals
	_apply_button_style(_btn_continue, COLOR_BUTTON_NL)
	_apply_button_style(_btn_load_game, COLOR_BUTTON_NL)
	_apply_button_style(_btn_new_game, COLOR_BUTTON_NL)
	_apply_button_style(_btn_settings, COLOR_BUTTON_NL)
	_apply_button_style(_btn_mods, COLOR_BUTTON_NL)
	_apply_button_style(_btn_exit, Color(0.70, 0.20, 0.20, 0.8))

	_btn_continue.pressed.connect(_on_continue_pressed)
	_btn_load_game.pressed.connect(_on_load_game_pressed)
	_btn_new_game.pressed.connect(_on_new_game_pressed)
	_btn_settings.pressed.connect(_on_settings_pressed)
	_btn_mods.pressed.connect(_on_mods_pressed)
	_btn_exit.pressed.connect(_on_exit_pressed)

	_version_label.text = VERSION_STRING

	# Initialize particles
	_init_particles()

	# Update Continue button state (gray out if no saves)
	_update_continue_button()

func _process(delta: float) -> void:
	_time += delta
	_update_particles(delta)
	_bg_canvas.queue_redraw()

# ─────────────────────────────────────────────
# BUTTON STYLING (applied to scene buttons)
# ─────────────────────────────────────────────

func _apply_button_style(btn: Button, bg_color: Color) -> void:
	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = bg_color
	style_normal.border_color = COLOR_ACCENT.darkened(0.4)
	style_normal.set_border_width_all(2)
	style_normal.set_corner_radius_all(4)
	style_normal.set_content_margin_all(6)
	style_normal.content_margin_left = 20
	style_normal.content_margin_right = 20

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

	btn.add_theme_font_size_override("font_size", 20)
	btn.add_theme_color_override("font_color", COLOR_BUTTON_TX)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", COLOR_ACCENT2)
	btn.add_theme_color_override("font_disabled_color", COLOR_BUTTON_DS)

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

## Enable/disable the Continue button and show last save name
func _update_continue_button() -> void:
	if _btn_continue:
		_btn_continue.disabled = not SaveManager.has_any_save()
	if _continue_subtitle:
		if SaveManager.has_any_save():
			_continue_subtitle.text = SaveManager.get_most_recent_display_name()
			_continue_subtitle.visible = true
		else:
			_continue_subtitle.text = ""
			_continue_subtitle.visible = false

# ─────────────────────────────────────────────
# BUTTON CALLBACKS
# ─────────────────────────────────────────────

func _on_new_game_pressed() -> void:
	# Navigate to the new game setup screen
	get_node("/root/Main").go_to("new_game")

func _on_continue_pressed() -> void:
	var key: String = SaveManager.get_most_recent_save_key()
	if not key.is_empty():
		get_node("/root/Main").load_game(key)
	else:
		push_warning("MainMenu: Continue pressed but no save found!")

func _on_load_game_pressed() -> void:
	get_node("/root/Main").go_to("load_game")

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
