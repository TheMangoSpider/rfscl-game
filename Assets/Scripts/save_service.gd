extends Node

const SAVE_VERSION := 1
const SAVE_PATH := "user://rfscl_shop_save.json"
const TEMP_PATH := "user://rfscl_shop_save.json.tmp"
const BACKUP_PATH := "user://rfscl_shop_save.json.bak"
const PROFILE_ID_PATH := "user://rfscl_profile_id.txt"
const VALID_CLASSES := ["Farmer", "Fisher", "Engineer", "Chef"]

var local_profile_id := ""

func _ready() -> void:
	local_profile_id = _load_or_create_local_profile_id()

func get_local_profile_id() -> String:
	return local_profile_id

func load_save_data() -> Variant:
	if not FileAccess.file_exists(SAVE_PATH) and not FileAccess.file_exists(BACKUP_PATH):
		return _default_save_data()

	if FileAccess.file_exists(SAVE_PATH):
		var data = _read_save_file(SAVE_PATH)
		if data != null:
			return data
		if FileAccess.file_exists(BACKUP_PATH):
			push_warning("Main save is invalid; trying the previous save backup.")
			return _read_save_file(BACKUP_PATH)
		return null

	return _read_save_file(BACKUP_PATH)

func save_data(data: Dictionary) -> bool:
	if not multiplayer.is_server():
		push_error("Only the server may write the shared save file.")
		return false
	if not _is_valid_save_data(data):
		push_error("Refusing to write invalid shop save data.")
		return false

	var file := FileAccess.open(TEMP_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Could not open temporary save file (error %d)." % FileAccess.get_open_error())
		return false

	file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		push_error("Could not write temporary save file (error %d)." % write_error)
		_remove_if_exists(TEMP_PATH)
		return false

	var save_path := ProjectSettings.globalize_path(SAVE_PATH)
	var temp_path := ProjectSettings.globalize_path(TEMP_PATH)
	var backup_path := ProjectSettings.globalize_path(BACKUP_PATH)
	var had_save := FileAccess.file_exists(SAVE_PATH)

	if FileAccess.file_exists(BACKUP_PATH):
		var remove_backup_error := DirAccess.remove_absolute(backup_path)
		if remove_backup_error != OK:
			push_error("Could not remove previous save backup (error %d)." % remove_backup_error)
			_remove_if_exists(TEMP_PATH)
			return false

	if had_save:
		var backup_error := DirAccess.rename_absolute(save_path, backup_path)
		if backup_error != OK:
			push_error("Could not preserve previous save (error %d)." % backup_error)
			_remove_if_exists(TEMP_PATH)
			return false

	var replace_error := DirAccess.rename_absolute(temp_path, save_path)
	if replace_error != OK:
		push_error("Could not replace save file (error %d)." % replace_error)
		if had_save:
			var restore_error := DirAccess.rename_absolute(backup_path, save_path)
			if restore_error != OK:
				push_error("Could not restore previous save (error %d)." % restore_error)
		_remove_if_exists(TEMP_PATH)
		return false

	return true

func is_valid_class_profile(profile: Dictionary) -> bool:
	if typeof(profile.get("skill_points")) != TYPE_INT or profile["skill_points"] < 0:
		return false
	if typeof(profile.get("unlocked_skill_paths")) != TYPE_ARRAY:
		return false
	for skill_path in profile["unlocked_skill_paths"]:
		if typeof(skill_path) != TYPE_STRING:
			return false
	return true

func is_valid_class_name(class_name_str: String) -> bool:
	return VALID_CLASSES.has(class_name_str)

func is_valid_shop_state(state: Dictionary) -> bool:
	return _is_json_compatible(state)

func is_valid_profile_id(profile_id: String) -> bool:
	if profile_id.length() != 32:
		return false
	for index in profile_id.length():
		if not "0123456789abcdef".contains(profile_id.substr(index, 1).to_lower()):
			return false
	return true

func _read_save_file(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Could not open save file '%s' (error %d)." % [path, FileAccess.get_open_error()])
		return null

	var json := JSON.new()
	var parse_error := json.parse(file.get_as_text())
	file.close()
	if parse_error != OK:
		push_error("Could not parse save file '%s' at line %d: %s" % [
			path,
			json.get_error_line(),
			json.get_error_message()
		])
		return null
	if not _is_valid_save_data(json.data):
		push_error("Save file '%s' has an unsupported or invalid structure." % path)
		return null
	return json.data

func _is_valid_save_data(data: Variant) -> bool:
	if typeof(data) != TYPE_DICTIONARY:
		return false
	if typeof(data.get("schema_version")) != TYPE_INT or data["schema_version"] != SAVE_VERSION:
		return false
	if typeof(data.get("shared_money")) != TYPE_INT or data["shared_money"] < 0:
		return false
	if typeof(data.get("players")) != TYPE_DICTIONARY:
		return false
	if not _is_json_compatible(data["players"]):
		return false
	for profile_id in data["players"]:
		if typeof(profile_id) != TYPE_STRING or not is_valid_profile_id(profile_id):
			return false
		var profile = data["players"][profile_id]
		if not _is_valid_player_profile(profile):
			return false
	if typeof(data.get("shop_state")) != TYPE_DICTIONARY:
		return false
	return _is_json_compatible(data["shop_state"])

func _is_valid_player_profile(profile: Variant) -> bool:
	if typeof(profile) != TYPE_DICTIONARY:
		return false
	if not VALID_CLASSES.has(profile.get("selected_class", "")):
		return false
	if typeof(profile.get("skill_profiles")) != TYPE_DICTIONARY:
		return false
	for class_name_str in profile["skill_profiles"]:
		if not VALID_CLASSES.has(class_name_str):
			return false
		var skill_profile = profile["skill_profiles"][class_name_str]
		if typeof(skill_profile) != TYPE_DICTIONARY or not is_valid_class_profile(skill_profile):
			return false
	return true

func _is_json_compatible(value: Variant) -> bool:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return true
		TYPE_ARRAY:
			for item in value:
				if not _is_json_compatible(item):
					return false
			return true
		TYPE_DICTIONARY:
			for key in value:
				if typeof(key) != TYPE_STRING or not _is_json_compatible(value[key]):
					return false
			return true
		_:
			return false

func _default_save_data() -> Dictionary:
	return {
		"schema_version": SAVE_VERSION,
		"shared_money": 0,
		"players": {},
		"shop_state": {}
	}

func _load_or_create_local_profile_id() -> String:
	var file: FileAccess
	var profile_id: String
	if FileAccess.file_exists(PROFILE_ID_PATH):
		file = FileAccess.open(PROFILE_ID_PATH, FileAccess.READ)
		if file == null:
			push_error("Could not read local player profile ID (error %d)." % FileAccess.get_open_error())
			return ""
		profile_id = file.get_as_text().strip_edges()
		file.close()
		if is_valid_profile_id(profile_id):
			return profile_id
		push_error("Local player profile ID is invalid; refusing to replace it.")
		return ""

	profile_id = Crypto.new().generate_random_bytes(16).hex_encode()
	file = FileAccess.open(PROFILE_ID_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Could not create local player profile ID (error %d)." % FileAccess.get_open_error())
		return ""
	file.store_string(profile_id)
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		push_error("Could not persist local player profile ID (error %d)." % write_error)
		_remove_if_exists(PROFILE_ID_PATH)
		return ""
	return profile_id

func _remove_if_exists(path: String) -> void:
	if FileAccess.file_exists(path):
		var error := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		if error != OK:
			push_warning("Could not remove temporary file '%s' (error %d)." % [path, error])
