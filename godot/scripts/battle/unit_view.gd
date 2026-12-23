extends Node2D
## 전투·디펜스 공용 몬스터 표시 노드 — 종족 스프라이트 + HarnessRig + 그림자 + HP바 + 선택 링.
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

var _visual: Node2D = null
var _sprite: Sprite2D = null
var _rig: Variant = null
var _hp_back: ColorRect = null
var _hp_fill: ColorRect = null
var _flash_tween: Tween = null
var _move_tween: Tween = null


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
	add_child(_visual)

	_sprite = Sprite2D.new()
	_sprite.name = "Body"
	_sprite.centered = true
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_visual.add_child(_sprite)

	_rig = RIG_SCENE.instantiate()
	_rig.name = "HarnessRig"
	_rig.position = Vector2(-48.0, -48.0)  # 96×96 캔버스 좌상단을 스프라이트 중심에 맞춤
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
	_visual.scale = Vector2(float(facing) * sprite_scale, sprite_scale)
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


func flash(duration: float = 0.2) -> void:
	if _visual == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_visual.modulate = Color(2.4, 2.4, 2.4, 1.0)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_visual, "modulate", Color.WHITE, maxf(0.05, duration))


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
	if selected:
		draw_polyline(_ellipse_points(ring_size, 32, true), Color(0.98, 0.8, 0.08, 1.0), 2.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
