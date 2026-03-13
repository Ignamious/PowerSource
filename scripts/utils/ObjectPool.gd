## ObjectPool.gd
## ============================================================
## GENERIC OBJECT POOL
## ============================================================
## Reuses objects instead of creating/destroying them constantly.
## ESSENTIAL for performance when you have thousands of:
##   - Belt items (items moving on conveyor belts)
##   - Particle effects
##   - Damage numbers / floating text
##   - Pathfinding nodes
##
## HOW TO USE:
## -----------
##   var pool = ObjectPool.new()
##   pool.initialize(MyScene, 100)  # Pre-create 100 instances
##
##   var obj = pool.acquire()       # Get an object from pool
##   obj.setup_my_object(...)
##
##   pool.release(obj)              # Return to pool when done
##
## IMPORTANT:
## - Objects must have a reset() method that clears their state
## - Objects are added back to the scene when acquired,
##   removed when released
## ============================================================

class_name ObjectPool
extends Node

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## The scene to instantiate for pool objects
var _scene: PackedScene = null

## Available (inactive) objects
var _available: Array[Node] = []

## Active (in-use) objects
var _active: Array[Node] = []

## Maximum pool size
var _max_size: int = 256

## Parent node for pool objects
var _parent: Node = null

# ─────────────────────────────────────────────
# INITIALIZATION
# ─────────────────────────────────────────────

## Set up the pool with a scene and initial count.
## parent_node: Where pool objects are added to the scene tree.
func initialize(scene: PackedScene, initial_count: int, max_count: int = 256,
		parent_node: Node = null) -> void:
	_scene = scene
	_max_size = max_count
	_parent = parent_node if parent_node else self

	# Pre-create initial objects
	for i in range(initial_count):
		var obj := _create_object()
		if obj:
			_return_to_pool(obj)

	print("ObjectPool: Initialized with %d objects (max: %d)" % [initial_count, max_count])

# ─────────────────────────────────────────────
# PUBLIC: ACQUIRE / RELEASE
# ─────────────────────────────────────────────

## Get an object from the pool. Creates a new one if pool is empty.
## Returns null if pool is full (max_size reached).
func acquire() -> Node:
	var obj: Node

	if not _available.is_empty():
		obj = _available.pop_back()
	elif _active.size() < _max_size:
		obj = _create_object()
	else:
		push_warning("ObjectPool: Pool exhausted! Active: %d, Max: %d" % [_active.size(), _max_size])
		return null

	if obj:
		_active.append(obj)
		obj.visible = true

	return obj

## Return an object to the pool.
func release(obj: Node) -> void:
	if not is_instance_valid(obj):
		return

	var idx := _active.find(obj)
	if idx >= 0:
		_active.remove_at(idx)

	_return_to_pool(obj)

## Release all active objects at once
func release_all() -> void:
	for obj in _active.duplicate():
		release(obj)

## Get stats for debugging
func get_stats() -> Dictionary:
	return {
		"available": _available.size(),
		"active": _active.size(),
		"total": _available.size() + _active.size(),
		"max": _max_size,
	}

# ─────────────────────────────────────────────
# PRIVATE
# ─────────────────────────────────────────────

func _create_object() -> Node:
	if _scene == null:
		push_error("ObjectPool: No scene set!")
		return null

	var obj := _scene.instantiate()
	_parent.add_child(obj)
	return obj

func _return_to_pool(obj: Node) -> void:
	obj.visible = false
	# Call reset() if the object has it
	if obj.has_method("reset"):
		obj.reset()
	_available.append(obj)
