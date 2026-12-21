extends Node

const PORT = 7777
const MAX_PLAYERS = 4
const FISH_SANDWICH_SCENE = preload("res://Assets/Scenes/fish_sandwich.tscn")
const BUILDING_RESOURCE_PATHS := [
	"res://Assets/Resources/Buildings/wood_mill.tres",
	"res://Assets/Resources/Buildings/wheat_mill.tres"
]

var players := {}
var selected_classes := {}
var profile_ids := {}

signal player_connected(id: int)
signal player_disconnected(id: int)

signal classes_updated
signal shop_readiness_changed
signal role_ownership_changed

var shop_ready_peers := {}
var shop_phase_active := false
var last_day_report: Dictionary = {}
var fish_sandwich_sequence := 0
var building_sequence := 0

func host():
	var peer = ENetMultiplayerPeer.new()
	peer.create_server(PORT, MAX_PLAYERS)
	multiplayer.multiplayer_peer = peer
	if not multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.connect(_on_peer_connected)
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	print("hosting on port: ", PORT)

func join(address: String):
	var peer = ENetMultiplayerPeer.new()
	peer.create_client(address, PORT)
	multiplayer.multiplayer_peer = peer
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server)
	print("joining: ", address)

func _on_peer_connected(id: int):
	print("peer connected: ", id)
	player_connected.emit(id)

func _on_peer_disconnected(id:int):
	print("peer disconnected: ", id)
	players.erase(id)
	profile_ids.erase(id)
	shop_ready_peers.erase(id)
	if multiplayer.is_server():
		selected_classes.erase(id)
		sync_classes.rpc(selected_classes, profile_ids)
		release_peer_avatars.rpc(id)
	shop_readiness_changed.emit()
	player_disconnected.emit(id)

func _on_connected_to_server():
	print("connected to server, my id: ", multiplayer.get_unique_id())

func claim_class(class_name_str: String, profile_id: String) -> void:
	if not SaveService.is_valid_class_name(class_name_str) or not SaveService.is_valid_profile_id(profile_id):
		push_error("Refusing invalid class claim or player profile ID.")
		return
	if multiplayer.is_server():
		_assign_class(multiplayer.get_unique_id(), class_name_str, profile_id)
	else:
		request_class_claim.rpc_id(1, class_name_str, profile_id)

@rpc("any_peer")
func request_class_claim(class_name_str: String, profile_id: String) -> void:
	if not multiplayer.is_server():
		return
	_assign_class(multiplayer.get_remote_sender_id(), class_name_str, profile_id)

func _assign_class(peer_id: int, class_name_str: String, profile_id: String) -> void:
	if peer_id <= 0:
		return
	if not SaveService.is_valid_class_name(class_name_str) or not SaveService.is_valid_profile_id(profile_id):
		return
	if class_name_str in selected_classes.values():
		return
	selected_classes[peer_id] = class_name_str
	profile_ids[peer_id] = profile_id
	sync_classes.rpc(selected_classes, profile_ids)

@rpc("authority", "call_local")
func sync_classes(classes: Dictionary, profiles: Dictionary):
	selected_classes = classes
	profile_ids = profiles
	
	#UI update
	classes_updated.emit()

@rpc("any_peer", "call_local")
func request_role_possession(target_class: String) -> void:
	if not multiplayer.is_server():
		return
	if not SaveService.VALID_CLASSES.has(target_class):
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if peer_id == 0:
		peer_id = multiplayer.get_unique_id()
	if not selected_classes.has(peer_id):
		return

	var source: RFSCLPlayerCharacter
	for node in get_tree().get_nodes_in_group(&"Player"):
		if node is RFSCLPlayerCharacter and node.controller_peer_id == peer_id:
			source = node
			break
	if not source:
		return

	for node in get_tree().get_nodes_in_group(&"Player"):
		if (
			node is RFSCLPlayerCharacter
			and node.selected_class == target_class
			and node.controller_peer_id == 0
		):
			_transfer_role_control(peer_id, source, node)
			return

func _transfer_role_control(
	peer_id: int,
	source: RFSCLPlayerCharacter,
	target: RFSCLPlayerCharacter
) -> void:
	var profile_id: String = profile_ids.get(peer_id, "")
	if not SaveService.is_valid_profile_id(profile_id):
		return
	var target_profile_id: String = target.profile_id
	if target_profile_id.is_empty():
		target_profile_id = profile_id
		GameSession.set_player_class(target_profile_id, target.selected_class)
		var class_skill_profile := _capture_skill_profile(target)
		if not class_skill_profile.is_empty():
			GameSession.set_skill_profile(target_profile_id, target.selected_class, class_skill_profile)
		sync_session_state.rpc(GameSession.make_save_data())
	sync_role_possession.rpc(source.get_path(), target.get_path(), peer_id, target_profile_id)

@rpc("authority", "call_local")
func sync_role_possession(
	source_path: NodePath,
	target_path: NodePath,
	peer_id: int,
	profile_id: String
) -> void:
	var source = get_tree().current_scene.get_node_or_null(source_path)
	var target = get_tree().current_scene.get_node_or_null(target_path)
	if source is RFSCLPlayerCharacter:
		source.set_controller(0)
	if target is RFSCLPlayerCharacter:
		target.set_controller(peer_id, profile_id)
	role_ownership_changed.emit()

func get_role_profile_id(class_name_str: String) -> String:
	for peer_id in selected_classes:
		if selected_classes[peer_id] == class_name_str:
			return profile_ids.get(peer_id, "")
	for profile_id in GameSession.player_profiles:
		var profile: Dictionary = GameSession.player_profiles[profile_id]
		var skill_profiles: Dictionary = profile.get("skill_profiles", {})
		if skill_profiles.has(class_name_str):
			return profile_id
	for profile_id in GameSession.player_profiles:
		var profile: Dictionary = GameSession.player_profiles[profile_id]
		if profile.get("selected_class", "") == class_name_str:
			return profile_id
	return ""

func _capture_skill_profile(player: RFSCLPlayerCharacter) -> Dictionary:
	var role: Node = player.get_node("Role")
	for child in role.get_children():
		if child is SkillTree:
			return child.get_save_state()
	return {}

@rpc("authority", "call_local")
func release_peer_avatars(peer_id: int) -> void:
	for node in get_tree().get_nodes_in_group(&"Player"):
		if node is RFSCLPlayerCharacter and node.controller_peer_id == peer_id:
			node.set_controller(0)
	role_ownership_changed.emit()

@rpc("any_peer", "call_local")
func request_building_placement(
	player_path: NodePath,
	building_resource_path: String,
	build_position: Vector3
) -> void:
	if not multiplayer.is_server() or not BUILDING_RESOURCE_PATHS.has(building_resource_path):
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if peer_id == 0:
		peer_id = multiplayer.get_unique_id()
	var player = get_tree().current_scene.get_node_or_null(player_path)
	if (
		not player is RFSCLPlayerCharacter
		or player.controller_peer_id != peer_id
		or player.selected_class != "Engineer"
		or player.global_position.distance_to(build_position) > 12.0
	):
		return

	building_sequence += 1
	var building_name := "BuildingBase_%04d" % building_sequence
	place_building.rpc(building_resource_path, build_position, building_name)

@rpc("authority", "call_local")
func place_building(
	building_resource_path: String,
	build_position: Vector3,
	building_name: String
) -> void:
	var building_data = load(building_resource_path)
	if not building_data is BuildingData or building_data.tub_scene == null:
		push_error("Invalid building resource.")
		return
	var tile: BuildingBase = building_data.tub_scene.instantiate()
	tile.name = building_name
	tile.global_position = build_position
	tile.recipe = building_data.recipe.duplicate(true)
	tile.finished_scene = building_data.finished_scene
	tile.init()
	var build_area: Area3D = tile.get_node("Area3D")
	build_area.monitoring = false
	get_tree().current_scene.add_child(tile)
	tile.change_color(building_data.color)
	build_area.monitoring = true

@rpc("any_peer", "call_local")
func request_fish_sandwich(role_path: NodePath, other_item_path: NodePath) -> void:
	if not multiplayer.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if peer_id == 0:
		peer_id = multiplayer.get_unique_id()
	var role = get_tree().current_scene.get_node_or_null(role_path)
	var other_item = get_tree().current_scene.get_node_or_null(other_item_path)
	if not role is Chef or role.crafting:
		return
	var player = role.get_parent()
	var held_item = role.held_item
	if not player is RFSCLPlayerCharacter or player.controller_peer_id != peer_id:
		return
	if not held_item is Pickupable or not other_item is Pickupable:
		return
	if held_item.get_parent() != role.get_node("%ItemHolder"):
		return
	if other_item.get_parent() != get_tree().current_scene:
		return
	if player.global_position.distance_to(other_item.global_position) > 4.5:
		return
	if not (
		held_item.item_name == "Bread" and other_item.item_name == "Fish"
		or held_item.item_name == "Fish" and other_item.item_name == "Bread"
	):
		return

	fish_sandwich_sequence += 1
	var output_name := "FishSandwich_%04d" % fish_sandwich_sequence
	begin_fish_sandwich.rpc(role_path, held_item.get_path(), other_item_path)
	await get_tree().create_timer(3.0).timeout
	if not is_instance_valid(role) or not is_instance_valid(player):
		return
	finish_fish_sandwich.rpc(role_path, output_name)

@rpc("authority", "call_local")
func begin_fish_sandwich(role_path: NodePath, held_item_path: NodePath, other_item_path: NodePath) -> void:
	var role = get_tree().current_scene.get_node_or_null(role_path)
	var held_item = get_tree().current_scene.get_node_or_null(held_item_path)
	var other_item = get_tree().current_scene.get_node_or_null(other_item_path)
	if not role is Chef or not held_item is Pickupable or not other_item is Pickupable:
		return
	role.crafting = true
	role.held_item = null
	held_item.queue_free()
	other_item.queue_free()

@rpc("authority", "call_local")
func finish_fish_sandwich(role_path: NodePath, output_name: String) -> void:
	var role = get_tree().current_scene.get_node_or_null(role_path)
	if not role is Chef:
		return
	var sandwich: Pickupable = FISH_SANDWICH_SCENE.instantiate()
	sandwich.name = output_name
	sandwich.pickup_visuals()
	var item_holder: Node3D = role.get_node("%ItemHolder")
	item_holder.add_child(sandwich)
	sandwich.position = Vector3.ZERO
	role.held_item = sandwich
	role.crafting = false

func begin_game() -> void:
	if not multiplayer.is_server():
		return
	var save_data = SaveService.load_save_data()
	if save_data == null:
		return
	GameSession.apply_save_data(save_data)
	for peer_id in selected_classes:
		var profile_id: String = profile_ids.get(peer_id, "")
		if not SaveService.is_valid_profile_id(profile_id):
			push_error("Player %s has no valid persistent profile ID." % str(peer_id))
			return
		if not GameSession.set_player_class(profile_id, selected_classes[peer_id]):
			push_error("Could not load player profile for %s." % str(peer_id))
			return
	start_game.rpc(GameSession.make_save_data())

@rpc("authority", "call_local")
func start_game(save_data: Dictionary) -> void:
	GameSession.apply_save_data(save_data)
	shop_ready_peers.clear()
	shop_phase_active = false
	last_day_report.clear()
	_change_scene("res://Assets/Scenes/main.tscn")

func enter_shop(day_report: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var payout := int(day_report.get("earned", 0))
	if payout > 0:
		GameSession.add_money(payout)
	if not GameSession.save_progress():
		push_error("Entering the shop with progress only in memory.")
	go_to_shop.rpc(GameSession.make_save_data(), day_report)

@rpc("authority", "call_local")
func go_to_shop(save_data: Dictionary, day_report: Dictionary) -> void:
	shop_ready_peers.clear()
	shop_phase_active = true
	last_day_report = day_report.duplicate(true)
	GameSession.apply_save_data(save_data)
	_change_scene("res://Assets/Scenes/shop.tscn")

@rpc("authority", "call_local")
func sync_session_state(save_data: Dictionary) -> void:
	GameSession.apply_save_data(save_data)

func submit_class_profile(profile_id: String, class_name_str: String, profile: Dictionary) -> void:
	var peer_id := multiplayer.get_unique_id()
	if not _peer_controls_profile(peer_id, profile_id, class_name_str):
		return
	if multiplayer.is_server():
		_store_skill_profile(peer_id, profile_id, class_name_str, profile)
	else:
		submit_class_profile_to_server.rpc_id(1, profile_id, class_name_str, profile)

@rpc("any_peer")
func submit_class_profile_to_server(profile_id: String, class_name_str: String, profile: Dictionary) -> void:
	var peer_id := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server():
		return
	if not _peer_controls_profile(peer_id, profile_id, class_name_str):
		return
	_store_skill_profile(peer_id, profile_id, class_name_str, profile)

func _peer_controls_profile(peer_id: int, profile_id: String, class_name_str: String) -> bool:
	if not SaveService.is_valid_profile_id(profile_id):
		return false
	for node in get_tree().get_nodes_in_group(&"Player"):
		if (
			node is RFSCLPlayerCharacter
			and node.controller_peer_id == peer_id
			and node.profile_id == profile_id
			and node.selected_class == class_name_str
		):
			return true
	return false

func _store_skill_profile(peer_id: int, profile_id: String, class_name_str: String, profile: Dictionary) -> void:
	if not _peer_controls_profile(peer_id, profile_id, class_name_str):
		return
	if not GameSession.set_skill_profile(profile_id, class_name_str, profile):
		return
	sync_session_state.rpc(GameSession.make_save_data())
	if shop_phase_active and not GameSession.save_progress():
		push_error("Player skill profile changed in memory but could not be saved.")

func report_shop_ready() -> void:
	if not shop_phase_active:
		return
	if multiplayer.is_server():
		_mark_shop_ready(multiplayer.get_unique_id())
	else:
		report_shop_ready_to_server.rpc_id(1)

@rpc("any_peer")
func report_shop_ready_to_server() -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and shop_phase_active and selected_classes.has(sender_id):
		_mark_shop_ready(sender_id)

func _mark_shop_ready(peer_id: int) -> void:
	shop_ready_peers[peer_id] = true
	shop_readiness_changed.emit()

func are_all_shop_players_ready() -> bool:
	if not multiplayer.is_server() or not shop_phase_active or selected_classes.is_empty():
		return false
	for peer_id in selected_classes:
		if not shop_ready_peers.has(peer_id):
			return false
	return true

func request_start_next_day() -> void:
	if last_day_report.get("run_failed", false):
		return
	if not are_all_shop_players_ready():
		return
	if not GameSession.save_progress():
		return
	start_next_day.rpc(GameSession.make_save_data())

@rpc("authority", "call_local")
func start_next_day(save_data: Dictionary) -> void:
	shop_ready_peers.clear()
	shop_phase_active = false
	last_day_report.clear()
	GameSession.apply_save_data(save_data)
	_change_scene("res://Assets/Scenes/main.tscn")

@rpc("authority", "call_local")
func return_to_main_menu() -> void:
	if not last_day_report.get("run_failed", false):
		return
	selected_classes.clear()
	profile_ids.clear()
	players.clear()
	shop_ready_peers.clear()
	shop_phase_active = false
	last_day_report.clear()
	classes_updated.emit()
	shop_readiness_changed.emit()
	_change_scene("res://Assets/Scenes/main_menu.tscn")

func _change_scene(scene_path: String) -> void:
	var error := get_tree().change_scene_to_file(scene_path)
	if error != OK:
		push_error("Could not change scene to '%s' (error %d)." % [scene_path, error])
