class_name Customer
extends StaticBody3D

@export var item_pool : Array[String] = []
@export var order_time_limit := 60.0
var needed_item : String
var order_color := Color.WHITE
var served := false
var expired := false
var order_time_remaining := 60.0

@onready var beacon_mesh: MeshInstance3D = $Beacon
@onready var beacon_light: OmniLight3D = $BeaconLight

func _ready() -> void:
	order_time_remaining = order_time_limit
	if multiplayer.is_server():
		if not item_pool.is_empty():
			var color = Color.from_hsv(randf(), 0.85, 1.0)
			set_order.rpc(item_pool.pick_random(), color, order_time_limit, order_time_remaining)
	else:
		call_deferred("_request_order")

func _process(delta: float) -> void:
	if not multiplayer.is_server() or served or expired or needed_item.is_empty():
		return
	var previous_seconds := ceili(order_time_remaining)
	order_time_remaining = maxf(order_time_remaining - delta, 0.0)
	if order_time_remaining <= 0.0:
		expire_order.rpc()
	elif ceili(order_time_remaining) != previous_seconds:
		sync_order_timer.rpc(order_time_remaining)

func _request_order() -> void:
	request_order.rpc_id(1)

@rpc("any_peer")
func request_order() -> void:
	if not multiplayer.is_server():
		return
	var sender_id = multiplayer.get_remote_sender_id()
	if sender_id > 0 and not needed_item.is_empty():
		set_order.rpc_id(
			sender_id,
			needed_item,
			order_color,
			order_time_limit,
			order_time_remaining
		)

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
	var item = get_node_or_null(item_path)
	var role: Node = null
	if item and item.get_parent():
		role = item.get_parent().get_parent()
	var player: Node = role.get_parent() if role else null
	if served or expired or not role or not item is Pickupable or role.held_item != item:
		return
	if not player is RFSCLPlayerCharacter or player.controller_peer_id != sender_id:
		return
	if item.item_name != needed_item or item.sale_pending:
		return
	item.sale_pending = true
	if not get_parent().record_order_served():
		item.sale_pending = false
		return
	served = true
	finish_sale.rpc(item_path)

@rpc("authority", "call_local")
func set_order(item_name: String, color: Color, time_limit: float, time_remaining: float) -> void:
	if item_name in item_pool:
		needed_item = item_name
		order_color = color
		order_time_limit = time_limit
		order_time_remaining = time_remaining
		_update_beacon()
		get_parent().refresh_order_list()

@rpc("authority", "call_local")
func sync_order_timer(time_remaining: float) -> void:
	order_time_remaining = time_remaining
	get_parent().refresh_order_list()

@rpc("authority", "call_local")
func expire_order() -> void:
	if served or expired:
		return
	expired = true
	if multiplayer.is_server():
		get_parent().record_order_missed()
	beacon_mesh.visible = false
	beacon_light.visible = false
	get_parent().refresh_order_list()
	queue_free()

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
