## CraftingSystem.gd
## ============================================================
## CRAFTING SYSTEM
## ============================================================
## - Hand-crafting: delegated to HandCrafting (see HandCrafting.gd).
## - Building crafting: can_building_run_recipe, execute_building_recipe (assemblers, smelters, etc.).
## ============================================================

class_name CraftingSystem
extends Node

var _research_system: ResearchSystem = null
var _hand_crafting: HandCrafting = null

func _get_craft_queue() -> Array:
	return _hand_crafting.get_queue() if _hand_crafting else []

## Backward compatibility: expose queue for HUD/signals (read-only).
var craft_queue: Array:
	get:
		return _get_craft_queue()

func initialize() -> void:
	_hand_crafting = HandCrafting.new()
	print("CraftingSystem: Initialized (hand-crafting in HandCrafting.gd).")
	EventBus.craft_cancel_requested.connect(_on_craft_cancel_requested)

func _on_craft_cancel_requested(idx: int) -> void:
	if _hand_crafting:
		_hand_crafting.cancel_at_index(idx)

func set_player(p: Player) -> void:
	if _hand_crafting:
		_hand_crafting.set_player(p)

func set_research_system(rs: ResearchSystem) -> void:
	_research_system = rs

func get_completed_research() -> Array[String]:
	if _research_system:
		return _research_system.completed_research
	return []

## Called by Game.gd at 10/s with current sim tick. Completes when current_tick >= finish_tick.
func process_crafting(current_tick: int, ticks_per_second: int) -> void:
	if _hand_crafting:
		_hand_crafting.process(current_tick, ticks_per_second)

## Called every frame by Game.gd so HUD progress bar updates smoothly.
func emit_craft_queue_ui(current_tick: int, ticks_per_second: int) -> void:
	if _hand_crafting and _hand_crafting.get_queue().size() > 0:
		_hand_crafting.emit_queue_ui(current_tick, ticks_per_second)

## Queue a hand-craft. Auto-queues prerequisites for missing ingredients.
func player_craft(recipe_id: String, count: int = 1, _silent: bool = false) -> bool:
	if not _hand_crafting:
		return false
	return _hand_crafting.queue_recipe(recipe_id, count, get_completed_research())

func cancel_at_index(idx: int) -> void:
	if _hand_crafting:
		_hand_crafting.cancel_at_index(idx)

func cancel_front() -> void:
	cancel_at_index(0)

func get_craftable_recipes(completed_research: Array) -> Array:
	if not _hand_crafting:
		return []
	return _hand_crafting.get_craftable_recipes(completed_research)

## Maximum number of recipe_id that can be completed with current inventory (recursive).
func max_craftable_count(recipe_id: String) -> int:
	if not _hand_crafting:
		return 0
	return _hand_crafting.max_craftable_count(recipe_id)

## Serialize hand-craft queue for save.
func to_save_data() -> Array:
	if not _hand_crafting:
		return []
	return _hand_crafting.to_save_data()

## Restore hand-craft queue from save. Call after set_player.
func from_save_data(data: Array) -> void:
	if _hand_crafting:
		_hand_crafting.from_save_data(data)

# ─────────────────────────────────────────────
# BUILDING CRAFTING (assemblers, smelters, etc.)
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
