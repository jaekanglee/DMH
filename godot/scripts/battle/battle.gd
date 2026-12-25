extends Control
## 야생 5v5 사이드뷰 턴제 전투 — index.html startWildBattle · triggerAllySkill ·
## fireFusionUltimate · tryCatch · winWildBattle · checkBattleOutcome 이식.
##
## 흐름:
##   deploy(출현 적 확인·최대 5마리 출전 편성·도망) → combat(AV(행동치) 개별 턴제:
##   av = 10000/spd가 가장 작은 유닛 1마리가 행동 → 행동이 끝나면 av 재설정 후 다음 1위로 즉시 넘어감.
##   차례가 아군이면 플레이어가 그 아군으로 스킬/궁극기/볼/도망을 선택, 적군이면 0.42초 뒤 그 적 1마리만 공격)
##   ↔ ult_select(합동 궁극기 조합) / ball_select(별빛볼 대상 지정 — 적을 직접 탭, 취소 시 무소모)
##   ↔ skill_target(단일 스킬 대상 지정 — 생존 적 2마리 이상일 때 적을 직접 탭, 취소 시 무소모)
##   → msg(승리/패배 메시지) → battle_finished(result) 로 Main에 알림.
##   · 편성(deploy): 앞열 2(탱커 추천) + 후열 3(원딜·서포터 추천) 5슬롯 진형 + 역할 배지(탱커/원딜/서포터)
##   · 진형 의미: 앞열 탱커 피해 -12%, 적 단일 공격은 앞열 탱커를 더 자주 노린다(가중치 2배)
##   · 피해식: BattleRules.do_side_dmg (STAB ×1.18 · 상성 · 0.9~1.1 변동)
##   · 스킬 턴 쿨타임 0~3(자기 턴 시작 때 1 감소) + 왼쪽→오른쪽 채워지는 원소색 게이지
##   · 상단 턴 순서 바: 실제 AV 시뮬레이션으로 다음 6턴 미리보기
##   · 무대 배치: 상단 6턴 바 아래 ~ 하단 도크 위 안전 영역 중앙에 5v5 전원이 들어오도록 자동 계산
##   · 현재 턴 유닛 강조: 이중 발광 링 + 머리 위 ▼ 화살표 + 비활성 유닛 차분한 톤
##   · 스킬 버튼 부제: 단일/범위 · 위력 N · READY 또는 쿨 N턴
##   · 파티 게이지(0~100): 단일 +13 · 범위 +18 · 피격 +8 → 100%에서 합동 궁극기
##   · 별빛볼 포획: 볼(N) → ball_select에서 적을 직접 탭해 투척(성공·실패 모두 볼 1개 + 현재 턴 소모) · 1x/2x 배속 · 도망
##   · 승리 보상: 레벨 차에 따른 EXP(BattleRules.exp_from) · 골드 Σ(lv×8) · 생존 아군 신뢰도 +1 · 레벨업 재계산
##   · 패배: 금빛마을 스폰 복귀 + 파티 회복

signal battle_finished(result: Dictionary)

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const UnitViewScript := preload("res://scripts/battle/unit_view.gd")
const VfxPlayerScript := preload("res://scripts/battle/vfx_player.gd")
const UiKit := preload("res://scripts/ui/ui_style.gd")

const BG_PATH := "res://assets/sprites/battle_bg.png"
const STAGE_X_SCALE := 4.2
## 세로 간격 — PR #11(1.2)에서 소폭 확보해 앞열 유닛과 뒷열 유닛의 HP바가 서로의 머리 위에 겹치지 않게 했다.
## 세로가 짧은 폰 화면에서는 안전 영역에 들어가도록 더 좁힌다(유닛이 좌우로 엇갈려 서서 겹치지 않는다).
const STAGE_Y_SCALE := 1.32
const STAGE_Y_RANGE := 48.0
## 세로 위치는 안전 영역 중앙 기준으로 자동 계산한 뒤 이 값만큼 아래로 미세 이동한다.
const STAGE_Y_OFFSET := 0.0
## 유닛 발밑/머리 위 마커 여백(로컬 px) — 5v5 전체가 들어오도록 UNIT_SCALE과 함께 축소.
const UNIT_SCALE := 0.55
const BOSS_SCALE := 0.95
const UNIT_HP_OFFSET_Y := -34.0
const UNIT_SHADOW_Y := 20.0
const UNIT_RING_RADIUS := Vector2(15.0, 5.0)
## 세로 안전 영역: 상단 6턴 순서 바(CenterContainer offset_bottom 54) + 여백 8 ~ 하단 도크 상단 - 여백 8
const STAGE_SAFE_TOP := 62.0
const DOCK_HEIGHT := 120.0
const STAGE_DOCK_GAP := DOCK_HEIGHT + 8.0
const ENEMY_FIRST_DELAY := 0.42
## 1x 배속의 연출 속도. 프리셋 시간(초) 그대로면 눈으로 따라가기 어려워 절반으로 늦춘다(2x가 프리셋 속도).
const BASE_PACE := 0.5
## 적이 쓰는 스킬의 위력 배율(아군 스킬 대비).
const ENEMY_SKILL_POWER_MULT := 1.0
const TURN_PREVIEW_COUNT := 6
const CATCH_BASE := 0.36
const CATCH_HP_BONUS := 0.56
const CATCH_MAX := 0.95
## 포지션 배지 색: 탱커 블루/틸 · 원딜 앰버/오렌지 · 서포터 그린
const ROLE_COLORS := {
	"tank": Color("#38bdf8"),
	"ranged": Color("#fb923c"),
	"support": Color("#4ade80"),
}

## 야생 조우가 일어난 구역(WorldMap.zone_info() 이름) — Main이 add_child 하기 전에 지정한다. 출현 종·레벨은 data/spawns.json.
var zone: String = "금빛마을"
## 비어 있지 않으면 야생 무리 대신 이 구역 보스(data/bosses.json)와 싸운다.
var boss_id: String = ""

var phase: String = "deploy"  # deploy | combat | ult_select | ball_select | skill_target | msg
var ball_target_idx: int = -1  # ball_select 모드에서 마지막으로 탭한 적 인덱스(연출·테스트 참고용)
## skill_target 모드에서 대상 지정 중인 스킬 id와 마지막으로 탭한 적 인덱스(테스트 참고용).
var skill_target_skill_id: String = ""
var skill_target_idx: int = -1
## 적 AI 표적 선택용 난수 — 테스트에서 결정적 시드를 넣을 수 있게 열어 둔다(없으면 randf()).
var enemy_target_rng: RandomNumberGenerator = null
var enemies: Array[Dictionary] = []
var allies: Array[Dictionary] = []
var picked_idxs: Array[int] = []
## 출전 포메이션 5슬롯(0·1 앞열 / 2·3·4 후열). 값은 GameState.party 인덱스, 비면 -1.
var formation_slots: Array[int] = [-1, -1, -1, -1, -1]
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
## 3층 타격감: 히트스톱 남은 시간(초, 실제 시간)과 스킬 연출 중 입력 잠금.
var _hitstop_t: float = 0.0
var _skill_busy: bool = false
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
	## 레이어 z 순서: 무대 유닛(z=Y좌표 기반 1~수백) < 이펙트(900) < UI(1000) < 배너·토스트(1100).
	## 유닛을 Y좌표로 z 정렬해도 편성 화면·하단 도크 위로 유닛이 떠오르지 않게 UI를 항상 위에 둔다.
	_fx_layer = Control.new()
	_fx_layer.name = "FxLayer"
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.z_index = 900
	add_child(_fx_layer)
	_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_root = Control.new()
	_ui_root.name = "UiRoot"
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.z_index = 1000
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


func _el_pill(el_id: String, font_size: int = 10) -> PanelContainer:
	var info: Dictionary = GameData.get_element(el_id)
	var col: Color = Color.from_string(str(info.get("color", "#7d8590")), UiKit.COLOR_TEXT_DIM)
	return UiKit.make_pill(str(info.get("name", el_id)), font_size, col, col, Color(col.r, col.g, col.b, 0.22), 8)


func _stage_pos(side: String, idx: int, count: int, formation_slot: int = -1) -> Vector2:
	## index.html sideSlotPos(160×144 논리)을 현재 뷰포트 좌표로 확장.
	return stage_slot_position(side, idx, count, get_viewport_rect().size, formation_slot)


static func stage_slot_position(side: String, idx: int, count: int, viewport_size: Vector2, formation_slot: int = -1) -> Vector2:
	## 뷰포트 폭이 넓은 기기(aspect=expand)에서도 스테이지가 씬 중앙에 오도록 뷰포트 폭을 쓴다.
	## 세로는 유닛 전체 실루엣(머리 위 ▼ 화살표 윗끝 ~ 발밑 이중 링 아랫끝)이
	## 상단 6턴 순서 바(하단 54) 아래 ~ 하단 도크위 안전 영역 안에 들어오도록 블록을 중앙 정렬한다.
	## formation_slot(0~4)을 주면 앞열(0·1)/후열(2~4) 편성 슬롯 좌표를 쓴다 — 아군은 앞열이 적 쪽(오른쪽),
	## 적군은 좌우 반전해 앞열이 아군 쪽(왼쪽)에 선다.
	var lp: Vector2
	var y_mid := 0.0
	if formation_slot >= 0 and formation_slot < BattleRules.FORMATION_SLOT_COUNT:
		lp = BattleRules.formation_slot_lp(side, formation_slot)
		y_mid = BattleRules.FORMATION_Y_MID
	else:
		lp = BattleRules.side_slot_pos(side, idx, count)
		var ys_min := lp.y
		var ys_max := lp.y
		for i in range(count):
			var sy := BattleRules.side_slot_pos(side, i, count).y
			ys_min = minf(ys_min, sy)
			ys_max = maxf(ys_max, sy)
		y_mid = (ys_min + ys_max) * 0.5
	var center_x := viewport_size.x * 0.5
	var top_ext := UnitViewScript.arrow_top_for(UNIT_HP_OFFSET_Y)
	var bottom_ext := UnitViewScript.ring_bottom_for(UNIT_SHADOW_Y, UNIT_RING_RADIUS)
	var band_top := STAGE_SAFE_TOP
	var band_bottom := viewport_size.y - STAGE_DOCK_GAP
	var anchor_y := (band_top + band_bottom) * 0.5 + STAGE_Y_OFFSET - (bottom_ext + top_ext) * 0.5
	var y_scale := minf(STAGE_Y_SCALE, (band_bottom - band_top - (bottom_ext - top_ext)) / STAGE_Y_RANGE)
	return Vector2(center_x + (lp.x - 80.0) * STAGE_X_SCALE, anchor_y + (lp.y - y_mid) * y_scale)


# ---- 전투 시작 ----

func _start_wild_battle() -> void:
	## index.html startWildBattle(): 1~5마리 무리(초반엔 출전 가능한 파티 + 1 이하), 구역별 출현 풀·레벨, dex.seen 기록.
	if boss_id != "":
		_add_boss_enemies()
	else:
		_add_wild_enemies()

	# 자동 기본 배치: 탱커 → 앞열, 원딜·서포터 → 후열 우선(남는 자리는 반대 진형에라도 채워 막히지 않게)
	_auto_fill_formation()

	phase = "deploy"
	_spawn_enemy_views(enemies.size())
	_refresh_ui()


func _add_boss_enemies() -> void:
	## 보스는 앞열 첫 자리에 서고 능력치에 배율이 붙는다.
	var boss := GameState.boss_now(boss_id)
	var mon := BattleRules.make_mon(int(boss["species"]), int(boss["level"]))
	mon["name"] = str(boss["name"])
	mon["maxHp"] = int(round(float(mon["maxHp"]) * float(boss["hp"])))
	mon["hp"] = mon["maxHp"]
	mon["atk"] = int(round(float(mon["atk"]) * float(boss["atk"])))
	mon["spd"] = int(round(float(mon["spd"]) * float(boss["spd"])))
	_add_enemy(mon)
	for id in boss["minions"]:
		_add_enemy(BattleRules.make_mon(int(id), int(boss["minionLevel"])))


func _add_enemy(mon: Dictionary) -> void:
	if typeof(GameState.dex.get("seen")) != TYPE_DICTIONARY:
		GameState.dex["seen"] = {}
	GameState.dex["seen"][str(mon["speciesId"])] = true
	enemies.append({"mon": mon, "x": 0.0, "y": 0.0, "view": null, "side": "enemy", "idx": enemies.size(), "av": 0.0, "tie_roll": 0.0})


func _add_wild_enemies() -> void:
	var table: Dictionary = GameData.spawns[zone]
	var pool: Array = table["pool"]
	var min_lv := int(table["min"])
	var max_lv := int(table["max"])
	## 파티가 적은 초반에는 무리 크기를 출전 가능한 파티 + 1마리로 제한한다. 혼자면 1대1로만 만난다.
	var fighters := GameState.party.filter(BattleRules.can_fight).size()
	var count := 1 if fighters <= 1 else BattleRules.rand_int(1, mini(5, fighters + 1))
	for i in range(count):
		var sp_id := int(pool[randi() % pool.size()])
		var lv := BattleRules.rand_int(min_lv, max_lv)
		var mon := BattleRules.make_mon(sp_id, lv)
		mon["rare"] = BattleRules.roll_rare()
		_add_enemy(mon)


func _filled_slot_count() -> int:
	var n := 0
	for v in formation_slots:
		if v >= 0:
			n += 1
	return n


func _sync_picked_from_formation() -> void:
	## picked_idxs를 formation_slots에서 파생한다(슬롯 순서: 앞열 0·1 → 후열 2·3·4).
	picked_idxs.clear()
	for v in formation_slots:
		if v >= 0 and not picked_idxs.has(v):
			picked_idxs.append(v)


func _place_in_row(party_idx: int, row: String) -> bool:
	## row(앞열/후열)의 빈 슬롯에 배치. 성공하면 true.
	for slot in range(BattleRules.FORMATION_SLOT_COUNT):
		if BattleRules.slot_row(slot) != row:
			continue
		if formation_slots[slot] < 0:
			formation_slots[slot] = party_idx
			return true
	return false


func _auto_fill_formation() -> void:
	## 자동 기본 배치: 탱커 → 앞열, 원딜·서포터 → 후열 우선. 추천 진형이 가득 차면 반대 진형에라도
	## 배치해 5마리까지 막힘 없이 출전한다(역할 불일치는 허용 + UI 주의 톤).
	for slot in range(BattleRules.FORMATION_SLOT_COUNT):
		formation_slots[slot] = -1
	var alive: Array[int] = []
	for i in range(GameState.party.size()):
		if BattleRules.can_fight(GameState.party[i]) and alive.size() < BattleRules.FORMATION_SLOT_COUNT:
			alive.append(i)
	for p_idx in alive:
		var role := BattleRules.get_role(GameState.party[p_idx])
		var pref := BattleRules.preferred_row(role)
		if not _place_in_row(p_idx, pref):
			var other := BattleRules.ROW_FRONT if pref == BattleRules.ROW_BACK else BattleRules.ROW_BACK
			_place_in_row(p_idx, other)
	_sync_picked_from_formation()


func _deploy_entries() -> Array[Dictionary]:
	## 전투에 나갈 아군 목록(슬롯 순 front0, front1, back0..2). formation이 비어 있으면 picked_idxs로 폴백.
	var out: Array[Dictionary] = []
	for slot in range(BattleRules.FORMATION_SLOT_COUNT):
		var p_idx := formation_slots[slot]
		if p_idx >= 0 and p_idx < GameState.party.size() and BattleRules.can_fight(GameState.party[p_idx]):
			out.append({"party_idx": p_idx, "slot": slot, "row": BattleRules.slot_row(slot)})
	if out.is_empty() and not picked_idxs.is_empty():
		for k in range(picked_idxs.size()):
			var p_idx2 := int(picked_idxs[k])
			if p_idx2 < 0 or p_idx2 >= GameState.party.size():
				continue
			var pref2 := BattleRules.preferred_row(BattleRules.get_role(GameState.party[p_idx2]))
			out.append({"party_idx": p_idx2, "slot": 0 if pref2 == BattleRules.ROW_FRONT else 2, "row": pref2})
	return out


func _configure_view_footprint(v) -> void:
	## 5v5 전원이 안전 영역에 들어오도록 HP바·발밑 링 오프셋을 축소한다(setup 전에 호출).
	v.hp_offset_y = UNIT_HP_OFFSET_Y
	v.shadow_y = UNIT_SHADOW_Y
	v.ring_size = UNIT_RING_RADIUS
	v.shadow_size = Vector2(14.0, 4.5)


func _spawn_enemy_views(count: int) -> void:
	## 적 유닛 뷰 생성. 적군도 2+3 진형(앞열 0·1이 아군 쪽)으로 배치하고 Y좌표로 z_index를 정렬한다.
	for i in range(enemies.size()):
		var e: Dictionary = enemies[i]
		var pos := _stage_pos("enemy", i, count, i)
		e["x"] = pos.x
		e["y"] = pos.y
		var old = e.get("view")
		if old != null and is_instance_valid(old):
			old.queue_free()
		var v = UnitViewScript.new()
		_stage.add_child(v)
		v.position = pos
		v.ally = false
		v.z_as_relative = true
		v.z_index = int(round(pos.y))
		_configure_view_footprint(v)
		var is_boss := boss_id != "" and i == 0
		if is_boss:
			## 몸집이 커진 만큼 발밑·HP바 위치를 늘린다.
			var grow := BOSS_SCALE / UNIT_SCALE
			v.hp_offset_y *= grow
			v.shadow_y *= grow
			v.ring_size *= grow
			v.shadow_size *= grow
			v.hp_width *= 2.0
		v.setup(e["mon"], BOSS_SCALE if is_boss else UNIT_SCALE, 1, true)
		e["view"] = v


func _begin_combat_phase() -> void:
	## index.html beginCombatPhase(): 출전 아군 정규화 + 스킬 쿨타임 0으로 시작.
	if phase != "deploy":
		return
	var entries := _deploy_entries()
	if entries.is_empty():
		_toast("최소 1마리 선택하세요!")
		return
	allies.clear()
	var cnt := entries.size()
	for i in range(cnt):
		var ent: Dictionary = entries[i]
		var p_idx: int = int(ent["party_idx"])
		var slot := int(ent["slot"])
		var row := str(ent["row"])
		var m: Dictionary = GameState.party[p_idx]
		BattleRules.normalize_mon(m)
		var cds := {}
		for id in m.get("single", []):
			cds[str(id)] = 0
		for id in m.get("aoe", []):
			cds[str(id)] = 0
		var pos := _stage_pos("ally", i, cnt, slot)
		var v = UnitViewScript.new()
		_stage.add_child(v)
		v.position = pos
		v.ally = true
		v.z_as_relative = true
		v.z_index = int(round(pos.y))
		_configure_view_footprint(v)
		v.setup(m, UNIT_SCALE, -1, true)
		allies.append({"mon": m, "partyIdx": p_idx, "x": pos.x, "y": pos.y, "cds": cds, "view": v, "side": "ally", "idx": i, "av": 0.0, "tie_roll": 0.0, "row": row, "slot": slot, "role": BattleRules.get_role(m)})
	# 전투 시작: 생존 유닛 전원의 초기 av = AV_BASE / spd, 공정 동점 처리용 tie_roll 부여
	for u_v in _all_units():
		var u: Dictionary = u_v
		if not u.has("cds"):
			u["cds"] = {}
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
	## ball_select · skill_target 모드에서는 생존 적 전원을 탭 가능한 타깃 강조로 켜고 밝게 둔다.
	var live_phase := (phase == "combat" or phase == "ult_select" or phase == "ball_select" or phase == "skill_target") and not finished
	var target_mode := (phase == "ball_select" or phase == "skill_target") and not finished
	var active_ally := live_phase and current_side == "ally"
	var active_enemy := live_phase and current_side == "enemy" and not target_mode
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
		elif target_mode:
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
	var cds_v: Variant = picked.get("cds")
	if typeof(cds_v) == TYPE_DICTIONARY:
		BattleRules.tick_cooldowns(cds_v)
	if current_side == "ally":
		turn_side = "player"
		selected_ally = current_idx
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


func _on_skill_button_pressed(sk_id: String) -> void:
	## 스킬 버튼 클릭: skill_target 중 같은 스킬 재탭=취소(무소모), 다른 스킬=전환 후 처리.
	if finished:
		return
	if phase == "skill_target":
		if skill_target_skill_id == sk_id:
			_cancel_skill_target()
			return
		_cancel_skill_target()
	_trigger_ally_skill(sk_id)


func _trigger_ally_skill(sk_id: String) -> void:
	## 단일 스킬: 생존 적이 2마리 이상이면 skill_target(대상 지정)에 진입하고,
	## 1마리뿐이면 번거로운 탭 없이 즉시 그 1마리에게 발동한다.
	## 범위(aoe) 스킬: 누르면 대상 지정 없이 즉시 전체 생존 적을 공격한다.
	## 현재 턴인 아군(current_idx)만 행동할 수 있다.
	if _skill_busy or _hitstop_t > 0.0:
		return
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
	var living_e := _living_enemy_idxs()
	if living_e.is_empty():
		return
	var sk: Dictionary = GameData.get_skill(sk_id)
	if sk.is_empty():
		return
	if sk.has("effect"):
		if not _cast_support(u, allies, sk_id, sk):
			_toast("회복할 동료가 없어요!" if str(sk["effect"]) == "heal" else "이미 보호막이 가득해요!")
			return
		party_gauge = minf(_gauge_max(), party_gauge + _gauge_gain(str(sk["kind"])))
		_finish_unit_turn(u)
		return
	var kind := str(sk.get("kind", "single"))
	if kind != "aoe" and living_e.size() >= 2:
		_enter_skill_target(sk_id)
		return
	var targets: Array[int] = []
	if kind == "aoe":
		targets = living_e
	else:
		targets.append(living_e[0])
	_apply_ally_skill(u, sk_id, sk, targets)


func _cast_support(u: Dictionary, team: Array, sk_id: String, sk: Dictionary) -> bool:
	## 회복·보호막 스킬을 u의 편(team)에 쓴다. 아무에게도 효과가 없으면 쿨타임 없이 false.
	var gains: Array = []
	for t in BattleRules.support_targets(team, sk):
		var gain := BattleRules.apply_support(t, sk)
		if gain > 0:
			gains.append([t, gain])
	if gains.is_empty():
		return false
	Sound.play("heal")
	u["cds"][sk_id] = BattleRules.skill_cooldown_for(sk)
	var from := Vector2(u["x"], u["y"])
	var view = u.get("view")
	if view != null and is_instance_valid(view):
		view.play_motion("cast", 1.0 if u["side"] == "ally" else -1.0, _pace())
	var heal := str(sk["effect"]) == "heal"
	var col := Color("#4ade80") if heal else Color("#7dd3fc")
	for entry in gains:
		var t: Dictionary = entry[0]
		var pos := Vector2(t["x"], t["y"])
		if str(sk["kind"]) != "aoe" and pos != from:
			VfxPlayerScript.play_skill(_fx_layer, sk, from, [pos], "turn", _pace())
		var tv = t.get("view")
		if tv != null and is_instance_valid(tv):
			tv.refresh_hp()
		_ring_fx(pos, 24.0, col, 0.6)
		_ring_fx(pos, 36.0, Color(col, 0.6), 0.85)
		_popup(pos - Vector2(0.0, 26.0), ("+%d" if heal else "보호 +%d") % int(entry[1]), col, 0.95, 13)
	return true


func _damage_text(through: int, suffix: String = "") -> String:
	return "막음" if through <= 0 else "%d%s" % [through, suffix]


func _apply_ally_skill(u: Dictionary, sk_id: String, sk: Dictionary, target_idxs: Array[int]) -> void:
	## 아군 스킬 1회 발동: 쿨타임 설정 → 피해 확정(즉시) → 2층 VFX·3층 모션 → 타격감 → 승패 확인 → 턴 소모.
	## 피해 수치는 호출 안에서 즉시 확정되고, 화면 표시(투사체 도착·플래시·팝업·흔들림·히트스톱)만
	## 타격 순간에 맞춰 낸다(SPECIES_COMBAT_DESIGN §3.4·§4.5).
	## 헤드리스(테스트/CI)에서는 지연·히트스톱 없이 즉시 처리해 기존 동기 흐름과 100% 같다.
	var mon: Dictionary = u["mon"]
	u["cds"][sk_id] = BattleRules.skill_cooldown_for(sk)
	var view = u.get("view")
	var kind := str(sk.get("kind", "single"))
	var el := str(sk.get("el", "neutral"))
	var col := _el_color(el)
	var power := float(sk.get("power", 20))
	var shape := VfxPlayerScript.resolve_shape(str(sk.get("shape", "")))
	var pattern := _motion_pattern_for(shape)
	var spd := _pace()

	# 3층 모션 + 2층 VFX 시작(시전 순간). 투사체는 여기서부터 실제로 날아간다.
	if view != null and is_instance_valid(view):
		view.play_motion(pattern, 1.0, spd, _motion_distance_for(pattern, shape))
	party_gauge = minf(_gauge_max(), party_gauge + _gauge_gain(kind))

	var infos: Array[Dictionary] = []
	var fx_targets: Array[Vector2] = []
	var any_super := false
	if kind == "aoe":
		for ei in target_idxs:
			if ei < 0 or ei >= enemies.size():
				continue
			var e: Dictionary = enemies[ei]
			if int(e["mon"].get("hp", 0)) <= 0:
				continue
			var res := BattleRules.do_side_dmg(mon, e["mon"], power, el)
			var dmg: int = BattleRules.take_damage(e, int(res["dmg"]))
			var mult := float(res["mult"])
			var is_super := mult > 1.1
			any_super = any_super or is_super
			infos.append({"e": e, "dmg": dmg, "mult": mult, "el": el, "col": col, "text": _damage_text(dmg, "!" if is_super else "")})
			fx_targets.append(Vector2(e["x"], e["y"]))
	else:
		var ei2: int = int(target_idxs[0]) if not target_idxs.is_empty() else -1
		if ei2 < 0 or ei2 >= enemies.size():
			return
		var e2: Dictionary = enemies[ei2]
		var res2 := BattleRules.do_side_dmg(mon, e2["mon"], power, el)
		var dmg2: int = BattleRules.take_damage(e2, int(res2["dmg"]))
		var mult2 := float(res2["mult"])
		var is_super2 := mult2 > 1.1
		any_super = is_super2
		infos.append({"e": e2, "dmg": dmg2, "mult": mult2, "el": el, "col": col, "text": _damage_text(dmg2, "!" if is_super2 else "")})
		fx_targets.append(Vector2(e2["x"], e2["y"]))

	# 2층 VFX — 시전자 → 대상 좌표로 1회(모양·속성은 데이터).
	VfxPlayerScript.play_skill(_fx_layer, sk, Vector2(u["x"], u["y"]), fx_targets, "turn", spd)

	if _fx_realtime():
		_skill_busy = true
		var hit_delay := _hit_delay_for(shape) / spd
		var hitstop_t := _hitstop_seconds(shape, any_super) / spd
		if hit_delay <= 0.0:
			_on_hit_feedback_timeout(u, infos, shape, any_super, hitstop_t)
		else:
			var timer := get_tree().create_timer(hit_delay, true)
			timer.timeout.connect(_on_hit_feedback_timeout.bind(u, infos, shape, any_super, hitstop_t))
		return

	# 헤드리스/CI: 지연·히트스톱 0 — 기존과 완전히 같은 동기 흐름(회귀 0).
	_play_hit_feedback(infos, shape, any_super)
	_check_battle_outcome()
	if finished:
		return
	_finish_unit_turn(u)


# ---- 3층 타격감: 모션 선택 · 히트스톱 · 피드백 ----

func _pace() -> float:
	return float(speed) * BASE_PACE


func _fx_realtime() -> bool:
	## 표시 지연·히트스톱을 켤 환경인가. 헤드리스(테스트/CI)에서는 항상 false(동기 흐름 유지).
	if not is_inside_tree():
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return not GameData.motion_presets.is_empty()


func _motion_pattern_for(shape: String) -> String:
	var table: Dictionary = GameData.motion_presets.get("shape_motion", {})
	return str(table.get(shape, "cast"))


func _motion_distance_for(pattern: String, _shape: String) -> float:
	## lunge 돌진 거리 D = strike 22px(현행 20 → 22 확장), jump 도약 높이 H = 프리셋(8px).
	if pattern == "lunge":
		return 22.0
	if pattern == "jump":
		var jm: Dictionary = GameData.motion_presets.get("motions", {}).get("jump", {})
		return float(jm.get("height", 8.0))
	return -1.0


func _hit_delay_for(shape: String) -> float:
	## 시전 → 임팩트까지 1x 기준 시간: bolt는 발사체 도착(0.14s), 나머지는 레이어 1 피크(0.05~0.06s).
	return VfxPlayerScript.hit_time_for(shape, "turn")


func _hitstop_seconds(shape: String, any_super: bool) -> float:
	## 1x 기준 히트스톱 길이 — hit_feel.<shape>.hitstop + 유리 +0.02, 최대 0.12.
	var mods: Dictionary = GameData.motion_presets.get("modifiers", {})
	if not bool(mods.get("hitstop_turn_only", true)):
		return 0.0
	var feel: Dictionary = GameData.get_hit_feel(shape)
	var hs := float(feel.get("hitstop", 0.04))
	if any_super:
		hs += float(mods.get("super_effective_hitstop", 0.02))
	return clampf(hs, 0.0, float(mods.get("max_hitstop", 0.12)))


func _flash_tint_for(el_id: String) -> Color:
	## 2층 피격 플래시 틴트 = 속성 light × 2.0(기존 흰색 2.4 고정을 속성색으로 물들임).
	var pal: Dictionary = GameData.get_element_palette(el_id)
	var light: Color = Color.from_string(str(pal.get("light", "#ffffff")), Color.WHITE)
	return Color(light.r * 2.0, light.g * 2.0, light.b * 2.0, 1.0)


func _play_hit_feedback(infos: Array, shape: String, any_super: bool) -> void:
	## 타격 순간: 화면 흔들림 · 피격 플래시(속성 light 틴트) · 피해 팝업 · 넉백.
	var feel: Dictionary = GameData.get_hit_feel(shape)
	var mods: Dictionary = GameData.motion_presets.get("modifiers", {})
	Sound.play("super" if any_super else "hit")
	var super_mult := float(mods.get("super_effective_shake", 1.4)) if any_super else 1.0
	_shake = maxf(_shake, float(feel.get("shake", 1.5)) * super_mult)
	var base_flash := float(feel.get("flash", 0.18))
	var kb := float(feel.get("knockback", 3.0))
	var spd := _pace()
	for raw in infos:
		var info: Dictionary = raw
		var e: Dictionary = info["e"]
		var ev = e.get("view")
		if ev != null and is_instance_valid(ev):
			var fl := base_flash
			if float(info.get("mult", 1.0)) > 1.1:
				fl = maxf(fl, 0.20)
			ev.flash(fl / spd, _flash_tint_for(str(info.get("el", "neutral"))))
			ev.refresh_hp()
			if int(e["mon"].get("hp", 0)) <= 0:
				ev.visible = false
			else:
				ev.knockback(1.0, kb, spd)
		_popup(Vector2(e["x"], e["y"] - 26.0), str(info.get("text", "")), info.get("col", Color.WHITE), 0.85, 13)


func _on_hit_feedback_timeout(u: Dictionary, infos: Array, shape: String, any_super: bool, hitstop_t: float) -> void:
	if not is_inside_tree() or finished:
		_skill_busy = false
		return
	_play_hit_feedback(infos, shape, any_super)
	if hitstop_t > 0.0:
		_hitstop_t = hitstop_t
		var timer := get_tree().create_timer(hitstop_t, true)
		timer.timeout.connect(_on_hitstop_timeout.bind(u))
	else:
		_after_hitstop(u)


func _on_hitstop_timeout(u: Dictionary) -> void:
	_hitstop_t = 0.0
	_after_hitstop(u)


func _after_hitstop(u: Dictionary) -> void:
	_skill_busy = false
	if not is_inside_tree():
		return
	_check_battle_outcome()
	if finished:
		return
	_finish_unit_turn(u)


# ---- 단일 스킬 대상 지정 모드(skill_target) ----

func _can_enter_skill_target(sk_id: String) -> bool:
	## 아군 턴 · 생존 적 2마리 이상 · 쿨타임 0인 단일 스킬일 때만 대상 지정에 들어갈 수 있다.
	if finished or phase != "combat":
		return false
	if turn_side != "player" or current_side != "ally":
		return false
	if current_idx < 0 or current_idx >= allies.size():
		return false
	var u: Dictionary = allies[current_idx]
	if int(u["mon"].get("hp", 0)) <= 0:
		return false
	if int(u["cds"].get(sk_id, 0)) > 0:
		return false
	var sk: Dictionary = GameData.get_skill(sk_id)
	if sk.is_empty() or str(sk.get("kind", "single")) == "aoe":
		return false
	return _living_enemy_idxs().size() >= 2


func _enter_skill_target(sk_id: String) -> void:
	## 단일 스킬 대상 지정 모드 — 쿨타임도 턴도 쓰지 않고 생존 적의 탭을 기다린다.
	if not _can_enter_skill_target(sk_id):
		return
	skill_target_skill_id = sk_id
	skill_target_idx = -1
	phase = "skill_target"
	_refresh_ui()


func _cancel_skill_target() -> void:
	## 대상 지정 취소 — 쿨타임도 턴도 소모하지 않고 combat 대기로 복귀한다.
	if phase != "skill_target":
		return
	skill_target_skill_id = ""
	skill_target_idx = -1
	phase = "combat"
	_refresh_ui()


func _target_skill_at(enemy_idx: int) -> void:
	## skill_target 모드에서 지정한 적 1마리에게 단일 스킬 발동 → 쿨타임 + 현재 아군 턴 소모.
	if _skill_busy or _hitstop_t > 0.0:
		return
	if phase != "skill_target" or finished:
		return
	if current_side != "ally" or current_idx < 0 or current_idx >= allies.size():
		return
	if enemy_idx < 0 or enemy_idx >= enemies.size():
		return
	if int(enemies[enemy_idx]["mon"].get("hp", 0)) <= 0:
		return
	var u: Dictionary = allies[current_idx]
	if int(u["mon"].get("hp", 0)) <= 0:
		return
	var sk_id := skill_target_skill_id
	var sk: Dictionary = GameData.get_skill(sk_id)
	if sk.is_empty() or str(sk.get("kind", "single")) == "aoe":
		return
	if int(u["cds"].get(sk_id, 0)) > 0:
		return
	skill_target_idx = enemy_idx
	skill_target_skill_id = ""
	phase = "combat"
	var targets: Array[int] = []
	targets.append(enemy_idx)
	_apply_ally_skill(u, sk_id, sk, targets)


func _process(delta: float) -> void:
	if _shake > 0.0:
		## 2x 배속에서도 흔들림 감쇠 체감이 같도록 speed를 곱한다(§4.5).
		_shake = maxf(0.0, _shake - delta * 16.0 * _pace())
		if _shake > 0.2:
			_stage.position = Vector2((randf() - 0.5) * _shake * 3.0, (randf() - 0.5) * _shake * 3.0)
		else:
			_stage.position = Vector2.ZERO
	if phase != "combat" or finished:
		return
	if turn_side != "enemy" or current_side != "enemy" or _skill_busy:
		return
	enemy_timer -= delta * _pace()
	if enemy_timer > 0.0:
		return
	var actor: Dictionary = {}
	if current_idx >= 0 and current_idx < enemies.size():
		actor = enemies[current_idx]
	if actor.is_empty() or int(actor["mon"].get("hp", 0)) <= 0:
		## 행동자가 그사이 쓰러졌면(포획 등) 건너뛰고 다음 턴으로.
		_begin_next_turn()
		return
	var living_a: Array[int] = []
	for i in range(allies.size()):
		if int(allies[i]["mon"].get("hp", 0)) > 0:
			living_a.append(i)
	if living_a.is_empty():
		_check_battle_outcome()
		return
	var sk_id := _pick_enemy_skill(actor, living_a.size())
	var sk: Dictionary = GameData.get_skill(sk_id)
	if sk.has("effect"):
		_popup(Vector2(actor["x"], actor["y"] - 44.0), str(sk.get("name", "")), _el_color(str(sk["el"])), 0.8, 11)
		_cast_support(actor, enemies, sk_id, sk)
		_finish_unit_turn(actor)
		return
	actor["cds"][sk_id] = BattleRules.skill_cooldown_for(sk)
	var targets := living_a
	if str(sk.get("kind", "single")) != "aoe":
		## 단일 공격 표적: 앞열 탱커 가중치를 높게(2.0) 두어 진형이 의미를 갖게 한다.
		## enemy_target_rng가 있으면 결정적 시드로 추첨(테스트용).
		targets = [BattleRules.pick_enemy_target_idx(allies, _enemy_target_roll())]
	var ev = actor.get("view")
	if ev != null and is_instance_valid(ev):
		## 적 공격: lunge(pattern), dir -1, D 20px, 총 0.12s (§4.3 action_motion.enemy_attack).
		var am: Dictionary = GameData.motion_presets.get("action_motion", {}).get("enemy_attack", {})
		var e_pat := str(am.get("pattern", "lunge"))
		var e_dist := float(am.get("distance", 20.0))
		var e_total := float(am.get("total_time", 0.12))
		var e_dir := float(am.get("dir", -1.0))
		ev.play_motion(e_pat, e_dir, _pace(), e_dist, e_total)
	var el := str(sk.get("el", "neutral"))
	_popup(Vector2(actor["x"], actor["y"] - 30.0), str(sk.get("name", "")), _el_color(el), 0.8, 11)
	var fx_targets: Array[Vector2] = []
	for ti in targets:
		fx_targets.append(Vector2(allies[ti]["x"], allies[ti]["y"]))
	VfxPlayerScript.play_skill(_fx_layer, sk, Vector2(actor["x"], actor["y"]), fx_targets, "turn", _pace())
	if _fx_realtime():
		## 투사체가 닿는 순간에 피해를 준다.
		_skill_busy = true
		var timer := get_tree().create_timer(_hit_delay_for(str(sk.get("shape", ""))) / _pace(), true)
		timer.timeout.connect(_resolve_enemy_skill.bind(actor, sk, targets))
	else:
		_resolve_enemy_skill(actor, sk, targets)


func _resolve_enemy_skill(actor: Dictionary, sk: Dictionary, targets: Array[int]) -> void:
	_skill_busy = false
	if not is_inside_tree() or finished:
		return
	for ti in targets:
		_apply_enemy_hit(actor, allies[ti], float(sk.get("power", 20)) * ENEMY_SKILL_POWER_MULT, str(sk.get("el", "neutral")))
	party_gauge = minf(_gauge_max(), party_gauge + _gauge_gain("hit"))
	_shake = maxf(_shake, 2.6 if targets.size() > 1 else 1.6)
	_check_battle_outcome()
	if finished:
		return
	_finish_unit_turn(actor)


func _pick_enemy_skill(actor: Dictionary, target_count: int) -> String:
	## 적 AI 스킬 선택: 쿨타임이 끝난 스킬 중 총 위력(범위는 위력 × 생존 아군 수)이 가장 큰 것.
	## 지원 스킬은 필요할 때(절반 아래로 다친 동료 회복, 보호막이 없는 무리) 먼저 쓰고, 아니면 고르지 않는다.
	var best := "tackle"
	var best_score := -1.0
	for sk_id in _ally_skill_ids(actor["mon"]):
		if int(actor["cds"].get(sk_id, 0)) > 0:
			continue
		var sk: Dictionary = GameData.get_skill(sk_id)
		if sk.has("effect"):
			if _enemy_support_needed(sk):
				return sk_id
			continue
		var score := float(sk.get("power", 20))
		if str(sk.get("kind", "single")) == "aoe":
			score *= float(target_count)
		if score > best_score:
			best_score = score
			best = sk_id
	return best


func _enemy_support_needed(sk: Dictionary) -> bool:
	var targets := BattleRules.support_targets(enemies, sk)
	if str(sk["effect"]) == "heal":
		return targets.any(func(e: Dictionary) -> bool: return BattleRules.hp_ratio(e) < 0.5)
	return targets.all(func(e: Dictionary) -> bool: return int(e.get("shield", 0)) <= 0)


func _apply_enemy_hit(actor: Dictionary, target: Dictionary, power: float, el: String) -> void:
	var res := BattleRules.do_side_dmg(actor["mon"], target["mon"], power, el)
	var dmg: int = BattleRules.take_damage(target, BattleRules.enemy_hit_damage(int(res["dmg"]), target))
	Sound.play("hurt")
	var tv = target.get("view")
	if tv != null and is_instance_valid(tv):
		tv.flash(0.18 / _pace())
		tv.refresh_hp()
		if int(target["mon"].get("hp", 0)) <= 0:
			tv.visible = false
			tv.set_turn_indicator("none")
		else:
			tv.knockback(-1.0, 3.0, _pace())
	_popup(Vector2(target["x"], target["y"] - 22.0), _damage_text(dmg), Color("#ff9b9b"), 0.65, 13)


# ---- 승리 / 패배 / 도망 ----

func _enemy_target_roll() -> float:
	## 적 표적 추첨용 [0,1) 난수 — 테스트에서 enemy_target_rng를 넣으면 결정적.
	if enemy_target_rng != null:
		return enemy_target_rng.randf()
	return randf()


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
		Sound.play("lose")
		_show_msg("출전 파티가 모두 쓰러졌어요... 치유의 샘으로 복귀합니다.", _on_defeat_confirm)


func _win_wild_battle() -> void:
	## index.html winWildBattle() 이식: EXP는 받는 몬스터마다 레벨 차로 계산 · 골드 Σ(lv×8) · 생존 아군 신뢰도 +1 · 레벨업.
	var best_exp := 0
	var full_exp := 0.0
	var growing := false
	var leveled := false
	var gold := 0
	for e in enemies:
		var lv := int(e["mon"].get("level", 1))
		full_exp += float(lv) * BattleRules.EXP_PER_ENEMY_LEVEL
		gold += lv * BattleRules.GOLD_PER_ENEMY_LEVEL
	if boss_id != "":
		gold += int(GameState.boss_now(boss_id)["gold"])
	GameState.add_gold(gold)
	var learned_notes: Array[String] = []
	var evolvable: Array[String] = []
	for a in allies:
		if int(a["mon"].get("hp", 0)) <= 0:
			continue
		var could_evolve := BattleRules.can_evolve(a["mon"])
		var gained := 0
		if int(a["mon"].get("level", 1)) < BattleRules.MAX_LEVEL:
			growing = true
			for e in enemies:
				gained += BattleRules.exp_from(int(e["mon"].get("level", 1)), int(a["mon"].get("level", 1)))
		best_exp = maxi(best_exp, gained)
		BattleRules.add_exp(a["mon"], gained)
		BattleRules.gain_trust(a["mon"], 1)
		var lvl_res: Dictionary = BattleRules.process_level_ups_with_unlocks(a["mon"])
		leveled = leveled or int(lvl_res["levels_gained"]) > 0
		if not could_evolve and BattleRules.can_evolve(a["mon"]):
			evolvable.append(str(a["mon"].get("name", "몬스터")))
		var learned: Array = lvl_res.get("learned_skills", [])
		if not learned.is_empty():
			var mon_name := str(a["mon"].get("name", "몬스터"))
			for raw_id in learned:
				var sk: Dictionary = GameData.get_skill(str(raw_id))
				learned_notes.append("%s [%s] 습득!" % [mon_name, str(sk.get("name", str(raw_id)))])
	Sound.play("levelup" if leveled else "win")
	var boss_line := _give_boss_reward() if boss_id != "" else ""
	GameState.party_changed.emit()
	GameState.save_game()
	var text := "전투 승리! (%d마리 처치) · EXP 최대 +%d · +%dG · 신뢰도 UP!" % [enemies.size(), best_exp, gold]
	if not evolvable.is_empty():
		text += " · %s 진화 가능!" % ", ".join(evolvable)
	var lines: Array[String] = [text]
	if boss_line != "":
		lines.append(boss_line)
	if growing and float(best_exp) < full_exp * 0.5:
		lines.append("상대가 약해 경험치가 적어요.")
	var learned_summary := BattleRules.summarize_learned_notes(learned_notes)
	if learned_summary != "":
		lines.append(learned_summary)
	_show_msg("\n".join(lines), _on_win_confirm)


func _give_boss_reward() -> String:
	## 보스 처치 보상: 정해진 등급의 장비 1개. 보스는 잠시 쉬러 간다.
	var boss := GameState.boss_now(boss_id)
	GameState.boss_wins[boss_id] = int(GameState.boss_wins.get(boss_id, 0)) + 1
	GameState.bosses[boss_id] = int(Time.get_unix_time_from_system())
	var slot := str(BattleRules.SLOT_ORDER.pick_random())
	var item := BattleRules.roll_harness(slot, str(boss["grade"]), str(boss["zone"]), float(boss["gearBonus"]))
	GameState.add_harness(item)
	var text := "보스 격파: %s! [%s] %s 하네스 획득 (%s)" % [boss["name"], boss["grade"], UiKit.slot_label(slot), UiKit.harness_stats_text(item)]
	var next_level := int(GameState.boss_now(boss_id)["level"])
	if next_level > int(boss["level"]):
		text += "\n다음에는 Lv.%d로 더 강해져서 돌아와요." % next_level
	return text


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
	## 볼(N) 버튼: combat이면 대상 지정 모드로 진입, ball_select이면 취소,
	## skill_target 중이면 대상 지정을 접고 ball_select로 전환한다(무소모).
	if phase == "ball_select":
		_cancel_ball_select()
	elif phase == "skill_target":
		_cancel_skill_target()
		_enter_ball_select()
	else:
		_enter_ball_select()


func _enter_ball_select() -> void:
	## 별빛볼 대상 지정 모드 — 아군 턴 · 볼 1개 이상 · 생존 적 있을 때만 진입. 턴·볼은 소모하지 않는다.
	if _skill_busy or _hitstop_t > 0.0:
		return
	if boss_id != "":
		_toast("보스는 별빛볼로 잡을 수 없어요!")
		return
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
	## ball_select · skill_target 모드에서 적 유닛을 직접 탭하면 그 적을 대상으로 처리한다.
	if (phase != "ball_select" and phase != "skill_target") or finished:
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
		if phase == "skill_target":
			_target_skill_at(hit)
		else:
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
		GameState.record_rare(tmon)
		var caught: Dictionary = tmon.duplicate(true)
		caught["hp"] = maxi(1, int(caught.get("hp", 1)))
		BattleRules.normalize_mon(caught)
		GameState.add_mon(caught)
		Sound.play("catch")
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
		Sound.play("resist")
		_toast("잇! %s 저항!" % str(tmon.get("name", "몬스터")))
	_check_battle_outcome()
	if finished:
		return
	## 성공·실패 모두 현재 턴 아군의 턴을 소모하고 AV 큐의 다음 유닛으로 넘어간다.
	_finish_unit_turn(actor)


# ---- 합동 궁극기 (index.html fireFusionUltimate / resolveFusionUlt) ----

func _enter_ult_select() -> void:
	if _skill_busy or _hitstop_t > 0.0:
		return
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
	if _skill_busy or _hitstop_t > 0.0:
		return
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
	Sound.play("ult")
	var um: Dictionary = GameData.motion_presets.get("action_motion", {}).get("ult_participant", {})
	var u_pat := str(um.get("pattern", "lunge"))
	var u_dist := float(um.get("distance", 28.0))
	var u_total := float(um.get("total_time", 0.20))
	for u in selected:
		var v = u.get("view")
		if v != null and is_instance_valid(v):
			v.play_motion(u_pat, 1.0, _pace(), u_dist, u_total)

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
		dmg = BattleRules.take_damage(e, dmg)
		var ev = e.get("view")
		if ev != null and is_instance_valid(ev):
			ev.flash(0.42 / _pace())
			ev.refresh_hp()
			if int(e["mon"].get("hp", 0)) <= 0:
				ev.visible = false
		_popup(Vector2(e["x"], e["y"] - 30.0), _damage_text(dmg, "!!"), col1, 1.15, 17)
		_ring_fx(Vector2(e["x"], e["y"]), 84.0, col1, 0.85)
		_ring_fx(Vector2(e["x"], e["y"]), 48.0, col2, 0.6)
	_shake = maxf(_shake, 6.5)
	_check_battle_outcome()
	if finished:
		return
	if current_side == "ally":
		_finish_unit_turn(current_unit)
	else:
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
		"skill_target":
			_build_combat_ui()
			_build_skill_target_ui()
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
	var title := UiKit.make_label("%s 전황 확인 & 파티 편성" % _encounter_title(), 14, UiKit.COLOR_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_row.add_child(title)
	var run_btn := UiKit.make_button("도망")
	run_btn.add_theme_font_size_override("font_size", 11)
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
	left_col.add_child(UiKit.make_label("출현 적군 (%d마리)" % enemies.size(), 11, Color("#fca5a5")))
	var e_grid := GridContainer.new()
	e_grid.columns = 3
	e_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e_grid.add_theme_constant_override("h_separation", 4)
	e_grid.add_theme_constant_override("v_separation", 4)
	left_col.add_child(e_grid)
	for e in enemies:
		e_grid.add_child(_make_enemy_mini_card(e["mon"]))

	# ---- 우: 출전 편성(앞열 2 + 후열 3 포메이션) + 보유 도트몬 ----
	var right := _make_skin_panel(Color(0.98, 0.8, 0.08, 0.38), Color(0.98, 0.8, 0.08, 0.10))
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.54
	body.add_child(right)
	var right_col := VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 3)
	right.add_child(right_col)
	right_col.add_child(UiKit.make_label("출전 편성 (%d/5 · 도트몬 탭=출전/해제 · 슬롯 탭=빼기)" % _filled_slot_count(), 10, UiKit.COLOR_GOLD_SOFT))

	var form_box := VBoxContainer.new()
	form_box.name = "FormationBox"
	form_box.add_theme_constant_override("separation", 2)
	right_col.add_child(form_box)
	form_box.add_child(_make_formation_head("앞열 · 탱커 추천 (2)", "탱커 앞열 피해 -12%", BattleRules.ROLE_TANK))
	var front_row := HBoxContainer.new()
	front_row.name = "FrontSlotRow"
	front_row.add_theme_constant_override("separation", 4)
	form_box.add_child(front_row)
	for slot in [0, 1]:
		front_row.add_child(_make_formation_slot_card(slot))
	form_box.add_child(_make_formation_head("후열 · 원딜/서포터 추천 (3)", "적 단일 공격 표적 낮음", BattleRules.ROLE_RANGED))
	var back_row := HBoxContainer.new()
	back_row.name = "BackSlotRow"
	back_row.add_theme_constant_override("separation", 4)
	form_box.add_child(back_row)
	for slot in [2, 3, 4]:
		back_row.add_child(_make_formation_slot_card(slot))

	right_col.add_child(UiKit.make_label("보유 도트몬 (%d마리 · 탭해서 출전/해제)" % GameState.party.size(), 10, UiKit.COLOR_TEXT_MUTED))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(scroll)
	var p_grid := GridContainer.new()
	p_grid.columns = 2
	p_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_grid.add_theme_constant_override("h_separation", 5)
	p_grid.add_theme_constant_override("v_separation", 4)
	scroll.add_child(p_grid)
	for i in range(GameState.party.size()):
		if int(GameState.party[i].get("hp", 0)) <= 0:
			continue
		p_grid.add_child(_make_deploy_party_card(i))

	# ---- 하단: 안내 + 전투 시작 ----
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	column.add_child(bottom)
	var tip := UiKit.make_label("탱커=앞열 / 원딜·서포터=후열 추천 · 어떤 조합이든 출전 가능!", 10, UiKit.COLOR_TEXT_DIM)
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bottom.add_child(tip)
	var start_btn := UiKit.make_button("전투 시작 (%d vs %d)" % [picked_idxs.size(), enemies.size()], true)
	start_btn.add_theme_font_size_override("font_size", 12)
	start_btn.custom_minimum_size = Vector2(170, 30)
	start_btn.disabled = picked_idxs.is_empty()
	start_btn.pressed.connect(_begin_combat_phase)
	bottom.add_child(start_btn)


func _role_color(role: String) -> Color:
	return ROLE_COLORS.get(role, ROLE_COLORS[BattleRules.ROLE_DEFAULT])


func _role_pill(role: String, font_size: int = 9) -> PanelContainer:
	## 역할 배지: 탱커(블루/틸) · 원딜(앰버/오렌지) · 서포터(그린)
	var col := _role_color(role)
	return UiKit.make_pill(BattleRules.role_label(role), font_size, col.lerp(Color.WHITE, 0.3), col, Color(col.r, col.g, col.b, 0.22), 7)


func _role_short_pill(role: String, font_size: int = 9) -> PanelContainer:
	var col := _role_color(role)
	return UiKit.make_pill(BattleRules.role_short_label(role), font_size, col.lerp(Color.WHITE, 0.3), col, Color(col.r, col.g, col.b, 0.22), 6)


func _make_formation_head(title: String, hint: String, role: String) -> HBoxContainer:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 4)
	head.add_child(UiKit.make_label(title, 10, _role_color(role)))
	var hint_label := UiKit.make_label(hint, 9, UiKit.COLOR_TEXT_DIM)
	hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(hint_label)
	return head


func _make_formation_slot_card(slot: int) -> PanelContainer:
	## 편성 슬롯 카드: 배치된 도트몬 + 역할 배지 + 포지션 일치/불일치 표시. 탭하면 슬롯을 빈다.
	var row := BattleRules.slot_row(slot)
	var row_col := _role_color(BattleRules.ROLE_TANK if row == BattleRules.ROW_FRONT else BattleRules.ROLE_RANGED)
	var p_idx := formation_slots[slot]
	var occupied := p_idx >= 0 and p_idx < GameState.party.size()
	var card := PanelContainer.new()
	card.name = "FormationSlot%d" % slot
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 42)
	var normal := UiKit.style_box(Color(row_col.r, row_col.g, row_col.b, 0.42), 1, 9, Color(row_col.r, row_col.g, row_col.b, 0.08), 5, 3)
	var role := BattleRules.ROLE_DEFAULT
	var matched := false
	if occupied:
		role = BattleRules.get_role(GameState.party[p_idx])
		matched = BattleRules.slot_matches_role(slot, role)
		if matched:
			normal = UiKit.style_box(row_col.lerp(Color.WHITE, 0.15), 2, 9, Color(row_col.r, row_col.g, row_col.b, 0.16), 5, 3)
		else:
			normal = UiKit.style_box(Color(0.96, 0.62, 0.04, 0.6), 1, 9, Color(0.96, 0.62, 0.04, 0.07), 5, 3)
	card.add_theme_stylebox_override("panel", normal)
	var hover := UiKit.style_box(UiKit.COLOR_CYAN, 2, 9, UiKit.COLOR_CARD_BG_HOVER, 5, 3)

	if not occupied:
		var empty := VBoxContainer.new()
		empty.alignment = BoxContainer.ALIGNMENT_CENTER
		empty.add_theme_constant_override("separation", 0)
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(empty)
		var e1 := UiKit.make_label("빈 슬롯", 10, UiKit.COLOR_TEXT_DIM)
		e1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_child(e1)
		var e2 := UiKit.make_label("탱커 추천" if row == BattleRules.ROW_FRONT else "원딜·서포터 추천", 9, Color(row_col.r, row_col.g, row_col.b, 0.8))
		e2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_child(e2)
	else:
		var mon: Dictionary = GameState.party[p_idx]
		var sid := int(mon.get("speciesId", 1))
		var row_box := HBoxContainer.new()
		row_box.add_theme_constant_override("separation", 3)
		row_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(row_box)
		row_box.add_child(_sprite_rect(mon, 26.0))
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 0)
		info.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_box.add_child(info)
		var name_label := UiKit.make_label(str(mon.get("name", "?")), 10, UiKit.COLOR_TEXT)
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(name_label)
		var tag_row := HBoxContainer.new()
		tag_row.add_theme_constant_override("separation", 3)
		tag_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(tag_row)
		tag_row.add_child(_role_pill(role, 7))
		if matched:
			var ok := UiKit.make_label("포지션 일치", 9, UiKit.COLOR_GREEN)
			ok.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tag_row.add_child(ok)
		else:
			var pref_text := "앞열" if BattleRules.preferred_row(role) == BattleRules.ROW_FRONT else "후열"
			var warn := UiKit.make_label("추천:%s" % pref_text, 9, Color("#f59e0b"))
			warn.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tag_row.add_child(warn)

	UiKit.ignore_mouse_recursive(card)
	UiKit.set_hover_style(card, normal, hover)
	var bound_slot := slot
	UiKit.attach_click(card, func() -> void: _on_formation_slot_pressed(bound_slot))
	return card


func _encounter_title() -> String:
	if boss_id != "":
		return "보스전!"
	if enemies.any(func(e: Dictionary) -> bool: return bool(e["mon"].get("rare", false))):
		return "색이 다른 도트몬 발견!"
	return "야생 조우!"


func _make_enemy_mini_card(mon: Dictionary) -> PanelContainer:
	var sid := int(mon.get("speciesId", 1))
	var sp: Dictionary = GameData.get_species(sid)
	var el_id := str(sp.get("el", "neutral"))
	var role := BattleRules.get_role(mon)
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
	center.add_child(_sprite_rect(mon, 30.0))
	var name_label := UiKit.make_label(str(mon.get("name", "?")), 10, UiKit.COLOR_TEXT)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(name_label)
	var meta := UiKit.make_label("Lv.%d" % int(mon.get("level", 1)), 10, UiKit.COLOR_TEXT_MUTED)
	meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(meta)
	var pill_row := HBoxContainer.new()
	pill_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pill_row.add_theme_constant_override("separation", 2)
	col.add_child(pill_row)
	pill_row.add_child(_role_short_pill(role, 9))
	pill_row.add_child(_el_pill(el_id, 9))
	if bool(mon.get("rare", false)):
		col.add_child(UiKit.make_rare_pill(9))
	return card


func _make_deploy_party_card(party_idx: int) -> PanelContainer:
	var mon: Dictionary = GameState.party[party_idx]
	var sid := int(mon.get("speciesId", 1))
	var sp: Dictionary = GameData.get_species(sid)
	var el_id := str(sp.get("el", "neutral"))
	var role := BattleRules.get_role(mon)
	var picked: bool = picked_idxs.has(party_idx)
	var dead: bool = not BattleRules.can_fight(mon)
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 44)
	var border: Color = UiKit.COLOR_GOLD if picked else UiKit.COLOR_BORDER_SOFT
	var bg: Color = Color(0.98, 0.8, 0.08, 0.16) if picked else UiKit.COLOR_CARD_BG
	var normal := UiKit.style_box(border, 2 if picked else 1, 10, bg, 6, 3)
	var hover := UiKit.style_box(UiKit.COLOR_CYAN, 2, 10, UiKit.COLOR_CARD_BG_HOVER, 6, 3)
	card.add_theme_stylebox_override("panel", normal)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	var sprite := _sprite_rect(mon, 32.0)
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
	var name_label := UiKit.make_label(str(mon.get("name", "?")), 10, UiKit.COLOR_TEXT)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(name_label)
	top.add_child(_role_short_pill(role, 9))
	top.add_child(_el_pill(el_id, 9))
	var hp := int(mon.get("hp", 0))
	var max_hp := maxi(1, int(mon.get("maxHp", 1)))
	var ratio := float(hp) / float(max_hp)
	var hp_col: Color = UiKit.COLOR_HP_FILL if ratio > 0.5 else (UiKit.COLOR_GOLD if ratio > 0.25 else UiKit.COLOR_RED)
	var bar := UiKit.make_bar(float(hp), float(max_hp), hp_col, 4.0)
	info.add_child(bar)
	info.add_child(_level_hp_label(mon))

	UiKit.ignore_mouse_recursive(card)
	UiKit.set_hover_style(card, normal, hover)
	var bound_idx := party_idx
	UiKit.attach_click(card, func() -> void: _toggle_pick(bound_idx))
	return card


func _level_hp_label(mon: Dictionary) -> Label:
	## 이름 옆에 두면 긴 이름에서 레벨이 잘려, HP바 아래에 따로 적는다.
	return UiKit.make_label("Lv.%d · HP %d/%d" % [int(mon.get("level", 1)), int(mon.get("hp", 0)), int(mon.get("maxHp", 1))], 10, UiKit.COLOR_TEXT_MUTED)


func _toggle_pick(party_idx: int) -> void:
	## 보유 도트몬 카드 탭: 이미 출전 중이면 빼고, 아니면 추천 진형(빈 자리 없으면 반대 진형)에 넣는다.
	if phase != "deploy":
		return
	var slot := formation_slots.find(party_idx)
	if slot >= 0:
		formation_slots[slot] = -1
	else:
		if _filled_slot_count() >= BattleRules.FORMATION_SLOT_COUNT:
			_toast("최대 5마리까지 출전 가능!")
			return
		if party_idx < 0 or party_idx >= GameState.party.size():
			return
		if str(GameState.party[party_idx].get("job", "")) != "":
			_toast("정원에서 작업 중이에요!")
			return
		var role := BattleRules.get_role(GameState.party[party_idx])
		var pref := BattleRules.preferred_row(role)
		if not _place_in_row(party_idx, pref):
			var other := BattleRules.ROW_FRONT if pref == BattleRules.ROW_BACK else BattleRules.ROW_BACK
			if not _place_in_row(party_idx, other):
				_toast("빈 슬롯이 없어요!")
				return
	_sync_picked_from_formation()
	_refresh_ui()


func _on_formation_slot_pressed(slot: int) -> void:
	## 배치된 슬롯을 탭하면 그 도트몬을 빼서 보유 목록으로 돌린다.
	if phase != "deploy" or slot < 0 or slot >= formation_slots.size():
		return
	if formation_slots[slot] >= 0:
		formation_slots[slot] = -1
		_sync_picked_from_formation()
		_refresh_ui()


func _sprite_rect(mon: Dictionary, px: float) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(px, px)
	rect.size = Vector2(px, px)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.texture = UiKit.load_species_texture(int(mon.get("speciesId", 1)), bool(mon.get("rare", false)))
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
	var chip_label := UiKit.make_label("%s · 적 %d마리 생존" % ["야생 전투" if boss_id == "" else "보스전", living_e], 11, UiKit.COLOR_TEXT)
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
	dock.offset_top = -DOCK_HEIGHT
	dock.offset_bottom = -4.0

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	dock.add_child(column)

	# ---- 파티 게이지 줄 ----
	var gauge_row := HBoxContainer.new()
	gauge_row.add_theme_constant_override("separation", 5)
	column.add_child(gauge_row)
	_gauge_label = UiKit.make_label("%d%%" % int(round(party_gauge)), 11, UiKit.COLOR_GOLD)
	_gauge_label.custom_minimum_size = Vector2(42, 0)
	gauge_row.add_child(_gauge_label)
	_gauge_bar = UiKit.make_bar(party_gauge, _gauge_max(), UiKit.COLOR_GOLD, 8.0)
	_gauge_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gauge_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gauge_row.add_child(_gauge_bar)
	var ult_btn := UiKit.make_button("궁극기", true)
	ult_btn.add_theme_font_size_override("font_size", 11)
	ult_btn.disabled = party_gauge < _gauge_max() or turn_side != "player" or phase != "combat"
	ult_btn.pressed.connect(_enter_ult_select)
	gauge_row.add_child(ult_btn)
	var speed_btn := UiKit.make_button("%dx" % speed)
	speed_btn.add_theme_font_size_override("font_size", 11)
	speed_btn.pressed.connect(_toggle_speed)
	gauge_row.add_child(speed_btn)
	var ball_btn := UiKit.make_button("볼(%d)" % int(GameState.bag.get("ball", 0)))
	ball_btn.name = "BallButton"
	ball_btn.add_theme_font_size_override("font_size", 11)
	var can_ball := false
	if not finished and int(GameState.bag.get("ball", 0)) > 0:
		if phase == "ball_select":
			can_ball = true
		elif (phase == "combat" or phase == "skill_target") and turn_side == "player" and current_side == "ally" and not _living_enemy_idxs().is_empty():
			can_ball = true
	ball_btn.disabled = not can_ball
	ball_btn.pressed.connect(_on_ball_button_pressed)
	gauge_row.add_child(ball_btn)
	var run_btn := UiKit.make_button("도망")
	run_btn.add_theme_font_size_override("font_size", 11)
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
	var guide := UiKit.make_label("포획할 적을 선택하세요", 11, UiKit.COLOR_TEXT)
	guide.name = "BallSelectGuide"
	guide.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(guide)
	var cancel_btn := UiKit.make_button("취소")
	cancel_btn.name = "BallCancelButton"
	cancel_btn.add_theme_font_size_override("font_size", 10)
	cancel_btn.custom_minimum_size = Vector2(46, 22)
	cancel_btn.pressed.connect(_cancel_ball_select)
	row.add_child(cancel_btn)


## skill_target 모드 안내 배치: 상단 6턴 바 바로 아래 — 「{스킬명} 대상 선택」 + [취소].
func _build_skill_target_ui() -> void:
	var sk: Dictionary = GameData.get_skill(skill_target_skill_id)
	var sk_name := str(sk.get("name", skill_target_skill_id))
	var center := CenterContainer.new()
	center.name = "SkillTargetBanner"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.anchor_left = 0.0
	center.anchor_right = 1.0
	center.anchor_top = 0.0
	center.offset_top = 56.0
	center.offset_bottom = 92.0
	_ui_root.add_child(center)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_GOLD, 2, 12, Color(0.08, 0.065, 0.03, 0.94), 10, 3))
	center.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var guide := UiKit.make_label("「%s」 대상 선택" % sk_name, 11, UiKit.COLOR_TEXT)
	guide.name = "SkillTargetGuide"
	guide.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(guide)
	var cancel_btn := UiKit.make_button("취소")
	cancel_btn.name = "SkillCancelButton"
	cancel_btn.add_theme_font_size_override("font_size", 10)
	cancel_btn.custom_minimum_size = Vector2(46, 22)
	cancel_btn.pressed.connect(_cancel_skill_target)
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
	slot.add_child(_sprite_rect(mon, px - 8.0))
	return slot


func _make_ally_card(i: int) -> PanelContainer:
	var a: Dictionary = allies[i]
	var mon: Dictionary = a["mon"]
	var sid := int(mon.get("speciesId", 1))
	var sp: Dictionary = GameData.get_species(sid)
	var el_id := str(sp.get("el", "neutral"))
	var dead: bool = int(mon.get("hp", 0)) <= 0
	var is_turn: bool = not dead and current_side == "ally" and i == current_idx and (phase == "combat" or phase == "ult_select" or phase == "ball_select" or phase == "skill_target")
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 36)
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
	## 차례는 금색 테두리·글자로 표시한다. 640px 화면에서 여섯 글자 이름이 들어가도록 ▶와 알약 여백을 뺀다.
	var name_label := UiKit.make_label(str(mon.get("name", "?")), 10,
		UiKit.COLOR_GOLD_SOFT if is_turn else (UiKit.COLOR_TEXT_DIM if dead else UiKit.COLOR_TEXT))
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(name_label)
	for pill: PanelContainer in [_role_short_pill(str(a.get("role", BattleRules.get_role(mon))), 9), _el_pill(el_id, 9)]:
		var pill_box: StyleBox = pill.get_theme_stylebox("panel")
		pill_box.content_margin_left = 2
		pill_box.content_margin_right = 2
		top.add_child(pill)
	var hp := int(mon.get("hp", 0))
	var max_hp := maxi(1, int(mon.get("maxHp", 1)))
	var ratio := float(hp) / float(max_hp)
	var bar_col: Color = UiKit.COLOR_HP_FILL if ratio > 0.5 else (UiKit.COLOR_GOLD if ratio > 0.25 else UiKit.COLOR_RED)
	if dead:
		bar_col = Color(0.35, 0.35, 0.35, 0.8)
	v.add_child(UiKit.make_bar(float(hp), float(max_hp), bar_col, 4.0))
	var info := HBoxContainer.new()
	v.add_child(info)
	if int(a.get("shield", 0)) > 0 and not dead:
		## 레벨까지 적으면 카드가 넓어져 옆 카드를 화면 밖으로 민다 — 보호막이 있는 동안은 HP만 적는다.
		info.add_child(UiKit.make_label("HP %d/%d" % [hp, max_hp], 10, UiKit.COLOR_TEXT_MUTED))
		info.add_child(UiKit.make_label("보호 %d" % int(a["shield"]), 10, UiKit.COLOR_CYAN_SOFT))
	else:
		info.add_child(_level_hp_label(mon))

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
	## skill_target 중에는 같은 스킬을 다시 눌러 취소할 수 있게 버튼을 살려 두고(다른 스킬은 전환),
	## ball_select 중에는 기존대로 전부 비활성 유지한다.
	var targeting_here := phase == "skill_target" and skill_target_skill_id == sk_id
	var ready := cd <= 0 and alive and (phase == "combat" or phase == "skill_target")
	var el_col := _el_color(str(sk.get("el", "neutral")))

	var btn := Button.new()
	btn.name = "Skill_%s" % sk_id
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 40)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.disabled = not ready
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var border: Color = UiKit.COLOR_GOLD if targeting_here else (el_col if ready else UiKit.COLOR_BORDER_FAINT)
	var bg: Color = Color(0.98, 0.8, 0.08, 0.28) if targeting_here else (Color(el_col.r, el_col.g, el_col.b, 0.2) if ready else Color(0.04, 0.06, 0.085, 0.6))
	btn.add_theme_stylebox_override("normal", UiKit.style_box(border, 2 if targeting_here else 1, 8, bg, 2, 1))
	btn.add_theme_stylebox_override("hover", UiKit.style_box(UiKit.COLOR_CYAN, 2, 8, UiKit.COLOR_CARD_BG_HOVER, 2, 1))
	btn.add_theme_stylebox_override("pressed", UiKit.style_box(UiKit.COLOR_GOLD, 2, 8, Color(0.98, 0.8, 0.08, 0.3), 2, 1))
	btn.add_theme_stylebox_override("disabled", UiKit.style_box(UiKit.COLOR_BORDER_FAINT, 1, 8, Color(0.04, 0.06, 0.085, 0.6), 2, 1))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if ready:
		var bound_id := sk_id
		btn.pressed.connect(func() -> void: _on_skill_button_pressed(bound_id))

	var name_label := UiKit.make_label(str(sk.get("name", sk_id)), 11, UiKit.COLOR_TEXT if ready else UiKit.COLOR_TEXT_DIM)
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
	if targeting_here:
		cd_text = "대상 선택 중"
	var target_text := "범위" if kind == "aoe" else "단일"
	if sk.has("effect"):
		target_text = "전체" if kind == "aoe" else "동료"
	var sub_label := UiKit.make_label("%s · %s · %s" % [target_text, BattleRules.skill_power_text(sk), cd_text], 9,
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
	var title := UiKit.make_label("합동 궁극기 조합 선택 · 이번 턴을 써요", 14, UiKit.COLOR_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	var back_btn := UiKit.make_button("취소")
	back_btn.add_theme_font_size_override("font_size", 11)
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
	var preview := UiKit.make_label(preview_text, 11, UiKit.COLOR_GOLD_SOFT)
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
		b.add_theme_font_size_override("font_size", 11)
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
	all_btn.add_theme_font_size_override("font_size", 12)
	all_btn.pressed.connect(_fire_ult_all)
	btn_row.add_child(all_btn)
	var fire_btn := UiKit.make_button("선택 조합 발동", true)
	fire_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fire_btn.add_theme_font_size_override("font_size", 12)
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
	next_btn.add_theme_font_size_override("font_size", 11)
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
	holder.z_index = 1100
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
	holder.z_index = 1100
	add_child(holder)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiKit.style_box(UiKit.COLOR_BORDER_SOFT, 1, 10, Color(0.063, 0.086, 0.11, 0.92), 10, 3))
	holder.add_child(panel)
	var label := UiKit.make_label(text, 11, UiKit.COLOR_GOLD_SOFT)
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
		elif phase == "skill_target":
			get_viewport().set_input_as_handled()
			_cancel_skill_target()
