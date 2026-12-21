extends Node3D

@export var player_scene: PackedScene

@onready var player_spawner: MultiplayerSpawner = $MultiplayerSpawner
@onready var money_label: Label = %MoneyLabel
@onready var roster_label: Label = %RosterLabel
@onready var status_label: Label = %StatusLabel
@onready var day_summary_label: Label = %DaySummaryLabel
@onready var continue_button: Button = %ContinueButton
@onready var return_to_menu_button: Button = %ReturnToMenuButton

var spawn_positions := [
	Vector3(0, 1, 0),
	Vector3(3, 1, 0),
	Vector3(-3, 1, 0),
	Vector3(0, 1, 3),
]
var spawn_index := 0

func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	player_spawner.spawn_function = _spawn_player_func
	GameSession.money_changed.connect(_update_money)
	NetworkManager.shop_readiness_changed.connect(_update_readiness)
	NetworkManager.classes_updated.connect(_update_roster)
	var run_failed: bool = NetworkManager.last_day_report.get("run_failed", false)
	continue_button.visible = multiplayer.is_server() and not run_failed
	return_to_menu_button.visible = multiplayer.is_server() and run_failed
	_update_money(GameSession.money)
	_update_roster()
	_update_day_summary()
	_update_readiness()

	if multiplayer.is_server():
		for peer_id in NetworkManager.selected_classes:
			_spawn_player(peer_id)

	call_deferred("_report_shop_ready")

func _report_shop_ready() -> void:
	if NetworkManager.last_day_report.get("run_failed", false):
		return
	NetworkManager.report_shop_ready()

func _spawn_player(peer_id: int) -> void:
	var class_name_str: String = NetworkManager.selected_classes[peer_id]
	var profile_id: String = NetworkManager.profile_ids.get(peer_id, "")
	if profile_id.is_empty():
		push_error("Player %s has no persistent profile ID." % str(peer_id))
		return
	var position: Vector3 = spawn_positions[spawn_index % spawn_positions.size()]
	spawn_index += 1
	player_spawner.spawn(["player", peer_id, class_name_str, position, profile_id])

func _spawn_player_func(data: Array) -> Node:
	if data[0] != "player":
		push_error("Unsupported shop spawn data: " + str(data))
		return null

	var player = player_scene.instantiate()
	player.name = str(data[1])
	player.selected_class = data[2]
	player.spawn_position = data[3]
	player.profile_id = data[4]
	return player

func _update_money(amount: int) -> void:
	money_label.text = "Shared money: $" + str(amount)

func _update_roster() -> void:
	var roster_text := "Players"
	for peer_id in NetworkManager.selected_classes:
		roster_text += "\nPlayer %s: %s" % [
			str(peer_id),
			NetworkManager.selected_classes[peer_id]
		]
	roster_label.text = roster_text

func _update_readiness() -> void:
	if NetworkManager.last_day_report.get("run_failed", false):
		status_label.text = "Run failed"
		continue_button.disabled = true
		return
	if not multiplayer.is_server():
		status_label.text = "Waiting for the host..."
		return

	var ready_count := NetworkManager.shop_ready_peers.size()
	var player_count := NetworkManager.selected_classes.size()
	var everyone_ready := NetworkManager.are_all_shop_players_ready()
	continue_button.disabled = not everyone_ready
	if everyone_ready:
		status_label.text = "Everyone is here."
	else:
		status_label.text = "Waiting for players (%d/%d)..." % [ready_count, player_count]

func _update_day_summary() -> void:
	var report := NetworkManager.last_day_report
	if report.is_empty():
		day_summary_label.visible = false
		return
	var result_text := "Day results\nServed: %d\nMissed: %d\nEarned: $%d" % [
		int(report.get("served", 0)),
		int(report.get("missed", 0)),
		int(report.get("earned", 0))
	]
	if report.get("run_failed", false):
		result_text += "\nRun failed"
	else:
		result_text += "\nDay complete"
	day_summary_label.text = result_text
	day_summary_label.visible = true

func _on_continue_button_pressed() -> void:
	if multiplayer.is_server():
		NetworkManager.request_start_next_day()

func _on_return_to_menu_button_pressed() -> void:
	if multiplayer.is_server():
		NetworkManager.return_to_main_menu.rpc()
