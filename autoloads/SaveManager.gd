## SaveManager.gd
## ============================================================
## SAVE / LOAD MANAGER SINGLETON (Autoload)
## ============================================================
## Handles all game state serialization and deserialization.
##
## SAVE SLOTS: The game supports multiple save slots.
## Each slot stores:
##   - World seed and config
##   - Chunk data (generated & modified chunks)
##   - Player state (position, inventory, power, upgrades)
##   - All placed buildings and their states
##   - Research progress
##   - Game time, statistics, etc.
##
## FORMAT: Uses Godot's FileAccess with a custom binary format
## wrapped in JSON for human-readability during development.
## TODO: Switch to binary format for production (faster, smaller).
## ============================================================

extends Node

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Number of save slots available
const MAX_SAVE_SLOTS := 10

## Directory where saves are stored
const SAVE_DIR := "user://saves/"

## File name pattern for save files
const SAVE_FILE_PATTERN := "user://saves/slot_%02d.json"

## Metadata file pattern (quick info without loading full save)
const META_FILE_PATTERN := "user://saves/slot_%02d_meta.json"

## Current save format version
const SAVE_FORMAT_VERSION := 1

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Currently loaded save slot (-1 = no save loaded)
var current_slot: int = -1

## In-memory cache of save metadata (slot -> meta dict)
var _metadata_cache: Dictionary = {}

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	# Ensure the save directory exists
	DirAccess.make_dir_recursive_absolute(SAVE_DIR.replace("user://", _get_user_data_dir() + "/"))
	# Use Godot's built-in for this
	if not DirAccess.dir_exists_absolute("user://saves/"):
		DirAccess.make_dir_recursive_absolute("user://saves/")
	# Pre-load all save metadata for the save slot selection screen
	_load_all_metadata()
	print("SaveManager: Ready. Save dir: user://saves/")

# ─────────────────────────────────────────────
# PUBLIC: SAVE
# ─────────────────────────────────────────────

## Save the full game state to a specific slot.
## game_state: A dictionary containing all data to save.
## Returns true on success, false on failure.
func save_game(slot: int, game_state: Dictionary) -> bool:
	if slot < 0 or slot >= MAX_SAVE_SLOTS:
		push_error("SaveManager: Invalid save slot %d" % slot)
		return false

	# Add metadata to the state
	game_state["_format_version"] = SAVE_FORMAT_VERSION
	game_state["_save_time"] = Time.get_unix_time_from_system()
	game_state["_play_time_seconds"] = game_state.get("play_time_seconds", 0)

	# Write the full save file
	var save_path: String = SAVE_FILE_PATTERN % slot
	var json_string: String = JSON.stringify(game_state, "\t")

	var file: FileAccess = FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: Cannot open save file for writing: %s (error %d)" % [save_path, FileAccess.get_open_error()])
		return false

	file.store_string(json_string)
	file.close()

	# Write slim metadata file (so we can show save info without loading the whole save)
	_write_metadata(slot, {
		"slot": slot,
		"seed": game_state.get("seed", ""),
		"save_time": game_state["_save_time"],
		"play_time": game_state["_play_time_seconds"],
		"player_pos": game_state.get("player_position", Vector2.ZERO),
		"screenshot": "",  # TODO: capture screenshot for preview
	})

	current_slot = slot
	EventBus.game_saved.emit(slot)
	print("SaveManager: Saved slot %d to %s" % [slot, save_path])
	return true

# ─────────────────────────────────────────────
# PUBLIC: LOAD
# ─────────────────────────────────────────────

## Load a game from a specific slot.
## Returns the game state dictionary, or null on failure.
func load_game(slot: int) -> Dictionary:
	if slot < 0 or slot >= MAX_SAVE_SLOTS:
		push_error("SaveManager: Invalid save slot %d" % slot)
		return {}

	var save_path: String = SAVE_FILE_PATTERN % slot
	if not FileAccess.file_exists(save_path):
		push_error("SaveManager: Save file does not exist: %s" % save_path)
		return {}

	var file: FileAccess = FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		push_error("SaveManager: Cannot open save file: %s" % save_path)
		return {}

	var json_string: String = file.get_as_text()
	file.close()

	# Parse JSON
	var json: JSON = JSON.new()
	var parse_result: Error = json.parse(json_string)
	if parse_result != OK:
		push_error("SaveManager: Failed to parse save file JSON: %s" % json.get_error_message())
		return {}

	var game_state: Dictionary = json.data
	current_slot = slot
	EventBus.game_loaded.emit(slot)
	print("SaveManager: Loaded slot %d from %s" % [slot, save_path])
	return game_state

## Check if a save file exists for a given slot
func has_save(slot: int) -> bool:
	return FileAccess.file_exists(SAVE_FILE_PATTERN % slot)

## Check if ANY save exists (for enabling the "Continue" button)
func has_any_save() -> bool:
	for i in range(MAX_SAVE_SLOTS):
		if has_save(i):
			return true
	return false

## Get the most recently saved slot (for "Continue" button)
## Returns -1 if no saves exist.
func get_most_recent_slot() -> int:
	var latest_time: float = -1.0
	var latest_slot: int = -1

	for i in range(MAX_SAVE_SLOTS):
		var meta: Dictionary = get_metadata(i)
		if meta.is_empty():
			continue
		var save_time: float = meta.get("save_time", -1.0)
		if save_time > latest_time:
			latest_time = save_time
			latest_slot = i

	return latest_slot

## Delete a save slot
func delete_save(slot: int) -> void:
	var save_path: String = SAVE_FILE_PATTERN % slot
	var meta_path: String = META_FILE_PATTERN % slot

	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	if FileAccess.file_exists(meta_path):
		DirAccess.remove_absolute(meta_path)

	_metadata_cache.erase(slot)
	print("SaveManager: Deleted slot %d" % slot)

# ─────────────────────────────────────────────
# PUBLIC: METADATA
# ─────────────────────────────────────────────

## Get quick metadata for a slot (doesn't load the full save)
func get_metadata(slot: int) -> Dictionary:
	if _metadata_cache.has(slot):
		return _metadata_cache[slot]
	return {}

## Get human-readable timestamp string for a save slot
func get_save_time_string(slot: int) -> String:
	var meta: Dictionary = get_metadata(slot)
	if meta.is_empty():
		return "Empty"
	var unix_time: float = meta.get("save_time", 0.0)
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(int(unix_time))
	return "%04d-%02d-%02d %02d:%02d" % [dt.year, dt.month, dt.day, dt.hour, dt.minute]

## Get formatted play time string (e.g. "2h 34m")
func get_play_time_string(slot: int) -> String:
	var meta: Dictionary = get_metadata(slot)
	if meta.is_empty():
		return ""
	var seconds: int = int(meta.get("play_time", 0))
	var hours: int = seconds / 3600
	var minutes: int = (seconds % 3600) / 60
	if hours > 0:
		return "%dh %02dm" % [hours, minutes]
	return "%dm %02ds" % [minutes, seconds % 60]

# ─────────────────────────────────────────────
# PRIVATE HELPERS
# ─────────────────────────────────────────────

func _write_metadata(slot: int, meta: Dictionary) -> void:
	var meta_path: String = META_FILE_PATTERN % slot
	var file: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(meta))
		file.close()
	_metadata_cache[slot] = meta

func _load_all_metadata() -> void:
	for i in range(MAX_SAVE_SLOTS):
		var meta_path: String = META_FILE_PATTERN % i
		if not FileAccess.file_exists(meta_path):
			continue
		var file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
		if file == null:
			continue
		var json: JSON = JSON.new()
		if json.parse(file.get_as_text()) == OK:
			_metadata_cache[i] = json.data
		file.close()

func _get_user_data_dir() -> String:
	return OS.get_user_data_dir()
