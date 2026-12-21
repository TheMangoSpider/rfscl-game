class_name Chef
extends Role

@export var knife_tool: KnifeTool

func _ready() -> void:
	if not _initialized:
		return
	
	tools.append(knife_tool)
	super._ready()
	equip_tool(tools[active_tool])

func _process(delta: float) -> void:
	super._process(delta)
	if not get_parent().is_locally_controlled() or not crafting or not tool_node:
		return
	var animation_player: AnimationPlayer = tool_node.get_node("AnimationPlayer")
	if not animation_player.is_playing():
		tool_node.swing()


func _unhandled_input(event):
	if not get_parent().is_locally_controlled():
		return
	
	super._unhandled_input(event)
	
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			tools[active_tool].use()
