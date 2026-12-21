extends StaticBody3D

@export var input_name : String
@export var anim_name: String
@export var output_scene: PackedScene
@export var spawn_pos: Vector3

var is_processing := false
var output_sequence := 0

func _on_area_3d_body_entered(body: Node3D) -> void:
	if not multiplayer.is_server() or is_processing:
		return
	if not body is Pickupable or body.item_name != input_name:
		return
	if body.get_parent() != get_tree().current_scene:
		return

	output_sequence += 1
	var output_name := "%s_output_%04d" % [name, output_sequence]
	process_ingredient.rpc(body.get_path(), output_name)

@rpc("authority", "call_local")
func process_ingredient(item_path: NodePath, output_name: String) -> void:
	var item = get_tree().current_scene.get_node_or_null(item_path)
	if not item is Pickupable:
		return
	is_processing = true
	item.queue_free()

	var animation_player: AnimationPlayer = get_node_or_null("AnimationPlayer")
	if animation_player and not anim_name.is_empty() and animation_player.has_animation(anim_name):
		animation_player.play(anim_name)

	await get_tree().create_timer(1.5).timeout
	if not is_instance_valid(self):
		return
	if output_scene == null:
		is_processing = false
		push_error("Machine has no output scene.")
		return
	var output: Node3D = output_scene.instantiate()
	output.name = output_name
	get_tree().current_scene.add_child(output)
	output.global_position = to_global(spawn_pos)
	is_processing = false
