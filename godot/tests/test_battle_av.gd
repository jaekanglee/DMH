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

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const BattleScene := preload("res://scenes/battle/Battle.tscn")
const BattleScript := preload("res://scripts/battle/battle.gd")
const UnitViewScript := preload("res://scripts/battle/unit_view.gd")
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

	_restore_save()
	print("=== RESULT: PASS=%d FAIL=%d ===" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)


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
	b.tile_type = "g"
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
	b._trigger_ally_skill(sk_id)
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
	var cur_uid := str(b.current_unit["mon"].get("uid", ""))
	var cur_side: String = str(b.current_side)
	var cur_idx: int = int(b.current_idx)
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
	_eq_str(str(b.current_side), cur_side, "ult does not consume current turn side")
	_eq_int(b.current_idx, cur_idx, "ult does not consume current turn idx")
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
	b.tile_type = "g"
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
		_check(sub.text.contains("위력 %d" % power), "skill power: '%s' shows actual power %d (text=%s)" % [sid, power, sub.text])
		var kind_word := "범위" if str(sk.get("kind", "single")) == "aoe" else "단일"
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
	# 실제 배포 비율(640×360 논리, 16:9)에서 1~5마리 모든 슬롯이 상단 바(54) ~ 하단 도크(226) 안에 들어오는지 경계 검증
	var vp169 := Vector2(640.0, 360.0)
	var tl_169 := 54.0
	var dock_169 := 360.0 - 134.0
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
			b._trigger_ally_skill(sk_id)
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
