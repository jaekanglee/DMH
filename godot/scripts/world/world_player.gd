extends Node2D
## 월드 플레이어 표시 — index.html renderWorld()의 히어로 스프라이트(24×24 논리 px) + 그림자 이식.
##   → / ← 방향: hero_front 좌우 반전 · ↑: hero_back · 이동 중 bob(위아래 2.4px).
## 원점은 타일 실수 좌표 × 16px 지점(플레이어 타일의 좌상단).

const SPRITE_DIR := "res://assets/sprites/"
const SPRITE_PX := 24.0
const TEX_SIZE := 64.0

var _front: Texture2D = null
var _back: Texture2D = null
var _sprite: Sprite2D = null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var front_path := SPRITE_DIR + "hero_front.png"
	var back_path := SPRITE_DIR + "hero_back.png"
	if ResourceLoader.exists(front_path):
		_front = load(front_path)
	if ResourceLoader.exists(back_path):
		_back = load(back_path)
	_sprite = Sprite2D.new()
	_sprite.centered = false
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.texture = _front
	var sc := SPRITE_PX / TEX_SIZE
	_sprite.scale = Vector2(sc, sc)
	_sprite.position = Vector2(-4.0, -9.0)
	add_child(_sprite)


func update_visual(dir: String, bob: float) -> void:
	if _sprite == null:
		return
	_sprite.texture = _back if dir == "up" else _front
	_sprite.flip_h = dir == "left"
	_sprite.position = Vector2(-4.0, -9.0 - bob)


func _draw() -> void:
	# index.html: ellipse(px + 8, py + 14.5, 6, 2.5) 그림자
	draw_set_transform(Vector2(8.0, 14.5), 0.0, Vector2(6.0, 2.5))
	draw_circle(Vector2.ZERO, 1.0, Color(0.0, 0.0, 0.0, 0.28))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
