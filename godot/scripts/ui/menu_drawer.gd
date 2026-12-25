extends Control
## 전체화면 메뉴 서랍 — index.html openMenuDrawer() 이식 (Gear/UI 소유, scenes/ui/MenuDrawer.tscn).
## WorldHud의 "메뉴" 버튼(menu_requested)을 호스트가 받아 이 씬을 연다.
## 구성:
##   헤더: "메뉴" 제목 + 닫기 버튼
##   요약 배지: 보유 골드 · 거점 수(claimed_base_count() / town_count()) · 파티 수
##   타일 4종: [파티] 파티(몬스터 상세) · [가방] 가방 · [도감] 도감 · [저장] 저장 (+ 저장 완료 피드백 토스트)
##   배경 탭 / 닫기 버튼 / Esc → closed()
## 시그널:
##   party_requested()  — 파티/몬스터 상세 열기 요청
##   bag_requested()    — 가방 열기 요청
##   dex_requested()    — 도감 열기 요청
##   save_requested()   — 저장 버튼 눌림 (GameState.save_game()을 직접 호출한 뒤에도 발생)
##   save_code_requested() — 저장 옮기기(저장 코드) 열기 요청
##   closed()           — 닫기 / 배경 탭 / Esc

signal party_requested()
signal bag_requested()
signal dex_requested()
signal save_requested()
signal save_code_requested()
signal closed()

const UiKit = preload("res://scripts/ui/ui_style.gd")

const FEEDBACK_HOLD_SEC := 1.6
const FEEDBACK_FADE_OUT_SEC := 0.35
const SUMMARY_BG := Color(0.063, 0.086, 0.11, 0.72)

var _built: bool = false
var _refresh_queued: bool = false
var _gold_label: Label
var _base_label: Label
var _party_label: Label
var _party_desc_label: Label
var _bag_desc_label: Label
var _dex_desc_label: Label
var _save_desc_label: Label
var _feedback_panel: PanelContainer
var _feedback_label: Label
var _feedback_tween: Tween = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	_built = true
	GameState.gold_changed.connect(_on_gold_changed)
	GameState.party_changed.connect(_on_state_changed)
	GameState.town_discovered.connect(_on_town_changed)
	GameState.base_claimed.connect(_on_town_changed)
	GameState.harness_bag_changed.connect(_on_state_changed)
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_close_pressed()


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = UiKit.COLOR_BACKDROP
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(_on_backdrop_gui_input)
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var outer := MarginContainer.new()
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_theme_constant_override("margin_left", 14)
	outer.add_theme_constant_override("margin_right", 14)
	outer.add_theme_constant_override("margin_top", 10)
	outer.add_theme_constant_override("margin_bottom", 10)
	add_child(outer)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var window := PanelContainer.new()
	window.name = "Window"
	window.mouse_filter = Control.MOUSE_FILTER_STOP
	window.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 16, UiKit.COLOR_PANEL_BG, 14, 10))
	outer.add_child(window)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	window.add_child(column)

	# ---- 제목 바 ----
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	column.add_child(title_row)

	var title_label := UiKit.make_label("메뉴", 16, UiKit.COLOR_GOLD)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_row.add_child(title_label)

	var code_btn := UiKit.make_button("저장 옮기기")
	code_btn.name = "SaveCodeButton"
	code_btn.pressed.connect(func() -> void: save_code_requested.emit())
	title_row.add_child(code_btn)

	var sound_btn := UiKit.make_button("")
	sound_btn.name = "SoundButton"
	var show_state := func() -> void: sound_btn.text = "소리 꺼짐" if Sound.muted else "소리 켜짐"
	show_state.call()
	sound_btn.pressed.connect(func() -> void:
		Sound.set_muted(not Sound.muted)
		show_state.call())
	title_row.add_child(sound_btn)

	var close_btn := UiKit.make_button("닫기")
	close_btn.name = "CloseButton"
	close_btn.add_theme_font_size_override("font_size", 11)
	close_btn.pressed.connect(_on_close_pressed)
	title_row.add_child(close_btn)

	# ---- 요약 배지: 골드 · 거점 · 파티 ----
	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", 6)
	column.add_child(summary_row)

	_gold_label = _add_summary_pill(summary_row, UiKit.COLOR_GOLD, Color(0.98, 0.8, 0.08, 0.5))
	_base_label = _add_summary_pill(summary_row, UiKit.COLOR_CYAN_SOFT, Color(0.22, 0.74, 0.97, 0.5))
	_party_label = _add_summary_pill(summary_row, UiKit.COLOR_TEXT_MUTED, UiKit.COLOR_BORDER_SOFT)

	var subtitle := UiKit.make_label("무엇을 열까요? — 타일을 선택하세요.", 11, UiKit.COLOR_TEXT_MUTED)
	column.add_child(subtitle)

	# ---- 액션 타일 4종 ----
	var grid := GridContainer.new()
	grid.name = "TileGrid"
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	column.add_child(grid)

	var party_tile := _make_tile("[파티]", "파티 / 몬스터 상세", UiKit.COLOR_TEXT_MUTED)
	var party_panel: PanelContainer = party_tile["tile"]
	grid.add_child(party_panel)
	_party_desc_label = party_tile["desc"]
	UiKit.attach_click(party_panel, _on_party_pressed)

	var bag_tile := _make_tile("[가방]", "가방", UiKit.COLOR_GOLD_SOFT)
	var bag_panel: PanelContainer = bag_tile["tile"]
	grid.add_child(bag_panel)
	_bag_desc_label = bag_tile["desc"]
	UiKit.attach_click(bag_panel, _on_bag_pressed)

	var dex_tile := _make_tile("[도감]", "도감", UiKit.COLOR_CYAN_SOFT)
	var dex_panel: PanelContainer = dex_tile["tile"]
	grid.add_child(dex_panel)
	_dex_desc_label = dex_tile["desc"]
	UiKit.attach_click(dex_panel, _on_dex_pressed)

	var save_tile := _make_tile("[저장]", "저장", UiKit.COLOR_TEXT_MUTED)
	var save_panel: PanelContainer = save_tile["tile"]
	grid.add_child(save_panel)
	_save_desc_label = save_tile["desc"]
	UiKit.attach_click(save_panel, _on_save_pressed)

	# ---- 저장 피드백 토스트 ----
	# 서랍(Window) 내부의 타일 그리드 아래에 자리하며, 항상 높이를 예약해 표시/숨김 시
	# 레이아웃이 흔들리지 않고 서랍 안에서 또렷하게 보이도록 한다.
	var feedback_center := CenterContainer.new()
	feedback_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feedback_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feedback_center.custom_minimum_size = Vector2(0.0, 26.0)
	column.add_child(feedback_center)

	_feedback_panel = PanelContainer.new()
	_feedback_panel.name = "FeedbackToast"
	_feedback_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_GREEN, 1, 10, Color(0.063, 0.11, 0.086, 0.92), 10, 3))
	_feedback_panel.visible = false
	feedback_center.add_child(_feedback_panel)

	_feedback_label = UiKit.make_label("", 11, UiKit.COLOR_GREEN)
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_panel.add_child(_feedback_label)

	var hint := UiKit.make_label("배경을 탭하거나 닫기를 누르면 돌아갑니다.", 10, UiKit.COLOR_TEXT_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hint)


func _add_summary_pill(parent: HBoxContainer, text_color: Color, border: Color) -> Label:
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_theme_stylebox_override("panel", UiKit.style_box(border, 1, 10, SUMMARY_BG, 7, 2))
	parent.add_child(pill)
	var label := UiKit.make_label("", 11, text_color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(label)
	return label


func _make_tile(icon_text: String, title_text: String, desc_color: Color) -> Dictionary:
	var tile := PanelContainer.new()
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tile.custom_minimum_size = Vector2(0.0, 112.0)
	var normal := UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 16, Color(1.0, 1.0, 1.0, 0.08), 10, 12)
	var hover := UiKit.style_box(UiKit.COLOR_CYAN, 2, 16, UiKit.COLOR_CARD_BG_HOVER, 10, 12)
	tile.add_theme_stylebox_override("panel", normal)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(col)

	var icon := UiKit.make_label(icon_text, 26, UiKit.COLOR_TEXT)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(icon)

	var name_label := UiKit.make_label(title_text, 13, UiKit.COLOR_TEXT)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(name_label)

	var desc := UiKit.make_label("", 10, desc_color)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(desc)

	UiKit.ignore_mouse_recursive(tile)
	UiKit.set_hover_style(tile, normal, hover)
	return {"tile": tile, "desc": desc}


# ---- 상태 새로고침 ----

func _on_state_changed() -> void:
	_queue_refresh()


func _on_gold_changed(_amount: int) -> void:
	_queue_refresh()


func _on_town_changed(_town_id: String) -> void:
	_queue_refresh()


func _queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	call_deferred("_do_queued_refresh")


func _do_queued_refresh() -> void:
	_refresh_queued = false
	refresh()


## 요약 배지·타일 설명을 지금 상태로 다시 그린다.
func refresh() -> void:
	if not _built:
		return
	var town_total: int = maxi(1, GameData.town_count())
	var claimed: int = GameState.claimed_base_count()
	var party_count: int = GameState.party.size()
	var harness_count: int = GameState.harness_bag.size()
	_gold_label.text = "%dG" % GameState.gold
	_base_label.text = "거점 %d/%d" % [claimed, town_total]
	_party_label.text = "파티 %d마리" % party_count
	_party_desc_label.text = "%d마리 보유 · 몬스터 상세" % party_count
	_bag_desc_label.text = "%dG · 장비 %d개" % [GameState.gold, harness_count]
	_dex_desc_label.text = "포획 %d/%d" % [GameState.dex_count("caught"), GameData.species_count()]
	_save_desc_label.text = "진행 상황 기록"


# ---- 입력 핸들러 ----

func _on_backdrop_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_on_close_pressed()


func _on_close_pressed() -> void:
	closed.emit()


func _on_party_pressed() -> void:
	party_requested.emit()


func _on_bag_pressed() -> void:
	bag_requested.emit()


func _on_dex_pressed() -> void:
	dex_requested.emit()


func _on_save_pressed() -> void:
	## 저장은 GameState 공개 API로 바로 수행하고, 피드백 토스트를 띄운 뒤 save_requested()도 알린다.
	## (호스트가 sfx·오버레이 닫기 등 후속 처리를 원하면 save_requested()를 구독하면 된다.)
	var ok: bool = GameState.save_game()
	if ok:
		_flash_feedback("저장 완료!", true)
	else:
		_flash_feedback("저장에 실패했어요.", false)
	save_requested.emit()


func _flash_feedback(text: String, ok: bool) -> void:
	if _feedback_panel == null:
		return
	_feedback_label.text = text
	var color := UiKit.COLOR_GREEN if ok else UiKit.COLOR_RED
	_feedback_panel.add_theme_stylebox_override("panel", UiKit.style_box(color, 1, 10, Color(0.063, 0.11, 0.086, 0.92), 10, 3))
	_feedback_label.add_theme_color_override("font_color", color)
	if _feedback_tween != null and _feedback_tween.is_valid():
		_feedback_tween.kill()
	_feedback_label.visible = true
	_feedback_panel.visible = true
	_feedback_panel.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_feedback_tween = create_tween()
	_feedback_tween.tween_interval(FEEDBACK_HOLD_SEC)
	_feedback_tween.tween_property(_feedback_panel, "modulate:a", 0.0, FEEDBACK_FADE_OUT_SEC)
	_feedback_tween.tween_callback(_hide_feedback)


func _hide_feedback() -> void:
	if _feedback_panel != null and is_instance_valid(_feedback_panel):
		_feedback_panel.visible = false


func is_feedback_visible() -> bool:
	return _feedback_panel != null and _feedback_panel.visible
