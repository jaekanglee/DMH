extends RefCounted
## 결정적 144×96 오버월드 타일맵 — 기존 72×48(index.html buildWorldMap 이식)을 4배 면적 확장.
##
## 타일 문자 범례(원본 동일):
##   . 기본 풀 · # 벽/울타리(이동 불가) · T 숲 경계(이동 불가) · w 물(이동 불가)
##   p 길 · g 풀밭(야생 조우) · f 숲(야생 조우) · s 고원(야생 조우)
##   H 집 · + 치유의 샘 · $ 상점 · A 감정소 · B 거점 코어 · ! 표지판
##
## 대륙 배치:
##   · 금빛마을(gold)   남서 초원 (core 24,68)   · 물결항구(harbor) 남동 해안 (core 116,66)
##   · 별빛고원(highland) 북쪽 고원 (core 72,20)  — 강·다리·깊은 숲·바위 고원으로 이어지는 넓은 도로망.
## 모든 이동 가능 타일은 금빛마을 스폰에서 4방향 BFS로 도달 가능하도록(고립 0건) 생성 후 봉쇄한다.

const MAP_W := 144
const MAP_H := 96
const TILE := 16

const SOLID_TILES: Array[String] = ["T", "w", "H", "#", "!", "B", "A", "+", "$", "X"]
const ENCOUNTER_TILES: Array[String] = ["g", "f", "s"]

## GameData가 없는 테스트/부트 초기 환경을 위한 기본 좌표 (towns.json과 동일).
const DEFAULT_GOLD := {"core": [24, 68], "heal": [20, 65], "shop": [28, 65], "app": [24, 72], "spawn": [24, 69]}
const DEFAULT_HARBOR := {"core": [116, 66], "heal": [112, 63], "shop": [120, 63], "app": [116, 70], "spawn": [116, 67]}
const DEFAULT_HIGHLAND := {"core": [72, 20], "heal": [68, 17], "shop": [76, 17], "app": [72, 24], "spawn": [72, 21]}
const DEFAULT_SPAWNS: Array[Vector2i] = [Vector2i(24, 69), Vector2i(116, 67), Vector2i(72, 21)]

static var _cached_rows: Array[String] = []
static var _cached_dist: Dictionary = {}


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
	## 144×96 대륙 월드맵 생성. 반환: 96줄 × 144문자 문자열 배열.
	var g: Array = []
	for y in range(MAP_H):
		var row := PackedStringArray()
		row.resize(MAP_W)
		row.fill(".")
		g.append(row)

	# ---- 외곽 숲 프레임(이동 불가) ----
	for y in range(MAP_H):
		for x in range(MAP_W):
			if x < 2 or y < 2 or x >= MAP_W - 2 or y >= MAP_H - 2:
				var row_b: PackedStringArray = g[y]
				row_b[x] = "T"
				g[y] = row_b

	# ---- 바이옴: 풀밭(g) · 깊은 숲(f) · 바위 고원(s) ----
	# 서쪽 깊은 숲(솔빛 숲길) / 동쪽 깊은 숲(안개 숲길)
	_rect(g, 8, 28, 44, 44, "f")
	_rect(g, 96, 24, 134, 48, "f")
	# 북쪽 별빛 고원 바위 지대
	_rect(g, 56, 4, 90, 13, "s")
	_rect(g, 46, 14, 58, 22, "s")
	_rect(g, 86, 12, 98, 20, "s")
	_rect(g, 64, 28, 80, 33, "s")
	# 남서 초원 · 서쪽 풀밭
	_rect(g, 6, 56, 16, 74, "g")
	_rect(g, 34, 78, 58, 90, "g")
	_rect(g, 40, 56, 60, 62, "g")
	# 중부 · 남동 들판
	_rect(g, 60, 50, 72, 54, "g")
	_rect(g, 86, 56, 100, 62, "g")
	_rect(g, 108, 52, 122, 58, "g")
	_rect(g, 84, 76, 98, 86, "g")
	_rect(g, 66, 78, 78, 84, "g")

	# ---- 물: 남동 바다 · 중앙을 남류하는 강 · 고원 호수 · 마을 연못 ----
	# 남동 바다(물결항구 남쪽 해안)
	_rect(g, 101, 78, MAP_W - 3, MAP_H - 3, "w")
	_rect(g, 126, 70, MAP_W - 3, MAP_H - 3, "w")
	# 중앙 강(고원 남쪽 산기슭에서 남쪽 바다로 흘러드는 물길)
	for y in range(36, 88):
		var rx: int = 72 + _js_round(sin(float(y) * 0.15) * 7.0)
		_rect(g, rx, y, rx + 2, y, "w")
	for i in range(0, 6):
		var yy: int = 88 + i
		var rx2: int = 75 + i * 5
		_rect(g, rx2, yy, rx2 + 2, yy, "w")
	# 고원 호수 2곳
	_rect(g, 56, 5, 62, 10, "w")
	_rect(g, 84, 6, 90, 11, "w")
	# 금빛마을 연못 · 숲속 호수
	_rect(g, 8, 79, 13, 83, "w")
	_rect(g, 14, 34, 18, 38, "w")
	_rect(g, 122, 28, 128, 33, "w")

	# ---- 길가 숲 군락(기본 풀 위에만 흩뿌림) ----
	_scatter(g, 6, 26, 46, 46, "T", 0.16, 11.0)
	_scatter(g, 94, 22, 136, 50, "T", 0.16, 29.0)
	_scatter(g, 30, 46, 62, 53, "T", 0.20, 41.0)
	_scatter(g, 82, 46, 114, 53, "T", 0.20, 53.0)
	_scatter(g, 42, 64, 62, 76, "T", 0.20, 67.0)
	_scatter(g, 86, 64, 104, 76, "T", 0.18, 79.0)
	_scatter(g, 6, 46, 22, 54, "T", 0.20, 89.0)
	_scatter(g, 104, 50, 136, 60, "T", 0.16, 97.0)
	_scatter(g, 6, 84, 32, 92, "T", 0.20, 103.0)

	# ---- 넓은 도로망(강은 다리로 건넌다) ----
	# 남부 간선: 금빛마을 ↔ 물결항구 (강 다리)
	_path_line(g, 24, 68, 48, 68, 2)
	_path_line(g, 48, 68, 56, 72, 2)
	_path_line(g, 56, 72, 84, 72, 2)
	_path_line(g, 84, 72, 100, 68, 2)
	_path_line(g, 100, 68, 116, 68, 2)
	# 서북 간선: 금빛마을 ↔ 별빛고원 (강 다리 · 숲길)
	_path_line(g, 24, 68, 24, 56, 2)
	_path_line(g, 24, 56, 36, 46, 2)
	_path_line(g, 36, 46, 58, 46, 2)
	_path_line(g, 58, 46, 80, 46, 2)
	_path_line(g, 80, 46, 86, 38, 2)
	_path_line(g, 86, 38, 78, 28, 2)
	_path_line(g, 78, 28, 72, 24, 2)
	# 동북 간선: 물결항구 ↔ 별빛고원 (안개 숲 관통)
	_path_line(g, 116, 68, 116, 44, 2)
	_path_line(g, 116, 44, 104, 34, 2)
	_path_line(g, 104, 34, 90, 34, 2)
	_path_line(g, 90, 34, 80, 28, 2)
	_path_line(g, 80, 28, 74, 24, 2)
	# 순환로 · 갈림길
	_path_line(g, 48, 68, 48, 56, 2)
	_path_line(g, 48, 56, 36, 46, 2)
	_path_line(g, 36, 46, 18, 46, 2)     # 서쪽 숲길 갈림길
	_path_line(g, 24, 56, 12, 56, 2)     # 서쪽 초원 갈림길
	_path_line(g, 58, 46, 58, 34, 2)     # 북서 숲길 갈림길
	_path_line(g, 58, 34, 48, 30, 2)
	_path_line(g, 66, 20, 54, 20, 2)     # 고원 전망대 길
	_path_line(g, 78, 20, 90, 20, 2)
	_path_line(g, 100, 68, 100, 56, 2)   # 동쪽 들판 순환로
	_path_line(g, 100, 56, 116, 56, 2)
	_path_line(g, 56, 72, 56, 86, 2)     # 남부 초원 갈림길
	_path_line(g, 56, 86, 40, 86, 2)

	# ---- 마을 광장 조성 ----
	var data = _get_data()
	var gold_tw: Dictionary = data.get_town("gold") if data != null else DEFAULT_GOLD
	var harbor_tw: Dictionary = data.get_town("harbor") if data != null else DEFAULT_HARBOR
	var highland_tw: Dictionary = data.get_town("highland") if data != null else DEFAULT_HIGHLAND
	if gold_tw.is_empty():
		gold_tw = DEFAULT_GOLD
	if harbor_tw.is_empty():
		harbor_tw = DEFAULT_HARBOR
	if highland_tw.is_empty():
		highland_tw = DEFAULT_HIGHLAND
	_build_town(g, gold_tw, [[19, 70], [29, 70], [24, 63]])
	_build_town(g, harbor_tw, [[111, 68], [121, 68], [116, 61]])
	_build_town(g, highland_tw, [[67, 22], [77, 22], [72, 15]])

	# ---- 길 안내 표지판(2칸 폭 도로의 한 줄만 막아 통행은 유지) ----
	for sp in [[38, 68], [60, 72], [46, 46], [66, 46], [116, 50], [98, 34], [16, 56], [56, 80], [106, 56]]:
		var sx := int(sp[0])
		var sy := int(sp[1])
		var row_s: PackedStringArray = g[sy]
		row_s[sx] = "!"
		g[sy] = row_s

	# ---- 구역 보스(X) 자리 ----
	if data != null:
		for boss_id in data.bosses:
			var spot: Array = data.bosses[boss_id]["tile"]
			var row_x: PackedStringArray = g[int(spot[1])]
			row_x[int(spot[0])] = "X"
			g[int(spot[1])] = row_x

	# ---- 스폰 지점은 항상 이동 가능한 길 ----
	for tw in [gold_tw, harbor_tw, highland_tw]:
		var spawn: Array = tw.get("spawn", [0, 0])
		var spx := int(spawn[0])
		var spy := int(spawn[1])
		if spy >= 0 and spy < MAP_H and spx >= 0 and spx < MAP_W:
			var row_p: PackedStringArray = g[spy]
			row_p[spx] = "p"
			g[spy] = row_p

	# ---- 도달 불가능한 이동 타일은 숲(T)으로 봉쇄 — 고립 구역 0건 보장 ----
	var gold_spawn: Array = gold_tw.get("spawn", [24, 69])
	_seal_unreachable(g, Vector2i(int(gold_spawn[0]), int(gold_spawn[1])))

	var rows: Array[String] = []
	for y in range(MAP_H):
		rows.append("".join(g[y]))
	return rows


static func _seal_unreachable(g: Array, start: Vector2i) -> void:
	var seen := {}
	if start.x < 0 or start.y < 0 or start.x >= MAP_W or start.y >= MAP_H:
		return
	var start_key: int = start.y * MAP_W + start.x
	seen[start_key] = true
	var queue: Array[int] = [start_key]
	var head := 0
	while head < queue.size():
		var key: int = queue[head]
		head += 1
		@warning_ignore("integer_division")
		var cy: int = key / MAP_W
		var cx: int = key % MAP_W
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = cx + d.x
			var ny: int = cy + d.y
			if nx < 0 or ny < 0 or nx >= MAP_W or ny >= MAP_H:
				continue
			var nk: int = ny * MAP_W + nx
			if seen.has(nk):
				continue
			var ch: String = g[ny][nx]
			if SOLID_TILES.has(ch):
				continue
			seen[nk] = true
			queue.append(nk)
	for y in range(MAP_H):
		var row: PackedStringArray = g[y]
		for x in range(MAP_W):
			var ch2: String = row[x]
			if SOLID_TILES.has(ch2):
				continue
			if not seen.has(y * MAP_W + x):
				row[x] = "T"
		g[y] = row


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


static func is_walkable_tile(t: String) -> bool:
	return not SOLID_TILES.has(t)


static func is_encounter_tile(t: String) -> bool:
	return ENCOUNTER_TILES.has(t)


static func tile_key(tx: int, ty: int) -> int:
	return ty * MAP_W + tx


static func bfs_distances(rows_data: Array[String], start: Vector2i) -> Dictionary:
	## start에서 4방향 BFS — 도달 가능한 모든 이동 타일의 스텝 수. key = ty * MAP_W + tx.
	var dist := {}
	if start.x < 0 or start.y < 0 or start.x >= MAP_W or start.y >= MAP_H:
		return dist
	if SOLID_TILES.has(rows_data[start.y].substr(start.x, 1)):
		return dist
	var start_key: int = start.y * MAP_W + start.x
	dist[start_key] = 0
	var queue: Array[int] = [start_key]
	var head := 0
	while head < queue.size():
		var key: int = queue[head]
		head += 1
		@warning_ignore("integer_division")
		var cy: int = key / MAP_W
		var cx: int = key % MAP_W
		var nd: int = int(dist[key]) + 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = cx + d.x
			var ny: int = cy + d.y
			if nx < 0 or ny < 0 or nx >= MAP_W or ny >= MAP_H:
				continue
			var nk: int = ny * MAP_W + nx
			if dist.has(nk):
				continue
			if SOLID_TILES.has(rows_data[ny].substr(nx, 1)):
				continue
			dist[nk] = nd
			queue.append(nk)
	return dist


static func gold_bfs() -> Dictionary:
	## 금빛마을 스폰 기준 BFS 거리 캐시(테스트·검증용).
	if _cached_dist.is_empty():
		var data = _get_data()
		var spawn := Vector2i(24, 69)
		if data != null:
			var tw: Dictionary = data.get_town("gold")
			var sp: Array = tw.get("spawn", [24, 69])
			if sp.size() >= 2:
				spawn = Vector2i(int(sp[0]), int(sp[1]))
		_cached_dist = bfs_distances(rows(), spawn)
	return _cached_dist


static func town_spawns() -> Array[Vector2i]:
	var spawns: Array[Vector2i] = []
	var data = _get_data()
	if data != null:
		for town_id in data.towns:
			var tw: Dictionary = data.towns[town_id]
			var sp: Array = tw.get("spawn", [])
			if sp.size() >= 2:
				spawns.append(Vector2i(int(sp[0]), int(sp[1])))
	if spawns.is_empty():
		spawns = DEFAULT_SPAWNS.duplicate()
	return spawns


static func sanitize_spawn(rows_data: Array[String], tx: int, ty: int) -> Vector2i:
	## 구 맵(72×48) 좌표 · 벽/물 위 · 고립 타일 좌표를 안전한 도로/스폰 타일로 보정한다.
	## 이미 이동 가능하고 마을 도로망에서 도달 가능하면 그대로 둔다.
	var spawns := town_spawns()
	if spawns.is_empty():
		return Vector2i(tx, ty)
	var nearest := spawns[0]
	var best_d := 1 << 30
	for sp in spawns:
		var d := absi(sp.x - tx) + absi(sp.y - ty)
		if d < best_d:
			best_d = d
			nearest = sp
	var dist := bfs_distances(rows_data, nearest)
	if is_walkable_tile(tile_at(rows_data, tx, ty)) and dist.has(tile_key(tx, ty)):
		return Vector2i(tx, ty)
	# 도달 불가/고체 → 가장 가까운「도로(p)」도달 타일, 없으면 가장 가까운 도달 타일.
	var best := nearest
	var best_road := false
	var best_man := 1 << 30
	for key in dist:
		@warning_ignore("integer_division")
		var ky: int = key / MAP_W
		var kx: int = key % MAP_W
		var man := absi(kx - tx) + absi(ky - ty)
		var is_road: bool = rows_data[ky].substr(kx, 1) == "p"
		if best_road and not is_road:
			continue
		if is_road and not best_road:
			best = Vector2i(kx, ky)
			best_road = true
			best_man = man
		elif man < best_man or (man == best_man and (ky < best.y or (ky == best.y and kx < best.x))):
			best = Vector2i(kx, ky)
			best_man = man
	return best


static func zone_info(tx: int, ty: int) -> Dictionary:
	## 구역명과 토스트 부제 — 144×96 대륙 좌표 기준.
	if tx >= 58 and tx <= 86 and ty <= 30:
		return {"name": "별빛고원", "subtitle": "별빛이 내리는 고원 지대"}
	if ty <= 30:
		return {"name": "별빛 산악로", "subtitle": "구역 진입"}
	if tx <= 46 and ty >= 27 and ty <= 52:
		return {"name": "솔빛 숲길", "subtitle": "구역 진입"}
	if tx >= 94 and ty >= 20 and ty <= 52:
		return {"name": "안개 숲길", "subtitle": "구역 진입"}
	if tx <= 50 and ty >= 56:
		return {"name": "금빛마을", "subtitle": "별빛이 내리는 첫 마을"}
	if tx >= 98 and ty >= 54:
		return {"name": "물결항구", "subtitle": "바닷바람이 부는 항구 마을"}
	return {"name": "바람 들판길", "subtitle": "구역 진입"}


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


static func boss_at(tx: int, ty: int) -> String:
	for boss_id in _get_data().bosses:
		var spot: Array = _get_data().bosses[boss_id]["tile"]
		if int(spot[0]) == tx and int(spot[1]) == ty:
			return boss_id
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
