extends Node
## 디펜스 거대 보스·융합 궁극기 테스트.
## 실행: godot --headless --path godot res://tests/test_defense_boss.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const DefenseScene := preload("res://scenes/defense/Defense.tscn")
const DefenseScript := preload("res://scripts/defense/defense.gd")
const SAVE_PATH := "user://save.json"

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_first_defense_has_no_boss()
	_test_boss_comes_once_after_the_wave()
	_test_boss_hp_follows_squad()
	_test_every_town_has_a_giant()
	_test_boss_stays_at_the_core()
	_test_shield_once_at_half()
	_test_gauge_fills_and_gates_the_ult()
	_test_ult_damage()
	_test_ult_breaks_shield()
	_test_command_still_hits_boss()
	_test_score_ignores_boss_time_and_distance()
	_test_boss_gold_bonus()
	if had_save:
		var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		f.store_string(save_text)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s" % label)


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 0.01


func _defense(defended := true, count := 3, town := "gold") -> Control:
	GameState.new_game()
	for i in range(count):
		GameState.add_mon(BattleRules.make_mon(6, 5))
	GameState.guide["defended"] = defended
	var d = DefenseScene.instantiate()
	d.town_id = town
	add_child(d)
	d.set_process(false)
	return d


func _clear_wave(d: Control) -> void:
	## 남은 무리를 없애고 한 프레임 진행한다.
	d.to_spawn = 0
	for e in d.enemies:
		e["hp"] = 0
	d._process(0.01)


func _boss_defense(count := 3) -> Control:
	## 보스만 남은 상태. 수비대가 끼어들지 않게 쿨타임을 길게 둔다.
	var d := _defense(true, count)
	_clear_wave(d)
	for m in d.defenders:
		m["cd"] = 9999.0
	return d


func _test_first_defense_has_no_boss() -> void:
	var d := _defense(false)
	_clear_wave(d)
	_check(d.finished and d.boss.is_empty(), "first defense ends without a boss")
	d.free()


func _test_boss_comes_once_after_the_wave() -> void:
	var d := _defense()
	d._process(0.01)
	_check(d.boss.is_empty(), "no boss while raiders remain")
	_clear_wave(d)
	_check(not d.finished and d.enemies.size() == 1 and d.enemies[0] == d.boss, "boss appears after the wave")
	_check(_near(d.boss["y"], d.CORE_Y), "boss comes from the left or right where it is visible")
	_check(int(d.boss["level"]) == 4, "boss level is the town's top raid level")
	var killed: int = d.killed
	d.boss["hp"] = 0
	d._process(0.01)
	_check(d.finished and d.enemies.is_empty(), "beating the boss wins")
	_check(d.killed == killed, "boss is not counted as a raider")
	d.free()


func _test_boss_hp_follows_squad() -> void:
	for count in [1, 6]:
		var d := _boss_defense(count)
		_check(int(d.boss["maxHp"]) == DefenseScript.raider_hp(4) * 3 * count, "boss hp for %d defenders" % count)
		d.free()


func _test_every_town_has_a_giant() -> void:
	for tid in GameData.towns:
		var id := int(GameData.towns[tid].get("giant", 0))
		_check(not GameData.get_species(id).is_empty(), "%s has a giant" % tid)


func _test_boss_stays_at_the_core() -> void:
	var d := _boss_defense()
	d.boss["x"] = d.CORE_X + 5.0
	d.boss["y"] = d.CORE_Y
	d._process(0.01)
	_check(_near(d.core_hp, 120.0 - 16.0), "boss hits the core (%s)" % d.core_hp)
	d._process(1.0)
	_check(_near(d.core_hp, 104.0) and d.enemies.size() == 1, "boss waits between hits and does not vanish")
	d._process(2.1)
	_check(_near(d.core_hp, 88.0), "boss hits again after 3 seconds (%s)" % d.core_hp)
	d.free()


func _test_shield_once_at_half() -> void:
	var d := _boss_defense()
	d._hurt(d.boss, 10.0)
	_check(_near(d.boss["maxHp"] - d.boss["hp"], 10.0), "full damage without a shield")
	d.boss["hp"] = d.boss["maxHp"] * 0.5
	d._process(0.01)
	_check(float(d.boss["shield"]) > 0.0, "shield at half hp")
	var before := float(d.boss["hp"])
	d._hurt(d.boss, 100.0)
	_check(_near(before - float(d.boss["hp"]), 20.0), "shield blocks 80%")
	d._process(10.1)
	_check(float(d.boss["shield"]) <= 0.0, "shield ends after 10 seconds")
	d._process(0.01)
	_check(float(d.boss["shield"]) <= 0.0, "shield comes only once")
	d.free()


func _test_gauge_fills_and_gates_the_ult() -> void:
	var d := _defense(true, 4)
	_check(d._ult_btn.disabled, "ult starts empty")
	d._defender_cast(d.defenders[0])
	_check(_near(d.ult_gauge, 2.0), "a cast adds 8 / squad size (%s)" % d.ult_gauge)
	var hp: float = float(d.enemies[1]["hp"])
	d.ult_gauge = 99.0
	d._use_ult()
	_check(_near(d.ult_gauge, 99.0) and _near(float(d.enemies[1]["hp"]), hp), "ult needs a full gauge")
	d.ult_gauge = 99.5
	d._defender_cast(d.defenders[0])
	_check(_near(d.ult_gauge, 100.0), "gauge stops at 100")
	d._update_hud_numbers()
	_check(not d._ult_btn.disabled, "ult button lights up")
	d.enemies.clear()
	d._use_ult()
	_check(_near(d.ult_gauge, 100.0), "ult is not wasted on an empty field")
	d.free()


func _test_ult_damage() -> void:
	var d := _defense(true, 3)
	var mult := float(BattleRules.resolve_fusion_ult(d.defenders.map(func(x: Dictionary) -> Dictionary: return x["mon"]))["mult"]) / 1.5
	var e: Dictionary = d.enemies[0]
	d.ult_gauge = 100.0
	d._use_ult()
	_check(_near(float(e["maxHp"]) - float(e["hp"]), float(e["maxHp"]) * 0.3 * mult), "ult takes 30% of raider hp")
	_check(_near(d.ult_gauge, 0.0) and d.skill_uses == 0, "ult empties the gauge and keeps the skill score")
	d.free()
	d = _boss_defense()
	d.ult_gauge = 100.0
	d._use_ult()
	_check(_near(float(d.boss["maxHp"]) - float(d.boss["hp"]), float(d.boss["maxHp"]) * 0.12 * mult), "ult takes 12% of boss hp")
	_check(float(d.boss["stun"]) <= 0.0, "no stun without a shield")
	d.free()


func _test_ult_breaks_shield() -> void:
	var d := _boss_defense()
	d.boss["hp"] = d.boss["maxHp"] * 0.5
	d._process(0.01)
	d.ult_gauge = 100.0
	d._use_ult()
	_check(float(d.boss["shield"]) <= 0.0 and _near(float(d.boss["stun"]), 4.0), "ult breaks the shield and stuns")
	var before := float(d.boss["hp"])
	d._hurt(d.boss, 100.0)
	_check(_near(before - float(d.boss["hp"]), 150.0), "stunned boss takes 1.5x")
	var at := Vector2(d.boss["x"], d.boss["y"])
	d._process(1.0)
	_check(at.is_equal_approx(Vector2(d.boss["x"], d.boss["y"])), "stunned boss does not move")
	d._process(3.1)
	d._process(1.0)
	_check(not at.is_equal_approx(Vector2(d.boss["x"], d.boss["y"])), "boss walks again")
	d.free()


func _test_command_still_hits_boss() -> void:
	var d := _boss_defense()
	d.boss["x"] = d.CORE_X + 40.0
	d.boss["y"] = d.CORE_Y
	d._use_command_skill()
	_check(_near(float(d.boss["maxHp"]) - float(d.boss["hp"]), 24.0), "command skill hits the boss for 24")
	d.free()


func _win(d: Control) -> Dictionary:
	var out: Array = []
	d.defense_finished.connect(func(r: Dictionary) -> void: out.append(r))
	d.boss["hp"] = 0
	d._process(0.01)
	return out[0]


func _test_score_ignores_boss_time_and_distance() -> void:
	var d := _defense()
	d.elapsed = 14.0
	d.min_dist = 70.0
	_clear_wave(d)
	d.elapsed = 60.0
	d.boss["x"] = d.CORE_X + 5.0
	d.boss["y"] = d.CORE_Y
	d.boss["hit"] = 99.0
	d._process(0.01)
	var r := _win(d)
	_check(int(r["time_score"]) == 20, "time score uses the wave time (%s)" % r["time_score"])
	_check(int(r["dist_score"]) == 25, "distance score ignores the boss (%s)" % r["dist_score"])
	d.free()


func _test_boss_gold_bonus() -> void:
	var d := _boss_defense()
	var r := _win(d)
	var base := DefenseScript.raid_gold(d.wave_total, 3.0) * (1.0 + float(r["score"]) / 150.0)
	_check(int(r["reward"]) == int(round(base * 1.3)), "boss adds 30% gold")
	_check("거대 조약돌이" in "\n".join(r["lines"]), "result names the boss")
	d.free()
