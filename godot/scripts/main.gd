extends Control
## 메인 라우터 — 시작 화면(스타터 선택) · 저장 자동 이어하기 · 월드 ↔ 야생 전투 ↔ 타운 디펜스 전환.
##
## Main.tscn(진입 씬)은 씬 라우팅만 담당한다(MIGRATION_SPEC §5.1).
##   · 파티가 비어 있고 저장 파일도 없으면: 한국어 스타터 선택 화면(불여우·이슬개구리·솔잎토끼)
##     → "새 게임 시작" → World.tscn
##   · 파티가 이미 있거나 저장을 불러왔으면: World.tscn으로 바로 진입
##   · World의 battle_requested(zone) → Battle.tscn → battle_finished → World.tscn
##   · World의 defense_requested(town_id) → Defense.tscn → defense_finished(결과 대화) → World.tscn
##   · 개발용 프리뷰: 스타터 화면에서 F9 → 3마리 파티 + 금빛마을 거점(자동 습격 없음, 직접 진입)

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const WorldScene := preload("res://scripts/world/world.gd")
const WorldPacked: PackedScene = preload("res://scenes/world/World.tscn")
const BattlePacked: PackedScene = preload("res://scenes/battle/Battle.tscn")
const DefensePacked: PackedScene = preload("res://scenes/defense/Defense.tscn")
const GardenPacked: PackedScene = preload("res://scenes/garden/Garden.tscn")
const UiKit := preload("res://scripts/ui/ui_style.gd")
const SaveCodePanel := preload("res://scripts/ui/save_code_panel.gd")

const STARTER_IDS: Array[int] = [1, 2, 3]
const STARTER_LEVEL := 4
const SPRITE_DIR := "res://assets/sprites/"

var _scene_host: Control = null
var _current_scene: Node = null
var _starter_root: Control = null
var _selected_starter: int = 1
var _starter_cards: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_base()

	# 저장 파일이 있고 파티가 비어 있으면 자동으로 이어하기 (GameState는 부팅 시 new_game 상태)
	if GameState.party.is_empty() and GameState.has_save():
		GameState.load_game()

	if not GameState.party.is_empty():
		if not GameState.started:
			GameState.started = true
		_enter_world()
	else:
		_show_starter_picker()


func _build_base() -> void:
	var bg := ColorRect.new()
	bg.name = "Backdrop"
	bg.color = UiKit.COLOR_BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_scene_host = Control.new()
	_scene_host.name = "SceneHost"
	_scene_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_scene_host)
	_scene_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# ---- 씬 전환 ----

func _clear_current_scene() -> void:
	if _current_scene != null and is_instance_valid(_current_scene):
		if _current_scene.get_parent() == _scene_host:
			_scene_host.remove_child(_current_scene)
		_current_scene.queue_free()
	_current_scene = null


func _swap_scene(scene: Node) -> void:
	_clear_current_scene()
	if scene == null:
		return
	_current_scene = scene
	_scene_host.add_child(scene)
	if scene is Control:
		(scene as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _enter_world() -> Node:
	_clear_starter()
	var w = WorldPacked.instantiate()
	w.battle_requested.connect(_on_world_battle_requested)
	w.boss_requested.connect(_on_world_boss_requested)
	w.defense_requested.connect(_on_world_defense_requested)
	w.garden_requested.connect(_on_world_garden_requested)
	w.save_imported.connect(_on_save_imported)
	_swap_scene(w)
	Sound.play_music("field")
	return w


func _on_world_battle_requested(zone: String) -> void:
	var battle = BattlePacked.instantiate()
	battle.zone = zone
	battle.battle_finished.connect(_on_battle_finished)
	_swap_scene(battle)
	Sound.play("encounter")
	Sound.play_music("battle")


func _on_world_boss_requested(boss_id: String) -> void:
	var battle = BattlePacked.instantiate()
	battle.boss_id = boss_id
	battle.battle_finished.connect(_on_battle_finished)
	_swap_scene(battle)
	Sound.play("alarm")
	Sound.play_music("battle")


func _on_battle_finished(_result: Dictionary) -> void:
	## 승리/패배/도망 결과는 Battle이 이미 GameState에 반영(골드·경험치·복귀·회복)했다.
	_enter_world()


func _on_world_defense_requested(town_id: String) -> void:
	var defense = DefensePacked.instantiate()
	defense.town_id = town_id
	defense.defense_finished.connect(_on_defense_finished)
	_swap_scene(defense)
	Sound.play("alarm")
	Sound.play_music("battle")


func _on_world_garden_requested() -> void:
	var garden = GardenPacked.instantiate()
	garden.garden_closed.connect(_enter_world)
	_swap_scene(garden)
	Sound.play_music("garden")


func _on_defense_finished(result: Dictionary) -> void:
	## 자동 습격은 OFF(world.gd AUTO_RAID_ENABLED)라 카운트다운만 세션에 보관되고 자동 발동하지 않는다.
	if result.has("next_raid_delay"):
		WorldScene.set_raid_countdown_for_next_world(float(result["next_raid_delay"]))
	var w = _enter_world()
	var lines: Array = result.get("lines", [])
	if w != null and not lines.is_empty():
		w.show_dialog_lines(lines)


func _on_save_imported() -> void:
	## 불러온 저장으로 월드를 처음부터 다시 만든다.
	GameState.started = true
	WorldScene.reset_world_session()
	_enter_world()


# ---- 스타터 선택 화면 ----

func _clear_starter() -> void:
	if _starter_root != null and is_instance_valid(_starter_root):
		_starter_root.queue_free()
	_starter_root = null
	_starter_cards.clear()


func _show_starter_picker() -> void:
	_clear_starter()
	_clear_current_scene()
	Sound.play_music("field")
	_starter_root = Control.new()
	_starter_root.name = "StarterPicker"
	add_child(_starter_root)
	_starter_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var outer := MarginContainer.new()
	outer.add_theme_constant_override("margin_left", 20)
	outer.add_theme_constant_override("margin_right", 20)
	outer.add_theme_constant_override("margin_top", 6)
	outer.add_theme_constant_override("margin_bottom", 4)
	_starter_root.add_child(outer)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 3)
	outer.add_child(column)

	var tag := UiKit.make_label("16비트 레트로 몬스터 수집 RPG", 10, UiKit.COLOR_TEXT_DIM)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(tag)

	var title := UiKit.make_label("도트몬스터헌터", 26, UiKit.COLOR_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	var subtitle := UiKit.make_label("거점 디펜스 · 9속성 상성 · 신뢰도 성장", 11, UiKit.COLOR_TEXT_MUTED)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(subtitle)

	var pick_title := UiKit.make_label("첫 파트너를 선택하세요", 12, UiKit.COLOR_TEXT)
	pick_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(pick_title)

	var cards_row := HBoxContainer.new()
	cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cards_row.add_theme_constant_override("separation", 10)
	column.add_child(cards_row)
	for id in STARTER_IDS:
		var card := _make_starter_card(id)
		cards_row.add_child(card)
		_starter_cards[id] = card

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	column.add_child(btn_row)
	var start_btn := UiKit.make_button("새 게임 시작", true)
	start_btn.add_theme_font_size_override("font_size", 13)
	start_btn.custom_minimum_size = Vector2(200, 32)
	start_btn.pressed.connect(_on_start_pressed)
	btn_row.add_child(start_btn)
	var import_btn := UiKit.make_button("저장 코드로 이어하기")
	import_btn.name = "StarterImportButton"
	import_btn.pressed.connect(_open_starter_import)
	btn_row.add_child(import_btn)

	var foot := UiKit.make_label("저장된 모험이 있으면 자동으로 이어서 시작해요", 10, UiKit.COLOR_TEXT_DIM)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(foot)

	_refresh_starter_cards()


func _open_starter_import() -> void:
	var panel = SaveCodePanel.new()
	panel.import_only = true
	panel.closed.connect(panel.queue_free)
	panel.imported.connect(_on_save_imported)
	_starter_root.add_child(panel)


func _make_starter_card(species_id: int) -> PanelContainer:
	var sp: Dictionary = GameData.get_species(species_id)
	var el_id := str(sp.get("el", "neutral"))
	var el_info: Dictionary = GameData.get_element(el_id)
	var el_col: Color = Color.from_string(str(el_info.get("color", "#7d8590")), UiKit.COLOR_TEXT_DIM)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(158, 0)
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 14, UiKit.COLOR_CARD_BG, 8, 6))

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 2)
	card.add_child(col)

	var center := CenterContainer.new()
	col.add_child(center)
	var rect := TextureRect.new()
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(56, 56)
	rect.size = Vector2(56, 56)
	var path := SPRITE_DIR + "m%d.png" % species_id
	if ResourceLoader.exists(path):
		rect.texture = load(path)
	center.add_child(rect)

	var name_label := UiKit.make_label(str(sp.get("name", "?")), 13, UiKit.COLOR_TEXT)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(name_label)

	var pill_center := CenterContainer.new()
	col.add_child(pill_center)
	pill_center.add_child(UiKit.make_pill(str(el_info.get("name", el_id)), 10, el_col, el_col,
		Color(el_col.r, el_col.g, el_col.b, 0.22), 8))

	var stats := UiKit.make_label("생 %d · 공 %d · 방 %d · 속 %d" % [
		int(sp.get("hp", 0)), int(sp.get("atk", 0)), int(sp.get("def", 0)), int(sp.get("spd", 0))
	], 10, UiKit.COLOR_TEXT_MUTED)
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(stats)

	var note := UiKit.make_label("%s 속성 · Lv.%d로 시작" % [str(el_info.get("name", el_id)), STARTER_LEVEL], 10, UiKit.COLOR_TEXT_DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(note)

	UiKit.ignore_mouse_recursive(card)
	var bound_id := species_id
	UiKit.attach_click(card, func() -> void: _select_starter(bound_id))
	return card


func _select_starter(species_id: int) -> void:
	_selected_starter = species_id
	_refresh_starter_cards()


func _refresh_starter_cards() -> void:
	for id in _starter_cards:
		var card: PanelContainer = _starter_cards[id]
		if not is_instance_valid(card):
			continue
		var selected: bool = int(id) == _selected_starter
		var border: Color = UiKit.COLOR_GOLD if selected else UiKit.COLOR_BORDER_SOFT
		var bg: Color = Color(0.98, 0.8, 0.08, 0.14) if selected else UiKit.COLOR_CARD_BG
		card.add_theme_stylebox_override("panel", UiKit.style_box(border, 2 if selected else 1, 14, bg, 8, 8))


func _on_start_pressed() -> void:
	_start_new_game(_selected_starter)


func _start_new_game(species_id: int) -> void:
	## index.html showStarterSelect(): 새 게임 초기화 + 스타터 Lv.4 + 도감 등록 + 인트로 대화.
	GameState.new_game()
	GameState.started = true
	var sp: Dictionary = GameData.get_species(species_id)
	var mon := BattleRules.make_mon(species_id, STARTER_LEVEL)
	GameState.add_mon(mon)
	GameState.dex = {"seen": {}, "caught": {}}
	GameState.dex["seen"][str(species_id)] = true
	GameState.dex["caught"][str(species_id)] = true
	GameState.save_game()
	WorldScene.reset_world_session()
	WorldScene.queue_intro_dialog([
		"첫 파트너는 %s! 이제 함께 모험을 떠나요." % str(sp.get("name", "파트너")),
		"왼쪽 위 「할 일」을 하나씩 따라가 보세요. 끝낼 때마다 보상을 받아요!",
	])
	_enter_world()


# ---- 개발용 프리뷰 (F9): 3마리 파티 + 하네스 2개 + 금빛마을 거점(자동 습격 없음) ----

func _dev_quick_start() -> void:
	GameState.new_game()
	GameState.started = true
	GameState.dex = {"seen": {}, "caught": {}}
	for entry in [[1, 6], [4, 5], [7, 5]]:
		var sid := int(entry[0])
		var mon := BattleRules.make_mon(sid, int(entry[1]))
		GameState.add_mon(mon)
		GameState.dex["seen"][str(sid)] = true
		GameState.dex["caught"][str(sid)] = true
	GameState.add_harness(BattleRules.roll_harness("head", "B", "금빛마을"))
	GameState.add_harness(BattleRules.roll_harness("body", "A", "금빛마을"))
	var guard := 0
	while not GameState.harness_bag.is_empty() and guard < 5:
		var item: Dictionary = GameState.harness_bag[0]
		if not GameState.equip_harness(0, str(item.get("slot", "head")), 0):
			break
		guard += 1
	GameState.claim_base("gold")
	GameState.save_game()
	WorldScene.reset_world_session()
	WorldScene.queue_intro_dialog(["개발 프리뷰: 3마리 파티 + 금빛마을 거점 활성화! 거점 코어(B)에서 「습격 방어 시작」으로 직접 방어에 나설 수 있습니다."])
	_enter_world()


func _unhandled_input(event: InputEvent) -> void:
	if _starter_root == null or not is_instance_valid(_starter_root):
		return
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode == KEY_F9:
			get_viewport().set_input_as_handled()
			_dev_quick_start()
