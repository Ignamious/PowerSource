## GameData.gd
## ============================================================
## GAME DATA REGISTRY SINGLETON (Autoload)
## ============================================================
## Loads all static game data from JSON files at startup.
##
## DATA FILES:
##   data/items.json     – non-placeable items (resources, components, tools…)
##   data/buildings.json – placeable buildings (also inventory items)
##   data/research.json  – research tree
##
## ACCESSING DATA:
##   GameData.get_item("iron_ore")      → dict (checks ITEMS then BUILDINGS)
##   GameData.get_building("iron_miner")→ dict (BUILDINGS only)
##   GameData.get_recipe("iron_miner")  → dict with inputs/outputs/time
##   GameData.ITEMS                     → all items (including buildings-as-items)
##   GameData.BUILDINGS                 → placed-building data only
##   GameData.RESEARCH                  → research tree
## ============================================================

extends Node

# ─────────────────────────────────────────────
# ENUMS  (kept in GDScript – used throughout the codebase)
# ─────────────────────────────────────────────

## Biome terrain types — used by WorldGenerator and Chunk.tile_data.
## Legacy TileType alias kept for backwards compat during migration.
enum BiomeType {
	DEEP_WATER     = 0,
	SHALLOW_WATER  = 1,
	SHORELINE      = 2,
	BEACH          = 3,
	SAND           = 4,
	DESERT         = 5,
	DIRT           = 6,
	GRASS          = 7,
	SWAMP          = 8,
	BARREN_PLAINS  = 9,
	VERDANT_PLAINS = 10,
	LUSH_PLAINS    = 11,
}
const TileType = BiomeType

## Resource deposit types embedded in terrain
enum ResourceType {
	NONE          = 0,
	IRON_ORE      = 1,
	COPPER_ORE    = 2,
	COAL          = 3,
	SILVER_ORE    = 4,
	GOLD_ORE      = 5,
	OIL           = 6,
	TREES         = 7,
	WATER_SOURCE  = 8,
	STONE_DEPOSIT = 9,
	SAND_DEPOSIT  = 10,
	THORIUM       = 11,
	URANIUM       = 12,
}

## Item categories
enum ItemCategory {
	RAW_RESOURCE = 0,
	REFINED      = 1,
	COMPONENT    = 2,
	BUILDING     = 3,
	POWER        = 4,
	TOOL         = 5,
	CONSUMABLE   = 6,
	FLUID        = 7,
}

## Building categories
enum BuildingCategory {
	MINING      = 0,
	PROCESSING  = 1,
	LOGISTICS   = 2,
	POWER       = 3,
	RESEARCH    = 4,
	STORAGE     = 5,
	DEFENSE     = 6,
	ENVIRONMENT = 7,
}

## Building rotation
enum Rotation {
	NORTH = 0,
	EAST  = 1,
	SOUTH = 2,
	WEST  = 3,
}

## Power roles
enum PowerRole {
	CONSUMER = 0,
	PRODUCER = 1,
	STORAGE  = 2,
	POLE     = 3,
}

# ─────────────────────────────────────────────
# STRING → ENUM MAPS  (used when parsing JSON)
# ─────────────────────────────────────────────

const _ITEM_CATEGORY_MAP: Dictionary = {
	"RAW_RESOURCE": ItemCategory.RAW_RESOURCE,
	"REFINED":      ItemCategory.REFINED,
	"COMPONENT":    ItemCategory.COMPONENT,
	"BUILDING":     ItemCategory.BUILDING,
	"POWER":        ItemCategory.POWER,
	"TOOL":         ItemCategory.TOOL,
	"CONSUMABLE":   ItemCategory.CONSUMABLE,
	"FLUID":        ItemCategory.FLUID,
}

const _BUILDING_CATEGORY_MAP: Dictionary = {
	"MINING":      BuildingCategory.MINING,
	"PROCESSING":  BuildingCategory.PROCESSING,
	"LOGISTICS":   BuildingCategory.LOGISTICS,
	"POWER":       BuildingCategory.POWER,
	"RESEARCH":    BuildingCategory.RESEARCH,
	"STORAGE":     BuildingCategory.STORAGE,
	"DEFENSE":     BuildingCategory.DEFENSE,
	"ENVIRONMENT": BuildingCategory.ENVIRONMENT,
}

const _POWER_ROLE_MAP: Dictionary = {
	"CONSUMER": PowerRole.CONSUMER,
	"PRODUCER": PowerRole.PRODUCER,
	"STORAGE":  PowerRole.STORAGE,
	"POLE":     PowerRole.POLE,
}

const _RESOURCE_TYPE_MAP: Dictionary = {
	"NONE":          ResourceType.NONE,
	"IRON_ORE":      ResourceType.IRON_ORE,
	"COPPER_ORE":    ResourceType.COPPER_ORE,
	"COAL":          ResourceType.COAL,
	"SILVER_ORE":    ResourceType.SILVER_ORE,
	"GOLD_ORE":      ResourceType.GOLD_ORE,
	"OIL":           ResourceType.OIL,
	"TREES":         ResourceType.TREES,
	"WATER_SOURCE":  ResourceType.WATER_SOURCE,
	"STONE_DEPOSIT": ResourceType.STONE_DEPOSIT,
	"SAND_DEPOSIT":  ResourceType.SAND_DEPOSIT,
}

const _TILE_TYPE_MAP: Dictionary = {
	"DEEP_WATER":     BiomeType.DEEP_WATER,
	"SHALLOW_WATER":  BiomeType.SHALLOW_WATER,
	"SHORELINE":      BiomeType.SHORELINE,
	"BEACH":          BiomeType.BEACH,
	"SAND":           BiomeType.SAND,
	"DESERT":         BiomeType.DESERT,
	"DIRT":           BiomeType.DIRT,
	"GRASS":          BiomeType.GRASS,
	"SWAMP":          BiomeType.SWAMP,
	"BARREN_PLAINS":  BiomeType.BARREN_PLAINS,
	"VERDANT_PLAINS": BiomeType.VERDANT_PLAINS,
	"LUSH_PLAINS":    BiomeType.LUSH_PLAINS,
}

# ─────────────────────────────────────────────
# DATA DICTIONARIES
# ─────────────────────────────────────────────

## All inventory-holdable items: non-building items + buildings (which are also items).
## Key: item_id   Value: dict with all item properties.
var ITEMS: Dictionary = {}

## Placed-building data only. A subset of entries from buildings.json.
## Key: building_id   Value: dict with full building + item properties.
var BUILDINGS: Dictionary = {}

## Research tree nodes.
## Key: research_id   Value: dict with research properties.
var RESEARCH: Dictionary = {}

## Crafting recipes derived from items.json and buildings.json "recipe" fields.
## Key: recipe_id (= item_id)  Value: {inputs, outputs, time, hand_craftable}
var RECIPES: Dictionary = {}

## Biome definitions loaded from biomes.json.
## Key: biome_name (e.g. "GRASS")  Value: dict with walkable, speed_modifier, color, etc.
var BIOMES: Dictionary = {}

## Global simulation mutex — protects chunk/building data shared between
## simulation threads and the main (UI/render) thread.
var sim_mutex: Mutex = Mutex.new()

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	_load_all_json()
	print("GameData: Loaded %d biomes, %d items, %d buildings, %d research nodes, %d recipes." % [
		BIOMES.size(), ITEMS.size(), BUILDINGS.size(), RESEARCH.size(), RECIPES.size()
	])

# ─────────────────────────────────────────────
# JSON LOADING
# ─────────────────────────────────────────────

func _load_all_json() -> void:
	_load_biomes()
	_load_items()
	_derive_craft_in_after_items()
	_load_buildings()
	_load_research()

func _load_biomes() -> void:
	var raw := _read_json("res://data/biomes.json")
	for biome_name in raw:
		var b: Dictionary = raw[biome_name]
		var c: Array = b.get("color", [1.0, 0.0, 1.0])
		b["_color"] = Color(c[0], c[1], c[2])
		BIOMES[biome_name] = b

func get_biome(biome_id: int) -> Dictionary:
	for b in BIOMES.values():
		if b.get("id", -1) == biome_id:
			return b
	return {}

func is_biome_walkable(biome_id: int) -> bool:
	var b := get_biome(biome_id)
	return b.get("walkable", true)

func get_biome_speed_modifier(biome_id: int) -> float:
	var b := get_biome(biome_id)
	return b.get("speed_modifier", 0.0)

func get_biome_color(biome_id: int) -> Color:
	var b := get_biome(biome_id)
	return b.get("_color", Color.MAGENTA)

func _load_items() -> void:
	var raw := _read_json("res://data/items.json")
	for item_id in raw:
		if item_id.begins_with("_"):
			continue  # Skip comment keys
		var entry: Dictionary = raw[item_id]
		var processed := _process_item_entry(item_id, entry)
		ITEMS[item_id] = processed
		# Build recipe index
		if processed.get("hand_craftable", false) and processed.get("recipe") != null:
			RECIPES[item_id] = {
				"name":             processed.get("name", item_id),
				"building":         "player_craft",
				"inputs":           processed["recipe"].get("inputs", {}),
				"outputs":          processed["recipe"].get("outputs", {}),
				"time":             processed.get("craft_time", 1.0),
				"hand_craftable":   true,
				"requires_research": processed.get("requires_research", ""),
			}

func _load_buildings() -> void:
	var raw := _read_json("res://data/buildings.json")
	for bid in raw:
		if bid.begins_with("_"):
			continue
		var entry: Dictionary = raw[bid]
		var processed := _process_building_entry(bid, entry)
		BUILDINGS[bid] = processed
		# Buildings are also items in inventory
		ITEMS[bid] = processed
		# Build recipe index
		if processed.get("hand_craftable", false) and processed.get("recipe") != null:
			RECIPES[bid] = {
				"name":             processed.get("name", bid),
				"building":         "player_craft",
				"inputs":           processed["recipe"].get("inputs", {}),
				"outputs":          processed["recipe"].get("outputs", {}),
				"time":             processed.get("craft_time", 1.0),
				"hand_craftable":   true,
				"requires_research": processed.get("requires_research", ""),
			}

## After loading items: set craft_in for Smelter outputs; default remaining to Assembler.
func _derive_craft_in_after_items() -> void:
	for item_id in ITEMS:
		var def: Dictionary = ITEMS[item_id]
		var out_id: String = def.get("smelts_into", "")
		if not out_id.is_empty() and ITEMS.has(out_id):
			if ITEMS[out_id].get("craft_in", "").is_empty():
				ITEMS[out_id]["craft_in"] = "Smelter"
	for item_id in ITEMS:
		if ITEMS[item_id].get("craft_in", "").is_empty():
			ITEMS[item_id]["craft_in"] = "Assembler"

func _load_research() -> void:
	var raw := _read_json("res://data/research.json")
	for rid in raw:
		if rid.begins_with("_"):
			continue
		RESEARCH[rid] = raw[rid]

# ─────────────────────────────────────────────
# ENTRY PROCESSORS  (convert JSON types to GDScript types)
# ─────────────────────────────────────────────

func _process_item_entry(item_id: String, raw: Dictionary) -> Dictionary:
	var d := raw.duplicate(true)
	d["id"] = item_id
	# Convert category string → enum int
	if d.has("category") and d["category"] is String:
		d["category"] = _ITEM_CATEGORY_MAP.get(d["category"], ItemCategory.COMPONENT)
	# Convert resource_type string → enum int
	if d.has("resource_type") and d["resource_type"] is String:
		d["resource_type"] = _RESOURCE_TYPE_MAP.get(d["resource_type"], ResourceType.NONE)
	# Convert [r,g,b] color array → Color
	if d.has("color") and d["color"] is Array:
		d["color"] = _arr_to_color(d["color"])
	# craft_in: from JSON or derive for items (non-buildings)
	var ci: String = raw.get("craft_in", raw.get("CRAFT_IN", ""))
	if ci.is_empty():
		if d.get("hand_craftable", false) and d.get("recipe") != null:
			ci = "Hand"
		elif d.get("resource_type", ResourceType.NONE) != ResourceType.NONE and d.get("recipe") == null:
			ci = "Miner"
		else:
			ci = ""  # Smelter/Assembler set in post-pass or defaulted in get_craft_in
	d["craft_in"] = ci
	return d

func _process_building_entry(bid: String, raw: Dictionary) -> Dictionary:
	var d: Dictionary = _process_item_entry(bid, raw)
	# Category for buildings uses BuildingCategory enum
	if d.has("category") and d["category"] is String:
		d["category"] = _BUILDING_CATEGORY_MAP.get(d["category"], BuildingCategory.PROCESSING)
	elif d.has("category") and not (d["category"] is int):
		d["category"] = BuildingCategory.PROCESSING
	# Convert power_role string → enum int
	if d.has("power_role") and d["power_role"] is String:
		d["power_role"] = _POWER_ROLE_MAP.get(d["power_role"], PowerRole.CONSUMER)
	# Convert grid_size [w,h] array → Vector2i
	if d.has("grid_size") and d["grid_size"] is Array:
		var gs: Array = d["grid_size"]
		d["grid_size"] = Vector2i(gs[0] as int, gs[1] as int)
	# Convert requires_ore string → enum int
	if d.has("requires_ore") and d["requires_ore"] is String:
		d["requires_ore"] = _RESOURCE_TYPE_MAP.get(d["requires_ore"], ResourceType.NONE)
	# Convert can_place_on string array → int array
	if d.has("can_place_on") and d["can_place_on"] is Array:
		var arr: Array = d["can_place_on"]
		var int_arr: Array[int] = []
		for v in arr:
			int_arr.append(_TILE_TYPE_MAP.get(v as String, TileType.GRASS) as int)
	# craft_in: from JSON or derive for buildings
	var ci: String = raw.get("craft_in", raw.get("CRAFT_IN", ""))
	if ci.is_empty():
		ci = "Hand" if (d.get("hand_craftable", false) and d.get("recipe") != null) else "Assembler"
	d["craft_in"] = ci
	return d

# ─────────────────────────────────────────────
# HELPERS
# ─────────────────────────────────────────────

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("GameData: JSON file not found: %s" % path)
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("GameData: Cannot open %s" % path)
		return {}
	var text: String = file.get_as_text()
	file.close()
	var json := JSON.new()
	var err: Error = json.parse(text)
	if err != OK:
		push_error("GameData: JSON parse error in %s: %s" % [path, json.get_error_message()])
		return {}
	var result = json.get_data()
	if result is Dictionary:
		return result
	push_error("GameData: Expected a JSON object in %s" % path)
	return {}

func _arr_to_color(arr: Array) -> Color:
	match arr.size():
		3: return Color(arr[0] as float, arr[1] as float, arr[2] as float)
		4: return Color(arr[0] as float, arr[1] as float, arr[2] as float, arr[3] as float)
		_: return Color(0.5, 0.5, 0.5)

# ─────────────────────────────────────────────
# PUBLIC API  (same signatures as before so callers don't break)
# ─────────────────────────────────────────────

## Returns item definition. Searches ITEMS first (includes buildings).
func get_item(item_id: String) -> Dictionary:
	return ITEMS.get(item_id, {})

## Returns building definition (placeable buildings only).
func get_building(building_id: String) -> Dictionary:
	return BUILDINGS.get(building_id, {})

## Returns recipe for crafting item_id, or {} if none.
## Builds from item/building definition (items.json or buildings.json) so crafting uses the same source as the rest of the game.
func get_recipe(item_id: String) -> Dictionary:
	var def: Dictionary = get_item(item_id)
	if def.is_empty():
		return {}
	if not def.get("hand_craftable", false) or def.get("recipe") == null:
		return {}
	var r: Variant = def["recipe"]
	var recipe_dict: Dictionary = r if r is Dictionary else {}
	return {
		"name":               def.get("name", item_id),
		"building":           "player_craft",
		"inputs":             recipe_dict.get("inputs", {}),
		"outputs":            recipe_dict.get("outputs", {}),
		"time":               def.get("craft_time", 1.0),
		"hand_craftable":     true,
		"requires_research":  def.get("requires_research", ""),
	}

## Returns research node definition, or {} if not found.
func get_research(research_id: String) -> Dictionary:
	return RESEARCH.get(research_id, {})

## Returns true if item_id is a placeable building.
func is_building(item_id: String) -> bool:
	return BUILDINGS.has(item_id)

## Returns all building IDs in a given BuildingCategory.
func get_buildings_in_category(category: int) -> Array:
	var result: Array = []
	for bid in BUILDINGS:
		if BUILDINGS[bid].get("category", -1) == category:
			result.append(bid)
	return result

## Returns where an item can be crafted: "Hand", "Miner", "Smelter", "Assembler", "Refinery", "Crusher", etc.
func get_craft_in(item_id: String) -> String:
	var def: Dictionary = get_item(item_id)
	if def.is_empty():
		return "Assembler"
	return def.get("craft_in", "Assembler")

## Returns build menu entries for a building category: Array of { item_id, def, craft_in, hand_craftable }.
func get_build_menu_entries(category: int) -> Array:
	var result: Array = []
	for bid in get_buildings_in_category(category):
		var def: Dictionary = get_building(bid)
		if def.is_empty():
			continue
		result.append({
			"item_id": bid,
			"def": def,
			"craft_in": get_craft_in(bid),
			"hand_craftable": def.get("hand_craftable", false),
		})
	return result

## Returns all hand-craftable recipe IDs.
func get_hand_craftable_recipes() -> Array:
	var result: Array = []
	for rid in RECIPES:
		if RECIPES[rid].get("hand_craftable", false):
			result.append(rid)
	return result

## Returns recipe IDs whose craft_in matches the given building craft_type.
## e.g. get_recipes_for_building("Assembler") returns all Assembler recipes.
func get_recipes_for_building(craft_type: String) -> Array:
	var result: Array = []
	for item_id in ITEMS:
		var def: Dictionary = ITEMS[item_id]
		if def.get("craft_in", "") == craft_type and def.get("recipe") != null:
			result.append(item_id)
	return result

## Returns the full recipe dict for any item_id (not just hand-craftable).
func get_any_recipe(item_id: String) -> Dictionary:
	if RECIPES.has(item_id):
		return RECIPES[item_id]
	var def: Dictionary = get_item(item_id)
	if def.is_empty() or def.get("recipe") == null:
		return {}
	var r: Variant = def["recipe"]
	var recipe_dict: Dictionary = r if r is Dictionary else {}
	return {
		"name":               def.get("name", item_id),
		"inputs":             recipe_dict.get("inputs", {}),
		"outputs":            recipe_dict.get("outputs", {}),
		"time":               def.get("craft_time", 1.0),
		"hand_craftable":     def.get("hand_craftable", false),
		"craft_in":           def.get("craft_in", "Assembler"),
		"requires_research":  def.get("requires_research", ""),
	}


## Path to project icon, used as fallback when no item-specific icon exists
const DEFAULT_ICON_PATH := "res://icon.svg"

## Load a Texture2D from the primary path, falling back to fallback_path,
## then to icon.svg if neither exists. Never returns null for item/building icons.
## Usage: var tex = GameData.load_texture(idef.get("icon",""), idef.get("icon_fallback",""))
func load_texture(primary: String, fallback: String = "") -> Texture2D:
	if not primary.is_empty() and ResourceLoader.exists(primary):
		return ResourceLoader.load(primary) as Texture2D
	if not fallback.is_empty() and ResourceLoader.exists(fallback):
		return ResourceLoader.load(fallback) as Texture2D
	if ResourceLoader.exists(DEFAULT_ICON_PATH):
		return ResourceLoader.load(DEFAULT_ICON_PATH) as Texture2D
	return null

## Fallback Color for an item when no icon is available.
func get_item_color(item_id: String) -> Color:
	var def: Dictionary = get_item(item_id)
	var col = def.get("color", null)
	if col is Color:
		return col
	return Color(0.40, 0.40, 0.45)

## Legacy helper kept for compatibility: returns BUILDINGS category enum int.
func get_building_category_int(name: String) -> int:
	return _BUILDING_CATEGORY_MAP.get(name, -1)

# ─────────────────────────────────────────────
# PLAYER UPGRADES  (referenced by Player.gd equipment system)
# ─────────────────────────────────────────────
## Derived at runtime from equipped item stats rather than a separate dict.
## Kept as an empty placeholder so old code that does
##   GameData.PLAYER_UPGRADES.get(...)
## doesn't crash while we finish the migration.
var PLAYER_UPGRADES: Dictionary = {}
