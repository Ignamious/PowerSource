## WorldGenerator.gd
## ============================================================
## PROCEDURAL WORLD GENERATOR
## ============================================================
## Generates the game world from a seed string using layered
## noise (Perlin/Simplex/Cellular) for terrain and resources.
##
## COORDINATE SYSTEMS:
## -------------------
## World coordinates (tiles):  individual tile position, e.g. (512, 33)
## Chunk coordinates:          chunk_x = tile_x / CHUNK_SIZE
## Each chunk = 32 x 32 tiles
##
## NOISE LAYERS:
## -------------
##  height_noise   -> terrain elevation (determines tile type)
##  humidity_noise -> moisture (affects forests, swamps)
##  temp_noise     -> temperature (affects biomes - future use)
##  resource_noise[type] -> ore/resource deposit placement
##
## THREAD SAFETY:
## --------------
## This class is a RefCounted (not a Node), so it can be safely
## instantiated and used from worker threads.
## ============================================================

class_name WorldGenerator
extends RefCounted

# ─────────────────────────────────────────────
# CONSTANTS
# ─────────────────────────────────────────────

## Tiles per chunk (one side)
const CHUNK_SIZE := 32

## Preview resolution: sample every N tiles for the mini-map
const PREVIEW_SAMPLE_STEP := 2

## Tile height thresholds (noise value 0.0 to 1.0)
const H_DEEP_WATER    := 0.22
const H_SHALLOW_WATER := 0.32
const H_SAND          := 0.38
const H_DIRT          := 0.43
const H_GRASS         := 0.66
const H_STONE         := 0.78
# Above H_STONE = MOUNTAIN

## Resource density thresholds — used with INVERTED cellular noise.
## FastNoiseLite RETURN_DISTANCE gives 0 at voronoi cell centres and increases
## toward cell boundaries.  _is_above_threshold inverts it (1 – raw) so that
## cell centres = 1.0 and boundaries ≈ 0.0, producing filled blob patches.
## Semantics: HIGHER threshold → SMALLER blob → RARER resource.
## At frequency 0.025 (≈40-tile cells), approximate surface coverage per type:
##   0.78 → ~8%,  0.82 → ~5%,  0.86 → ~3%,  0.90 → ~1.5%,  0.95 → ~0.5%
const THRESH_IRON     := 0.78   # Most common surface ore  (~8% of land)
const THRESH_COPPER   := 0.82   # Common                   (~5%)
const THRESH_COAL     := 0.80   # Fairly common            (~6%)
const THRESH_STONE    := 0.62   # (unused – stone deposit is the fallback)
const THRESH_SAND_DEP := 0.55   # (unused – sand deposit is unconditional)
const THRESH_SILVER   := 0.88   # Rare, underground only   (~2%)
const THRESH_GOLD     := 0.93   # Very rare, mountains only (~0.5%)
const THRESH_OIL      := 0.85   # Fairly rare on sand      (~3%)

## Starting area radius in tiles - cleared of obstacles for new players
const STARTING_CLEAR_RADIUS := 8

# ─────────────────────────────────────────────
# TILE TYPE ENUM  (mirrors GameData.TileType)
# ─────────────────────────────────────────────
## We redefine here so WorldGenerator doesn't depend on GameData
## (allows it to run in worker threads safely)
enum TileType {
	DEEP_WATER    = 0,
	SHALLOW_WATER = 1,
	SAND          = 2,
	GRASS         = 3,
	FOREST        = 4,
	DIRT          = 5,
	STONE         = 6,
	MOUNTAIN      = 7,
}

enum ResourceType {
	NONE         = 0,
	IRON_ORE     = 1,
	COPPER_ORE   = 2,
	COAL         = 3,
	SILVER_ORE   = 4,
	GOLD_ORE     = 5,
	OIL          = 6,
	TREES        = 7,
	WATER_SOURCE = 8,
	STONE_DEPOSIT = 9,
	SAND_DEPOSIT  = 10,
}

# ─────────────────────────────────────────────
# NOISE GENERATORS
# ─────────────────────────────────────────────

## Primary terrain height noise
var _height_noise: FastNoiseLite

## Humidity noise (affects forest density)
var _humidity_noise: FastNoiseLite

## Temperature noise (affects biome variety)
var _temp_noise: FastNoiseLite

## Per-resource deposit noise layers
## Key: ResourceType int  ->  Value: FastNoiseLite
var _resource_noises: Dictionary = {}

## Parsed integer seed
var _seed_int: int

## Has initialize() been called?
var _initialized: bool = false

# ─────────────────────────────────────────────
# INITIALIZATION
# ─────────────────────────────────────────────

## Call this before generating any chunks.
## seed_string: alpha-numeric string up to 32 characters.
func initialize(seed_string: String) -> void:
	_seed_int = _hash_seed(seed_string)
	_setup_noise_layers()
	_initialized = true
	print("WorldGenerator: Initialized with seed '%s' (hash: %d)" % [seed_string, _seed_int])

## Convert an alpha-numeric seed string to an integer.
## Uses a polynomial rolling hash for good distribution.
func _hash_seed(seed_string: String) -> int:
	# Normalize: uppercase for consistency
	var s := seed_string.to_upper()
	var hash_val: int = 2166136261  # FNV-1a 32-bit offset basis

	for i in range(s.length()):
		# FNV-1a hash: XOR then multiply by prime
		hash_val ^= s.unicode_at(i)
		hash_val = (hash_val * 16777619) & 0x7FFFFFFF  # Keep positive 32-bit

	return hash_val

## Set up all noise generators with appropriate parameters.
func _setup_noise_layers() -> void:
	# ── HEIGHT NOISE ─────────────────────────────────────────
	# Fractal Perlin noise with multiple octaves creates realistic
	# terrain with both large continents and small local variation.
	_height_noise = FastNoiseLite.new()
	_height_noise.seed = _seed_int
	_height_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	_height_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_height_noise.fractal_octaves = 7       # More octaves = more detail
	_height_noise.fractal_lacunarity = 2.2  # How much each octave multiplies frequency
	_height_noise.fractal_gain = 0.48       # How much each octave adds amplitude
	_height_noise.frequency = 0.0025        # Low frequency = large features

	# ── HUMIDITY NOISE ────────────────────────────────────────
	# Different seed and lower frequency makes humidity vary
	# independently of height, creating varied biomes.
	_humidity_noise = FastNoiseLite.new()
	_humidity_noise.seed = _seed_int + 10007
	_humidity_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	_humidity_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_humidity_noise.fractal_octaves = 4
	_humidity_noise.fractal_lacunarity = 2.0
	_humidity_noise.fractal_gain = 0.5
	_humidity_noise.frequency = 0.002

	# ── TEMPERATURE NOISE ─────────────────────────────────────
	_temp_noise = FastNoiseLite.new()
	_temp_noise.seed = _seed_int + 20013
	_temp_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	_temp_noise.frequency = 0.0015

	# ── RESOURCE DEPOSIT NOISES ───────────────────────────────
	# Cellular noise creates blobs/clusters which look like
	# natural ore deposits. Each resource has a different seed
	# so they don't overlap predictably.
	var resource_seed_offsets: Dictionary = {
		ResourceType.IRON_ORE:    30000,
		ResourceType.COPPER_ORE:  40007,
		ResourceType.COAL:        50003,
		ResourceType.SILVER_ORE:  60011,
		ResourceType.GOLD_ORE:    70017,
		ResourceType.OIL:         80009,
	}

	for res_type in resource_seed_offsets:
		var noise := FastNoiseLite.new()
		noise.seed = _seed_int + resource_seed_offsets[res_type]
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		# RETURN_DISTANCE: value = 0 at voronoi seed (cell centre),
		# increases toward cell boundaries.  _is_above_threshold inverts it
		# so that "above threshold" means "close to cell centre" = blob patch.
		noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		noise.frequency = 0.025     # ~40-tile cells → ~10-tile radius blobs
		noise.fractal_type = FastNoiseLite.FRACTAL_NONE  # Clean single-scale cells
		_resource_noises[res_type] = noise

# ─────────────────────────────────────────────
# CHUNK GENERATION
# ─────────────────────────────────────────────

## Generate all tile data for a single chunk.
## Returns a Dictionary with tile_data, resource_data, resource_amounts.
##
## This is designed to be called from worker threads.
## All input/output is value types (no Node references).
func generate_chunk(chunk_x: int, chunk_y: int) -> Dictionary:
	assert(_initialized, "WorldGenerator.initialize() must be called before generating chunks!")

	# Pre-allocate data arrays
	# tile_data[i] = TileType enum value (byte)
	# resource_data[i] = ResourceType enum value (byte)
	# resource_amounts[i] = how much resource is in this tile (int32)
	# resource_depths[i] = depth level (1 = surface, 2+ = underground)
	var tile_data := PackedByteArray()
	var resource_data := PackedByteArray()
	var resource_amounts := PackedInt32Array()
	var resource_depths := PackedByteArray()

	tile_data.resize(CHUNK_SIZE * CHUNK_SIZE)
	resource_data.resize(CHUNK_SIZE * CHUNK_SIZE)
	resource_amounts.resize(CHUNK_SIZE * CHUNK_SIZE)
	resource_amounts.fill(0)
	resource_depths.resize(CHUNK_SIZE * CHUNK_SIZE)
	resource_depths.fill(1)  ## All current deposits are surface level (depth 1)

	for local_y in range(CHUNK_SIZE):
		for local_x in range(CHUNK_SIZE):
			# Convert local chunk coords to absolute world tile coords
			var world_x: int = chunk_x * CHUNK_SIZE + local_x
			var world_y: int = chunk_y * CHUNK_SIZE + local_y

			var idx: int = local_y * CHUNK_SIZE + local_x

			# Determine terrain tile type
			var tile_type := _sample_tile_type(world_x, world_y)

			# Apply starting area clearing (smooth start for new players)
			var is_start_area := (world_x * world_x + world_y * world_y) < (STARTING_CLEAR_RADIUS * STARTING_CLEAR_RADIUS)
			if is_start_area:
				# Clear the starting area to grass with no obstacles
				tile_type = _make_start_tile(world_x, world_y)

			tile_data[idx] = tile_type

			# Determine what resource (if any) is on this tile
			var resource_type := _sample_resource_type(world_x, world_y, tile_type, is_start_area)
			resource_data[idx] = resource_type

			# If there's a resource, calculate how much is there
			if resource_type != ResourceType.NONE:
				resource_amounts[idx] = _sample_resource_amount(world_x, world_y, resource_type)

	return {
		"chunk_x": chunk_x,
		"chunk_y": chunk_y,
		"tile_data": tile_data,
		"resource_data": resource_data,
		"resource_amounts": resource_amounts,
		"resource_depths": resource_depths,
	}

# ─────────────────────────────────────────────
# PREVIEW GENERATION
# ─────────────────────────────────────────────

## Generate a color image for the world preview map.
## preview_chunks: How many chunks wide/tall to sample (e.g. 16 for 16x16 chunks)
## Returns an Image that can be converted to a Texture.
##
## Each pixel in the image = PREVIEW_SAMPLE_STEP tiles of world space.
## For 16 chunks (512 tiles) at step=2: output image = 256x256 pixels.
func generate_preview_image(preview_chunks: int) -> Image:
	assert(_initialized, "WorldGenerator must be initialized first!")

	# Calculate image dimensions
	var world_tiles := preview_chunks * CHUNK_SIZE
	# Divide by sample step to get image size
	var img_size := world_tiles / PREVIEW_SAMPLE_STEP

	# Create the image
	var img := Image.create(img_size, img_size, false, Image.FORMAT_RGB8)

	# Center the preview around the origin (starting area)
	# Offset so origin is at center of preview
	var tile_offset := -(world_tiles / 2)

	for py in range(img_size):
		for px in range(img_size):
			# Sample world position for this pixel
			var world_x := tile_offset + px * PREVIEW_SAMPLE_STEP
			var world_y := tile_offset + py * PREVIEW_SAMPLE_STEP

			# Get terrain and resource at this position
			var tile_type := _sample_tile_type(world_x, world_y)
			var resource_type := _sample_resource_type(world_x, world_y, tile_type, false)

			# Pick the color for this pixel
			var color := _get_tile_preview_color(tile_type, resource_type)

			img.set_pixel(px, py, color)

	# Mark the starting position (center of preview) with a bright marker
	var center := img_size / 2
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			if abs(dx) + abs(dy) <= 2:  # Diamond/cross shape
				var mx = clamp(center + dx, 0, img_size - 1)
				var my = clamp(center + dy, 0, img_size - 1)
				img.set_pixel(mx, my, Color.WHITE)

	return img

# ─────────────────────────────────────────────
# PRIVATE: SAMPLING FUNCTIONS
# ─────────────────────────────────────────────

## Sample the terrain tile type at a given world position.
func _sample_tile_type(world_x: int, world_y: int) -> int:
	# Get raw noise value in range [-1, 1], then remap to [0, 1]
	var height: float = (_height_noise.get_noise_2d(world_x, world_y) + 1.0) * 0.5
	var humidity: float = (_humidity_noise.get_noise_2d(world_x, world_y) + 1.0) * 0.5

	# Convert height value to tile type using thresholds
	if height < H_DEEP_WATER:
		return TileType.DEEP_WATER
	elif height < H_SHALLOW_WATER:
		return TileType.SHALLOW_WATER
	elif height < H_SAND:
		return TileType.SAND
	elif height < H_DIRT:
		return TileType.DIRT
	elif height < H_GRASS:
		# In the grassy zone, high humidity creates forests
		if humidity > 0.58:
			return TileType.FOREST
		return TileType.GRASS
	elif height < H_STONE:
		return TileType.STONE
	else:
		return TileType.MOUNTAIN

## Make the starting area safe and accessible for new players.
func _make_start_tile(world_x: int, world_y: int) -> int:
	# Very center is always clear grass
	var dist_sq := world_x * world_x + world_y * world_y
	if dist_sq < 4:  # 2-tile radius of pure grass
		return TileType.GRASS
	# Surrounding area: soft terrain (no water, mountains blocked)
	var t := _sample_tile_type(world_x, world_y)
	if t == TileType.DEEP_WATER or t == TileType.SHALLOW_WATER or t == TileType.MOUNTAIN:
		return TileType.GRASS
	return t

## Guaranteed starting resource patches — tile centres relative to world origin.
## These positions are chosen to be:
##   • Outside the STARTING_CLEAR_RADIUS (8 tiles)
##   • Within the 5×5 starting chunk reveal (≈ ±64 tiles)
##   • Spread in different directions so they're easy to find
const GUARANTEED_PATCHES: Array = [
	# [world_x, world_y, radius_tiles, ResourceType]
	[30,   8,  6, 1],  # Iron  — east-northeast
	[-24, 14,  6, 3],  # Coal  — west-northwest
	[ 10, 30,  6, 2],  # Copper — south-southeast
]

## Sample what resource (ore/oil) is present at a tile, based on terrain.
func _sample_resource_type(world_x: int, world_y: int, tile_type: int, is_start_area: bool) -> int:
	# No resources in the starting safe zone
	if is_start_area:
		return ResourceType.NONE

	# Water tiles never have ore
	if tile_type == TileType.DEEP_WATER or tile_type == TileType.SHALLOW_WATER:
		return ResourceType.NONE

	# Guaranteed starting patches override noise — ensures new players always
	# find iron, coal and copper within walking distance of spawn.
	var guaranteed := _check_guaranteed_patch(world_x, world_y)
	if guaranteed != ResourceType.NONE:
		return guaranteed

	match tile_type:
		TileType.STONE:
			return _sample_ore_deposit(world_x, world_y, false)
		TileType.MOUNTAIN:
			return _sample_ore_deposit(world_x, world_y, true)
		TileType.SAND:
			# Sand deposits on sandy terrain
			if _is_above_threshold(world_x, world_y, ResourceType.OIL, THRESH_OIL):
				return ResourceType.OIL
			return ResourceType.SAND_DEPOSIT
		TileType.GRASS, TileType.DIRT:
			# Surface ore patches (Factorio-style): iron, copper and coal can
			# appear on any land surface. Silver/gold/stone stay underground.
			return _sample_surface_ore(world_x, world_y)
		TileType.FOREST:
			return ResourceType.NONE
		_:
			return ResourceType.NONE

## Check whether (world_x, world_y) falls inside a guaranteed starting patch.
## Returns the ResourceType to place, or NONE if not inside any patch.
func _check_guaranteed_patch(world_x: int, world_y: int) -> int:
	for patch in GUARANTEED_PATCHES:
		var dx: int = world_x - patch[0]
		var dy: int = world_y - patch[1]
		var r: int  = patch[2]
		if dx * dx + dy * dy < r * r:
			return patch[3]  # ResourceType
	return ResourceType.NONE

## Sample surface ore deposits on grass/dirt tiles (iron, copper, coal only).
## Silver, gold and stone deposits stay underground (stone/mountain terrain).
func _sample_surface_ore(world_x: int, world_y: int) -> int:
	# Coal is checked first — it's slightly more common on the surface
	if _is_above_threshold(world_x, world_y, ResourceType.COAL, THRESH_COAL):
		return ResourceType.COAL
	if _is_above_threshold(world_x, world_y, ResourceType.COPPER_ORE, THRESH_COPPER):
		return ResourceType.COPPER_ORE
	if _is_above_threshold(world_x, world_y, ResourceType.IRON_ORE, THRESH_IRON):
		return ResourceType.IRON_ORE
	return ResourceType.NONE

## Sample ore deposits in stone/mountain areas.
func _sample_ore_deposit(world_x: int, world_y: int, in_mountain: bool) -> int:
	# Check from rarest to most common to give priority to rare ores.
	# Gold: very rare, only in mountains
	if in_mountain and _is_above_threshold(world_x, world_y, ResourceType.GOLD_ORE, THRESH_GOLD):
		return ResourceType.GOLD_ORE

	# Silver: rare, stone and mountain
	if _is_above_threshold(world_x, world_y, ResourceType.SILVER_ORE, THRESH_SILVER):
		return ResourceType.SILVER_ORE

	# Coal: moderately common
	if _is_above_threshold(world_x, world_y, ResourceType.COAL, THRESH_COAL):
		return ResourceType.COAL

	# Copper: common
	if _is_above_threshold(world_x, world_y, ResourceType.COPPER_ORE, THRESH_COPPER):
		return ResourceType.COPPER_ORE

	# Iron: most common ore
	if _is_above_threshold(world_x, world_y, ResourceType.IRON_ORE, THRESH_IRON):
		return ResourceType.IRON_ORE

	# Stone deposit (stone tiles with no ore still have stone)
	return ResourceType.STONE_DEPOSIT

## Check if a resource deposit is present at this tile.
##
## RETURN_DISTANCE cellular noise is inverted here so the blob logic is correct:
##   raw noise ≈ 0  at the voronoi cell centre  →  (1 – raw) ≈ 1.0  (always qualifies)
##   raw noise ≈ 1  at the cell boundary        →  (1 – raw) ≈ 0.0  (never qualifies)
## So (1 – raw) > threshold selects filled circular blobs around cell centres.
## Higher threshold = smaller blob = rarer resource.
func _is_above_threshold(world_x: int, world_y: int, resource_type: int, threshold: float) -> bool:
	if not _resource_noises.has(resource_type):
		return false
	var noise: FastNoiseLite = _resource_noises[resource_type]
	# Map raw [-1, 1] → [0, 1], then invert so centres score high
	var raw: float = (noise.get_noise_2d(world_x, world_y) + 1.0) * 0.5
	return (1.0 - raw) > threshold

## Calculate how much of a resource is in a tile.
## Base amounts are small so a patch totals a few thousand units.
## Deposits grow richer further from the origin, rewarding exploration.
func _sample_resource_amount(world_x: int, world_y: int, resource_type: int) -> int:
	# Per-tile base amounts — small so a ~50-tile patch yields ~1,000–4,000 units
	var base_amounts: Dictionary = {
		ResourceType.IRON_ORE:      60,
		ResourceType.COPPER_ORE:    45,
		ResourceType.COAL:          55,
		ResourceType.STONE_DEPOSIT: 150,
		ResourceType.SAND_DEPOSIT:  200,
		ResourceType.SILVER_ORE:    25,
		ResourceType.GOLD_ORE:      12,
		ResourceType.OIL:             0,   # Oil is pump-based (infinite)
	}

	var base: int = base_amounts.get(resource_type, 30)

	# Distance from world origin: deposits scale up the farther the player explores.
	# +0.2% per tile away; at 500 tiles out → 2× base; at 1,500 tiles → 4× base.
	var dist: float = sqrt(float(world_x * world_x + world_y * world_y))
	var dist_scale: float = 1.0 + dist * 0.002

	# Random variation ±50% using the resource's own noise (offset to avoid tile-type bias)
	var variation_noise: FastNoiseLite = _resource_noises.get(resource_type)
	var variety := 1.0
	if variation_noise:
		var v: float = (variation_noise.get_noise_2d(world_x + 1000.0, world_y + 1000.0) + 1.0) * 0.5
		variety = 0.5 + v  # 0.5 – 1.5

	return int(base * dist_scale * variety)

# ─────────────────────────────────────────────
# PRIVATE: COLOR MAPPING (for preview)
# ─────────────────────────────────────────────

## Color palette for the world preview map.
## These colors are chosen to be clear and readable.
const PREVIEW_COLORS: Dictionary = {
	# Terrain colors
	"DEEP_WATER":    Color(0.05, 0.15, 0.35),
	"SHALLOW_WATER": Color(0.15, 0.38, 0.65),
	"SAND":          Color(0.78, 0.72, 0.52),
	"DIRT":          Color(0.48, 0.35, 0.20),
	"GRASS":         Color(0.24, 0.48, 0.22),
	"FOREST":        Color(0.12, 0.32, 0.10),
	"STONE":         Color(0.48, 0.48, 0.46),
	"MOUNTAIN":      Color(0.72, 0.72, 0.70),
	# Resource highlight colors (brighter than terrain)
	"IRON":          Color(0.75, 0.40, 0.15),
	"COPPER":        Color(0.88, 0.55, 0.18),
	"COAL":          Color(0.08, 0.07, 0.06),
	"SILVER":        Color(0.80, 0.80, 0.88),
	"GOLD":          Color(0.98, 0.85, 0.05),
	"OIL":           Color(0.08, 0.05, 0.08),
	"STONE_DEP":     Color(0.60, 0.58, 0.55),
	"SAND_DEP":      Color(0.88, 0.82, 0.60),
}

## Get the preview map color for a tile, highlighting resources.
func _get_tile_preview_color(tile_type: int, resource_type: int) -> Color:
	# Resources take visual priority over terrain base color
	match resource_type:
		ResourceType.IRON_ORE:     return PREVIEW_COLORS["IRON"]
		ResourceType.COPPER_ORE:   return PREVIEW_COLORS["COPPER"]
		ResourceType.COAL:         return PREVIEW_COLORS["COAL"]
		ResourceType.SILVER_ORE:   return PREVIEW_COLORS["SILVER"]
		ResourceType.GOLD_ORE:     return PREVIEW_COLORS["GOLD"]
		ResourceType.OIL:          return PREVIEW_COLORS["OIL"]

	# Fall back to terrain color
	match tile_type:
		TileType.DEEP_WATER:    return PREVIEW_COLORS["DEEP_WATER"]
		TileType.SHALLOW_WATER: return PREVIEW_COLORS["SHALLOW_WATER"]
		TileType.SAND:          return PREVIEW_COLORS["SAND"]
		TileType.DIRT:          return PREVIEW_COLORS["DIRT"]
		TileType.GRASS:         return PREVIEW_COLORS["GRASS"]
		TileType.FOREST:        return PREVIEW_COLORS["FOREST"]
		TileType.STONE:         return PREVIEW_COLORS["STONE"]
		TileType.MOUNTAIN:      return PREVIEW_COLORS["MOUNTAIN"]
		_:
			return Color.MAGENTA  # Error color - should never appear
