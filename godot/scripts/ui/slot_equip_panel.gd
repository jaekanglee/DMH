extends Control
## 슬롯 장비 선택 화면 — index.html openSlotEquipScreen()의 2단 레이아웃 이식.
## 좌측(약 120px): 종족 스프라이트 + HarnessRig 라이브 미리보기(후보 호버/선택 시 그 장비를 착용한 모습),
##                 현재 착용 요약, 해제 버튼(확인 박스 → GameState.unequip_harness).
## 우측(확장):     slot에 맞는 GameState.harness_bag 후보 1열 스크롤 리스트 —
##                 등급 테두리 카드, HP/ATK/DEF 증감(cur → next, +/- 색), 착용 버튼(GameState.equip_harness).
## GameState.harness_bag_changed · party_changed를 구독해 자동 새로고침한다.
## 닫기(뒤로) → closed().

signal closed()

const UiKit = preload("res://scripts/ui/ui_style.gd")
const RIG_SCENE: PackedScene = preload("res://scenes/gear/HarnessRig.tscn")

var party_index: int = -1
var slot: String = "head"
var selected_bag_idx: int = -1
var confirm_unequip: bool = false

var _shell_ready: bool = false
var _refresh_queued: bool = false
var _hover_bag_idx: int = -1

var _title_label: Label
var _empty_label: Label
var _body_row: HBoxContainer
var _badge_center: CenterContainer
var _sprite_rect: TextureRect
var _rig_holder: Node2D
var _rig: Variant = null
var _mon_name_label: Label
var _mon_meta_label: Label
var _current_panel: PanelContainer
var _current_box: VBoxContainer
var _unequip_btn: Button
var _confirm_box: VBoxContainer
var _list_header: Label
var _list_box: VBoxContainer
var _hint_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_shell()
	_shell_ready = true
	GameState.harness_bag_changed.connect(_on_state_changed)
	GameState.party_changed.connect(_on_state_changed)
	_refresh()


## 대상 몬스터(파티 인덱스)와 부위 슬롯 지정.
func set_target(party_idx: int, target_slot: String) -> void:
	party_index = party_idx
	slot = target_slot if UiKit.SLOT_ORDER.has(target_slot) else "head"
	selected_bag_idx = -1
	confirm_unequip = false
	_hover_bag_idx = -1
	if _shell_ready:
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

	_title_label = UiKit.make_label("슬롯 장비", 14, UiKit.COLOR_TEXT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(_title_label)

	var close_btn := UiKit.make_button("뒤로")
	close_btn.pressed.connect(_on_close_pressed)
	title_row.add_child(close_btn)

	_empty_label = UiKit.make_label("파티에 몬스터가 없어요.", 12, UiKit.COLOR_TEXT_MUTED)
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_label.visible = false
	column.add_child(_empty_label)

	_body_row = HBoxContainer.new()
	_body_row.add_theme_constant_override("separation", 10)
	_body_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_body_row)

	# ---- 좌측 레일 (~122px): 라이브 미리보기 + 현재 착용 + 해제 ----
	var left_card := PanelContainer.new()
	left_card.custom_minimum_size = Vector2(122, 0)
	left_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_card.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 14, UiKit.COLOR_CARD_BG, 7, 5))
	_body_row.add_child(left_card)

	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 2)
	left_col.alignment = BoxContainer.ALIGNMENT_CENTER
	left_card.add_child(left_col)

	_badge_center = CenterContainer.new()
	left_col.add_child(_badge_center)

	var stage_center := CenterContainer.new()
	left_col.add_child(stage_center)

	var stage := Control.new()
	stage.custom_minimum_size = Vector2(96, 96)
	stage_center.add_child(stage)

	_sprite_rect = TextureRect.new()
	_sprite_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sprite_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sprite_rect.position = Vector2.ZERO
	_sprite_rect.size = Vector2(96, 96)
	_sprite_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_sprite_rect)

	_rig_holder = Node2D.new()
	_rig_holder.position = Vector2.ZERO
	stage.add_child(_rig_holder)
	_rig = RIG_SCENE.instantiate()
	_rig_holder.add_child(_rig)

	_mon_name_label = UiKit.make_label("", 11, UiKit.COLOR_TEXT)
	_mon_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mon_name_label.clip_text = true
	_mon_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_child(_mon_name_label)

	_mon_meta_label = UiKit.make_label("", 10, UiKit.COLOR_TEXT_MUTED)
	_mon_meta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(_mon_meta_label)

	_current_panel = PanelContainer.new()
	_current_panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_FAINT, 1, 10, Color(0.04, 0.06, 0.085, 0.5), 5, 4))
	left_col.add_child(_current_panel)

	_current_box = VBoxContainer.new()
	_current_box.add_theme_constant_override("separation", 1)
	_current_panel.add_child(_current_box)

	_unequip_btn = UiKit.make_button("해제", false, true)
	_unequip_btn.add_theme_font_size_override("font_size", 10)
	_unequip_btn.disabled = true
	_unequip_btn.pressed.connect(_on_unequip_pressed)
	left_col.add_child(_unequip_btn)

	# ---- 우측(확장): 해제 확인 박스 + 후보 1열 스크롤 리스트 ----
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 5)
	_body_row.add_child(right_col)

	_confirm_box = VBoxContainer.new()
	_confirm_box.add_theme_constant_override("separation", 4)
	right_col.add_child(_confirm_box)

	_list_header = UiKit.make_label("", 10, UiKit.COLOR_GOLD_SOFT)
	_list_header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_col.add_child(_list_header)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 5)
	scroll.add_child(_list_box)

	_hint_label = UiKit.make_label("", 10, UiKit.COLOR_TEXT_DIM)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_hint_label)


func _on_close_pressed() -> void:
	closed.emit()


func _on_state_changed() -> void:
	_queue_refresh()


func _queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	call_deferred("_do_queued_refresh")


func _do_queued_refresh() -> void:
	_refresh_queued = false
	_refresh()


func _set_hint(text: String, color: Color) -> void:
	_hint_label.text = text
	_hint_label.add_theme_color_override("font_color", color)


func _current_mon() -> Dictionary:
	if party_index < 0 or party_index >= GameState.party.size():
		return {}
	var raw: Variant = GameState.party[party_index]
	if raw is Dictionary:
		var mon: Dictionary = raw
		return mon
	return {}


func _current_item(mon: Dictionary) -> Dictionary:
	var harness := UiKit.mon_harness(mon)
	var entry: Variant = harness.get(slot)
	if entry is Dictionary:
		var item: Dictionary = entry
		if not item.is_empty():
			return item
	return {}


func _active_candidate_idx() -> int:
	if _hover_bag_idx >= 0 and _hover_bag_idx < GameState.harness_bag.size():
		var hovered: Dictionary = GameState.harness_bag[_hover_bag_idx]
		if str(hovered.get("slot", "")) == slot:
			return _hover_bag_idx
	if selected_bag_idx >= 0 and selected_bag_idx < GameState.harness_bag.size():
		var selected: Dictionary = GameState.harness_bag[selected_bag_idx]
		if str(selected.get("slot", "")) == slot:
			return selected_bag_idx
	return -1


func _refresh() -> void:
	if not _shell_ready:
		return
	var mon := _current_mon()
	var has_mon := not mon.is_empty()
	_empty_label.visible = not has_mon
	_body_row.visible = has_mon
	if not has_mon:
		_title_label.text = "%s 장비" % UiKit.slot_label(slot)
		if _rig != null and _rig.has_method("clear_harness"):
			_rig.clear_harness()
		UiKit.clear_children(_confirm_box)
		UiKit.clear_children(_list_box)
		return

	# 선택/호버 인덱스가 가방 변경으로 어긋났으면 정리한다.
	if selected_bag_idx >= 0:
		if selected_bag_idx >= GameState.harness_bag.size():
			selected_bag_idx = -1
		elif str(GameState.harness_bag[selected_bag_idx].get("slot", "")) != slot:
			selected_bag_idx = -1
	if _hover_bag_idx >= GameState.harness_bag.size():
		_hover_bag_idx = -1

	var meta: Dictionary = UiKit.slot_meta(slot)
	var species_id := int(mon.get("speciesId", 1))
	var mon_name := str(mon.get("name", "?"))
	var level := int(mon.get("level", 1))

	_title_label.text = "%s %s · %s 장비" % [str(meta.get("icon", "[장비]")), mon_name, str(meta.get("label", slot))]
	_sprite_rect.texture = UiKit.load_species_texture(species_id, bool(mon.get("rare", false)))
	_mon_name_label.text = mon_name
	_mon_meta_label.text = "Lv.%d · %s" % [level, str(meta.get("label", slot))]

	var cur := _current_item(mon)
	_refresh_current_box(cur)
	_refresh_right(cur, meta)
	_update_preview()


func _refresh_current_box(cur: Dictionary) -> void:
	UiKit.clear_children(_current_box)
	var equipped := not cur.is_empty()
	if equipped:
		var grade := str(cur.get("grade", "C")).to_upper()
		var grade_col: Color = UiKit.grade_color(grade)
		_current_panel.add_theme_stylebox_override("panel", UiKit.style_box(grade_col, 1, 10, UiKit.COLOR_CARD_BG, 5, 4))
		var head := UiKit.make_label("현재: [%s] %s" % [grade, str(cur.get("name", "하네스"))], 10, grade_col)
		head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_current_box.add_child(head)
		var stats := UiKit.make_label(UiKit.harness_stats_text(cur), 10, UiKit.COLOR_TEXT_MUTED)
		stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_current_box.add_child(stats)
	else:
		_current_panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_FAINT, 1, 10, Color(0.04, 0.06, 0.085, 0.5), 5, 4))
		var empty := UiKit.make_label("장착 없음", 10, UiKit.COLOR_TEXT_DIM)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_current_box.add_child(empty)
	_unequip_btn.disabled = not equipped


func _update_preview() -> void:
	if _rig == null:
		return
	var mon := _current_mon()
	if mon.is_empty():
		if _rig.has_method("clear_harness"):
			_rig.clear_harness()
		return
	var cand_idx := _active_candidate_idx()
	var cand: Dictionary = {}
	if cand_idx >= 0:
		var raw: Variant = GameState.harness_bag[cand_idx]
		if raw is Dictionary:
			var item_dict: Dictionary = raw
			cand = item_dict
	var preview := UiKit.mon_harness(mon).duplicate()
	if not cand.is_empty():
		preview[slot] = cand
	# HarnessRig.tscn 스크립트가 정상 로드됐을 때만 미리보기를 갱신한다.
	if _rig.has_method("set_harness"):
		_rig.set_harness(int(mon.get("speciesId", 1)), preview)
	_set_badge(not cand.is_empty())


func _set_badge(previewing: bool) -> void:
	UiKit.clear_children(_badge_center)
	if previewing:
		_badge_center.add_child(UiKit.make_pill("룩 미리보기", 10, UiKit.COLOR_CYAN_SOFT, UiKit.COLOR_CYAN, Color(0.22, 0.74, 0.97, 0.24), 9))
	else:
		_badge_center.add_child(UiKit.make_pill("현재 착용", 10, UiKit.COLOR_TEXT_MUTED, UiKit.COLOR_BORDER_FAINT, Color(1.0, 1.0, 1.0, 0.10), 9))


func _refresh_right(cur: Dictionary, meta: Dictionary) -> void:
	UiKit.clear_children(_confirm_box)
	UiKit.clear_children(_list_box)
	var slot_text := str(meta.get("label", slot))

	# 해제 확인 박스 (목록 위 고정)
	if confirm_unequip and not cur.is_empty():
		var c_grade := str(cur.get("grade", "C")).to_upper()
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_GOLD, 1, 11, Color(0.141, 0.11, 0.047, 0.92), 8, 6))
		_confirm_box.add_child(panel)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		panel.add_child(box)
		var q := UiKit.make_label("[%s] %s 장비를 해제하시겠습니까?" % [c_grade, str(cur.get("name", "하네스"))], 11, UiKit.COLOR_GOLD_SOFT)
		q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(q)
		box.add_child(UiKit.make_label("해제된 장비는 가방(장비 탭)으로 돌아갑니다.", 10, UiKit.COLOR_TEXT_MUTED))
		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 6)
		box.add_child(btn_row)
		var cancel_btn := UiKit.make_button("취소")
		cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cancel_btn.pressed.connect(_on_cancel_unequip_pressed)
		btn_row.add_child(cancel_btn)
		var do_btn := UiKit.make_button("해제", false, true)
		do_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		do_btn.pressed.connect(_do_unequip)
		btn_row.add_child(do_btn)

	# 후보 수집 (slot 일치 항목만, bag_idx 유지)
	var candidates: Array = []
	for i in range(GameState.harness_bag.size()):
		var raw: Variant = GameState.harness_bag[i]
		if raw is Dictionary:
			var item_dict: Dictionary = raw
			if str(item_dict.get("slot", "")) == slot:
				candidates.append({"bag_idx": i, "item": item_dict})

	_list_header.text = "%s 후보 %d개 · 카드를 탭하면 왼쪽에서 룩을 미리 보여줘요" % [slot_text, candidates.size()]

	var cur_hp := int(cur.get("hp", 0))
	var cur_atk := int(cur.get("atk", 0))
	var cur_def := int(cur.get("def", 0))

	# 현재 착용 카드 (착용중 하이라이트, 탭 → 해제 확인)
	if not cur.is_empty():
		_list_box.add_child(_make_current_card(cur))

	# 후보 카드 (등급 테두리 + 증감 + 착용 버튼)
	for entry in candidates:
		var candidate: Dictionary = entry
		var bag_idx := int(candidate["bag_idx"])
		var item: Dictionary = candidate["item"]
		_list_box.add_child(_make_candidate_card(item, bag_idx, cur_hp, cur_atk, cur_def))

	if cur.is_empty() and candidates.is_empty():
		var empty := UiKit.make_label("착용 가능한 %s 장비가 없어요.\n타운 디펜스 보상으로 획득할 수 있어요!" % slot_text, 11, UiKit.COLOR_TEXT_MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty.custom_minimum_size = Vector2(0, 110)
		_list_box.add_child(empty)


func _make_current_card(cur: Dictionary) -> PanelContainer:
	var grade := str(cur.get("grade", "C")).to_upper()
	var grade_col: Color = UiKit.grade_color(grade)
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 56)
	var normal := UiKit.style_box(UiKit.COLOR_GOLD, 2, 11, Color(0.98, 0.8, 0.08, 0.16), 9, 6)
	var hover := UiKit.style_box(UiKit.COLOR_GOLD, 2, 11, Color(0.98, 0.8, 0.08, 0.26), 9, 6)
	card.add_theme_stylebox_override("panel", normal)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	row.add_child(info)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 4)
	info.add_child(title_row)
	title_row.add_child(UiKit.make_pill("착용중", 10, Color(0.07, 0.07, 0.07), UiKit.COLOR_GOLD, UiKit.COLOR_GOLD, 8))
	var name_label := UiKit.make_label("[%s] %s" % [grade, str(cur.get("name", "하네스"))], 11, grade_col)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_row.add_child(name_label)
	info.add_child(UiKit.make_label(UiKit.harness_stats_text(cur), 10, UiKit.COLOR_TEXT_MUTED))

	var action := UiKit.make_label("해제", 10, UiKit.COLOR_GOLD_SOFT)
	action.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(action)

	UiKit.ignore_mouse_recursive(card)
	UiKit.set_hover_style(card, normal, hover)
	UiKit.attach_click(card, _on_current_card_pressed)
	return card


func _make_candidate_card(item: Dictionary, bag_idx: int, cur_hp: int, cur_atk: int, cur_def: int) -> PanelContainer:
	var grade := str(item.get("grade", "C")).to_upper()
	var grade_col: Color = UiKit.grade_color(grade)
	var picked := bag_idx == selected_bag_idx

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 66)
	var border := UiKit.COLOR_CYAN if picked else grade_col
	var bg := Color(0.22, 0.74, 0.97, 0.22) if picked else UiKit.COLOR_CARD_BG
	var normal := UiKit.style_box(border, 2, 11, bg, 9, 6)
	var hover := UiKit.style_box(UiKit.COLOR_CYAN, 2, 11, Color(0.22, 0.74, 0.97, 0.30) if picked else UiKit.COLOR_CARD_BG_HOVER, 9, 6)
	card.add_theme_stylebox_override("panel", normal)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 4)
	info.add_child(title_row)
	title_row.add_child(UiKit.make_label("[%s]" % grade, 11, grade_col))
	var name_label := UiKit.make_label(str(item.get("name", "하네스")), 11, UiKit.COLOR_TEXT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_row.add_child(name_label)
	if picked:
		title_row.add_child(UiKit.make_label("선택됨", 10, UiKit.COLOR_CYAN_SOFT))

	info.add_child(UiKit.make_label(UiKit.harness_stats_text(item), 10, UiKit.COLOR_TEXT_MUTED))

	var delta_row := HBoxContainer.new()
	delta_row.add_theme_constant_override("separation", 8)
	info.add_child(delta_row)
	for diff in [
		UiKit.diff_triplet("HP", cur_hp, int(item.get("hp", 0))),
		UiKit.diff_triplet("ATK", cur_atk, int(item.get("atk", 0))),
		UiKit.diff_triplet("DEF", cur_def, int(item.get("def", 0))),
	]:
		var diff_col: Color = diff["color"]
		var label := UiKit.make_label(str(diff["text"]), 10, diff_col)
		delta_row.add_child(label)

	var equip_btn := UiKit.make_button("착용", true)
	equip_btn.add_theme_font_size_override("font_size", 10)
	equip_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bound_idx: int = bag_idx
	equip_btn.pressed.connect(func() -> void: _do_equip(bound_idx))
	row.add_child(equip_btn)

	UiKit.ignore_mouse_recursive(card)
	equip_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	UiKit.set_hover_style(card, normal, hover)
	card.mouse_entered.connect(func() -> void: _on_candidate_hover(bound_idx))
	card.mouse_exited.connect(func() -> void: _on_candidate_hover(-1))
	UiKit.attach_click(card, func() -> void: _select_candidate(bound_idx))
	return card


func _on_current_card_pressed() -> void:
	selected_bag_idx = -1
	_hover_bag_idx = -1
	confirm_unequip = true
	_queue_refresh()


func _on_unequip_pressed() -> void:
	if _current_item(_current_mon()).is_empty():
		return
	selected_bag_idx = -1
	_hover_bag_idx = -1
	confirm_unequip = true
	_queue_refresh()


func _on_cancel_unequip_pressed() -> void:
	confirm_unequip = false
	_queue_refresh()


func _select_candidate(bag_idx: int) -> void:
	if bag_idx < 0 or bag_idx >= GameState.harness_bag.size():
		return
	selected_bag_idx = bag_idx
	confirm_unequip = false
	_hover_bag_idx = -1
	_queue_refresh()


func _on_candidate_hover(bag_idx: int) -> void:
	if _hover_bag_idx == bag_idx:
		return
	_hover_bag_idx = bag_idx
	_update_preview()


func _do_equip(bag_idx: int) -> void:
	var mon := _current_mon()
	if mon.is_empty():
		return
	if bag_idx < 0 or bag_idx >= GameState.harness_bag.size():
		return
	var raw: Variant = GameState.harness_bag[bag_idx]
	var item: Dictionary = {}
	if raw is Dictionary:
		var item_dict: Dictionary = raw
		item = item_dict
	var mon_name := str(mon.get("name", "몬스터"))
	var ok: bool = GameState.equip_harness(party_index, slot, bag_idx)
	selected_bag_idx = -1
	_hover_bag_idx = -1
	confirm_unequip = false
	if ok:
		_set_hint("%s에게 [%s] %s 착용!" % [mon_name, str(item.get("grade", "C")).to_upper(), str(item.get("name", "하네스"))], UiKit.COLOR_GOLD_SOFT)
	else:
		_set_hint("장착할 수 없어요.", UiKit.COLOR_RED)
	_queue_refresh()


func _do_unequip() -> void:
	var mon := _current_mon()
	if mon.is_empty():
		return
	var mon_name := str(mon.get("name", "몬스터"))
	var ok: bool = GameState.unequip_harness(party_index, slot)
	selected_bag_idx = -1
	_hover_bag_idx = -1
	confirm_unequip = false
	if ok:
		_set_hint("%s의 %s 장비를 해제했어요. 해제한 장비는 가방(장비 탭)으로 돌아갑니다." % [mon_name, UiKit.slot_label(slot)], UiKit.COLOR_GOLD_SOFT)
	else:
		_set_hint("해제할 장비가 없어요.", UiKit.COLOR_RED)
	_queue_refresh()
