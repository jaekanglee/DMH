extends Node
## 터치 목록 테스트 — 카드를 잡아 끌면 스크롤되고, 톡 눌러야 선택된다.
## 실행: godot --headless --path godot res://tests/test_touch_scroll.tscn

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const UiKit := preload("res://scripts/ui/ui_style.gd")
const WorldPacked := preload("res://scenes/world/World.tscn")
const WorldScript := preload("res://scripts/world/world.gd")
const GardenScript := preload("res://scripts/garden/garden.gd")
const BattlePacked := preload("res://scenes/battle/Battle.tscn")

var passed := 0
var failed := 0


func _ready() -> void:
	Input.emulate_touch_from_mouse = true
	await _test_click_helper()
	await _test_world_lists()
	await _test_garden_list()
	await _test_formation_list()
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s" % label)


func _setup() -> void:
	GameState.new_game()
	GameState.started = true
	GameState.claim_base("gold")
	for i in range(30):
		GameState.add_mon(BattleRules.make_mon(1 + i % 12, 5))
		GameState.add_harness(BattleRules.roll_harness("head", "B", "금빛마을"))


func _frames() -> void:
	for i in range(3):
		await get_tree().process_frame


func _button(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	get_viewport().push_input(ev, true)


func _tap(pos: Vector2) -> void:
	_button(pos, true)
	_button(pos, false)


func _drag_up(pos: Vector2) -> void:
	_button(pos, true)
	for i in range(1, 7):
		var move := InputEventMouseMotion.new()
		move.position = pos - Vector2(0, 15 * i)
		move.global_position = move.position
		move.relative = Vector2(0, -15)
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		get_viewport().push_input(move, true)
	_button(pos - Vector2(0, 90), false)


func _check_drag(root: Node, label: String) -> void:
	## 화면에 보이는 가장 아래쪽 카드(클릭 가능한 PanelContainer)를 잡아 위로 끈다.
	await _frames()
	var scrolls := root.find_children("*", "ScrollContainer", true, false)
	_check(not scrolls.is_empty(), "%s: has a list" % label)
	if scrolls.is_empty():
		return
	var scroll: ScrollContainer = scrolls[0]
	var view := scroll.get_global_rect()
	var grab := Vector2.ZERO
	for card in scroll.find_children("*", "PanelContainer", true, false):
		var center: Vector2 = card.get_global_rect().get_center()
		if card.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND and view.has_point(center):
			grab = center
	_check(grab != Vector2.ZERO, "%s: card found" % label)
	_drag_up(grab)
	_check(is_instance_valid(scroll) and scroll.scroll_vertical > 0, "%s: dragging a card scrolls" % label)


func _test_click_helper() -> void:
	var card := PanelContainer.new()
	card.position = Vector2(100, 100)
	card.size = Vector2(80, 40)
	add_child(card)
	var hits: Array = []
	UiKit.attach_click(card, func() -> void: hits.append(1))
	await _frames()
	_button(Vector2(120, 120), true)
	_check(hits.is_empty(), "click: waits for release")
	_button(Vector2(120, 120), false)
	_check(hits.size() == 1, "click: tap fires once")
	_drag_up(Vector2(120, 120))
	_check(hits.size() == 1, "click: drag does not fire")
	card.free()


func _test_world_lists() -> void:
	_setup()
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	add_child(w)
	w._open_party_list("detail")
	var list: Control = w._overlay
	await _check_drag(list, "party")
	_check(w._overlay == list, "party: dragging does not open a card")
	w._open_party_list("detail")
	await _frames()
	_tap(w._overlay.find_child("PartyCard0", true, false).get_global_rect().get_center())
	_check(w._overlay.get("party_index") == 0, "party: tapping opens the detail")
	w._open_equip_target_picker("head")
	await _check_drag(w._overlay, "equip target")
	w._open_bag_panel()
	w._overlay.set_tab("equip")
	await _check_drag(w._overlay, "bag")
	w._open_slot_equip(0, "head")
	await _check_drag(w._overlay, "slot equip")
	w.free()


func _test_garden_list() -> void:
	_setup()
	var g = GardenScript.new()
	add_child(g)
	g.set_process(false)
	g._open_station("wood")
	await _check_drag(g, "garden")
	_check(GameState.party.all(func(m: Dictionary) -> bool: return str(m.get("job", "")) == ""), "garden: dragging assigns nobody")
	g.free()


func _test_formation_list() -> void:
	_setup()
	var b = BattlePacked.instantiate()
	b.zone = "금빛마을"
	add_child(b)
	await _frames()
	var before: Array = b.picked_idxs.duplicate()
	await _check_drag(b, "formation")
	_check(b.picked_idxs == before, "formation: dragging changes nobody")
	b.free()
