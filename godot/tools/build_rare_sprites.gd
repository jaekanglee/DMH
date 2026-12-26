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
	# intake:begin (도구가 관리하는 구간)
	13: {"hue": 0.44, "sat": 0.9},  # 파도개구리
	14: {"hue": 0.56, "sat": 0.9},  # 솔숲토끼
	15: {"hue": 0.5, "sat": 0.9},  # 아홉불여우
	16: {"hue": 0.38, "sat": 0.9},  # 바위거인
	17: {"tint": 0.15, "add": 0.38},  # 눈꽃강아지
	18: {"hue": 0.44, "sat": 0.9},  # 알껍질용
	19: {"hue": 0.56, "sat": 0.9},  # 물방울해파리
	20: {"hue": 0.5, "sat": 0.9},  # 달빛해파리
	21: {"hue": 0.38, "sat": 0.9},  # 모래도마뱀
	22: {"hue": 0.62, "sat": 0.9},  # 사막도마뱀
	23: {"tint": 0.32, "add": 0.38},  # 그림자박쥐
	24: {"tint": 0.53, "add": 0.38},  # 솜털양
	25: {"tint": 0.63, "add": 0.38},  # 뭉게양
	26: {"tint": 0.73, "add": 0.38},  # 보따리쥐
	27: {"hue": 0.62, "sat": 0.9},  # 도토리곰
	28: {"hue": 0.44, "sat": 0.9},  # 화롯불곰
	29: {"hue": 0.56, "sat": 0.9},  # 천둥표범
	30: {"tint": 0.03, "add": 0.38},  # 찌릿도치
	31: {"hue": 0.38, "sat": 0.9},  # 번개도치
	32: {"hue": 0.62, "sat": 0.9},  # 별등불이
	33: {"hue": 0.44, "sat": 0.9},  # 달부엉이
	34: {"tint": 0.26, "add": 0.38},  # 별밤박쥐
	35: {"tint": 0.44, "add": 0.38},  # 그늘거북
	36: {"tint": 0.49, "add": 0.38},  # 그믐거북
	37: {"tint": 0.09, "add": 0.38},  # 눈펭귄
	38: {"tint": 0.19, "add": 0.38},  # 빙하펭귄
	39: {"tint": 0.53, "add": 0.38},  # 꼬마물범
	40: {"tint": 0.09, "add": 0.38},  # 빙산물범
	41: {"tint": 0.32, "add": 0.38},  # 구름용
	42: {"tint": 0.12, "add": 0.38},  # 하늘용
	43: {"hue": 0.44, "sat": 0.9},  # 돌비늘용
	44: {"hue": 0.56, "sat": 0.9},  # 불씨병아리
	45: {"hue": 0.5, "sat": 0.9},  # 노을봉황
	46: {"hue": 0.38, "sat": 0.9},  # 콩선인장
	47: {"hue": 0.62, "sat": 0.9},  # 꽃선인장
	48: {"hue": 0.44, "sat": 0.9},  # 물총새
	49: {"hue": 0.56, "sat": 0.9},  # 급류새
	50: {"hue": 0.5, "sat": 0.9},  # 새싹두더지
	# intake:end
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
