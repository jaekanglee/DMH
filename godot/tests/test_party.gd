extends Node
## 파티 정리 테스트 — 놓아주기·잠금·맨 앞으로·정렬.
## 실행: godot --headless --path godot res://tests/test_party.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const SAVE_PATH := "user://save.json"

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_release()
	_test_release_refused()
	_test_release_keeps_garden_output()
	_test_lock()
	_test_move_to_front()
	_test_detail_buttons()
	await _test_list()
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


func _setup(mons: Array) -> void:
	## mons: [종 id, 레벨] 목록
	GameState.new_game()
	GameState.started = true
	GameState.claim_base("gold")
	for m in mons:
		GameState.add_mon(BattleRules.make_mon(m[0], m[1]))


func _ids() -> Array:
	return GameState.party.map(func(m: Dictionary) -> int: return int(m["speciesId"]))


func _reload() -> void:
	GameState.new_game()
	GameState.load_game()


func _test_release() -> void:
	_setup([[1, 5], [4, 9], [6, 3]])
	GameState.add_harness(BattleRules.roll_harness("head", "B", "정원"))
	GameState.equip_harness(1, "head", 0)
	var item: Dictionary = GameState.party[1]["harness"]["head"]
	var gold := GameState.gold
	_check(GameState.release_mon(1) == "", "release: ok")
	_check(_ids() == [1, 6], "release: only that one leaves")
	_check(GameState.gold == gold + 9 * GameState.RELEASE_GOLD_PER_LEVEL, "release: gold by level")
	_check(GameState.harness_bag == [item], "release: gear returns to the bag")
	_check(9 * GameState.RELEASE_GOLD_PER_LEVEL < 100, "release: worth less than a ball")
	_reload()
	_check(_ids() == [1, 6] and GameState.harness_bag.size() == 1, "release: saved")


func _test_release_refused() -> void:
	_setup([[1, 5]])
	_check(GameState.release_mon(0) != "" and GameState.party.size() == 1, "refuse: last one")
	_check(GameState.release_mon(7) != "" and GameState.release_mon(-1) != "", "refuse: bad index")
	_setup([[1, 5], [4, 5]])
	GameState.assign_job(1, "wood")
	_check(GameState.release_mon(0) != "" and GameState.party.size() == 2, "refuse: only fighter left")
	_check(GameState.release_mon(1) == "", "release: a worker can leave")
	_setup([[1, 5], [4, 5]])
	GameState.party[0]["hp"] = 0
	_check(GameState.release_mon(1) != "", "refuse: only a fainted one would stay")
	_setup([[1, 5], [4, 5]])
	GameState.party[1]["harness"]["head"] = BattleRules.roll_harness("head", "C", "정원")
	for i in range(GameState.MAX_HARNESS_BAG):
		GameState.add_harness(BattleRules.roll_harness("body", "C", "정원"))
	_check(GameState.release_mon(1) != "" and GameState.party.size() == 2, "refuse: no room for its gear")


func _test_release_keeps_garden_output() -> void:
	_setup([[1, 5], [4, 5]])
	GameState.tick_garden(1000)
	GameState.assign_job(1, "wood", 1000)
	GameState.release_mon(1, 1000 + 3600)
	_check(int(GameState.garden["stock"]["wood"]) > 0, "release: work done so far is kept")


func _test_lock() -> void:
	_setup([[1, 5], [4, 5], [6, 5]])
	_check(not GameState.is_locked(GameState.party[1]), "lock: plain ones start open")
	GameState.party[2]["rare"] = true
	_check(GameState.is_locked(GameState.party[2]), "lock: rare ones start locked")
	GameState.toggle_lock(1)
	GameState.toggle_lock(2)
	_check(GameState.release_mon(1) != "" and GameState.party.size() == 3, "lock: cannot be released")
	_reload()
	_check(GameState.is_locked(GameState.party[1]) and not GameState.is_locked(GameState.party[2]), "lock: saved both ways")
	_check(GameState.release_mon(2) == "", "lock: an unlocked rare one can leave")


func _test_move_to_front() -> void:
	_setup([[1, 5], [4, 5], [6, 5]])
	GameState.move_to_front(2)
	_check(_ids() == [6, 1, 4], "front: others keep their order")
	GameState.party[0]["hp"] = 1
	GameState.use_bag_item_on_lead("potion")
	_check(int(GameState.party[0]["hp"]) > 1, "front: potion goes to the new lead")
	_reload()
	_check(_ids() == [6, 1, 4], "front: saved")


func _world() -> Node:
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	add_child(w)
	return w


func _test_detail_buttons() -> void:
	_setup([[1, 5], [4, 5], [6, 5]])
	var w := _world()
	w._open_monster_detail(1)
	var p = w._overlay
	p._release_btn.pressed.emit()
	_check(GameState.party.size() == 3 and p._release_yes.is_visible_in_tree(), "detail: asks first")
	p._release_no.pressed.emit()
	_check(GameState.party.size() == 3 and not p._release_yes.is_visible_in_tree(), "detail: cancel")
	p._lock_btn.pressed.emit()
	_check(GameState.is_locked(GameState.party[1]), "detail: lock")
	p._release_btn.pressed.emit()
	_check(not p._release_yes.is_visible_in_tree() and "잠" in p._release_label.text, "detail: says why it cannot leave")
	p._release_no.pressed.emit()
	p._front_btn.pressed.emit()
	_check(_ids() == [4, 1, 6] and p.party_index == 0 and p._front_btn.disabled, "detail: front follows the monster")
	p._lock_btn.pressed.emit()
	p._release_btn.pressed.emit()
	p._release_yes.pressed.emit()
	_check(_ids() == [1, 6], "detail: released")
	_check(w._overlay != p and w._overlay != null, "detail: back to the list")
	w.free()


func _cards(w: Node) -> Array:
	return w._overlay.find_children("PartyCard*", "PanelContainer", true, false).map(func(c: Node) -> int: return int(c.get_meta("party_idx")))


func _test_list() -> void:
	_setup([[1, 5], [4, 9], [6, 3], [4, 12], [1, 7]])
	var w := _world()
	w._open_party_list("detail")
	_check(_cards(w) == [0, 1, 2, 3, 4], "list: party order")
	w._set_party_sort("level")
	_check(_cards(w) == [3, 1, 4, 0, 2], "list: by level")
	w._set_party_sort("element")
	var els: Array = _cards(w).map(func(i: int) -> String: return str(GameData.get_species(int(GameState.party[i]["speciesId"]))["el"]))
	var runs := 1
	for i in range(1, els.size()):
		runs += 1 if els[i] != els[i - 1] else 0
	var kinds := {}
	for e in els:
		kinds[e] = true
	_check(runs == kinds.size(), "list: grouped by element")
	_check(_ids() == [1, 4, 6, 4, 1], "list: sorting only changes the view")
	for i in range(20):
		GameState.add_mon(BattleRules.make_mon(1, 2))
	w._open_party_list("detail")
	for i in range(4):
		await get_tree().process_frame
	var scroll: ScrollContainer = w._overlay.find_children("*", "ScrollContainer", true, false)[0]
	scroll.scroll_vertical = 200
	w._open_monster_detail(9)
	w._overlay.closed.emit()
	for i in range(4):
		await get_tree().process_frame
	scroll = w._overlay.find_children("*", "ScrollContainer", true, false)[0]
	_check(scroll.scroll_vertical == 200, "list: keeps its place after a detail (%d)" % scroll.scroll_vertical)
	w.free()
