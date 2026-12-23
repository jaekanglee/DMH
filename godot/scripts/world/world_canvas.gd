extends Node2D
## 오버월드 타일·건물 드로어 — index.html renderWorld()의 두 패스(지형 → 건물/나무)를 이식.
##
## 이 저장소의 `assets/sprites/tile_*.png`는 48×48(논리 타일 16px의 3배) 텍스처라
## TileMapLayer의 1:1 타일 대신 카메라 가시 범위만 골라 16px 논리 타일에 맞춰 그린다.
## 좌표계: 1타일 = 16px, 맵 72×48 = 1152×768px (Camera2D zoom 2.0).

const SPRITE_DIR := "res://assets/sprites/"
const TILE := 16.0
const MAP_W := 72
const MAP_H := 48
## tile_tall.png(48×48) 원본 가장자리에 3px 하얀 테두리가 구워져 있어 그대로 그리면
## 풀숲 타일 경계마다 흰 격자선이 보인다. 테두리를 뺀 안쪽(42×42)만 잘라 쓴다.
const TALL_GRASS_SRC := Rect2(3.0, 3.0, 42.0, 42.0)

const TEX_NAMES := [
	"tile_grass", "tile_path", "tile_tall", "tile_water",
	"tile_tree", "bld_house", "bld_heal", "bld_shop", "bld_app", "tile_core",
]

var map_rows: Array[String] = []
var camera: Camera2D = null
var anim_t: float = 0.0
var tex: Dictionary = {}


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for name in TEX_NAMES:
		var path := SPRITE_DIR + str(name) + ".png"
		if ResourceLoader.exists(path):
			tex[name] = load(path)


func _process(delta: float) -> void:
	anim_t += delta
	queue_redraw()


func _draw() -> void:
	if map_rows.is_empty():
		return
	# 카메라 가시 범위(월드 좌표) 계산
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var p0: Vector2 = inv * Vector2.ZERO
	var p1: Vector2 = inv * get_viewport_rect().size
	var sx: int = maxi(0, int(floor(p0.x / TILE)) - 1)
	var sy: int = maxi(0, int(floor(p0.y / TILE)) - 1)
	var ex: int = mini(MAP_W - 1, int(ceil(p1.x / TILE)) + 1)
	var ey: int = mini(MAP_H - 1, int(ceil(p1.y / TILE)) + 1)

	var grass: Texture2D = tex.get("tile_grass")
	var path_tex: Texture2D = tex.get("tile_path")
	var tall_tex: Texture2D = tex.get("tile_tall")
	var water_tex: Texture2D = tex.get("tile_water")

	# ---- Pass 1: 지형 (기본 풀 → 길/풀숲/물) ----
	for ty in range(sy, ey + 1):
		var row: String = map_rows[ty]
		for tx in range(sx, ex + 1):
			var x := float(tx) * TILE
			var y := float(ty) * TILE
			if grass != null:
				draw_texture_rect(grass, Rect2(x, y, TILE, TILE), false)
			var ch := row.substr(tx, 1)
			if ch == "p" or ch == "B" or ch == "A" or ch == "+" or ch == "$" or ch == "H" or ch == "#":
				if path_tex != null:
					draw_texture_rect(path_tex, Rect2(x, y, TILE, TILE), false)
			elif ch == "g" or ch == "f" or ch == "s":
				if tall_tex != null:
					draw_texture_rect_region(tall_tex, Rect2(x, y, TILE, TILE), TALL_GRASS_SRC)
				# index.html과 같은 바이옴 색조
				if ch == "s":
					draw_rect(Rect2(x, y, TILE, TILE), Color(218.0 / 255.0, 186.0 / 255.0, 82.0 / 255.0, 0.28), true)
				elif ch == "f":
					draw_rect(Rect2(x, y, TILE, TILE), Color(18.0 / 255.0, 62.0 / 255.0, 28.0 / 255.0, 0.24), true)
			elif ch == "w":
				if water_tex != null:
					draw_texture_rect(water_tex, Rect2(x, y, TILE, TILE), false)

	# ---- Pass 2: 객체 (나무·건물·코어·표지판) ----
	var tree_tex: Texture2D = tex.get("tile_tree")
	var house_tex: Texture2D = tex.get("bld_house")
	var heal_tex: Texture2D = tex.get("bld_heal")
	var shop_tex: Texture2D = tex.get("bld_shop")
	var app_tex: Texture2D = tex.get("bld_app")
	var core_tex: Texture2D = tex.get("tile_core")
	var claimed: Dictionary = GameState.bases
	var blink_on: bool = int(anim_t / 0.2) % 2 == 0

	for ty in range(sy, ey + 1):
		var row: String = map_rows[ty]
		for tx in range(sx, ex + 1):
			var x := float(tx) * TILE
			var y := float(ty) * TILE
			var ch := row.substr(tx, 1)
			match ch:
				"T":
					if tree_tex != null:
						draw_texture_rect(tree_tex, Rect2(x - 3.0, y - 6.0, 22.0, 22.0), false)
				"H":
					if house_tex != null:
						draw_texture_rect(house_tex, Rect2(x - 4.0, y - 10.0, 24.0, 26.0), false)
				"+":
					if heal_tex != null:
						draw_texture_rect(heal_tex, Rect2(x - 5.0, y - 10.0, 26.0, 26.0), false)
				"$":
					if shop_tex != null:
						draw_texture_rect(shop_tex, Rect2(x - 5.0, y - 10.0, 26.0, 26.0), false)
				"A":
					if app_tex != null:
						draw_texture_rect(app_tex, Rect2(x - 5.0, y - 10.0, 26.0, 26.0), false)
				"B":
					var town_id := _town_at_core(tx, ty)
					var on: bool = town_id != "" and bool(claimed.get(town_id, false))
					if on and blink_on:
						draw_circle(Vector2(x + 8.0, y + 3.0), 9.0, Color(1.0, 224.0 / 255.0, 102.0 / 255.0, 0.35))
					if core_tex != null:
						var mod := Color(1.0, 1.0, 1.0, 1.0) if on else Color(0.55, 0.55, 0.55, 1.0)
						draw_texture_rect(core_tex, Rect2(x - 3.0, y - 8.0, 22.0, 24.0), false, mod)
				"!":
					draw_rect(Rect2(x + 6.0, y + 9.0, 4.0, 6.0), Color("#876030"), true)
					draw_rect(Rect2(x + 2.0, y + 2.0, 12.0, 8.0), Color("#e5bd7c"), true)
					draw_rect(Rect2(x + 2.0, y + 2.0, 12.0, 8.0), Color("#4a3112"), false, 1.0)


func _town_at_core(tx: int, ty: int) -> String:
	for town_id in GameData.towns:
		var tw: Dictionary = GameData.towns[town_id]
		var core: Array = tw.get("core", [])
		if core.size() >= 2 and int(core[0]) == tx and int(core[1]) == ty:
			return str(town_id)
	return ""
