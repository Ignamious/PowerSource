## TileAssetLoader.gd
## ============================================================
## Handles loading tile and resource texture assets with fallback.
##
## DIRECTORY STRUCTURE:
##   assets/tiles/{biome_name}/          — biome tile variants
##     grass_1.png, grass_2.png, ...     — base variants
##     grass_edge_n.png, ...             — transition edges (future)
##   assets/resources/                   — ore density sprites
##     iron_ore_d4_1.png                 — density 4, variant 1
##     missing_resource.png              — red X fallback
## ============================================================

class_name TileAssetLoader
extends RefCounted

## Biome name lookup (BiomeType int -> folder name string)
const BIOME_NAMES: Dictionary = {
	0:  "deep_water",
	1:  "shallow_water",
	2:  "shoreline",
	3:  "beach",
	4:  "sand",
	5:  "desert",
	6:  "dirt",
	7:  "grass",
	8:  "swamp",
	9:  "barren_plains",
	10: "verdant_plains",
	11: "lush_plains",
}

## Resource name lookup (ResourceType int -> ore name string)
const RESOURCE_NAMES: Dictionary = {
	1:  "iron_ore",
	2:  "copper_ore",
	3:  "coal",
	4:  "silver_ore",
	5:  "gold_ore",
	6:  "oil",
	9:  "stone_deposit",
	10: "sand_deposit",
	11: "thorium",
	12: "uranium",
}

## Cache of loaded textures
var _tile_cache: Dictionary = {}
var _resource_cache: Dictionary = {}
var _fallback_texture: Texture2D = null

func _init() -> void:
	_load_fallback()

func _load_fallback() -> void:
	var path := "res://assets/resources/missing_resource.png"
	if ResourceLoader.exists(path):
		_fallback_texture = load(path)

## Get a tile texture for a biome + variant, or null if not available.
func get_tile_texture(biome_id: int, variant: int) -> Texture2D:
	var key := biome_id * 100 + variant
	if _tile_cache.has(key):
		return _tile_cache[key]

	var biome_name: String = BIOME_NAMES.get(biome_id, "")
	if biome_name.is_empty():
		return null

	var path := "res://assets/tiles/%s/%s_%d.png" % [biome_name, biome_name, variant + 1]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)

	_tile_cache[key] = tex
	return tex

## Get a resource density texture, or the red X fallback.
## density: 1–4 (4 = most dense)
## variant: 1+
func get_resource_texture(resource_type: int, density: int, variant: int = 1) -> Texture2D:
	var key := resource_type * 1000 + density * 10 + variant
	if _resource_cache.has(key):
		return _resource_cache[key]

	var res_name: String = RESOURCE_NAMES.get(resource_type, "")
	if res_name.is_empty():
		_resource_cache[key] = _fallback_texture
		return _fallback_texture

	var path := "res://assets/resources/%s_d%d_%d.png" % [res_name, density, variant]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)
	else:
		tex = _fallback_texture

	_resource_cache[key] = tex
	return tex

func get_fallback() -> Texture2D:
	return _fallback_texture
