extends Control

func _ready() -> void:
	NetworkManager.classes_updated.connect(_refresh_ui)
	_refresh_ui()

func on_class_selected(class_name_str: String):
	var profile_id := SaveService.get_local_profile_id()
	if profile_id.is_empty():
		push_error("Cannot claim a class without a local player profile ID.")
		return
	NetworkManager.claim_class(class_name_str, profile_id)

func _refresh_ui():
	# update buttons to show which classes are taken
	for class_name_str in ["Farmer", "Fisher", "Engineer", "Chef"]:
		var button = get_node(class_name_str)
		var is_taken = class_name_str in NetworkManager.selected_classes.values()
		var is_mine = NetworkManager.selected_classes.get(
			multiplayer.get_unique_id()) == class_name_str
		button.disabled = is_taken and not is_mine
		button.text = class_name_str + (" ✓" if is_mine else (" (taken)" if is_taken else ""))

func on_ready_pressed():
	if not multiplayer.is_server():
		return #only host starts game
	var my_class = NetworkManager.selected_classes.get(multiplayer.get_unique_id())
	if not my_class:
		return # select a class to start obvi
	NetworkManager.begin_game()
