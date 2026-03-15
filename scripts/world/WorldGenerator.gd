## WorldGenerator.gd
## ============================================================
## PROCEDURAL WORLD GENERATOR — Multi-Noise Biome System
## ============================================================
## Generates an infinite world from a seed string using layered
## FastNoiseLite maps for elevation, moisture, plains, and swamp
## placement, with adjacency-aware biome transitions.
##
## COORDINATE SYSTEMS:
##   World coordinates (tiles): individual tile position, e.g. (512, 33)
##   Chunk coordinates:         chunk_x = tile_x / CHUNK_SIZE
##   Each chunk = 32 x 32 tiles
##
## BIOME LAYERS (evaluated bottom-up):
##   1. elevation_noise  -> water vs land threshold
##   2. moisture_noise   -> dry (desert) vs wet (grass/swamp)
##   3. plains_noise     -> plains "lakes" with barren/verdant/lush rings
##   4. Post-pass        -> shoreline, beach, swamp adjacency enforcement
##
## THREAD SAFETY:
##   RefCounted — safe for worker threads. No Node references.
## ============================================================

class_name WorldGenerator
extends RefCounted

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

const CHUNK_SIZE := 32
const PREVIEW_SAMPLE_STEP := 2
const STARTING_CLEAR_RADIUS := 8

## BiomeType mirrors GameData.BiomeType so we don't depend on the autoload.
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

# ─── Elevation thresholds (remapped noise 0–1) ───
const E_DEEP_WATER    := 0.28
const E_SHALLOW_WATER := 0.35
const E_LAND          := 0.38

# ─── Moisture bands (remapped 0–1 after bias) ───
const M_DESERT := 0.30
const M_DRY    := 0.42
const M_WET    := 0.65

# ─── Plains depth thresholds (inverted noise 0–1) ───
const P_EDGE   := 0.62
const P_MID    := 0.72
const P_CENTER := 0.82

# ─── Tree types ───
enum TreeType { CONIFER = 0, PALM = 1, SWAMP_TREE = 2 }
const TREE_BIOMES: Dictionary = {
	BiomeType.GRASS: TreeType.CONIFER,
	BiomeType.DIRT:  TreeType.CONIFER,
	BiomeType.BEACH: TreeType.PALM,
	BiomeType.SWAMP: TreeType.SWAMP_TREE,
}
const FOREST_DENSITY_THRESHOLD := 0.45
const TREE_SCATTER_THRESHOLD := 0.3

# ─── Shoreline / Beach max width in tiles ───
const SHORE_MAX_WIDTH := 3
const BEACH_MIN_WATER_TILES := 40

# ─── Preview colors ───
const PREVIEW_COLORS: Dictionary = {
	BiomeType.DEEP_WATER:     Color(0.05, 0.15, 0.35),
	BiomeType.SHALLOW_WATER:  Color(0.15, 0.38, 0.65),
	BiomeType.SHORELINE:      Color(0.55, 0.50, 0.38),
	BiomeType.BEACH:          Color(0.90, 0.85, 0.65),
	BiomeType.SAND:           Color(0.78, 0.72, 0.52),
	BiomeType.DESERT:         Color(0.85, 0.75, 0.45),
	BiomeType.DIRT:           Color(0.48, 0.35, 0.20),
	BiomeType.GRASS:          Color(0.24, 0.48, 0.22),
	BiomeType.SWAMP:          Color(0.22, 0.32, 0.18),
	BiomeType.BARREN_PLAINS:  Color(0.62, 0.58, 0.42),
	BiomeType.VERDANT_PLAINS: Color(0.45, 0.60, 0.30),
	BiomeType.LUSH_PLAINS:    Color(0.30, 0.55, 0.20),
}

const RESOURCE_PREVIEW_COLORS: Dictionary = {
	ResourceType.IRON_ORE:      Color(0.75, 0.40, 0.15),
	ResourceType.COPPER_ORE:    Color(0.88, 0.55, 0.18),
	ResourceType.COAL:          Color(0.08, 0.07, 0.06),
	ResourceType.SILVER_ORE:    Color(0.80, 0.80, 0.88),
	ResourceType.GOLD_ORE:      Color(0.98, 0.85, 0.05),
	ResourceType.OIL:           Color(0.08, 0.05, 0.08),
	ResourceType.STONE_DEPOSIT: Color(0.60, 0.58, 0.55),
	ResourceType.SAND_DEPOSIT:  Color(0.88, 0.82, 0.60),
	ResourceType.THORIUM:       Color(0.40, 0.65, 0.40),
	ResourceType.URANIUM:       Color(0.25, 0.90, 0.25),
}

# ─────────────────────────────────────────────
# NOISE GENERATORS
# ─────────────────────────────────────────────

var _elevation_noise: FastNoiseLite
var _moisture_noise: FastNoiseLite
var _plains_noise: FastNoiseLite
var _swamp_noise: FastNoiseLite
var _resource_noises: Dictionary = {}
var _forest_noise: FastNoiseLite
var _tree_scatter_noise: FastNoiseLite

var _seed_int: int
var _initialized: bool = false

## World generation config (moisture bias, spacing, richness, preset)
var _config: Dictionary = {}

# ─────────────────────────────────────────────
# INITIALIZATION
# ─────────────────────────────────────────────

func initialize(seed_string: String, config: Dictionary = {}) -> void:
	_seed_int = _hash_seed(seed_string)
	_config = _apply_preset(config)
	_setup_noise_layers()
	_initialized = true
	print("WorldGenerator: seed='%s' hash=%d moisture=%d spacing=%d richness=%d preset=%s" % [
		seed_string, _seed_int,
		_config.get("moisture", 50),
		_config.get("resource_spacing", 100),
		_config.get("richness", 100),
		_config.get("preset", "normal"),
	])

func get_config() -> Dictionary:
	return _config

func _hash_seed(seed_string: String) -> int:
	var s := seed_string.to_upper()
	var hash_val: int = 2166136261
	for i in range(s.length()):
		hash_val ^= s.unicode_at(i)
		hash_val = (hash_val * 16777619) & 0x7FFFFFFF
	return hash_val

func _apply_preset(config: Dictionary) -> Dictionary:
	var c := config.duplicate()
	if not c.has("moisture"):
		c["moisture"] = 50
	if not c.has("resource_spacing"):
		c["resource_spacing"] = 100
	if not c.has("richness"):
		c["richness"] = 100
	if not c.has("preset"):
		c["preset"] = "normal"

	match c["preset"]:
		"mass_transit":
			c["resource_spacing"] = 150
			c["richness"] = 125
		"chaos":
			pass
		"island_hopping":
			c["moisture"] = 80
	return c

func _setup_noise_layers() -> void:
	var moisture_bias: float = _config.get("moisture", 50) / 100.0

	# ── ELEVATION ─────────────────────────────────────────
	_elevation_noise = FastNoiseLite.new()
	_elevation_noise.seed = _seed_int
	_elevation_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	_elevation_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_elevation_noise.fractal_octaves = 7
	_elevation_noise.fractal_lacunarity = 2.2
	_elevation_noise.fractal_gain = 0.48
	_elevation_noise.frequency = 0.0025

	# For island_hopping, lower the frequency so water dominates
	if _config.get("preset", "normal") == "island_hopping":
		_elevation_noise.frequency = 0.0018
		_elevation_noise.fractal_gain = 0.42

	# ── MOISTURE ──────────────────────────────────────────
	_moisture_noise = FastNoiseLite.new()
	_moisture_noise.seed = _seed_int + 10007
	_moisture_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	_moisture_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_moisture_noise.fractal_octaves = 4
	_moisture_noise.fractal_lacunarity = 2.0
	_moisture_noise.fractal_gain = 0.5
	_moisture_noise.frequency = 0.002

	# ── PLAINS ────────────────────────────────────────────
	_plains_noise = FastNoiseLite.new()
	_plains_noise.seed = _seed_int + 30019
	_plains_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	_plains_noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	_plains_noise.frequency = 0.008
	_plains_noise.fractal_type = FastNoiseLite.FRACTAL_NONE

	# ── SWAMP ─────────────────────────────────────────────
	_swamp_noise = FastNoiseLite.new()
	_swamp_noise.seed = _seed_int + 40023
	_swamp_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	_swamp_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_swamp_noise.fractal_octaves = 3
	_swamp_noise.frequency = 0.006

	# ── FOREST DENSITY ────────────────────────────────────
	_forest_noise = FastNoiseLite.new()
	_forest_noise.seed = _seed_int + 45031
	_forest_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	_forest_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_forest_noise.fractal_octaves = 4
	_forest_noise.fractal_gain = 0.5
	_forest_noise.frequency = 0.004

	# Scatter noise for individual tree placement
	_tree_scatter_noise = FastNoiseLite.new()
	_tree_scatter_noise.seed = _seed_int + 46037
	_tree_scatter_noise.noise_type = FastNoiseLite.TYPE_VALUE
	_tree_scatter_noise.frequency = 0.5

	# ── RESOURCE NOISES ───────────────────────────────────
	var offsets := {
		ResourceType.IRON_ORE:      50000,
		ResourceType.COPPER_ORE:    60007,
		ResourceType.COAL:          70003,
		ResourceType.SILVER_ORE:    80011,
		ResourceType.GOLD_ORE:      90017,
		ResourceType.OIL:           100009,
		ResourceType.STONE_DEPOSIT: 110013,
		ResourceType.THORIUM:       120019,
		ResourceType.URANIUM:       130027,
	}
	var spacing_factor: float = _config.get("resource_spacing", 100) / 100.0
	var base_freq: float = 0.025 / maxf(spacing_factor, 0.25)

	for res_type in offsets:
		var noise := FastNoiseLite.new()
		noise.seed = _seed_int + offsets[res_type]
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		noise.frequency = base_freq
		noise.fractal_type = FastNoiseLite.FRACTAL_NONE
		_resource_noises[res_type] = noise

# ─────────────────────────────────────────────
# CHUNK GENERATION
# ─────────────────────────────────────────────

func generate_chunk(chunk_x: int, chunk_y: int) -> Dictionary:
	assert(_initialized, "WorldGenerator.initialize() must be called first!")

	var tile_data := PackedByteArray()
	var resource_data := PackedByteArray()
	var resource_amounts := PackedInt32Array()
	var resource_depths := PackedByteArray()
	var resource_densities := PackedByteArray()
	var tile_variants := PackedByteArray()

	tile_data.resize(CHUNK_SIZE * CHUNK_SIZE)
	resource_data.resize(CHUNK_SIZE * CHUNK_SIZE)
	resource_amounts.resize(CHUNK_SIZE * CHUNK_SIZE)
	resource_amounts.fill(0)
	resource_depths.resize(CHUNK_SIZE * CHUNK_SIZE)
	resource_depths.fill(1)
	resource_densities.resize(CHUNK_SIZE * CHUNK_SIZE)
	resource_densities.fill(0)
	tile_variants.resize(CHUNK_SIZE * CHUNK_SIZE)

	# Pass 1: raw biome assignment from noise
	for local_y in range(CHUNK_SIZE):
		for local_x in range(CHUNK_SIZE):
			var world_x: int = chunk_x * CHUNK_SIZE + local_x
			var world_y: int = chunk_y * CHUNK_SIZE + local_y
			var idx: int = local_y * CHUNK_SIZE + local_x

			var dist_sq: int = world_x * world_x + world_y * world_y
			var is_start := dist_sq < (STARTING_CLEAR_RADIUS * STARTING_CLEAR_RADIUS)

			var biome: int
			if is_start:
				biome = _make_start_tile(world_x, world_y)
			else:
				biome = _sample_raw_biome(world_x, world_y)

			tile_data[idx] = biome
			# Deterministic variant based on world position
			tile_variants[idx] = (_seed_int * 31 + world_x * 7919 + world_y * 104729) & 3

	# Pass 2: adjacency refinement (shoreline, beach, swamp)
	_refine_adjacency(chunk_x, chunk_y, tile_data)

	# Pass 3: resources
	for local_y in range(CHUNK_SIZE):
		for local_x in range(CHUNK_SIZE):
			var world_x: int = chunk_x * CHUNK_SIZE + local_x
			var world_y: int = chunk_y * CHUNK_SIZE + local_y
			var idx: int = local_y * CHUNK_SIZE + local_x
			var biome: int = tile_data[idx]

			var dist_sq: int = world_x * world_x + world_y * world_y
			var is_start := dist_sq < (STARTING_CLEAR_RADIUS * STARTING_CLEAR_RADIUS)

			var res_type := _sample_resource(world_x, world_y, biome, is_start)
			resource_data[idx] = res_type

			if res_type != ResourceType.NONE:
				resource_amounts[idx] = _sample_resource_amount(world_x, world_y, res_type)
				resource_densities[idx] = get_resource_density(world_x, world_y, res_type)

				if res_type == ResourceType.GOLD_ORE:
					resource_depths[idx] = 2
				elif res_type == ResourceType.URANIUM:
					resource_depths[idx] = 3

	# Pass 4: tree generation
	var trees := _generate_trees(chunk_x, chunk_y, tile_data, resource_data)

	return {
		"chunk_x": chunk_x,
		"chunk_y": chunk_y,
		"tile_data": tile_data,
		"resource_data": resource_data,
		"resource_amounts": resource_amounts,
		"resource_depths": resource_depths,
		"resource_densities": resource_densities,
		"tile_variants": tile_variants,
		"tree_data": trees,
	}

# ─────────────────────────────────────────────
# BIOME SAMPLING
# ─────────────────────────────────────────────

func _sample_raw_biome(wx: int, wy: int) -> int:
	var elev: float = (_elevation_noise.get_noise_2d(wx, wy) + 1.0) * 0.5
	var moist_raw: float = (_moisture_noise.get_noise_2d(wx, wy) + 1.0) * 0.5

	# Apply moisture bias from config (0-80 slider)
	var bias: float = (_config.get("moisture", 50) - 40.0) / 100.0
	var moist: float = clampf(moist_raw + bias * 0.3, 0.0, 1.0)

	# Island hopping: raise the water threshold
	var preset: String = _config.get("preset", "normal")
	var deep_thresh := E_DEEP_WATER
	var shallow_thresh := E_SHALLOW_WATER
	var land_thresh := E_LAND
	if preset == "island_hopping":
		deep_thresh = 0.38
		shallow_thresh = 0.47
		land_thresh = 0.50

	# Water
	if elev < deep_thresh:
		return BiomeType.DEEP_WATER
	if elev < shallow_thresh:
		return BiomeType.SHALLOW_WATER

	# Transition zone — will become shoreline/beach in refinement pass
	if elev < land_thresh:
		if moist < M_DESERT:
			return BiomeType.SAND
		return BiomeType.DIRT

	# Plains overlay — cellular noise creates distinct "plains lakes"
	var plains_raw: float = (_plains_noise.get_noise_2d(wx, wy) + 1.0) * 0.5
	var plains_inv: float = 1.0 - plains_raw
	if plains_inv > P_CENTER:
		return BiomeType.LUSH_PLAINS
	if plains_inv > P_MID:
		return BiomeType.VERDANT_PLAINS
	if plains_inv > P_EDGE:
		return BiomeType.BARREN_PLAINS

	# Land biomes by moisture
	if moist < M_DESERT:
		return BiomeType.DESERT
	if moist < M_DRY:
		if moist_raw < 0.35:
			return BiomeType.SAND
		return BiomeType.DIRT
	if moist < M_WET:
		return BiomeType.GRASS

	# High moisture — candidate for swamp (validated in refinement pass)
	var swamp_val: float = (_swamp_noise.get_noise_2d(wx, wy) + 1.0) * 0.5
	if swamp_val > 0.55:
		return BiomeType.SWAMP

	return BiomeType.GRASS

func _make_start_tile(wx: int, wy: int) -> int:
	var dist_sq: int = wx * wx + wy * wy
	if dist_sq < 4:
		return BiomeType.GRASS
	var raw := _sample_raw_biome(wx, wy)
	if raw == BiomeType.DEEP_WATER or raw == BiomeType.SHALLOW_WATER:
		return BiomeType.GRASS
	if raw == BiomeType.SWAMP:
		return BiomeType.GRASS
	return raw

# ─────────────────────────────────────────────
# ADJACENCY REFINEMENT (shoreline, beach, swamp)
# ─────────────────────────────────────────────

func _refine_adjacency(chunk_x: int, chunk_y: int, tile_data: PackedByteArray) -> void:
	# We need a border of tiles around the chunk for adjacency checks.
	# Sample a padded grid: (CHUNK_SIZE + 2*PAD) ^ 2
	var pad := SHORE_MAX_WIDTH
	var padded := pad * 2 + CHUNK_SIZE
	var padded_data := PackedByteArray()
	padded_data.resize(padded * padded)

	for py in range(padded):
		for px in range(padded):
			var wx: int = chunk_x * CHUNK_SIZE + (px - pad)
			var wy: int = chunk_y * CHUNK_SIZE + (py - pad)
			var pidx := py * padded + px
			# For interior tiles, reuse already-computed data
			var lx := px - pad
			var ly := py - pad
			if lx >= 0 and lx < CHUNK_SIZE and ly >= 0 and ly < CHUNK_SIZE:
				padded_data[pidx] = tile_data[ly * CHUNK_SIZE + lx]
			else:
				var dist_sq: int = wx * wx + wy * wy
				if dist_sq < (STARTING_CLEAR_RADIUS * STARTING_CLEAR_RADIUS):
					padded_data[pidx] = _make_start_tile(wx, wy)
				else:
					padded_data[pidx] = _sample_raw_biome(wx, wy)

	# Apply shoreline, beach, and swamp rules to interior tiles only
	for local_y in range(CHUNK_SIZE):
		for local_x in range(CHUNK_SIZE):
			var idx := local_y * CHUNK_SIZE + local_x
			var biome: int = tile_data[idx]

			# Only refine land tiles that are near water
			if _is_water(biome):
				continue

			var px := local_x + pad
			var py := local_y + pad

			# Check water proximity for shoreline / beach
			var water_dist := _min_water_distance(padded_data, padded, px, py, pad)

			if water_dist >= 0 and water_dist <= SHORE_MAX_WIDTH:
				# Near water — check if large water body for beach
				var has_large_water := _has_large_water_nearby(padded_data, padded, px, py, pad + 2)
				if has_large_water and biome != BiomeType.SWAMP:
					tile_data[idx] = BiomeType.BEACH
				else:
					tile_data[idx] = BiomeType.SHORELINE
				continue

			# Swamp adjacency: only valid near shoreline that borders shallow water
			if biome == BiomeType.SWAMP:
				var near_shallow_shore := _near_shallow_water_shore(padded_data, padded, px, py, 4)
				if not near_shallow_shore:
					tile_data[idx] = BiomeType.GRASS

func _is_water(biome: int) -> bool:
	return biome == BiomeType.DEEP_WATER or biome == BiomeType.SHALLOW_WATER

func _min_water_distance(data: PackedByteArray, stride: int, cx: int, cy: int, radius: int) -> int:
	var min_dist := 999
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var nx := cx + dx
			var ny := cy + dy
			if nx < 0 or ny < 0 or nx >= stride or ny >= stride:
				continue
			if _is_water(data[ny * stride + nx]):
				var d: int = absi(dx) + absi(dy)
				if d < min_dist:
					min_dist = d
	return min_dist if min_dist < 999 else -1

func _has_large_water_nearby(data: PackedByteArray, stride: int, cx: int, cy: int, radius: int) -> bool:
	var water_count := 0
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var nx := cx + dx
			var ny := cy + dy
			if nx < 0 or ny < 0 or nx >= stride or ny >= stride:
				continue
			if _is_water(data[ny * stride + nx]):
				water_count += 1
				if water_count >= BEACH_MIN_WATER_TILES:
					return true
	return false

func _near_shallow_water_shore(data: PackedByteArray, stride: int, cx: int, cy: int, radius: int) -> bool:
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var nx := cx + dx
			var ny := cy + dy
			if nx < 0 or ny < 0 or nx >= stride or ny >= stride:
				continue
			if data[ny * stride + nx] == BiomeType.SHALLOW_WATER:
				return true
	return false

# ─────────────────────────────────────────────
# RESOURCE GENERATION (stub — full impl in Phase 3)
# ─────────────────────────────────────────────

## Resource density thresholds: higher = rarer
const THRESH_IRON     := 0.78
const THRESH_COPPER   := 0.82
const THRESH_COAL     := 0.80
const THRESH_STONE    := 0.76
const THRESH_SILVER   := 0.88
const THRESH_GOLD     := 0.93
const THRESH_OIL      := 0.90
const THRESH_THORIUM  := 0.91
const THRESH_URANIUM  := 0.96

## Guaranteed starting resource patches near spawn
const GUARANTEED_PATCHES: Array = [
	[30,   8,  6, 1],   # Iron — east
	[-24, 14,  6, 3],   # Coal — west
	[ 10, 30,  6, 2],   # Copper — south
	[-10,-25,  5, 9],   # Stone — north
]

func _sample_resource(wx: int, wy: int, biome: int, is_start: bool) -> int:
	if is_start:
		return ResourceType.NONE
	if _is_water(biome) or biome == BiomeType.SHORELINE or biome == BiomeType.BEACH:
		return ResourceType.NONE

	var guaranteed := _check_guaranteed_patch(wx, wy)
	if guaranteed != ResourceType.NONE:
		return guaranteed

	var preset: String = _config.get("preset", "normal")
	if preset == "chaos":
		return _sample_chaos_resource(wx, wy)

	var dist: float = sqrt(float(wx * wx + wy * wy))

	# Uranium: minimum 1000 tiles from spawn, underground only
	if dist >= 1000.0 and _is_above_threshold(wx, wy, ResourceType.URANIUM, THRESH_URANIUM):
		return ResourceType.URANIUM

	# Oil: 2x2 patches, only on land that isn't swamp
	if biome != BiomeType.SWAMP and _is_oil_patch(wx, wy):
		return ResourceType.OIL

	# Thorium: rare
	if _is_above_threshold(wx, wy, ResourceType.THORIUM, THRESH_THORIUM):
		return ResourceType.THORIUM

	# Gold: underground only, very rare
	if _is_above_threshold(wx, wy, ResourceType.GOLD_ORE, THRESH_GOLD):
		return ResourceType.GOLD_ORE

	# Silver: rare
	if _is_above_threshold(wx, wy, ResourceType.SILVER_ORE, THRESH_SILVER):
		return ResourceType.SILVER_ORE

	# Common ores on walkable land
	if biome == BiomeType.DESERT or biome == BiomeType.SAND:
		if _is_above_threshold(wx, wy, ResourceType.STONE_DEPOSIT, THRESH_STONE):
			return ResourceType.STONE_DEPOSIT
		return ResourceType.NONE

	if _is_above_threshold(wx, wy, ResourceType.COAL, THRESH_COAL):
		return ResourceType.COAL
	if _is_above_threshold(wx, wy, ResourceType.COPPER_ORE, THRESH_COPPER):
		return ResourceType.COPPER_ORE
	if _is_above_threshold(wx, wy, ResourceType.IRON_ORE, THRESH_IRON):
		return ResourceType.IRON_ORE
	if _is_above_threshold(wx, wy, ResourceType.STONE_DEPOSIT, THRESH_STONE):
		return ResourceType.STONE_DEPOSIT

	return ResourceType.NONE

func _sample_chaos_resource(wx: int, wy: int) -> int:
	var hash_val := (_seed_int * 31 + wx * 7919 + wy * 104729) & 0x7FFFFFFF
	var types := [
		ResourceType.IRON_ORE, ResourceType.COPPER_ORE, ResourceType.COAL,
		ResourceType.STONE_DEPOSIT, ResourceType.SILVER_ORE, ResourceType.THORIUM,
	]
	var dist: float = sqrt(float(wx * wx + wy * wy))
	if dist >= 1000.0:
		types.append(ResourceType.URANIUM)
	if dist >= 200.0:
		types.append(ResourceType.GOLD_ORE)
	return types[hash_val % types.size()]

func _is_oil_patch(wx: int, wy: int) -> bool:
	# Align to 2x2 grid
	var gx: int = wx - (wx % 2) if wx >= 0 else wx - ((wx % 2 + 2) % 2)
	var gy: int = wy - (wy % 2) if wy >= 0 else wy - ((wy % 2 + 2) % 2)
	if not _resource_noises.has(ResourceType.OIL):
		return false
	return _is_above_threshold(gx, gy, ResourceType.OIL, THRESH_OIL)

func _check_guaranteed_patch(wx: int, wy: int) -> int:
	var spacing_scale: float = _config.get("resource_spacing", 100) / 100.0
	for patch in GUARANTEED_PATCHES:
		var px: int = int(patch[0] * spacing_scale)
		var py: int = int(patch[1] * spacing_scale)
		var r: int = patch[2]
		var dx: int = wx - px
		var dy: int = wy - py
		if dx * dx + dy * dy < r * r:
			return patch[3]
	return ResourceType.NONE

func _is_above_threshold(wx: int, wy: int, res_type: int, threshold: float) -> bool:
	if not _resource_noises.has(res_type):
		return false
	var noise: FastNoiseLite = _resource_noises[res_type]
	var raw: float = (noise.get_noise_2d(wx, wy) + 1.0) * 0.5
	return (1.0 - raw) > threshold

## Returns ore density level 1–4 (4 = center, most dense; 1 = outer edge).
## Based on how far the noise value exceeds the threshold.
func get_resource_density(wx: int, wy: int, res_type: int) -> int:
	if not _resource_noises.has(res_type):
		return 1
	var noise: FastNoiseLite = _resource_noises[res_type]
	var raw: float = (noise.get_noise_2d(wx, wy) + 1.0) * 0.5
	var strength: float = 1.0 - raw
	# Map strength from [threshold..1.0] to density [1..4]
	var thresh: float = 0.78
	match res_type:
		ResourceType.IRON_ORE:      thresh = THRESH_IRON
		ResourceType.COPPER_ORE:    thresh = THRESH_COPPER
		ResourceType.COAL:          thresh = THRESH_COAL
		ResourceType.SILVER_ORE:    thresh = THRESH_SILVER
		ResourceType.GOLD_ORE:      thresh = THRESH_GOLD
		ResourceType.OIL:           thresh = THRESH_OIL
		ResourceType.STONE_DEPOSIT: thresh = THRESH_STONE
		ResourceType.THORIUM:       thresh = THRESH_THORIUM
		ResourceType.URANIUM:       thresh = THRESH_URANIUM
	if strength <= thresh:
		return 1
	var range_above: float = 1.0 - thresh
	var frac: float = (strength - thresh) / maxf(range_above, 0.01)
	return clampi(int(frac * 4.0) + 1, 1, 4)

func _sample_resource_amount(wx: int, wy: int, resource_type: int) -> int:
	var base_amounts: Dictionary = {
		ResourceType.IRON_ORE:      60,
		ResourceType.COPPER_ORE:    45,
		ResourceType.COAL:          55,
		ResourceType.STONE_DEPOSIT: 150,
		ResourceType.SAND_DEPOSIT:  200,
		ResourceType.SILVER_ORE:    25,
		ResourceType.GOLD_ORE:      12,
		ResourceType.OIL:           0,
		ResourceType.THORIUM:       20,
		ResourceType.URANIUM:       8,
	}

	var base: int = base_amounts.get(resource_type, 30)
	var richness_scale: float = _config.get("richness", 100) / 100.0

	var dist: float = sqrt(float(wx * wx + wy * wy))
	var dist_scale: float = 1.0 + dist * 0.002

	var variation_noise: FastNoiseLite = _resource_noises.get(resource_type)
	var variety := 1.0
	if variation_noise:
		var v: float = (variation_noise.get_noise_2d(wx + 1000.0, wy + 1000.0) + 1.0) * 0.5
		variety = 0.5 + v

	return int(base * dist_scale * variety * richness_scale)

# ─────────────────────────────────────────────
# TREE GENERATION
# ─────────────────────────────────────────────

func _generate_trees(chunk_x: int, chunk_y: int,
		tile_data: PackedByteArray, resource_data: PackedByteArray) -> Array:
	var trees: Array = []

	for local_y in range(CHUNK_SIZE):
		for local_x in range(CHUNK_SIZE):
			var idx := local_y * CHUNK_SIZE + local_x
			var biome: int = tile_data[idx]

			if not TREE_BIOMES.has(biome):
				continue
			if resource_data[idx] != ResourceType.NONE:
				continue

			var wx: int = chunk_x * CHUNK_SIZE + local_x
			var wy: int = chunk_y * CHUNK_SIZE + local_y

			var dist_sq: int = wx * wx + wy * wy
			if dist_sq < (STARTING_CLEAR_RADIUS * STARTING_CLEAR_RADIUS):
				continue

			var forest_val: float = (_forest_noise.get_noise_2d(wx, wy) + 1.0) * 0.5
			if forest_val < FOREST_DENSITY_THRESHOLD:
				continue

			var scatter: float = (_tree_scatter_noise.get_noise_2d(wx, wy) + 1.0) * 0.5
			if scatter < TREE_SCATTER_THRESHOLD:
				continue

			var tree_type: int = TREE_BIOMES[biome]
			trees.append({
				"lx": local_x,
				"ly": local_y,
				"type": tree_type,
				"health": 100,
				"growth": 3,
			})

	return trees

# ─────────────────────────────────────────────
# PREVIEW
# ─────────────────────────────────────────────

func generate_preview_image(preview_chunks: int) -> Image:
	assert(_initialized, "WorldGenerator must be initialized first!")

	var world_tiles := preview_chunks * CHUNK_SIZE
	var img_size := world_tiles / PREVIEW_SAMPLE_STEP
	var img := Image.create(img_size, img_size, false, Image.FORMAT_RGB8)
	var tile_offset := -(world_tiles / 2)

	for py in range(img_size):
		for px in range(img_size):
			var wx := tile_offset + px * PREVIEW_SAMPLE_STEP
			var wy := tile_offset + py * PREVIEW_SAMPLE_STEP

			var biome := _sample_raw_biome(wx, wy)
			var color: Color = PREVIEW_COLORS.get(biome, Color.MAGENTA)

			img.set_pixel(px, py, color)

	var center := img_size / 2
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			if abs(dx) + abs(dy) <= 2:
				var mx := clampi(center + dx, 0, img_size - 1)
				var my := clampi(center + dy, 0, img_size - 1)
				img.set_pixel(mx, my, Color.WHITE)

	return img
