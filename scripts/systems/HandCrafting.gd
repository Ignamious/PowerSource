## HandCrafting.gd
## ============================================================
## HAND-CRAFTING QUEUE (tick-based: finish_tick = start_tick + craft_time * ticks_per_second)
## ============================================================
## - Queue items; when front has ingredients, consume and set finish_tick.
## - 10/s check: if current_tick >= finish_tick, complete one unit, decrement count, set new finish_tick or pop.
## - Progress bar = (current_tick - start_tick) / (finish_tick - start_tick).
## ============================================================

class_name HandCrafting
extends RefCounted

var _player: Player = null

## Each entry: { recipe_id, count, time_required, label, consumed, batch_id [, start_tick, finish_tick ] }
var craft_queue: Array = []

const MAX_PREREQ_DEPTH := 5
var _next_batch_id: int = 1

func _craft_log(event: String, data: Dictionary) -> void:
	var line: String = JSON.stringify({"event": event, "data": data, "ts": Time.get_ticks_msec()})
	var path: String = "res://craft_debug.log"
	var fa: FileAccess = null
	if FileAccess.file_exists(path):
		fa = FileAccess.open(path, FileAccess.READ_WRITE)
		if fa:
			fa.seek_end(0)
	else:
		fa = FileAccess.open(path, FileAccess.WRITE)
	if fa:
		fa.store_line(line)
		fa.close()

func set_player(p: Player) -> void:
	_player = p

func get_queue() -> Array:
	return craft_queue

## Called at 10/s with global sim tick. Complete when current_tick >= finish_tick.
func process(current_tick: int, ticks_per_second: int) -> void:
	if craft_queue.is_empty():
		return
	if _player == null:
		_emit_queue_for_ui(current_tick, ticks_per_second)
		return
	var front: Dictionary = craft_queue[0]
	if not front.get("consumed", false):
		## Consume ingredients for one unit and set finish_tick
		var recipe: Dictionary = GameData.get_recipe(front.get("recipe_id", ""))
		if recipe.is_empty():
			craft_queue.pop_front()
			EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
			return
		var raw_inputs: Variant = recipe.get("inputs", {})
		var inputs: Dictionary = raw_inputs if raw_inputs is Dictionary else {}
		const PER_UNIT: int = 1
		for item_id: String in inputs:
			var need: int = int(inputs[item_id]) * PER_UNIT
			if _player.get_item_count(item_id) < need:
				var _label: String = front.get("label", front.get("recipe_id", "?"))
				craft_queue.pop_front()
				EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
				EventBus.show_notification.emit("Missing ingredients for %s — removed from queue." % _label, "warning", 2.0)
				return
		for item_id: String in inputs:
			var take: int = int(inputs[item_id]) * PER_UNIT
			_player.remove_from_inventory(item_id, take)
		var time_required: float = float(front.get("time_required", 1.0))
		front["consumed"] = true
		front["start_tick"] = current_tick
		front["finish_tick"] = current_tick + int(time_required * float(ticks_per_second))
		craft_queue[0] = front
		_craft_log("consume", {"recipe_id": front.get("recipe_id", ""), "time_required": time_required, "start_tick": current_tick, "finish_tick": front["finish_tick"], "ticks_per_second": ticks_per_second})
		_emit_queue_for_ui(current_tick, ticks_per_second)
		return
	## Check if craft finished: current_tick >= finish_tick
	var finish_tick: int = int(front.get("finish_tick", 0))
	if current_tick < finish_tick:
		_emit_queue_for_ui(current_tick, ticks_per_second)
		return
	_craft_log("complete", {"recipe_id": front.get("recipe_id", ""), "label": front.get("label", "?"), "current_tick": current_tick, "finish_tick": finish_tick})
	## Complete one unit
	var recipe: Dictionary = GameData.get_recipe(front.get("recipe_id", ""))
	if not recipe.is_empty():
		var outputs: Dictionary = recipe.get("outputs", {})
		for out_id: String in outputs:
			var out_count: int = int(outputs[out_id]) * 1
			var added: int = _player.add_to_inventory(out_id, out_count)
			if added < out_count:
				EventBus.show_notification.emit("Inventory full! Some items lost.", "warning", 2.5)
	var remaining: int = int(front.get("count", 1)) - 1
	if remaining <= 0:
		craft_queue.pop_front()
		EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
		EventBus.show_notification.emit(
			"Crafted: %s" % front.get("label", "item"), "success", 1.5)
	else:
		front["count"] = remaining
		front["start_tick"] = current_tick
		front["finish_tick"] = current_tick + int(float(front.get("time_required", 1.0)) * float(ticks_per_second))
		craft_queue[0] = front
		_emit_queue_for_ui(current_tick, ticks_per_second)

func _emit_queue_for_ui(current_tick: int, ticks_per_second: int) -> void:
	if craft_queue.is_empty():
		return
	## Set progress (elapsed seconds) and time_required (total seconds) so HUD bar ratio = progress/time_required
	var front: Dictionary = craft_queue[0]
	var time_required_sec: float = float(front.get("time_required", 1.0))
	if front.get("consumed", false) and front.has("start_tick") and front.has("finish_tick"):
		var st: int = int(front["start_tick"])
		var ft: int = int(front["finish_tick"])
		var elapsed_ticks: int = current_tick - st
		var elapsed_sec: float = clampf(float(elapsed_ticks) / float(ticks_per_second), 0.0, time_required_sec)
		front["progress"] = elapsed_sec
		front["time_required"] = time_required_sec
		craft_queue[0] = front
	EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))

## Call every frame so HUD progress bar animates (updates progress and emits).
func emit_queue_ui(current_tick: int, ticks_per_second: int) -> void:
	_emit_queue_for_ui(current_tick, ticks_per_second)

## Returns true if the recipe can be completed (recursively) with current inventory.
## inv: Dictionary item_id -> count (modified in place during simulation; pass a copy).
func can_complete_recipe_recursive(recipe_id: String, count: int, depth: int, inv: Dictionary) -> bool:
	if depth > MAX_PREREQ_DEPTH:
		return false
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty() or recipe.get("building", "") != "player_craft":
		return false
	var raw_inputs: Variant = recipe.get("inputs", {})
	var inputs: Dictionary = raw_inputs if raw_inputs is Dictionary else {}
	for item_id: String in inputs:
		var need: int = int(inputs[item_id]) * count
		var have: int = int(inv.get(item_id, 0))
		if have < need:
			var shortfall: int = need - have
			var prereq_rid: String = _find_recipe_for(item_id)
			if prereq_rid.is_empty() or prereq_rid == recipe_id:
				return false
			var pr: Dictionary = GameData.get_recipe(prereq_rid)
			var out_per: int = int(pr.get("outputs", {}).get(item_id, 1))
			var batches: int = ceili(float(shortfall) / float(maxi(1, out_per)))
			if not can_complete_recipe_recursive(prereq_rid, batches, depth + 1, inv):
				return false
			# Add prereq outputs to virtual inventory
			for out_id: String in pr.get("outputs", {}):
				var add_count: int = int(pr["outputs"][out_id]) * batches
				inv[out_id] = int(inv.get(out_id, 0)) + add_count
		var after: int = int(inv.get(item_id, 0)) - need
		if after < 0:
			return false
		inv[item_id] = after
		if after == 0:
			inv.erase(item_id)
	return true

## Returns maximum number of recipe_id that can be completed with current inventory (recursive).
func max_craftable_count(recipe_id: String) -> int:
	if _player == null:
		return 0
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty() or recipe.get("building", "") != "player_craft":
		return 0
	var max_n: int = 0
	for n in range(1, 1000):
		var inv_copy: Dictionary = _player.inventory.duplicate(true)
		if can_complete_recipe_recursive(recipe_id, n, 0, inv_copy):
			max_n = n
		else:
			break
	return max_n

## Queue a hand-craft; auto-queues prerequisites for missing ingredients.
## Pre-validates with can_complete_recipe_recursive and clamps to max_craftable_count.
func queue_recipe(recipe_id: String, count: int, completed_research: Array) -> bool:
	if _player == null:
		return false
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty():
		push_error("HandCrafting: Unknown recipe '%s'" % recipe_id)
		return false
	if recipe.get("building", "") != "player_craft":
		EventBus.show_notification.emit("This recipe requires a building.", "warning", 2.0)
		return false
	var req_research: String = recipe.get("requires_research", "")
	if req_research != "" and req_research not in completed_research:
		EventBus.show_notification.emit(
			"Research required: %s" % req_research, "warning", 2.0)
		return false
	var max_count: int = max_craftable_count(recipe_id)
	if max_count <= 0:
		EventBus.show_notification.emit("Cannot craft — missing materials or recipe cannot be completed.", "warning", 2.0)
		return false
	var actual_count: int = mini(count, max_count)
	var inv_copy: Dictionary = _player.inventory.duplicate(true)
	if not can_complete_recipe_recursive(recipe_id, actual_count, 0, inv_copy):
		EventBus.show_notification.emit("Cannot craft — missing materials.", "warning", 2.0)
		return false
	var batch_id: int = _next_batch_id
	_next_batch_id += 1
	_queue_internal(recipe_id, actual_count, 0, batch_id, completed_research)
	var item_name: String = _get_recipe_label(recipe)
	EventBus.show_notification.emit(
		"Queued: %s x%d" % [item_name, actual_count], "info", 1.5)
	return true

func _queue_internal(recipe_id: String, count: int, depth: int, batch_id: int, completed_research: Array = []) -> void:
	if depth > MAX_PREREQ_DEPTH:
		return
	var recipe: Dictionary = GameData.get_recipe(recipe_id)
	if recipe.is_empty() or recipe.get("building", "") != "player_craft":
		return
	var raw_inputs: Variant = recipe.get("inputs", {})
	var inputs: Dictionary = raw_inputs if raw_inputs is Dictionary else {}
	for item_id: String in inputs:
		var needed: int = int(inputs[item_id]) * count
		var have: int = _player.get_item_count(item_id)
		if have < needed:
			var shortfall: int = needed - have
			var prereq_rid: String = _find_recipe_for(item_id)
			if prereq_rid != "" and prereq_rid != recipe_id:
				var pr: Dictionary = GameData.get_recipe(prereq_rid)
				var req_research: String = pr.get("requires_research", "")
				if req_research != "" and req_research not in completed_research:
					# Do not auto-queue research-locked prereq
					continue
				var out_ct: int = int(pr.get("outputs", {}).get(item_id, 1))
				var batches: int = ceili(float(shortfall) / float(maxi(1, out_ct)))
				_queue_internal(prereq_rid, batches, depth + 1, batch_id, completed_research)
	## Per-unit craft time (seconds); finish_tick = start_tick + craft_time * ticks_per_second
	var craft_time: float = clampf(float(recipe.get("craft_time", recipe.get("time", 1.0))), 0.05, 9999.0)
	craft_queue.append({
		"recipe_id":     recipe_id,
		"count":         count,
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

func cancel_at_index(idx: int) -> void:
	if idx == -1:
		## Shift+right-click: clear entire queue; refund 1 unit if front was in progress
		if craft_queue.is_empty():
			return
		var front: Dictionary = craft_queue[0]
		if front.get("consumed", false) and _player != null:
			var recipe: Dictionary = GameData.get_recipe(front.get("recipe_id", ""))
			if not recipe.is_empty():
				var raw_inputs: Variant = recipe.get("inputs", {})
				var inputs: Dictionary = raw_inputs if raw_inputs is Dictionary else {}
				for item_id: String in inputs:
					_player.add_to_inventory(item_id, int(inputs[item_id]) * 1)
		craft_queue.clear()
		EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
		EventBus.show_notification.emit("Queue cleared", "info", 1.0)
		return
	if idx < 0 or idx >= craft_queue.size():
		return
	var batch_id: int = craft_queue[idx].get("batch_id", -1)
	var to_remove: Array[int] = []
	for i: int in range(craft_queue.size() - 1, -1, -1):
		if craft_queue[i].get("batch_id", -1) == batch_id:
			to_remove.append(i)
	for i: int in to_remove:
		var entry: Dictionary = craft_queue[i]
		if entry.get("consumed", false) and _player != null:
			var recipe: Dictionary = GameData.get_recipe(entry.get("recipe_id", ""))
			if not recipe.is_empty():
				var raw_inputs: Variant = recipe.get("inputs", {})
				var inputs: Dictionary = raw_inputs if raw_inputs is Dictionary else {}
				for item_id: String in inputs:
					_player.add_to_inventory(item_id, int(inputs[item_id]) * 1)
		craft_queue.remove_at(i)
	if to_remove.size() > 0:
		EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
		EventBus.show_notification.emit("Craft cancelled", "info", 1.0)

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

## Serialize queue for save. Only serializable fields (no object refs).
func to_save_data() -> Array:
	var out: Array = []
	for entry: Dictionary in craft_queue:
		out.append({
			"recipe_id": entry.get("recipe_id", ""),
			"count": int(entry.get("count", 1)),
			"time_required": float(entry.get("time_required", 1.0)),
			"label": entry.get("label", ""),
			"consumed": entry.get("consumed", false),
			"batch_id": int(entry.get("batch_id", 0)),
			"start_tick": int(entry.get("start_tick", 0)),
			"finish_tick": int(entry.get("finish_tick", 0)),
		})
	return out

## Restore queue from save. Call after set_player so process() can run.
func from_save_data(data: Array) -> void:
	craft_queue.clear()
	var max_batch: int = 0
	for raw in data:
		if raw is Dictionary:
			var entry: Dictionary = raw as Dictionary
			var batch_id: int = int(entry.get("batch_id", 0))
			if batch_id > max_batch:
				max_batch = batch_id
			craft_queue.append({
				"recipe_id": entry.get("recipe_id", ""),
				"count": int(entry.get("count", 1)),
				"time_required": float(entry.get("time_required", 1.0)),
				"label": entry.get("label", ""),
				"consumed": entry.get("consumed", false),
				"batch_id": batch_id,
				"start_tick": int(entry.get("start_tick", 0)),
				"finish_tick": int(entry.get("finish_tick", 0)),
			})
	_next_batch_id = max_batch + 1
	if not craft_queue.is_empty():
		EventBus.craft_queue_changed.emit(craft_queue.duplicate(true))
