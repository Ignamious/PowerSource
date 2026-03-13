## Settings.gd
## ============================================================
## GAME SETTINGS SINGLETON (Autoload)
## ============================================================
## Manages all user preferences: graphics, audio, controls.
## Settings are saved to a config file and loaded on startup.
##
## TO ACCESS:  Settings.audio_master_volume
## TO CHANGE:  Settings.audio_master_volume = 0.8
##             Settings.save()   # Persist to disk
## ============================================================

extends Node

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Path where settings file is saved (user:// maps to AppData on Windows)
const SETTINGS_FILE_PATH := "user://settings.cfg"

## Config file version - increment when adding breaking changes
const SETTINGS_VERSION := 1

## Path to default keybinds (shipped with the game, read-only)
const KEYBINDS_DEFAULT_PATH := "res://data/keybinds.json"
## User-overridden keybinds are stored alongside other settings
const KEYBINDS_SECTION := "keybinds"

# ─────────────────────────────────────────────
# AUDIO SETTINGS
# ─────────────────────────────────────────────

## Master volume (0.0 = silent, 1.0 = full volume)
var audio_master_volume: float = 1.0 :
	set(value):
		audio_master_volume = clamp(value, 0.0, 1.0)
		_apply_audio_volume("Master", audio_master_volume)

var audio_music_volume: float = 0.7 :
	set(value):
		audio_music_volume = clamp(value, 0.0, 1.0)
		_apply_audio_volume("Music", audio_music_volume)

var audio_sfx_volume: float = 1.0 :
	set(value):
		audio_sfx_volume = clamp(value, 0.0, 1.0)
		_apply_audio_volume("SFX", audio_sfx_volume)

var audio_ambient_volume: float = 0.6 :
	set(value):
		audio_ambient_volume = clamp(value, 0.0, 1.0)
		_apply_audio_volume("Ambient", audio_ambient_volume)

# ─────────────────────────────────────────────
# GRAPHICS SETTINGS
# ─────────────────────────────────────────────

## Rendering quality: 0=Low, 1=Medium, 2=High, 3=Ultra
var graphics_quality: int = 2

## Enable/disable shadows
var graphics_shadows: bool = true

## Anti-aliasing mode: 0=None, 1=FXAA, 2=MSAA2x, 3=MSAA4x
var graphics_antialiasing: int = 1

## Enable vertical sync
var graphics_vsync: bool = true

## Target FPS (0 = unlimited)
var graphics_target_fps: int = 0

## Render distance in chunks (how many chunks to load around player)
var graphics_render_distance: int = 3

## Enable particle effects
var graphics_particles: bool = true

## UI scale factor (1.0 = default, 1.5 = 150% larger)
var ui_scale: float = 1.0

# ─────────────────────────────────────────────
# GAMEPLAY SETTINGS
# ─────────────────────────────────────────────

## Camera pan speed multiplier
var gameplay_camera_speed: float = 1.0

## Enable edge-scrolling (camera moves when mouse near screen edge)
var gameplay_edge_scroll: bool = false

## Edge scroll speed (pixels per second)
var gameplay_edge_scroll_speed: float = 400.0

## Show building grid when placing
var gameplay_show_grid: bool = true

## Autosave interval in seconds (0 = disabled)
var gameplay_autosave_interval: float = 300.0

## Show item tooltips
var gameplay_tooltips: bool = true

## Language code ("en", "fr", "de", etc.)
var gameplay_language: String = "en"

# ─────────────────────────────────────────────
# ACCESSIBILITY SETTINGS
# ─────────────────────────────────────────────

var accessibility_colorblind_mode: int = 0  # 0=None, 1=Deuteranopia, 2=Protanopia, 3=Tritanopia
var accessibility_screen_shake: bool = true
var accessibility_flashing_lights: bool = true

# ─────────────────────────────────────────────
# INTERNAL
# ─────────────────────────────────────────────

# ─────────────────────────────────────────────
# KEYBINDS
# ─────────────────────────────────────────────

## Current keybind mapping: action_name -> Array[int] (keycodes)
## Loaded from defaults then overridden by user prefs.
var keybinds: Dictionary = {}

## Per-slot modifier flags: action_name -> Array[Dictionary] (parallel to keybinds)
## Each dict may have: shift, ctrl, alt (bool)
var key_modifiers: Dictionary = {}

## Meta info per action: action_name -> { label, category, descriptions }
var keybind_meta: Dictionary = {}

## The ConfigFile object used for reading/writing
var _config := ConfigFile.new()

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	# Load settings from disk when the game starts.
	# NOTE: We use load_settings() instead of load() because load() is a
	# reserved static method on Node in Godot 4 and cannot be overridden.
	load_settings()
	# Apply settings that affect engine-level systems
	_apply_all_settings()

# ─────────────────────────────────────────────
# PUBLIC METHODS
# ─────────────────────────────────────────────

## Save all current settings to disk
func save() -> void:
	_config.set_value("meta", "version", SETTINGS_VERSION)

	# Audio
	_config.set_value("audio", "master_volume", audio_master_volume)
	_config.set_value("audio", "music_volume", audio_music_volume)
	_config.set_value("audio", "sfx_volume", audio_sfx_volume)
	_config.set_value("audio", "ambient_volume", audio_ambient_volume)

	# Graphics
	_config.set_value("graphics", "quality", graphics_quality)
	_config.set_value("graphics", "shadows", graphics_shadows)
	_config.set_value("graphics", "antialiasing", graphics_antialiasing)
	_config.set_value("graphics", "vsync", graphics_vsync)
	_config.set_value("graphics", "target_fps", graphics_target_fps)
	_config.set_value("graphics", "render_distance", graphics_render_distance)
	_config.set_value("graphics", "particles", graphics_particles)
	_config.set_value("graphics", "ui_scale", ui_scale)

	# Gameplay
	_config.set_value("gameplay", "camera_speed", gameplay_camera_speed)
	_config.set_value("gameplay", "edge_scroll", gameplay_edge_scroll)
	_config.set_value("gameplay", "edge_scroll_speed", gameplay_edge_scroll_speed)
	_config.set_value("gameplay", "show_grid", gameplay_show_grid)
	_config.set_value("gameplay", "autosave_interval", gameplay_autosave_interval)
	_config.set_value("gameplay", "tooltips", gameplay_tooltips)
	_config.set_value("gameplay", "language", gameplay_language)

	# Accessibility
	_config.set_value("accessibility", "colorblind_mode", accessibility_colorblind_mode)
	_config.set_value("accessibility", "screen_shake", accessibility_screen_shake)
	_config.set_value("accessibility", "flashing_lights", accessibility_flashing_lights)

	# Keybinds
	for action_id in keybinds.keys():
		_config.set_value(KEYBINDS_SECTION, action_id, keybinds[action_id])
		_config.set_value(KEYBINDS_SECTION, action_id + "__mods", key_modifiers.get(action_id, []))

	var err: Error = _config.save(SETTINGS_FILE_PATH)
	if err != OK:
		push_error("Settings: Failed to save settings file. Error code: %d" % err)
	else:
		print("Settings: Saved to %s" % SETTINGS_FILE_PATH)

## Load settings from disk, or use defaults if no file exists
func load_settings() -> void:
	var err: Error = _config.load(SETTINGS_FILE_PATH)
	if err == ERR_FILE_NOT_FOUND:
		# No settings file yet - use defaults (already set above)
		print("Settings: No settings file found, using defaults.")
		_load_default_keybinds()
		apply_keybinds()
		return
	elif err != OK:
		push_error("Settings: Failed to load settings file. Error: %d" % err)
		return

	# Check version compatibility
	var version: int = _config.get_value("meta", "version", 0)
	if version < SETTINGS_VERSION:
		print("Settings: Old settings version %d, some settings may use defaults." % version)

	# Audio - use get_value(section, key, default) to safely handle missing keys
	audio_master_volume = _config.get_value("audio", "master_volume", 1.0)
	audio_music_volume = _config.get_value("audio", "music_volume", 0.7)
	audio_sfx_volume = _config.get_value("audio", "sfx_volume", 1.0)
	audio_ambient_volume = _config.get_value("audio", "ambient_volume", 0.6)

	# Graphics
	graphics_quality = _config.get_value("graphics", "quality", 2)
	graphics_shadows = _config.get_value("graphics", "shadows", true)
	graphics_antialiasing = _config.get_value("graphics", "antialiasing", 1)
	graphics_vsync = _config.get_value("graphics", "vsync", true)
	graphics_target_fps = _config.get_value("graphics", "target_fps", 0)
	graphics_render_distance = _config.get_value("graphics", "render_distance", 3)
	graphics_particles = _config.get_value("graphics", "particles", true)
	ui_scale = _config.get_value("graphics", "ui_scale", 1.0)

	# Gameplay
	gameplay_camera_speed = _config.get_value("gameplay", "camera_speed", 1.0)
	gameplay_edge_scroll = _config.get_value("gameplay", "edge_scroll", false)
	gameplay_edge_scroll_speed = _config.get_value("gameplay", "edge_scroll_speed", 400.0)
	gameplay_show_grid = _config.get_value("gameplay", "show_grid", true)
	gameplay_autosave_interval = _config.get_value("gameplay", "autosave_interval", 300.0)
	gameplay_tooltips = _config.get_value("gameplay", "tooltips", true)
	gameplay_language = _config.get_value("gameplay", "language", "en")

	# Accessibility
	accessibility_colorblind_mode = _config.get_value("accessibility", "colorblind_mode", 0)
	accessibility_screen_shake = _config.get_value("accessibility", "screen_shake", true)
	accessibility_flashing_lights = _config.get_value("accessibility", "flashing_lights", true)

	# Keybinds — load defaults first, then apply user overrides
	_load_default_keybinds()
	for action_id in keybinds.keys():
		if _config.has_section_key(KEYBINDS_SECTION, action_id):
			keybinds[action_id] = _config.get_value(KEYBINDS_SECTION, action_id)
		if _config.has_section_key(KEYBINDS_SECTION, action_id + "__mods"):
			key_modifiers[action_id] = _config.get_value(KEYBINDS_SECTION, action_id + "__mods")
	apply_keybinds()

	print("Settings: Loaded from %s" % SETTINGS_FILE_PATH)

## Reset all settings to factory defaults
func reset_to_defaults() -> void:
	audio_master_volume = 1.0
	audio_music_volume = 0.7
	audio_sfx_volume = 1.0
	audio_ambient_volume = 0.6
	graphics_quality = 2
	graphics_shadows = true
	graphics_antialiasing = 1
	graphics_vsync = true
	graphics_target_fps = 0
	graphics_render_distance = 3
	graphics_particles = true
	ui_scale = 1.0
	gameplay_camera_speed = 1.0
	gameplay_edge_scroll = false
	gameplay_show_grid = true
	gameplay_autosave_interval = 300.0
	gameplay_tooltips = true
	_apply_all_settings()
	_load_default_keybinds()
	apply_keybinds()
	print("Settings: Reset to defaults.")

# ─────────────────────────────────────────────
# PRIVATE HELPERS
# ─────────────────────────────────────────────

## Apply all settings to engine systems at once
func _apply_all_settings() -> void:
	_apply_audio_volume("Master", audio_master_volume)
	_apply_audio_volume("Music", audio_music_volume)
	_apply_audio_volume("SFX", audio_sfx_volume)
	_apply_audio_volume("Ambient", audio_ambient_volume)
	_apply_vsync()
	_apply_fps_limit()

## Convert a 0.0-1.0 linear volume to dB and apply to the audio bus
func _apply_audio_volume(bus_name: String, linear_volume: float) -> void:
	var bus_index: int = AudioServer.get_bus_index(bus_name)
	if bus_index >= 0:
		# Convert linear (0-1) to decibels. -80dB = silence, 0dB = full.
		AudioServer.set_bus_volume_db(bus_index, linear_to_db(linear_volume))
		AudioServer.set_bus_mute(bus_index, linear_volume <= 0.0)

## Load default keybinds from the shipped JSON file.
## Populates both keybinds (action->keys) and keybind_meta (action->label/category).
func _load_default_keybinds() -> void:
	var file := FileAccess.open(KEYBINDS_DEFAULT_PATH, FileAccess.READ)
	if file == null:
		push_error("Settings: Cannot open %s" % KEYBINDS_DEFAULT_PATH)
		return
	var json_text: String = file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(json_text)
	if not parsed is Dictionary:
		push_error("Settings: keybinds.json parse error")
		return
	var actions: Dictionary = parsed.get("actions", {})
	for action_id: String in actions:
		var entry: Dictionary = actions[action_id]
		keybinds[action_id] = entry.get("keys", [])
		key_modifiers[action_id] = entry.get("key_modifiers", [])
		keybind_meta[action_id] = {
			"label": entry.get("label", action_id),
			"category": entry.get("category", "General"),
			"descriptions": entry.get("descriptions", []),
		}
	print("Settings: Loaded %d default keybinds" % keybinds.size())

## Apply keybinds dict to Godot's InputMap at runtime.
func apply_keybinds() -> void:
	for action_id: String in keybinds:
		if not InputMap.has_action(action_id):
			InputMap.add_action(action_id)
		InputMap.action_erase_events(action_id)
		var mods_arr: Array = key_modifiers.get(action_id, [])
		for i: int in range(keybinds[action_id].size()):
			var keycode = keybinds[action_id][i]
			if keycode == 0:
				continue
			var ev := InputEventKey.new()
			ev.keycode = keycode as Key
			if i < mods_arr.size():
				var m: Dictionary = mods_arr[i]
				ev.shift_pressed = m.get("shift", false)
				ev.ctrl_pressed  = m.get("ctrl",  false)
				ev.alt_pressed   = m.get("alt",   false)
			InputMap.action_add_event(action_id, ev)

## Rebind a specific slot (0=primary, 1=alt) for an action.
## Pass new_keycode=0 to clear the alt slot.
## mods dict may contain: shift, ctrl, alt (bool).
func rebind_action(action_id: String, new_keycode: int, slot: int = 0, mods: Dictionary = {}) -> void:
	var keys: Array = keybinds.get(action_id, []).duplicate()
	while keys.size() <= slot:
		keys.append(0)
	keys[slot] = new_keycode
	# Drop trailing zeros but keep at least one entry
	while keys.size() > 1 and keys.back() == 0:
		keys.pop_back()
	keybinds[action_id] = keys
	# Store modifier for this slot
	var mods_arr: Array = key_modifiers.get(action_id, []).duplicate()
	while mods_arr.size() <= slot:
		mods_arr.append({})
	mods_arr[slot] = mods
	while mods_arr.size() > 1 and mods_arr.back().is_empty():
		mods_arr.pop_back()
	key_modifiers[action_id] = mods_arr
	apply_keybinds()

## Return a human-readable string for a specific slot of an action.
## slot 0 = primary, slot 1 = alt. Returns "-" if that slot is unbound.
func get_key_display(action_id: String, slot: int = 0) -> String:
	var keys: Array = keybinds.get(action_id, [])
	if slot >= keys.size() or keys[slot] == 0:
		return "None" if slot == 0 else "-"
	var key_str: String = OS.get_keycode_string(keys[slot] as Key)
	var mods_arr: Array = key_modifiers.get(action_id, [])
	if slot < mods_arr.size():
		var m: Dictionary = mods_arr[slot]
		if m.get("alt",   false): key_str = "Alt+"   + key_str
		if m.get("ctrl",  false): key_str = "Ctrl+"  + key_str
		if m.get("shift", false): key_str = "Shift+" + key_str
	return key_str

func _apply_vsync() -> void:
	if graphics_vsync:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	else:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)

func _apply_fps_limit() -> void:
	Engine.max_fps = graphics_target_fps
