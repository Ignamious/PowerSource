## TreeSystem.gd
## ============================================================
## GPU-instanced tree rendering using MultiMeshInstance2D.
##
## Each loaded chunk gets up to 3 MultiMeshInstance2D nodes
## (one per tree type: conifer, palm, swamp). No per-tree Node2D
## or _process() calls — the GPU handles all rendering.
##
## PERFORMANCE:
##   Millions of trees rendered with near-zero CPU cost.
##   Only trees in loaded chunks have MultiMesh instances.
## ============================================================

class_name TreeSystem
extends Node2D

enum TreeType { CONIFER = 0, PALM = 1, SWAMP_TREE = 2 }

const TILE_SIZE := 32

## Placeholder textures for each tree type (colored rects until real art exists)
var _tree_textures: Dictionary = {}

## chunk_pos (Vector2i) -> Array[MultiMeshInstance2D]
var _chunk_meshes: Dictionary = {}

## Reference to ChunkManager, set by Game.gd
var _chunk_manager = null

func _ready() -> void:
	_create_placeholder_textures()
	EventBus.chunk_loaded.connect(_on_chunk_loaded)
	EventBus.chunk_unloaded.connect(_on_chunk_unloaded)

func set_chunk_manager(cm) -> void:
	_chunk_manager = cm

func _on_chunk_loaded(chunk_pos: Vector2i) -> void:
	if _chunk_manager == null:
		return
	var chunk: Chunk = _chunk_manager.get_chunk(chunk_pos)
	if chunk == null:
		return
	var offset := Vector2(
		chunk.chunk_x * Chunk.SIZE * TILE_SIZE,
		chunk.chunk_y * Chunk.SIZE * TILE_SIZE
	)
	add_chunk_trees(chunk, offset)

func _on_chunk_unloaded(chunk_pos: Vector2i) -> void:
	remove_chunk_trees(chunk_pos)

func _create_placeholder_textures() -> void:
	_tree_textures[TreeType.CONIFER] = _make_tree_texture(Color(0.10, 0.35, 0.08), Color(0.30, 0.18, 0.08))
	_tree_textures[TreeType.PALM] = _make_tree_texture(Color(0.18, 0.50, 0.12), Color(0.50, 0.35, 0.15))
	_tree_textures[TreeType.SWAMP_TREE] = _make_tree_texture(Color(0.15, 0.28, 0.12), Color(0.25, 0.20, 0.10))

func _make_tree_texture(canopy_color: Color, trunk_color: Color) -> Texture2D:
	var img := Image.create(16, 24, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	# Trunk (bottom 8px, centered 4px wide)
	for y in range(16, 24):
		for x in range(6, 10):
			img.set_pixel(x, y, trunk_color)

	# Canopy (top 16px, triangular-ish)
	for y in range(0, 16):
		var half_w: int = clampi(8 - y / 2, 2, 8)
		for x in range(8 - half_w, 8 + half_w):
			if x >= 0 and x < 16:
				img.set_pixel(x, y, canopy_color)

	return ImageTexture.create_from_image(img)

## Called when a chunk is loaded into the scene tree.
func add_chunk_trees(chunk: Chunk, chunk_world_offset: Vector2) -> void:
	var chunk_pos := Vector2i(chunk.chunk_x, chunk.chunk_y)
	if _chunk_meshes.has(chunk_pos):
		return

	if chunk.tree_data.is_empty():
		return

	# Group trees by type
	var by_type: Dictionary = {}
	for tree in chunk.tree_data:
		var tt: int = tree.get("type", 0)
		if not by_type.has(tt):
			by_type[tt] = []
		by_type[tt].append(tree)

	var mesh_nodes: Array = []

	for tree_type in by_type:
		var trees: Array = by_type[tree_type]
		if trees.is_empty():
			continue

		var tex: Texture2D = _tree_textures.get(tree_type)
		if tex == null:
			continue

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_2D
		mm.instance_count = trees.size()
		mm.mesh = _create_quad_mesh(tex)

		for i in range(trees.size()):
			var t: Dictionary = trees[i]
			var lx: int = t.get("lx", 0)
			var ly: int = t.get("ly", 0)
			var px: float = chunk_world_offset.x + lx * TILE_SIZE + TILE_SIZE * 0.5
			var py: float = chunk_world_offset.y + ly * TILE_SIZE + TILE_SIZE * 0.5
			mm.set_instance_transform_2d(i, Transform2D(0.0, Vector2(px, py)))

		var mmi := MultiMeshInstance2D.new()
		mmi.multimesh = mm
		mmi.texture = tex
		mmi.z_index = 1
		add_child(mmi)
		mesh_nodes.append(mmi)

	_chunk_meshes[chunk_pos] = mesh_nodes

## Called when a chunk is unloaded from the scene tree.
func remove_chunk_trees(chunk_pos: Vector2i) -> void:
	if not _chunk_meshes.has(chunk_pos):
		return
	for node in _chunk_meshes[chunk_pos]:
		if is_instance_valid(node):
			node.queue_free()
	_chunk_meshes.erase(chunk_pos)

## Chop a tree at the given local position in a chunk.
## Returns the tree type that was chopped, or -1 if no tree.
func chop_tree(chunk: Chunk, local_x: int, local_y: int) -> int:
	var found_idx := -1
	var tree_type := -1
	for i in range(chunk.tree_data.size()):
		var t: Dictionary = chunk.tree_data[i]
		if t.get("lx", -1) == local_x and t.get("ly", -1) == local_y:
			found_idx = i
			tree_type = t.get("type", 0)
			break

	if found_idx < 0:
		return -1

	chunk.tree_data.remove_at(found_idx)
	chunk.is_dirty = true

	# Rebuild the MultiMesh for this chunk
	var chunk_pos := Vector2i(chunk.chunk_x, chunk.chunk_y)
	remove_chunk_trees(chunk_pos)
	var offset := Vector2(
		chunk.chunk_x * Chunk.SIZE * TILE_SIZE,
		chunk.chunk_y * Chunk.SIZE * TILE_SIZE
	)
	add_chunk_trees(chunk, offset)

	return tree_type

func _create_quad_mesh(tex: Texture2D) -> QuadMesh:
	var mesh := QuadMesh.new()
	mesh.size = tex.get_size()
	return mesh
