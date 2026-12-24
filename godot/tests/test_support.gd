extends Node
## 서포터 회복·보호막 스킬 테스트 — 아군·적군 전투와 디펜스.
## 실행: godot --headless --path godot res://tests/test_support.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const BattleScene := preload("res://scenes/battle/Battle.tscn")
const DefenseScene := preload("res://scenes/defense/Defense.tscn")

var passed := 0
var failed := 0


func _ready() -> void:
	_test_every_supporter_has_support()
	_test_single_heal_picks_weakest()
	_test_heal_never_revives_or_overheals()
	_test_heal_refused_when_everyone_is_full()
	_test_group_heal()
	_test_shield_absorbs_enemy_hit()
	_test_shield_does_not_stack()
	_test_enemy_shield_absorbs_skill_and_ult()
	_test_enemy_heals_only_when_needed()
	_test_enemy_shields_once()
	_test_support_only_enemy_still_attacks()
	_test_old_save_supporter_learns_support()
	_test_defense_supporter_heals_core()
	_test_defense_supporter_attacks_when_core_is_full()
	_test_button_text()
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s" % label)


func _eq(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (expected %s, got %s)" % [label, expected, actual])


func _battle(ally_ids: Array, enemy_ids: Array) -> Control:
	## 전원 HP 100/100, 첫 아군에게 지원 스킬 3종을 쥐여 주고 그 차례로 시작한다.
	GameState.new_game()
	for id in ally_ids:
		GameState.add_mon(BattleRules.make_mon(int(id), 12))
	var b = BattleScene.instantiate()
	add_child(b)
	b.set_process(false)
	for e in b.enemies:
		e["view"].free()
	b.enemies.clear()
	for i in range(enemy_ids.size()):
		var pos: Vector2 = b._stage_pos("enemy", i, enemy_ids.size(), i)
		b.enemies.append({"mon": BattleRules.make_mon(int(enemy_ids[i]), 12), "x": pos.x, "y": pos.y, "view": null, "side": "enemy", "idx": i, "av": 0.0, "tie_roll": 0.0})
	b._spawn_enemy_views(enemy_ids.size())
	b._begin_combat_phase()
	for u in b._all_units():
		u["mon"]["hp"] = 100
		u["mon"]["maxHp"] = 100
	b.allies[0]["mon"]["single"] = ["tackle", "starHeal"]
	b.allies[0]["mon"]["aoe"] = ["healRain", "lightVeil"]
	_turn(b, b.allies[0])
	return b


func _turn(b: Control, unit: Dictionary) -> void:
	unit["av"] = -1.0
	unit["cds"] = {}
	b.phase = "combat"
	b._begin_next_turn()


func _hps(units: Array) -> Array:
	return units.map(func(u: Dictionary) -> int: return int(u["mon"]["hp"]))


# ---- 데이터 ----

func _test_every_supporter_has_support() -> void:
	for id in GameData.species:
		if str(GameData.species[id]["role"]) != "support":
			continue
		var known := BattleRules.unlocked_skill_ids(int(id), 5)
		_check(known.any(func(s: String) -> bool: return GameData.get_skill(s).has("effect")),
			"%s has a support skill by Lv.5" % GameData.species[id]["name"])
		_check(not GameData.get_skill(str(BattleRules.build_unlocked_loadout(int(id), 1)["single"][0])).has("effect"),
			"%s starts with an attack" % GameData.species[id]["name"])


# ---- 아군 ----

func _test_single_heal_picks_weakest() -> void:
	var b := _battle([5, 1, 6], [4, 4])
	b.allies[1]["mon"]["hp"] = 60
	b.allies[2]["mon"]["hp"] = 30
	b._on_skill_button_pressed("starHeal")
	_eq(_hps(b.allies), [100, 60, 65], "single heal restores 35% to the weakest ally")
	_eq(_hps(b.enemies), [100, 100], "heal does not hurt enemies")
	_check(b.phase != "skill_target", "heal needs no target tap")
	_eq(int(b.allies[0]["cds"]["starHeal"]) > 0, true, "heal goes on cooldown")
	_check(b.current_unit != b.allies[0] or float(b.allies[0]["av"]) > 0.0 or b.current_idx != 0, "heal uses the turn")
	b.free()


func _test_heal_never_revives_or_overheals() -> void:
	var b := _battle([5, 1, 6], [4])
	b.allies[1]["mon"]["hp"] = 0
	b.allies[2]["mon"]["hp"] = 90
	b._on_skill_button_pressed("starHeal")
	_eq(_hps(b.allies), [100, 0, 100], "heal skips the fainted and stops at max")
	b.free()


func _test_heal_refused_when_everyone_is_full() -> void:
	var b := _battle([5, 1], [4])
	b._on_skill_button_pressed("starHeal")
	_eq(int(b.allies[0]["cds"].get("starHeal", 0)), 0, "useless heal costs no cooldown")
	_eq(b.current_idx, 0, "useless heal keeps the turn")
	_eq(b.current_side, "ally", "useless heal keeps the side")
	b.free()


func _test_group_heal() -> void:
	var b := _battle([5, 1, 6], [4, 4])
	for a in b.allies:
		a["mon"]["hp"] = 50
	b._on_skill_button_pressed("healRain")
	_eq(_hps(b.allies), [70, 70, 70], "group heal restores 20% to everyone")
	b.free()


func _test_shield_absorbs_enemy_hit() -> void:
	var b := _battle([5, 1], [4])
	b._on_skill_button_pressed("lightVeil")
	_eq(b.allies.map(func(a: Dictionary) -> int: return int(a.get("shield", 0))), [20, 20], "shield is 20% of max hp for everyone")
	var target: Dictionary = b.allies[1]
	for i in range(30):
		var before := int(target["mon"]["hp"]) + int(target["shield"])
		var hp := int(target["mon"]["hp"])
		var shield := int(target["shield"])
		b._apply_enemy_hit(b.enemies[0], target, 20.0, "neutral")
		var lost := before - int(target["mon"]["hp"]) - int(target["shield"])
		_check(lost > 0, "hit %d takes something away" % i)
		if lost <= shield:
			_eq(int(target["mon"]["hp"]), hp, "hp is untouched while the shield holds")
		else:
			_eq(int(target["shield"]), 0, "a broken shield is gone")
			break
	b.free()


func _test_shield_does_not_stack() -> void:
	var b := _battle([5, 1], [4])
	b._on_skill_button_pressed("lightVeil")
	b.allies[1]["shield"] = 5
	_turn(b, b.allies[0])
	b._on_skill_button_pressed("lightVeil")
	_eq(int(b.allies[0]["shield"]), 20, "recasting does not add up")
	_eq(int(b.allies[1]["shield"]), 20, "recasting refills a worn shield")
	b.free()


# ---- 적군 ----

func _test_enemy_shield_absorbs_skill_and_ult() -> void:
	var b := _battle([1, 6], [4])
	b.enemies[0]["shield"] = 9999
	b._on_skill_button_pressed("tackle")
	_eq(_hps(b.enemies), [100], "enemy shield absorbs a single skill")
	b.allies[0]["mon"]["aoe"] = ["fireRing"]
	_turn(b, b.allies[0])
	b._on_skill_button_pressed("fireRing")
	_eq(_hps(b.enemies), [100], "enemy shield absorbs a group skill")
	b.party_gauge = b._gauge_max()
	b._fire_ult([0, 1])
	_eq(_hps(b.enemies), [100], "enemy shield absorbs an ultimate")
	_check(int(b.enemies[0]["shield"]) < 9999, "the shield wears down")
	b.free()


func _enemy_supporter(skills_single: Array, skills_aoe: Array) -> Control:
	var b := _battle([1, 6], [5, 4])
	b.enemies[0]["mon"]["single"] = skills_single
	b.enemies[0]["mon"]["aoe"] = skills_aoe
	return b


func _test_enemy_heals_only_when_needed() -> void:
	var b := _enemy_supporter(["tackle", "starHeal"], [])
	_turn(b, b.enemies[0])
	b._process(10.0)
	_check(_hps(b.allies) != [100, 100], "a healthy pack attacks")
	b.enemies[1]["mon"]["hp"] = 40
	for a in b.allies:
		a["mon"]["hp"] = 100
	_turn(b, b.enemies[0])
	b._process(10.0)
	_eq(_hps(b.enemies), [100, 75], "it heals a partner below half")
	_eq(_hps(b.allies), [100, 100], "healing replaces its attack")
	b.free()


func _test_enemy_shields_once() -> void:
	var b := _enemy_supporter(["tackle"], ["lightVeil"])
	_turn(b, b.enemies[0])
	b._process(10.0)
	_eq(b.enemies.map(func(e: Dictionary) -> int: return int(e.get("shield", 0))), [20, 20], "enemy supporter shields its pack")
	_turn(b, b.enemies[0])
	b._process(10.0)
	_check(_hps(b.allies) != [100, 100], "it attacks while the shield holds")
	b.free()


func _test_support_only_enemy_still_attacks() -> void:
	var b := _enemy_supporter(["starHeal"], ["healRain"])
	_turn(b, b.enemies[0])
	b._process(10.0)
	_check(_hps(b.allies) != [100, 100], "an enemy with nothing to heal falls back to tackle")
	b.free()


func _test_old_save_supporter_learns_support() -> void:
	## 예전 저장: Lv.12 이슬벌레가 옛 스킬 구성(덩굴채찍 장착)을 갖고 있다.
	var mon := BattleRules.make_mon(5, 12)
	mon["single"] = ["tackle", "leafDart", "vineSnap"]
	mon["aoe"] = ["leafStorm"]
	mon["pouch"] = ["tackle", "leafDart", "vineSnap", "leafStorm", "waterArrow"]
	BattleRules.normalize_mon(mon)
	_check(mon["single"].has("starHeal"), "an old supporter gets the heal equipped (%s)" % [mon["single"]])


# ---- 디펜스 ----

func _defense(core_ratio: float) -> Control:
	GameState.new_game()
	GameState.claim_base("gold")
	GameState.add_mon(BattleRules.make_mon(5, 12))
	var d = DefenseScene.instantiate()
	d.town_id = "gold"
	add_child(d)
	d.set_process(false)
	d.core_hp = d.core_max * core_ratio
	d.defenders[0]["mon"]["single"] = ["starHeal"]
	d.defenders[0]["mon"]["aoe"] = ["healRain"]
	return d


func _enemy_hp(d: Control) -> float:
	var total := 0.0
	for e in d.enemies:
		total += float(e["hp"])
	return total


func _test_defense_supporter_heals_core() -> void:
	var d := _defense(0.5)
	var before := _enemy_hp(d)
	d._defender_cast(d.defenders[0])
	_check(d.core_hp > d.core_max * 0.5 and d.core_hp <= d.core_max * 0.6, "a cast restores a little core hp (%s)" % d.core_hp)
	_eq(_enemy_hp(d), before, "healing the core does not hurt raiders")
	d.core_hp = d.core_max - 0.5
	d._defender_cast(d.defenders[0])
	_eq(d.core_hp, d.core_max, "core hp stops at max")
	d.core_hp = -1.0
	d._defender_cast(d.defenders[0])
	_eq(d.core_hp, -1.0, "a destroyed core cannot be rescued")
	d.free()


func _test_defense_supporter_attacks_when_core_is_full() -> void:
	var d := _defense(1.0)
	var before := _enemy_hp(d)
	d._defender_cast(d.defenders[0])
	_check(_enemy_hp(d) < before, "with a full core it attacks instead")
	d.free()


# ---- 화면 ----

func _test_button_text() -> void:
	var b := _battle([5, 1], [4])
	for c in [["starHeal", "동료 · 회복 35% · READY"], ["healRain", "전체 · 회복 20% · READY"], ["lightVeil", "전체 · 보호 20% · READY"], ["tackle", "단일 · 위력 26 · READY"]]:
		var btn: Button = b._make_skill_button(c[0], b.allies[0])
		_eq((btn.get_node("Sub") as Label).text, c[1], "%s button text" % c[0])
		btn.free()
	b.allies[1]["shield"] = 20
	var card: Node = b._make_ally_card(1)
	_check(card.find_children("*", "Label", true, false).any(func(n: Node) -> bool: return (n as Label).text == "보호 20"), "ally card shows the shield")
	card.free()
	b.free()
