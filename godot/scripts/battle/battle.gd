extends Control
## 야생 5v5 사이드뷰 턴제 전투 — index.html startWildBattle · triggerAllySkill ·
## fireFusionUltimate · tryCatch · winWildBattle · checkBattleOutcome 이식.
##
## 흐름:
##   deploy(출현 적 확인·최대 5마리 출전 편성·도망) → combat(AV(행동치) 개별 턴제:
##   av = 10000/spd가 가장 작은 유닛 1마리가 행동 → 행동이 끝나면 av 재설정 후 다음 1위로 즉시 넘어감.
##   차례가 아군이면 플레이어가 그 아군으로 스킬/궁극기/볼/도망을 선택, 적군이면 0.42초 뒤 그 적 1마리만 공격)
##   ↔ ult_select(합동 궁극기 조합) / ball_select(별빛볼 대상 지정 — 적을 직접 탭, 취소 시 무소모)
##   → msg(승리/패배 메시지) → battle_finished(result) 로 Main에 알림.
##   · 피해식: BattleRules.do_side_dmg (STAB ×1.18 · 상성 · 0.9~1.1 변동)
##   · 스킬 턴 쿨타임 0~3(자기 턴 시작 때 1 감소) + 왼쪽→오른쪽 채워지는 원소색 게이지
##   · 상단 턴 순서 바: 실제 AV 시뮬레이션으로 다음 6턴 미리보기
##   · 무대 배치: 상단 6턴 바 아래 ~ 하단 도크 위 안전 영역 중앙에 5v5 전원이 들어오도록 자동 계산
##   · 현재 턴 유닛 강조: 이중 발광 링 + 머리 위 ▼ 화살표 + 비활성 유닛 차분한 톤
##   · 스킬 버튼 부제: 단일/범위 · 위력 N · READY 또는 쿨 N턴
##   · 파티 게이지(0~100): 단일 +13 · 범위 +18 · 피격 +8 → 100%에서 합동 궁극기
##   · 별빛볼 포획: 볼(N) → ball_select에서 적을 직접 탭해 투척(성공·실패 모두 볼 1개 + 현재 턴 소모) · 1x/2x 배속 · 도망
##   · 승리 보상: EXP Σ(lv×14) · 골드 Σ(lv×24) · 생존 아군 신뢰도 +1 · 레벨업 재계산
##   · 패배: 금빛마을 스폰 복귀 + 파티 회복

signal battle_finished(result: Dictionary)

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const UnitViewScript := preload("res://scripts/battle/unit_view.gd")
const UiKit := preload("res://scripts/ui/ui_style.gd")

const BG_PATH := "res://assets/sprites/battle_bg.png"
const STAGE_X_SCALE := 4.2
const STAGE_Y_SCALE := 1.2
## 세로 위치는 안전 영역 중앙 기준으로 자동 계산한 뒤 이 값만큼 아래로 미세 이동한다.
const STAGE_Y_OFFSET := 0.0
## 유닛 발밑/머리 위 마커 여백(로컬 px) — 5v5 전체가 들어오도록 UNIT_SCALE과 함께 축소.
const UNIT_SCALE := 0.55
const UNIT_HP_OFFSET_Y := -34.0
const UNIT_SHADOW_Y := 20.0
const UNIT_RING_RADIUS := Vector2(15.0, 5.0)
## 세로 안전 영역: 상단 6턴 순서 바(CenterContainer offset_bottom 54) + 여백 8 ~ 하단 도크 상단(-134) - 여백 8
const STAGE_SAFE_TOP := 62.0
const STAGE_DOCK_GAP := 142.0
const ENEMY_FIRST_DELAY := 0.42
const ENEMY_ATTACK_POWER := 18.0
const TURN_PREVIEW_COUNT := 6
const CATCH_BASE := 0.36
const CATCH_HP_BONUS := 0.56
const CATCH_MAX := 0.95

## 출현 풀·레벨 (MIGRATION_SPEC §3.2)
const SPAWN_TABLE := {
	"g": {"pool": [4, 5, 6, 7], "min": 2, "max": 4},
	"f": {"pool": [7, 8, 9, 10], "min": 4, "max": 6},
	"s": {"pool": [8, 9, 10, 11, 12], "min": 5, "max": 8},
}

## Main이 씬을 만들고 add_child 하기 전에 지정한다: "g" | "f" | "s"
var tile_type: String = "g"

var phase: String = "deploy"  # deploy | combat | ult_select | ball_select | msg
var ball_target_idx: int = -1  # ball_select 모드에서 마지막으로 탭한 적 인덱스(연출·테스트 참고용)
var enemies: Array[Dictionary] = []
var allies: Array[Dictionary] = []
var picked_idxs: Array[int] = []
var selected_ally: int = 0
var enemy_timer: float = 0.0
## AV 턴 큐의 현재 행동자. current_side는 "ally" | "enemy", current_idx는 해당 진영 배열 인덱스.
var current_unit: Dictionary = {}
var current_side: String = ""
var current_idx: int = -1
## UI 편의용: 현재 행동자가 아군이면 "player", 적군이면 "enemy".
var turn_side: String = "player"
var party_gauge: float = 0.0
var ult_picked: Array[int] = []
var speed: int = 1
var finished: bool = false
var msg_text: String = ""
var msg_callback: Callable = Callable()

var _bg: TextureRect = null
var _stage: Node2D = null
var _fx_layer: Control = null
var _ui_root: Control = null
var _shake: float = 0.0
var _gauge_label: Label = null
var _gauge_bar: ProgressBar = null
var _toast_panel: Control = null
var _toast_tween: Tween = null
var _timeline: Control = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_backdrop()
	_stage = Node2D.new()
	_stage.name = "Stage"
	add_child(_stage)
	_fx_layer = Control.new()
	_fx_layer.name = "FxLayer"
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fx_layer)
	_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_root = Control.new()
	_ui_root.name = "UiRoot"
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ui_root)
	_ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_start_wild_battle()


func _build_backdrop() -> void:
	_bg = TextureRect.new()
	_bg.name = "BattleBg"
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(BG_PATH):
		_bg.texture = load(BG_PATH)
	add_child(_bg)
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 하단 어두운 스크림(도크 가독성)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.0, 0.0, 0.0, 0.0))
	grad.set_color(1, Color(0.04, 0.06, 0.08, 0.62))
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2(0.0, 0.0)
	grad_tex.fill_to = Vector2(0.0, 1.0)
	grad_tex.width = 8
	grad_tex.height = 64
	var scrim := TextureRect.new()
	scrim.name = "Scrim"
	scrim.texture = grad_tex
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)
	scrim.anchor_left = 0.0
	scrim.anchor_right = 1.0
	scrim.anchor_top = 1.0
	scrim.anchor_bottom = 1.0
	scrim.offset_left = 0.0
	scrim.offset_right = 0.0
	scrim.offset_top = -170.0
	scrim.offset_bottom = 0.0


func _gauge_max() -> float:
	var pg: Dictionary = GameData.fusion_ults.get("partyGauge", {})
	return float(pg.get("max", 100))


func _gauge_gain(kind: String) -> float:
	var pg: Dictionary = GameData.fusion_ults.get("partyGauge", {})
	if kind == "aoe":
		return float(pg.get("aoeSkillGain", 18))
	if kind == "hit":
		return float(pg.get("enemyHitGain", 8))
	return float(pg.get("singleSkillGain", 13))


func _el_color(el_id: String) -> Color:
	var info: Dictionary = GameData.get_element(el_id)
	return Color.from_string(str(info.get("color", "#7d8590")), UiKit.COLOR_TEXT_DIM)


func _el_pill(el_id: String, font_size: int = 8) -> PanelContainer:
	var info: Dictionary = GameData.get_element(el_id)
	var col: Color = Color.from_string(str(info.get("color", "#7d8590")), UiKit.COLOR_TEXT_DIM)
	return UiKit.make_pill(str(info.get("name", el_id)), font_size, col, col, Color(col.r, col.g, col.b, 0.22), 8)


func _stage_pos(side: String, idx: int, count: int) -> Vector2:
	## index.html sideSlotPos(160×144 논리)을 현재 뷰포트 좌표로 확장.
	return stage_slot_position(side, idx, count, get_viewport_rect().size)


static func stage_slot_position(side: String, idx: int, count: int, viewport_size: Vector2) -> Vector2:
	## 뷰포트 폭이 넓은 기기(aspect=expand)에서도 스테이지가 씬 중앙에 오도록 뷰포트 폭을 쓴다.
	## 세로는 유닛 전체 실루엣(머리 위 ▼ 화살표 윗끝 ~ 발밑 이중 링 아랫끝)이
	## 상단 6턴 순서 바(하단 54) 아래 ~ 하단 도크(상단 = 높이-134) 위 안전 영역 안에 들어오도록 블록을 중앙 정렬한다.
	var lp := BattleRules.side_slot_pos(side, idx, count)
	var center_x := viewport_size.x * 0.5
	var ys_min := lp.y
	var ys_max := lp.y
	for i in range(count):
		var sy := BattleRules.side_slot_pos(side, i, count).y
		ys_min = minf(ys_min, sy)
		ys_max = maxf(ys_max, sy)
	var top_ext := UnitViewScript.arrow_top_for(UNIT_HP_OFFSET_Y)
	var bottom_ext := UnitViewScript.ring_bottom_for(UNIT_SHADOW_Y, UNIT_RING_RADIUS)
	var band_top := STAGE_SAFE_TOP
	var band_bottom := viewport_size.y - STAGE_DOCK_GAP
	var anchor_y := (band_top + band_bottom) * 0.5 + STAGE_Y_OFFSET - (bottom_ext + top_ext) * 0.5
	var y_mid := (ys_min + ys_max) * 0.5
	return Vector2(center_x + (lp.x - 80.0) * STAGE_X_SCALE, anchor_y + (lp.y - y_mid) * STAGE_Y_SCALE)


# ---- 전투 시작 ----

func _start_wild_battle() -> void:
	## index.html startWildBattle(): 1~5마리 무리, 타일별 출현 풀·레벨, dex.seen 기록.
	var table: Dictionary = SPAWN_TABLE.get(tile_type, SPAWN_TABLE["g"])
	var pool: Array = table["pool"]
	var min_lv := int(table["min"])
	var max_lv := int(table["max"])
	var count := BattleRules.rand_int(1, 5)
	for i in range(count):
		var sp_id := int(pool[randi() % pool.size()])
		var lv := BattleRules.rand_int(min_lv, max_lv)
		var em := BattleRules.make_mon(sp_id, lv)
		if typeof(GameState.dex.get("seen")) != TYPE_DICTIONARY:
			GameState.dex["seen"] = {}
		GameState.dex["seen"][str(sp_id)] = true
		var pos := _stage_pos("enemy", i, count)
		enemies.append({"mon": em, "x": pos.x, "y": pos.y, "view": null, "side": "enemy", "idx": i, "av": 0.0, "tie_roll": 0.0})

	# 살아 있는 파티 인덱스 (최대 5마리 기본 출전)
	var alive_idxs: Array[int] = []
	for i in range(GameState.party.size()):
		var m: Dictionary = GameState.party[i]
		if int(m.get("hp", 0)) > 0:
			alive_idxs.append(i)
	picked_idxs.clear()
	for i in range(mini(5, alive_idxs.size())):
		picked_idxs.append(alive_idxs[i])

	phase = "deploy"
	_spawn_enemy_views(enemies.size())
	_refresh_ui()


func _configure_view_footprint(v) -> void:
	## 5v5 전원이 안전 영역에 들어오도록 HP바·발밑 링 오프셋을 축소한다(setup 전에 호출).
	v.hp_offset_y = UNIT_HP_OFFSET_Y
	v.shadow_y = UNIT_SHADOW_Y
	v.ring_size = UNIT_RING_RADIUS
	v.shadow_size = Vector2(14.0, 4.5)


func _spawn_enemy_views(count: int) -> void:
	## 적 유닛 뷰 생성(디펜스 배치 시에는 아직 아군 뷰 없음).
	for i in range(enemies.size()):
		var e: Dictionary = enemies[i]
		var pos := _stage_pos("enemy", i, count)
		e["x"] = pos.x
		e["y"] = pos.y
		var old = e.get("view")
		if old != null and is_instance_valid(old):
			old.queue_free()
		var v = UnitViewScript.new()
		_stage.add_child(v)
		v.position = pos
		v.ally = false
		_configure_view_footprint(v)
		v.setup(e["mon"], UNIT_SCALE, 1, true)
		e["view"] = v


func _begin_combat_phase() -> void:
	## index.html beginCombatPhase(): 출전 아군 정규화 + 스킬 쿨타임 0으로 시작.
	if phase != "deploy":
		return
	if picked_idxs.is_empty():
		_toast("최소 1마리 선택하세요!")
		return
	allies.clear()
	var cnt := picked_idxs.size()
	for i in range(cnt):
		var p_idx: int = picked_idxs[i]
		var m: Dictionary = GameState.party[p_idx]
		BattleRules.normalize_mon(m)
		var cds := {}
		for id in m.get("single", []):
			cds[str(id)] = 0
		for id in m.get("aoe", []):
			cds[str(id)] = 0
		var pos := _stage_pos("ally", i, cnt)
		var v = UnitViewScript.new()
		_stage.add_child(v)
		v.position = pos
		v.ally = true
		_configure_view_footprint(v)
		v.setup(m, UNIT_SCALE, -1, true)
		allies.append({"mon": m, "partyIdx": p_idx, "x": pos.x, "y": pos.y, "cds": cds, "view": v, "side": "ally", "idx": i, "av": 0.0, "tie_roll": 0.0})
	# 전투 시작: 생존 유닛 전원의 초기 av = AV_BASE / spd, 공정 동점 처리용 tie_roll 부여
	for u_v in _all_units():
		var u: Dictionary = u_v
		u["av"] = BattleRules.initial_av(u["mon"])
		u["tie_roll"] = randf()
	selected_ally = -1
	current_unit = {}
	current_side = ""
	current_idx = -1
	enemy_timer = 0.0
	phase = "combat"
	_begin_next_turn()


func _all_units() -> Array:
	## AV 큐에 참여하는 모든 유닛(아군 + 적군) 래퍼 Dictionary 목록.
	var out: Array = []
	for a in allies:
		out.append(a)
	for e in enemies:
		out.append(e)
	return out


func _ally_skill_ids(mon: Dictionary) -> Array:
	var out: Array = []
	for id in mon.get("single", []):
		out.append(str(id))
	for id in mon.get("aoe", []):
		out.append(str(id))
	return out


func _apply_turn_indicators() -> void:
	## 현재 턴 유닛만 발밑 링·머리 위 ▼ 화살표로 강조하고 나머지는 차분한 톤으로 낮춘다.
	## ball_select 모드에서는 생존 적 전원을 탭 가능한 타깃 강조로 켜고 밝게 둔다.
	var live_phase := (phase == "combat" or phase == "ult_select" or phase == "ball_select") and not finished
	var ball_mode := phase == "ball_select" and not finished
	var active_ally := live_phase and current_side == "ally"
	var active_enemy := live_phase and current_side == "enemy" and not ball_mode
	for i in range(allies.size()):
		var a: Dictionary = allies[i]
		var v = a.get("view")
		if v == null or not is_instance_valid(v):
			continue
		v.set_targetable(false)
		var alive := int(a["mon"].get("hp", 0)) > 0
		if not alive:
			v.set_turn_indicator("none")
			v.set_dimmed(true)
		elif active_ally and i == current_idx:
			v.set_turn_indicator("ally")
			v.set_dimmed(false)
		else:
			v.set_turn_indicator("none")
			v.set_dimmed(live_phase)
	for i in range(enemies.size()):
		var e: Dictionary = enemies[i]
		var v = e.get("view")
		if v == null or not is_instance_valid(v):
			continue
		var alive := int(e["mon"].get("hp", 0)) > 0
		if not alive:
			v.set_turn_indicator("none")
			v.set_targetable(false)
			v.set_dimmed(true)
		elif ball_mode:
			v.set_turn_indicator("none")
			v.set_targetable(true)
			v.set_dimmed(false)
		elif active_enemy and i == current_idx:
			v.set_turn_indicator("enemy")
			v.set_targetable(false)
			v.set_dimmed(false)
		else:
			v.set_turn_indicator("none")
			v.set_targetable(false)
			v.set_dimmed(live_phase)


# ---- 턴 진행 (AV 개별 턴 큐) ----

func _select_ally(idx: int) -> void:
	## 현재 턴인 아군만 행동할 수 있다 — 다른 아군을 눌러 턴을 건너뛰는 동작은 무시.
	if phase != "combat" or turn_side != "player" or current_side != "ally":
		return
	if idx != current_idx or idx < 0 or idx >= allies.size():
		return
	selected_ally = idx
	_refresh_ui()


func _begin_next_turn() -> void:
	## AV가 가장 작은 생존 유닛 1마리를 현재 행동자로 잡고, 아군이면 입력 대기·적군이면 타이머 대기.
	if finished or phase != "combat":
		return
	var picked := BattleRules.advance_av_queue(_all_units())
	if picked.is_empty():
		current_unit = {}
		current_side = ""
		current_idx = -1
		return
	current_unit = picked
	current_side = str(picked.get("side", "ally"))
	current_idx = int(picked.get("idx", -1))
	enemy_timer = 0.0
	if current_side == "ally":
		turn_side = "player"
		selected_ally = current_idx
		var cds_v: Variant = picked.get("cds")
		if typeof(cds_v) == TYPE_DICTIONARY:
			BattleRules.tick_cooldowns(cds_v)
	else:
		turn_side = "enemy"
		selected_ally = -1
		enemy_timer = ENEMY_FIRST_DELAY
	_refresh_ui()


func _finish_unit_turn(unit: Dictionary) -> void:
	## 행동이 끝난 유닛만 av를 AV_BASE / spd로 되돌리고 다음 AV 1위에게 즉시 넘어간다.
	BattleRules.reset_unit_av(unit)
	current_unit = {}
	current_idx = -1
	_begin_next_turn()


func _trigger_ally_skill(sk_id: String) -> void:
	## index.html triggerAllySkill(): 단일은 첫 생존 적, 범위는 모든 생존 적.
	## 현재 턴인 아군(current_idx)만 행동할 수 있다.
	if phase != "combat" or turn_side != "player" or current_side != "ally" or finished:
		return
	var idx := current_idx
	if idx < 0 or idx >= allies.size():
		return
	var u: Dictionary = allies[idx]
	var mon: Dictionary = u["mon"]
	if int(mon.get("hp", 0)) <= 0:
		return
	if int(u["cds"].get(sk_id, 0)) > 0:
		return
	var living_e: Array[int] = []
	for i in range(enemies.size()):
		if int(enemies[i]["mon"].get("hp", 0)) > 0:
			living_e.append(i)
	if living_e.is_empty():
		return
	var sk: Dictionary = GameData.get_skill(sk_id)
	if sk.is_empty():
		return

	u["cds"][sk_id] = BattleRules.skill_cooldown_for(sk)
	var view = u.get("view")
	if view != null and is_instance_valid(view):
		view.lunge(Vector2(20.0, 0.0), 0.11 / float(speed))
	var kind := str(sk.get("kind", "single"))
	party_gauge = minf(_gauge_max(), party_gauge + _gauge_gain(kind))
	var el := str(sk.get("el", "neutral"))
	var col := _el_color(el)
	var power := float(sk.get("power", 20))

	if kind == "aoe":
		for ei in living_e:
			var e: Dictionary = enemies[ei]
			var res := BattleRules.do_side_dmg(mon, e["mon"], power, el)
			var dmg: int = int(res["dmg"])
			e["mon"]["hp"] = maxi(0, int(e["mon"].get("hp", 0)) - dmg)
			var ev = e.get("view")
			if ev != null and is_instance_valid(ev):
				ev.flash(0.22 / float(speed))
				ev.refresh_hp()
				if int(e["mon"].get("hp", 0)) <= 0:
					ev.visible = false
			_popup(Vector2(e["x"], e["y"] - 26.0), "%d%s" % [dmg, "!" if float(res["mult"]) > 1.1 else ""], col, 0.85, 13)
			_ring_fx(Vector2(e["x"], e["y"]), 62.0, col, 0.42 / float(speed))
		_shake = maxf(_shake, 3.2)
	else:
		var e2: Dictionary = enemies[living_e[0]]
		var res2 := BattleRules.do_side_dmg(mon, e2["mon"], power, el)
		var dmg2: int = int(res2["dmg"])
		e2["mon"]["hp"] = maxi(0, int(e2["mon"].get("hp", 0)) - dmg2)
		var ev2 = e2.get("view")
		if ev2 != null and is_instance_valid(ev2):
			ev2.flash(0.2 / float(speed))
			ev2.refresh_hp()
			if int(e2["mon"].get("hp", 0)) <= 0:
				ev2.visible = false
		_popup(Vector2(e2["x"], e2["y"] - 26.0), "%d%s" % [dmg2, "!" if float(res2["mult"]) > 1.1 else ""], col, 0.85, 13)
		_proj_fx(Vector2(u["x"], u["y"]), Vector2(e2["x"], e2["y"]), col, 0.26 / float(speed))
		_shake = maxf(_shake, 2.6 if float(res2["mult"]) > 1.1 else 1.5)

	_check_battle_outcome()
	if finished:
		return
	_finish_unit_turn(u)


func _process(delta: float) -> void:
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 16.0)
		if _shake > 0.2:
			_stage.position = Vector2((randf() - 0.5) * _shake * 3.0, (randf() - 0.5) * _shake * 3.0)
		else:
			_stage.position = Vector2.ZERO
	if phase != "combat" or finished:
		return
	if turn_side != "enemy" or current_side != "enemy":
		return
	enemy_timer -= delta * float(speed)
	if enemy_timer > 0.0:
		return
	var actor: Dictionary = {}
	if current_idx >= 0 and current_idx < enemies.size():
		actor = enemies[current_idx]
	if actor.is_empty() or int(actor["mon"].get("hp", 0)) <= 0:
		## 행동자가 그사이 쓰러졌면(포획 등) 건너뛰고 다음 턴으로.
		_begin_next_turn()
		return
	var living_idx: Array[int] = []
	for i in range(allies.size()):
		if int(allies[i]["mon"].get("hp", 0)) > 0:
			living_idx.append(i)
	if living_idx.is_empty():
		_check_battle_outcome()
		return
	var ev = actor.get("view")
	if ev != null and is_instance_valid(ev):
		ev.lunge(Vector2(-20.0, 0.0), 0.1 / float(speed))
	var target: Dictionary = allies[living_idx[randi() % living_idx.size()]]
	var e_sp: Dictionary = GameData.get_species(int(actor["mon"].get("speciesId", 1)))
	var el := str(e_sp.get("el", "neutral"))
	var res := BattleRules.do_side_dmg(actor["mon"], target["mon"], ENEMY_ATTACK_POWER, el)
	var dmg: int = int(res["dmg"])
	target["mon"]["hp"] = maxi(0, int(target["mon"].get("hp", 0)) - dmg)
	var tv = target.get("view")
	if tv != null and is_instance_valid(tv):
		tv.flash(0.18 / float(speed))
		tv.refresh_hp()
		if int(target["mon"].get("hp", 0)) <= 0:
			tv.visible = false
			tv.set_turn_indicator("none")
	party_gauge = minf(_gauge_max(), party_gauge + _gauge_gain("hit"))
	_proj_fx(Vector2(actor["x"], actor["y"]), Vector2(target["x"], target["y"]), Color("#ff7b7b"), 0.24 / float(speed))
	_popup(Vector2(target["x"], target["y"] - 22.0), str(dmg), Color("#ff9b9b"), 0.65, 13)
	_shake = maxf(_shake, 1.6)
	_check_battle_outcome()
	if finished:
		return
	_finish_unit_turn(actor)


# ---- 승리 / 패배 / 도망 ----

func _check_battle_outcome() -> void:
	if finished:
		return
	var living_e := 0
	for e in enemies:
		if int(e["mon"].get("hp", 0)) > 0:
			living_e += 1
	var living_a := 0
	for a in allies:
		if int(a["mon"].get("hp", 0)) > 0:
			living_a += 1
	if living_e == 0:
		finished = true
		_win_wild_battle()
	elif living_a == 0:
		finished = true
		_show_msg("출전 파티가 모두 쓰러졌어요... 치유의 샘으로 복귀합니다.", _on_defeat_confirm)


func _win_wild_battle() -> void:
	## index.html winWildBattle(): EXP Σ(lv×14) · 골드 Σ(lv×24) · 생존 아군 신뢰도 +1 · 레벨업.
	var exp_total := 0
	var gold := 0
	for e in enemies:
		var lv := int(e["mon"].get("level", 1))
		exp_total += lv * 14
		gold += lv * 24
	GameState.add_gold(gold)
	var learned_notes: Array[String] = []
	for a in allies:
		if int(a["mon"].get("hp", 0)) <= 0:
			continue
		BattleRules.add_exp(a["mon"], exp_total)
		BattleRules.gain_trust(a["mon"], 1)
		var lvl_res: Dictionary = BattleRules.process_level_ups_with_unlocks(a["mon"])
		var learned: Array = lvl_res.get("learned_skills", [])
		if not learned.is_empty():
			var mon_name := str(a["mon"].get("name", "몬스터"))
			for raw_id in learned:
				var sk: Dictionary = GameData.get_skill(str(raw_id))
				learned_notes.append("%s [%s] 습득!" % [mon_name, str(sk.get("name", str(raw_id)))])
	GameState.party_changed.emit()
	GameState.save_game()
	var text := "전투 승리! (%d마리 처치) · +%dEXP · +%dG · 신뢰도 UP!" % [enemies.size(), exp_total, gold]
	var lines: Array[String] = [text]
	var learned_summary := BattleRules.summarize_learned_notes(learned_notes)
	if learned_summary != "":
		lines.append(learned_summary)
	_show_msg("\n".join(lines), _on_win_confirm)


func _on_win_confirm() -> void:
	_finish({"result": "win"})


func _on_defeat_confirm() -> void:
	## index.html: 전멸 시 금빛마을 스폰으로 복귀 + 파티 회복.
	var tw: Dictionary = GameData.get_town("gold")
	var spawn: Array = tw.get("spawn", [14, 34])
	GameState.tx = int(spawn[0])
	GameState.ty = int(spawn[1])
	GameState.dir = "down"
	BattleRules.heal_party()
	GameState.save_game()
	_finish({"result": "defeat"})


func _flee() -> void:
	if finished:
		return
	finished = true
	_finish({"result": "flee"})


func _finish(result: Dictionary) -> void:
	finished = true
	battle_finished.emit(result)


func _show_msg(text: String, cb: Callable) -> void:
	phase = "msg"
	msg_text = text
	msg_callback = cb
	_refresh_ui()


func _advance_msg() -> void:
	if phase != "msg":
		return
	var cb := msg_callback
	msg_callback = Callable()
	if cb.is_valid():
		cb.call()


# ---- 포획 (별빛볼 대상 지정 → 투척) ----

func _living_enemy_idxs() -> Array[int]:
	var out: Array[int] = []
	for i in range(enemies.size()):
		if int(enemies[i]["mon"].get("hp", 0)) > 0:
			out.append(i)
	return out


func _can_enter_ball_select() -> bool:
	if finished or phase != "combat":
		return false
	if turn_side != "player" or current_side != "ally":
		return false
	if int(GameState.bag.get("ball", 0)) <= 0:
		return false
	return not _living_enemy_idxs().is_empty()


func _on_ball_button_pressed() -> void:
	## 볼(N) 버튼: combat이면 대상 지정 모드로 진입, ball_select이면 취소.
	if phase == "ball_select":
		_cancel_ball_select()
	else:
		_enter_ball_select()


func _enter_ball_select() -> void:
	## 별빛볼 대상 지정 모드 — 아군 턴 · 볼 1개 이상 · 생존 적 있을 때만 진입. 턴·볼은 소모하지 않는다.
	if not _can_enter_ball_select():
		if phase == "combat" and not finished and turn_side == "player" and current_side == "ally" and int(GameState.bag.get("ball", 0)) <= 0:
			_toast("별빛볼이 없어요!")
		return
	ball_target_idx = -1
	phase = "ball_select"
	_refresh_ui()


func _cancel_ball_select() -> void:
	## 대상 지정 취소 — 볼도 턴도 소모하지 않고 원래 combat 대기로 복귀.
	if phase != "ball_select":
		return
	ball_target_idx = -1
	phase = "combat"
	_refresh_ui()


func _enemy_at_point(point: Vector2) -> int:
	## 화면 좌표(point, 배틀 루트 로컬)에서 가장 가까운 생존 적 인덱스. 없으면 -1.
	var p := point - _stage.position
	var best := -1
	var best_d := INF
	for i in range(enemies.size()):
		var e: Dictionary = enemies[i]
		if int(e["mon"].get("hp", 0)) <= 0:
			continue
		var ex := float(e["x"])
		var ey := float(e["y"])
		## 몸통 + 머리 위 HP바·화살표 + 발밑 링까지 포함하는 터치 영역
		if absf(p.x - ex) > 32.0 or p.y < ey - 54.0 or p.y > ey + 30.0:
			continue
		var d := absf(p.x - ex) + absf(p.y - (ey - 8.0))
		if d < best_d:
			best_d = d
			best = i
	return best


func _gui_input(event: InputEvent) -> void:
	## ball_select 모드에서 적 유닛을 직접 탭하면 그 적을 대상으로 볼을 던진다.
	if phase != "ball_select" or finished:
		return
	var pos := Vector2.INF
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			pos = mb.position
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			pos = st.position
	if pos == Vector2.INF:
		return
	var hit := _enemy_at_point(pos)
	if hit >= 0:
		accept_event()
		_throw_ball_at(hit)


func _throw_ball_at(enemy_idx: int) -> void:
	## ball_select 모드에서 지정한 적 1마리에게 별빛볼을 던진다.
	## 성공·실패와 무관하게 볼 1개와 현재 턴 아군의 턴을 소모한다.
	if phase != "ball_select" or finished:
		return
	if current_side != "ally" or current_idx < 0 or current_idx >= allies.size():
		return
	if enemy_idx < 0 or enemy_idx >= enemies.size():
		return
	var target: Dictionary = enemies[enemy_idx]
	var tmon: Dictionary = target["mon"]
	if int(tmon.get("hp", 0)) <= 0:
		return
	if not GameState.use_bag_item("ball", 1):
		ball_target_idx = -1
		phase = "combat"
		_toast("별빛볼이 없어요!")
		_refresh_ui()
		return
	var actor: Dictionary = current_unit
	ball_target_idx = enemy_idx
	phase = "combat"
	var max_hp := maxf(1.0, float(tmon.get("maxHp", 1)))
	var rate := minf(CATCH_MAX, CATCH_BASE + (1.0 - float(tmon.get("hp", 0)) / max_hp) * CATCH_HP_BONUS)
	_ball_throw_fx(Vector2(target["x"], target["y"]))

	if randf() < rate:
		if typeof(GameState.dex.get("caught")) != TYPE_DICTIONARY:
			GameState.dex["caught"] = {}
		GameState.dex["caught"][str(tmon.get("speciesId", 0))] = true
		var caught: Dictionary = tmon.duplicate(true)
		caught["hp"] = maxi(1, int(caught.get("hp", 1)))
		BattleRules.normalize_mon(caught)
		GameState.add_mon(caught)
		tmon["hp"] = 0
		var tv = target.get("view")
		if tv != null and is_instance_valid(tv):
			tv.set_targetable(false)
			tv.visible = false
			tv.set_turn_indicator("none")
			tv.refresh_hp()
		GameState.save_game()
		_toast("%s 테이밍 성공! (덱 %d마리)" % [str(tmon.get("name", "몬스터")), GameState.party.size()])
	else:
		_toast("잇! %s 저항!" % str(tmon.get("name", "몬스터")))
	_check_battle_outcome()
	if finished:
		return
	## 성공·실패 모두 현재 턴 아군의 턴을 소모하고 AV 큐의 다음 유닛으로 넘어간다.
	_finish_unit_turn(actor)


# ---- 합동 궁극기 (index.html fireFusionUltimate / resolveFusionUlt) ----

func _enter_ult_select() -> void:
	if phase != "combat" or party_gauge < _gauge_max() or finished:
		return
	ult_picked.clear()
	for i in range(allies.size()):
		if int(allies[i]["mon"].get("hp", 0)) > 0:
			ult_picked.append(i)
	phase = "ult_select"
	_refresh_ui()


func _cancel_ult_select() -> void:
	if phase != "ult_select":
		return
	phase = "combat"
	_refresh_ui()


func _toggle_ult_pick(i: int) -> void:
	if phase != "ult_select":
		return
	if ult_picked.has(i):
		ult_picked.erase(i)
	else:
		if i >= 0 and i < allies.size() and int(allies[i]["mon"].get("hp", 0)) > 0:
			ult_picked.append(i)
	_refresh_ui()


func _fire_ult_all() -> void:
	var all_idxs: Array[int] = []
	for i in range(allies.size()):
		all_idxs.append(i)
	_fire_ult(all_idxs)


func _fire_ult(indices: Array) -> void:
	if party_gauge < _gauge_max() or finished:
		return
	var selected: Array[Dictionary] = []
	for raw_i in indices:
		var i := int(raw_i)
		if i >= 0 and i < allies.size() and int(allies[i]["mon"].get("hp", 0)) > 0:
			selected.append(allies[i])
	if selected.is_empty():
		return
	var mons: Array = []
	for u in selected:
		mons.append(u["mon"])
	var ult := BattleRules.resolve_fusion_ult(mons)
	var living_e: Array[int] = []
	for i in range(enemies.size()):
		if int(enemies[i]["mon"].get("hp", 0)) > 0:
			living_e.append(i)
	if living_e.is_empty():
		return

	party_gauge = 0.0
	phase = "combat"
	_show_ult_banner(ult)
	for u in selected:
		var v = u.get("view")
		if v != null and is_instance_valid(v):
			v.lunge(Vector2(28.0, 0.0), 0.2)

	var ud: Dictionary = GameData.fusion_ults.get("ultDamage", {})
	var power_base := float(ud.get("powerBase", 45))
	var power_per := float(ud.get("powerPerUnit", 18))
	var atk_weight := float(ud.get("atkWeight", 0.9))
	var power_weight := float(ud.get("powerWeight", 0.55))
	var var_min := float(ud.get("varianceMin", 0.92))
	var var_max := float(ud.get("varianceMax", 1.08))
	var min_dmg := int(ud.get("minDamage", 12))
	var ult_mult := float(ult.get("mult", 1.42))
	var avg_atk := 0.0
	for u in selected:
		avg_atk += float(u["mon"].get("atk", 5))
	avg_atk /= float(selected.size())
	var total_power := float(round((power_base + float(selected.size()) * power_per) * ult_mult))
	var col1: Color = Color.from_string(str(ult.get("col1", "#facc15")), UiKit.COLOR_GOLD)
	var col2: Color = Color.from_string(str(ult.get("col2", "#38bdf8")), UiKit.COLOR_CYAN)

	for ei in living_e:
		var e: Dictionary = enemies[ei]
		var dmg := maxi(min_dmg, int(round((avg_atk * atk_weight + total_power * power_weight) * ult_mult * randf_range(var_min, var_max))))
		e["mon"]["hp"] = maxi(0, int(e["mon"].get("hp", 0)) - dmg)
		var ev = e.get("view")
		if ev != null and is_instance_valid(ev):
			ev.flash(0.42)
			ev.refresh_hp()
			if int(e["mon"].get("hp", 0)) <= 0:
				ev.visible = false
		_popup(Vector2(e["x"], e["y"] - 30.0), "%d!!" % dmg, col1, 1.15, 17)
		_ring_fx(Vector2(e["x"], e["y"]), 84.0, col1, 0.85)
		_ring_fx(Vector2(e["x"], e["y"]), 48.0, col2, 0.6)
	_shake = maxf(_shake, 6.5)
	_check_battle_outcome()
	if not finished:
		_refresh_ui()


# ---- UI ----

func _clear_ui() -> void:
	UiKit.clear_children(_ui_root)
	_gauge_label = null
	_gauge_bar = null
	_timeline = null


func _refresh_ui() -> void:
	_apply_turn_indicators()
	_clear_ui()
	match phase:
		"deploy":
			_build_deploy_ui()
		"combat":
			_build_combat_ui()
		"ult_select":
			_build_combat_ui()
			_build_ult_select_ui()
		"ball_select":
			_build_combat_ui()
			_build_ball_select_ui()
		"msg":
			_build_msg_ui()


func _make_skin_panel(border: Color, bg: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiKit.style_box(border, 1, 12, bg, 8, 6))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _build_deploy_ui() -> void:
	## index.html renderBattleUI() deploy 단계: 적군 확인 + 아군 최대 5마리 편성 + 도망.
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.035, 0.05, 0.8)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var outer := MarginContainer.new()
	outer.add_theme_constant_override("margin_left", 12)
	outer.add_theme_constant_override("margin_right", 12)
	outer.add_theme_constant_override("margin_top", 8)
	outer.add_theme_constant_override("margin_bottom", 8)
	root.add_child(outer)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var window := PanelContainer.new()
	window.mouse_filter = Control.MOUSE_FILTER_STOP
	window.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 16, UiKit.COLOR_PANEL_BG, 10, 8))
	outer.add_child(window)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	window.add_child(column)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	column.add_child(title_row)
	var title := UiKit.make_label("야생 조우! 전황 확인 & 파티 편성", 14, UiKit.COLOR_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_row.add_child(title)
	var run_btn := UiKit.make_button("도망")
	run_btn.add_theme_font_size_override("font_size", 10)
	run_btn.pressed.connect(_flee)
	title_row.add_child(run_btn)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)

	# ---- 좌: 출현 적군 ----
	var left := _make_skin_panel(Color(248.0 / 255.0, 113.0 / 255.0, 113.0 / 255.0, 0.45), Color(0.725, 0.11, 0.11, 0.18))
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.46
	body.add_child(left)
	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 4)
	left.add_child(left_col)
	left_col.add_child(UiKit.make_label("출현 적군 (%d마리)" % enemies.size(), 10, Color("#fca5a5")))
	var e_grid := GridContainer.new()
	e_grid.columns = 3
	e_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e_grid.add_theme_constant_override("h_separation", 4)
	e_grid.add_theme_constant_override("v_separation", 4)
	left_col.add_child(e_grid)
	for e in enemies:
		e_grid.add_child(_make_enemy_mini_card(e["mon"]))

	# ---- 우: 출전 파티 편성 ----
	var right := _make_skin_panel(Color(0.98, 0.8, 0.08, 0.38), Color(0.98, 0.8, 0.08, 0.10))
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.54
	body.add_child(right)
	var right_col := VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 4)
	right.add_child(right_col)
	right_col.add_child(UiKit.make_label("내 출전 파티 편성 (%d/5 · 탭해서 선택/해제)" % picked_idxs.size(), 10, UiKit.COLOR_GOLD_SOFT))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(scroll)
	var p_grid := GridContainer.new()
	p_grid.columns = 2
	p_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_grid.add_theme_constant_override("h_separation", 5)
	p_grid.add_theme_constant_override("v_separation", 5)
	scroll.add_child(p_grid)
	for i in range(GameState.party.size()):
		if int(GameState.party[i].get("hp", 0)) <= 0:
			continue
		p_grid.add_child(_make_deploy_party_card(i))

	# ---- 하단: 안내 + 전투 시작 ----
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	column.add_child(bottom)
	var tip := UiKit.make_label("출전은 최대 5마리 · 적을 모두 쓰러뜨리면 승리!", 9, UiKit.COLOR_TEXT_DIM)
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bottom.add_child(tip)
	var start_btn := UiKit.make_button("전투 시작 (%d vs %d)" % [picked_idxs.size(), enemies.size()], true)
	start_btn.add_theme_font_size_override("font_size", 12)
	start_btn.custom_minimum_size = Vector2(170, 30)
	start_btn.disabled = picked_idxs.is_empty()
	start_btn.pressed.connect(_begin_combat_phase)
	bottom.add_child(start_btn)


func _make_enemy_mini_card(mon: Dictionary) -> PanelContainer:
	var sid := int(mon.get("speciesId", 1))
	var sp: Dictionary = GameData.get_species(sid)
	var el_id := str(sp.get("el", "neutral"))
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 66)
	card.add_theme_stylebox_override("panel", UiKit.style_box(Color(248.0 / 255.0, 113.0 / 255.0, 113.0 / 255.0, 0.6), 1, 10,
		Color(0.5, 0.11, 0.11, 0.28), 4, 3))
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 0)
	card.add_child(col)
	var center := CenterContainer.new()
	col.add_child(center)
	center.add_child(_sprite_rect(sid, 30.0))
	var name_label := UiKit.make_label(str(mon.get("name", "?")), 9, UiKit.COLOR_TEXT)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(name_label)
	var meta := UiKit.make_label("Lv.%d" % int(mon.get("level", 1)), 8, UiKit.COLOR_TEXT_MUTED)
	meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(meta)
	var pill_row := CenterContainer.new()
	col.add_child(pill_row)
	pill_row.add_child(_el_pill(el_id, 7))
	return card


func _make_deploy_party_card(party_idx: int) -> PanelContainer:
	var mon: Dictionary = GameState.party[party_idx]
	var sid := int(mon.get("speciesId", 1))
	var sp: Dictionary = GameData.get_species(sid)
	var el_id := str(sp.get("el", "neutral"))
	var picked: bool = picked_idxs.has(party_idx)
	var dead: bool = int(mon.get("hp", 0)) <= 0
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 48)
	var border: Color = UiKit.COLOR_GOLD if picked else UiKit.COLOR_BORDER_SOFT
	var bg: Color = Color(0.98, 0.8, 0.08, 0.16) if picked else UiKit.COLOR_CARD_BG
	var normal := UiKit.style_box(border, 2 if picked else 1, 10, bg, 6, 4)
	var hover := UiKit.style_box(UiKit.COLOR_CYAN, 2, 10, UiKit.COLOR_CARD_BG_HOVER, 6, 4)
	card.add_theme_stylebox_override("panel", normal)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	var sprite := _sprite_rect(sid, 36.0)
	if dead:
		sprite.modulate = Color(0.4, 0.4, 0.4, 0.8)
	row.add_child(sprite)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 3)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(top)
	var name_label := UiKit.make_label("%s%s Lv.%d" % ["▶ " if picked else "", str(mon.get("name", "?")), int(mon.get("level", 1))],
		9, UiKit.COLOR_TEXT)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(name_label)
	top.add_child(_el_pill(el_id, 7))
	var hp := int(mon.get("hp", 0))
	var max_hp := maxi(1, int(mon.get("maxHp", 1)))
	var ratio := float(hp) / float(max_hp)
	var hp_col: Color = UiKit.COLOR_HP_FILL if ratio > 0.5 else (UiKit.COLOR_GOLD if ratio > 0.25 else UiKit.COLOR_RED)
	var bar := UiKit.make_bar(float(hp), float(max_hp), hp_col, 4.0)
	info.add_child(bar)

	UiKit.ignore_mouse_recursive(card)
	UiKit.set_hover_style(card, normal, hover)
	var bound_idx := party_idx
	UiKit.attach_click(card, func() -> void: _toggle_pick(bound_idx))
	return card


func _toggle_pick(party_idx: int) -> void:
	var pos := picked_idxs.find(party_idx)
	if pos >= 0:
		picked_idxs.remove_at(pos)
	elif picked_idxs.size() < 5:
		picked_idxs.append(party_idx)
	else:
		_toast("최대 5마리까지 출전 가능!")
		return
	_refresh_ui()


func _sprite_rect(species_id: int, px: float) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(px, px)
	rect.size = Vector2(px, px)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var path := "res://assets/sprites/m%d.png" % species_id
	if ResourceLoader.exists(path):
		rect.texture = load(path)
	return rect


func _build_combat_ui() -> void:
	# 상단 중앙: 다음 6턴 순서 타임라인 바(AV 시뮬레이션)
	_build_turn_timeline()

	# 좌상단 상태 칩
	var living_e := 0
	for e in enemies:
		if int(e["mon"].get("hp", 0)) > 0:
			living_e += 1
	var chip := _make_skin_panel(UiKit.COLOR_BORDER_FAINT, Color(0.063, 0.086, 0.11, 0.72))
	chip.position = Vector2(8.0, 6.0)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chip_label := UiKit.make_label("야생 전투 · 적 %d마리 생존" % living_e, 10, UiKit.COLOR_TEXT)
	chip.add_child(chip_label)
	_ui_root.add_child(chip)

	# 하단 도크
	var dock := PanelContainer.new()
	dock.name = "Dock"
	dock.mouse_filter = Control.MOUSE_FILTER_STOP
	dock.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 14, Color(0.063, 0.086, 0.11, 0.9), 8, 5))
	_ui_root.add_child(dock)
	dock.anchor_left = 0.0
	dock.anchor_right = 1.0
	dock.anchor_top = 1.0
	dock.anchor_bottom = 1.0
	dock.offset_left = 8.0
	dock.offset_right = -8.0
	dock.offset_top = -134.0
	dock.offset_bottom = -4.0

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	dock.add_child(column)

	# ---- 파티 게이지 줄 ----
	var gauge_row := HBoxContainer.new()
	gauge_row.add_theme_constant_override("separation", 5)
	column.add_child(gauge_row)
	_gauge_label = UiKit.make_label("%d%%" % int(round(party_gauge)), 10, UiKit.COLOR_GOLD)
	_gauge_label.custom_minimum_size = Vector2(42, 0)
	gauge_row.add_child(_gauge_label)
	_gauge_bar = UiKit.make_bar(party_gauge, _gauge_max(), UiKit.COLOR_GOLD, 8.0)
	_gauge_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gauge_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gauge_row.add_child(_gauge_bar)
	var ult_btn := UiKit.make_button("궁극기", true)
	ult_btn.add_theme_font_size_override("font_size", 10)
	ult_btn.disabled = party_gauge < _gauge_max() or turn_side != "player" or phase != "combat"
	ult_btn.pressed.connect(_enter_ult_select)
	gauge_row.add_child(ult_btn)
	var speed_btn := UiKit.make_button("%dx" % speed)
	speed_btn.add_theme_font_size_override("font_size", 10)
	speed_btn.pressed.connect(_toggle_speed)
	gauge_row.add_child(speed_btn)
	var ball_btn := UiKit.make_button("볼(%d)" % int(GameState.bag.get("ball", 0)))
	ball_btn.name = "BallButton"
	ball_btn.add_theme_font_size_override("font_size", 10)
	var can_ball := false
	if not finished and int(GameState.bag.get("ball", 0)) > 0:
		if phase == "ball_select":
			can_ball = true
		elif phase == "combat" and turn_side == "player" and current_side == "ally" and not _living_enemy_idxs().is_empty():
			can_ball = true
	ball_btn.disabled = not can_ball
	ball_btn.pressed.connect(_on_ball_button_pressed)
	gauge_row.add_child(ball_btn)
	var run_btn := UiKit.make_button("도망")
	run_btn.add_theme_font_size_override("font_size", 10)
	run_btn.pressed.connect(_flee)
	gauge_row.add_child(run_btn)

	# ---- 아군 카드 줄 ----
	var cards_row := HBoxContainer.new()
	cards_row.add_theme_constant_override("separation", 4)
	column.add_child(cards_row)
	for i in range(allies.size()):
		cards_row.add_child(_make_ally_card(i))

	# ---- 스킬 스트립 ----
	var skill_row := HBoxContainer.new()
	skill_row.add_theme_constant_override("separation", 4)
	column.add_child(skill_row)
	if selected_ally >= 0 and selected_ally < allies.size():
		var sel: Dictionary = allies[selected_ally]
		for sk_id in _ally_skill_ids(sel["mon"]):
			skill_row.add_child(_make_skill_button(str(sk_id), sel))


## ball_select 모드 안내 배치: 상단 6턴 바 바로 아래 여백에 놓아 유닛을 가리지 않는다.
func _build_ball_select_ui() -> void:
	var center := CenterContainer.new()
	center.name = "BallSelectBanner"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.anchor_left = 0.0
	center.anchor_right = 1.0
	center.anchor_top = 0.0
	center.offset_top = 56.0
	center.offset_bottom = 92.0
	_ui_root.add_child(center)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_CYAN, 2, 12, Color(0.04, 0.07, 0.1, 0.94), 10, 3))
	center.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var guide := UiKit.make_label("포획할 적을 선택하세요", 10, UiKit.COLOR_TEXT)
	guide.name = "BallSelectGuide"
	guide.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(guide)
	var cancel_btn := UiKit.make_button("취소")
	cancel_btn.name = "BallCancelButton"
	cancel_btn.add_theme_font_size_override("font_size", 9)
	cancel_btn.custom_minimum_size = Vector2(46, 22)
	cancel_btn.pressed.connect(_cancel_ball_select)
	row.add_child(cancel_btn)


func _build_turn_timeline() -> void:
	## 상단 중앙 컴팩트 턴 순서 바 — preview_turn_order()의 실제 AV 시뮬레이션 결과 6칸.
	## 맨 앞 칸이 현재 턴(더 크고 밝은 골드 테두리), 아군은 시안·적군은 레드 테두리.
	var order := BattleRules.preview_turn_order(_all_units(), TURN_PREVIEW_COUNT)
	if order.is_empty():
		return
	var center := CenterContainer.new()
	center.name = "TurnTimeline"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.anchor_left = 0.0
	center.anchor_right = 1.0
	center.anchor_top = 0.0
	center.anchor_bottom = 0.0
	center.offset_top = 4.0
	center.offset_bottom = 54.0
	_ui_root.add_child(center)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 12, Color(0.063, 0.086, 0.11, 0.84), 10, 4))
	center.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	for k in range(order.size()):
		var u: Dictionary = order[k]
		row.add_child(_make_timeline_slot(u, k == 0, k))
	_timeline = center


func _make_timeline_slot(u: Dictionary, is_current: bool, slot_idx: int) -> PanelContainer:
	var mon: Dictionary = u.get("mon", {})
	var sid := int(mon.get("speciesId", 1))
	var is_ally := str(u.get("side", "ally")) == "ally"
	var side_col: Color = Color("#38bdf8") if is_ally else Color("#f87171")
	var border: Color = Color("#facc15") if is_current else side_col
	var bg_alpha := 0.38 if is_current else 0.16
	var bg := Color(side_col.r, side_col.g, side_col.b, bg_alpha)
	var px := 36.0 if is_current else 26.0
	var slot := PanelContainer.new()
	slot.name = "TimelineSlot%d" % slot_idx
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.custom_minimum_size = Vector2(px, px)
	slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slot.add_theme_stylebox_override("panel", UiKit.style_box(border, 3 if is_current else 2, 8 if is_current else 6, bg, 3, 2))
	slot.add_child(_sprite_rect(sid, px - 8.0))
	return slot


func _make_ally_card(i: int) -> PanelContainer:
	var a: Dictionary = allies[i]
	var mon: Dictionary = a["mon"]
	var sid := int(mon.get("speciesId", 1))
	var sp: Dictionary = GameData.get_species(sid)
	var el_id := str(sp.get("el", "neutral"))
	var dead: bool = int(mon.get("hp", 0)) <= 0
	var is_turn: bool = not dead and current_side == "ally" and i == current_idx and (phase == "combat" or phase == "ult_select" or phase == "ball_select")
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 44)
	var border: Color = UiKit.COLOR_GOLD if is_turn else (UiKit.COLOR_BORDER_FAINT if dead else UiKit.COLOR_BORDER_SOFT)
	var bg: Color = Color(0.98, 0.8, 0.08, 0.30) if is_turn else UiKit.COLOR_CARD_BG
	var normal := UiKit.style_box(border, 3 if is_turn else 1, 9, bg, 5, 3)
	if is_turn:
		normal.shadow_color = Color(0.98, 0.8, 0.08, 0.35)
		normal.shadow_size = 4
	card.add_theme_stylebox_override("panel", normal)
	if not is_turn:
		## 현재 턴이 아닌 카드는 차분한 톤으로 낮춰 현재 턴 카드와 대비.
		card.modulate = Color(0.64, 0.68, 0.76, 0.8 if dead else 0.92)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 3)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var name_label := UiKit.make_label("%s%s Lv.%d" % ["▶ " if is_turn else "", str(mon.get("name", "?")), int(mon.get("level", 1))], 9,
		UiKit.COLOR_GOLD_SOFT if is_turn else (UiKit.COLOR_TEXT_DIM if dead else UiKit.COLOR_TEXT))
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(name_label)
	top.add_child(_el_pill(el_id, 7))
	var hp := int(mon.get("hp", 0))
	var max_hp := maxi(1, int(mon.get("maxHp", 1)))
	var ratio := float(hp) / float(max_hp)
	var bar_col: Color = UiKit.COLOR_HP_FILL if ratio > 0.5 else (UiKit.COLOR_GOLD if ratio > 0.25 else UiKit.COLOR_RED)
	if dead:
		bar_col = Color(0.35, 0.35, 0.35, 0.8)
	v.add_child(UiKit.make_bar(float(hp), float(max_hp), bar_col, 4.0))

	UiKit.ignore_mouse_recursive(card)
	if is_turn:
		var hover := UiKit.style_box(UiKit.COLOR_GOLD_SOFT, 3, 9, Color(0.98, 0.8, 0.08, 0.38), 5, 3)
		UiKit.set_hover_style(card, normal, hover)
		var bound_i := i
		UiKit.attach_click(card, func() -> void: _select_ally(bound_i))
	return card


func _make_skill_button(sk_id: String, ally: Dictionary) -> Button:
	## 스킬 버튼: 원소색 왼쪽→오른쪽 채움 게이지(ProgressBar + StyleBoxFlat) · 턴 쿨타임 표시.
	## 부제: "단일 · 위력 35 · READY" / "범위 · 위력 28 · 쿨 1턴" — 위력은 BattleRules.do_side_dmg에 그대로 쓰이는 skill.power 값.
	var sk: Dictionary = GameData.get_skill(sk_id)
	var kind := str(sk.get("kind", "single"))
	var max_cd := BattleRules.skill_cooldown_for(sk)
	var cd := int(ally["cds"].get(sk_id, 0))
	var alive := int(ally["mon"].get("hp", 0)) > 0
	var ready := cd <= 0 and alive and phase == "combat"
	var el_col := _el_color(str(sk.get("el", "neutral")))

	var btn := Button.new()
	btn.name = "Skill_%s" % sk_id
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 40)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.disabled = not ready
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var border: Color = el_col if ready else UiKit.COLOR_BORDER_FAINT
	var bg: Color = Color(el_col.r, el_col.g, el_col.b, 0.2) if ready else Color(0.04, 0.06, 0.085, 0.6)
	btn.add_theme_stylebox_override("normal", UiKit.style_box(border, 1, 8, bg, 2, 1))
	btn.add_theme_stylebox_override("hover", UiKit.style_box(UiKit.COLOR_CYAN, 2, 8, UiKit.COLOR_CARD_BG_HOVER, 2, 1))
	btn.add_theme_stylebox_override("pressed", UiKit.style_box(UiKit.COLOR_GOLD, 2, 8, Color(0.98, 0.8, 0.08, 0.3), 2, 1))
	btn.add_theme_stylebox_override("disabled", UiKit.style_box(UiKit.COLOR_BORDER_FAINT, 1, 8, Color(0.04, 0.06, 0.085, 0.6), 2, 1))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if ready:
		var bound_id := sk_id
		btn.pressed.connect(func() -> void: _trigger_ally_skill(bound_id))

	var name_label := UiKit.make_label(str(sk.get("name", sk_id)), 10, UiKit.COLOR_TEXT if ready else UiKit.COLOR_TEXT_DIM)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(name_label)
	name_label.anchor_left = 0.0
	name_label.anchor_right = 1.0
	name_label.anchor_top = 0.0
	name_label.anchor_bottom = 1.0
	name_label.offset_left = 2.0
	name_label.offset_right = -2.0
	name_label.offset_top = 1.0
	name_label.offset_bottom = -13.0

	var cd_text := "READY" if cd <= 0 else "쿨 %d턴" % cd
	var power_text := "위력 %d" % int(round(float(sk.get("power", 20))))
	var sub_label := UiKit.make_label("%s · %s · %s" % ["범위" if kind == "aoe" else "단일", power_text, cd_text], 7,
		UiKit.COLOR_GOLD_SOFT if ready else UiKit.COLOR_TEXT_DIM)
	sub_label.name = "Sub"
	sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(sub_label)
	sub_label.anchor_left = 0.0
	sub_label.anchor_right = 1.0
	sub_label.anchor_top = 1.0
	sub_label.anchor_bottom = 1.0
	sub_label.offset_left = 2.0
	sub_label.offset_right = -2.0
	sub_label.offset_top = -16.0
	sub_label.offset_bottom = -7.0

	var fill_pct := 100.0
	if cd > 0:
		fill_pct = clampf((1.0 - float(cd) / float(maxi(1, max_cd))) * 100.0, 0.0, 100.0)
		fill_pct = float(int(round(fill_pct)))
	var fill_bar := ProgressBar.new()
	fill_bar.show_percentage = false
	fill_bar.min_value = 0.0
	fill_bar.max_value = 100.0
	fill_bar.value = fill_pct
	fill_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill_bar.add_theme_stylebox_override("background", _flat_bar_style(Color(0.0, 0.0, 0.0, 0.45)))
	fill_bar.add_theme_stylebox_override("fill", _flat_bar_style(el_col))
	btn.add_child(fill_bar)
	fill_bar.anchor_left = 0.0
	fill_bar.anchor_right = 1.0
	fill_bar.anchor_top = 1.0
	fill_bar.anchor_bottom = 1.0
	fill_bar.offset_left = 3.0
	fill_bar.offset_right = -3.0
	fill_bar.offset_top = -6.0
	fill_bar.offset_bottom = -3.0
	return btn


func _flat_bar_style(col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(2)
	return sb


func _build_ult_select_ui() -> void:
	## index.html ultSelect 단계: 참여 아군 선택 → 예상 궁극기 미리보기.
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui_root.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.035, 0.05, 0.72)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(440, 0)
	panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_GOLD, 2, 14, UiKit.COLOR_PANEL_BG, 12, 10))
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	column.add_child(title_row)
	var title := UiKit.make_label("합동 궁극기 조합 선택", 14, UiKit.COLOR_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	var back_btn := UiKit.make_button("취소")
	back_btn.add_theme_font_size_override("font_size", 10)
	back_btn.pressed.connect(_cancel_ult_select)
	title_row.add_child(back_btn)

	var sel_mons: Array = []
	for raw_i in ult_picked:
		var i := int(raw_i)
		if i >= 0 and i < allies.size() and int(allies[i]["mon"].get("hp", 0)) > 0:
			sel_mons.append(allies[i]["mon"])
	var preview_text := "참여할 도트몬을 고르세요!"
	if not sel_mons.is_empty():
		var ult := BattleRules.resolve_fusion_ult(sel_mons)
		preview_text = "예상 발동: %s (위력 ×%.2f)" % [str(ult.get("name", "")), float(ult.get("mult", 1.0))]
	var preview := UiKit.make_label(preview_text, 10, UiKit.COLOR_GOLD_SOFT)
	column.add_child(preview)

	var cards_row := HBoxContainer.new()
	cards_row.add_theme_constant_override("separation", 5)
	column.add_child(cards_row)
	for i in range(allies.size()):
		var a: Dictionary = allies[i]
		if int(a["mon"].get("hp", 0)) <= 0:
			continue
		var on: bool = ult_picked.has(i)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 34)
		b.add_theme_font_size_override("font_size", 10)
		b.text = "%s%s" % ["▶ " if on else "", str(a["mon"].get("name", "?"))]
		var border := UiKit.COLOR_GOLD if on else UiKit.COLOR_BORDER_SOFT
		var bg := Color(0.98, 0.8, 0.08, 0.25) if on else Color(1.0, 1.0, 1.0, 0.08)
		b.add_theme_stylebox_override("normal", UiKit.style_box(border, 2 if on else 1, 9, bg, 6, 4))
		b.add_theme_stylebox_override("hover", UiKit.style_box(UiKit.COLOR_CYAN, 2, 9, UiKit.COLOR_CARD_BG_HOVER, 6, 4))
		b.add_theme_stylebox_override("pressed", UiKit.style_box(UiKit.COLOR_GOLD, 2, 9, Color(0.98, 0.8, 0.08, 0.35), 6, 4))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.add_theme_color_override("font_color", UiKit.COLOR_TEXT)
		b.add_theme_color_override("font_hover_color", UiKit.COLOR_TEXT)
		b.add_theme_color_override("font_pressed_color", UiKit.COLOR_TEXT)
		var bound_i := i
		b.pressed.connect(func() -> void: _toggle_ult_pick(bound_i))
		cards_row.add_child(b)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	column.add_child(btn_row)
	var all_btn := UiKit.make_button("전체 선택 발동!", true)
	all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	all_btn.add_theme_font_size_override("font_size", 11)
	all_btn.pressed.connect(_fire_ult_all)
	btn_row.add_child(all_btn)
	var fire_btn := UiKit.make_button("선택 조합 발동", true)
	fire_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fire_btn.add_theme_font_size_override("font_size", 11)
	fire_btn.disabled = sel_mons.is_empty()
	fire_btn.pressed.connect(func() -> void: _fire_ult(ult_picked.duplicate()))
	btn_row.add_child(fire_btn)


func _build_msg_ui() -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_GOLD, 1, 14, Color(0.063, 0.086, 0.11, 0.94), 12, 8))
	_ui_root.add_child(panel)
	panel.anchor_left = 0.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 22.0
	panel.offset_right = -22.0
	panel.offset_top = -100.0
	panel.offset_bottom = -14.0

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	panel.add_child(column)
	var label := UiKit.make_label(msg_text, 12, UiKit.COLOR_TEXT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(row)
	var next_btn := UiKit.make_button("계속 ▼", true)
	next_btn.add_theme_font_size_override("font_size", 10)
	next_btn.pressed.connect(_advance_msg)
	row.add_child(next_btn)


# ---- 연출 (데미지 팝업 · 이펙트 · 토스트 · 궁극기 배너 · 화면 흔들림) ----

func _popup(pos: Vector2, text: String, col: Color, life: float = 0.85, font_size: int = 13) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", col)
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.07, 0.95))
	label.add_theme_constant_override("outline_size", 5)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(90, 22)
	label.position = pos - Vector2(45.0, 22.0)
	_fx_layer.add_child(label)
	var tw := create_tween()
	tw.tween_property(label, "position:y", label.position.y - 24.0, life).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(label, "modulate:a", 0.0, life * 0.45).set_delay(life * 0.55)
	tw.tween_callback(label.queue_free)


func _proj_fx(from: Vector2, to: Vector2, col: Color, life: float = 0.24) -> void:
	var line := Line2D.new()
	line.points = PackedVector2Array([from, to])
	line.width = 3.0
	line.default_color = col
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	_fx_layer.add_child(line)
	line.modulate = Color(1.0, 1.0, 1.0, 0.95)
	var tw := create_tween()
	tw.tween_property(line, "modulate:a", 0.0, maxf(0.06, life))
	tw.tween_callback(line.queue_free)


func _ring_fx(center: Vector2, radius: float, col: Color, life: float = 0.4) -> void:
	var line := Line2D.new()
	var pts := PackedVector2Array()
	for i in range(29):
		var a := TAU * float(i) / 28.0
		pts.append(Vector2(cos(a) * radius, sin(a) * radius))
	line.points = pts
	line.width = 3.0
	line.default_color = col
	line.position = center
	line.scale = Vector2(0.6, 0.6)
	line.modulate = Color(1.0, 1.0, 1.0, 0.95)
	_fx_layer.add_child(line)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(line, "scale", Vector2(1.05, 1.05), maxf(0.1, life)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(line, "modulate:a", 0.0, maxf(0.1, life))
	tw.chain().tween_callback(line.queue_free)


func _ball_throw_fx(pos: Vector2) -> void:
	_ring_fx(pos, 26.0, Color(0.98, 0.8, 0.08), 0.32)
	_popup(pos + Vector2(0.0, -34.0), "[볼]", Color(1.0, 1.0, 1.0), 0.5, 16)


func _show_ult_banner(ult: Dictionary) -> void:
	var col1: Color = Color.from_string(str(ult.get("col1", "#facc15")), UiKit.COLOR_GOLD)
	var col2: Color = Color.from_string(str(ult.get("col2", "#f1f5f9")), Color.WHITE)
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.anchor_left = 0.0
	holder.anchor_right = 1.0
	holder.anchor_top = 0.0
	holder.offset_top = 54.0
	holder.offset_bottom = 96.0
	add_child(holder)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiKit.style_box(col1, 2, 12, Color(0.05, 0.07, 0.1, 0.9), 16, 6))
	holder.add_child(panel)
	var label := UiKit.make_label("◆ %s ◆" % str(ult.get("name", "")), 16, col2.lerp(Color.WHITE, 0.45))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)

	holder.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var tw := create_tween()
	tw.tween_property(holder, "modulate:a", 1.0, 0.12)
	tw.tween_interval(1.1)
	tw.tween_property(holder, "modulate:a", 0.0, 0.3)
	tw.tween_callback(holder.queue_free)


func _toast(text: String) -> void:
	if _toast_panel != null and is_instance_valid(_toast_panel):
		_toast_panel.queue_free()
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.anchor_left = 0.0
	holder.anchor_right = 1.0
	holder.anchor_top = 1.0
	holder.anchor_bottom = 1.0
	holder.offset_top = -166.0
	holder.offset_bottom = -136.0
	add_child(holder)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 10, Color(0.063, 0.086, 0.11, 0.92), 10, 3))
	holder.add_child(panel)
	var label := UiKit.make_label(text, 10, UiKit.COLOR_GOLD_SOFT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(label)
	_toast_panel = holder
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.3)
	_toast_tween.tween_property(holder, "modulate:a", 0.0, 0.25)
	_toast_tween.tween_callback(holder.queue_free)


func _toggle_speed() -> void:
	speed = 2 if speed == 1 else 1
	_refresh_ui()


# ---- 키보드: 대화/메시지 진행 ----

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.keycode == KEY_ENTER or key_event.keycode == KEY_SPACE:
		if phase == "msg":
			get_viewport().set_input_as_handled()
			_advance_msg()
	elif key_event.keycode == KEY_ESCAPE:
		if phase == "ult_select":
			get_viewport().set_input_as_handled()
			_cancel_ult_select()
		elif phase == "ball_select":
			get_viewport().set_input_as_handled()
			_cancel_ball_select()
