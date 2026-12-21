extends Node3D

func _on_area_3d_body_entered(body: Node3D) -> void:
	if body is Pickupable:
		body.underwater = body.global_position.y < global_position.y
	elif body is RFSCLPlayerCharacter:
		body.in_water = true


func _on_area_3d_body_exited(body: Node3D) -> void:
	if body is Pickupable:
		body.underwater = false
		body.linear_velocity.y = 0
	elif body is RFSCLPlayerCharacter:
		body.in_water = false

func _physics_process(_delta: float) -> void:
	for body in $Area3D.get_overlapping_bodies():
		if body is Pickupable:
			body.underwater = body.global_position.y < global_position.y

		if body.is_in_group(&"Player") and body.is_locally_controlled():
			var camera = body.get_node("%Camera3D")
			var underwater = body.get_node("ColorRect")
			underwater.visible = camera.global_position.y < global_position.y
