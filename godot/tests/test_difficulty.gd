extends Node
## 난이도 테스트 — 디펜스(기절 제외·웨이브·지휘 쿨타임)와 야생 적의 스킬 사용.
## 실행: godot --headless --path godot res://tests/test_difficulty.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const BattleScene := preload("res://scenes/battle/Battle.tscn")
const DefenseScene := preload("res://scenes/defense/Defense.tscn")
const DefenseScript := preload("res://scripts/defense/defense.gd")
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
	_test_raider_hp_curve()
	_test_defense_rewards_follow_town_level()
	_test_zone_levels_climb()
	_test_zone_toast_shows_level()
	_test_defender_aoe_needs_a_crowd()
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


func _test_raider_hp_curve() -> void:
	_check(DefenseScript.raider_hp(3) == 285, "defense: first town raiders keep their hp")
	_check(DefenseScript.raider_hp(5) == 415, "defense: hp at the bend")
	_check(DefenseScript.raider_hp(14) == 775, "defense: hp grows slowly after Lv.5")


func _test_defense_rewards_follow_town_level() -> void:
	## 첫 마을은 이전과 같고(경험치 24, 침입자당 18G), 센 마을일수록 많이 준다.
	_check(is_equal_approx(DefenseScript.raid_gold(14, 3.0), 150.0 + 14.0 * 18.0), "defense: first town gold unchanged")
	_check(DefenseScript.raid_gold(14, 14.0) > DefenseScript.raid_gold(14, 8.5), "defense: gold follows town level")
	var gained: Array[int] = []
	for tid in ["gold", "harbor", "highland"]:
		_party([1], 20)
		var d = DefenseScene.instantiate()
		d.town_id = tid
		add_child(d)
		d.set_process(false)
		d._finish_win()
		gained.append(int(GameState.party[0]["exp"]))
		d.free()
	_check(gained == [24, 68, 112], "defense: exp follows town level (got %s)" % [gained])


func _test_zone_levels_climb() -> void:
	var prev := 0
	for zone in ["금빛마을", "바람 들판길", "솔빛 숲길", "물결항구", "안개 숲길", "별빛 산악로", "별빛고원"]:
		var t: Dictionary = GameData.spawns[zone]
		_check(int(t["min"]) > prev, "zones: %s is harder than the previous zone" % zone)
		prev = int(t["min"])
	_check(int(GameData.spawns["별빛고원"]["max"]) == 16, "zones: highland reaches Lv.16")
	for tid in ["gold", "harbor", "highland"]:
		var town: Dictionary = GameData.get_town(tid)
		var table: Dictionary = GameData.spawns[town["name"]]
		_check(town["waveLv"] == [table["min"], table["max"]], "zones: %s raid level matches its wilds" % tid)


func _test_zone_toast_shows_level() -> void:
	_party([1], 5)
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	add_child(w)
	w._last_zone = ""
	w._update_zone(false)
	_check("야생 Lv.2~4" in w._hud._toast_subtitle_label.text, "zones: toast shows wild levels (got %s)" % w._hud._toast_subtitle_label.text)
	w.free()


func _aoe_casts(positions: Array) -> int:
	## positions에 적을 세우고 200번 시전했을 때 범위 스킬 횟수.
	_party([1], 5)
	var d := _defense()
	while d.enemies.size() < positions.size():
		d._spawn_raider()
	var casts := 0
	for i in range(200):
		for k in range(positions.size()):
			d.enemies[k]["x"] = positions[k].x
			d.enemies[k]["y"] = positions[k].y
		d.effects.clear()
		d._defender_cast(d.defenders[0])
		casts += 1 if d.effects[0]["type"] == "aoe" else 0
	d.free()
	return casts


func _test_defender_aoe_needs_a_crowd() -> void:
	## 범위 스킬은 대기 시간이 길어 3마리 이상 맞힐 때만 이득이다.
	_check(_aoe_casts([Vector2(80, 20), Vector2(80, 140), Vector2(0, 70), Vector2(160, 70)]) == 0, "defense: no aoe on scattered raiders")
	_check(_aoe_casts([Vector2(60, 60), Vector2(66, 60)]) == 0, "defense: no aoe on just two")
	var casts := _aoe_casts([Vector2(60, 60), Vector2(66, 60), Vector2(60, 66)])
	_check(casts > 40, "defense: aoe on a crowd (got %d/200)" % casts)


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
	## 생존 파티 + 1마리까지만 등장: 혼자면 1마리, 4마리 이상이면 기존대로 최대 5.
	for c in [[[1], 1], [[1, 4], 3], [[1, 4, 6, 7], 5]]:
		_party(c[0], 5)
		var biggest := 0
		for i in range(60):
			var b = BattleScene.instantiate()
			add_child(b)
			biggest = maxi(biggest, b.enemies.size())
			b.free()
		_check(biggest == int(c[1]), "encounter: party of %d meets at most %d (got %d)" % [c[0].size(), c[1], biggest])
