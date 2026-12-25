extends Control
## 정원 화면 — 왼쪽 밭에 시설 4곳, 오른쪽 패널에 선택한 시설의 배정 목록 또는 제작 창.
## 생산·배정·제작 규칙은 garden_rules.gd와 GameState에 있고, 이 화면은 표시와 입력만 맡는다.
## 나가기는 garden_closed로 Main에 알린다.

signal garden_closed()

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const GardenRules := preload("res://scripts/garden/garden_rules.gd")
const UnitViewScript := preload("res://scripts/battle/unit_view.gd")
const GuideBanner := preload("res://scripts/ui/guide_banner.gd")
const UiKit := preload("res://scripts/ui/ui_style.gd")

const SPRITE_DIR := "res://assets/sprites/"
const PANEL_WIDTH := 250.0
const TOP_BAR := 36.0
const TICK_SECONDS := 1.0
const WORKSHOP := "workshop"
## 시설 위치는 밭 크기에 대한 비율.
const STATIONS := {
	"mine": {"at": Vector2(0.27, 0.30), "sprite": ""},
	"wood": {"at": Vector2(0.73, 0.30), "sprite": "tile_tree"},
	"smelt": {"at": Vector2(0.27, 0.76), "sprite": "bld_house"},
	WORKSHOP: {"at": Vector2(0.73, 0.76), "sprite": "bld_shop"},
}

var _selected := "mine"
var _craft_slot := "head"
var _tick_t := 0.0
var _hop_t := 0.0
var _stock_labels: Dictionary = {}
var _gold_label: Label = null
var _notice: Label = null
var _station_cards: Dictionary = {}
var _bars: Dictionary = {}
var _views: Dictionary = {}
var _panel_box: VBoxContainer = null
var _panel_stock: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	GameState.tick_garden()
	_build_field()
	_build_top_bar()
	_build_panel()
	_refresh_all()


func _process(delta: float) -> void:
	_tick_t += delta
	_hop_t += delta
	if _tick_t >= TICK_SECONDS:
		_tick_t = 0.0
		GameState.tick_garden()
		_refresh_stock()
		## 누르는 중에 버튼이 새로 만들어져 클릭이 끊기지 않게, 재고가 바뀌었고 누르고 있지 않을 때만 다시 그린다.
		if _selected == WORKSHOP and _panel_stock != GameState.garden["stock"] and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_refresh_panel()
	if _hop_t >= 0.6:
		_hop_t = 0.0
		for id in _views:
			for v in _views[id]:
				v.hop(-3.0, 0.12)


# ---- 조회 ----

func worker_views(station_id: String) -> Array:
	return _views.get(station_id, [])


func notice_text() -> String:
	return _notice.text


func stock_text(resource_id: String) -> String:
	return (_stock_labels[resource_id] as Label).text


# ---- 화면 구성 ----

func _field_size() -> Vector2:
	var vp := get_viewport_rect().size
	return Vector2(vp.x - PANEL_WIDTH, vp.y - TOP_BAR)


func _build_field() -> void:
	var grass := TextureRect.new()
	grass.texture = load(SPRITE_DIR + "tile_grass.png")
	grass.stretch_mode = TextureRect.STRETCH_TILE
	grass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(grass)
	grass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for id in STATIONS:
		_build_station(id)


func _station_name(id: String) -> String:
	return "공방" if id == WORKSHOP else str(GardenRules.facility(id)["name"])


func _build_station(id: String) -> void:
	var field := _field_size()
	var card := PanelContainer.new()
	card.size = Vector2(field.x * 0.46, field.y * 0.43)
	add_child(card)
	card.position = Vector2(0.0, TOP_BAR) + field * (STATIONS[id]["at"] as Vector2) - card.size * 0.5
	UiKit.attach_click(card, _open_station.bind(id))
	_station_cards[id] = card

	var box := Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)
	var sprite_name := str(STATIONS[id]["sprite"])
	if sprite_name == "":
		var rocks := Node2D.new()
		rocks.position = Vector2(34.0, 52.0)
		rocks.draw.connect(_draw_rocks.bind(rocks))
		box.add_child(rocks)
	else:
		var sprite := TextureRect.new()
		sprite.texture = load(SPRITE_DIR + sprite_name + ".png")
		sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sprite.size = Vector2(60.0, 60.0)
		sprite.position = Vector2(4.0, 22.0)
		sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(sprite)
	var title := UiKit.make_label(_station_name(id), 12, UiKit.COLOR_TEXT)
	title.position = Vector2(6.0, 2.0)
	title.add_theme_constant_override("outline_size", 4)
	title.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.07, 0.9))
	box.add_child(title)
	if id != WORKSHOP:
		var bar := UiKit.make_bar(0.0, 1.0, UiKit.COLOR_GOLD, 5.0)
		box.add_child(bar)
		bar.anchor_right = 1.0
		bar.anchor_top = 1.0
		bar.anchor_bottom = 1.0
		bar.offset_left = 6.0
		bar.offset_right = -6.0
		bar.offset_top = -9.0
		bar.offset_bottom = -4.0
		_bars[id] = bar


func _draw_rocks(node: Node2D) -> void:
	## 채광장 임시 그림: 광맥이 박힌 바위 더미.
	for r in [[-24, -8, 26, 24], [2, -16, 24, 32], [-12, 6, 30, 16]]:
		node.draw_rect(Rect2(r[0], r[1], r[2], r[3]), Color("#4b5563"))
		node.draw_rect(Rect2(r[0] + 2, r[1] + 2, r[2] - 6, r[3] - 6), Color("#7c8794"))
	for p in [[-16, 0], [8, -8], [14, 4], [0, 12]]:
		node.draw_rect(Rect2(p[0], p[1], 4, 4), Color("#7dd3fc"))


func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_FAINT, 0, 0, UiKit.COLOR_PANEL_BG, 10, 4))
	add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = TOP_BAR
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	bar.add_child(row)
	row.add_child(UiKit.make_label("정원", 14, UiKit.COLOR_GOLD))
	for id in GameState.garden["stock"]:
		var cell := HBoxContainer.new()
		cell.add_child(UiKit.make_label(GardenRules.resource_name(id), 11, UiKit.COLOR_TEXT_MUTED))
		var label := UiKit.make_label("0", 12)
		cell.add_child(label)
		row.add_child(cell)
		_stock_labels[id] = label
	_gold_label = UiKit.make_label("", 12, UiKit.COLOR_GOLD_SOFT)
	row.add_child(_gold_label)
	_notice = UiKit.make_label("", 10, UiKit.COLOR_CYAN_SOFT)
	_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice.clip_text = true
	row.add_child(_notice)
	var close_btn := UiKit.make_button("나가기")
	close_btn.pressed.connect(_close)
	row.add_child(close_btn)


func _build_panel() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_FAINT, 1, 0, UiKit.COLOR_PANEL_BG, 10, 8))
	add_child(panel)
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -PANEL_WIDTH
	panel.offset_top = TOP_BAR
	var column := VBoxContainer.new()
	panel.add_child(column)
	_panel_box = VBoxContainer.new()
	_panel_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel_box.add_theme_constant_override("separation", 5)
	column.add_child(_panel_box)
	var guide_banner := GuideBanner.new()
	guide_banner.step_completed.connect(_refresh_all)
	column.add_child(guide_banner)


# ---- 갱신 ----

func _refresh_all() -> void:
	_refresh_stock()
	_refresh_workers()
	for id in _station_cards:
		var on: bool = id == _selected
		(_station_cards[id] as PanelContainer).add_theme_stylebox_override("panel", UiKit.style_box(
			UiKit.COLOR_GOLD if on else UiKit.COLOR_BORDER_SOFT, 2 if on else 1, 10, Color(0.05, 0.10, 0.06, 0.38), 2, 2))
	_refresh_panel()


func _refresh_stock() -> void:
	for id in _stock_labels:
		(_stock_labels[id] as Label).text = str(int(GameState.garden["stock"][id]))
	_gold_label.text = "%dG" % GameState.gold
	for id in _bars:
		(_bars[id] as ProgressBar).value = float(GameState.garden["progress"].get(id, 0.0))


func _refresh_workers() -> void:
	for id in _views:
		for v in _views[id]:
			v.queue_free()
	_views.clear()
	for mon in GameState.party:
		var job := str(mon.get("job", ""))
		if not _station_cards.has(job):
			continue
		var list: Array = _views.get_or_add(job, [])
		var v = UnitViewScript.new()
		_station_cards[job].get_child(0).add_child(v)
		v.shadow_size = Vector2(13.0, 4.0)
		v.shadow_y = 18.0
		v.setup(mon, 0.45, 1, false)
		v.position = Vector2(88.0 + 44.0 * float(list.size()), 58.0)
		list.append(v)


func _refresh_panel() -> void:
	UiKit.clear_children(_panel_box)
	_panel_stock = GameState.garden["stock"].duplicate()
	_panel_box.add_child(UiKit.make_label(_station_name(_selected), 13, UiKit.COLOR_GOLD))
	if _selected == WORKSHOP:
		_fill_craft_panel()
	else:
		_fill_worker_panel()


func _fill_worker_panel() -> void:
	var fac := GardenRules.facility(_selected)
	var info := "%s 생산 · 자리 %d/%d" % [GardenRules.resource_name(str(fac["output"])), worker_views(_selected).size(), int(fac["seats"])]
	for id in fac["input"]:
		info += " · 1개당 %s %d" % [GardenRules.resource_name(id), int(fac["input"][id])]
	for id in fac.get("keep", {}):
		info += " (%d개는 남겨요)" % int(fac["keep"][id])
	_panel_box.add_child(UiKit.make_label(info, 10, UiKit.COLOR_TEXT_MUTED))
	_panel_box.add_child(UiKit.make_label("%s 속성이 2배 빨라요. 탭해서 배정/해제" % str(GameData.get_element(str(fac["el"]))["name"]), 10, UiKit.COLOR_CYAN_SOFT))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel_box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	for i in range(GameState.party.size()):
		list.add_child(_make_mon_row(i))


func _make_mon_row(idx: int) -> PanelContainer:
	var mon: Dictionary = GameState.party[idx]
	var job := str(mon.get("job", ""))
	var here := job == _selected
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_GOLD if here else UiKit.COLOR_BORDER_FAINT, 1, 8, UiKit.COLOR_CARD_BG, 6, 3))
	var row := HBoxContainer.new()
	card.add_child(row)
	var sprite := TextureRect.new()
	sprite.texture = UiKit.load_species_texture(int(mon.get("speciesId", 1)), bool(mon.get("rare", false)))
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.custom_minimum_size = Vector2(30.0, 30.0)
	row.add_child(sprite)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	row.add_child(col)
	col.add_child(UiKit.make_label("%s Lv.%d" % [str(mon.get("name", "?")), int(mon.get("level", 1))], 11))
	var el := str(GameData.get_species(int(mon.get("speciesId", 1))).get("el", ""))
	var fits := el == str(GardenRules.facility(_selected)["el"])
	col.add_child(UiKit.make_label("%d초에 1개%s" % [int(round(GardenRules.unit_seconds(mon, _selected))), " · 적성" if fits else ""],
		10, UiKit.COLOR_GREEN if fits else UiKit.COLOR_TEXT_DIM))
	var status := "대기"
	var status_col: Color = UiKit.COLOR_TEXT_DIM
	if job != "":
		status = _station_name(job)
		status_col = UiKit.COLOR_GOLD_SOFT
	elif int(mon.get("hp", 0)) <= 0:
		status = "기절"
		status_col = UiKit.COLOR_RED
	row.add_child(UiKit.make_label(status, 10, status_col))
	UiKit.ignore_mouse_recursive(card)
	UiKit.attach_click(card, _toggle_worker.bind(idx))
	return card


func _fill_craft_panel() -> void:
	_panel_box.add_child(UiKit.make_label("부위를 고르고 등급을 눌러 제작해요.", 10, UiKit.COLOR_TEXT_MUTED))
	var slots := HBoxContainer.new()
	_panel_box.add_child(slots)
	for slot in GameState.HARNESS_SLOT_ORDER:
		var btn := UiKit.make_button(UiKit.slot_label(slot), slot == _craft_slot)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_pick_craft_slot.bind(slot))
		slots.add_child(btn)
	for grade in GameData.garden["recipes"]:
		var recipe := GardenRules.recipe(grade)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.grade_color(grade), 1, 8, UiKit.COLOR_CARD_BG, 8, 5))
		_panel_box.add_child(card)
		var row := HBoxContainer.new()
		card.add_child(row)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 1)
		row.add_child(col)
		col.add_child(UiKit.make_label("%s등급" % grade, 12, UiKit.grade_color(grade)))
		var parts: Array[String] = []
		var affordable := GameState.gold >= int(recipe["gold"])
		for id in recipe["materials"]:
			var have := int(GameState.garden["stock"][id])
			var need := int(recipe["materials"][id])
			affordable = affordable and have >= need
			parts.append("%s %d/%d" % [GardenRules.resource_name(id), have, need])
		parts.append("%dG" % int(recipe["gold"]))
		col.add_child(UiKit.make_label(" · ".join(parts), 10, UiKit.COLOR_TEXT_MUTED if affordable else UiKit.COLOR_TEXT_DIM))
		var btn := UiKit.make_button("제작", affordable)
		btn.pressed.connect(_craft_selected.bind(grade))
		row.add_child(btn)
	_panel_box.add_child(UiKit.make_label("S등급은 습격 방어 보상으로만 얻을 수 있어요.", 10, UiKit.COLOR_TEXT_DIM))


# ---- 입력 ----

func _open_station(id: String) -> void:
	_selected = id
	_refresh_all()


func _pick_craft_slot(slot: String) -> void:
	_craft_slot = slot
	_refresh_panel()


func _craft_selected(grade: String) -> void:
	_craft(_craft_slot, grade)


func _toggle_worker(idx: int) -> void:
	var mon: Dictionary = GameState.party[idx]
	var target := "" if str(mon.get("job", "")) == _selected else _selected
	var error := GameState.assign_job(idx, target)
	if error == "":
		GameState.save_game()
		var mon_name := str(mon.get("name", "도트몬"))
		_show_notice("%s: %s" % [mon_name, "휴식" if target == "" else "%s 배정" % _station_name(target)], true)
	else:
		_show_notice(error, false)
	_refresh_all()


func _craft(slot: String, grade: String) -> void:
	var error := GameState.craft_harness(slot, grade)
	if error == "":
		GameState.save_game()
		Sound.play("craft")
		_show_notice("%s 하네스 [%s] 완성! %s" % [UiKit.slot_label(slot), grade, UiKit.harness_stats_text(GameState.harness_bag[0])], true)
	else:
		_show_notice(error, false)
	_refresh_all()


func _show_notice(text: String, ok: bool) -> void:
	_notice.text = text
	_notice.add_theme_color_override("font_color", UiKit.COLOR_CYAN_SOFT if ok else UiKit.COLOR_RED)


func _close() -> void:
	GameState.tick_garden()
	GameState.save_game()
	garden_closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()
