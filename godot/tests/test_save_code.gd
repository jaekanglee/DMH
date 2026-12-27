extends Node
## 저장 코드 테스트 — 내보내기·불러오기, 잘못된 코드 거절, 화면 흐름.
## 실행: godot --headless --path godot res://tests/test_save_code.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const SaveCode := preload("res://scripts/core/save_code.gd")
const MainPacked := preload("res://scenes/Main.tscn")
const MenuPacked := preload("res://scenes/ui/MenuDrawer.tscn")
const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const SAVE_PATH := "user://save.json"
const BAK_PATH := "user://save.bak.json"

var passed := 0
var failed := 0


func _ready() -> void:
	var kept := {}
	for path in [SAVE_PATH, BAK_PATH]:
		if FileAccess.file_exists(path):
			kept[path] = FileAccess.get_file_as_string(path)
	_test_roundtrip()
	_test_broken_text()
	_test_hostile_data()
	_test_position()
	_test_enhanced_gear()
	_test_import_and_backup()
	await _test_menu_flow()
	await _test_starter_flow()
	for path in [SAVE_PATH, BAK_PATH]:
		if kept.has(path):
			FileAccess.open(path, FileAccess.WRITE).store_string(kept[path])
		else:
			_remove(path)
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s" % label)


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _setup() -> void:
	GameState.new_game()
	GameState.started = true
	GameState.claim_base("gold")
	for m in [[1, 21], [4, 9], [6, 3]]:
		GameState.add_mon(BattleRules.make_mon(m[0], m[1]))
	GameState.party[1]["harness"]["head"] = BattleRules.roll_harness("head", "A", "정원")
	GameState.party[2]["rare"] = true
	for mon in GameState.party:
		mon["job"] = ""  # 불러온 저장에는 늘 있는 값
		BattleRules.sync_mon_stats(mon, false)
	GameState.record_rare(GameState.party[2])
	GameState.add_harness(BattleRules.roll_harness("body", "S", "정원"))
	GameState.gold = 28000
	GameState.bosses = {"tide": 1700000000}
	GameState.boss_wins = {"tide": 2}
	GameState.garden["progress"] = {"mine": 0.5, "smelt": 0.25, "wood": 0.0, "assemble": 0.0, "crystal": 0.0}


func _dump() -> String:
	return JSON.stringify(GameState.to_dict(), "", true)


func _pack(bytes: PackedByteArray) -> String:
	var body := Marshalls.raw_to_base64(bytes)
	return "DMH1.%s.%s" % [body, body.sha256_text().left(8)]


func _code_of(text: String) -> String:
	return _pack(text.to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP))


func _data() -> Dictionary:
	_setup()
	return JSON.parse_string(JSON.stringify(GameState.to_dict()))


func _test_roundtrip() -> void:
	_setup()
	var before := _dump()
	var code := SaveCode.export_code()
	_check(code.begins_with("DMH1.") and code.split(".").size() == 3, "export: format")
	_check(code.split(".")[2] == code.split(".")[1].sha256_text().left(8), "export: checksum")
	GameState.new_game()
	var read := SaveCode.read_code(code)
	_check(read.has("data"), "read: ok (%s)" % read.get("error", ""))
	_check(GameState.party.is_empty(), "read: does not change state")
	_check(SaveCode.import_code(code) == "", "import: ok")
	_check(_dump() == before, "roundtrip: same to_dict")
	var wrapped := "  \n"
	for i in range(0, code.length(), 30):
		wrapped += code.substr(i, 30) + " \r\n\t" + char(0x200B) + char(0x00A0)
	GameState.new_game()
	_check(SaveCode.import_code(wrapped) == "" and _dump() == before, "wrapped: accepted")


func _rejected(text: String, label: String, word: String = "") -> void:
	var read := SaveCode.read_code(text)
	var error := str(read.get("error", ""))
	_check(error != "" and not read.has("data"), "reject: " + label)
	if word != "":
		_check(word in error, "reject message: %s (%s)" % [label, error])


func _test_broken_text() -> void:
	_setup()
	var code := SaveCode.export_code()
	_rejected("", "empty")
	_rejected("   \n ", "blank")
	_rejected("안녕하세요", "not a code")
	_rejected(code.left(code.length() / 2), "cut in half", "다시 복사")
	_rejected(code.left(code.length() - 3), "cut in checksum", "다시 복사")
	_rejected(code.substr(3), "cut at the front")
	var at := code.length() / 2
	_rejected(code.left(at) + ("A" if code[at] != "A" else "B") + code.substr(at + 1), "changed character", "다시 복사")
	_rejected("XYZ1" + code.substr(4), "wrong prefix")
	_rejected(code + ".extra", "extra part")
	_rejected(_pack("not gzip at all".to_utf8_buffer()), "not gzip")
	_rejected("DMH1..e3b0c442", "empty body")
	_rejected(_code_of("{broken"), "broken json")
	_rejected(_code_of("[1,2]"), "not an object")
	_rejected(_code_of("[".repeat(200000)), "deeply nested")
	_rejected(_code_of("{\"version\":1,\"x\":%s%s}" % ["[".repeat(300), "]".repeat(300)]), "nested inside")
	var bomb := "{\"version\":1,\"pad\":\"%s\"}" % "a".repeat(5_000_000)
	_rejected(_code_of(bomb), "gzip bomb")
	_rejected("DMH1." + "A".repeat(3_000_000) + ".00000000", "oversized text")


func _test_hostile_data() -> void:
	var future := _data()
	future["version"] = GameState.SAVE_VERSION + 1
	_rejected(_code_of(JSON.stringify(future)), "future version", "새로고침")
	var cases := {
		"no version": func(d: Dictionary) -> void: d.erase("version"),
		"text version": func(d: Dictionary) -> void: d["version"] = "1",
		"no party": func(d: Dictionary) -> void: d.erase("party"),
		"empty party": func(d: Dictionary) -> void: d["party"] = [],
		"party not array": func(d: Dictionary) -> void: d["party"] = 5,
		"party entry not dict": func(d: Dictionary) -> void: d["party"].append(3),
		"unknown species": func(d: Dictionary) -> void: d["party"][0]["speciesId"] = 9999,
		"no species": func(d: Dictionary) -> void: d["party"][0].erase("speciesId"),
		"species text": func(d: Dictionary) -> void: d["party"][0]["speciesId"] = "1",
		"no name": func(d: Dictionary) -> void: d["party"][0].erase("name"),
		"level array": func(d: Dictionary) -> void: d["party"][0]["level"] = [],
		"hp dict": func(d: Dictionary) -> void: d["party"][0]["hp"] = {},
		"iv value": func(d: Dictionary) -> void: d["party"][0]["iv"]["hp"] = null,
		"locked text": func(d: Dictionary) -> void: d["party"][0]["locked"] = "yes",
		"skills not array": func(d: Dictionary) -> void: d["party"][0]["single"] = 1,
		"ppMap value": func(d: Dictionary) -> void: d["party"][0]["ppMap"] = {"a": []},
		"harness slot": func(d: Dictionary) -> void: d["party"][0]["harness"]["head"] = {"slot": "tail"},
		"harness stat": func(d: Dictionary) -> void: d["party"][1]["harness"]["head"]["hp"] = [],
		"plus text": func(d: Dictionary) -> void: d["party"][1]["harness"]["head"]["plus"] = "3",
		"base number": func(d: Dictionary) -> void: d["party"][1]["harness"]["head"]["base"] = 3,
		"base value": func(d: Dictionary) -> void: d["party"][1]["harness"]["head"]["base"] = {"hp": []},
		"huge number": func(d: Dictionary) -> void: d["gold"] = 1.0e30,
		"gold array": func(d: Dictionary) -> void: d["gold"] = [],
		"started text": func(d: Dictionary) -> void: d["started"] = "x",
		"player array": func(d: Dictionary) -> void: d["player"] = [],
		"tx array": func(d: Dictionary) -> void: d["player"]["tx"] = [],
		"bag array": func(d: Dictionary) -> void: d["bag"] = [],
		"bag value": func(d: Dictionary) -> void: d["bag"]["ball"] = {},
		"dex number": func(d: Dictionary) -> void: d["dex"] = 1,
		"dex seen": func(d: Dictionary) -> void: d["dex"]["seen"] = 1,
		"bases value": func(d: Dictionary) -> void: d["bases"] = {"gold": []},
		"discovered value": func(d: Dictionary) -> void: d["discovered"] = {"gold": "x"},
		"harness_bag dict": func(d: Dictionary) -> void: d["harness_bag"] = {},
		"harness_bag number": func(d: Dictionary) -> void: d["harness_bag"] = [1],
		"bosses value": func(d: Dictionary) -> void: d["bosses"] = {"tide": []},
		"boss_wins value": func(d: Dictionary) -> void: d["boss_wins"] = {"tide": -5},
		"guide step": func(d: Dictionary) -> void: d["guide"]["step"] = -3,
		"guide flag": func(d: Dictionary) -> void: d["guide"]["crafted"] = [],
	}
	for label in cases:
		var d := _data()
		cases[label].call(d)
		_rejected(_code_of(JSON.stringify(d)), label)
	var lean := {"version": 1, "party": [_data()["party"][0]]}
	_check(SaveCode.import_code(_code_of(JSON.stringify(lean))) == "" and GameState.party.size() == 1, "lean save: accepted")


func _test_enhanced_gear() -> void:
	_setup()
	GameState.gold = 1000
	GameState.garden["stock"]["part"] = 9
	GameState.garden["stock"]["crystal"] = 4
	_check(GameState.enhance_harness(GameState.harness_bag[0]) == "", "enhanced: setup")
	var before := _dump()
	var code := SaveCode.export_code()
	GameState.new_game()
	_check(SaveCode.import_code(code) == "" and _dump() == before, "enhanced: roundtrip")
	var d := _data()
	d["garden"]["stock"].erase("part")
	d["garden"]["stock"].erase("crystal")
	_check(SaveCode.import_code(_code_of(JSON.stringify(d))) == "", "old code: accepted without new fields")
	_check(int(GameState.garden["stock"]["part"]) == 0 and not GameState.harness_bag[0].has("plus"), "old code: defaults")


func _test_position() -> void:
	for pos in [[-1, 5], [5, 100000], [99999, 0]]:
		var d := _data()
		d["player"]["tx"] = pos[0]
		d["player"]["ty"] = pos[1]
		var code := _code_of(JSON.stringify(d))
		_check(SaveCode.import_code(code) == "", "position: accepted %s" % [pos])
		var spawn: Array = GameData.get_town(GameState.START_TOWN_ID)["spawn"]
		_check(GameState.tx == int(spawn[0]) and GameState.ty == int(spawn[1]), "position: start town for %s" % [pos])


func _test_import_and_backup() -> void:
	_setup()
	var code := SaveCode.export_code()
	GameState.new_game()
	GameState.add_mon(BattleRules.make_mon(2, 5))
	GameState.save_game()
	_remove(BAK_PATH)
	var state := _dump()
	var file := FileAccess.get_file_as_string(SAVE_PATH)
	_check(SaveCode.import_code(code.left(40)) != "", "failed import: error")
	var bad := _data()
	bad["party"][0]["speciesId"] = 9999
	GameState.new_game()
	GameState.load_game()
	state = _dump()
	_check(SaveCode.import_code(_code_of(JSON.stringify(bad))) != "", "failed import: bad data")
	_check(_dump() == state and FileAccess.get_file_as_string(SAVE_PATH) == file, "failed import: untouched")
	_check(not FileAccess.file_exists(BAK_PATH), "failed import: no backup")
	_check(SaveCode.import_code(code) == "", "import over a save")
	_check(FileAccess.get_file_as_string(BAK_PATH) == file, "backup: old save kept")
	GameState.new_game()
	GameState.load_game()
	_check(GameState.party.size() == 3 and GameState.gold == 28000, "import: saved to disk")


func _test_menu_flow() -> void:
	_setup()
	var code := SaveCode.export_code()
	var menu = MenuPacked.instantiate()
	add_child(menu)
	var button: Button = menu.find_child("SaveCodeButton", true, false)
	_check(button != null and button.text == "저장 옮기기", "menu: button")
	var sound: Button = menu.find_child("SoundButton", true, false)
	_check(button != null and button.get_index() == sound.get_index() - 1, "menu: left of sound")
	menu.queue_free()

	GameState.new_game()
	GameState.started = true
	GameState.add_mon(BattleRules.make_mon(2, 5))
	GameState.save_game()
	var main = MainPacked.instantiate()
	add_child(main)
	var world: Node = main._current_scene
	world._on_menu_requested()
	(world._overlay.find_child("SaveCodeButton", true, false) as Button).pressed.emit()
	var panel = world._overlay
	_check(panel.find_child("CopyButton", true, false).visible and panel.find_child("ImportButton", true, false).visible, "panel: both actions")
	var yes: Button = panel.find_child("ConfirmButton", true, false)
	var no: Button = panel.find_child("CancelButton", true, false)
	_check(not yes.is_visible_in_tree(), "panel: no confirm yet")
	panel.load_text("DMH1.zzz")
	_check(not yes.is_visible_in_tree() and panel._message.text != "", "panel: shows the error")
	panel.load_text(code)
	_check(yes.is_visible_in_tree() and GameState.party.size() == 1, "panel: asks before overwriting")
	for word in ["3마리", "Lv.21", "28,000골드", "사라져요"]:
		_check(word in panel._message.text, "summary: " + word)
	no.pressed.emit()
	_check(not yes.is_visible_in_tree() and GameState.party.size() == 1, "panel: cancel keeps progress")
	panel.load_text(code)
	WorldScript.walk_steps = 7
	yes.pressed.emit()
	await get_tree().process_frame
	_check(GameState.party.size() == 3 and main._current_scene != world, "panel: imported into a fresh world")
	_check(WorldScript.walk_steps == 0 and main._current_scene._overlay == null, "panel: session reset")
	main.free()


func _test_starter_flow() -> void:
	_setup()
	var code := SaveCode.export_code()
	GameState.new_game()
	_remove(SAVE_PATH)
	var main = MainPacked.instantiate()
	add_child(main)
	var button: Button = main.find_child("StarterImportButton", true, false)
	_check(button != null and button.text == "저장 코드로 이어하기", "starter: button")
	if button == null:
		main.free()
		return
	button.pressed.emit()
	var panel = main.find_child("SaveCodePanel", true, false)
	_check(panel != null and not panel.find_child("CopyButton", true, false).visible, "starter: import only")
	await get_tree().process_frame
	panel.load_text(code)
	_check(not "사라져요" in panel._message.text, "starter: nothing to lose")
	panel.find_child("ConfirmButton", true, false).pressed.emit()
	await get_tree().process_frame
	_check(GameState.party.size() == 3 and main._current_scene != null, "starter: world opens")
	_check(main.find_child("StarterPicker", true, false) == null, "starter: picker gone")
	_check(FileAccess.file_exists(SAVE_PATH), "starter: saved")
	main.free()
