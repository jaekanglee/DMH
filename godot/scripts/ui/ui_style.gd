extends RefCounted
## Gear/UI 화면 공용 스타일 헬퍼 (BagPanel · MonsterDetailPanel · SlotEquipPanel · UiPreview).
## index.html의 다크 글래스모피즘 오버레이 팔레트를 StyleBoxFlat/색상 상수로 옮기고,
## GameData.harness(gradePalette·slots) 조회와 하네스 능력치 합산만 담당한다.
## 상태 변경은 하지 않으며, GameState는 각 패널이 공개 API로만 호출한다.

# ---- 색상 팔레트 (index.html CSS / harness.json gradePalette와 동일 값) ----
const COLOR_BG := Color(0.062745, 0.101961, 0.094118)          # #101a18
const COLOR_BACKDROP := Color(0.02, 0.035, 0.05, 0.72)
const COLOR_PANEL_BG := Color(0.063, 0.086, 0.11, 0.94)        # rgba(16,22,28,0.78~0.94)
const COLOR_CARD_BG := Color(0.06, 0.09, 0.12, 0.72)           # rgba(15,23,30,0.62~0.72)
const COLOR_CARD_BG_HOVER := Color(0.10, 0.16, 0.21, 0.88)
const COLOR_BORDER_SOFT := Color(1.0, 1.0, 1.0, 0.26)
const COLOR_BORDER_FAINT := Color(1.0, 1.0, 1.0, 0.16)
const COLOR_TEXT := Color(0.972549, 0.980392, 0.988235)        # #f8fafc
const COLOR_TEXT_MUTED := Color(0.796078, 0.835294, 0.882353)  # #cbd5e1
const COLOR_TEXT_DIM := Color(0.580392, 0.639216, 0.721569)    # #94a3b8
const COLOR_GOLD := Color(0.980392, 0.8, 0.082353)             # #facc15
const COLOR_GOLD_SOFT := Color(0.992157, 0.901961, 0.541176)   # #fde68a
const COLOR_CYAN := Color(0.219608, 0.741176, 0.972549)        # #38bdf8
const COLOR_CYAN_SOFT := Color(0.490196, 0.827451, 0.988235)   # #7dd3fc
const COLOR_GREEN := Color(0.290196, 0.870588, 0.501961)       # #4ade80
const COLOR_RED := Color(0.972549, 0.443137, 0.443137)         # #f87171
const COLOR_HP_FILL := Color(0.290196, 0.870588, 0.501961)     # #4ade80
const COLOR_TRUST_FILL := Color(1.0, 0.478431, 0.635294)       # #ff7aa2

## 누른 자리에서 이보다 멀리 떼면 탭이 아니라 끌기로 본다(px).
const TAP_SLOP := 8.0

const SLOT_ORDER := ["head", "body", "gloves", "legs"]
const SPRITE_DIR := "res://assets/sprites/"

## GameData.harness를 못 읽었을 때의 안전 폴백 (harness.json과 동일 값).
const FALLBACK_GRADE_COLORS := {
	"C": Color(0.611765, 0.639216, 0.686275),  # #9ca3af
	"B": Color(0.203922, 0.827451, 0.6),       # #34d399
	"A": Color(0.219608, 0.741176, 0.972549),  # #38bdf8
	"S": Color(0.980392, 0.8, 0.082353),       # #facc15
}

const FALLBACK_SLOT_META := {
	"head": {"label": "머리", "icon": "[머리]", "baseName": "수호의 머리 하네스"},
	"body": {"label": "몸", "icon": "[몸]", "baseName": "수호의 몸통 하네스"},
	"gloves": {"label": "장갑", "icon": "[장갑]", "baseName": "수호의 장갑 하네스"},
	"legs": {"label": "다리", "icon": "[다리]", "baseName": "수호의 다리 하네스"},
}

## Galmuri11이 그릴 수 없는 이모지 아이콘이 data/harness.json에 남아 있어도
## UI에는 항상 폰트 지원 텍스트 배지만 노출한다.
const SAFE_SLOT_ICONS := {
	"head": "[머리]",
	"body": "[몸]",
	"gloves": "[장갑]",
	"legs": "[다리]",
}


# ---- GameData 조회 (static에서도 안전하게 /root/GameData 노드로 접근) ----

static func game_data() -> Variant:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("GameData")
	return null


static func grade_color(grade: String) -> Color:
	var key := grade.strip_edges().to_upper()
	if key == "":
		key = "C"
	var fallback_col: Color = FALLBACK_GRADE_COLORS.get(key, FALLBACK_GRADE_COLORS["C"])
	var gd = game_data()
	if gd != null and gd.harness is Dictionary:
		var palette: Dictionary = gd.harness.get("gradePalette", {})
		var entry: Variant = palette.get(key)
		if entry is Dictionary:
			var entry_dict: Dictionary = entry
			return Color.from_string(str(entry_dict.get("main", "")), fallback_col)
	return fallback_col


static func safe_slot_icon(slot: String) -> String:
	return str(SAFE_SLOT_ICONS.get(slot, "[장비]"))


static func slot_meta(slot: String) -> Dictionary:
	var gd = game_data()
	if gd != null and gd.harness is Dictionary:
		var slots: Dictionary = gd.harness.get("slots", {})
		var entry: Variant = slots.get(slot)
		if entry is Dictionary:
			var entry_dict: Dictionary = entry
			var safe_entry: Dictionary = entry_dict.duplicate()
			safe_entry["icon"] = safe_slot_icon(slot)
			return safe_entry
	var fallback: Variant = FALLBACK_SLOT_META.get(slot)
	if fallback is Dictionary:
		var fallback_dict: Dictionary = fallback
		return fallback_dict
	return {"label": slot, "icon": safe_slot_icon(slot), "baseName": "수호의 하네스"}


static func slot_label(slot: String) -> String:
	return str(slot_meta(slot).get("label", slot))


static func element_info(el_id: String) -> Dictionary:
	var gd = game_data()
	if gd != null:
		var info: Variant = gd.get_element(el_id)
		if info is Dictionary:
			var info_dict: Dictionary = info
			return info_dict
	return {"name": el_id, "color": "#7d8590", "cls": ""}


static func element_color(el_id: String) -> Color:
	var info := element_info(el_id)
	return Color.from_string(str(info.get("color", "#7d8590")), COLOR_TEXT_DIM)


static func species_sprite_path(species_id: int, rare: bool = false) -> String:
	## rare: 색이 다른 희귀 개체 그림(tools/build_rare_sprites.gd가 만든다).
	return "%s%sm%d.png" % [SPRITE_DIR, "rare/" if rare else "", species_id]


static func load_species_texture(species_id: int, rare: bool = false) -> Texture2D:
	var path := species_sprite_path(species_id, rare)
	if ResourceLoader.exists(path):
		var tex: Resource = load(path)
		if tex is Texture2D:
			return tex as Texture2D
	return null


# ---- StyleBox / 위젯 생성 헬퍼 ----

static func style_box(border: Color, border_width: int = 1, radius: int = 14,
		bg: Color = COLOR_CARD_BG, pad_h: int = 8, pad_v: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_width
	sb.border_width_right = border_width
	sb.border_width_top = border_width
	sb.border_width_bottom = border_width
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = float(pad_h)
	sb.content_margin_right = float(pad_h)
	sb.content_margin_top = float(pad_v)
	sb.content_margin_bottom = float(pad_v)
	return sb


static func make_label(text: String, font_size: int, color: Color = COLOR_TEXT) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


static func make_element_pill(el_id: String, font_size: int, radius: int = 8) -> PanelContainer:
	## 어두운 카드와 금색 카드 양쪽에서 읽히도록, 속성색을 어둡게 깐 바탕에 밝힌 글자를 얹는다.
	var col := element_color(el_id)
	return make_pill(str(element_info(el_id).get("name", el_id)), font_size, col.lerp(Color.WHITE, 0.6), col,
		Color(col.darkened(0.6), 0.9), radius)


static func make_pill(text: String, font_size: int, text_color: Color, border: Color,
		bg: Color, radius: int = 9) -> PanelContainer:
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", style_box(border, 1, radius, bg, 5, 1))
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := make_label(text, font_size, text_color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pill.add_child(label)
	return pill


static func make_rare_pill(font_size: int) -> PanelContainer:
	return make_pill("희귀색", font_size, COLOR_TRUST_FILL, COLOR_TRUST_FILL, Color(COLOR_TRUST_FILL, 0.16), 8)


static func make_button(text: String, primary: bool = false, danger: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var border := COLOR_BORDER_SOFT
	var bg := Color(1.0, 1.0, 1.0, 0.10)
	var hover_bg := Color(1.0, 1.0, 1.0, 0.18)
	if primary:
		border = COLOR_CYAN
		bg = Color(0.22, 0.74, 0.97, 0.28)
		hover_bg = Color(0.22, 0.74, 0.97, 0.42)
	elif danger:
		border = Color(0.988, 0.647, 0.647, 0.9)
		bg = Color(0.86, 0.15, 0.15, 0.8)
		hover_bg = Color(0.9, 0.25, 0.25, 0.9)
	btn.add_theme_stylebox_override("normal", style_box(border, 1, 9, bg, 8, 3))
	btn.add_theme_stylebox_override("hover", style_box(border, 1, 9, hover_bg, 8, 3))
	btn.add_theme_stylebox_override("pressed", style_box(COLOR_GOLD, 1, 9, hover_bg, 8, 3))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("disabled", style_box(COLOR_BORDER_FAINT, 1, 9, Color(1.0, 1.0, 1.0, 0.03), 8, 3))
	btn.add_theme_color_override("font_color", COLOR_TEXT)
	btn.add_theme_color_override("font_hover_color", COLOR_TEXT)
	btn.add_theme_color_override("font_pressed_color", COLOR_TEXT)
	btn.add_theme_color_override("font_focus_color", COLOR_TEXT)
	btn.add_theme_color_override("font_disabled_color", COLOR_TEXT_DIM)
	btn.add_theme_font_size_override("font_size", 11)
	return btn


static func make_bar(value: float, max_value: float, fill_color: Color, bar_height: float = 6.0) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = maxf(1.0, max_value)
	bar.value = clampf(value, 0.0, bar.max_value)
	bar.custom_minimum_size = Vector2(0, bar_height)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", style_box(Color(1.0, 1.0, 1.0, 0.06), 0, 3, Color(0.0, 0.0, 0.0, 0.45), 0, 0))
	bar.add_theme_stylebox_override("fill", style_box(fill_color, 0, 3, fill_color, 0, 0))
	return bar


# ---- 입력 / 정리 헬퍼 ----

static func clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


static func ignore_mouse_recursive(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			var ctrl: Control = child
			ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ignore_mouse_recursive(child)


static func set_hover_style(control: Control, normal_sb: StyleBox, hover_sb: StyleBox) -> void:
	control.mouse_entered.connect(func() -> void: control.add_theme_stylebox_override("panel", hover_sb))
	control.mouse_exited.connect(func() -> void: control.add_theme_stylebox_override("panel", normal_sb))


static func attach_click(control: Control, callback: Callable) -> void:
	## 누름 이벤트를 삼키면 스크롤 목록을 손가락으로 끌 수 없으므로 부모로 넘기고, 끌지 않고 뗐을 때만 실행한다.
	control.mouse_filter = Control.MOUSE_FILTER_PASS
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var press := {"pos": Vector2.INF}
	control.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb: InputEventMouseButton = event
			if mb.button_index != MOUSE_BUTTON_LEFT:
				return
			if mb.pressed:
				press["pos"] = mb.global_position
			elif mb.global_position.distance_to(press["pos"]) < TAP_SLOP:
				Sound.play("select")
				callback.call()
	)


# ---- 하네스 데이터 헬퍼 (index.html harnessBonus / deltaHtml 이식) ----

static func mon_harness(mon: Dictionary) -> Dictionary:
	var harness: Variant = mon.get("harness")
	if harness is Dictionary:
		var harness_dict: Dictionary = harness
		return harness_dict
	return {}


static func gear_name(item: Dictionary, fallback: String = "하네스") -> String:
	## 화면에 보이는 장비 이름 — 강화했으면 뒤에 " +3".
	var plus := int(item.get("plus", 0))
	return str(item.get("name", fallback)) + (" +%d" % plus if plus > 0 else "")


static func overflow_text(parts: int) -> String:
	## 가방이 넘쳐 자동 분해했을 때의 안내.
	if parts == 0:
		return "가방도 부품 창고도 가득 차 하네스 1개를 버렸어요."
	return "가방이 가득 차 하네스를 분해해 부품 +%d" % parts


static func harness_stats_text(item: Dictionary) -> String:
	return "생+%d · 공+%d · 방+%d" % [
		int(item.get("hp", 0)),
		int(item.get("atk", 0)),
		int(item.get("def", 0)),
	]


static func harness_summary(mon: Dictionary) -> Dictionary:
	var out := {"hp": 0, "atk": 0, "def": 0}
	var harness := mon_harness(mon)
	for slot in SLOT_ORDER:
		var entry: Variant = harness.get(slot)
		if entry is Dictionary:
			var item: Dictionary = entry
			out["hp"] = int(out["hp"]) + int(item.get("hp", 0))
			out["atk"] = int(out["atk"]) + int(item.get("atk", 0))
			out["def"] = int(out["def"]) + int(item.get("def", 0))
	return out


static func diff_triplet(label: String, cur_v: int, next_v: int) -> Dictionary:
	var delta := next_v - cur_v
	var color := COLOR_TEXT_MUTED
	if delta > 0:
		color = COLOR_GREEN
	elif delta < 0:
		color = COLOR_RED
	var sign_text := "%d" % delta
	if delta > 0:
		sign_text = "+%d" % delta
	return {
		"text": "%s %d→%d (%s)" % [label, cur_v, next_v, sign_text],
		"color": color,
		"delta": delta,
	}


static func trust_multiplier(trust: int) -> float:
	return 1.0 + float(mini(100, maxi(0, trust))) * 0.012
