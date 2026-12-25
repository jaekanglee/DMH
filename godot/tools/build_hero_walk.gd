extends SceneTree
## 주인공 걷기 시트(assets/sprites/hero_walk.png)를 앞·뒤 그림(hero_front/hero_back.png)에서 만든다.
## 가로 9칸 = 걸음 0~7 + 서 있는 자세(8), 세로 3줄 = 앞 · 뒤 · 옆(오른쪽을 봄). 칸 하나는 64×64.
##
## 실행: godot --headless --path godot -s res://tools/build_hero_walk.gd

const SPRITE_DIR := "res://assets/sprites/"
const CELL := 64
const STEPS := 8
const STAND := 8
const HEM_Y := 53      # 바지 밑단. 이 아래가 앞·뒤 그림에서 움직이는 종아리와 신발이다.
const LIFT := 5.0      # 앞·뒤 모습에서 발을 드는 높이
const LEG_SWING := 0.52
const ARM_SWING := 0.60
const FAR_SHADE := 0.68

var _front: Image
var _back: Image


func _init() -> void:
	_front = _load("hero_front.png")
	_back = _load("hero_back.png")
	var sheet := Image.create(CELL * (STEPS + 1), CELL * 3, false, Image.FORMAT_RGBA8)
	for i in range(STEPS + 1):
		var row := 0
		for frame in [_facing(_front, i), _facing(_back, i), _side(i)]:
			sheet.blit_rect(frame, Rect2i(0, 0, CELL, CELL), Vector2i(i * CELL, row * CELL))
			row += 1
	sheet.save_png(ProjectSettings.globalize_path(SPRITE_DIR + "hero_walk.png"))
	quit()


func _load(file: String) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(SPRITE_DIR + file))
	img.convert(Image.FORMAT_RGBA8)
	return img


func _blank() -> Image:
	return Image.create(CELL, CELL, false, Image.FORMAT_RGBA8)


## 앞·뒤 모습: 한 발씩 들고, 반대쪽 팔을 올리고, 딛는 발 쪽으로 몸이 1px 실린다.
func _facing(src: Image, i: int) -> Image:
	var out := _blank()
	var s := 0.0 if i == STAND else sin(TAU * i / STEPS)
	var sway := int(round(s))
	var sink := 0 if i == STAND or absf(s) > 0.5 else 1
	for left in [true, false]:
		var x := 0 if left else CELL / 2
		var lift := int(round(maxf(0.0, s if left else -s) * LIFT))
		var leg := src.get_region(Rect2i(x, HEM_Y, CELL / 2, CELL - HEM_Y))
		if lift > 0:
			_shade(leg, 0.86)
		out.blend_rect(leg, Rect2i(Vector2i.ZERO, leg.get_size()), Vector2i(x, HEM_Y - lift))
	var body := src.get_region(Rect2i(0, 0, CELL, HEM_Y))
	for left in [true, false]:
		var up := int(round(maxf(0.0, -s if left else s) * 3.0))
		if up == 0:
			continue
		var hand := Rect2i(16 if left else 40, 38, 8, 12)
		var piece := body.get_region(hand)
		body.fill_rect(hand, Color(0, 0, 0, 0))
		body.blend_rect(piece, Rect2i(Vector2i.ZERO, hand.size), hand.position - Vector2i(0, up))
	out.blend_rect(body, Rect2i(0, 0, CELL, HEM_Y), Vector2i(sway, sink))
	return out


## 옆모습: 먼 쪽 팔다리 → 가방 → 몸통 → 가까운 다리 → 머리 → 가까운 팔 순서로 겹친다.
func _side(i: int) -> Image:
	var out := _blank()
	var phase := 0.0 if i == STAND else TAU * i / STEPS
	var s := 0.0 if i == STAND else sin(phase)
	var c := 0.0 if i == STAND else cos(phase)
	var sink := int(round(absf(s)))   # 다리를 벌리면 몸이 살짝 내려앉는다
	var leg := _front.get_region(Rect2i(33, 44, 11, 20))
	var far_leg := leg.duplicate()
	_shade(far_leg, FAR_SHADE)
	var arm := _front.get_region(Rect2i(16, 31, 8, 18))
	arm.flip_x()
	var far_arm := arm.duplicate()
	_shade(far_arm, FAR_SHADE)

	_limb(out, far_arm, Vector2(3, 1), Vector2(34, 32 + sink), ARM_SWING * s)
	_limb(out, far_leg, Vector2(4, 1), Vector2(34, 44 - 3.0 * maxf(0.0, -c)), LEG_SWING * s)

	var pack := _back.get_region(Rect2i(23, 28, 8, 16))
	out.blend_rect(pack, Rect2i(0, 0, 8, 16), Vector2i(19, 28 + sink))
	var chest := _front.get_region(Rect2i(24, 27, 10, 19))
	out.blend_rect(chest, Rect2i(0, 0, 5, 19), Vector2i(25, 27 + sink))
	out.blend_rect(chest, Rect2i(0, 0, 10, 19), Vector2i(28, 27 + sink))
	for y in range(29, 45):
		out.set_pixel(38, y + sink, Color("4a2a22"))

	_limb(out, leg, Vector2(4, 1), Vector2(31, 44 - 3.0 * maxf(0.0, c)), -LEG_SWING * s)
	out.blend_rect(_turned_head(), Rect2i(0, 0, CELL, 27), Vector2i(0, sink))
	_limb(out, arm, Vector2(3, 1), Vector2(30, 32 + sink), ARM_SWING * s)
	return out


## 정면 얼굴의 가운데(32)를 오른쪽(38)으로 밀어 고개를 돌린 모습으로 만든다.
func _turned_head() -> Image:
	var out := Image.create(CELL, 27, false, Image.FORMAT_RGBA8)
	for y in range(27):
		for x in range(17, 47):
			var from := 17.0 + (x - 17.0) * 15.0 / 21.0 if x < 38 else 32.0 + (x - 38.0) * 14.0 / 8.0
			out.set_pixel(x, y, _front.get_pixel(int(from), y))
	return out


## part를 pivot(조각 안 좌표) 기준으로 돌려 at에 붙인다.
func _limb(out: Image, part: Image, pivot: Vector2, at: Vector2, angle: float) -> void:
	for y in range(CELL):
		for x in range(CELL):
			var p := (Vector2(x, y) - at).rotated(-angle) + pivot
			var q := Vector2i(p.round())
			if Rect2i(Vector2i.ZERO, part.get_size()).has_point(q):
				var col := part.get_pixelv(q)
				# 원본 가장자리에 남은 흰 점은 돌리면 눈에 띄어서 옮기지 않는다.
				if col.a > 0.5 and minf(col.r, minf(col.g, col.b)) < 0.82:
					out.set_pixel(x, y, col)


func _shade(img: Image, amount: float) -> void:
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			img.set_pixel(x, y, Color(c.r * amount, c.g * amount, c.b * amount, c.a))
