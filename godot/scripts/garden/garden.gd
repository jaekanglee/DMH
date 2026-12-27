extends Control
## 정원 화면 — 왼쪽 밭에 시설 6곳, 오른쪽 패널에 선택한 시설의 배정 목록 또는 공방(제작·강화·분해).
## 생산·배정·제작·강화 규칙은 garden_rules.gd와 GameState에 있고, 이 화면은 표시와 입력만 맡는다.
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
## 밭 아래쪽에 안내 문구를 두는 줄의 높이.
const NOTICE_HEIGHT := 16.0
const TABS := {"craft": "제작", "enhance": "강화", "dismantle": "분해"}
## 시설 위치는 밭을 3×2로 나눈 칸. sprite가 ""이면 코드로 그린다.
const STATIONS := {
	"mine": {"cell": Vector2(0, 0), "sprite": ""},
	"wood": {"cell": Vector2(1, 0), "sprite": "tile_tree"},
	"smelt": {"cell": Vector2(2, 0), "sprite": "bld_house"},
	"assemble": {"cell": Vector2(0, 1), "sprite": ""},
	"crystal": {"cell": Vector2(1, 1), "sprite": ""},
	WORKSHOP: {"cell": Vector2(2, 1), "sprite": "bld_shop"},
}

var _selected := "mine"
var _craft_slot := "head"
var _tab := "craft"
## 분해를 한 번 더 묻고 있는 장비.
var _confirm: Variant = null
var _scroll: ScrollContainer = null
var _scroll_key := ""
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
	var cell := Vector2(field.x / 3.0, (field.y - NOTICE_HEIGHT) / 2.0)
	var card := PanelContainer.new()
	card.name = "Station_" + id
	card.size = cell - Vector2(4.0, 4.0)
	add_child(card)
	card.position = Vector2(0.0, TOP_BAR) + cell * (STATIONS[id]["cell"] as Vector2) + Vector2(2.0, 2.0)
	UiKit.attach_click(card, _open_station.bind(id))
	_station_cards[id] = card

	var box := Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)
	var mid := card.size.x * 0.5 - 2.0
	var sprite_name := str(STATIONS[id]["sprite"])
	var art: CanvasItem
	if sprite_name == "":
		var drawing := Node2D.new()
		drawing.position = Vector2(mid, 38.0)
		drawing.draw.connect({"mine": _draw_rocks, "assemble": _draw_factory, "crystal": _draw_cave}[id].bind(drawing))
		art = drawing
	else:
		var sprite := TextureRect.new()
		sprite.texture = load(SPRITE_DIR + sprite_name + ".png")
		sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sprite.size = Vector2(44.0, 44.0)
		sprite.position = Vector2(mid - 22.0, 18.0)
		sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art = sprite
	art.name = "Art"
	box.add_child(art)
	var title := _outlined_label(_station_name(id), 12, UiKit.COLOR_TEXT)
	title.name = "Title"
	title.position = Vector2(6.0, 1.0)
	box.add_child(title)
	if id != WORKSHOP:
		var lock := _outlined_label("거점 %d곳 필요" % int(GardenRules.facility(id)["bases"]), 10, UiKit.COLOR_GOLD_SOFT)
		lock.name = "Lock"
		lock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lock.position = Vector2(0.0, card.size.y - 38.0)
		lock.size.x = card.size.x - 4.0
		box.add_child(lock)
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


func _outlined_label(text: String, font_size: int, color: Color) -> Label:
	var label := UiKit.make_label(text, font_size, color)
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.07, 0.9))
	return label


func _draw_rocks(node: Node2D) -> void:
	## 채광장 임시 그림: 광맥이 박힌 바위 더미.
	for r in [[-24, -8, 26, 24], [2, -16, 24, 32], [-12, 6, 30, 16]]:
		node.draw_rect(Rect2(r[0], r[1], r[2], r[3]), Color("#4b5563"))
		node.draw_rect(Rect2(r[0] + 2, r[1] + 2, r[2] - 6, r[3] - 6), Color("#7c8794"))
	for p in [[-16, 0], [8, -8], [14, 4], [0, 12]]:
		node.draw_rect(Rect2(p[0], p[1], 4, 4), Color("#7dd3fc"))


func _draw_factory(node: Node2D) -> void:
	## 조립 공장 임시 그림: 굴뚝 달린 기계와 부품이 실린 컨베이어.
	node.draw_rect(Rect2(8, -20, 8, 14), Color("#4b5563"))
	node.draw_rect(Rect2(-22, -8, 44, 22), Color("#4b5563"))
	node.draw_rect(Rect2(-20, -6, 40, 18), Color("#94a3b8"))
	node.draw_circle(Vector2(-7, 3), 7.0, Color("#334155"))
	for d in [Vector2(0, -8), Vector2(0, 8), Vector2(-8, 0), Vector2(8, 0)]:
		node.draw_rect(Rect2(Vector2(-9, 1) + d, Vector2(4, 4)), Color("#334155"))
	node.draw_circle(Vector2(-7, 3), 3.0, Color("#facc15"))
	node.draw_rect(Rect2(5, -1, 12, 8), Color("#1e293b"))
	node.draw_rect(Rect2(-28, 14, 56, 6), Color("#1e293b"))
	for x in [-24, -6, 12]:
		node.draw_rect(Rect2(x, 11, 8, 4), Color("#fde68a"))


func _draw_cave(node: Node2D) -> void:
	## 수정 동굴 임시 그림: 어두운 굴 입구와 수정 기둥.
	node.draw_colored_polygon(PackedVector2Array([Vector2(-28, 20), Vector2(-20, -10), Vector2(-4, -20),
		Vector2(14, -16), Vector2(28, 20)]), Color("#4b5563"))
	node.draw_colored_polygon(PackedVector2Array([Vector2(-14, 20), Vector2(-9, 0), Vector2(2, -6),
		Vector2(12, 2), Vector2(15, 20)]), Color("#111827"))
	for c in [[-20, 6, 7], [-8, 10, 5], [13, 2, 8]]:
		var top := Vector2(c[0], c[1])
		var w := float(c[2])
		node.draw_colored_polygon(PackedVector2Array([top, top + Vector2(w * 0.5, 6), top + Vector2(w * 0.3, 18),
			top + Vector2(-w * 0.3, 18), top + Vector2(-w * 0.5, 6)]), Color("#c4b5fd"))
		node.draw_line(top, top + Vector2(0, 17), Color("#f5f3ff"), 1.0)


func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.name = "TopBar"
	bar.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_FAINT, 0, 0, UiKit.COLOR_PANEL_BG, 10, 4))
	add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = TOP_BAR
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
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
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var close_btn := UiKit.make_button("나가기")
	close_btn.pressed.connect(_close)
	row.add_child(close_btn)
	_notice = _outlined_label("", 10, UiKit.COLOR_CYAN_SOFT)
	_notice.name = "Notice"
	_notice.clip_text = true
	_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_notice)
	var field := _field_size()
	_notice.position = Vector2(6.0, TOP_BAR + field.y - NOTICE_HEIGHT)
	_notice.size = Vector2(field.x - 12.0, NOTICE_HEIGHT)


func _build_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "SidePanel"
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
		if id != WORKSHOP:
			_refresh_lock(id)
	_refresh_panel()


func _locked(id: String) -> bool:
	return GameState.claimed_base_count() < int(GardenRules.facility(id)["bases"])


func _refresh_lock(id: String) -> void:
	var box: Node = _station_cards[id].get_child(0)
	var locked := _locked(id)
	(box.get_node("Lock") as Label).visible = locked
	(box.get_node("Art") as CanvasItem).modulate = Color(0.42, 0.45, 0.52) if locked else Color.WHITE
	(box.get_node("Title") as Label).add_theme_color_override("font_color", UiKit.COLOR_TEXT_DIM if locked else UiKit.COLOR_TEXT)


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
		list.append(v)
	for id in _views:
		var card: Control = _station_cards[id]
		for i in range(_views[id].size()):
			var offset := (float(i) - float(_views[id].size() - 1) * 0.5) * 48.0
			_views[id][i].position = Vector2(card.size.x * 0.5 - 2.0 + offset, card.size.y - 36.0)


func _refresh_panel() -> void:
	## 다시 그려도 같은 목록이면 보던 자리를 지킨다.
	var key := "%s/%s" % [_selected, _tab]
	var scrolled := _scroll.scroll_vertical if _scroll != null and key == _scroll_key else 0
	_scroll_key = key
	UiKit.clear_children(_panel_box)
	_panel_stock = GameState.garden["stock"].duplicate()
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)
	_panel_box.add_child(header)
	var title := UiKit.make_label(_station_name(_selected), 13, UiKit.COLOR_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel_box.add_child(_scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	_scroll.add_child(list)
	if _selected != WORKSHOP:
		_fill_worker_panel(list)
	else:
		for id in TABS:
			var btn := UiKit.make_button(TABS[id], id == _tab)
			btn.name = "Tab_" + id
			btn.pressed.connect(_set_tab.bind(id))
			header.add_child(btn)
		match _tab:
			"craft":
				_fill_craft_tab(list)
			"enhance":
				_fill_enhance_tab(list)
			"dismantle":
				_fill_dismantle_tab(list)
	_scroll.set_deferred("scroll_vertical", scrolled)


func _wrapped_label(text: String, font_size: int, color: Color = UiKit.COLOR_TEXT) -> Label:
	var label := UiKit.make_label(text, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _fill_worker_panel(list: VBoxContainer) -> void:
	var fac := GardenRules.facility(_selected)
	var info := "%s 생산 · 자리 %d/%d" % [GardenRules.resource_name(str(fac["output"])), worker_views(_selected).size(), int(fac["seats"])]
	if not fac["input"].is_empty():
		info += " · 1개당 %s" % ", ".join(fac["input"].keys().map(func(id: String) -> String:
			return "%s %d" % [GardenRules.resource_name(id), int(fac["input"][id])]))
	list.add_child(_wrapped_label(info, 10, UiKit.COLOR_TEXT_MUTED))
	var keep: Dictionary = fac.get("keep", {})
	if not keep.is_empty():
		list.add_child(_wrapped_label("%s는 남겨 두고 만들어요." % ", ".join(keep.keys().map(func(id: String) -> String:
			return "%s %d개" % [GardenRules.resource_name(id), int(keep[id])])), 10, UiKit.COLOR_TEXT_MUTED))
	var elements := "·".join(fac["els"].map(func(el: String) -> String: return str(GameData.get_element(el)["name"])))
	list.add_child(_wrapped_label("%s 속성이 2배 빨라요. 탭해서 배정/해제" % elements, 10, UiKit.COLOR_CYAN_SOFT))
	if fac.has("slow"):
		list.add_child(_wrapped_label("다른 시설보다 %d배 오래 걸려요." % int(fac["slow"]), 10, UiKit.COLOR_TEXT_DIM))
	if _locked(_selected):
		list.add_child(_wrapped_label("거점을 %d곳 활성화하면 열려요." % int(fac["bases"]), 10, UiKit.COLOR_RED))
	for i in _worker_order():
		list.add_child(_make_mon_row(i))


func _fits(mon: Dictionary) -> bool:
	return GardenRules.fits(_selected, str(GameData.get_species(int(mon.get("speciesId", 1))).get("el", "")))


func _worker_order() -> Array:
	## 여기서 일하는 도트몬, 적성이 맞는 도트몬, 나머지 순. 값은 파티 번호다.
	var here: Array = []
	var apt: Array = []
	var rest: Array = []
	for i in range(GameState.party.size()):
		var mon: Dictionary = GameState.party[i]
		if str(mon.get("job", "")) == _selected:
			here.append(i)
		elif _fits(mon):
			apt.append(i)
		else:
			rest.append(i)
	return here + apt + rest


func _make_mon_row(idx: int) -> PanelContainer:
	var mon: Dictionary = GameState.party[idx]
	var job := str(mon.get("job", ""))
	var here := job == _selected
	var card := PanelContainer.new()
	card.name = "MonRow%d" % idx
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
	var fits := _fits(mon)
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


func _fill_craft_tab(list: VBoxContainer) -> void:
	var slots := HBoxContainer.new()
	list.add_child(slots)
	for slot in GameState.HARNESS_SLOT_ORDER:
		var btn := UiKit.make_button(UiKit.slot_label(slot), slot == _craft_slot)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
		btn.pressed.connect(_pick_craft_slot.bind(slot))
		slots.add_child(btn)
	for grade in GameData.garden["recipes"]:
		var recipe := GardenRules.recipe(grade)
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		card.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.grade_color(grade), 1, 8, UiKit.COLOR_CARD_BG, 8, 3))
		list.add_child(card)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		card.add_child(row)
		var col := VBoxContainer.new()
		col.mouse_filter = Control.MOUSE_FILTER_PASS
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)
		row.add_child(col)
		## 골드는 등급 옆에 두어 재료 줄이 한 줄에 들어가게 한다.
		col.add_child(UiKit.make_label("%s등급 · %dG" % [grade, int(recipe["gold"])], 12, UiKit.grade_color(grade)))
		var cost := _cost_text(recipe)
		col.add_child(_wrapped_label(cost["text"], 10, UiKit.COLOR_TEXT_MUTED if cost["ok"] else UiKit.COLOR_TEXT_DIM))
		var btn := UiKit.make_button("제작", cost["ok"])
		btn.name = "CraftButton_%s" % grade
		btn.mouse_filter = Control.MOUSE_FILTER_PASS
		btn.pressed.connect(_craft_selected.bind(grade))
		row.add_child(btn)
	list.add_child(_wrapped_label("S등급은 습격 방어와 보스 보상으로만 얻을 수 있어요.", 10, UiKit.COLOR_TEXT_DIM))


func _cost_text(cost: Dictionary) -> Dictionary:
	## {"gold", "materials"}를 재료의 "가진 수/필요한 수" 글과 지금 낼 수 있는지(골드 포함)로 바꾼다.
	var parts: Array[String] = []
	var ok := GameState.gold >= int(cost["gold"])
	for id in cost["materials"]:
		var have := int(GameState.garden["stock"][id])
		var need := int(cost["materials"][id])
		ok = ok and have >= need
		parts.append("%s %d/%d" % [GardenRules.resource_name(id), have, need])
	return {"text": " · ".join(parts), "ok": ok}


func _gear_card(row_name: String, item: Dictionary, lines: Array, on_tap: Callable, border: Color = Color.TRANSPARENT) -> PanelContainer:
	## 강화·분해 목록의 장비 한 칸. lines는 [글, 색]이고 첫 줄은 등급과 이름이다.
	var grade := str(item.get("grade", "C"))
	var card := PanelContainer.new()
	card.name = row_name
	card.add_theme_stylebox_override("panel", UiKit.style_box(
		border if border.a > 0.0 else UiKit.grade_color(grade), 1, 8, UiKit.COLOR_CARD_BG, 8, 3))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	card.add_child(col)
	col.add_child(_wrapped_label("[%s] %s" % [grade, UiKit.gear_name(item)], 11, UiKit.grade_color(grade)))
	for line in lines:
		col.add_child(_wrapped_label(line[0], 10, line[1]))
	UiKit.ignore_mouse_recursive(card)
	if on_tap.is_valid():
		UiKit.attach_click(card, on_tap)
	else:
		card.mouse_filter = Control.MOUSE_FILTER_PASS
	return card


func _fill_enhance_tab(list: VBoxContainer) -> void:
	var entries: Array = []  # [장비, 어디 있는지]
	for mon in GameState.party:
		for slot in GameState.HARNESS_SLOT_ORDER:
			var worn: Variant = UiKit.mon_harness(mon).get(slot)
			if typeof(worn) == TYPE_DICTIONARY:
				entries.append([worn, "%s 착용 중" % str(mon.get("name", "?"))])
	for item in GameState.harness_bag:
		entries.append([item, "가방"])
	if entries.is_empty():
		list.add_child(_wrapped_label("강화할 장비가 없어요.", 11, UiKit.COLOR_TEXT_MUTED))
	for i in range(entries.size()):
		var item: Dictionary = entries[i][0]
		var lines: Array = [[entries[i][1], UiKit.COLOR_TEXT_DIM]]
		var cost := GardenRules.enhance_cost(item)
		var on_tap := Callable()
		if cost.is_empty():
			lines.append([UiKit.harness_stats_text(item), UiKit.COLOR_TEXT_MUTED])
			lines.append(["최대 강화", UiKit.COLOR_GOLD])
		else:
			var next := GardenRules.next_stats(item)
			lines.append(["생 %d→%d · 공 %d→%d · 방 %d→%d" % [int(item.get("hp", 0)), next["hp"],
				int(item.get("atk", 0)), next["atk"], int(item.get("def", 0)), next["def"]], UiKit.COLOR_TEXT_MUTED])
			var price := _cost_text(cost)
			lines.append(["%s · %dG" % [price["text"], int(cost["gold"])], UiKit.COLOR_GREEN if price["ok"] else UiKit.COLOR_TEXT_DIM])
			on_tap = _enhance.bind(item)
		list.add_child(_gear_card("EnhanceRow%d" % i, item, lines, on_tap))


func _fill_dismantle_tab(list: VBoxContainer) -> void:
	list.add_child(_wrapped_label("가방의 장비를 탭하면 부품으로 바꿔요.", 10, UiKit.COLOR_TEXT_MUTED))
	if GameState.harness_bag.is_empty():
		list.add_child(_wrapped_label("분해할 장비가 없어요.", 11, UiKit.COLOR_TEXT_MUTED))
	for i in range(GameState.harness_bag.size()):
		var item: Dictionary = GameState.harness_bag[i]
		var asking := is_same(_confirm, item)
		var gain := "부품 +%d" % GardenRules.dismantle_parts(item)
		var lines: Array = [[UiKit.harness_stats_text(item), UiKit.COLOR_TEXT_MUTED],
			["한 번 더 누르면 분해해요 · " + gain if asking else gain, UiKit.COLOR_RED if asking else UiKit.COLOR_GREEN]]
		list.add_child(_gear_card("DismantleRow%d" % i, item, lines, _tap_dismantle.bind(item),
			UiKit.COLOR_RED if asking else Color.TRANSPARENT))


# ---- 입력 ----

func _open_station(id: String) -> void:
	_selected = id
	_confirm = null
	_refresh_all()


func _set_tab(tab: String) -> void:
	_tab = tab
	_confirm = null
	_refresh_panel()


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


func _enhance(item: Dictionary) -> void:
	var error := GameState.enhance_harness(item)
	if error == "":
		GameState.save_game()
		Sound.play("craft")
		_show_notice("강화 성공! +%d · %s" % [GardenRules.plus_of(item), UiKit.harness_stats_text(item)], true)
	else:
		_show_notice(error, false)
	_refresh_all()


func _tap_dismantle(item: Dictionary) -> void:
	## A·S등급과 강화한 장비는 한 번 더 눌러야 분해한다.
	if (str(item.get("grade", "C")) in ["A", "S"] or GardenRules.plus_of(item) > 0) and not is_same(_confirm, item):
		_confirm = item
		_refresh_panel()
		return
	_confirm = null
	var parts := GardenRules.dismantle_parts(item)
	var index := -1
	for i in range(GameState.harness_bag.size()):
		if is_same(GameState.harness_bag[i], item):
			index = i
	var error := GameState.dismantle_harness(index)
	if error == "":
		GameState.save_game()
		Sound.play("coin")
		_show_notice("분해했어요 · 부품 +%d" % parts, true)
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
