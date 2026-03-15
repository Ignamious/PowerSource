## PowerSystem.gd
## ============================================================
## POWER SYSTEM
## ============================================================
## Manages the electrical grid for the game world.
##
## HOW POWER WORKS:
## ----------------
## Buildings connect to power poles within range.
## Power poles connect to each other to form a NETWORK.
## Each connected set of poles = one PowerNetwork.
## Within a network: total supply >= total demand = buildings work.
## If supply < demand: all buildings in the network get partial power.
## Batteries buffer surplus and release during deficit.
##
## NETWORK ALGORITHM:
## ------------------
## Uses Union-Find (Disjoint Set Union) to efficiently merge
## pole networks when poles are placed next to each other.
##
## TICK-BASED SIMULATION:
## ----------------------
## Power is calculated once per simulation tick (default 1 Hz).
## Between ticks, buildings use their last-known power state.
## ============================================================

class_name PowerSystem
extends Node

# ─────────────────────────────────────────────
# DATA STRUCTURES
# ─────────────────────────────────────────────

## Represents one connected power network
class PowerNetwork:
	## Unique network ID
	var network_id: int = 0
	## Total supply this tick (Watts)
	var total_supply: float = 0.0
	## Total demand this tick (Watts)
	var total_demand: float = 0.0
	## Total storage capacity (Joules)
	var total_storage_capacity: float = 0.0
	## Current stored energy (Joules)
	var stored_energy: float = 0.0
	## Set of pole positions in this network
	var poles: Array[Vector2i] = []
	## Buildings connected to this network (key: tile_pos)
	var buildings: Dictionary = {}

	func get_satisfaction() -> float:
		## Returns 0.0-1.0 indicating how well demand is met
		if total_demand <= 0.0:
			return 1.0
		var available := total_supply
		if stored_energy > 0:
			available += minf(stored_energy, total_demand - total_supply)
		return clampf(available / total_demand, 0.0, 1.0)

# ─────────────────────────────────────────────
# STATE
# ─────────────────────────────────────────────

## All power networks indexed by network_id
var _networks: Dictionary = {}  # int -> PowerNetwork

## Map from pole position to network ID
var _pole_network: Dictionary = {}  # Vector2i -> int

## Map from building position to network ID
var _building_network: Dictionary = {}  # Vector2i -> int

## Next available network ID
var _next_network_id: int = 1

## Union-Find parent array for network merging
var _uf_parent: Dictionary = {}  # int -> int (network_id -> root_id)

# ─────────────────────────────────────────────
# LIFECYCLE
# ─────────────────────────────────────────────

func initialize() -> void:
	_networks.clear()
	_pole_network.clear()
	_building_network.clear()
	_next_network_id = 1
	print("PowerSystem: Initialized.")

# ─────────────────────────────────────────────
# TICK
# ─────────────────────────────────────────────

## Called every simulation tick with the current sun intensity
func tick(delta: float, sun_intensity: float) -> void:
	# Reset network production/consumption counters
	for nid in _networks:
		var net: PowerNetwork = _networks[nid]
		net.total_supply = 0.0
		net.total_demand = 0.0

	# Tally supply/demand from each registered building
	for tile_pos in _building_network:
		var nid: int = _building_network[tile_pos]
		if not _networks.has(nid):
			continue
		var net: PowerNetwork = _networks[nid]

		# TODO: Get actual building power from ChunkManager
		# For now, placeholder values
		pass

	# Calculate satisfaction and emit signals
	for nid in _networks:
		var net: PowerNetwork = _networks[nid]
		var satisfaction := net.get_satisfaction()
		EventBus.call_deferred("emit_signal", "power_network_changed", nid, net.total_supply, net.total_demand)

# ─────────────────────────────────────────────
# BUILDING REGISTRATION
# ─────────────────────────────────────────────

## Register a building with the power system when it's placed
func register_building(building_id: String, tile_pos: Vector2i, bdef: Dictionary) -> void:
	var power_role: int = bdef.get("power_role", GameData.PowerRole.CONSUMER)

	match power_role:
		GameData.PowerRole.POLE:
			_register_pole(tile_pos, bdef)
		GameData.PowerRole.CONSUMER, GameData.PowerRole.PRODUCER, GameData.PowerRole.STORAGE:
			_connect_building_to_grid(tile_pos, bdef)

## Unregister a building when it's removed
func unregister_building(tile_pos: Vector2i) -> void:
	_building_network.erase(tile_pos)
	# TODO: Rebuild network if a pole was removed (expensive - use dirty flag)

# ─────────────────────────────────────────────
# POLE MANAGEMENT
# ─────────────────────────────────────────────

func _register_pole(pole_pos: Vector2i, bdef: Dictionary) -> void:
	var connect_range: int = bdef.get("pole_connect", 9)

	# Check if this pole can connect to any existing poles
	var connected_networks: Array[int] = []
	for other_pos in _pole_network:
		var dist = (other_pos - pole_pos).length()
		if dist <= connect_range:
			var other_nid: int = _find_network(other_pos)
			if other_nid > 0 and other_nid not in connected_networks:
				connected_networks.append(other_nid)
				EventBus.power_pole_connected.emit(pole_pos, other_pos)

	if connected_networks.is_empty():
		# New isolated network
		_create_network_for_pole(pole_pos)
	elif connected_networks.size() == 1:
		# Join existing network
		_pole_network[pole_pos] = connected_networks[0]
		_networks[connected_networks[0]].poles.append(pole_pos)
	else:
		# Merge multiple networks
		var target_nid: int = connected_networks[0]
		_pole_network[pole_pos] = target_nid
		_networks[target_nid].poles.append(pole_pos)
		for i in range(1, connected_networks.size()):
			_merge_networks(target_nid, connected_networks[i])

func _create_network_for_pole(pole_pos: Vector2i) -> int:
	var nid: int = _next_network_id
	_next_network_id += 1

	var net := PowerNetwork.new()
	net.network_id = nid
	net.poles.append(pole_pos)
	_networks[nid] = net
	_pole_network[pole_pos] = nid
	return nid

func _merge_networks(keep_id: int, merge_id: int) -> void:
	if keep_id == merge_id:
		return
	var keep_net: PowerNetwork = _networks[keep_id]
	var merge_net: PowerNetwork = _networks[merge_id]

	# Move all poles
	for p in merge_net.poles:
		_pole_network[p] = keep_id
		keep_net.poles.append(p)

	# Move all buildings
	for b in merge_net.buildings:
		_building_network[b] = keep_id
		keep_net.buildings[b] = merge_net.buildings[b]

	# Transfer stored energy
	keep_net.stored_energy += merge_net.stored_energy
	keep_net.total_storage_capacity += merge_net.total_storage_capacity

	_networks.erase(merge_id)

func _find_network(pole_pos: Vector2i) -> int:
	return _pole_network.get(pole_pos, -1)

func _connect_building_to_grid(bldg_pos: Vector2i, bdef: Dictionary) -> void:
	var supply_range: int = 10  # Default pole supply range

	# Find the closest pole within supply range
	for pole_pos in _pole_network:
		var pole_def: Dictionary = GameData.get_building(
			_get_building_id_at_pole(pole_pos))
		if pole_def.is_empty():
			continue
		var pole_range: int = pole_def.get("pole_range", 7)
		var dist = (pole_pos - bldg_pos).length()
		if dist <= pole_range:
			var nid: int = _pole_network[pole_pos]
			_building_network[bldg_pos] = nid
			_networks[nid].buildings[bldg_pos] = bdef
			return

## Helper to get building ID at a pole position
## TODO: Implement properly using ChunkManager
func _get_building_id_at_pole(_pole_pos: Vector2i) -> String:
	return "power_pole_small"  # Placeholder

# ─────────────────────────────────────────────
# SAVE / LOAD
# ─────────────────────────────────────────────

func to_save_data() -> Dictionary:
	var nets: Array = []
	for nid in _networks:
		var net: PowerNetwork = _networks[nid]
		nets.append({
			"id": nid,
			"stored": net.stored_energy,
		})
	return {"networks": nets, "next_id": _next_network_id}

func from_save_data(data: Dictionary) -> void:
	_next_network_id = data.get("next_id", 1)
	# Full network reconstruction happens when chunks are loaded
