## FogOfWar.gd
## ============================================================
## FOG OF WAR SYSTEM  (v2 — three visibility states)
## ============================================================
##
## STATES:
##   UNEXPLORED  — chunk never visited; rendered as near-opaque dark rect.
##   EXPLORED    — player was here before, then left; semi-transparent (25%)
##                 dark overlay so you can still see the stored terrain/buildings.
##   LIVE        — player or radar is currently covering this chunk; no overlay.
##
## TRANSITION RULES:
##   UNEXPLORED  → EXPLORED / LIVE  : first discovery (area_revealed signal)
##   EXPLORED    → LIVE             : player or radar moves into range (instant)
##   LIVE        → EXPLORED         : player/radar leaves, after FADE_DELAY secs
##
## RADAR INTEGRATION:
##   Game.gd emits EventBus.radar_coverage_updated(covered: Array[Vector2i])
##   each simulation tick.  Covered chunks are forced to LIVE state.
##
## SAVE/LOAD:
##   get_vis_state_data() / restore_vis_state_data() are called by SaveManager
##   via ChunkManager to persist explored state across sessions.
## ============================================================

class_name FogOfWar
extends CanvasLayer

# ─────────────────────────────────────────────
# ENUMS / CONSTANTS
# ─────────────────────────────────────────────

enum VisState { UNEXPLORED = 0, EXPLORED = 1, LIVE = 2 }

## Seconds a chunk stays LIVE after player/radar leaves before fading to EXPLORED
const FADE_DELAY    := 5.0

## Alpha of the semi-transparent overlay shown over EXPLORED chunks (0=clear, 1=opaque)
const EXPLORED_ALPHA := 0.25

## Tile radius around the player that is considered LIVE (matches HUD minimap TILE_RADIUS)
const LIVE_TILE_RADIUS := 20

## How many chunks beyond the player to draw fog (view buffer)
const DRAW_RADIUS   := 10

## Tile and chunk size (must match ChunkManager)
const TILE_SIZE     := 64
const CHUNK_SIZE    := 32

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## Visibility state per chunk.  Defaults to UNEXPLORED for absent entries.
var _chunk_vis: Dictionary = {}   # Vector2i → VisState

## Seconds elapsed since each chunk left LIVE range (fading to EXPLORED).
var _fade_timers: Dictionary = {} # Vector2i → float

## Chunks currently in player's live range (updated when player moves to new chunk)
var _live_player: Dictionary = {} # Vector2i → true

## Chunks currently covered by a radar (updated each tick from radar_coverage_updated)
var _live_radar: Dictionary = {}  # Vector2i → true

## Player's current chunk position
var _player_chunk: Vector2i = Vector2i.ZERO

## Player's current tile position (used for tile-based live radius)
var _player_tile: Vector2i = Vector2i.ZERO

## Custom drawing node
var _fog_node: Node2D = null

## Dirty flag — request a redraw next _process
var _dirty: bool = true

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func _ready() -> void:
	## Draw above world (layer 3) but below UI (UI is higher)
	layer = 3
	follow_viewport_enabled = true

func initialize(initial_tile_pos: Vector2i = Vector2i.ZERO) -> void:
	_chunk_vis.clear()
	_fade_timers.clear()
	_live_player.clear()
	_live_radar.clear()

	## Pre-populate live range so area_revealed fired during init marks LIVE not EXPLORED
	_player_tile = initial_tile_pos
	_player_chunk = Vector2i(
		floori(float(initial_tile_pos.x) / float(CHUNK_SIZE)),
		floori(float(initial_tile_pos.y) / float(CHUNK_SIZE))
	)
	_update_player_live_range()

	_fog_node = _FogRenderNode.new()
	(_fog_node as _FogRenderNode).fog_system = self
	add_child(_fog_node)

	EventBus.area_revealed.connect(_on_area_revealed)
	EventBus.player_moved.connect(_on_player_moved)
	EventBus.radar_coverage_updated.connect(_on_radar_coverage_updated)

	print("FogOfWar: Initialized (v2 — three-state system).")

func _process(delta: float) -> void:
	## Advance fade timers; transition LIVE → EXPLORED when timer expires
	var expired: Array = []
	for chunk_pos: Vector2i in _fade_timers:
		_fade_timers[chunk_pos] += delta
		if _fade_timers[chunk_pos] >= FADE_DELAY:
			_chunk_vis[chunk_pos] = VisState.EXPLORED
			expired.append(chunk_pos)
			_dirty = true
	for cp: Vector2i in expired:
		_fade_timers.erase(cp)

	if _dirty:
		_dirty = false
		if _fog_node:
			_fog_node.queue_redraw()

# ─────────────────────────────────────────────
# PUBLIC API
# ─────────────────────────────────────────────

## Check if a chunk has ever been explored (revealed).
## Used by ChunkManager-compatibility checks (replaces old is_chunk_revealed).
func is_chunk_revealed(chunk_pos: Vector2i) -> bool:
	return _chunk_vis.get(chunk_pos, VisState.UNEXPLORED) != VisState.UNEXPLORED

## Mark a chunk as discovered for the first time.
## Sets LIVE if player/radar is nearby, otherwise EXPLORED.
func reveal_chunk(chunk_pos: Vector2i) -> void:
	if _chunk_vis.get(chunk_pos, VisState.UNEXPLORED) != VisState.UNEXPLORED:
		return  ## Already known
	if _is_live_source(chunk_pos):
		_chunk_vis[chunk_pos] = VisState.LIVE
	else:
		_chunk_vis[chunk_pos] = VisState.EXPLORED
	_dirty = true

## Compatibility shim — kept so old code still compiles.
func set_camera(_cam: Camera2D) -> void:
	pass

## Serialise visibility state for saving.
func get_vis_state_data() -> Array:
	var result: Array = []
	for pos: Vector2i in _chunk_vis:
		result.append([pos.x, pos.y, _chunk_vis[pos] as int])
	return result

## Update player position after a save-load or teleport; re-applies live range.
func set_player_tile(tile_pos: Vector2i) -> void:
	_on_player_moved(tile_pos)

## Restore visibility state from a save.
func restore_vis_state_data(data: Array) -> void:
	_chunk_vis.clear()
	for entry in data:
		if (entry as Array).size() >= 3:
			var cp := Vector2i(entry[0] as int, entry[1] as int)
			var vis: int = entry[2] as int
			## Downgrade stale LIVE -> EXPLORED; live range is re-applied by set_player_tile
			if vis == VisState.LIVE:
				vis = VisState.EXPLORED
			_chunk_vis[cp] = vis
	_dirty = true

# ─────────────────────────────────────────────
# PRIVATE HELPERS
# ─────────────────────────────────────────────

## Returns true if chunk_pos should be LIVE right now (player or radar nearby)
func _is_live_source(chunk_pos: Vector2i) -> bool:
	return _live_player.has(chunk_pos) or _live_radar.has(chunk_pos)

## Update player live set when player moves to a new chunk
func _update_player_live_range() -> void:
	var old_live: Dictionary = _live_player.duplicate()
	_live_player.clear()

	## Compute the chunk-space bounding box that covers ±LIVE_TILE_RADIUS tiles
	var min_cx: int = floori(float(_player_tile.x - LIVE_TILE_RADIUS) / float(CHUNK_SIZE))
	var max_cx: int = floori(float(_player_tile.x + LIVE_TILE_RADIUS) / float(CHUNK_SIZE))
	var min_cy: int = floori(float(_player_tile.y - LIVE_TILE_RADIUS) / float(CHUNK_SIZE))
	var max_cy: int = floori(float(_player_tile.y + LIVE_TILE_RADIUS) / float(CHUNK_SIZE))

	for cy: int in range(min_cy, max_cy + 1):
		for cx: int in range(min_cx, max_cx + 1):
			_live_player[Vector2i(cx, cy)] = true

	## Upgrade EXPLORED → LIVE for newly in-range chunks
	for cp: Vector2i in _live_player:
		if not old_live.has(cp):
			var vis: int = _chunk_vis.get(cp, VisState.UNEXPLORED)
			if vis == VisState.EXPLORED:
				_chunk_vis[cp] = VisState.LIVE
				_fade_timers.erase(cp)
				_dirty = true
			elif vis == VisState.LIVE:
				_fade_timers.erase(cp)  ## Cancel any pending fade

	## Start fade timer for chunks that just left player range (if not in radar)
	for cp: Vector2i in old_live:
		if not _live_player.has(cp) and not _live_radar.has(cp):
			if _chunk_vis.get(cp, VisState.UNEXPLORED) == VisState.LIVE:
				if not _fade_timers.has(cp):
					_fade_timers[cp] = 0.0

# ─────────────────────────────────────────────
# SIGNAL HANDLERS
# ─────────────────────────────────────────────

func _on_area_revealed(chunk_pos: Vector2i) -> void:
	reveal_chunk(chunk_pos)

func _on_player_moved(tile_pos: Vector2i) -> void:
	_player_tile = tile_pos
	_player_chunk = Vector2i(
		floori(float(tile_pos.x) / float(CHUNK_SIZE)),
		floori(float(tile_pos.y) / float(CHUNK_SIZE))
	)
	_update_player_live_range()
	_dirty = true

func _on_radar_coverage_updated(covered_chunks: Array) -> void:
	var old_radar: Dictionary = _live_radar.duplicate()
	_live_radar.clear()

	for cp: Vector2i in covered_chunks:
		_live_radar[cp] = true
		## Upgrade explored chunk to live immediately
		var vis: int = _chunk_vis.get(cp, VisState.UNEXPLORED)
		if vis == VisState.EXPLORED:
			_chunk_vis[cp] = VisState.LIVE
			_fade_timers.erase(cp)
			_dirty = true
		elif vis == VisState.LIVE:
			_fade_timers.erase(cp)

	## Start fade timers for chunks that left radar coverage (if not in player range)
	for cp: Vector2i in old_radar:
		if not _live_radar.has(cp) and not _live_player.has(cp):
			if _chunk_vis.get(cp, VisState.UNEXPLORED) == VisState.LIVE:
				if not _fade_timers.has(cp):
					_fade_timers[cp] = 0.0

# ─────────────────────────────────────────────
# INNER CLASS: FOG RENDERING
# ─────────────────────────────────────────────

class _FogRenderNode extends Node2D:
	var fog_system: FogOfWar = null

	func _draw() -> void:
		if fog_system == null:
			return

		var player_chunk: Vector2i = fog_system._player_chunk

		for dy: int in range(-DRAW_RADIUS, DRAW_RADIUS + 1):
			for dx: int in range(-DRAW_RADIUS, DRAW_RADIUS + 1):
				var chunk_pos := Vector2i(player_chunk.x + dx, player_chunk.y + dy)
				var vis: int = fog_system._chunk_vis.get(chunk_pos, FogOfWar.VisState.UNEXPLORED)

				var world_x: int = chunk_pos.x * CHUNK_SIZE * TILE_SIZE
				var world_y: int = chunk_pos.y * CHUNK_SIZE * TILE_SIZE
				var sz: int = CHUNK_SIZE * TILE_SIZE

				match vis:
					FogOfWar.VisState.UNEXPLORED:
						draw_rect(Rect2(world_x, world_y, sz, sz),
							Color(0.05, 0.05, 0.05, 0.95))
					FogOfWar.VisState.EXPLORED:
						draw_rect(Rect2(world_x, world_y, sz, sz),
							Color(0.0, 0.0, 0.0, FogOfWar.EXPLORED_ALPHA))
					FogOfWar.VisState.LIVE:
						pass  ## Fully visible — no overlay
