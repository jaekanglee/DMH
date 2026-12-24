extends Node2D
## 월드 플레이어 표시 — 히어로 스프라이트(24×24 논리 px) + 그림자 + 코드 기반 걷기 모션.
##
##   · 4방향 유지: ← flip_h · ↑ hero_back · ↓/→ hero_front
##   · 이동 중 절차적 걷기 모션(진짜 걷기 시트 PNG 없이 코드로):
##       - 통통 바운스(bob)      : |sin(walk_phase)| 기반 상하 점프감
##       - 좌우 기울기(tilt)     : sin(walk_phase) 기반 1~5° 리듬 기울기
##       - 스쿼시/스트레치       : 착지에서 납작·옆으로 퍼지고 정점에서 세로로 늘어남
##       - 발밑 흙먼지 파티클   : 착지(걸음)마다 1~2개 — 도로=베이지, 풀/숲/고원=지형 색
##   · 정지 시 0으로 부드럽게 복귀 + 대기 중 아주 미세한 숨쉬기 호흡
## 원점은 타일 실수 좌표 × 16px 지점(플레이어 타일의 좌상단). 발밑은 로컬 (8, 14.5).

const SPRITE_DIR := "res://assets/sprites/"
const SPRITE_PX := 24.0
const TEX_SIZE := 64.0
const FOOT_POS := Vector2(8.0, 14.5)

const WALK_PHASE_SPEED := 13.0     # rad/s — 착지 기준 초당 약 4.1걸음
const BOB_HEIGHT := 2.2            # px — 바운스 최고 높이
const TILT_MAX := 0.085            # rad(약 4.9°) — 걸을 때 좌우 기울기
const SQUASH_STRETCH := 0.075      # 스쿼시/스트레치 진폭
const BLEND_IN_SPEED := 9.0
const BLEND_OUT_SPEED := 8.0
const IDLE_BREATH_HEIGHT := 0.35   # px — 대기 숨쉬기
const IDLE_BREATH_SPEED := 2.0
const DUST_MAX := 28
const DUST_LIFE_MIN := 0.30
const DUST_LIFE_MAX := 0.50

const DUST_COLOR_ROAD := Color(0.86, 0.80, 0.66, 1.0)      # 도로·마을 바닥 베이지 먼지
const DUST_COLOR_GRASS := Color(0.58, 0.78, 0.42, 1.0)     # 풀밭 연한 연두
const DUST_COLOR_FOREST := Color(0.42, 0.62, 0.32, 1.0)    # 숲 짙은 풀잎/갈색
const DUST_COLOR_HIGHLAND := Color(0.85, 0.76, 0.46, 1.0)  # 고원 모래 먼지

var _front: Texture2D = null
var _back: Texture2D = null
var _sprite: Sprite2D = null
var _body: Node2D = null
var _dust_fx: DustFx = null


## 발밑 흙먼지/풀잎 파티클 레이어 — 캐릭터 스프라이트 위에 그린다.
class DustFx extends Node2D:
	var dust: Array[Dictionary] = []

	func _draw() -> void:
		for raw in dust:
			var p: Dictionary = raw
			var t: float = clampf(float(p["age"]) / maxf(0.001, float(p["life"])), 0.0, 1.0)
			var col: Color = p["color"]
			col.a = (1.0 - t) * 0.95
			var sz: float = float(p["size"]) * (1.0 - 0.3 * t)
			var pos: Vector2 = p["pos"]
			draw_rect(Rect2(pos.x - sz * 0.5, pos.y - sz * 0.5, sz, sz), col, true)

var _dir: String = "down"
var _moving: bool = false
var _walk_phase: float = 0.0
var _move_blend: float = 0.0
var _idle_t: float = 0.0
var _bob: float = 0.0
var _tilt: float = 0.0
var _scale_x: float = 1.0
var _scale_y: float = 1.0
var _last_step_index: int = 0
var _dust: Array[Dictionary] = []


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var front_path := SPRITE_DIR + "hero_front.png"
	var back_path := SPRITE_DIR + "hero_back.png"
	if ResourceLoader.exists(front_path):
		_front = load(front_path)
	if ResourceLoader.exists(back_path):
		_back = load(back_path)
	# 발밑(FOOT_POS)을 축으로 기울기·스쿼시/스트레치를 적용하기 위한 바디 피벗
	_body = Node2D.new()
	_body.name = "Body"
	_body.position = FOOT_POS
	add_child(_body)
	_sprite = Sprite2D.new()
	_sprite.centered = false
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.texture = _front
	var sc := SPRITE_PX / TEX_SIZE
	_sprite.scale = Vector2(sc, sc)
	# 기존 위치(-4,-9)(타일 좌상단 기준) → 발밑 피벗 기준 (-12, -23.5)
	_sprite.position = Vector2(-SPRITE_PX * 0.5, -SPRITE_PX + 0.5)
	_body.add_child(_sprite)
	# 먼지 파티클은 스프라이트 위에 그리도록 별도 레이어로 둔다
	_dust_fx = DustFx.new()
	_dust_fx.name = "DustFx"
	_dust_fx.dust = _dust
	add_child(_dust_fx)


## 매 프레임 월드(_process)에서 호출 — 걷기 상태·지형 타일을 받아 모션과 먼지를 갱신한다.
func update_motion(delta: float, dir: String, moving: bool, ground_tile: String = "p") -> void:
	_idle_t += delta
	_dir = dir
	_moving = moving

	if moving:
		_move_blend = minf(1.0, _move_blend + delta * BLEND_IN_SPEED)
		_walk_phase += delta * WALK_PHASE_SPEED
		# sin(walk_phase)이 0이 되는 지점(착지)마다 발밑 먼지 1~2개
		var step_index := int(floor(_walk_phase / PI))
		if step_index != _last_step_index:
			_last_step_index = step_index
			_spawn_dust(ground_tile, dir)
	else:
		_move_blend = maxf(0.0, _move_blend - delta * BLEND_OUT_SPEED)
		if _move_blend <= 0.0:
			_walk_phase = 0.0
			_last_step_index = 0

	var amp := _move_blend
	var s := absf(sin(_walk_phase))  # 0 = 착지(바닥) · 1 = 점프 정점
	var breath := (0.5 + 0.5 * sin(_idle_t * IDLE_BREATH_SPEED)) * IDLE_BREATH_HEIGHT
	_bob = amp * s * BOB_HEIGHT + (1.0 - amp) * breath
	_tilt = amp * sin(_walk_phase) * TILT_MAX
	# 착지(s=0): 가로로 퍼지고 납작 · 정점(s=1): 세로로 길어짐
	_scale_x = 1.0 + amp * SQUASH_STRETCH * (0.5 - s)
	_scale_y = 1.0 + amp * SQUASH_STRETCH * (s - 0.5)

	_advance_dust(delta)
	_apply_pose()
	queue_redraw()
	if _dust_fx != null:
		_dust_fx.queue_redraw()


## 구 API 호환: 외부에서 방향·bob만 지정해 표시할 때.
func update_visual(dir: String, bob: float) -> void:
	_dir = dir
	_bob = bob
	_apply_pose()


func _apply_pose() -> void:
	if _sprite == null or _body == null:
		return
	_sprite.texture = _back if _dir == "up" else _front
	_sprite.flip_h = _dir == "left"
	_body.position = FOOT_POS + Vector2(0.0, -_bob)
	_body.rotation = _tilt
	_body.scale = Vector2(_scale_x, _scale_y)


static func dust_kind_for_tile(t: String) -> String:
	if t == "g":
		return "grass"
	if t == "f":
		return "forest"
	if t == "s":
		return "highland"
	return "road"


static func dust_color_for_tile(t: String) -> Color:
	match dust_kind_for_tile(t):
		"grass":
			return DUST_COLOR_GRASS
		"forest":
			return DUST_COLOR_FOREST
		"highland":
			return DUST_COLOR_HIGHLAND
		_:
			return DUST_COLOR_ROAD


func _spawn_dust(ground_tile: String, dir: String) -> void:
	var base_col := dust_color_for_tile(ground_tile)
	# 진행 반대쪽으로 살짝 튀는 방향(뒷발 흙먼지)
	var back := Vector2.ZERO
	match dir:
		"left":
			back = Vector2(1.0, 0.0)
		"right":
			back = Vector2(-1.0, 0.0)
		"up":
			back = Vector2(0.0, 0.8)
		_:
			back = Vector2(0.0, -0.5)
	var count := 1 + (1 if randf() < 0.8 else 0)
	for i in range(count):
		if _dust.size() >= DUST_MAX:
			_dust.pop_front()
		var col := base_col.lerp(Color(1.0, 1.0, 1.0, 1.0), randf_range(0.0, 0.18))
		_dust.append({
			"pos": FOOT_POS + Vector2(randf_range(-3.0, 3.0), randf_range(0.0, 1.4)),
			"vel": Vector2(back.x * randf_range(5.0, 11.0) + randf_range(-3.5, 3.5), randf_range(-7.5, -2.5)),
			"age": 0.0,
			"life": randf_range(DUST_LIFE_MIN, DUST_LIFE_MAX),
			"size": 2.2 if randf() < 0.45 else 1.8,
			"color": col,
		})


func _advance_dust(delta: float) -> void:
	var i := _dust.size() - 1
	while i >= 0:
		var p: Dictionary = _dust[i]
		var age: float = float(p["age"]) + delta
		if age >= float(p["life"]):
			_dust.remove_at(i)
		else:
			p["age"] = age
			var v: Vector2 = p["vel"]
			v.y += 9.0 * delta  # 살짝 떠오르다 내려앉는 중력
			p["vel"] = v
			p["pos"] = Vector2(p["pos"]) + v * delta
		i -= 1


func _draw() -> void:
	# index.html: ellipse(px + 8, py + 14.5, 6, 2.5) 그림자 — 바운스 높이에 따라 살짝 줄어든다.
	var shrink := clampf(1.0 - _bob * 0.07, 0.80, 1.0)
	draw_set_transform(FOOT_POS, 0.0, Vector2(6.0 * shrink, 2.5 * shrink))
	draw_circle(Vector2.ZERO, 1.0, Color(0.0, 0.0, 0.0, 0.28))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---- 테스트·검증용 상태 조회 ----

func get_bob() -> float:
	return _bob


func get_tilt() -> float:
	return _tilt


func get_pose_scale() -> Vector2:
	return Vector2(_scale_x, _scale_y)


func get_dust_count() -> int:
	return _dust.size()


func get_first_dust_color() -> Color:
	if _dust.is_empty():
		return Color(0, 0, 0, 0)
	return _dust[0]["color"]


func get_visual_state() -> Dictionary:
	var is_back := _sprite != null and _sprite.texture == _back and _back != null
	return {
		"dir": _dir,
		"flip_h": _sprite.flip_h if _sprite != null else false,
		"texture_back": is_back,
		"bob": _bob,
		"tilt": _tilt,
		"scale": Vector2(_scale_x, _scale_y),
		"dust": _dust.size(),
		"move_blend": _move_blend,
	}


func reset_motion() -> void:
	_walk_phase = 0.0
	_move_blend = 0.0
	_last_step_index = 0
	_dust.clear()
	_bob = 0.0
	_tilt = 0.0
	_scale_x = 1.0
	_scale_y = 1.0
	_apply_pose()
	queue_redraw()
	if _dust_fx != null:
		_dust_fx.queue_redraw()
