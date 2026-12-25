extends Control
## 몬스터 상세 패널 — index.html openMonDetail()의 몬스터 헤더 + 2×2 하네스 슬롯 그리드.
## set_party_index(idx)로 대상 몬스터를 고르면:
##   좌측 카드: res://assets/sprites/m{speciesId}.png 위에 HarnessRig 라이브 미리보기 +
##             이름 · 레벨 · 속성 · 신뢰도 · HP/능력치.
##   우측:     2×2 장비 슬롯 그리드(head·body·gloves·legs) — 등급 테두리/빈 슬롯 표시.
##   하단:     스킬 습득 목록 — BattleRules.get_learnset()의 레벨·스킬·원천(source)을
##             장착(골드) / 보유(하늘) / Lv.X 해금(회색, 잠김)으로 구분 표시.
## 슬롯 카드 탭 → slot_selected(party_idx, slot). 닫기 → closed().
## GameState.party_changed를 구독해 자동 새로고침한다.

signal closed()
signal slot_selected(party_idx: int, slot: String)

const UiKit = preload("res://scripts/ui/ui_style.gd")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const RIG_SCENE: PackedScene = preload("res://scenes/gear/HarnessRig.tscn")

var party_index: int = -1

var _shell_ready: bool = false
var _title_label: Label
var _evolve_btn: Button
## 진화 확인을 기다리는 도트몬 uid — 되돌릴 수 없어 같은 버튼을 두 번 눌러야 진화한다.
var _evolve_confirm_uid: String = ""
## 맨 앞으로 · 잠금 · 놓아주기 버튼 줄과, 그 자리에 대신 뜨는 놓아주기 확인 줄
var _manage_row: HBoxContainer
var _front_btn: Button
var _lock_btn: Button
var _release_btn: Button
var _release_row: HBoxContainer
var _release_label: Label
var _release_yes: Button
var _release_no: Button
var _release_asking: bool = false
var _empty_label: Label
var _body_row: HBoxContainer
var _sprite_rect: TextureRect
var _rig_holder: Node2D
var _rig: Variant = null
var _meta_row: HBoxContainer
var _hp_label: Label
var _hp_bar: ProgressBar
var _trust_label: Label
var _trust_bar: ProgressBar
var _stat_label: Label
var _slot_grid: GridContainer
var _bonus_label: Label
var _skill_section: VBoxContainer
var _skill_title: Label
var _skill_count: Label
var _skill_grid: GridContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_shell()
	_shell_ready = true
	GameState.party_changed.connect(_on_party_changed)
	_refresh()


## 표시할 파티 인덱스 지정 (-1이면 빈 상태).
func set_party_index(idx: int) -> void:
	party_index = idx
	_evolve_confirm_uid = ""
	_release_asking = false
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
	outer.add_theme_constant_override("margin_top", 6)
	outer.add_theme_constant_override("margin_bottom", 6)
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

	_title_label = UiKit.make_label("몬스터 상세", 14, UiKit.COLOR_TEXT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(_title_label)

	_evolve_btn = UiKit.make_button("", true)
	_evolve_btn.pressed.connect(_on_evolve_pressed)
	title_row.add_child(_evolve_btn)

	_build_manage_rows(title_row)

	var close_btn := UiKit.make_button("목록")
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

	# ---- 좌측: 라이브 미리보기 카드 ----
	var left_card := PanelContainer.new()
	left_card.custom_minimum_size = Vector2(158, 0)
	left_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_card.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 14, UiKit.COLOR_CARD_BG, 8, 4))
	_body_row.add_child(left_card)

	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 4)
	left_col.alignment = BoxContainer.ALIGNMENT_CENTER
	left_card.add_child(left_col)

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

	_meta_row = HBoxContainer.new()
	_meta_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_meta_row.add_theme_constant_override("separation", 4)
	left_col.add_child(_meta_row)

	_hp_label = UiKit.make_label("", 11, UiKit.COLOR_TEXT)
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(_hp_label)

	_hp_bar = UiKit.make_bar(0.0, 1.0, UiKit.COLOR_HP_FILL, 6.0)
	left_col.add_child(_hp_bar)

	_trust_label = UiKit.make_label("", 10, UiKit.COLOR_TEXT_MUTED)
	_trust_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_trust_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_col.add_child(_trust_label)

	_trust_bar = UiKit.make_bar(0.0, 100.0, UiKit.COLOR_TRUST_FILL, 5.0)
	left_col.add_child(_trust_bar)

	_stat_label = UiKit.make_label("", 10, UiKit.COLOR_TEXT_MUTED)
	_stat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(_stat_label)

	# ---- 우측: 2×2 하네스 슬롯 그리드 ----
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 5)
	_body_row.add_child(right_col)

	var section := UiKit.make_label("하네스 장비 (머리 · 몸 · 장갑 · 다리) — 탭해서 장착 / 변경", 11, UiKit.COLOR_GOLD_SOFT)
	right_col.add_child(section)

	_slot_grid = GridContainer.new()
	_slot_grid.columns = 2
	_slot_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slot_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_slot_grid.add_theme_constant_override("h_separation", 6)
	_slot_grid.add_theme_constant_override("v_separation", 6)
	right_col.add_child(_slot_grid)

	_bonus_label = UiKit.make_label("", 10, UiKit.COLOR_TEXT_MUTED)
	right_col.add_child(_bonus_label)

	_build_skill_section(column)


func _build_manage_rows(title_row: HBoxContainer) -> void:
	_manage_row = HBoxContainer.new()
	_manage_row.add_theme_constant_override("separation", 6)
	title_row.add_child(_manage_row)
	_front_btn = UiKit.make_button("맨 앞으로")
	_front_btn.pressed.connect(_on_front_pressed)
	_manage_row.add_child(_front_btn)
	_lock_btn = UiKit.make_button("")
	_lock_btn.pressed.connect(func() -> void: GameState.toggle_lock(party_index))
	_manage_row.add_child(_lock_btn)
	_release_btn = UiKit.make_button("놓아주기")
	_release_btn.pressed.connect(_set_release_asking.bind(true))
	_manage_row.add_child(_release_btn)

	# 취소를 놓아주기 버튼이 있던 오른쪽 끝에 두어, 실수로 두 번 눌러도 놓아주지 않게 한다.
	_release_row = HBoxContainer.new()
	_release_row.add_theme_constant_override("separation", 6)
	title_row.add_child(_release_row)
	_release_label = UiKit.make_label("", 11, UiKit.COLOR_GOLD_SOFT)
	_release_row.add_child(_release_label)
	_release_yes = UiKit.make_button("놓아주기", false, true)
	_release_yes.pressed.connect(_on_release_confirmed)
	_release_row.add_child(_release_yes)
	_release_no = UiKit.make_button("")
	_release_no.pressed.connect(_set_release_asking.bind(false))
	_release_row.add_child(_release_no)


func _set_release_asking(asking: bool) -> void:
	_release_asking = asking
	_evolve_confirm_uid = ""
	_refresh_evolve_button()
	_refresh_manage_rows()


func _on_front_pressed() -> void:
	var idx := party_index
	party_index = 0
	GameState.move_to_front(idx)


func _on_release_confirmed() -> void:
	if GameState.release_mon(party_index) == "":
		Sound.play("coin")
		closed.emit()


func _refresh_manage_rows() -> void:
	var mon := _current_mon()
	_release_row.visible = _release_asking and not mon.is_empty()
	# 진화 확인 문구가 길어서 확인하는 동안은 자리를 비켜 준다.
	_manage_row.visible = not _release_asking and not mon.is_empty() and _evolve_confirm_uid == ""
	if mon.is_empty():
		return
	_front_btn.disabled = party_index == 0
	_lock_btn.text = "잠금 풀기" if GameState.is_locked(mon) else "잠그기"
	var error := GameState.release_error(party_index)
	_release_yes.visible = error == ""
	_release_no.text = "취소" if error == "" else "확인"
	_release_label.text = error if error != "" else "되돌릴 수 없어요. +%dG, 장비는 가방으로" % GameState.release_value(mon)


func _build_skill_section(parent: VBoxContainer) -> void:
	## 하단 스킬 습득 목록: 4열 × 최대 2행(종 1·2·3·12는 8행, 종 4~11은 7행)으로 높이를 아껴
	## 640×360 화면 안에서 기존 장비 그리드와 함께 들어가게 한다.
	_skill_section = VBoxContainer.new()
	_skill_section.add_theme_constant_override("separation", 3)
	_skill_section.visible = false
	parent.add_child(_skill_section)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	_skill_section.add_child(header)

	_skill_title = UiKit.make_label("스킬 습득", 10, UiKit.COLOR_GOLD_SOFT)
	_skill_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_skill_title)

	_skill_count = UiKit.make_label("", 10, UiKit.COLOR_TEXT_MUTED)
	_skill_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_skill_count)

	_skill_grid = GridContainer.new()
	_skill_grid.columns = 4
	_skill_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skill_grid.add_theme_constant_override("h_separation", 4)
	_skill_grid.add_theme_constant_override("v_separation", 3)
	_skill_section.add_child(_skill_grid)


func _on_evolve_pressed() -> void:
	var uid := str(_current_mon().get("uid", ""))
	if _evolve_confirm_uid != uid:
		_evolve_confirm_uid = uid
		_refresh_evolve_button()
		_refresh_manage_rows()
		return
	_evolve_confirm_uid = ""
	if GameState.evolve_mon(party_index) == "":
		Sound.play("evolve")


func _refresh_evolve_button() -> void:
	var mon := _current_mon()
	var evo := BattleRules.evolution_of(mon)
	_evolve_btn.visible = not evo.is_empty() and not _release_asking
	if evo.is_empty():
		return
	_evolve_btn.disabled = not BattleRules.can_evolve(mon)
	if _evolve_btn.disabled:
		_evolve_btn.text = "Lv.%d 진화" % int(evo["level"])
	elif _evolve_confirm_uid == str(mon.get("uid", "")):
		var next: Dictionary = GameData.get_species(int(evo["to"]))
		_evolve_btn.text = "%s(%s)로 진화할까요? 한 번 더 누르세요" % [str(next["name"]), str(UiKit.element_info(str(next["el"])).get("name", ""))]
	else:
		_evolve_btn.text = "진화하기"


func _on_close_pressed() -> void:
	closed.emit()


func _on_party_changed() -> void:
	if _shell_ready:
		_refresh()


func _on_slot_clicked(slot: String) -> void:
	if party_index >= 0 and party_index < GameState.party.size():
		slot_selected.emit(party_index, slot)


func _current_mon() -> Dictionary:
	if party_index < 0 or party_index >= GameState.party.size():
		return {}
	var raw: Variant = GameState.party[party_index]
	if raw is Dictionary:
		var mon: Dictionary = raw
		return mon
	return {}


func _refresh() -> void:
	if not _shell_ready:
		return
	var mon := _current_mon()
	var has_mon := not mon.is_empty()
	_empty_label.visible = not has_mon
	_refresh_evolve_button()
	_refresh_manage_rows()
	_body_row.visible = has_mon
	if not has_mon:
		_title_label.text = "몬스터 상세"
		_clear_rig()
		_skill_section.visible = false
		UiKit.clear_children(_skill_grid)
		return

	var species_id := int(mon.get("speciesId", 1))
	var mon_name := str(mon.get("name", "?"))
	var level := int(mon.get("level", 1))
	_title_label.text = "%s 상세" % mon_name

	_sprite_rect.texture = UiKit.load_species_texture(species_id, bool(mon.get("rare", false)))
	_apply_rig(species_id, UiKit.mon_harness(mon))

	UiKit.clear_children(_meta_row)
	var el_id := str(GameData.get_species(species_id).get("el", "neutral"))
	var el_info := UiKit.element_info(el_id)
	var el_col := UiKit.element_color(el_id)
	_meta_row.add_child(UiKit.make_label("Lv.%d" % level, 12, UiKit.COLOR_TEXT_MUTED))
	_meta_row.add_child(UiKit.make_pill(str(el_info.get("name", el_id)), 10, el_col, el_col,
		Color(el_col.r, el_col.g, el_col.b, 0.22), 9))
	if bool(mon.get("rare", false)):
		_meta_row.add_child(UiKit.make_rare_pill(10))

	var max_hp := int(mon.get("maxHp", 1))
	var hp := int(mon.get("hp", 0))
	_hp_label.text = "HP %d / %d" % [hp, max_hp]
	_hp_bar.max_value = maxf(1.0, float(max_hp))
	_hp_bar.value = clampf(float(hp), 0.0, _hp_bar.max_value)

	var trust := int(mon.get("trust", 0))
	_trust_label.text = "신뢰도 %d/100 · 배율 ×%.2f" % [trust, UiKit.trust_multiplier(trust)]
	_trust_bar.value = clampf(float(trust), 0.0, 100.0)

	_stat_label.text = "공 %d · 방 %d · 속 %d" % [
		int(mon.get("atk", 0)),
		int(mon.get("def", 0)),
		int(mon.get("spd", 0)),
	]

	UiKit.clear_children(_slot_grid)
	var harness := UiKit.mon_harness(mon)
	for slot in UiKit.SLOT_ORDER:
		var entry: Variant = harness.get(slot)
		_slot_grid.add_child(_make_slot_card(str(slot), entry))

	var bonus := UiKit.harness_summary(mon)
	_bonus_label.text = "하네스 합산: 생+%d · 공+%d · 방+%d" % [
		int(bonus["hp"]),
		int(bonus["atk"]),
		int(bonus["def"]),
	]

	_refresh_skills(mon, species_id, level)


func _refresh_skills(mon: Dictionary, species_id: int, level: int) -> void:
	## BattleRules.get_learnset()의 행({level, skill_id, kind, source})을 그대로 읽어
	## 장착 슬롯 · 파우치 보유 · 미해금(Lv.X 해금) 상태를 카드로 그린다.
	UiKit.clear_children(_skill_grid)
	var rows: Array = BattleRules.get_learnset(species_id)
	if rows.is_empty():
		_skill_section.visible = false
		return
	_skill_section.visible = true

	var equipped_ids := {}
	for key in ["single", "aoe"]:
		var raw: Variant = mon.get(key, [])
		if raw is Array:
			var arr: Array = raw
			for sid in arr:
				if str(sid) != "":
					equipped_ids[str(sid)] = true
	var pouch_ids := {}
	var pouch_raw: Variant = mon.get("pouch", [])
	if pouch_raw is Array:
		var pouch: Array = pouch_raw
		for sid in pouch:
			if str(sid) != "":
				pouch_ids[str(sid)] = true

	var mon_level := clampi(level, 1, BattleRules.MAX_LEVEL)
	var unlocked_count := 0
	for raw_row in rows:
		if not (raw_row is Dictionary):
			continue
		var row: Dictionary = raw_row
		if int(row.get("level", 1)) <= mon_level:
			unlocked_count += 1
		_skill_grid.add_child(_make_skill_card(row, mon_level, equipped_ids, pouch_ids))

	_skill_title.text = "스킬 습득 (Lv.%d / 최대 %d)" % [mon_level, BattleRules.MAX_LEVEL]
	_skill_count.text = "해금 %d / %d" % [unlocked_count, rows.size()]


func _make_skill_card(row: Dictionary, mon_level: int, equipped_ids: Dictionary,
		pouch_ids: Dictionary) -> PanelContainer:
	var unlock_level := int(row.get("level", 1))
	var skill_id := str(row.get("skill_id", ""))
	var source := str(row.get("source", ""))
	var skill: Dictionary = GameData.get_skill(skill_id)
	var skill_name := str(skill.get("name", skill_id))
	var is_equipped := equipped_ids.has(skill_id)
	var is_unlocked := unlock_level <= mon_level

	var border := UiKit.COLOR_BORDER_FAINT
	var bg := Color(0.04, 0.06, 0.085, 0.55)
	var name_col := UiKit.COLOR_TEXT_DIM
	var status_text := "Lv.%d 해금" % unlock_level
	var status_col := UiKit.COLOR_TEXT_DIM
	if is_equipped:
		border = Color(UiKit.COLOR_GOLD.r, UiKit.COLOR_GOLD.g, UiKit.COLOR_GOLD.b, 0.8)
		bg = Color(UiKit.COLOR_GOLD.r, UiKit.COLOR_GOLD.g, UiKit.COLOR_GOLD.b, 0.12)
		name_col = UiKit.COLOR_TEXT
		status_text = "장착"
		status_col = UiKit.COLOR_GOLD
	elif is_unlocked:
		border = Color(UiKit.COLOR_CYAN.r, UiKit.COLOR_CYAN.g, UiKit.COLOR_CYAN.b, 0.45)
		bg = UiKit.COLOR_CARD_BG
		name_col = UiKit.COLOR_TEXT
		status_text = "보유" if pouch_ids.has(skill_id) else "해금"
		status_col = UiKit.COLOR_CYAN_SOFT

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UiKit.style_box(border, 1, 7, bg, 5, 1))

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 2)
	card.add_child(line)

	# 잠긴 스킬은 오른쪽 "Lv.X 해금"이 레벨을 보여주므로 왼쪽 레벨 표기는 생략한다.
	if is_unlocked:
		line.add_child(UiKit.make_label("Lv.%d" % unlock_level, 10, UiKit.COLOR_TEXT_MUTED))

	var name_label := UiKit.make_label(skill_name, 10, name_col)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(name_label)

	if source == "extraPouch":
		var tag := PanelContainer.new()
		var tag_col: Color = UiKit.COLOR_CYAN_SOFT if is_unlocked else UiKit.COLOR_TEXT_DIM
		var tag_border := Color(tag_col.r, tag_col.g, tag_col.b, 0.5)
		var tag_bg := Color(tag_col.r, tag_col.g, tag_col.b, 0.14)
		tag.add_theme_stylebox_override("panel", UiKit.style_box(tag_border, 1, 5, tag_bg, 3, 0))
		tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		tag.add_child(UiKit.make_label("보조", 10, tag_col))
		line.add_child(tag)

	line.add_child(UiKit.make_label(status_text, 10, status_col))
	UiKit.ignore_mouse_recursive(card)
	return card


func _apply_rig(species_id: int, harness: Dictionary) -> void:
	## HarnessRig.tscn 스크립트가 정상 로드됐을 때만 라이브 미리보기를 갱신한다.
	if _rig != null and _rig.has_method("set_harness"):
		_rig.set_harness(species_id, harness)


func _clear_rig() -> void:
	if _rig != null and _rig.has_method("clear_harness"):
		_rig.clear_harness()


func _make_slot_card(slot: String, entry: Variant) -> PanelContainer:
	var meta: Dictionary = UiKit.slot_meta(slot)
	var item: Dictionary = {}
	if entry is Dictionary:
		var entry_dict: Dictionary = entry
		if not entry_dict.is_empty():
			item = entry_dict
	var equipped := not item.is_empty()
	var grade := ""
	if equipped:
		grade = str(item.get("grade", "C")).to_upper()
	var grade_col: Color = UiKit.grade_color(grade) if equipped else UiKit.COLOR_BORDER_FAINT

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 74)
	var bg := UiKit.COLOR_CARD_BG if equipped else Color(0.04, 0.06, 0.085, 0.55)
	var normal := UiKit.style_box(grade_col, 2 if equipped else 1, 12, bg, 9, 5)
	var hover_border := grade_col.lightened(0.25) if equipped else UiKit.COLOR_CYAN
	var hover := UiKit.style_box(hover_border, 2, 12, UiKit.COLOR_CARD_BG_HOVER, 9, 5)
	card.add_theme_stylebox_override("panel", normal)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	col.add_child(top)
	top.add_child(UiKit.make_label(str(meta.get("icon", "[장비]")), 14, UiKit.COLOR_TEXT))
	var head_label := UiKit.make_label(str(meta.get("label", slot)), 11, UiKit.COLOR_TEXT)
	head_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(head_label)
	if equipped:
		top.add_child(UiKit.make_pill("[%s]" % grade, 10, grade_col, grade_col,
			Color(grade_col.r, grade_col.g, grade_col.b, 0.16), 8))
	else:
		top.add_child(UiKit.make_label("비어 있음", 10, UiKit.COLOR_TEXT_DIM))

	if equipped:
		var name_label := UiKit.make_label(str(item.get("name", meta.get("baseName", "하네스"))), 10, UiKit.COLOR_TEXT_MUTED)
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(name_label)
		col.add_child(UiKit.make_label(UiKit.harness_stats_text(item), 10, UiKit.COLOR_TEXT_MUTED))
	else:
		col.add_child(UiKit.make_label("장착된 장비 없음", 10, UiKit.COLOR_TEXT_DIM))

	UiKit.ignore_mouse_recursive(card)
	UiKit.set_hover_style(card, normal, hover)
	var bound_slot := slot
	UiKit.attach_click(card, func() -> void: _on_slot_clicked(bound_slot))
	return card
