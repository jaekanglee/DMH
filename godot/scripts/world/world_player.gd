extends Node2D
## 월드 플레이어 표시 — 히어로 스프라이트(24×24 논리 px) + 그림자 + 걷기 시트.
##
##   · hero_walk.png(tools/build_hero_walk.gd가 만듦): 가로 = 걸음 8장 + 서 있는 자세, 세로 = 앞 · 뒤 · 옆
##   · ↓ 앞모습 · ↑ 뒷모습 · → 옆모습 · ← 옆모습 좌우 반전
##   · 발을 디딜 때마다 발밑 흙먼지 1~2개 — 도로=베이지, 풀/숲/고원=지형 색
##   · 멈추면 서 있는 자세 + 아주 미세한 숨쉬기
## 원점은 타일 실수 좌표 × 16px 지점(플레이어 타일의 좌상단). 발밑은 로컬 (8, 14.5).

const SPRITE_DIR := "res://assets/sprites/"
const SPRITE_PX := 24.0
const TEX_SIZE := 64.0
const FOOT_POS := Vector2(8.0, 14.5)

const STEP_FRAMES := 8
const STAND_FRAME := 8
const ROWS := {"down": 0, "up": 1, "right": 2, "left": 2}
const WALK_FPS := 19.0             # 최고 속도로 걸을 때 — 초당 약 4.8걸음
const IDLE_BREATH_HEIGHT := 0.35   # px — 대기 숨쉬기
const IDLE_BREATH_SPEED := 2.0
const DUST_MAX := 28
const DUST_LIFE_MIN := 0.30
const DUST_LIFE_MAX := 0.50

const DUST_COLOR_ROAD := Color(0.86, 0.80, 0.66, 1.0)      # 도로·마을 바닥 베이지 먼지
const DUST_COLOR_GRASS := Color(0.58, 0.78, 0.42, 1.0)     # 풀밭 연한 연두
const DUST_COLOR_FOREST := Color(0.42, 0.62, 0.32, 1.0)    # 숲 짙은 풀잎/갈색
const DUST_COLOR_HIGHLAND := Color(0.85, 0.76, 0.46, 1.0)  # 고원 모래 먼지

var _sprite: Sprite2D = null
var _dust_fx: DustFx = null


## 발밑 흙먼지/풀잎 파티클 레이어 — 발이 가려지지 않게 캐릭터 뒤에 그린다.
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
var _step: float = 0.0              # 걸음 위치(0~8). 0과 4에서 두 발이 모인다
var _idle_t: float = 0.0
var _bob: float = 0.0
var _dust: Array[Dictionary] = []


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite = Sprite2D.new()
	_sprite.centered = false
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.texture = load(SPRITE_DIR + "hero_walk.png")
	_sprite.hframes = STEP_FRAMES + 1
	_sprite.vframes = 3
	var sc := SPRITE_PX / TEX_SIZE
	_sprite.scale = Vector2(sc, sc)
	_dust_fx = DustFx.new()
	_dust_fx.name = "DustFx"
	_dust_fx.dust = _dust
	add_child(_dust_fx)
	add_child(_sprite)
	_apply_pose()


## 매 프레임 월드(_process)에서 호출. speed는 최고 속도 대비 비율로, 천천히 걸으면 다리도 천천히 움직인다.
func update_motion(delta: float, dir: String, moving: bool, ground_tile: String = "p", speed: float = 1.0) -> void:
	_idle_t += delta
	_dir = dir
	if moving:
		if not _moving:
			_step = 1.0  # 첫 장부터 발이 나가 있게
		var before := int(_step / 4.0)
		_step += delta * WALK_FPS * clampf(speed, 0.35, 1.0)
		if int(_step / 4.0) != before:
			_spawn_dust(ground_tile, dir)
		_step = fmod(_step, float(STEP_FRAMES))
		_bob = 0.0
	else:
		_bob = (0.5 + 0.5 * sin(_idle_t * IDLE_BREATH_SPEED)) * IDLE_BREATH_HEIGHT
	_moving = moving

	_advance_dust(delta)
	_apply_pose()
	if _dust_fx != null:
		_dust_fx.queue_redraw()


## 방향만 지정해 세워 둘 때.
func face(dir: String) -> void:
	_dir = dir
	_apply_pose()


func _apply_pose() -> void:
	if _sprite == null:
		return
	_sprite.frame_coords = Vector2i(int(_step) if _moving else STAND_FRAME, int(ROWS.get(_dir, 0)))
	_sprite.flip_h = _dir == "left"
	_sprite.position = FOOT_POS + Vector2(-SPRITE_PX * 0.5, -SPRITE_PX + 0.5 - _bob)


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
	# index.html: ellipse(px + 8, py + 14.5, 6, 2.5) 그림자
	draw_set_transform(FOOT_POS, 0.0, Vector2(6.0, 2.5))
	draw_circle(Vector2.ZERO, 1.0, Color(0.0, 0.0, 0.0, 0.28))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---- 테스트·검증용 상태 조회 ----

func get_bob() -> float:
	return _bob


func get_dust_count() -> int:
	return _dust.size()


func get_first_dust_color() -> Color:
	if _dust.is_empty():
		return Color(0, 0, 0, 0)
	return _dust[0]["color"]


func get_visual_state() -> Dictionary:
	return {
		"dir": _dir,
		"flip_h": _sprite.flip_h,
		"frame": _sprite.frame_coords.x,
		"row": _sprite.frame_coords.y,
		"bob": _bob,
		"dust": _dust.size(),
	}


func reset_motion() -> void:
	_step = 0.0
	_moving = false
	_dust.clear()
	_bob = 0.0
	_apply_pose()
	if _dust_fx != null:
		_dust_fx.queue_redraw()
