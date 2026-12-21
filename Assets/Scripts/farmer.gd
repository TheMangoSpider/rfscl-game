class_name Farmer
extends Role

@export var hoe_tool : HoeTool
@export var farm_tile_scene: PackedScene
@export var farm_tile_preview_scene: PackedScene
var preview_tile: Node3D

var plant_cooldown := 0.0
@export var plant_rate := 0.5

func _ready() -> void:
	if not _initialized:
		return
	
	tools.append(hoe_tool)
	super._ready()
	equip_tool(tools[active_tool])
	call_deferred("_setup_preview")

func _process(delta: float) -> void:
	if not get_parent().is_locally_controlled():
		return
	super._process(delta)
	
	plant_cooldown -= delta
	
	if Input.is_action_pressed("interact") and held_item is SeedPacket:
		try_plant()
	
	# tile placement highlight
	if tools[active_tool] is HoeTool:
		var space = %Camera3D.get_world_3d().direct_space_state
		var ray = PhysicsRayQueryParameters3D.create(
			%Camera3D.global_position,
			%Camera3D.global_position + (-%Camera3D.global_basis.z * 10.0),
			4
		)
		var result = space.intersect_ray(ray)
		if result:
			preview_tile.visible = true
			var grid_size := 1.0
			preview_tile.global_position = Vector3(
				round(result.position.x / grid_size) * grid_size,
				result.position.y,
				round(result.position.z / grid_size) * grid_size
			)
		else:
			preview_tile.visible = false
	else:
		preview_tile.visible = false

func _unhandled_input(event):
	if not get_parent().is_locally_controlled():
		return
	super._unhandled_input(event)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			tools[active_tool].use()
			if tools[active_tool] is HoeTool:
				place_tile()

func _setup_preview():
	if not get_parent().is_locally_controlled() or is_instance_valid(preview_tile):
		return
	preview_tile = farm_tile_preview_scene.instantiate()
	get_tree().current_scene.add_child(preview_tile)

func on_control_changed(is_local: bool) -> void:
	if is_local:
		_setup_preview()
	elif is_instance_valid(preview_tile):
		preview_tile.queue_free()
		preview_tile = null

func place_tile():
	if not preview_tile.visible:
		return
	if preview_tile.deplant:
		if preview_tile.curr_tile:
			request_remove_tile.rpc_id(1, preview_tile.curr_tile.get_path())
		return
	request_place_tile.rpc_id(1, preview_tile.global_position)

func try_plant():
	if plant_cooldown > 0:
		return
	var feet_area = get_parent().get_node("FeetArea")
	for area in feet_area.get_overlapping_areas():
		var tile = area.get_parent()
		if tile is FarmTile and not tile.is_planted:
			request_plant.rpc_id(1, tile.get_path())
			plant_cooldown = plant_rate
			break

@rpc("any_peer", "call_local")
func request_place_tile(tile_position: Vector3) -> void:
	if not multiplayer.is_server() or not _is_request_from_player():
		return
	if get_parent().global_position.distance_to(tile_position) > 12.0:
		return
	var tile_name = "FarmTile_%d_%d" % [roundi(tile_position.x), roundi(tile_position.z)]
	if get_tree().current_scene.has_node(NodePath(tile_name)):
		return
	sync_place_tile.rpc(tile_position, tile_name)

@rpc("authority", "call_local")
func sync_place_tile(tile_position: Vector3, tile_name: String) -> void:
	if get_tree().current_scene.has_node(NodePath(tile_name)):
		return
	var tile = farm_tile_scene.instantiate()
	tile.name = tile_name
	get_tree().current_scene.add_child(tile)
	tile.global_position = tile_position

@rpc("any_peer", "call_local")
func request_remove_tile(tile_path: NodePath) -> void:
	if not multiplayer.is_server() or not _is_request_from_player():
		return
	var tile = get_tree().current_scene.get_node_or_null(tile_path)
	if not tile is FarmTile or tile.get_parent() != get_tree().current_scene:
		return
	if get_parent().global_position.distance_to(tile.global_position) > 12.0:
		return
	sync_remove_tile.rpc(tile_path)

@rpc("authority", "call_local")
func sync_remove_tile(tile_path: NodePath) -> void:
	var tile = get_tree().current_scene.get_node_or_null(tile_path)
	if tile is FarmTile:
		tile.queue_free()

@rpc("any_peer", "call_local")
func request_plant(tile_path: NodePath) -> void:
	if not multiplayer.is_server() or not _is_request_from_player():
		return
	var tile = get_tree().current_scene.get_node_or_null(tile_path)
	if not tile is FarmTile or tile.is_planted or not held_item is SeedPacket:
		return
	if get_parent().global_position.distance_to(tile.global_position) > 2.5:
		return
	sync_plant.rpc(tile_path)

@rpc("authority", "call_local")
func sync_plant(tile_path: NodePath) -> void:
	var tile = get_tree().current_scene.get_node_or_null(tile_path)
	var seed = held_item as SeedPacket
	if not tile is FarmTile or tile.is_planted or not seed:
		return
	tile.plant(seed)
	seed.uses -= 1
	if seed.uses <= 0:
		seed.queue_free()
		held_item = null
