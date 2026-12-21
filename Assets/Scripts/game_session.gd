extends Node

signal money_changed(amount: int)

var money := 0
var player_profiles: Dictionary = {}
var shop_state: Dictionary = {}

func add_money(amount: int) -> void:
	if money + amount < 0:
		push_warning("Shared money change rejected because it would make the balance negative.")
		return
	money += amount
	money_changed.emit(money)
	if multiplayer.is_server() and NetworkManager.shop_phase_active:
		if not save_progress():
			push_error("Shared money changed in memory but could not be saved.")

func has_skill_profile(profile_id: String, class_name_str: String) -> bool:
	var player_profile: Dictionary = player_profiles.get(profile_id, {})
	var skill_profiles: Dictionary = player_profile.get("skill_profiles", {})
	return skill_profiles.has(class_name_str)

func get_skill_profile(profile_id: String, class_name_str: String) -> Dictionary:
	var player_profile: Dictionary = player_profiles.get(profile_id, {})
	var skill_profiles: Dictionary = player_profile.get("skill_profiles", {})
	return skill_profiles.get(class_name_str, {
		"skill_points": 10,
		"unlocked_skill_paths": []
	}).duplicate(true)

func set_player_class(profile_id: String, class_name_str: String) -> bool:
	if not SaveService.is_valid_profile_id(profile_id) or not SaveService.is_valid_class_name(class_name_str):
		return false
	var player_profile: Dictionary = player_profiles.get(profile_id, {
		"selected_class": class_name_str,
		"skill_profiles": {}
	})
	player_profile["selected_class"] = class_name_str
	player_profiles[profile_id] = player_profile
	return true

func set_skill_profile(profile_id: String, class_name_str: String, profile: Dictionary) -> bool:
	if not SaveService.is_valid_profile_id(profile_id):
		push_error("Refusing invalid skill profile for '%s'." % profile_id)
		return false
	if not SaveService.is_valid_class_name(class_name_str):
		push_error("Refusing invalid skill profile for '%s'." % profile_id)
		return false
	if not SaveService.is_valid_class_profile(profile):
		push_error("Refusing invalid skill profile for '%s'." % profile_id)
		return false
	var player_profile: Dictionary = player_profiles.get(profile_id, {
		"selected_class": class_name_str,
		"skill_profiles": {}
	})
	var skill_profiles: Dictionary = player_profile.get("skill_profiles", {})
	skill_profiles[class_name_str] = profile.duplicate(true)
	player_profile["selected_class"] = class_name_str
	player_profile["skill_profiles"] = skill_profiles
	player_profiles[profile_id] = player_profile
	return true

func apply_save_data(data: Dictionary) -> void:
	money = data["shared_money"]
	player_profiles = data["players"].duplicate(true)
	shop_state = data["shop_state"].duplicate(true)
	money_changed.emit(money)

func make_save_data() -> Dictionary:
	return {
		"schema_version": SaveService.SAVE_VERSION,
		"shared_money": money,
		"players": player_profiles.duplicate(true),
		"shop_state": shop_state.duplicate(true)
	}

func set_shop_state(state: Dictionary) -> bool:
	return apply_shop_transaction(0, state)

func apply_shop_transaction(money_delta: int, state: Dictionary) -> bool:
	if not multiplayer.is_server():
		push_error("Only the server can apply shop transactions.")
		return false
	if money + money_delta < 0:
		push_warning("Shop transaction rejected because the shared balance is insufficient.")
		return false
	if not SaveService.is_valid_shop_state(state):
		push_error("Refusing invalid shop state.")
		return false

	var previous_money := money
	var previous_shop_state := shop_state
	money += money_delta
	shop_state = state.duplicate(true)
	if not save_progress():
		money = previous_money
		shop_state = previous_shop_state
		return false

	money_changed.emit(money)
	NetworkManager.sync_session_state.rpc(make_save_data())
	return true

func save_progress() -> bool:
	if not multiplayer.is_server():
		push_error("Only the server can save game progress.")
		return false
	return SaveService.save_data(make_save_data())
