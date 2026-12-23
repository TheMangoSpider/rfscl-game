class_name Fish
extends Interactable

@export var swim_speed := 2.0
@export var dodge_speed := 4.5
@export var acceleration := 5.0
@export var roam_radius := 10.0
@export var school_radius := 8.0
@export_range(0.0, 1.0, 0.05) var evasion_skill := 0.35
@export var keep_away_distance := 8.0
@export var flee_speed := 12.0
@export var flee_acceleration := 25.0

const EASY_DODGE_TURN_INTERVAL := 0.8
const HARD_DODGE_TURN_INTERVAL := 0.22
const SEPARATION_DISTANCE := 2.0

var _home_position := Vector3.ZERO
var _wander_target := Vector3.ZERO
var _wander_timer := 0.0
var _dodge_timer := 0.0
var _dodge_direction := Vector3.ZERO
var _was_player_too_close := false
var _random := RandomNumberGenerator.new()
var _body: RigidBody3D

@onready var _threat_detector: Area3D = $ThreatDetector

func _ready() -> void:
	_body = get_node(".") as RigidBody3D
	assert(_body != null, "Fish must be attached to a RigidBody3D root.")
	add_to_group(&"Fish")
	_home_position = global_position
	if not multiplayer.is_server():
		return
	_random.randomize()
	_choose_wander_target()

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return

	var nearest_player := _get_nearest_player()
	var player_direction := Vector3.ZERO
	var player_distance := INF
	if nearest_player != null:
		player_direction = global_position - nearest_player.global_position
		player_direction.y = 0.0
		player_distance = player_direction.length()
		if player_distance > 0.0:
			player_direction /= player_distance
		else:
			player_direction = Vector3.RIGHT

	var player_too_close := player_distance < keep_away_distance
	if player_too_close and not _was_player_too_close:
		_dodge_timer = 0.0
	_was_player_too_close = player_too_close
	var threat_direction := _get_threat_direction()
	if player_too_close:
		threat_direction = player_direction
	if not threat_direction.is_zero_approx():
		_dodge_timer = maxf(_dodge_timer - delta, 0.0)
		if _dodge_timer <= 0.0:
			_dodge_direction = _get_evasive_direction(threat_direction)
			_dodge_timer = lerpf(
				EASY_DODGE_TURN_INTERVAL,
				HARD_DODGE_TURN_INTERVAL,
				evasion_skill
			)
	else:
		_dodge_timer = maxf(_dodge_timer - delta, 0.0)

	var direction: Vector3
	var speed := swim_speed
	var movement_acceleration := acceleration
	var is_evading := player_too_close or not threat_direction.is_zero_approx() or _dodge_timer > 0.0
	if is_evading:
		direction = _dodge_direction
		speed = lerpf(swim_speed, maxf(dodge_speed, swim_speed), evasion_skill)
		if player_too_close:
			speed = maxf(speed, flee_speed)
			movement_acceleration = maxf(movement_acceleration, flee_acceleration)
	else:
		_wander_timer -= delta
		if _wander_timer <= 0.0 or global_position.distance_to(_wander_target) < 1.5:
			_choose_wander_target()
		direction = _get_school_steering(_wander_target - global_position)

	var home_offset := global_position - _home_position
	home_offset.y = 0.0
	if not is_evading and home_offset.length() > roam_radius:
		direction += -home_offset.normalized() * 3.0

	direction.y = 0.0
	if direction.length_squared() > 0.001:
		direction = direction.normalized()
		_body.linear_velocity = _body.linear_velocity.move_toward(direction * speed, movement_acceleration * delta)
		global_basis = Basis.looking_at(direction, Vector3.UP)
	else:
		_body.linear_velocity = _body.linear_velocity.move_toward(Vector3.ZERO, movement_acceleration * delta)
	_body.linear_velocity.y = 0.0

func _choose_wander_target() -> void:
	var angle := _random.randf_range(0.0, TAU)
	var distance := sqrt(_random.randf()) * roam_radius
	_wander_target = _home_position + Vector3(
		cos(angle) * distance,
		0.0,
		sin(angle) * distance
	)
	_wander_timer = _random.randf_range(3.0, 6.0)

func _get_evasive_direction(away_direction: Vector3) -> Vector3:
	var side_direction := Vector3.UP.cross(away_direction).normalized()
	var side := -1.0 if _random.randf() < 0.5 else 1.0
	var lateral_strength := lerpf(0.0, 1.0, evasion_skill)
	return (away_direction + side_direction * side * lateral_strength).normalized()

func _get_nearest_player() -> RFSCLPlayerCharacter:
	var nearest_player: RFSCLPlayerCharacter
	var nearest_distance := INF

	for body in _threat_detector.get_overlapping_bodies():
		if not body is RFSCLPlayerCharacter:
			continue
		var offset := global_position - body.global_position
		offset.y = 0.0
		var distance := offset.length_squared()
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_player = body

	return nearest_player

func _get_school_steering(wander_direction: Vector3) -> Vector3:
	var school_center := Vector3.ZERO
	var school_velocity := Vector3.ZERO
	var schoolmates := 0
	var separation := Vector3.ZERO

	for node in get_tree().get_nodes_in_group(&"Fish"):
		var fish := node as Fish
		if fish == null or fish == self:
			continue
		var offset: Vector3 = global_position - fish.global_position
		offset.y = 0.0
		var distance := offset.length()
		if distance <= school_radius:
			school_center += fish.global_position
			school_velocity += fish._body.linear_velocity
			schoolmates += 1
		if distance > 0.0 and distance < SEPARATION_DISTANCE:
			separation += offset.normalized() / distance

	var steering := wander_direction.normalized() * 0.5
	if schoolmates > 0:
		var center_direction := (school_center / schoolmates - global_position).normalized()
		var alignment_direction := (school_velocity / schoolmates).normalized()
		steering += center_direction * 1.5
		steering += alignment_direction * 0.5
	steering += separation * 1.5
	return steering

func _get_threat_direction() -> Vector3:
	var closest_distance := INF
	var closest_position := Vector3.ZERO

	for body in _threat_detector.get_overlapping_bodies():
		var threat_position: Vector3
		if body is RFSCLPlayerCharacter or body is SpearProjectile:
			threat_position = body.global_position
		else:
			continue

		var distance := global_position.distance_to(threat_position)
		if distance < closest_distance:
			closest_distance = distance
			closest_position = threat_position

	if closest_distance == INF:
		return Vector3.ZERO
	var away_direction := global_position - closest_position
	away_direction.y = 0.0
	if away_direction.length_squared() < 0.001:
		return Vector3.RIGHT
	return away_direction.normalized()

func is_valid_tool(tool: Tool) -> bool:
	return tool is SpearTool
