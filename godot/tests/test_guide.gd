extends Node
## 첫 할 일 안내 테스트 — 단계 진행·보상·저장·화면 표시.
## 실행: godot --headless --path godot res://tests/test_guide.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const GardenScript := preload("res://scripts/garden/garden.gd")
const DefensePacked := preload("res://scenes/defense/Defense.tscn")
const SAVE_PATH := "user://save.json"

var passed := 0
var failed := 0


func _ready() -> void:
	var had_save := FileAccess.file_exists(SAVE_PATH)
	var save_text := FileAccess.get_file_as_string(SAVE_PATH) if had_save else ""
	_test_full_walkthrough()
	_test_save_and_old_save()
	_test_banner_in_world()
	_test_banner_in_garden()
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


func _start() -> void:
	GameState.new_game()
	GameState.started = true
	GameState.add_mon(BattleRules.make_mon(1, 4))


func _catch(count: int) -> void:
	for i in range(count):
		GameState.add_mon(BattleRules.make_mon(4, 4))


func _step_id() -> String:
	return str(GameState.guide_step().get("id", ""))


func _test_full_walkthrough() -> void:
	_start()
	_check(_step_id() == "catch", "walk: starts with catching")
	_check(GameState.advance_guide() == "", "walk: nothing completes early")
	_catch(1)
	var balls := int(GameState.bag["ball"])
	_check(GameState.advance_guide() == "별빛볼 3개", "walk: catch reward is announced")
	_check(int(GameState.bag["ball"]) == balls + 3, "walk: catch reward is given")
	_check(_step_id() == "base" and GameState.advance_guide() == "", "walk: one reward per step")
	GameState.claim_base("gold")
	GameState.advance_guide()
	_check(_step_id() == "work", "walk: base")
	GameState.assign_job(1, "wood")
	var ore := int(GameState.garden["stock"]["ore"])
	GameState.advance_guide()
	_check(_step_id() == "craft" and int(GameState.garden["stock"]["ore"]) == ore + 5, "walk: work gives materials")
	GameState.add_harness(BattleRules.roll_harness("head", "C", "금빛마을"))
	_check(GameState.advance_guide() == "", "walk: dropped gear does not count as crafted")
	GameState.garden["stock"] = {"ore": 10, "wood": 10, "ingot": 0}
	GameState.craft_harness("body", "C")
	GameState.advance_guide()
	_check(_step_id() == "equip", "walk: craft")
	GameState.equip_harness(0, "body", 0)
	GameState.advance_guide()
	_check(_step_id() == "squad", "walk: equip")
	_catch(2)
	_check(GameState.advance_guide() == "", "walk: workers do not count as fighters")
	_catch(1)
	GameState.advance_guide()
	_check(_step_id() == "defend", "walk: squad of four")
	var d = DefensePacked.instantiate()
	add_child(d)
	d.set_process(false)
	d._finish_lose()
	d.free()
	_check(GameState.advance_guide() == "", "walk: losing does not complete it")
	d = DefensePacked.instantiate()
	add_child(d)
	d.set_process(false)
	d._finish_win()
	d.free()
	_check(GameState.advance_guide() != "", "walk: defense win")
	_check(_step_id() == "boss" and GameState.advance_guide() == "", "walk: first boss is next")
	GameState.bosses["harbor"] = 1
	_check(GameState.advance_guide() != "", "walk: any boss win counts")
	_check(GameState.guide_step().is_empty() and GameState.advance_guide() == "", "walk: guide ends")


func _test_save_and_old_save() -> void:
	_start()
	_catch(1)
	GameState.advance_guide()
	var data: Dictionary = JSON.parse_string(JSON.stringify(GameState.to_dict()))
	GameState.new_game()
	GameState.from_dict(data)
	_check(_step_id() == "base", "save: step is remembered")
	data["bases"] = {"gold": true}
	data["guide"] = null
	var balls := int(data["bag"]["ball"])
	GameState.from_dict(data)
	_check(_step_id() == "work", "old save: finished steps are skipped")
	_check(int(GameState.bag["ball"]) == balls, "old save: skipped steps give no reward")


func _labels(node: Node) -> String:
	var out := ""
	for l in node.find_children("*", "Label", true, false):
		if l.is_visible_in_tree():
			out += l.text + "\n"
	return out


func _test_banner_in_world() -> void:
	_start()
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	add_child(w)
	var banner = w.find_children("GuideBanner", "", true, false)[0]
	_check("할 일 1/8" in _labels(banner) and "동료" in _labels(banner), "banner: shows the current step")
	_catch(1)
	w._show_dialog(["대화"])
	banner._process(1.0)
	_check(_step_id() == "catch", "banner: waits while a dialog is open")
	w._advance_dialog()
	banner._process(1.0)
	_check("완료" in _labels(banner) and "별빛볼 3개" in _labels(banner), "banner: celebrates with the reward")
	GameState.claim_base("gold")
	banner._process(1.0)
	_check(_step_id() == "base", "banner: keeps the message up before the next step")
	banner._process(5.0)
	_check("완료" in _labels(banner) and "100G" in _labels(banner), "banner: a step finished meanwhile is rewarded next")
	banner._process(5.0)
	_check("할 일 3/8" in _labels(banner), "banner: moves on to the next step")
	GameState.guide["step"] = 99
	banner._process(5.0)
	banner._process(5.0)
	_check(not banner.visible, "banner: hidden when everything is done")
	w.free()


func _test_banner_in_garden() -> void:
	_start()
	_catch(1)
	GameState.claim_base("gold")
	GameState.guide["step"] = 2
	var g = GardenScript.new()
	add_child(g)
	g.set_process(false)
	var banner = g.find_children("GuideBanner", "", true, false)[0]
	_check("할 일 3/8" in _labels(banner), "garden: shows the step")
	g._open_station("wood")
	g._toggle_worker(1)
	banner._process(1.0)
	_check("완료" in _labels(banner), "garden: completes on the spot")
	_check(g.stock_text("wood") == str(GameState.garden["stock"]["wood"]), "garden: reward shows in the stock")
	g.free()
