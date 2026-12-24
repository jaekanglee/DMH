extends Node
## 구역 보스 테스트 — 배치·도전·보상·휴식·포획 금지.
## 실행: godot --headless --path godot res://tests/test_boss.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const WorldMap := preload("res://scripts/world/world_map.gd")
const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const BattlePacked := preload("res://scenes/battle/Battle.tscn")
const MainPacked := preload("res://scenes/Main.tscn")
const SAVE_PATH := "user://save.json"
const NOW := 1_000_000

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_placement()
	_test_rest_time()
	_test_battle_setup()
	_test_old_save_dex()
	_test_win_reward()
	_test_lose_and_flee_give_nothing()
	_test_rematch()
	_test_rematch_battle()
	_test_rematch_save()
	_test_world_challenge()
	_test_main_starts_boss_battle()
	if had_save:
		FileAccess.open(SAVE_PATH, FileAccess.WRITE).store_string(save_text)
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


func _setup(level: int = 12) -> void:
	GameState.new_game()
	GameState.started = true
	for id in [1, 6, 4, 5, 10]:
		GameState.add_mon(BattleRules.make_mon(id, level))


func _battle(boss_id: String) -> Control:
	var b = BattlePacked.instantiate()
	b.boss_id = boss_id
	add_child(b)
	return b


func _test_placement() -> void:
	var rows := WorldMap.rows()
	var reach := WorldMap.gold_bfs()
	for id in GameData.bosses:
		var boss: Dictionary = GameData.bosses[id]
		var x := int(boss["tile"][0])
		var y := int(boss["tile"][1])
		_check(WorldMap.is_solid(WorldMap.tile_at(rows, x, y)), "%s: cannot be walked through" % id)
		_check(str(WorldMap.zone_info(x, y)["name"]) == boss["zone"], "%s: stands in its zone" % id)
		_check([[1, 0], [-1, 0], [0, 1], [0, -1]].any(func(d: Array) -> bool:
			return reach.has(WorldMap.tile_key(x + d[0], y + d[1]))), "%s: can be reached on foot" % id)
		_check(int(boss["level"]) > int(GameData.spawns[boss["zone"]]["max"]), "%s: stronger than the wilds" % id)


func _test_rest_time() -> void:
	_setup()
	_check(GameState.boss_rest_left("harbor", NOW) == 0, "rest: ready at first")
	GameState.bosses["harbor"] = NOW
	_check(GameState.boss_rest_left("harbor", NOW + 60) == 1740, "rest: counts down")
	_check(GameState.boss_rest_left("harbor", NOW + 1800) == 0, "rest: comes back")
	_check(GameState.boss_rest_left("harbor", NOW - 500) == 1800, "rest: clock moved back does not exceed the full rest")
	_check(GameState.boss_rest_left("pass", NOW) == 0, "rest: others are not affected")
	GameState.from_dict(JSON.parse_string(JSON.stringify(GameState.to_dict())))
	_check(GameState.boss_rest_left("harbor", NOW + 60) == 1740, "rest: saved")
	GameState.from_dict({})
	_check(GameState.bosses.is_empty(), "rest: old save")


func _test_battle_setup() -> void:
	_setup()
	var data: Dictionary = GameData.bosses["harbor"]
	var b := _battle("harbor")
	_check(b.enemies.size() == 1 + data["minions"].size(), "battle: boss and minions")
	var boss: Dictionary = b.enemies[0]["mon"]
	_check(boss["name"] == data["name"] and int(boss["level"]) == int(data["level"]), "battle: boss identity")
	var plain := BattleRules.make_mon(int(data["species"]), int(data["level"]))
	_check(int(boss["maxHp"]) > int(plain["maxHp"]) * 2 and boss["hp"] == boss["maxHp"], "battle: boss hp")
	_check(b.enemies[0]["view"].sprite_scale > b.enemies[1]["view"].sprite_scale * 1.3, "battle: boss looks bigger")
	b._begin_combat_phase()
	b.current_side = "ally"
	b.turn_side = "player"
	b.current_idx = 0
	b.phase = "combat"
	b._on_ball_button_pressed()
	_check(b.phase == "combat", "battle: bosses cannot be caught")
	b.free()


func _test_old_save_dex() -> void:
	_setup()
	GameState.dex = {}
	var b := _battle("harbor")
	_check(GameState.dex_state(2) == "seen", "battle: works with a save that has no dex")
	b.free()


func _test_win_reward() -> void:
	for id in GameData.bosses:
		_setup()
		var b := _battle(id)
		b._begin_combat_phase()
		for e in b.enemies:
			e["mon"]["hp"] = 0
		b._check_battle_outcome()
		_check(GameState.harness_bag.size() == 1 and GameState.harness_bag[0]["grade"] == GameData.bosses[id]["grade"], "%s: guaranteed gear" % id)
		_check(GameState.gold >= GameState.START_GOLD + int(GameData.bosses[id]["gold"]), "%s: bonus gold" % id)
		_check(GameState.boss_rest_left(id) > 1700, "%s: rests after losing" % id)
		_check(str(GameData.bosses[id]["name"]) in b.msg_text and "하네스" in b.msg_text, "%s: result message" % id)
		b.free()


func _test_lose_and_flee_give_nothing() -> void:
	for flee in [true, false]:
		_setup()
		var b := _battle("harbor")
		b._begin_combat_phase()
		if flee:
			b._flee()
		else:
			for a in b.allies:
				a["mon"]["hp"] = 0
			b._check_battle_outcome()
		_check(GameState.harness_bag.is_empty() and GameState.boss_rest_left("harbor") == 0, "no reward without a win (flee=%s)" % flee)
		b.free()


func _test_rematch() -> void:
	for id in GameData.bosses:
		_setup()
		var base: Dictionary = GameData.bosses[id]
		var first: Dictionary = GameState.boss_now(id)
		_check(["level", "minionLevel", "gold", "grade"].all(func(k: String) -> bool: return first[k] == base[k]) and first["gearBonus"] == 0.0, "%s: first fight is unchanged" % id)
		var last := first
		for wins in range(1, 60):
			GameState.boss_wins[id] = wins
			var now: Dictionary = GameState.boss_now(id)
			_check(int(now["level"]) >= int(last["level"]) and int(now["gold"]) >= int(last["gold"]) and now["gearBonus"] >= last["gearBonus"], "%s: never gets worse (%d)" % [id, wins])
			last = now
		_check(int(last["level"]) == BattleRules.MAX_LEVEL and int(last["minionLevel"]) < BattleRules.MAX_LEVEL, "%s: stops at the top level" % id)
		_check(last["grade"] == "S", "%s: S gear later on" % id)
		_check(int(base["level"]) < 20 and int(GameData.bosses[id]["gold"]) == int(base["gold"]), "%s: data is not touched" % id)


func _test_rematch_battle() -> void:
	_setup()
	GameState.boss_wins["harbor"] = 4
	var now: Dictionary = GameState.boss_now("harbor")
	var b := _battle("harbor")
	_check(int(b.enemies[0]["mon"]["level"]) == int(now["level"]) and int(b.enemies[1]["mon"]["level"]) == int(now["minionLevel"]), "rematch: stronger enemies")
	b._begin_combat_phase()
	for e in b.enemies:
		e["mon"]["hp"] = 0
	b._check_battle_outcome()
	_check(GameState.boss_wins["harbor"] == 5, "rematch: win counted")
	_check(GameState.gold >= GameState.START_GOLD + int(now["gold"]), "rematch: more gold")
	_check(GameState.harness_bag[0]["grade"] == "S", "rematch: better gear")
	_check("Lv.%d" % int(GameState.boss_now("harbor")["level"]) in b.msg_text, "rematch: tells the next level")
	b.free()
	seed(3)
	var plain := 0
	var strong := 0
	for i in range(200):
		plain += int(BattleRules.roll_harness("body", "S", "x")["hp"])
		strong += int(BattleRules.roll_harness("body", "S", "x", 0.5)["hp"])
	_check(absf(float(strong) / float(plain) - 1.5) < 0.05, "rematch: gear bonus raises stats")


func _test_rematch_save() -> void:
	_setup()
	GameState.boss_wins["pass"] = 3
	GameState.from_dict(JSON.parse_string(JSON.stringify(GameState.to_dict())))
	_check(GameState.boss_wins == {"pass": 3}, "rematch: saved")
	GameState.from_dict({"bosses": {"harbor": NOW}})
	_check(GameState.boss_wins == {"harbor": 1}, "rematch: old save counts beaten bosses once")
	GameState.new_game()
	_check(GameState.boss_wins.is_empty(), "rematch: new game")


func _text(node: Node) -> String:
	var out := ""
	for l in node.find_children("*", "Label", true, false):
		out += l.text + "\n"
	return out


func _test_world_challenge() -> void:
	_setup()
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	var asked: Array = []
	w.boss_requested.connect(func(id: String) -> void: asked.append(id))
	add_child(w)
	_check(w.find_children("Boss_*", "", true, false).size() == GameData.bosses.size(), "world: bosses are visible")
	var tile: Array = GameData.bosses["harbor"]["tile"]
	w.interact_at(int(tile[0]), int(tile[1]))
	_check("파도 대왕" in _text(w._overlay) and "Lv.12" in _text(w._overlay), "world: challenge window")
	w._close_overlay()
	GameState.boss_wins["harbor"] = 2
	w.interact_at(int(tile[0]), int(tile[1]))
	var text := _text(w._overlay)
	_check("Lv.%d" % int(GameState.boss_now("harbor")["level"]) in text and "2번" in text, "world: rematch window")
	w._challenge_boss("harbor")
	_check(asked == ["harbor"], "world: challenge starts the battle")
	w.free()
	GameState.bosses["harbor"] = int(Time.get_unix_time_from_system())
	w = WorldPacked.instantiate()
	add_child(w)
	w.interact_at(int(tile[0]), int(tile[1]))
	_check(w._overlay == null and w._dialog_open and "분" in w._dialog_label.text, "world: resting boss tells the time")
	w._advance_dialog()
	GameState.bosses.clear()
	for m in GameState.party:
		m["hp"] = 0
	asked.clear()
	w.boss_requested.connect(func(id: String) -> void: asked.append(id))
	w._challenge_boss("harbor")
	_check(asked.is_empty(), "world: fainted party cannot challenge")
	w.free()


func _test_main_starts_boss_battle() -> void:
	_setup()
	var main = MainPacked.instantiate()
	add_child(main)
	main._current_scene.boss_requested.emit("pass")
	_check(main._current_scene.boss_id == "pass", "main: opens the boss battle")
	main.free()
