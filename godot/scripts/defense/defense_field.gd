extends Node2D
## 타운 디펜스 필드 드로어 — index.html renderDefenseCanvas()의 배경·전술 링·경고 쉐브론 이식.
##
## 논리 좌표(원본과 동일): 코어 (80,68) · 내부 위험 링 r=28 · 중간 요격 링 r=56 · 외곽 경고 링 r=92.
## 지휘 스킬 사거리(r=78)는 전술 링과 구분되는 얇은 청록 점선 원으로 은은하게 표시한다.
## 부모 defense.gd가 이 노드의 scale을 1.9로 두고 640×360 화면 중앙에 맞춘다.

const SPRITE_DIR := "res://assets/sprites/"
const CORE := Vector2(80.0, 68.0)
const COMMAND_RADIUS := 78.0

var tex: Dictionary = {}
var anim_t: float = 0.0
var effects: Array = []
var core_hp_ratio: float = 1.0
## 거대 보스(defense.gd가 넣는다). 보호막·기절 표시에 쓴다.
var boss: Dictionary = {}


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for name in ["tile_grass", "tile_path", "tile_tree", "tile_core"]:
		var path := SPRITE_DIR + str(name) + ".png"
		if ResourceLoader.exists(path):
			tex[name] = load(path)


func _draw_dashed_circle(center: Vector2, radius: float, col: Color, width: float) -> void:
	# setLineDash([4,4]) 근사: 10° 간격으로 5.5° 호 조각을 그린다.
	for i in range(36):
		if i % 2 == 1:
			continue
		var a0 := deg_to_rad(float(i) * 10.0)
		var a1 := deg_to_rad(float(i) * 10.0 + 5.5)
		draw_arc(center, radius, a0, a1, 6, col, width, true)


func _draw_dotted_circle(center: Vector2, radius: float, col: Color, width: float) -> void:
	# 지휘 스킬 사거리 가이드: 5°마다 2°짜리 짧은 점 조각 72개 — 전술 링(10° 중 5.5° 호)과 구분되는 촘촘한 점선.
	for i in range(72):
		var a0 := deg_to_rad(float(i) * 5.0)
		var a1 := deg_to_rad(float(i) * 5.0 + 2.0)
		draw_arc(center, radius, a0, a1, 3, col, width, true)


func ground_rect() -> Rect2:
	## 화면을 모두 덮는 땅 영역(논리 좌표, 타일 16 단위). 폴드·태블릿처럼 세로가 긴 화면도 채운다.
	var view := get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()
	var from := (view.position / 16.0).floor() * 16.0
	return Rect2(from, ((view.end - from) / 16.0).ceil() * 16.0)


func _draw() -> void:
	var ground := ground_rect()
	# 1) 풀 타일 전면
	var grass: Texture2D = tex.get("tile_grass")
	if grass != null:
		for gy in range(int(ground.position.y), int(ground.end.y), 16):
			for gx in range(int(ground.position.x), int(ground.end.x), 16):
				draw_texture_rect(grass, Rect2(float(gx), float(gy), 16.0, 16.0), false)
	# 2) 전술 모드 어두운 비네트
	draw_rect(ground, Color(10.0 / 255.0, 20.0 / 255.0, 18.0 / 255.0, 0.22), true)
	# 3) 십자 흙길 (세로 x=68 w=24 / 가로 y=58 h=22)
	var path_tex: Texture2D = tex.get("tile_path")
	if path_tex != null:
		var y := -200
		while y < 340:
			draw_texture_rect(path_tex, Rect2(68.0, float(y), 24.0, 16.0), false)
			y += 16
		var x := -300
		while x < 460:
			draw_texture_rect(path_tex, Rect2(float(x), 58.0, 16.0, 22.0), false)
			x += 16
	# 4) 전술 방어 링 (점선)
	_draw_dashed_circle(CORE, 28.0, Color(248.0 / 255.0, 113.0 / 255.0, 113.0 / 255.0, 0.65), 1.4)
	_draw_dashed_circle(CORE, 56.0, Color(250.0 / 255.0, 204.0 / 255.0, 21.0 / 255.0, 0.45), 1.4)
	_draw_dashed_circle(CORE, 92.0, Color(74.0 / 255.0, 222.0 / 255.0, 128.0 / 255.0, 0.35), 1.4)
	# 4-1) 지휘 스킬 유효 범위 가이드 (r=78 · 은은한 청록 점선)
	_draw_dotted_circle(CORE, COMMAND_RADIUS, Color(125.0 / 255.0, 227.0 / 255.0, 252.0 / 255.0, 0.42), 1.5)
	# 5) 모서리 나무 프레임
	var tree_tex: Texture2D = tex.get("tile_tree")
	if tree_tex != null:
		for pos in [Vector2(-12.0, -16.0), Vector2(148.0, -16.0), Vector2(-12.0, 124.0), Vector2(148.0, 124.0)]:
			draw_texture_rect(tree_tex, Rect2(pos.x, pos.y, 24.0, 24.0), false)
	# 6) 4방향 습격 경고 쉐브론 (붉게 점멸)
	var pulse_a := 0.45 + 0.45 * sin(anim_t * 7.2)
	var chev_col := Color(248.0 / 255.0, 113.0 / 255.0, 113.0 / 255.0, pulse_a)
	draw_colored_polygon(PackedVector2Array([Vector2(80.0, -34.0), Vector2(72.0, -46.0), Vector2(88.0, -46.0)]), chev_col)
	draw_colored_polygon(PackedVector2Array([Vector2(80.0, 170.0), Vector2(72.0, 182.0), Vector2(88.0, 182.0)]), chev_col)
	draw_colored_polygon(PackedVector2Array([Vector2(-40.0, 68.0), Vector2(-52.0, 60.0), Vector2(-52.0, 76.0)]), chev_col)
	draw_colored_polygon(PackedVector2Array([Vector2(200.0, 68.0), Vector2(212.0, 60.0), Vector2(212.0, 76.0)]), chev_col)
	# 7) 중앙 코어 수정 제단 (tile_core 66,52,28,30)
	var core_tex: Texture2D = tex.get("tile_core")
	if core_tex != null:
		var tint := Color.WHITE
		if core_hp_ratio < 0.34:
			# 코어가 위험하면 붉게 점멸
			var blink := 0.55 + 0.45 * sin(anim_t * 14.0)
			tint = Color(1.0, 0.55 + 0.25 * blink, 0.55 + 0.25 * blink, 1.0)
		draw_texture_rect(core_tex, Rect2(66.0, 52.0, 28.0, 30.0), false, tint)
	# 7-1) 보스 보호막(청록 막) · 기절(머리 위를 도는 노란 점)
	if not boss.is_empty() and float(boss["hp"]) > 0.0:
		var at := Vector2(float(boss["x"]), float(boss["y"]))
		if float(boss["shield"]) > 0.0:
			var r := 33.0 + sin(anim_t * 6.0)
			draw_circle(at, r, Color(0.49, 0.89, 0.99, 0.28))
			draw_arc(at, r, 0.0, TAU, 40, Color(0.49, 0.89, 0.99, 0.95), 2.5, true)
		elif float(boss["stun"]) > 0.0:
			for i in range(3):
				var a := anim_t * 5.0 + TAU * float(i) / 3.0
				draw_circle(at + Vector2(cos(a) * 26.0, -29.0 + sin(a) * 5.0), 3.0, Color("#ffd447"))
	# 8) 스킬 이펙트 (aoe 원 / line)
	for ef in effects:
		if typeof(ef) != TYPE_DICTIONARY:
			continue
		var col: Color = ef.get("col", Color.WHITE)
		if str(ef.get("type", "")) == "aoe":
			var t := float(ef.get("t", 0.0))
			var r := float(ef.get("r", 40.0)) * (1.1 - t)
			var alpha := clampf(t * 3.0, 0.0, 1.0)
			draw_circle(Vector2(float(ef.get("x", 80.0)), float(ef.get("y", 68.0))), maxf(1.0, r), Color(col.r, col.g, col.b, 0.2))
			draw_arc(Vector2(float(ef.get("x", 80.0)), float(ef.get("y", 68.0))), maxf(1.0, r), 0.0, TAU, 32, Color(col.r, col.g, col.b, alpha), 2.2, true)
		else:
			draw_line(Vector2(float(ef.get("x1", 0.0)), float(ef.get("y1", 0.0))),
				Vector2(float(ef.get("x2", 0.0)), float(ef.get("y2", 0.0))), col, 2.5, true)
