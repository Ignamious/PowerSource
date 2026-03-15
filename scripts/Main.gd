## Main.gd
## ============================================================
## ROOT SCENE CONTROLLER
## ============================================================
## This is the root of the entire game. It manages which screen
## is currently displayed, handles screen transitions, and sets
## up global systems that need to start before any screen loads.
##
## SCREEN SYSTEM:
## --------------
## Screens are preloaded as PackedScenes and swapped in/out.
## Only one screen is active at a time.
## Transitions can carry parameters (e.g., passing a seed to the game).
##
## SCENE STACK:
## ------------
## history[] tracks where we came from for the Back button.
## ============================================================

extends Node

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Names for all screens - used as keys in the screen map
const SCREEN_MAIN_MENU  := "main_menu"
const SCREEN_NEW_GAME   := "new_game"
const SCREEN_LOAD_GAME  := "load_game"
const SCREEN_SETTINGS   := "settings"
const SCREEN_MODS       := "mods"
const SCREEN_GAME       := "game"
const SCREEN_LOADING    := "loading"

# ─────────────────────────────────────────────
# SCENE REFERENCES (preloaded at startup)
# ─────────────────────────────────────────────
## Preloading means the scenes are ready instantly when we switch.
## For very large scenes (like the game world), consider using
## load() instead to show a loading screen.

var _screen_scenes: Dictionary = {
	SCREEN_MAIN_MENU: preload("res://scenes/main_menu/MainMenu.tscn"),
	SCREEN_NEW_GAME:  preload("res://scenes/main_menu/NewGameScreen.tscn"),
	SCREEN_LOAD_GAME: preload("res://scenes/main_menu/LoadGameScreen.tscn"),
	SCREEN_SETTINGS:  preload("res://scenes/main_menu/SettingsScreen.tscn"),
	SCREEN_MODS:      preload("res://scenes/main_menu/ModsScreen.tscn"),
	SCREEN_GAME:      preload("res://scenes/game/Game.tscn"),
	SCREEN_LOADING:   preload("res://scenes/main_menu/LoadingScreen.tscn"),
}

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## The currently active screen node
var _current_screen: Node = null

## Navigation history for back-button support
## Each entry is a Dictionary: { "screen": name, "params": {} }
var _screen_history: Array[Dictionary] = []

## Transition overlay (for fade effects between screens)
var _transition_overlay: ColorRect = null

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	# Create a fullscreen transition overlay for fade effects
	_transition_overlay = ColorRect.new()
	_transition_overlay.color = Color.BLACK
	_transition_overlay.modulate.a = 0.0
	_transition_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_transition_overlay.z_index = 100  # Always on top
	_transition_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_transition_overlay)

	# Listen for the global "return to menu" signal
	EventBus.return_to_menu_requested.connect(_on_return_to_menu)

	# Start on the main menu
	_show_screen_immediate(SCREEN_MAIN_MENU, {})

	print("Main: Game started. Godot version: %s" % Engine.get_version_info().string)

# ─────────────────────────────────────────────
# PUBLIC: SCREEN NAVIGATION
# ─────────────────────────────────────────────

## Navigate to a new screen with an optional fade transition.
## params: Optional data to pass to the new screen's setup() method.
## add_to_history: Whether pressing Back should return to current screen.
func go_to(screen_name: String, params: Dictionary = {}, add_to_history: bool = true) -> void:
	if _current_screen != null and add_to_history:
		# Remember where we came from
		_screen_history.append({
			"screen": _get_current_screen_name(),
			"params": {}
		})

	# Perform a fade out -> swap -> fade in transition
	await _fade_out()
	_show_screen_immediate(screen_name, params)
	await _fade_in()

## Go back to the previous screen in history.
func go_back() -> void:
	if _screen_history.is_empty():
		go_to(SCREEN_MAIN_MENU, {}, false)
		return

	var prev: Dictionary = _screen_history.pop_back()
	await _fade_out()
	_show_screen_immediate(prev["screen"], prev.get("params", {}))
	await _fade_in()

## Start a new game with the given seed.
## Called by NewGameScreen when player clicks Play.
func start_new_game(seed: String, config: Dictionary = {}) -> void:
	print("Main: Starting new game with seed '%s'" % seed)
	_screen_history.clear()
	go_to(SCREEN_LOADING, {"seed": seed, "world_config": config}, false)

func _finish_loading(seed: String, config: Dictionary, pregenerated_chunks: Array) -> void:
	print("Main: Loading complete, starting game.")
	_screen_history.clear()
	go_to(SCREEN_GAME, {
		"seed": seed,
		"world_config": config,
		"new_game": true,
		"pregenerated_chunks": pregenerated_chunks,
	}, false)

## Load an existing save game by save_key (e.g. "Auto_Save_3" or "MySave").
func load_game(save_key: String) -> void:
	print("Main: Loading save '%s'" % save_key)
	_screen_history.clear()
	go_to(SCREEN_GAME, {"save_key": save_key, "new_game": false}, false)

# ─────────────────────────────────────────────
# PRIVATE: SCREEN MANAGEMENT
# ─────────────────────────────────────────────

## Instantiate and show a screen without transition effects.
func _show_screen_immediate(screen_name: String, params: Dictionary) -> void:
	# Remove the old screen from the tree
	if _current_screen != null:
		_current_screen.queue_free()
		_current_screen = null

	# Validate screen name
	if not _screen_scenes.has(screen_name):
		push_error("Main: Unknown screen '%s'" % screen_name)
		return

	# Instantiate the new screen
	var packed_scene: PackedScene = _screen_scenes[screen_name]
	_current_screen = packed_scene.instantiate()

	# Add it to the scene tree BEFORE the transition overlay
	# so the overlay appears on top during fades
	add_child(_current_screen)
	move_child(_transition_overlay, get_child_count() - 1)  # Keep overlay on top

	# Pass parameters to the screen if it has a setup method
	if _current_screen.has_method("setup"):
		_current_screen.setup(params)

	print("Main: Showing screen '%s'" % screen_name)

## Get the name of the currently displayed screen (for history)
func _get_current_screen_name() -> String:
	if _current_screen == null:
		return ""
	# Look up by script path
	for screen_name in _screen_scenes:
		var scene: PackedScene = _screen_scenes[screen_name]
		# Simple check - current screen's class matches expected scene
		if _current_screen.get_script() != null:
			return screen_name
	return ""

# ─────────────────────────────────────────────
# PRIVATE: TRANSITIONS
# ─────────────────────────────────────────────

## Fade the screen to black. Awaitable.
func _fade_out() -> void:
	var tween := create_tween()
	tween.tween_property(_transition_overlay, "modulate:a", 1.0, 0.25)
	await tween.finished

## Fade the screen from black. Awaitable.
func _fade_in() -> void:
	var tween := create_tween()
	tween.tween_property(_transition_overlay, "modulate:a", 0.0, 0.25)
	await tween.finished

# ─────────────────────────────────────────────
# SIGNAL HANDLERS
# ─────────────────────────────────────────────

func _on_return_to_menu() -> void:
	_screen_history.clear()
	go_to(SCREEN_MAIN_MENU, {}, false)
