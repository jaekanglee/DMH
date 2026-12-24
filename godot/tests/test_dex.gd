extends Node
## 도감 테스트 — 기록 상태·출현 구역·화면 표시·메뉴 진입.
## 실행: godot --headless --path godot res://tests/test_dex.tscn

const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const UiKit := preload("res://scripts/ui/ui_style.gd")

var passed := 0
var failed := 0


func _ready() -> void:
	_test_state()
	_test_spawn_zones()
	_test_screen()
	_test_evolution_text()
	_test_menu_entry()
	await _test_touch_scroll()
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s" % label)


func _setup(seen: Array, caught: Array) -> void:
	GameState.new_game()
	for id in seen:
		GameState.dex["seen"][str(id)] = true
	for id in caught:
		GameState.dex["caught"][str(id)] = true


func _open_dex() -> Control:
	var p = load("res://scenes/ui/DexPanel.tscn").instantiate()
	add_child(p)
	return p


func _text(node: Node) -> String:
	var out := PackedStringArray()
	for l in node.find_children("*", "Label", true, false):
		out.append((l as Label).text)
	return "\n".join(out)


func _test_state() -> void:
	_setup([1, 4], [1, 9])
	_check(GameState.dex_state(1) == "caught", "state: caught")
	_check(GameState.dex_state(4) == "seen", "state: seen only")
	_check(GameState.dex_state(9) == "caught", "state: defense rewards are caught without a seen record")
	_check(GameState.dex_state(2) == "", "state: unknown")
	GameState.from_dict(JSON.parse_string(JSON.stringify(GameState.to_dict())))
	_check(GameState.dex_state(1) == "caught" and GameState.dex_state(4) == "seen", "state: survives save and load")
	GameState.from_dict({"dex": {}})
	_check(GameState.dex_state(1) == "", "state: old save without records is safe")


func _test_spawn_zones() -> void:
	_check(GameData.spawn_zones(12) == ["별빛고원"], "zones: single zone")
	_check(GameData.spawn_zones(7) == ["바람 들판길", "솔빛 숲길", "안개 숲길", "물결항구"], "zones: every zone in order")
	_check(GameData.spawn_zones(999).is_empty(), "zones: none")


func _test_screen() -> void:
	_setup([1, 4], [1, 9])
	var p := _open_dex()
	_check(p.cells.size() == GameData.species_count(), "screen: one cell per species")
	var ids: Array = p.cells.keys()
	var sorted_ids := ids.duplicate()
	sorted_ids.sort()
	_check(ids == sorted_ids, "screen: cells follow the number order")
	_check("발견 3/%d" % GameData.species_count() in _text(p) and "포획 2/%d" % GameData.species_count() in _text(p), "screen: progress counts")
	_check("???" in _text(p.cells[2]) and not (str(GameData.get_species(2)["name"]) in _text(p.cells[2])), "screen: unknown name is hidden")
	_check(str(GameData.get_species(4)["name"]) in _text(p.cells[4]), "screen: met name is shown")

	p.select(2)
	_check(not (str(GameData.get_species(2)["name"]) in _text(p.detail)), "detail: unknown name is hidden")
	_check(not ("안개 숲길" in _text(p.detail)), "detail: unknown zone is hidden")
	p.select(4)
	for zone in GameData.spawn_zones(4):
		_check(zone in _text(p.detail), "detail: met mon shows %s" % zone)
	GameState.dex["caught"].erase("1")
	p.select(1)
	_check(not ("Lv.10" in _text(p.detail)), "detail: evolution waits for the catch")
	p.free()


func _test_evolution_text() -> void:
	_setup([], [1])
	var p := _open_dex()
	p.select(1)
	var target := str(GameData.get_species(8)["name"])
	_check("Lv.10" in _text(p.detail) and "???" in _text(p.detail), "evolution: level is shown")
	_check(not (target in _text(p.detail)), "evolution: unmet result stays hidden")
	GameState.dex["seen"]["8"] = true
	p.select(1)
	_check(target in _text(p.detail), "evolution: met result is named")
	p.free()


func _test_menu_entry() -> void:
	_setup([1], [1])
	GameState.started = true
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	add_child(w)
	w._on_menu_requested()
	_check("포획 1/%d" % GameData.species_count() in _text(w._overlay), "menu: tile shows progress")
	w._overlay.dex_requested.emit()
	_check(w._overlay.get("cells") != null, "menu: tile opens the dex")
	w._overlay.closed.emit()
	_check(w._overlay == null, "menu: closing returns to the world")
	w.free()


func _mouse(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	get_viewport().push_input(ev, true)


func _test_touch_scroll() -> void:
	## 50마리로 늘어도 폰에서 칸을 잡아 끌면 스크롤되고, 톡 누르면 선택된다.
	_setup([1], [1])
	var original: Dictionary = GameData.species
	GameData.species = original.duplicate()
	for id in range(original.size() + 1, 51):
		GameData.species[str(id)] = original["1"]
	Input.emulate_touch_from_mouse = true
	var p := _open_dex()
	await get_tree().process_frame
	await get_tree().process_frame
	var scroll: ScrollContainer = p.find_children("*", "ScrollContainer", true, false)[0]
	var start: Vector2 = p.cells[6].get_global_rect().get_center()
	_mouse(start, true)
	for i in range(1, 7):
		var move := InputEventMouseMotion.new()
		move.position = start - Vector2(0, 15 * i)
		move.global_position = move.position
		move.relative = Vector2(0, -15)
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		get_viewport().push_input(move, true)
	_mouse(start - Vector2(0, 90), false)
	_check(scroll.scroll_vertical > 0, "touch: dragging a cell scrolls the list")
	_check(p.selected_id == 1, "touch: dragging does not select")
	scroll.scroll_vertical = 0
	await get_tree().process_frame
	await get_tree().process_frame
	start = p.cells[7].get_global_rect().get_center()
	_mouse(start, true)
	_mouse(start, false)
	_check(p.selected_id == 7, "touch: tapping selects")
	p.free()
	Input.emulate_touch_from_mouse = false
	GameData.species = original
