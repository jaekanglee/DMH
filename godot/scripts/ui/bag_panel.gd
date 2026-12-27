extends Control
## 3탭 가방 패널 — index.html openBag() 레이아웃 이식.
## 탭: 소모품(별빛볼·potion·berry·scroll) / 장비(GameState.harness_bag) / 기타(탐험 증표·거점 인장·골드).
## 별빛볼(ball)은 MIGRATION_SPEC §3.5·원본 index.html과 같이 소모품 탭에 두되,
## GameState.use_bag_item_on_lead("ball")이 false이므로 가방에서는 사용할 수 없고
## 비활성 "전투용" 버튼 + 툴팁으로 전투 포획 전용임을 알린다.
## GameState.bag_changed · harness_bag_changed(+gold_changed)만 구독하고,
## 소모품 사용은 GameState.use_bag_item_on_lead(item_id)로만 한다.
## 시그널:
##   closed()                               — 닫기 버튼
##   harness_selected(bag_idx: int)         — 장비 카드 탭 (호스트가 장착 대상 선택 등 처리)
##   open_equip_requested(slot: String)     — 장비 카드의 "부위 장비 화면" 버튼

signal closed()
signal harness_selected(bag_idx: int)
signal open_equip_requested(slot: String)

const UiKit = preload("res://scripts/ui/ui_style.gd")

const TAB_CONSUMABLE := "consumable"
const TAB_EQUIP := "equip"
const TAB_MISC := "misc"
const TAB_ORDER := [TAB_CONSUMABLE, TAB_EQUIP, TAB_MISC]
const TAB_LABELS := {
	TAB_CONSUMABLE: "소모품",
	TAB_EQUIP: "장비",
	TAB_MISC: "기타",
}

const CONSUMABLE_ITEMS := [
	{"id": "ball", "icon": "[볼]", "name": "별빛볼", "desc": "야생 도트몬 포획", "usable": false, "action_label": "전투용"},
	{"id": "potion", "icon": "[약]", "name": "상처약", "desc": "선두 HP +35 회복"},
	{"id": "berry", "icon": "[열매]", "name": "황금열매", "desc": "선두 HP 완전 회복"},
	{"id": "scroll", "icon": "[간식]", "name": "신뢰의 간식", "desc": "선두 신뢰도 +5"},
]
const BAG_USE_IDS := ["potion", "berry", "scroll"]
const BALL_HINT := "별빛볼은 야생 전투에서 포획할 때 던져요. 가방에서는 사용할 수 없어요."
const KNOWN_BAG_KEYS := ["ball", "potion", "berry", "scroll"]

var current_tab: String = TAB_CONSUMABLE

var _title_label: Label
var _tab_buttons: Dictionary = {}
var _content: VBoxContainer
var _hint_label: Label
var _refresh_queued: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_shell()
	GameState.bag_changed.connect(_on_state_changed)
	GameState.harness_bag_changed.connect(_on_state_changed)
	GameState.gold_changed.connect(_on_gold_changed)
	_refresh()


## 탭 전환 공개 API (예: "equip"로 열기).
func set_tab(tab: String) -> void:
	if not TAB_ORDER.has(tab):
		return
	current_tab = tab
	if _title_label != null:
		_refresh()


func _build_shell() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = UiKit.COLOR_BACKDROP
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var outer := MarginContainer.new()
	outer.add_theme_constant_override("margin_left", 14)
	outer.add_theme_constant_override("margin_right", 14)
	outer.add_theme_constant_override("margin_top", 10)
	outer.add_theme_constant_override("margin_bottom", 10)
	add_child(outer)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var window := PanelContainer.new()
	window.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 16, UiKit.COLOR_PANEL_BG, 12, 10))
	outer.add_child(window)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	window.add_child(column)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	column.add_child(title_row)

	_title_label = UiKit.make_label("가방", 14, UiKit.COLOR_TEXT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(_title_label)

	var close_btn := UiKit.make_button("닫기")
	close_btn.pressed.connect(_on_close_pressed)
	title_row.add_child(close_btn)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	column.add_child(tab_row)
	for tab_id in TAB_ORDER:
		var btn := Button.new()
		btn.text = str(TAB_LABELS[tab_id])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_font_size_override("font_size", 12)
		var bound_tab: String = str(tab_id)
		btn.pressed.connect(func() -> void: set_tab(bound_tab))
		tab_row.add_child(btn)
		_tab_buttons[tab_id] = btn

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)

	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 7)
	scroll.add_child(_content)

	_hint_label = UiKit.make_label("", 10, UiKit.COLOR_TEXT_DIM)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_hint_label)


func _on_close_pressed() -> void:
	closed.emit()


func _on_state_changed() -> void:
	_queue_refresh()


func _on_gold_changed(_amount: int) -> void:
	_queue_refresh()


func _queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	call_deferred("_do_queued_refresh")


func _do_queued_refresh() -> void:
	_refresh_queued = false
	_refresh()


func _refresh() -> void:
	_title_label.text = "가방 · %dG" % GameState.gold
	var equip_count := GameState.harness_bag.size()
	for tab_id in TAB_ORDER:
		if not _tab_buttons.has(tab_id):
			continue
		var btn: Button = _tab_buttons[tab_id]
		if tab_id == TAB_EQUIP:
			btn.text = "%s (%d)" % [str(TAB_LABELS[tab_id]), equip_count]
		else:
			btn.text = str(TAB_LABELS[tab_id])
		_style_tab(btn, tab_id == current_tab)
	UiKit.clear_children(_content)
	match current_tab:
		TAB_EQUIP:
			_build_equip_tab()
		TAB_MISC:
			_build_misc_tab()
		_:
			_build_consumable_tab()
	if _hint_label.text == "":
		_hint_label.text = "상처약·황금열매·신뢰의 간식은 탭하면 선두 몬스터에게 바로 사용됩니다. 별빛볼은 전투 포획 전용이에요."
		_hint_label.add_theme_color_override("font_color", UiKit.COLOR_TEXT_DIM)


func _style_tab(btn: Button, active: bool) -> void:
	var border := UiKit.COLOR_GOLD if active else UiKit.COLOR_BORDER_FAINT
	var bg := Color(0.98, 0.8, 0.08, 0.25) if active else Color(1.0, 1.0, 1.0, 0.08)
	var hover_bg := Color(0.98, 0.8, 0.08, 0.34) if active else Color(1.0, 1.0, 1.0, 0.14)
	btn.add_theme_stylebox_override("normal", UiKit.style_box(border, 1, 10, bg, 6, 5))
	btn.add_theme_stylebox_override("hover", UiKit.style_box(border, 1, 10, hover_bg, 6, 5))
	btn.add_theme_stylebox_override("pressed", UiKit.style_box(UiKit.COLOR_GOLD, 1, 10, hover_bg, 6, 5))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", UiKit.COLOR_TEXT)
	btn.add_theme_color_override("font_hover_color", UiKit.COLOR_TEXT)
	btn.add_theme_color_override("font_pressed_color", UiKit.COLOR_TEXT)


# ---- 소모품 탭 ----

func _build_consumable_tab() -> void:
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_content.add_child(grid)
	for entry in CONSUMABLE_ITEMS:
		var item_id := str(entry["id"])
		var qty := int(GameState.bag.get(item_id, 0))
		grid.add_child(_make_item_card(entry, qty))
	var tip := UiKit.make_label("별빛볼은 야생 전투에서 던져 포획할 때 쓰고, 상처약·황금열매는 선두 HP를, 신뢰의 간식은 선두 신뢰도를 올려요. 탭하면 바로 사용됩니다.", 10, UiKit.COLOR_TEXT_DIM)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(tip)


func _make_item_card(entry: Dictionary, qty: int) -> PanelContainer:
	var item_id := str(entry["id"])
	var item_usable := bool(entry.get("usable", true))
	var usable := qty > 0 and item_usable
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 96)
	var border := UiKit.COLOR_BORDER_SOFT if usable else UiKit.COLOR_BORDER_FAINT
	var bg := UiKit.COLOR_CARD_BG if usable else Color(0.06, 0.09, 0.12, 0.4)
	var normal := UiKit.style_box(border, 1, 14, bg, 10, 8)
	var hover := UiKit.style_box(UiKit.COLOR_CYAN, 2, 14, UiKit.COLOR_CARD_BG_HOVER, 10, 8)
	card.add_theme_stylebox_override("panel", normal)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	card.add_child(col)

	var top := HBoxContainer.new()
	col.add_child(top)
	var icon := UiKit.make_label(str(entry["icon"]), 20, UiKit.COLOR_TEXT)
	icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(icon)
	var qty_color := UiKit.COLOR_TEXT if qty > 0 else UiKit.COLOR_RED
	top.add_child(UiKit.make_pill("x%d" % qty, 11, qty_color, UiKit.COLOR_BORDER_FAINT, Color(0.0, 0.0, 0.0, 0.45), 9))

	var name_label := UiKit.make_label(str(entry["name"]), 12, UiKit.COLOR_TEXT if usable else UiKit.COLOR_TEXT_DIM)
	col.add_child(name_label)

	var desc_text := str(entry["desc"])
	if not item_usable:
		desc_text += " · 전투 전용"
	elif qty > 0:
		desc_text += " · 탭 사용"
	else:
		desc_text += " · 수량 없음"
	var desc := UiKit.make_label(desc_text, 10, UiKit.COLOR_TEXT_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(desc)

	var action_btn: Button = null
	if not item_usable:
		# 별빛볼: 가방에서 사용 불가 — 비활성 "전투용" 버튼 + 툴팁으로 안내
		action_btn = UiKit.make_button(str(entry.get("action_label", "전투용")))
		action_btn.name = "BattleOnlyButton"
		action_btn.disabled = true
		action_btn.focus_mode = Control.FOCUS_NONE
		action_btn.add_theme_font_size_override("font_size", 10)
		action_btn.tooltip_text = BALL_HINT
		col.add_child(action_btn)

	UiKit.ignore_mouse_recursive(card)
	if action_btn != null:
		action_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	if usable:
		UiKit.set_hover_style(card, normal, hover)
		UiKit.attach_click(card, func() -> void: _use_consumable(item_id))
	return card


func _use_consumable(item_id: String) -> void:
	if not BAG_USE_IDS.has(item_id):
		_hint_label.text = BALL_HINT if item_id == "ball" else "가방에서는 사용할 수 없는 아이템이에요."
		_hint_label.add_theme_color_override("font_color", UiKit.COLOR_RED)
		return
	var mon_name := "선두"
	if not GameState.party.is_empty():
		mon_name = str(GameState.party[0].get("name", mon_name))
	var item_name := item_id
	for entry in CONSUMABLE_ITEMS:
		if str(entry["id"]) == item_id:
			item_name = str(entry["name"])
	var ok: bool = GameState.use_bag_item_on_lead(item_id)
	if ok:
		_hint_label.text = "%s 사용 → %s에게 적용됐어요." % [item_name, mon_name]
		_hint_label.add_theme_color_override("font_color", UiKit.COLOR_GOLD_SOFT)
	else:
		_hint_label.text = "사용할 수 없어요. 수량이 없거나 선두 몬스터가 없습니다."
		_hint_label.add_theme_color_override("font_color", UiKit.COLOR_RED)


# ---- 장비 탭 ----

func _build_equip_tab() -> void:
	var bag_list: Array[Dictionary] = GameState.harness_bag
	var header := UiKit.make_label(
		"보관 중인 하네스 %d / %d · 카드를 탭해 장착할 도트몬을 고르세요" % [bag_list.size(), GameState.MAX_HARNESS_BAG],
		10, UiKit.COLOR_TEXT_MUTED)
	header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(header)
	if bag_list.is_empty():
		var empty := UiKit.make_label("보관 중인 하네스 장비가 없어요.\n타운 디펜스를 성공하면 확률로 드롭됩니다!", 12, UiKit.COLOR_TEXT_MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty.custom_minimum_size = Vector2(0, 110)
		_content.add_child(empty)
		return
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_content.add_child(grid)
	for i in range(bag_list.size()):
		var item: Dictionary = bag_list[i]
		grid.add_child(_make_harness_card(item, i))


func _make_harness_card(item: Dictionary, bag_idx: int) -> PanelContainer:
	var slot := str(item.get("slot", ""))
	var grade := str(item.get("grade", "C")).to_upper()
	var meta: Dictionary = UiKit.slot_meta(slot)
	var slot_text := str(meta.get("label", slot))
	var grade_col: Color = UiKit.grade_color(grade)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 88)
	var normal := UiKit.style_box(grade_col, 2, 12, UiKit.COLOR_CARD_BG, 9, 6)
	var hover := UiKit.style_box(UiKit.COLOR_CYAN, 2, 12, UiKit.COLOR_CARD_BG_HOVER, 9, 6)
	card.add_theme_stylebox_override("panel", normal)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	card.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 5)
	col.add_child(top)
	var icon := UiKit.make_label(str(meta.get("icon", "[장비]")), 16, UiKit.COLOR_TEXT)
	icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(icon)
	top.add_child(UiKit.make_pill("%s · %s" % [grade, slot_text], 10, grade_col, grade_col,
		Color(grade_col.r, grade_col.g, grade_col.b, 0.14), 9))

	var name_label := UiKit.make_label(UiKit.gear_name(item, str(meta.get("baseName", "하네스"))), 11, UiKit.COLOR_TEXT)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(name_label)

	col.add_child(UiKit.make_label(UiKit.harness_stats_text(item), 10, UiKit.COLOR_TEXT_MUTED))

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 5)
	col.add_child(bottom)
	var hint := UiKit.make_label("탭 → 장착할 도트몹 선택", 10, UiKit.COLOR_GOLD_SOFT)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bottom.add_child(hint)
	var view_btn := UiKit.make_button("부위 장비 화면")
	view_btn.add_theme_font_size_override("font_size", 10)
	var bound_slot := slot
	view_btn.pressed.connect(func() -> void: open_equip_requested.emit(bound_slot))
	bottom.add_child(view_btn)

	UiKit.ignore_mouse_recursive(card)
	view_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	UiKit.set_hover_style(card, normal, hover)
	var bound_idx: int = bag_idx
	UiKit.attach_click(card, func() -> void: harness_selected.emit(bound_idx))
	return card


# ---- 기타 탭 ----

func _build_misc_tab() -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_content.add_child(grid)

	var town_total := maxi(1, GameData.town_count())
	var disc_count := 0
	for town_id in GameState.discovered:
		if bool(GameState.discovered[town_id]):
			disc_count += 1
	grid.add_child(_make_misc_card("[탐험]", "마을 탐험 증표", "해금 마을 %d / %d" % [disc_count, town_total], UiKit.COLOR_TEXT_MUTED))
	grid.add_child(_make_misc_card("[거점]", "거점 수호 인장", "활성 거점 %d / %d" % [GameState.claimed_base_count(), town_total], UiKit.COLOR_TEXT_MUTED))
	grid.add_child(_make_misc_card("[골드]", "보유 골드", "%dG" % GameState.gold, UiKit.COLOR_GOLD))

	for key in GameState.bag:
		var key_text := str(key)
		if KNOWN_BAG_KEYS.has(key_text):
			continue
		grid.add_child(_make_misc_card("[기타]", key_text, "x%d · 기타 아이템" % int(GameState.bag[key]), UiKit.COLOR_TEXT_MUTED))

	var tip := UiKit.make_label("탐험 증표는 발견한 마을 수, 거점 수호 인장은 확보한 거점 수를 나타냅니다. 별빛볼은 소모품 탭에 있어요.", 10, UiKit.COLOR_TEXT_DIM)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(tip)


func _make_misc_card(icon_text: String, title: String, desc: String, desc_color: Color) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 86)
	card.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_FAINT, 1, 14, Color(1.0, 1.0, 1.0, 0.07), 10, 8))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	card.add_child(col)
	col.add_child(UiKit.make_label(icon_text, 20, UiKit.COLOR_TEXT))
	col.add_child(UiKit.make_label(title, 12, UiKit.COLOR_TEXT))
	var desc_label := UiKit.make_label(desc, 10, desc_color)
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(desc_label)
	return card
