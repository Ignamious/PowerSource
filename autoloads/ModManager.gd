## ModManager.gd
## ============================================================
## MOD MANAGER SINGLETON (Autoload)
## ============================================================
## Handles discovery, loading, and integration of game mods.
##
## MOD STRUCTURE (each mod is a folder in user://mods/):
##   my_mod/
##     mod.json          <- Manifest file (required)
##     items.gd          <- Optional: new item definitions
##     buildings.gd      <- Optional: new building definitions
##     recipes.gd        <- Optional: new recipe definitions
##     research.gd       <- Optional: new research nodes
##     textures/         <- Optional: custom textures
##     scripts/          <- Optional: custom game logic
##
## mod.json FORMAT:
##   {
##     "id": "my_mod",
##     "name": "My Awesome Mod",
##     "version": "1.0.0",
##     "author": "YourName",
##     "description": "Adds cool stuff",
##     "game_version_min": "0.1.0",
##     "dependencies": []
##   }
## ============================================================

extends Node

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Directory where mods are stored
const MODS_DIR := "user://mods/"

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## List of all discovered mod manifests (regardless of enabled state)
var available_mods: Array[Dictionary] = []

## List of currently enabled mod IDs (in load order)
var enabled_mod_ids: Array[String] = []

## Map of mod_id -> manifest dict for quick lookup
var _mod_registry: Dictionary = {}

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	# Ensure mods directory exists
	if not DirAccess.dir_exists_absolute(MODS_DIR):
		DirAccess.make_dir_recursive_absolute(MODS_DIR)

	_discover_mods()
	_load_enabled_list()
	_load_enabled_mods()
	print("ModManager: Ready. Found %d mods, %d enabled." % [available_mods.size(), enabled_mod_ids.size()])

# ─────────────────────────────────────────────
# PUBLIC METHODS
# ─────────────────────────────────────────────

## Get all available mods (for the Mods screen)
func get_available_mods() -> Array[Dictionary]:
	return available_mods

## Check if a specific mod is enabled
func is_mod_enabled(mod_id: String) -> bool:
	return mod_id in enabled_mod_ids

## Enable or disable a mod (requires game restart to fully apply)
func set_mod_enabled(mod_id: String, enabled: bool) -> void:
	if enabled and mod_id not in enabled_mod_ids:
		enabled_mod_ids.append(mod_id)
	elif not enabled:
		enabled_mod_ids.erase(mod_id)
	_save_enabled_list()

## Get the manifest for a specific mod
func get_mod_manifest(mod_id: String) -> Dictionary:
	return _mod_registry.get(mod_id, {})

## Open the mods folder in the system file explorer
func open_mods_folder() -> void:
	var path := OS.get_user_data_dir() + "/mods"
	OS.shell_open(path)

# ─────────────────────────────────────────────
# PRIVATE: DISCOVERY
# ─────────────────────────────────────────────

## Scan the mods directory for mod folders
func _discover_mods() -> void:
	available_mods.clear()
	_mod_registry.clear()

	var dir := DirAccess.open(MODS_DIR)
	if dir == null:
		return

	dir.list_dir_begin()
	var folder_name := dir.get_next()

	while folder_name != "":
		if dir.current_is_dir() and not folder_name.begins_with("."):
			var manifest_path := MODS_DIR + folder_name + "/mod.json"
			if FileAccess.file_exists(manifest_path):
				var manifest := _load_manifest(manifest_path)
				if not manifest.is_empty():
					manifest["folder"] = folder_name
					available_mods.append(manifest)
					_mod_registry[manifest.get("id", folder_name)] = manifest
		folder_name = dir.get_next()

	dir.list_dir_end()
	print("ModManager: Discovered %d mods." % available_mods.size())

## Load and parse a mod's manifest file
func _load_manifest(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}

	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_warning("ModManager: Failed to parse manifest at %s" % path)
		return {}

	file.close()
	return json.data

# ─────────────────────────────────────────────
# PRIVATE: LOADING
# ─────────────────────────────────────────────

## Load the list of enabled mods from the settings file
func _load_enabled_list() -> void:
	var config := ConfigFile.new()
	if config.load("user://mods_config.cfg") == OK:
		enabled_mod_ids = config.get_value("mods", "enabled", [])
	else:
		enabled_mod_ids = []

## Save the list of enabled mods
func _save_enabled_list() -> void:
	var config := ConfigFile.new()
	config.set_value("mods", "enabled", enabled_mod_ids)
	config.save("user://mods_config.cfg")

## Actually load and apply all enabled mods into GameData
func _load_enabled_mods() -> void:
	var loaded_count := 0

	for mod_id in enabled_mod_ids:
		if not _mod_registry.has(mod_id):
			push_warning("ModManager: Enabled mod '%s' not found. Skipping." % mod_id)
			continue

		var manifest: Dictionary = _mod_registry[mod_id]
		var folder: String = manifest.get("folder", mod_id)

		# Try to load each optional data file
		# Mods can add items, buildings, recipes, research
		# TODO: Implement data injection into GameData
		# For now, just log that we found the mod
		print("ModManager: Loading mod '%s' v%s by %s" % [
			manifest.get("name", mod_id),
			manifest.get("version", "?"),
			manifest.get("author", "Unknown")
		])
		loaded_count += 1

	EventBus.mods_loaded.emit(loaded_count)
