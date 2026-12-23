extends Control
## Gear/UI 3탭 가방 · 몬스터 상세 · 슬롯 장비 · WorldHud · 전체화면 메뉴 서랍 통합 스모크 테스트 씬.
## Godot 4.3 에디터에서 scenes/ui/UiPreview.tscn을 열고 F6(현재 씬 실행)으로 확인한다.
## 파티/하네스 가방이 비어 있을 때만 샘플 데이터를 채우고(기존 상태 존중),
## BagPanel · MonsterDetailPanel · SlotEquipPanel · WorldHud · MenuDrawer를 버튼으로 열어 end-to-end로 확인한다.
## 상태 변경은 GameState 공개 API(add_mon · add_harness · equip_harness)만 사용한다.

const UiKit = preload("res://scripts/ui/ui_style.gd")
const BAG_PANEL_SCENE: PackedScene = preload("res://scenes/ui/BagPanel.tscn")
const MONSTER_DETAIL_SCENE: PackedScene = preload("res://scenes/ui/MonsterDetailPanel.tscn")
const SLOT_EQUIP_SCENE: PackedScene = preload("res://scenes/ui/SlotEquipPanel.tscn")
const WORLD_HUD_SCENE: PackedScene = preload("res://scenes/ui/WorldHud.tscn")
const MENU_DRAWER_SCENE: PackedScene = preload("res://scenes/ui/MenuDrawer.tscn")

const SAMPLE_ZONES := [
	{"title": "금빛마을", "subtitle": "별빛이 내리는 첫 마을"},
	{"title": "바람 들판길", "subtitle": "구역 진입 · 야생 도트몬 출몰"},
	{"title": "별빛고원", "subtitle": "구역 진입 · 별빛 산악로"},
]

const SAMPLE_PARTY := [
	{"species_id": 1, "level": 5, "trust": 12, "hp_ratio": 0.62},
	{"species_id": 4, "level": 3, "trust": 4, "hp_ratio": 1.0},
	{"species_id": 5, "level": 2, "trust": 0, "hp_ratio": 1.0},
]

const SAMPLE_HARNESS := [
	{"slot": "head", "grade": "S", "name": "금빛마을 수호의 머리 하네스", "hp": 14, "atk": 4, "def": 12},
	{"slot": "body", "grade": "A", "name": "금빛마을 수호의 몸통 하네스", "hp": 33, "atk": 3, "def": 4},
	{"slot": "gloves", "grade": "B", "name": "금빛마을 수호의 장갑 하네스", "hp": 9, "atk": 10, "def": 3},
	{"slot": "legs", "grade": "C", "name": "금빛마을 수호의 다리 하네스", "hp": 7, "atk": 2, "def": 8},
	{"slot": "head", "grade": "B", "name": "물결항구 수호의 머리 하네스", "hp": 11, "atk": 3, "def": 9},
	{"slot": "head", "grade": "C", "name": "별빛고원 수호의 머리 하네스", "hp": 6, "atk": 2, "def": 6},
	{"slot": "gloves", "grade": "S", "name": "별빛고원 수호의 장갑 하네스", "hp": 15, "atk": 13, "def": 5},
	{"slot": "legs", "grade": "A", "name": "물결항구 수호의 다리 하네스", "hp": 12, "atk": 3, "def": 12},
]

var _roster_row: HBoxContainer
var _bag_summary: Label
var _hint_label: Label
var _overlay_layer: Control
var _active_panel: Control = null
var _world_hud: Control = null
var _toast_index: int = 0


func _ready() -> void:
	_seed_samples_if_empty()
	_build_ui()
	GameState.party_changed.connect(_on_state_changed)
	GameState.harness_bag_changed.connect(_on_state_changed)
	GameState.gold_changed.connect(_on_gold_changed)
	_refresh_roster()


# ---- 샘플 데이터 (비어 있을 때만) ----

func _seed_samples_if_empty() -> void:
	if GameState.party.is_empty():
		for entry in SAMPLE_PARTY:
			var species_id := int(entry["species_id"])
			var level := int(entry["level"])
			GameState.add_mon(_make_sample_mon(species_id, level, int(entry["trust"]), float(entry["hp_ratio"])))

	if GameState.harness_bag.is_empty():
		for entry in SAMPLE_HARNESS:
			var item: Dictionary = entry.duplicate(true)
			item["id"] = "h_sample_%s_%s" % [str(item.get("slot", "")), str(item.get("grade", ""))]
			GameState.add_harness(item)
		# 첫 몬스터에 머리 하네스 1개를 장착해 상세 화면의 '착용/빈 슬롯' 혼합 상태를 만든다.
		# add_harness는 push_front이므로 뒤에서부터 찾으면 가장 먼저 넣은 S 머리가 선택된다.
		if not GameState.party.is_empty():
			for i in range(GameState.harness_bag.size() - 1, -1, -1):
				var raw: Variant = GameState.harness_bag[i]
				if raw is Dictionary:
					var item_dict: Dictionary = raw
					if str(item_dict.get("slot", "")) == "head":
						GameState.equip_harness(0, "head", i)
						break


func _make_sample_mon(species_id: int, level: int, trust: int, hp_ratio: float) -> Dictionary:
	var sp: Dictionary = GameData.get_species(species_id)
	var iv := {"hp": 12, "atk": 14, "def": 10}
	var tm := 1.0 + float(trust) * 0.012
	# index.html calcStats() 공식(하네스 제외)
	var max_hp := int(round((float(sp.get("hp", 10)) + float(level - 1) * 6.0 + float(iv["hp"]) * 1.1) * tm))
	var atk := int(round((float(sp.get("atk", 5)) + float(level - 1) * 2.1 + float(iv["atk"]) * 0.45) * tm))
	var def := int(round((float(sp.get("def", 5)) + float(level - 1) * 1.7 + float(iv["def"]) * 0.4) * tm))
	var spd := int(round(float(sp.get("spd", 5)) + float(level - 1) * 1.4))

	var single: Array = []
	var aoe: Array = []
	var pouch: Array = []
	var sp_single: Variant = sp.get("single", [])
	if sp_single is Array:
		var sp_single_arr: Array = sp_single
		for id in sp_single_arr:
			if not single.has(id):
				single.append(id)
	var sp_aoe: Variant = sp.get("aoe", [])
	if sp_aoe is Array:
		var sp_aoe_arr: Array = sp_aoe
		for id in sp_aoe_arr:
			if not aoe.has(id):
				aoe.append(id)
	for key in ["single", "aoe", "extraPouch"]:
		var ids: Variant = sp.get(key, [])
		if ids is Array:
			var id_arr: Array = ids
			for id in id_arr:
				if not pouch.has(id):
					pouch.append(id)
	var pp_map := {}
	for id in pouch:
		var skill: Dictionary = GameData.get_skill(str(id))
		pp_map[str(id)] = int(skill.get("pp", 10))

	var mon := {
		"uid": "sample_%d_%d" % [species_id, level],
		"speciesId": species_id,
		"name": str(sp.get("name", "몬스터")),
		"level": level,
		"hp": maxi(1, int(round(float(max_hp) * clampf(hp_ratio, 0.05, 1.0)))),
		"maxHp": max_hp,
		"atk": atk,
		"def": def,
		"spd": spd,
		"exp": 0,
		"nextExp": level * 26,
		"trust": trust,
		"iv": iv,
		"ivRevealed": false,
		"single": single,
		"aoe": aoe,
		"pouch": pouch,
		"ppMap": pp_map,
		"harness": {"head": null, "body": null, "gloves": null, "legs": null},
	}
	return mon


# ---- 미리보기 UI ----

func _build_ui() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var bg := ColorRect.new()
	bg.color = UiKit.COLOR_BG
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	margin.add_child(column)

	var title := UiKit.make_label("🎒 Gear/UI 미리보기 — 3탭 가방 · 몬스터 상세 · 슬롯 장비", 16, UiKit.COLOR_GOLD)
	column.add_child(title)

	var subtitle := UiKit.make_label("샘플 데이터는 파티/하네스 가방이 비어 있을 때만 채워요. 아래 버튼으로 패널을 열어 확인하세요.", 10, UiKit.COLOR_TEXT_MUTED)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(subtitle)

	# 640px 논리 폭에서 버튼 5개가 한 줄을 넘치지 않도록 HFlowContainer로 줄바꿈한다.
	var button_row := HFlowContainer.new()
	button_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_row.add_theme_constant_override("h_separation", 6)
	button_row.add_theme_constant_override("v_separation", 4)
	column.add_child(button_row)

	var bag_btn := UiKit.make_button("🎒 가방 열기", true)
	bag_btn.add_theme_font_size_override("font_size", 11)
	bag_btn.custom_minimum_size = Vector2(0, 30)
	bag_btn.pressed.connect(_open_bag)
	button_row.add_child(bag_btn)

	var equip_btn := UiKit.make_button("🪖 슬롯 장비 열기 (선두 · 머리)", true)
	equip_btn.add_theme_font_size_override("font_size", 11)
	equip_btn.custom_minimum_size = Vector2(0, 30)
	equip_btn.pressed.connect(func() -> void: _open_slot_equip(0, "head"))
	button_row.add_child(equip_btn)

	var hud_btn := UiKit.make_button("🗺️ WorldHud 토글", true)
	hud_btn.add_theme_font_size_override("font_size", 11)
	hud_btn.custom_minimum_size = Vector2(0, 30)
	hud_btn.pressed.connect(_toggle_world_hud)
	button_row.add_child(hud_btn)

	var toast_btn := UiKit.make_button("🔔 구역 토스트")
	toast_btn.add_theme_font_size_override("font_size", 11)
	toast_btn.custom_minimum_size = Vector2(0, 30)
	toast_btn.pressed.connect(_preview_zone_toast)
	button_row.add_child(toast_btn)

	var menu_btn := UiKit.make_button("≡ 메뉴 서랍")
	menu_btn.add_theme_font_size_override("font_size", 11)
	menu_btn.custom_minimum_size = Vector2(0, 30)
	menu_btn.pressed.connect(_open_menu_drawer)
	button_row.add_child(menu_btn)

	var roster_title := UiKit.make_label("샘플 파티 (몬스터를 탭하면 상세 패널)", 10, UiKit.COLOR_GOLD_SOFT)
	column.add_child(roster_title)

	_roster_row = HBoxContainer.new()
	_roster_row.add_theme_constant_override("separation", 6)
	column.add_child(_roster_row)

	_bag_summary = UiKit.make_label("", 10, UiKit.COLOR_TEXT_MUTED)
	column.add_child(_bag_summary)

	_hint_label = UiKit.make_label("", 9, UiKit.COLOR_TEXT_DIM)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	column.add_child(_hint_label)

	_overlay_layer = Control.new()
	_overlay_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay_layer)
	_overlay_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _on_state_changed() -> void:
	_refresh_roster()


func _on_gold_changed(_amount: int) -> void:
	_refresh_roster()


func _refresh_roster() -> void:
	UiKit.clear_children(_roster_row)
	if GameState.party.is_empty():
		_roster_row.add_child(UiKit.make_label("(파티 없음)", 10, UiKit.COLOR_TEXT_DIM))
	else:
		for i in range(GameState.party.size()):
			var raw: Variant = GameState.party[i]
			if raw is Dictionary:
				var mon: Dictionary = raw
				var btn := UiKit.make_button("%s Lv.%d" % [str(mon.get("name", "?")), int(mon.get("level", 1))])
				btn.add_theme_font_size_override("font_size", 10)
				var bound_idx: int = i
				btn.pressed.connect(func() -> void: _open_monster_detail(bound_idx))
				_roster_row.add_child(btn)
	_bag_summary.text = "하네스 가방 %d / %d · 보유 골드 %dG · 파티 %d마리" % [
		GameState.harness_bag.size(),
		GameState.MAX_HARNESS_BAG,
		GameState.gold,
		GameState.party.size(),
	]
	if _hint_label.text == "":
		_hint_label.text = "가방 장비 카드 탭 → harness_selected(bag_idx), '부위 장비 화면' 버튼 → open_equip_requested(slot) 신호를 이 미리보기 씬이 받습니다. WorldHud의 ≡ 메뉴 → MenuDrawer, 파티/가방/저장 타일 → host 시그널."


# ---- 패널 열기/닫기 ----

func _open_panel(panel: Control) -> void:
	if _active_panel != null and is_instance_valid(_active_panel):
		_overlay_layer.remove_child(_active_panel)
		_active_panel.queue_free()
	_active_panel = panel
	_overlay_layer.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _on_panel_closed() -> void:
	if _active_panel != null and is_instance_valid(_active_panel):
		_overlay_layer.remove_child(_active_panel)
		_active_panel.queue_free()
		_active_panel = null
	_set_hint("패널을 닫았습니다.", UiKit.COLOR_TEXT_DIM)


func _set_hint(text: String, color: Color) -> void:
	_hint_label.text = text
	_hint_label.add_theme_color_override("font_color", color)


func _open_bag() -> void:
	var panel = BAG_PANEL_SCENE.instantiate()
	panel.closed.connect(_on_panel_closed)
	panel.harness_selected.connect(_on_bag_harness_selected)
	panel.open_equip_requested.connect(_on_bag_open_equip_requested)
	_open_panel(panel)
	_set_hint("가방 열림 — 소모품 탭에서 아이템을, 장비 탭에서 하네스 카드를 탭해 보세요.", UiKit.COLOR_CYAN_SOFT)


func _on_bag_harness_selected(bag_idx: int) -> void:
	_set_hint("harness_selected(bag_idx=%d) 수신 — 장착 대상 선택 UI는 호스트(메인 씬) 몫입니다. (파티 %d마리)" % [bag_idx, GameState.party.size()], UiKit.COLOR_CYAN_SOFT)


func _on_bag_open_equip_requested(slot: String) -> void:
	_set_hint("open_equip_requested(slot=%s) 수신 — 선두 몬스터의 %s 장비 화면을 엽니다." % [slot, UiKit.slot_label(slot)], UiKit.COLOR_CYAN_SOFT)
	_open_slot_equip(0, slot)


func _open_monster_detail(party_idx: int) -> void:
	var panel = MONSTER_DETAIL_SCENE.instantiate()
	panel.closed.connect(_on_panel_closed)
	panel.slot_selected.connect(_on_detail_slot_selected)
	_open_panel(panel)
	panel.set_party_index(party_idx)
	_set_hint("몬스터 상세 열림 — 2×2 하네스 슬롯을 탭하면 slot_selected 신호가 발생합니다.", UiKit.COLOR_CYAN_SOFT)


func _on_detail_slot_selected(party_idx: int, slot: String) -> void:
	_set_hint("slot_selected(party_idx=%d, slot=%s) 수신 — 슬롯 장비 화면을 엽니다." % [party_idx, slot], UiKit.COLOR_CYAN_SOFT)
	_open_slot_equip(party_idx, slot)


func _open_slot_equip(party_idx: int, slot: String) -> void:
	var panel = SLOT_EQUIP_SCENE.instantiate()
	panel.closed.connect(_on_panel_closed)
	_open_panel(panel)
	panel.set_target(party_idx, slot)
	_set_hint("슬롯 장비 열림 — 후보에 마우스를 올리거나 탭하면 왼쪽 미리보기가 바뀝니다.", UiKit.COLOR_CYAN_SOFT)


# ---- WorldHud · MenuDrawer 스모크 테스트 ----

func _toggle_world_hud() -> void:
	if _world_hud != null and is_instance_valid(_world_hud):
		_overlay_layer.remove_child(_world_hud)
		_world_hud.queue_free()
		_world_hud = null
		_set_hint("WorldHud 숨김 — 다시 누르면 미니맵·배지·토스트를 표시합니다.", UiKit.COLOR_TEXT_DIM)
		return
	_world_hud = WORLD_HUD_SCENE.instantiate()
	_world_hud.menu_requested.connect(_open_menu_drawer)
	_overlay_layer.add_child(_world_hud)
	_overlay_layer.move_child(_world_hud, 0)
	_world_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_world_hud.set_zone_title("금빛마을")
	_world_hud.set_player_tile(GameState.tx, GameState.ty)
	_world_hud.show_zone_toast("금빛마을", "별빛이 내리는 첫 마을")
	_set_hint("WorldHud 표시 — 좌상단 골드/거점 배지, 우상단 42×28 미니맵 + ≡ 메뉴(→ MenuDrawer), 상단 중앙 토스트(~2초 후 자동 숨김).", UiKit.COLOR_CYAN_SOFT)


func _preview_zone_toast() -> void:
	if _world_hud == null or not is_instance_valid(_world_hud):
		_toggle_world_hud()
	if _world_hud == null or not is_instance_valid(_world_hud):
		return
	var zone: Dictionary = SAMPLE_ZONES[_toast_index % SAMPLE_ZONES.size()]
	_toast_index += 1
	var title := str(zone["title"])
	_world_hud.set_zone_title(title)
	_world_hud.set_player_tile(GameState.tx, GameState.ty)
	_world_hud.show_zone_toast(title, str(zone["subtitle"]))
	_set_hint("show_zone_toast(\"%s\", \"%s\") 호출 — 약 2초 뒤 자동으로 사라집니다." % [title, str(zone["subtitle"])], UiKit.COLOR_CYAN_SOFT)


func _open_menu_drawer() -> void:
	var panel = MENU_DRAWER_SCENE.instantiate()
	panel.closed.connect(_on_panel_closed)
	panel.party_requested.connect(_on_menu_party_requested)
	panel.bag_requested.connect(_on_menu_bag_requested)
	panel.save_requested.connect(_on_menu_save_requested)
	_open_panel(panel)
	_set_hint("메뉴 서랍 열림 — 파티/몬스터 상세 · 가방 · 저장 타일과 닫기(배경 탭/Esc)를 확인하세요.", UiKit.COLOR_CYAN_SOFT)


func _on_menu_party_requested() -> void:
	if GameState.party.is_empty():
		_set_hint("party_requested() 수신 — 파티가 비어 있어 몬스터 상세를 열 수 없습니다.", UiKit.COLOR_RED)
		return
	_open_monster_detail(0)
	_set_hint("party_requested() 수신 — 선두 몬스터 상세 패널을 엽니다.", UiKit.COLOR_CYAN_SOFT)


func _on_menu_bag_requested() -> void:
	_open_bag()
	_set_hint("bag_requested() 수신 — 가방(소모품 탭, 별빛볼 전투용 포함)을 엽니다.", UiKit.COLOR_CYAN_SOFT)


func _on_menu_save_requested() -> void:
	# 저장 성공/실패 피드백은 MenuDrawer 내부 토스트(FeedbackToast)가 표시한다.
	# 서랍 뒤의 _hint_label은 가려져 보이지 않으므로 갱신하지 않는다(PR #9 비차단 메모 반영).
	pass
