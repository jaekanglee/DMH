extends RefCounted
## 결정적 72×48 오버월드 타일맵 — index.html buildWorldMap() 이식.
##
## 좌표·지형·마을·표지판·스폰 타일까지 원본과 타일 단위로 같게 생성한다.
## 타일 문자 범례(원본 동일):
##   . 기본 풀 · # 벽/울타리(이동 불가) · T 숲 경계(이동 불가) · w 물(이동 불가)
##   p 길 · g 풀밭(야생 조우) · f 숲(야생 조우) · s 고원(야생 조우)
##   H 집 · + 치유의 샘 · $ 상점 · A 감정소 · B 거점 코어 · ! 표지판

const MAP_W := 72
const MAP_H := 48
const TILE := 16

const SOLID_TILES: Array[String] = ["T", "w", "H", "#", "!", "B", "A", "+", "$"]
const ENCOUNTER_TILES: Array[String] = ["g", "f", "s"]

static var _cached_rows: Array[String] = []


## JS Math.round()는 .5를 +∞ 방향으로 올린다(GDScript roundi는 0에서 멀어지는 방향).
static func _js_round(v: float) -> int:
	return int(floor(v + 0.5))


static func _rect(g: Array, x0: int, y0: int, x1: int, y1: int, ch: String) -> void:
	var y_min := maxi(0, y0)
	var y_max := mini(MAP_H - 1, y1)
	var x_min := maxi(0, x0)
	var x_max := mini(MAP_W - 1, x1)
	for y in range(y_min, y_max + 1):
		var row: PackedStringArray = g[y]
		for x in range(x_min, x_max + 1):
			row[x] = ch
		g[y] = row


static func _path_line(g: Array, x0: int, y0: int, x1: int, y1: int, w: int = 2) -> void:
	var steps: int = maxi(absi(x1 - x0), absi(y1 - y0)) * 2
	if steps == 0:
		steps = 1
	for i in range(steps + 1):
		var x: int = _js_round(float(x0) + float(x1 - x0) * float(i) / float(steps))
		var y: int = _js_round(float(y0) + float(y1 - y0) * float(i) / float(steps))
		_rect(g, x, y, x + w - 1, y + w - 1, "p")


static func _scatter(g: Array, x0: int, y0: int, x1: int, y1: int, ch: String, prob: float, seed_off: float = 0.0) -> void:
	for y in range(maxi(1, y0), mini(MAP_H - 2, y1) + 1):
		var row: PackedStringArray = g[y]
		for x in range(maxi(1, x0), mini(MAP_W - 2, x1) + 1):
			var h: float = sin(float(x) * 12.9898 + float(y) * 78.233 + seed_off) * 43758.5453
			var r: float = h - floor(h)
			if row[x] == "." and r < prob:
				row[x] = ch
		g[y] = row


static func _build_town(g: Array, tw: Dictionary, extra_houses: Array) -> void:
	var core: Array = tw.get("core", [0, 0])
	var heal: Array = tw.get("heal", [0, 0])
	var shop: Array = tw.get("shop", [0, 0])
	var app: Array = tw.get("app", [0, 0])
	var cx := int(core[0])
	var cy := int(core[1])
	_rect(g, cx - 7, cy - 6, cx + 7, cy + 6, ".")
	_rect(g, cx - 5, cy - 4, cx + 5, cy + 4, "p")
	_rect(g, cx - 2, cy - 2, cx + 2, cy + 2, "p")
	var row_core: PackedStringArray = g[int(core[1])]
	row_core[int(core[0])] = "B"
	g[int(core[1])] = row_core
	var row_heal: PackedStringArray = g[int(heal[1])]
	row_heal[int(heal[0])] = "+"
	g[int(heal[1])] = row_heal
	var row_shop: PackedStringArray = g[int(shop[1])]
	row_shop[int(shop[0])] = "$"
	g[int(shop[1])] = row_shop
	var row_app: PackedStringArray = g[int(app[1])]
	row_app[int(app[0])] = "A"
	g[int(app[1])] = row_app
	for house in extra_houses:
		var hx := int(house[0])
		var hy := int(house[1])
		var row_h: PackedStringArray = g[hy]
		row_h[hx] = "H"
		g[hy] = row_h


static func build_rows() -> Array[String]:
	## index.html buildWorldMap() 1:1 포팅. 반환: 48줄 × 72문자 문자열 배열.
	var g: Array = []
	for y in range(MAP_H):
		var row := PackedStringArray()
		row.resize(MAP_W)
		row.fill(".")
		g.append(row)

	# Thick border forest frame
	for y in range(MAP_H):
		for x in range(MAP_W):
			if x < 2 or y < 2 or x >= MAP_W - 2 or y >= MAP_H - 2:
				var row_b: PackedStringArray = g[y]
				row_b[x] = "T"
				g[y] = row_b

	# Coastal bay in SE + central winding river
	_rect(g, 48, 41, 69, 45, "w")
	_rect(g, 64, 36, 69, 45, "w")
	for y in range(18, 46):
		var rx: int = 35 + _js_round(sin(float(y) * 0.25) * 2.5)
		_rect(g, rx, y, rx + 2, y, "w")
	# Alpine lakes near 별빛고원
	_rect(g, 22, 4, 27, 8, "w")
	_rect(g, 45, 5, 50, 9, "w")
	# Small cozy pond near 금빛마을
	_rect(g, 5, 39, 9, 42, "w")

	# Biome wild grass / hunting zones
	_rect(g, 22, 27, 31, 32, "g")
	_rect(g, 23, 37, 32, 42, "g")
	_rect(g, 5, 22, 16, 26, "g")
	_rect(g, 41, 25, 49, 31, "g")
	_rect(g, 41, 36, 47, 42, "g")
	_rect(g, 5, 10, 20, 21, "f")
	_scatter(g, 3, 9, 21, 22, "T", 0.16, 11.0)
	_rect(g, 51, 12, 66, 24, "f")
	_scatter(g, 50, 11, 68, 25, "T", 0.16, 29.0)
	_rect(g, 23, 12, 30, 17, "s")
	_rect(g, 42, 12, 49, 17, "s")
	_rect(g, 28, 3, 44, 6, "s")

	# Scenic scattered tree clusters along routes
	_scatter(g, 21, 23, 33, 26, "T", 0.22, 41.0)
	_scatter(g, 39, 22, 50, 24, "T", 0.22, 53.0)
	_scatter(g, 12, 39, 22, 44, "T", 0.24, 67.0)
	_scatter(g, 24, 43, 46, 45, "T", 0.20, 79.0)

	# Wide winding roads & bridges connecting all 3 towns
	_path_line(g, 14, 33, 27, 33, 2)
	_path_line(g, 27, 33, 33, 33, 2)
	_path_line(g, 33, 33, 41, 33, 2)
	_path_line(g, 41, 33, 57, 33, 2)
	_path_line(g, 19, 34, 19, 41, 2)
	_path_line(g, 19, 41, 45, 41, 2)
	_path_line(g, 45, 41, 45, 34, 2)
	_path_line(g, 14, 32, 14, 20, 2)
	_path_line(g, 14, 20, 23, 15, 2)
	_path_line(g, 23, 15, 36, 10, 2)
	_path_line(g, 57, 32, 57, 20, 2)
	_path_line(g, 57, 20, 48, 15, 2)
	_path_line(g, 48, 15, 36, 10, 2)

	# Carve clean town plazas
	var data = _get_data()
	var gold_tw: Dictionary = data.get_town("gold") if data != null else {"core": [14, 33], "heal": [10, 30], "shop": [18, 30], "app": [14, 37], "spawn": [14, 34]}
	var harbor_tw: Dictionary = data.get_town("harbor") if data != null else {"core": [57, 33], "heal": [53, 30], "shop": [61, 30], "app": [57, 37], "spawn": [57, 34]}
	var highland_tw: Dictionary = data.get_town("highland") if data != null else {"core": [36, 10], "heal": [32, 8], "shop": [40, 8], "app": [36, 13], "spawn": [36, 11]}
	_build_town(g, gold_tw, [[9, 35], [19, 35], [14, 28]])
	_build_town(g, harbor_tw, [[52, 35], [62, 35], [57, 28]])
	_build_town(g, highland_tw, [[31, 12], [41, 12], [36, 6]])

	# Route signposts (g[y][x] = '!')
	for sp in [[21, 32], [49, 32], [13, 25], [58, 25], [36, 14]]:
		var sx := int(sp[0])
		var sy := int(sp[1])
		var row_s: PackedStringArray = g[sy]
		row_s[sx] = "!"
		g[sy] = row_s

	# Make sure spawn points are always walkable paths
	for tw in [gold_tw, harbor_tw, highland_tw]:
		var spawn: Array = tw.get("spawn", [0, 0])
		var spx := int(spawn[0])
		var spy := int(spawn[1])
		if spy >= 0 and spy < MAP_H and spx >= 0 and spx < MAP_W:
			var row_p: PackedStringArray = g[spy]
			row_p[spx] = "p"
			g[spy] = row_p

	var rows: Array[String] = []
	for y in range(MAP_H):
		rows.append("".join(g[y]))
	return rows


static func _get_data() -> Variant:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("GameData")
	return null


static func rows() -> Array[String]:
	## 같은 맵 문자열을 공유(최초 1회 생성).
	if _cached_rows.is_empty():
		_cached_rows = build_rows()
	return _cached_rows


static func tile_at(rows_data: Array[String], tx: int, ty: int) -> String:
	if tx < 0 or ty < 0 or tx >= MAP_W or ty >= MAP_H:
		return "T"
	return rows_data[ty].substr(tx, 1)


static func is_solid(t: String) -> bool:
	return SOLID_TILES.has(t)


static func is_encounter_tile(t: String) -> bool:
	return ENCOUNTER_TILES.has(t)


static func zone_info(tx: int, ty: int) -> Dictionary:
	## index.html zoneInfo() 그대로 — 구역명과 토스트 부제.
	if tx >= 28 and tx <= 44 and ty <= 17:
		return {"name": "별빛고원", "subtitle": "별빛이 내리는 고원 지대"}
	if ty <= 16:
		return {"name": "별빛 산악로", "subtitle": "구역 진입 · 야생 도트몬 출몰"}
	if tx <= 23 and ty >= 9 and ty <= 24:
		return {"name": "솔빛 숲길", "subtitle": "구역 진입 · 야생 도트몬 출몰"}
	if tx >= 48 and ty >= 9 and ty <= 25:
		return {"name": "안개 숲길", "subtitle": "구역 진입 · 야생 도트몬 출몰"}
	if tx <= 22 and ty >= 26:
		return {"name": "금빛마을", "subtitle": "별빛이 내리는 첫 마을"}
	if tx >= 49 and ty >= 26:
		return {"name": "물결항구", "subtitle": "바닷바람이 부는 항구 마을"}
	return {"name": "바람 들판길", "subtitle": "구역 진입 · 야생 도트몬 출몰"}


static func town_at_core(tx: int, ty: int) -> String:
	var data = _get_data()
	if data == null:
		return ""
	for town_id in data.towns:
		var tw: Dictionary = data.towns[town_id]
		var core: Array = tw.get("core", [])
		if core.size() >= 2 and int(core[0]) == tx and int(core[1]) == ty:
			return str(town_id)
	return ""


static func town_by_name(zone_name: String) -> String:
	var data = _get_data()
	if data == null:
		return ""
	for town_id in data.towns:
		var tw: Dictionary = data.towns[town_id]
		if str(tw.get("name", "")) == zone_name:
			return str(town_id)
	return ""


static func town_near_core(tx: int, ty: int, radius: int = 1) -> String:
	## 마을 코어 근처(반경 radius 타일)에 닿았는지 — 마을 발견 트리거.
	var data = _get_data()
	if data == null:
		return ""
	for town_id in data.towns:
		var tw: Dictionary = data.towns[town_id]
		var core: Array = tw.get("core", [])
		if core.size() >= 2 and absi(tx - int(core[0])) <= radius and absi(ty - int(core[1])) <= radius:
			return str(town_id)
	return ""
