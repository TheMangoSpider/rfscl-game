class_name BuildingBase
extends StaticBody3D

var recipe: Dictionary[String, int]
var items: Dictionary[String, int]
var finished_scene: PackedScene
var items_inside: Array
var is_finished := false

func change_color(c: Color):
	var new_material = StandardMaterial3D.new()
	new_material.albedo_color = c
	%MeshInstance3D.material_override = new_material
	%MeshInstance3D2.material_override = new_material
	%MeshInstance3D3.material_override = new_material
	%MeshInstance3D4.material_override = new_material
	%MeshInstance3D5.material_override = new_material

func _on_area_3d_body_entered(body: Node3D) -> void:
	if not multiplayer.is_server() or is_finished:
		return
	if body is Pickupable and items.has(body.item_name) and not items_inside.has(body):
		items[body.item_name] += 1
		items_inside.append(body)
	finish()

func _on_area_3d_body_exited(body: Node3D) -> void:
	if not multiplayer.is_server() or is_finished:
		return
	if body is Pickupable and items.has(body.item_name) and items_inside.has(body):
		items[body.item_name] -= 1
		items_inside.erase(body)

func init():
	items = recipe.duplicate()
	for item_name in items:
		items[item_name] = 0

func finish() -> void:
	if is_finished:
		return
	var consumed_items: Array[NodePath] = []
	for item_name in recipe:
		var remaining: int = recipe[item_name]
		for item in items_inside:
			if item is Pickupable and item.item_name == item_name and remaining > 0:
				consumed_items.append(item.get_path())
				remaining -= 1
		if remaining > 0:
			return

	is_finished = true
	finish_building.rpc(consumed_items, name + "_finished", global_position)

@rpc("authority", "call_local")
func finish_building(
	item_paths: Array[NodePath],
	building_name: String,
	build_position: Vector3
) -> void:
	if finished_scene == null:
		push_error("Building has no finished scene.")
		return
	for item_path in item_paths:
		var item = get_tree().current_scene.get_node_or_null(item_path)
		if item is Pickupable:
			item.queue_free()
	var building: Node3D = finished_scene.instantiate()
	building.name = building_name
	get_tree().current_scene.add_child(building)
	building.global_position = build_position
	queue_free()
