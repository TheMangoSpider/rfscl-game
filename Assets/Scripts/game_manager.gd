extends Node

@export var day_length := 300.0

@export var player_scene: PackedScene
@export var customer_scene: PackedScene
@export var customer_item_pool: Array[String] = ["Rock", "Wood", "Fish", "Wheat"]
@export var customer_spawn_points: Array[Vector3] = []
@export var customer_spawn_radius := 80.0
@export var customer_start_cooldown := 10.0
@export var customer_end_surge_duration := 30.0
@export var customer_end_surge_interval := 4.0
@onready var spawner: MultiplayerSpawner = $MultiplayerSpawner
@onready var directional_light: DirectionalLight3D = $Environment/DirectionalLight3D
@onready var customer_spawn_ground: StaticBody3D = $Map/terrain1/StaticBody3D

var time_remaining = day_length
var money:= 0
var customer_spawn_timer := 0.0
var customer_spawn_index := 0
var end_surge_active := false

const SUNSET_PITCH := PI / 24.0
const EAST_YAW := PI / 2.0
const WEST_YAW := 3.0 * PI / 2.0
const CUSTOMER_EMPTY_INTERVAL := 8.0
const CUSTOMER_NORMAL_INTERVAL := 16.0
const CUSTOMER_BACKLOG_INTERVAL := 30.0
const CUSTOMER_BACKLOG_THRESHOLD := 3
const CUSTOMER_BACKLOG_LIMIT := 5

var spawn_positions := [
	Vector3(0, 5, 0),
	Vector3(3, 5, 0),
	Vector3(-3, 5, 0),
	Vector3(0, 5, 3),
]
var spawn_index := 0

func _ready() -> void:
	spawner.spawn_function = _spawn_player_func
	if multiplayer.is_server():
		time_remaining = day_length
		customer_spawn_timer = customer_start_cooldown
		if customer_scene == null:
			push_error("GameManager needs a customer scene to spawn orders.")
		if customer_spawn_points.is_empty():
			push_error("GameManager needs at least one customer spawn point.")
		multiplayer.peer_connected.connect(_spawn_player)
		for id in NetworkManager.selected_classes:
			_spawn_player(id)
	refresh_order_list()

func _process(delta: float) -> void:
	if multiplayer.is_server():
		time_remaining = maxf(time_remaining - delta, 0.0)
		if time_remaining > 0.0:
			_update_customer_spawning(delta)
		if Engine.get_process_frames() % 60 == 0:
			sync_time.rpc(time_remaining)
	else:
		time_remaining = maxf(time_remaining - delta, 0.0)

	var day_progress := 0.0
	if day_length > 0.0:
		day_progress = clampf(1.0 - time_remaining / day_length, 0.0, 1.0)
	var sun_pitch = -sin(day_progress * PI) * PI / 2.0
	sun_pitch += SUNSET_PITCH * smoothstep(0.5, 1.0, day_progress)
	directional_light.rotation = Vector3(
		sun_pitch,
		lerpf(EAST_YAW, WEST_YAW, day_progress),
		0.0
	)

func _update_customer_spawning(delta: float) -> void:
	if customer_scene == null or customer_spawn_points.is_empty():
		return

	var in_end_surge = time_remaining <= customer_end_surge_duration
	if in_end_surge and not end_surge_active:
		customer_spawn_timer = 0.0
	end_surge_active = in_end_surge

	var active_orders := 0
	for node in get_tree().get_nodes_in_group(&"Customers"):
		if node is Customer and not node.served:
			active_orders += 1

	if customer_spawn_index > 0 and not in_end_surge:
		customer_spawn_timer = minf(customer_spawn_timer, _get_customer_spawn_interval(active_orders))

	customer_spawn_timer -= delta
	if customer_spawn_timer > 0.0:
		return

	if not in_end_surge and active_orders >= CUSTOMER_BACKLOG_LIMIT:
		customer_spawn_timer = CUSTOMER_BACKLOG_INTERVAL
		return

	var spawn_point = _get_random_customer_spawn_position()
	if spawn_point == null:
		push_warning("Could not find a dry customer spawn position on the terrain.")
		customer_spawn_timer = _get_customer_spawn_interval(active_orders)
		return

	var customer_name = "Customer_%04d" % customer_spawn_index
	customer_spawn_index += 1
	spawner.spawn(["customer", customer_name, customer_item_pool, spawn_point])
	customer_spawn_timer = customer_end_surge_interval if in_end_surge else _get_customer_spawn_interval(active_orders + 1)

func _get_random_customer_spawn_position() -> Variant:
	var center: Vector3 = customer_spawn_points.pick_random()
	var space_state := customer_spawn_ground.get_world_3d().direct_space_state
	var terrain_body := customer_spawn_ground

	for attempt in 32:
		var angle := randf_range(0.0, TAU)
		var distance := sqrt(randf()) * customer_spawn_radius
		var offset := Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
		var ray_start := center + offset + Vector3.UP * 150.0
		var ray_end := center + offset + Vector3.DOWN * 100.0
		var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end, 4)
		var hit := space_state.intersect_ray(query)

		if hit.is_empty() or hit.collider != terrain_body or hit.position.y <= 0.5:
			continue

		return hit.position + Vector3.UP

	return null

func _get_customer_spawn_interval(active_orders: int) -> float:
	if active_orders == 0:
		return CUSTOMER_EMPTY_INTERVAL
	if active_orders >= CUSTOMER_BACKLOG_THRESHOLD:
		return CUSTOMER_BACKLOG_INTERVAL
	return CUSTOMER_NORMAL_INTERVAL

func refresh_order_list() -> void:
	var order_text := "Active Orders:\n"
	var order_number := 1
	for node in get_tree().get_nodes_in_group(&"Customers"):
		if node is Customer and not node.served and not node.needed_item.is_empty():
			var color_hex = node.order_color.to_html(false)
			order_text += "[color=#%s]#%d %s[/color]\n" % [color_hex, order_number, node.needed_item]
			order_number += 1
	%OrdersLabel.text = order_text.strip_edges()

func _spawn_player(id: int):
	var class_name_str = NetworkManager.selected_classes.get(id, "")
	if class_name_str == "":
		print("no class selected for: ", id)
		return
	var pos = spawn_positions[spawn_index % spawn_positions.size()]
	spawn_index += 1
	spawner.spawn(["player", id, class_name_str, pos])


func _spawn_player_func(data: Array) -> Node:
	match data[0]:
		"customer":
			var customer = customer_scene.instantiate()
			customer.name = data[1]
			customer.item_pool = data[2]
			customer.position = data[3]
			return customer
		"player":
			var id = data[1]
			var class_name_str = data[2]
			var pos = data[3]
			var player = player_scene.instantiate()
			player.name = str(id)
			player.selected_class = class_name_str
			player.spawn_position = pos
			return player
		_:
			push_error("Unsupported multiplayer spawn data: " + str(data))
			return null

@rpc("authority", "call_local")
func add_cash(amt: int):
	money += amt
	%Label.text = "Money = " + str(money)

@rpc("authority", "call_local")
func sync_time(t: float):
	time_remaining = t

	var mins = int(t) / 60
	var secs = int(t) % 60
	%TimeLabel.text = "\n%02d:%02d" % [mins, secs]
