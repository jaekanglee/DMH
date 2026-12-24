extends Node2D
## 전투·디펜스 공용 몬스터 표시 노드 — 종족 스프라이트 + HarnessRig + 그림자 + HP바 + 선택 링.
## HarnessRig 기본값(show_part_overlays = false)에서는 파츠 덧씌우기 없이 원본 스프라이트 +
## 착용 장비 최고 등급(B/A/S) 오라·반짝이만 그려진다. 이 노드는 파츠를 따로 그리지 않는다.
##
## 전투(battle.gd)에서는 set_turn_indicator("ally" | "enemy")로 현재 턴 유닛을 강조한다:
## 발밑 이중 발광 링(외곽 소프트 글로우 + 선명한 내측 링, 펄스) + 머리 위 황금 ▼ 화살표(바운스).
## set_dimmed(true)는 비활성 유닛을 차분한 톤으로 낮춰 현재 턴과 대비한다(flash 후에도 톤 복귀).
## set_targetable(true)는 별빛볼 대상 지정 모드에서 적 유닛 위에 시안·골드 점선 타깃 링 + 머리 위 화살표를 그린다.
## 디펜스(defense.gd)는 turn_indicator·targetable을 쓰지 않으므로("none"/false) 기존 모습 그대로다.
##
## 원점은 유닛의 발밑 중앙. 좌우 반전은 facing(-1)을 주면
## 내부 Visual 노드의 scale.x를 뒤집어 스프라이트·하네스 앵커가 함께 반전된다(HarnessRig 규약).
## 필드(디펜스)에서는 부모 Field의 스케일이 그대로 적용되므로 모델·수치는 논리 단위다.

const RIG_SCENE: PackedScene = preload("res://scenes/gear/HarnessRig.tscn")
const SPRITE_DIR := "res://assets/sprites/"

var mon: Dictionary = {}
var sprite_scale := 0.625
var facing := 1
var ally := true
var show_hp := true
var hp_width := 22.0
var hp_height := 3.5
var hp_offset_y := -40.0
var hp_fixed_color := Color(0.0, 0.0, 0.0, 0.0)  # alpha 0이면 자동(아군 비율/적 빨강)
var shadow_size := Vector2(16.0, 5.0)
var shadow_y := 24.0
var ring_size := Vector2(17.0, 6.0)
var selected := false
var turn_indicator: String = "none"  # "none" | "ally" | "enemy"
var targetable := false  # 별빛볼 대상 지정 모드 강조
var dimmed := false

var _visual: Node2D = null
var _sprite: Sprite2D = null
var _rig: Variant = null
var _hp_back: ColorRect = null
var _hp_fill: ColorRect = null
var _flash_tween: Tween = null
var _move_tween: Tween = null
var _tone: Color = Color.WHITE
var _pulse_t: float = 0.0
var _flashing: bool = false
const DIM_TONE := Color(0.72, 0.75, 0.83, 1.0)


func setup(p_mon: Dictionary, p_scale: float, p_facing: int, p_show_hp: bool = true) -> void:
	mon = p_mon
	sprite_scale = p_scale
	facing = p_facing
	show_hp = p_show_hp
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_if_needed()
	refresh()


func _build_if_needed() -> void:
	if _visual != null:
		return
	_visual = Node2D.new()
	_visual.name = "Visual"
	_visual.scale = Vector2(float(facing) * sprite_scale, sprite_scale)
	_visual.modulate = _tone
	add_child(_visual)

	_sprite = Sprite2D.new()
	_sprite.name = "Body"
	_sprite.centered = true
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_visual.add_child(_sprite)

	_rig = RIG_SCENE.instantiate()
	_rig.name = "HarnessRig"
	_rig.position = Vector2(-48.0, -48.0)  # 96×96 캔버스 좌상단을 스프라이트 중심에 맞춤
	# show_part_overlays는 기본 false(파츠 덧씌우기 OFF) — 등급 오라/반짝이만 표시된다.
	_visual.add_child(_rig)

	_hp_back = ColorRect.new()
	_hp_back.name = "HpBack"
	_hp_back.color = Color(0.0, 0.0, 0.0, 0.6)
	_hp_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_back)
	_hp_fill = ColorRect.new()
	_hp_fill.name = "HpFill"
	_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_fill)


func refresh() -> void:
	if _visual == null:
		return
	_apply_visual_scale()
	var sid := int(mon.get("speciesId", 1))
	var path := SPRITE_DIR + "m%d.png" % sid
	if ResourceLoader.exists(path) and _sprite != null:
		_sprite.texture = load(path)
	var harness: Variant = mon.get("harness")
	if _rig != null and _rig.has_method("set_harness"):
		_rig.set_harness(sid, harness if typeof(harness) == TYPE_DICTIONARY else {})
	refresh_hp()
	queue_redraw()


func refresh_hp() -> void:
	if _hp_back == null:
		return
	var hp := float(mon.get("hp", 0))
	var max_hp := maxf(1.0, float(mon.get("maxHp", 1)))
	var ratio := clampf(hp / max_hp, 0.0, 1.0)
	var visible_bar := show_hp and hp > 0.0
	_hp_back.visible = visible_bar
	_hp_fill.visible = visible_bar
	if not visible_bar:
		return
	_hp_back.position = Vector2(-hp_width * 0.5, hp_offset_y)
	_hp_back.size = Vector2(hp_width, hp_height)
	_hp_fill.position = _hp_back.position
	_hp_fill.size = Vector2(round(hp_width * ratio), hp_height)
	var col := hp_fixed_color
	if col.a <= 0.0:
		if ally:
			if ratio > 0.5:
				col = Color("#4ade80")
			elif ratio > 0.25:
				col = Color("#facc15")
			else:
				col = Color("#ef4444")
		else:
			col = Color("#f87171")
	_hp_fill.color = col


func set_selected(on: bool) -> void:
	if selected == on:
		return
	selected = on
	queue_redraw()


func set_turn_indicator(state: String) -> void:
	## "none" | "ally"(황금 링·화살표) | "enemy"(코랄/레드 링·화살표).
	if state != "ally" and state != "enemy":
		state = "none"
	if turn_indicator == state:
		return
	turn_indicator = state
	if state == "none":
		_pulse_t = 0.0
	_apply_visual_scale()
	queue_redraw()


static func arrow_top_for(p_hp_offset_y: float) -> float:
	## 머리 위 ▼ 화살표 윗끝(최대 바운스 4.5 + 외곽선 3 포함) — 발밑 원점 기준 음수.
	return p_hp_offset_y - 15.0 - 4.5 - 3.0


static func ring_bottom_for(p_shadow_y: float, p_ring_size: Vector2) -> float:
	## 발밑 이중 링 아랫끝(최대 펄스 1.1 + 선 굵기 절반 3.5 포함) — 발밑 원점 기준 양수.
	return p_shadow_y + p_ring_size.y * 1.5 * 1.1 + 3.5


func footprint_top() -> float:
	return arrow_top_for(hp_offset_y)


func footprint_bottom() -> float:
	return ring_bottom_for(shadow_y, ring_size)


func set_targetable(on: bool) -> void:
	## 별빛볼 대상 지정 모드: 생존 적 위에 탭 가능한 타깃 강조를 켠다.
	if targetable == on:
		return
	targetable = on
	if not on and turn_indicator == "none":
		_pulse_t = 0.0
	queue_redraw()


func set_dimmed(on: bool) -> void:
	## 비활성 유닛을 차분한 톤으로 낮춘다. 피격 flash 중이면 flash가 끝날 때 현재 톤으로 복귀한다.
	if dimmed == on:
		return
	dimmed = on
	_tone = DIM_TONE if on else Color.WHITE
	if _visual != null and not _flashing:
		_visual.modulate = _tone
	_apply_visual_scale()
	queue_redraw()


func _apply_visual_scale() -> void:
	if _visual == null:
		return
	var k := 1.0
	if turn_indicator != "none":
		k = 1.08  # 현재 턴 유닛은 살짝 크게
	elif dimmed:
		k = 0.95  # 비활성 유닛은 살짝 작게
	_visual.scale = Vector2(float(facing) * sprite_scale * k, sprite_scale * k)


func _process(delta: float) -> void:
	if turn_indicator == "none" and not targetable:
		return
	_pulse_t += delta
	queue_redraw()


func flash(duration: float = 0.2) -> void:
	if _visual == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flashing = true
	_visual.modulate = Color(2.4, 2.4, 2.4, 1.0)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_visual, "modulate", _tone, maxf(0.05, duration))
	_flash_tween.tween_callback(func() -> void:
		_flashing = false
		if _visual != null:
			## flash 도중 톤이 바뀌었을 수 있으니 현재 강조 톤으로 복귀.
			_visual.modulate = _tone)


func lunge(offset: Vector2, duration: float = 0.12) -> void:
	if _visual == null:
		return
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	_visual.position = Vector2.ZERO
	_move_tween = create_tween()
	_move_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_move_tween.tween_property(_visual, "position", offset, maxf(0.03, duration))
	_move_tween.tween_property(_visual, "position", Vector2.ZERO, maxf(0.04, duration))


func hop(height: float = -4.0, duration: float = 0.1) -> void:
	if _visual == null:
		return
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	_visual.position = Vector2.ZERO
	_move_tween = create_tween()
	_move_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_move_tween.tween_property(_visual, "position", Vector2(0.0, height), duration)
	_move_tween.tween_property(_visual, "position", Vector2.ZERO, duration)


func _draw_dashed_ellipse(radii: Vector2, dashes: int, col: Color, width: float) -> void:
	## 타원을 dashes 조각의 점선으로 그린다(각 조각은 0.6 점유 + 0.4 간격).
	var count := maxi(3, dashes)
	for i in range(count):
		var a0 := TAU * float(i) / float(count)
		var a1 := TAU * (float(i) + 0.6) / float(count)
		var steps := 3
		for k in range(steps):
			var s0 := lerpf(a0, a1, float(k) / float(steps))
			var s1 := lerpf(a0, a1, float(k + 1) / float(steps))
			draw_line(Vector2(cos(s0) * radii.x, sin(s0) * radii.y), Vector2(cos(s1) * radii.x, sin(s1) * radii.y), col, width, true)


func _ellipse_points(radii: Vector2, segments: int = 28, closed: bool = false) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var count := segments + 1 if closed else segments
	for i in range(count):
		var a := TAU * float(i % segments) / float(segments)
		pts.append(Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return pts


func _draw() -> void:
	# 그림자 (원점 아래 shadow_y)
	draw_set_transform(Vector2(0.0, shadow_y), 0.0, Vector2.ONE)
	draw_colored_polygon(_ellipse_points(shadow_size, 24), Color(0.0, 0.0, 0.0, 0.28))
	if turn_indicator != "none":
		# 현재 턴 강조: 바닥 발광 + 이중 발광 링(외곽 소프트 글로우 + 굵고 선명한 내측 링, 부드러운 펄스)
		var pulse := 0.5 + 0.5 * sin(_pulse_t * 5.0)
		var ring_col: Color = Color("#ffd84a") if turn_indicator == "ally" else Color("#ff8a66")
		var glow_col: Color = Color("#facc15") if turn_indicator == "ally" else Color("#ff5a4a")
		var grow := 1.0 + 0.1 * pulse
		draw_colored_polygon(_ellipse_points(ring_size * 1.5 * grow, 28), Color(glow_col.r, glow_col.g, glow_col.b, 0.16 + 0.08 * pulse))
		draw_polyline(_ellipse_points(ring_size * 1.44 * grow, 32, true), Color(glow_col.r, glow_col.g, glow_col.b, 0.2 + 0.14 * pulse), 7.0, true)
		draw_polyline(_ellipse_points(ring_size * 1.3 * grow, 32, true), Color(glow_col.r, glow_col.g, glow_col.b, 0.32 + 0.16 * pulse), 4.5, true)
		draw_polyline(_ellipse_points(ring_size * 1.16 * grow, 36, true), Color(ring_col.r, ring_col.g, ring_col.b, 0.9 + 0.1 * pulse), 2.6, true)
	elif selected:
		draw_polyline(_ellipse_points(ring_size, 32, true), Color(0.98, 0.8, 0.08, 1.0), 2.0, true)
	if targetable:
		# 별빛볼 타깃 강조: 시안·골드 점선 이중 링(현재 턴 발광 링과 구분되는 모양)
		var tp := 0.5 + 0.5 * sin(_pulse_t * 5.0)
		var tgrow := 1.0 + 0.08 * tp
		var cyan := Color("#38bdf8")
		var gold := Color("#facc15")
		draw_colored_polygon(_ellipse_points(ring_size * 1.5 * tgrow, 28), Color(cyan.r, cyan.g, cyan.b, 0.12 + 0.06 * tp))
		_draw_dashed_ellipse(ring_size * 1.5 * tgrow, 14, cyan, 2.4)
		_draw_dashed_ellipse(ring_size * 1.15 * tgrow, 10, gold, 1.8)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if targetable and turn_indicator == "none":
		# 머리 위 시안 ▼ 화살표 — 탭 대상임을 알리는 도형 마커(폰트 글리프 미사용)
		var tbounce := -absf(sin(_pulse_t * 4.6)) * 4.5
		var tay := hp_offset_y - 14.0 + tbounce
		var ttri := PackedVector2Array([Vector2(-7.5, tay), Vector2(7.5, tay), Vector2(0.0, tay + 9.5)])
		var tout := PackedVector2Array([Vector2(-10.5, tay - 3.0), Vector2(10.5, tay - 3.0), Vector2(0.0, tay + 13.5)])
		draw_colored_polygon(tout, Color(0.03, 0.06, 0.09, 0.9))
		draw_colored_polygon(ttri, Color("#7dd3fc"))
		draw_polyline(PackedVector2Array([ttri[0], ttri[1], ttri[2], ttri[0]]), Color(1.0, 1.0, 1.0, 0.9), 1.4, true)
	if turn_indicator != "none":
		# 머리 위(HP바 바로 위) 도형 화살표 ▼ — 통통 튀는 바운스, 폰트 글리프 미사용
		var arrow_col: Color = Color("#ffe066") if turn_indicator == "ally" else Color("#ff9a7a")
		var bounce := -absf(sin(_pulse_t * 4.6)) * 4.5
		var ay := hp_offset_y - 15.0 + bounce
		var tri := PackedVector2Array([Vector2(-8.5, ay), Vector2(8.5, ay), Vector2(0.0, ay + 11.0)])
		var outline := PackedVector2Array([Vector2(-11.5, ay - 3.0), Vector2(11.5, ay - 3.0), Vector2(0.0, ay + 15.0)])
		draw_colored_polygon(outline, Color(0.05, 0.04, 0.02, 0.9))
		draw_colored_polygon(tri, arrow_col)
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(1.0, 1.0, 1.0, 0.9), 1.4, true)
