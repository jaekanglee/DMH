extends Node2D
## 전투·디펜스 공용 몬스터 표시 노드 — 종족 스프라이트 + HarnessRig + 그림자 + HP바 + 선택 링.
## HarnessRig 기본값(show_part_overlays = false)에서는 파츠 덧씌우기 없이 원본 스프라이트 +
## 착용 장비 최고 등급(B/A/S) 오라·반짝이만 그려진다. 이 노드는 파츠를 따로 그리지 않는다.
##
## 전투(battle.gd)에서는 set_turn_indicator("ally" | "enemy")로 현재 턴 유닛을 강조한다:
## 발밑 이중 발광 링(외곽 소프트 글로우 + 선명한 내측 링, 펄스) + 머리 위 황금 ▼ 화살표(바운스).
## set_dimmed(true)는 비활성 유닛을 차분한 톤으로 낮춰 현재 턴과 대비한다(flash 후에도 톤 복귀).
## set_targetable(true)는 별빛볼 대상 지정 모드에서 적 유닛 위에 시안·골드 점선 타깃 링 + 머리 위 화살표를 그린다.
## 디펜스(defense.gd)는 turn_indicator·targetable을 쓰지 않으므로("none"/false) 기존 모습 그대로다.
##
## 원점은 유닛의 발밑 중앙. 좌우 반전은 facing(-1)을 주면
## 내부 Visual 노드의 scale.x를 뒤집어 스프라이트·하네스 앵커가 함께 반전된다(HarnessRig 규약).
## 필드(디펜스)에서는 부모 Field의 스케일이 그대로 적용되므로 모델·수치는 논리 단위다.
##
## 3층 트윈 모션(SPECIES_COMBAT_DESIGN §4): Visual 아래 Motion(Node2D)에 4패턴
## play_motion("lunge" | "cast" | "jump" | "roar")과 피격 넉백(knockback)을 건다.
## Visual.scale(턴 강조 ×1.08 · 비활성 ×0.95 · facing 반전)과 Motion은 독립이라 서로 깨지지 않는다.
## 기존 flash / lunge / hop 시그니처는 호환용으로 유지한다.

const RIG_SCENE: PackedScene = preload("res://scenes/gear/HarnessRig.tscn")
const SPRITE_DIR := "res://assets/sprites/"

var mon: Dictionary = {}
var sprite_scale := 0.625
var facing := 1
var ally := true
var show_hp := true
var hp_width := 22.0
var hp_height := 3.5
var hp_offset_y := -40.0
var hp_fixed_color := Color(0.0, 0.0, 0.0, 0.0)  # alpha 0이면 자동(아군 비율/적 빨강)
var shadow_size := Vector2(16.0, 5.0)
var shadow_y := 24.0
var ring_size := Vector2(17.0, 6.0)
var selected := false
var turn_indicator: String = "none"  # "none" | "ally" | "enemy"
var targetable := false  # 별빛볼 대상 지정 모드 강조
var dimmed := false

var _visual: Node2D = null
var _motion: Node2D = null
var _sprite: Sprite2D = null
var _rig: Variant = null
var _hp_back: ColorRect = null
var _hp_fill: ColorRect = null
var _flash_tween: Tween = null
var _move_tween: Tween = null
var _tone: Color = Color.WHITE
var _pulse_t: float = 0.0
var _flashing: bool = false
## 3층 모션 상태 — play_motion으로 시작한 1개 트윈만 활성. 종료 시 Motion은 원위치·원배율 복귀.
var _motion_pattern: String = ""
var _motion_active: bool = false
var _last_motion_duration: float = 0.0
var _warned_motion_pattern: bool = false
const DIM_TONE := Color(0.72, 0.75, 0.83, 1.0)
const FLASH_TINT := Color(2.4, 2.4, 2.4, 1.0)


func setup(p_mon: Dictionary, p_scale: float, p_facing: int, p_show_hp: bool = true) -> void:
	mon = p_mon
	sprite_scale = p_scale
	facing = p_facing
	show_hp = p_show_hp
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_if_needed()
	refresh()


func _build_if_needed() -> void:
	if _visual != null:
		return
	_visual = Node2D.new()
	_visual.name = "Visual"
	_visual.scale = Vector2(float(facing) * sprite_scale, sprite_scale)
	_visual.modulate = _tone
	add_child(_visual)

	## 3층 모션용 노드 — Body·HarnessRig를 통째로 움직인다(Visual.scale은 턴 강조·facing 담당).
	_motion = Node2D.new()
	_motion.name = "Motion"
	_visual.add_child(_motion)

	_sprite = Sprite2D.new()
	_sprite.name = "Body"
	_sprite.centered = true
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_motion.add_child(_sprite)

	_rig = RIG_SCENE.instantiate()
	_rig.name = "HarnessRig"
	_rig.position = Vector2(-48.0, -48.0)  # 96×96 캔버스 좌상단을 스프라이트 중심에 맞춤
	# show_part_overlays는 기본 false(파츠 덧씌우기 OFF) — 머리 장비와 등급 오라/반짝이만 표시된다.
	_motion.add_child(_rig)

	_hp_back = ColorRect.new()
	_hp_back.name = "HpBack"
	_hp_back.color = Color(0.0, 0.0, 0.0, 0.6)
	_hp_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_back)
	_hp_fill = ColorRect.new()
	_hp_fill.name = "HpFill"
	_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_fill)


func refresh() -> void:
	if _visual == null:
		return
	_apply_visual_scale()
	var sid := int(mon.get("speciesId", 1))
	var path := SPRITE_DIR + ("rare/" if bool(mon.get("rare", false)) else "") + "m%d.png" % sid
	if ResourceLoader.exists(path) and _sprite != null:
		_sprite.texture = load(path)
	var harness: Variant = mon.get("harness")
	if _rig != null and _rig.has_method("set_harness"):
		_rig.set_harness(sid, harness if typeof(harness) == TYPE_DICTIONARY else {})
	refresh_hp()
	queue_redraw()


func refresh_hp() -> void:
	if _hp_back == null:
		return
	var hp := float(mon.get("hp", 0))
	var max_hp := maxf(1.0, float(mon.get("maxHp", 1)))
	var ratio := clampf(hp / max_hp, 0.0, 1.0)
	var visible_bar := show_hp and hp > 0.0
	_hp_back.visible = visible_bar
	_hp_fill.visible = visible_bar
	if not visible_bar:
		return
	_hp_back.position = Vector2(-hp_width * 0.5, hp_offset_y)
	_hp_back.size = Vector2(hp_width, hp_height)
	_hp_fill.position = _hp_back.position
	_hp_fill.size = Vector2(round(hp_width * ratio), hp_height)
	var col := hp_fixed_color
	if col.a <= 0.0:
		if ally:
			if ratio > 0.5:
				col = Color("#4ade80")
			elif ratio > 0.25:
				col = Color("#facc15")
			else:
				col = Color("#ef4444")
		else:
			col = Color("#f87171")
	_hp_fill.color = col


func set_selected(on: bool) -> void:
	if selected == on:
		return
	selected = on
	queue_redraw()


func set_turn_indicator(state: String) -> void:
	## "none" | "ally"(황금 링·화살표) | "enemy"(코랄/레드 링·화살표).
	if state != "ally" and state != "enemy":
		state = "none"
	if turn_indicator == state:
		return
	turn_indicator = state
	if state == "none":
		_pulse_t = 0.0
	_apply_visual_scale()
	queue_redraw()


static func arrow_top_for(p_hp_offset_y: float) -> float:
	## 머리 위 ▼ 화살표 윗끝(최대 바운스 4.5 + 외곽선 3 포함) — 발밑 원점 기준 음수.
	return p_hp_offset_y - 15.0 - 4.5 - 3.0


static func ring_bottom_for(p_shadow_y: float, p_ring_size: Vector2) -> float:
	## 발밑 이중 링 아랫끝(최대 펄스 1.1 + 선 굵기 절반 3.5 포함) — 발밑 원점 기준 양수.
	return p_shadow_y + p_ring_size.y * 1.5 * 1.1 + 3.5


func footprint_top() -> float:
	return arrow_top_for(hp_offset_y)


func footprint_bottom() -> float:
	return ring_bottom_for(shadow_y, ring_size)


func set_targetable(on: bool) -> void:
	## 별빛볼 대상 지정 모드: 생존 적 위에 탭 가능한 타깃 강조를 켠다.
	if targetable == on:
		return
	targetable = on
	if not on and turn_indicator == "none":
		_pulse_t = 0.0
	queue_redraw()


func set_dimmed(on: bool) -> void:
	## 비활성 유닛을 차분한 톤으로 낮춘다. 피격 flash 중이면 flash가 끝날 때 현재 톤으로 복귀한다.
	if dimmed == on:
		return
	dimmed = on
	_tone = DIM_TONE if on else Color.WHITE
	if _visual != null and not _flashing:
		_visual.modulate = _tone
	_apply_visual_scale()
	queue_redraw()


func _apply_visual_scale() -> void:
	if _visual == null:
		return
	var k := 1.0
	if turn_indicator != "none":
		k = 1.08  # 현재 턴 유닛은 살짝 크게
	elif dimmed:
		k = 0.95  # 비활성 유닛은 살짝 작게
	_visual.scale = Vector2(float(facing) * sprite_scale * k, sprite_scale * k)


func _process(delta: float) -> void:
	if turn_indicator == "none" and not targetable:
		return
	_pulse_t += delta
	queue_redraw()


func flash(duration: float = 0.2, tint: Color = FLASH_TINT) -> void:
	## 기존 시그니처 호환 — tint 기본값은 흰색 2.4배. 2층 VFX가 붙으면 속성 light×2 색을 넘긴다.
	if _visual == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flashing = true
	_visual.modulate = tint
	_flash_tween = create_tween()
	_flash_tween.tween_property(_visual, "modulate", _tone, maxf(0.05, duration))
	_flash_tween.tween_callback(func() -> void:
		_flashing = false
		if _visual != null:
			## flash 도중 톤이 바뀌었을 수 있으니 현재 강조 톤으로 복귀.
			_visual.modulate = _tone)


func lunge(offset: Vector2, duration: float = 0.12) -> void:
	## 기존 API 유지(왕복 2×duration, QUAD OUT) — 3층 play_motion("lunge")과 별개.
	if _motion == null:
		return
	_kill_move_tween()
	_motion.position = Vector2.ZERO
	_motion.scale = Vector2.ONE
	_motion_pattern = "legacy_lunge"
	_motion_active = true
	_last_motion_duration = maxf(0.03, duration) + maxf(0.04, duration)
	_move_tween = create_tween()
	_move_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_move_tween.tween_property(_motion, "position", offset, maxf(0.03, duration))
	_move_tween.tween_property(_motion, "position", Vector2.ZERO, maxf(0.04, duration))
	_move_tween.tween_callback(_on_motion_finished)


func hop(height: float = -4.0, duration: float = 0.1) -> void:
	## 기존 API 유지(제자리 도약 왕복) — 3층 play_motion("jump")과 별개.
	if _motion == null:
		return
	_kill_move_tween()
	_motion.position = Vector2.ZERO
	_motion.scale = Vector2.ONE
	_motion_pattern = "legacy_hop"
	_motion_active = true
	_last_motion_duration = maxf(0.03, duration) * 2.0
	_move_tween = create_tween()
	_move_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_move_tween.tween_property(_motion, "position", Vector2(0.0, height), duration)
	_move_tween.tween_property(_motion, "position", Vector2.ZERO, duration)
	_move_tween.tween_callback(_on_motion_finished)


# ---- 3층: 1장 도트 트윈 모션 4패턴 + 피격 넉백 ----

func _motion_presets() -> Dictionary:
	var gd: Node = get_node_or_null("/root/GameData")
	if gd != null:
		var v: Variant = gd.get("motion_presets")
		if typeof(v) == TYPE_DICTIONARY and not (v as Dictionary).is_empty():
			return v
	var path := "res://data/motion_presets.json"
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) == TYPE_DICTIONARY:
			return parsed
	return {}


func _step_time(t: float, speed_mult: float) -> float:
	## 배속(1x/2x)은 모든 단계 시간을 /speed — 2x에서 정확히 1/2가 되도록 하한만 0.01초로 둔다.
	return maxf(0.01, t / maxf(1.0, speed_mult))


func _kill_move_tween() -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	_move_tween = null


func _on_motion_finished() -> void:
	if _motion != null:
		_motion.position = Vector2.ZERO
		_motion.scale = Vector2.ONE
	_motion_pattern = ""
	_motion_active = false
	_move_tween = null


func is_motion_playing() -> bool:
	return _motion_active and _move_tween != null and _move_tween.is_valid() and _move_tween.is_running()


func play_motion(pattern: String, dir_x: float = 1.0, speed_mult: float = 1.0, distance: float = -1.0, total_time: float = -1.0) -> void:
	## 4패턴: lunge(웅크림→돌진→복귀) / cast(뒤·위→반동→복귀) / jump(도약→스쿼시) / roar(젖힘→전진+확대→진동).
	## 모르는 패턴은 경고 1회만 남기고 무동작. 중복 호출 시 진행 중 이동 트윈은 죽이고 새로 시작한다.
	## dir_x: 전진 방향(아군 +1, 적 -1). distance: lunge 돌진 거리 D / jump 도약 높이 H(기본값은 프리셋).
	## total_time(1x 초) > 0이면 그 총 시간에 맞춰 복귀/반동 단계를 조정한다.
	if _motion == null:
		return
	var presets := _motion_presets()
	var motions: Dictionary = presets.get("motions", {})
	if not motions.has(pattern):
		if not _warned_motion_pattern:
			_warned_motion_pattern = true
			push_warning("UnitView.play_motion: 알 수 없는 패턴 '%s' — 무동작" % pattern)
		return
	_kill_move_tween()
	_motion.position = Vector2.ZERO
	_motion.scale = Vector2.ONE
	var spd := maxf(1.0, speed_mult)
	var d := 1.0 if dir_x >= 0.0 else -1.0
	var cfg: Dictionary = motions[pattern]
	_motion_pattern = pattern
	_motion_active = true
	_move_tween = create_tween()
	var total := 0.0
	match pattern:
		"lunge":
			var antic := float(cfg.get("anticipation", 3.0))
			var t_a := _step_time(float(cfg.get("anticipation_time", 0.02)), spd)
			var t_f := _step_time(float(cfg.get("forward_time", 0.07)), spd)
			var t_r := _step_time(float(cfg.get("return_time", 0.05)), spd)
			if total_time > 0.0:
				t_r = maxf(0.01, total_time / spd - t_a - t_f)
			var dist := distance if distance > 0.0 else 22.0
			_move_tween.tween_property(_motion, "position", Vector2(-d * antic, 0.0), t_a).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_move_tween.tween_property(_motion, "position", Vector2(d * dist, 0.0), t_f).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_move_tween.tween_property(_motion, "position", Vector2.ZERO, t_r).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			total = t_a + t_f + t_r
		"cast":
			var back := float(cfg.get("back", 2.0))
			var lift := float(cfg.get("lift", 2.0))
			var recoil := float(cfg.get("recoil", 4.0))
			var t_b := _step_time(float(cfg.get("back_time", 0.05)), spd)
			var t_rc := _step_time(float(cfg.get("recoil_time", 0.06)), spd)
			var t_ret := _step_time(float(cfg.get("return_time", 0.05)), spd)
			_move_tween.tween_property(_motion, "position", Vector2(-d * back, -lift), t_b).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_move_tween.tween_property(_motion, "position", Vector2(d * recoil, 0.0), t_rc).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_move_tween.tween_property(_motion, "position", Vector2.ZERO, t_ret).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			total = t_b + t_rc + t_ret
		"jump":
			var h := distance if distance > 0.0 else float(cfg.get("height", 8.0))
			var t_rise := _step_time(float(cfg.get("rise_time", 0.07)), spd)
			var t_fall := _step_time(float(cfg.get("fall_time", 0.07)), spd)
			var sq_t := maxf(0.01, float(cfg.get("squash_time", 0.04)) / spd)
			var half := sq_t * 0.5
			_move_tween.tween_property(_motion, "position", Vector2(0.0, -h), t_rise).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_move_tween.tween_property(_motion, "position", Vector2.ZERO, t_fall).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			_move_tween.tween_property(_motion, "scale", Vector2(float(cfg.get("squash_x", 1.06)), float(cfg.get("squash_y", 0.92))), half).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_move_tween.tween_property(_motion, "scale", Vector2.ONE, sq_t - half).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			total = t_rise + t_fall + sq_t
		"roar":
			var back2 := float(cfg.get("back", 3.0))
			var fwd := float(cfg.get("forward", 5.0))
			var sc := float(cfg.get("scale", 1.08))
			var vib := float(cfg.get("vibrate", 1.5))
			var vib_n := maxi(1, int(cfg.get("vibrate_count", 2)))
			var t_b2 := _step_time(float(cfg.get("back_time", 0.06)), spd)
			var t_f2 := _step_time(float(cfg.get("forward_time", 0.08)), spd)
			var t_v := maxf(0.02, float(cfg.get("vibrate_time", 0.08)) / spd)
			var half_v := t_v * 0.5
			_move_tween.tween_property(_motion, "position", Vector2(-d * back2, 0.0), t_b2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_move_tween.tween_property(_motion, "position", Vector2(d * fwd, 0.0), t_f2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_move_tween.parallel().tween_property(_motion, "scale", Vector2(sc, sc), t_f2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			for k in range(vib_n):
				_move_tween.tween_property(_motion, "position", Vector2(d * (fwd + vib), 0.0), half_v)
				_move_tween.tween_property(_motion, "position", Vector2(d * (fwd - vib), 0.0), half_v)
			total = t_b2 + t_f2 + t_v * float(vib_n)
	_last_motion_duration = total
	_move_tween.tween_callback(_on_motion_finished)


func knockback(dir_x: float = 1.0, dist: float = 3.0, speed_mult: float = 1.0) -> void:
	## 피격 넉백(시각 전용) — 공격자 반대 방향으로 dist px 밀렸다가 0.10초에 복귀.
	## 적이 맞으면 +x, 아군이 맞으면 -x. 진행 중 모션 트윈은 대체한다.
	if _motion == null:
		return
	_kill_move_tween()
	_motion.position = Vector2.ZERO
	_motion.scale = Vector2.ONE
	var d := 1.0 if dir_x >= 0.0 else -1.0
	var spd := maxf(1.0, speed_mult)
	var out_t := maxf(0.01, 0.06 / spd)
	var back_t := maxf(0.01, 0.10 / spd)
	_motion_pattern = "knockback"
	_motion_active = true
	_last_motion_duration = out_t + back_t
	_move_tween = create_tween()
	_move_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_move_tween.tween_property(_motion, "position", Vector2(d * dist, 0.0), out_t)
	_move_tween.tween_property(_motion, "position", Vector2.ZERO, back_t)
	_move_tween.tween_callback(_on_motion_finished)
	queue_redraw()


func _draw_dashed_ellipse(radii: Vector2, dashes: int, col: Color, width: float) -> void:
	## 타원을 dashes 조각의 점선으로 그린다(각 조각은 0.6 점유 + 0.4 간격).
	var count := maxi(3, dashes)
	for i in range(count):
		var a0 := TAU * float(i) / float(count)
		var a1 := TAU * (float(i) + 0.6) / float(count)
		var steps := 3
		for k in range(steps):
			var s0 := lerpf(a0, a1, float(k) / float(steps))
			var s1 := lerpf(a0, a1, float(k + 1) / float(steps))
			draw_line(Vector2(cos(s0) * radii.x, sin(s0) * radii.y), Vector2(cos(s1) * radii.x, sin(s1) * radii.y), col, width, true)


func _ellipse_points(radii: Vector2, segments: int = 28, closed: bool = false) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var count := segments + 1 if closed else segments
	for i in range(count):
		var a := TAU * float(i % segments) / float(segments)
		pts.append(Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return pts


func _draw() -> void:
	# 그림자 (원점 아래 shadow_y)
	draw_set_transform(Vector2(0.0, shadow_y), 0.0, Vector2.ONE)
	draw_colored_polygon(_ellipse_points(shadow_size, 24), Color(0.0, 0.0, 0.0, 0.28))
	if turn_indicator != "none":
		# 현재 턴 강조: 바닥 발광 + 이중 발광 링(외곽 소프트 글로우 + 굵고 선명한 내측 링, 부드러운 펄스)
		var pulse := 0.5 + 0.5 * sin(_pulse_t * 5.0)
		var ring_col: Color = Color("#ffd84a") if turn_indicator == "ally" else Color("#ff8a66")
		var glow_col: Color = Color("#facc15") if turn_indicator == "ally" else Color("#ff5a4a")
		var grow := 1.0 + 0.1 * pulse
		draw_colored_polygon(_ellipse_points(ring_size * 1.5 * grow, 28), Color(glow_col.r, glow_col.g, glow_col.b, 0.16 + 0.08 * pulse))
		draw_polyline(_ellipse_points(ring_size * 1.44 * grow, 32, true), Color(glow_col.r, glow_col.g, glow_col.b, 0.2 + 0.14 * pulse), 7.0, true)
		draw_polyline(_ellipse_points(ring_size * 1.3 * grow, 32, true), Color(glow_col.r, glow_col.g, glow_col.b, 0.32 + 0.16 * pulse), 4.5, true)
		draw_polyline(_ellipse_points(ring_size * 1.16 * grow, 36, true), Color(ring_col.r, ring_col.g, ring_col.b, 0.9 + 0.1 * pulse), 2.6, true)
	elif selected:
		draw_polyline(_ellipse_points(ring_size, 32, true), Color(0.98, 0.8, 0.08, 1.0), 2.0, true)
	if targetable:
		# 별빛볼 타깃 강조: 시안·골드 점선 이중 링(현재 턴 발광 링과 구분되는 모양)
		var tp := 0.5 + 0.5 * sin(_pulse_t * 5.0)
		var tgrow := 1.0 + 0.08 * tp
		var cyan := Color("#38bdf8")
		var gold := Color("#facc15")
		draw_colored_polygon(_ellipse_points(ring_size * 1.5 * tgrow, 28), Color(cyan.r, cyan.g, cyan.b, 0.12 + 0.06 * tp))
		_draw_dashed_ellipse(ring_size * 1.5 * tgrow, 14, cyan, 2.4)
		_draw_dashed_ellipse(ring_size * 1.15 * tgrow, 10, gold, 1.8)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if targetable and turn_indicator == "none":
		# 머리 위 시안 ▼ 화살표 — 탭 대상임을 알리는 도형 마커(폰트 글리프 미사용)
		var tbounce := -absf(sin(_pulse_t * 4.6)) * 4.5
		var tay := hp_offset_y - 14.0 + tbounce
		var ttri := PackedVector2Array([Vector2(-7.5, tay), Vector2(7.5, tay), Vector2(0.0, tay + 9.5)])
		var tout := PackedVector2Array([Vector2(-10.5, tay - 3.0), Vector2(10.5, tay - 3.0), Vector2(0.0, tay + 13.5)])
		draw_colored_polygon(tout, Color(0.03, 0.06, 0.09, 0.9))
		draw_colored_polygon(ttri, Color("#7dd3fc"))
		draw_polyline(PackedVector2Array([ttri[0], ttri[1], ttri[2], ttri[0]]), Color(1.0, 1.0, 1.0, 0.9), 1.4, true)
	if turn_indicator != "none":
		# 머리 위(HP바 바로 위) 도형 화살표 ▼ — 통통 튀는 바운스, 폰트 글리프 미사용
		var arrow_col: Color = Color("#ffe066") if turn_indicator == "ally" else Color("#ff9a7a")
		var bounce := -absf(sin(_pulse_t * 4.6)) * 4.5
		var ay := hp_offset_y - 15.0 + bounce
		var tri := PackedVector2Array([Vector2(-8.5, ay), Vector2(8.5, ay), Vector2(0.0, ay + 11.0)])
		var outline := PackedVector2Array([Vector2(-11.5, ay - 3.0), Vector2(11.5, ay - 3.0), Vector2(0.0, ay + 15.0)])
		draw_colored_polygon(outline, Color(0.05, 0.04, 0.02, 0.9))
		draw_colored_polygon(tri, arrow_col)
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(1.0, 1.0, 1.0, 0.9), 1.4, true)
