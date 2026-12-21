class_name Engineer
extends Role

@export var axe_tool: AxeTool
@export var pickaxe_tool : PickaxeTool
@export var hammer_tool : HammerTool

@export var tile_size := 5.0
@export var build_base_scene: PackedScene
@export var build_tile_preview_scene: PackedScene
var preview_tile: Node3D

func _ready() -> void:
	if not _initialized:
		return
	
	tools.append(axe_tool)
	tools.append(pickaxe_tool)
	tools.append(hammer_tool)
	super._ready()
	equip_tool(tools[active_tool])
	call_deferred("_setup_preview")

func _process(delta: float) -> void:
	if not get_parent().is_locally_controlled():
		return
	super._process(delta)
	# tile placement highlight
	if tools[active_tool] is HammerTool:
		var space = %Camera3D.get_world_3d().direct_space_state
		var ray = PhysicsRayQueryParameters3D.create(
			%Camera3D.global_position,
			%Camera3D.global_position + (-%Camera3D.global_basis.z * 10.0),
			4
		)
		var result = space.intersect_ray(ray)
		if result:
			preview_tile.visible = true
			var grid_size := tile_size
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
	if event.is_action_pressed("interact") and tools[active_tool] is HammerTool:
		if %BuildingWheel.visible:
			%BuildingWheel.close()
		else:
			%BuildingWheel.open()
	else:
		super._unhandled_input(event)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not %BuildingWheel.visible:
			tools[active_tool].use()
			if tools[active_tool] is HammerTool:
				build()

func build():
	if not preview_tile.visible or preview_tile.dont_build:
		return
	var building = %BuildingWheel.selected
	if not building:
		return
	NetworkManager.request_building_placement.rpc_id(
		1,
		get_parent().get_path(),
		building.resource_path,
		preview_tile.global_position
	)

func _setup_preview():
	if not get_parent().is_locally_controlled() or is_instance_valid(preview_tile):
		return
	
	preview_tile = build_tile_preview_scene.instantiate()
	get_tree().current_scene.add_child(preview_tile)
	var decal = preview_tile.get_node("Decal")
	decal.size = Vector3(tile_size, 10.0, tile_size)
	var shape = preview_tile.get_node("Area3D/CollisionShape3D")
	shape.shape.size = Vector3(tile_size, 0.1, tile_size)

func on_control_changed(is_local: bool) -> void:
	if is_local:
		_setup_preview()
	elif is_instance_valid(preview_tile):
		preview_tile.queue_free()
		preview_tile = null
