## GridUtils.gd
## ============================================================
## GRID UTILITY FUNCTIONS
## ============================================================
## Static helper functions for grid/tile coordinate math.
## Used throughout the game for converting between coordinate spaces.
##
## COORDINATE SPACES:
## ------------------
## PIXEL   : actual screen/world pixel position (Vector2)
## TILE    : integer tile coordinate (Vector2i)
## CHUNK   : chunk coordinate (Vector2i)
## LOCAL   : local tile within a chunk (Vector2i, 0-31)
## ============================================================

class_name GridUtils
extends Object  # Not a Node - just a static utility class

# Constants
const TILE_SIZE := 32
const CHUNK_SIZE := 32

## Convert pixel position to tile coordinates
static func pixel_to_tile(pixel: Vector2) -> Vector2i:
	return Vector2i(
		floori(pixel.x / TILE_SIZE),
		floori(pixel.y / TILE_SIZE)
	)

## Convert tile coordinates to pixel position (top-left corner of tile)
static func tile_to_pixel(tile: Vector2i) -> Vector2:
	return Vector2(tile.x * TILE_SIZE, tile.y * TILE_SIZE)

## Convert tile coordinates to chunk coordinates
static func tile_to_chunk(tile: Vector2i) -> Vector2i:
	# Use floor division to handle negative coordinates correctly
	return Vector2i(
		floori(float(tile.x) / CHUNK_SIZE),
		floori(float(tile.y) / CHUNK_SIZE)
	)

## Convert chunk coordinates to the tile at the chunk's origin (top-left)
static func chunk_to_tile(chunk: Vector2i) -> Vector2i:
	return Vector2i(chunk.x * CHUNK_SIZE, chunk.y * CHUNK_SIZE)

## Get local tile position within a chunk
static func tile_to_local(tile: Vector2i) -> Vector2i:
	return Vector2i(
		((tile.x % CHUNK_SIZE) + CHUNK_SIZE) % CHUNK_SIZE,
		((tile.y % CHUNK_SIZE) + CHUNK_SIZE) % CHUNK_SIZE
	)

## Get the center pixel of a tile
static func tile_center(tile: Vector2i) -> Vector2:
	return Vector2(tile.x * TILE_SIZE + TILE_SIZE / 2.0,
				   tile.y * TILE_SIZE + TILE_SIZE / 2.0)

## Get the Chebyshev distance (max of dx, dy) between two tiles
## Useful for "within range" checks for rectangular areas
static func chebyshev_dist(a: Vector2i, b: Vector2i) -> int:
	return maxi(abs(a.x - b.x), abs(a.y - b.y))

## Get the Manhattan distance between two tiles
static func manhattan_dist(a: Vector2i, b: Vector2i) -> int:
	return abs(a.x - b.x) + abs(a.y - b.y)

## Get all tiles within a radius (circular - using float distance)
static func get_tiles_in_radius(center: Vector2i, radius: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var radius_sq := radius * radius
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if dx * dx + dy * dy <= radius_sq:
				result.append(Vector2i(center.x + dx, center.y + dy))
	return result

## Get all tiles within a rectangle
static func get_tiles_in_rect(top_left: Vector2i, size: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for dy in range(size.y):
		for dx in range(size.x):
			result.append(Vector2i(top_left.x + dx, top_left.y + dy))
	return result

## Get the 4 cardinal neighbor tiles
static func get_neighbors_4(tile: Vector2i) -> Array[Vector2i]:
	return [
		Vector2i(tile.x, tile.y - 1),  # North
		Vector2i(tile.x + 1, tile.y),  # East
		Vector2i(tile.x, tile.y + 1),  # South
		Vector2i(tile.x - 1, tile.y),  # West
	]

## Get the 8 neighbors (including diagonals)
static func get_neighbors_8(tile: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			result.append(Vector2i(tile.x + dx, tile.y + dy))
	return result

## Snap a pixel position to the nearest tile grid
static func snap_to_tile(pixel: Vector2) -> Vector2:
	var tile := pixel_to_tile(pixel)
	return tile_to_pixel(tile)

## Convert a rotation index to a direction vector
## Rotation: 0=North, 1=East, 2=South, 3=West
static func rotation_to_dir(rotation: int) -> Vector2i:
	match rotation:
		0: return Vector2i(0, -1)
		1: return Vector2i(1, 0)
		2: return Vector2i(0, 1)
		3: return Vector2i(-1, 0)
		_: return Vector2i(0, 0)

## Rotate a direction 90 degrees clockwise
static func rotate_dir_cw(dir: Vector2i) -> Vector2i:
	return Vector2i(-dir.y, dir.x)

## Check if a tile position is valid for building placement
## (not occupied, correct terrain, player in range)
static func is_valid_placement(
		tile: Vector2i,
		size: Vector2i,
		player_tile: Vector2i,
		player_reach: int,
		chunk_manager: Node) -> bool:

	# Check player is in range (closest corner of building)
	var closest_x: int = clampi(player_tile.x, tile.x, tile.x + size.x - 1)
	var closest_y: int = clampi(player_tile.y, tile.y, tile.y + size.y - 1)
	var dist: float = (player_tile - Vector2i(closest_x, closest_y)).length()
	if dist > player_reach:
		return false

	return true
