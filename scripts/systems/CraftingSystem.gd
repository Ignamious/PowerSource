## CraftingSystem.gd
## ============================================================
## CRAFTING SYSTEM
## ============================================================
## Queue model (updated — deferred ingredient consumption):
## - Items queued without consuming ingredients upfront.
## - When item reaches front, system tries to consume ingredients.
## - If ingredients not ready (prereq still crafting), waits.
## - batch_id groups prereqs + main item for cascade cancel.
## ============================================================

class_name CraftingSystem
extends Node

var _player: Player = null
var _research_system: ResearchSystem = null

## Each entry: { recipe_id, count, progress, time_required, label, consumed, batch_id }
var craft_queue: Array = []

const MAX_PREREQ_DEPTH := 5
var _next_batch_id: int = 1

func initialize() -> void:
	print("CraftingSystem: Initialized.")
	EventBus.craft_cancel_requested.connect(cancel_at_index)

func set_player(p: Player) -> void:
	_player = p

func set_research_system(rs: ResearchSystem) -> void:
	_research_system = rs

func get_completed_research() -> Array[String]:
	if _research_system:
		return _research_system.completed_research
	return []

# ─────────────────────────────────────────────
# PROCESS
# ─────────────────────────────────────────────

func _process(delta: float) -> void:
	if craft_queue.is_empty() or _player == null:
		return
	var front: Dictionary = craft_queue[0]
	## Try to consume ingredients if not yet done
	if not front.get("consumed", false):
		var recipe: Dictionary = GameData.get_recipe(front.get("recipe_id", ""))
		if recipe.is_empty():
			craft_queue.pop_front()
			EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
			return
		var inputs: Dictionary = recipe.get("inputs", {})
		var cnt: int = front.get("count", 1)
		for item_id: String in inputs:
			if _player.get_item_count(item_id) < (inputs[item_id] as int) * cnt:
				return  ## Wait for prereq to finish
		for item_id: String in inputs:
			_player.remove_from_inventory(item_id, (inputs[item_id] as int) * cnt)
		front["consumed"] = true
		craft_queue[0] = front
		EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
		return
	## Advance progress
	front["progress"] = front.get("progress", 0.0) + delta
	if front["progress"] >= front.get("time_required", 1.0):
		var recipe: Dictionary = GameData.get_recipe(front.get("recipe_id", ""))
		if not recipe.is_empty():
			var outputs: Dictionary = recipe.get("outputs", {})
			for out_id: String in outputs:
				var out_count: int = (outputs[out_id] as int) * front.get("count", 1)
				var added: int = _player.add_to_inventory(out_id, out_count)
				if added < out_count:
					EventBus.show_notification.emit("Inventory full! Some items lost.", "warning", 2.5)
		craft_queue.pop_front()
		EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
		EventBus.show_notification.emit(
			"Crafted: %s" % front.get("label", "item"), "success", 1.5)
	else:
		craft_queue[0] = front
		EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))

# ─────────────────────────────────────────────
# PLAYER CRAFTING API
# ─────────────────────────────────────────────

## Queue a hand-craft. Auto-queues prerequisites for missing ingredients.
## Returns true if the recipe is valid and was queued.
func player_craft(recipe_id: String, count: int = 1, _silent: bool = false) -> bool:
	if _player == null:
		return false
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty():
		push_error("CraftingSystem: Unknown recipe '%s'" % recipe_id)
		return false
	if recipe.get("building", "") != "player_craft":
		EventBus.show_notification.emit("This recipe requires a building.", "warning", 2.0)
		return false
	var req_research: String = recipe.get("requires_research", "")
	if req_research != "":
		if req_research not in get_completed_research():
			EventBus.show_notification.emit(
				"Research required: %s" % req_research, "warning", 2.0)
			return false
	var batch_id: int = _next_batch_id
	_next_batch_id += 1
	_queue_craft_internal(recipe_id, count, 0, batch_id)
	var item_name: String = _get_recipe_label(recipe)
	EventBus.show_notification.emit(
		"Queued: %s x%d" % [item_name, count], "info", 1.5)
	return true

## Recursively queue prereqs first, then the main item. No upfront consumption.
func _queue_craft_internal(recipe_id: String, count: int, depth: int, batch_id: int) -> void:
	if depth > MAX_PREREQ_DEPTH:
		return
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty() or recipe.get("building", "") != "player_craft":
		return
	## Auto-queue prerequisites for missing inputs
	var inputs: Dictionary = recipe.get("inputs", {})
	for item_id: String in inputs:
		var needed: int = (inputs[item_id] as int) * count
		var have: int = _player.get_item_count(item_id)
		if have < needed:
			var shortfall: int = needed - have
			var prereq_rid: String = _find_recipe_for(item_id)
			if prereq_rid != "" and prereq_rid != recipe_id:
				var pr: Dictionary = GameData.get_recipe(prereq_rid)
				var out_ct: int = (pr.get("outputs", {}).get(item_id, 1) as int)
				var batches: int = ceili(float(shortfall) / float(maxi(1, out_ct)))
				_queue_craft_internal(prereq_rid, batches, depth + 1, batch_id)
	## Queue this item (deferred consumption)
	var craft_time: float = recipe.get("craft_time", recipe.get("time", 1.0)) * count
	craft_queue.append({
		"recipe_id":     recipe_id,
		"count":         count,
		"progress":      0.0,
		"time_required": craft_time,
		"label":         _get_recipe_label(recipe),
		"consumed":      false,
		"batch_id":      batch_id,
	})
	EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))

func _get_recipe_label(recipe: Dictionary) -> String:
	var outputs: Dictionary = recipe.get("outputs", {})
	if outputs.is_empty():
		return "item"
	var first_out: String = outputs.keys()[0]
	var def: Dictionary = GameData.get_item(first_out)
	if def.is_empty():
		def = GameData.get_building(first_out)
	return def.get("name", first_out)

func _find_recipe_for(item_id: String) -> String:
	for rid: String in GameData.RECIPES:
		var r: Dictionary = GameData.RECIPES[rid]
		if r.get("building", "") != "player_craft":
			continue
		if r.get("outputs", {}).has(item_id):
			return rid
	return ""

## Cancel item at idx and all later items with the same batch_id.
## Refunds ingredients only for entries that already consumed them.
func cancel_at_index(idx: int) -> void:
	if idx < 0 or idx >= craft_queue.size():
		return
	var batch_id: int = craft_queue[idx].get("batch_id", -1)
	var to_remove: Array[int] = []
	for i: int in range(craft_queue.size() - 1, idx - 1, -1):
		if craft_queue[i].get("batch_id", -1) == batch_id:
			to_remove.append(i)
	for i: int in to_remove:
		var entry: Dictionary = craft_queue[i]
		if entry.get("consumed", false) and _player != null:
			var recipe: Dictionary = GameData.get_recipe(entry.get("recipe_id", ""))
			if not recipe.is_empty():
				for item_id: String in recipe.get("inputs", {}):
					_player.add_to_inventory(
						item_id, (recipe["inputs"][item_id] as int) * entry.get("count", 1))
		craft_queue.remove_at(i)
	if to_remove.size() > 0:
		EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
		EventBus.show_notification.emit("Craft cancelled", "info", 1.0)

## Cancel the front item (kept for compatibility).
func cancel_front() -> void:
	cancel_at_index(0)

## Get all recipes the player can queue by hand
func get_craftable_recipes(completed_research: Array) -> Array:
	var result: Array = []
	for recipe_id: String in GameData.RECIPES:
		var recipe: Dictionary = GameData.RECIPES[recipe_id]
		if recipe.get("building", "") != "player_craft":
			continue
		var req: String = recipe.get("requires_research", "")
		if req != "" and req not in completed_research:
			continue
		result.append(recipe_id)
	return result

# ─────────────────────────────────────────────
# BUILDING CRAFTING
# ─────────────────────────────────────────────

func can_building_run_recipe(building_state: Dictionary, recipe_id: String) -> bool:
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty():
		return false
	var inv_in: Dictionary = building_state.get("inventory_in", {})
	for item_id: String in recipe.get("inputs", {}):
		var needed: int = (recipe["inputs"][item_id] as int)
		if (inv_in.get(item_id, 0) as int) < needed:
			return false
	return true

func execute_building_recipe(building_state: Dictionary, recipe_id: String) -> bool:
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty():
		return false
	if not can_building_run_recipe(building_state, recipe_id):
		return false
	var inv_in: Dictionary = building_state.get("inventory_in", {})
	for item_id: String in recipe.get("inputs", {}):
		var amount: int = (recipe["inputs"][item_id] as int)
		inv_in[item_id] = (inv_in.get(item_id, 0) as int) - amount
		if (inv_in[item_id] as int) <= 0:
			inv_in.erase(item_id)
	building_state["inventory_in"] = inv_in
	var inv_out: Dictionary = building_state.get("inventory_out", {})
	for item_id: String in recipe.get("outputs", {}):
		var amount: int = (recipe["outputs"][item_id] as int)
		inv_out[item_id] = (inv_out.get(item_id, 0) as int) + amount
	building_state["inventory_out"] = inv_out
	return true
