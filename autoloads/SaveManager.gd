## SaveManager.gd
## ============================================================
## SAVE / LOAD MANAGER SINGLETON (Autoload)
## ============================================================
## Autosave: 5 rotating files (Auto_Save_1 ... Auto_Save_5).
## Manual save: user-named files (e.g. "PowerSource-2026-03-13-23-50").
## Load by save_key (autosave key or manual filename without .json).
## ============================================================

extends Node

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const SAVE_SUBPATH := "PowerSource/saves"
const SAVE_FORMAT_VERSION := 1
const AUTOSAVE_COUNT := 5
const AUTOSAVE_PREFIX := "Auto_Save_"
const AUTOSAVE_NEXT_FILE := "_autosave_next.txt"
const GAME_NAME := "PowerSource"

## Runtime save directory (set in _ready); always ends with /
var _save_dir: String = ""

## Next autosave index to overwrite (1..5). Persisted in _autosave_next.txt.
var _autosave_next_index: int = 1

## Currently loaded save key (e.g. "Auto_Save_3" or "MySave"); empty if new game.
var current_save_key: String = ""

## Metadata cache: save_key -> meta dict
var _metadata_cache: Dictionary = {}

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	var docs: String = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	_save_dir = docs.path_join(SAVE_SUBPATH)
	if not _save_dir.ends_with("/"):
		_save_dir += "/"
	if not DirAccess.dir_exists_absolute(_save_dir):
		var err: Error = DirAccess.make_dir_recursive_absolute(_save_dir)
		if err != OK:
			push_error("SaveManager: Failed to create save dir: %s (error %d)" % [_save_dir, err])
	_load_autosave_next_index()
	_load_all_metadata()
	print("SaveManager: Ready. Save dir: %s" % _save_dir)

# ─────────────────────────────────────────────
# PUBLIC: SAVE
# ─────────────────────────────────────────────

## Autosave: write to next of 5 rotating slots (Auto_Save_1 .. Auto_Save_5).
func save_autosave(game_state: Dictionary) -> bool:
	game_state["_format_version"] = SAVE_FORMAT_VERSION
	game_state["_save_time"] = Time.get_unix_time_from_system()
	game_state["_play_time_seconds"] = game_state.get("play_time_seconds", 0)

	var key: String = AUTOSAVE_PREFIX + str(_autosave_next_index)
	var save_path: String = _save_dir + key + ".json"
	var json_string: String = JSON.stringify(game_state, "\t")

	var file: FileAccess = FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: Cannot open autosave for writing: %s" % save_path)
		return false
	file.store_string(json_string)
	file.close()

	var meta: Dictionary = {
		"key": key,
		"display_name": "Auto Save %d" % _autosave_next_index,
		"seed": game_state.get("seed", ""),
		"save_time": game_state["_save_time"],
		"play_time": game_state["_play_time_seconds"],
		"player_pos": game_state.get("player_position", Vector2.ZERO),
		"type": "autosave",
	}
	_write_metadata_for_key(key, meta)
	_metadata_cache[key] = meta

	# Rotate: next time overwrite (current % 5) + 1
	_autosave_next_index = (_autosave_next_index % AUTOSAVE_COUNT) + 1
	_persist_autosave_next_index()

	current_save_key = key
	EventBus.game_saved.emit(0)
	print("SaveManager: Autosave -> %s (next will be %d)" % [key, _autosave_next_index])
	return true

## Manual save: save with user-provided name (pre-fill with get_default_manual_save_name()).
func save_manual(save_name: String, game_state: Dictionary) -> bool:
	var key: String = _sanitize_save_name(save_name)
	if key.is_empty():
		push_error("SaveManager: Save name invalid or empty")
		return false

	game_state["_format_version"] = SAVE_FORMAT_VERSION
	game_state["_save_time"] = Time.get_unix_time_from_system()
	game_state["_play_time_seconds"] = game_state.get("play_time_seconds", 0)

	var save_path: String = _save_dir + key + ".json"
	var json_string: String = JSON.stringify(game_state, "\t")

	var file: FileAccess = FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: Cannot open manual save for writing: %s" % save_path)
		return false
	file.store_string(json_string)
	file.close()

	var display_name: String = save_name.strip_edges()
	if display_name.is_empty():
		display_name = key
	var meta: Dictionary = {
		"key": key,
		"display_name": display_name,
		"seed": game_state.get("seed", ""),
		"save_time": game_state["_save_time"],
		"play_time": game_state["_play_time_seconds"],
		"player_pos": game_state.get("player_position", Vector2.ZERO),
		"type": "manual",
	}
	_write_metadata_for_key(key, meta)
	_metadata_cache[key] = meta

	current_save_key = key
	EventBus.game_saved.emit(0)
	print("SaveManager: Manual save -> %s" % key)
	return true

## Default name for manual save dialog: "GameName-YYYY-MM-DD-HH-MM"
func get_default_manual_save_name() -> String:
	var unix: int = int(Time.get_unix_time_from_system())
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(unix)
	return "%s-%04d-%02d-%02d-%02d-%02d" % [GAME_NAME, dt.year, dt.month, dt.day, dt.hour, dt.minute]

# ─────────────────────────────────────────────
# PUBLIC: LOAD
# ─────────────────────────────────────────────

## Load a game by save_key (e.g. "Auto_Save_3" or "MySave").
func load_game(save_key: String) -> Dictionary:
	if save_key.is_empty():
		push_error("SaveManager: Empty save_key")
		return {}

	var save_path: String = _save_dir + save_key + ".json"
	if not FileAccess.file_exists(save_path):
		push_error("SaveManager: Save file does not exist: %s" % save_path)
		return {}

	var file: FileAccess = FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		push_error("SaveManager: Cannot open save file: %s" % save_path)
		return {}

	var json_string: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	if json.parse(json_string) != OK:
		push_error("SaveManager: Failed to parse save JSON: %s" % json.get_error_message())
		return {}

	var game_state: Dictionary = json.data
	current_save_key = save_key
	EventBus.game_loaded.emit(0)
	print("SaveManager: Loaded %s" % save_key)
	return game_state

## Check if ANY save exists (for Continue button).
func has_any_save() -> bool:
	return get_saved_slots().size() > 0

## Key of the most recently saved game (for Continue).
func get_most_recent_save_key() -> String:
	var slots: Array = get_saved_slots()
	if slots.is_empty():
		return ""
	return slots[0]["key"]

## Display name of the most recent save (for Continue button subtitle).
func get_most_recent_display_name() -> String:
	var slots: Array = get_saved_slots()
	if slots.is_empty():
		return ""
	return slots[0].get("display_name", slots[0]["key"])

# ─────────────────────────────────────────────
# PUBLIC: LIST / METADATA
# ─────────────────────────────────────────────

## All saves (autosave + manual), newest first. Each: { "key", "display_name", "meta", "type" }.
func get_saved_slots() -> Array:
	var list: Array = []

	# Autosave slots 1..5 that exist
	for i in range(1, AUTOSAVE_COUNT + 1):
		var key: String = AUTOSAVE_PREFIX + str(i)
		var meta_path: String = _save_dir + key + "_meta.json"
		if not FileAccess.file_exists(meta_path):
			continue
		var meta: Dictionary = _read_meta_file(meta_path)
		if meta.is_empty():
			continue
		meta["key"] = key
		meta["display_name"] = "Auto Save %d" % i
		meta["type"] = "autosave"
		list.append({ "key": key, "display_name": meta["display_name"], "meta": meta, "type": "autosave" })

	# Manual saves: *.json in dir, exclude Auto_Save_*, exclude *_meta.json
	var dir := DirAccess.open(_save_dir)
	if dir:
		dir.list_dir_begin()
		var f: String = dir.get_next()
		while f != "":
			if not f.ends_with(".json") or f.begins_with(AUTOSAVE_PREFIX) or f.ends_with("_meta.json"):
				f = dir.get_next()
				continue
			var key: String = f.get_basename()
			var meta_path: String = _save_dir + key + "_meta.json"
			var meta: Dictionary = {}
			var display_name: String = key
			if FileAccess.file_exists(meta_path):
				meta = _read_meta_file(meta_path)
				display_name = meta.get("display_name", key)
			meta["key"] = key
			meta["display_name"] = display_name
			meta["type"] = "manual"
			list.append({ "key": key, "display_name": display_name, "meta": meta, "type": "manual" })
			f = dir.get_next()
		dir.list_dir_end()

	list.sort_custom(func(a, b): return a["meta"].get("save_time", 0.0) > b["meta"].get("save_time", 0.0))
	return list

## Human-readable timestamp from meta dict.
func get_save_time_string_from_meta(meta: Dictionary) -> String:
	if meta.is_empty():
		return "Empty"
	var unix_time: float = meta.get("save_time", 0.0)
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(int(unix_time))
	return "%04d-%02d-%02d %02d:%02d" % [dt.year, dt.month, dt.day, dt.hour, dt.minute]

## Formatted play time from meta (e.g. "2h 34m").
func get_play_time_string_from_meta(meta: Dictionary) -> String:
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

func _sanitize_save_name(name: String) -> String:
	var s: String = name.strip_edges()
	# Allow letters, digits, space, hyphen, underscore; replace rest with underscore
	var out: String = ""
	for i in range(s.length()):
		var c: String = s.substr(i, 1)
		if c >= "A" and c <= "Z" or c >= "a" and c <= "z" or c >= "0" and c <= "9" or c == " " or c == "-" or c == "_":
			out += c
		else:
			out += "_"
	# Collapse spaces to single, replace spaces with underscore for filename
	out = out.replace("  ", " ").replace(" ", "_")
	# Trim underscores
	while out.begins_with("_"):
		out = out.substr(1)
	while out.ends_with("_"):
		out = out.substr(0, out.length() - 1)
	return out

func _write_metadata_for_key(key: String, meta: Dictionary) -> void:
	var meta_path: String = _save_dir + key + "_meta.json"
	var file: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(meta))
		file.close()
	_metadata_cache[key] = meta

func _read_meta_file(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json: JSON = JSON.new()
	if json.parse(file.get_as_text()) != OK:
		file.close()
		return {}
	file.close()
	return json.data

func _load_autosave_next_index() -> void:
	var path: String = _save_dir + AUTOSAVE_NEXT_FILE
	if not FileAccess.file_exists(path):
		_autosave_next_index = 1
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		_autosave_next_index = 1
		return
	var s: String = file.get_as_text().strip_edges()
	file.close()
	var n: int = s.to_int()
	if n >= 1 and n <= AUTOSAVE_COUNT:
		_autosave_next_index = n
	else:
		_autosave_next_index = 1

func _persist_autosave_next_index() -> void:
	var file: FileAccess = FileAccess.open(_save_dir + AUTOSAVE_NEXT_FILE, FileAccess.WRITE)
	if file:
		file.store_string(str(_autosave_next_index))
		file.close()

func _load_all_metadata() -> void:
	var slots: Array = get_saved_slots()
	for entry in slots:
		var key: String = entry["key"]
		_metadata_cache[key] = entry["meta"]
