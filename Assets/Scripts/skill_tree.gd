class_name SkillTree
extends Node

var skill_points := 10

func unlock_skill(skill: Skill):
	if skill.is_active:
		return
	
	if skill_points >= skill.cost and skill.can_unlock():
		skill_points -= skill.cost
		var role = get_parent()
		var player = role.get_parent()
		skill.unlock(player, role)
		if player is RFSCLPlayerCharacter:
			player.save_skill_profile()

func get_all_skills() -> Array[Skill]:
	var skills: Array[Skill] = []
	collect_skills(self, skills)
	return skills

func collect_skills(node: Node, skills: Array[Skill]):
	for child in node.get_children():
		if child is Skill:
			skills.append(child)
			collect_skills(child, skills)

func get_save_state() -> Dictionary:
	var unlocked_skill_paths: Array[String] = []
	for skill in get_all_skills():
		if skill.is_active:
			unlocked_skill_paths.append(str(get_path_to(skill)))
	return {
		"skill_points": skill_points,
		"unlocked_skill_paths": unlocked_skill_paths
	}

func restore_save_state(player: Node, role: Node, save_state: Dictionary) -> void:
	var unlocked_skill_paths: Array = save_state.get("unlocked_skill_paths", [])
	for skill in get_all_skills():
		if unlocked_skill_paths.has(str(get_path_to(skill))):
			skill.unlock(player, role)
	skill_points = int(save_state.get("skill_points", 10))
