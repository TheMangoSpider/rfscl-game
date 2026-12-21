class_name Customer
extends StaticBody3D

@export var item_pool : Array[String] = []
var needed_item : String
var order_color := Color.WHITE
var served := false

@onready var beacon_mesh: MeshInstance3D = $Beacon
@onready var beacon_light: OmniLight3D = $BeaconLight

func _ready() -> void:
	if multiplayer.is_server():
		if not item_pool.is_empty():
			var color = Color.from_hsv(randf(), 0.85, 1.0)
			set_order.rpc(item_pool.pick_random(), color)
	else:
		call_deferred("_request_order")

func _request_order() -> void:
	request_order.rpc_id(1)

@rpc("any_peer")
func request_order() -> void:
	if not multiplayer.is_server():
		return
	var sender_id = multiplayer.get_remote_sender_id()
	if sender_id > 0 and not needed_item.is_empty():
		set_order.rpc_id(sender_id, needed_item, order_color)

func sell(held_item: Pickupable):
	if not held_item:
		return
	request_sale.rpc_id(1, held_item.get_path())

@rpc("any_peer", "call_local")
func request_sale(item_path: NodePath):
	if not multiplayer.is_server():
		return

	var sender_id = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = multiplayer.get_unique_id()
	var player = get_tree().current_scene.get_node_or_null(str(sender_id))
	if not player:
		return
	var role = player.get_node_or_null("Role")
	var item = get_node_or_null(item_path)
	if served or not role or not item is Pickupable or role.held_item != item:
		return
	if item.item_name != needed_item or item.sale_pending:
		return
	served = true
	item.sale_pending = true
	finish_sale.rpc(item_path)
	get_parent().add_cash.rpc(20)

@rpc("authority", "call_local")
func set_order(item_name: String, color: Color) -> void:
	if item_name in item_pool:
		needed_item = item_name
		order_color = color
		_update_beacon()
		get_parent().refresh_order_list()

func _update_beacon() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(order_color.r, order_color.g, order_color.b, 0.28)
	material.emission_enabled = true
	material.emission = order_color
	material.emission_energy_multiplier = 1.5
	beacon_mesh.material_override = material
	beacon_mesh.visible = true
	beacon_light.light_color = order_color

@rpc("authority", "call_local")
func finish_sale(item_path: NodePath):
	served = true
	var item = get_node_or_null(item_path)
	if item:
		var role = item.get_parent().get_parent()
		if role is Role and role.held_item == item:
			role.held_item = null
		item.queue_free()
	get_parent().refresh_order_list()
	queue_free()
