extends Node
## 정원 화면 테스트 — 진입·배정·제작·나가기.
## 실행: godot --headless --path godot res://tests/test_garden_screen.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const GardenScript := preload("res://scripts/garden/garden.gd")
const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const MainPacked := preload("res://scenes/Main.tscn")
const SAVE_PATH := "user://save.json"

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_entry_button()
	_test_assign_from_screen()
	_test_production_shows_while_open()
	_test_craft_from_screen()
	_test_craft_buttons_survive_ticks()
	_test_main_round_trip()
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


func _setup(ids: Array, claim: bool = true) -> void:
	GameState.new_game()
	GameState.started = true
	if claim:
		GameState.claim_base("gold")
	for id in ids:
		GameState.add_mon(BattleRules.make_mon(int(id), 5))


func _open_garden() -> Control:
	var g = GardenScript.new()
	add_child(g)
	g.set_process(false)
	return g


func _find_button(node: Node, text: String) -> Button:
	for child in node.find_children("*", "Button", true, false):
		if (child as Button).text == text:
			return child
	return null


func _test_entry_button() -> void:
	for claimed in [false, true]:
		_setup([1, 4], claimed)
		WorldScript.reset_world_session()
		var w = WorldPacked.instantiate()
		var events: Array = []
		w.garden_requested.connect(func() -> void: events.append(1))
		add_child(w)
		w._open_bases_panel()
		var btn := _find_button(w, "정원 가기")
		_check((btn != null) == claimed, "entry: garden button shown only with a base (claimed=%s)" % claimed)
		if btn != null:
			btn.pressed.emit()
			_check(events.size() == 1, "entry: button requests the garden")
		w.free()


func _test_assign_from_screen() -> void:
	_setup([1, 5, 6])
	var g := _open_garden()
	g._open_station("wood")
	g._toggle_worker(1)
	_check(str(GameState.party[1]["job"]) == "wood", "assign: tapping a mon puts it to work")
	_check(g.worker_views("wood").size() == 1, "assign: worker appears next to the facility")
	g._open_station("mine")
	g._toggle_worker(1)
	_check(str(GameState.party[1]["job"]) == "mine", "assign: tapping from another facility moves it")
	_check(g.worker_views("wood").is_empty(), "assign: worker leaves the old facility")
	g._toggle_worker(1)
	_check(str(GameState.party[1]["job"]) == "", "assign: tapping again releases it")
	GameState.party[0]["hp"] = 0
	g._toggle_worker(0)
	_check("기절" in g.notice_text(), "assign: refusal reason is shown")
	g.free()


func _test_production_shows_while_open() -> void:
	_setup([1, 5])
	GameState.assign_job(1, "wood")
	GameState.garden["last_tick"] = int(Time.get_unix_time_from_system()) - 600
	var g := _open_garden()
	_check(int(GameState.garden["stock"]["wood"]) >= 20, "open: time away is settled on entry")
	_check(g.stock_text("wood") == str(GameState.garden["stock"]["wood"]), "open: stock is displayed")
	GameState.garden["last_tick"] = int(Time.get_unix_time_from_system()) - 60
	var before := int(GameState.garden["stock"]["wood"])
	g._process(1.1)
	_check(int(GameState.garden["stock"]["wood"]) > before, "open: production continues on screen")
	_check(g.stock_text("wood") == str(GameState.garden["stock"]["wood"]), "open: display follows production")
	g.free()


func _test_craft_from_screen() -> void:
	_setup([1])
	GameState.garden["stock"] = {"ore": 10, "wood": 10, "ingot": 0}
	var g := _open_garden()
	g._open_station("workshop")
	g._craft("body", "C")
	_check(GameState.harness_bag.size() == 1 and str(GameState.harness_bag[0]["slot"]) == "body", "craft: chosen slot is made")
	_check("몸" in g.notice_text(), "craft: result is announced")
	g._craft("body", "C")
	_check(GameState.harness_bag.size() == 1 and "부족" in g.notice_text(), "craft: shortage is explained")
	g.free()


func _test_main_round_trip() -> void:
	_setup([1, 4])
	var main = MainPacked.instantiate()
	add_child(main)
	main._current_scene.garden_requested.emit()
	_check(main._current_scene.get_script() == GardenScript, "main: garden scene opens")
	main._current_scene.garden_closed.emit()
	_check(main._current_scene.get_script() == WorldScript, "main: returns to the world")
	main.free()


func _test_craft_buttons_survive_ticks() -> void:
	## 재고가 그대로면 매초 갱신이 제작 버튼을 새로 만들지 않아야 누르는 중에 클릭이 끊기지 않는다.
	_setup([1])
	var g := _open_garden()
	g._open_station("workshop")
	var btn := _find_button(g, "제작")
	g._process(1.1)
	_check(_find_button(g, "제작") == btn, "craft: buttons are kept while stock is unchanged")
	GameState.garden["stock"]["wood"] = 50
	g._process(1.1)
	_check(_find_button(g, "제작") != btn, "craft: panel refreshes when stock changes")
	g.free()
