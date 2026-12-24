extends Control
## 도감 — 왼쪽은 번호순 도트몬 칸, 오른쪽은 고른 도트몬의 정보.
## 기록 단계(GameState.dex_state)에 따라 보여 주는 범위가 다르다.
##   미발견: 검은 실루엣 + ???  ·  발견: 이름·속성·역할·출현 구역  ·  포획: 진화 정보까지

signal closed()

const UiKit := preload("res://scripts/ui/ui_style.gd")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")

const COLUMNS := 4
const TAP_SLOP := 8.0
const UNKNOWN_NAME := "???"
## 스프라이트 색 — 포획해야 온전한 색이 보인다.
const SPRITE_TINTS := {
	"": Color(0.0, 0.0, 0.0, 0.75),
	"seen": Color(0.45, 0.5, 0.58, 0.85),
	"caught": Color.WHITE,
}
const STATE_LABELS := {"": "미발견", "seen": "발견", "caught": "포획"}
const STATE_COLORS := {"": UiKit.COLOR_TEXT_DIM, "seen": UiKit.COLOR_CYAN_SOFT, "caught": UiKit.COLOR_GOLD}

## 종 id → 칸
var cells: Dictionary = {}
var detail: VBoxContainer
var selected_id: int = 0
var _press_pos := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	select(int(cells.keys()[0]))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


func select(species_id: int) -> void:
	selected_id = species_id
	for id in cells:
		_style_cell(id)
	_refresh_detail()


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = UiKit.COLOR_BACKDROP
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
	column.add_theme_constant_override("separation", 8)
	window.add_child(column)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	column.add_child(title_row)
	title_row.add_child(UiKit.make_label("도감", 14, UiKit.COLOR_GOLD))
	var total := GameData.species_count()
	var progress := UiKit.make_label("발견 %d/%d · 포획 %d/%d" % [GameState.dex_count("seen"), total, GameState.dex_count("caught"), total], 10, UiKit.COLOR_TEXT_MUTED)
	progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(progress)
	var close_btn := UiKit.make_button("닫기")
	close_btn.pressed.connect(func() -> void: closed.emit())
	title_row.add_child(close_btn)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	column.add_child(body)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	var ids: Array = GameData.species.keys().map(func(key: String) -> int: return int(key))
	ids.sort()
	for id in ids:
		cells[id] = _make_cell(id)
		grid.add_child(cells[id])

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(196, 0)
	card.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 14, UiKit.COLOR_CARD_BG, 10, 8))
	body.add_child(card)
	detail = VBoxContainer.new()
	detail.add_theme_constant_override("separation", 5)
	card.add_child(detail)


func _make_cell(id: int) -> PanelContainer:
	var state: String = GameState.dex_state(id)
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	cell.add_child(col)
	col.add_child(UiKit.make_label("No.%02d" % id, 8, STATE_COLORS[state]))
	col.add_child(_make_sprite(id, 44.0))
	var name_label := _centered(_shown_name(id), 9, UiKit.COLOR_TEXT_DIM if state == "" else UiKit.COLOR_TEXT)
	name_label.clip_text = true
	col.add_child(name_label)
	UiKit.ignore_mouse_recursive(cell)
	cell.mouse_filter = Control.MOUSE_FILTER_PASS
	cell.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	cell.gui_input.connect(_on_cell_input.bind(id))
	return cell


func _on_cell_input(event: InputEvent, id: int) -> void:
	## 누름 이벤트를 삼키면 터치 스크롤이 막히므로, 끌지 않고 손을 뗐을 때만 고른다.
	if not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		_press_pos = event.global_position
	elif event.global_position.distance_to(_press_pos) < TAP_SLOP:
		select(id)


func _style_cell(id: int) -> void:
	var on: bool = id == selected_id
	cells[id].add_theme_stylebox_override("panel", UiKit.style_box(
		UiKit.COLOR_CYAN if on else UiKit.COLOR_BORDER_FAINT, 1, 10,
		UiKit.COLOR_CARD_BG_HOVER if on else UiKit.COLOR_CARD_BG, 5, 3))


func _refresh_detail() -> void:
	UiKit.clear_children(detail)
	var state: String = GameState.dex_state(selected_id)
	detail.add_child(_make_sprite(selected_id, 88.0))
	detail.add_child(_centered(_shown_name(selected_id), 13, UiKit.COLOR_TEXT))

	var pills := HBoxContainer.new()
	pills.alignment = BoxContainer.ALIGNMENT_CENTER
	pills.add_theme_constant_override("separation", 4)
	detail.add_child(pills)
	_add_pill(pills, STATE_LABELS[state], STATE_COLORS[state])
	if state == "":
		detail.add_child(_paragraph("아직 만나지 못한 도트몬이에요. 여러 구역의 풀숲을 돌아다녀 보세요."))
		return

	var sp: Dictionary = GameData.get_species(selected_id)
	var el_id := str(sp.get("el", ""))
	_add_pill(pills, str(UiKit.element_info(el_id).get("name", el_id)), UiKit.element_color(el_id))
	_add_pill(pills, BattleRules.role_label(str(sp.get("role", ""))), UiKit.COLOR_TEXT_MUTED)

	var zones: Array = GameData.spawn_zones(selected_id)
	detail.add_child(UiKit.make_label("출현 구역", 10, UiKit.COLOR_GOLD_SOFT))
	detail.add_child(_paragraph("야생에서는 만날 수 없어요." if zones.is_empty() else " · ".join(PackedStringArray(zones))))

	if state != "caught":
		detail.add_child(_paragraph("포획하면 본래 색과 진화 정보를 볼 수 있어요.", UiKit.COLOR_TEXT_DIM))
		return
	var evo: Dictionary = BattleRules.evolution_of({"speciesId": selected_id})
	if not evo.is_empty():
		detail.add_child(UiKit.make_label("진화", 10, UiKit.COLOR_GOLD_SOFT))
		detail.add_child(_paragraph("Lv.%d → %s" % [int(evo["level"]), _shown_name(int(evo["to"]))]))


func _shown_name(id: int) -> String:
	return UNKNOWN_NAME if GameState.dex_state(id) == "" else str(GameData.get_species(id).get("name", UNKNOWN_NAME))


func _make_sprite(id: int, px: float) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = UiKit.load_species_texture(id)
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(px, px)
	rect.modulate = SPRITE_TINTS[GameState.dex_state(id)]
	return rect


func _add_pill(parent: Control, text: String, color: Color) -> void:
	parent.add_child(UiKit.make_pill(text, 9, color, color, Color(color, 0.16)))


func _centered(text: String, font_size: int, color: Color) -> Label:
	var label := UiKit.make_label(text, font_size, color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


func _paragraph(text: String, color: Color = UiKit.COLOR_TEXT_MUTED) -> Label:
	var label := UiKit.make_label(text, 10, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
