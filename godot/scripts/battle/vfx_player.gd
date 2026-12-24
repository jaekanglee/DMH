extends Node2D
## 2층 VFX 플레이어 — SPECIES_COMBAT_DESIGN §3 (9속성 × 5모양) 절차적 픽셀풍 이펙트.
##
## 새 스프라이트·아틀라스 없이 기존 1장 도트 위에 Line2D 대신 Node2D._draw()로 그린다.
## 색·모양·수치는 godot/data/vfx_presets.json(9속성 팔레트 × 5모양 레이어)과
## skills.json의 shape 태그에서만 읽는다(종 ID·스킬 ID 분기 없음).
##
## 사용: VfxPlayer.play_skill(fx_parent, skill, from_pos, targets, "turn", speed)
##   - from_pos: 시전자 발밑 좌표(무대/뷰포트 로컬)
##   - targets:  피격 대상 좌표 Array[Vector2] (aoe면 생존 적 전원)
##   - mode:     "turn" | "defense" (defense면 defense_life 기준으로 수명 축소)
##   - speed:    1x/2x 배속 — 모든 수명에 /speed 동일 적용(elapsed += delta * speed).
##
## 모양:
##   bolt   — 시전자 → 대상으로 실제 날아가는 발사체(속성 코어·꼬리·잔상) + 명중 스파크·링
##   strike — 대상 위 45° 대각선 베기 호 + 세로 강타 섬광 + 십자 히트 스파크
##   burst  — 대상마다 방사형 스파이크 + 코어 + 확산 링 + 파편 파티클
##   wave   — 시전자 → 적군 중심을 쓸고 지나가는 충격파 아크 + 이중 링 + 대상 잔상 링 + 다중 피격 스파크
##   field  — 적군 전체를 덮는 반투명 속성 장판 + 속성 입자 + 펄스 링 + 대상별 피격 스파크
##
## 시각 전용·비동기: 피해 계산에는 관여하지 않는다. 수명이 끝나면 스스로 queue_free().
## 난수는 쓰지 않는다(결정적 해시) — 전투 테스트의 RNG 시퀀스를 흔들지 않기 위해서다.

const SHAPES: Array[String] = ["bolt", "strike", "burst", "wave", "field"]
const FALLBACK_SHAPE := "bolt"
const FALLBACK_COLOR := "#7d8590"
const BODY_OFFSET := Vector2(0.0, -6.0)
const MUZZLE_OFFSET := Vector2(0.0, -10.0)

## 같은 shape의 모든 속성이 main 색을 하나만 쓰도록(테스트 검증용) 색은 palette에서만 읽는다.
var shape_id: String = FALLBACK_SHAPE
var element_id: String = "neutral"
var mode: String = "turn"
var speed: float = 1.0
## 1x 기준 전체 수명(초). speed와 무관한 원본이며, 실제 노드 수명은 life / speed다.
var life: float = 0.2
## speed가 곱해진 1x 기준 경과(초). elapsed >= life 이면 정리.
var elapsed: float = 0.0
## 피격 임팩트 순간(1x 초) — bolt는 도착 시점(수명의 약 70%), 나머지는 레이어 1 피크(0.04~0.06).
var hit_time: float = 0.05
var from_pos: Vector2 = Vector2.ZERO
var target_positions: Array[Vector2] = []
var palette: Dictionary = {}
var finished_flag: bool = false

var _layers: Array = []
var _shape_life: float = 0.2
var _time_scale: float = 1.0


# ---- 정적 진입점 ----

static func resolve_shape(raw: String) -> String:
	## 허용 5종 밖이면 fallback_shape(bolt). vfx_presets.json의 fallback_shape를 우선한다.
	if SHAPES.has(raw):
		return raw
	var presets := _static_presets()
	var fb := str(presets.get("fallback_shape", FALLBACK_SHAPE))
	return fb if SHAPES.has(fb) else FALLBACK_SHAPE


static func hit_time_for(shape_raw: String, p_mode: String = "turn") -> float:
	## 피격 순간(1x 초) — 순수 함수(테스트·호출 측 타이밍용).
	var shape := resolve_shape(shape_raw)
	var presets := _static_presets()
	var sp: Dictionary = presets.get("shapes", {}).get(shape, {})
	var base := float(sp.get("life", 0.2))
	if p_mode == "defense":
		base = float(sp.get("defense_life", base))
	if shape == "bolt":
		return base * 0.70
	return clampf(base * 0.35, 0.04, 0.06)


static func total_life_for(shape_raw: String, p_mode: String = "turn") -> float:
	## shape 하나의 1x 전체 수명(레이어 종료 시각의 최댓값) — 순수 함수.
	var shape := resolve_shape(shape_raw)
	var presets := _static_presets()
	var sp: Dictionary = presets.get("shapes", {}).get(shape, {})
	var base := float(sp.get("life", 0.2))
	if p_mode == "defense":
		base = float(sp.get("defense_life", base))
	var k := base / maxf(0.05, float(sp.get("life", base)))
	var hit := base * 0.70 if shape == "bolt" else clampf(base * 0.35, 0.04, 0.06)
	var total := base
	for raw in sp.get("layers", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var layer: Dictionary = raw
		var lt := str(layer.get("type", ""))
		var ll := float(layer.get("life", base)) * k
		var start := 0.0
		if lt == "projectile":
			ll = hit
		elif lt == "impact_spark" or lt == "impact_ring" or lt == "impact_star":
			start = hit
		total = maxf(total, start + ll)
	# 대상별 피격 스파크(0.12~0.14초) 여유
	if shape == "burst":
		total = maxf(total, hit + 0.12)
	elif shape == "wave" or shape == "field":
		total = maxf(total, hit + 0.14)
	return total


static func _static_presets() -> Dictionary:
	var gd: Node = null
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		gd = (loop as SceneTree).root.get_node_or_null("GameData")
	if gd != null:
		var v: Variant = gd.get("vfx_presets")
		if typeof(v) == TYPE_DICTIONARY and not (v as Dictionary).is_empty():
			return v
	var path := "res://data/vfx_presets.json"
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) == TYPE_DICTIONARY:
			return parsed
	return {}


static func play_skill(fx_parent: Node, skill: Dictionary, from_pos: Vector2, targets: Array, mode: String = "turn", speed: float = 1.0) -> Node2D:
	## 스킬 1회의 2층 VFX를 fx_parent 아래에 만든다. 실패(부모 없음)해도 null만 돌려주고 크래시하지 않는다.
	if fx_parent == null or not is_instance_valid(fx_parent):
		return null
	var script: GDScript = load("res://scripts/battle/vfx_player.gd")
	var node: Node2D = script.new()
	node.name = "VfxPlayer"
	node.element_id = str(skill.get("el", "neutral"))
	node.shape_id = resolve_shape(str(skill.get("shape", "")))
	node.mode = "defense" if mode == "defense" else "turn"
	node.speed = maxf(0.25, speed)
	node.from_pos = from_pos
	node.target_positions.clear()
	for t in targets:
		if typeof(t) == TYPE_VECTOR2:
			node.target_positions.append(t)
	fx_parent.add_child(node)
	node._setup_from_data()
	return node


# ---- 초기화 ----

func _setup_from_data() -> void:
	var presets := _static_presets()
	var shape_raw := shape_id
	if not SHAPES.has(shape_raw):
		shape_raw = resolve_shape(shape_raw)
	shape_id = shape_raw
	var shapes: Dictionary = presets.get("shapes", {})
	var sp: Dictionary = shapes.get(shape_id, {})
	if sp.is_empty():
		shape_id = resolve_shape("")
		sp = shapes.get(shape_id, {})
	_shape_life = float(sp.get("life", 0.2))
	if mode == "defense":
		_shape_life = float(sp.get("defense_life", _shape_life))
	_time_scale = _shape_life / maxf(0.05, float(sp.get("life", _shape_life)))
	_layers = []
	for raw in sp.get("layers", []):
		if typeof(raw) == TYPE_DICTIONARY:
			_layers.append(raw)
	hit_time = _shape_life * 0.70 if shape_id == "bolt" else clampf(_shape_life * 0.35, 0.04, 0.06)
	palette = _palette_from_data(presets, element_id)
	life = total_life_for(shape_id, mode)
	elapsed = 0.0
	finished_flag = false
	set_process(true)
	queue_redraw()


func _palette_from_data(presets: Dictionary, el_id: String) -> Dictionary:
	var table: Dictionary = presets.get("elements", {})
	if table.has(el_id):
		return table[el_id]
	var gd: Node = get_node_or_null("/root/GameData")
	var main: Color = Color(FALLBACK_COLOR)
	if gd != null and gd.has_method("get_element"):
		var info: Dictionary = gd.get_element(el_id)
		if not info.is_empty():
			main = Color.from_string(str(info.get("color", FALLBACK_COLOR)), main)
	return {
		"main": main.to_html(false),
		"light": main.lerp(Color.WHITE, 0.55).to_html(false),
		"dark": main.lerp(Color.BLACK, 0.35).to_html(false),
		"particle": "dot",
	}


func _find_layer(kind: String) -> Dictionary:
	for raw in _layers:
		if typeof(raw) == TYPE_DICTIONARY and str((raw as Dictionary).get("type", "")) == kind:
			return raw
	return {}


func _layer_life(layer: Dictionary) -> float:
	return float(layer.get("life", _shape_life)) * _time_scale


func duration_for_speed() -> float:
	## 실제 노드 수명(초) = 1x 수명 / speed (최소 0.05).
	return maxf(0.05, life / maxf(0.25, speed))


func is_playing() -> bool:
	return not finished_flag and elapsed < life


# ---- 수명 관리 (헤드리스 안전: 트윈·타이머 없이 _process 누적) ----

func _process(delta: float) -> void:
	advance(delta * speed)


func advance(dt_1x: float) -> void:
	## speed가 곱해진 시간을 누적한다. 테스트에서 직접 진행시켜 정리까지 검증할 수 있다.
	if finished_flag:
		return
	elapsed += dt_1x
	if elapsed >= life:
		_finish()
		return
	queue_redraw()


func _finish() -> void:
	if finished_flag:
		return
	finished_flag = true
	elapsed = life
	set_process(false)
	queue_free()


# ---- 색·좌표 헬퍼 ----

func _a(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(alpha, 0.0, 1.0))


func _ease_out(t: float) -> float:
	var u := clampf(t, 0.0, 1.0)
	return 1.0 - (1.0 - u) * (1.0 - u)


func _hash01(seed_i: int) -> float:
	## 결정적 0..1 난수(난수 생성기 미사용) — 파티클 방향·위치를 매번 같게.
	var v := sin(float(seed_i) * 12.9898 + 4.1414) * 43758.5453
	return v - floor(v)


func _body_center(p: Vector2) -> Vector2:
	return p + BODY_OFFSET


func _muzzle(p: Vector2) -> Vector2:
	return p + MUZZLE_OFFSET


func _effective_targets() -> Array[Vector2]:
	if target_positions.is_empty():
		return [from_pos + Vector2(60.0, 0.0)]
	return target_positions


func _centroid(targets: Array[Vector2]) -> Vector2:
	if targets.is_empty():
		return from_pos + Vector2(40.0, -6.0)
	var sum := Vector2.ZERO
	for t in targets:
		sum += _body_center(t)
	return sum / float(targets.size())


func _ring(center: Vector2, radius: float, col: Color, width: float) -> void:
	if radius <= 0.5 or col.a <= 0.0:
		return
	draw_arc(center, radius, 0.0, TAU, 26, col, maxf(0.6, width), false)


func _draw_diamond(center: Vector2, r: float, col: Color) -> void:
	if r <= 0.4 or col.a <= 0.0:
		return
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(0.0, -r), center + Vector2(r, 0.0),
		center + Vector2(0.0, r), center + Vector2(-r, 0.0),
	]), col)


func _draw_spokes(center: Vector2, count: int, r0: float, r1: float, col: Color, width: float, rot: float) -> void:
	if col.a <= 0.0 or r1 <= r0:
		return
	var n := maxi(2, count)
	for i in range(n):
		var ang := rot + TAU * float(i) / float(n)
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(center + dir * r0, center + dir * r1, col, maxf(0.8, width), false)


# ---- 그리기 진입 ----

func _draw() -> void:
	if finished_flag:
		return
	var main: Color = Color.from_string(str(palette.get("main", FALLBACK_COLOR)), Color(FALLBACK_COLOR))
	var light: Color = Color.from_string(str(palette.get("light", "#ffffff")), Color.WHITE)
	var dark: Color = Color.from_string(str(palette.get("dark", "#000000")), Color.BLACK)
	match shape_id:
		"strike":
			_draw_strike(main, light, dark)
		"burst":
			_draw_burst(main, light, dark)
		"wave":
			_draw_wave(main, light, dark)
		"field":
			_draw_field(main, light, dark)
		_:
			_draw_bolt(main, light, dark)


# ---- bolt: 실제 날아가는 투사체 + 명중 스파크·링 ----

func _draw_bolt(main: Color, light: Color, dark: Color) -> void:
	var targets := _effective_targets()
	var target_p := _body_center(targets[0])
	var start_p := _muzzle(from_pos)
	var proj := _find_layer("projectile")
	var width := float(proj.get("width", 2.6))
	var tail := float(proj.get("tail", 16.0))
	if elapsed < hit_time and hit_time > 0.001:
		var q := clampf(elapsed / hit_time, 0.0, 1.0)
		var arc := 10.0 * sin(PI * q)
		var pos := start_p.lerp(target_p, q) + Vector2(0.0, -arc)
		var dir := target_p - start_p
		if dir.length() > 0.001:
			dir = dir.normalized()
		else:
			dir = Vector2.RIGHT
		# 꼬리·잔상(dark alpha 0.6) → main 코어 → light 발광
		draw_circle(pos, 7.0, _a(main, 0.20))
		draw_line(pos - dir * tail, pos, _a(dark, 0.6), width * 2.2, false)
		draw_line(pos - dir * tail * 0.86, pos, _a(main, 0.92), width, false)
		draw_line(pos - dir * tail * 0.52, pos, _a(light, 0.95), width * 0.62, false)
		for k in [1, 2]:
			var qq := q - 0.11 * float(k)
			if qq > 0.0:
				var ap := start_p.lerp(target_p, qq) + Vector2(0.0, -10.0 * sin(PI * qq))
				draw_line(ap - dir * 5.0, ap, _a(main, 0.38 / float(k)), width * 0.8, false)
				draw_rect(Rect2(ap - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), _a(light, 0.5 / float(k)))
		# 발사체 머리(발광 코어)
		_draw_diamond(pos, 4.8, _a(main, 1.0))
		_draw_diamond(pos, 2.6, _a(light, 1.0))
		draw_rect(Rect2(pos - Vector2(1.2, 1.2), Vector2(2.4, 2.4)), Color(1.0, 1.0, 1.0, 0.95))
		# 발사 순간 총구 섬광
		if elapsed < 0.04:
			var f := 1.0 - elapsed / 0.04
			draw_circle(start_p, 5.0 * f + 1.0, _a(light, 0.7 * f))
	if elapsed >= hit_time:
		_draw_bolt_impact(target_p, main, light, dark)


func _draw_bolt_impact(center: Vector2, main: Color, light: Color, dark: Color) -> void:
	var t_hit := elapsed - hit_time
	var spark := _find_layer("impact_spark")
	if not spark.is_empty() and t_hit < _layer_life(spark):
		var p := clampf(t_hit / maxf(0.01, _layer_life(spark)), 0.0, 1.0)
		var r := lerpf(2.0, float(spark.get("radius", 12.0)), _ease_out(p))
		var fade := 1.0 - p
		var count := int(spark.get("spokes", 4))
		_draw_spokes(center, count, r * 0.22, r, _a(main, 0.95 * fade), 2.4 * (0.6 + 0.4 * fade), PI * 0.25)
		_draw_spokes(center, count, r * 0.12, r * 0.68, _a(light, 0.95 * fade), 1.2, PI * 0.25)
		if p < 0.45:
			var cp := 1.0 - p / 0.45
			_draw_diamond(center, 5.0 + 5.0 * cp, _a(light, 0.85 * cp))
			draw_circle(center, 3.0 * cp + 1.0, Color(1.0, 1.0, 1.0, 0.9 * cp))
	var ring := _find_layer("impact_ring")
	if not ring.is_empty() and t_hit < _layer_life(ring):
		var p2 := clampf(t_hit / maxf(0.01, _layer_life(ring)), 0.0, 1.0)
		var rad := lerpf(float(ring.get("from", 10.0)), float(ring.get("to", 22.0)), _ease_out(p2))
		_ring(center, rad, _a(dark, 0.5 * (1.0 - p2)), 4.0)
		_ring(center, rad, _a(main, 0.95 * (1.0 - p2)), 2.4)


# ---- strike: 45° 베기 호 + 세로 강타 섬광 + 십자 히트 스파크 ----

func _draw_strike(main: Color, light: Color, dark: Color) -> void:
	var targets := _effective_targets()
	var target_p := _body_center(targets[0])
	var slash := _find_layer("arc_slash")
	if not slash.is_empty() and elapsed < _layer_life(slash):
		var p := clampf(elapsed / maxf(0.01, _layer_life(slash)), 0.0, 1.0)
		var length := float(slash.get("length", 22.0))
		var ang := deg_to_rad(float(slash.get("angle", 45.0)))
		var reveal := clampf(p / 0.30, 0.0, 1.0)
		var fade := 1.0 - clampf((p - 0.30) / 0.70, 0.0, 1.0)
		var dir := Vector2(cos(ang), -sin(ang))
		var nrm := Vector2(-dir.y, dir.x)
		var n := 10
		var pts := PackedVector2Array()
		for i in range(n + 1):
			var t := lerpf(-1.0, 1.0, float(i) / float(n) * reveal)
			var pt := target_p + dir * (t * length * 0.5) + nrm * (cos(t * PI * 0.5) * 6.0 - 1.5)
			pts.append(pt)
		if pts.size() >= 2:
			var w := float(slash.get("width", 3.0))
			draw_polyline(pts, _a(dark, 0.6 * fade), w + 2.6, false)
			draw_polyline(pts, _a(main, 0.95 * fade), w, false)
			draw_polyline(pts, _a(light, 0.95 * fade), 1.1, false)
		# 세로 강타 섬광(피크 0.04~0.06 부근)
		if elapsed < 0.08:
			var vf := 1.0 - elapsed / 0.08
			draw_line(target_p + Vector2(0.0, -30.0), target_p + Vector2(0.0, 26.0), _a(light, 0.7 * vf), 2.4, false)
			draw_line(target_p + Vector2(-2.0, -18.0), target_p + Vector2(2.0, 16.0), _a(main, 0.8 * vf), 3.4, false)
	var star := _find_layer("impact_star")
	var start_s := maxf(0.0, hit_time - 0.01)
	if not star.is_empty() and elapsed >= start_s and elapsed < start_s + _layer_life(star):
		var p2 := clampf((elapsed - start_s) / maxf(0.01, _layer_life(star)), 0.0, 1.0)
		var r := lerpf(3.0, float(star.get("radius", 14.0)), _ease_out(p2))
		var fade2 := 1.0 - p2
		var spokes := int(star.get("spokes", 6))
		_draw_spokes(target_p, spokes, r * 0.15, r, _a(main, 0.95 * fade2), 2.6 * (0.5 + 0.5 * fade2), 0.0)
		_draw_spokes(target_p, spokes, r * 0.10, r * 0.72, _a(light, 0.95 * fade2), 1.3, 0.0)
		# 십자 히트 스파크 강조
		draw_line(target_p + Vector2(-r * 1.18, 0.0), target_p + Vector2(r * 1.18, 0.0), _a(light, fade2), 1.8, false)
		draw_line(target_p + Vector2(0.0, -r * 1.18), target_p + Vector2(0.0, r * 1.18), _a(light, fade2), 1.8, false)
		if p2 < 0.5:
			var cp := 1.0 - p2 / 0.5
			draw_circle(target_p, 4.0 * cp + 1.0, Color(1.0, 1.0, 1.0, 0.85 * cp))
	_draw_hit_spark(target_p, 0, main, light, hit_time, 0.12, 10.0)


# ---- burst: 대상마다 방사형 스파이크 + 코어 + 확산 링 + 파편 ----

func _draw_burst(main: Color, light: Color, dark: Color) -> void:
	var targets := _effective_targets()
	var spikes := _find_layer("burst_spikes")
	var core := _find_layer("burst_core")
	var ring := _find_layer("spread_ring")
	for ti in range(targets.size()):
		var c := _body_center(targets[ti])
		if not spikes.is_empty() and elapsed < _layer_life(spikes):
			var p := clampf(elapsed / maxf(0.01, _layer_life(spikes)), 0.0, 1.0)
			var r_out := lerpf(3.0, float(spikes.get("length", 16.0)), _ease_out(p))
			var fade := 1.0 - p
			var spokes := int(spikes.get("spokes", 8))
			var rot := PI / float(maxi(2, spokes)) + 0.13 * float(ti)
			for i in range(spokes):
				var ang := rot + TAU * float(i) / float(spokes)
				var dir := Vector2(cos(ang), sin(ang))
				var perp := Vector2(-dir.y, dir.x)
				var base_c := c + dir * 3.0
				var tip := c + dir * r_out
				var w := 4.6 * (0.45 + 0.55 * fade)
				draw_colored_polygon(PackedVector2Array([base_c + perp * (w + 1.6), tip, base_c - perp * (w + 1.6)]), _a(dark, 0.6 * fade))
				var tip2 := c + dir * (r_out * 0.88)
				draw_colored_polygon(PackedVector2Array([base_c + perp * w, tip2, base_c - perp * w]), _a(main, 0.6 + 0.35 * fade))
				draw_line(base_c, c + dir * (r_out * 0.6), _a(light, 0.95), 2.0, false)
		if not core.is_empty() and elapsed < _layer_life(core):
			var p2 := clampf(elapsed / maxf(0.01, _layer_life(core)), 0.0, 1.0)
			var rad := lerpf(float(core.get("from", 6.0)), float(core.get("to", 20.0)), _ease_out(p2))
			var fade2 := 1.0 - p2
			draw_circle(c, rad, _a(main, 0.30 * fade2))
			draw_circle(c, rad * 0.72, _a(light, 0.55 * fade2))
			draw_circle(c, rad * 0.34, Color(1.0, 1.0, 1.0, 0.75 * fade2))
		if not ring.is_empty() and elapsed < _layer_life(ring):
			var p3 := clampf(elapsed / maxf(0.01, _layer_life(ring)), 0.0, 1.0)
			var rad3 := lerpf(float(ring.get("from", 14.0)), float(ring.get("to", 34.0)), _ease_out(p3))
			var fade3 := 1.0 - p3
			_ring(c, rad3, _a(dark, 0.5 * fade3), 4.2)
			_ring(c, rad3, _a(main, 0.95 * fade3), 2.6)
			_ring(c, rad3 * 0.82, _a(light, 0.6 * fade3), 1.2)
		_draw_hit_spark(c, ti, main, light, hit_time, 0.12, 11.0)
		_draw_debris(c, ti, main, light, 0.26)


# ---- wave: 쓸고 지나가는 충격파 아크 + 이중 링 + 대상 잔상 링 + 다중 피격 스파크 ----

func _draw_wave(main: Color, light: Color, dark: Color) -> void:
	var targets := _effective_targets()
	var center := _centroid(targets)
	var outer := _find_layer("outer_ring")
	var inner := _find_layer("inner_ring")
	var tring := _find_layer("target_ring")
	# 1) 시전자 → 적군 중심으로 쓸고 지나가는 충격파 아크
	var sweep_dur := minf(0.18, maxf(0.08, hit_time + 0.10))
	if elapsed < sweep_dur:
		var q := clampf(elapsed / sweep_dur, 0.0, 1.0)
		var pos := _muzzle(from_pos).lerp(center, _ease_out(q))
		pos.y = center.y
		var fade := 1.0 - q * 0.7
		for k in range(3):
			var rad := 22.0 + float(k) * 7.0
			var back := pos - Vector2(float(k) * 11.0, 0.0)
			var col: Color = main if k == 0 else (light if k == 1 else dark)
			var aa := (0.95 if k == 0 else (0.65 if k == 1 else 0.42)) * fade
			draw_arc(back, rad, -PI * 0.42, PI * 0.42, 12, _a(col, aa), 3.0 - float(k) * 0.6, false)
	# 2) 무리 중심 이중 링 (바깥 main / 안쪽 light)
	if not outer.is_empty() and elapsed < _layer_life(outer):
		var p := clampf(elapsed / maxf(0.01, _layer_life(outer)), 0.0, 1.0)
		var max_r := float(outer.get("max_radius", 70.0))
		var rad := lerpf(float(outer.get("from", 0.5)) * max_r, float(outer.get("to", 1.0)) * max_r, _ease_out(p))
		var fade := 1.0 - p
		_ring(center, rad, _a(dark, 0.5 * fade), float(outer.get("width", 3.0)) + 2.0)
		_ring(center, rad, _a(main, 0.95 * fade), float(outer.get("width", 3.0)))
		_ring(center, rad * 0.93, _a(light, 0.55 * fade), 1.1)
	if not inner.is_empty() and elapsed < _layer_life(inner):
		var p2 := clampf(elapsed / maxf(0.01, _layer_life(inner)), 0.0, 1.0)
		var max_r2 := float(inner.get("max_radius", 52.0))
		var rad2 := lerpf(float(inner.get("from", 0.4)) * max_r2, float(inner.get("to", 0.85)) * max_r2, _ease_out(p2))
		_ring(center, rad2, _a(light, 0.9 * (1.0 - p2)), float(inner.get("width", 1.6)))
	# 3) 대상 잔상 링(r 62 유지) + 다중 피격 스파크
	for ti in range(targets.size()):
		var tc := _body_center(targets[ti])
		if not tring.is_empty() and elapsed < _layer_life(tring):
			var p3 := clampf(elapsed / maxf(0.01, _layer_life(tring)), 0.0, 1.0)
			var r3 := float(tring.get("radius", 62.0)) * lerpf(0.72, 1.04, _ease_out(p3))
			_ring(tc, r3, _a(dark, 0.5 * (1.0 - p3)), 4.6)
			_ring(tc, r3, _a(main, 0.9 * (1.0 - p3)), 3.0)
			_ring(tc, r3 * 0.9, _a(light, 0.55 * (1.0 - p3)), 1.3)
		_draw_hit_spark(tc, ti, main, light, maxf(0.04, hit_time), 0.14, 12.0)


# ---- field: 속성 장판(오라·번개·눈보라·화염) + 입자 + 펄스 링 + 피격 스파크 ----

func _draw_field(main: Color, light: Color, dark: Color) -> void:
	var targets := _effective_targets()
	var center := _centroid(targets)
	var zone := _find_layer("zone")
	var particles := _find_layer("particles")
	var pulse := _find_layer("pulse_ring")
	var base_w := float(zone.get("width", 96.0))
	var base_h := float(zone.get("height", 46.0))
	var min_x := center.x
	var max_x := center.x
	var min_y := center.y
	var max_y := center.y
	for t in targets:
		var bc := _body_center(t)
		min_x = minf(min_x, bc.x)
		max_x = maxf(max_x, bc.x)
		min_y = minf(min_y, bc.y)
		max_y = maxf(max_y, bc.y)
	# 단일 대상이면 프리셋 그대로 96×46, 다수 적이면 전원을 덮도록 분포만큼 넓힌다.
	var zw := maxf(base_w, (max_x - min_x) + base_w)
	var zh := maxf(base_h, (max_y - min_y) + base_h * 0.75)
	if not zone.is_empty() and elapsed < _layer_life(zone):
		var p := clampf(elapsed / maxf(0.01, _layer_life(zone)), 0.0, 1.0)
		var appear := clampf(p / 0.12, 0.0, 1.0)
		var fade := 1.0 - clampf((p - 0.78) / 0.22, 0.0, 1.0)
		var a := float(zone.get("alpha", 0.16)) * appear * fade
		var rect := Rect2(center - Vector2(zw, zh) * 0.5, Vector2(zw, zh))
		draw_rect(rect, _a(main, a))
		draw_rect(rect.grow(-4.0), _a(light, a * 0.55))
		draw_rect(rect, _a(dark, 0.6 * appear * fade), false, 1.6)
		# 속성 오라 물결 라인
		for li in range(3):
			var yy := rect.position.y + rect.size.y * (float(li) + 1.0) / 4.0
			var seg := PackedVector2Array()
			var seg_n := 12
			for i in range(seg_n + 1):
				var u := float(i) / float(seg_n)
				var xx := rect.position.x + rect.size.x * u
				seg.append(Vector2(xx, yy + sin((u * 3.0 + float(li) * 0.7) * TAU + elapsed * 14.0) * 2.2))
			draw_polyline(seg, _a(light, 0.45 * appear * fade), 1.2, false)
	var kind := str(palette.get("particle", "dot"))
	if not particles.is_empty() and elapsed < _layer_life(particles):
		var p2 := clampf(elapsed / maxf(0.01, _layer_life(particles)), 0.0, 1.0)
		var fade2 := clampf(p2 / 0.12, 0.0, 1.0) * (1.0 - clampf((p2 - 0.72) / 0.28, 0.0, 1.0))
		var count := int(particles.get("count", 10))
		for i in range(count):
			var rx := _hash01(i * 17 + 1)
			var ry := _hash01(i * 29 + 5)
			var base := Vector2(center.x + (rx - 0.5) * zw * 0.86, center.y + (ry - 0.5) * zh * 0.8)
			var rise := 8.0 + _hash01(i + 9) * 12.0
			var drift := Vector2(sin(elapsed * 5.0 + float(i) * 1.7) * 3.0, -rise * p2)
			var col: Color = main if i % 2 == 0 else light
			_draw_particle(base + drift, kind, col, fade2 * (0.7 + 0.3 * _hash01(i * 5 + 2)), 1.0 + _hash01(i * 3 + 4) * 0.6)
	if not pulse.is_empty() and elapsed < _layer_life(pulse):
		var p3 := clampf(elapsed / maxf(0.01, _layer_life(pulse)), 0.0, 1.0)
		var rad := lerpf(float(pulse.get("from", 20.0)), float(pulse.get("to", 48.0)), _ease_out(p3))
		var fade3 := 1.0 - p3
		_ring(center, rad, _a(dark, 0.45 * fade3), 4.0)
		_ring(center, rad, _a(main, 0.9 * fade3), 2.4)
		_ring(center, rad * 0.8, _a(light, 0.5 * fade3), 1.2)
	for ti in range(targets.size()):
		var tc := _body_center(targets[ti])
		_draw_hit_spark(tc, ti, main, light, maxf(0.03, hit_time), 0.14, 10.0)
		if elapsed >= hit_time and elapsed < hit_time + 0.16:
			_draw_element_mark(tc, ti, main, light, kind, (elapsed - hit_time) / 0.16)


# ---- 공용 파티클·스파크 ----

func _draw_hit_spark(center: Vector2, seed_i: int, main: Color, light: Color, start: float, dur: float, radius: float) -> void:
	if elapsed < start or elapsed >= start + dur:
		return
	var p := clampf((elapsed - start) / maxf(0.01, dur), 0.0, 1.0)
	var r := lerpf(2.0, radius, _ease_out(p))
	var fade := 1.0 - p
	var rot := PI * 0.25 + 0.3 * float(seed_i)
	_draw_spokes(center, 4, r * 0.2, r, _a(main, 0.95 * fade), 2.2, rot)
	_draw_spokes(center, 4, r * 0.12, r * 0.62, _a(light, 0.95 * fade), 1.1, rot)
	if p < 0.5:
		var cp := 1.0 - p / 0.5
		draw_circle(center, 2.6 * cp + 0.8, Color(1.0, 1.0, 1.0, 0.85 * cp))


func _draw_debris(center: Vector2, seed_i: int, main: Color, light: Color, dur: float) -> void:
	if elapsed >= dur:
		return
	var p := clampf(elapsed / maxf(0.01, dur), 0.0, 1.0)
	var fade := 1.0 - p
	var count := 6
	for i in range(count):
		var ang := TAU * float(i) / float(count) + _hash01(seed_i * 13 + i) * 0.9
		var spd := 14.0 + _hash01(seed_i * 7 + i + 3) * 14.0
		var pos := center + Vector2(cos(ang), sin(ang) * 0.8) * (4.0 + spd * _ease_out(p)) + Vector2(0.0, 12.0 * p * p)
		var sz := 3.0 * (0.6 + 0.4 * fade)
		var col: Color = main if i % 2 == 0 else light
		draw_rect(Rect2(pos - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), _a(col, 0.95 * fade))


func _draw_particle(pos: Vector2, kind: String, col: Color, alpha: float, s: float) -> void:
	var c := _a(col, alpha)
	match kind:
		"leaf":
			draw_colored_polygon(PackedVector2Array([
				pos + Vector2(0.0, -3.5 * s), pos + Vector2(2.6 * s, 0.0),
				pos + Vector2(0.0, 3.5 * s), pos + Vector2(-2.6 * s, 0.0),
			]), c)
		"ember":
			draw_rect(Rect2(pos - Vector2(1.6, 2.2) * s, Vector2(3.2, 4.4) * s), c)
			draw_rect(Rect2(pos - Vector2(0.8, 0.8) * s, Vector2(1.6, 1.6) * s), _a(Color.WHITE, alpha * 0.8))
		"drop":
			draw_colored_polygon(PackedVector2Array([
				pos + Vector2(0.0, -3.6 * s), pos + Vector2(2.2 * s, 0.8 * s),
				pos + Vector2(0.0, 2.8 * s), pos + Vector2(-2.2 * s, 0.8 * s),
			]), c)
		"spark":
			draw_polyline(PackedVector2Array([
				pos + Vector2(-2.4, -2.4) * s, pos + Vector2(0.4, -0.4) * s,
				pos + Vector2(-0.6, 0.6) * s, pos + Vector2(2.4, 2.4) * s,
			]), c, 1.4, false)
		"shard":
			draw_colored_polygon(PackedVector2Array([
				pos + Vector2(-2.6, 2.6) * s, pos + Vector2(0.6, -3.0) * s, pos + Vector2(2.6, 2.2) * s,
			]), c)
		"crystal":
			draw_colored_polygon(PackedVector2Array([
				pos + Vector2(0.0, -4.0 * s), pos + Vector2(2.0 * s, 0.0),
				pos + Vector2(0.0, 4.0 * s), pos + Vector2(-2.0 * s, 0.0),
			]), c)
			draw_line(pos + Vector2(0.0, -2.6 * s), pos + Vector2(0.0, 2.6 * s), _a(Color.WHITE, alpha * 0.6), 1.0, false)
		"wisp":
			draw_arc(pos, 2.8 * s, -PI * 0.9, PI * 0.4, 8, c, 1.4, false)
		"star":
			draw_line(pos + Vector2(-3.0, 0.0) * s, pos + Vector2(3.0, 0.0) * s, c, 1.3, false)
			draw_line(pos + Vector2(0.0, -3.0) * s, pos + Vector2(0.0, 3.0) * s, c, 1.3, false)
		_:
			draw_rect(Rect2(pos - Vector2(1.4, 1.4) * s, Vector2(2.8, 2.8) * s), c)


func _draw_element_mark(center: Vector2, seed_i: int, main: Color, light: Color, kind: String, p: float) -> void:
	## field 피격 순간 대상 위에 속성별 강조 마크를 짧게 남긴다(번개 지그재그·얼음 결정 등).
	var fade := 1.0 - clampf(p, 0.0, 1.0)
	var grow := _ease_out(clampf(p / 0.35, 0.0, 1.0))
	match kind:
		"spark":
			var top := center + Vector2(0.0, -30.0 + 10.0 * grow)
			var pts := PackedVector2Array([
				top + Vector2(2.0, 0.0), top + Vector2(-3.0, 10.0),
				top + Vector2(2.0, 10.0), top + Vector2(-2.0, 22.0),
			])
			draw_polyline(pts, _a(light, fade), 2.2, false)
			draw_polyline(pts, _a(main, fade * 0.8), 1.0, false)
		"crystal":
			_draw_diamond(center + Vector2(-6.0 + 2.0 * float(seed_i % 3), -8.0), 5.0 * grow + 1.0, _a(light, 0.85 * fade))
			_draw_diamond(center + Vector2(5.0, -2.0), 4.0 * grow + 1.0, _a(main, 0.85 * fade))
		"ember":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(0.0, -16.0 - 6.0 * grow), center + Vector2(4.0, -4.0),
				center + Vector2(0.0, 1.0), center + Vector2(-4.0, -4.0),
			]), _a(main, 0.8 * fade))
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(0.0, -12.0 - 4.0 * grow), center + Vector2(2.0, -5.0),
				center + Vector2(0.0, -2.0), center + Vector2(-2.0, -5.0),
			]), _a(light, 0.85 * fade))
		"drop":
			_draw_diamond(center + Vector2(0.0, -8.0), 4.0 * grow + 1.0, _a(light, 0.8 * fade))
		"leaf":
			_draw_diamond(center + Vector2(-4.0, -10.0), 4.0 * grow + 1.0, _a(light, 0.8 * fade))
			_draw_diamond(center + Vector2(5.0, -4.0), 3.0 * grow + 1.0, _a(main, 0.8 * fade))
		"shard":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-5.0, 2.0), center + Vector2(0.0, -10.0 - 3.0 * grow), center + Vector2(5.0, 2.0),
			]), _a(main, 0.8 * fade))
		"wisp":
			draw_arc(center + Vector2(0.0, -6.0), 6.0 + 3.0 * grow, -PI, PI * 0.2, 12, _a(light, 0.8 * fade), 1.6, false)
		"star":
			_draw_diamond(center + Vector2(0.0, -8.0), 4.5 * grow + 1.0, _a(light, 0.85 * fade))
			draw_line(center + Vector2(-8.0, -8.0), center + Vector2(8.0, -8.0), _a(main, 0.8 * fade), 1.4, false)
		_:
			_ring(center + Vector2(0.0, -4.0), 5.0 + 4.0 * grow, _a(light, 0.8 * fade), 1.8)
