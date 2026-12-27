extends Node
## 화면 배치 테스트 — 전투 카드 글자 잘림, 세로가 긴 화면의 방어 땅.
## 실행: godot --path godot res://tests/test_layout.tscn
## (--headless는 글자 줄 높이를 실제보다 60%쯤 크게 재서, 이 테스트만 창을 띄워 돌린다)

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const BattlePacked := preload("res://scenes/battle/Battle.tscn")
const DefensePacked := preload("res://scenes/defense/Defense.tscn")
const UiKit := preload("res://scripts/ui/ui_style.gd")

var passed := 0
var failed := 0


## PC(16:9)와 폰 가로 화면에서 나올 수 있는 가장 작은 논리 화면. 둘 다에서 넘치지 않아야 한다.
const SCREENS := [Vector2i(640, 360), Vector2i(640, 300)]


func _ready() -> void:
	_test_phone_screens_are_bigger()
	_test_element_pills_readable()
	await _test_battle_dock_fits()
	await _test_battle_cards_show_level()
	await _test_battle_names_never_clip()
	await _test_defense_ground_fills_screen()
	for screen in SCREENS:
		await _test_dex_detail_fits(screen)
		await _test_monster_detail_fits(screen)
		await _test_slot_equip_fits(screen)
		await _test_save_screens_fit(screen)
		await _test_garden_fits(screen)
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s" % label)


func _clipped(root: Node) -> Array:
	var out: Array = []
	for l in root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and l.clip_text:
			var need: float = l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
			if need > l.size.x + 1.0:
				out.append(l.text)
	return out


func _frames() -> void:
	for i in range(3):
		await get_tree().process_frame


func _luminance(c: Color) -> float:
	var l := c.srgb_to_linear()
	return 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b


func _test_element_pills_readable() -> void:
	## 속성 글자는 어두운 카드에서도, 차례가 온 금색 카드에서도 바탕과 구분돼야 한다(명도비 4.5).
	for el_id in GameData.elements:
		var pill := UiKit.make_element_pill(el_id, 9)
		var bg: Color = (pill.get_theme_stylebox("panel") as StyleBoxFlat).bg_color
		var text: Color = pill.get_child(0).get_theme_color("font_color")
		for card in [Color("#0f1720"), Color("#c79a12")]:
			var a := _luminance(text) + 0.05
			var b := _luminance(card.lerp(Color(bg, 1.0), bg.a)) + 0.05
			_check(maxf(a, b) / minf(a, b) >= 4.5, "element %s readable (%.1f)" % [el_id, maxf(a, b) / minf(a, b)])
		pill.free()


func _test_phone_screens_are_bigger() -> void:
	## 화면은 이 크기를 기준으로 늘어난다. 16:9에서는 640×360 그대로, 더 넓적한 폰에서는 세로 300을 기준으로 커진다.
	var base := get_tree().root.content_scale_size
	_check(base == Vector2i(640, 300), "phone landscape scales from a 300px tall screen (%s)" % base)


func _test_battle_dock_fits() -> void:
	## 보호막까지 붙은 5마리 카드와 스킬 줄이 하단 창 안에 들어가고, 유닛은 그 창에 가리지 않는다.
	for screen in SCREENS:
		GameState.new_game()
		for id in range(1, 6):
			GameState.add_mon(BattleRules.make_mon(id, 50))
		var vp := SubViewport.new()
		vp.size = screen
		add_child(vp)
		var b = BattlePacked.instantiate()
		b.zone = "금빛마을"
		vp.add_child(b)
		await _frames()
		b._begin_combat_phase()
		for a in b.allies:
			a["shield"] = 99
		b._refresh_ui()
		await _frames()
		var dock: Control = b.find_child("Dock", true, false)
		_check(dock.get_global_rect().end.y <= screen.y, "battle dock inside %s (%s)" % [screen, dock.get_global_rect()])
		for a in b.allies:
			_check(float(a["y"]) + 31.75 <= dock.get_global_rect().position.y, "ally above dock on %s (y %.0f, dock %.0f)" % [screen, a["y"], dock.get_global_rect().position.y])
		vp.free()


func _narrow_viewport() -> SubViewport:
	## 창 크기에 기대면 카드 폭이 실행마다 달라진다 — 가장 좁은 640px로 고정한다.
	var vp := SubViewport.new()
	vp.size = SCREENS[0]
	add_child(vp)
	return vp


func _test_battle_cards_show_level() -> void:
	var ids: Array = GameData.species.keys()
	for start in range(0, ids.size(), 5):
		GameState.new_game()
		for id in ids.slice(start, start + 5):
			GameState.add_mon(BattleRules.make_mon(int(id), 50))
		var vp := _narrow_viewport()
		var b = BattlePacked.instantiate()
		b.zone = "금빛마을"
		vp.add_child(b)
		await _frames()
		_check(_clipped(b).is_empty(), "deploy cards fit: %s" % [_clipped(b)])
		b._begin_combat_phase()
		b.allies[0]["shield"] = 99
		b._refresh_ui()
		await _frames()
		_check(_clipped(b).is_empty(), "combat cards fit: %s" % [_clipped(b)])
		var texts: Array = b.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
		_check(texts.any(func(t: String) -> bool: return "Lv.50" in t and "HP" in t), "combat cards show level and hp")
		vp.free()


func _test_battle_names_never_clip() -> void:
	## 가장 빡빡한 카드(두 글자 속성·보호막·세 자리 HP)에서 여섯 글자 이름까지, 누구 차례든 다 보여야 한다.
	GameState.new_game()
	for i in range(5):
		var mon := BattleRules.make_mon(7, 50)
		mon["name"] = "여섯글자이름"
		GameState.add_mon(mon)
	var vp := _narrow_viewport()
	var b = BattlePacked.instantiate()
	b.zone = "금빛마을"
	vp.add_child(b)
	await _frames()
	b._begin_combat_phase()
	b.phase = "combat"
	b.current_side = "ally"
	for shielded in [1, 5]:
		for i in range(5):
			for k in range(5):
				b.allies[k]["shield"] = 99 if k < shielded else 0
			b.current_idx = i
			b._refresh_ui()
			await _frames()
			_check(_clipped(b).is_empty(), "six-letter names fit on turn %d with %d shields: %s" % [i, shielded, _clipped(b)])
			var right := 0.0
			for l in b.find_child("Dock", true, false).find_children("*", "Label", true, false):
				right = maxf(right, l.get_global_rect().end.x)
			_check(right <= vp.size.x, "cards stay on screen on turn %d with %d shields (%.0f)" % [i, shielded, right])
	vp.free()


func _test_defense_ground_fills_screen() -> void:
	GameState.new_game()
	GameState.add_mon(BattleRules.make_mon(1, 5))
	for ratio in [Vector2i(640, 360), Vector2i(780, 360), Vector2i(640, 480), Vector2i(640, 640)]:
		var vp := SubViewport.new()
		vp.size = ratio
		add_child(vp)
		var d = DefensePacked.instantiate()
		vp.add_child(d)
		await _frames()
		d.set_process(false)
		var to_screen: Transform2D = d._field.get_global_transform_with_canvas()
		_check((to_screen * d._field.ground_rect()).encloses(Rect2(Vector2.ZERO, ratio)), "defense ground covers %s" % ratio)
		var core: Vector2 = to_screen * Vector2(d.CORE_X, d.CORE_Y)
		_check(absf(core.y - ratio.y * 0.5) <= 21.0, "defense core is centered on %s" % ratio)
		vp.free()


func _test_dex_detail_fits(screen: Vector2i) -> void:
	## 정보가 가장 많은 상태(포획·희귀색·진화)로 모든 종이 화면 안에 들어가야 한다.
	GameState.new_game()
	for id in GameData.species:
		for key in ["seen", "caught", "rare"]:
			GameState.dex.get_or_add(key, {})[id] = true
	var vp := SubViewport.new()
	vp.size = screen
	add_child(vp)
	var p = load("res://scenes/ui/DexPanel.tscn").instantiate()
	vp.add_child(p)
	for has_rare in [true, false]:
		if not has_rare:
			GameState.dex["rare"].clear()
		for id in GameData.species:
			p.select(int(id))
			await _frames()
			var bottom: float = p.detail.get_parent().get_global_rect().end.y
			_check(bottom <= screen.y - 5.0, "dex detail fits %s: %s rare=%s (bottom %.0f)" % [screen, GameData.species[id]["name"], has_rare, bottom])
	vp.free()


func _test_monster_detail_fits(screen: Vector2i) -> void:
	## 진화·놓아주기 확인 줄과 못 놓아주는 안내까지 화면 안에 들어가야 한다.
	var vp := SubViewport.new()
	vp.size = screen
	add_child(vp)
	var p = load("res://scenes/ui/MonsterDetailPanel.tscn").instantiate()
	vp.add_child(p)
	var window: Control = p.find_children("*", "PanelContainer", true, false)[0]
	for id in GameData.species:
		GameState.new_game()
		for i in range(2):
			var mon := BattleRules.make_mon(int(id), 50)
			for slot in GameState.HARNESS_SLOT_ORDER:
				mon["harness"][slot] = BattleRules.roll_harness(slot, "S", "정원")
			mon["rare"] = true
			mon["locked"] = false
			GameState.add_mon(mon)
		p.set_party_index(1)
		var states := {"plain": func() -> void: pass, "evolve": func() -> void:
			if p._evolve_btn.visible:
				p._on_evolve_pressed(),
			"release": func() -> void: p._set_release_asking(true),
			"locked": func() -> void: GameState.toggle_lock(1),
			"last": func() -> void:
				GameState.toggle_lock(1)
				GameState.party[0]["hp"] = 0
				GameState.party_changed.emit(),
			"bag full": func() -> void:
				GameState.party[0]["hp"] = 1
				for i in range(GameState.MAX_HARNESS_BAG):
					GameState.harness_bag.append({})
				GameState.party_changed.emit()}
		for state in states:
			states[state].call()
			await _frames()
			var end := window.get_global_rect().end
			_check(end.x <= 627.0 and end.y <= screen.y - 4.0, "monster detail fits %s: %s %s (%s)" % [screen, GameData.species[id]["name"], state, end])
	vp.free()


func _test_slot_equip_fits(screen: Vector2i) -> void:
	## 장비를 낀 상태에서 후보를 고르고 해제를 묻는 동안에도 화면 안에 들어가야 한다.
	GameState.new_game()
	var mon := BattleRules.make_mon(7, 50)
	for slot in GameState.HARNESS_SLOT_ORDER:
		mon["harness"][slot] = BattleRules.roll_harness(slot, "S", "정원")
		for i in range(4):
			GameState.harness_bag.append(BattleRules.roll_harness(slot, "A", "정원"))
	GameState.add_mon(mon)
	var vp := SubViewport.new()
	vp.size = screen
	add_child(vp)
	var p = load("res://scenes/ui/SlotEquipPanel.tscn").instantiate()
	vp.add_child(p)
	var window: Control = p.find_children("*", "PanelContainer", true, false)[0]
	for slot in GameState.HARNESS_SLOT_ORDER:
		p.set_target(0, slot)
		await _frames()
		_check(window.get_global_rect().end.y <= screen.y - 4.0, "slot equip fits %s: %s (%s)" % [screen, slot, window.get_global_rect().end])
		p._on_unequip_pressed()
		await _frames()
		_check(window.get_global_rect().end.y <= screen.y - 4.0, "slot equip fits %s: %s asking (%s)" % [screen, slot, window.get_global_rect().end])
	vp.free()


func _test_save_screens_fit(screen: Vector2i) -> void:
	## 메뉴 제목 줄, 저장 옮기기 창(확인 단계), 첫 화면의 버튼 줄이 화면 안에 들어가야 한다.
	GameState.new_game()
	GameState.add_mon(BattleRules.make_mon(1, 50))
	GameState.gold = 9999999
	var vp := SubViewport.new()
	vp.size = screen
	add_child(vp)
	var bounds := Rect2(Vector2.ZERO, screen)
	var menu = load("res://scenes/ui/MenuDrawer.tscn").instantiate()
	vp.add_child(menu)
	await _frames()
	var window: Control = menu.find_child("Window", true, false)
	_check(bounds.encloses(window.get_global_rect()), "menu fits %s (%s)" % [screen, window.get_global_rect()])
	menu.free()
	var panel = load("res://scripts/ui/save_code_panel.gd").new()
	vp.add_child(panel)
	panel.load_text(load("res://scripts/core/save_code.gd").export_code())
	await _frames()
	window = panel.find_child("Window", true, false)
	var yes: Control = panel.find_child("ConfirmButton", true, false)
	_check(bounds.encloses(window.get_global_rect()) and bounds.encloses(yes.get_global_rect()), "save panel fits %s (%s)" % [screen, window.get_global_rect()])
	panel.free()
	var main = load("res://scripts/main.gd").new()
	var saved := FileAccess.get_file_as_string(GameState.SAVE_PATH) if GameState.has_save() else ""
	if GameState.has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.SAVE_PATH))
	GameState.new_game()
	vp.add_child(main)
	await _frames()
	var button: Control = main.find_child("StarterImportButton", true, false)
	_check(button != null and bounds.encloses(button.get_global_rect()), "starter import button fits %s" % screen)
	var column: Control = main.find_child("StarterPicker", true, false).get_child(0).get_child(0)
	_check(column.get_combined_minimum_size().y <= screen.y - 10.0, "starter column fits %s (%s)" % [screen, column.get_combined_minimum_size()])
	main.free()
	if saved != "":
		FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE).store_string(saved)
	vp.free()


func _test_garden_fits(screen: Vector2i) -> void:
	## 시설 6곳과 공방의 세 탭이 화면 안에 들어가야 한다. 목록은 세로로만 넘칠 수 있다.
	GameState.new_game()
	GameState.claim_base("gold")
	for i in range(8):
		var mon := BattleRules.make_mon(7, 50)
		mon["name"] = "여섯글자이름"
		for slot in GameState.HARNESS_SLOT_ORDER:
			mon["harness"][slot] = BattleRules.roll_harness(slot, "S", "금빛마을")
		GameState.add_mon(mon)
	GameState.party[0]["job"] = "assemble"
	GameState.party[1]["job"] = "assemble"
	for i in range(GameState.MAX_HARNESS_BAG):
		var item := BattleRules.roll_harness("body", "S", "금빛마을")
		for k in range(i % 6):
			item = item if int(item.get("plus", 0)) >= 5 else _enhanced(item)
		GameState.add_harness(item)
	GameState.gold = 9999999
	for id in GameState.garden["stock"]:
		GameState.garden["stock"][id] = 200
	var vp := SubViewport.new()
	vp.size = screen
	add_child(vp)
	var g = load("res://scripts/garden/garden.gd").new()
	vp.add_child(g)
	g.set_process(false)
	var shots := [["mine", ""], ["crystal", ""], ["workshop", "craft"], ["workshop", "enhance"], ["workshop", "dismantle"], ["workshop", "confirm"]]
	for shot in shots:
		g._open_station(shot[0])
		if shot[1] == "confirm":
			g._tap_dismantle(GameState.harness_bag[0])
		elif shot[1] != "":
			g._set_tab(shot[1])
		g._show_notice("금빛마을 수호의 몸통 하네스 +5 분해 · 부품 +23", true)
		await _frames()
		_check_garden(g, screen, "%s %s" % shot)
	vp.free()


func _enhanced(item: Dictionary) -> Dictionary:
	load("res://scripts/garden/garden_rules.gd").apply_enhance(item)
	return item


func _check_garden(g: Control, screen: Vector2i, label: String) -> void:
	var bounds := Rect2(Vector2.ZERO, screen)
	var top: Control = g.find_child("TopBar", true, false)
	var side: Control = g.find_child("SidePanel", true, false)
	_check(bounds.encloses(top.get_global_rect()), "garden top bar fits %s: %s (%s)" % [screen, label, top.get_global_rect()])
	_check(bounds.encloses(side.get_global_rect()), "garden panel fits %s: %s (%s)" % [screen, label, side.get_global_rect()])
	_check(_clipped(g).is_empty(), "garden text fits %s: %s %s" % [screen, label, _clipped(g)])
	var cards: Array = []
	for id in ["mine", "wood", "smelt", "assemble", "crystal", "workshop"]:
		var card: Control = g.find_child("Station_" + id, true, false)
		var rect := card.get_global_rect()
		_check(bounds.encloses(rect) and rect.end.x <= side.get_global_rect().position.x and rect.position.y >= top.get_global_rect().end.y,
			"garden station inside field %s: %s (%s)" % [screen, id, rect])
		for other in cards:
			_check(not rect.intersects(other), "garden stations apart %s: %s" % [screen, id])
		cards.append(rect)
		for c in card.find_children("*", "Label", true, false):
			if c.is_visible_in_tree():
				_check(rect.encloses(c.get_global_rect()), "garden station text inside %s: %s %s" % [screen, id, c.text])
	var notice: Control = g.find_child("Notice", true, false)
	for rect in cards:
		_check(not rect.intersects(notice.get_global_rect()), "garden notice clear of stations %s" % screen)
	## 패널 안 글자·버튼은 가로로 넘치지 않고, 스크롤 밖의 것은 세로로도 보여야 한다.
	var inner := side.get_global_rect()
	for c in side.find_children("*", "Control", true, false):
		if not (c is Label or c is Button) or not c.is_visible_in_tree():
			continue
		var rect: Rect2 = c.get_global_rect()
		var scrolled := false
		var parent: Node = c.get_parent()
		while parent != side:
			scrolled = scrolled or parent is ScrollContainer
			parent = parent.get_parent()
		var text := str(c.get("text"))
		_check(rect.position.x >= inner.position.x and rect.end.x <= inner.end.x + 0.5, "garden panel width %s: %s %s (%s)" % [screen, label, text, rect])
		if not scrolled:
			_check(rect.end.y <= screen.y, "garden panel height %s: %s %s (%s)" % [screen, label, text, rect])
	for scroll in side.find_children("*", "ScrollContainer", true, false):
		_check(scroll.size.y >= 90.0, "garden list is tall enough %s: %s (%.0f)" % [screen, label, scroll.size.y])
