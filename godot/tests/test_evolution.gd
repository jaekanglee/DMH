extends Node
## 진화 규칙과 구역별 출현표 테스트.
## 실행: godot --headless --path godot res://tests/test_evolution.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const WorldMap := preload("res://scripts/world/world_map.gd")
const BattleScene := preload("res://scenes/battle/Battle.tscn")
const WorldPacked := preload("res://scenes/world/World.tscn")
const DetailPanel := preload("res://scripts/ui/monster_detail_panel.gd")
const SAVE_PATH := "user://save.json"
const NOW := 1_000_000

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_evolution_data()
	_test_level_requirement()
	_test_evolve_keeps_identity()
	_test_evolve_skills_survive_save()
	_test_fainted_stays_fainted()
	_test_evolve_settles_garden_first()
	_test_spawn_data()
	_test_every_species_obtainable()
	_test_battle_uses_zone_table()
	_test_world_sends_zone()
	_test_detail_panel_button()
	_test_party_card_pill()
	_test_win_message()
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


func _setup(ids: Array, level: int) -> void:
	GameState.new_game()
	GameState.claim_base("gold")
	for id in ids:
		GameState.add_mon(BattleRules.make_mon(int(id), level))


func _button_starting(root: Node, prefix: String) -> Button:
	for node in root.find_children("*", "Button", true, false):
		if (node as Button).visible and (node as Button).text.begins_with(prefix):
			return node
	return null


func _has_label(root: Node, text: String) -> bool:
	return root.find_children("*", "Label", true, false).any(func(n: Node) -> bool: return (n as Label).text == text)


# ---- 진화 ----

func _test_evolution_data() -> void:
	_check(not GameData.evolutions.is_empty(), "evolutions.json is loaded")
	for id in GameData.evolutions:
		var evo: Dictionary = GameData.evolutions[id]
		_check(not GameData.get_species(int(id)).is_empty(), "evolution source %s exists" % id)
		_check(not GameData.get_species(int(evo["to"])).is_empty(), "evolution target of %s exists" % id)
		_check(int(evo["level"]) > 1 and int(evo["level"]) <= BattleRules.MAX_LEVEL, "evolution level of %s is reachable" % id)
		var seen := [int(id)]
		var cur := str(int(evo["to"]))
		while GameData.evolutions.has(cur) and not seen.has(int(cur)):
			seen.append(int(cur))
			cur = str(int(GameData.evolutions[cur]["to"]))
		_check(not seen.has(int(cur)), "evolution line of %s has no loop" % id)


func _test_level_requirement() -> void:
	_setup([1, 1, 10], 9)
	GameState.party[1] = BattleRules.make_mon(1, 10)
	_check(not BattleRules.can_evolve(GameState.party[0]), "Lv.9 불여우 cannot evolve")
	_check(BattleRules.can_evolve(GameState.party[1]), "Lv.10 불여우 can evolve")
	_check(not BattleRules.can_evolve(GameState.party[2]), "a species without evolution cannot evolve")
	_check(GameState.evolve_mon(0) != "", "evolving too early is rejected")
	_eq(GameState.party[0]["speciesId"], 1, "rejected evolution changes nothing")
	_check(GameState.evolve_mon(99) != "", "bad index is rejected")


func _test_evolve_keeps_identity() -> void:
	_setup([1], 12)
	var mon: Dictionary = GameState.party[0]
	mon["trust"] = 30
	mon["exp"] = 17
	mon["harness"]["head"] = BattleRules.roll_harness("head", "B", "테스트")
	BattleRules.sync_mon_stats(mon, true)
	var before := mon.duplicate(true)
	_eq(GameState.evolve_mon(0), "", "evolution succeeds")
	_eq(mon["speciesId"], 8, "불여우 becomes 호박여우")
	_eq(mon["name"], "호박여우", "name follows the new species")
	for key in ["uid", "level", "exp", "trust", "iv", "harness"]:
		_eq(mon[key], before[key], "evolution keeps %s" % key)
	_check(int(mon["atk"]) > int(before["atk"]), "attack goes up")
	_eq(mon["hp"], mon["maxHp"], "a healthy mon stays at full hp")
	_check(GameState.dex["caught"].has("8") and GameState.dex["seen"].has("8"), "dex records the new species")


func _test_evolve_skills_survive_save() -> void:
	_setup([1], 12)
	GameState.evolve_mon(0)
	var mon: Dictionary = GameState.party[0]
	var allowed := BattleRules.unlocked_skill_ids(8, 12)
	for sid in mon["single"] + mon["aoe"]:
		_check(allowed.has(sid), "equipped %s belongs to the new species" % sid)
	for sid in allowed:
		_check(mon["pouch"].has(sid) and mon["ppMap"].has(sid), "%s is learned" % sid)
	var before := mon.duplicate(true)
	GameState.load_game()
	for key in ["speciesId", "single", "aoe", "pouch", "maxHp"]:
		_eq(GameState.party[0][key], before[key], "%s survives save/load" % key)


func _test_fainted_stays_fainted() -> void:
	_setup([1], 12)
	GameState.party[0]["hp"] = 0
	GameState.evolve_mon(0)
	_eq(GameState.party[0]["hp"], 0, "evolution does not revive")


func _test_evolve_settles_garden_first() -> void:
	## 이슬벌레(풀) → 반딧불이(전기)는 나무밭 적성을 잃는다. 진화 전 생산은 옛 적성으로 정산한다.
	_setup([5, 4], 7)
	GameState.assign_job(0, "wood", NOW)
	var expected := GameState.garden.duplicate(true)
	GameState.GardenRules.tick(expected, GameState.party, NOW + 600)
	_eq(GameState.evolve_mon(0, NOW + 600), "", "a working mon can evolve")
	_eq(GameState.garden["stock"], expected["stock"], "earlier work counts with the old aptitude")
	_eq(GameState.party[0]["job"], "wood", "it keeps its job")


# ---- 구역별 출현표 ----

func _encounter_zones() -> Dictionary:
	var out := {}
	var rows := WorldMap.rows()
	for y in range(rows.size()):
		for x in range(rows[y].length()):
			if WorldMap.is_encounter_tile(rows[y][x]):
				out[str(WorldMap.zone_info(x, y)["name"])] = true
	return out


func _test_spawn_data() -> void:
	var zones := _encounter_zones()
	for zone in zones:
		_check(GameData.spawns.has(zone), "%s has a spawn table" % zone)
	for zone in GameData.spawns:
		var table: Dictionary = GameData.spawns[zone]
		_check(zones.has(zone), "%s is a real encounter zone" % zone)
		_check(not table["pool"].is_empty(), "%s pool is not empty" % zone)
		_check(int(table["min"]) >= 1 and int(table["min"]) <= int(table["max"]), "%s level range is valid" % zone)
		for id in table["pool"]:
			_check(not GameData.get_species(int(id)).is_empty(), "%s species %s exists" % [zone, id])


func _test_every_species_obtainable() -> void:
	var got := {}
	for zone in GameData.spawns:
		for id in GameData.spawns[zone]["pool"]:
			got[str(int(id))] = true
	for id in GameData.evolutions:
		got[str(int(GameData.evolutions[id]["to"]))] = true
	for id in GameData.species:
		_check(got.has(id), "%s can be obtained outside the starter choice" % GameData.species[id]["name"])


func _test_battle_uses_zone_table() -> void:
	for zone in GameData.spawns:
		var table: Dictionary = GameData.spawns[zone]
		var pool: Array = table["pool"].map(func(v: Variant) -> int: return int(v))
		var ok := true
		for i in range(6):
			_setup([1, 2, 3, 4], 5)
			var b = BattleScene.instantiate()
			b.zone = zone
			add_child(b)
			for e in b.enemies:
				var lv := int(e["mon"]["level"])
				ok = ok and pool.has(int(e["mon"]["speciesId"])) and lv >= int(table["min"]) and lv <= int(table["max"])
			b.free()
		_check(ok, "%s battles follow its table" % zone)


func _test_world_sends_zone() -> void:
	_setup([1], 5)
	GameState.tx = 20
	GameState.ty = 40
	var w = WorldPacked.instantiate()
	add_child(w)
	var zones: Array = []
	w.battle_requested.connect(func(z: String) -> void: zones.append(z))
	GameState.tx = 20
	GameState.ty = 40
	w._begin_encounter()
	_eq(zones, ["솔빛 숲길"], "world tells the battle which zone it is in")
	w.free()


# ---- 화면 ----

func _test_detail_panel_button() -> void:
	_setup([1, 1, 10], 12)
	GameState.party[1] = BattleRules.make_mon(1, 4)
	var p = DetailPanel.new()
	add_child(p)
	p.set_party_index(1)
	var locked := _button_starting(p, "Lv.10 진화")
	_check(locked != null and locked.disabled, "a low level mon shows the required level")
	p.set_party_index(2)
	_check(_button_starting(p, "진화") == null and _button_starting(p, "Lv.10") == null, "no button without an evolution")
	p.set_party_index(0)
	var btn := _button_starting(p, "진화하기")
	_check(btn != null and not btn.disabled, "an eligible mon shows the button")
	if btn != null:
		btn.pressed.emit()
		_eq(GameState.party[0]["speciesId"], 1, "the first tap only asks")
		_check(btn.text.contains("호박여우"), "the confirmation names the result")
		p.set_party_index(1)
		p.set_party_index(0)
		_eq(btn.text, "진화하기", "switching mons cancels the confirmation")
		btn.pressed.emit()
		btn.pressed.emit()
		_eq(GameState.party[0]["speciesId"], 8, "the second tap evolves")
	p.free()


func _test_party_card_pill() -> void:
	_setup([1, 1], 12)
	GameState.party[1] = BattleRules.make_mon(1, 4)
	var w = WorldPacked.instantiate()
	add_child(w)
	var ready_card: Node = w._make_party_card(0, "detail", "")
	var early_card: Node = w._make_party_card(1, "detail", "")
	_check(_has_label(ready_card, "진화 가능"), "party list marks an eligible mon")
	_check(not _has_label(early_card, "진화 가능"), "party list does not mark others")
	ready_card.free()
	early_card.free()
	w.free()


func _test_win_message() -> void:
	for level in [9, 10]:
		_setup([1], level)
		GameState.party[0]["exp"] = int(GameState.party[0]["nextExp"]) - 1
		var b = BattleScene.instantiate()
		b.zone = "금빛마을"
		add_child(b)
		b._begin_combat_phase()
		b._win_wild_battle()
		## Lv.9 → 10은 이번에 조건을 채웠고, Lv.10은 이미 채운 상태라 다시 알리지 않는다.
		_eq(b.msg_text.contains("불여우 진화 가능!"), level == 9, "win message at Lv.%d" % level)
		b.free()
