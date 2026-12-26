extends Node
## AV(행동치) 개별 턴제·턴 순서 미리보기·현재 턴 강조 단위/통합 테스트.
## 실행: godot --headless --path godot -s res://tests/test_battle_av.gd
##
## 검증 항목:
##   1) 초기 AV = 10000 / spd (속도 0 이하 보호)
##   2) 속도 2배 유닛의 연속 턴(A, A, B, A, A, B...)
##   3) 공정 동점 처리(av 오차 1e-6 → spd 내림차순 → tie_roll → 입력 순서, 진영 편향 없음)
##   4) 사망 유닛 즉시 제외(큐·미리보기)
##   5) 미리보기 6턴(=N턴) 실제 시뮬레이션 정확도, 실제 av 불변
##   6) helper: reset_unit_av(속도 배율 훅)·shift_unit_av(턴 밀기/당기기)
##   7) 스킬 쿨다운 1씩 감소(자기 턴 시작) 및 0 클램프
##   8) Battle 통합: 전투 시작 초기화, 상단 턴 순서 바 6칸, 턴 건너뛰기 금지,
##      아군/적군 표시등, 속도 2배 연속 턴, 쿨다운 턴 감소, 궁극기(ult_select), 포획, 승리/패배/도망
##   9) UnitView: set_turn_indicator/set_dimmed, flash 종료 후 현재 톤 복귀
##  10) 무대 배치: 5v5 전원(HP바·▼ 화살표·발밑 링 포함)이 상단 6턴 바 아래 ~ 하단 도크 위 안전 영역 안
##  11) 별빛볼 대상 지정 모드(ball_select): 진입/취소 무소모, 특정 적 탭 지정, 성공·실패 시 턴·볼 소모 및 AV 진행
##  12) 스킬 버튼 부제에 실제 skill.power 값(위력 N) 표시
##  13) 월드 자동 습격 OFF: 타이머가 지나도 defense_requested 미발동, 거점 첫 활성화 안내만, 패널 직접 진입 시 발동

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const BattleScene := preload("res://scenes/battle/Battle.tscn")
const BattleScript := preload("res://scripts/battle/battle.gd")
const UnitViewScript := preload("res://scripts/battle/unit_view.gd")
const VfxPlayerScript := preload("res://scripts/battle/vfx_player.gd")
const WorldScript := preload("res://scripts/world/world.gd")
const WorldPacked: PackedScene = preload("res://scenes/world/World.tscn")
const SAVE_PATH := "user://save.json"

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


func _main() -> void:
	## 전투 난수(피해 변동·포획 확률·적 표적)를 고정 시드로 재현 가능하게 한다.
	## (포획 성공/실패 확률에 따라 일부 흐름 테스트의 반복 횟수가 달라지므로 고정한다)
	seed(20261224)
	await get_tree().process_frame
	print("=== BattleRules AV unit tests ===")
	_test_initial_av()
	_test_double_speed_consecutive()
	_test_tie_fairness()
	_test_dead_excluded()
	_test_preview_accuracy()
	_test_helpers_and_shift()
	_test_cooldowns()
	print("  rules assertions so far: PASS=%d FAIL=%d" % [passed, failed])

	print("=== UnitView indicator tests ===")
	await _test_unit_view_indicator()
	print("=== Battle integration tests ===")
	await _test_battle_start_and_timeline()
	await _test_battle_double_speed_turns()
	_test_battle_pace()
	await _test_battle_no_turn_skip_and_enemy_indicator()
	await _test_battle_cooldown_ticks_on_own_turn()
	await _test_battle_ult_flow()
	await _test_battle_catch_flow()
	await _test_ball_select_mode()
	await _test_ball_target_turn_consumption()
	await _test_ball_last_enemy_victory()
	await _test_skill_button_power()
	await _test_battle_layout_bounds()
	await _test_battle_victory()
	await _test_battle_defeat()
	await _test_battle_flee()
	print("=== Roles / formation / single-target tests ===")
	_test_roles_data()
	_test_formation_slot_geometry()
	_test_enemy_target_weights()
	await _test_deploy_formation()
	await _test_skill_target_mode()
	await _test_single_skill_last_enemy_immediate()
	await _test_aoe_skill_immediate()
	await _test_enemy_ai_targets_front_tank()
	_test_formation_layout_bounds(Vector2(640.0, 360.0))
	_test_formation_layout_bounds(Vector2(640.0, 300.0))
	print("=== HarnessRig overlay/aura tests ===")
	await _test_harness_rig_overlay_aura()
	print("=== VFX · Motion tests (PR #16) ===")
	_test_vfx_presets_data()
	_test_motion_presets_data()
	_test_skills_shape_mapping()
	await _test_vfx_player_shapes()
	await _test_unit_view_motion_patterns()
	await _test_battle_vfx_integration()
	print("=== World manual defense entry tests ===")
	await _test_world_manual_defense_entry()

	_restore_save()
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


# ---- HarnessRig: 파츠 오버레이 OFF + 등급 오라/반짝이 ----


func _harness_layer_visible_count(rig: Node) -> int:
	var count := 0
	for path in ["HeadAnchor/HeadLayer", "BodyAnchor/BodyLayer",
			"GlovesAnchor/GlovesLeft", "GlovesAnchor/GlovesRight",
			"LegsAnchor/LegsLeft", "LegsAnchor/LegsRight"]:
		var sprite := rig.get_node_or_null(path) as Sprite2D
		if sprite != null and sprite.visible:
			count += 1
	return count


func _harness_anchor_visible_count(rig: Node) -> int:
	var count := 0
	for path in ["HeadAnchor", "BodyAnchor", "GlovesAnchor", "LegsAnchor"]:
		var anchor := rig.get_node_or_null(path) as Node2D
		if anchor != null and anchor.visible:
			count += 1
	return count


func _grade_slot(slot: String, grade: String) -> Dictionary:
	return {"slot": slot, "grade": grade, "name": "테스트 %s" % grade, "hp": 1, "atk": 1, "def": 1}


func _grade_set(grade: String) -> Dictionary:
	var out := {}
	for slot in ["head", "body", "gloves", "legs"]:
		out[slot] = _grade_slot(slot, grade)
	return out


func _test_harness_rig_overlay_aura() -> void:
	var rig_scene: PackedScene = load("res://scenes/gear/HarnessRig.tscn")
	_check(rig_scene != null, "harness rig: scene loads")
	if rig_scene == null:
		return
	var rig = rig_scene.instantiate()
	_check(rig.show_part_overlays == false, "harness rig: show_part_overlays default false")
	_check(rig.show_grade_aura == true, "harness rig: show_grade_aura default true")
	add_child(rig)
	await get_tree().process_frame

	# 미장착: 레이어 전부 숨김, 오라 없음, 원본 도트만
	rig.set_harness(1, {})
	_check(_harness_layer_visible_count(rig) == 0, "harness rig empty: all 4 slots overlays hidden")
	_check(_harness_anchor_visible_count(rig) == 0, "harness rig empty: all 4 anchors hidden")
	_check(rig.get_top_grade() == "", "harness rig empty: no top grade")
	_check(rig.is_aura_active() == false, "harness rig empty: aura inactive")
	_check(rig.get_sparkle_count() == 0, "harness rig empty: 0 sparkles")
	_check(rig.get_node("GradeAura").visible == false, "harness rig empty: aura node hidden")

	# C 등급: 오라/반짝이 없음(원본 도트 100% 깨끗)
	rig.set_harness(1, _grade_set("C"))
	_check(rig.get_top_grade() == "C", "harness rig C: top grade C")
	_check(rig.is_aura_active() == false, "harness rig C: aura inactive")
	_check(rig.get_sparkle_count() == 0, "harness rig C: 0 sparkles")
	_check(_harness_layer_visible_count(rig) == 0, "harness rig C: overlays hidden")

	# B 최고 등급: 초록 오라 + 반짝이 2점
	var harness_b := {"head": _grade_slot("head", "B"), "body": _grade_slot("body", "C")}
	rig.set_harness(1, harness_b)
	_check(rig.get_top_grade() == "B", "harness rig B/C: top grade B")
	_check(rig.is_aura_active() == true, "harness rig B: aura active")
	_check(rig.get_aura_color().is_equal_approx(Color("34d399")), "harness rig B: green #34d399")
	_check(rig.get_sparkle_count() == 2, "harness rig B: 2 sparkles")
	_check(rig.is_full_set() == false, "harness rig B/C: not full set")
	_check(rig.get_node("GradeAura").visible == true, "harness rig B: aura node visible")
	_check(_harness_layer_visible_count(rig) == 0, "harness rig B: overlays still hidden")

	# A > B > C 혼합: 최고 A, 파랑, 반짝이 3점
	var harness_mix := {"head": _grade_slot("head", "C"), "body": _grade_slot("body", "A"), "gloves": _grade_slot("gloves", "B")}
	rig.set_harness(1, harness_mix)
	_check(rig.get_top_grade() == "A", "harness rig C/A/B: top grade A")
	_check(rig.is_aura_active() == true, "harness rig A: aura active")
	_check(rig.get_aura_color().is_equal_approx(Color("38bdf8")), "harness rig A: blue #38bdf8")
	_check(rig.get_sparkle_count() == 3, "harness rig A: 3 sparkles")
	_check(rig.is_full_set() == false, "harness rig C/A/B: not full set")

	# S 포함 혼합: 최고 S, 금빛, 반짝이 4점, NOT 풀세트
	rig.set_harness(1, {"head": _grade_slot("head", "S"), "body": _grade_slot("body", "A")})
	_check(rig.get_top_grade() == "S", "harness rig S/A: top grade S")
	_check(rig.is_aura_active() == true, "harness rig S: aura active")
	_check(rig.get_aura_color().is_equal_approx(Color("facc15")), "harness rig S: gold #facc15")
	_check(rig.get_sparkle_count() == 4, "harness rig S: 4 sparkles")
	_check(rig.is_full_set() == false, "harness rig S/A: not full set")

	# 4슬롯 동일 등급 세트: 반짝이 강조(+1), 입력 딕셔너리는 변형되지 않음
	var s_set := _grade_set("S")
	var s_set_before := str(s_set)
	rig.set_harness(1, s_set)
	_check(rig.get_top_grade() == "S", "harness rig S set: top grade S")
	_check(rig.is_full_set() == true, "harness rig S set: full set detected")
	_check(rig.get_sparkle_count() == 5, "harness rig S set: sparkles emphasized (5 = 4 + 1)")
	_check(rig.is_aura_active() == true, "harness rig S set: aura active")
	_check(str(s_set) == s_set_before, "harness rig S set: harness dict untouched (stats/set logic unaffected)")
	_check(_harness_layer_visible_count(rig) == 0, "harness rig S set: all part sprites hidden by default")

	# C 풀세트: top grade C, 오라 없음 유지
	rig.set_harness(1, _grade_set("C"))
	_check(rig.get_top_grade() == "C" and rig.is_full_set() == true, "harness rig C set: full set detected")
	_check(rig.is_aura_active() == false and rig.get_sparkle_count() == 0, "harness rig C set: no aura, no sparkles")

	# show_part_overlays=true로 켜면 기존 파츠 레이어 복구(오라는 유지)
	rig.show_part_overlays = true
	await get_tree().process_frame
	_check(_harness_layer_visible_count(rig) == 6, "harness rig overlay flag on: 4 slots (6 sprites) visible again")
	rig.set_harness(1, _grade_set("S"))
	_check(_harness_layer_visible_count(rig) == 6 and rig.is_aura_active() == true, "harness rig overlay flag on: parts visible and aura active")
	rig.show_part_overlays = false
	await get_tree().process_frame
	_check(_harness_layer_visible_count(rig) == 0, "harness rig overlay flag off again: parts hidden")
	_check(rig.is_aura_active() == true, "harness rig overlay flag off again: aura still active")

	# clear_harness: 레이어·오라 모두 숨김
	rig.clear_harness()
	_check(_harness_layer_visible_count(rig) == 0, "harness rig clear: overlays hidden")
	_check(rig.get_top_grade() == "" and rig.is_aura_active() == false, "harness rig clear: aura cleared")
	rig.queue_free()

	# 순수 함수: top_grade_of / is_full_set_of
	_check(HarnessRig.top_grade_of({}) == "", "top_grade_of({}) = empty")
	_check(HarnessRig.top_grade_of(_grade_set("C")) == "C", "top_grade_of(C set) = C")
	_check(HarnessRig.top_grade_of({"head": _grade_slot("head", "b"), "legs": _grade_slot("legs", "a")}) == "A", "top_grade_of(b+a lowercase) = A")
	_check(HarnessRig.is_full_set_of(_grade_set("A"), "A") == true, "is_full_set_of(A set, A) = true")
	_check(HarnessRig.is_full_set_of({"head": _grade_slot("head", "S")}, "S") == false, "is_full_set_of(1 slot) = false")
	_check(HarnessRig.is_full_set_of({"head": _grade_slot("head", "A"), "body": _grade_slot("body", "S")}, "S") == false, "is_full_set_of(mixed) = false")

	# UnitView 연결: 파츠는 HarnessRig를 통해서만 그려지고 기본 설정에서 전부 숨김 + 오라 활성
	var view = UnitViewScript.new()
	add_child(view)
	view.setup({"speciesId": 1, "hp": 10, "maxHp": 10, "harness": s_set}, 0.625, 1, true)
	await get_tree().process_frame
	var uv_rig = view.get_node_or_null("Visual/Motion/HarnessRig")
	_check(uv_rig != null, "unit view: HarnessRig child exists under Visual/Motion")
	if uv_rig != null:
		_check(uv_rig.show_part_overlays == false, "unit view: rig show_part_overlays false")
		_check(_harness_layer_visible_count(uv_rig) == 0, "unit view: part overlays hidden")
		_check(uv_rig.is_aura_active() == true and uv_rig.get_top_grade() == "S", "unit view: S aura active")
	var visual_sprites := 0
	var motion := view.get_node_or_null("Visual/Motion")
	if motion != null:
		for child in motion.get_children():
			if child is Sprite2D:
				visual_sprites += 1
	_check(visual_sprites == 1, "unit view: only body sprite drawn directly under Visual/Motion (no separate part sprites)")
	_check(view.get_node_or_null("Visual/Motion/Body") != null, "unit view: Body sprite sits under Motion node")
	view.queue_free()
	await get_tree().process_frame


# ---- BattleRules 순수 함수 ----


func _pure_unit(id: String, spd: int, hp: int = 100) -> Dictionary:
	return {"id": id, "mon": {"hp": hp, "maxHp": maxi(1, hp), "spd": spd}, "av": BattleRules.initial_av({"spd": spd}), "tie_roll": 0.5}


func _test_initial_av() -> void:
	_check(is_equal_approx(BattleRules.AV_BASE, 10000.0), "AV_BASE = 10000")
	_check(is_equal_approx(BattleRules.initial_av({"spd": 10}), 1000.0), "spd 10 -> av 1000")
	_check(is_equal_approx(BattleRules.initial_av({"spd": 20}), 500.0), "spd 20 -> av 500")
	_check(is_equal_approx(BattleRules.initial_av({"spd": 7}), 10000.0 / 7.0), "spd 7 -> av 10000/7")
	_check(is_equal_approx(BattleRules.initial_av({"spd": 0}), 10000.0), "spd 0 clamp -> maxf(1)")
	_check(is_equal_approx(BattleRules.initial_av({"spd": -5}), 10000.0), "spd negative clamp -> maxf(1)")
	_check(is_equal_approx(BattleRules.initial_av({}), 1000.0), "missing spd default 10 -> av 1000")


func _test_double_speed_consecutive() -> void:
	var a := _pure_unit("A", 20)  # av 500
	var b := _pure_unit("B", 10)  # av 1000
	var units: Array = [a, b]
	var seq: Array = []
	for i in range(6):
		var picked := BattleRules.advance_av_queue(units)
		seq.append(str(picked.get("id", "?")))
		BattleRules.reset_unit_av(picked)
	_eq_str(",".join(seq), "A,A,B,A,A,B", "speed 2x unit acts twice in a row")
	_check(is_equal_approx(float(a["av"]), 500.0), "fast unit av reset to 500")
	_check(is_equal_approx(float(b["av"]), 1000.0), "slow unit av reset to 1000")
	# 선택 후 av 차감: B가 행동할 때 min_av(0) 상황이 아닌 첫 스텝에서 A=0, B=500
	var c := _pure_unit("C", 20)
	var d := _pure_unit("D", 10)
	var first := BattleRules.advance_av_queue([c, d])
	_eq_str(str(first["id"]), "C", "first pick C (av 500)")
	_check(is_equal_approx(float(c["av"]), 0.0), "C av 500-500=0")
	_check(is_equal_approx(float(d["av"]), 500.0), "D av 1000-500=500")
	# 행동 종료 전에는 재설정하지 않는다
	_eq_str(str(BattleRules.peek_next_unit([c, d])["id"]), "C", "C still earliest before reset (av 0)")


func _test_tie_fairness() -> void:
	# 같은 av·spd → tie_roll이 작은 쪽이 먼저. 진영(ally/enemy)은 순서에 영향 없음
	var u1 := _pure_unit("ally_hi", 10)
	var u2 := _pure_unit("enemy_lo", 10)
	u1["side"] = "ally"
	u2["side"] = "enemy"
	u1["tie_roll"] = 0.8
	u2["tie_roll"] = 0.2
	_eq_str(str(BattleRules.peek_next_unit([u1, u2])["id"]), "enemy_lo", "lower tie_roll wins (enemy first)")
	_eq_str(str(BattleRules.peek_next_unit([u2, u1])["id"]), "enemy_lo", "lower tie_roll wins regardless of order")
	# 진영을 바꿔도 같은 tie_roll 승자
	u1["side"] = "enemy"
	u2["side"] = "ally"
	u1["tie_roll"] = 0.2
	u2["tie_roll"] = 0.8
	_eq_str(str(BattleRules.peek_next_unit([u1, u2])["id"]), "ally_hi", "tie_roll wins with sides swapped")
	# tie_roll 동일 → 더 빠른 유닛(spd 내림차순)
	var fast := _pure_unit("fast", 20)
	var slow := _pure_unit("slow", 10)
	fast["av"] = 1000.0
	slow["av"] = 1000.0
	fast["tie_roll"] = 0.4
	slow["tie_roll"] = 0.4
	_eq_str(str(BattleRules.peek_next_unit([slow, fast])["id"]), "fast", "equal av/roll -> higher spd first")
	# 부동소수 오차 1e-6 이내는 동점으로 보고 spd로 판정
	var f2 := _pure_unit("fast2", 20)
	var s2 := _pure_unit("slow2", 10)
	s2["av"] = 1000.0
	f2["av"] = 1000.0 + 0.0000005
	f2["tie_roll"] = 0.9
	s2["tie_roll"] = 0.1
	_eq_str(str(BattleRules.peek_next_unit([s2, f2])["id"]), "fast2", "av diff within 1e-6 treated as tie -> higher spd")
	# 1e-6을 넘는 av 차이는 spd보다 우선
	var f3 := _pure_unit("fast3", 20)
	var s3 := _pure_unit("slow3", 10)
	f3["av"] = 1000.0 + 0.01
	s3["av"] = 1000.0
	f3["tie_roll"] = 0.1
	s3["tie_roll"] = 0.9
	_eq_str(str(BattleRules.peek_next_unit([f3, s3])["id"]), "slow3", "av diff > 1e-6 decides before spd")
	# 완전히 동일(av·spd·roll) → 입력 순서대로 결정적
	var t1 := _pure_unit("first", 10)
	var t2 := _pure_unit("second", 10)
	t1["tie_roll"] = 0.5
	t2["tie_roll"] = 0.5
	_eq_str(str(BattleRules.peek_next_unit([t1, t2])["id"]), "first", "full tie -> stable input order")
	# 같은 조건에서 유닛 목록 순서를 바꾸면 그 순서대로(편향 없음)
	_eq_str(str(BattleRules.peek_next_unit([t2, t1])["id"]), "second", "full tie -> stable input order reversed")


func _test_dead_excluded() -> void:
	var alive := _pure_unit("alive", 10)
	var dead := _pure_unit("dead", 40, 0)  # 가장 빠르지만 사망
	var dead2 := _pure_unit("dead2", 50, 0)
	var units: Array = [dead, alive, dead2]
	_eq_str(str(BattleRules.peek_next_unit(units)["id"]), "alive", "dead unit skipped")
	var preview := BattleRules.preview_turn_order(units, 6)
	_check(preview.size() == 6, "preview fills 6 entries with repeated alive unit")
	var only_alive := true
	for u in preview:
		if str(u["id"]) != "alive":
			only_alive = false
	_check(only_alive, "preview excludes dead units")
	# 전투 중 사망 처리
	var mid := _pure_unit("mid", 20)
	var other := _pure_unit("other", 10)
	var p := BattleRules.advance_av_queue([mid, other])
	_eq_str(str(p["id"]), "mid", "mid acts first")
	BattleRules.reset_unit_av(p)
	_eq_str(str(BattleRules.peek_next_unit([mid, other])["id"]), "mid", "mid would act again (tie, faster)")
	mid["mon"]["hp"] = 0
	_eq_str(str(BattleRules.peek_next_unit([mid, other])["id"]), "other", "unit dead mid-battle immediately excluded")
	var pv := BattleRules.preview_turn_order([mid, other], 3)
	var no_mid := true
	for u in pv:
		if str(u["id"]) == "mid":
			no_mid = false
	_check(no_mid, "preview excludes mid-battle dead unit")
	# 전원 사망 → 빈 결과
	_check(BattleRules.advance_av_queue([dead, dead2]).is_empty(), "all dead -> empty pick")
	_check(BattleRules.preview_turn_order([dead, dead2], 6).is_empty(), "all dead -> empty preview")
	_check(BattleRules.peek_next_unit([]).is_empty(), "empty units -> empty pick")


func _test_preview_accuracy() -> void:
	var spds := [30, 24, 18, 12, 8]
	var rolls := [0.3, 0.7, 0.1, 0.9, 0.5]
	var units: Array = []
	for i in range(spds.size()):
		var u := _pure_unit("u%d" % i, int(spds[i]))
		u["tie_roll"] = float(rolls[i])
		u["side"] = "ally" if i % 2 == 0 else "enemy"
		u["idx"] = i
		units.append(u)
	var before_av: Array = []
	for u in units:
		before_av.append(float(u["av"]))
	var preview6 := BattleRules.preview_turn_order(units, 6)
	_eq_int(preview6.size(), 6, "preview returns 6 entries")
	for i in range(units.size()):
		_check(is_equal_approx(float(units[i]["av"]), float(before_av[i])), "preview does not mutate av (%d)" % i)
	# preview 12턴 vs 실제 12스텝 시뮬레이션
	var preview12 := BattleRules.preview_turn_order(units, 12)
	var actual: Array = []
	for step in range(12):
		var p := BattleRules.advance_av_queue(units)
		actual.append(str(p.get("id", "?")))
		BattleRules.reset_unit_av(p)
	var expected12: Array = []
	for u in preview12:
		expected12.append(str(u["id"]))
	_eq_str(",".join(expected12), ",".join(actual), "preview 12 matches real AV simulation")
	# 6턴 미리보기는 12턴의 앞 6개와 일치
	_eq_str(",".join(expected12.slice(0, 6)), ",".join(actual.slice(0, 6)), "preview 6 is prefix of real simulation")
	# 빠른 유닛은 미리보기에서도 연속 등장
	var fast := _pure_unit("fast", 50)  # av 200
	var slow := _pure_unit("slow", 10)  # av 1000
	var pv := BattleRules.preview_turn_order([slow, fast], 6)
	var pv_ids: Array = []
	for u in pv:
		pv_ids.append(str(u["id"]))
	_eq_str(",".join(pv_ids), "fast,fast,fast,fast,fast,slow", "fast unit appears consecutively in preview")
	_check(BattleRules.preview_turn_order([slow, fast], 0).is_empty(), "preview count 0 -> empty")


func _test_helpers_and_shift() -> void:
	var u := _pure_unit("x", 10)
	u["av"] = 123.0
	var av1 := BattleRules.reset_unit_av(u)
	_check(is_equal_approx(av1, 1000.0), "reset_unit_av(10) -> 1000")
	var av2 := BattleRules.reset_unit_av(u, 2.0)
	_check(is_equal_approx(av2, 500.0), "reset_unit_av(10, spd x2) -> 500")
	_check(is_equal_approx(float(u["av"]), 500.0), "reset writes unit av")
	var av3 := BattleRules.shift_unit_av(u, 300.0)
	_check(is_equal_approx(av3, 800.0), "shift_unit_av +300 -> 800 (delay)")
	var av4 := BattleRules.shift_unit_av(u, -1000.0)
	_check(is_equal_approx(av4, 0.0), "shift_unit_av clamps at 0 (advance)")
	# 밀린 유닛이 다음에 오지 않음을 확인
	var a := _pure_unit("a", 10)  # 1000
	var b := _pure_unit("b", 10)  # 1000
	a["tie_roll"] = 0.2
	b["tie_roll"] = 0.8
	BattleRules.shift_unit_av(a, 2000.0)  # a를 뒤로 밀면 b가 먼저
	_eq_str(str(BattleRules.peek_next_unit([a, b])["id"]), "b", "shifted-back unit yields turn to other")


func _test_cooldowns() -> void:
	var cds := {"a": 2, "b": 1, "c": 0, "d": -1}
	BattleRules.tick_cooldowns(cds)
	_eq_int(int(cds["a"]), 1, "cd 2 -> 1 after one own turn")
	_eq_int(int(cds["b"]), 0, "cd 1 -> 0")
	_eq_int(int(cds["c"]), 0, "cd 0 stays 0")
	_eq_int(int(cds["d"]), 0, "negative cd stays 0")
	BattleRules.tick_cooldowns(cds)
	_eq_int(int(cds["a"]), 0, "cd 1 -> 0 after second own turn")
	BattleRules.tick_cooldowns(cds)
	_eq_int(int(cds["a"]), 0, "cd 0 clamps at 0")
	# 실제 스킬 쿨다운 계산과 연동(최소 1회 행동 후 감소 형태)
	var sk: Dictionary = GameData.get_skill("flameBurst") if GameData.has_method("get_skill") else {}
	if not sk.is_empty():
		var cd := BattleRules.skill_cooldown_for(sk)
		var test_cds := {"s": cd}
		BattleRules.tick_cooldowns(test_cds)
		_check(int(test_cds["s"]) == maxi(0, cd - 1), "skill cooldown ticks down by 1")


# ---- UnitView 표시등 ----


func _test_unit_view_indicator() -> void:
	var mon := {"speciesId": 1, "hp": 10, "maxHp": 10, "level": 3}
	var v = UnitViewScript.new()
	get_tree().root.add_child(v)
	v.position = Vector2(100, 100)
	v.setup(mon, 0.625, -1, true)
	_eq_str(str(v.turn_indicator), "none", "unit view default indicator none")
	_check(not v.dimmed, "unit view default not dimmed")
	v.set_turn_indicator("ally")
	_eq_str(str(v.turn_indicator), "ally", "set_turn_indicator ally")
	_check(is_equal_approx(v._visual.scale.y, 0.625 * 1.08), "active indicator scales unit slightly up")
	v.set_turn_indicator("enemy")
	_eq_str(str(v.turn_indicator), "enemy", "set_turn_indicator enemy")
	v.set_turn_indicator("bogus")
	_eq_str(str(v.turn_indicator), "none", "unknown state falls back to none")
	_check(is_equal_approx(v._visual.scale.y, 0.625), "none indicator restores base scale")
	# 비활성 톤
	v.set_dimmed(true)
	_check(is_equal_approx(v._visual.modulate.r, UnitViewScript.DIM_TONE.r), "dimmed applies dim tone")
	v.set_dimmed(false)
	_check(is_equal_approx(v._visual.modulate.r, 1.0), "undimmed restores white tone")
	# flash 중 dim 전환 → flash 종료 후 현재 톤 복귀
	v.flash(0.05)
	v.set_dimmed(true)
	await get_tree().create_timer(0.2).timeout
	_check(is_equal_approx(v._visual.modulate.r, UnitViewScript.DIM_TONE.r), "after flash ends, tone returns to dim")
	v.flash(0.05)
	v.set_dimmed(false)
	await get_tree().create_timer(0.2).timeout
	_check(is_equal_approx(v._visual.modulate.r, 1.0), "after flash ends, tone returns to active white")
	# 실제 그리기 경로(헤드리스에서도 _draw 호출) 크래시 없음
	v.set_turn_indicator("ally")
	await get_tree().process_frame
	v.set_turn_indicator("enemy")
	await get_tree().process_frame
	v.set_turn_indicator("none")
	v.free()


# ---- Battle 통합 ----


func _new_battle(ally_species: Array = [1, 4, 7], levels: Array = [12, 12, 12]) -> Control:
	GameState.new_game()
	for i in range(ally_species.size()):
		var mon := BattleRules.make_mon(int(ally_species[i]), int(levels[i]))
		GameState.add_mon(mon)
	var b = BattleScene.instantiate()
	b.zone = "금빛마을"
	get_tree().root.add_child(b)
	b._begin_combat_phase()
	return b


func _force_av(units: Array, spd_overrides: Dictionary) -> void:
	for u in units:
		var key := _unit_key(u)
		if spd_overrides.has(key):
			u["mon"]["spd"] = int(spd_overrides[key])
		u["av"] = BattleRules.initial_av(u["mon"])
		u["tie_roll"] = 0.5


func _unit_key(u: Dictionary) -> String:
	return "%s:%d" % [str(u.get("side", "?")), int(u.get("idx", -1))]


func _advance_turn_direct(b: Control) -> void:
	## 현재 행동자의 턴을 행동 없이 종료해 다음 턴으로 넘긴다(테스트용).
	b._finish_unit_turn(b.current_unit)


func _cast_skill(b: Control, sk_id: String) -> void:
	## 스킬 1회 발동(기존 흐름 테스트용). 단일 스킬이라 skill_target이 뜨면 첫 생존 적을 골라 확정한다.
	b._trigger_ally_skill(sk_id)
	if str(b.phase) == "skill_target":
		var living: Array[int] = b._living_enemy_idxs()
		if not living.is_empty():
			b._target_skill_at(living[0])


func _test_battle_start_and_timeline() -> void:
	var b := _new_battle()
	_eq_str(str(b.phase), "combat", "battle enters combat")
	_check(not b.current_unit.is_empty(), "current unit selected at combat start")
	_check(b.current_idx >= 0, "current idx set")
	# 초기 av = AV_BASE/spd에서 min_av 차감된 상태, 행동자는 av 0
	var min_init := INF
	for u in b._all_units():
		min_init = minf(min_init, BattleRules.initial_av(u["mon"]))
	for u in b._all_units():
		var expected: float = BattleRules.initial_av(u["mon"]) - min_init
		_check(absf(float(u["av"]) - expected) <= 1e-4, "av after first advance = init - min (key %s)" % _unit_key(u))
	_check(absf(float(b.current_unit["av"])) <= 1e-6, "current actor av is 0")
	_check(absf(min_init - BattleRules.AV_BASE / maxf(1.0, float(max_init_spd(b)))) <= 1e-4, "min init av is fastest unit")
	# 상단 턴 순서 바 6칸
	var tl: Node = b._ui_root.find_child("TurnTimeline", true, false)
	_check(tl != null, "TurnTimeline exists in combat UI")
	if tl != null:
		var slots: Array = tl.find_children("TimelineSlot*", "", true, false)
		_eq_int(slots.size(), 6, "timeline has 6 slots")
		if slots.size() == 6:
			var s0: Control = slots[0]
			var s1: Control = slots[1]
			_check(is_equal_approx(s0.custom_minimum_size.x, 36.0), "first timeline slot is larger (36px)")
			_check(is_equal_approx(s1.custom_minimum_size.x, 26.0), "other timeline slots are compact (26px)")
	# 타임라인 첫 칸 == 현재 행동자(미리보기 시뮬레이션)
	var pv := BattleRules.preview_turn_order(b._all_units(), 6)
	_check(str(pv[0]["mon"]["uid"]) == str(b.current_unit["mon"]["uid"]), "timeline first slot is current actor")
	_check(str(pv[0].get("side", "")) == str(b.current_unit.get("side", "")), "timeline first slot side matches")
	# 현재 턴 표시등: 현재 행동자만 켜지고 나머지는 차분한 톤
	var cur_view = b.current_unit.get("view")
	var other_view = null
	if b.current_side == "ally":
		for i in range(b.allies.size()):
			if i != b.current_idx and int(b.allies[i]["mon"].get("hp", 0)) > 0:
				other_view = b.allies[i]["view"]
				break
		_eq_str(str(cur_view.turn_indicator), "ally", "current ally view indicator ally")
		_check(not cur_view.dimmed, "current ally not dimmed")
		if other_view != null:
			_eq_str(str(other_view.turn_indicator), "none", "non-current ally indicator none")
			_check(other_view.dimmed, "non-current ally dimmed")
	else:
		_eq_str(str(cur_view.turn_indicator), "enemy", "current enemy view indicator enemy")
		_check(not cur_view.dimmed, "current enemy not dimmed")
	b.free()
	await get_tree().process_frame


func _test_battle_pace() -> void:
	## 1x는 예전 속도의 절반, 2x가 예전 1x와 같다. 적은 1x에서 0.8초 넘게 뜸을 들인 뒤 행동한다.
	var b := _new_battle([1], [12])
	b.set_process(false)
	for c in [[1, 0.8, 0.1], [2, 0.4, 0.1]]:
		b.speed = int(c[0])
		b.allies[0]["mon"]["hp"] = 9999
		b.allies[0]["mon"]["maxHp"] = 9999
		b.enemies[0]["av"] = -1.0
		b._begin_next_turn()
		b._process(float(c[1]))
		_eq_str(b.current_side, "enemy", "pace: enemy still waiting at %dx after %.1fs" % [c[0], c[1]])
		_eq_int(int(b.allies[0]["mon"]["hp"]), 9999, "pace: no damage yet at %dx" % c[0])
		b._process(float(c[2]))
		_check(int(b.allies[0]["mon"]["hp"]) < 9999, "pace: enemy acts right after at %dx" % c[0])
	b.free()


func max_init_spd(b: Control) -> float:
	var m := 0.0
	for u in b._all_units():
		m = maxf(m, BattleRules.av_speed(u["mon"]))
	return m


func _test_battle_double_speed_turns() -> void:
	var b := _new_battle([1, 4, 7], [12, 12, 12])
	# 모든 아군 spd 10, 첫 아군만 spd 20(2배)으로 강제
	var overrides := {}
	for i in range(b.allies.size()):
		overrides["ally:%d" % i] = 20 if i == 0 else 10
	for i in range(b.enemies.size()):
		overrides["enemy:%d" % i] = 10
	_force_av(b._all_units(), overrides)
	b.current_unit = {}
	b.current_idx = -1
	b._begin_next_turn()
	_eq_str(str(b.current_unit.get("side", "")), "ally", "fast ally goes first")
	_eq_int(b.current_idx, 0, "fast ally idx 0 goes first")
	_advance_turn_direct(b)
	_eq_str(str(b.current_unit.get("side", "")), "ally", "fast ally acts again immediately (spd 2x)")
	_eq_int(b.current_idx, 0, "same fast ally idx 0 second turn")
	_advance_turn_direct(b)
	_check(not (b.current_side == "ally" and b.current_idx == 0), "after two fast turns, someone else acts")
	b.free()
	await get_tree().process_frame


func _test_battle_no_turn_skip_and_enemy_indicator() -> void:
	var b := _new_battle([1, 4, 7], [12, 12, 12])
	# 아군 턴이 올 때까지 진행
	var guard := 0
	while b.turn_side != "player" and guard < 30:
		guard += 1
		if b.turn_side == "player":
			break
		_advance_turn_direct(b)
	_check(b.turn_side == "player", "reached an ally turn")
	if b.turn_side == "player":
		var cur: int = int(b.current_idx)
		var other := -1
		for i in range(b.allies.size()):
			if i != cur and int(b.allies[i]["mon"].get("hp", 0)) > 0:
				other = i
				break
		if other >= 0:
			b._select_ally(other)
			_eq_int(b.selected_ally, cur, "cannot switch to another ally to skip turn")
			_eq_int(b.current_idx, cur, "current_idx unchanged by selecting other ally")
	# 적군 턴까지 진행(턴 종료 직접 호출)
	guard = 0
	while b.turn_side != "enemy" and guard < 30 and not b.finished:
		guard += 1
		_advance_turn_direct(b)
	_check(b.turn_side == "enemy" and b.current_side == "enemy", "reached an enemy turn")
	if b.turn_side == "enemy":
		var ev = b.enemies[b.current_idx]["view"]
		_eq_str(str(ev.turn_indicator), "enemy", "current enemy view shows enemy indicator")
		_check(not ev.dimmed, "current enemy not dimmed")
		# 적군 턴에는 아군 스킬 발동 불가
		var e_hp_before := int(b.enemies[b.current_idx]["mon"]["hp"])
		var ally_sk := str(b._ally_skill_ids(b.allies[0]["mon"])[0])
		b._trigger_ally_skill(ally_sk)
		_eq_int(int(b.enemies[b.current_idx]["mon"]["hp"]), e_hp_before, "ally skill blocked during enemy turn")
		# 다른 아군 선택 무시
		var cur_idx_snapshot: int = int(b.current_idx)
		b._select_ally(0)
		_eq_int(b.current_idx, cur_idx_snapshot, "enemy turn unaffected by ally card click")
		# 적군 1마리만 공격하고 바로 다음 턴으로 (아군 전체가 아닌 1회 공격)
		var total_hp_before := 0
		for a in b.allies:
			total_hp_before += int(a["mon"]["hp"])
		var a0_hp: Array = []
		for a in b.allies:
			a0_hp.append(int(a["mon"]["hp"]))
		var actor_key := _unit_key(b.enemies[cur_idx_snapshot])
		var pre_av := {}
		for u in b._all_units():
			pre_av[_unit_key(u)] = float(u["av"])
		b.enemy_timer = 0.0
		b._process(0.0)
		var total_after := 0
		for a in b.allies:
			total_after += int(a["mon"]["hp"])
		_check(total_after <= total_hp_before, "enemy action only damages (one attack)")
		var changed_count := 0
		for i in range(b.allies.size()):
			if int(b.allies[i]["mon"]["hp"]) < int(a0_hp[i]):
				changed_count += 1
		_check(changed_count <= 1, "only one ally is hit by one enemy turn (changed=%d)" % changed_count)
		# 행동이 끝난 적만 av가 AV_BASE/spd로 재설정되고, 그 뒤 다음 턴을 위해 생존 전원에서 min_av가 차감된다.
		var acted_enemy: Dictionary = b.enemies[cur_idx_snapshot]
		if int(acted_enemy["mon"]["hp"]) > 0 and not b.finished:
			var expected_after := {}
			var min_after := INF
			for u in b._all_units():
				if int(u["mon"]["hp"]) <= 0:
					continue
				var k := _unit_key(u)
				var reset_val: float = BattleRules.initial_av(u["mon"]) if k == actor_key else float(pre_av[k])
				expected_after[k] = reset_val
				min_after = minf(min_after, reset_val)
			for u in b._all_units():
				if int(u["mon"]["hp"]) <= 0:
					continue
				var k := _unit_key(u)
				var expected := maxf(0.0, float(expected_after[k]) - min_after)
				_check(absf(float(u["av"]) - expected) <= 1e-4, "acted enemy av reset then min_av deducted (%s)" % k)
	b.free()
	await get_tree().process_frame


func _test_battle_cooldown_ticks_on_own_turn() -> void:
	var b := _new_battle([1, 4, 7], [14, 14, 14])
	# 아군 턴이 올 때까지
	var guard := 0
	while b.turn_side != "player" and guard < 30:
		guard += 1
		_advance_turn_direct(b)
	_check(b.turn_side == "player", "ally turn for cooldown test")
	if b.turn_side != "player":
		b.free()
		return
	var u: Dictionary = b.allies[b.current_idx]
	var actor_idx: int = int(b.current_idx)
	# 쿨다운 >= 1인 스킬을 찾는다(없으면 아무 스킬)
	var sk_id := ""
	var expected_cd := 0
	for raw in b._ally_skill_ids(u["mon"]):
		var sk: Dictionary = GameData.get_skill(str(raw))
		var cd_for := BattleRules.skill_cooldown_for(sk)
		if cd_for >= 1:
			sk_id = str(raw)
			expected_cd = cd_for
			break
	if sk_id == "":
		sk_id = str(b._ally_skill_ids(u["mon"])[0])
		expected_cd = BattleRules.skill_cooldown_for(GameData.get_skill(sk_id))
	# 적이 죽지 않도록 HP를 크게
	for e in b.enemies:
		e["mon"]["hp"] = 9999
		e["mon"]["maxHp"] = 9999
	_cast_skill(b, sk_id)
	_eq_int(int(u["cds"].get(sk_id, -1)), expected_cd, "skill cooldown set on use")
	_eq_int(b.selected_ally, b.current_idx if b.current_side == "ally" else -1, "selected_ally follows new current actor")
	# 다른 유닛들의 턴을 거쳐 같은 유닛이 다시 현재가 될 때까지
	guard = 0
	while guard < 60 and not (b.current_side == "ally" and b.current_idx == actor_idx):
		guard += 1
		if b.turn_side == "enemy":
			# 적 공격은 건너뛰고 턴만 넘김
			_advance_turn_direct(b)
		else:
			_check(int(u["cds"].get(sk_id, -1)) <= expected_cd, "cooldown never increases")
			_advance_turn_direct(b)
	_check(b.current_side == "ally" and b.current_idx == actor_idx, "ally got next own turn")
	if b.current_side == "ally" and b.current_idx == actor_idx:
		_eq_int(int(u["cds"].get(sk_id, 0)), maxi(0, expected_cd - 1), "cooldown decreased by 1 at start of own turn")
		# 한 번 더 자기 턴이 오면 0 (최대 expected_cd 턴 뒤 사용 가능)
		_advance_turn_direct(b)
		guard = 0
		while guard < 60 and not (b.current_side == "ally" and b.current_idx == actor_idx):
			guard += 1
			_advance_turn_direct(b)
		_eq_int(int(u["cds"].get(sk_id, 0)), maxi(0, expected_cd - 2), "cooldown decreased again on next own turn")
	b.free()
	await get_tree().process_frame


func _test_battle_ult_flow() -> void:
	var b := _new_battle([1, 4, 7], [20, 20, 20])
	for e in b.enemies:
		e["mon"]["hp"] = 5000
		e["mon"]["maxHp"] = 5000
	_check(_to_ally_turn(b), "ult: ally turn reached")
	var caster: Dictionary = b.current_unit
	var cur_uid := str(b.current_unit["mon"].get("uid", ""))
	b.party_gauge = b._gauge_max()
	b._enter_ult_select()
	_eq_str(str(b.phase), "ult_select", "ult select phase entered")
	b._cancel_ult_select()
	_eq_str(str(b.phase), "combat", "ult select cancelled -> combat")
	_eq_str(str(b.current_unit["mon"].get("uid", "")), cur_uid, "cancel ult keeps current actor")
	b._enter_ult_select()
	_eq_str(str(b.phase), "ult_select", "ult select re-entered")
	var enemy_hp_before := 0
	for e in b.enemies:
		enemy_hp_before += int(e["mon"]["hp"])
	b._fire_ult_all()
	_eq_str(str(b.phase), "combat", "ult fire returns to combat when enemies survive")
	var enemy_hp_after := 0
	for e in b.enemies:
		enemy_hp_after += int(e["mon"]["hp"])
	_check(enemy_hp_after < enemy_hp_before, "ult damaged enemies")
	_check(not is_same(b.current_unit, caster), "ult consumes the caster's turn")
	_check(is_equal_approx(b.party_gauge, 0.0), "ult resets party gauge")
	# 궁극기로 전멸 → 승리 메시지
	var result_holder := {"result": ""}
	b.battle_finished.connect(func(r: Dictionary) -> void: result_holder["result"] = str(r.get("result", "")))
	for e in b.enemies:
		e["mon"]["hp"] = 1
	b.party_gauge = b._gauge_max()
	b._enter_ult_select()
	b._fire_ult_all()
	_check(b.finished, "ult killing all enemies finishes battle")
	_eq_str(str(b.phase), "msg", "victory message shown")
	b._advance_msg()
	_eq_str(str(result_holder["result"]), "win", "win result emitted after ult victory")
	b.free()
	await get_tree().process_frame


func _new_battle_fixed(n_allies: int, n_enemies: int, level: int = 12) -> Control:
	## 아군 n_allies · 적군 n_enemies 마리로 고정한 전투를 만든다(배치·포획 테스트용).
	GameState.new_game()
	var species := [1, 4, 7, 2, 5]
	for i in range(n_allies):
		GameState.add_mon(BattleRules.make_mon(int(species[i % species.size()]), level))
	var b = BattleScene.instantiate()
	b.zone = "금빛마을"
	get_tree().root.add_child(b)
	for e in b.enemies:
		var old = e.get("view")
		if old != null and is_instance_valid(old):
			old.queue_free()
	b.enemies.clear()
	for i in range(n_enemies):
		var em := BattleRules.make_mon(4 + (i % 4), level)
		var pos: Vector2 = b._stage_pos("enemy", i, n_enemies)
		b.enemies.append({"mon": em, "x": pos.x, "y": pos.y, "view": null, "side": "enemy", "idx": i, "av": 0.0, "tie_roll": 0.0})
	b._spawn_enemy_views(n_enemies)
	b._begin_combat_phase()
	return b


func _to_ally_turn(b: Control) -> bool:
	## 현재 행동자가 아군이 될 때까지 턴을 진행한다(적 공격은 실행하지 않음).
	var guard := 0
	while guard < 80:
		guard += 1
		if b.finished:
			return false
		if str(b.phase) == "ball_select":
			b._cancel_ball_select()
		if str(b.phase) != "combat":
			return false
		if b.turn_side == "player" and b.current_side == "ally":
			return true
		b._finish_unit_turn(b.current_unit)
	return false


func _force_equal_speed(b: Control) -> void:
	## 모든 유닛 속도를 같게(10) 만든 뒤 AV 큐를 다시 시작해 연속 턴을 없앤다.
	for u in b._all_units():
		u["mon"]["spd"] = 10
	_force_av(b._all_units(), {})
	b.current_unit = {}
	b.current_idx = -1
	b._begin_next_turn()


func _test_battle_catch_flow() -> void:
	var b := _new_battle_fixed(3, 3, 15)
	GameState.bag["ball"] = 60
	var target: Dictionary = b.enemies[0]
	target["mon"]["hp"] = 1
	target["mon"]["maxHp"] = 500
	for i in range(1, b.enemies.size()):
		b.enemies[i]["mon"]["hp"] = 500
		b.enemies[i]["mon"]["maxHp"] = 500
	for a in b.allies:
		a["mon"]["hp"] = 500
		a["mon"]["maxHp"] = 500
	var party_before := GameState.party.size()
	var caught := false
	var guard := 0
	while guard < 200 and not b.finished:
		guard += 1
		if not _to_ally_turn(b):
			break
		b._enter_ball_select()
		if str(b.phase) != "ball_select":
			break
		b._throw_ball_at(0)
		if int(target["mon"]["hp"]) <= 0:
			caught = true
			break
	_check(caught, "catch eventually succeeds (ball flow works)")
	_eq_int(GameState.party.size(), party_before + 1, "caught monster added to party")
	if caught and not b.finished:
		# 포획된 유닛은 AV 큐/미리보기에서 즉시 제외
		var pv := BattleRules.preview_turn_order(b._all_units(), 6)
		var has_caught := false
		for u in pv:
			if u["mon"].get("uid", "") == target["mon"].get("uid", ""):
				has_caught = true
		_check(not has_caught, "caught enemy excluded from turn preview")
		var picked := BattleRules.peek_next_unit(b._all_units())
		_check(not picked.is_empty() and str(picked["mon"].get("uid", "")) != str(target["mon"].get("uid", "")), "caught enemy excluded from AV queue")
		# UI도 정상 갱신
		_check(b._ui_root.find_child("TurnTimeline", true, false) != null, "timeline rebuilt after catch")
	b.free()
	await get_tree().process_frame


func _test_ball_select_mode() -> void:
	var b := _new_battle_fixed(3, 3, 12)
	GameState.bag["ball"] = 5
	for e in b.enemies:
		e["mon"]["hp"] = 999
		e["mon"]["maxHp"] = 999
	for a in b.allies:
		a["mon"]["hp"] = 999
		a["mon"]["maxHp"] = 999
	_check(_to_ally_turn(b), "ball mode: reached ally turn")
	var actor_uid := str(b.current_unit["mon"].get("uid", ""))
	var av_before := {}
	for u in b._all_units():
		av_before[_unit_key(u)] = float(u["av"])
	b._enter_ball_select()
	_eq_str(str(b.phase), "ball_select", "ball mode: enter ball_select")
	_eq_int(int(GameState.bag["ball"]), 5, "ball mode: entering does not consume a ball")
	_check(b._ui_root.find_child("BallSelectBanner", true, false) != null, "ball mode: guide banner shown")
	_check(b._ui_root.find_child("BallCancelButton", true, false) != null, "ball mode: cancel button shown")
	var guide: Label = b._ui_root.find_child("BallSelectGuide", true, false)
	if guide != null:
		_check(guide.text.contains("포획할 적을 선택하세요"), "ball mode: guide text asks to pick a target (got %s)" % guide.text)
	var all_targetable := true
	for e in b.enemies:
		var v = e.get("view")
		if v == null or not v.targetable:
			all_targetable = false
	_check(all_targetable, "ball mode: all living enemies get targetable highlight")
	var ally_targetable := false
	for a in b.allies:
		if a.get("view") != null and a["view"].targetable:
			ally_targetable = true
	_check(not ally_targetable, "ball mode: allies are not targetable")
	# 볼 버튼을 다시 누르면 취소 — 무소모
	b._on_ball_button_pressed()
	_eq_str(str(b.phase), "combat", "ball mode: ball button toggles cancel -> combat")
	_eq_int(int(GameState.bag["ball"]), 5, "ball mode: cancel does not consume a ball")
	_check(str(b.current_unit["mon"].get("uid", "")) == actor_uid, "ball mode: cancel keeps current actor")
	var av_same := true
	for u in b._all_units():
		if not is_equal_approx(float(u["av"]), float(av_before[_unit_key(u)])):
			av_same = false
	_check(av_same, "ball mode: cancel does not advance AV")
	var any_targetable := false
	for e in b.enemies:
		if e.get("view") != null and e["view"].targetable:
			any_targetable = true
	_check(not any_targetable, "ball mode: cancel clears targetable highlight")
	# 취소 버튼 경로
	b._enter_ball_select()
	_eq_str(str(b.phase), "ball_select", "ball mode: re-enter ball_select")
	var cancel_btn: Button = b._ui_root.find_child("BallCancelButton", true, false)
	if cancel_btn != null:
		cancel_btn.emit_signal("pressed")
	_eq_str(str(b.phase), "combat", "ball mode: cancel button returns to combat")
	# 적군 턴에는 진입 불가
	_check(_to_ally_turn(b), "ball mode: back to ally turn")
	b._finish_unit_turn(b.current_unit)
	var guard := 0
	while b.current_side != "enemy" and guard < 30 and not b.finished:
		guard += 1
		b._finish_unit_turn(b.current_unit)
	if b.current_side == "enemy":
		b._enter_ball_select()
		_check(str(b.phase) == "combat", "ball mode: cannot enter during enemy turn")
	# 볼 0개
	_check(_to_ally_turn(b), "ball mode: ally turn before zero-ball check")
	GameState.bag["ball"] = 0
	b._enter_ball_select()
	_check(str(b.phase) == "combat", "ball mode: cannot enter with zero balls")
	GameState.bag["ball"] = 5
	b.free()
	await get_tree().process_frame


func _test_ball_target_turn_consumption() -> void:
	var b := _new_battle_fixed(3, 3, 15)
	GameState.bag["ball"] = 300
	var fail_idx := 1
	var success_idx := 2
	for i in range(b.enemies.size()):
		b.enemies[i]["mon"]["hp"] = 500
		b.enemies[i]["mon"]["maxHp"] = 500
	for a in b.allies:
		a["mon"]["hp"] = 500
		a["mon"]["maxHp"] = 500
	# 0번(가장 HP가 낮은 적)은 일부러 저체력으로 두어 지정한 적만 판정받는지 본다.
	b.enemies[0]["mon"]["hp"] = 10
	_force_equal_speed(b)
	_check(_to_ally_turn(b), "ball throw: reached ally turn")
	# 탭 히트 테스트: 지정한 적의 몸통 좌표를 누르면 그 적 인덱스가 나와야 한다.
	for i in range(b.enemies.size()):
		var tapped := Vector2(float(b.enemies[i]["x"]), float(b.enemies[i]["y"]) - 10.0)
		_eq_int(b._enemy_at_point(tapped), i, "ball throw: tap hit-test picks enemy %d" % i)
	_check(b._enemy_at_point(Vector2(2.0, 2.0)) == -1, "ball throw: tap on empty space hits nothing")
	var party_before := GameState.party.size()
	var saw_fail := false
	var saw_success := false
	var guard := 0
	while (not saw_fail or not saw_success) and guard < 200 and not b.finished:
		guard += 1
		if not _to_ally_turn(b):
			break
		var actor: Dictionary = b.current_unit
		var actor_uid := str(actor["mon"].get("uid", ""))
		var success_alive := int(b.enemies[success_idx]["mon"]["hp"]) > 0
		var target_idx := success_idx if success_alive and not saw_success else fail_idx
		var was_success_attempt := target_idx == success_idx
		if was_success_attempt:
			b.enemies[success_idx]["mon"]["hp"] = 1
		var target_uid := str(b.enemies[target_idx]["mon"].get("uid", ""))
		var low_hp_before := int(b.enemies[0]["mon"]["hp"])
		var balls_before := int(GameState.bag["ball"])
		b._enter_ball_select()
		_eq_str(str(b.phase), "ball_select", "ball throw: enters select mode")
		b._throw_ball_at(target_idx)
		_eq_int(int(GameState.bag["ball"]), balls_before - 1, "ball throw: consumes exactly one ball")
		_eq_str(str(b.phase), "combat", "ball throw: returns to combat unless battle ended")
		_eq_int(b.ball_target_idx, target_idx, "ball throw: targeted enemy recorded")
		_check(str(b.current_unit["mon"].get("uid", "")) != actor_uid, "ball throw: current ally turn consumed -> next actor differs")
		var caught := int(b.enemies[target_idx]["mon"]["hp"]) <= 0
		if target_idx != 0:
			_eq_int(int(b.enemies[0]["mon"]["hp"]), low_hp_before, "ball throw: non-targeted low-hp enemy untouched")
		if was_success_attempt and caught:
			saw_success = true
			_eq_int(GameState.party.size(), party_before + 1, "ball throw: success adds the targeted enemy to party")
			var pv := BattleRules.preview_turn_order(b._all_units(), 6)
			var has_caught := false
			for u in pv:
				if str(u["mon"].get("uid", "")) == target_uid:
					has_caught = true
			_check(not has_caught, "ball throw: caught enemy immediately removed from AV preview")
			var peek := BattleRules.peek_next_unit(b._all_units())
			_check(not peek.is_empty() and str(peek["mon"].get("uid", "")) != target_uid, "ball throw: caught enemy removed from AV queue")
		elif not caught:
			if was_success_attempt:
				b.enemies[success_idx]["mon"]["hp"] = 500
			else:
				saw_fail = true
				var expected_party := party_before + (1 if int(b.enemies[success_idx]["mon"]["hp"]) <= 0 else 0)
				_eq_int(GameState.party.size(), expected_party, "ball throw: failure keeps party size")
		else:
			# 실패를 보려던 적이 운 좋게 잡혔으면 되돌리고 다시 던진다(난수 시드에 의존하지 않게).
			b.enemies[fail_idx]["mon"]["hp"] = 500
			GameState.party.pop_back()
	_check(saw_fail, "ball throw: failure case exercised (turn and ball still consumed)")
	_check(saw_success, "ball throw: success case exercised on chosen enemy")
	b.free()
	await get_tree().process_frame


func _test_ball_last_enemy_victory() -> void:
	var b := _new_battle_fixed(2, 1, 12)
	GameState.bag["ball"] = 200
	for a in b.allies:
		a["mon"]["hp"] = 500
		a["mon"]["maxHp"] = 500
	_force_equal_speed(b)
	var result_holder := {"result": ""}
	b.battle_finished.connect(func(r: Dictionary) -> void: result_holder["result"] = str(r.get("result", "")))
	var caught := false
	var guard := 0
	while guard < 200 and not b.finished:
		guard += 1
		if not _to_ally_turn(b):
			break
		b.enemies[0]["mon"]["hp"] = 1
		b.enemies[0]["mon"]["maxHp"] = 500
		b._enter_ball_select()
		b._throw_ball_at(0)
		if int(b.enemies[0]["mon"]["hp"]) <= 0:
			caught = true
	_check(caught, "ball victory: last enemy caught")
	_check(b.finished, "ball victory: battle finished when all enemies are caught")
	_eq_str(str(b.phase), "msg", "ball victory: victory message phase shown")
	b._advance_msg()
	_eq_str(str(result_holder["result"]), "win", "ball victory: win emitted")
	b.free()
	await get_tree().process_frame


func _test_skill_button_power() -> void:
	var b := _new_battle_fixed(3, 3, 20)
	_check(_to_ally_turn(b), "skill power: reached ally turn")
	var ally: Dictionary = b.allies[b.current_idx]
	var ids: Array = b._ally_skill_ids(ally["mon"])
	_check(not ids.is_empty(), "skill power: current ally has skills")
	for raw in ids:
		var sid := str(raw)
		var sk: Dictionary = GameData.get_skill(sid)
		var power := int(round(float(sk.get("power", 20))))
		_check(power > 0, "skill power: %s has positive power" % sid)
		var btn: Button = b._ui_root.find_child("Skill_%s" % sid, true, false)
		_check(btn != null, "skill power: button exists for %s" % sid)
		if btn == null:
			continue
		var sub: Label = btn.find_child("Sub", true, false)
		_check(sub != null, "skill power: sub label exists for %s" % sid)
		if sub == null:
			continue
		_check(sub.text.contains(BattleRules.skill_power_text(sk)), "skill power: '%s' shows actual power %d (text=%s)" % [sid, power, sub.text])
		var kind_word := "범위" if str(sk.get("kind", "single")) == "aoe" else "단일"
		if sk.has("effect"):
			kind_word = "전체" if str(sk["kind"]) == "aoe" else "동료"
		_check(sub.text.contains(kind_word), "skill power: '%s' shows kind %s" % [sid, kind_word])
		_check(sub.text.contains("READY") or sub.text.contains("턴"), "skill power: '%s' shows cooldown state" % sid)
	# 그 위력 값이 실제 피해 공식 do_side_dmg의 power 인자와 같은지
	var first_sk: Dictionary = GameData.get_skill(str(ids[0]))
	var dmg_res := BattleRules.do_side_dmg(ally["mon"], b.enemies[0]["mon"], float(first_sk.get("power", 20)), str(first_sk.get("el", "neutral")))
	_check(int(dmg_res.get("dmg", 0)) >= 2, "skill power: displayed power drives BattleRules.do_side_dmg")
	# 볼 대상 지정 중에는 스킬 발동 불가(버튼 비활성)
	GameState.bag["ball"] = 3
	b._enter_ball_select()
	var any_enabled := false
	for raw in ids:
		var btn2: Button = b._ui_root.find_child("Skill_%s" % str(raw), true, false)
		if btn2 != null and not btn2.disabled:
			any_enabled = true
	_check(not any_enabled, "skill power: skill buttons disabled during ball_select")
	b.free()
	await get_tree().process_frame


func _test_battle_layout_bounds() -> void:
	var b := _new_battle_fixed(5, 5, 12)
	var timeline: Control = b._ui_root.find_child("TurnTimeline", true, false)
	var dock: Control = b._ui_root.find_child("Dock", true, false)
	_check(timeline != null, "layout: TurnTimeline exists")
	_check(dock != null, "layout: Dock exists")
	if timeline == null or dock == null:
		b.free()
		await get_tree().process_frame
		return
	var tl_rect := timeline.get_global_rect()
	var dock_rect := dock.get_global_rect()
	print("layout: viewport=%s timeline_bottom=%.1f dock_top=%.1f" % [str(b.get_viewport_rect().size), tl_rect.end.y, dock_rect.position.y])
	_eq_int(b.allies.size(), 5, "layout: 5 allies on stage")
	_eq_int(b.enemies.size(), 5, "layout: 5 enemies on stage")
	var vp_w := b.get_viewport_rect().size.x
	var all_inside := true
	var min_margin_top := INF
	var min_margin_bottom := INF
	for side in ["ally", "enemy"]:
		var arr: Array = b.allies if side == "ally" else b.enemies
		for i in range(arr.size()):
			var u: Dictionary = arr[i]
			var v = u.get("view")
			_check(v != null and is_instance_valid(v), "layout: %s %d has a UnitView" % [side, i])
			if v == null:
				continue
			var top_y: float = v.position.y + v.footprint_top()
			var bottom_y: float = v.position.y + v.footprint_bottom()
			min_margin_top = minf(min_margin_top, top_y - tl_rect.end.y)
			min_margin_bottom = minf(min_margin_bottom, dock_rect.position.y - bottom_y)
			_check(top_y >= tl_rect.end.y + 4.0, "layout: %s %d top %.1f below timeline %.1f (+4)" % [side, i, top_y, tl_rect.end.y])
			_check(bottom_y <= dock_rect.position.y - 4.0, "layout: %s %d bottom %.1f above dock %.1f (-4)" % [side, i, bottom_y, dock_rect.position.y])
			_check(v.position.x - 28.0 >= 0.0 and v.position.x + 28.0 <= vp_w, "layout: %s %d horizontally inside viewport" % [side, i])
			if top_y < tl_rect.end.y + 4.0 or bottom_y > dock_rect.position.y - 4.0:
				all_inside = false
	_check(all_inside, "layout: all 5v5 units within safe band (top margin %.1f, bottom margin %.1f)" % [min_margin_top, min_margin_bottom])
	_check(min_margin_top >= 4.0 and min_margin_bottom >= 4.0, "layout: both top and bottom margins >= 4px")
	var ally_right := -INF
	for a in b.allies:
		ally_right = maxf(ally_right, float(a["x"]) + 28.0)
	var enemy_left := INF
	for e in b.enemies:
		enemy_left = minf(enemy_left, float(e["x"]) - 28.0)
	_check(ally_right < enemy_left, "layout: ally and enemy rows do not overlap (%.1f < %.1f)" % [ally_right, enemy_left])
	# 실제 배포 비율(640×360 논리, 16:9)에서 1~5마리 모든 슬롯이 상단 바(54) ~ 하단 도크 안에 들어오는지 경계 검증
	var vp169 := Vector2(640.0, 360.0)
	var tl_169 := 54.0
	var dock_169 := 360.0 - BattleScript.DOCK_HEIGHT
	for n in range(1, 6):
		for side in ["ally", "enemy"]:
			for i in range(n):
				var p: Vector2 = BattleScript.stage_slot_position(side, i, n, vp169)
				var top2: float = p.y + UnitViewScript.arrow_top_for(BattleScript.UNIT_HP_OFFSET_Y)
				var bot2: float = p.y + UnitViewScript.ring_bottom_for(BattleScript.UNIT_SHADOW_Y, BattleScript.UNIT_RING_RADIUS)
				_check(top2 >= tl_169 + 4.0, "layout 16:9: %s n=%d idx=%d top %.1f below timeline" % [side, n, i, top2])
				_check(bot2 <= dock_169 - 4.0, "layout 16:9: %s n=%d idx=%d bottom %.1f above dock" % [side, n, i, bot2])
				_check(p.x - 28.0 >= 0.0 and p.x + 28.0 <= vp169.x, "layout 16:9: %s n=%d idx=%d horizontally inside" % [side, n, i])
	b.free()
	await get_tree().process_frame


func _test_battle_victory() -> void:
	var b := _new_battle([1, 4, 7], [14, 14, 14])
	var result_holder := {"result": ""}
	b.battle_finished.connect(func(r: Dictionary) -> void: result_holder["result"] = str(r.get("result", "")))
	var gold_before := int(GameState.gold)
	var saw_ally_defeat_enemy := false
	var guard := 0
	while not b.finished and guard < 600:
		guard += 1
		if str(b.phase) != "combat":
			break
		if b.turn_side == "player":
			var u: Dictionary = b.allies[b.current_idx]
			var sk_id := ""
			for raw in b._ally_skill_ids(u["mon"]):
				if int(u["cds"].get(str(raw), 0)) <= 0:
					sk_id = str(raw)
					break
			_check(sk_id != "", "current ally has a ready skill on its turn")
			if sk_id == "":
				_advance_turn_direct(b)
				continue
			var living_before := 0
			for e in b.enemies:
				if int(e["mon"]["hp"]) > 0:
					living_before += 1
					e["mon"]["hp"] = 1  # 빠른 승리 유도
			_cast_skill(b, sk_id)
			var living_after := 0
			for e in b.enemies:
				if int(e["mon"]["hp"]) > 0:
					living_after += 1
			if living_after < living_before:
				saw_ally_defeat_enemy = true
			_eq_str(str(b.phase), "combat" if not b.finished else "msg", "phase valid after ally action")
		else:
			b.enemy_timer = 0.0
			b._process(0.0)
	_check(saw_ally_defeat_enemy, "ally actions defeated enemies through the AV turn loop")
	_check(b.finished, "battle finished by defeating all enemies")
	_eq_str(str(b.phase), "msg", "victory msg phase")
	b._advance_msg()
	_eq_str(str(result_holder["result"]), "win", "battle_finished win emitted")
	_check(int(GameState.gold) > gold_before, "victory grants gold")
	b.free()
	await get_tree().process_frame


func _test_battle_defeat() -> void:
	var b := _new_battle([1, 4, 7], [5, 5, 5])
	var result_holder := {"result": ""}
	b.battle_finished.connect(func(r: Dictionary) -> void: result_holder["result"] = str(r.get("result", "")))
	for a in b.allies:
		a["mon"]["hp"] = 1
		a["mon"]["def"] = 0
	for e in b.enemies:
		e["mon"]["hp"] = 9999
		e["mon"]["maxHp"] = 9999
		e["mon"]["atk"] = 500
	var guard := 0
	while not b.finished and guard < 600:
		guard += 1
		if str(b.phase) != "combat":
			break
		if b.turn_side == "player":
			_advance_turn_direct(b)
		else:
			b.enemy_timer = 0.0
			b._process(0.0)
	_check(b.finished, "battle finished when all allies fall")
	_eq_str(str(b.phase), "msg", "defeat msg phase")
	b._advance_msg()
	_eq_str(str(result_holder["result"]), "defeat", "battle_finished defeat emitted")
	var spawn: Array = GameData.get_town("gold").get("spawn", [14, 34])
	_eq_int(int(GameState.tx), int(spawn[0]), "defeat returns to gold town spawn x")
	_eq_int(int(GameState.ty), int(spawn[1]), "defeat returns to gold town spawn y")
	var all_alive := true
	for m in GameState.party:
		if int(m.get("hp", 0)) <= 0:
			all_alive = false
	_check(all_alive, "defeat heals party")
	b.free()
	await get_tree().process_frame


func _test_battle_flee() -> void:
	var b := _new_battle()
	var result_holder := {"result": ""}
	b.battle_finished.connect(func(r: Dictionary) -> void: result_holder["result"] = str(r.get("result", "")))
	b._flee()
	_check(b.finished, "flee finishes battle")
	_eq_str(str(result_holder["result"]), "flee", "battle_finished flee emitted")
	b.free()
	await get_tree().process_frame


# ---- PR #12: 포지션(role) · 진형 편성(앞열/후열) · 단일 스킬 대상 지정 ----


func _test_roles_data() -> void:
	var expected := {1: "ranged", 2: "tank", 3: "tank", 4: "ranged", 5: "support", 6: "tank",
		7: "support", 8: "ranged", 9: "support", 10: "ranged", 11: "ranged", 12: "ranged",
		13: "tank", 14: "tank", 15: "ranged", 16: "tank", 17: "ranged", 18: "tank", 19: "support",
		20: "support", 21: "ranged", 22: "ranged", 23: "ranged", 24: "support", 25: "support", 26: "ranged",
		27: "tank", 28: "tank", 29: "ranged", 30: "tank", 31: "tank", 32: "support", 33: "support",
		34: "ranged", 35: "tank", 36: "tank", 37: "support", 38: "support", 39: "tank", 40: "tank",
		41: "support", 42: "support", 43: "tank", 44: "support", 45: "support", 46: "ranged", 47: "ranged",
		48: "ranged", 49: "ranged", 50: "support"}
	var counts := {"tank": 0, "ranged": 0, "support": 0}
	_eq_int(GameData.species_count(), 50, "role: 50 species loaded")
	for sid in range(1, 51):
		var role := str(expected[sid])
		var sp: Dictionary = GameData.get_species(sid)
		_eq_str(str(sp.get("role", "")), role, "role: species %d has role %s in species.json" % [sid, role])
		_eq_str(BattleRules.get_role(sid), role, "role: get_role(%d) == %s" % [sid, role])
		_eq_str(BattleRules.get_role({"speciesId": sid}), role, "role: get_role(mon speciesId %d) == %s" % [sid, role])
		_eq_str(BattleRules.preferred_row(role), "front" if role == "tank" else "back", "role: preferred_row(%s)" % role)
		_eq_str(BattleRules.role_label(role), {"tank": "탱커", "ranged": "원딜", "support": "서포터"}[role], "role: label for %s" % role)
		counts[role] = int(counts[role]) + 1
	_eq_int(int(counts["tank"]), 16, "role: 16 tanks")
	_eq_int(int(counts["ranged"]), 18, "role: 18 ranged")
	_eq_int(int(counts["support"]), 16, "role: 16 supports")
	_eq_str(BattleRules.role_label("bogus"), "원딜", "role: unknown label falls back to 원딜")
	_eq_str(BattleRules.get_role(999), "ranged", "role: unknown species falls back to ranged")
	_eq_str(BattleRules.get_role({}), "ranged", "role: empty mon falls back to ranged")
	_eq_str(BattleRules.preferred_row("support"), "back", "role: support preferred back")
	# 진형 피해 배율: 앞열 탱커만 -12%
	_check(is_equal_approx(BattleRules.row_damage_taken_mult("front", "tank"), 0.88), "role: front tank takes 0.88x")
	_check(is_equal_approx(BattleRules.row_damage_taken_mult("front", "ranged"), 1.0), "role: front ranged takes 1.0x")
	_check(is_equal_approx(BattleRules.row_damage_taken_mult("front", "support"), 1.0), "role: front support takes 1.0x")
	_check(is_equal_approx(BattleRules.row_damage_taken_mult("back", "tank"), 1.0), "role: back tank takes 1.0x")
	_check(is_equal_approx(BattleRules.row_damage_taken_mult("back", "ranged"), 1.0), "role: back ranged takes 1.0x")
	_eq_int(BattleRules.enemy_hit_damage(100, {"mon": {"speciesId": 2}, "row": "front"}), 88, "role: enemy_hit_damage front tank 100 -> 88")
	_eq_int(BattleRules.enemy_hit_damage(100, {"mon": {"speciesId": 1}, "row": "front"}), 100, "role: enemy_hit_damage front ranged 100 -> 100")
	_eq_int(BattleRules.enemy_hit_damage(100, {"mon": {"speciesId": 5}, "row": "back"}), 100, "role: enemy_hit_damage back support 100 -> 100")
	_eq_int(BattleRules.enemy_hit_damage(1, {"mon": {"speciesId": 2}, "row": "front"}), 1, "role: enemy_hit_damage never below 1")


func _test_formation_slot_geometry() -> void:
	_eq_int(BattleRules.FORMATION_SLOT_COUNT, 5, "formation: 5 slots")
	_eq_int(BattleRules.FRONT_SLOT_COUNT, 2, "formation: 2 front slots")
	for slot in range(5):
		var want := "front" if slot < 2 else "back"
		_eq_str(BattleRules.slot_row(slot), want, "formation: slot %d row %s" % [slot, want])
	_check(BattleRules.slot_matches_role(0, "tank") and BattleRules.slot_matches_role(1, "tank"), "formation: tank matches front slots")
	_check(not BattleRules.slot_matches_role(2, "tank"), "formation: tank does not match back slot")
	_check(BattleRules.slot_matches_role(2, "ranged") and BattleRules.slot_matches_role(4, "support"), "formation: ranged/support match back slots")
	_check(not BattleRules.slot_matches_role(0, "ranged"), "formation: ranged does not match front slot")
	for slot in range(5):
		var a := BattleRules.formation_slot_lp("ally", slot)
		var e := BattleRules.formation_slot_lp("enemy", slot)
		_check(is_equal_approx(a.x + e.x, 160.0) and is_equal_approx(a.y, e.y), "formation: enemy slot %d mirrors ally x" % slot)
	# 아군 앞열은 후열보다 적 쪽(오른쪽), 적군 앞열은 아군 쪽(왼쪽)
	_check(BattleRules.formation_slot_lp("ally", 0).x > BattleRules.formation_slot_lp("ally", 2).x, "formation: ally front x > back x")
	_check(BattleRules.formation_slot_lp("enemy", 0).x < BattleRules.formation_slot_lp("enemy", 2).x, "formation: enemy front x < back x")


func _make_weight_unit(role_sid: int, row: String, hp: int = 100) -> Dictionary:
	return {"mon": {"speciesId": role_sid, "hp": hp, "maxHp": maxi(1, hp)}, "row": row}


func _test_enemy_target_weights() -> void:
	var tank := _make_weight_unit(2, "front")
	var front_ranged := _make_weight_unit(1, "front")
	var back_ranged := _make_weight_unit(4, "back")
	var back_support := _make_weight_unit(5, "back")
	_check(is_equal_approx(BattleRules.enemy_target_weight(tank), 2.0), "target: front tank weight 2.0")
	_check(is_equal_approx(BattleRules.enemy_target_weight(front_ranged), 1.5), "target: front non-tank weight 1.5")
	_check(is_equal_approx(BattleRules.enemy_target_weight(back_ranged), 1.0), "target: back ranged weight 1.0")
	_check(is_equal_approx(BattleRules.enemy_target_weight(back_support), 1.0), "target: back support weight 1.0")
	var no_row := {"mon": {"speciesId": 2, "hp": 10}}
	_check(is_equal_approx(BattleRules.enemy_target_weight(no_row), 2.0), "target: missing row uses preferred row (tank front)")
	# 총 가중치 5.5: tank [0,2) / front_ranged [2,3.5) / back_ranged [3.5,4.5) / back_support [4.5,5.5)
	var units := [tank, front_ranged, back_ranged, back_support]
	_eq_int(BattleRules.pick_enemy_target_idx(units, 0.0), 0, "target: roll 0.0 -> front tank")
	_eq_int(BattleRules.pick_enemy_target_idx(units, 0.35), 0, "target: roll 0.35 -> front tank")
	_eq_int(BattleRules.pick_enemy_target_idx(units, 0.363), 0, "target: tank share 36.4% includes 0.363")
	_eq_int(BattleRules.pick_enemy_target_idx(units, 0.37), 1, "target: roll 0.37 -> front non-tank")
	_eq_int(BattleRules.pick_enemy_target_idx(units, 0.70), 2, "target: roll 0.70 -> back ranged")
	_eq_int(BattleRules.pick_enemy_target_idx(units, 0.99), 3, "target: roll 0.99 -> back support")
	# 사망자 제외
	tank["mon"]["hp"] = 0
	_eq_int(BattleRules.pick_enemy_target_idx(units, 0.0), 1, "target: dead front tank excluded -> front non-tank")
	for u in units:
		u["mon"]["hp"] = 0
	_eq_int(BattleRules.pick_enemy_target_idx(units, 0.5), -1, "target: all dead -> -1")
	_eq_int(BattleRules.pick_enemy_target_idx([], 0.5), -1, "target: empty -> -1")


func _collect_label_texts(root: Node) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label:
			parts.append((n as Label).text)
		if n is Button:
			parts.append((n as Button).text)
		for c in n.get_children():
			stack.append(c)
	return "\n".join(parts)


func _new_deploy_battle(species_ids: Array, level: int = 12) -> Control:
	## 씬을 add_child 하는 순간 _ready → _start_wild_battle 로 deploy + 자동 편성이 끝난 상태.
	GameState.new_game()
	for sid in species_ids:
		GameState.add_mon(BattleRules.make_mon(int(sid), level))
	var b = BattleScene.instantiate()
	b.zone = "금빛마을"
	get_tree().root.add_child(b)
	return b


func _test_deploy_formation() -> void:
	# 탱커 2 + 원딜 2 + 서포터 1 자동 배치
	var b := _new_deploy_battle([2, 1, 5, 3, 8], 12)
	_eq_str(str(b.phase), "deploy", "deploy: starts in deploy phase")
	_eq_int(b._filled_slot_count(), 5, "deploy: auto fills 5 slots")
	_eq_int(b.formation_slots[0], 0, "deploy: auto tank #1 -> front slot 0")
	_eq_int(b.formation_slots[1], 3, "deploy: auto tank #2 -> front slot 1")
	_eq_int(b.formation_slots[2], 1, "deploy: auto ranged -> back slot 0")
	_eq_int(b.formation_slots[3], 2, "deploy: auto support -> back slot 1")
	_eq_int(b.formation_slots[4], 4, "deploy: auto ranged #2 -> back slot 2")
	_eq_int(b.picked_idxs.size(), 5, "deploy: picked_idxs synced to 5")
	for slot in range(5):
		var p_idx: int = b.formation_slots[slot]
		var role := BattleRules.get_role(GameState.party[p_idx])
		_check(BattleRules.slot_matches_role(slot, role), "deploy: auto slot %d matches role %s" % [slot, role])
	# UI: 포메이션 박스/슬롯/역할 배지/포지션 일치 문구
	_check(b._ui_root.find_child("FormationBox", true, false) != null, "deploy UI: FormationBox exists")
	_check(b._ui_root.find_child("FrontSlotRow", true, false) != null, "deploy UI: front slot row exists")
	_check(b._ui_root.find_child("BackSlotRow", true, false) != null, "deploy UI: back slot row exists")
	for slot in range(5):
		_check(b._ui_root.find_child("FormationSlot%d" % slot, true, false) != null, "deploy UI: FormationSlot%d exists" % slot)
	var texts := _collect_label_texts(b._ui_root)
	for word in ["탱커", "원딜", "서포터", "포지션 일치", "앞열", "후열"]:
		_check(texts.contains(word), "deploy UI: contains label '%s'" % word)
	# 슬롯 탭 = 빼기
	b._on_formation_slot_pressed(0)
	_eq_int(b.formation_slots[0], -1, "deploy: tapping front slot removes its mon")
	_eq_int(b._filled_slot_count(), 4, "deploy: filled count 4 after removal")
	_check(not b.picked_idxs.has(0), "deploy: removed mon out of picked_idxs")
	# 보유 카드 탭 = 추천 진형에 다시 넣기
	b._toggle_pick(0)
	_eq_int(b.formation_slots[0], 0, "deploy: roster tap re-places tank into front slot 0")
	_eq_int(b._filled_slot_count(), 5, "deploy: filled count back to 5")
	b._toggle_pick(0)
	_eq_int(b.formation_slots[0], -1, "deploy: roster tap on placed mon toggles it off")
	b._toggle_pick(0)
	_eq_int(b.formation_slots[0], 0, "deploy: roster tap places it again")
	# 전투 진입: 진형(앞열/후열)이 ally에 반영되고 앞열이 적 쪽(오른쪽)
	b._begin_combat_phase()
	_eq_str(str(b.phase), "combat", "deploy: enters combat with mixed party")
	_eq_int(b.allies.size(), 5, "deploy: 5 allies on stage")
	var front_x := -INF
	var back_x := INF
	var front_count := 0
	for a in b.allies:
		_check(a.has("row") and a.has("role"), "deploy: ally has row/role fields")
		if str(a["row"]) == "front":
			front_count += 1
			front_x = maxf(front_x, float(a["x"]))
			_eq_str(BattleRules.get_role(a["mon"]), "tank", "deploy: front row ally is tank")
		else:
			back_x = minf(back_x, float(a["x"]))
			_check(BattleRules.get_role(a["mon"]) != "tank", "deploy: back row ally is non-tank")
	_eq_int(front_count, 2, "deploy: 2 allies in front row")
	_check(front_x > back_x, "deploy: ally front row is closer to enemies (right of back row)")
	# Y좌표 기준 z_index 정렬(아래 유닛이 앞에 그려짐)
	var zsorted := true
	for i in range(b.allies.size()):
		for j in range(b.allies.size()):
			if i == j:
				continue
			var ya := float(b.allies[i]["y"])
			var yb := float(b.allies[j]["y"])
			if ya < yb - 0.01 and int(b.allies[i]["view"].z_index) >= int(b.allies[j]["view"].z_index):
				zsorted = false
	_check(zsorted, "deploy: z_index sorted by y (lower draws in front)")
	b.free()
	await get_tree().process_frame

	# 탱커 없는 전원 원딜 5마리 — 그래도 5마리 전원 출전 가능(막힘 없음), 불일치는 주의 표시
	var b2 := _new_deploy_battle([1, 4, 8, 10, 11], 12)
	_eq_int(b2._filled_slot_count(), 5, "deploy no-tank: all 5 ranged placed anyway")
	_check(b2.formation_slots[0] >= 0 and b2.formation_slots[1] >= 0, "deploy no-tank: overflow ranged fill front slots")
	for slot in [0, 1]:
		var p_idx2: int = b2.formation_slots[slot]
		_check(not BattleRules.slot_matches_role(slot, BattleRules.get_role(GameState.party[p_idx2])), "deploy no-tank: front slot flagged mismatch")
	var texts2 := _collect_label_texts(b2._ui_root)
	_check(texts2.contains("추천:후열"), "deploy no-tank: mismatch warning label shown")
	b2._begin_combat_phase()
	_eq_str(str(b2.phase), "combat", "deploy no-tank: combat entry not blocked")
	_eq_int(b2.allies.size(), 5, "deploy no-tank: 5 allies entered")
	b2.free()
	await get_tree().process_frame

	# 탱커 없는 3마리 → 후열에만 배치, 빈 앞열
	var b3 := _new_deploy_battle([4, 7, 5], 12)
	_eq_int(b3._filled_slot_count(), 3, "deploy small no-tank: 3 placed")
	_check(b3.formation_slots[0] == -1 and b3.formation_slots[1] == -1, "deploy small no-tank: front slots stay empty")
	b3._begin_combat_phase()
	_eq_int(b3.allies.size(), 3, "deploy small no-tank: 3 allies entered")
	var all_back := true
	for a in b3.allies:
		if str(a.get("row", "")) != "back":
			all_back = false
	_check(all_back, "deploy small no-tank: all allies placed in back row")
	_check(BattleRules.pick_enemy_target_idx(b3.allies, 0.0) >= 0, "deploy small no-tank: enemy still has a target")
	b3.free()
	await get_tree().process_frame

	# 모두 빼면 빈 편성은 차단(토스트), 다른 조합은 막히지 않음
	var b4 := _new_deploy_battle([2, 1], 12)
	for slot in range(5):
		b4._on_formation_slot_pressed(slot)
	_eq_int(b4._filled_slot_count(), 0, "deploy empty: all slots cleared")
	b4._begin_combat_phase()
	_eq_str(str(b4.phase), "deploy", "deploy empty: combat not started with empty formation")
	b4.free()
	await get_tree().process_frame


func _first_skill_of_kind(mon: Dictionary, want_kind: String) -> String:
	## want_kind 스킬 중 쿨타임이 가장 긴 것(>=1 우선)을 고른다 — 쿨타임 소모 검증용.
	var ids: Array = mon.get("single", []) if want_kind == "single" else mon.get("aoe", [])
	var fallback := ""
	for raw in ids:
		var sid := str(raw)
		var sk: Dictionary = GameData.get_skill(sid)
		if str(sk.get("kind", "single")) != want_kind:
			continue
		if fallback == "":
			fallback = sid
		if BattleRules.skill_cooldown_for(sk) >= 1:
			return sid
	return fallback


func _test_skill_target_mode() -> void:
	var b := _new_battle_fixed(3, 3, 15)
	for e in b.enemies:
		e["mon"]["hp"] = 900
		e["mon"]["maxHp"] = 900
	for a in b.allies:
		a["mon"]["hp"] = 900
		a["mon"]["maxHp"] = 900
	_force_equal_speed(b)
	_check(_to_ally_turn(b), "skill target: reached ally turn")
	var u: Dictionary = b.allies[b.current_idx]
	var single_id := _first_skill_of_kind(u["mon"], "single")
	_check(single_id != "", "skill target: current ally has a single skill")
	var sk: Dictionary = GameData.get_skill(single_id)
	var sk_name := str(sk.get("name", single_id))
	var expected_cd := BattleRules.skill_cooldown_for(sk)
	_check(expected_cd >= 1, "skill target: chosen single skill has cooldown >= 1 (%s cd %d)" % [single_id, expected_cd])
	var actor_uid := str(b.current_unit["mon"].get("uid", ""))
	var av_before := {}
	for x in b._all_units():
		av_before[_unit_key(x)] = float(x["av"])
	var hp_before: Array[int] = []
	for e in b.enemies:
		hp_before.append(int(e["mon"]["hp"]))
	# 단일 스킬 버튼 클릭 → 대상 지정 진입(무소모)
	b._on_skill_button_pressed(single_id)
	_eq_str(str(b.phase), "skill_target", "skill target: single skill enters skill_target with 3 living enemies")
	_eq_str(b.skill_target_skill_id, single_id, "skill target: remembers selected skill")
	_check(b._ui_root.find_child("SkillTargetBanner", true, false) != null, "skill target: banner shown")
	var guide: Label = b._ui_root.find_child("SkillTargetGuide", true, false)
	_check(guide != null and guide.text.contains("「%s」 대상 선택" % sk_name), "skill target: banner text shows 「스킬명」 대상 선택 (got %s)" % (guide.text if guide != null else "<null>"))
	_check(b._ui_root.find_child("SkillCancelButton", true, false) != null, "skill target: cancel button shown")
	var all_targetable := true
	for e in b.enemies:
		var ev = e.get("view")
		if ev == null or not ev.targetable:
			all_targetable = false
	_check(all_targetable, "skill target: all living enemies get targetable highlight")
	var ally_targetable := false
	for a in b.allies:
		if a.get("view") != null and a["view"].targetable:
			ally_targetable = true
	_check(not ally_targetable, "skill target: allies are not targetable")
	_eq_int(int(u["cds"].get(single_id, -1)), 0, "skill target: entering does not consume cooldown")
	_check(str(b.current_unit["mon"].get("uid", "")) == actor_uid, "skill target: entering keeps current actor")
	var av_same := true
	for x in b._all_units():
		if not is_equal_approx(float(x["av"]), float(av_before[_unit_key(x)])):
			av_same = false
	_check(av_same, "skill target: entering does not advance AV")
	var hp_same := true
	for i in range(b.enemies.size()):
		if int(b.enemies[i]["mon"]["hp"]) != hp_before[i]:
			hp_same = false
	_check(hp_same, "skill target: entering deals no damage")
	# 취소 버튼 → 무소모 combat 복귀
	var cancel_btn: Button = b._ui_root.find_child("SkillCancelButton", true, false)
	if cancel_btn != null:
		cancel_btn.emit_signal("pressed")
	_eq_str(str(b.phase), "combat", "skill target: cancel button returns to combat")
	_eq_str(b.skill_target_skill_id, "", "skill target: cancel clears selected skill")
	_check(str(b.current_unit["mon"].get("uid", "")) == actor_uid, "skill target: cancel keeps actor")
	_eq_int(int(u["cds"].get(single_id, -1)), 0, "skill target: cancel does not consume cooldown")
	var any_targetable := false
	for e in b.enemies:
		if e.get("view") != null and e["view"].targetable:
			any_targetable = true
	_check(not any_targetable, "skill target: cancel clears targetable highlight")
	# 같은 스킬 재탭 → 취소
	b._on_skill_button_pressed(single_id)
	_eq_str(str(b.phase), "skill_target", "skill target: re-enter skill_target")
	b._on_skill_button_pressed(single_id)
	_eq_str(str(b.phase), "combat", "skill target: same skill button re-tap cancels")
	_eq_int(int(u["cds"].get(single_id, -1)), 0, "skill target: re-tap cancel does not consume cooldown")
	# ESC → 취소
	b._on_skill_button_pressed(single_id)
	_eq_str(str(b.phase), "skill_target", "skill target: enter again for ESC")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	b._unhandled_input(esc)
	_eq_str(str(b.phase), "combat", "skill target: ESC cancels target select")
	_eq_int(int(u["cds"].get(single_id, -1)), 0, "skill target: ESC cancel does not consume cooldown")
	# ball_select ↔ skill_target 전환
	GameState.bag["ball"] = 5
	b._on_skill_button_pressed(single_id)
	_eq_str(str(b.phase), "skill_target", "skill target: enter before ball switch")
	b._on_ball_button_pressed()
	_eq_str(str(b.phase), "ball_select", "skill target: ball button switches skill_target -> ball_select")
	_eq_str(b.skill_target_skill_id, "", "skill target: switching to ball clears selected skill")
	_check(b._ui_root.find_child("BallSelectBanner", true, false) != null, "skill target: ball banner shown after switch")
	var any_skill_enabled := false
	for raw in b._ally_skill_ids(u["mon"]):
		var btn: Button = b._ui_root.find_child("Skill_%s" % str(raw), true, false)
		if btn != null and not btn.disabled:
			any_skill_enabled = true
	_check(not any_skill_enabled, "skill target: skill buttons disabled during ball_select")
	b._on_ball_button_pressed()
	_eq_str(str(b.phase), "combat", "skill target: ball button cancels ball_select back to combat")
	# 지정한 적 1마리에게 발동: 탭 히트 테스트 + 피해는 그 적만 + 쿨타임/턴 소모
	b._on_skill_button_pressed(single_id)
	_eq_str(str(b.phase), "skill_target", "skill target: enter before target tap")
	var target_idx := 1
	var tapped := Vector2(float(b.enemies[target_idx]["x"]), float(b.enemies[target_idx]["y"]) - 10.0)
	_eq_int(b._enemy_at_point(tapped), target_idx, "skill target: tap hit-test picks enemy 1")
	var gauge_before := float(b.party_gauge)
	b._target_skill_at(target_idx)
	_eq_str(str(b.phase), "combat", "skill target: after hit returns to combat")
	_eq_int(b.skill_target_idx, target_idx, "skill target: targeted enemy recorded")
	_check(int(b.enemies[target_idx]["mon"]["hp"]) < hp_before[target_idx], "skill target: chosen enemy takes damage")
	for i in range(b.enemies.size()):
		if i != target_idx:
			_eq_int(int(b.enemies[i]["mon"]["hp"]), hp_before[i], "skill target: non-targeted enemy %d untouched" % i)
	_eq_int(int(u["cds"].get(single_id, -1)), expected_cd, "skill target: cooldown set after hit")
	_check(str(b.current_unit["mon"].get("uid", "")) != actor_uid, "skill target: current ally turn consumed -> next actor differs")
	_check(b.party_gauge > gauge_before, "skill target: party gauge gained for single skill")
	b.free()
	await get_tree().process_frame


func _test_single_skill_last_enemy_immediate() -> void:
	var b := _new_battle_fixed(2, 1, 15)
	GameState.bag["ball"] = 0
	var e0: Dictionary = b.enemies[0]
	e0["mon"]["hp"] = 900
	e0["mon"]["maxHp"] = 900
	for a in b.allies:
		a["mon"]["hp"] = 900
		a["mon"]["maxHp"] = 900
	_force_equal_speed(b)
	_check(_to_ally_turn(b), "single immediate: reached ally turn")
	var u: Dictionary = b.allies[b.current_idx]
	var single_id := _first_skill_of_kind(u["mon"], "single")
	var sk: Dictionary = GameData.get_skill(single_id)
	var actor_uid := str(b.current_unit["mon"].get("uid", ""))
	var hp_before := int(e0["mon"]["hp"])
	b._on_skill_button_pressed(single_id)
	_check(str(b.phase) != "skill_target", "single immediate: 1 living enemy skips skill_target")
	_eq_str(b.skill_target_skill_id, "", "single immediate: no pending skill")
	_check(int(e0["mon"]["hp"]) < hp_before, "single immediate: single skill hit the only enemy immediately")
	_eq_int(int(u["cds"].get(single_id, -1)), BattleRules.skill_cooldown_for(sk), "single immediate: cooldown consumed")
	_check(str(b.current_unit["mon"].get("uid", "")) != actor_uid, "single immediate: turn consumed")
	b.free()
	await get_tree().process_frame


func _test_aoe_skill_immediate() -> void:
	var b := _new_battle_fixed(3, 3, 15)
	for e in b.enemies:
		e["mon"]["hp"] = 900
		e["mon"]["maxHp"] = 900
	for a in b.allies:
		a["mon"]["hp"] = 900
		a["mon"]["maxHp"] = 900
	_force_equal_speed(b)
	_check(_to_ally_turn(b), "aoe: reached ally turn")
	var u: Dictionary = b.allies[b.current_idx]
	var aoe_id := _first_skill_of_kind(u["mon"], "aoe")
	_check(aoe_id != "", "aoe: current ally has an aoe skill")
	var actor_uid := str(b.current_unit["mon"].get("uid", ""))
	var hp_before: Array[int] = []
	for e in b.enemies:
		hp_before.append(int(e["mon"]["hp"]))
	b._on_skill_button_pressed(aoe_id)
	_check(str(b.phase) != "skill_target", "aoe: no target select phase")
	for i in range(b.enemies.size()):
		_check(int(b.enemies[i]["mon"]["hp"]) < hp_before[i], "aoe: enemy %d damaged immediately" % i)
	_eq_int(int(u["cds"].get(aoe_id, -1)), BattleRules.skill_cooldown_for(GameData.get_skill(aoe_id)), "aoe: cooldown consumed")
	_check(str(b.current_unit["mon"].get("uid", "")) != actor_uid, "aoe: turn consumed")
	b.free()
	await get_tree().process_frame


func _test_world_manual_defense_entry() -> void:
	## 자동 습격(타운 디펜스) 진입 OFF — 플레이어가 직접 「습격 방어 시작」을 누를 때만 defense_requested 발동.
	GameState.new_game()
	GameState.add_mon(BattleRules.make_mon(1, 5))
	GameState.claim_base("gold")
	WorldScript.reset_world_session()
	var w = WorldPacked.instantiate()
	var events: Array = []
	w.defense_requested.connect(func(tid: String) -> void: events.append(tid))
	get_tree().root.add_child(w)
	await get_tree().process_frame

	# 1) 거점 보유 상태에서 긴 시간이 지나도 자동 발동 없음(직접 호출 + _process 경유)
	w._update_raid_timer(120.0)
	await get_tree().process_frame
	_eq_int(events.size(), 0, "world: _update_raid_timer(120) does not emit defense_requested")
	_check(not w._leaving, "world: auto raid timer keeps world active")
	WorldScript.set_raid_countdown_for_next_world(0.01)
	await get_tree().create_timer(0.2).timeout
	_eq_int(events.size(), 0, "world: countdown expiry in _process does not emit defense_requested")
	_check(not w._leaving, "world: countdown expiry leaves world active")

	# 2) 거점 코어 첫 활성화 — 대화만 띄우고 대화가 끝나도 방어 씬으로 강제 진입하지 않음
	var unclaimed_id := ""
	for tid in GameData.towns.keys():
		var sid := str(tid)
		if not bool(GameState.bases.get(sid, false)):
			unclaimed_id = sid
			break
	_check(unclaimed_id != "", "world: found unclaimed town for first-activation test")
	if unclaimed_id != "":
		w._open_base_dialog(unclaimed_id)
		_check(bool(GameState.bases.get(unclaimed_id, false)), "world: first activation claims the base")
		_check(w._dialog_open, "world: first activation shows guidance dialog")
		var guard := 0
		while w._dialog_open and guard < 10:
			w._advance_dialog()
			guard += 1
		_check(not w._dialog_open, "world: guidance dialog closes normally")
		_eq_int(events.size(), 0, "world: closing first-activation dialog does not emit defense_requested")
		_check(not w._leaving, "world: first activation does not force-enter defense")

	# 3) 패널의 「습격 방어 시작」 직접 진입 — defense_requested(town_id) 정상 발동
	w._start_defense_from_panel("gold")
	_eq_int(events.size(), 1, "world: _start_defense_from_panel emits once")
	if events.size() >= 1:
		_eq_str(str(events[0]), "gold", "world: manual entry emits defense_requested(gold)")
	_check(w._leaving, "world: manual entry leaves world for defense")
	w.free()
	await get_tree().process_frame


func _new_battle_party(species_ids: Array, n_enemies: int, level: int = 12) -> Control:
	## 지정한 종족 구성으로 아군을, n_enemies 마리 적으로 고정한 전투를 만든다.
	GameState.new_game()
	for raw_sid in species_ids:
		GameState.add_mon(BattleRules.make_mon(int(raw_sid), level))
	var b = BattleScene.instantiate()
	b.zone = "금빛마을"
	get_tree().root.add_child(b)
	for e in b.enemies:
		var old = e.get("view")
		if old != null and is_instance_valid(old):
			old.queue_free()
	b.enemies.clear()
	for i in range(n_enemies):
		var em := BattleRules.make_mon(4 + (i % 4), level)
		var pos: Vector2 = b._stage_pos("enemy", i, n_enemies, i)
		b.enemies.append({"mon": em, "x": pos.x, "y": pos.y, "view": null, "side": "enemy", "idx": i, "av": 0.0, "tie_roll": 0.0})
	b._spawn_enemy_views(n_enemies)
	b._begin_combat_phase()
	return b


func _force_enemy_turn(b: Control, enemy_idx: int = 0) -> void:
	## 표적·피해 배율만 검증하도록 적 스킬을 쿨타임 없는 단일기(몸통박치기)로 고정한다.
	b.enemies[enemy_idx]["mon"]["single"] = ["tackle"]
	b.enemies[enemy_idx]["mon"]["aoe"] = []
	b.phase = "combat"
	b.finished = false
	b.current_side = "enemy"
	b.current_idx = enemy_idx
	b.current_unit = b.enemies[enemy_idx]
	b.turn_side = "enemy"
	b.enemy_timer = 0.0
	b._shake = 0.0


func _seed_first_roll(b: Control, low: float, high: float) -> float:
	## 첫 randf()가 [low, high)에 드는 시드를 찾아 b.enemy_target_rng에 심는다(같은 값이 다음에 다시 나옴).
	for s in range(1, 600):
		var rng := RandomNumberGenerator.new()
		rng.seed = s
		var r := rng.randf()
		if r >= low and r < high:
			rng.seed = s
			b.enemy_target_rng = rng
			return r
	return -1.0


func _test_enemy_ai_targets_front_tank() -> void:
	# 앞열 탱커 1 + 후열 원딜 2 → 가중치 2.0 / 1.0 / 1.0 (탱커가 표적이 될 확률 50%)
	var b := _new_battle_party([2, 1, 4], 1, 12)
	_eq_int(b.allies.size(), 3, "enemy ai: 3 allies entered")
	_eq_str(str(b.allies[0]["row"]), "front", "enemy ai: tank is in front row")
	_eq_str(str(b.allies[1]["row"]), "back", "enemy ai: ally 1 in back row")
	_eq_str(str(b.allies[2]["row"]), "back", "enemy ai: ally 2 in back row")
	for a in b.allies:
		a["mon"]["hp"] = 999
		a["mon"]["maxHp"] = 999
	# roll 0.40 (< 0.5) → 앞열 탱커
	var r1 := _seed_first_roll(b, 0.10, 0.45)
	_check(r1 >= 0.10 and r1 < 0.45, "enemy ai: found deterministc roll for tank (roll=%.3f)" % r1)
	var hp0: Array[int] = [999, 999, 999]
	_force_enemy_turn(b)
	b._process(0.0)
	_check(int(b.allies[0]["mon"]["hp"]) < hp0[0], "enemy ai: low roll (%.3f) hits front tank" % r1)
	_eq_int(int(b.allies[1]["mon"]["hp"]), hp0[1], "enemy ai: back ally 1 untouched on tank hit")
	_eq_int(int(b.allies[2]["mon"]["hp"]), hp0[2], "enemy ai: back ally 2 untouched on tank hit")
	# roll 0.60 (≥ 0.5, < 0.75) → 후열 ally 1
	var r2 := _seed_first_roll(b, 0.55, 0.70)
	_check(r2 >= 0.55 and r2 < 0.70, "enemy ai: found deterministic roll for back ally (roll=%.3f)" % r2)
	var tank_hp := int(b.allies[0]["mon"]["hp"])
	var back2_hp := int(b.allies[2]["mon"]["hp"])
	_force_enemy_turn(b)
	b._process(0.0)
	_eq_int(int(b.allies[0]["mon"]["hp"]), tank_hp, "enemy ai: back-target roll (%.3f) leaves front tank untouched" % r2)
	_check(int(b.allies[1]["mon"]["hp"]) < hp0[1], "enemy ai: arbitrary roll (%.3f) hits back ally 1" % r2)
	_eq_int(int(b.allies[2]["mon"]["hp"]), back2_hp, "enemy ai: back ally 2 still untouched")
	b.free()
	await get_tree().process_frame

	# 앞열 탱커가 받는 피해 -12% (전투 경로에서 실제 적용 확인 — 같은 시드로 do_side_dmg 재현)
	var bt := _new_battle_party([2], 1, 12)
	var at: Dictionary = bt.allies[0]
	at["mon"]["hp"] = 500
	at["mon"]["maxHp"] = 500
	_force_enemy_turn(bt)
	var rng_t := RandomNumberGenerator.new()
	rng_t.seed = 7
	bt.enemy_target_rng = rng_t
	var et: Dictionary = bt.enemies[0]
	seed(4242)
	var raw_t := BattleRules.do_side_dmg(et["mon"], at["mon"], float(GameData.get_skill("tackle")["power"]) * BattleScript.ENEMY_SKILL_POWER_MULT, "neutral")
	var expect_t := BattleRules.enemy_hit_damage(int(raw_t["dmg"]), at)
	_eq_int(expect_t, int(round(float(raw_t["dmg"]) * 0.88)), "enemy ai: front tank mitigation is raw*0.88")
	seed(4242)
	bt._process(0.0)
	_eq_int(500 - int(at["mon"]["hp"]), expect_t, "enemy ai: battle applied -12% mitigation to front tank")
	bt.free()
	await get_tree().process_frame

	# 후열 원딜은 배율 1.0 (같은 raw 피해)
	var bb := _new_battle_party([1], 1, 12)
	var ab: Dictionary = bb.allies[0]
	ab["mon"]["hp"] = 500
	ab["mon"]["maxHp"] = 500
	_eq_str(str(ab["row"]), "back", "enemy ai: ranged ally is in back row")
	_force_enemy_turn(bb)
	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 7
	bb.enemy_target_rng = rng_b
	var eb: Dictionary = bb.enemies[0]
	seed(4242)
	var raw_b := BattleRules.do_side_dmg(eb["mon"], ab["mon"], float(GameData.get_skill("tackle")["power"]) * BattleScript.ENEMY_SKILL_POWER_MULT, "neutral")
	seed(4242)
	bb._process(0.0)
	_eq_int(500 - int(ab["mon"]["hp"]), int(raw_b["dmg"]), "enemy ai: back ranged ally takes full raw damage")
	bb.free()
	await get_tree().process_frame


func _test_formation_layout_bounds(vp: Vector2) -> void:
	## PC(640×360)와 폰(640×300)에서 5슬롯 진형(앞열 2 + 후열 3) 전원의 실루엣이 안전 영역 안에 들어온다.
	var safe_bottom := vp.y - BattleScript.STAGE_DOCK_GAP
	for side in ["ally", "enemy"]:
		var positions: Array = []
		for slot in range(5):
			positions.append(BattleScript.stage_slot_position(side, slot, 5, vp, slot))
		for slot in range(5):
			var p: Vector2 = positions[slot]
			var top: float = p.y + UnitViewScript.arrow_top_for(BattleScript.UNIT_HP_OFFSET_Y)
			var bot: float = p.y + UnitViewScript.ring_bottom_for(BattleScript.UNIT_SHADOW_Y, BattleScript.UNIT_RING_RADIUS)
			_check(top >= BattleScript.STAGE_SAFE_TOP - 0.01, "formation layout: %s slot %d top %.1f >= safe top %.1f" % [side, slot, top, BattleScript.STAGE_SAFE_TOP])
			_check(bot <= safe_bottom + 0.01, "formation layout: %s slot %d bottom %.1f <= safe bottom %.1f" % [side, slot, bot, safe_bottom])
			_check(p.x - 28.0 >= 0.0 and p.x + 28.0 <= vp.x, "formation layout: %s slot %d horizontally inside 640" % [side, slot])
		# 앞열이 적 쪽에 더 가깝다
		var max_back_x := -INF
		var min_front_x := INF
		for slot in [2, 3, 4]:
			max_back_x = maxf(max_back_x, (positions[slot] as Vector2).x)
		for slot in [0, 1]:
			min_front_x = minf(min_front_x, (positions[slot] as Vector2).x)
		if side == "ally":
			_check(min_front_x > max_back_x, "formation layout: ally front row (x %.1f) is right of back row (x %.1f)" % [min_front_x, max_back_x])
		else:
			_check(min_front_x < max_back_x, "formation layout: enemy front row (x %.1f) is left of back row (x %.1f)" % [min_front_x, max_back_x])
		# 유닛의 머리 위 영역(HP바 + 턴/타깃 화살표: x±11.5, y-56.5~-30.5)이 같은 진영 다른 유닛의 실루엣
		# (현재 턴 1.08배 포함 x±26.1, y-25.0~+27.3)과 겹치지 않고, 실루엣끼리도 겹치지 않는다.
		var no_overlap := true
		var no_body_overlap := true
		for i in range(5):
			for j in range(5):
				if i == j:
					continue
				var pi: Vector2 = positions[i]
				var pj: Vector2 = positions[j]
				var art_l := pj.x - 26.1
				var art_r := pj.x + 26.1
				var art_t := pj.y - 25.0
				var art_b := pj.y + 27.3
				# 머리 위 영역(HP바 + 화살표)
				var head_l := pi.x - 11.5
				var head_r := pi.x + 11.5
				var head_t := pi.y - 56.5
				var head_b := pi.y - 30.5
				if head_l < art_r and head_r > art_l and head_t < art_b and head_b > art_t:
					no_overlap = false
					_check(false, "formation layout: %s HP bar/arrow of slot %d overlaps art of slot %d" % [side, i, j])
				var my_l := pi.x - 26.1
				var my_r := pi.x + 26.1
				var my_t := pi.y - 25.0
				var my_b := pi.y + 27.3
				if my_l < art_r and my_r > art_l and my_t < art_b and my_b > art_t:
					no_body_overlap = false
					_check(false, "formation layout: %s sprite of slot %d overlaps sprite of slot %d" % [side, i, j])
		_check(no_overlap, "formation layout: %s HP bars/arrows do not overlap other units' art" % side)
		_check(no_body_overlap, "formation layout: %s unit sprites do not overlap each other" % side)
	# 아군 앞열 최우측과 적군 앞열 최좌측 사이 간격
	var ally_front_right := BattleScript.stage_slot_position("ally", 1, 5, vp, 1).x + 26.1
	var enemy_front_left := BattleScript.stage_slot_position("enemy", 1, 5, vp, 1).x - 26.1
	_check(ally_front_right < enemy_front_left, "formation layout: ally front (%.1f) and enemy front (%.1f) do not overlap" % [ally_front_right, enemy_front_left])


# ---- PR #16: 2층 VFX(9속성 × 5모양) · 3층 트윈 모션 4패턴 · 타격감 ----

func _test_vfx_presets_data() -> void:
	var vp: Dictionary = GameData.vfx_presets
	_check(not vp.is_empty(), "vfx_presets: loaded into GameData")
	var shapes: Dictionary = vp.get("shapes", {})
	_eq_int(shapes.size(), 5, "vfx_presets: 5 shapes")
	for sh in ["bolt", "strike", "burst", "wave", "field"]:
		_check(shapes.has(sh), "vfx_presets: shape %s exists" % sh)
		var s: Dictionary = shapes.get(sh, {})
		_check(s.has("target") and s.has("life") and s.has("defense_life"), "vfx_presets: %s meta keys" % sh)
		_check(float(s.get("life", 0.0)) > 0.0 and float(s.get("defense_life", 0.0)) > 0.0, "vfx_presets: %s life > 0" % sh)
		_check((s.get("layers", []) as Array).size() >= 2, "vfx_presets: %s layers >= 2" % sh)
		_eq_str(str(s.get("target", "")), "single" if (sh == "bolt" or sh == "strike") else "all", "vfx_presets: %s target" % sh)
	_eq_str(str(vp.get("fallback_shape", "")), "bolt", "vfx_presets: fallback_shape bolt")
	var els: Dictionary = vp.get("elements", {})
	var el_doc: Dictionary = GameData.elements
	_eq_int(els.size(), 9, "vfx_presets: 9 elements")
	var keys_a: Array = els.keys()
	keys_a.sort()
	var keys_b: Array = el_doc.keys()
	keys_b.sort()
	_check(keys_a == keys_b, "vfx_presets: element keys 1:1 with elements.json")
	var recipe: Dictionary = vp.get("tint_recipe", {})
	var light_amt := float(recipe.get("light", {}).get("amount", 0.55))
	var dark_amt := float(recipe.get("dark", {}).get("amount", 0.35))
	var valid_particles := ["dot", "leaf", "ember", "drop", "spark", "shard", "crystal", "wisp", "star"]
	for el_id in el_doc.keys():
		var main_hex := str(el_doc[el_id].get("color", ""))
		var pal: Dictionary = els.get(el_id, {})
		_eq_str(str(pal.get("main", "")).to_lower(), main_hex.to_lower(), "vfx_presets: %s main matches elements.json" % str(el_id))
		var main_col: Color = Color.from_string(main_hex, Color.BLACK)
		_eq_str(str(pal.get("light", "")).to_lower(), "#" + main_col.lerp(Color.WHITE, light_amt).to_html(false).to_lower(), "vfx_presets: %s light = Color.lerp(#ffffff, 0.55)" % str(el_id))
		_eq_str(str(pal.get("dark", "")).to_lower(), "#" + main_col.lerp(Color.BLACK, dark_amt).to_html(false).to_lower(), "vfx_presets: %s dark = Color.lerp(#000000, 0.35)" % str(el_id))
		_check(valid_particles.has(str(pal.get("particle", ""))), "vfx_presets: %s particle valid" % str(el_id))
	_eq_str(str(els.get("neutral", {}).get("light", "")).to_lower(), "#c5c8cd", "vfx_presets: neutral light #c5c8cd (Godot Color.lerp)")
	# 모양별 레이어 수명·핵심 기하(§3.4): bolt 발사체/명중, strike 베기/스타, burst 스파이크/코어/링, wave 이중 링/대상 링, field 영역/입자/펄스
	var types_by_shape := {
		"bolt": ["projectile", "impact_spark", "impact_ring"],
		"strike": ["arc_slash", "impact_star"],
		"burst": ["burst_spikes", "burst_core", "spread_ring"],
		"wave": ["outer_ring", "inner_ring", "target_ring"],
		"field": ["zone", "particles", "pulse_ring"],
	}
	for sh in types_by_shape.keys():
		var got: Array = []
		for l in shapes[sh].get("layers", []):
			got.append(str(l.get("type", "")))
		_check(got == types_by_shape[sh], "vfx_presets: %s layer types %s" % [sh, str(types_by_shape[sh])])
	_eq_int(int(shapes["bolt"]["layers"][0].get("tail", 0)), 16, "vfx_presets: bolt tail 16")
	_eq_int(int(shapes["wave"]["layers"][2].get("radius", 0)), 62, "vfx_presets: wave target ring 62")
	_eq_int(int(shapes["field"]["layers"][1].get("count", 0)), 10, "vfx_presets: field particles 10")


func _test_motion_presets_data() -> void:
	var mp: Dictionary = GameData.motion_presets
	_check(not mp.is_empty(), "motion_presets: loaded into GameData")
	var motions: Dictionary = mp.get("motions", {})
	_eq_int(motions.size(), 4, "motion_presets: 4 patterns")
	for p in ["lunge", "cast", "jump", "roar"]:
		_check(motions.has(p), "motion_presets: pattern %s exists" % p)
	var sm: Dictionary = mp.get("shape_motion", {})
	var vp_shapes: Dictionary = GameData.vfx_presets.get("shapes", {})
	var sm_keys: Array = sm.keys()
	sm_keys.sort()
	var shape_keys: Array = vp_shapes.keys()
	shape_keys.sort()
	_check(sm_keys == shape_keys, "motion_presets: shape_motion keys == vfx shapes")
	var hf: Dictionary = mp.get("hit_feel", {})
	var hf_keys: Array = hf.keys()
	hf_keys.sort()
	_check(hf_keys == shape_keys, "motion_presets: hit_feel keys == vfx shapes")
	for sh in shape_keys:
		_check(["lunge", "cast", "jump", "roar"].has(str(sm.get(sh, ""))), "motion_presets: shape_motion[%s] valid" % str(sh))
		var feel: Dictionary = hf.get(sh, {})
		for k in ["shake", "hitstop", "flash", "knockback"]:
			_check(feel.has(k) and float(feel.get(k, -1.0)) >= 0.0, "motion_presets: hit_feel[%s].%s" % [str(sh), k])
	var lg: Dictionary = motions.get("lunge", {})
	_check(is_equal_approx(float(lg.get("anticipation_time", 0.0)) + float(lg.get("forward_time", 0.0)) + float(lg.get("return_time", 0.0)), 0.14), "motion_presets: lunge base total 0.14s")
	_check(is_equal_approx(float(lg.get("anticipation", 0.0)), 3.0), "motion_presets: lunge anticipation 3px")
	var cst: Dictionary = motions.get("cast", {})
	_check(is_equal_approx(float(cst.get("back_time", 0.0)) + float(cst.get("recoil_time", 0.0)) + float(cst.get("return_time", 0.0)), 0.16), "motion_presets: cast total 0.16s")
	var jmp: Dictionary = motions.get("jump", {})
	_check(is_equal_approx(float(jmp.get("rise_time", 0.0)) + float(jmp.get("fall_time", 0.0)) + float(jmp.get("squash_time", 0.0)), 0.18), "motion_presets: jump total 0.18s")
	var rr: Dictionary = motions.get("roar", {})
	_check(is_equal_approx(float(rr.get("back_time", 0.0)) + float(rr.get("forward_time", 0.0)) + float(rr.get("vibrate_time", 0.0)) * float(rr.get("vibrate_count", 0.0)), 0.30), "motion_presets: roar total 0.30s")
	var am: Dictionary = mp.get("action_motion", {})
	_check(am.has("enemy_attack") and am.has("ult_participant") and am.has("defense_single") and am.has("defense_aoe") and am.has("defense_command"), "motion_presets: action_motion keys")
	_check(is_equal_approx(float(am.get("enemy_attack", {}).get("total_time", 0.0)), 0.12), "motion_presets: enemy_attack total 0.12s")
	_check(is_equal_approx(float(am.get("enemy_attack", {}).get("distance", 0.0)), 20.0), "motion_presets: enemy_attack distance 20px")
	_check(is_equal_approx(float(am.get("ult_participant", {}).get("distance", 0.0)), 28.0), "motion_presets: ult distance 28px")
	var mods: Dictionary = mp.get("modifiers", {})
	_check(bool(mods.get("hitstop_turn_only", false)) == true, "motion_presets: hitstop turn only")
	_check(is_equal_approx(float(mods.get("max_hitstop", 0.0)), 0.12), "motion_presets: max_hitstop 0.12")
	_eq_str(str(GameData.get_shape_motion("bolt")), "cast", "GameData: shape_motion bolt -> cast")
	_eq_str(str(GameData.get_shape_motion("strike")), "lunge", "GameData: shape_motion strike -> lunge")
	_eq_str(str(GameData.get_shape_motion("burst")), "jump", "GameData: shape_motion burst -> jump")
	_eq_str(str(GameData.get_shape_motion("field")), "roar", "GameData: shape_motion field -> roar")
	_check(is_equal_approx(float(GameData.get_hit_feel("burst").get("shake", 0.0)), 3.4), "GameData: hit_feel burst shake 3.4")


func _test_skills_shape_mapping() -> void:
	var expected := {
		"tackle": "strike", "bite": "strike", "quickFang": "strike",
		"emberShot": "bolt", "flameSpear": "bolt", "waterArrow": "bolt", "aquaPierce": "bolt",
		"leafDart": "bolt", "vineSnap": "strike", "sparkShot": "bolt", "voltFang": "strike",
		"pebbleShot": "bolt", "iceShard": "bolt", "shadowClaw": "strike", "dragonClaw": "strike",
		"fireRing": "wave", "lavaBurst": "burst", "splashWave": "wave", "tidalCrash": "wave",
		"leafStorm": "field", "thornField": "field", "shockWave": "wave", "thunderNova": "burst",
		"quake": "burst", "blizzard": "field", "darkPulse": "burst", "starBreath": "field",
		"starHeal": "bolt", "healRain": "field", "lightVeil": "field",
	}
	_eq_int(GameData.skills.size(), 30, "skills: 30 skills")
	var counts := {"bolt": 0, "strike": 0, "burst": 0, "wave": 0, "field": 0}
	var vp_shapes: Dictionary = GameData.vfx_presets.get("shapes", {})
	for sid in GameData.skills.keys():
		var sk: Dictionary = GameData.skills[sid]
		var sh := str(sk.get("shape", ""))
		_check(counts.has(sh), "skills: %s shape valid (%s)" % [str(sid), sh])
		if counts.has(sh):
			counts[sh] = int(counts[sh]) + 1
		_eq_str(sh, str(expected.get(str(sid), "")), "skills: %s shape matches §3.5 mapping" % str(sid))
		var kind := str(sk.get("kind", "single"))
		var target := str(vp_shapes.get(sh, {}).get("target", ""))
		_check((kind == "single" and target == "single") or (kind == "aoe" and target == "all"), "skills: %s kind/target match (%s/%s)" % [str(sid), kind, target])
	_eq_int(int(counts["bolt"]), 9, "skills: bolt count 9")
	_eq_int(int(counts["strike"]), 7, "skills: strike count 7")
	_eq_int(int(counts["burst"]), 4, "skills: burst count 4")
	_eq_int(int(counts["wave"]), 4, "skills: wave count 4")
	_eq_int(int(counts["field"]), 6, "skills: field count 6")


func _test_vfx_player_shapes() -> void:
	var holder := Node2D.new()
	add_child(holder)
	var el_ids: Array = GameData.elements.keys()
	var shape_ids := ["bolt", "strike", "burst", "wave", "field"]
	var main_by_shape := {}
	var mains_by_el := {}
	for el_id in el_ids:
		var el_key := str(el_id)
		var main_hex := "#" + Color.from_string(str(GameData.get_element(el_key).get("color", "")), Color.BLACK).to_html(false).to_lower()
		mains_by_el[el_key] = {}
		for sh in shape_ids:
			var sk := {"el": el_key, "shape": sh}
			var targets: Array = [Vector2(200.0, 100.0), Vector2(240.0, 80.0)]
			var node = VfxPlayerScript.play_skill(holder, sk, Vector2(60.0, 120.0), targets, "turn", 1.0)
			_check(node != null and is_instance_valid(node), "vfx: %s/%s node created" % [el_key, sh])
			if node == null:
				continue
			_check(node.get_parent() == holder, "vfx: %s/%s added to fx parent" % [el_key, sh])
			_eq_str(str(node.shape_id), sh, "vfx: %s/%s shape_id" % [el_key, sh])
			_eq_str(str(node.element_id), el_key, "vfx: %s/%s element_id" % [el_key, sh])
			var got_main := str(node.palette.get("main", "")).to_lower()
			_eq_str(got_main, main_hex, "vfx: %s/%s main color" % [el_key, sh])
			if not main_by_shape.has(sh):
				main_by_shape[sh] = {}
			main_by_shape[sh][el_key] = got_main
			mains_by_el[el_key][sh] = got_main
			# 같은 shape 같은 요소 색: layer1=main, layer2=light, dark 존재
			_eq_str(str(node.palette.get("light", "")).to_lower(), str(GameData.get_vfx_elements().get(el_key, {}).get("light", "")).to_lower(), "vfx: %s/%s light color" % [el_key, sh])
			_check(not str(node.palette.get("dark", "")).is_empty(), "vfx: %s/%s dark color" % [el_key, sh])
			_check(node.life > 0.0 and is_equal_approx(node.life, VfxPlayerScript.total_life_for(sh, "turn")), "vfx: %s/%s total life matches preset" % [el_key, sh])
			_check(node.hit_time > 0.0 and node.hit_time < node.life, "vfx: %s/%s hit_time inside life" % [el_key, sh])
			node.advance(node.life * 0.5)
			_check(not node.finished_flag and node.is_playing(), "vfx: %s/%s still playing at half life" % [el_key, sh])
			node.advance(node.life)
			_check(node.finished_flag, "vfx: %s/%s finishes at life end" % [el_key, sh])
			_check(node.is_queued_for_deletion(), "vfx: %s/%s queued for cleanup" % [el_key, sh])
			await get_tree().process_frame
			_check(not is_instance_valid(node), "vfx: %s/%s freed after finish" % [el_key, sh])
	# 같은 shape 다른 속성 9색 서로 다른 main / 같은 속성 다른 shape 같은 main
	for sh in shape_ids:
		var vals := {}
		for el_key in main_by_shape[sh].keys():
			vals[str(main_by_shape[sh][el_key])] = true
		_eq_int(vals.size(), 9, "vfx: %s has 9 distinct element main colors" % sh)
	for el_key in mains_by_el.keys():
		var vals2 := {}
		for sh in mains_by_el[el_key].keys():
			vals2[str(mains_by_el[el_key][sh])] = true
		_eq_int(vals2.size(), 1, "vfx: %s uses one main color across all 5 shapes" % str(el_key))
	# bolt는 0.70 수명 지점(약 0.14s)에 명중, 나머지는 0.04~0.06 피크
	_check(is_equal_approx(VfxPlayerScript.hit_time_for("bolt"), 0.14), "vfx: bolt hit_time = 0.14s")
	for sh in ["strike", "burst", "wave", "field"]:
		var ht := VfxPlayerScript.hit_time_for(sh)
		_check(ht >= 0.04 and ht <= 0.06, "vfx: %s hit_time %.3f in 0.04~0.06" % [sh, ht])
	# speed 2 → 수명 정확히 1/2
	var n1 = VfxPlayerScript.play_skill(holder, {"el": "fire", "shape": "burst"}, Vector2(10, 10), [Vector2(100, 50)], "turn", 1.0)
	var n2 = VfxPlayerScript.play_skill(holder, {"el": "fire", "shape": "burst"}, Vector2(10, 10), [Vector2(100, 50)], "turn", 2.0)
	_check(is_equal_approx(n1.duration_for_speed(), n1.life), "vfx: 1x duration == life")
	_check(is_equal_approx(n2.duration_for_speed(), n1.life * 0.5), "vfx: speed 2 halves duration")
	# defense 모드는 defense_life 기준(더 짧음)
	var n3 = VfxPlayerScript.play_skill(holder, {"el": "fire", "shape": "burst"}, Vector2(10, 10), [Vector2(100, 50)], "defense", 1.0)
	_check(is_equal_approx(n3.life, VfxPlayerScript.total_life_for("burst", "defense")), "vfx: defense mode uses defense_life")
	_check(n3.life < n1.life, "vfx: defense life < turn life")
	# fallback: 알 수 없는 shape · 누락 shape → bolt
	var fb1 = VfxPlayerScript.play_skill(holder, {"el": "fire", "shape": "nope"}, Vector2(10, 10), [Vector2(100, 50)], "turn", 1.0)
	_eq_str(str(fb1.shape_id), "bolt", "vfx: unknown shape falls back to bolt")
	var fb2 = VfxPlayerScript.play_skill(holder, {"el": "fire"}, Vector2(10, 10), [Vector2(100, 50)], "turn", 1.0)
	_eq_str(str(fb2.shape_id), "bolt", "vfx: missing shape falls back to bolt")
	var fb3 = VfxPlayerScript.play_skill(holder, {}, Vector2(10, 10), [], "turn", 1.0)
	_eq_str(str(fb3.shape_id), "bolt", "vfx: empty skill dict falls back to bolt")
	# 부모 없음 → null만 반환하고 크래시 0
	var null_node = VfxPlayerScript.play_skill(null, {"el": "fire", "shape": "bolt"}, Vector2.ZERO, [], "turn", 1.0)
	_check(null_node == null, "vfx: null parent returns null without crash")
	# 순수 함수 resolve_shape
	_eq_str(str(VfxPlayerScript.resolve_shape("wave")), "wave", "vfx: resolve_shape keeps valid")
	_eq_str(str(VfxPlayerScript.resolve_shape("")), "bolt", "vfx: resolve_shape empty -> bolt")
	for n in [n1, n2, n3, fb1, fb2, fb3]:
		if n != null and is_instance_valid(n):
			n.advance(n.life + 0.01)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(holder.get_child_count() == 0, "vfx: all nodes cleaned up from fx parent")
	holder.queue_free()
	await get_tree().process_frame


func _test_unit_view_motion_patterns() -> void:
	var mon := {"speciesId": 1, "hp": 10, "maxHp": 10, "level": 3}
	var v = UnitViewScript.new()
	get_tree().root.add_child(v)
	v.setup(mon, 0.625, -1, true)
	_check(v._motion != null, "motion: Motion node exists under Visual")
	_check(v.get_node_or_null("Visual/Motion/Body") != null, "motion: Body under Motion")
	_check(v.get_node_or_null("Visual/Motion/HarnessRig") != null, "motion: HarnessRig under Motion")
	var expected_total := {"lunge": 0.14, "cast": 0.16, "jump": 0.18, "roar": 0.30}
	for pat in ["lunge", "cast", "jump", "roar"]:
		v.play_motion(pat, 1.0, 1.0)
		_eq_str(str(v._motion_pattern), pat, "motion: pattern %s started" % pat)
		_check(v.is_motion_playing(), "motion: %s tween active" % pat)
		_check(is_equal_approx(v._last_motion_duration, float(expected_total[pat])), "motion: %s total %.2fs (got %.3f)" % [pat, float(expected_total[pat]), v._last_motion_duration])
		await get_tree().create_timer(float(expected_total[pat]) + 0.10).timeout
		_check(v._motion.position.is_equal_approx(Vector2.ZERO), "motion: %s returns to origin" % pat)
		_check(v._motion.scale.is_equal_approx(Vector2.ONE), "motion: %s restores scale" % pat)
		_check(not v.is_motion_playing() and v._motion_pattern == "", "motion: %s tween cleared" % pat)
	# 중복 호출: 진행 중 트윈은 죽고 새 1개만 활성
	v.play_motion("roar", 1.0, 1.0)
	v.play_motion("jump", 1.0, 1.0)
	_eq_str(str(v._motion_pattern), "jump", "motion: second call replaces first")
	_check(is_equal_approx(v._last_motion_duration, 0.18), "motion: only latest motion duration remains")
	await get_tree().create_timer(0.30).timeout
	_check(not v.is_motion_playing() and v._motion.position.is_equal_approx(Vector2.ZERO), "motion: replaced tween ends cleanly")
	# speed_mult = 2 → 각 단계 시간 1/2
	v.play_motion("jump", 1.0, 2.0)
	_check(is_equal_approx(v._last_motion_duration, 0.09), "motion: speed_mult 2 halves jump (0.18 -> 0.09)")
	await get_tree().create_timer(0.20).timeout
	v.play_motion("roar", 1.0, 2.0)
	_check(is_equal_approx(v._last_motion_duration, 0.15), "motion: speed_mult 2 halves roar (0.30 -> 0.15)")
	await get_tree().create_timer(0.25).timeout
	v.play_motion("cast", 1.0, 2.0)
	_check(is_equal_approx(v._last_motion_duration, 0.08), "motion: speed_mult 2 halves cast (0.16 -> 0.08)")
	await get_tree().create_timer(0.15).timeout
	v.play_motion("lunge", 1.0, 2.0, 22.0)
	_check(is_equal_approx(v._last_motion_duration, 0.07), "motion: speed_mult 2 halves lunge (0.14 -> 0.07)")
	await get_tree().create_timer(0.15).timeout
	# total_time override: 적 단일 공격(D 20, 총 0.12s, dir -1)
	v.play_motion("lunge", -1.0, 1.0, 20.0, 0.12)
	_check(is_equal_approx(v._last_motion_duration, 0.12), "motion: enemy lunge total_time 0.12s")
	await get_tree().create_timer(0.06).timeout
	_check(v._motion.position.x < 0.0, "motion: dir -1 lunges toward -x")
	await get_tree().create_timer(0.16).timeout
	_check(not v.is_motion_playing() and v._motion.position.is_equal_approx(Vector2.ZERO), "motion: enemy lunge returns")
	# roar: scale 1.08이 Motion.scale에만 걸린다
	v.play_motion("roar", 1.0, 1.0)
	await get_tree().create_timer(0.16).timeout
	_check(is_equal_approx(v._motion.scale.x, 1.08), "motion: roar scales Motion to 1.08 (got %.3f)" % v._motion.scale.x)
	await get_tree().create_timer(0.28).timeout
	_check(v._motion.scale.is_equal_approx(Vector2.ONE), "motion: roar restores Motion.scale")
	# 모르는 패턴: 무동작·크래시 0
	v.play_motion("moonwalk")
	_check(not v.is_motion_playing() and v._motion_pattern == "", "motion: unknown pattern is no-op")
	# Visual.scale 보존: 턴 강조 ×1.08 · 비활성 ×0.95 · facing -1
	v.set_turn_indicator("ally")
	v.set_dimmed(true)
	var vis_before: Vector2 = v._visual.scale
	_check(is_equal_approx(vis_before.y, 0.625 * 1.08) and vis_before.x < 0.0, "motion: indicator+facing visual scale set")
	v.play_motion("roar", 1.0, 1.0)
	await get_tree().create_timer(0.18).timeout
	_check(v._visual.scale.is_equal_approx(vis_before), "motion: Visual.scale preserved mid-roar")
	await get_tree().create_timer(0.20).timeout
	_check(v._visual.scale.is_equal_approx(vis_before), "motion: Visual.scale preserved after roar")
	v.set_turn_indicator("none")
	v.set_dimmed(true)
	var dim_before: Vector2 = v._visual.scale
	_check(is_equal_approx(dim_before.y, 0.625 * 0.95), "motion: dimmed visual scale 0.95")
	v.play_motion("jump", 1.0, 1.0)
	await get_tree().create_timer(0.10).timeout
	_check(v._visual.scale.is_equal_approx(dim_before), "motion: Visual.scale preserved mid-jump while dimmed")
	await get_tree().create_timer(0.20).timeout
	v.set_dimmed(false)
	# 피격 넉백(시각 전용): +x 3px 0.06 → 0.10 복귀
	v.knockback(1.0, 3.0, 1.0)
	_check(is_equal_approx(v._last_motion_duration, 0.16), "knockback: 0.06 + 0.10 = 0.16s")
	await get_tree().create_timer(0.04).timeout
	_check(v._motion.position.x > 0.0, "knockback: enemy pushed +x")
	await get_tree().create_timer(0.20).timeout
	_check(v._motion.position.is_equal_approx(Vector2.ZERO), "knockback: returns to origin")
	v.knockback(-1.0, 3.0, 2.0)
	_check(is_equal_approx(v._last_motion_duration, 0.08), "knockback: speed 2 halves (0.16 -> 0.08)")
	await get_tree().create_timer(0.03).timeout
	_check(v._motion.position.x < 0.0, "knockback: ally hit pushed -x")
	await get_tree().create_timer(0.12).timeout
	_check(v._motion.position.is_equal_approx(Vector2.ZERO), "knockback: ally returns")
	# 기존 API 호환: flash(duration, tint) · lunge · hop (회귀 0)
	v.flash(0.05)
	_check(v._flashing and v._visual.modulate.r >= 2.39, "flash: legacy call still uses 2.4x default tint")
	await get_tree().create_timer(0.15).timeout
	v.lunge(Vector2(20.0, 0.0), 0.04)
	await get_tree().create_timer(0.02).timeout
	_check(v._motion.position.x > 0.0, "legacy lunge: moves via Motion")
	await get_tree().create_timer(0.14).timeout
	_check(v._motion.position.is_equal_approx(Vector2.ZERO), "legacy lunge: returns to origin")
	v.hop(-4.0, 0.04)
	await get_tree().create_timer(0.02).timeout
	_check(v._motion.position.y < 0.0, "legacy hop: rises via Motion")
	await get_tree().create_timer(0.14).timeout
	_check(v._motion.position.is_equal_approx(Vector2.ZERO), "legacy hop: returns to origin")
	v.free()


func _test_battle_vfx_integration() -> void:
	## 5모양 대표 스킬을 실제 전투에서 1회씩 발동 — 데미지·쿨타임·턴 소모·AV 진행 +
	## VFX 노드(시전자→대상 좌표) · 모션 패턴 · 흔들림 · 히트스톱 계산을 검증한다.
	var cases := [
		{"skill": "emberShot", "shape": "bolt", "kind": "single", "pattern": "cast"},
		{"skill": "tackle", "shape": "strike", "kind": "single", "pattern": "lunge"},
		{"skill": "lavaBurst", "shape": "burst", "kind": "aoe", "pattern": "jump"},
		{"skill": "fireRing", "shape": "wave", "kind": "aoe", "pattern": "cast"},
		{"skill": "blizzard", "shape": "field", "kind": "aoe", "pattern": "roar"},
	]
	for c in cases:
		var sk_id := str(c["skill"])
		var b := _new_battle_fixed(3, 3, 20)
		for e in b.enemies:
			e["mon"]["hp"] = 900
			e["mon"]["maxHp"] = 900
		for a in b.allies:
			a["mon"]["hp"] = 900
			a["mon"]["maxHp"] = 900
		_force_equal_speed(b)
		_check(_to_ally_turn(b), "vfx battle %s: reached ally turn" % sk_id)
		var u: Dictionary = b.allies[b.current_idx]
		u["cds"][sk_id] = 0
		var sk: Dictionary = GameData.get_skill(sk_id)
		_eq_str(str(sk.get("shape", "")), str(c["shape"]), "vfx battle %s: skill shape tag" % sk_id)
		var actor_uid := str(b.current_unit["mon"].get("uid", ""))
		var hp_before: Array[int] = []
		for e in b.enemies:
			hp_before.append(int(e["mon"]["hp"]))
		b._shake = 0.0
		var fx_before := 0
		for ch in b._fx_layer.get_children():
			if str(ch.name).begins_with("VfxPlayer"):
				fx_before += 1
		var target_count: int = b.enemies.size() if str(c["kind"]) == "aoe" else 1
		b._on_skill_button_pressed(sk_id)
		if str(b.phase) == "skill_target":
			b._target_skill_at(0)
		# 데미지
		var damaged_count := 0
		for i in range(b.enemies.size()):
			if int(b.enemies[i]["mon"]["hp"]) < hp_before[i]:
				damaged_count += 1
		_eq_int(damaged_count, target_count, "vfx battle %s: damaged %s enemies" % [sk_id, str(c["kind"])])
		# 쿨타임·턴 소모·AV 리셋
		_eq_int(int(u["cds"].get(sk_id, -1)), BattleRules.skill_cooldown_for(sk), "vfx battle %s: cooldown set" % sk_id)
		_check(str(b.current_unit["mon"].get("uid", "")) != actor_uid, "vfx battle %s: turn consumed" % sk_id)
		_check(is_equal_approx(float(u["av"]), BattleRules.initial_av(u["mon"])), "vfx battle %s: actor AV reset" % sk_id)
		# VFX 노드: 정확히 1개 추가 · shape · 시전자 좌표 · 대상 좌표(모든 생존 적)
		var vfx_nodes: Array = []
		for ch in b._fx_layer.get_children():
			if str(ch.name).begins_with("VfxPlayer"):
				vfx_nodes.append(ch)
		_eq_int(vfx_nodes.size() - fx_before, 1, "vfx battle %s: one VfxPlayer spawned" % sk_id)
		if not vfx_nodes.is_empty():
			var node = vfx_nodes[vfx_nodes.size() - 1]
			_eq_str(str(node.shape_id), str(c["shape"]), "vfx battle %s: vfx shape" % sk_id)
			_eq_str(str(node.element_id), str(sk.get("el", "")), "vfx battle %s: vfx element" % sk_id)
			_check(node.from_pos.is_equal_approx(Vector2(u["x"], u["y"])), "vfx battle %s: from = caster position" % sk_id)
			_eq_int(node.target_positions.size(), target_count, "vfx battle %s: per-target positions (living enemies)" % sk_id)
			for ti in range(mini(node.target_positions.size(), b.enemies.size())):
				_check(node.target_positions[ti].is_equal_approx(Vector2(b.enemies[ti]["x"], b.enemies[ti]["y"])), "vfx battle %s: target[%d] = enemy position" % [sk_id, ti])
			_check(node.is_playing(), "vfx battle %s: vfx playing right after cast" % sk_id)
		# 모션: 시전자 view가 shape_motion 패턴을 재생
		var view = u.get("view")
		if view != null and is_instance_valid(view):
			_eq_str(str(view._motion_pattern), str(c["pattern"]), "vfx battle %s: caster motion %s" % [sk_id, str(c["pattern"])])
			if str(c["pattern"]) == "lunge":
				_check(is_equal_approx(view._last_motion_duration, 0.14), "vfx battle %s: lunge 0.14s (D 22)" % sk_id)
			elif str(c["pattern"]) == "jump":
				_check(is_equal_approx(view._last_motion_duration, 0.18), "vfx battle %s: jump 0.18s (H 8)" % sk_id)
			elif str(c["pattern"]) == "roar":
				_check(is_equal_approx(view._last_motion_duration, 0.30), "vfx battle %s: roar 0.30s" % sk_id)
			elif str(c["pattern"]) == "cast":
				_check(is_equal_approx(view._last_motion_duration, 0.16), "vfx battle %s: cast 0.16s" % sk_id)
			# 피격 대상에게 넉백이 걸렸다(살아있는 경우)
			for ei in range(target_count):
				var ev = b.enemies[ei].get("view")
				if ev != null and is_instance_valid(ev) and int(b.enemies[ei]["mon"].get("hp", 0)) > 0:
					_eq_str(str(ev._motion_pattern), "knockback", "vfx battle %s: enemy %d knockback" % [sk_id, ei])
		# 흔들림: hit_feel.<shape>.shake × (유리 상성이면 1.4)
		var el := str(sk.get("el", "neutral"))
		var any_super := false
		for i in range(target_count):
			var e_el := str(GameData.get_species(int(b.enemies[i]["mon"].get("speciesId", 1))).get("el", "neutral"))
			if GameData.element_multiplier(el, e_el) > 1.1:
				any_super = true
		var feel: Dictionary = GameData.get_hit_feel(str(c["shape"]))
		var expect_shake := float(feel.get("shake", 0.0)) * (1.4 if any_super else 1.0)
		_check(is_equal_approx(b._shake, expect_shake), "vfx battle %s: shake %.2f == %.2f" % [sk_id, b._shake, expect_shake])
		_check(is_equal_approx(float(feel.get("knockback", 0.0)), 3.0 if (str(c["shape"]) == "bolt" or str(c["shape"]) == "strike") else 2.0), "vfx battle %s: knockback preset" % sk_id)
		# 히트스톱 계산: hit_feel.hitstop + 유리 0.02, 상한 0.12 · 헤드리스에선 지연 0(동기 유지)
		var hs: float = b._hitstop_seconds(str(c["shape"]), any_super)
		var expect_hs := clampf(float(feel.get("hitstop", 0.0)) + (0.02 if any_super else 0.0), 0.0, 0.12)
		_check(is_equal_approx(hs, expect_hs), "vfx battle %s: hitstop calc %.3f == %.3f" % [sk_id, hs, expect_hs])
		_check(not b._fx_realtime(), "vfx battle %s: headless keeps synchronous flow (no delay)" % sk_id)
		b.free()
		await get_tree().process_frame
	# 히트스톱 상한 0.12 · 턴제 전용
	var b2 := _new_battle_fixed(1, 1, 12)
	_check(is_equal_approx(b2._hitstop_seconds("burst", true), 0.07), "hitstop: burst 0.05 + super 0.02 = 0.07")
	_check(is_equal_approx(b2._hitstop_seconds("bolt", false), 0.03), "hitstop: bolt 0.03")
	_check(is_equal_approx(b2._hitstop_seconds("blizzard", false), 0.03), "hitstop: unknown shape falls back to bolt feel 0.03")
	b2.free()
	await get_tree().process_frame
