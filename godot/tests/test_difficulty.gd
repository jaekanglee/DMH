extends Node
## 난이도 테스트 — 디펜스(기절 제외·웨이브·지휘 쿨타임)와 야생 적의 스킬 사용.
## 실행: godot --headless --path godot res://tests/test_difficulty.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const BattleScene := preload("res://scenes/battle/Battle.tscn")
const DefenseScene := preload("res://scenes/defense/Defense.tscn")
const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const SAVE_PATH := "user://save.json"

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_fainted_defenders_excluded()
	_test_raiders_tougher()
	_test_command_cooldown()
	_test_all_fainted_cannot_enter()
	_test_enemy_uses_aoe_then_cooldown()
	_test_enemy_uses_single_on_lone_ally()
	_test_ult_uses_the_turn()
	_test_ult_hurts_but_does_not_wipe()
	_test_pack_size_for_small_party()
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


func _party(ids: Array, level: int) -> void:
	GameState.new_game()
	for id in ids:
		GameState.add_mon(BattleRules.make_mon(int(id), level))


func _defense() -> Control:
	var d = DefenseScene.instantiate()
	d.town_id = "gold"
	add_child(d)
	d.set_process(false)
	return d


func _test_fainted_defenders_excluded() -> void:
	_party([1, 4, 6], 5)
	GameState.party[0]["hp"] = 0
	var d := _defense()
	_check(d.defenders.size() == 2, "defense: fainted mon is not deployed")
	_check(str(d.defenders[0]["mon"]["uid"]) == str(GameState.party[1]["uid"]), "defense: next living mon takes the slot")
	d.free()


func _test_raiders_tougher() -> void:
	_party([1], 5)
	GameState.claim_base("gold")
	var d := _defense()
	_check(d.wave_total > 9, "defense: wave larger than the old 9 (got %d)" % d.wave_total)
	var e: Dictionary = d.enemies[0]
	_check(int(e["maxHp"]) > 55 + int(e["level"]) * 16, "defense: raider HP above the old formula (got %d)" % int(e["maxHp"]))
	d.free()


func _test_command_cooldown() -> void:
	_party([1], 5)
	var d := _defense()
	var e: Dictionary = d.enemies[0]
	e["x"] = d.CORE_X + 30.0
	e["y"] = d.CORE_Y
	d._use_command_skill()
	var hp := float(e["hp"])
	d._use_command_skill()
	_check(d.skill_uses == 1, "defense: command skill blocked during cooldown")
	_check(is_equal_approx(float(e["hp"]), hp), "defense: blocked command deals no damage")
	d.defenders.clear()
	for i in range(200):
		e["x"] = d.CORE_X + 30.0
		d._process(0.05)
	d._use_command_skill()
	_check(d.skill_uses == 2, "defense: command skill ready again after 10s")
	d.free()


func _test_all_fainted_cannot_enter() -> void:
	_party([1, 4], 5)
	GameState.claim_base("gold")
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	var events: Array = []
	w.defense_requested.connect(func(tid: String) -> void: events.append(tid))
	add_child(w)
	for m in GameState.party:
		m["hp"] = 0
	w._start_defense_from_panel("gold")
	_check(events.is_empty(), "world: all-fainted party cannot start defense")
	_check(not w._leaving, "world: stays active when defense is refused")
	w.free()


func _battle(ally_ids: Array) -> Control:
	_party(ally_ids, 12)
	var b = BattleScene.instantiate()
	b.zone = "금빛마을"
	add_child(b)
	b.set_process(false)
	b.enemies.resize(1)
	var em := BattleRules.make_mon(8, 12)
	b.enemies[0]["mon"] = em
	b._begin_combat_phase()
	for a in b.allies:
		a["mon"]["hp"] = 9999
		a["mon"]["maxHp"] = 9999
	return b


func _enemy_act(b: Control) -> void:
	## 적 차례가 될 때까지 적의 AV를 당겨 실제 턴 시작 경로를 거친다.
	b.enemies[0]["av"] = -1.0
	b._begin_next_turn()
	b._process(10.0)


func _damaged(b: Control) -> int:
	var n := 0
	for a in b.allies:
		if int(a["mon"]["hp"]) < 9999:
			n += 1
		a["mon"]["hp"] = 9999
	return n


func _test_enemy_uses_aoe_then_cooldown() -> void:
	var b := _battle([1, 2, 3])
	_enemy_act(b)
	_check(_damaged(b) == 3, "enemy skill: AoE hits every living ally")
	_enemy_act(b)
	_check(_damaged(b) == 1, "enemy skill: AoE on cooldown, falls back to single target")
	_enemy_act(b)
	_check(_damaged(b) == 3, "enemy skill: AoE returns after its cooldown")
	b.free()


func _test_enemy_uses_single_on_lone_ally() -> void:
	var b := _battle([1])
	_enemy_act(b)
	_check(int(b.enemies[0]["cds"].get("flameSpear", 0)) > 0 if b.enemies[0].has("cds") else false,
		"enemy skill: strongest single skill goes on cooldown")
	b.free()


func _test_ult_uses_the_turn() -> void:
	var b := _battle([1, 2, 3])
	b.enemies[0]["mon"]["hp"] = 9999
	b.enemies[0]["mon"]["maxHp"] = 9999
	b.allies[0]["av"] = -1.0
	b._begin_next_turn()
	_check(is_same(b.current_unit, b.allies[0]), "ult: ally 0 is acting")
	b.party_gauge = b._gauge_max()
	b._fire_ult([0, 1, 2])
	_check(int(b.enemies[0]["mon"]["hp"]) < 9999, "ult: hits the enemy")
	_check(not is_same(b.current_unit, b.allies[0]), "ult: the acting ally's turn is over")
	b.free()


func _test_ult_hurts_but_does_not_wipe() -> void:
	## 같은 레벨 적의 HP를 크게 깎되 한 방에 전멸시키지는 않는다.
	for level in [5, 12, 25]:
		_party([1, 4, 6, 7], level)
		var b = BattleScene.instantiate()
		add_child(b)
		b.set_process(false)
		b.enemies.resize(1)
		b.enemies[0]["mon"] = BattleRules.make_mon(6, level)
		b._begin_combat_phase()
		b.party_gauge = b._gauge_max()
		b._fire_ult_all()
		var left := BattleRules.hp_ratio(b.enemies[0])
		_check(left > 0.1 and left < 0.75, "ult: Lv.%d enemy keeps part of its hp (got %.2f)" % [level, left])
		b.free()


func _test_pack_size_for_small_party() -> void:
	## 생존 파티 + 1마리까지만 등장: 혼자면 최대 2, 4마리 이상이면 기존대로 최대 5.
	for c in [[[1], 2], [[1, 4, 6, 7], 5]]:
		_party(c[0], 5)
		var biggest := 0
		for i in range(60):
			var b = BattleScene.instantiate()
			add_child(b)
			biggest = maxi(biggest, b.enemies.size())
			b.free()
		_check(biggest == int(c[1]), "encounter: party of %d meets at most %d (got %d)" % [c[0].size(), c[1], biggest])
