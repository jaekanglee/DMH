extends Control
## 월드 HUD — index.html 상단 HUD·미니맵·구역 토스트 이식 (Gear/UI 소유, scenes/ui/WorldHud.tscn).
## WorldHud는 GameState 시그널(gold_changed · party_changed · town_discovered · base_claimed)과
## GameData.towns만 구독하며 월드 씬 내부 노드를 직접 참조하지 않는다.
## 구성:
##   좌상단: 골드 배지(400G) · 거점 수 배지(claimed_base_count() / town_count()) · 선택 구역명 pill
##   우상단: 42×28 논리 미니맵(발견 마을 파랑 · 거점 노랑 · 미발견 회색 · 보스 빨강 · 플레이어 점) + "메뉴" 버튼
##   상단 중앙: show_zone_toast(title, subtitle) — 약 2초 뒤 자동으로 사라지는 토스트
## 공개 API:
##   refresh()                                     — 상태 배지·미니맵 수동 새로고침 (안전)
##   set_zone_title(title)                         — 좌상단 구역명 pill 표시(""이면 숨김)
##   set_player_tile(tx, ty, map_w = 72, map_h = 48) — 미니맵 플레이어 마커
##   clear_player_tile()                           — 플레이어 마커 제거
##   show_zone_toast(title, subtitle = "")         — 상단 중앙 토스트
## 시그널:
##   menu_requested() — "메뉴" 버튼 (MenuDrawer를 여는 것은 호스트/Core 몫)

signal menu_requested()

const UiKit = preload("res://scripts/ui/ui_style.gd")

## index.html renderMinimap()의 논리 42×28 컴팩트 미니맵 크기(맵 72×48 비율과 동일).
const MINIMAP_SIZE := Vector2(42.0, 28.0)
const DEFAULT_MAP_W := 72
const DEFAULT_MAP_H := 48
const TOAST_FADE_IN_SEC := 0.18
const TOAST_HOLD_SEC := 2.0
const TOAST_FADE_OUT_SEC := 0.35
const BADGE_BG := Color(0.063, 0.086, 0.11, 0.72)
const BADGE_BORDER := Color(1.0, 1.0, 1.0, 0.26)
const ZONE_TEXT_COLOR := Color(1.0, 0.965, 0.788)  # #fff6c9 (원본 zone-banner 색)

var _built: bool = false
var _gold_label: Label
var _base_label: Label
var _zone_pill: PanelContainer
var _zone_label: Label
var _zone_title: String = ""
var _minimap_frame: PanelContainer
var _minimap: MinimapCanvas
var _menu_button: Button
var _toast_strip: HBoxContainer
var _toast_panel: PanelContainer
var _toast_title_label: Label
var _toast_subtitle_label: Label
var _toast_tween: Tween = null
var _player_tx: int = -1
var _player_ty: int = -1
var _player_map_w: int = DEFAULT_MAP_W
var _player_map_h: int = DEFAULT_MAP_H


## 42×28 논리 크기 컴팩트 미니맵 — GameData.towns의 마을 코어와 플레이어 타일을 그린다.
## discovered: 미발견 #94a3b8 · 발견 #60a5fa · 거점(co bases) #facc15 (원본 renderMinimap 색과 동일).
class MinimapCanvas extends Control:
	const COL_BG := Color(0.055, 0.086, 0.078, 0.62)
	const COL_BORDER := Color(1.0, 1.0, 1.0, 0.30)
	const COL_GRID := Color(1.0, 1.0, 1.0, 0.07)
	const COL_TOWN_CLAIMED := Color(0.980392, 0.8, 0.082353)          # #facc15
	const COL_TOWN_DISCOVERED := Color(0.376471, 0.647059, 0.980392)  # #60a5fa
	const COL_TOWN_HIDDEN := Color(0.580392, 0.639216, 0.721569)      # #94a3b8
	const COL_BOSS := Color(0.972549, 0.443137, 0.443137)             # #f87171
	const COL_TOWN_RING := Color(0.0, 0.0, 0.0, 0.55)
	const COL_PLAYER_FILL := Color(0.98, 0.98, 0.99)
	const COL_PLAYER_EDGE := Color(0.07, 0.07, 0.07, 0.9)
	const PLAYER_BLINK_SEC := 1.1

	var map_w: int = 72
	var map_h: int = 48
	var player_tx: int = -1
	var player_ty: int = -1
	var game_state: Node = null
	var game_data: Node = null

	var _blink_t: float = 0.0


	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(player_tx >= 0)
		queue_redraw()


	func set_player_tile(tx: int, ty: int, p_map_w: int = 72, p_map_h: int = 48) -> void:
		map_w = maxi(1, p_map_w)
		map_h = maxi(1, p_map_h)
		player_tx = tx
		player_ty = ty
		set_process(player_tx >= 0 and player_ty >= 0)
		queue_redraw()


	func _process(delta: float) -> void:
		_blink_t += delta
		queue_redraw()


	func _town_state(town_id: String) -> int:
		# 0 = 미발견, 1 = 발견, 2 = 거점 확보
		if game_state == null:
			return 0
		var bases: Variant = game_state.get("bases")
		if typeof(bases) == TYPE_DICTIONARY and bool(bases.get(town_id, false)):
			return 2
		var discovered: Variant = game_state.get("discovered")
		if typeof(discovered) == TYPE_DICTIONARY and bool(discovered.get(town_id, false)):
			return 1
		return 0


	func _tile_to_local(tx: float, ty: float) -> Vector2:
		return Vector2(
			clampf(tx / float(maxi(1, map_w)), 0.0, 1.0) * size.x,
			clampf(ty / float(maxi(1, map_h)), 0.0, 1.0) * size.y
		)


	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w <= 0.0 or h <= 0.0:
			return
		draw_rect(Rect2(Vector2.ZERO, size), COL_BG, true)
		draw_line(Vector2(w * 0.5, 1.0), Vector2(w * 0.5, h - 1.0), COL_GRID, 1.0)
		draw_line(Vector2(1.0, h * 0.5), Vector2(w - 1.0, h * 0.5), COL_GRID, 1.0)
		draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2(1.0, 1.0)), COL_BORDER, false, 1.0)

		if game_data != null:
			var towns: Variant = game_data.get("towns")
			if typeof(towns) == TYPE_DICTIONARY:
				var town_dict: Dictionary = towns
				for key in town_dict:
					var raw_entry: Variant = town_dict[key]
					if typeof(raw_entry) != TYPE_DICTIONARY:
						continue
					var town: Dictionary = raw_entry
					var raw_core: Variant = town.get("core")
					if typeof(raw_core) != TYPE_ARRAY:
						continue
					var core: Array = raw_core
					if core.size() < 2:
						continue
					var town_id := str(town.get("id", str(key)))
					var pos := _tile_to_local(float(core[0]) + 0.5, float(core[1]) + 0.5)
					var town_state := _town_state(town_id)
					var col := COL_TOWN_HIDDEN
					if town_state == 2:
						col = COL_TOWN_CLAIMED
					elif town_state == 1:
						col = COL_TOWN_DISCOVERED
					draw_circle(pos, 2.8, COL_TOWN_RING)
					draw_circle(pos, 2.0, col)

		# 구역 보스 점 (쉬는 중이면 회색)
		for boss_id in GameData.bosses:
			var spot: Array = GameData.bosses[boss_id]["tile"]
			var col := COL_BOSS if GameState.boss_rest_left(boss_id) == 0 else COL_TOWN_HIDDEN
			draw_rect(Rect2(_tile_to_local(float(spot[0]) + 0.5, float(spot[1]) + 0.5) - Vector2.ONE, Vector2(2.0, 2.0)), col)

		# 깜빡이는 플레이어 점 (원본 renderMinimap과 동일하게 주기적으로 깜빡임)
		if player_tx >= 0 and player_ty >= 0:
			var ppos := _tile_to_local(float(player_tx) + 0.5, float(player_ty) + 0.5)
			var visible_phase := fmod(_blink_t, PLAYER_BLINK_SEC) < PLAYER_BLINK_SEC * 0.55
			if visible_phase:
				draw_circle(ppos, 2.4, COL_PLAYER_EDGE)
				draw_circle(ppos, 1.6, COL_PLAYER_FILL)
			else:
				draw_arc(ppos, 1.8, 0.0, TAU, 10, Color(1.0, 1.0, 1.0, 0.45), 1.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	_built = true
	GameState.gold_changed.connect(_on_gold_changed)
	GameState.party_changed.connect(_on_party_changed)
	GameState.town_discovered.connect(_on_town_changed)
	GameState.base_claimed.connect(_on_town_changed)
	if not GameData.data_loaded.is_connected(_on_data_loaded):
		GameData.data_loaded.connect(_on_data_loaded)
	refresh()


func _build() -> void:
	# ---- 좌상단: 골드 · 거점 수 · (선택) 구역명 pill ----
	var top_left := HBoxContainer.new()
	top_left.name = "TopLeft"
	top_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_left.add_theme_constant_override("separation", 5)
	top_left.anchor_left = 0.0
	top_left.anchor_right = 0.0
	top_left.anchor_top = 0.0
	top_left.anchor_bottom = 0.0
	top_left.offset_left = 8.0
	top_left.offset_right = 8.0
	top_left.offset_top = 7.0
	top_left.offset_bottom = 7.0
	top_left.grow_horizontal = Control.GROW_DIRECTION_END
	top_left.grow_vertical = Control.GROW_DIRECTION_END
	add_child(top_left)

	var gold_pill := PanelContainer.new()
	gold_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gold_pill.add_theme_stylebox_override("panel", UiKit.style_box(Color(0.98, 0.8, 0.08, 0.5), 1, 10, BADGE_BG, 7, 2))
	top_left.add_child(gold_pill)
	_gold_label = UiKit.make_label("400G", 12, UiKit.COLOR_GOLD)
	_gold_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gold_pill.add_child(_gold_label)

	var base_pill := PanelContainer.new()
	base_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base_pill.add_theme_stylebox_override("panel", UiKit.style_box(Color(0.22, 0.74, 0.97, 0.5), 1, 10, BADGE_BG, 7, 2))
	top_left.add_child(base_pill)
	_base_label = UiKit.make_label("거점 0/3", 12, UiKit.COLOR_CYAN_SOFT)
	_base_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base_pill.add_child(_base_label)

	_zone_pill = PanelContainer.new()
	_zone_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zone_pill.add_theme_stylebox_override("panel", UiKit.style_box(Color(1.0, 0.878, 0.502, 0.55), 1, 10, BADGE_BG, 7, 2))
	_zone_pill.visible = false
	top_left.add_child(_zone_pill)
	_zone_label = UiKit.make_label("", 11, ZONE_TEXT_COLOR)
	_zone_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zone_pill.add_child(_zone_label)

	# ---- 우상단: [42×28 미니맵] [메뉴] ----
	var top_right := HBoxContainer.new()
	top_right.name = "TopRight"
	top_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_right.add_theme_constant_override("separation", 6)
	top_right.alignment = BoxContainer.ALIGNMENT_END
	top_right.anchor_left = 1.0
	top_right.anchor_right = 1.0
	top_right.anchor_top = 0.0
	top_right.anchor_bottom = 0.0
	top_right.offset_left = -8.0
	top_right.offset_right = -8.0
	top_right.offset_top = 7.0
	top_right.offset_bottom = 7.0
	top_right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top_right.grow_vertical = Control.GROW_DIRECTION_END
	add_child(top_right)

	_minimap_frame = PanelContainer.new()
	_minimap_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap_frame.add_theme_stylebox_override("panel", UiKit.style_box(Color(1.0, 1.0, 1.0, 0.30), 1, 4, BADGE_BG, 2, 2))
	_minimap_frame.custom_minimum_size = MINIMAP_SIZE + Vector2(6.0, 6.0)
	_minimap_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_minimap_frame.tooltip_text = ""
	top_right.add_child(_minimap_frame)

	_minimap = MinimapCanvas.new()
	_minimap.name = "Minimap"
	_minimap.game_state = GameState
	_minimap.game_data = GameData
	_minimap.custom_minimum_size = MINIMAP_SIZE
	_minimap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_minimap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_minimap_frame.add_child(_minimap)

	_menu_button = UiKit.make_button("메뉴")
	_menu_button.name = "MenuButton"
	_menu_button.add_theme_font_size_override("font_size", 12)
	_menu_button.custom_minimum_size = Vector2(56.0, 30.0)
	_menu_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_menu_button.tooltip_text = "메뉴 열기"
	_menu_button.pressed.connect(_on_menu_pressed)
	top_right.add_child(_menu_button)

	# ---- 상단 중앙: 구역 토스트 ----
	_toast_strip = HBoxContainer.new()
	_toast_strip.name = "ToastStrip"
	_toast_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_strip.alignment = BoxContainer.ALIGNMENT_CENTER
	_toast_strip.anchor_left = 0.0
	_toast_strip.anchor_right = 1.0
	_toast_strip.anchor_top = 0.0
	_toast_strip.anchor_bottom = 0.0
	_toast_strip.offset_left = 0.0
	_toast_strip.offset_right = 0.0
	_toast_strip.offset_top = 6.0
	_toast_strip.offset_bottom = 6.0
	_toast_strip.grow_vertical = Control.GROW_DIRECTION_END
	add_child(_toast_strip)

	_toast_panel = PanelContainer.new()
	_toast_panel.name = "Toast"
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_theme_stylebox_override("panel", UiKit.style_box(Color(1.0, 0.878, 0.502, 0.55), 1, 12, Color(0.063, 0.086, 0.11, 0.86), 12, 4))
	_toast_panel.visible = false
	_toast_strip.add_child(_toast_panel)

	var toast_col := VBoxContainer.new()
	toast_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_col.add_theme_constant_override("separation", 1)
	_toast_panel.add_child(toast_col)

	_toast_title_label = UiKit.make_label("", 12, ZONE_TEXT_COLOR)
	_toast_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_col.add_child(_toast_title_label)

	_toast_subtitle_label = UiKit.make_label("", 10, UiKit.COLOR_TEXT_MUTED)
	_toast_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_subtitle_label.visible = false
	toast_col.add_child(_toast_subtitle_label)


# ---- 공개 API ----

## 상태 배지·미니맵을 지금 상태로 다시 그린다. (_ready 이전/해제 이후에도 안전)
func refresh() -> void:
	if not _built:
		return
	_gold_label.text = "%dG" % GameState.gold
	var town_total: int = maxi(1, GameData.town_count())
	_base_label.text = "거점 %d/%d" % [GameState.claimed_base_count(), town_total]
	_zone_pill.visible = _zone_title != ""
	_zone_label.text = _zone_title
	if _minimap != null and is_instance_valid(_minimap):
		_minimap.queue_redraw()


## 좌상단에 항상 보여줄 구역명 pill. 빈 문자열이면 숨긴다.
func set_zone_title(title: String) -> void:
	_zone_title = title.strip_edges()
	if not _built:
		return
	_zone_pill.visible = _zone_title != ""
	_zone_label.text = _zone_title


func get_zone_title() -> String:
	return _zone_title


## 미니맵에 플레이어 타일 마커를 표시한다. (tx/ty는 맵 타일 좌표)
func set_player_tile(tx: int, ty: int, map_w: int = 72, map_h: int = 48) -> void:
	_player_tx = tx
	_player_ty = ty
	_player_map_w = maxi(1, map_w)
	_player_map_h = maxi(1, map_h)
	if _minimap != null and is_instance_valid(_minimap):
		_minimap.set_player_tile(tx, ty, _player_map_w, _player_map_h)


func clear_player_tile() -> void:
	_player_tx = -1
	_player_ty = -1
	if _minimap != null and is_instance_valid(_minimap):
		_minimap.set_player_tile(-1, -1, _player_map_w, _player_map_h)


## 상단 중앙 토스트 — fade in → 약 2초 유지 → fade out 후 자동 숨김.
func show_zone_toast(title: String, subtitle: String = "") -> void:
	if not _built:
		return
	_toast_title_label.text = title
	_toast_subtitle_label.text = subtitle
	_toast_subtitle_label.visible = subtitle != ""
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_panel.visible = true
	_toast_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_toast_tween = create_tween()
	_toast_tween.set_trans(Tween.TRANS_SINE)
	_toast_tween.set_ease(Tween.EASE_OUT)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 1.0, TOAST_FADE_IN_SEC)
	_toast_tween.tween_interval(TOAST_HOLD_SEC)
	_toast_tween.set_ease(Tween.EASE_IN)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, TOAST_FADE_OUT_SEC)
	_toast_tween.tween_callback(_hide_toast)


## 디버그/미리보기용 — 현재 토스트가 보이는지.
func is_toast_visible() -> bool:
	return _toast_panel != null and _toast_panel.visible


func _hide_toast() -> void:
	if _toast_panel != null and is_instance_valid(_toast_panel):
		_toast_panel.visible = false


# ---- 시그널 핸들러 ----

func _on_gold_changed(_amount: int) -> void:
	refresh()


func _on_party_changed() -> void:
	refresh()


func _on_town_changed(_town_id: String) -> void:
	refresh()


func _on_data_loaded() -> void:
	refresh()


func _on_menu_pressed() -> void:
	menu_requested.emit()
