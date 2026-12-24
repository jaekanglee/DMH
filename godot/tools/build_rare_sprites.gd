extends SceneTree
## 색이 다른 몬스터 스프라이트(assets/sprites/rare/m{id}.png)를 원본에서 만든다.
## 종마다 색상 회전(hue)·채도 배율(sat)·추가 채도(add: 무채색에 가까운 종에 색을 입힘)·명도 배율(val)을 정한다.
##
## 실행: godot --headless --path godot -s res://tools/build_rare_sprites.gd

const SPRITE_DIR := "res://assets/sprites/"
const LOOKS := {
	1: {"hue": 0.55, "sat": 0.9},              # 불여우 → 푸른 불꽃
	2: {"hue": 0.38, "sat": 1.1},              # 이슬개구리 → 분홍
	3: {"hue": 0.72, "sat": 0.9, "val": 1.1},  # 솔잎토끼 → 단풍
	4: {"tint": 0.57, "add": 0.35},            # 먼지쥐 → 하늘빛
	5: {"hue": 0.52, "sat": 0.8},              # 이슬벌레 → 보라
	6: {"tint": 0.47, "add": 0.40},            # 조약돌이 → 청록 광석
	7: {"hue": 0.80, "sat": 1.0},              # 반딧불이 → 붉은 빛
	8: {"hue": 0.70, "sat": 0.75},             # 호박여우 → 보랏빛
	9: {"hue": 0.32, "sat": 1.0, "val": 1.1},  # 안개부엉이 → 붉은 달
	10: {"tint": 0.92, "add": 0.28},           # 서리늑대 → 벚꽃
	11: {"hue": 0.42, "sat": 0.9},             # 번개고양이 → 푸른 번개
	12: {"hue": 0.50, "sat": 0.85},            # 금빛용 → 사파이어
}


func _init() -> void:
	var out := ProjectSettings.globalize_path(SPRITE_DIR + "rare")
	DirAccess.make_dir_recursive_absolute(out)
	for id in LOOKS:
		var img := Image.load_from_file(ProjectSettings.globalize_path(SPRITE_DIR + "m%d.png" % id))
		img.convert(Image.FORMAT_RGBA8)
		var look: Dictionary = LOOKS[id]
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if c.a > 0.0:
					img.set_pixel(x, y, _recolor(c, look))
		img.save_png("%s/m%d.png" % [out, id])
	quit()


func _recolor(c: Color, look: Dictionary) -> Color:
	var h := c.h
	var s := c.s
	if look.has("tint"):
		h = float(look["tint"])
		s = clampf(s * 0.5 + float(look["add"]), 0.0, 1.0)
	else:
		h = fposmod(h + float(look["hue"]), 1.0)
		s = clampf(s * float(look.get("sat", 1.0)), 0.0, 1.0)
	return Color.from_hsv(h, s, clampf(c.v * float(look.get("val", 1.0)), 0.0, 1.0), c.a)
