extends Node
## 정원 규칙 테스트 — 생산·배정·제작·저장, 작업 중인 도트몬의 출전 제외, 방어 실패 시 자원 손실.
## 실행: godot --headless --path godot res://tests/test_garden.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const GardenRules := preload("res://scripts/garden/garden_rules.gd")
const BattleScene := preload("res://scenes/battle/Battle.tscn")
const DefenseScene := preload("res://scenes/defense/Defense.tscn")
const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const SAVE_PATH := "user://save.json"
const NOW := 1_000_000

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_unit_seconds()
	_test_production_and_aptitude()
	_test_storage_cap()
	_test_smelter_needs_ore()
	_test_smelter_does_not_block_first_craft()
	_test_offline_tick()
	_test_assignment_rules()
	_test_assignment_settles_first()
	_test_craft()
	_test_save_roundtrip_and_old_save()
	_test_corrupt_save()
	_test_workers_skip_battle()
	_test_workers_skip_defense()
	_test_workers_do_not_count_as_fighters_in_world()
	_test_defense_loss_costs_resources()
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


func _eq(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (expected %s, got %s)" % [label, expected, actual])


func _setup(ids: Array, level: int = 1) -> void:
	GameState.new_game()
	GameState.claim_base("gold")
	for id in ids:
		GameState.add_mon(BattleRules.make_mon(int(id), level))
	GameState.garden["last_tick"] = NOW


func _stock(id: String) -> int:
	return int(GameState.garden["stock"][id])


# 종: 1 불여우(불) · 4 먼지쥐(무) · 5 이슬벌레(풀) · 6 조약돌이(땅)

func _test_unit_seconds() -> void:
	_setup([6, 4])
	_eq(GardenRules.unit_seconds(GameState.party[0], "mine"), 30.0, "speed: matching element is 2x")
	_eq(GardenRules.unit_seconds(GameState.party[1], "mine"), 60.0, "speed: other elements work at 1x")
	GameState.party[1]["level"] = 26
	_eq(GardenRules.unit_seconds(GameState.party[1], "mine"), 40.0, "speed: Lv.26 is 1.5x")


func _test_production_and_aptitude() -> void:
	_setup([1, 6, 4, 5])
	_eq(GameState.assign_job(1, "mine", NOW), "", "produce: assign miner")
	_eq(GameState.assign_job(2, "mine", NOW), "", "produce: assign second miner")
	_eq(GameState.assign_job(3, "wood", NOW), "", "produce: assign woodcutter")
	GameState.tick_garden(NOW + 600)
	_eq(_stock("ore"), 30, "produce: 2x + 1x miners make 30 ore in 10 min")
	_eq(_stock("wood"), 20, "produce: matching woodcutter makes 20 wood in 10 min")


func _test_storage_cap() -> void:
	_setup([1, 6])
	GameState.assign_job(1, "mine", NOW)
	GameState.garden["stock"]["ore"] = 199
	GameState.tick_garden(NOW + 600)
	_eq(_stock("ore"), 200, "cap: storage stops at 200")


func _test_smelter_needs_ore() -> void:
	var keep := int(GardenRules.recipe("C")["materials"]["ore"])
	_setup([4, 1])
	GameState.assign_job(1, "smelt", NOW)
	GameState.garden["stock"]["ore"] = keep + 5
	GameState.tick_garden(NOW + 600)
	_eq(_stock("ingot"), 2, "smelt: 5 spare ore makes 2 ingots")
	_eq(_stock("ore"), keep + 1, "smelt: ore for a C craft is kept")


func _test_smelter_does_not_block_first_craft() -> void:
	## 시설 3곳을 다 채워도 C등급 재료가 모여야 한다.
	_setup([4, 4, 4, 1])
	GameState.assign_job(1, "wood", NOW)
	GameState.assign_job(2, "mine", NOW)
	GameState.assign_job(3, "smelt", NOW)
	GameState.tick_garden(NOW + 900)
	_eq(GameState.craft_harness("head", "C"), "", "smelt: a full garden can still craft C")


func _test_offline_tick() -> void:
	_setup([4, 5])
	GameState.assign_job(1, "wood", NOW)
	GameState.garden["last_tick"] = NOW
	var capped: Dictionary = GardenRules.new_garden()
	GardenRules.advance(capped, GameState.party, 4 * 3600)
	GameState.tick_garden(NOW + 100 * 3600)
	_eq(_stock("wood"), int(capped["stock"]["wood"]), "offline: capped at 4 hours")
	_setup([4, 5])
	GameState.assign_job(1, "wood", NOW)
	GameState.tick_garden(NOW - 5000)
	_eq(_stock("wood"), 0, "offline: clock moved back gives nothing")
	GameState.tick_garden(NOW - 5000 + 60)
	_eq(_stock("wood"), 2, "offline: production resumes from the new clock")
	_setup([4, 5])
	GameState.garden["last_tick"] = 0
	GameState.party[1]["job"] = "wood"
	GameState.tick_garden(NOW)
	_eq(_stock("wood"), 0, "offline: very first tick gives nothing")


func _test_assignment_rules() -> void:
	_setup([6, 6, 6, 4])
	_check(GameState.assign_job(0, "nope", NOW) != "", "assign: unknown facility refused")
	_check(GameState.assign_job(9, "mine", NOW) != "", "assign: bad index refused")
	GameState.party[0]["hp"] = 0
	_check(GameState.assign_job(0, "mine", NOW) != "", "assign: fainted mon refused")
	_eq(GameState.assign_job(1, "mine", NOW), "", "assign: first seat")
	_eq(GameState.assign_job(2, "mine", NOW), "", "assign: second seat")
	_eq(GameState.assign_job(2, "mine", NOW), "", "assign: same job again is harmless")
	_check(GameState.assign_job(3, "wood", NOW) != "", "assign: last available fighter refused")
	GameState.party[0]["hp"] = 10
	_check(GameState.assign_job(3, "mine", NOW) != "", "assign: full facility refused")
	_eq(GameState.assign_job(1, "", NOW), "", "assign: can unassign")
	_check(BattleRules.can_fight(GameState.party[1]), "assign: unassigned mon can fight again")
	_check(not BattleRules.can_fight(GameState.party[2]), "assign: worker cannot fight")
	GameState.bases = {}
	_check(GameState.assign_job(3, "wood", NOW) != "", "assign: garden locked without a base")


func _test_assignment_settles_first() -> void:
	_setup([4, 5])
	GameState.assign_job(1, "wood", NOW + 600)
	_eq(_stock("wood"), 0, "settle: time before assignment is not credited")
	GameState.assign_job(1, "", NOW + 660)
	_eq(_stock("wood"), 2, "settle: work before unassigning is kept")


func _test_craft() -> void:
	_setup([1])
	GameState.gold = 300
	GameState.garden["stock"] = {"ore": 0, "wood": 25, "ingot": 6}
	_check(GameState.craft_harness("head", "A") != "", "craft: missing materials refused")
	_check(GameState.craft_harness("head", "S") != "", "craft: S grade is not craftable")
	_check(GameState.craft_harness("tail", "B") != "", "craft: unknown slot refused")
	_eq(GameState.gold, 300, "craft: refusal costs nothing")
	_eq(GameState.craft_harness("head", "B"), "", "craft: B head succeeds")
	_eq(GameState.gold, 0, "craft: gold paid")
	_eq(_stock("wood"), 5, "craft: wood paid")
	_eq(_stock("ingot"), 0, "craft: ingots paid")
	_eq(str(GameState.harness_bag[0]["slot"]) + str(GameState.harness_bag[0]["grade"]), "headB", "craft: chosen slot and grade")
	GameState.garden["stock"] = {"ore": 10, "wood": 10, "ingot": 0}
	_check(GameState.craft_harness("head", "C") != "", "craft: not enough gold refused")
	_eq(_stock("wood"), 10, "craft: no gold keeps materials")
	GameState.gold = 100
	while GameState.harness_bag.size() < GameState.MAX_HARNESS_BAG:
		GameState.add_harness({"slot": "head", "grade": "C"})
	_check(GameState.craft_harness("head", "C") != "", "craft: full bag refused instead of dropping an item")


func _test_save_roundtrip_and_old_save() -> void:
	_setup([4, 5])
	GameState.assign_job(1, "wood", NOW)
	GameState.tick_garden(NOW + 45)
	var raw: Dictionary = JSON.parse_string(JSON.stringify(GameState.to_dict()))
	GameState.new_game()
	_eq(_stock("wood"), 0, "save: new game clears the garden")
	GameState.from_dict(raw)
	_eq(_stock("wood"), 1, "save: stock restored")
	_eq(str(GameState.party[1].get("job", "")), "wood", "save: job restored")
	GameState.tick_garden(NOW + 60)
	_eq(_stock("wood"), 2, "save: partial progress restored")
	raw.erase("garden")
	for m in raw["party"]:
		m.erase("job")
	GameState.from_dict(raw)
	_eq(_stock("wood"), 0, "old save: opens with an empty garden")
	_check(BattleRules.can_fight(GameState.party[1]), "old save: everyone can fight")


func _test_corrupt_save() -> void:
	_setup([4, 5])
	var raw := GameState.to_dict().duplicate(true)
	raw["garden"] = {"stock": {"ore": -5, "wood": 9999, "ingot": "x"}, "progress": 3}
	raw["party"][1]["job"] = "removed_facility"
	GameState.from_dict(raw)
	_eq([_stock("ore"), _stock("wood"), _stock("ingot")], [0, 200, 0], "corrupt save: stock clamped")
	_check(BattleRules.can_fight(GameState.party[1]), "corrupt save: unknown job cleared")


func _test_workers_skip_battle() -> void:
	_setup([4, 5, 6], 5)
	GameState.assign_job(1, "wood", NOW)
	var b = BattleScene.instantiate()
	add_child(b)
	_eq(b.picked_idxs.size(), 2, "battle: auto formation skips the worker")
	_check(not b.picked_idxs.has(1), "battle: worker not picked")
	b._toggle_pick(1)
	_check(not b.picked_idxs.has(1), "battle: worker cannot be tapped in")
	b.free()
	_setup([4, 5, 5, 6, 6], 5)
	for pair in [[1, "wood"], [2, "wood"], [3, "mine"], [4, "mine"]]:
		GameState.assign_job(pair[0], pair[1], NOW)
	var biggest := 0
	for i in range(40):
		var b2 = BattleScene.instantiate()
		add_child(b2)
		biggest = maxi(biggest, b2.enemies.size())
		b2.free()
	_eq(biggest, 2, "battle: pack size counts only available fighters")


func _test_workers_skip_defense() -> void:
	_setup([4, 5, 6], 5)
	GameState.assign_job(1, "wood", NOW)
	var d = DefenseScene.instantiate()
	add_child(d)
	d.set_process(false)
	_eq(d.defenders.size(), 2, "defense: worker is not deployed")
	d.free()


func _test_workers_do_not_count_as_fighters_in_world() -> void:
	_setup([4, 5], 5)
	GameState.assign_job(1, "wood", NOW)
	GameState.party[0]["hp"] = 0
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	var events: Array = []
	w.defense_requested.connect(func(_zone: String) -> void: events.append(1))
	w.battle_requested.connect(func(_zone: String) -> void: events.append(2))
	add_child(w)
	w._start_defense_from_panel("gold")
	_eq(events, [], "world: only a worker is standing, defense refused")
	w._begin_encounter()
	_eq(events, [], "world: only a worker is standing, no wild battle")
	_check(int(GameState.party[0]["hp"]) > 0, "world: party recovers instead")
	w.free()


func _test_defense_loss_costs_resources() -> void:
	_setup([4], 5)
	GameState.garden["stock"] = {"ore": 100, "wood": 9, "ingot": 0}
	var d = DefenseScene.instantiate()
	add_child(d)
	d.set_process(false)
	var got := {}
	d.defense_finished.connect(func(r: Dictionary) -> void: got.merge(r))
	d._finish_lose()
	_eq([_stock("ore"), _stock("wood"), _stock("ingot")], [80, 8, 0], "defense loss: takes 20% of each resource")
	_check("광석 -20" in "\n".join(got["lines"]), "defense loss: tells the player what was lost")
	d.free()
