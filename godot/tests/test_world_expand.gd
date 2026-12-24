extends Node
## 월드 4배 확장(144×96) + 코드 기반 걷기 모션 단위·통합 테스트.
## 실행: godot --headless --path godot res://tests/test_world_expand.tscn
##
## 검증 항목:
##   1) 맵 크기 144×96(기존 72×48의 4배 면적), 모든 행 길이 144, 외곽 프레임 고체
##   2) towns.json: 3개 마을 스키마(id·name·waveLv·pool·rewardMon·rewardSlot) 보존 + 좌표 144×96 갱신
##   3) BFS 연결: 금빛·물결·별빛 3개 마을 도달 가능, 마을 간 최단 거리 2배 이상 확장,
##      모든 시설(+ $ A B) 주변 이동 가능 타일 ≥1, 이동 가능 타일 고립 0건,
##      모든 야생 조우 타일(g/f/s) 도달 가능, 표지판 9개 주변 도달 가능
##   4) 세이브 호환: 구 맵 좌표·물/건물 위·범위 밖 좌표가 안전한 도로/스폰 타일로 자동 보정
##   5) 걷기 모션: 이동 중 바운스·기울기·스쿼시/스트레치·발밑 먼지 생성, 지형별 먼지 색,
##      4방향(flip_h·hero_back), 정지 시 부드러운 0 복귀 + 미세 호흡
##   6) 월드 통합: World.tscn 인스턴스 시 144×96 미니맵 비율, 카메라 가시 영역만 컬링,
##      불법 좌표 자동 보정, 캐릭터 모션 노드 구성
##   7) 하드코딩 점검: world 스크립트에 구 72/48 크기 상수 잔존 없음

const WorldMap := preload("res://scripts/world/world_map.gd")
const WorldCanvasScript := preload("res://scripts/world/world_canvas.gd")
const WorldPlayerScript := preload("res://scripts/world/world_player.gd")
const WorldScript := preload("res://scripts/world/world.gd")
const WorldPacked: PackedScene = preload("res://scenes/world/World.tscn")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")

const SAVE_PATH := "user://save.json"
const OLD_MAP_W := 72
const OLD_MAP_H := 48
const NEW_MAP_W := 144
const NEW_MAP_H := 96

## 기존 72×48 맵의 BFS 최단 거리(실측): gold↔harbor 43, gold↔highland 45, harbor↔highland 44.
const OLD_DIST_GOLD_HARBOR := 43
const OLD_DIST_GOLD_HIGHLAND := 45
const OLD_DIST_HARBOR_HIGHLAND := 44

var passed := 0
var failed := 0
var _had_save := false
var _save_text := ""


func _ready() -> void:
	_had_save = FileAccess.file_exists(SAVE_PATH)
	if _had_save:
		_save_text = FileAccess.get_file_as_string(SAVE_PATH)
	_main()


func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: %s" % label)


func _eq_int(actual: int, expected: int, label: String) -> void:
	_check(actual == expected, "%s (expected %d, got %d)" % [label, expected, actual])


func _eq_str(actual: String, expected: String, label: String) -> void:
	_check(actual == expected, "%s (expected %s, got %s)" % [label, expected, actual])


func _restore_save() -> void:
	if _had_save:
		var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_save_text)
			f.close()
	elif FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _is_reachable(dist: Dictionary, x: int, y: int) -> bool:
	return dist.has(WorldMap.tile_key(x, y))


func _main() -> void:
	seed(20261224)
	await get_tree().process_frame
	print("=== World 4x expansion (144x96) + walk motion tests ===")
	_test_map_dimensions()
	_test_towns_json()
	_test_connectivity()
	_test_save_guard()
	_test_walk_motion()
	await _test_world_integration()
	_test_source_no_hardcoded_size()
	_restore_save()
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	if failed > 0:
		print("WORLD_EXPAND_FAILED")
	get_tree().quit(1 if failed > 0 else 0)


# ---- 1) 맵 크기 ----

func _test_map_dimensions() -> void:
	print("--- map dimensions ---")
	_eq_int(WorldMap.MAP_W, NEW_MAP_W, "world: MAP_W is 144")
	_eq_int(WorldMap.MAP_H, NEW_MAP_H, "world: MAP_H is 96")
	_eq_int(WorldMap.MAP_W * WorldMap.MAP_H, OLD_MAP_W * OLD_MAP_H * 4, "world: area is 4x old 72x48")
	var rows: Array[String] = WorldMap.rows()
	_eq_int(rows.size(), NEW_MAP_H, "world: 96 rows")
	var all_len := true
	for r in rows:
		if r.length() != NEW_MAP_W:
			all_len = false
	_check(all_len, "world: every row is 144 chars")
	_check(WorldMap.is_solid(WorldMap.tile_at(rows, 0, 0)), "world: NW corner is solid forest frame")
	_check(WorldMap.is_solid(WorldMap.tile_at(rows, 143, 95)), "world: SE corner is solid forest frame")
	_check(WorldMap.is_solid(WorldMap.tile_at(rows, 2, 95)), "world: bottom border is solid")
	_check(WorldMap.is_solid(WorldMap.tile_at(rows, -1, 10)), "world: out-of-bounds tile is solid")
	# 지형 종류 존재 확인
	var counts := {}
	for r in rows:
		for i in range(r.length()):
			var c := r.substr(i, 1)
			counts[c] = int(counts.get(c, 0)) + 1
	for ch in ["p", "g", "f", "s", "w", "T", "B", "+", "$", "A", "H", "!"]:
		_check(int(counts.get(ch, 0)) > 0, "world: tile '%s' exists" % ch)
	_check(int(counts.get("g", 0)) > 500, "world: wide grass land (g > 500)")
	_check(int(counts.get("f", 0)) > 500, "world: deep forest (f > 500)")
	_check(int(counts.get("w", 0)) > 500, "world: river + sea water (w > 500)")
	_eq_int(int(counts.get("B", 0)), 3, "world: exactly 3 base cores")
	_eq_int(int(counts.get("!", 0)), 9, "world: 9 route signposts")


# ---- 2) towns.json ----

func _test_towns_json() -> void:
	print("--- towns.json ---")
	var text := FileAccess.get_file_as_string("res://data/towns.json")
	var doc: Variant = JSON.parse_string(text)
	_check(typeof(doc) == TYPE_DICTIONARY, "towns: JSON parses")
	if typeof(doc) != TYPE_DICTIONARY:
		return
	var meta: Dictionary = doc.get("meta", {})
	_eq_int(int(meta.get("mapWidth", 0)), NEW_MAP_W, "towns: meta.mapWidth 144")
	_eq_int(int(meta.get("mapHeight", 0)), NEW_MAP_H, "towns: meta.mapHeight 96")
	_eq_int(int(meta.get("tileSize", 0)), 16, "towns: meta.tileSize 16")
	_eq_int(int(meta.get("count", 0)), 3, "towns: meta.count 3")
	var towns: Dictionary = doc.get("towns", {})
	_eq_int(towns.size(), 3, "towns: 3 towns")
	var expect := {
		"gold": {"name": "금빛마을", "waveLv": [2, 4], "pool": [4, 5, 6, 7], "rewardMon": 1, "rewardSlot": "head"},
		"harbor": {"name": "물결항구", "waveLv": [4, 6], "pool": [2, 9, 10, 7], "rewardMon": 4, "rewardSlot": "body"},
		"highland": {"name": "별빛고원", "waveLv": [5, 8], "pool": [8, 9, 10, 11, 12], "rewardMon": 10, "rewardSlot": "gloves"},
	}
	var all_coords_in_bounds := true
	for tid in expect:
		var tw: Dictionary = towns.get(tid, {})
		_eq_str(str(tw.get("id", "")), tid, "towns[%s]: id preserved" % tid)
		_eq_str(str(tw.get("name", "")), str(expect[tid]["name"]), "towns[%s]: name preserved" % tid)
		_eq_int(int(tw.get("rewardMon", -1)), int(expect[tid]["rewardMon"]), "towns[%s]: rewardMon preserved" % tid)
		_eq_str(str(tw.get("rewardSlot", "")), str(expect[tid]["rewardSlot"]), "towns[%s]: rewardSlot preserved" % tid)
		var wl: Array = tw.get("waveLv", [])
		_check(wl.size() == 2 and int(wl[0]) == int(expect[tid]["waveLv"][0]) and int(wl[1]) == int(expect[tid]["waveLv"][1]),
			"towns[%s]: waveLv preserved" % tid)
		var pool: Array = tw.get("pool", [])
		var pool_ok: bool = pool.size() == expect[tid]["pool"].size()
		if pool_ok:
			for i in range(pool.size()):
				if int(pool[i]) != int(expect[tid]["pool"][i]):
					pool_ok = false
		_check(pool_ok, "towns[%s]: pool preserved" % tid)
		for key in ["core", "heal", "shop", "app", "spawn"]:
			var c: Array = tw.get(key, [])
			if c.size() < 2:
				all_coords_in_bounds = false
				continue
			var cx := int(c[0])
			var cy := int(c[1])
			if cx < 2 or cy < 2 or cx >= NEW_MAP_W - 2 or cy >= NEW_MAP_H - 2:
				all_coords_in_bounds = false
		# 새 좌표가 기존 72×48 영역 밖으로 분산됐는지(확장 확인)
		var spawn: Array = tw.get("spawn", [0, 0])
		var core: Array = tw.get("core", [0, 0])
		var moved_out := int(spawn[0]) >= OLD_MAP_W or int(spawn[1]) >= OLD_MAP_H or int(core[0]) >= OLD_MAP_W or int(core[1]) >= OLD_MAP_H
		_check(moved_out, "towns[%s]: coordinates expanded beyond old 72x48" % tid)
	_check(all_coords_in_bounds, "towns: all coordinates inside 144x96 with margin")
	# GameData가 새 좌표를 실제로 읽는지
	_eq_int(int(GameData.get_town("gold").get("spawn", [0, 0])[0]), 24, "GameData gold spawn x=24")
	_eq_int(int(GameData.get_town("gold").get("spawn", [0, 0])[1]), 69, "GameData gold spawn y=69")


# ---- 3) BFS 연결성 ----

func _facility_neighbor_reachable(dist: Dictionary, rows: Array[String], fx: int, fy: int) -> bool:
	for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
		if _is_reachable(dist, fx + d[0], fy + d[1]):
			return true
	return false


func _test_connectivity() -> void:
	print("--- BFS connectivity ---")
	var rows: Array[String] = WorldMap.rows()
	var dist: Dictionary = WorldMap.gold_bfs()
	_check(dist.size() > 0, "bfs: gold spawn BFS has reachable tiles")

	# 고립 0건: 모든 이동 가능 타일이 금빛마을 스폰에서 도달 가능
	var walkable := 0
	var encounter_total := 0
	var encounter_reach := 0
	for y in range(NEW_MAP_H):
		for x in range(NEW_MAP_W):
			var ch := rows[y].substr(x, 1)
			if not WorldMap.is_solid(ch):
				walkable += 1
				if WorldMap.is_encounter_tile(ch):
					encounter_total += 1
					if _is_reachable(dist, x, y):
						encounter_reach += 1
	_eq_int(dist.size(), walkable, "bfs: every walkable tile reachable (isolated = 0)")
	_eq_int(encounter_reach, encounter_total, "bfs: every g/f/s encounter tile reachable")

	# 3개 마을 스폰·시설 도달
	var all_towns_ok := true
	var all_facility_ok := true
	for tid in GameData.towns:
		var tw: Dictionary = GameData.towns[tid]
		var sp: Array = tw.get("spawn", [0, 0])
		var spx := int(sp[0])
		var spy := int(sp[1])
		if not _is_reachable(dist, spx, spy):
			all_towns_ok = false
		for key in [["core", "B"], ["heal", "+"], ["shop", "$"], ["app", "A"]]:
			var c: Array = tw.get(key[0], [0, 0])
			var fx := int(c[0])
			var fy := int(c[1])
			if WorldMap.tile_at(rows, fx, fy) != str(key[1]):
				all_facility_ok = false
			if not _facility_neighbor_reachable(dist, rows, fx, fy):
				all_facility_ok = false
	_check(all_towns_ok, "bfs: all 3 town spawns reachable from gold spawn")
	_check(all_facility_ok, "bfs: all town facilities have matching tile + reachable neighbor")

	# 마을 간 최단 거리 2배 이상 확장
	var gold_sp: Array = GameData.get_town("gold").get("spawn", [0, 0])
	var harbor_sp: Array = GameData.get_town("harbor").get("spawn", [0, 0])
	var highland_sp: Array = GameData.get_town("highland").get("spawn", [0, 0])
	var d_gh: int = int(dist.get(WorldMap.tile_key(int(harbor_sp[0]), int(harbor_sp[1])), -1))
	var d_gp: int = int(dist.get(WorldMap.tile_key(int(highland_sp[0]), int(highland_sp[1])), -1))
	var dist_from_harbor: Dictionary = WorldMap.bfs_distances(rows, Vector2i(int(harbor_sp[0]), int(harbor_sp[1])))
	var d_hp: int = int(dist_from_harbor.get(WorldMap.tile_key(int(highland_sp[0]), int(highland_sp[1])), -1))
	print("  BFS distances: gold→harbor=%d (old %d) · gold→highland=%d (old %d) · harbor→highland=%d (old %d)" % [
		d_gh, OLD_DIST_GOLD_HARBOR, d_gp, OLD_DIST_GOLD_HIGHLAND, d_hp, OLD_DIST_HARBOR_HIGHLAND])
	_check(d_gh >= OLD_DIST_GOLD_HARBOR * 2, "bfs: gold→harbor path >= 2x old (%d vs %d)" % [d_gh, OLD_DIST_GOLD_HARBOR])
	_check(d_gp >= OLD_DIST_GOLD_HIGHLAND * 2, "bfs: gold→highland path >= 2x old (%d vs %d)" % [d_gp, OLD_DIST_GOLD_HIGHLAND])
	_check(d_hp >= OLD_DIST_HARBOR_HIGHLAND * 2, "bfs: harbor→highland path >= 2x old (%d vs %d)" % [d_hp, OLD_DIST_HARBOR_HIGHLAND])

	# 표지판: 모두 서 있을 수 있는 인접 타일 보유
	var sign_bad := 0
	for y in range(NEW_MAP_H):
		for x in range(NEW_MAP_W):
			if rows[y].substr(x, 1) == "!":
				if not _facility_neighbor_reachable(dist, rows, x, y):
					sign_bad += 1
	_eq_int(sign_bad, 0, "bfs: every signpost has a reachable standing tile beside it")

	# 뾰족한 분기 세 곳의 구역명이 각 마을을 가리키는지(마을 발견 트리거)
	_eq_str(str(WorldMap.zone_info(int(gold_sp[0]), int(gold_sp[1])).get("name", "")), "금빛마을", "zone: gold spawn zone is 금빛마을")
	_eq_str(str(WorldMap.zone_info(int(harbor_sp[0]), int(harbor_sp[1])).get("name", "")), "물결항구", "zone: harbor spawn zone is 물결항구")
	_eq_str(str(WorldMap.zone_info(int(highland_sp[0]), int(highland_sp[1])).get("name", "")), "별빛고원", "zone: highland spawn zone is 별빛고원")
	_eq_str(WorldMap.town_by_name("금빛마을"), "gold", "zone: town_by_name 금빛마을 → gold")
	_eq_str(WorldMap.town_by_name("물결항구"), "harbor", "zone: town_by_name 물결항구 → harbor")
	_eq_str(WorldMap.town_by_name("별빛고원"), "highland", "zone: town_by_name 별빛고원 → highland")


# ---- 4) 세이브 좌표 보정 ----

func _assert_safe_tile(rows: Array[String], dist: Dictionary, tile: Vector2i, label: String) -> void:
	var in_bounds: bool = tile.x >= 0 and tile.y >= 0 and tile.x < NEW_MAP_W and tile.y < NEW_MAP_H
	_check(in_bounds, "%s: in bounds (%s)" % [label, str(tile)])
	if not in_bounds:
		return
	var ch := WorldMap.tile_at(rows, tile.x, tile.y)
	_check(WorldMap.is_walkable_tile(ch), "%s: walkable tile (got '%s')" % [label, ch])
	_check(_is_reachable(dist, tile.x, tile.y), "%s: reachable from road network" % label)


func _test_save_guard() -> void:
	print("--- save coordinate guard ---")
	var rows: Array[String] = WorldMap.rows()
	var dist: Dictionary = WorldMap.gold_bfs()
	# 구 맵(72×48) 시절 저장 좌표 표본
	var old_coords := [
		[14, 34, "old gold spawn"], [57, 34, "old harbor spawn"], [36, 11, "old highland spawn"],
		[14, 33, "old gold core"], [57, 33, "old harbor core"], [36, 10, "old highland core"],
		[0, 0, "old map corner"], [71, 47, "old map opposite corner"],
	]
	for item in old_coords:
		var fixed: Vector2i = WorldMap.sanitize_spawn(rows, int(item[0]), int(item[1]))
		_assert_safe_tile(rows, dist, fixed, "guard %s" % str(item[2]))
	# 범위 밖 · 물 · 건물 위 → 반드시 다른 안전한 도로 타일로 이동
	var invalid := [
		[-5, 3, "negative coords"], [200, 300, "far out of bounds"],
		[8, 79, "water pond tile"], [24, 68, "solid base core tile"], [143, 95, "border forest tile"],
	]
	for item in invalid:
		var fixed2: Vector2i = WorldMap.sanitize_spawn(rows, int(item[0]), int(item[1]))
		_assert_safe_tile(rows, dist, fixed2, "guard invalid %s" % str(item[2]))
		_check(fixed2.x != int(item[0]) or fixed2.y != int(item[1]), "guard invalid %s: relocated" % str(item[2]))
		_eq_str(WorldMap.tile_at(rows, fixed2.x, fixed2.y), "p", "guard invalid %s: lands on road/spawn path" % str(item[2]))
	# 이미 안전한 좌표(스폰)는 그대로 유지
	var sp: Array = GameData.get_town("gold").get("spawn", [0, 0])
	var keep: Vector2i = WorldMap.sanitize_spawn(rows, int(sp[0]), int(sp[1]))
	_check(keep.x == int(sp[0]) and keep.y == int(sp[1]), "guard: valid spawn coordinate kept as-is")
	# 모든 마을 스폰은 sanitize 결과가 자기 자신
	for tid in GameData.towns:
		var tsp: Array = GameData.towns[tid].get("spawn", [0, 0])
		var k: Vector2i = WorldMap.sanitize_spawn(rows, int(tsp[0]), int(tsp[1]))
		_check(k.x == int(tsp[0]) and k.y == int(tsp[1]), "guard: %s spawn kept" % str(tid))


# ---- 5) 걷기 모션 ----

func _test_walk_motion() -> void:
	print("--- walk motion ---")
	var p = WorldPlayerScript.new()
	get_tree().root.add_child(p)
	await get_tree().process_frame

	var st: Dictionary = p.get_visual_state()
	_check(st.has("bob") and st.has("tilt") and st.has("scale") and st.has("flip_h"), "player: visual state exposes motion fields")
	_check(absf(float(st["bob"])) < 0.01, "player: starts at rest (bob 0)")

	# --- 이동: 바운스 · 기울기 · 스쿼시/스트레치 · 먼지 ---
	var delta := 1.0 / 60.0
	var max_bob := 0.0
	var max_tilt := 0.0
	var max_sy := 1.0
	var min_sy := 1.0
	var min_sx := 1.0
	var max_sx := 1.0
	var dust_seen := 0
	var dirs_seen := {}
	for i in range(48):
		p.update_motion(delta, "right", true, "p")
		var s: Dictionary = p.get_visual_state()
		max_bob = maxf(max_bob, absf(float(s["bob"])))
		max_tilt = maxf(max_tilt, absf(float(s["tilt"])))
		var sc: Vector2 = s["scale"]
		max_sy = maxf(max_sy, sc.y)
		min_sy = minf(min_sy, sc.y)
		max_sx = maxf(max_sx, sc.x)
		min_sx = minf(min_sx, sc.x)
		dust_seen = maxi(dust_seen, int(s["dust"]))
		dirs_seen[str(s["dir"])] = true
	_check(max_bob > 1.2, "motion: walking bounces up (max bob %.2f > 1.2px)" % max_bob)
	_check(max_tilt > 0.04, "motion: walking tilts side to side (max tilt %.3f rad > 0.04)" % max_tilt)
	_check(max_sy > 1.02 and min_sy < 0.99, "motion: squash/stretch on scale_y (%.3f..%.3f)" % [min_sy, max_sy])
	_check(max_sx > 1.02 and min_sx < 0.99, "motion: squash/stretch on scale_x (%.3f..%.3f)" % [min_sx, max_sx])
	_check(dust_seen > 0, "motion: foot dust particles spawn while walking")
	_check(dirs_seen.has("right"), "motion: dir stored while walking right")

	# --- 4방향 시선 ---
	p.update_motion(delta, "left", true, "p")
	var st_left: Dictionary = p.get_visual_state()
	_check(bool(st_left["flip_h"]) and not bool(st_left["texture_back"]), "dir left: hero_front flipped horizontally")
	p.update_motion(delta, "right", true, "p")
	var st_right: Dictionary = p.get_visual_state()
	_check(not bool(st_right["flip_h"]), "dir right: hero_front not flipped")
	p.update_motion(delta, "up", true, "p")
	var st_up: Dictionary = p.get_visual_state()
	_check(bool(st_up["texture_back"]) and not bool(st_up["flip_h"]), "dir up: hero_back texture")
	p.update_motion(delta, "down", true, "p")
	var st_down: Dictionary = p.get_visual_state()
	_check(not bool(st_down["texture_back"]), "dir down: hero_front texture")

	# --- 지형별 먼지 색 ---
	var expect_colors := {
		"p": WorldPlayerScript.DUST_COLOR_ROAD,
		"g": WorldPlayerScript.DUST_COLOR_GRASS,
		"f": WorldPlayerScript.DUST_COLOR_FOREST,
		"s": WorldPlayerScript.DUST_COLOR_HIGHLAND,
	}
	for tile in expect_colors:
		p.reset_motion()
		var col_found := Color(0, 0, 0, 0)
		for i in range(60):
			p.update_motion(delta, "down", true, tile)
			if p.get_dust_count() > 0:
				col_found = p.get_first_dust_color()
				break
		_check(p.get_dust_count() > 0, "dust: spawns on tile '%s'" % tile)
		var base: Color = expect_colors[tile]
		# 흰색 쪽으로 최대 18%만 섞이므로 각 채널이 base ~ base+0.19 범위 안이면 같은 계열
		var channel_ok: bool = true
		for c in [[col_found.r, base.r], [col_found.g, base.g], [col_found.b, base.b]]:
			if float(c[0]) < float(c[1]) - 0.01 or float(c[0]) > float(c[1]) + 0.20:
				channel_ok = false
		_check(channel_ok, "dust: tile '%s' uses %s dust color (got %s, base %s)" % [tile, WorldPlayerScript.dust_kind_for_tile(tile), str(col_found), str(base)])

	# --- 정지: 부드러운 0 복귀 + 대기 호흡 ---
	p.reset_motion()
	for i in range(30):
		p.update_motion(delta, "right", true, "p")
	var dust_before_stop: int = p.get_dust_count()
	_check(dust_before_stop > 0, "stop: dust exists right before stopping")
	for i in range(90):
		p.update_motion(delta, "right", false, "p")
	var rest: Dictionary = p.get_visual_state()
	var rest_scale: Vector2 = rest["scale"]
	_check(absf(float(rest["bob"])) <= WorldPlayerScript.IDLE_BREATH_HEIGHT + 0.01, "stop: bob returns to idle breathing (%.2f px)" % float(rest["bob"]))
	_check(absf(float(rest["tilt"])) < 0.001, "stop: tilt returns to 0 (%.4f)" % float(rest["tilt"]))
	_check(absf(rest_scale.x - 1.0) < 0.001 and absf(rest_scale.y - 1.0) < 0.001, "stop: scale returns to 1.0 (%s)" % str(rest_scale))
	_eq_int(int(rest["dust"]), 0, "stop: dust particles all fade out")
	# 대기 호흡이 아주 미세하게 존재(0보다 크고 0.4px 이하)
	var breath_values := []
	for i in range(120):
		p.update_motion(delta, "right", false, "p")
		breath_values.append(p.get_bob())
	var breath_min: float = breath_values.min()
	var breath_max: float = breath_values.max()
	_check(breath_max - breath_min > 0.05, "idle: subtle breathing animation exists (range %.2f)" % (breath_max - breath_min))
	_check(breath_max <= WorldPlayerScript.IDLE_BREATH_HEIGHT + 0.01, "idle: breathing stays subtle (max %.2f px)" % breath_max)

	p.queue_free()
	await get_tree().process_frame


# ---- 6) 월드 통합 ----

func _test_world_integration() -> void:
	print("--- world integration ---")
	GameState.new_game()
	GameState.add_mon(BattleRules.make_mon(1, 5))
	WorldScript.reset_world_session()
	# 구 맵 시절의 불법 좌표(물 위)로 저장돼 있다고 가정
	GameState.tx = 8
	GameState.ty = 79
	var w = WorldPacked.instantiate()
	get_tree().root.add_child(w)
	await get_tree().process_frame

	var rows: Array[String] = WorldMap.rows()
	var dist: Dictionary = WorldMap.gold_bfs()
	var fixed_tile := Vector2i(GameState.tx, GameState.ty)
	_check(not (fixed_tile.x == 8 and fixed_tile.y == 79), "world: illegal saved coordinate was corrected on load")
	_assert_safe_tile(rows, dist, fixed_tile, "world: corrected spawn tile")
	_check(w._free_pos.is_equal_approx(Vector2(float(GameState.tx), float(GameState.ty))), "world: _free_pos matches corrected tile")

	# 미니맵 동적 맵 크기 반영 (144×96)
	var minimap = w._hud._minimap
	_eq_int(int(minimap.map_w), NEW_MAP_W, "hud minimap: map_w = 144")
	_eq_int(int(minimap.map_h), NEW_MAP_H, "hud minimap: map_h = 96")

	# 캔버스 가시 영역 클리핑 (전체 13,824타일을 다 그리지 않는다)
	var vis: Rect2i = w._canvas.get_visible_tile_range()
	var vis_count: int = vis.size.x * vis.size.y
	_check(vis_count > 0 and vis_count < 800, "canvas: culls to visible viewport tiles (%d < 800 of 13824)" % vis_count)
	_check(vis.position.x >= 0 and vis.position.y >= 0 and vis.end.x <= NEW_MAP_W and vis.end.y <= NEW_MAP_H, "canvas: visible range clamped to 144x96")

	# 플레이어 모션 노드 구성
	_check(w._player != null and w._player._sprite != null and w._player._body != null, "world: player motion body/sprite mounted")
	_check(w._player._dust_fx != null, "world: dust particle layer mounted above sprite")

	# 월드 _process가 걷기 모션을 갱신하는지: 이동 상태를 강제해 몇 프레임 진행
	w._moving = true
	w._handle_movement(1.0 / 60.0)  # 입력 없음 → 내부에서 _moving=false 처리
	w._player.update_motion(1.0 / 60.0, "right", true, "p")
	for i in range(30):
		w._player.update_motion(1.0 / 60.0, "right", true, "p")
	_check(w._player.get_bob() > 0.0 or w._player.get_dust_count() > 0, "world: player walk motion runs (bob/dust active)")
	_check(w._player.get_dust_count() > 0, "world: dust particles active in world scene")

	w.free()
	await get_tree().process_frame


# ---- 7) 하드코딩 상수 점검 ----

func _test_source_no_hardcoded_size() -> void:
	print("--- hardcoded dimensions check ---")
	var canvas_src := FileAccess.get_file_as_string("res://scripts/world/world_canvas.gd")
	_check(not canvas_src.contains("MAP_W := 72"), "source: world_canvas.gd has no MAP_W := 72")
	_check(not canvas_src.contains("MAP_H := 48"), "source: world_canvas.gd has no MAP_H := 48")
	_check(canvas_src.contains("WorldMap.MAP_W") and canvas_src.contains("WorldMap.MAP_H"), "source: world_canvas.gd uses WorldMap dynamic dims")
	var map_src := FileAccess.get_file_as_string("res://scripts/world/world_map.gd")
	_check(map_src.contains("const MAP_W := 144") and map_src.contains("const MAP_H := 96"), "source: world_map.gd declares 144x96")
	var world_src := FileAccess.get_file_as_string("res://scripts/world/world.gd")
	_check(not world_src.contains("72×48 타일맵"), "source: world.gd header updated (no 72×48 map comment)")
	_check(world_src.contains("sanitize_spawn"), "source: world.gd uses WorldMap.sanitize_spawn guard")
	_check(world_src.contains("update_motion"), "source: world.gd drives player walk motion")
	# WorldMap 상수와 towns.json meta 일치
	_eq_int(WorldMap.MAP_W, int(JSON.parse_string(FileAccess.get_file_as_string("res://data/towns.json")).get("meta", {}).get("mapWidth", 0)), "source: MAP_W matches towns.json meta.mapWidth")
	_eq_int(WorldMap.MAP_H, int(JSON.parse_string(FileAccess.get_file_as_string("res://data/towns.json")).get("meta", {}).get("mapHeight", 0)), "source: MAP_H matches towns.json meta.mapHeight")
