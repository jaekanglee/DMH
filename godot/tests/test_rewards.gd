extends Node
## 전투 보상 테스트 — 레벨 차에 따른 경험치 감소와 골드.
## 실행: godot --headless --path godot res://tests/test_rewards.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const BattlePacked := preload("res://scenes/battle/Battle.tscn")
const SAVE_PATH := "user://save.json"

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_exp_scaling()
	_test_win_rewards()
	_test_weak_enemy_notice()
	if had_save:
		var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		f.store_string(save_text)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s (expected %s, got %s)" % [label, expected, actual])


func _win(ally_levels: Array, enemy_levels: Array) -> Node:
	GameState.new_game()
	for lv in ally_levels:
		GameState.add_mon(BattleRules.make_mon(1, lv))
	var b = BattlePacked.instantiate()
	b.zone = "금빛마을"
	add_child(b)
	b._begin_combat_phase()
	b.enemies.clear()
	for lv in enemy_levels:
		b.enemies.append({"mon": BattleRules.make_mon(4, lv), "view": null})
	b.finished = true
	b._win_wild_battle()
	return b


func _test_exp_scaling() -> void:
	_eq(BattleRules.exp_from(4, 4), 20, "exp: same level gives the full amount")
	_eq(BattleRules.exp_from(6, 4), 30, "exp: stronger enemies give no extra multiplier")
	_eq(BattleRules.exp_from(4, 6), 12, "exp: two levels above gives 60%")
	_eq(BattleRules.exp_from(4, 30), 2, "exp: never below 10%")
	_eq(BattleRules.exp_from(1, 50), 1, "exp: always at least 1")


func _test_win_rewards() -> void:
	var b := _win([5, 15], [5, 3])
	_eq(int(GameState.party[0]["exp"]), 34, "win: exp follows each fighter's own level")
	_eq(int(GameState.party[1]["exp"]), 5, "win: a high level fighter gets little")
	_eq(GameState.gold, GameState.START_GOLD + 64, "win: gold is 8 per enemy level")
	_eq("EXP 최대 +34" in b.msg_text and "+64G" in b.msg_text, true, "win: message shows the rewards")
	_eq("상대가 약해" in b.msg_text, false, "win: no notice while someone still gains")
	b.free()


func _test_weak_enemy_notice() -> void:
	var b := _win([12, 15], [3])
	_eq("상대가 약해" in b.msg_text, true, "weak: tells why exp is low")
	b.free()
	b = _win([BattleRules.MAX_LEVEL], [3])
	_eq(int(GameState.party[0]["exp"]), 0, "max level: exp stays 0")
	_eq("상대가 약해" in b.msg_text, false, "max level: no advice to move on")
	b.free()
