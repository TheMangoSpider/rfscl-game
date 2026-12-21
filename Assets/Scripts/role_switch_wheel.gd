class_name RoleSwitchWheel
extends Control

var available_roles := PackedStringArray()
var selected_role := ""

func get_wheel_center() -> Vector2:
	var radius := minf(108.0, minf(size.x, size.y) * 0.2)
	return size - Vector2.ONE * (radius + 20.0)

func set_roles(roles: PackedStringArray) -> void:
	available_roles = roles
	queue_redraw()

func select_from_direction(direction: Vector2) -> void:
	if available_roles.is_empty() or direction.length_squared() < 1156.0:
		selected_role = ""
		queue_redraw()
		return

	var best_index := 0
	var best_dot := -INF
	var step := TAU / available_roles.size()
	for index in range(available_roles.size()):
		var angle := -PI / 2.0 + step * (index + 0.5)
		var role_direction := Vector2(cos(angle), sin(angle))
		var dot := role_direction.dot(direction.normalized())
		if dot > best_dot:
			best_dot = dot
			best_index = index
	selected_role = available_roles[best_index]
	queue_redraw()

func _draw() -> void:
	if available_roles.is_empty():
		return

	var center := get_wheel_center()
	var outer_radius := minf(108.0, minf(size.x, size.y) * 0.2)
	var inner_radius := 34.0
	var step := TAU / available_roles.size()
	var start_angle := -PI / 2.0
	var font := get_theme_default_font()
	var font_size := 16

	for index in range(available_roles.size()):
		var role_name := available_roles[index]
		var slice_start := start_angle + step * index
		var slice_end := slice_start + step
		var points := _make_slice(center, outer_radius, slice_start, slice_end)
		var is_selected := role_name == selected_role
		draw_colored_polygon(
			points,
			Color(0.13, 0.48, 0.67, 0.94) if is_selected else Color(0.06, 0.08, 0.11, 0.9)
		)
		draw_arc(center, outer_radius, slice_start, slice_end, 24, Color(0.85, 0.9, 0.95), 2.0, true)
		draw_line(
			center + Vector2(cos(slice_start), sin(slice_start)) * inner_radius,
			center + Vector2(cos(slice_start), sin(slice_start)) * outer_radius,
			Color(0.85, 0.9, 0.95),
			2.0,
			true
		)

		var label_angle := slice_start + step / 2.0
		var label_position := center + Vector2(cos(label_angle), sin(label_angle)) * (inner_radius + outer_radius) * 0.5
		draw_string(
			font,
			label_position + Vector2(-56.0, font_size * 0.4),
			role_name,
			HORIZONTAL_ALIGNMENT_CENTER,
			112.0,
			font_size,
			Color.WHITE
		)

	draw_circle(center, inner_radius - 4.0, Color(0.04, 0.05, 0.07, 0.98))
	if not selected_role.is_empty():
		draw_string(
			font,
			center + Vector2(-56.0, font_size * 0.4),
			selected_role,
			HORIZONTAL_ALIGNMENT_CENTER,
			112.0,
			font_size,
			Color.WHITE
		)

func _make_slice(
	center: Vector2,
	outer_radius: float,
	start_angle: float,
	end_angle: float
) -> PackedVector2Array:
	var points := PackedVector2Array()
	points.append(center)
	var segments := maxi(8, int(ceil((end_angle - start_angle) * 16.0)))
	for segment in range(segments + 1):
		var angle := lerpf(start_angle, end_angle, float(segment) / segments)
		points.append(center + Vector2(cos(angle), sin(angle)) * outer_radius)
	return points
